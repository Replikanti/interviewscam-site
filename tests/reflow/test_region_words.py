"""The word step of the pinned regions (Replikanti/interviewscam#81, ADR-0003
part 6 amendment) in tools/sitecheck.py: region_words, word_ink,
word_problems, and how reflow_hits and its callers use them.

Why it exists: the paint check proves that a region draws something and the
pixel check that nothing outside covers it, so a stylesheet could still take
the words of a warning away while its heading painted. Now each word of a
region is measured: its font size, its box, its drawn width, its ink against
the same word on a canvas, its contrast, and its distance to the other words.
These cases pin the bounds, what is exempt, that nothing unreadable passes,
and that a slice another guard refused gives no word verdict.

Run by `bash tools/selftest.sh` (suite `reflow-isolation`, which discovers
tests/reflow) as python3 -I -B -m unittest, locally and in CI, without a
browser, on synthetic PNGs and word lists. The words-* rows of
reflow-region-cells pin what Chrome draws.
"""

import ast
import importlib.util
import inspect
import math
import re
import sys
import tempfile
import textwrap
import tomllib
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# The fake DevTools client and the PNG writer of the isolation cases, with
# their sitecheck module.
iso = load("test_isolation_for_words", ROOT / "tests" / "reflow" / "test_isolation.py")
sitecheck = iso.sitecheck
GROUND, INK = iso.GROUND, (0x0F, 0x17, 0x2A)


def style(**over):
    """The styles REFLOW_WORDS_SCRIPT reads on one element around a word
    (size: the font size of generated text or a marker, else None)."""
    return dict({"shadow": "none", "line": "none", "form": "solid", "thickness": "auto",
                 "offset": "auto", "size": None}, **over)


PLAIN = style()
# The underline of data/tokens.toml, as Chrome computes it.
TOKENS = tomllib.loads((ROOT / "data" / "tokens.toml").read_text(encoding="utf-8"))
UNDERLINE = style(line="underline", thickness=f"{TOKENS['underline']['thickness']}px",
                  offset=f"{TOKENS['underline']['offset']}px")


def word(text="install", **over):
    """A word as REFLOW_WORDS_SCRIPT lists it, whole: 20 px high, 70 wide."""
    return dict({"text": text, "letter": True, "size": 16, "natural": 70, "reference": 200,
                 "hidden": False, "boxes": [[0, 0, 70, 20]], "styles": [PLAIN]}, **over)


def inked(*words, painted=200, legible=100):
    """words with the pixels word_ink would have counted."""
    return [dict(w, painted=w.get("painted", painted), legible=w.get("legible", legible))
            for w in words]


def problems(*words, **ink):
    return sitecheck.word_problems(inked(*words, **ink))


def block(x0, y0, x1, y1, colour=INK):
    return [(x, y, colour) for y in range(y0, y1) for x in range(x0, x1)]


def shot(marks=(), width=40, height=20, pixel=GROUND):
    return iso.png(width, height, pixel, marks)


def clip(x=0, y=0, width=40, height=20):
    return {"x": x, "y": y, "width": width, "height": height, "scale": 1}


def counted(words, *slices):
    """The words after word_ink over the slices, each (second, bare, inner,
    start); every slice must be readable."""
    words = [dict(w, painted=0, legible=0) for w in words]
    for args in slices:
        problem = sitecheck.word_ink(*args, words)
        assert problem is None, problem
    return words


def hits(tools, **kwargs):
    """(the regions counted, the findings, the tally) of reflow_hits."""
    findings, tally = sitecheck.Findings(), sitecheck.word_tally()
    count = sitecheck.reflow_hits(tools, "s", findings, "w", tally=tally, **kwargs)
    return count, findings.items, tally


# A word drawn at x 5 to 30, y 3 of iso.SHOWN, the slice every scenario shows.
SHOWN_WORD = word("What", natural=25, reference=25, boxes=[[5, 1, 30, 9]])


class Measure(unittest.TestCase):
    def test_empty_and_single(self):
        self.assertEqual(sitecheck.word_problems([]), [])
        for words, want in (([], 0), ([SHOWN_WORD], 1)):
            with self.subTest(words=want):
                count, items, tally = hits(iso.FakeTools(words={"words": words}))
                self.assertEqual((count, items), (1, []))
                self.assertEqual(tally["words"], want)
        self.assertEqual(problems(word()), [])

    def test_bounds_inclusive(self):
        for name, at, below, text in (
                ("size", dict(size=13), dict(size=12.99), "smaller than 13 CSS px"),
                ("spacing", dict(natural=100, boxes=[[0, 0, 90, 20]]),
                 dict(natural=100, boxes=[[0, 0, 89.99, 20]]), "narrower than 0.9"),
                ("ink", dict(painted=146), dict(painted=145), "less than 0.73"),
                ("contrast", dict(legible=1), dict(legible=0), "4.5:1")):
            with self.subTest(kind=name):
                self.assertEqual(problems(word(**at)), [])
                got = problems(word(**below))
                self.assertEqual(len(got), 1, got)
                self.assertIn(text, got[0])
                self.assertTrue(got[0].startswith("1 of 1 word(s) "), got[0])
        # Two lines of 20 px words whose boxes lie 16 px apart: 0.8 of it.
        first = word(size=20)
        self.assertEqual(problems(first, word("run", size=20, boxes=[[0, 16, 70, 36]])), [])
        got = problems(first, word("run", size=20, boxes=[[0, 15.99, 70, 35.99]]))
        self.assertEqual(len(got), 1, got)
        self.assertIn("2 of 2 word(s) lie on another word", got[0])

    def test_contrast_bound_inclusive(self):
        hi, lo = (sitecheck.rgb_luminance(*c) for c in (GROUND, INK))
        ratio = (hi + 0.05) / (lo + 0.05)
        args = (shot(block(5, 3, 30, 4)), shot(), clip(), 0)
        for bound, want in ((ratio, 25), (math.nextafter(ratio, 99), 0)):
            with self.subTest(bound=bound), \
                    mock.patch.object(sitecheck, "REFLOW_TEXT_CONTRAST", bound):
                self.assertEqual(counted([SHOWN_WORD], args)[0]["legible"], want)

    def test_paint_tolerance_exclusive(self):
        # 8 off the ground is raster noise, 9 is ink, as everywhere else.
        for by, want in ((8, 0), (9, 25)):
            with self.subTest(by=by):
                marks = block(5, 3, 30, 4, (GROUND[0] - by, *GROUND[1:]))
                got = counted([SHOWN_WORD], (shot(marks), shot(), clip(), 0))[0]
                self.assertEqual((got["painted"], got["legible"]), (want, 0))

    def test_first_kind_that_applies(self):
        # One word, every defect: the size is named, then the box, and so on.
        whole = dict(size=12, boxes=[], natural=100, painted=0, legible=0)
        for fix, text in ((dict(), "smaller than"), (dict(size=13), "have no box"),
                          (dict(boxes=[[0, 0, 50, 20]]), "narrower"),
                          (dict(boxes=[[0, 0, 100, 20]]), "less than 0.73"),
                          (dict(painted=200), "4.5:1")):
            whole.update(fix)
            with self.subTest(text=text):
                got = problems(word(**whole))
                self.assertEqual(len(got), 1, got)
                self.assertIn(text, got[0])

    def test_one_finding_per_kind(self):
        many = [word(f"word{i}", size=9, boxes=[[0, 100 * i, 70, 100 * i + 20]])
                for i in range(12)]
        got = problems(*many, word("gone", boxes=[]))
        self.assertEqual(len(got), 2, got)
        self.assertTrue(got[0].startswith("12 of 13 word(s) are set smaller"), got[0])
        self.assertIn("'word9'", got[0])
        self.assertNotIn("'word10'", got[0])
        self.assertIn(" and 2 more", got[0])
        self.assertTrue(got[1].startswith("1 of 13 word(s) have no box"), got[1])

    def test_wrapped_word(self):
        # One word on two lines: 40 + 35 of its 75 px, ink on both lines.
        wrapped = word("example-front-company", natural=75, reference=50,
                       boxes=[[0, 0, 40, 8], [0, 8, 35, 16]])
        marks = block(0, 2, 20, 3) + block(0, 10, 20, 11)
        got = counted([wrapped], (shot(marks), shot(), clip(), 0))
        self.assertEqual((got[0]["painted"], got[0]["legible"]), (40, 40))
        self.assertEqual(sitecheck.word_problems(got), [])
        # Its own boxes never lie on each other, however close.
        self.assertEqual(problems(dict(wrapped, boxes=[[0, 0, 40, 8], [0, 1, 40, 9]])), [])

    def test_slice_rows_once(self):
        # Two slices of a region 1000 px high, y 0 to 640 and 360 to 1000. A
        # word across the end of the first, one wholly in both, one in the
        # second alone; every pixel of their boxes is ink.
        first, second = clip(0, 0, 40, 640), clip(0, 360, 40, 640)
        words = [word("across", boxes=[[0, 635, 10, 655]]),
                 word("both", boxes=[[10, 400, 20, 420]]),
                 word("second", boxes=[[20, 700, 30, 720]])]
        full, bare = shot(height=640, pixel=INK), shot(height=640)
        got = counted(words, (full, bare, first, 0), (full, bare, second, 640))
        self.assertEqual([w["painted"] for w in got], [150, 150, 150])
        # reflow_hits hands the first row no slice has counted yet.
        starts = []
        shots = [iso.SHOWN, iso.SHOWN, shot(pixel=iso.BLACK), shot(pixel=iso.WHITE),
                 iso.STRIPES, iso.SHOWN, shot(), iso.SHOWN]
        tools = iso.FakeTools(shots=shots * 2, region={"height": 1000},
                              words={"words": [word(boxes=[[0, 0, 70, 20]], reference=1)]},
                              extras={k: {"view": [0, 0, 320, 1000]}
                                      for k in ("freeze", "isolate", "unisolate")})

        def ink(second, bare, inner, start, words):
            starts.append((inner["y"], inner["height"], start))
            words[0].update(painted=9, legible=9)

        with mock.patch.object(sitecheck, "word_ink", ink):
            _, items, tally = hits(tools)
        self.assertEqual(items, [])
        self.assertEqual(starts, [(0, 640, 0), (360, 640, 640)])
        self.assertEqual(tally["words"], 1)

    def test_fractional_top_reads_every_row(self):
        # A region from y 0.4 to 1500.4, more than two viewports of 640 high:
        # its slices start at a fraction, and every whole row of it is read
        # by the captures the pixel comparisons use, and counted for its
        # words exactly once.
        for top, height in ((0.4, 1500), (0.4, 1280), (0.5, 640.3), (0.4, 639.5),
                            (0, 1500), (0.984375, 2000.03125)):
            with self.subTest(top=top, height=height):
                counts, shots = [], [iso.SHOWN, iso.SHOWN, shot(pixel=iso.BLACK),
                                     shot(pixel=iso.WHITE), iso.STRIPES, iso.SHOWN, shot(),
                                     iso.SHOWN]
                slices = math.ceil(height / 640)
                view = {"view": [0, 0, 320, 4000]}
                tools = iso.FakeTools(
                    shots=shots * slices, region={"top": top, "height": height},
                    words={"words": [word(reference=1)]},
                    extras={k: view for k in ("freeze", "isolate", "unisolate")})

                def ink(second, bare, inner, start, words):
                    counts.append((inner["y"], inner["height"], start))
                    words[0].update(painted=9, legible=9)

                with mock.patch.object(sitecheck, "word_ink", ink):
                    _, items, tally = hits(tools)
                self.assertEqual((items, tally["words"], len(counts)), ([], 1, slices))
                rows = list(range(math.ceil(top), math.floor(top + height)))
                captured = {y for y0, high, _ in counts for y in range(y0, y0 + high)}
                self.assertEqual(sorted(captured), rows)
                # word_ink counts from the first row not counted yet.
                read = [y for y0, high, start in counts for y in range(start, y0 + high)]
                self.assertEqual(read, rows)
                # No slice is higher than the viewport it is captured in.
                self.assertLessEqual(max(high for _, high, _ in counts), 640)
                # The pair of captures the pixel occlusion check compares
                # reads the same rows without the word step (records mode).
                alone = iso.FakeTools(
                    shots=[iso.SHOWN, iso.SHOWN, shot(pixel=iso.BLACK), shot(pixel=iso.WHITE),
                           iso.STRIPES, iso.SHOWN, shot(), iso.SHOWN] * slices,
                    region={"top": top, "height": height},
                    extras={k: view for k in ("freeze", "isolate", "unisolate")})
                self.assertEqual(hits(alone, words=False)[1], [])
                self.assertEqual(len(alone.clips), 8 * slices)
                for shown in (0, 1):
                    self.assertEqual([(c["y"], c["height"]) for c in alone.clips[shown::8]],
                                     [(y0, high) for y0, high, _ in counts])

    def test_overlap_geometry(self):
        def laid(text, *box, **over):
            return word(text, natural=box[2] - box[0], boxes=[list(box)], **over)

        base = word("one")
        for name, box, lies in (
                ("equal", [0, 0, 70, 20], True),
                ("touching", [70, 0, 140, 20], False),
                ("one shared px", [69, 0, 140, 20], False),
                ("over one shared px", [68.9, 0, 140, 20], True),
                ("next line, normal", [0, 19.2, 70, 39.2], False),
                ("next line, tight", [0, 8, 70, 28], True),
                ("inside", [10, 5, 30, 15], True),
                ("far below", [0, 200, 70, 220], False)):
            for words in ((base, laid("two", *box)), (laid("two", *box), base)):
                with self.subTest(name=name, first=words[0]["text"]):
                    got = problems(*words)
                    self.assertEqual(len(got), int(lies), got)
                    if lies:
                        self.assertIn("2 of 2 word(s) lie on another word", got[0])
                        self.assertIn("'one'", got[0])
                        self.assertIn("'two'", got[0])
        # Every line of a paragraph on one: a chain names each word once.
        got = problems(*(word(f"w{i}", boxes=[[0, i, 70, 20 + i]]) for i in range(4)))
        self.assertEqual(len(got), 1, got)
        self.assertIn("4 of 4 word(s)", got[0])
        # A long box above ends below words that already ended: still found.
        got = problems(laid("tall", 0, 0, 70, 60, size=40), laid("x", 80, 5, 90, 20, size=13),
                       laid("low", 0, 30, 70, 50))
        self.assertEqual(len(got), 1, got)
        self.assertIn("2 of 3 word(s)", got[0])

    def test_symbols(self):
        # Ink applies to punctuation; 4.5:1 is asked of letters and digits.
        for text in ("·", ",", "."):
            with self.subTest(text=text):
                dot = word(text, letter=False, natural=5, reference=7,
                           boxes=[[0, 0, 5, 20]])
                self.assertEqual(problems(dot, painted=7, legible=0), [])
                got = problems(dot, painted=0, legible=0)
                self.assertEqual(len(got), 1, got)
                self.assertIn("0.5 for punctuation alone", got[0])
                self.assertIn("(0 of 7 pixels)", got[0])
        self.assertIn("/[\\p{L}\\p{N}]/u", sitecheck.REFLOW_WORDS_SCRIPT)

    def test_ink_bounds(self):
        # Each bound at its value and one pixel below it. A word with a letter
        # or digit has the high one; the smallest full stop of the real pages
        # has 3 pixels and may lose one of them.
        for letter, reference, least in (
                (True, 100, 73), (True, 700, 511), (True, 67, 49),
                (False, 100, 50), (False, 4, 2), (False, 3, 2), (False, 7, 4)):
            with self.subTest(letter=letter, reference=reference, least=least):
                one = word("it" if letter else ",", letter=letter, reference=reference)
                legible = int(letter)
                self.assertEqual(problems(one, painted=least, legible=legible), [])
                got = problems(one, painted=least - 1, legible=legible)
                self.assertEqual(len(got), 1, got)
                self.assertIn("paint less than", got[0])
        # What a line cut to .75em or .9em leaves of a word (0.602 and 0.686
        # at most in CI) is enough for a comma only.
        for painted in (602, 686):
            with self.subTest(painted=painted):
                self.assertEqual(len(problems(word(reference=1000), painted=painted)), 1)
                self.assertEqual(problems(word(",", letter=False, reference=1000),
                                          painted=painted), [])

    def test_band_excludes_underline(self):
        # A link 40 px high: an underline from y 32 on, its glyphs covered.
        link = word("before", reference=60, natural=40, boxes=[[0, 0, 40, 40]])
        images = shot(block(0, 32, 40, 34), height=40), shot(height=40)
        got = counted([link], (*images, clip(height=40), 0))
        self.assertEqual((got[0]["painted"], got[0]["legible"]), (0, 0))
        self.assertIn("less than 0.73", sitecheck.word_problems(got)[0])
        # The last row of the band counts, the next one does not.
        for y, want in ((29, 40), (30, 0)):
            with self.subTest(y=y):
                got = counted([link], (shot(block(0, y, 40, y + 1), height=40), images[1],
                                       clip(height=40), 0))
                self.assertEqual(got[0]["painted"], want)
        # The page and the reference read the same band.
        self.assertIn("Math.ceil(dy + h * " + str(sitecheck.REFLOW_WORD_BAND) + ")",
                      sitecheck.REFLOW_WORDS_SCRIPT)

    def test_unreadable_fails_closed(self):
        for name, over in (("reference 0", dict(reference=0)), ("no font", dict(natural=None)),
                           ("no reference", dict(reference=None)),
                           ("width 0", dict(natural=0)), ("no size", dict(size=None))):
            with self.subTest(name=name):
                got = problems(word(**over))
                self.assertEqual(len(got), 1, got)
                self.assertIn("could not be measured", got[0])
        for name, answer in (
                ("nothing", None), ("no list", {}), ("a text", {"words": "install"}),
                ("broken", {"broken": "the region is gone"}),
                ("broken with words", {"broken": "the region is gone", "words": []}),
                ("no word", {"words": ["install"]}),
                ("a field missing", {"words": [{"text": "install"}]}),
                ("size a text", {"words": [word(size="16px")]}),
                ("size a bool", {"words": [word(size=True)]}),
                ("a box of three", {"words": [word(boxes=[[0, 0, 70]])]}),
                ("a box of texts", {"words": [word(boxes=[[0, 0, "70", 20]])]}),
                ("hidden no bool", {"words": [word(hidden=None)]})):
            with self.subTest(name=name):
                tools = iso.FakeTools(words=answer)
                _, items, tally = hits(tools)
                self.assertEqual(len(items), 1, items)
                self.assertIn("(words) a pinned line ('p[.]lead')", items[0])
                self.assertIn("so its words are not checked", items[0])
                self.assertEqual(tally["words"], 0)
        # Images that cannot be compared: a finding, and no verdict.
        clear = iso.encode([bytes([*GROUND, 0xFE]) * 40] * 20, 40, 4)
        opaque = iso.encode([bytes([*GROUND, 0xFF]) * 40] * 20, 40, 4)
        for name, images, text in (
                ("size", (shot(), shot(width=39)), "differ in size"),
                ("channels", (shot(), opaque), "differ in size"),
                ("alpha", (opaque, clear), "not opaque"),
                ("alpha of the first", (clear, opaque), "not opaque")):
            with self.subTest(name=name):
                words = inked(SHOWN_WORD, painted=0, legible=0)
                self.assertIn(text, sitecheck.word_ink(*images, clip(), 0, words))
                tools = iso.FakeTools(shots=[images[0], images[0], shot(pixel=iso.BLACK),
                                             shot(pixel=iso.WHITE), iso.STRIPES, iso.SHOWN,
                                             shot(), iso.SHOWN],
                                      words={"words": [SHOWN_WORD]}, bare=images[1])
                _, items, tally = hits(tools)
                self.assertEqual(len(items), 1, items)
                self.assertIn("(words) a pinned line ('p[.]lead')", items[0])
                self.assertIn(text, items[0])
                self.assertEqual(tally["words"], 0)

    def test_hidden_needs_no_box(self):
        def listed(**over):
            return sitecheck.region_words({"words": [word(**over)]})

        # The honeypot's label, a Copy button with scripting off.
        self.assertEqual(listed(hidden=True, boxes=[]), ([], None))
        # hidden, but laid out: measured as every other word.
        for boxes in ([[0, 0, 70, 20]], [[0, 0, 0, 20]]):
            with self.subTest(boxes=boxes):
                words, problem = listed(hidden=True, boxes=boxes, size=9)
                self.assertIsNone(problem)
                self.assertEqual(len(words), 1)
                self.assertIn("smaller than", sitecheck.word_problems(words)[0])
        # display:none without the attribute, and boxes without an area.
        for boxes in ([], [[0, 0, 0, 20]], [[0, 5, 70, 5]]):
            with self.subTest(boxes=boxes):
                words, _ = listed(boxes=boxes)
                self.assertIn("1 of 1 word(s) have no box", sitecheck.word_problems(words)[0])

    def test_box_clipped(self):
        full, bare = shot(pixel=INK), shot()
        for box, want in (([-10, -8, 10, 8], 40), ([30, 14, 60, 30], 60),
                          ([-50, 0, -20, 8], 0), ([0, 40, 40, 60], 0),
                          ([-10, -10, 90, 90], 800)):
            with self.subTest(box=box):
                got = counted([word(boxes=[box])], (full, bare, clip(), 0))
                self.assertEqual(got[0]["painted"], want)
        # The slice's own origin: page x 100, y 200 is its first pixel.
        got = counted([word(boxes=[[95, 195, 105, 211]])], (full, bare, clip(100, 200), 200))
        self.assertEqual(got[0]["painted"], 35)

    def test_fractions_are_read(self):
        # Chrome's boxes, widths and sizes are fractions.
        given = word(size=15.2, natural=69.5, boxes=[[0.5, 1.25, 70.25, 21.5]])
        words, problem = sitecheck.region_words({"words": [given]})
        self.assertIsNone(problem)
        self.assertEqual(words, [dict(given, painted=0, legible=0)])

    def test_fractional_box(self):
        # A pixel the box only partly covers holds its antialiased edge.
        got = counted([word(boxes=[[1.6, 2.4, 9.2, 10.4]])],
                      (shot(pixel=INK), shot(), clip(), 0))
        self.assertEqual(got[0]["painted"], 9 * 7)

    def test_rgba_captures(self):
        rows = [bytes([*(INK if y == 3 else GROUND), 255]) * 40 for y in range(20)]
        bare = iso.encode([bytes([*GROUND, 255]) * 40] * 20, 40, 4)
        got = counted([SHOWN_WORD], (iso.encode(rows, 40, 4), bare, clip(), 0))
        self.assertEqual((got[0]["painted"], got[0]["legible"]), (25, 25))


class Plumbing(unittest.TestCase):
    """reflow_hits: when the step runs, what blocks it, and what it names."""

    def test_finding_names_region_and_word(self):
        # Nothing painted between the two captures of the hidden state.
        tools = iso.FakeTools(words={"words": [SHOWN_WORD]}, bare=iso.SHOWN)
        _, items, tally = hits(tools)
        self.assertEqual(items, [
            "FAIL: w: (words) a pinned line ('p[.]lead'): 1 of 1 word(s) paint less than 0.73 "
            "of their ink (0.5 for punctuation alone), so something in the region covers, "
            "cuts or hides them: 'What' "
            "(0 of 25 pixels)"])
        self.assertEqual(tally["words"], 1)
        self.assertGreaterEqual(tally["seconds"], 0)

    def test_ink_capture_after_the_second(self):
        tools = iso.FakeTools(words={"words": [SHOWN_WORD]})
        modes, send = [], tools.send

        def spy(method, params=None, session=None, budget=None):
            found = re.search(r'var mode = "(\w+)"', (params or {}).get("expression", ""))
            if found:
                modes.append(found.group(1))
            elif method == iso.SHOT:
                modes.append("shot")
            return send(method, params, session, budget)

        tools.send = spy
        self.assertEqual(hits(tools)[1], [])
        self.assertEqual(modes, ["scroll", "freeze", "shot", "isolate", "shot", "ink", "shot",
                                 "blank", "shot", "blank", "shot", "blank", "shot",
                                 "unisolate", "shot", "hide", "shot", "restore", "shot",
                                 "read"])
        # The three captures of the hidden state share one clip.
        self.assertEqual(tools.clips[1], tools.clips[2])

    def test_blocked_slice_has_no_verdict(self):
        bad = {"words": [SHOWN_WORD]}
        for name, extras, text in (
                ("ink sheet", {"ink": {"rules": 0}}, "makes the text of"),
                ("ink sheet unread", {"ink": {"rules": None}}, "makes the text of"),
                ("animation", {"freeze": {"running": ["CSSAnimation of h1"]}}, "(animation)"),
                ("blank", {"blank": [{"rules": 2}, {"rules": 2}, {"rules": 1}]},
                 "hides every element"),
                ("restore", {"unisolate": {"moved": True}}, "moved when everything"),
                ("broken isolate", {"isolate": {"broken": "the region is gone"}},
                 "cannot be hidden")):
            with self.subTest(name=name):
                tools = iso.FakeTools(extras, words=bad, bare=iso.SHOWN)
                _, items, tally = hits(tools)
                self.assertEqual(len(items), 1, items)
                self.assertIn(text, items[0])
                self.assertNotIn("(words) a pinned", items[0])
                self.assertEqual(tally["words"], 0)
        # The ink sheet's finding blocks the pixel comparison too.
        shots = iso.differing_shots()
        _, items, _ = hits(iso.FakeTools({"ink": {"rules": 2}}, shots=shots, words=bad))
        self.assertEqual(len(items), 1, items)
        self.assertIn("holds '2' rules, not 1", items[0])
        # One of two slices refused: no verdict on half a region.
        clean = [iso.SHOWN, iso.SHOWN, shot(pixel=iso.BLACK), shot(pixel=iso.WHITE),
                 iso.STRIPES, iso.SHOWN, shot(), iso.SHOWN]
        tools = iso.FakeTools(shots=clean * 2, region={"height": 1000}, words=bad,
                              bare=iso.SHOWN)
        _, items, tally = hits(tools)
        self.assertEqual(len(items), 3, items)
        for item in items:
            self.assertIn("outside the visual viewport", item)
        self.assertEqual(tally["words"], 0)
        # A page too wide is not captured, so its words are not listed.
        tools = iso.FakeTools(page_width=705, words=bad, bare=iso.SHOWN)
        count, items, tally = hits(tools)
        self.assertEqual((count, len(items), tally["words"]), (0, 1, 0), items)
        self.assertIn("(1) the page is 705", items[0])
        self.assertNotIn("words", tools.calls)

    def test_broken_isolate_stops_the_ink_step(self):
        # The page has no path to the region then, so it can adopt no ink
        # sheet (FakeTools answers as the page does): the one finding stands.
        tools = iso.FakeTools({"isolate": {"broken": "the region is gone"}},
                              words={"words": [SHOWN_WORD]}, bare=iso.SHOWN)
        _, items, tally = hits(tools)
        self.assertEqual(len(items), 1, items)
        self.assertIn("cannot be hidden", items[0])
        self.assertNotIn("ink", tools.modes)
        self.assertEqual(tally["words"], 0)
        tools = iso.FakeTools(words={"words": [SHOWN_WORD]})
        hits(tools)
        self.assertIn("ink", tools.modes)

    def test_names_defanged(self):
        # Zero-width and look-alike characters, markup, a live-looking domain.
        texts = ("http://evil.example/x", "ev\u200bil\uff0eexample", "<img", "a\u202eb")
        got = problems(*(word(t, size=9, boxes=[[0, 100 * i, 70, 100 * i + 20]])
                         for i, t in enumerate(texts)))
        self.assertEqual(len(got), 1, got)
        for text in texts:
            self.assertIn(sitecheck.show(text, 40), got[0])
        for live in ("http://", "evil.example", "\uff0e", "\u202e", "\u200b"):
            self.assertNotIn(live, got[0])
        # A long word is cut.
        got = problems(word("a" * 500, size=9))
        self.assertIn("'" + "a" * 40 + "...'", got[0])

    def test_records_mode_without_words(self):
        # The step off: no list, no ink sheet, no ninth capture, no count.
        tools = iso.FakeTools(words={"words": [SHOWN_WORD]}, bare=iso.SHOWN)
        count, items, tally = hits(tools, words=False)
        self.assertEqual((count, items, tally["words"]), (1, [], 0))
        self.assertEqual(tools.calls.count(iso.SHOT), 8)
        self.assertNotIn("words", tools.calls)
        # region_checks hands it to the page's regions and to the sections.
        for words in (True, False):
            seen, tally = [], sitecheck.word_tally()

            def spy(*args, revealed=None, words=True, tally=None, outside=False):
                seen.append((revealed, words, tally))
                return 1

            with mock.patch.object(sitecheck, "reflow_hits", spy), \
                    mock.patch.object(sitecheck, "reflow_value", lambda *a, **k: {}), \
                    mock.patch.object(sitecheck, "reflow_honeypots", lambda *a, **k: 0):
                sitecheck.region_checks(None, "s", sitecheck.Findings(), lambda *a: None,
                                        "cell", 0, 0, True, words, tally)
            self.assertEqual([entry[0] for entry in seen],
                             [None, *(sid for sid, _ in sitecheck.SEARCH_SECTIONS)])
            for _, got, where in seen:
                self.assertIs(got, words)
                self.assertIs(where, tally)
        # cmd_reflow and search_case hand it to every caller of the step,
        # and only records mode's flag turns it off.
        for function, callees in (
                (sitecheck.cmd_reflow, {"reflow_hits": 1, "revealed_section_hits": 1,
                                        "region_checks": 1, "search_case": 1}),
                (sitecheck.search_case, {"reflow_hits": 1})):
            tree = ast.parse(textwrap.dedent(inspect.getsource(function)))
            calls = [item for item in ast.walk(tree) if isinstance(item, ast.Call)
                     and isinstance(item.func, ast.Name) and item.func.id in callees]
            found = {}
            for call in calls:
                found[call.func.id] = found.get(call.func.id, 0) + 1
                given = [ast.unparse(a) for a in call.args] + [
                    f"{k.arg}={ast.unparse(k.value)}" for k in call.keywords]
                # What follows them is Replikanti/interviewscam#80's.
                given = [a for a in given if a not in ("outside", "entries",
                                                       "outside=outside")]
                self.assertTrue(given[-2:] in (["words", "tally"],
                                               ["words=words", "tally=tally"]), given)
            self.assertEqual(found, callees)
        self.assertIn("words = not args.wide_region_cells",
                      inspect.getsource(sitecheck.cmd_reflow))

    def test_summary(self):
        self.assertEqual(sitecheck.region_words_summary({"words": 16849}, True),
                         "region words: 16849")
        self.assertEqual(sitecheck.region_words_summary({"words": 0}, False),
                         "region words: not run (--wide-region-cells)")


class Drawing(unittest.TestCase):
    """The styles whose paint takes the glyph fill colour and so counts as
    ink of the word (review run 1 of interviewscam-site#69)."""

    KIND = "carry a drawing in the colour of their letters"

    def drawn(self, *styles, **over):
        return problems(word(styles=list(styles), **over))

    def test_site_styles_pass(self):
        # No drawing, the underline of the tokens on the word or around it,
        # and a separator or marker no larger than the word.
        for styles in ([PLAIN], [UNDERLINE], [PLAIN, UNDERLINE], [PLAIN, style(size=16)],
                       [PLAIN, style(size=9.5)],
                       # Without a line its form, thickness and offset draw nothing.
                       [style(form="wavy", thickness="20px", offset="-9px")]):
            with self.subTest(styles=styles):
                self.assertEqual(self.drawn(*styles), [])

    def test_each_form_fails(self):
        for name, bad, said in (
                ("shadow", style(shadow="rgb(0, 0, 0) 1px 0px 0px"), "text-shadow"),
                ("line-through", dict(UNDERLINE, line="line-through"), "line-through"),
                ("overline", dict(UNDERLINE, line="overline"), "overline"),
                ("two lines", dict(UNDERLINE, line="underline line-through"),
                 "underline line-through"),
                ("form", dict(UNDERLINE, form="wavy"), "wavy"),
                ("thick", dict(UNDERLINE, thickness="20.8px"), "thickness"),
                ("auto thickness", dict(UNDERLINE, thickness="auto"), "thickness"),
                ("raised", dict(UNDERLINE, offset="-16px"), "offset"),
                ("auto offset", dict(UNDERLINE, offset="auto"), "offset"),
                ("large separator", style(size=16.5), "generated text or a marker of 16.5 CSS")):
            # Punctuation alone as well: a bar over a comma counts as its ink.
            for where, styles, over in (
                    ("own", [bad], {}), ("ancestor", [PLAIN, UNDERLINE, bad], {}),
                    ("own, no letter", [bad], {"text": ",", "letter": False})):
                with self.subTest(name=name, where=where):
                    got = self.drawn(*styles, **over)
                    self.assertEqual(len(got), 1, got)
                    self.assertIn(self.KIND, got[0])
                    self.assertIn(said, got[0])

    def test_ink_does_not_buy_it_back(self):
        # Many more pixels than the reference: the bar of the review.
        got = problems(word(styles=[dict(UNDERLINE, line="line-through", thickness="20.8px")]),
                       painted=720, legible=720)
        self.assertEqual(len(got), 1, got)
        self.assertIn(self.KIND, got[0])

    def test_styles_fail_closed(self):
        for styles in (None, [], {}, "none", [None], [{}], [style(shadow=None)],
                       [style(line=1)], [style(form=None)], [style(thickness=1)],
                       [style(offset=None)], [style(size="16px")], [style(size=True)],
                       [{k: v for k, v in PLAIN.items() if k != "size"}]):
            with self.subTest(styles=styles):
                words, problem = sitecheck.region_words({"words": [word(styles=styles)]})
                self.assertIsNone(words)
                self.assertIn("the page gave a word as", problem)

    def test_underline_from_tokens(self):
        # Read from data/tokens.toml of this tree, never a number in the code.
        self.assertEqual(sitecheck.word_underline(ROOT),
                         tuple(UNDERLINE[k] for k in ("line", "form", "thickness", "offset")))
        with tempfile.TemporaryDirectory() as made:
            root = Path(made)
            (root / "data").mkdir()
            tokens = root / "data" / "tokens.toml"
            tokens.write_text("[underline]\noffset = 4\nthickness = 1.5\n", encoding="utf-8")
            self.assertEqual(sitecheck.word_underline(root),
                             ("underline", "solid", "1.5px", "4px"))
        for text in (None, "[underline", "[underline]\noffset = 4\n",
                     "[underline]\noffset = 4\nthickness = true\n",
                     "underline = 3\n"):
            with self.subTest(text=text), tempfile.TemporaryDirectory() as made:
                root = Path(made)
                (root / "data").mkdir()
                if text is not None:
                    (root / "data" / "tokens.toml").write_text(text, encoding="utf-8")
                with self.assertRaises(sitecheck.UsageError):
                    sitecheck.word_underline(root)

    def test_script_reads_every_ancestor(self):
        words = sitecheck.REFLOW_WORDS_SCRIPT
        for name in ("textShadow", "textDecorationLine", "textDecorationStyle",
                     "textDecorationThickness", "textUnderlineOffset"):
            self.assertIn(f".{name}", words)
        for pseudo in ("::before", "::after", "::marker"):
            self.assertIn(f'"{pseudo}"', words)


class Numbers(unittest.TestCase):
    def test_constants_match_adr(self):
        adr = "\n".join(p.read_text(encoding="utf-8")
                        for p in sorted((ROOT / "docs" / "adr").glob("0003-*.md")))
        cells = [line.split("|")[1] for line in adr.splitlines() if line.lstrip().startswith("|")]
        for name, want in (("REFLOW_WORD_MIN_FONT", 13), ("REFLOW_WORD_MIN_WIDTH", 0.9),
                           ("REFLOW_WORD_MIN_INK", 0.73), ("REFLOW_SYMBOL_MIN_INK", 0.5),
                           ("REFLOW_WORD_MIN_PITCH", 0.8),
                           ("REFLOW_WORD_BAND", 0.75)):
            with self.subTest(name=name):
                self.assertEqual(getattr(sitecheck, name), want)
                rows = [cell for cell in cells if f"`{name}`" in cell]
                self.assertEqual(len(rows), 1, f"{name}: {len(rows)} Numbers rows name it")
                self.assertRegex(rows[0], rf"(?<![\d.,]){re.escape(str(want))}(?![\d,]|\.\d)")
        tokens = tomllib.loads((ROOT / "data" / "tokens.toml").read_text(encoding="utf-8"))
        self.assertEqual(sitecheck.REFLOW_WORD_MIN_FONT, min(
            v for v in tokens["type"].values() if isinstance(v, (int, float))))
        self.assertEqual(sitecheck.REFLOW_WORD_MIN_FONT, tokens["type"]["chip"])

    def test_scripts_hold_the_rule(self):
        # The ink sheet is case (7)'s ink probe, on the region and all in it.
        sheet = "".join(f"{name}:{value}!important;"
                        for name, value in sitecheck.REFLOW_INK_PROBE).rstrip(";")
        script = sitecheck.REFLOW_REGION_PAINT_SCRIPT
        for part in sheet.split(";"):
            self.assertIn(part, script)
        self.assertIn('ink.replaceSync(path + "," + path + " *{', script)
        # The reference counts what word_ink counts: over the tolerance and
        # in the same band of the box.
        words = sitecheck.REFLOW_WORDS_SCRIPT
        self.assertIn(f"canvas.height = Math.ceil(dy + h * {sitecheck.REFLOW_WORD_BAND});", words)
        self.assertIn(f"< {255 - sitecheck.REFLOW_PAINT_TOLERANCE}", words)
        self.assertNotIn("append", words)
        # It is drawn as the page draws the word: on an opaque canvas, which
        # takes the same antialiasing, and at the fraction of a pixel the
        # word's box starts at.
        self.assertIn("alpha: false", words)
        self.assertIn("pen.fillText(text, dx, dy + rise);", words)
        self.assertIn("var ink = reference(style.font, found[0], boxes[0]);", words)
        # No unit case runs the script, and the rows pass without these lines:
        # the fraction is read both ways, a reference is kept for its font,
        # word and fraction only, a font the canvas refuses gives none (it
        # would keep the font before it), and the word is black on white.
        flat = " ".join(words.split())
        for held in (
                "var dx = box ? box[0] - Math.floor(box[0]) : 0, "
                "dy = box ? box[1] - Math.floor(box[1]) : 0;",
                r'var key = [font, text, dx, dy].join("\n"), none = "1px monospace";',
                "if (known.has(key)) return known.get(key);",
                "known.set(key, out);",
                "pen.font = none; pen.font = font; if (font && pen.font !== none) {",
                'pen.fillStyle = "#ffffff"; pen.fillRect(0, 0, w, canvas.height); '
                'pen.fillStyle = "#000000"; pen.font = font; '
                "pen.fillText(text, dx, dy + rise);"):
            with self.subTest(held=held):
                self.assertIn(held, flat)


if __name__ == "__main__":
    unittest.main()
