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
import inspect
import json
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


def texts(findings):
    """The findings without the FAIL: every one starts with."""
    assert all(item.startswith("FAIL: ") for item in findings.items)
    return [item.removeprefix("FAIL: ") for item in findings.items]


class Constants(unittest.TestCase):
    def test_cells_order_and_count(self):
        self.assertEqual(sitecheck.REFLOW_WIDE, (1280, 800))
        self.assertEqual(sitecheck.REFLOW_REGION_CELLS, (
            (320, 640, 0), (320, 640, 2), (341, 640, 0), (341, 640, 2), (385, 640, 0),
            (385, 640, 2), (1280, 800, 0), (1280, 800, 2)))
        self.assertEqual(sitecheck.REFLOW_REGION_CELLS[0],
                         (sitecheck.REFLOW_WIDTH, sitecheck.REFLOW_HEIGHT, 0))

    def test_wide_is_above_every_breakpoint_and_the_column(self):
        wide = sitecheck.REFLOW_WIDE[0]
        for breakpoint in sitecheck.REFLOW_REVEAL_BREAKPOINTS:
            self.assertGreater(wide, breakpoint)
        tokens = tomllib.loads((ROOT / "data" / "tokens.toml").read_text(encoding="utf-8"))
        # CSS px. A column at or above the wide cell makes it one more narrow
        # layout: the cell then needs a new width (ADR-0003 Numbers).
        self.assertGreater(wide, tokens["layout"]["container_max"])

    def test_constants_match_adr(self):
        adr = (ROOT / "docs" / "adr" / "0003-browser-checks.md").read_text(encoding="utf-8")
        cells = [line.split("|")[1] for line in adr.splitlines() if line.startswith("| ")]
        for name, text in (("REFLOW_REGION_CELLS", "1280 x 800"),
                           ("region_png_rows", str(
                               sitecheck.region_png_rows.cache_parameters()["maxsize"]))):
            with self.subTest(name=name):
                rows = [cell for cell in cells if f"`{name}`" in cell]
                self.assertEqual(len(rows), 1, f"{name}: {len(rows)} Numbers rows name it")
                self.assertRegex(rows[0], rf"(?<![\d.,]){re.escape(text)}(?![\d,]|\.\d)")
        self.assertEqual(sitecheck.region_png_rows.cache_parameters()["maxsize"], 8)

    def test_region_cell_script_reads_the_page_width(self):
        self.assertIn("page: document.documentElement.scrollWidth",
                      sitecheck.REFLOW_REGION_CELL_SCRIPT)

    def test_case_seven_cells_do_not_read_the_page_width(self):
        # Replikanti/interviewscam#79: case (7)'s cells evaluate the script
        # they evaluated before Replikanti/interviewscam#74, byte for byte;
        # a read of scrollWidth would force a layout between the load and
        # the Tab press of the path that issue measures.
        queries = json.dumps([p.removeprefix("@media") for p in sitecheck.SITE_MEDIA_PRELUDES])
        self.assertEqual(sitecheck.REFLOW_CELL_SCRIPT,
                         "\n(() => ({w: innerWidth, h: innerHeight,\n"
                         f"         media: {queries}.map((q) => matchMedia(q).matches)}}))()\n")
        self.assertNotIn("scrollWidth", sitecheck.REFLOW_CELL_SCRIPT)
        self.assertEqual(sitecheck.REFLOW_REGION_CELL_SCRIPT.replace(
            " page: document.documentElement.scrollWidth,", ""), sitecheck.REFLOW_CELL_SCRIPT)
        # Case (7)'s cell loop in cmd_reflow proves its cells with
        # REFLOW_CELL_SCRIPT, and only region_cells evaluates the width read.
        reflow = inspect.getsource(sitecheck.cmd_reflow)
        self.assertNotIn("REFLOW_REGION_CELL_SCRIPT", reflow)
        loop = reflow[reflow.index("for width, state in REFLOW_REVEAL_CELLS[1:]"):]
        loop = loop[:loop.index("n_cells += 1")]
        self.assertEqual(re.findall(r"reflow_value\(\s*tools, session, (\w+)", loop),
                         ["REFLOW_CELL_SCRIPT"])
        users = [name for name, value in vars(sitecheck).items() if inspect.isfunction(value)
                 and "REFLOW_REGION_CELL_SCRIPT" in inspect.getsource(value)]
        self.assertEqual(users, ["region_cells"])


class Width(unittest.TestCase):
    def test_width_bound_inclusive(self):
        self.assertIsNone(sitecheck.region_width_problem(385, {"page": 385}))
        self.assertIsNone(sitecheck.region_width_problem(385, {"page": 300}))
        self.assertEqual(
            sitecheck.region_width_problem(385, {"page": 386}),
            "(1) the page is 386 CSS px wide at a 385 px viewport, so captures of its regions "
            "are not comparable (Replikanti/interviewscam#76); the region checks did not run "
            "in this cell")

    def test_width_unreadable_fails_closed(self):
        for seen in ({}, {"page": None}, {"page": "385"}, {"page": True}, {"page": [1]}):
            with self.subTest(seen=seen):
                self.assertIn("(1) the page is ", sitecheck.region_width_problem(385, seen) or "")


class StubTools:
    """The DevTools calls region_cells makes, in order. The page reports the
    viewport that is emulated and the width in wide, by viewport width."""

    def __init__(self, wide=None, proof=None):
        self.wide, self.proof = wide or {}, proof or {}
        self.log, self.size, self.off = [], None, None

    def send(self, method, params=None, session=None, budget=None):
        assert session == "s"
        if method == "Emulation.setDeviceMetricsOverride":
            assert params["mobile"] is True and params["deviceScaleFactor"] == 1
            assert (params["screenWidth"], params["screenHeight"]) == (params["width"],
                                                                      params["height"])
            self.size = (params["width"], params["height"])
            self.log.append(("emulate", *self.size))
            return {}
        if method == "Emulation.setScriptExecutionDisabled":
            self.off = params["value"]
            self.log.append(("scripting off", self.off))
            return {}
        assert method == "Runtime.evaluate"
        assert params["expression"] == sitecheck.REFLOW_REGION_CELL_SCRIPT
        width, height = self.size
        self.log.append(("cell", width, height))
        value = {"w": width, "h": height, "media": MEDIA[width],
                 "page": self.wide.get(width, width)}
        value.update(self.proof.get(width, {}))
        return {"result": {"value": value}}


class Cells(unittest.TestCase):
    def run_cells(self, tools=None, errors=None):
        """(findings, the checks' calls, the log, the count)."""
        tools = tools or StubTools()
        findings = sitecheck.Findings()
        calls = []

        def load_page(url):
            self.assertEqual(url, URL)
            tools.log.append(("load", *tools.size, tools.off))
            return (errors or {}).get((*tools.size, tools.off))

        def checks(cell, state):
            tools.log.append(("checks", *tools.size, tools.off))
            calls.append((cell, state))

        count = sitecheck.region_cells(tools, "s", findings, load_page, URL, WHERE, checks)
        return texts(findings), calls, tools.log, count

    WANT = [(320, 640, 2), (341, 640, 0), (341, 640, 2), (385, 640, 0), (385, 640, 2),
            (1280, 800, 0), (1280, 800, 2)]

    def test_every_cell_after_its_emulation_and_state(self):
        items, calls, log, count = self.run_cells()
        self.assertEqual(items, [])
        self.assertEqual(count, 7)
        want = []
        for width, height, state in self.WANT:
            off = state == 2
            want += [("emulate", width, height), ("scripting off", off),
                     ("load", width, height, off), ("cell", width, height),
                     ("checks", width, height, off)]
        self.assertEqual(log[:len(want)], want)

    def test_label_and_state_of_the_checks(self):
        _, calls, _, _ = self.run_cells()
        self.assertEqual(calls, [
            (f"{WHERE} at {w} x {h} CSS px {S0 if s == 0 else S2}", s)
            for w, h, s in self.WANT])

    def test_state_restored(self):
        for tools in (StubTools(), StubTools(wide={1280: 2560}), StubTools(wide={385: 386})):
            _, _, log, _ = self.run_cells(tools)
            self.assertEqual(sorted(log[-2:]), [("emulate", 320, 640), ("scripting off", False)])
        _, _, log, _ = self.run_cells(errors={(1280, 800, True): "net::ERR_FAILED"})
        self.assertEqual(sorted(log[-2:]), [("emulate", 320, 640), ("scripting off", False)])

    def test_load_error_continues(self):
        items, calls, log, count = self.run_cells(errors={(341, 640, False): "net::ERR_FAILED"})
        self.assertEqual(items, [f"{WHERE}: did not load at 341 x 640 CSS px {S0}: "
                                 "net::ERR_FAILED"])
        self.assertEqual(count, 6)
        self.assertEqual([(w, h, s) for w, h, s in self.WANT if (w, h, s) != (341, 640, 0)],
                         [(*map(int, re.search(r"at (\d+) x (\d+)", c).groups()), s)
                          for c, s in calls])
        # Nothing is read on a page that did not load.
        at = log.index(("load", 341, 640, False))
        self.assertEqual(log[at + 1], ("emulate", 341, 640))

    def test_wide_page_is_a_finding_and_continues(self):
        items, calls, _, count = self.run_cells(StubTools(wide={385: 770}))
        self.assertEqual(len(items), 2, items)
        for item, state in zip(items, (S0, S2)):
            self.assertTrue(item.startswith(
                f"{WHERE} at 385 x 640 CSS px {state}: (1) the page is 770 CSS px wide at a "
                "385 px viewport"), item)
        self.assertEqual(count, 5)
        self.assertNotIn("at 385 ", " ".join(c for c, _ in calls))

    def test_width_read_before_the_proof(self):
        # A page wider than the viewport widens innerWidth under mobile
        # emulation, so a proof read first would end the run with exit 2.
        items, _, _, count = self.run_cells(StubTools(wide={385: 770},
                                                      proof={385: {"w": 770}}))
        self.assertEqual(len(items), 2, items)
        self.assertEqual(count, 5)

    def test_proof_raises(self):
        with self.assertRaises(sitecheck.UsageError) as raised:
            self.run_cells(StubTools(proof={1280: {"media": [True, False]}}))
        self.assertIn(f"reflow: the cell 1280 x 800 CSS px {S0} did not apply on {WHERE}: ",
                      str(raised.exception))
        with self.assertRaises(sitecheck.UsageError) as raised:
            self.run_cells(StubTools(proof={320: {"w": 300}}, wide={320: 300}))
        self.assertIn(f"reflow: the cell 320 x 640 CSS px {S2} did not apply on {WHERE}: the "
                      "viewport is 300 x 640", str(raised.exception))


class Summary(unittest.TestCase):
    def test_summary(self):
        self.assertEqual(
            sitecheck.region_cells_summary(84, 84, 140, 14),
            "region cells: 84 of 84 measured (320, 341 and 385 x 640 and 1280 x 800 CSS px, "
            f"{S0} and {S2}): regions 140, honeypots without a box 14")
        self.assertEqual(sitecheck.REFLOW_REGION_CELLS_NOT_RUN,
                         "region cells: not run (--no-region-cells)")

    def test_summary_follows_the_constants(self):
        with mock.patch.object(sitecheck, "REFLOW_REGION_CELLS", (
                (320, 640, 0), (400, 640, 0), (1000, 700, 0))):
            self.assertIn("(320 and 400 x 640 and 1000 x 700 CSS px, with the script running)",
                          sitecheck.region_cells_summary(1, 2, 3, 4))


class Sections(unittest.TestCase):
    def test_section_script(self):
        # The two states of the script: one section shown, all hidden.
        shown = sitecheck.reflow_section_script("search-none")
        self.assertIn('var shown = "search-none"', shown)
        self.assertIn("var shown = null", sitecheck.reflow_section_script(None))
        for sid, _ in sitecheck.SEARCH_SECTIONS:
            self.assertIn(f'"{sid}"', shown)

    def run_checks(self, state, sections):
        """The calls region_checks makes in one cell."""
        calls = []

        class Tools:
            def send(self, method, params=None, session=None, budget=None):
                found = re.search(r'var shown = ("[a-z-]+"|null)', params["expression"])
                calls.append(("section", found.group(1).strip('"')))
                return {"result": {"value": {}}}

        def hits(tools, session, findings, where, revealed=None):
            calls.append(("hits", where, revealed))
            return 2 if revealed is None else 1

        def honeypots(tools, session, findings, where, text, want):
            calls.append(("honeypots", where, text, want))
            return want

        with mock.patch.object(sitecheck, "reflow_hits", hits), \
                mock.patch.object(sitecheck, "reflow_honeypots", honeypots):
            counts = sitecheck.region_checks(
                Tools(), "s", sitecheck.Findings(),
                lambda *a: calls.append(("copy", *a)), "cell", state, 3, sections)
        return calls, counts

    def test_page_without_regions(self):
        with mock.patch.object(sitecheck, "reflow_value", lambda *a, **k: {}):
            findings = sitecheck.Findings()
            self.assertEqual(sitecheck.reflow_hits(None, "s", findings, "w"), 0)
            self.assertEqual(findings.items, [])

    def test_sections_in_s0_only(self):
        calls, counts = self.run_checks(0, True)
        self.assertEqual(calls, [
            ("copy", "cell", S0, True), ("honeypots", "cell", S0, 3), ("hits", "cell", None),
            ("section", "search-answer"), ("hits", "cell, #search-answer revealed",
                                           "search-answer"),
            ("section", "search-partial"), ("hits", "cell, #search-partial revealed",
                                            "search-partial"),
            ("section", "search-none"), ("hits", "cell, #search-none revealed", "search-none"),
            ("section", "null")])
        self.assertEqual(counts, (5, 3))
        calls, counts = self.run_checks(2, True)
        self.assertEqual(calls, [("copy", "cell", S2, False), ("honeypots", "cell", S2, 3),
                                 ("hits", "cell", None)])
        self.assertEqual(counts, (2, 3))

    def test_no_sections_without_search_results(self):
        calls, counts = self.run_checks(0, False)
        self.assertEqual(calls, [("copy", "cell", S0, True), ("honeypots", "cell", S0, 3),
                                 ("hits", "cell", None)])
        self.assertEqual(counts, (2, 3))


class Shown(unittest.TestCase):
    ABSENT = {"kind": "the What to do now panel", "label": "section.panel-warn", "absent": True}

    def hits(self, regions):
        answers = iter([regions])
        findings = sitecheck.Findings()
        with mock.patch.object(sitecheck, "reflow_value",
                               lambda *a, **k: next(answers, {})):
            count = sitecheck.reflow_hits(None, "s", findings, "w")
        return count, texts(findings)

    def test_absent_entry_is_a_finding(self):
        _, items = self.hits([self.ABSENT])
        self.assertEqual(items, [
            "w: (shown) the What to do now panel ('section[.]panel-warn') has no box in this "
            "cell (display none on it or an ancestor, or display contents), so nothing of it "
            "can be seen, tapped or captured; a pinned region shows in every cell"])

    def test_absent_not_counted(self):
        empty = {"kind": "/a-z/ entries (.index-list)", "label": "ul.index-list", "index": 0,
                 "controls": 0, "misses": [], "over": [], "pseudo": [], "top": 0, "height": 0,
                 "left": 0, "width": 40, "content": False}
        count, items = self.hits([empty, self.ABSENT, dict(self.ABSENT)])
        self.assertEqual(count, 1)
        self.assertEqual(len(items), 2, items)

    def test_empty_region_with_box(self):
        # The production /a-z/ list before M5: a box of height 0 is a box.
        empty = {"kind": "/a-z/ entries (.index-list)", "label": "ul.index-list", "index": 0,
                 "controls": 0, "misses": [], "over": [], "pseudo": [], "top": 0, "height": 0,
                 "left": 0, "width": 40, "content": False}
        self.assertEqual(self.hits([empty]), (1, []))

    def test_script_pushes_absent(self):
        script = sitecheck.REFLOW_HIT_SCRIPT
        self.assertIn("absent.push({kind: kind, label: label(el), absent: true})", script)
        self.assertIn("return out.concat(absent);", script)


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
        # Grey pixels (left, above, above left) and the guess: pa = pb only
        # with equal left and above (the same value either way) or with
        # pc = 0 (the corner); pa = pc below pb gives left, pb = pc below pa
        # gives above.
        for left, up, corner, want in ((10, 10, 8, 10), (20, 10, 15, 15), (10, 20, 15, 15),
                                       (0, 9, 6, 0), (11, 8, 10, 8), (9, 8, 3, 9), (5, 3, 9, 3),
                                       (6, 2, 4, 4), (7, 7, 7, 7)):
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


class Parser(unittest.TestCase):
    def test_reflow_runs_the_region_cells_by_default(self):
        args = sitecheck.build_parser().parse_args(["reflow", "--chrome", "c", "public"])
        self.assertIs(args.no_region_cells, False)
        args = sitecheck.build_parser().parse_args(
            ["reflow", "--chrome", "c", "--no-region-cells", "public"])
        self.assertIs(args.no_region_cells, True)
        self.assertIs(args.no_reveal_cells, False)


if __name__ == "__main__":
    unittest.main()
