"""The element-state rules of `site` in tools/sitecheck.py
(Replikanti/interviewscam#73, ADR-0003 part 6 amendment): the closed lists
of pseudo-classes and pseudo-elements (SITE_PSEUDOS), properties
(SITE_PROPERTIES) and attribute selectors (SITE_ATTRIBUTE_SELECTORS), the
closed list of :focus rules (FOCUS_RULES) with the tokens they read
(FOCUS_VAR_VALUES), and the closed places of the properties that put a box
somewhere else than normal flow does (SITE_PROPERTY_PLACES,
Replikanti/interviewscam#75) and the closed values of display and list-style
(SITE_LISTED_VALUES, the same issue), and the inventory of the pinned lists
(css_inventory_problems, Replikanti/interviewscam#78).

Why it exists: the site-element-state rows run the rules on the real built
stylesheet through cmd_site, where rule (f) refuses every backslash outside
a string, so a row cannot show that the rules themselves pass an escaped
form of an allowed name, a colon inside a string or a custom property with
a time value. These cases pin that pass side, so a walk that over-refuses
fails here instead of only on a later stylesheet change. They also derive
the three lists from the pinned build (tests/fixtures/site/pass-built-pins)
with a reader of their own and check the focus tokens against
data/tokens.toml, so the ADR-0003 Numbers rows are re-measured on every run.

Run by `bash tools/selftest.sh` (suite `reflow-isolation`, which discovers
tests/reflow) as python3 -I -B -m unittest, locally and in CI, without a
browser.
"""

import importlib.util
import re
import sys
import tomllib
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sitecheck = load("sitecheck_element_states", ROOT / "tools" / "sitecheck.py")

REAL = next((ROOT / "tests/fixtures/site/pass-built-pins/public/css").glob("*.css")).read_text(
    encoding="utf-8")
ISSUE = "Replikanti/interviewscam#73"
PLACES_ISSUE = "Replikanti/interviewscam#75"
INVENTORY_ISSUE = "Replikanti/interviewscam#78"
PSEUDO = "a pseudo-class or pseudo-element outside the closed list"
ATTRIBUTE = "an attribute selector outside the closed list"
PROPERTY = "a property outside the closed list"
PLACE = "is allowed only where SITE_PROPERTY_PLACES lists it"
LISTED = "holds only a value SITE_LISTED_VALUES lists"


def element_findings(css, kind):
    return [p for p in sitecheck.css_element_state_problems(css) if kind in p]


class Lists(unittest.TestCase):
    def test_lists_equal_the_pinned_build(self):
        # A reader of its own: the pinned sheet is minified, with no escape,
        # comment or string in a selector, so a plain pattern over the
        # preludes and a split of the declarations read it.
        rules = sitecheck.css_rules(REAL)
        selectors = [r.prelude for r in rules if not r.prelude.startswith("@")]
        media = [r.prelude for r in rules if r.prelude.startswith("@")]
        # 137 rules: 128 at the top level (the two @media blocks among them)
        # and 9 inside those blocks (5 + 4).
        self.assertEqual(len(rules), 137)
        self.assertEqual(sum(1 for r in rules if not r.parents), 128)
        self.assertEqual(sorted(len([r for r in rules if r.parents == (m,)]) for m in media),
                         [4, 5])
        self.assertEqual(len(selectors), 135)
        self.assertEqual(sorted(media), sorted(sitecheck.SITE_MEDIA_PRELUDES))
        pseudos = [m.group(0) for s in selectors for m in re.finditer(r":+[A-Za-z-]+\(?", s)]
        self.assertEqual(len(pseudos), 15)
        self.assertEqual(set(pseudos), sitecheck.SITE_PSEUDOS)
        attributes = [m.group(0) for s in selectors for m in re.finditer(r"\[[^\]]*\]", s)]
        self.assertEqual(len(attributes), 3)
        self.assertEqual(set(attributes), sitecheck.SITE_ATTRIBUTE_SELECTORS)
        names = [d.split(":", 1)[0] for r in rules for d in r.declarations]
        custom = [n for n in names if n.startswith("--")]
        standard = [n for n in names if not n.startswith("--")]
        self.assertEqual((len(standard), len(custom)), (427, 57))
        self.assertEqual(set(standard), sitecheck.SITE_PROPERTIES)
        self.assertEqual(len(sitecheck.SITE_PROPERTIES), 65)
        self.assertEqual(len(sitecheck.SITE_PSEUDOS), 8)
        # No time property among them: animation, transition, the timelines,
        # smooth scrolling and view transitions are refused by the list.
        time = re.compile(r"animation|transition|timeline|scroll-behavior|will-change"
                          r"|content-visibility")
        self.assertEqual([n for n in sitecheck.SITE_PROPERTIES if time.search(n)], [])
        # The pinned values (review run 1, finding 1): each a member of the
        # list, declared exactly once in the sheet, in the top-level :root
        # rule, with that value.
        self.assertLessEqual(set(sitecheck.SITE_PROPERTY_VALUES), sitecheck.SITE_PROPERTIES)
        for name, value in sitecheck.SITE_PROPERTY_VALUES.items():
            with self.subTest(name=name):
                found = [(r.parents, r.prelude, d.split(":", 1)[1]) for r in rules
                         for d in r.declarations if d.split(":", 1)[0] == name]
                self.assertEqual(found, [((), ":root", value)])

    def test_property_places(self):
        # The table is every declaration of its 10 properties in the pinned
        # sheet (Replikanti/interviewscam#75), as the reader of the case
        # above splits them, all at the top level: no more, so no place is
        # allowed that the build does not use, and no less.
        placed = {"bottom", "clip-path", "content", "left", "position", "rotate", "scale", "top",
                  "transform", "z-index"}
        self.assertEqual(sitecheck.SITE_PLACED_PROPERTIES, placed)
        self.assertLessEqual(placed, sitecheck.SITE_PROPERTIES)
        found = [(r.parents, d.split(":", 1)[0], r.prelude, d.split(":", 1)[1])
                 for r in sitecheck.css_rules(REAL) for d in r.declarations
                 if d.split(":", 1)[0] in placed]
        self.assertEqual(len(found), 15)
        self.assertEqual({parents for parents, *_ in found}, {()})
        self.assertEqual({tuple(rest) for _, *rest in found}, sitecheck.SITE_PROPERTY_PLACES)
        # css_rule_problems runs per file, so a second built stylesheet, one
        # without a reveal, is held to the same table.
        found = sitecheck.css_rule_problems("main{z-index:1}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn("'z-index:1' in 'main': z-index " + PLACE, found[0])

    def test_listed_values(self):
        # Every value of display and list-style in the pinned sheet, no more
        # and no less (Replikanti/interviewscam#75 review run 1, finding 2).
        self.assertEqual(sorted(sitecheck.SITE_LISTED_VALUES), ["display", "list-style"])
        self.assertLessEqual(set(sitecheck.SITE_LISTED_VALUES), sitecheck.SITE_PROPERTIES)
        for name, values in sitecheck.SITE_LISTED_VALUES.items():
            found = [d.split(":", 1)[1] for r in sitecheck.css_rules(REAL)
                     for d in r.declarations if d.split(":", 1)[0] == name]
            self.assertEqual(set(found), values, name)
            self.assertEqual(len(found), {"display": 39, "list-style": 9}[name])
        self.assertFalse([v for v in sitecheck.SITE_LISTED_VALUES["display"] if "list-item" in v])
        # Held per file, a second stylesheet included.
        found = sitecheck.css_rule_problems("main{display:list-item}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn("'display:list-item' in 'main': display " + LISTED, found[0])

    def test_focus_lists_and_token_values(self):
        self.assertEqual(sorted(sitecheck.FOCUS_RULES), [":focus-visible", "main:focus"])
        self.assertEqual(sitecheck.FOCUS_RULES[":focus-visible"],
                         (("outline", "var(--focus-outline-width)solid var(--color-primary)"),
                          ("outline-offset", "var(--focus-outline-offset)")))
        self.assertEqual(sitecheck.FOCUS_RULES["main:focus"], (("outline", "none"),))
        self.assertEqual(set(sitecheck.FOCUS_VARS),
                         {"--focus-outline-width", "--focus-outline-offset", "--color-primary"})
        self.assertEqual(sitecheck.FOCUS_VARS, sitecheck.FOCUS_VAR_VALUES)
        tokens = tomllib.loads((ROOT / "data/tokens.toml").read_text(encoding="utf-8"))
        self.assertEqual(sitecheck.FOCUS_VAR_VALUES, {
            "--focus-outline-width": f"{tokens['focus']['outline_width']}px",
            "--focus-outline-offset": f"{tokens['focus']['outline_offset']}px",
            "--color-primary": tokens["color"]["primary"].lower()})

    def test_real_sheet_passes(self):
        self.assertEqual(sitecheck.css_element_state_problems(REAL), [])
        self.assertEqual(sitecheck.css_focus_problems(REAL), [])


class PassSide(unittest.TestCase):
    def test_pass_side_forms(self):
        for kind, css in (
                (PSEUDO, 'a[title=":visited"]{margin:0}'),
                (PSEUDO, "a[title='::selection']{margin:0}"),
                (PSEUDO, "a:\\66 irst-child{margin:0}"),
                (PSEUDO, "a:hov\\65 r{margin:0}"),
                (PROPERTY, "main{\\6d argin:0}"),
                (PROPERTY, "main{margin :0}"),
                (ATTRIBUTE, ".copy[\\68 idden]{margin:0}"),
                (PSEUDO, "@media(max-width:24rem){a{margin:0}}"),
                (ATTRIBUTE, "@media(max-width:24rem){a{margin:0}}"),
                (PROPERTY, "@media(max-width:24rem){a{margin:0}}"),
                (PROPERTY, ":root{--transition:1s}"),
                (PSEUDO, "a\uFF1Avisited{margin:0}")):
            with self.subTest(kind=kind, css=css):
                self.assertEqual(element_findings(css, kind), [])

    def test_escaped_colon_fails_closed(self):
        # Decoding turns an escaped colon or bracket into a real one, so a
        # class name that holds one is refused (decision 2 of the plan): the
        # site has no such class.
        self.assertEqual(len(element_findings(".x\\:visited{margin:0}", PSEUDO)), 1)
        self.assertEqual(len(element_findings(".x\\[aria-busy\\]{margin:0}", ATTRIBUTE)), 1)

    def test_value_fold(self):
        # css_value_text folds keywords, units and hex digits, and keeps
        # what a browser compares with its case: a custom property name, a
        # string and an unquoted url (QA round). ASCII only, as CSS folds.
        for value, want in (
                ("NONE", "none"), ("3PX Solid #2350C8", "3px solid #2350c8"),
                ("VAR( --Focus-X )SOLID", "var(--Focus-X)solid"),
                ("Var(--A, Var(--B))", "var(--A, var(--B))"),
                ("var(--\u00c9A)RED", "var(--\u00c9A)red"),
                ('"A\u00c9b" NONE', '"A\u00c9b" none'), ("'Ab\"C' NONE", "'Ab\"C' none"),
                ('"Ab NONE', '"Ab NONE'),
                ("URL(/A.Png) NONE", "URL(/A.Png) none"), ("URL(/A.Png", "URL(/A.Png"),
                ("\u212a \u0130 NONE", "\u212a \u0130 none")):
            with self.subTest(value=value):
                self.assertEqual(sitecheck.css_value_text(value), want)
                self.assertEqual(sitecheck.css_value_text(value, lower=False),
                                 value.replace("( ", "(").replace(" )", ")"))

    def test_charset(self):
        # Every code point up to U+02FF and the spaces, joiners and folds
        # beyond: only printable ASCII and the five CSS whitespace characters
        # pass outside comments and strings, wherever they sit.
        allowed = {0x09, 0x0A, 0x0C, 0x0D} | set(range(0x20, 0x7F))
        beyond = (0x1680, 0x2000, 0x2003, 0x200B, 0x2028, 0x2029, 0x202F, 0x205F, 0x212A,
                  0x3000, 0xFEFF, 0xFFFD, 0x10FFFF)
        for point in [*range(0x300), *beyond]:
            ch = chr(point)
            for css in (ch + "a{b:c}", "a" + ch + "{b:c}", "a{b" + ch + ":c}", "a{b:c}" + ch):
                if ch in "\"'\\":
                    continue
                with self.subTest(point=hex(point), css=css):
                    found = sitecheck.css_charset_problems(css)
                    self.assertEqual(len(found), 0 if point in allowed else 1, found)
                    if found:
                        self.assertIn(f"U+{point:04X}", found[0])
        for css in ('a{b:"\u00a0"}', "a{b:'\u00a0\\'\u00a0'}", "/*\u00a0*/a{b:c}", "a{b:c}/*\u00a0",
                    'a{b:url("\u00a0")}'):
            with self.subTest(css=css):
                self.assertEqual(sitecheck.css_charset_problems(css), [])
        for css in ("a{b:url(\u00a0)}", "a{b:url(/*\u00a0*/)}", 'a{b:"\u00a0', '"x"\u00a0"y"'):
            with self.subTest(css=css):
                self.assertEqual(len(sitecheck.css_charset_problems(css)), 1)
        found = sitecheck.css_charset_problems("".join(map(chr, range(0xA0, 0xB0))) + "\u00a0")
        self.assertIn("17 time(s)", found[0])
        self.assertIn("U+00A9)", found[0])
        self.assertIn(ISSUE, found[0])

    def test_never_raises(self):
        for css in ("", "a:", "a[", "a[x", ":", "::", "\\", "a{:}", "a{b}", "}{", "a{b:c",
                    "z-index:1", "a{z-index", "a{z-index}", "a{;}", "display:list-item",
                    "a{display", "a{display}", "a{", ";", "@media(max-width:24rem){",
                    "a{b:var(", "a{b:var(--", "a{--"):
            with self.subTest(css=css):
                self.assertIsInstance(sitecheck.css_rule_problems(css).problems, list)
                # None of them holds a pinned member: 5 rules, 15 places, 1 value.
                found = [p for p in sitecheck.css_inventory_problems([css])
                         if "read by var()" not in p]
                self.assertEqual(len(found), 21, found)
                found = sitecheck.css_element_state_problems(css)
                self.assertIsInstance(found, list)
                self.assertEqual([p for p in found if PLACE in p or LISTED in p], [])
                self.assertIsInstance(sitecheck.css_focus_problems(css), list)
        self.assertEqual(sitecheck.css_element_state_problems(""), [])
        self.assertEqual(sitecheck.css_focus_problems(""), [])


class Outline(unittest.TestCase):
    """No rule but the :focus rules declares what they set
    (Replikanti/interviewscam#78)."""

    def test_properties(self):
        self.assertEqual(sitecheck.FOCUS_PROPERTIES, {"outline", "outline-offset"})
        # A longhand is outside SITE_PROPERTIES already.
        self.assertEqual({p for p in sitecheck.SITE_PROPERTIES if p.startswith("outline")},
                         sitecheck.FOCUS_PROPERTIES)

    def test_each_property_in_any_other_rule(self):
        for prop in sorted(sitecheck.FOCUS_PROPERTIES):
            for css in (".pill{%s:0}", ".pill{margin:0;%s :0}", "@media(max-width:24rem){a{%s:0}}",
                        "a:hover{%s:0}", "a{%s:0!important}"):
                with self.subTest(prop=prop, css=css):
                    found = [p for p in sitecheck.css_focus_problems(css % prop)
                             if "is declared only by the :focus rules" in p]
                    self.assertEqual(len(found), 1, found)
                    self.assertIn(f": {prop} is declared", found[0])
                    self.assertIn(INVENTORY_ISSUE, found[0])
        found = sitecheck.css_focus_problems("a{outline:0;outline-offset:0}b{outline:0}")
        self.assertEqual(len(found), 3, found)
        self.assertEqual(sitecheck.css_focus_problems("a{margin:0;--outline:0}"), [])


class Inventory(unittest.TestCase):
    """Every member of the pinned lists is in the built CSS
    (css_inventory_problems, Replikanti/interviewscam#78)."""

    TOKEN = re.compile(r"(--[\w-]+):[^;}]*;?")

    def without(self, text):
        self.assertEqual(REAL.count(text), 1, text)
        return sitecheck.css_inventory_problems([REAL.replace(text, "")])

    def rule_text(self, selector):
        found = re.findall(r"(?<=\})" + re.escape(selector) + r"\{[^}]*\}", REAL)
        self.assertEqual(len(found), 1, selector)
        return found[0]

    def one(self, found, *texts):
        self.assertEqual(len(found), 1, found)
        for text in (*texts, INVENTORY_ISSUE):
            self.assertIn(text, found[0])

    def test_real_sheet_is_complete(self):
        self.assertEqual(sitecheck.css_inventory_problems([REAL]), [])

    def test_each_pinned_rule_deleted_doubled_or_moved(self):
        selectors = [*sitecheck.HOVER_RULES, *sitecheck.FOCUS_RULES]
        self.assertEqual(len(selectors), 5)
        for selector in selectors:
            text = self.rule_text(selector)
            name = f"the pinned rule {sitecheck.show(selector)} at the top level "
            with self.subTest(selector=selector):
                self.one(sitecheck.css_inventory_problems(
                    [REAL.replace("}" + text, "}")]), name + "0 time(s)")
                self.one(sitecheck.css_inventory_problems([REAL + text]), name + "2 time(s)")
                self.one(sitecheck.css_inventory_problems([REAL + text * 2]), name + "3 time(s)")
                self.one(sitecheck.css_inventory_problems(
                    [REAL.replace("}" + text, "}") + "@media(max-width:24rem){" + text + "}"]),
                    name + "0 time(s)")

    def test_each_place_deleted(self):
        self.assertEqual(len(sitecheck.SITE_PROPERTY_PLACES), 15)
        for prop, selector, value in sorted(sitecheck.SITE_PROPERTY_PLACES):
            with self.subTest(prop=prop, selector=selector):
                rule = self.rule_text(selector)
                body = rule[len(selector) + 1:-1].split(";")
                body.remove(f"{prop}:{value}")
                css = REAL.replace(rule, selector + "{" + ";".join(body) + "}")
                texts = (f"the pinned declaration {sitecheck.show(f'{prop}:{value}')} of "
                         f"{sitecheck.show(selector)} is in no top-level rule",)
                self.one(sitecheck.css_inventory_problems([css]), *texts)
                # With another value it is another declaration.
                self.one(sitecheck.css_inventory_problems([css + selector + "{" + prop + ":x}"]),
                         *texts)
                # Only inside a block it is missing too; twice is allowed.
                again = selector + "{" + f"{prop}:{value}" + "}"
                self.one(sitecheck.css_inventory_problems(
                    [css + "@media(max-width:24rem){" + again + "}"]), *texts)
                self.assertEqual(sitecheck.css_inventory_problems([REAL + again]), [])

    def test_pinned_value_deleted(self):
        self.assertEqual(sorted(sitecheck.SITE_PROPERTY_VALUES), ["color-scheme"])
        text = ":root{color-scheme:light}"
        self.one(self.without(text), "the pinned property 'color-scheme' is declared in no")
        self.one(sitecheck.css_inventory_problems(
            [REAL.replace(text, "") + "@media(max-width:24rem){" + text + "}"]),
            "the pinned property 'color-scheme' is declared in no")

    def test_each_token_deleted(self):
        block = REAL[:REAL.index("}")]
        tokens = [(m.group(1), m.group(0)) for m in self.TOKEN.finditer(block)]
        self.assertEqual(len(tokens), 57)
        for name, text in tokens:
            with self.subTest(name=name):
                self.one(self.without(text), f"the custom property '{name}' is read by var() but "
                         "declared in no top-level rule")

    def test_token_values_that_define_nothing(self):
        # Chrome 143 and 147 drop the declaration for a stray closer, a ! and
        # a malformed var(), and leave the token empty for no value and
        # the five CSS-wide keywords. A bracket, a parenthesis, a well-formed
        # var() and !important, which they keep, are refused with them.
        for value in (")1px", "1px)", "1px]", "(1px)", "[1px]", "1px!", "!", "1px!x",
                      "\"a\")", "1px!important", "var()", "var(--space-x3)", "calc(1px)",
                      "", " ", "\t", "initial", "inherit", "unset", "revert", "revert-layer",
                      "INITIAL", " Revert-Layer\t"):
            with self.subTest(value=value):
                self.one(sitecheck.css_inventory_problems(
                    [REAL.replace("--space-x2:0.5rem;", "--space-x2:" + value + ";")]),
                    "the custom property '--space-x2' is read by var() but declared in no")
        for value in ("1px", "\")(\"", "'!]['", "\"\"", "'initial'", "banana", "initial x",
                      "revert-rule", "x-unset"):
            with self.subTest(value=value):
                self.assertEqual(sitecheck.css_inventory_problems(
                    [REAL.replace("--space-x2:0.5rem;", "--space-x2:" + value + ";")]), [])
        # An open ( or [ hides the rest of the sheet from css_rules, so there
        # only the value alone shows the answer.
        for value in ("(1px", "1px[", "(1px]"):
            with self.subTest(value=value):
                self.assertIs(sitecheck.css_token_value_defines(value), False)

    def test_token_reads(self):
        for css, names in (("a{b:var(--x)}", ["--x"]), ("a{b:var( --x )}", ["--x"]),
                           ("a{b:var(--x,0)}", ["--x"]), ("a{b:var(--x,var(--y))}", ["--x", "--y"]),
                           (":root{--z:var(--x)}", ["--x"]),
                           ("a{b:var(--x)}c{d:var(--x)}", ["--x"]),
                           ("@media(max-width:24rem){a{b:var(--x)}}", ["--x"]),
                           ("@media(max-width:24rem){:root{--x:1}}a{b:var(--x)}", ["--x"]),
                           (":root{--X:1}a{b:var(--x)}", ["--x"]),
                           (":root{--x:1}a{b:var(--x)}", []), ("a{b:var(--x)}:root{--x:1}", []),
                           (":root{--x:1}", []), ("a{b:\"var(--x)\"}", []), ("a{b:'var(--x)'}", []),
                           ("a[b=\"var(--x)\"]{c:d}", [])):
            with self.subTest(css=css):
                found = [p for p in sitecheck.css_inventory_problems([css]) if "read by var()" in p]
                self.assertEqual([re.search(r"'(--\w+)'", p).group(1) for p in found], names)
        # The first rule that reads it is named.
        found = sitecheck.css_inventory_problems([REAL + "q{b:var(--x)}r{b:var(--x)}"])
        self.one(found, "(first read in 'q')")

    def test_sheets_are_read_together(self):
        for sheets in ([], [""], ["", ""]):
            with self.subTest(sheets=sheets):
                self.assertEqual(len(sitecheck.css_inventory_problems(sheets)), 21)
        # The tokens in one sheet and all that reads them in the other.
        cut = REAL.index("}") + 1
        self.assertEqual(sitecheck.css_inventory_problems([REAL[:cut], REAL[cut:]]), [])
        self.assertEqual(sitecheck.css_inventory_problems([REAL[cut:], REAL[:cut]]), [])
        self.one(sitecheck.css_inventory_problems([REAL, "main:focus{outline:none}"]),
                 "'main:focus' at the top level 2 time(s)")


class Messages(unittest.TestCase):
    def test_messages_carry_the_issue(self):
        found = (sitecheck.css_element_state_problems(
                     "a:visited{transition:opacity 1s}[aria-busy]{margin:0}")
                 + sitecheck.css_focus_problems(
                     "h2:focus{margin:0}main:focus{outline:none;margin:0}"
                     "main{--focus-outline-width:30em}")
                 + sitecheck.css_element_state_problems(":root{color-scheme:light dark}"))
        self.assertEqual(len(found), 7, found)
        for item in found:
            with self.subTest(item=item):
                self.assertIn(ISSUE, item)
        found = sitecheck.css_element_state_problems("main{position:fixed;margin:0}")
        self.assertEqual(len(found), 1, found)
        self.assertIn(PLACES_ISSUE, found[0])
        self.assertNotIn(ISSUE, found[0])
        # The places of that property, and of no other.
        self.assertIn("(.search-field{position:relative}, .search-icon{position:absolute}, "
                      ".visually-hidden{position:absolute!important})", found[0])
        self.assertNotIn("z-index", found[0])
        found = sitecheck.css_element_state_problems("main{list-style:disc;margin:0}")
        self.assertEqual(len(found), 1, found)
        self.assertIn(PLACES_ISSUE, found[0])
        self.assertIn("(list-style: none)", found[0])

    def test_wired_into_css_rule_problems(self):
        found = sitecheck.css_rule_problems(REAL + "a:visited{margin:0}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn(PSEUDO, found[0])
        found = sitecheck.css_rule_problems(REAL + "h2:focus{margin:0}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn("a :focus rule outside the closed list", found[0])
        found = sitecheck.css_rule_problems(REAL + "main{top:0}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn("top " + PLACE, found[0])
        found = sitecheck.css_rule_problems(REAL + "main{display:list-item}").problems
        self.assertEqual(len(found), 1, found)
        self.assertIn("display " + LISTED, found[0])


if __name__ == "__main__":
    unittest.main()
