"""isolation_problems in tools/sitecheck.py, the proof of the hidden capture
of the pinned regions' pixel occlusion check (Replikanti/interviewscam#39,
ADR-0005 part 6 amendment).

Run by `bash tools/selftest.sh` (suite `reflow-isolation`) as python3 -I -B
-m unittest, locally and in CI, without a browser: every case builds a
synthetic DOMSnapshot.captureSnapshot reply (strings, documents, their
nodes and layout tables) and calls the module's pure functions through
importlib. The browser rows of reflow-search pin the shape Chrome really
returns; these cases pin every branch and every member of the sets.
"""

import base64
import importlib.util
import json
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


sitecheck = load("sitecheck", ROOT / "tools" / "sitecheck.py")

ELEMENT, TEXT, DOCUMENT = 1, 3, 9
# The computed style of a layout object outside a region once hidden, and
# of an ancestor that paints nothing above its descendants.
HIDDEN = {"visibility": "hidden"}
PLAIN = {"visibility": "visible"}
# Chrome's style row of a document's layout object (the LayoutView): empty,
# since a document has no computed style.
EMPTY = "empty"
DEFAULTS = {"visibility": "visible", "outline-style": "none", "text-decoration-line": "none",
            "overflow-x": "visible", "overflow-y": "visible", "resize": "none",
            "filter": "none", "opacity": "1", "mask-image": "none",
            "-webkit-mask-box-image-source": "none", "clip-path": "none",
            "mix-blend-mode": "normal", "backdrop-filter": "none", "will-change": "auto",
            "view-transition-name": "none", "-webkit-box-reflect": "none"}


class Snapshot:
    """A DOMSnapshot reply built entry by entry, in tree order."""

    def __init__(self):
        self.strings = []
        self.documents = []

    def string(self, text):
        if text not in self.strings:
            self.strings.append(text)
        return self.strings.index(text)

    def document(self):
        doc = {"nodes": {"parentIndex": [], "nodeType": [], "nodeName": [], "nodeValue": [],
                         "backendNodeId": [], "attributes": [],
                         "pseudoType": {"index": [], "value": []}},
               "layout": {"nodeIndex": [], "styles": []}}
        self.documents.append(doc)
        return doc

    def add(self, doc, parent, kind, name, backend, style=None, pseudo=None, attrs=(),
            value=None):
        """One entry; style (a dict over DEFAULTS) gives it a layout object.
        Returns its index."""
        nodes = doc["nodes"]
        index = len(nodes["parentIndex"])
        nodes["parentIndex"].append(parent)
        nodes["nodeType"].append(kind)
        nodes["nodeName"].append(self.string(name))
        nodes["nodeValue"].append(-1 if value is None else self.string(value))
        nodes["backendNodeId"].append(backend)
        nodes["attributes"].append([-1 if x == "" else self.string(x)
                                    for pair in attrs for x in pair])
        if pseudo is not None:
            nodes["pseudoType"]["index"].append(index)
            nodes["pseudoType"]["value"].append(self.string(pseudo))
        if style == EMPTY:
            doc["layout"]["nodeIndex"].append(index)
            doc["layout"]["styles"].append([])
        elif style is not None:
            full = dict(DEFAULTS, **style)
            doc["layout"]["nodeIndex"].append(index)
            doc["layout"]["styles"].append(
                [-1 if full[p] is None else self.string(full[p])
                 for p in sitecheck.REFLOW_SNAPSHOT_STYLES])
        return index

    def reply(self):
        return {"documents": self.documents, "strings": self.strings}


REGION = 50


def page(main_style=None, root_style=None, sibling=HIDDEN):
    """A page as Home holds a pinned region: the document, html, head,
    body with a header, main and in main a heading and the region (a p
    with its text). Returns (snapshot, doc, indexes)."""
    snap = Snapshot()
    doc = snap.document()
    at = {}
    at["document"] = snap.add(doc, -1, DOCUMENT, "#document", 1, style=EMPTY)
    at["html"] = snap.add(doc, at["document"], ELEMENT, "HTML", 2, style=root_style or PLAIN,
                          attrs=[("lang", "en")])
    at["head"] = snap.add(doc, at["html"], ELEMENT, "HEAD", 3)
    at["body"] = snap.add(doc, at["html"], ELEMENT, "BODY", 4, style=PLAIN)
    at["header"] = snap.add(doc, at["body"], ELEMENT, "HEADER", 5, style=HIDDEN,
                            attrs=[("class", "site-header")])
    at["header-text"] = snap.add(doc, at["header"], TEXT, "#text", 6, style=HIDDEN, value="x")
    at["main"] = snap.add(doc, at["body"], ELEMENT, "MAIN", 7, style=main_style or PLAIN,
                          attrs=[("id", "main"), ("class", "container")])
    at["h1"] = snap.add(doc, at["main"], ELEMENT, "H1", 8, style=sibling,
                        attrs=[("class", "home-title")])
    at["h1-text"] = snap.add(doc, at["h1"], TEXT, "#text", 9, style=sibling, value="Title")
    at["region"] = snap.add(doc, at["main"], ELEMENT, "P", REGION, style=PLAIN,
                            attrs=[("class", "lead")])
    at["region-text"] = snap.add(doc, at["region"], TEXT, "#text", 51, style=PLAIN,
                                 value="Lead")
    return snap, doc, at


def problems(snap, region=REGION):
    return sitecheck.isolation_problems(snap.reply(), region)


class Outside(unittest.TestCase):
    def test_pass_everything_hidden(self):
        snap, _, _ = page()
        self.assertEqual(problems(snap), [])

    def test_visible_element(self):
        snap, _, _ = page(sibling=PLAIN)
        self.assertEqual(problems(snap), [("outside", ["h1.home-title",
                                                       "h1.home-title (its text)"])])

    def test_hidden_values_accepted(self):
        for value in ("hidden", "collapse"):
            with self.subTest(value=value):
                snap, _, _ = page(sibling={"visibility": value})
                self.assertEqual(problems(snap), [])

    def test_collapse_is_hidden(self):
        self.assertIn("collapse", sitecheck.REFLOW_HIDDEN_VISIBILITY)
        snap, doc, at = page()
        snap.add(doc, at["header"], ELEMENT, "::after", 60, style={"visibility": "collapse"},
                 pseudo="after")
        self.assertEqual(problems(snap), [])

    def test_visible_refused(self):
        self.assertNotIn("visible", sitecheck.REFLOW_HIDDEN_VISIBILITY)
        self.assertEqual(sitecheck.REFLOW_HIDDEN_VISIBILITY, frozenset({"hidden", "collapse"}))

    def test_pseudo_element_stays_visible(self):
        snap, doc, at = page()
        snap.add(doc, at["header"], ELEMENT, "::after", 60, style=PLAIN, pseudo="after")
        self.assertEqual(problems(snap), [("outside", ["header.site-header::after"])])

    def test_shadow_content_outside(self):
        snap, doc, at = page()
        root = snap.add(doc, at["header"], 11, "#document-fragment", 61)
        snap.add(doc, root, ELEMENT, "DIV", 62, style=PLAIN, attrs=[("id", "placeholder")])
        self.assertEqual(problems(snap), [("outside", ["div#placeholder"])])

    def test_head_shown(self):
        snap, doc, at = page()
        snap.add(doc, at["head"], ELEMENT, "TITLE", 63, style=PLAIN)
        self.assertEqual(problems(snap), [("outside", ["title"])])

    def test_nested_document(self):
        snap, doc, at = page()
        snap.add(doc, at["header"], ELEMENT, "IFRAME", 64, style=HIDDEN)
        inner = snap.document()
        top = snap.add(inner, -1, DOCUMENT, "#document", 65, style=PLAIN)
        snap.add(inner, top, ELEMENT, "svg", 66, style=PLAIN)
        self.assertEqual(problems(snap), [("outside", ["#document in a nested document",
                                                       "svg in a nested document"]),
                                          ("frame", ["iframe"])])

    def test_frame_owners(self):
        self.assertEqual(sitecheck.REFLOW_FRAME_OWNERS,
                         frozenset({"iframe", "frame", "object", "embed"}))
        for name in ("IFRAME", "FRAME", "OBJECT", "EMBED"):
            for style in (HIDDEN, PLAIN):
                with self.subTest(name=name, style=style):
                    snap, doc, at = page()
                    snap.add(doc, at["header"], ELEMENT, name, 64, style=style)
                    self.assertEqual(problems(snap), [("frame", [name.lower()])])

    def test_frame_owner_by_content_document(self):
        snap, doc, at = page()
        owner = snap.add(doc, at["header"], ELEMENT, "DIV", 64, style=HIDDEN)
        doc["nodes"]["contentDocumentIndex"] = {"index": [owner], "value": [1]}
        self.assertEqual(problems(snap), [("frame", ["div"])])

    def test_frame_owner_without_box_or_inside(self):
        snap, doc, at = page()
        snap.add(doc, at["header"], ELEMENT, "IFRAME", 64)
        snap.add(doc, at["region"], ELEMENT, "IFRAME", 65, style=PLAIN)
        self.assertEqual(problems(snap), [])

    def test_nested_document_without_style(self):
        snap, _, _ = page()
        inner = snap.document()
        snap.add(inner, -1, DOCUMENT, "#document", 65, style=EMPTY)
        self.assertEqual(problems(snap), [("outside", ["#document in a nested document"])])

    def test_nested_document_text_label(self):
        snap, doc, at = page()
        inner = snap.document()
        top = snap.add(inner, -1, DOCUMENT, "#document", 65)
        body = snap.add(inner, top, ELEMENT, "BODY", 66, style=HIDDEN)
        snap.add(inner, body, TEXT, "#text", 67, style=PLAIN, value="x")
        self.assertEqual(problems(snap), [("outside", ["body (its text) in a nested document"])])

    def test_region_subtree_ignored(self):
        snap, doc, at = page()
        snap.add(doc, at["region"], ELEMENT, "::before", 70, style=PLAIN, pseudo="before")
        span = snap.add(doc, at["region"], ELEMENT, "SPAN", 71, style=PLAIN)
        root = snap.add(doc, span, 11, "#document-fragment", 72)
        snap.add(doc, root, ELEMENT, "DIV", 73, style=PLAIN)
        self.assertEqual(problems(snap), [])

    def test_empty_attribute_value(self):
        # Chrome writes -1 for an empty string, an attribute without a value.
        snap, doc, at = page()
        snap.add(doc, at["main"], ELEMENT, "DIV", 75, style=PLAIN,
                 attrs=[("hidden", ""), ("class", "")])
        self.assertEqual(problems(snap), [("outside", ["div"])])

    def test_element_sibling_of_region_is_outside(self):
        snap, doc, at = page()
        snap.add(doc, at["main"], ELEMENT, "DIV", 74, style=PLAIN, attrs=[("class", "a b")])
        self.assertEqual(problems(snap), [("outside", ["div.a.b"])])

    def test_one_entry_per_layout_owner(self):
        snap, doc, at = page()
        after = snap.add(doc, at["header"], ELEMENT, "::after", 60, style=PLAIN, pseudo="after")
        doc["layout"]["nodeIndex"].append(after)
        doc["layout"]["styles"].append(doc["layout"]["styles"][-1])
        self.assertEqual(problems(snap), [("outside", ["header.site-header::after"])])


class Ancestors(unittest.TestCase):
    def test_ancestor_text_any_character(self):
        for char in (" ", " ", "​", "　", "﻿", "stray"):
            with self.subTest(char=ascii(char)):
                snap, doc, at = page()
                snap.add(doc, at["main"], TEXT, "#text", 80, style=PLAIN, value=char)
                self.assertEqual(problems(snap),
                                 [("ancestor", ["main#main.container (its text)"])])

    def test_unrendered_text_ignored(self):
        snap, doc, at = page()
        snap.add(doc, at["main"], TEXT, "#text", 80, value=" ")
        snap.add(doc, at["body"], TEXT, "#text", 81, value="\n")
        self.assertEqual(problems(snap), [])

    def test_ancestor_pseudo_elements(self):
        for kind in ("before", "after", "marker", "first-letter", "check",
                     "backdrop"):
            with self.subTest(kind=kind):
                snap, doc, at = page()
                snap.add(doc, at["main"], ELEMENT, "::" + kind, 82, style=PLAIN, pseudo=kind)
                self.assertEqual(problems(snap),
                                 [("ancestor", [f"main#main.container::{kind}"])])

    def test_ancestor_pseudo_hidden_still_counts(self):
        snap, doc, at = page()
        snap.add(doc, at["body"], ELEMENT, "::before", 83, style=HIDDEN, pseudo="before")
        self.assertEqual(problems(snap), [("ancestor", ["body::before"])])

    def test_document_children(self):
        snap, doc, at = page()
        snap.add(doc, at["html"], TEXT, "#text", 84, style=PLAIN, value="x")
        self.assertEqual(problems(snap), [("ancestor", ["html (its text)"])])

    def test_document_node_not_a_finding(self):
        # The LayoutView (the document's layout object) is in every chain,
        # with Chrome's empty style row, or with a style that is visible
        # and a scroll container: neither an outside box nor ancestor paint.
        snap, _, _ = page()
        self.assertEqual(problems(snap), [])
        snap, doc, _ = page()
        row = dict(DEFAULTS, **{"overflow-x": "auto", "overflow-y": "auto"})
        doc["layout"]["styles"][0] = [snap.string(row[p])
                                      for p in sitecheck.REFLOW_SNAPSHOT_STYLES]
        self.assertEqual(problems(snap), [])

    def test_unreadable_property_fails_closed(self):
        # Chrome writes -1 for a property it cannot read; no rule accepts it.
        snap, _, _ = page(sibling={"visibility": None})
        self.assertEqual(problems(snap), [("outside", ["h1.home-title",
                                                       "h1.home-title (its text)"])])
        snap, _, _ = page(main_style={"resize": None})
        self.assertEqual(problems(snap), [("paint", ["main#main.container resize "])])


class AncestorPaint(unittest.TestCase):
    def paint(self, style, **where):
        snap, _, _ = page(**{where.get("on", "main_style"): dict(PLAIN, **style)})
        return problems(snap)

    def test_each_member(self):
        for prop, value in (("outline-style", "solid"), ("outline-style", "auto"),
                            ("text-decoration-line", "underline"),
                            ("text-decoration-line", "line-through"),
                            ("overflow-x", "scroll"), ("overflow-x", "auto"),
                            ("overflow-y", "scroll"), ("overflow-y", "auto"),
                            ("resize", "both"), ("resize", "vertical")):
            with self.subTest(prop=prop, value=value):
                self.assertEqual(self.paint({prop: value}),
                                 [("paint", [f"main#main.container {prop} {value}"])])

    def test_overflow_without_scroll_bar_passes(self):
        for axis in ("overflow-x", "overflow-y"):
            for value in ("hidden", "clip", "visible"):
                with self.subTest(axis=axis, value=value):
                    self.assertEqual(self.paint({axis: value}), [])

    def test_scrollbar_set(self):
        self.assertEqual(sitecheck.REFLOW_SCROLLBAR_OVERFLOW, frozenset({"scroll", "auto"}))

    def test_styles_read(self):
        self.assertEqual(sitecheck.REFLOW_PAINT_STYLES,
                         ("outline-style", "text-decoration-line", "overflow-x", "overflow-y",
                          "resize"))
        self.assertEqual(sitecheck.REFLOW_SNAPSHOT_STYLES,
                         ("visibility", "outline-style", "text-decoration-line",
                          "overflow-x", "overflow-y", "resize", "filter", "opacity",
                          "mask-image", "-webkit-mask-box-image-source", "clip-path",
                          "mix-blend-mode", "backdrop-filter", "will-change",
                          "view-transition-name", "-webkit-box-reflect"))

    def test_outline_on_root(self):
        self.assertEqual(self.paint({"outline-style": "dashed"}, on="root_style"),
                         [("paint", ["html outline-style dashed"])])

    def test_two_properties_two_items(self):
        self.assertEqual(self.paint({"outline-style": "solid", "resize": "both"}),
                         [("paint", ["main#main.container outline-style solid",
                                     "main#main.container resize both"])])

    def test_outside_element_paint_not_read(self):
        snap, doc, at = page(sibling=dict(HIDDEN, **{"outline-style": "solid"}))
        self.assertEqual(problems(snap), [])

    def test_region_paint_not_read(self):
        snap, doc, at = page()
        snap.add(doc, at["region"], ELEMENT, "SPAN", 90,
                 style=dict(PLAIN, **{"outline-style": "solid"}))
        self.assertEqual(problems(snap), [])

    def test_all_kinds_together(self):
        snap, doc, at = page(main_style=dict(PLAIN, **{"outline-style": "solid"}),
                             sibling=PLAIN)
        snap.add(doc, at["main"], TEXT, "#text", 80, style=PLAIN, value="x")
        snap.add(doc, at["header"], ELEMENT, "EMBED", 91, style=HIDDEN)
        self.assertEqual([kind for kind, _ in problems(snap)],
                         ["outside", "frame", "ancestor", "paint"])
        snap, doc, at = page(main_style=dict(PLAIN, **{"outline-style": "solid",
                                                       "opacity": "0.5"}), sibling=PLAIN)
        self.assertEqual([kind for kind, _ in problems(snap)],
                         ["outside", "backdrop", "paint"])


# One trigger value per member of REFLOW_BACKDROP_ROOT_STYLES (Replikanti/
# interviewscam#58 fix round 1, review finding 1), as Chrome 147 computes
# it, and the values that make no Backdrop Root.
TRIGGERS = (("filter", "opacity(1)"), ("filter", "blur(0px)"), ("opacity", "0.999"),
            ("opacity", "0"), ("mask-image", "linear-gradient(rgb(0, 0, 0), rgb(0, 0, 0))"),
            ("-webkit-mask-box-image-source", "linear-gradient(rgb(0, 0, 0), rgb(0, 0, 0))"),
            ("clip-path", "inset(0px)"), ("mix-blend-mode", "darken"),
            ("backdrop-filter", "opacity(1)"), ("will-change", "filter"),
            ("will-change", "opacity"), ("will-change", "clip-path"), ("will-change", "mask"),
            ("will-change", "backdrop-filter"), ("will-change", "mix-blend-mode"),
            ("will-change", "transform"), ("will-change", "filter, opacity"),
            ("view-transition-name", "x"), ("-webkit-box-reflect", "below 0px none"),
            ("-webkit-box-reflect", "right 0px none"))


class BackdropRoot(unittest.TestCase):
    """An ancestor of the region, the region or an element in it that is a
    Backdrop Root fails closed: a part's backdrop-filter inside it reads
    only what it paints, which the blank captures hide
    (Replikanti/interviewscam#58 fix round 1)."""

    def root(self, style, on="main_style"):
        snap, _, _ = page(**{on: dict(PLAIN, **style)})
        return problems(snap)

    def test_members(self):
        self.assertEqual(sitecheck.REFLOW_BACKDROP_ROOT_STYLES,
                         {"filter": "none", "opacity": "1", "mask-image": "none",
                          "-webkit-mask-box-image-source": "none", "clip-path": "none",
                          "mix-blend-mode": "normal", "backdrop-filter": "none",
                          "will-change": "auto", "view-transition-name": "none",
                          "-webkit-box-reflect": "none"})
        self.assertEqual({prop for prop, _ in TRIGGERS},
                         set(sitecheck.REFLOW_BACKDROP_ROOT_STYLES))

    def test_each_member(self):
        for prop, value in TRIGGERS:
            with self.subTest(prop=prop, value=value):
                self.assertEqual(self.root({prop: value}),
                                 [("backdrop", [f"main#main.container {prop} {value}"])])

    def test_each_ancestor(self):
        for on, name in (("main_style", "main#main.container"), ("root_style", "html")):
            with self.subTest(on=on):
                self.assertEqual(self.root({"clip-path": "inset(0px)"}, on=on),
                                 [("backdrop", [f"{name} clip-path inset(0px)"])])
        snap, doc, at = page()
        doc["layout"]["styles"][doc["layout"]["nodeIndex"].index(at["body"])][
            sitecheck.REFLOW_SNAPSHOT_STYLES.index("will-change")] = snap.string("opacity")
        self.assertEqual(problems(snap), [("backdrop", ["body will-change opacity"])])

    def test_clean_chain_passes(self):
        # The values that make no Backdrop Root, written out, and the
        # stacking contexts the spec does not list.
        self.assertEqual(self.root(dict(sitecheck.REFLOW_BACKDROP_ROOT_STYLES)), [])
        self.assertEqual(self.root({}), [])

    def test_root_view_transition_name(self):
        # Chrome's user-agent sheet gives <html> view-transition-name root
        # (rows oc-pass-*: every page); the root element is a Backdrop Root
        # anyway. Only there, and only that value, passes.
        self.assertEqual(sitecheck.REFLOW_ROOT_VIEW_TRANSITION_NAME, "root")
        self.assertEqual(self.root({"view-transition-name": "root"}, on="root_style"), [])
        self.assertEqual(self.root({"view-transition-name": "x"}, on="root_style"),
                         [("backdrop", ["html view-transition-name x"])])
        self.assertEqual(self.root({"filter": "blur(1px)", "view-transition-name": "root"},
                                   on="root_style"),
                         [("backdrop", ["html filter blur(1px)"])])
        self.assertEqual(self.root({"view-transition-name": "root"}),
                         [("backdrop", ["main#main.container view-transition-name root"])])

    def test_unreadable_value_fails_closed(self):
        for prop in sitecheck.REFLOW_BACKDROP_ROOT_STYLES:
            with self.subTest(prop=prop):
                self.assertEqual(self.root({prop: None}),
                                 [("backdrop", [f"main#main.container {prop} "])])

    def test_two_properties_two_items(self):
        self.assertEqual(self.root({"filter": "blur(1px)", "will-change": "filter"}),
                         [("backdrop", ["main#main.container filter blur(1px)",
                                        "main#main.container will-change filter"])])

    def test_region_and_its_content_read(self):
        # A Backdrop Root on the region or inside it holds a part in it as
        # an ancestor does (probe: the region with clip-path or opacity
        # .999 and a part inside it passed every capture).
        snap, doc, at = page()
        doc["layout"]["styles"][doc["layout"]["nodeIndex"].index(at["region"])][
            sitecheck.REFLOW_SNAPSHOT_STYLES.index("clip-path")] = snap.string("inset(0px)")
        self.assertEqual(problems(snap), [("backdrop", ["p.lead clip-path inset(0px)"])])
        snap, doc, at = page()
        span = snap.add(doc, at["region"], ELEMENT, "SPAN", 90, style=dict(PLAIN, opacity="0.5"))
        snap.add(doc, span, ELEMENT, "::before", 91, style=dict(PLAIN, filter="blur(1px)"),
                 pseudo="before")
        snap.add(doc, span, TEXT, "#text", 92, style=dict(PLAIN, opacity="0.5"), value="x")
        self.assertEqual(problems(snap), [("backdrop", ["span opacity 0.5",
                                                        "span::before filter blur(1px)"])])

    def test_outside_not_read(self):
        snap, doc, at = page(sibling=dict(HIDDEN, **{"clip-path": "inset(0px)"}))
        snap.add(doc, at["header"], ELEMENT, "SPAN", 90, style=dict(HIDDEN, opacity="0.5"))
        self.assertEqual(problems(snap), [])

    def test_backdrop_root_values_unpacked_in_order(self):
        values = [v for _p, v in sitecheck.REFLOW_BACKDROP_ROOT_STYLES.items()]
        self.assertEqual(sitecheck.backdrop_root_items("x", values), [])
        with self.assertRaises(ValueError):
            sitecheck.backdrop_root_items("x", values[:-1])


class Broken(unittest.TestCase):
    def assertBroken(self, reply, region=REGION, why=""):
        got = sitecheck.isolation_problems(reply, region)
        self.assertEqual(len(got), 1, got)
        self.assertEqual(got[0][0], "broken")
        self.assertIn(why, got[0][1][0])

    def test_region_missing(self):
        snap, _, _ = page()
        self.assertBroken(snap.reply(), region=999, why="the region is not in it")
        self.assertBroken(snap.reply(), region=None, why="the region is not in it")
        self.assertBroken(snap.reply(), region=True, why="the region is not in it")

    def test_malformed_snapshot(self):
        def edited(change):
            snap, doc, _ = page()
            reply = snap.reply()
            change(reply, doc)
            return reply

        cases = {
            "not an object": lambda r, d: r.clear() or r.update(x=1),
            "strings missing": lambda r, d: r.pop("strings"),
            "strings not text": lambda r, d: r["strings"].append(1),
            "documents empty": lambda r, d: r.update(documents=[]),
            "documents not a list": lambda r, d: r.update(documents={}),
            "a document not an object": lambda r, d: r["documents"].append(1),
            "nodes missing": lambda r, d: d.pop("nodes"),
            "layout missing": lambda r, d: d.pop("layout"),
            "parentIndex missing": lambda r, d: d["nodes"].pop("parentIndex"),
            "nodeType short": lambda r, d: d["nodes"]["nodeType"].pop(),
            "nodeName long": lambda r, d: d["nodes"]["nodeName"].append(0),
            "backendNodeId missing": lambda r, d: d["nodes"].pop("backendNodeId"),
            "a bool for an int": lambda r, d: d["nodes"]["nodeType"].__setitem__(0, True),
            "a float for an int": lambda r, d: d["nodes"]["parentIndex"].__setitem__(1, 0.0),
            "a bool for a layout entry": lambda r, d: d["layout"]["nodeIndex"].__setitem__(1, True),
            "a negative layout entry": lambda r, d: d["layout"]["nodeIndex"].__setitem__(1, -1),
            "parent after child": lambda r, d: d["nodes"]["parentIndex"].__setitem__(1, 5),
            "parent is self": lambda r, d: d["nodes"]["parentIndex"].__setitem__(1, 1),
            "parent below -1": lambda r, d: d["nodes"]["parentIndex"].__setitem__(1, -2),
            "name out of range": lambda r, d: d["nodes"]["nodeName"].__setitem__(1, 999),
            "name negative": lambda r, d: d["nodes"]["nodeName"].__setitem__(1, -1),
            "layout entry out of range": lambda r, d: d["layout"]["nodeIndex"].__setitem__(0, 999),
            "styles short": lambda r, d: d["layout"]["styles"].pop(),
            "a style row short": lambda r, d: d["layout"]["styles"][1].pop(),
            "a style out of range": lambda r, d: d["layout"]["styles"][1].__setitem__(0, 999),
            "styles not a list": lambda r, d: d["layout"].update(styles={}),
            "an element without a style": lambda r, d: d["layout"]["styles"].__setitem__(3, []),
            "an ancestor without a style": lambda r, d: d["layout"]["styles"].__setitem__(1, []),
            "a style below -1": lambda r, d: d["layout"]["styles"][1].__setitem__(0, -2),
            "a pseudoType of -1": lambda r, d: d["nodes"].update(
                pseudoType={"index": [4], "value": [-1]}),
            "an attribute below -1": lambda r, d: d["nodes"]["attributes"][1].__setitem__(1, -2),
            "pseudoType not an object": lambda r, d: d["nodes"].update(pseudoType=[]),
            "pseudoType lengths": lambda r, d: d["nodes"]["pseudoType"]["index"].append(1),
            "pseudoType out of range": lambda r, d: d["nodes"].update(
                pseudoType={"index": [999], "value": [0]}),
            "attributes odd": lambda r, d: d["nodes"]["attributes"][1].append(0),
            "attributes short": lambda r, d: d["nodes"]["attributes"].pop(),
            "attributes not a list": lambda r, d: d["nodes"].update(attributes={}),
            "contentDocumentIndex out of range": lambda r, d: d["nodes"].update(
                contentDocumentIndex={"index": [999], "value": [1]}),
            "contentDocumentIndex not an object": lambda r, d: d["nodes"].update(
                contentDocumentIndex=[]),
        }
        for name, change in cases.items():
            with self.subTest(name=name):
                self.assertBroken(edited(change), why="the DOM snapshot cannot be read")
        for reply in (None, [], "x", 1):
            with self.subTest(reply=reply):
                self.assertBroken(reply, why="the DOM snapshot cannot be read")

    def test_unexpected_error_fails_closed(self):
        # The snapshot is checked before it is read, so no reply reaches
        # these; any that a later edit lets through still fails closed.
        snap, _, _ = page()
        for error in (TypeError, ValueError, KeyError, IndexError, AttributeError):
            with self.subTest(error=error.__name__):
                with mock.patch.object(sitecheck, "snapshot_rare", side_effect=error("x")):
                    self.assertBroken(snap.reply(), why=f"cannot be read: {error.__name__}")

    def test_optional_tables_absent(self):
        snap, doc, _ = page(sibling=PLAIN)
        doc["nodes"].pop("pseudoType")
        doc["nodes"].pop("attributes")
        self.assertEqual(problems(snap), [("outside", ["h1", "h1 (its text)"])])


class Messages(unittest.TestCase):
    def test_named_cap(self):
        items = [f"div{i}" for i in range(12)]
        text = sitecheck.isolation_message("outside", items, "a region")
        self.assertIn("'div9' and 2 more (12 in all)", text)
        self.assertNotIn("'div10'", text)
        self.assertEqual(sitecheck.REFLOW_NAMED, 10)

    def test_named_at_cap(self):
        text = sitecheck.reflow_named([f"div{i}" for i in range(10)])
        self.assertTrue(text.endswith("'div9' (10 in all)"), text)

    def test_prefixes(self):
        for kind, prefix in (("broken", "(isolation) "), ("outside", "(isolation) "),
                             ("frame", "(isolation) "), ("blank", "(isolation) "),
                             ("stripes", "(isolation) "), ("backdrop", "(isolation) "),
                             ("ancestor", "(isolation) "), ("paint", "(ancestor paint) ")):
            with self.subTest(kind=kind):
                self.assertTrue(sitecheck.isolation_message(kind, ["x"], "r").startswith(prefix))
        self.assertTrue(sitecheck.reflow_animation_message("after the hiding", "r", ["a"])
                        .startswith("(animation) after the hiding of r"))

    def test_stripes_message(self):
        text = sitecheck.isolation_message("stripes", ["1 pixel(s) off"], "r")
        self.assertEqual(text, "(isolation) with every element hidden and the canvas forced "
                               "to the palette stripes, the slice of r is not the stripes "
                               "(1 pixel(s) off): a part that no element's visibility "
                               "reaches filters or blends what lies below it (a "
                               "backdrop-filter, a mix-blend-mode), so the region's pixels "
                               "are not compared")

    def test_backdrop_message(self):
        text = sitecheck.isolation_message("backdrop", ["main clip-path inset(0px)"], "r")
        self.assertEqual(text, "(isolation) r, an ancestor of it or an element in it is a "
                               "Backdrop Root: 'main clip-path inset(0px)' (1 in all); a part "
                               "inside a Backdrop Root that filters what lies below it (a "
                               "backdrop-filter) reads only what that root paints, which the "
                               "blank captures hide, so the stripes cannot reach the filter "
                               "and the region's pixels are not compared; the templates give "
                               "the regions and their ancestors none")

    def test_names_defanged(self):
        text = sitecheck.isolation_message("outside", ["p.lead"], "r")
        self.assertIn("'p[.]lead' (1 in all)", text)



VALUES = {"outline-style": "none", "text-decoration-line": "none", "overflow-x": "visible",
          "overflow-y": "visible", "resize": "none"}


def read(label, **values):
    """One read of the isolate step: [label, the closed-list values]."""
    full = dict(VALUES, **{k.replace("_", "-"): v for k, v in values.items()})
    return [label, [full[p] for p in sitecheck.REFLOW_PAINT_STYLES]]


class PseudoPaint(unittest.TestCase):
    def test_each_member_on_each_pseudo_element(self):
        for pseudo in ("::first-line", "::first-letter"):
            for prop, value in (("outline-style", "solid"), ("text-decoration-line", "underline"),
                                ("overflow-x", "scroll"), ("overflow-x", "auto"),
                                ("overflow-y", "scroll"), ("overflow-y", "auto"),
                                ("resize", "both")):
                with self.subTest(pseudo=pseudo, prop=prop, value=value):
                    label = "main#main.container" + pseudo
                    self.assertEqual(sitecheck.pseudo_paint_items([read(label, **{prop: value})]),
                                     [f"{label} {prop} {value}"])

    def test_nothing_painted(self):
        self.assertEqual(sitecheck.pseudo_paint_items([read("main::first-line"),
                                                       read("body::first-letter",
                                                            overflow_x="hidden")]), [])
        self.assertEqual(sitecheck.pseudo_paint_items([]), [])

    def test_read_of_another_shape_fails_closed(self):
        bad = "an ancestor pseudo-element read of another shape"
        for entry in (["main::first-line"], ["main", ["none"] * 4], [1, ["none"] * 5],
                      ["main", ["none"] * 4 + [None]], "main", None):
            with self.subTest(entry=entry):
                self.assertEqual(sitecheck.pseudo_paint_items([entry]), [bad])
        self.assertEqual(sitecheck.pseudo_paint_items({"x": 1}), [bad])


GROUND = (0xF3, 0xF6, 0xFC)


def encode(rows, width, channels=3):
    """A base64 8-bit PNG of decoded rows, RGB (3 channels) or RGBA (4)."""
    raw = b"".join(b"\x00" + bytes(row) for row in rows)

    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body)))

    data = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, len(rows), 8,
                                         2 if channels == 3 else 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
    return base64.b64encode(data).decode()


def png(width=40, height=20, pixel=GROUND, marks=()):
    """A base64 RGB PNG of one colour with (x, y, colour) marks."""
    rows = []
    for y in range(height):
        row = bytearray(bytes(pixel) * width)
        for mx, my, colour in marks:
            if my == y:
                row[mx * 3:mx * 3 + 3] = bytes(colour)
        rows.append(row)
    return encode(rows, width)


# The stripes of the third blank capture (Replikanti/interviewscam#58), an
# own copy of the order ADR-0005 Numbers records, so the captures below do
# not come from the module under test.
ORDER = ("#0F172A", "#F3F6FC", "#C2410C", "#EEF2F9", "#2350C8", "#FFFFFF", "#8592A6",
         "#FFEAD5", "#475569", "#E3EAFB", "#1E3A8A", "#DCE3EF", "#9A3412")
RGB = [tuple(bytes.fromhex(c[1:])) for c in ORDER]


def stripe_rows(width=40, height=20, phase=0, wide=1):
    """The decoded RGB rows of the forced stripes: pixel x shows colour
    (x // wide + phase) mod 13 of ORDER, as lists of (r, g, b)."""
    return [[RGB[(x // wide + phase) % len(RGB)] for x in range(width)] for _ in range(height)]


def stripes(width=40, height=20, phase=0, channels=3, marks=(), rows=None, wide=1):
    """A base64 PNG of the forced stripes (or of rows, lists of (r, g, b)),
    RGB or RGBA with alpha 0x80, with (x, y, colour) marks."""
    rows = [list(r) for r in (rows or stripe_rows(width, height, phase, wide))]
    for mx, my, colour in marks:
        rows[my][mx] = tuple(colour)
    alpha = b"\x80" if channels == 4 else b""
    return encode([b"".join(bytes(px) + alpha for px in row) for row in rows],
                  len(rows[0]), channels)


def blurred(rows, band):
    """rows with a 3-tap horizontal box blur over the rows of band (edges
    clamped), as a CSS blur() of what lies below would draw it."""
    out = [list(r) for r in rows]
    for y in band:
        row, width = rows[y], len(rows[y])
        out[y] = [tuple(round(sum(row[min(max(x + d, 0), width - 1)][c] for d in (-1, 0, 1)) / 3)
                        for c in range(3)) for x in range(width)]
    return out


def moved(colour, by, channel=0):
    """colour with one channel moved by by, down when it can go down."""
    c = list(colour)
    c[channel] = c[channel] - by if c[channel] >= by else c[channel] + by
    return tuple(c)


BLACK, WHITE = (0, 0, 0), (255, 255, 255)


class Canvas(unittest.TestCase):
    def test_forced_colours(self):
        self.assertEqual(sitecheck.REFLOW_BLANK_CANVAS, ("#000000", "#ffffff"))

    def test_canvas_alone(self):
        self.assertIsNone(sitecheck.pixel_canvas(png(pixel=BLACK), "#000000"))
        self.assertIsNone(sitecheck.pixel_canvas(png(pixel=WHITE), "#ffffff"))

    def test_tolerance_bounds(self):
        self.assertIsNone(sitecheck.pixel_canvas(png(pixel=BLACK, marks=[(3, 4, (8, 0, 0))]),
                                                 "#000000"))
        self.assertEqual(sitecheck.pixel_canvas(png(pixel=BLACK, marks=[(3, 4, (9, 0, 0))]),
                                                "#000000"),
                         "1 pixel(s) off the forced canvas colour #000000, x 3 to 3, y 4 to 4 "
                         "of the slice, by up to 9 of 255")

    def test_ground_eraser_shows_on_a_forced_canvas(self):
        # Paint in the page's canvas colour is uniform against itself and
        # off both forced colours (review run 2, finding 1).
        band = [(x, y, GROUND) for y in range(5, 9) for x in range(40)]
        self.assertIsNone(sitecheck.pixel_canvas(png(marks=band), "#f3f6fc"))
        for pixel, colour in ((BLACK, "#000000"), (WHITE, "#ffffff")):
            with self.subTest(colour=colour):
                got = sitecheck.pixel_canvas(png(pixel=pixel, marks=band), colour)
                self.assertTrue(got.startswith(f"160 pixel(s) off the forced canvas colour "
                                               f"{colour}, x 0 to 39, y 5 to 8"), got)

    def test_few_rows_mostly_overprint(self):
        # Two rows almost wholly overprint beside 18 canvas rows: the
        # reference is the forced colour, never a majority of any kind.
        marks = [(x, y, (0xDD, 0, 0)) for y in (6, 7) for x in range(38)]
        got = sitecheck.pixel_canvas(png(pixel=BLACK, marks=marks), "#000000")
        self.assertEqual(got, "76 pixel(s) off the forced canvas colour #000000, x 0 to 37, "
                              "y 6 to 7 of the slice, by up to 221 of 255")

    def test_whole_slice_another_colour(self):
        got = sitecheck.pixel_canvas(png(pixel=GROUND), "#000000")
        self.assertTrue(got.startswith("800 pixel(s) off"), got)


class Pattern(unittest.TestCase):
    """pixel_pattern, the reader of the third blank capture: the canvas
    forced to 1 px stripes of the palette (Replikanti/interviewscam#58)."""

    def off(self, shot):
        return sitecheck.pixel_pattern(shot)

    def test_pattern_is_the_palette(self):
        tokens = tomllib.loads((ROOT / "data" / "tokens.toml").read_text(encoding="utf-8"))
        opaque = {v.upper() for v in tokens["color"].values() if len(v) == 7}
        pattern = sitecheck.REFLOW_BLANK_PATTERN
        self.assertEqual(len(pattern), 13)
        self.assertEqual(len(set(pattern)), len(pattern))
        self.assertEqual({c.upper() for c in pattern}, opaque)
        self.assertEqual(tuple(c.upper() for c in pattern), ORDER)

    def test_pattern_neighbours(self):
        rgb = [bytes.fromhex(c.lstrip("#")) for c in sitecheck.REFLOW_BLANK_PATTERN]
        n = len(rgb)
        neighbour = min(max(abs(a - b) for a, b in zip(rgb[i], rgb[(i + 1) % n]))
                        for i in range(n))
        second = min(max(abs(left + right - 2 * own) for left, own, right in
                         zip(rgb[i - 1], rgb[i], rgb[(i + 1) % n])) for i in range(n))
        self.assertEqual((neighbour, second), (122, 244))

    def test_pattern_css_round_trip(self):
        css = sitecheck.REFLOW_BLANK_PATTERN_CSS
        found = re.fullmatch(r"linear-gradient\(90deg,(.*)\) 0 0/(\d+)px 1px", css)
        self.assertIsNotNone(found, css)
        stops = [re.fullmatch(r"(#[0-9A-Fa-f]{6}) (\d+)(?:px)? (\d+)px", part)
                 for part in found.group(1).split(",")]
        self.assertTrue(all(stops), css)
        self.assertEqual([(m.group(1), int(m.group(2)), int(m.group(3))) for m in stops],
                         [(c, i, i + 1) for i, c in enumerate(sitecheck.REFLOW_BLANK_PATTERN)])
        self.assertEqual(int(found.group(2)), len(sitecheck.REFLOW_BLANK_PATTERN))
        # No quote or backslash: the blank step reads it as a JSON string.
        self.assertEqual(json.loads(json.dumps(css)), css)
        self.assertNotRegex(css, r'["\\]')

    def test_every_phase(self):
        for width in (1, 12, 13, 14, 40, 412):
            for phase in range(13):
                with self.subTest(width=width, phase=phase):
                    self.assertIsNone(self.off(stripes(width=width, height=4, phase=phase)))

    def test_stripes_tolerance_bounds(self):
        at = moved(RGB[3], 8)
        self.assertIsNone(self.off(stripes(marks=[(3, 4, at)])))
        above = moved(RGB[3], 9)
        self.assertEqual(self.off(stripes(marks=[(3, 4, above)])),
                         "1 pixel(s) off the forced stripes, x 3 to 3, y 4 to 4 of the slice, "
                         "by up to 9 of 255")

    def test_each_colour_moved(self):
        for i, colour in enumerate(ORDER):
            for channel in range(3):
                with self.subTest(colour=colour, channel=channel):
                    rows = stripe_rows()
                    for by, fails in ((8, False), (9, True)):
                        edited = [[moved(px, by, channel) if px == RGB[i] else px for px in row]
                                  for row in rows]
                        got = self.off(stripes(rows=edited))
                        if fails:
                            self.assertIsNotNone(got)
                            self.assertTrue(got.endswith("by up to 9 of 255"), got)
                        else:
                            self.assertIsNone(got)

    def test_blurred_band_fails(self):
        got = self.off(stripes(rows=blurred(stripe_rows(), range(5, 9))))
        self.assertIsNotNone(got)
        self.assertTrue(got.startswith("160 pixel(s) off the forced stripes, x 0 to 39, "
                                       "y 5 to 8 of the slice"), got)

    def test_brightness_band_fails(self):
        rows = stripe_rows()
        for y in range(5, 9):
            rows[y] = [tuple(min(255, 20 * v) for v in px) for px in rows[y]]
        got = self.off(stripes(rows=rows))
        self.assertIsNotNone(got)
        self.assertIn(", y 5 to 8 of the slice", got)

    def test_shifted_band_fails(self):
        rows = stripe_rows()
        rows[5:9] = stripe_rows(height=4, phase=1)
        got = self.off(stripes(rows=rows))
        self.assertIsNotNone(got)
        self.assertTrue(got.startswith("160 pixel(s) off the forced stripes, x 0 to 39, "
                                       "y 5 to 8 of the slice"), got)

    def test_whole_slice_shift_is_a_phase(self):
        # A shift of the whole slice by whole pixels is another phase, which
        # passes by design (the root box offset by a page margin).
        for shift in (1, 6, 12):
            with self.subTest(shift=shift):
                self.assertIsNone(self.off(stripes(rows=stripe_rows(phase=shift))))

    def test_marks_at_the_edges(self):
        mark = (0x60, 0x60, 0x60)
        for x, y in ((0, 7), (39, 7), (17, 0), (17, 19)):
            with self.subTest(x=x, y=y):
                got = self.off(stripes(marks=[(x, y, mark)]))
                self.assertIsNotNone(got)
                self.assertTrue(got.startswith(f"1 pixel(s) off the forced stripes, x {x} to "
                                               f"{x}, y {y} to {y} of the slice"), got)

    def test_zero_height_slice_passes(self):
        # QA survivor q20: a capture with no row has no pixel off the
        # stripes, as pixel_canvas reads it; the inner clip is at least
        # 1 px high, so no pinned region reaches it.
        self.assertIsNone(self.off(encode([], 40)))

    def test_off_count_reads_every_channel(self):
        # QA survivor q21: a pixel off its stripe in one channel alone
        # counts in the total, whichever channel it is.
        for channel in range(3):
            with self.subTest(channel=channel):
                got = self.off(stripes(marks=[(3, 4, moved(RGB[3], 9, channel))]))
                self.assertEqual(got, "1 pixel(s) off the forced stripes, x 3 to 3, y 4 to 4 "
                                      "of the slice, by up to 9 of 255")

    def test_flat_capture_fails(self):
        # A page rule that outranks the forced background leaves the canvas
        # flat, which fails closed.
        for pixel in (WHITE, GROUND, RGB[0]):
            with self.subTest(pixel=pixel):
                self.assertIsNotNone(self.off(png(pixel=pixel)))

    def test_wider_stripes_fail(self):
        for wide in (2, 3):
            with self.subTest(wide=wide):
                self.assertIsNotNone(self.off(stripes(wide=wide)))

    def test_rgba_alpha_ignored(self):
        self.assertIsNone(self.off(stripes(channels=4)))
        self.assertIsNone(self.off(stripes(channels=4, phase=7, width=29)))
        got = self.off(stripes(channels=4, marks=[(3, 4, moved(RGB[3], 9))]))
        self.assertEqual(got, "1 pixel(s) off the forced stripes, x 3 to 3, y 4 to 4 of the "
                              "slice, by up to 9 of 255")


REGION_ROW = {"kind": "a pinned line", "label": "p.lead", "index": 0, "controls": 0,
              "misses": [], "over": [], "pseudo": [], "top": 0, "height": 10, "left": 0,
              "width": 40, "content": True}
SHOWN = png(marks=[(x, 3, (0x0F, 0x17, 0x2A)) for x in range(5, 30)])
STRIPES = stripes()
# The visual viewport of a page scrolled to its top: x, y, width, height.
VIEW = [0, 0, 320, 640]


NO_WORDS = {"words": []}


class FakeTools:
    """The DevTools calls reflow_hits makes, answered from a scenario: the
    extras of each step mode, the snapshot, the region, the answer of the
    word script (no words by default), and the nine screenshots of a slice
    (shots: as rendered, hidden outside, every element hidden on black, on
    white and on the stripes, then the paint check's three; bare: the one
    after the ink step), and the widths of the page and of the emulated
    viewport."""

    def __init__(self, extras=None, snapshot=None, shots=None, region=None, page_width=320,
                 screen=320, words=NO_WORDS, bare=None):
        # An override replaces keys of the default extra, not the whole dict,
        # so a scenario names only what it changes (the :hover read is [],
        # the visual viewport VIEW); a list answers the calls of that mode
        # one by one, as given.
        defaults = {"freeze": {"running": [], "hover": [], "view": VIEW},
                    "isolate": {"moved": False, "running": [], "rules": 1, "lines": [],
                                "hover": [], "view": VIEW},
                    "ink": {"rules": 1},
                    "blank": {"rules": 2},
                    "unisolate": {"moved": False, "running": [], "sheets": True,
                                  "focus": True, "hover": [], "view": VIEW}}
        self.extras = {}
        for mode, extra in defaults.items():
            over = (extras or {}).get(mode, {})
            # A broken isolate answers nothing else, as the page does.
            self.extras[mode] = (over if isinstance(over, list) or "broken" in over
                                 else dict(extra, **over))
        self.snapshot = snapshot if snapshot is not None else page()[0].reply()
        self.shots = list(shots or [SHOWN, SHOWN, png(pixel=BLACK), png(pixel=WHITE), STRIPES,
                                    SHOWN, png(), SHOWN])
        self.regions = [dict(REGION_ROW, **(region or {}))]
        self.width = {"page": page_width, "screen": screen}
        self.words, self.bare, self.inked = words, bare or png(), False
        self.calls, self.clips, self.modes, self.path = [], [], [], False

    def send(self, method, params=None, session=None, budget=None):
        params = params or {}
        self.calls.append(method)
        if method == "Runtime.evaluate" and not params.get("returnByValue"):
            return {"result": {"objectId": "o1"}}
        if method == "DOM.describeNode":
            return {"described": {"backendNodeId": REGION}}
        if method == "DOMSnapshot.captureSnapshot":
            return self.snapshot
        if method == "Page.captureScreenshot":
            self.clips.append(params["clip"])
            if self.inked:
                self.inked = False
                return {"data": self.bare}
            return {"data": self.shots.pop(0)}
        if method != "Runtime.evaluate":
            return {}
        expression = params["expression"]
        if "window.__iscRegions = regions" in expression:
            return {"result": {"value": [dict(region) for region in self.regions]}}
        if expression == sitecheck.REFLOW_PAGE_WIDTH_SCRIPT:
            self.calls.append("page width")
            return {"result": {"value": dict(self.width)}}
        if "window.__iscInk" in expression:
            self.calls.append("words")
            return {"result": {"value": self.words}}
        if "return {vh: innerHeight}" in expression:
            return {"result": {"value": {"vh": 640}}}
        found = re.search(r'var mode = "(\w+)"', expression)
        mode = found.group(1) if found else None
        self.modes.append(mode)
        self.inked = mode == "ink"
        value = {"x": 0, "y": 0, "vh": 640, "saved": None, "extra": {}}
        if mode == "ink" and not self.path:
            pass  # No isolate gave the page a path to the region: no sheet.
        elif mode in self.extras:
            # A list answers the calls of that mode one by one.
            answer = self.extras[mode]
            value["extra"] = answer.pop(0) if isinstance(answer, list) else answer
            if mode == "isolate":
                self.path = "broken" not in value["extra"]
        elif mode == "hide":
            value["saved"] = [["", ""], ["", ""], False]
        return {"result": {"value": value}}


def run(tools):
    return counted(tools)[1]


def counted(tools):
    """(the number of regions reflow_hits counts as checked, its findings)."""
    findings = sitecheck.Findings()
    count = sitecheck.reflow_hits(tools, "s", findings, "w")
    return count, findings.items


PIXELS = "(occlusion) the pixels of"


class Plumbing(unittest.TestCase):
    """reflow_hits against FakeTools: each guard reports and blocks the
    comparison of the slice; a paint-only finding does not block it."""

    def test_clean_slice(self):
        self.assertEqual(run(FakeTools()), [])

    def test_restore_checked(self):
        for extra, lost in (({"sheets": False}, "its stylesheets did not come back"),
                            ({"focus": False}, "the focus did not come back"),
                            ({"sheets": None}, "its stylesheets did not come back"),
                            ({"focus": None}, "the focus did not come back")):
            with self.subTest(extra=extra):
                back = {"moved": False, "running": [], "sheets": True, "focus": True,
                        "hover": [], "view": VIEW}
                back.update(extra)
                for key in [k for k, v in back.items() if v is None]:
                    del back[key]
                # Replaced whole, so a key left out stays out (an override
                # of FakeTools merges per key and would put it back).
                tools = FakeTools()
                tools.extras["unisolate"] = back
                items = run(tools)
                self.assertEqual(len(items), 1, items)
                self.assertIn("was not restored after the captures", items[0])
                self.assertIn(lost, items[0])

    def differing(self, extras=None, snapshot=None):
        # The hidden capture differs from the rendered one, so a slice that
        # is compared gives the pixel finding.
        return run(FakeTools(extras, snapshot, [SHOWN, png(), png(pixel=BLACK),
                                                png(pixel=WHITE), STRIPES, SHOWN, png(),
                                                SHOWN]))

    def test_compared_when_clean(self):
        items = self.differing()
        self.assertEqual(len(items), 1, items)
        self.assertIn(PIXELS, items[0])

    def test_each_guard_reports_and_blocks(self):
        moved = "moved when everything outside it was hidden"
        cases = (
            ({"freeze": {"running": ["CSSAnimation of h1"]}}, "(animation) before the first capture"),
            ({"isolate": {"moved": False, "running": ["CSSTransition of h1"], "rules": 1}},
             "(animation) after the hiding"),
            ({"unisolate": {"moved": False, "running": ["CSSTransition of h1"], "sheets": True,
                            "focus": True}}, "(animation) at the second capture"),
            ({"isolate": {"moved": True, "running": [], "rules": 1}}, moved),
            ({"unisolate": {"moved": True, "running": [], "sheets": True, "focus": True}}, moved),
            ({"isolate": {"broken": "the region is not in the document's element tree"}},
             "(isolation)"),
            ({"isolate": {"moved": False, "running": [], "rules": 0}}, "rules, not 1, so everything outside"),
            ({"blank": {"rules": 1}}, "that hides every element"),
        )
        for extras, text in cases:
            with self.subTest(text=text):
                items = self.differing(extras)
                self.assertTrue(any(text in item for item in items), items)
                self.assertFalse(any(PIXELS in item for item in items), items)

    def test_moved_reported_once(self):
        items = self.differing({"isolate": {"moved": True, "running": [], "rules": 1},
                                "unisolate": {"moved": True, "running": [], "sheets": True,
                                              "focus": True}})
        self.assertEqual(sum("moved when everything" in item for item in items), 1, items)

    def test_snapshot_problems_block_but_paint_does_not(self):
        snap, _, _ = page(sibling=PLAIN)
        items = self.differing(snapshot=snap.reply())
        self.assertTrue(any("still show" in item for item in items), items)
        self.assertFalse(any(PIXELS in item for item in items), items)
        snap, _, _ = page(main_style=dict(PLAIN, **{"outline-style": "solid"}))
        items = self.differing(snapshot=snap.reply())
        self.assertTrue(any("(ancestor paint)" in item for item in items), items)
        self.assertTrue(any(PIXELS in item for item in items), items)
        snap, _, _ = page(main_style=dict(PLAIN, **{"clip-path": "inset(0px)"}))
        items = self.differing(snapshot=snap.reply())
        self.assertTrue(any("is a Backdrop Root: 'main#main[.]container clip-path inset(0px)'"
                            in item for item in items), items)
        self.assertFalse(any(PIXELS in item for item in items), items)
        snap, doc, at = page()
        snap.add(doc, at["region"], ELEMENT, "SPAN", 90, style=dict(PLAIN, opacity="0.5"))
        items = self.differing(snapshot=snap.reply())
        self.assertTrue(any("is a Backdrop Root: 'span opacity 0[.]5'" in item
                            for item in items), items)
        self.assertFalse(any(PIXELS in item for item in items), items)

    def test_first_line_paint_reported_not_blocking(self):
        lines = [read("main#main.container::first-line", text_decoration_line="line-through")]
        items = self.differing({"isolate": {"moved": False, "running": [], "rules": 1,
                                            "lines": lines}})
        self.assertTrue(any("'main#main[.]container::first-line text-decoration-line "
                            "line-through'" in item for item in items), items)
        self.assertTrue(any(PIXELS in item for item in items), items)

    def test_blank_captures_must_be_the_forced_canvas(self):
        band = [(x, 5, GROUND) for x in range(40)]
        for shots, colour in (
                ([png(pixel=BLACK, marks=band), png(pixel=WHITE)], "#000000"),
                ([png(pixel=BLACK), png(pixel=WHITE, marks=band)], "#ffffff")):
            with self.subTest(colour=colour):
                items = run(FakeTools(shots=[SHOWN, png()] + shots
                                      + [STRIPES, SHOWN, png(), SHOWN]))
                self.assertTrue(any("with every element hidden, the slice of" in item
                                    and f"forced canvas colour {colour}" in item
                                    for item in items), items)
                self.assertFalse(any(PIXELS in item for item in items), items)

    def test_blank_finding_once_per_slice(self):
        band = [(x, 5, GROUND) for x in range(40)]
        items = run(FakeTools(shots=[SHOWN, png(), png(pixel=BLACK, marks=band),
                                     png(pixel=WHITE, marks=band), STRIPES, SHOWN, png(),
                                     SHOWN]))
        self.assertEqual(sum("with every element hidden" in item for item in items), 1, items)

    def spied(self, tools):
        """The saved value of every blank step tools is asked for, in order,
        and the findings."""
        asked = []
        send = tools.send

        def spy(method, params=None, session=None, budget=None):
            found = re.search(r'var mode = "blank", saved = ("[^"]*")', (params or {}).get(
                "expression", ""))
            if found:
                asked.append(found.group(1))
            return send(method, params, session, budget)

        tools.send = spy
        return asked, run(tools)

    def test_blank_capture_asks_for_each_canvas(self):
        asked, items = self.spied(FakeTools())
        self.assertEqual(items, [])
        self.assertEqual(asked, ['"#000000"', '"#ffffff"',
                                 json.dumps(sitecheck.REFLOW_BLANK_PATTERN_CSS)])

    def test_stripes_capture_must_be_the_stripes(self):
        band = blurred(stripe_rows(), range(5, 9))
        items = run(FakeTools(shots=[SHOWN, png(), png(pixel=BLACK), png(pixel=WHITE),
                                     stripes(rows=band), SHOWN, png(), SHOWN]))
        self.assertEqual(sum("is not the stripes" in item for item in items), 1, items)
        self.assertTrue(any(": (isolation) with every element hidden and the canvas forced "
                            "to the palette stripes, the slice of" in item
                            and "160 pixel(s) off the forced stripes" in item
                            for item in items), items)
        self.assertFalse(any(PIXELS in item for item in items), items)

    def test_stripes_sheet_rules_checked(self):
        # QA survivor q11: only the third blank answer (the stripes) holds
        # another number of rules; the flats pass, so the stripes step
        # alone must report it, and the capture is not read as stripes.
        items = self.differing({"blank": [{"rules": 2}, {"rules": 2}, {"rules": 1}]})
        self.assertEqual(sum("the stylesheet that hides every element for" in item
                             and "holds '1' rules, not 2" in item for item in items), 1, items)
        self.assertFalse(any("is not the stripes" in item for item in items), items)
        self.assertFalse(any(PIXELS in item for item in items), items)

    def test_stripes_not_asked_after_a_flat_finding(self):
        band = [(x, 5, GROUND) for x in range(40)]
        for shots, want in (
                ([png(pixel=BLACK, marks=band), png(pixel=WHITE)], ['"#000000"']),
                ([png(pixel=BLACK), png(pixel=WHITE, marks=band)], ['"#000000"', '"#ffffff"'])):
            with self.subTest(want=want):
                asked, items = self.spied(FakeTools(shots=[SHOWN, png()] + shots
                                                    + [STRIPES, SHOWN, png(), SHOWN]))
                self.assertEqual(asked, want)
                self.assertFalse(any("is not the stripes" in item for item in items), items)

    def test_scroll_lands_on_a_whole_pixel(self):
        tools = FakeTools(region={"top": 10.6})
        scrolled = []
        send = tools.send

        def spy(method, params=None, session=None, budget=None):
            expression = (params or {}).get("expression", "")
            if 'var mode = "scroll"' in expression:
                scrolled.append(re.findall(r"window\.scrollTo\(0, [^;]*\);", expression))
            return send(method, params, session, budget)

        tools.send = spy
        run(tools)
        # One slice, from top + height - size (10.6 + 10 - 10 in floats).
        y = json.dumps(10.6 + REGION_ROW["height"] - REGION_ROW["height"])
        self.assertTrue(y.startswith("10.6"), y)
        self.assertEqual(scrolled, [[f"window.scrollTo(0, Math.floor({y}));"]])

    HOVER_PHASES = (("freeze", "before the first capture"),
                    ("isolate", "after the hiding"),
                    ("unisolate", "after the second capture"))

    def test_hover_each_read_reports_and_blocks(self):
        # The pointer rests on the page at one read: one (isolation) finding
        # with that phase's wording, and the pixels are not compared
        # (Replikanti/interviewscam#55).
        for mode, phase in self.HOVER_PHASES:
            with self.subTest(mode=mode):
                items = self.differing({mode: {"hover": ["button"]}})
                self.assertEqual(len(items), 1, items)
                self.assertIn("w: (isolation) ", items[0])
                self.assertIn(f"{phase} of ", items[0])
                self.assertIn("'button' (1 in all)", items[0])
                self.assertIn(":hover", items[0])
                self.assertNotIn(PIXELS, items[0])

    def test_hover_one_finding_per_read(self):
        items = self.differing({mode: {"hover": ["button"]} for mode, _ in self.HOVER_PHASES})
        self.assertEqual(len(items), 3, items)
        for (_, phase), item in zip(self.HOVER_PHASES, items):
            self.assertIn(phase, item)

    def test_hover_html_alone_is_a_finding(self):
        # Inside the viewport html stays hovered even over a bare spot, so
        # only an empty set passes.
        for mode, _ in self.HOVER_PHASES:
            with self.subTest(mode=mode):
                items = self.differing({mode: {"hover": ["html"]}})
                self.assertEqual(len(items), 1, items)
                self.assertIn("'html' (1 in all)", items[0])

    def test_hover_unreadable_fails_closed(self):
        for mode, phase in self.HOVER_PHASES:
            for how, value in (("missing", None), ("null", None), ("string", "button"),
                               ("number", 1), ("dict", {"0": "button"})):
                with self.subTest(mode=mode, how=how):
                    tools = FakeTools(shots=[SHOWN, png(), png(pixel=BLACK), png(pixel=WHITE),
                                             STRIPES, SHOWN, png(), SHOWN])
                    if how == "missing":
                        del tools.extras[mode]["hover"]
                    else:
                        tools.extras[mode]["hover"] = value
                    items = run(tools)
                    self.assertEqual(len(items), 1, items)
                    self.assertIn("w: (isolation) ", items[0])
                    self.assertIn(f"was not read {phase}", items[0])
                    self.assertNotIn(PIXELS, items[0])

    def test_hover_names_capped(self):
        names = [f"div{i}" for i in range(12)]
        text = sitecheck.reflow_hover_message("after the hiding", "a region", names)
        self.assertTrue(text.startswith("(isolation) after the hiding of a region, "), text)
        self.assertIn("'div9' and 2 more (12 in all)", text)
        self.assertNotIn("'div10'", text)
        self.assertIn("Replikanti/interviewscam#55", text)

    def test_hover_not_read_after_broken_isolate(self):
        # The broken branch returns no :hover; the one broken finding stands.
        tools = FakeTools()
        tools.extras["isolate"] = {"broken": "the region is not in the document's element tree"}
        items = run(tools)
        self.assertEqual(len(items), 1, items)
        self.assertIn("so everything outside it cannot be hidden", items[0])

    def test_kept_focus_not_restored(self):
        items = run(FakeTools({"unisolate": {"moved": False, "running": [], "sheets": True,
                                             "focus": False,
                                             "focusWas": "h2#search-answer-heading",
                                             "focusNow": "body"}}))
        self.assertEqual(len(items), 1, items)
        self.assertIn("the focus did not come back (focus on 'h2#search-answer-heading' "
                      "before, on 'body' after)", items[0])


SHOT = "Page.captureScreenshot"


def differing_shots():
    """The hidden capture differs from the rendered one, so a slice that is
    compared gives the pixel finding."""
    return [SHOWN, png(), png(pixel=BLACK), png(pixel=WHITE), STRIPES, SHOWN, png(), SHOWN]


class PageWidth(unittest.TestCase):
    """reflow_hits captures no region of a page wider than the emulated
    viewport, whoever calls it (Replikanti/interviewscam#77)."""

    def test_page_width_bound_inclusive(self):
        for width in (300, 320):
            with self.subTest(width=width):
                tools = FakeTools(page_width=width)
                self.assertEqual(counted(tools), (1, []))
                self.assertEqual(tools.calls.count(SHOT), 9)
                self.assertEqual(tools.calls.count("page width"), 1)
                self.assertLess(tools.calls.index("page width"), tools.calls.index(SHOT))

    def test_wide_page_captures_nothing(self):
        for width in (321, 320.5, 705):
            with self.subTest(width=width):
                tools = FakeTools(shots=differing_shots(), page_width=width)
                tools.regions.append(dict(REGION_ROW, label="h1", index=1))
                self.assertEqual(counted(tools), (0, [
                    f"FAIL: w: (1) the page is {width} CSS px wide at a 320 px viewport, so "
                    "captures of its regions are not comparable (Replikanti/interviewscam#76); its "
                    "regions were not captured"]))
                self.assertNotIn(SHOT, tools.calls)

    def test_width_is_the_emulated_viewports(self):
        self.assertEqual(counted(FakeTools(page_width=412, screen=412)), (1, []))
        count, items = counted(FakeTools(page_width=413, screen=412))
        self.assertEqual((count, len(items)), (0, 1), items)
        self.assertIn("(1) the page is 413 CSS px wide at a 412 px viewport", items[0])

    def test_page_width_unreadable_fails_closed(self):
        for how, value in (("missing", None), ("null", None), ("text", "320"), ("bool", True)):
            with self.subTest(how=how):
                tools = FakeTools(page_width=value)
                if how == "missing":
                    del tools.width["page"]
                count, items = counted(tools)
                self.assertEqual((count, len(items)), (0, 1), items)
                self.assertIn("(1) the page is ", items[0])
                self.assertIn("; its regions were not captured", items[0])
                self.assertNotIn(SHOT, tools.calls)

    def test_viewport_width_unreadable_ends_the_run(self):
        for how, value in (("missing", None), ("null", None), ("text", "320"), ("bool", True),
                           ("float", 320.0)):
            with self.subTest(how=how):
                tools = FakeTools(page_width=1, screen=value)
                if how == "missing":
                    del tools.width["screen"]
                with self.assertRaisesRegex(sitecheck.UsageError, "viewport.* on w "):
                    run(tools)
                self.assertNotIn(SHOT, tools.calls)

    def test_width_not_read_without_a_capture(self):
        # Nothing is captured of a page without a region, or with only empty
        # ones (the production /a-z/ list before M5), so its width decides
        # nothing here and the count stays.
        empty = dict(REGION_ROW, height=0, content=False)
        narrow = dict(REGION_ROW, width=0, content=False)
        for regions in ([], [empty], [narrow], [empty, narrow]):
            with self.subTest(regions=len(regions)):
                tools = FakeTools(page_width=705)
                tools.regions = regions
                self.assertEqual(counted(tools), (len(regions), []))
                self.assertNotIn("page width", tools.calls)
        # One region with a box is enough, wherever it stands in the list.
        for regions in ([empty, REGION_ROW], [REGION_ROW, empty]):
            with self.subTest(boxed=regions.index(REGION_ROW)):
                tools = FakeTools(page_width=705)
                tools.regions = regions
                count, items = counted(tools)
                self.assertEqual((count, len(items)), (0, 1), items)

    def test_hit_findings_stand_on_a_wide_page(self):
        # Geometry is no capture: a covered control, a layer, a
        # pseudo-element and text without a box are still named.
        tools = FakeTools(page_width=705, region={
            "controls": 1, "misses": ["a hits div"], "over": ["div.x"], "pseudo": ["p::before"]})
        tools.regions.append(dict(REGION_ROW, label="h1", index=1, height=0))
        count, items = counted(tools)
        self.assertEqual((count, len(items)), (0, 5), items)
        for text in ("(1) the page is 705 CSS px wide at a 320 px viewport",
                     "'div[.]x' lies over a pinned line", "the pseudo-element 'p::before'",
                     "(hit) in a pinned line ('p[.]lead'), the centre of 'a hits div'",
                     "(paint) a pinned line ('h1') holds text or controls but has no box"):
            self.assertEqual(sum(text in item for item in items), 1, (text, items))
        self.assertNotIn(SHOT, tools.calls)


class View(unittest.TestCase):
    """The captured slice lies wholly inside the visual viewport at each of
    the three reads around the pair of captures, or the pair is not compared
    (Replikanti/interviewscam#77)."""

    PHASES = Plumbing.HOVER_PHASES
    OUTSIDE = "lies outside the visual viewport"

    def differing(self, view, region=None):
        """view: the read of every step, or a dict with some steps' reads."""
        if not isinstance(view, dict):
            view = {mode: view for mode, _ in self.PHASES}
        tools = FakeTools({mode: {"view": seen} for mode, seen in view.items()},
                          shots=differing_shots(), region=region)
        return tools, run(tools)

    def test_view_edges_inclusive(self):
        # The slice covers x 100 to 140 and y 200 to 210.
        region = {"left": 100, "top": 200}
        for name, touching, beyond in (
                ("left", [100, 0, 320, 640], [101, 0, 320, 640]),
                ("top", [0, 200, 320, 640], [0, 201, 320, 640]),
                ("right", [0, 0, 140, 640], [0, 0, 139, 640]),
                ("bottom", [0, 0, 320, 210], [0, 0, 320, 209])):
            with self.subTest(edge=name, view="touching"):
                _, items = self.differing(touching, region)
                self.assertEqual(len(items), 1, items)
                self.assertIn(PIXELS, items[0])
            with self.subTest(edge=name, view="beyond"):
                _, items = self.differing(beyond, region)
                self.assertEqual(len(items), 3, items)
                for item in items:
                    self.assertIn("the captured slice (x 100 to 140, y 200 to 210 of the "
                                  f"page) {self.OUTSIDE} (x {beyond[0]} to "
                                  f"{beyond[0] + beyond[2]}, y {beyond[1]} to "
                                  f"{beyond[1] + beyond[3]})", item)

    def test_view_no_tolerance(self):
        # A fraction of a pixel is outside, and the finding prints it.
        _, items = self.differing({"freeze": [0.0000001, 0, 320, 640]})
        self.assertEqual(len(items), 1, items)
        self.assertIn("(x 1e-07 to 320.0000001, y 0 to 640)", items[0])

    def test_view_each_read_reports_and_blocks(self):
        for mode, phase in self.PHASES:
            with self.subTest(mode=mode):
                _, items = self.differing({mode: [0, 5, 320, 640]})
                self.assertEqual(items, [
                    f"FAIL: w: (isolation) {phase} of a pinned line ('p[.]lead'), the captured "
                    "slice (x 0 to 40, y 0 to 10 of the page) lies outside the visual viewport "
                    "(x 0 to 320, y 5 to 645), where a capture can show an old raster tile, so "
                    "the region's pixels are not compared (Replikanti/interviewscam#77)"])

    def test_view_unreadable_fails_closed(self):
        for mode, phase in self.PHASES:
            for how, value in (("missing", None), ("null", None), ("three", [0, 0, 320]),
                               ("five", [0, 0, 320, 640, 1]), ("text", [0, 0, "320", 640]),
                               ("null inside", [0, 0, 320, None]), ("bool", [False, 0, 320, 640]),
                               ("string", "0000"), ("dict", {"0": 0})):
                with self.subTest(mode=mode, how=how):
                    tools = FakeTools(shots=differing_shots())
                    if how == "missing":
                        del tools.extras[mode]["view"]
                    else:
                        tools.extras[mode]["view"] = value
                    items = run(tools)
                    self.assertEqual(len(items), 1, items)
                    self.assertIn(f"w: (isolation) {phase} of ", items[0])
                    self.assertIn("the visual viewport was not read", items[0])
                    self.assertIn("Replikanti/interviewscam#77", items[0])

    def test_view_full_height_slice_at_a_fraction(self):
        # The scroll step lands on y 10; the pair's clip is whole pixels.
        tools, items = self.differing([0, 10, 320, 640], {"top": 10.6, "height": 640})
        self.assertEqual(len(items), 1, items)
        self.assertIn(PIXELS, items[0])
        self.assertEqual((tools.clips[0]["y"], tools.clips[0]["height"]), (11, 639))

    def test_view_read_for_every_slice(self):
        # Two slices, y 0 to 640 and y 360 to 1000: the view holds the first
        # alone, so each of the three reads reports the second and its pair,
        # which differs here, is not compared.
        tools = FakeTools(shots=[SHOWN, SHOWN, png(pixel=BLACK), png(pixel=WHITE), STRIPES,
                                 SHOWN, png(), SHOWN] + differing_shots(),
                          region={"height": 1000})
        items = run(tools)
        self.assertEqual(tools.calls.count(SHOT), 18)
        self.assertEqual(len(items), 3, items)
        for (_, phase), item in zip(self.PHASES, items):
            self.assertIn(f"(isolation) {phase} of ", item)
            self.assertIn("(x 0 to 40, y 360 to 1000 of the page) " + self.OUTSIDE, item)

    def test_view_region_left_of_the_page(self):
        # The clip starts at the page's edge and keeps the region's width, so
        # it reaches past the viewport: a finding, which no template meets.
        _, items = self.differing(VIEW, {"left": -30, "width": 350})
        self.assertEqual(len(items), 3, items)
        for item in items:
            self.assertIn("(x 0 to 350, y 0 to 10 of the page) " + self.OUTSIDE, item)

    def test_view_not_read_after_broken_isolate(self):
        tools = FakeTools(shots=differing_shots())
        tools.extras["isolate"] = {"broken": "the region is not in the document's element tree",
                                   "view": [0, 5, 320, 640]}
        items = run(tools)
        self.assertEqual(len(items), 1, items)
        self.assertIn("so everything outside it cannot be hidden", items[0])

    def test_view_read_in_page_coordinates(self):
        # The clip of a capture is in page coordinates, so the view is read
        # with pageLeft and pageTop; offsetLeft and offsetTop count from the
        # layout viewport, 0 on a scrolled page. Read once per step, after
        # the blur, after the hiding and while everything is still hidden.
        script = sitecheck.REFLOW_REGION_PAINT_SCRIPT
        self.assertIn("var v = window.visualViewport;\n"
                      "    return v ? [v.pageLeft, v.pageTop, v.width, v.height] : null;", script)
        self.assertNotIn("offsetLeft", script)
        self.assertNotIn("offsetTop", script)
        self.assertEqual(script.count("view()"), 4)
        order = [script.index(text) for text in (
            "function view()", "f.blur();", "hover: hovered(), view: view()};",
            "extra = {broken:", "= window.__iscSheets.concat([sheet]);",
            "lines: lines, hover: hovered(), view: view()};", 'mode === "unisolate"',
            "extra.view = view();", "if (sheets) document.adoptedStyleSheets = sheets;")]
        self.assertEqual(order, sorted(order))


if __name__ == "__main__":
    unittest.main()
