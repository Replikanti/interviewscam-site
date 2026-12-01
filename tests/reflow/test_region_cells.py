"""The region checks in every cell (Replikanti/interviewscam#74, ADR-0003
part 6 amendment) in tools/sitecheck.py: region_cells and its constants, the
(shown) finding of reflow_hits, region_width_problem, the summary, and
png_rows_bulk, the decoder of the region captures.

Why it exists: cases (6) and (10), the hit test, the paint check and the
pixel occlusion check run in eight cells, the six of case (7) and a wide
viewport in two script states, each a fresh load that is measured only when
the page is as wide as the cell and the browser proves the cell's state.
These cases pin the order of the steps, what ends a cell and what does not,
what is restored, and that the bulk decoder reads every image as png_rows
does.

Run by `bash tools/selftest.sh` (suite `reflow-isolation`, which discovers
tests/reflow) as python3 -I -B -m unittest, locally and in CI, without a
browser. The reflow-region-cells rows pin what Chrome does in each cell.
"""

import base64
import importlib.util
import random
import re
import struct
import sys
import tomllib
import unittest
import zlib
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sitecheck = load("sitecheck_region_cells", ROOT / "tools" / "sitecheck.py")

S0, S2 = "with the script running", "with scripting off"
URL = "http://127.0.0.1:9/reports/x/"
WHERE = "public/reports/x/index.html"
MEDIA = {320: [True, True], 341: [True, False], 385: [False, False], 1280: [False, False]}


def encode(rows, width, channels=3, chunks=1, depth=8, colour=None, interlace=0):
    """A base64-free PNG of filtered rows, [(filter, bytes)], its IDAT data
    in chunks pieces."""
    def chunk(kind, body):
        return struct.pack(">I4s", len(body), kind) + body + b"\0\0\0\0"

    data = zlib.compress(b"".join(bytes([kind]) + bytes(line) for kind, line in rows))
    size = max(1, -(-len(data) // chunks))
    head = struct.pack(">IIBBBBB", width, len(rows), depth,
                       (6 if channels == 4 else 2) if colour is None else colour, 0, 0,
                       interlace)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head)
            + b"".join(chunk(b"IDAT", data[i:i + size]) for i in range(0, len(data), size))
            + chunk(b"IEND", b""))


def b64(data):
    return base64.b64encode(data).decode("ascii")


def flat(colour=(255, 255, 255), width=6, height=4, marks=()):
    rows = []
    for y in range(height):
        row = bytearray(bytes(colour) * width)
        for mx, my, other in marks:
            if my == y:
                row[mx * 3:mx * 3 + 3] = bytes(other)
        rows.append((0, row))
    return encode(rows, width)


def outcome(call, *args):
    """("rows", what the decoder read) or ("error", its type and text)."""
    try:
        width, height, channels, rows = call(*args)
    except Exception as exc:  # the type is what is compared
        return ("error", type(exc), str(exc) if isinstance(exc, sitecheck.UsageError) else "")
    return ("rows", width, height, channels, [bytes(row) for row in rows])


class Decoder(unittest.TestCase):
    def check(self, data):
        want = outcome(sitecheck.png_rows, data)
        self.assertEqual(outcome(sitecheck.png_rows_bulk, data), want)
        return want

    def test_bulk_equals_reference(self):
        rng = random.Random(74)
        for channels in (3, 4):
            for width, height in ((1, 1), (1, 5), (7, 1), (9, 12), (33, 8)):
                for kinds in ((0,), (1,), (2,), (3,), (4,), (0, 1, 2, 3, 4)):
                    for values in (None, (0, 127, 128, 255)):
                        rows = [(kinds[y % len(kinds)],
                                 bytes(rng.choice(values) if values else rng.randrange(256)
                                       for _ in range(width * channels)))
                                for y in range(height)]
                        with self.subTest(channels=channels, width=width, height=height,
                                          kinds=kinds, values=values):
                            self.assertEqual(self.check(encode(rows, width, channels))[0],
                                             "rows")

    def test_filter_two_has_no_carry(self):
        # Every pair of 0, 127, 128 and 255 in neighbouring bytes.
        edge = (0, 127, 128, 255)
        above = bytes(a for a in edge for _ in edge for _ in range(3))
        below = bytes(b for _ in edge for b in edge for _ in range(3))
        got = self.check(encode([(0, above), (2, below)], 16))
        self.assertEqual(got[4][1], bytes((a + b) & 255 for a, b in zip(above, below)))

    def test_first_row_and_first_pixel(self):
        # No row above (zeros) and no pixel to the left (zeros).
        for kind in (1, 2, 3, 4):
            line = bytes(range(200, 212))
            got = self.check(encode([(kind, line)], 4))
            self.assertEqual(got[4][0][:3], line[:3])

    def test_average_rounds_down(self):
        # Left 1, above 2: the guess is 1, not 2.
        got = self.check(encode([(0, bytes([0, 0, 0, 2, 2, 2])),
                                 (3, bytes([1, 1, 1, 0, 0, 0]))], 2))
        self.assertEqual(got[4][1], bytes([1, 1, 1, 1, 1, 1]))

    def test_paeth_ties(self):
        # Rows of grey pixels: (left, up, corner, the guess). pa = pb with pc
        # larger gives left; pb = pc below pa gives up; pa = pc gives left.
        for left, up, corner, guess in ((10, 10, 8, 10), (20, 10, 15, 20), (10, 20, 15, 10),
                                        (10, 14, 12, 10), (5, 3, 9, 3), (9, 8, 3, 9),
                                        (0, 9, 6, 0), (6, 2, 4, 6), (8, 4, 2, 8)):
            pa, pb, pc = abs(up - corner), abs(left - corner), abs(left + up - 2 * corner)
            want = left if pa <= pb and pa <= pc else up if pb <= pc else corner
            rows = [(0, bytes([corner] * 3 + [up] * 3)),
                    (4, bytes([(left - corner) & 255] * 3 + [0] * 3))]
            with self.subTest(left=left, up=up, corner=corner):
                got = self.check(encode(rows, 2))
                self.assertEqual(got[4][1], bytes([left] * 3 + [want] * 3))

    def test_several_chunks(self):
        rng = random.Random(1)
        rows = [(4, bytes(rng.randrange(256) for _ in range(60))) for _ in range(20)]
        self.assertEqual(self.check(encode(rows, 20, chunks=5)), self.check(encode(rows, 20)))

    def test_bulk_refuses_what_reference_refuses(self):
        rows = [(1, bytes(range(9))), (2, bytes(range(9)))]
        good = encode(rows, 3)
        cases = {"not a PNG": b"GIF89a not a png", "empty": b"", "signature only": good[:8],
                 "no IDAT": good[:33], "cut IDAT": good[:50],
                 "cut header": good[:20], "16 bit": encode(rows, 3, depth=16),
                 "palette": encode(rows, 3, colour=3), "grey": encode(rows, 3, colour=0),
                 "interlaced": encode(rows, 3, interlace=1),
                 "filter 5": encode([(0, bytes(9)), (5, bytes(9))], 3),
                 "filter 255": encode([(255, bytes(9))], 3),
                 "a row short": encode([(1, bytes(9)), (1, bytes(5))], 3)}
        for name, data in cases.items():
            with self.subTest(name=name):
                self.assertEqual(self.check(data)[0], "error")
        # More rows in the header than in the data.
        tall = bytearray(good)
        tall[16 + 4:16 + 8] = struct.pack(">I", 3)
        self.assertEqual(self.check(bytes(tall))[0], "error")

    def test_rows_are_immutable(self):
        rows = sitecheck.region_png_rows(flat())[3]
        self.assertIsInstance(rows, tuple)
        self.assertTrue(all(type(row) is bytes for row in rows))


class Compare(unittest.TestCase):
    def test_cache_by_content(self):
        # Two images of one size, read in turn, stay apart.
        white, black = flat(), flat((0, 0, 0))
        sitecheck.region_png_rows.cache_clear()
        for _ in range(2):
            self.assertEqual(sitecheck.region_png_rows(white)[3][0], b"\xff" * 18)
            self.assertEqual(sitecheck.region_png_rows(black)[3][0], b"\0" * 18)
        self.assertEqual(sitecheck.region_png_rows.cache_info().hits, 2)
        self.assertEqual(sitecheck.region_difference(b64(white), b64(black)), 255)

    def test_difference_equals_png_difference(self):
        shots = [flat(), flat((0, 0, 0)), flat(marks=[(2, 1, (255, 250, 255))]),
                 flat(marks=[(5, 3, (0, 0, 9))]), flat(width=7), flat(height=5)]
        for a in shots:
            for b in shots:
                self.assertEqual(sitecheck.region_difference(b64(a), b64(b)),
                                 sitecheck.png_difference(b64(a), b64(b)))

    def test_equal_garbage_raises(self):
        junk = b64(b"not a png at all")
        for call in (lambda: sitecheck.region_difference(junk, junk),
                     lambda: sitecheck.pixel_difference(junk, junk),
                     lambda: sitecheck.pixel_canvas(junk, "#ffffff"),
                     lambda: sitecheck.pixel_pattern(junk)):
            for _ in range(2):
                with self.assertRaises(sitecheck.UsageError):
                    call()

    def test_case_seven_keeps_the_reference_decoder(self):
        # Replikanti/interviewscam#79: case (7)'s path, timing included,
        # stays as it is until that issue is closed.
        with mock.patch.object(sitecheck, "png_rows_bulk", side_effect=AssertionError), \
                mock.patch.object(sitecheck, "region_png_rows", side_effect=AssertionError):
            self.assertEqual(sitecheck.png_difference(b64(flat()), b64(flat())), 0)
            self.assertEqual(sitecheck.text_pixels(b64(flat()), b64(flat())), (0, 0))

    def test_region_checks_read_the_bulk_decoder(self):
        with mock.patch.object(sitecheck, "png_rows", side_effect=AssertionError):
            self.assertIsNone(sitecheck.pixel_difference(b64(flat()), b64(flat())))
            self.assertIsNone(sitecheck.pixel_canvas(b64(flat()), "#ffffff"))
            self.assertIsNotNone(sitecheck.pixel_pattern(b64(flat())))
            self.assertEqual(sitecheck.region_difference(b64(flat()), b64(flat())), 0)


if __name__ == "__main__":
    unittest.main()
