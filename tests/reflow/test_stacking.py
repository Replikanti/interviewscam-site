"""The computed facts the placement rule of `site` in tools/sitecheck.py rests
on (SITE_PROPERTY_PLACES, Replikanti/interviewscam#75, ADR-0003 part 6
amendment): no box can paint above the revealed skip link at any viewport
size, because the link holds the one positive z-index of the built stylesheet
in the root stacking context.

Why it exists: the static rule holds the stylesheet side (one z-index, in
the reveal); the argument also needs that `body`, the one box between the
link and the root, forms no stacking context, that the link is positioned
with z-index 1, and that each of the link's resolved values that the pinned
style compares by a rule instead of a value is held by another rule. Case (7)
compares the complete computed style with tools/skip-link-style.tsv in every
cell (Replikanti/interviewscam#63), so these cases read the table: a re-pin
that pastes a changed `body` or link fails here by name, not only in review.

Run by `bash tools/selftest.sh` (suite `reflow-isolation`, which discovers
tests/reflow) as python3 -I -B -m unittest, locally and in CI, without a
browser.
"""

import importlib.util
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sitecheck = load("sitecheck_stacking", ROOT / "tools" / "sitecheck.py")

REAL = next((ROOT / "tests/fixtures/site/pass-built-pins/public/css").glob("*.css")).read_text(
    encoding="utf-8")
REVEAL = ".visually-hidden:focus,.visually-hidden:focus-visible"
# The value of each property at which it makes no stacking context on body:
# the 22 properties of which another value was measured to make one (Chrome
# 143 and 147, the plan of Replikanti/interviewscam#75; ADR-0003 Numbers).
NO_CONTEXT = {
    "position": "static", "z-index": "auto", "opacity": "1", "transform": "none",
    "translate": "none", "rotate": "none", "scale": "none", "offset-path": "none",
    "perspective": "none", "filter": "none", "backdrop-filter": "none", "clip-path": "none",
    "mask-image": "none", "-webkit-mask-box-image-source": "none",
    "-webkit-box-reflect": "none", "transform-style": "flat", "mix-blend-mode": "normal",
    "isolation": "auto", "will-change": "auto", "contain": "none",
    "content-visibility": "visible", "view-transition-name": "none"}


def pinned():
    """{(scope, property): value} of tools/skip-link-style.tsv, read here and
    not through the loader of sitecheck, which also checks the digest."""
    table = {}
    for line in sitecheck.SKIP_LINK_STYLE_PATH.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            scope, name, value = line.split("\t")
            table[scope, name] = value
    return table


class Stacking(unittest.TestCase):
    def test_body_forms_no_stacking_context(self):
        table = pinned()
        self.assertEqual(len(NO_CONTEXT), 22)
        # One comparison, no subtest, so a failure is this case's own row.
        self.assertEqual({name: table.get(("body", name)) for name in NO_CONTEXT}, NO_CONTEXT)

    def test_every_context_property_is_held(self):
        # Each of the 22 is held in every rule of the sheet, not only where
        # it reaches body, or a rule of it can stack a box over later content
        # (review run 1, finding 1: clip-path was in SITE_PROPERTIES and not
        # placed). Held by what: outside SITE_PROPERTIES (E2 refuses it), or
        # placed (the selectors of SITE_PROPERTY_PLACES alone).
        held = {"refused": set(), "placed": set(), "open": set()}
        for name in NO_CONTEXT:
            if name not in sitecheck.SITE_PROPERTIES:
                held["refused"].add(name)
            elif name in sitecheck.SITE_PLACED_PROPERTIES:
                held["placed"].add(name)
            else:
                held["open"].add(name)
        self.assertEqual(held["open"], set())
        self.assertEqual(held["placed"],
                         {"clip-path", "position", "rotate", "scale", "transform", "z-index"})
        self.assertEqual(len(held["refused"]), 16)

    def test_link_is_the_one_positive_level(self):
        table = pinned()
        self.assertEqual(table["a.visually-hidden", "position"], "absolute")
        self.assertEqual(table["a.visually-hidden", "z-index"], "1")
        # body is the one box between the link and the root.
        self.assertEqual(sitecheck.SKIP_LINK_STYLE_CHAIN, ("a.visually-hidden", "body", "html"))
        levels = [(r.parents, r.prelude, d) for r in sitecheck.css_rules(REAL)
                  for d in r.declarations if d.startswith("z-index")]
        self.assertEqual(levels, [((), REVEAL, "z-index:1!important")])
        self.assertEqual(REAL.lower().count("z-index"), 1)

    def test_every_resolved_pair_of_the_link_is_held(self):
        # The link's pairs the pinned style compares by a rule (a length, an
        # origin) can move with the viewport, so each is held elsewhere:
        # pinned in the reveal, refused by the property list, or placed.
        held = {"reveal": set(), "refused": set(), "placed": set(), "open": set()}
        for pair in sitecheck.SKIP_LINK_STYLE_ALLOWED:
            scope, _, name = pair.partition("/")
            if scope != "a.visually-hidden":
                continue
            if name in sitecheck.VH_REVEAL_DECLARATIONS:
                held["reveal"].add(name)
            elif name not in sitecheck.SITE_PROPERTIES:
                held["refused"].add(name)
            elif name in sitecheck.SITE_PLACED_PROPERTIES:
                held["placed"].add(name)
            else:
                held["open"].add(name)
        self.assertEqual(held, {
            "reveal": {"width", "height"},
            "refused": {"inline-size", "block-size", "right", "inset-inline-end",
                        "inset-block-end", "transform-origin", "perspective-origin"},
            "placed": {"bottom"},
            "open": set()})


if __name__ == "__main__":
    unittest.main()
