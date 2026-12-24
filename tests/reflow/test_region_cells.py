"""The region checks in every cell (Replikanti/interviewscam#74, ADR-0003
part 6 amendment) in tools/sitecheck.py: region_cells and its constants, the
(shown) finding of reflow_hits, region_width_problem, the summary, and
png_rows_bulk, the decoder of the region captures; and records mode's two
wide cells (Replikanti/interviewscam#82, ADR-0007 part 1): the cell set, the
flag, the per-cell timing, and the stylesheet premises that leave the five
narrow cells nothing record-specific to add.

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

import ast
import base64
import contextlib
import importlib.util
import io
import inspect
import json
import random
import re
import struct
import sys
import tempfile
import textwrap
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
# The fake DevTools client of the isolation cases, for a call of reflow_hits
# that captures a region (Outside, Replikanti/interviewscam#80).
iso = load("test_isolation_for_cells", ROOT / "tests" / "reflow" / "test_isolation.py")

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
        adr = "\n".join(p.read_text(encoding="utf-8")
                        for p in sorted((ROOT / "docs" / "adr").glob("0003-*.md")))
        cells = [line.split("|")[1] for line in adr.splitlines() if line.lstrip().startswith("|")]
        for name, text in (("REFLOW_REGION_CELLS", "1280 x 800"),
                           ("REFLOW_REVEALED_ENTRIES", str(sitecheck.REFLOW_REVEALED_ENTRIES)),
                           ("region_png_rows", str(
                               sitecheck.region_png_rows.cache_parameters()["maxsize"]))):
            with self.subTest(name=name):
                rows = [cell for cell in cells if f"`{name}`" in cell]
                self.assertEqual(len(rows), 1, f"{name}: {len(rows)} Numbers rows name it")
                self.assertRegex(rows[0], rf"(?<![\d.,]){re.escape(text)}(?![\d,]|\.\d)")
        self.assertEqual(sitecheck.region_png_rows.cache_parameters()["maxsize"], 9)
        # The most the partial answer lists (Replikanti/interviewscam#80).
        self.assertEqual(sitecheck.REFLOW_REVEALED_ENTRIES, 5)
        self.assertEqual(sitecheck.REFLOW_REVEALED_ENTRIES, sitecheck.SEARCH_PARTIAL_CAP)

    def test_wide_region_cells_are_the_wide_viewport_in_both_states(self):
        # Records mode's cells (Replikanti/interviewscam#82): the wide end of
        # a record's text geometry in both script states, a subset of the
        # cells the public check runs.
        self.assertEqual(sitecheck.REFLOW_WIDE_REGION_CELLS, ((1280, 800, 0), (1280, 800, 2)))
        self.assertLessEqual(set(sitecheck.REFLOW_WIDE_REGION_CELLS),
                             set(sitecheck.REFLOW_REGION_CELLS[1:]))

    def test_records_cells_match_adr(self):
        adr = "\n".join(p.read_text(encoding="utf-8")
                        for p in sorted((ROOT / "docs" / "adr").glob("0007-*.md")))
        cells = [line.split("|")[1] for line in adr.splitlines() if line.lstrip().startswith("|")]
        rows = [cell for cell in cells if "`REFLOW_WIDE_REGION_CELLS`" in cell]
        self.assertEqual(len(rows), 1, f"{len(rows)} Numbers rows name REFLOW_WIDE_REGION_CELLS")
        self.assertRegex(rows[0], r"(?<![\d.,])1280 x 800(?![\d,]|\.\d)")

    def test_region_cell_script_reads_the_page_width(self):
        self.assertIn("page: document.documentElement.scrollWidth",
                      sitecheck.REFLOW_REGION_CELL_SCRIPT)

    def test_case_seven_cells_do_not_read_the_page_width(self):
        # Replikanti/interviewscam#79: case (7)'s cells evaluate the script
        # they evaluated before Replikanti/interviewscam#74, byte for byte;
        # a read of scrollWidth would force a layout between the load and
        # the Tab press of the path that issue measured.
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

    def test_page_width_script_only_before_region_captures(self):
        # The width before a capture is a third script. The one function that
        # captures regions evaluates it, and case (8) once on Home, before
        # its first query (Replikanti/interviewscam#77).
        self.assertEqual(sitecheck.REFLOW_PAGE_WIDTH_SCRIPT,
                         "\n(() => ({page: document.documentElement.scrollWidth,\n"
                         "         screen: screen.width}))()\n")
        users = [name for name, value in vars(sitecheck).items() if inspect.isfunction(value)
                 and "REFLOW_PAGE_WIDTH_SCRIPT" in inspect.getsource(value)]
        self.assertEqual(users, ["reflow_hits", "search_case"])
        for name in users:
            source = inspect.getsource(getattr(sitecheck, name))
            self.assertEqual(source.count("REFLOW_PAGE_WIDTH_SCRIPT"), 1, name)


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
    def run_cells(self, tools=None, errors=None, cells=None, timing=None, where=WHERE,
                  clock=None):
        """(findings, the checks' calls, the log, the count). cells and
        timing go to region_cells when given; clock maps a cell (width,
        height, scripting off) to the seconds its load takes on the fake
        monotonic clock."""
        tools = tools or StubTools()
        findings = sitecheck.Findings()
        calls = []
        now = [100.0]

        def load_page(url):
            self.assertEqual(url, URL)
            tools.log.append(("load", *tools.size, tools.off))
            now[0] += (clock or {}).get((*tools.size, tools.off), 0.0)
            return (errors or {}).get((*tools.size, tools.off))

        def checks(cell, state):
            tools.log.append(("checks", *tools.size, tools.off))
            calls.append((cell, state))

        given = {key: value for key, value in (("cells", cells), ("timing", timing))
                 if value is not None}
        with mock.patch.object(sitecheck.time, "monotonic", lambda: now[0]):
            count = sitecheck.region_cells(tools, "s", findings, load_page, URL, where,
                                           checks, **given)
        return texts(findings), calls, tools.log, count

    WANT = [(320, 640, 2), (341, 640, 0), (341, 640, 2), (385, 640, 0), (385, 640, 2),
            (1280, 800, 0), (1280, 800, 2)]
    WIDE = [(1280, 800, 0), (1280, 800, 2)]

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

    def sets(self):
        """(cells argument, the cells run, a cell to fail, the next cell) for
        the default set and records mode's (Replikanti/interviewscam#82)."""
        return ((None, self.WANT, (341, 640, 0), (341, 640)),
                (sitecheck.REFLOW_WIDE_REGION_CELLS, self.WIDE, (1280, 800, 0), (1280, 800)))

    def test_load_error_continues(self):
        for cells, want, (fw, fh, fs), after in self.sets():
            with self.subTest(cells=cells):
                items, calls, log, count = self.run_cells(
                    errors={(fw, fh, fs == 2): "net::ERR_FAILED"}, cells=cells)
                self.assertEqual(items, [f"{WHERE}: did not load at {fw} x {fh} CSS px "
                                         f"{S0}: net::ERR_FAILED"])
                self.assertEqual(count, len(want) - 1)
                self.assertEqual([cell for cell in want if cell != (fw, fh, fs)],
                                 [(*map(int, re.search(r"at (\d+) x (\d+)", c).groups()), s)
                                  for c, s in calls])
                # Nothing is read on a page that did not load.
                at = log.index(("load", fw, fh, False))
                self.assertEqual(log[at + 1], ("emulate", *after))

    def test_wide_page_is_a_finding_and_continues(self):
        for cells, want, (fw, fh, _), _ in self.sets():
            with self.subTest(cells=cells):
                items, calls, _, count = self.run_cells(StubTools(wide={fw: 2 * fw}),
                                                        cells=cells)
                self.assertEqual(len(items), 2, items)
                for item, state in zip(items, (S0, S2)):
                    self.assertTrue(item.startswith(
                        f"{WHERE} at {fw} x {fh} CSS px {state}: (1) the page is {2 * fw} CSS "
                        f"px wide at a {fw} px viewport"), item)
                self.assertEqual(count, len(want) - 2)
                self.assertNotIn(f"at {fw} ", " ".join(c for c, _ in calls))

    def test_width_read_before_the_proof(self):
        # A page wider than the viewport widens innerWidth under mobile
        # emulation, so a proof read first would end the run with exit 2.
        for cells, want, (fw, _, _), _ in self.sets():
            with self.subTest(cells=cells):
                items, _, _, count = self.run_cells(
                    StubTools(wide={fw: 2 * fw}, proof={fw: {"w": 2 * fw}}), cells=cells)
                self.assertEqual(len(items), 2, items)
                self.assertEqual(count, len(want) - 2)

    def test_proof_raises(self):
        for cells in (None, sitecheck.REFLOW_WIDE_REGION_CELLS):
            with self.subTest(cells=cells), self.assertRaises(sitecheck.UsageError) as raised:
                self.run_cells(StubTools(proof={1280: {"media": [True, False]}}), cells=cells)
            self.assertIn(f"reflow: the cell 1280 x 800 CSS px {S0} did not apply on {WHERE}: ",
                          str(raised.exception))
        with self.assertRaises(sitecheck.UsageError) as raised:
            self.run_cells(StubTools(proof={320: {"w": 300}}, wide={320: 300}))
        self.assertIn(f"reflow: the cell 320 x 640 CSS px {S2} did not apply on {WHERE}: the "
                      "viewport is 300 x 640", str(raised.exception))

    def test_selected_cells_only(self):
        # Records mode (Replikanti/interviewscam#82): the first cell is 1280
        # S0, not 320 S2, the second 1280 S2, and the base cell's state is
        # restored after it. The checks stub finds no region, as on a page
        # without one (the campaign pages): the cell loads and proves its
        # state, no finding.
        items, calls, log, count = self.run_cells(cells=sitecheck.REFLOW_WIDE_REGION_CELLS)
        self.assertEqual((items, count), ([], 2))
        want = []
        for width, height, state in self.WIDE:
            off = state == 2
            want += [("emulate", width, height), ("scripting off", off),
                     ("load", width, height, off), ("cell", width, height),
                     ("checks", width, height, off)]
        self.assertEqual(log, want + [("scripting off", False), ("emulate", 320, 640)])
        self.assertEqual(calls, [(f"{WHERE} at 1280 x 800 CSS px {S0}", 0),
                                 (f"{WHERE} at 1280 x 800 CSS px {S2}", 2)])

    def test_timing_per_cell(self):
        # Seconds per cell, load through checks, summed over the pages, with
        # the most a page took and that page, and the same over the record
        # pages alone (reports and campaigns, not their section pages); a
        # load error and a page too wide for the cell count too.
        timing = {}
        cells = sitecheck.REFLOW_WIDE_REGION_CELLS
        self.run_cells(cells=cells, timing=timing, where="public/a/index.html",
                       errors={(1280, 800, False): "net::ERR_FAILED"},
                       clock={(1280, 800, False): 1.5, (1280, 800, True): 2.25})
        self.run_cells(StubTools(wide={1280: 2560}), cells=cells, timing=timing,
                       where="public/reports/b/index.html",
                       clock={(1280, 800, False): 3.0, (1280, 800, True): 1.0})
        self.run_cells(cells=cells, timing=timing, where="public/campaigns/c/index.html",
                       clock={(1280, 800, False): 0.5, (1280, 800, True): 0.25})
        self.run_cells(cells=cells, timing=timing, where="public/reports/index.html",
                       clock={(1280, 800, False): 0.125, (1280, 800, True): 0.125})
        self.assertEqual(timing, {
            (1280, 800, 0): {"seconds": 5.125, "pages": 4, "most": 3.0,
                             "page": "public/reports/b/index.html",
                             "record_seconds": 3.5, "record_pages": 2, "record_most": 3.0,
                             "record_page": "public/reports/b/index.html"},
            (1280, 800, 2): {"seconds": 3.625, "pages": 4, "most": 2.25,
                             "page": "public/a/index.html",
                             "record_seconds": 1.25, "record_pages": 2, "record_most": 1.0,
                             "record_page": "public/reports/b/index.html"}})
        # Without a timing dict nothing is kept, and every cell of the
        # default set gets its own entry.
        timing = {}
        self.run_cells(timing=timing)
        self.assertEqual(list(timing), self.WANT)


class Summary(unittest.TestCase):
    def test_summary(self):
        self.assertEqual(
            sitecheck.region_cells_summary(84, 84, 140, 14),
            "region cells: 84 of 84 measured (320, 341 and 385 x 640 and 1280 x 800 CSS px, "
            f"{S0} and {S2}): regions 140, honeypots without a box 14")
        self.assertEqual(sitecheck.REFLOW_REGION_CELLS_NOT_RUN,
                         "region cells: not run (--no-region-cells)")

    def test_summary_of_the_wide_cells(self):
        # Records mode (Replikanti/interviewscam#82): the sizes and states of
        # the cells that ran, not of the module's whole set.
        wide = sitecheck.REFLOW_WIDE_REGION_CELLS
        self.assertEqual(
            sitecheck.region_cells_summary(2, 2, 17, 2, wide),
            "region cells: 2 of 2 measured (1280 x 800 CSS px, with the script running and "
            "with scripting off): regions 17, honeypots without a box 2")
        with mock.patch.object(sitecheck, "REFLOW_REGION_CELLS", ((320, 640, 0),)):
            self.assertIn("(1280 x 800 CSS px, with the script running and with scripting off)",
                          sitecheck.region_cells_summary(1, 2, 3, 4, wide))
        self.assertIn("(1280 x 800 CSS px, with scripting off)",
                      sitecheck.region_cells_summary(1, 1, 0, 0, wide[1:]))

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

        def hits(tools, session, findings, where, revealed=None, words=True, tally=None,
                 outside=False):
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


class Outside(unittest.TestCase):
    """The regions outside a revealed result section, and the entries its
    list holds (Replikanti/interviewscam#80)."""

    KINDS = sitecheck.REFLOW_HIT_KINDS
    ORIGIN = "http://127.0.0.1:9"

    def region(self, kind, index, **over):
        return dict({"kind": kind, "label": f"r{index}", "index": index, "controls": 0,
                     "misses": [], "over": [], "pseudo": [], "top": 0, "height": 0, "left": 0,
                     "width": 40, "content": False}, **over)

    def hits(self, regions, width=320, page=None, **kwargs):
        """(the count, the findings, the tally, the expressions) of one
        reflow_hits call on a page that answers with regions."""
        seen = []

        def value(tools, session, expression, where, what="a page script"):
            seen.append(expression)
            if "window.__iscRegions = regions" in expression:
                return regions
            if expression == sitecheck.REFLOW_PAGE_WIDTH_SCRIPT:
                return {"page": page or width, "screen": width}
            return {}

        findings, tally = sitecheck.Findings(), sitecheck.word_tally()
        with mock.patch.object(sitecheck, "reflow_value", value):
            count = sitecheck.reflow_hits(None, "s", findings, "w", tally=tally, **kwargs)
        return count, texts(findings), tally, seen

    def entries(self, items, seen=None, error=None, missing=False, listed=True):
        """revealed_entries on a tree whose /a-z/ holds items: (entries,
        findings, urls loaded). seen: what the browser answers instead."""
        urls = []

        def load_page(url):
            urls.append(url)
            return error

        cap = sitecheck.REFLOW_REVEALED_ENTRIES
        answer = {"entries": items[:cap] if seen is None else seen}
        with tempfile.TemporaryDirectory() as tmp:
            public = Path(tmp)
            if not missing:
                (public / "a-z").mkdir()
                name = "index-list" if listed else "renamed-list"
                (public / "a-z" / "index.html").write_text(
                    f"<!doctype html><html><body><ul class={name}>{''.join(items)}</ul>"
                    "</body></html>", encoding="utf-8")
            findings = sitecheck.Findings()
            with mock.patch.object(sitecheck, "reflow_value", lambda *a, **k: answer):
                got = sitecheck.revealed_entries(None, "s", findings, load_page, self.ORIGIN,
                                                 public)
        return got, texts(findings), urls

    @staticmethod
    def items(count):
        return [f"<li><a href=/reports/r{k}/>R {k}</a></li>" for k in range(count)]

    def test_revealed_outside_on_by_default(self):
        self.assertEqual(sitecheck.REFLOW_REVEALED_OUTSIDE, 1)

    def test_entries_empty(self):
        # The production tree lists no record; a tree without /a-z/ (a
        # fixture) is not loaded at all.
        self.assertEqual(self.entries([]), ([], [], [self.ORIGIN + "/a-z/"]))
        self.assertEqual(self.entries([], missing=True), ([], [], []))

    def test_entries_count(self):
        for count, want in ((1, 1), (5, 5), (6, 5)):
            with self.subTest(count=count):
                items = self.items(count)
                self.assertEqual(self.entries(items)[:2], (items[:want], []))
        # The script stops at the same bound and reads the first list.
        self.assertIn(f"0, {sitecheck.REFLOW_REVEALED_ENTRIES})",
                      sitecheck.REFLOW_REVEALED_ENTRIES_SCRIPT)
        self.assertIn('getElementsByClassName("index-list")[0]',
                      sitecheck.REFLOW_REVEALED_ENTRIES_SCRIPT)

    def test_entries_fail_closed(self):
        items = self.items(3)
        for name, kwargs, text in (
                ("load", {"error": "net::ERR_FAILED"}, "did not load: net::ERR_FAILED"),
                ("fewer", {"seen": items[:2]}, "the browser lists 2 entries, the file 3"),
                ("none", {"seen": []}, "the browser lists 0 entries, the file 3"),
                ("more", {"seen": items + items}, "the browser lists 6 entries, the file 3"),
                ("no list", {"seen": None, "listed": False}, "has no .index-list")):
            with self.subTest(case=name):
                got, found, _ = self.entries(items, **kwargs)
                self.assertEqual(got, [])
                self.assertEqual(len(found), 1, found)
                self.assertIn("public/a-z/index.html", found[0])
                self.assertIn(text, found[0])
        # An answer of another shape is no list either.
        for answer in (None, "x", [1]):
            with self.subTest(answer=answer):
                got, found, _ = self.entries(self.items(1), seen=answer or [])
                self.assertEqual((got, len(found)), ([], 1))

    def test_entries_escaped(self):
        hostile = ['<li title="a\'b">"q"</li>', "<li></script><!--</li>", "<li>\u2028\u2029</li>",
                   "<li>a\u200bb\ufeff</li>", "<li>100%(shown)s %d %</li>"]
        script = sitecheck.reflow_section_script("search-answer", hostile)
        line = next(x for x in script.splitlines() if x.strip().startswith("var entries = "))
        self.assertEqual(json.loads(line.strip()[len("var entries = "):-1]), hostile)
        self.assertTrue(script.isascii())
        # Not a character of them is in the script when nothing is listed.
        self.assertIn("var entries = [];", sitecheck.reflow_section_script("search-answer"))

    def test_section_script_empties_lists(self):
        # Every section's lists are emptied before the shown one is filled,
        # as clear in search.js does, also when none is shown.
        for shown in ("search-answer", None):
            script = sitecheck.reflow_section_script(shown, self.items(2))
            emptied = script.index("while (list.firstChild) list.removeChild(list.firstChild);")
            filled = script.index("if (id !== shown) return;")
            self.assertLess(emptied, filled)
            self.assertLess(filled, script.index("lists[0].appendChild(document.importNode("))
            for sid, _ in sitecheck.SEARCH_SECTIONS:
                self.assertIn(f'"{sid}"', script)

    def test_absent_section_keeps_outside(self):
        regions = [self.region(self.KINDS[0], 0), self.region(self.KINDS[5], 1),
                   {"kind": self.KINDS[4], "label": "section#search-none", "absent": True}]
        count, found, tally, seen = self.hits(regions, revealed="search-none", outside=True)
        self.assertEqual(count, 2)
        self.assertEqual(len(found), 1, found)
        self.assertIn("(shown) a revealed result section", found[0])
        self.assertIn("outside = true;", seen[0])

    def test_wide_revealed_page_once(self):
        # Wider than the viewport only when revealed: one finding for the
        # section and the regions outside it, nothing captured or counted.
        regions = [self.region(kind, k, height=30, content=True)
                   for k, kind in enumerate((self.KINDS[4], self.KINDS[0], self.KINDS[5]))]
        count, found, tally, _ = self.hits(regions, page=700, revealed="search-none",
                                           outside=True)
        self.assertEqual((count, len(found)), (0, 1), found)
        self.assertIn("(1) the page is 700 CSS px wide at a 320 px viewport", found[0])
        self.assertEqual(tally["outside"], {})

    def test_outside_excludes_results(self):
        # The section first, then every kind of the unrevealed state; a
        # region inside #search-results is the section's own.
        script = sitecheck.REFLOW_HIT_SCRIPT
        section = script.index("if (revealed) add(kinds[4], ")
        block = script.index("if (!revealed || outside) {")
        self.assertLess(section, block)
        rest = script[block:script.index("window.__iscRegions = regions")]
        for kind in (0, 1, 2, 3, 5, 6):
            self.assertIn(f"add(kinds[{kind}], ", rest)
        self.assertEqual(rest.count("!results.contains(el)"), 4)
        for revealed, outside, want in ((None, False, ("null", "false")),
                                        ("search-none", False, ('"search-none"', "false")),
                                        ("search-none", True, ('"search-none"', "true"))):
            _, _, _, seen = self.hits([], revealed=revealed, outside=outside)
            self.assertIn("revealed = %s, outside = %s;" % want, seen[0])

    def test_outside_counted_and_timed(self):
        # By viewport, the regions outside a revealed section alone.
        regions = [self.region(kind, k, height=30, width=0)
                   for k, kind in enumerate((self.KINDS[4], self.KINDS[0], self.KINDS[5]))]
        regions[0]["width"] = 40
        ticks = iter(range(100))
        with mock.patch.object(sitecheck.time, "monotonic", lambda: next(ticks)):
            tools = iso.FakeTools(screen=341, page_width=341)
            tools.regions = [dict(iso.REGION_ROW, kind=self.KINDS[4]), *regions[1:]]
            findings, tally = sitecheck.Findings(), sitecheck.word_tally()
            count = sitecheck.reflow_hits(tools, "s", findings, "w", revealed="search-none",
                                          words=False, tally=tally, outside=True)
        self.assertEqual((count, findings.items), (3, []))
        self.assertEqual(list(tally["outside"]), [341])
        self.assertEqual(tally["outside"][341][0], 2)
        self.assertGreater(tally["outside"][341][1], 0)
        # Nothing revealed: every region is the page's own.
        _, _, tally, _ = self.hits([regions[1]])
        self.assertEqual(tally["outside"], {})

    def test_records_mode_section_alone(self):
        # The regions outside and the entries reach every caller, and records
        # mode's flag leaves both out.
        for outside, entries in ((False, ()), (True, ("<li>x</li>",))):
            seen, scripts = [], []

            def spy(*args, revealed=None, words=True, tally=None, outside=False):
                seen.append((revealed, outside))
                return 1

            with mock.patch.object(sitecheck, "reflow_hits", spy), \
                    mock.patch.object(sitecheck, "reflow_value",
                                      lambda t, s, expression, *a, **k:
                                      scripts.append(expression) or {}), \
                    mock.patch.object(sitecheck, "reflow_honeypots", lambda *a, **k: 0):
                sitecheck.region_checks(None, "s", sitecheck.Findings(), lambda *a: None,
                                        "cell", 0, 0, True, True, None, outside, entries)
            ids = [sid for sid, _ in sitecheck.SEARCH_SECTIONS]
            self.assertEqual(seen, [(None, False), *((sid, outside) for sid in ids)])
            self.assertEqual(scripts, [sitecheck.reflow_section_script(sid, entries)
                                       for sid in ids]
                             + [sitecheck.reflow_section_script(None)])
        source = inspect.getsource(sitecheck.cmd_reflow)
        self.assertIn("outside = bool(REFLOW_REVEALED_OUTSIDE) and not args.wide_region_cells",
                      source)
        self.assertIn("if outside and not args.no_region_cells:", source)
        for function, callee, want in (
                (sitecheck.cmd_reflow, "revealed_section_hits", ["outside", "entries"]),
                (sitecheck.cmd_reflow, "region_checks", ["outside", "entries"]),
                (sitecheck.cmd_reflow, "search_case", ["outside"]),
                (sitecheck.search_case, "reflow_hits", ["outside=outside"])):
            with self.subTest(callee=callee):
                tree = ast.parse(textwrap.dedent(inspect.getsource(function)))
                calls = [item for item in ast.walk(tree) if isinstance(item, ast.Call)
                         and isinstance(item.func, ast.Name) and item.func.id == callee]
                self.assertEqual(len(calls), 1)
                given = [ast.unparse(a) for a in calls[0].args] + [
                    f"{k.arg}={ast.unparse(k.value)}" for k in calls[0].keywords]
                self.assertEqual(given[-len(want):], want)

    def test_one_entry_reveal(self):
        # An answer of one entry once more after the three sections, with the
        # regions outside; the list holds the first entry alone. Not when the
        # list already holds one entry or none (the production tree, records
        # mode), where it would be the same page again.
        ids = [sid for sid, _ in sitecheck.SEARCH_SECTIONS]
        for count, extra in ((5, True), (2, True), (1, False), (0, False)):
            with self.subTest(count=count):
                entries, seen, scripts = self.items(count), [], []

                def spy(*args, revealed=None, words=True, tally=None, outside=False):
                    seen.append((args[3], revealed, words, tally, outside))
                    return 4

                with mock.patch.object(sitecheck, "reflow_hits", spy), \
                        mock.patch.object(sitecheck, "reflow_value",
                                          lambda t, s, expression, *a, **k:
                                          scripts.append(expression) or {}):
                    got = sitecheck.revealed_section_hits(None, "s", None, "w", False, "t",
                                                          True, entries)
                want = [(f"w, #{sid} revealed", sid, False, "t", True) for sid in ids]
                shown = [sitecheck.reflow_section_script(sid, entries) for sid in ids]
                if extra:
                    want.append(("w, #search-answer revealed with one entry", "search-answer",
                                 False, "t", True))
                    shown.append(sitecheck.reflow_section_script("search-answer", entries[:1]))
                self.assertEqual(seen, want)
                self.assertEqual(scripts, [*shown, sitecheck.reflow_section_script(None)])
                self.assertEqual(got, 4 * len(want))

    def test_revealed_state_summary(self):
        tally = sitecheck.word_tally()
        tally["outside"] = {320: [9, 1.0], 1280: [9, 2.5], 412: [3, 0.75]}
        self.assertEqual(sitecheck.revealed_state_summary(tally, 5, True, False),
                         "revealed state: 21 regions outside the sections, 5 entries in each "
                         "list, #search-answer also with 1")
        for entries in (0, 1):
            self.assertEqual(sitecheck.revealed_state_summary(tally, entries, True, False),
                             f"revealed state: 21 regions outside the sections, {entries} "
                             "entries in each list")
        self.assertEqual(sitecheck.revealed_state_summary(tally, 0, False, True),
                         "revealed state: sections alone (--wide-region-cells)")
        self.assertEqual(sitecheck.revealed_state_summary(tally, 0, False, False),
                         "revealed state: sections alone (REFLOW_REVEALED_OUTSIDE is 0)")
        self.assertEqual(sitecheck.revealed_state_times(tally),
                         "reflow: revealed state: 320 x 640 1.0 s, 341 x 640 0.0 s, 385 x 640 "
                         "0.0 s, 1280 x 800 2.5 s, case (8) 0.8 s")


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
        # Replikanti/interviewscam#79 measured case (7) with this decoder;
        # joining the two is a change of its own.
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

    def test_wide_region_cells_flag(self):
        parse = sitecheck.build_parser().parse_args
        args = parse(["reflow", "--chrome", "c", "public"])
        self.assertIs(args.wide_region_cells, False)
        args = parse(["reflow", "--chrome", "c", "--wide-region-cells", "public"])
        self.assertIs(args.wide_region_cells, True)
        self.assertIs(args.no_region_cells, False)
        args = parse(["reflow", "--chrome", "c", "--no-region-cells", "public"])
        self.assertIs(args.wide_region_cells, False)

    def test_region_flags_exclusive(self):
        # Both: a usage error, exit 2 (argparse), in either order.
        for flags in (["--no-region-cells", "--wide-region-cells"],
                      ["--wide-region-cells", "--no-region-cells"]):
            with self.subTest(flags=flags):
                err = io.StringIO()
                with contextlib.redirect_stderr(err), \
                        self.assertRaises(SystemExit) as raised:
                    sitecheck.build_parser().parse_args(["reflow", "--chrome", "c", *flags,
                                                         "public"])
                self.assertEqual(raised.exception.code, 2)
                self.assertIn("not allowed with argument", err.getvalue())


# The pinned built stylesheet, the sheet every page loads
# (BUILT_STYLESHEET_SHA256), and what a re-pin that breaks a premise prints.
SHEET = (ROOT / "tests" / "fixtures" / "site" / "pass-built-pins" / "public" / "css"
         / f"site.min.{sitecheck.BUILT_STYLESHEET_SHA256['site']}.css")
REDECIDE = ("records mode runs the region checks in the base cell and the two wide cells "
            "only (REFLOW_WIDE_REGION_CELLS) because of this premise; re-decide its cells "
            "(ADR-0007 part 1, Replikanti/interviewscam#82)")
# Premise (a): the two media blocks, rule by rule as the minifier writes
# them ((enclosing preludes, prelude, declarations)), hold only header rules
# that shrink header boxes (gaps, font sizes, paddings, a min-height), so the
# content column has one rule set at every width.
MEDIA_RULES = (
    (("@media(max-width:24rem)",), ".header-row", ("column-gap:var(--space-x2)",)),
    (("@media(max-width:24rem)",), ".brand", ("font-size:var(--type-list)",)),
    (("@media(max-width:24rem)",), ".cta,.pill",
     ("min-height:2.5rem", "font-size:var(--type-label)")),
    (("@media(max-width:24rem)",), ".cta", ("padding:0 var(--space-x3)",)),
    (("@media(max-width:24rem)",), ".pill", ("padding:0 var(--space-x2)",)),
    ((), "@media(max-width:24rem)", ()),
    (("@media(max-width:21.25rem)",), ".brand", ("font-size:var(--type-label)",)),
    (("@media(max-width:21.25rem)",), ".cta",
     ("padding:0 var(--space-x2)", "font-size:var(--type-chip)")),
    (("@media(max-width:21.25rem)",), ".nav", ("gap:var(--space-x1)",)),
    (("@media(max-width:21.25rem)",), ".pill", ("padding:0 .375rem",)),
    ((), "@media(max-width:21.25rem)", ()),
)
# Premise (b): every percentage is one of today's widths, (selector,
# declaration); viewport units and every value function but var() and
# inset() are refused by `site` already (CSS state rules (c) and (d)).
PERCENT_DECLARATIONS = frozenset({
    (".visually-hidden", "clip-path:inset(50%)!important"),
    (".container", "width:100%"),
    (".search input", "width:100%"),
    (".intake input,.intake textarea", "width:100%"),
    (".intake .field-check .hint", "flex:1 1 100%"),
    (".index-meta", "flex-basis:100%"),
})
# Premise (c): a rule keyed on the hidden attribute only hides.
HIDDEN_KEY = re.compile(r"(?i)\[\s*hidden\b")
HIDDEN_DECLARATIONS = ("display:none!important",)
# Premise (d) (review run 1 of Replikanti/interviewscam-site#55, finding 1):
# nothing a main-content box paints or holds lands away from it at a reach
# the record's text decides. A paint detached from its box (a shadow pushed
# down by an offset, an outline-offset, an underline offset), a box pulled
# out of its flow slot (a negative value; the placed properties are pinned
# by `site`, SITE_PROPERTY_PLACES, Replikanti/interviewscam#75) or text
# overflowing a fixed main size (a height, a flex basis in a column) meets a
# region only in a window of widths the record's text sets, which can lie
# between the cells (the review's band met the Reports list at 385 only). So every declaration of a property that paints outside the box
# is today's, (selector, declaration), and so is every length token they
# read. Their reach is at most 5 CSS px past the box (the focus ring, 3 px
# wide at 2 px; the card shadow 1 px down with a 2 px blur; underlines 3 px
# under the baseline, up to 2 px thick), less than one line of text, so no
# record text lies between a paint and what it meets. No value is negative,
# and every fixed main size is today's.
PAINT_PROPERTIES = frozenset({"box-shadow", "text-shadow", "outline", "outline-offset",
                              "text-decoration", "text-decoration-thickness",
                              "text-underline-offset"})
PAINT_DECLARATIONS = frozenset({
    (".visually-hidden:focus,.visually-hidden:focus-visible", "text-shadow:none!important"),
    (".visually-hidden:focus,.visually-hidden:focus-visible",
     "text-decoration-thickness:var(--underline-thickness)!important"),
    (".visually-hidden:focus,.visually-hidden:focus-visible",
     "text-underline-offset:var(--underline-offset)!important"),
    (":focus-visible", "outline:var(--focus-outline-width)solid var(--color-primary)"),
    (":focus-visible", "outline-offset:var(--focus-outline-offset)"),
    ("main:focus", "outline:none"),
    ("a", "text-underline-offset:var(--underline-offset)"),
    ("a", "text-decoration-thickness:var(--underline-thickness)"),
    ("a:hover", "text-decoration-thickness:var(--underline-hover-thickness)"),
    (".brand", "text-decoration:none"),
    (".cta", "text-decoration:none"),
    (".pill", "text-decoration:none"),
    (".pill:hover", "text-decoration:underline"),
    (".pill[aria-current=page]", "text-decoration:underline"),
    (".pill[aria-current=page]", "text-decoration-thickness:var(--underline-hover-thickness)"),
    (".card", "box-shadow:0 var(--shadow-y)var(--shadow-blur)var(--color-shadow)"),
    (".copy", "text-decoration:underline"),
    (".copy", "text-underline-offset:var(--underline-offset)"),
    (".copy", "text-decoration-thickness:var(--underline-thickness)"),
    (".copy:hover", "text-decoration-thickness:var(--underline-hover-thickness)"),
})
# Every token PAINT_DECLARATIONS read but the colours, with its value in the
# top-level :root rule (the only place `site` lets a token be declared).
PAINT_TOKENS = {"--focus-outline-offset": "2px", "--focus-outline-width": "3px",
                "--shadow-blur": "2px", "--shadow-y": "1px",
                "--underline-hover-thickness": "2px", "--underline-offset": "3px",
                "--underline-thickness": "1px"}
TOKEN_USE = re.compile(r"var\(\s*(--[\w-]+)")
# A minus sign that starts a number, in any declaration, :root tokens included.
# A digit before it does not make it a name: Chrome reads `0-30rem` as the two
# values `0` and `-30rem`, and the pinned minify keeps that spelling.
NEGATIVE = re.compile(r"(?<![A-Za-z_-])-(?=[\d.])")
# Every fixed main size: a height, a flex basis (a height in a column) and the
# flex directions that make one. Today's are icons, tiles, the checkbox, the
# skip link and row items; none holds a record's text in a column.
SIZE_PROPERTIES = frozenset({"height", "flex", "flex-basis", "flex-direction"})
SIZE_DECLARATIONS = frozenset({
    (".visually-hidden", "height:1px!important"),
    (".visually-hidden:focus,.visually-hidden:focus-visible", "height:auto!important"),
    (".brand-tile", "flex:none"),
    (".brand-tile", "height:1.875rem"),
    (".brand-tile .icon", "height:1.125rem"),
    (".search-field", "flex:1 1 8rem"),
    (".search-icon .icon", "height:1.125rem"),
    (".button-primary", "flex:none"),
    (".column", "flex:1 1 17.5rem"),
    (".checklist", "flex-direction:column"),
    (".tile", "flex:none"),
    (".tile", "height:1.75rem"),
    (".tile .icon,.panel-icon .icon", "height:1.125rem"),
    (".panel-icon", "flex:none"),
    (".steps", "flex-direction:column"),
    (".intake .field-check input", "height:var(--target-min)"),
    (".intake .field-check label", "flex:1 1 10rem"),
    (".intake .field-check .hint", "flex:1 1 100%"),
    (".artifact-list", "flex-direction:column"),
    (".index-meta", "flex-basis:100%"),
})


def media_problems(css):
    got = tuple((rule.parents, rule.prelude, tuple(rule.declarations))
                for rule in sitecheck.css_rules(css)
                if rule.parents or rule.prelude.startswith("@"))
    return [] if got == MEDIA_RULES else [f"the at-rules and their rules are {got!r}"]


def percent_problems(css):
    return [f"{rule.prelude}{{{declaration}}}" for rule in sitecheck.css_rules(css)
            for declaration in rule.declarations
            if "%" in declaration and (rule.prelude, declaration) not in PERCENT_DECLARATIONS]


def hidden_problems(css):
    return [f"{rule.prelude}{{{';'.join(rule.declarations)}}}"
            for rule in sitecheck.css_rules(css)
            if HIDDEN_KEY.search(rule.prelude)
            and tuple(rule.declarations) != HIDDEN_DECLARATIONS]


def declared(css, properties):
    return [(rule.prelude, declaration) for rule in sitecheck.css_rules(css)
            for declaration in rule.declarations
            if sitecheck.css_declaration(declaration)[0] in properties]


def paint_problems(css):
    """Paint declarations outside PAINT_DECLARATIONS, and every value of a
    token they read that is not PAINT_TOKENS' (a token declared twice is
    read twice, so either one off fails)."""
    problems = [f"{selector}{{{declaration}}}" for selector, declaration
                in declared(css, PAINT_PROPERTIES)
                if (selector, declaration) not in PAINT_DECLARATIONS]
    used = {name.lower() for _, declaration in declared(css, PAINT_PROPERTIES)
            for name in TOKEN_USE.findall(declaration) if not name.startswith("--color-")}
    seen = set()
    for rule in sitecheck.css_rules(css):
        for declaration in rule.declarations:
            name, value = sitecheck.css_declaration(declaration)
            if name in used:
                seen.add(name)
                if rule.parents or rule.prelude != ":root" or value != PAINT_TOKENS.get(name):
                    problems.append(f"{rule.prelude}{{{declaration}}}")
    problems += [f"{name} is not declared" for name in sorted(used - seen)]
    return problems


def negative_problems(css):
    return [f"{rule.prelude}{{{declaration}}}" for rule in sitecheck.css_rules(css)
            for declaration in rule.declarations if NEGATIVE.search(declaration)]


def size_problems(css):
    return [f"{selector}{{{declaration}}}" for selector, declaration
            in declared(css, SIZE_PROPERTIES)
            if (selector, declaration) not in SIZE_DECLARATIONS]


class Premises(unittest.TestCase):
    """The stylesheet premises of records mode's cells (Replikanti/
    interviewscam#82, ADR-0007 part 1): (a) the media blocks hold only
    header rules, (b) no percentage sizes anything but a width, (c)
    scripting off only removes boxes, and (d) nothing paints or overflows
    away from its box at a reach the record's text decides (paint outside a
    box pinned at 5 CSS px at most, no negative value, fixed main sizes
    pinned). Under (d) a cover meets only a box within 5 px of its source,
    with no record text between, so the record's text never sets the width
    at which it does. A re-pin that breaks one fails here by name; each is
    also shown to refuse mutated copies of the sheet."""

    REAL = SHEET.read_text(encoding="utf-8")

    def test_media_blocks_hold_only_header_rules(self):
        self.assertEqual(media_problems(self.REAL), [], REDECIDE)

    def test_percent_values_are_widths_only(self):
        self.assertEqual(percent_problems(self.REAL), [], REDECIDE)

    def test_hidden_rules_only_hide(self):
        self.assertEqual(hidden_problems(self.REAL), [], REDECIDE)
        # The two the sheet has, so the rule reads something.
        self.assertEqual(sum(bool(HIDDEN_KEY.search(rule.prelude))
                             for rule in sitecheck.css_rules(self.REAL)), 2)

    def test_media_blocks_refuse_a_main_rule(self):
        # A main rule in the 24rem block, and the forms a fold would pass:
        # upper case, a space before the colon, declarations reordered.
        for find, replace in (
                ("@media(max-width:24rem){", "@media(max-width:24rem){.lead{margin-top:2rem}"),
                ("padding:0 .375rem", "PADDING:0 .375rem"),
                (".cta{padding:0 var(--space-x2);", ".cta{padding :0 var(--space-x2);"),
                ("min-height:2.5rem;font-size:var(--type-label)",
                 "font-size:var(--type-label);min-height:2.5rem"),
                ("@media(max-width:21.25rem){", "@media(min-width:60rem){.lead{margin:0}}"
                 "@media(max-width:21.25rem){")):
            with self.subTest(replace=replace):
                self.assertEqual(self.REAL.count(find), 1)
                self.assertNotEqual(media_problems(self.REAL.replace(find, replace)), [])

    def test_percent_values_refuse_a_vertical_percentage(self):
        for extra in (".lead{margin-top:-10%}", ".container{padding-top:5%}",
                      ".bullets{flex-basis:100%}"):
            with self.subTest(extra=extra):
                self.assertEqual(percent_problems(self.REAL + extra), [extra])

    def test_paint_stays_at_its_box(self):
        self.assertEqual(paint_problems(self.REAL), [], REDECIDE)
        # Every pin is in the sheet, so none is dead.
        self.assertEqual(set(declared(self.REAL, PAINT_PROPERTIES)), PAINT_DECLARATIONS)

    def test_no_negative_values(self):
        self.assertEqual(negative_problems(self.REAL), [], REDECIDE)

    def test_main_sizes_are_today_s(self):
        self.assertEqual(size_problems(self.REAL), [], REDECIDE)
        self.assertEqual(set(declared(self.REAL, SIZE_PROPERTIES)), SIZE_DECLARATIONS)

    def test_paint_refuses_a_detached_cover(self):
        # The review's cover (run 1 of Replikanti/interviewscam-site#55): it
        # passes `site` and premises (a) to (c), and with four long Warning
        # signs only the 385 x 640 cells catch it; in rem as well.
        for extra in (".artifact-list li:first-child .artifact"
                      "{box-shadow:0 572px 0 10px var(--color-ground)}",
                      ".artifact-list li:first-child .artifact"
                      "{box-shadow:0 35.75rem 0 .625rem var(--color-ground)}",
                      ":focus-visible{outline-offset:30rem}",
                      ".copy{text-underline-offset:30rem}",
                      ".copy{text-decoration:underline 40rem}",
                      ".lead{text-shadow:0 30rem red}",
                      ".card{BOX-SHADOW:0 var(--shadow-y)var(--shadow-blur)var(--color-shadow)}"):
            with self.subTest(extra=extra):
                self.assertEqual(len(paint_problems(self.REAL + extra)), 1)
        # A pinned declaration whose token moves, in place or redeclared.
        for find, replace in (("--shadow-y:1px", "--shadow-y:572px"),
                              ("--focus-outline-offset:2px",
                               "--focus-outline-offset:2px;--focus-outline-offset:30rem")):
            with self.subTest(replace=replace):
                self.assertEqual(self.REAL.count(find), 1)
                self.assertEqual(len(paint_problems(self.REAL.replace(find, replace))), 1)
        self.assertEqual(paint_problems(self.REAL.replace("--underline-offset:3px;", "")),
                         ["--underline-offset is not declared"])

    def test_negative_values_refused(self):
        for extra in (".artifact-list{margin-top:-30rem}", ".lead{margin:0 0 -.5rem}",
                      ".bullets{letter-spacing:-1px}", "main{margin:0 0-30rem 0}",
                      ".lead{margin:0 0-.5rem}"):
            with self.subTest(extra=extra):
                self.assertEqual(negative_problems(self.REAL + extra), [extra])
        find = "--space-x3:0.75rem"
        self.assertEqual(self.REAL.count(find), 1)
        self.assertEqual(len(negative_problems(self.REAL.replace(find, "--space-x3:-0.75rem"))), 1)
        self.assertEqual(len(negative_problems(self.REAL.replace(find, "--space-x3:0-0.75rem"))), 1)

    def test_sizes_refuse_a_fixed_main_size(self):
        for extra in (".artifact{height:1px}", ".artifact-list li{flex:0 0 1px}",
                      ".bullets{flex-direction:column}", ".facts div{flex-basis:2rem}"):
            with self.subTest(extra=extra):
                self.assertEqual(size_problems(self.REAL + extra), [extra])

    def test_hidden_rules_refuse_anything_but_hiding(self):
        for extra in (".copy[hidden]{outline:9px solid red}",
                      "body:has(.copy[HIDDEN]) .lead{margin-top:3rem}",
                      ".copy[ hidden ]{display:none!important;height:0}"):
            with self.subTest(extra=extra):
                self.assertEqual(len(hidden_problems(self.REAL + extra)), 1)


if __name__ == "__main__":
    unittest.main()
