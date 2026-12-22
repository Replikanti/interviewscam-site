"""The load every reflow page waits for, and what the check says about a
page it ran a script on too early, in tools/sitecheck.py
(Replikanti/interviewscam#48).

Why it exists: the load was the first Page.loadEventFired after the
navigate, whichever document fired it. After a hand-over to /a-z/ that was
now and then the event of /a-z/, so case (8) ran its scripts on a Home that
was still parsing: a page script threw, a first focus fetched nothing, a
submit never reached the form. No row of reflow-search can pin that (no
tree edit makes the order of two documents' events certain), so PageLoad
holds it on the real DevTools client and canned messages: the load that
ends the wait is the one of the navigation's own frame and loader.
SearchHome holds the refusal of a Home that is not complete, on every open,
and the facts about Home that two findings print; PageScriptError what the
message of a throwing page script says.

Run by `bash tools/selftest.sh` (suite `reflow-isolation`, which discovers
tests/reflow) as python3 -I -B -m unittest, locally and in CI, without a
browser. The reflow-search rows pin what Chrome does.
"""

import importlib.util
import json
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]
TREE = ROOT / "tests" / "fixtures" / "reflow" / "pass-search"
ORIGIN = "http://127.0.0.1:9"
SESSION = "page-session"


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sitecheck = load("sitecheck_page_load", ROOT / "tools" / "sitecheck.py")

UNREADABLE = object()


class ThrowingPage:
    """Runtime.evaluate answers for a script that throws: the first with
    details, the next (the page's path and readyState) with page."""

    def __init__(self, details, page="/ loading"):
        self.details, self.page = details, page
        self.expressions = []

    def send(self, method, params=None, session=None, budget=None):
        assert method == "Runtime.evaluate" and session == SESSION
        self.expressions.append(params["expression"])
        if len(self.expressions) == 1:
            return {"exceptionDetails": self.details}
        if self.page is UNREADABLE:
            raise sitecheck.UsageError("reflow: Runtime.evaluate failed: no context")
        if isinstance(self.page, dict):
            return self.page
        return {"result": {"value": self.page}}


def thrown(**changes):
    """exceptionDetails as Chrome sends them, with changes; a None leaves the
    key out."""
    details = {"text": "Uncaught", "lineNumber": 4, "columnNumber": 10,
               "exception": {"description": "TypeError: no focus\n    at <anonymous>:5:11"}}
    details.update(changes)
    return {key: value for key, value in details.items() if value is not None}


class PageScriptError(unittest.TestCase):
    def message(self, details, page="/ loading", **kwargs):
        tools = ThrowingPage(details, page)
        with self.assertRaises(sitecheck.UsageError) as caught:
            sitecheck.reflow_value(tools, SESSION, "script()", "public/index.html", **kwargs)
        self.assertEqual(tools.expressions,
                         ["script()", "location.pathname + ' ' + document.readyState"])
        return str(caught.exception)

    def test_names_script_error_position_and_page(self):
        self.assertEqual(
            self.message(thrown(), what="SEARCH_FOCUS_SCRIPT"),
            "reflow: SEARCH_FOCUS_SCRIPT failed on public/index.html: Uncaught: "
            "'TypeError: no focus' at line 5, column 11 (page '/ loading')")

    def test_page_unreadable(self):
        for page in (UNREADABLE, {"exceptionDetails": {"text": "Uncaught"}}):
            self.assertTrue(self.message(thrown(), page).endswith(
                " at line 5, column 11 (page ?)"))

    def test_without_description(self):
        for exception in (None, {}, {"description": ""}, {"description": 7}):
            self.assertEqual(
                self.message(thrown(exception=exception)),
                "reflow: a page script failed on public/index.html: Uncaught "
                "at line 5, column 11 (page '/ loading')")

    def test_without_position(self):
        for changes in ({"lineNumber": None}, {"columnNumber": None}, {"lineNumber": "4"},
                        {"columnNumber": "10"}):
            self.assertTrue(self.message(thrown(**changes)).endswith(
                "'TypeError: no focus' at line ? (page '/ loading')"))

    def test_description_defanged(self):
        live = "ht" + "tps://app.example/join"
        got = self.message(thrown(exception={"description": f"Error: {live} {'x' * 300}"}),
                           f"/{live} loading")
        self.assertIn("Error: hxxps://app[.]example/join xxx", got)
        self.assertIn("(page '/hxxps://app[.]example/join loading')", got)
        self.assertNotIn(live, got)
        # At most 200 characters of the description.
        self.assertIn("x...' at line", got)
        self.assertNotIn("x" * 200, got)

    def test_default_name(self):
        self.assertTrue(self.message(thrown()).startswith(
            "reflow: a page script failed on public/index.html: "))


# Each page script search_case evaluates, as a tag the fake reads back (the
# format keys of the real scripts kept, so the % formatting works).
SCRIPTS = {
    "SEARCH_SETUP_SCRIPT": "setup %(marker)s %(ids)s",
    "SEARCH_STATE_SCRIPT": "state %(ids)s %(marker)s",
    "SEARCH_DOUBLE_SCRIPT": "double %(first)s %(second)s",
    "SEARCH_FOCUS_SCRIPT": "focus",
    "SEARCH_BUTTON_SCRIPT": "button",
    "SEARCH_A_Z_SCRIPT": "a-z",
    "REFLOW_PAGE_WIDTH_SCRIPT": "page-width",
}


class FakeHome:
    """The DevTools calls search_case makes, on a Home whose setup and focus
    replies are setup and focus, whose first focus fetches the feed only
    with feed. The first leaves queries hand over to /a-z/; a later one
    gets no answer."""

    def __init__(self, setups, focus, feed, leaves):
        self.events = []
        self.setups, self.focus, self.feed = list(setups), focus, feed
        self.leaves = leaves
        self.opens = 0
        self.pending = None

    def load(self, url):
        return None

    def evaluate(self, expression):
        tag = expression.split(" ", 1)[0]
        if tag == "page-width":
            return dict.fromkeys(("page", "screen"), sitecheck.SEARCH_VIEWPORT[0])
        if tag == "a-z":
            return {"entries": []}
        if tag == "setup":
            self.opens += 1
            return self.setups[min(self.opens, len(self.setups)) - 1]
        if tag == "focus":
            if self.feed:
                self.events.append({
                    "method": "Network.requestWillBeSent", "sessionId": SESSION,
                    "params": {"request": {"url": ORIGIN + "/" + sitecheck.SEARCH_FEED_REL}}})
            return self.focus
        if tag == "button":
            return {"hit": True, "x": 10, "y": 10}
        if tag == "state":
            if self.leaves:
                self.leaves -= 1
                return {"path": sitecheck.A_Z_PATH}
            return {"marker": True, "submits": 0, "busy": False}
        return {}

    def send(self, method, params=None, session=None, budget=None):
        if method == "Runtime.evaluate":
            return {"result": {"value": self.evaluate(params["expression"])}}
        return {}

    def _write(self, method, params, session):
        self.pending = params["expression"]

    def _answer(self, method, budget, ticks=None, on_wait=None):
        return {"result": {"value": self.evaluate(self.pending)}}

    def wait_event(self, method, session):
        raise sitecheck.NoAnswerError("no event")


def home(ready="complete", form=True):
    return {"form": form, "sections": {}, "ready": ready, "path": "/"}


def run_case(setups, focus, feed=True, leaves=0):
    tools = FakeHome(setups, focus, feed, leaves)
    findings = sitecheck.Findings()
    patches = [mock.patch.object(sitecheck, name, value) for name, value in SCRIPTS.items()]
    patches.append(mock.patch.object(sitecheck, "REFLOW_TIMEOUT", 0.05))
    if leaves:
        # The row handover-entry-not-on-a-z: /a-z/ lacks the first record, so
        # the first queries of the tree hand over.
        a_z_paths = sitecheck.a_z_paths
        patches.append(mock.patch.object(sitecheck, "a_z_paths", lambda text: a_z_paths(
            text.replace("<li><a href=/reports/meetfix/>", "<li hidden><a href=/x/>"))))
    for patch in patches:
        patch.start()
    try:
        sitecheck.search_case(tools, SESSION, findings, TREE, ORIGIN, tools.load)
    finally:
        for patch in patches:
            patch.stop()
    return tools, findings


class SearchHome(unittest.TestCase):
    FOCUS = {"focused": True, "hasFocus": False, "ready": "complete"}

    def test_home_not_complete_is_refused(self):
        bare = home()
        del bare["ready"]
        for setup, shown in ((home("loading"), "'loading'"),
                             (home("interactive"), "'interactive'"), (bare, "'None'")):
            with self.assertRaises(sitecheck.UsageError) as caught:
                run_case([setup], self.FOCUS)
            self.assertIn(f"reflow: case (8) Home was {shown} (page '/') when its load "
                          "had ended; ", str(caught.exception))

    def test_every_open_is_checked(self):
        # leaves=1: the open after a hand-over; 0: the open of the double
        # submit, after the last query.
        for leaves in (1, 0):
            with self.assertRaises(sitecheck.UsageError) as caught:
                run_case([home(), home("interactive")], self.FOCUS, leaves=leaves)
            self.assertIn("Home was 'interactive' (page '/')", str(caught.exception))

    def one(self, findings, text):
        found = [f for f in findings.items if text in f]
        self.assertEqual(len(found), 1, findings.items[:3])
        return found[0]

    def test_no_feed_finding_names_home(self):
        _, findings = run_case([home("complete")], self.FOCUS, feed=False)
        self.assertTrue(self.one(findings, "the first focus of #q requested no ").endswith(
            "while the visitor types (ADR-0005 part 4) (Home was 'complete' at setup, form "
            "seen; 'complete' at the focus, document.hasFocus() false)"), findings.items[0])

    def test_no_submit_finding_names_home(self):
        # The facts are those of the last open, the one the query ran on.
        focus = dict(self.FOCUS, hasFocus=True, ready="ht" + "tps://a.example")
        _, findings = run_case([home("complete"), home("complete", form=False)], focus, leaves=1)
        self.assertTrue(self.one(findings, "the submit never reached the form").endswith(
            "the later queries are not run (Home was 'complete' at setup, form not seen; "
            "'hxxps://a[.]example' at the focus, document.hasFocus() true)"), findings.items[0])


def own(frame="f1", loader="l2", name="load", session=SESSION):
    """The lifecycle event of the navigation, or of another one's."""
    return {"method": "Page.lifecycleEvent", "sessionId": session,
            "params": {"frameId": frame, "loaderId": loader, "name": name, "timestamp": 1}}


class PageLoad(unittest.TestCase):
    REPLY = {"id": 1, "result": {"frameId": "f1", "loaderId": "l2"}}

    def setUp(self):
        read_fd, self.to_client = os.pipe()
        self.from_client, write_fd = os.pipe()
        self.tools = sitecheck.DevTools(write_fd, read_fd)
        self.addCleanup(self.tools.close)
        self.addCleanup(os.close, self.to_client)
        self.addCleanup(os.close, self.from_client)

    def run_load(self, *messages):
        """page_load on the messages, all in the pipe before it starts."""
        for message in messages:
            os.write(self.to_client, json.dumps(message).encode() + b"\0")
        with mock.patch.object(sitecheck, "REFLOW_TIMEOUT", 0.05):
            return sitecheck.page_load(self.tools, SESSION, ORIGIN + "/")

    def no_load(self, *messages):
        with self.assertRaises(sitecheck.NoAnswerError):
            self.run_load(*messages)

    def ignored(self, event):
        """event does not end the wait, and the own load after it does."""
        self.no_load(self.REPLY, event)
        self.assertEqual(self.tools.events, [event])
        reply = dict(self.REPLY, id=2)
        self.assertIsNone(self.run_load(reply, event, own()))
        self.assertEqual(self.tools.events, [event])

    def test_stale_load_event_does_not_end_the_wait(self):
        stale = [{"method": "Page.loadEventFired", "sessionId": SESSION,
                  "params": {"timestamp": 1}}, own(loader="l1")]
        self.no_load(*stale, self.REPLY)
        self.assertIsNone(self.run_load(*stale, dict(self.REPLY, id=2), own()))
        self.assertEqual(self.tools.events, stale)

    def test_own_load_event_before_the_reply_counts(self):
        self.assertIsNone(self.run_load(own(), self.REPLY))
        self.assertEqual(self.tools.events, [])
        sent = json.loads(os.read(self.from_client, 1 << 16).rstrip(b"\0"))
        self.assertEqual((sent["method"], sent["params"], sent["sessionId"]),
                         ("Page.navigate", {"url": ORIGIN + "/"}, SESSION))

    def test_other_name_does_not_end_the_wait(self):
        self.ignored(own(name="DOMContentLoaded"))

    def test_other_frame_does_not_end_the_wait(self):
        self.ignored(own(frame="f2"))

    def test_other_loader_does_not_end_the_wait(self):
        self.ignored(own(loader="l1"))

    def test_other_session_does_not_end_the_wait(self):
        self.ignored(own(session="other"))

    def test_error_text_returned_without_wait(self):
        reply = {"id": 1, "result": {"frameId": "f1", "loaderId": "l2",
                                     "errorText": "net::ERR_ABORTED"}}
        self.assertEqual(self.run_load(reply), "net::ERR_ABORTED")
        self.assertEqual(self.run_load({"id": 2, "result": {"frameId": "f1", "errorText": "x"}}),
                         "x")

    def test_reply_without_loader_id_refused(self):
        for n, extra in enumerate(({}, {"loaderId": ""}), 1):
            with self.assertRaises(sitecheck.UsageError) as caught:
                self.run_load({"id": n, "result": {"frameId": "f1", **extra}},
                              own(), own(loader=""))
            self.assertNotIsInstance(caught.exception, sitecheck.NoAnswerError)
            self.assertIn("no loaderId", str(caught.exception))

    def test_events_before_the_navigation_are_dropped(self):
        self.tools.events.append(own())
        self.no_load(self.REPLY)
        self.assertEqual(self.tools.events, [])

    def test_no_load_event_is_no_answer(self):
        self.no_load(self.REPLY)


if __name__ == "__main__":
    unittest.main()
