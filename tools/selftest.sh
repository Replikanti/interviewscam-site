#!/usr/bin/env bash
# Self-test: prove every check fires in both directions.
#
# For every tests/fixtures/<check>/<pass|fail>-<case>/ it runs the matching
# check on that directory, with the same function tools/check.sh uses:
#   pass-<case>  must exit 0.
#   fail-<case>  must exit non-zero AND print the substring in its
#                expect.txt, so a check that fails for the wrong reason
#                (a crash, a missing tool) does not count as a pass.
#   A pass-<case> with an expect.txt must also print that substring, so a
#   pass that checked nothing (zero records, zero artifacts) is caught.
#
# html fixtures need the Nu Html Checker and reflow fixtures the runner's
# Google Chrome, which run only in CI (GITHUB_ACTIONS=true; ADR-0002 part 1,
# ADR-0003 part 6). Outside CI they print the NOT RUN line; in CI the
# self-test fails unless every html and every reflow fixture ran.
#
# Usage: bash tools/selftest.sh [--only SUITE[,SUITE...]]
#
# --only runs the named suites alone (Replikanti/interviewscam#40, ADR-0008
# part 4); a suite is the first path segment of the rows it prints. CI
# always runs every suite (wiring/selftest-no-args).

SELFTEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/check.sh
source "$SELFTEST_ROOT/tools/check.sh"

FIXTURES="$SELFTEST_ROOT/tests/fixtures"
# REFLOW_ISOLATION_CASES (Replikanti/interviewscam#66): an inventory of the
# cases each tests/reflow module runs, <module>:<cases>, checked exactly by
# reflow-isolation/case-pin. A PR that adds or removes a case there updates
# its count in the same diff; removing a module or a case is then an edit
# under tools/ (a safety-net change), not a quiet deletion.
REFLOW_ISOLATION_CASES=(test_cells:15 test_css_states:10 test_element_states:22 test_hover_rules:59 test_isolation:116 test_legibility:22 test_page_load:20 test_region_cells:71 test_region_words:34 test_search_stop:7 test_stacking:4 test_style:56)
# The version the synthetic Lighthouse reports in tests/fixtures/lighthouse/
# carry. Fixed, not the pin, so a Lighthouse upgrade does not touch them.
LIGHTHOUSE_FIXTURE_VERSION=13.6.0

# guard_env <fixture dir>: read <dir>/env.txt into GUARD_ENV. Only HUGO_*
# assignments are accepted (any name Hugo reads, with a delimiter other than
# _ too), so a fixture cannot change anything else.
guard_env() {
  GUARD_ENV=()
  [[ -f "$1/env.txt" ]] || return 0
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" =~ ^HUGO[^=]+= ]] || return 1
    GUARD_ENV+=("$line")
  done < "$1/env.txt"
}

# launch_dump_has <output> <attempt> <line>: the Chrome log dump of that
# launch in sitecheck reflow's output (from its "reflow: Chrome log of
# launch N of 2 (" header to the next "reflow: " line) contains the line.
launch_dump_has() {
  awk -v head="reflow: Chrome log of launch $2 of 2 (" -v want="$3" '
    index($0, head) == 1 { on = 1; next }
    on && index($0, "reflow: ") == 1 { on = 0 }
    on && $0 == want { found = 1 }
    END { exit !found }' "$1"
}

# logs_moved <path log> <glob>: the stub logged exactly two log files (its
# stderr on each launch), each matches the glob, and the directory of each
# is gone now that sitecheck reflow has returned.
logs_moved() {
  local log n=0
  [[ -f "$1" ]] || return 1
  while read -r log; do
    # shellcheck disable=SC2053 # $2 is a glob pattern on purpose
    [[ "$log" == $2 && ! -e "${log%/*}" ]] || return 1
    n=$((n + 1))
  done <"$1"
  [[ $n -eq 2 ]]
}

# members_runner <sitecheck.py> <members table>: runs every row of the table
# through the real cmd_literals and checks coverage (literals-members lines
# below). LITERALS_MEMBERS_COVERAGE_ONLY=1 checks coverage alone. -B: no
# tools/__pycache__.
members_runner() {
  python3 -I -B - "$1" "$2" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import os
import re
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)

# A row whose set is `+` adds one more file (its file and content columns)
# to the row above it, for a case that needs a partial (M3 PR 9 fix round 1).
rows, extra = [], {}
for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines():
    if line and not line.startswith("#"):
        row = line.split("\t")
        if row[0] == "+" and len(row) == 6 and rows:
            extra.setdefault(id(rows[-1]), []).append((row[2], row[3]))
        else:
            rows.append(row)
covered = {}
for row in rows:
    if len(row) != 6 or row[0] == "+":
        print(f"FAIL literals-members/table: malformed row {row!r}")
        continue
    set_name, member, rel, content, expect, count = row
    covered.setdefault(set_name, set()).add(member)
    if os.environ.get("LITERALS_MEMBERS_COVERAGE_ONLY"):
        continue
    name = f"literals-members/{set_name}/{member}"
    with tempfile.TemporaryDirectory() as root:
        for file_rel, file_content in [(rel, content)] + extra.get(id(row), []):
            path = Path(root) / file_rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(file_content + "\n", encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_literals(argparse.Namespace(root=root))
    output = buffer.getvalue()
    findings = sum(line.startswith("FAIL: ") for line in output.splitlines())
    if rc == 1 and expect in output and findings == int(count):
        print(f"ok   {name} (failed as expected: {expect})")
    else:
        print(f"FAIL {name}: expected exit 1, {count} finding(s) and '{expect}'; "
              f"got exit {rc}, {findings} finding(s); output:")
        for out_line in output.splitlines():
            print(f"     | {out_line}")
# The flagging sets, taken from the code, and their pinned numbers.
EXPECTED_FLAGGING_SETS = 19
EXPECTED_PASSING_SETS = 38
EXPECTED_DERIVED_MEMBERS = {"RAWTEXT_END_TAG": 10, "LITERALS_META_PLAIN_NAMES": 5,
                            "LITERALS_META_PLAIN_PROPERTIES": 6,
                            "LITERALS_META_PLAIN_HTTP_EQUIV": 1, "PAGE_MEMBERS": 16,
                            "SINK_KINDS": 27, "JS_SUFFIXES": 2}
names = {n for n, v in vars(sitecheck).items()
         if n.startswith(("LITERALS_", "CSS_")) and isinstance(v, (set, frozenset, dict, tuple))}
passing = set(sitecheck.LITERALS_PASSING_SETS)
flagging = sorted(names - passing)
missing = []
if not rows:
    missing.append("the table has no rows")
for name in sorted(passing - names):
    missing.append(f"LITERALS_PASSING_SETS names {name}, which tools/sitecheck.py does not define")
if len(flagging) != EXPECTED_FLAGGING_SETS:
    missing.append(f"tools/sitecheck.py has {len(flagging)} flagging sets, not the pinned "
                   f"{EXPECTED_FLAGGING_SETS} ({', '.join(flagging)}); update the pin with rows")
if len(passing) != EXPECTED_PASSING_SETS:
    missing.append(f"LITERALS_PASSING_SETS has {len(passing)} names, not the pinned "
                   f"{EXPECTED_PASSING_SETS}")
# Sets with no LITERALS_/CSS_ name: the members of the raw-text end-tag rule
# (RAWTEXT_END_TAG, review7 A1) are read from its pattern, so a name added to
# the pattern needs a row too (review8 A3).
derived = {}
end_names = re.search(r"\(([a-z|]+)\)", sitecheck.RAWTEXT_END_TAG.pattern)
derived["RAWTEXT_END_TAG"] = set(end_names.group(1).split("|")) if end_names else set()
# M3 PR 9 fix round 1 (review 1, QA): the two passing sets of the meta
# content (a row per name shows by its count that the content is no visible
# attribute), the page members of the print sinks (a row per member pins
# its value kind, so cutting or remapping one changes the row's finding),
# and every value kind the page text rejects (a row per kind, so a kind
# added to LITERALS_PRINT_SOURCES["text"] turns its row red).
derived["LITERALS_META_PLAIN_NAMES"] = set(sitecheck.LITERALS_META_PLAIN_NAMES)
derived["LITERALS_META_PLAIN_HTTP_EQUIV"] = set(sitecheck.LITERALS_META_PLAIN_HTTP_EQUIV)
# Replikanti/interviewscam#44: the link preview properties whose content is
# no text, a row per key as for the names.
derived["LITERALS_META_PLAIN_PROPERTIES"] = set(sitecheck.LITERALS_META_PLAIN_PROPERTIES)
derived["PAGE_MEMBERS"] = set(sitecheck.PAGE_MEMBERS)
derived["SINK_KINDS"] = set(sitecheck.SINK_KINDS) - set(
    sitecheck.LITERALS_PRINT_SOURCES["text"]) - set(sitecheck.SINK_REPORTED)
# M3 PR 9 fix round 2 (delta review 4): the script suffixes, which the pin
# and the LITERALS_RESOURCE_TARGETS rule share, a row per suffix.
derived["JS_SUFFIXES"] = set(sitecheck.JS_SUFFIXES)
for source, kinds in sitecheck.LITERALS_PRINT_SOURCES.items():
    for kind in sorted(set(kinds) - set(sitecheck.SINK_KINDS)):
        missing.append(f"LITERALS_PRINT_SOURCES[{source!r}] holds {kind!r}, which is not "
                       "on SINK_KINDS")
for set_name, pinned in EXPECTED_DERIVED_MEMBERS.items():
    if len(derived[set_name]) != pinned:
        missing.append(f"{set_name} has {len(derived[set_name])} members, not the pinned "
                       f"{pinned}; update the pin with rows")
for set_name in flagging + sorted(derived):
    real = derived[set_name] if set_name in derived else set(getattr(sitecheck, set_name))
    members = covered.get(set_name, set())
    if not real:
        missing.append(f"{set_name} is empty")
    if not members:
        missing.append(f"{set_name} has no rows")
    for member in sorted(real - members):
        missing.append(f"{set_name} member {member!r} has no row")
    for member in sorted(members - real):
        missing.append(f"{set_name} has no member {member!r} any more")
for set_name in sorted(set(covered) - set(flagging) - set(derived) - {"branch"}):
    missing.append(f"{set_name} is not a flagging set of tools/sitecheck.py")
if "branch" not in covered:
    missing.append("no branch rows")
if missing:
    print("FAIL literals-members/coverage: " + "; ".join(missing))
else:
    print(f"ok   literals-members/coverage (every member of the {len(flagging)} flagging "
          f"sets has a fail row; {len(rows)} rows)")
PY
}

# feed_fields_runner <sitecheck.py> <fields table> <base case> <schema dir>:
# render rule 12 field by field (M3 PR 8 review 4). Every row of the table
# sets one field of one entry of the base case's public/feed.json to another
# value and runs the real cmd_render on a copy, which must exit 1 with
# exactly the findings the row names; feed-fields/coverage fails when a
# field the rule compares (the keys of feed_report_entry and
# feed_campaign_entry on the base records, and the schema's entry
# properties) has no row, or a row names a field neither has.
# feed-fields/field-set-test-schema (#30 Known limit 3) runs rule 12's
# field-set branch, which the real schema shadows (rule 11 rejects a missing
# or extra field first): against a copy of the schema directory in which
# reports[].evidence is optional and reports[].x_test is allowed, a feed
# entry without evidence and with x_test must give exactly the two
# field-set findings. feed-fields/license-* (Replikanti/interviewscam#19)
# run render rule 13's schema branches of the licence tie the same way: a
# test schema with a license const missing or not a string, a terms_url
# const that is not /data-feed/ with a fragment, or an id, name or url
# outside FEED_LICENCES (the feed set to it, so rule 11 passes), must give
# exactly the findings its row names. The
# test schemas live only in a temporary directory
# of this runner; check.sh always passes "$CHECK_ROOT/schema".
# FEED_FIELDS_COVERAGE_ONLY=1 checks coverage alone. -B: no
# tools/__pycache__.
feed_fields_runner() {
  python3 -I -B - "$1" "$2" "$3" "$4" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
table, base, schema_dir = Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])


def render(root, schemas):
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        rc = sitecheck.cmd_render(argparse.Namespace(
            records=str(root), schemas=str(schemas), fixtures=None, no_feed=False,
            no_search=True, no_report_pins=True, no_intake=True, public=str(root / "public")))
    output = buffer.getvalue()
    return rc, output, sum(line.startswith("FAIL: ") for line in output.splitlines())


def judge(name, rc, output, findings, expects, count):
    if rc == 1 and findings == count and all(e in output for e in expects):
        print(f"ok   {name} (failed as expected: {expects[0]})")
    else:
        print(f"FAIL {name}: expected exit 1, {count} finding(s) and {expects!r}; "
              f"got exit {rc}, {findings} finding(s); output:")
        for line in output.splitlines():
            print(f"     | {line}")


def with_feed(root, change):
    path = root / "public" / "feed.json"
    feed = json.loads(path.read_text(encoding="utf-8"))
    change(feed)
    path.write_text(json.dumps(feed, sort_keys=True, separators=(",", ":"),
                               ensure_ascii=False), encoding="utf-8")


rows = [line.split("\t") for line in table.read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")]
covered = {"reports": set(), "campaigns": set()}
for row in rows:
    if len(row) != 6 or row[0] not in covered:
        print(f"FAIL feed-fields/table: malformed row {row!r}")
        continue
    kind, slug, field, value, expect, count = row
    covered[kind].add(field)
    if os.environ.get("FEED_FIELDS_COVERAGE_ONLY"):
        continue
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)

        def change(feed, kind=kind, slug=slug, field=field, value=value):
            entry = next(e for e in feed[kind] if e.get("slug") == slug)
            entry[field] = json.loads(value)
        with_feed(root, change)
        rc, output, findings = render(root, schema_dir)
    judge(f"feed-fields/{kind}/{field}", rc, output, findings, [expect], int(count))

# The fields rule 12 compares, taken from the code and the schema.
findings = sitecheck.Findings()
records = sitecheck.load_records(base, schema_dir, findings)
reports = [r for r in records if r.section == "reports"]
campaigns = [r for r in records if r.section == "campaigns"]
schema = json.loads((schema_dir / sitecheck.FEED_SCHEMA).read_text(encoding="utf-8"))
compared = {"reports": set(), "campaigns": set()}
if reports and campaigns and not findings.items:
    compared["reports"] = set(sitecheck.feed_report_entry(reports[0]))
    compared["campaigns"] = set(sitecheck.feed_campaign_entry(campaigns[0], reports))
for kind in compared:
    compared[kind] |= set(schema["properties"][kind]["items"]["properties"])
missing = []
if not reports or not campaigns or findings.items:
    missing.append(f"the base case {base.name} needs a report and a campaign record and "
                   "no record finding")
for kind in compared:
    for field in sorted(compared[kind] - covered[kind]):
        missing.append(f"{kind}[].{field} has no row")
    for field in sorted(covered[kind] - compared[kind]):
        missing.append(f"{kind}[].{field} is not a field rule 12 compares")
if missing:
    print("FAIL feed-fields/coverage: " + "; ".join(missing))
else:
    print(f"ok   feed-fields/coverage (every compared field has a row; "
          f"{sum(map(len, covered.values()))} fields)")
if os.environ.get("FEED_FIELDS_COVERAGE_ONLY"):
    sys.exit(0)

# Rule 12's field set against a test-only schema (#30 Known limit 3).
with tempfile.TemporaryDirectory() as tmp:
    test_schemas = Path(tmp) / "schema"
    shutil.copytree(schema_dir, test_schemas)
    path = test_schemas / sitecheck.FEED_SCHEMA
    test_schema = json.loads(path.read_text(encoding="utf-8"))
    items = test_schema["properties"]["reports"]["items"]
    items["required"].remove("evidence")
    items["properties"]["x_test"] = {"type": "string",
                                     "description": "A field only this test schema has."}
    path.write_text(json.dumps(test_schema), encoding="utf-8")
    root = Path(tmp) / "case"
    shutil.copytree(base, root)

    def change(feed):
        entry = next(e for e in feed["reports"] if e.get("slug") == "example-front-company")
        del entry["evidence"]
        entry["x_test"] = "x"
    with_feed(root, change)
    page = root / "public" / "data-feed" / "index.html"
    term = "<dt><code>reports[].evidence</code></dt>"
    html = page.read_text(encoding="utf-8")
    page.write_text(html.replace(term, "<dt><code>reports[].x_test</code></dt>"
                                 "<dd>Text. A test field.</dd>" + term, 1), encoding="utf-8")
    rc, output, found = render(root, test_schemas)
judge("feed-fields/field-set-test-schema", rc, output, found,
      ["rule 12: reports['example-front-company'] has no field evidence",
       "rule 12: reports['example-front-company'] has the field 'x_test'"], 2)

# Rule 13's licence tie reads the four license consts from the schema
# (Replikanti/interviewscam#19), so each schema branch runs against a
# test-only copy of the schema directory, as above: a const missing or not
# a string (one finding, no exception), a terms_url const that is not
# /data-feed/ with a fragment, and an id, name or url that is not the one
# FEED_LICENCES holds. The feed gets the same value, so rule 11 passes and
# only rule 13 speaks.
SC = "rule 13: schema/feed.schema.json pins no license."
NOT_DOC = "is not /data-feed/ with a fragment"
SA_NAME = "Creative Commons Attribution-ShareAlike 4.0 International"
SA_URL = "https://creativecommons.org/licenses/by-sa/4.0/legalcode.en"
BY_URL_SHOWN = "'hxxps://creativecommons[.]org/licenses/by/4[.]0/legalcode[.]en'"
SA_URL_SHOWN = "'hxxps://creativecommons[.]org/licenses/by-sa/4[.]0/legalcode[.]en'"
SA_NAME_SHOWN = "'Creative Commons Attribution-ShareAlike 4[.]0 International'"
# name, sub-field, its new const (None: no const; the feed gets the same
# value otherwise), whether the test schema drops the sub-field's type (a
# non-string const), the findings and their number.
SCHEMA_CASES = [
    ("license-url-no-const", "url", None, False, [SC + "url const"], 1),
    ("license-url-nonstring-const", "url", 1, True, [SC + "url const"], 1),
    ("license-terms-no-const", "terms_url", None, False, [SC + "terms_url const"], 1),
    ("license-terms-nonstring-const", "terms_url", ["x"], True, [SC + "terms_url const"], 1),
    ("license-id-no-const", "id", None, False, [SC + "id const"], 1),
    ("license-name-no-const", "name", None, False, [SC + "name const"], 1),
    ("license-terms-other-page", "terms_url", "https://interviewscam.com/about/#licence", False,
     ["rule 13: license.terms_url 'hxxps://interviewscam[.]com/about/#licence' " + NOT_DOC], 1),
    ("license-terms-no-fragment", "terms_url", "https://interviewscam.com/data-feed/", False,
     ["rule 13: license.terms_url 'hxxps://interviewscam[.]com/data-feed/' " + NOT_DOC], 1),
    ("license-terms-slashless", "terms_url", "https://interviewscam.com/data-feed#licence", False,
     ["rule 13: license.terms_url 'hxxps://interviewscam[.]com/data-feed#licence' " + NOT_DOC], 1),
    ("license-terms-empty-fragment", "terms_url", "https://interviewscam.com/data-feed/#", False,
     ["rule 13: license.terms_url 'hxxps://interviewscam[.]com/data-feed/#' " + NOT_DOC], 1),
    ("license-id-unknown", "id", "CC0-1.0", False,
     ["rule 13: license.id 'CC0-1[.]0' of schema/feed.schema.json is not a licence "
      "sitecheck knows (FEED_LICENCES)",
      "rule 13: /data-feed/ shows the licence id 'CC0-1[.]0' (license.id) in no visible <code>"], 2),
    ("license-name-other-licence", "name", SA_NAME, False,
     ["rule 13: license.name " + SA_NAME_SHOWN + " of schema/feed.schema.json is not the "
      "name of 'CC-BY-4[.]0'",
      "rule 13: /data-feed/ has no visible link to the licence " + BY_URL_SHOWN
      + " whose text is " + SA_NAME_SHOWN], 2),
    ("license-url-other-licence", "url", SA_URL, False,
     ["rule 13: license.url " + SA_URL_SHOWN + " of schema/feed.schema.json is not the "
      "legal code of 'CC-BY-4[.]0'",
      "rule 13: /data-feed/ has no visible link to the licence " + SA_URL_SHOWN,
      "rule 13: links " + BY_URL_SHOWN + ", an address on the licence's host"], 3),
    ("license-terms-other-host", "terms_url", "https://interviewscam.com.example/data-feed/#licence",
     False, ["rule 13: license.terms_url 'hxxps://interviewscam[.]com[.]example/data-feed/#licence' "
             + NOT_DOC], 1),
]
for name, key, value, untyped, expects, count in SCHEMA_CASES:
    with tempfile.TemporaryDirectory() as tmp:
        test_schemas = Path(tmp) / "schema"
        shutil.copytree(schema_dir, test_schemas)
        path = test_schemas / sitecheck.FEED_SCHEMA
        test_schema = json.loads(path.read_text(encoding="utf-8"))
        prop = test_schema["properties"]["license"]["properties"][key]
        if value is None:
            del prop["const"]
        else:
            prop["const"] = value
        if untyped:
            del prop["type"]
        path.write_text(json.dumps(test_schema), encoding="utf-8")
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        if value is not None:
            def change(feed, key=key, value=value):
                feed["license"][key] = value
            with_feed(root, change)
        rc, output, found = render(root, test_schemas)
    judge(f"feed-fields/{name}", rc, output, found, expects, count)
PY
}

# search_cases_runner <sitecheck.py> <cases table> <base case> <schema dir>:
# render rules 15 and 16 (the A to Z page, the Home search form and its
# hidden result sections, ADR-0005 part 6) one branch and one flagging-set
# member per row (M4 PR 2 and PR 3); with the label render-intake, rule 18
# (the intake forms, M5b PR 3); with the label render-bidi, rule 19. An
# optional sixth argument names the command: render (the default) or
# records, which runs the real cmd_records on the copied root instead
# (records-bidi, records rule R16; Replikanti/interviewscam#28). A row is
# name, file, find, replace and expect, tab-separated, with \n, \t, \r and
# \0 in find and replace read as a newline, a tab, U+000D and U+0000 (fix
# round 12: a table line cannot hold the last two), and \u{XXXX} as that code
# point (Replikanti/interviewscam#28 fix round 3: U+001C to U+001E, U+0085 and
# U+2029 end a line for str.splitlines), then optional further find
# and replace pairs, applied in order (a find "@file <path>" with replace
# "-" moves the later pairs to that file of the case) (fix round 9: a wrapper row closes its
# wrapper, because an element an ancestor's end tag closes is a markup:
# finding). It copies the base case to
# a temporary directory, replaces the one occurrence of find in <file>
# (relative to the case; find `*` deletes the file instead, and find `+`
# creates it, with its directories, holding replace; the file must not
# exist yet) and runs the
# real cmd_render with the switches the base case's marker files ask for,
# as the fixture loop does (the feed rules with a feed.txt, rules 15 and 16
# with a search.txt, rule 17 with a report-pins.txt, rule 18 with an
# intake.txt): expect PASS needs exit 0, any other expect exit 1 with
# that text in the output; an expect COUNT=<n> <text> (fix round 11, QA
# recheck of 5b1519d) also needs exactly n findings, so a row can prove that
# the class-scoped rules stay off on a page with a markup: finding. A find string that is absent, or present more
# than once, fails the row, so a row cannot turn into a no-op when the
# base case changes. A command that raises an Exception gives its row a
# FAIL that names the exception (cmd_<command> raised <Type>: <message>),
# never ok, and the next row runs (Replikanti/interviewscam#47). The last
# line, render-search/table, counts the rows. -B: no tools/__pycache__.
search_cases_runner() {
  python3 -I -B - "$1" "$2" "$3" "$4" "${5:-render-search}" "${6:-render}" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import re
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
table, base, schema_dir = Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
# The label of the lines (render-search, render-report for rule 17 or
# render-intake for rule 18), and the switches the base case asks for, as
# in the fixture loop: the feed rules with a feed.txt, rules 15 and 16 with
# a search.txt, rule 17 with a report-pins.txt, rule 18 with an intake.txt.
label = sys.argv[5]
command = sys.argv[6]
if command not in ("render", "records"):
    sys.exit(f"search_cases_runner: unknown command {command!r}")
no_feed = not (base / "feed.txt").is_file()
no_search = not (base / "search.txt").is_file()
no_report_pins = not (base / "report-pins.txt").is_file()
no_intake = not (base / "intake.txt").is_file()


def unescape(text):
    text = re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)
    return (text.replace("\\n", "\n").replace("\\t", "\t").replace("\\r", "\r")
            .replace("\\0", "\x00"))


rows = [line.split("\t") for line in table.read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")]
names, bad = set(), 0
for row in rows:
    if len(row) < 5 or (len(row) - 5) % 2 or not row[0] or row[0] in names:
        print(f"FAIL {label}/table: malformed or duplicate row {row!r}")
        bad += 1
        continue
    name, rel, find, replace, expect = row[:5]
    names.add(name)
    edits = [(unescape(f), unescape(r)) for f, r in [row[2:4]] + list(zip(row[5::2], row[6::2]))]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        path = root / rel
        if edits[0][0] == "+":
            if path.exists() or len(edits) != 1:
                print(f"FAIL {label}/{name}: {rel} already exists in {base.name}, or the "
                      "row has further edits; + creates one new file")
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(edits[0][1], encoding="utf-8")
        elif not path.is_file():
            print(f"FAIL {label}/{name}: {rel} is not a file of {base.name}")
            continue
        elif edits[0][0] == "*":
            path.unlink()
        else:
            # A further pair whose find is "@file <path>" (replace "-")
            # moves the later pairs to that file of the case
            # (Replikanti/interviewscam#44: a record, its page and its feed
            # entry changed together).
            texts, target, counts, missing_file = {}, path, [], None
            for find, replace in edits:
                if find.startswith("@file "):
                    target = root / find[len("@file "):]
                    if not target.is_file():
                        missing_file = find[len("@file "):]
                    continue
                if missing_file:
                    break
                text = texts.get(target)
                if text is None:
                    text = target.read_text(encoding="utf-8")
                counts.append(text.count(find))
                texts[target] = text.replace(find, replace, 1)
            if missing_file or counts != [1] * len(counts) or not counts:
                print(f"FAIL {label}/{name}: the find strings occur "
                      f"{counts} times in {rel} (in turn), the row needs exactly one each"
                      + (f"; {missing_file} is not a file of {base.name}" if missing_file else ""))
                continue
            for target, text in texts.items():
                target.write_text(text, encoding="utf-8")
        buffer = io.StringIO()
        raised = None
        with contextlib.redirect_stdout(buffer):
            # A command that raises is a named FAIL of its row, never ok,
            # and the later rows still run (Replikanti/interviewscam#47: a
            # mutant that raises KeyError inside cmd_render ended the whole
            # runner, so no row named its kill). BaseException (SystemExit,
            # KeyboardInterrupt) is not caught.
            try:
                if command == "records":
                    rc = sitecheck.cmd_records(argparse.Namespace(root=str(root),
                                                                  schemas=str(schema_dir)))
                else:
                    rc = sitecheck.cmd_render(argparse.Namespace(
                        records=str(root), schemas=str(schema_dir), fixtures=None,
                        no_feed=no_feed, no_search=no_search, no_report_pins=no_report_pins,
                        no_intake=no_intake, public=str(root / "public")))
            except Exception as exc:  # noqa: BLE001 (reported as the row's FAIL)
                # The message as findings print a value (show: defanged,
                # cut at 300 characters), no traceback.
                shown = getattr(sitecheck, "show", None)
                raised = (type(exc).__name__, shown(exc, 300) if shown else repr(str(exc))[:300])
        output = buffer.getvalue()
    if raised is not None:
        print(f"FAIL {label}/{name}: cmd_{command} raised {raised[0]}: {raised[1]}")
        for line in output.splitlines()[-12:]:
            print(f"     | {line}")
        continue
    count = None
    if expect.startswith("COUNT="):
        head, _, expect = expect.partition(" ")
        count = int(head[len("COUNT="):])
    findings = sum(line.startswith("FAIL: ") for line in output.splitlines())
    if expect == "PASS" and rc == 0:
        print(f"ok   {label}/{name} (passed as expected)")
    elif expect != "PASS" and rc == 1 and expect in output \
            and (count is None or findings == count):
        print(f"ok   {label}/{name} (failed as expected: {expect}"
              + ("" if count is None else f", exactly {count} finding(s)") + ")")
    else:
        print(f"FAIL {label}/{name}: expected "
              f"{'exit 0' if expect == 'PASS' else 'exit 1 and ' + repr(expect)}"
              + ("" if count is None else f" with exactly {count} finding(s)")
              + f"; got exit {rc} with {findings} finding(s); output:")
        for line in output.splitlines():
            print(f"     | {line}")
if not rows or bad:
    print(f"FAIL {label}/table: {len(rows)} rows, {bad} malformed")
else:
    print(f"ok   {label}/table ({len(rows)} rows)")
PY
}

# visibility_cases_runner <sitecheck.py> <render fixture dir> <schema dir>
# (Replikanti/interviewscam#51, ADR-0004 part 14): render rule 20, the
# closed markup vocabulary. It runs the product of
# <dir>/visibility-members.tsv (member, snippet, expect) and
# <dir>/visibility-readers.tsv (family, base, file, find, replace, where
# replace holds {M} once), as render-visibility/<member>@<family>, then the
# rows of <dir>/visibility-cases.tsv (name, base, file, find, replace,
# expect, then optional further find and replace pairs), as
# render-visibility/<name>. Each row copies its base case, applies its
# edits (each find string exactly once, \n, \t, \r, \0 and \u{XXXX} read as
# in search_cases_runner) and runs the real cmd_render with the switches the
# base's marker files ask for; PASS, COUNT=<n> <text> and <text> as there.
# The last line, render-visibility/table, prints the members times the
# families plus the rows and fails on a malformed table or a missing pair.
# -B: no tools/__pycache__.
visibility_cases_runner() {
  python3 -I -B - "$1" "$2" "$3" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import re
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
fixtures, schema_dir = Path(sys.argv[2]), Path(sys.argv[3])
label = "render-visibility"


def unescape(text):
    text = re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)
    return (text.replace("\\n", "\n").replace("\\t", "\t").replace("\\r", "\r")
            .replace("\\0", "\x00"))


def table(name, width, extra=False, blank=()):
    rows = [line.split("\t") for line in
            (fixtures / name).read_text(encoding="utf-8").splitlines()
            if line and not line.startswith("#")]
    good, bad = [], 0
    for row in rows:
        if (len(row) != width and not (extra and len(row) > width and (len(row) - width) % 2 == 0)) \
                or not all(v for i, v in enumerate(row[:width]) if i not in blank):
            print(f"FAIL {label}/table: malformed row in {name}: {row!r}")
            bad += 1
        else:
            good.append(row)
    return good, bad


members, bad_m = table("visibility-members.tsv", 3)
readers, bad_r = table("visibility-readers.tsv", 5)
# A case row's first replace may be empty (a row that deletes the find).
cases, bad_c = table("visibility-cases.tsv", 6, extra=True, blank=(4,))
runs = []
for member, snippet, expect in members:
    for family, base, rel, find, replace in readers:
        if replace.count("{M}") != 1:
            print(f"FAIL {label}/table: family {family} has {replace.count('{M}')} {{M}}, needs one")
            bad_r += 1
            continue
        runs.append((f"{member}@{family}", base, rel,
                     [(unescape(find), unescape(replace.replace("{M}", snippet)))], expect))
for row in cases:
    name, base, rel, expect = row[0], row[1], row[2], row[5]
    pairs = [(row[3], row[4])] + list(zip(row[6::2], row[7::2]))
    runs.append((name, base, rel, [(unescape(f), unescape(r)) for f, r in pairs], expect))
names = [r[0] for r in runs]
dupes = sorted({n for n in names if names.count(n) > 1})
if dupes:
    print(f"FAIL {label}/table: duplicate row names {dupes}")
done = set()
for name, base_name, rel, edits, expect in runs:
    base = fixtures / base_name
    no_feed = not (base / "feed.txt").is_file()
    no_search = not (base / "search.txt").is_file()
    no_report_pins = not (base / "report-pins.txt").is_file()
    no_intake = not (base / "intake.txt").is_file()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        if not base.is_dir():
            print(f"FAIL {label}/{name}: no base case {base_name}")
            continue
        shutil.copytree(base, root)
        path = root / rel
        if not path.is_file():
            print(f"FAIL {label}/{name}: {rel} is not a file of {base_name}")
            continue
        text = path.read_text(encoding="utf-8")
        counts = []
        for find, replace in edits:
            counts.append(text.count(find))
            text = text.replace(find, replace, 1)
        if counts != [1] * len(edits):
            print(f"FAIL {label}/{name}: the find strings occur {counts} times in {rel} "
                  "(in turn), the row needs exactly one each")
            continue
        path.write_text(text, encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_render(argparse.Namespace(
                records=str(root), schemas=str(schema_dir), fixtures=None,
                no_feed=no_feed, no_search=no_search, no_report_pins=no_report_pins,
                no_intake=no_intake, public=str(root / "public")))
        output = buffer.getvalue()
    count = None
    if expect.startswith("COUNT="):
        head, _, expect = expect.partition(" ")
        count = int(head[len("COUNT="):])
    findings = sum(line.startswith("FAIL: ") for line in output.splitlines())
    if expect == "PASS" and rc == 0:
        print(f"ok   {label}/{name} (passed as expected)")
        done.add(name)
    elif expect != "PASS" and rc == 1 and expect in output \
            and (count is None or findings == count):
        print(f"ok   {label}/{name} (failed as expected: {expect}"
              + ("" if count is None else f", exactly {count} finding(s)") + ")")
        done.add(name)
    else:
        print(f"FAIL {label}/{name}: expected "
              f"{'exit 0' if expect == 'PASS' else 'exit 1 and ' + repr(expect)}"
              + ("" if count is None else f" with exactly {count} finding(s)")
              + f"; got exit {rc} with {findings} finding(s); output:")
        for line in output.splitlines():
            print(f"     | {line}")
# Fix round 1 (QA): the exact VISIBLE_ELEMENTS table against the copy in
# visibility-vocabulary.tsv, so no tag or pair can be admitted, dropped or
# moved without a table change; then every channel attribute of the matrix
# and the review (CHANNEL_ATTRS) on every tag of the vocabulary, each alone
# on a minimal page, must give exactly the one rule 20 attribute finding.
pinned, bad_v = {}, 0
for line in (fixtures / "visibility-vocabulary.tsv").read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    tag, sep, attrs = line.partition("\t")
    if not sep or not tag or tag in pinned or attrs != " ".join(sorted(attrs.split())):
        print(f"FAIL {label}/vocabulary: malformed row {line!r}")
        bad_v += 1
        continue
    pinned[tag] = frozenset(attrs.split())
code = {tag: frozenset(names) for tag, names in sitecheck.VISIBLE_ELEMENTS.items()}
n_pairs = sum(len(v) for v in pinned.values())
if bad_v or code != pinned:
    def only_in(one, other):
        return sorted({t for t in one if t not in other}
                      | {f"{t}.{a}" for t in one if t in other for a in one[t] - other[t]})
    extra, lost = only_in(code, pinned), only_in(pinned, code)
    print(f"FAIL {label}/vocabulary: VISIBLE_ELEMENTS differs from visibility-vocabulary.tsv "
          f"(in the code only: {extra}; in the table only: {lost})")
else:
    print(f"ok   {label}/vocabulary ({len(pinned)} tags, {n_pairs} pairs, as pinned)")
CHANNEL_ATTRS = ("aria-hidden", "popover", "inert", "title", "alt", "placeholder",
                 "aria-description", "style", "translate", "accesskey", "nonce",
                 "aria-label", "role", "value", "tabindex")
SKELETON = ("html", "head", "body")
probes, wrong = 0, []
for tag in sorted(sitecheck.VISIBLE_ELEMENTS):
    for attr in CHANNEL_ATTRS:
        if attr in sitecheck.VISIBLE_ELEMENTS[tag]:
            continue  # a pair the vocabulary admits (PR 2 pins its value)
        probes += 1
        mark = f' {attr}="x"'
        own = {t: mark if t == tag else "" for t in SKELETON}
        if tag in SKELETON:
            inner = ""
        elif tag in ("title", "meta", "link", "script"):
            inner = None
        elif tag in sitecheck.VOID_ELEMENTS:
            inner = f"<{tag}{mark}>"
        else:
            inner = f"<{tag}{mark}>x</{tag}>"
        head = "<title>t</title>"
        if inner is None:
            head = (f"<title{mark}>t</title>" if tag == "title" else
                    f"<script{mark}></script><title>t</title>" if tag == "script" else
                    f"<{tag}{mark}><title>t</title>")
            inner = ""
        page = sitecheck.parse_render_page(
            f"<!doctype html><html lang=\"en\"{own['html']}><head{own['head']}>{head}</head>"
            f"<body{own['body']}>{inner}</body></html>")
        got = sitecheck.visibility_problems(page)
        want = f"rule 20: the attribute {attr} on <{tag}> (1 element(s))"
        if len(got) != 1 or not got[0].startswith(want):
            wrong.append((tag, attr, got))
if wrong or not probes:
    for tag, attr, got in wrong[:10]:
        print(f"FAIL {label}/channel-attributes: {attr} on <{tag}> gave {got!r}")
    print(f"FAIL {label}/channel-attributes: {len(wrong)} of {probes} probes wrong")
else:
    print(f"ok   {label}/channel-attributes ({probes} tag and attribute probes, "
          "each exactly its one finding)")
# Fix round 1 (review finding 1): tag_space_hits, the reading of the
# parser-only spaces that render's markup: finding and site rule (i) share,
# reports every tag and code point, not only the first, and none inside a
# quoted value. Read without html.parser, so on every Python the same.
probe = ('<p><b class=x\u00a0y>a</b><i class="x"\u3000title=y>b</i>'
         '<span title="\u00a0">c</span><b\u2028class=z>d</b></p>')
hits = sitecheck.tag_space_hits(probe)
want = [(0x00A0, "<b"), (0x2028, "<b"), (0x3000, "<i")]
if hits == want:
    print(f"ok   {label}/tag-space-hits ({len(want)} code point and tag pairs, "
          "none in a quoted value)")
else:
    print(f"FAIL {label}/tag-space-hits: got {hits!r}, want {want!r}")
missing = [f"{m[0]}@{r[0]}" for m in members for r in readers
           if f"{m[0]}@{r[0]}" not in done]
summary = (f"{len(members)} members x {len(readers)} families + {len(cases)} rows")
if bad_m or bad_r or bad_c or dupes or not members or not readers or missing:
    print(f"FAIL {label}/table: {summary}; {bad_m + bad_r + bad_c} malformed, "
          f"{len(missing)} pair(s) without a passing row" + (f": {missing[:5]}" if missing else ""))
else:
    print(f"ok   {label}/table ({summary})")
PY
}

# reflow_search_runner <sitecheck.py> <cases table> <base case> <search.js>
# <chrome> (M4 PR 4, CI only): reflow case (8) one branch per row. A row is
# name, file, find, replace, expect, an optional patch list and optional
# further file, find and replace triples, applied in order. It copies
# the base case (reflow/pass-search: Home, /a-z/, /feed.json and the built
# assets of the fixture build) to a temporary directory and always puts
# today's assets/js/search.js in as the built search script (its
# integrity attribute on Home recomputed), so the rows run the real
# script; file `search.js` edits that script, any other file is a path in
# the tree. The find string must occur exactly once (a row never turns
# into a no-op), `-` as find leaves the file as it is and `*` deletes it. The patch list
# (NAME=number, comma-separated; it is read with and without triples after
# it) sets module constants through importlib,
# as reflow-launch/first-answer-deadline does (the aria-busy row shortens
# REFLOW_TIMEOUT, the fetch row SEARCH_FETCH_BUDGET). Then the real
# cmd_reflow runs with case (8) on: expect PASS needs exit 0, an expect
# `EXIT2 <text>` exit 2 with <text> in the output and no traceback (a usage
# error, such as a cell of case (7) whose state did not apply), an expect
# `ONLY <text>` (Replikanti/interviewscam#76) exit 1 with at least one
# finding (a line that starts with "FAIL: ") and <text> in every finding
# (an empty <text> is a malformed row; the text is looked for in the whole
# printed line, so it must be specific enough to name one finding), an
# expect `ALL <a> && <b>` (Replikanti/interviewscam#80) exit 1 with every
# one of the texts in the output (an empty one is a malformed row), any
# other expect exit 1 with that text in the output. A failing row prints its output, or of more than 12
# lines the findings per tag, the findings of the rarer tags and the last
# 12 lines (failure_lines). The rows run four at a time,
# each in a forked process with its own Chrome, and print in table order
# (the job's time: a row takes 10 to 15 s). The last line,
# reflow-search/table, counts the rows. With SELFTEST_STOP_AT_FIRST_FAIL=1
# in the environment (only tools/mutate.py sets it, for sweep runs) the
# runner stops after the first failing row and the table line says so
# (Replikanti/interviewscam#47); without it the output is unchanged.
# Optional [label] [mode] (Replikanti/interviewscam#61): the rows print as
# <label>/<row> (default reflow-search); mode `cells` runs cmd_reflow with
# case (7)'s cells on and case (8) off (the reflow-cells rows), any other
# mode with the cells off and case (8) on, as the reflow-search rows. The
# pinned skip-link style (Replikanti/interviewscam#63) runs only in modes
# `style` (cells off, case (8) off; the reflow-style rows) and `style-cells`
# (cells on, case (8) off; the reflow-style-cells rows); every other mode
# passes no_style_baseline True. The two style modes write the bytes of
# the pinned built stylesheet, tests/fixtures/site/pass-built-pins/public/
# css/site.min.<BUILT_STYLESHEET_SHA256["site"]>.css next to the
# <sitecheck.py>'s tools/ directory, into the base's one built stylesheet
# (its path unchanged), so the rows run on the shipped stylesheet, and fail
# a row when those bytes have another SHA-256; and they take the file key
# `skip-link-style.tsv`: the row's edits of it apply to a copy of the
# tools/skip-link-style.tsv next to <sitecheck.py>, and the row's module
# gets SKIP_LINK_STYLE_PATH set to the copy and SKIP_LINK_STYLE_SHA256 to
# its digest (the loader keeps its checks). Mode `region-cells`
# (Replikanti/interviewscam#74; the reflow-region-cells rows) runs the region
# cells alone (case (7)'s cells, case (8) and the pinned style off), on the
# pinned built stylesheet as the style modes do; mode `region-records`
# (Replikanti/interviewscam#82; the reflow-region-records rows) runs them as
# records mode does, the base cell and the two wide cells
# (wide_region_cells True), otherwise as mode region-cells; every other mode
# passes no_region_cells True. Every mode but region-records passes
# wide_region_cells False. Mode `revealed` (Replikanti/interviewscam#80; the
# reflow-revealed rows) runs the four region cells with the script running
# on Home alone, otherwise as mode region-cells, with
# REFLOW_REVEALED_OUTSIDE as it ships: while a result section is revealed
# the regions outside it are checked, and its list holds entries of /a-z/.
# Every other mode sets that constant to 0 before the row's patch list, so
# its rows find and cost what they did; a row can set it to 1. The patch
# BASE_CELL=1 leaves the first region cell alone, for a fail row whose
# expect names no other cell (a row then takes a fifth of the time).
# -B: no tools/__pycache__.
reflow_search_runner() {
  python3 -I -B - "$1" "$2" "$3" "$4" "$5" "${6:-reflow-search}" "${7:-}" <<'PY'
import argparse
import base64
import contextlib
import hashlib
import importlib.util
import io
import multiprocessing
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

source, table, base, script, chrome, label, mode = sys.argv[1:8]
# Mode cells (Replikanti/interviewscam#61): case (7)'s cells on and case (8)
# off; any other mode the reverse, as the reflow-search rows always ran.
# Modes style and style-cells (Replikanti/interviewscam#63): the pinned
# skip-link style on and case (8) off, the cells off and on; every other
# mode leaves the style out.
# Mode region-cells (Replikanti/interviewscam#74): the region cells on and
# everything else off; every other mode leaves them out. Mode
# region-records (Replikanti/interviewscam#82): records mode's cells, the
# base cell and the two wide ones, and everything else off. Mode revealed
# (Replikanti/interviewscam#80): the region cells with the script running,
# on Home alone, with the regions outside a revealed section on.
no_reveal_cells, no_search, no_style_baseline, no_region_cells, wide_region_cells = {
    "cells": (False, True, True, True, False), "style": (True, True, False, True, False),
    "style-cells": (False, True, False, True, False),
    "region-cells": (True, True, True, False, False),
    "region-records": (True, True, True, False, True),
    "revealed": (True, True, True, False, False)}.get(
        mode, (True, False, True, True, False))
style_mode = not no_style_baseline
pinned_sheet = style_mode or not no_region_cells
tools_dir = Path(source).resolve().parent
REFLOW_SEARCH_JOBS = 4
rows = [line.split("\t") for line in Path(table).read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")]
real = Path(script).read_text(encoding="utf-8")


# How much of a failing row's output prints (Replikanti/interviewscam#76):
# an output of at most REFLOW_FAIL_TAIL lines whole; a longer one as the
# findings per tag, the findings the tail does not hold whose tag is not
# the most frequent one (at most REFLOW_FAIL_RARE), and the last
# REFLOW_FAIL_TAIL lines. 12 is the tail the runner always printed. 40 is
# the next ten above the 38 rarer findings of the worst list measured
# states add up to: 24 of a page that is too wide (px-letter-spacing: 4
# lists of 6), one stripes or pixel finding for each of 11 slices, and 3
# :hover findings of the search-partial slice (28 of them on a passing run
# of that row before Replikanti/interviewscam#76). More is counted, not
# lost (`and <k> more`).
REFLOW_FAIL_TAIL = 12
REFLOW_FAIL_RARE = 40


def failure_lines(shown):
    """The lines of a failing row's output that the self-test prints."""
    if len(shown) <= REFLOW_FAIL_TAIL:
        return shown
    tail = len(shown) - REFLOW_FAIL_TAIL
    tags, counts = {}, {}
    for number, line in enumerate(shown):
        if line.startswith("FAIL: "):
            match = re.search(r": \(([0-9a-z]+)\) ", line)
            tags[number] = match.group(1) if match else "-"
            counts[tags[number]] = counts.get(tags[number], 0) + 1
    if not counts:
        return shown[tail:]
    # max: of equally frequent tags the first one seen.
    common = max(counts, key=counts.get)
    rare = [shown[number] for number, tag in tags.items() if tag != common and number < tail]
    out = ["findings: " + ", ".join(f"({tag}) {n}" for tag, n in counts.items())]
    out += rare[:REFLOW_FAIL_RARE]
    if len(rare) > REFLOW_FAIL_RARE:
        out.append(f"and {len(rare) - REFLOW_FAIL_RARE} more")
    return out + shown[tail:]


def run_row(row):
    """One row in its own process (its own module, patches and stdout):
    the lines it prints."""
    lines = []
    print = lines.append  # noqa: A001 (the row's output, printed in order)
    name, expect = row[0], row[4]
    edits = [tuple(row[1:4])] + [tuple(row[i:i + 3]) for i in range(6, len(row), 3)]
    edits = [(rel, f.replace("\\n", "\n").replace("\\t", "\t"),
              r.replace("\\n", "\n").replace("\\t", "\t")) for rel, f, r in edits]
    spec = importlib.util.spec_from_file_location("sitecheck", source)
    sitecheck = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sitecheck)
    # The regions outside a revealed section and the filled lists
    # (Replikanti/interviewscam#80) run in mode revealed and in the rows whose
    # patch list asks for them.
    if mode == "revealed":
        cells, listed = sitecheck.REFLOW_REGION_CELLS, sitecheck.reflow_pages
        sitecheck.REFLOW_REGION_CELLS = tuple(cell for cell in cells if cell[2] == 0)
        sitecheck.reflow_pages = lambda public: [page for page in listed(public)
                                                 if page[0] == "index.html"]
    else:
        sitecheck.REFLOW_REVEALED_OUTSIDE = 0
    for patch in (row[5].split(",") if len(row) > 5 and row[5] else []):
        key, _, value = patch.partition("=")
        if patch == "BASE_CELL=1":
            sitecheck.REFLOW_REGION_CELLS = sitecheck.REFLOW_REGION_CELLS[:1]
            continue
        setattr(sitecheck, key, float(value) if "." in value else int(value))
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        built = sorted((root / "js").glob("search.min.*.js"))
        text, problem = real, None
        if pinned_sheet:
            # The shipped stylesheet in place of the base's older build.
            pin = sitecheck.BUILT_STYLESHEET_SHA256["site"]
            pinned = (tools_dir.parent / "tests" / "fixtures" / "site" / "pass-built-pins"
                      / "public" / "css" / f"site.min.{pin}.css")
            sheets = sorted((root / "css").glob("site.min.*.css"))
            data = pinned.read_bytes() if pinned.is_file() else b""
            if hashlib.sha256(data).hexdigest() != pin:
                problem = (f"the pinned built stylesheet {pinned.name} is missing or has "
                           "another SHA-256 than BUILT_STYLESHEET_SHA256")
            elif len(sheets) != 1:
                problem = f"the base holds {len(sheets)} built stylesheets, it needs exactly one"
            else:
                sheets[0].write_bytes(data)
        if style_mode:
            # The row's copy of the pinned style table.
            table_copy = Path(tmp) / "skip-link-style.tsv"
            table_text = (tools_dir / "skip-link-style.tsv").read_text(encoding="utf-8")
            for rel, find, replace in edits:
                if rel == "skip-link-style.tsv" and find != "-":
                    if table_text.count(find) != 1:
                        problem = problem or (f"the find string occurs {table_text.count(find)} "
                                              "times in tools/skip-link-style.tsv, the row needs "
                                              "exactly one")
                    table_text = table_text.replace(find, replace, 1)
            table_copy.write_bytes(table_text.encode("utf-8"))
            sitecheck.SKIP_LINK_STYLE_PATH = table_copy
            sitecheck.SKIP_LINK_STYLE_SHA256 = hashlib.sha256(table_copy.read_bytes()).hexdigest()
        for rel, find, replace in edits:
            if rel == "search.js" and find != "-":
                if text.count(find) != 1:
                    problem = (f"the find string occurs {text.count(find)} times in "
                               "assets/js/search.js, the row needs exactly one")
                text = text.replace(find, replace, 1)
        if len(built) != 1:
            problem = f"the base holds {len(built)} built search scripts, it needs exactly one"
        else:
            data = text.encode("utf-8")
            built[0].write_bytes(data)
            home = root / "index.html"
            page = home.read_text(encoding="utf-8")
            tag = re.search(r'<script src=/js/search\.min\.[0-9a-f]+\.js integrity=(\S+) defer>',
                            page)
            if tag is None:
                problem = "Home of the base has no search script tag"
            else:
                integrity = "sha384-" + base64.b64encode(hashlib.sha384(data).digest()).decode()
                home.write_text(page.replace(tag.group(1), integrity, 1), encoding="utf-8")
        for rel, find, replace in edits:
            if problem or rel in ("search.js", "skip-link-style.tsv") or find == "-":
                continue
            target = root / rel
            if not target.is_file():
                problem = f"{rel} is not a file of {base}"
                continue
            if find == "*":
                target.unlink()
                continue
            body = target.read_text(encoding="utf-8")
            if body.count(find) != 1:
                problem = (f"the find string occurs {body.count(find)} times in {rel}, the "
                           "row needs exactly one")
                continue
            target.write_text(body.replace(find, replace, 1), encoding="utf-8")
        if problem:
            print(f"FAIL {label}/{name}: {problem}")
            return lines
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            try:
                rc = sitecheck.cmd_reflow(argparse.Namespace(
                    public=str(root), chrome=chrome, no_search=no_search,
                    no_reveal_cells=no_reveal_cells, no_style_baseline=no_style_baseline,
                    no_region_cells=no_region_cells, wide_region_cells=wide_region_cells,
                    launch_timeout=sitecheck.REFLOW_LAUNCH_TIMEOUT))
            except sitecheck.UsageError as exc:
                buffer.write(f"{exc}\n")
                rc = 2
        output = buffer.getvalue()
    # EXIT2 <text> (Replikanti/interviewscam#61 fix round 1): a usage error,
    # exit 2, whose message holds <text> (a cell whose proof fails).
    # ONLY <text> (Replikanti/interviewscam#76): exit 1, at least one line
    # that starts with "FAIL: ", and <text> in every such line, so a row
    # that meets a finding it did not ask for fails by name. The text is
    # looked for in the whole printed line, the location included, so it
    # must be specific: a text that every finding holds (": ", "public/")
    # would accept any finding.
    # ALL <a> && <b> (Replikanti/interviewscam#80): exit 1 and every one of
    # the texts in the output, for a row that must fail in several cells.
    exit2, only = expect.startswith("EXIT2 "), expect.startswith("ONLY ")
    every = expect.startswith("ALL ")
    text_expect = expect[6:] if exit2 else expect[5:] if only else expect[4:] if every else expect
    shown = output.splitlines()
    found = [line for line in shown if line.startswith("FAIL: ")]
    if expect == "PASS" and rc == 0:
        print(f"ok   {label}/{name} (passed as expected)")
    elif exit2 and rc == 2 and text_expect in output and "Traceback" not in output:
        print(f"ok   {label}/{name} (exit 2 as expected: {text_expect})")
    elif only and rc == 1 and found and all(text_expect in line for line in found):
        print(f"ok   {label}/{name} (failed as expected, with no other finding: {text_expect})")
    elif every and rc == 1 and all(text in output for text in text_expect.split(" && ")):
        print(f"ok   {label}/{name} (failed as expected, with every text: {text_expect})")
    elif not exit2 and not only and not every and expect != "PASS" and rc == 1 \
            and expect in output:
        print(f"ok   {label}/{name} (failed as expected: {expect})")
    else:
        want = ("exit 0" if expect == "PASS" else
                ("exit 2 and " if exit2 else "exit 1 and only " if only else
                 "exit 1 and all of " if every else "exit 1 and ")
                + repr(text_expect))
        print(f"FAIL {label}/{name}: expected {want}; got exit {rc}; output:")
        for line in failure_lines(shown):
            print(f"     | {line}")
    return lines


names, bad, good = set(), 0, []
for row in rows:
    if len(row) < 5 or (len(row) > 6 and (len(row) - 6) % 3) or not row[0] \
            or row[0] in names or (row[4].startswith("ONLY ") and not row[4][5:].strip()) \
            or (row[4].startswith("ALL ")
                and not all(text.strip() and text.strip().strip("&") == text.strip()
                            for text in row[4][4:].split(" && "))):
        print(f"FAIL {label}/table: malformed or duplicate row {row!r}")
        bad += 1
        continue
    names.add(row[0])
    good.append(row)
# REFLOW_SEARCH_JOBS rows at a time, each in a forked process with its own
# Chrome (the job's time; the rows share nothing), printed in table order.
# With SELFTEST_STOP_AT_FIRST_FAIL=1 (exactly "1"; tools/mutate.py sets it
# for every sweep run, CI never does) the runner stops after the first row
# whose lines hold a line that starts with "FAIL ": the rows still running
# are terminated, and the table line says how many rows were not reported.
# Rows are independent and print in table order, so that row is the one a
# full run reports first. A control or a survivor has no failing row and
# runs every row; a mutant that fails a row ends sooner, so one that also
# slows every row is KILLED inside the budget instead of TIMEOUT past it
# (Replikanti/interviewscam#47, ADR-0008 part 5 amendment).
stop_at_first_fail = os.environ.get("SELFTEST_STOP_AT_FIRST_FAIL") == "1"
stopped, reported = None, 0
with multiprocessing.get_context("fork").Pool(REFLOW_SEARCH_JOBS) as pool:
    for row, lines in zip(good, pool.imap(run_row, good, chunksize=1)):
        for line in lines:
            print(line)
        reported += 1
        if stop_at_first_fail and any(line.startswith("FAIL ") for line in lines):
            stopped = row[0]
            sys.stdout.flush()
            pool.terminate()
            pool.join()
            break
if stopped is not None:
    print(f"FAIL {label}/table: stopped after {label}/{stopped}, the first "
          f"failing row (SELFTEST_STOP_AT_FIRST_FAIL=1); {len(good) - reported} of "
          f"{len(good)} rows not reported")
elif not rows or bad:
    print(f"FAIL {label}/table: {len(rows)} rows, {bad} malformed")
else:
    print(f"ok   {label}/table ({len(rows)} rows)")
PY
}

# case_runner_rows (Replikanti/interviewscam#47, local and CI, seconds, no
# Chrome): the case-runner/<row> lines prove the row handling of
# search_cases_runner and reflow_search_runner against stub sitecheck
# modules in a temporary directory, whose commands answer what the row's
# outcome.txt says (pass, fail, a failure whose text holds "FAIL", raise,
# a TypeError, a KeyError with a dot, exit); the stub's show is the real
# one of tools/sitecheck.py, so the message is printed as findings print
# it. search_cases_runner: a row whose command raises KeyError or TypeError
# is a FAIL naming the exception, also when it expects PASS or a text the
# message holds, its message defanged by the real show, the next row still
# runs, the table line is still printed last, and a SystemExit is not
# caught. reflow_search_runner: with
# SELFTEST_STOP_AT_FIRST_FAIL=1 the output is exactly the lines up to the
# first failing row (row 1 or the last row) plus the stopped line; without
# the switch, with it set to anything but 1, and with every row passing,
# it is the full output; an ok line whose expect text holds FAIL does not
# stop it. Every reflow_search_runner call runs under cr_watchdog
# (Replikanti/interviewscam#66): in its own session, its process group
# SIGKILLed after cr_watchdog_s, so a stop that hangs (a missing break
# after pool.terminate()) fails its row by name instead of holding the
# suite until a sweep's budget calls it TIMEOUT, and after a hang the
# later calls are not run, so a hang of any kind costs one window.
# watchdog-kills-hang and watchdog-skips-after-hang prove the watchdog on a
# stub row that sleeps; watchdog-passes-status, watchdog-kills-after-exit
# (a sleeper left behind by a normal exit) and watchdog-term-kills-group
# (SIGTERM to the watchdog) prove its status, the kill after a normal
# exit and its signal handlers. The calls get TMPDIR inside cr_tmp, so the
# copy a killed row leaves goes with it (watchdog-kills-hang finds it
# there). The numbers (also ADR-0008 Numbers, "case-runner
# watchdog"): 130 s is 3 times the slowest healthy call measured on
# 2026-12-16 (40.8 s, 35 calls per cell, Python 3.12.3 and 3.14.10,
# idle-ish and under 6 spinners, at CPUQuota=100% in heavy.slice,
# Replikanti/interviewscam#84; the 2026-11-27 measurement, 2.07 s, was
# taken before tools/sitecheck.py grew to 23,786 lines and at the slice's
# whole 300 %); below about 10 s a loaded machine could fail a healthy
# call as a hang, above 220 s a hang could pass a sweep budget (2 x T +
# 220 s, ADR-0008 part 8) for a small control time. The hang rows count
# their limit from a start marker (Replikanti/interviewscam#84): the stub
# loads the whole of tools/sitecheck.py, uncached (-B), before it writes
# its pid, which took 12.2 to 19.7 s from the launch in the same runs (one
# hang-row start per cell), so a limit counted from the launch failed
# `watchdog-kills-hang` and `watchdog-term-kills-group` in all four cells;
# the start wait is 150 s, 7.6 times the slowest such start. The kill
# row's limit is 5 s from the marker. Its stub sleeps 60 s, more than the
# row's 30 s bound (6 times the limit), so a watchdog that never fires is
# told apart from one that fires; the worker must be gone within 5 s, far
# below the stub's 60 s, so a kill of the leader alone is caught.
# watchdog-clock-starts-at-marker (a stub whose marker is empty for 3 s, a
# stale marker planted first, limit 4 s) and watchdog-start-failure (a
# stub that writes no marker, start wait 2 s: exit 125, its own line)
# prove the marker rules.
# The expects and the failure print of Replikanti/interviewscam#76:
# reflow-only-expect and reflow-only-empty-text hold the `ONLY <text>`
# semantics, and reflow-fail-output-short, -long and -cap what a failing row
# prints of its output (failure_lines), with findings of chosen tags from
# the stub outcome `many <tag>*<n> ...`. reflow-all-expect and
# reflow-all-empty-text hold `ALL <a> && <b>`, reflow-base-cell the patch
# BASE_CELL=1 and that REFLOW_REVEALED_OUTSIDE is 0 unless a row sets it, and
# reflow-revealed-mode mode revealed (Replikanti/interviewscam#80; the stub
# outcome `cells` prints the cells, the constant and the pages).
# The runner arguments of Replikanti/interviewscam#61: the label of
# reflow_search_runner names its rows and table line, its mode cells hands
# cmd_reflow no_reveal_cells False and no_search True and the default mode
# the reverse; site_cases_runner's mode css renames an edited stylesheet to
# the name rule (l) needs for its bytes, relinks it on every page and re-pins
# it for that row alone, with the built pins on, and without the mode does
# none of it.
# Called by selftest_blocks, whose counters it updates.
case_runner_rows() {
  local cr_tmp cr_bad cr_rc cr_out cr_name cr_watchdog_s=130 cr_start_wait_s=150
  cr_tmp="$(mktemp -d)" || { echo "FAIL case-runner/setup: mktemp failed"; n_failed=$((n_failed + 1)); return; }
  # The rows' temporary directories, so a killed row leaves nothing
  # behind once cr_tmp is removed.
  mkdir "$cr_tmp/tmp"
  # cr_row <name> <bad>: one case-runner line from the collected problems.
  cr_row() {
    if [[ -z "$2" ]]; then
      echo "ok   case-runner/$1"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL case-runner/$1:$2"
      n_failed=$((n_failed + 1))
    fi
  }
  mkdir -p "$cr_tmp/render-base" "$cr_tmp/reflow-base/js" "$cr_tmp/schema"
  printf 'pass\n' >"$cr_tmp/render-base/outcome.txt"
  printf 'pass\n' >"$cr_tmp/reflow-base/outcome.txt"
  printf 'x\n' >"$cr_tmp/reflow-base/js/search.min.0a.js"
  printf 'x\n' >"$cr_tmp/search.js"
  printf '%s\n' "$SELFTEST_ROOT/tools/sitecheck.py" >"$cr_tmp/real.txt"
  printf '<script src=/js/search.min.0a.js integrity=sha384-x defer>\n' \
    >"$cr_tmp/reflow-base/index.html"
  cat >"$cr_tmp/stub.py" <<'PY'
"""A stub of tools/sitecheck.py for case-runner: each command answers
what outcome.txt of the case says. show is the real one (real.txt names
tools/sitecheck.py), so a raised message is defanged as findings are."""
import hashlib
import importlib.util
import os
import signal
import subprocess
import time
from pathlib import Path

REFLOW_LAUNCH_TIMEOUT = 1
# What the runner sets for the revealed state (Replikanti/interviewscam#80):
# the constant, the region cells it cuts and the pages it keeps.
REFLOW_REVEALED_OUTSIDE = 1
REFLOW_REGION_CELLS = ((320, 640, 0), (320, 640, 2), (1280, 800, 0), (1280, 800, 2))


def reflow_pages(public):
    return [("a-z/index.html", "/a-z/"), ("index.html", "/")]


# The style modes of reflow_search_runner (Replikanti/interviewscam#63):
# the pin of the built stylesheet, from pin.txt next to the stub, and the
# table the runner replaces with its copy.
_pin = Path(__file__).with_name("pin.txt")
BUILT_STYLESHEET_SHA256 = {"site": _pin.read_text(encoding="utf-8").strip()
                           if _pin.is_file() else ""}
_own_pins = dict(BUILT_STYLESHEET_SHA256)
SKIP_LINK_STYLE_PATH = Path(__file__).with_name("skip-link-style.tsv")
SKIP_LINK_STYLE_SHA256 = ""


class UsageError(Exception):
    pass


_real = Path(__file__).with_name("real.txt").read_text(encoding="utf-8").strip()
_spec = importlib.util.spec_from_file_location("sitecheck_real", _real)
_module = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_module)
show = _module.show
built_style_path = _module.built_style_path


def answer(root):
    word = (Path(root) / "outcome.txt").read_text(encoding="utf-8").strip()
    if word == "raise":
        raise KeyError("name_type")
    if word == "typeerror":
        raise TypeError("unhashable type: 'list'")
    if word == "raisedot":
        raise KeyError("campaign.source")
    if word == "exit":
        raise SystemExit(5)
    if word == "usage":
        raise UsageError("stub usage: the cell did not apply")
    if word == "fail":
        print("FAIL: stub finding")
        return 1
    if word == "failtext":
        print("FAIL: FAIL x")
        return 1
    if word in ("two", "both", "zero", "usagefind"):
        print("FAIL: stub: (occlusion) the wanted text")
        if word == "zero":
            return 0
        if word == "usagefind":
            raise UsageError("stub usage: after a finding")
        print("FAIL: stub: (1) another finding" if word == "two" else
              "FAIL: stub: (paint) the wanted text too")
        print("stub checked: the wanted text")
        print("2 finding(s)")
        return 1
    if word.startswith("many "):
        # `many <tag>*<n> ...`: n findings of each tag in turn, numbered
        # through; the tag `-` is a finding without one and `note` a line
        # that is no finding. The location holds a parenthesis of its own.
        number = 0
        for part in word.split()[1:]:
            tag, _, times = part.partition("*")
            for _ in range(int(times)):
                number += 1
                print(f"note {number}" if tag == "note" else
                      f"FAIL: stub (case (8), search): {'' if tag == '-' else f'({tag}) '}"
                      f"finding {number}")
        return 1
    if word == "leave":
        sleeper = subprocess.Popen(["sleep", "60"], stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        Path(__file__).with_name("leave.pid").write_text(str(sleeper.pid), encoding="utf-8")
        print("stub checked")
        return 0
    if word == "term":
        os.killpg(os.getpgid(0), signal.SIGTERM)
        time.sleep(60)
        return 0
    if word == "hang":
        Path(__file__).with_name("hang.pid").write_text(str(os.getpid()), encoding="utf-8")
        time.sleep(60)
        print("stub checked")
        return 0
    if word == "stall":
        # Never writes a start marker (Replikanti/interviewscam#84).
        time.sleep(60)
        print("stub checked")
        return 0
    if word == "late":
        # An empty marker at once, the pid 3 s later: only the pid starts
        # the watchdog's clock (Replikanti/interviewscam#84).
        marker = Path(__file__).with_name("hang.pid")
        marker.write_text("", encoding="utf-8")
        time.sleep(3)
        marker.write_text(str(os.getpid()), encoding="utf-8")
        Path(__file__).with_name("late.t").write_text(str(time.time_ns()), encoding="utf-8")
        time.sleep(60)
        print("stub checked")
        return 0
    print("stub checked")
    return 0


def cmd_render(args):
    return answer(args.records)


def cmd_records(args):
    return answer(args.root)


def cmd_reflow(args):
    word = (Path(args.public) / "outcome.txt").read_text(encoding="utf-8").strip()
    if word == "args":
        print(f"FAIL: no_reveal_cells {args.no_reveal_cells}, no_search {args.no_search}, "
              f"no_style_baseline {args.no_style_baseline}, "
              f"no_region_cells {args.no_region_cells}, "
              f"wide_region_cells {args.wide_region_cells}")
        return 1
    if word == "cells":
        print(f"FAIL: cells {[f'{w}/{s}' for w, _, s in REFLOW_REGION_CELLS]}, outside "
              f"{REFLOW_REVEALED_OUTSIDE}, pages {[rel for rel, _ in reflow_pages(args.public)]}")
        return 1
    if word == "style":
        # What the style modes handed over: the SHA-256 of the base's one
        # built stylesheet, and the table the module now names with
        # whether its digest is the module's pin.
        import hashlib
        css = sorted((Path(args.public) / "css").glob("*.css"))
        table = SKIP_LINK_STYLE_PATH.read_bytes()
        print(f"FAIL: stylesheet {[hashlib.sha256(p.read_bytes()).hexdigest()[:12] for p in css]}"
              f", table {table.decode()!r} pinned "
              f"{hashlib.sha256(table).hexdigest() == SKIP_LINK_STYLE_SHA256}, copy "
              f"{SKIP_LINK_STYLE_PATH != Path(__file__).with_name('skip-link-style.tsv')}")
        return 1
    return answer(args.public)


def cmd_site(args):
    """What site_cases_runner handed over: whether every stylesheet's name
    is the one rule (l) needs for its bytes, whether every page names
    every stylesheet, the built pins switch, and whose stylesheet pin the
    module holds: the one of the sheet's bytes, its own, or a stale one."""
    public = Path(args.public)
    css = sorted((public / "css").glob("*.css"))
    names = all("/css/" + p.name == _module.built_style_path(p.name.split(".min.", 1)[0],
                                                             p.read_bytes()) for p in css)
    linked = all(p.name in page.read_text(encoding="utf-8")
                 for page in sorted(public.rglob("*.html")) for p in css)
    pin = BUILT_STYLESHEET_SHA256
    whose = ("sheet" if [pin.get("site")] == [hashlib.sha256(p.read_bytes()).hexdigest() for p in css]
             else "own" if pin == _own_pins else "stale")
    print(f"FAIL: names {names}, linked {linked}, no_built_pins {args.no_built_pins}, pin {whose}")
    return 1
PY
  printf 'r-raise\toutcome.txt\tpass\traise\tPASS\nr-raise-text\toutcome.txt\tpass\traise\tname_type\nr-type\toutcome.txt\tpass\ttypeerror\tPASS\nr-dot\toutcome.txt\tpass\traisedot\tPASS\nr-next\toutcome.txt\tpass\tok\tPASS\n' \
    >"$cr_tmp/render.tsv"
  printf 'r-exit\toutcome.txt\tpass\texit\tPASS\nr-after\toutcome.txt\tpass\tok\tPASS\n' \
    >"$cr_tmp/render-exit.tsv"
  cr_out="$(search_cases_runner "$cr_tmp/stub.py" "$cr_tmp/render.tsv" "$cr_tmp/render-base" \
    "$cr_tmp/schema" x 2>&1)"
  cr_bad=""
  for cr_name in r-raise r-raise-text; do
    grep -qxF "FAIL x/$cr_name: cmd_render raised KeyError: \"'name_type'\"" <<<"$cr_out" \
      || cr_bad+=" no FAIL line naming KeyError for $cr_name;"
    ! grep -qF "ok   x/$cr_name " <<<"$cr_out" || cr_bad+=" $cr_name printed ok;"
  done
  grep -q 'Traceback' <<<"$cr_out" && cr_bad+=" a traceback was printed;"
  cr_row raising-row-named "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_out")}"
  # Any Exception, not only KeyError: a TypeError is a named FAIL too.
  cr_bad=""
  grep -qxF "FAIL x/r-type: cmd_render raised TypeError: \"unhashable type: 'list'\"" <<<"$cr_out" \
    || cr_bad+=" no FAIL line naming TypeError for r-type; output: $(tr '\n' '|' <<<"$cr_out")"
  cr_row raising-row-any-exception "$cr_bad"
  # The message goes through sitecheck's show: its dot is defanged.
  cr_bad=""
  grep -qxF "FAIL x/r-dot: cmd_render raised KeyError: \"'campaign[.]source'\"" <<<"$cr_out" \
    || cr_bad+=" no FAIL line with the defanged message for r-dot; output: $(tr '\n' '|' <<<"$cr_out")"
  cr_row raising-row-message-defanged "$cr_bad"
  cr_bad=""
  [[ "$(grep -E '^(ok   |FAIL )x/' <<<"$cr_out" | sed -n 5p)" == "ok   x/r-next (passed as expected)" ]] \
    || cr_bad+=" the row after the raising rows is not 'ok   x/r-next (passed as expected)'; output: $(tr '\n' '|' <<<"$cr_out")"
  cr_row raising-row-next-runs "$cr_bad"
  cr_bad=""
  [[ "$(tail -n 1 <<<"$cr_out")" == "ok   x/table (5 rows)" ]] \
    || cr_bad+=" the last line is not 'ok   x/table (5 rows)'; output: $(tr '\n' '|' <<<"$cr_out")"
  cr_row table-line-after-raise "$cr_bad"
  cr_out="$(search_cases_runner "$cr_tmp/stub.py" "$cr_tmp/render-exit.tsv" "$cr_tmp/render-base" \
    "$cr_tmp/schema" x 2>&1)"
  cr_rc=$?
  cr_bad=""
  [[ $cr_rc -eq 5 ]] || cr_bad+=" exit $cr_rc, not the SystemExit's 5;"
  grep -q 'x/r-after\|x/table' <<<"$cr_out" && cr_bad+=" the runner went on after a SystemExit;"
  cr_row base-exception-not-caught "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_out")}"

  # The reflow tables: row names r1 to r5, each with its outcome (pass
  # leaves outcome.txt as it is, through the find "-").
  # cr_table <file> <outcome:expect>...: one row per pair.
  cr_table() {
    local file="$1" i=0 pair
    shift
    : >"$file"
    for pair in "$@"; do
      i=$((i + 1))
      if [[ "${pair%%:*}" == pass ]]; then
        printf 'r%s\toutcome.txt\t-\t-\t%s\n' "$i" "${pair#*:}" >>"$file"
      else
        printf 'r%s\toutcome.txt\tpass\t%s\t%s\n' "$i" "${pair%%:*}" "${pair#*:}" >>"$file"
      fi
    done
  }
  # cr_watchdog <seconds> <log> <marker|-> <start wait s> <command>...:
  # runs the command in its own session, its output into <log> (a file,
  # not a pipe, so an orphan that holds the descriptor cannot block the
  # caller), polled as run_selftest in tools/mutate.py does. With a
  # marker (Replikanti/interviewscam#84) the limit counts from the moment
  # the command has written at least one byte into that file (unlinked at
  # launch, so a stale file never starts the clock), because the stub
  # first loads the whole of tools/sitecheck.py, uncached, and that start
  # takes seconds on a loaded machine; a command that writes no marker
  # within the start wait is killed with its own line and exit 125. With
  # `-` the limit counts from the launch. Once it has exited, or at the
  # limit (a tie counts as hung), the whole process group gets SIGKILL before the
  # leader is reaped, also on Ctrl-C (finally) and on SIGTERM or SIGHUP
  # (handlers that raise SystemExit, so the finally runs: the command has
  # its own session, so a signal to the self-test's process group no
  # longer reaches it, and a timeout(1) of the self-test or a closed
  # terminal would leave it running), so no pool worker outlives the
  # call. Prints the log unchanged; at the limit it adds the watchdog line
  # and exits 124, at the start wait the start line and 125, else the command's status (128 + n for a signal); a
  # SIGTERM or SIGHUP ends it with 128 + n and no output.
  cr_watchdog() {
    python3 -I -B - "$@" <<'PY'
import os
import signal
import subprocess
import sys
import time
from pathlib import Path



def stop(signum, frame):
    raise SystemExit(128 + signum)


limit, log_path, marker, start_wait = float(sys.argv[1]), sys.argv[2], sys.argv[3], float(sys.argv[4])
command = sys.argv[5:]
hung, never, proc = False, False, None
for signum in (signal.SIGTERM, signal.SIGHUP):
    signal.signal(signum, stop)
if marker != "-":
    # A stale marker can never start the clock.
    Path(marker).unlink(missing_ok=True)
with open(log_path, "wb") as log:
    try:
        proc = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=log,
                                stderr=subprocess.STDOUT, start_new_session=True)
        end = time.monotonic() + max(limit, 0)
        if marker != "-":
            # Phase 1: wait for the start marker (it exists with at least
            # one byte), the exit of the command, or the start wait.
            wait_end = time.monotonic() + max(start_wait, 0)
            while True:
                try:
                    if os.stat(marker).st_size > 0:
                        end = time.monotonic() + max(limit, 0)
                        break
                except OSError:
                    pass
                if os.waitid(os.P_PID, proc.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT) is not None:
                    break
                left = wait_end - time.monotonic()
                if left <= 0:
                    never = True
                    break
                time.sleep(min(0.05, left))
        while not never:
            if os.waitid(os.P_PID, proc.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT) is not None:
                break
            left = end - time.monotonic()
            if left <= 0:
                hung = True
                break
            time.sleep(min(0.05, left))
    finally:
        if proc is not None:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            proc.wait()
data = Path(log_path).read_bytes()
sys.stdout.buffer.write(data)
if never:
    if data and not data.endswith(b"\n"):
        sys.stdout.buffer.write(b"\n")
    sys.stdout.buffer.write(f"case-runner watchdog: reflow_search_runner did not start within "
                            f"{start_wait:g} s (no start marker), its process group killed\n".encode("utf-8"))
    sys.stdout.flush()
    sys.exit(125)
if hung:
    if data and not data.endswith(b"\n"):
        sys.stdout.buffer.write(b"\n")
    sys.stdout.buffer.write(f"case-runner watchdog: reflow_search_runner did not exit within "
                            f"{limit:g} s, its process group killed\n".encode("utf-8"))
    sys.stdout.flush()
    sys.exit(124)
sys.stdout.flush()
sys.exit(proc.returncode if proc.returncode >= 0 else 128 - proc.returncode)
PY
  }
  # cr_reflow <table> <switch|-unset> [<seconds>] [<label> <mode>]: the
  # runner's output, under cr_watchdog (default cr_watchdog_s, also for an
  # empty <seconds>); the label and the mode go to the runner
  # (Replikanti/interviewscam#61); the marker is cr_marker (empty: none) and
  # the start wait cr_start_wait_s (Replikanti/interviewscam#84); exit 124
  # or 125 writes the hung flag, and once it exists no later call runs; a
  # hang with no marker or a start failure nobody expected (cr_start_expected
  # empty) or a marked call that exits 0 by itself also writes the sticky
  # lost flag, which no row clears, and that stops every later call, marked
  # or not.
  cr_reflow() {
    (
      if [[ -e "$cr_tmp/hung" ]]; then
        echo "case-runner watchdog: not run, an earlier reflow_search_runner call hung"
        exit 1
      fi
      if [[ -e "$cr_tmp/lost" ]]; then
        echo "case-runner watchdog: not run, an earlier reflow_search_runner call hung or did not start"
        exit 1
      fi
      if [[ "$2" == -unset ]]; then
        unset SELFTEST_STOP_AT_FIRST_FAIL
      else
        export SELFTEST_STOP_AT_FIRST_FAIL="$2"
      fi
      export -f reflow_search_runner
      # shellcheck disable=SC2016
      TMPDIR="$cr_tmp/tmp" cr_watchdog "${3:-$cr_watchdog_s}" "$cr_tmp/watch.log" "${cr_marker:--}" "$cr_start_wait_s" bash -c 'reflow_search_runner "$@"' _ \
        "${cr_stub:-$cr_tmp/stub.py}" "$1" "${cr_base:-$cr_tmp/reflow-base}" "$cr_tmp/search.js" \
        /nonexistent "${@:4}" 2>&1
      cr_rc=$?
      [[ $cr_rc -eq 124 || $cr_rc -eq 125 ]] && : >"$cr_tmp/hung"
      # The sticky flag: a hang of a call with no marker, a start failure a
      # row did not ask for (cr_start_expected) and a marked call that ends
      # by itself with exit 0 (its stub ran to its own end, so the watchdog
      # never fired) end every later call at once, the marker rows' start
      # waits and stub sleeps included, so a run pays one such wait at most
      # (Replikanti/interviewscam#84, review run 1).
      if [[ ( $cr_rc -eq 124 && -z "${cr_marker:-}" ) || ( $cr_rc -eq 125 && -z "${cr_start_expected:-}" ) \
        || ( $cr_rc -eq 0 && -n "${cr_marker:-}" ) ]]; then
        : >"$cr_tmp/lost"
      fi
      exit "$cr_rc"
    )
  }
  # cr_diff <got> <want>: nothing when equal, else the problem text: the
  # hang and its limit when got holds the watchdog line, the start failure
  # and its wait when got holds the start line (Replikanti/interviewscam#84),
  # the not-run text when got is the not-run line, else the output.
  cr_diff() {
    local secs started
    [[ "$1" == "$2" ]] && return 0
    secs="$(sed -n 's/^case-runner watchdog: reflow_search_runner did not exit within \(.*\) s, its process group killed$/\1/p' <<<"$1" | tail -n 1)"
    started="$(sed -n 's/^case-runner watchdog: reflow_search_runner did not start within \(.*\) s (no start marker), its process group killed$/\1/p' <<<"$1" | tail -n 1)"
    if [[ -n "$secs" ]]; then
      printf ' reflow_search_runner hung, killed by the case-runner watchdog after %s s; output: %s' \
        "$secs" "$(tr '\n' '|' <<<"$1")"
    elif [[ -n "$started" ]]; then
      printf ' reflow_search_runner never started, killed by the case-runner watchdog after %s s; output: %s' \
        "$started" "$(tr '\n' '|' <<<"$1")"
    elif [[ "$1" == "case-runner watchdog: not run, an earlier reflow_search_runner call hung" ]]; then
      printf ' not run, an earlier reflow_search_runner call hung'
    elif [[ "$1" == "case-runner watchdog: not run, an earlier reflow_search_runner call hung or did not start" ]]; then
      printf ' not run, an earlier reflow_search_runner call hung or did not start'
    else
      printf ' output: %s' "$(tr '\n' '|' <<<"$1")"
    fi
  }
  local cr_want cr_got cr_off cr_value
  cr_fail_lines() {
    printf 'FAIL reflow-search/%s: expected exit 0; got exit 1; output:\n     | FAIL: stub finding\n' "$1"
  }
  cr_table "$cr_tmp/first.tsv" fail:PASS pass:PASS pass:PASS pass:PASS pass:PASS
  cr_want="$(cr_fail_lines r1
    echo "FAIL reflow-search/table: stopped after reflow-search/r1, the first failing row (SELFTEST_STOP_AT_FIRST_FAIL=1); 4 of 5 rows not reported")"
  cr_got="$(cr_reflow "$cr_tmp/first.tsv" 1)"
  cr_row reflow-stop-first-row "$(cr_diff "$cr_got" "$cr_want")"

  cr_table "$cr_tmp/last.tsv" pass:PASS pass:PASS pass:PASS pass:PASS fail:PASS
  cr_want="$(for cr_name in r1 r2 r3 r4; do echo "ok   reflow-search/$cr_name (passed as expected)"; done
    cr_fail_lines r5
    echo "FAIL reflow-search/table: stopped after reflow-search/r5, the first failing row (SELFTEST_STOP_AT_FIRST_FAIL=1); 0 of 5 rows not reported")"
  cr_got="$(cr_reflow "$cr_tmp/last.tsv" 1)"
  cr_row reflow-stop-last-row "$(cr_diff "$cr_got" "$cr_want")"

  cr_table "$cr_tmp/all.tsv" pass:PASS pass:PASS pass:PASS pass:PASS pass:PASS
  cr_want="$(for cr_name in r1 r2 r3 r4 r5; do echo "ok   reflow-search/$cr_name (passed as expected)"; done
    echo "ok   reflow-search/table (5 rows)")"
  cr_bad=""
  cr_got="$(cr_reflow "$cr_tmp/all.tsv" 1)"
  [[ "$cr_got" == "$cr_want" ]] || cr_bad+=" with the switch:$(cr_diff "$cr_got" "$cr_want");"
  cr_got="$(cr_reflow "$cr_tmp/all.tsv" -unset)"
  [[ "$cr_got" == "$cr_want" ]] || cr_bad+=" without it:$(cr_diff "$cr_got" "$cr_want");"
  cr_row reflow-stop-all-pass "$cr_bad"

  cr_off="$(cr_fail_lines r1
    for cr_name in r2 r3 r4 r5; do echo "ok   reflow-search/$cr_name (passed as expected)"; done
    echo "ok   reflow-search/table (5 rows)")"
  cr_got="$(cr_reflow "$cr_tmp/first.tsv" -unset)"
  cr_row reflow-stop-off-without-switch "$(cr_diff "$cr_got" "$cr_off")"

  cr_bad=""
  for cr_value in yes 0 "" " 1" "1 " true; do
    cr_got="$(cr_reflow "$cr_tmp/first.tsv" "$cr_value")"
    [[ "$cr_got" == "$cr_off" ]] || cr_bad+=" SELFTEST_STOP_AT_FIRST_FAIL='$cr_value' stopped the run:$(cr_diff "$cr_got" "$cr_off");"
  done
  cr_row reflow-stop-switch-not-1 "$cr_bad"

  cr_table "$cr_tmp/text.tsv" failtext:"FAIL x" pass:PASS fail:PASS pass:PASS
  cr_want="$(echo "ok   reflow-search/r1 (failed as expected: FAIL x)"
    echo "ok   reflow-search/r2 (passed as expected)"
    cr_fail_lines r3
    echo "FAIL reflow-search/table: stopped after reflow-search/r3, the first failing row (SELFTEST_STOP_AT_FIRST_FAIL=1); 1 of 4 rows not reported")"
  cr_got="$(cr_reflow "$cr_tmp/text.tsv" 1)"
  cr_row reflow-ok-line-mentions-fail "$(cr_diff "$cr_got" "$cr_want")"

  # The runner arguments of Replikanti/interviewscam#61 (before the hang
  # rows, whose hung flag stops every later call). reflow_search_runner:
  # the label names every row and the table line; mode cells hands
  # cmd_reflow no_reveal_cells False and no_search True, the default mode
  # the reverse (the stub's outcome `args` prints both as its finding).
  printf 'r1\toutcome.txt\tpass\targs\tno_reveal_cells False, no_search True, no_style_baseline True, no_region_cells True, wide_region_cells False\n' >"$cr_tmp/cells.tsv"
  printf 'r1\toutcome.txt\tpass\targs\tno_reveal_cells True, no_search False, no_style_baseline True, no_region_cells True, wide_region_cells False\n' >"$cr_tmp/search.tsv"
  cr_got="$(cr_reflow "$cr_tmp/cells.tsv" -unset "" x-cells cells)"
  cr_want="$(printf 'ok   x-cells/r1 (failed as expected: no_reveal_cells False, no_search True, no_style_baseline True, no_region_cells True, wide_region_cells False)\nok   x-cells/table (1 rows)')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-label-and-cells-mode "$cr_bad"
  cr_got="$(cr_reflow "$cr_tmp/search.tsv" -unset)"
  cr_want="$(printf 'ok   reflow-search/r1 (failed as expected: no_reveal_cells True, no_search False, no_style_baseline True, no_region_cells True, wide_region_cells False)\nok   reflow-search/table (1 rows)')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-default-label-and-mode "$cr_bad"
  # The style modes of Replikanti/interviewscam#63: mode style hands
  # cmd_reflow no_reveal_cells True, no_search True and no_style_baseline
  # False, mode style-cells the cells on; both write the pinned built
  # stylesheet (a file under tests/fixtures/site/pass-built-pins next to the
  # stub's tools/, named by the stub's BUILT_STYLESHEET_SHA256) over the
  # base's one stylesheet, fail a row when its bytes have another digest,
  # and apply the edits of the file key skip-link-style.tsv to a copy of
  # the table next to the stub, which the module then names with its
  # digest.
  local cr_sroot="$cr_tmp/style-root" cr_spin
  mkdir -p "$cr_sroot/tools" "$cr_sroot/tests/fixtures/site/pass-built-pins/public/css" \
    "$cr_tmp/style-base/js" "$cr_tmp/style-base/css"
  cp "$cr_tmp/stub.py" "$cr_tmp/real.txt" "$cr_sroot/tools/"
  printf 'body{}\n' >"$cr_tmp/pinned.css"
  cr_spin="$(sha256sum "$cr_tmp/pinned.css" | cut -c1-64)"
  printf '%s\n' "$cr_spin" >"$cr_sroot/tools/pin.txt"
  cp "$cr_tmp/pinned.css" "$cr_sroot/tests/fixtures/site/pass-built-pins/public/css/site.min.$cr_spin.css"
  printf '# chrome: x\nrow\n' >"$cr_sroot/tools/skip-link-style.tsv"
  printf 'style\n' >"$cr_tmp/style-base/outcome.txt"
  printf 'old\n' >"$cr_tmp/style-base/css/site.min.0b.css"
  cp "$cr_tmp/reflow-base/js/search.min.0a.js" "$cr_tmp/style-base/js/"
  cp "$cr_tmp/reflow-base/index.html" "$cr_tmp/style-base/"
  printf 'r1\toutcome.txt\tstyle\targs\tno_reveal_cells True, no_search True, no_style_baseline False, no_region_cells True, wide_region_cells False\n' >"$cr_tmp/style-args.tsv"
  printf 'r1\toutcome.txt\tstyle\targs\tno_reveal_cells False, no_search True, no_style_baseline False, no_region_cells True, wide_region_cells False\n' >"$cr_tmp/style-cells-args.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/style-args.tsv" -unset "" x-style style)"
  cr_want="$(printf 'ok   x-style/r1 (failed as expected: no_reveal_cells True, no_search True, no_style_baseline False, no_region_cells True, wide_region_cells False)\nok   x-style/table (1 rows)')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" mode style: $(tr '\n' '|' <<<"$cr_got")"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/style-cells-args.tsv" -unset "" x-style style-cells)"
  cr_want="$(printf 'ok   x-style/r1 (failed as expected: no_reveal_cells False, no_search True, no_style_baseline False, no_region_cells True, wide_region_cells False)\nok   x-style/table (1 rows)')"
  [[ "$cr_got" == "$cr_want" ]] || cr_bad+=" mode style-cells: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-style-modes "$cr_bad"
  # Mode region-cells (Replikanti/interviewscam#74): the region cells on and
  # the rest off, and the pinned stylesheet in place of the base's, while
  # the style table stays the module's own (no copy).
  printf 'r1\toutcome.txt\tstyle\targs\tno_reveal_cells True, no_search True, no_style_baseline True, no_region_cells False, wide_region_cells False\n' >"$cr_tmp/region-args.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/region-args.tsv" -unset "" x-region region-cells)"
  cr_want="$(printf 'ok   x-region/r1 (failed as expected: no_reveal_cells True, no_search True, no_style_baseline True, no_region_cells False, wide_region_cells False)\nok   x-region/table (1 rows)')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  printf 'r1\toutcome.txt\t-\t-\tstylesheet ['"'"'%s'"'"'], table '"'"'# chrome: x\\nrow\\n'"'"' pinned False, copy False\n' "${cr_spin:0:12}" >"$cr_tmp/region-swap.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/region-swap.tsv" -unset "" x-region region-cells)"
  grep -q '^ok   x-region/r1 (failed as expected: ' <<<"$cr_got" \
    || cr_bad+=" swap: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-region-cells-mode "$cr_bad"
  # Mode region-records (Replikanti/interviewscam#82): records mode's cells
  # (the region cells on, wide_region_cells True), the rest off, and the
  # pinned stylesheet in place of the base's, the style table the module's
  # own.
  printf 'r1\toutcome.txt\tstyle\targs\tno_reveal_cells True, no_search True, no_style_baseline True, no_region_cells False, wide_region_cells True\n' >"$cr_tmp/records-args.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/records-args.tsv" -unset "" x-records region-records)"
  cr_want="$(printf 'ok   x-records/r1 (failed as expected: no_reveal_cells True, no_search True, no_style_baseline True, no_region_cells False, wide_region_cells True)\nok   x-records/table (1 rows)')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/region-swap.tsv" -unset "" x-records region-records)"
  grep -q '^ok   x-records/r1 (failed as expected: ' <<<"$cr_got" \
    || cr_bad+=" swap: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-region-records-mode "$cr_bad"
  # Mode revealed (Replikanti/interviewscam#80): the region cells on and the
  # rest off, the pinned stylesheet, Home alone, the cells with the script
  # running alone, and REFLOW_REVEALED_OUTSIDE as the module has it.
  printf 'r1\toutcome.txt\tstyle\targs\tno_reveal_cells True, no_search True, no_style_baseline True, no_region_cells False, wide_region_cells False\nr2\toutcome.txt\tstyle\tcells\t%s\n' \
    "cells ['320/0', '1280/0'], outside 1, pages ['index.html']" >"$cr_tmp/revealed-args.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/revealed-args.tsv" -unset "" x-revealed revealed | cut -d' ' -f1-4)"
  cr_want="$(printf 'ok   x-revealed/r1\nok   x-revealed/r2\nok   x-revealed/table')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/region-swap.tsv" -unset "" x-revealed revealed)"
  grep -q '^ok   x-revealed/r1 (failed as expected: ' <<<"$cr_got" \
    || cr_bad+=" swap: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-revealed-mode "$cr_bad"
  printf 'r1\toutcome.txt\t-\t-\tstylesheet ['"'"'%s'"'"'], table '"'"'# chrome: x\\nrow\\n'"'"' pinned True, copy True\n' "${cr_spin:0:12}" >"$cr_tmp/style-swap.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/style-swap.tsv" -unset "" x-style style)"
  cr_bad=""
  grep -q '^ok   x-style/r1 (failed as expected: ' <<<"$cr_got" \
    || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_row style-stylesheet-swap "$cr_bad"
  printf 'r1\tskip-link-style.tsv\trow\tedited\ttable '"'"'# chrome: x\\nedited\\n'"'"' pinned True, copy True\n' >"$cr_tmp/style-key.tsv"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/style-key.tsv" -unset "" x-style style)"
  cr_bad=""
  grep -q '^ok   x-style/r1 (failed as expected: ' <<<"$cr_got" \
    || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  [[ "$(cat "$cr_sroot/tools/skip-link-style.tsv")" == $'# chrome: x\nrow' ]] \
    || cr_bad+=" the real table changed;"
  cr_row style-table-key "$cr_bad"
  # A pin whose file holds other bytes: the copy is refused, not written.
  cr_spin="$(printf 'x' | sha256sum | cut -c1-64)"
  printf '%s\n' "$cr_spin" >"$cr_sroot/tools/pin.txt"
  cp "$cr_tmp/pinned.css" "$cr_sroot/tests/fixtures/site/pass-built-pins/public/css/site.min.$cr_spin.css"
  cr_got="$(cr_stub="$cr_sroot/tools/stub.py" cr_base="$cr_tmp/style-base" cr_reflow "$cr_tmp/style-swap.tsv" -unset "" x-style style)"
  cr_bad=""
  grep -qF 'FAIL x-style/r1: the pinned built stylesheet site.min.' <<<"$cr_got" \
    && grep -qF 'is missing or has another SHA-256 than BUILT_STYLESHEET_SHA256' <<<"$cr_got" \
    || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_row style-stylesheet-digest "$cr_bad"
  # The EXIT2 expect (fix round 1): a usage error with the text is ok, the
  # same error with another text, or exit 1 with the text, is a FAIL.
  printf 'r1\toutcome.txt\tpass\tusage\tEXIT2 the cell did not apply\nr2\toutcome.txt\tpass\tusage\tEXIT2 another text\nr3\toutcome.txt\tpass\tfail\tEXIT2 stub finding\n' >"$cr_tmp/exit2.tsv"
  cr_got="$(cr_reflow "$cr_tmp/exit2.tsv" -unset "" x-cells cells)"
  cr_bad=""
  grep -qxF 'ok   x-cells/r1 (exit 2 as expected: the cell did not apply)' <<<"$cr_got" \
    || cr_bad+=" r1 is not ok;"
  grep -qF "FAIL x-cells/r2: expected exit 2 and 'another text'; got exit 2" <<<"$cr_got" \
    || cr_bad+=" r2 did not fail;"
  grep -qF "FAIL x-cells/r3: expected exit 2 and 'stub finding'; got exit 1" <<<"$cr_got" \
    || cr_bad+=" r3 did not fail;"
  cr_row reflow-exit2-expect "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"

  # reflow-only-expect (Replikanti/interviewscam#76): `ONLY <text>` needs
  # exit 1, at least one line that starts with "FAIL: " and the text in
  # every such line; the same two findings pass a plain expect, and one
  # that starts with ONLY without the space is a plain expect.
  printf '%s\toutcome.txt\tpass\t%s\t%s\n' \
    r1 fail 'ONLY stub finding' r2 both 'ONLY the wanted text' \
    r3 two 'ONLY the wanted text' r4 two 'the wanted text' \
    r5 zero 'ONLY the wanted text' r6 usagefind 'ONLY the wanted text' \
    r7 usage 'ONLY the cell did not apply' r8 'many note*1' 'ONLY note' \
    r9 two 'ONLY stub checked' r10 fail 'ONLYstub finding' \
    r11 pass 'ONLY stub checked' r12 two 'ONLY nowhere' \
    r13 usage 'EXIT2 ONLY the cell' >"$cr_tmp/only.tsv"
  cr_got="$(cr_reflow "$cr_tmp/only.tsv" -unset | grep '^ok   \|^FAIL ')"
  cr_want="$(cat <<'TXT'
ok   reflow-search/r1 (failed as expected, with no other finding: stub finding)
ok   reflow-search/r2 (failed as expected, with no other finding: the wanted text)
FAIL reflow-search/r3: expected exit 1 and only 'the wanted text'; got exit 1; output:
ok   reflow-search/r4 (failed as expected: the wanted text)
FAIL reflow-search/r5: expected exit 1 and only 'the wanted text'; got exit 0; output:
FAIL reflow-search/r6: expected exit 1 and only 'the wanted text'; got exit 2; output:
FAIL reflow-search/r7: expected exit 1 and only 'the cell did not apply'; got exit 2; output:
FAIL reflow-search/r8: expected exit 1 and only 'note'; got exit 1; output:
FAIL reflow-search/r9: expected exit 1 and only 'stub checked'; got exit 1; output:
FAIL reflow-search/r10: expected exit 1 and 'ONLYstub finding'; got exit 1; output:
FAIL reflow-search/r11: expected exit 1 and only 'stub checked'; got exit 0; output:
FAIL reflow-search/r12: expected exit 1 and only 'nowhere'; got exit 1; output:
FAIL reflow-search/r13: expected exit 2 and 'ONLY the cell'; got exit 2; output:
ok   reflow-search/table (13 rows)
TXT
)"
  cr_row reflow-only-expect "$(cr_diff "$cr_got" "$cr_want")"
  # reflow-only-empty-text: `ONLY ` without a text, or with blanks alone,
  # is a malformed row, as a duplicate name is.
  printf '%s\toutcome.txt\tpass\tfail\t%s\n' r1 'ONLY ' r2 'ONLY   ' r3 'ONLY' \
    >"$cr_tmp/only-empty.tsv"
  cr_got="$(cr_reflow "$cr_tmp/only-empty.tsv" -unset | grep '^ok   \|^FAIL ')"
  cr_want="$(cat <<'TXT'
FAIL reflow-search/table: malformed or duplicate row ['r1', 'outcome.txt', 'pass', 'fail', 'ONLY ']
FAIL reflow-search/table: malformed or duplicate row ['r2', 'outcome.txt', 'pass', 'fail', 'ONLY   ']
FAIL reflow-search/r3: expected exit 1 and 'ONLY'; got exit 1; output:
FAIL reflow-search/table: 3 rows, 2 malformed
TXT
)"
  cr_row reflow-only-empty-text "$(cr_diff "$cr_got" "$cr_want")"
  # reflow-all-expect (Replikanti/interviewscam#80): `ALL <a> && <b>` needs
  # exit 1 and every text in the output, wherever it stands; one that starts
  # with ALL without the space, or holds && without ALL, is a plain expect.
  printf '%s\toutcome.txt\tpass\t%s\t%s\n' \
    r1 both 'ALL the wanted text && the wanted text too' \
    r2 two 'ALL the wanted text && another finding && stub checked' \
    r3 two 'ALL the wanted text && nowhere' r4 two 'ALL nowhere && the wanted text' \
    r5 two 'ALL the wanted text' r6 zero 'ALL the wanted text && occlusion' \
    r7 usagefind 'ALL the wanted text && occlusion' \
    r8 pass 'ALL stub && checked' r9 fail 'ALLstub finding' \
    r10 two 'the wanted text && another finding' >"$cr_tmp/all.tsv"
  cr_got="$(cr_reflow "$cr_tmp/all.tsv" -unset | grep '^ok   \|^FAIL ')"
  cr_want="$(cat <<'TXT'
ok   reflow-search/r1 (failed as expected, with every text: the wanted text && the wanted text too)
ok   reflow-search/r2 (failed as expected, with every text: the wanted text && another finding && stub checked)
FAIL reflow-search/r3: expected exit 1 and all of 'the wanted text && nowhere'; got exit 1; output:
FAIL reflow-search/r4: expected exit 1 and all of 'nowhere && the wanted text'; got exit 1; output:
ok   reflow-search/r5 (failed as expected, with every text: the wanted text)
FAIL reflow-search/r6: expected exit 1 and all of 'the wanted text && occlusion'; got exit 0; output:
FAIL reflow-search/r7: expected exit 1 and all of 'the wanted text && occlusion'; got exit 2; output:
FAIL reflow-search/r8: expected exit 1 and all of 'stub && checked'; got exit 0; output:
FAIL reflow-search/r9: expected exit 1 and 'ALLstub finding'; got exit 1; output:
FAIL reflow-search/r10: expected exit 1 and 'the wanted text && another finding'; got exit 1; output:
ok   reflow-search/table (10 rows)
TXT
)"
  cr_row reflow-all-expect "$(cr_diff "$cr_got" "$cr_want")"
  # reflow-all-empty-text: a part without a text, which every output holds,
  # makes the row malformed.
  printf '%s\toutcome.txt\tpass\tfail\t%s\n' r1 'ALL ' r2 'ALL stub && ' \
    r3 'ALL  && stub' r4 'ALL stub &&  && finding' r5 'ALL stub &&' >"$cr_tmp/all-empty.tsv"
  cr_got="$(cr_reflow "$cr_tmp/all-empty.tsv" -unset | grep '^ok   \|^FAIL ')"
  cr_want="$(cat <<'TXT'
FAIL reflow-search/table: malformed or duplicate row ['r1', 'outcome.txt', 'pass', 'fail', 'ALL ']
FAIL reflow-search/table: malformed or duplicate row ['r2', 'outcome.txt', 'pass', 'fail', 'ALL stub && ']
FAIL reflow-search/table: malformed or duplicate row ['r3', 'outcome.txt', 'pass', 'fail', 'ALL  && stub']
FAIL reflow-search/table: malformed or duplicate row ['r4', 'outcome.txt', 'pass', 'fail', 'ALL stub &&  && finding']
FAIL reflow-search/table: malformed or duplicate row ['r5', 'outcome.txt', 'pass', 'fail', 'ALL stub &&']
FAIL reflow-search/table: 5 rows, 5 malformed
TXT
)"
  cr_row reflow-all-empty-text "$(cr_diff "$cr_got" "$cr_want")"
  # reflow-base-cell (Replikanti/interviewscam#80): the patch BASE_CELL=1
  # leaves the first region cell alone, also in a row with further edits
  # after the patch list; without it every cell stays, and
  # REFLOW_REVEALED_OUTSIDE is 0 unless the row's patch list sets it.
  {
    printf 'r1\toutcome.txt\tpass\tcells\t%s\n' "cells ['320/0', '320/2', '1280/0', '1280/2'], outside 0, pages ['a-z/index.html', 'index.html']"
    printf 'r2\toutcome.txt\tpass\tcells\t%s\tBASE_CELL=1\n' "cells ['320/0'], outside 0, pages"
    printf 'r3\tindex.html\tdefer\tdefer x\t%s\tREFLOW_REVEALED_OUTSIDE=1,BASE_CELL=1\toutcome.txt\tpass\tcells\n' "cells ['320/0'], outside 1, pages"
    printf 'r4\tindex.html\tdefer\tdefer x\t%s\t\toutcome.txt\tpass\tcells\n' "cells ['320/0', '320/2', '1280/0', '1280/2'], outside 0, pages"
  } >"$cr_tmp/base-cell.tsv"
  cr_got="$(cr_reflow "$cr_tmp/base-cell.tsv" -unset | cut -d' ' -f1-4)"
  cr_want="$(printf 'ok   reflow-search/r1\nok   reflow-search/r2\nok   reflow-search/r3\nok   reflow-search/r4\nok   reflow-search/table')"
  cr_bad=""
  [[ "$cr_got" == "$cr_want" ]] || cr_bad=" output: $(tr '\n' '|' <<<"$cr_got")"
  cr_row reflow-base-cell "$cr_bad"
  # cr_lines <tag> <from> <to>: the detail lines of those stub findings.
  cr_lines() {
    local cr_n
    for ((cr_n = $2; cr_n <= $3; cr_n++)); do
      case "$1" in
        -) printf '     | FAIL: stub (case (8), search): finding %s\n' "$cr_n" ;;
        note) printf '     | note %s\n' "$cr_n" ;;
        *) printf '     | FAIL: stub (case (8), search): (%s) finding %s\n' "$1" "$cr_n" ;;
      esac
    done
  }
  # cr_output <many word> <want>: the detail lines of a FAIL row of it.
  cr_output() {
    printf 'r1\toutcome.txt\tpass\tmany %s\tPASS\n' "$1" >"$cr_tmp/many.tsv"
    cr_got="$(cr_reflow "$cr_tmp/many.tsv" -unset)"
    cr_bad+="$(cr_diff "$cr_got" "$(printf '%s\n%s\n%s' \
      'FAIL reflow-search/r1: expected exit 0; got exit 1; output:' "$2" \
      'ok   reflow-search/table (1 rows)')")"
  }
  # reflow-fail-output-short (Replikanti/interviewscam#76): an output of at
  # most 12 lines prints whole, without a tally.
  cr_bad=""
  cr_output '8e*10 2*1 note*1' "$(cr_lines 8e 1 10; cr_lines 2 11 11; cr_lines note 12 12)"
  cr_output '2*1' "$(cr_lines 2 1 1)"
  cr_row reflow-fail-output-short "$cr_bad"
  # reflow-fail-output-long: from 13 lines on the tally in the order of the
  # first appearance, the findings of the rarer tags that the last 12 lines
  # do not hold, and the last 12 lines; the location's (8) is no tag, two
  # tags equally frequent count the first one as the common one, findings
  # of one tag alone give no rare line, and an output without findings is
  # its tail alone.
  cr_bad=""
  cr_output '8e*1 2*1 8e*9 note*2' "$(echo '     | findings: (8e) 10, (2) 1'
    cr_lines 2 2 2; cr_lines 8e 3 11; cr_lines note 12 13 )"
  cr_output '8e*11 note*2' "$(echo '     | findings: (8e) 11'
    cr_lines 8e 2 11; cr_lines note 12 13)"
  cr_output '2*1 occlusion*1 8e*30 note*2' "$(echo '     | findings: (2) 1, (occlusion) 1, (8e) 30'
    cr_lines 2 1 1; cr_lines occlusion 2 2; cr_lines 8e 23 32; cr_lines note 33 34)"
  cr_output '2*1 8e*30 occlusion*1 note*2' "$(echo '     | findings: (2) 1, (8e) 30, (occlusion) 1'
    cr_lines 2 1 1; cr_lines 8e 23 31; cr_lines occlusion 32 32; cr_lines note 33 34)"
  cr_output '2*10 3*10' "$(echo '     | findings: (2) 10, (3) 10'
    cr_lines 2 9 10; cr_lines 3 11 20)"
  cr_output '3*10 2*10 note*10' "$(echo '     | findings: (3) 10, (2) 10'
    cr_lines 2 11 18; cr_lines 2 19 20; cr_lines note 21 30)"
  cr_output '-*1 8e*20' "$(echo '     | findings: (-) 1, (8e) 20'
    cr_lines - 1 1; cr_lines 8e 10 21)"
  cr_output 'note*20' "$(cr_lines note 9 20)"
  cr_row reflow-fail-output-long "$cr_bad"
  # reflow-fail-output-cap: 40 rare findings print, and the 41st and later
  # ones are counted.
  cr_bad=""
  cr_output '2*41 8e*60' "$(echo '     | findings: (2) 41, (8e) 60'
    cr_lines 2 1 40; echo '     | and 1 more'; cr_lines 8e 90 101)"
  cr_output '2*40 8e*60' "$(echo '     | findings: (2) 40, (8e) 60'
    cr_lines 2 1 40; cr_lines 8e 89 100)"
  cr_row reflow-fail-output-cap "$cr_bad"

  # The watchdog passes the command's status on: a runner that fails
  # without hanging (no table: a traceback, exit 1) and one whose process
  # group gets SIGTERM from its own row (128 + 15), with no watchdog line
  # and no hung flag.
  local cr_t0 cr_pid cr_line cr_job cr_wd
  cr_bad=""
  cr_got="$(cr_reflow "$cr_tmp/no-such-table.tsv" 1)"
  cr_rc=$?
  [[ $cr_rc -eq 1 ]] || cr_bad+=" no table: exit $cr_rc, not the runner's 1;"
  grep -q '^FileNotFoundError' <<<"$cr_got" || cr_bad+=" no table: no FileNotFoundError in $(tr '\n' '|' <<<"$cr_got");"
  cr_table "$cr_tmp/term.tsv" term:PASS
  cr_got="$(cr_reflow "$cr_tmp/term.tsv" 1)"
  cr_rc=$?
  [[ $cr_rc -eq 143 ]] || cr_bad+=" SIGTERM to the runner's group: exit $cr_rc, not 143;"
  ! grep -q '^case-runner watchdog:' <<<"$cr_got" || cr_bad+=" a watchdog line without a hang;"
  [[ ! -e "$cr_tmp/hung" ]] || cr_bad+=" a hung flag without a hang;"
  cr_row watchdog-passes-status "$cr_bad"

  # After a normal exit the process group is killed too: a stub row that
  # leaves a background sleeper (60 s) in the runner's group and returns,
  # whose sleeper must be gone within 5 s of the call.
  cr_table "$cr_tmp/leave.tsv" leave:PASS
  cr_got="$(cr_reflow "$cr_tmp/leave.tsv" 1)"
  cr_rc=$?
  cr_bad=""
  [[ $cr_rc -eq 0 ]] || cr_bad+=" exit $cr_rc, not 0;"
  [[ "$cr_got" == "$(printf 'ok   reflow-search/r1 (passed as expected)\nok   reflow-search/table (1 rows)')" ]] \
    || cr_bad+="$(cr_diff "$cr_got" x);"
  if [[ -s "$cr_tmp/leave.pid" ]]; then
    cr_pid="$(<"$cr_tmp/leave.pid")"
    for _ in {1..50}; do
      st_alive "$cr_pid" || break
      sleep 0.1
    done
    ! st_alive "$cr_pid" || cr_bad+=" the sleeper $cr_pid the stub left still runs 5 s after the call;"
  else
    cr_bad+=" the stub never ran (no leave.pid);"
  fi
  cr_row watchdog-kills-after-exit "$cr_bad"

  # SIGTERM to the watchdog itself (a timeout(1) of the whole self-test,
  # a closed terminal sends SIGHUP) still kills the runner's group, which
  # has its own session: the hang stub's worker must be gone within 5 s.
  # The row signals only a process it has identified positively (review
  # run 2 of interviewscam-site#41): exactly one process whose argv starts
  # as the watchdog's (python3 -I -B - 30 <cr_tmp>/watch.log) and that runs
  # below the background job, as its child or as the child of the job's
  # subshell (cr_reflow's body is a subshell). The worker's session leader
  # must be a child of that watchdog, so the runner is in a session of its
  # own; otherwise nothing is signalled, the row fails and waits for the
  # watchdog's own 30 s limit.
  # cr_stat <pid> <field>: field 1 = ppid, 3 = session of /proc/<pid>/stat
  # (counted after the state; empty when the process is gone).
  cr_stat() {
    local st f
    { st="$(<"/proc/$1/stat")"; } 2>/dev/null || return 1
    read -r -a f <<<"${st##*) }"
    echo "${f[$2]}"
  }
  local cr_d cr_p cr_a cr_argv cr_found cr_sid
  cr_bad=""
  rm -f "$cr_tmp/hang.pid"
  cr_table "$cr_tmp/hang.tsv" hang:PASS
  cr_marker="$cr_tmp/hang.pid" cr_reflow "$cr_tmp/hang.tsv" 1 30 >"$cr_tmp/term.out" 2>&1 &
  cr_job=$!
  # Up to the start wait plus 5 s: the stub's start takes seconds on a
  # loaded machine (Replikanti/interviewscam#84), and the watchdog's 30 s
  # count from the marker.
  for _ in {1..1550}; do
    [[ -s "$cr_tmp/hang.pid" ]] && break
    kill -0 "$cr_job" 2>/dev/null || break
    sleep 0.1
  done
  cr_pid="" cr_wd="" cr_found=()
  cr_argv="$(printf '%s\n' python3 -I -B - 30 "$cr_tmp/watch.log")"
  # One grep names the candidates (the log path is only in the watchdog's
  # arguments); a loop over every process of a busy machine took longer
  # than the watchdog's 30 s from the marker (Replikanti/interviewscam#84).
  # Each candidate still has to match the whole argv.
  while IFS= read -r cr_d; do
    cr_d="${cr_d%/cmdline}"
    cr_p="${cr_d#/proc/}"
    [[ "$({ tr '\0' '\n' <"$cr_d/cmdline"; } 2>/dev/null | head -n 6)" == "$cr_argv" ]] || continue
    cr_a="$(cr_stat "$cr_p" 1)"
    [[ "$cr_a" == "$cr_job" || "$(cr_stat "$cr_a" 1)" == "$cr_job" ]] && cr_found+=("$cr_p")
  done < <(grep -al -- "$cr_tmp/watch[.]log" /proc/[0-9]*/cmdline 2>/dev/null)
  if [[ ! -s "$cr_tmp/hang.pid" ]]; then
    if grep -q '^case-runner watchdog: not run' "$cr_tmp/term.out"; then
      cr_bad+=" not run: an earlier call hung or did not start; nothing signalled;"
    else
      cr_bad+=" the hang stub did not start within $cr_start_wait_s s (start latency, not the watchdog); nothing signalled;"
    fi
  elif [[ ${#cr_found[@]} -ne 1 ]]; then
    cr_bad+=" ${#cr_found[@]} watchdog processes below the job, want exactly 1; nothing signalled;"
  else
    cr_pid="$(<"$cr_tmp/hang.pid")"
    cr_sid="$(cr_stat "$cr_pid" 3)"
    if [[ -z "$cr_sid" || "$(cr_stat "$cr_sid" 1)" != "${cr_found[0]}" ]]; then
      cr_bad+=" the worker's session leader ${cr_sid:-?} is not a child of the watchdog ${cr_found[0]} (the runner has no session of its own); nothing signalled;"
    else
      cr_wd="${cr_found[0]}"
      kill -TERM "$cr_wd"
    fi
  fi
  wait "$cr_job"
  cr_rc=$?
  if [[ -n "$cr_wd" ]]; then
    [[ $cr_rc -eq 143 ]] || cr_bad+=" the watchdog exited $cr_rc, not 143;"
    for _ in {1..50}; do
      st_alive "$cr_pid" || break
      sleep 0.1
    done
    ! st_alive "$cr_pid" || cr_bad+=" the hang stub's worker $cr_pid still runs 5 s after SIGTERM to the watchdog;"
    [[ ! -e "$cr_tmp/hung" ]] || cr_bad+=" a hung flag after SIGTERM;"
  fi
  rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung"
  cr_row watchdog-term-kills-group "$cr_bad${cr_bad:+ output: $(tail -n 5 "$cr_tmp/term.out" | tr '\n' '|')}"
  # A marked row that fails stops the marked rows after it (sticky lost
  # flag): with a broken watchdog each of them can wait out a stub's 60 s or
  # a start wait, and the failure is already reported.
  [[ -z "$cr_bad" ]] || : >"$cr_tmp/lost"

  # The clock of a hang starts at the start marker, not at the launch
  # (Replikanti/interviewscam#84): the stub loads the whole of
  # tools/sitecheck.py, uncached (python3 -I -B), before it reaches its
  # hang word, and on a loaded machine that took 10 to 35 s, far past a 5 s
  # limit counted from the launch. cr_left counts the live processes whose
  # command line names the stub (the runner and its pool workers).
  cr_left() {
    grep -al -- "$cr_tmp/[s]tub.py" /proc/[0-9]*/cmdline 2>/dev/null | wc -l
  }
  # cr_wait_marker <job>: polls hang.pid up to the start wait plus 5 s (the
  # job's own end stops it); sets cr_t1 to SECONDS at the moment the marker
  # has a byte, or leaves it empty.
  cr_wait_marker() {
    cr_t1=""
    for _ in {1..1550}; do
      if [[ -s "$cr_tmp/hang.pid" ]]; then
        cr_t1=$SECONDS
        return 0
      fi
      kill -0 "$1" 2>/dev/null || return 0
      sleep 0.1
    done
  }
  # cr_start_text <rc> <got> <what>: the problem text of a marked call that
  # did not run or did not start, empty for any other result. A start line
  # with a pid in the marker is the watchdog's fault; only an empty marker
  # is start latency (review run 1 of interviewscam-site#53, finding 2).
  cr_start_text() {
    if [[ "$2" == "case-runner watchdog: not run, an earlier reflow_search_runner call hung" \
      || "$2" == "case-runner watchdog: not run, an earlier reflow_search_runner call hung or did not start" ]]; then
      printf ' not run: an earlier call hung or did not start;'
    elif [[ $1 -eq 125 ]]; then
      if [[ "$(cat "$cr_tmp/hang.pid" 2>/dev/null)" =~ ^[0-9]+$ ]]; then
        printf ' the watchdog gave the start line although the marker holds a pid (the watchdog is at fault, not start latency);'
      else
        printf ' the %s stub did not start within %s s (start latency, not the watchdog);' "$3" "$cr_start_wait_s"
      fi
    fi
  }
  # The `late` stub writes an empty marker at once and its pid 3 s later
  # (and records the time in late.t), and the limit is 4 s: a clock from the
  # launch, or from the empty file, would kill it before the pid is there or
  # less than 3 s after it. A stale non-empty marker planted before the call
  # must not start the clock either (the watchdog unlinks it at launch). The
  # time is the stub's own, not the row's poll's, so a descheduled row cannot
  # shorten it (review run 1, finding 3); the end is the row's clock after
  # the call, which can only lengthen it, so a 4 s kill shows as at least
  # 3 s and a kill that waited for the child's own end (60 s) as over 25 s.
  cr_table "$cr_tmp/late.tsv" late:PASS
  rm -f "$cr_tmp/late.t"
  printf 'stale' >"$cr_tmp/hang.pid"
  cr_marker="$cr_tmp/hang.pid" cr_reflow "$cr_tmp/late.tsv" 1 4 >"$cr_tmp/late.out" 2>&1 &
  cr_job=$!
  wait "$cr_job"
  cr_rc=$?
  cr_end="$(date +%s%N)"
  cr_got="$(<"$cr_tmp/late.out")"
  cr_bad="$(cr_start_text "$cr_rc" "$cr_got" late)"
  if [[ -z "$cr_bad" ]]; then
    [[ $cr_rc -eq 124 ]] || cr_bad+=" exit $cr_rc, not 124;"
    [[ "$(tail -n 1 <<<"$cr_got")" == "case-runner watchdog: reflow_search_runner did not exit within 4 s, its process group killed" ]] \
      || cr_bad+=" the last line is not the 4 s watchdog line;"
    if [[ "$(cat "$cr_tmp/hang.pid" 2>/dev/null)" =~ ^[0-9]+$ ]]; then
      cr_ns="$(cat "$cr_tmp/late.t" 2>/dev/null)"
      if [[ "$cr_ns" =~ ^[0-9]+$ ]]; then
        (( cr_end - cr_ns >= 3000000000 )) || cr_bad+=" killed $(( (cr_end - cr_ns) / 1000000 )) ms after the pid was written, want at least 3000 ms of the 4 s limit;"
        (( cr_end - cr_ns < 25000000000 )) || cr_bad+=" killed $(( (cr_end - cr_ns) / 1000000 )) ms after the pid was written, want far below the stub's own end (60 s);"
      else
        cr_bad+=" the stub recorded no time for the pid;"
      fi
      cr_pid="$(cat "$cr_tmp/hang.pid" 2>/dev/null)"
      for _ in {1..50}; do
        st_alive "$cr_pid" || break
        sleep 0.1
      done
      ! st_alive "$cr_pid" || cr_bad+=" the late stub's process $cr_pid still runs 5 s after the call;"
    else
      cr_bad+=" the marker holds '$(cat "$cr_tmp/hang.pid" 2>/dev/null)', not a pid: the clock did not wait for the marker;"
    fi
  fi
  rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung"
  cr_row watchdog-clock-starts-at-marker "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"
  [[ -z "$cr_bad" ]] || : >"$cr_tmp/lost"

  # A marked call whose child exits before it writes a marker keeps the
  # child's own status and does not wait out the start wait (a runner that
  # fails at once, as watchdog-passes-status does without a table).
  rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung"
  cr_t0=$SECONDS
  cr_got="$(cr_marker="$cr_tmp/hang.pid" cr_start_wait_s=60 cr_reflow "$cr_tmp/no-such-table.tsv" 1 5)"
  cr_rc=$?
  cr_bad=""
  [[ $cr_rc -eq 1 ]] || cr_bad+=" exit $cr_rc, not the runner's 1;"
  grep -q '^FileNotFoundError' <<<"$cr_got" || cr_bad+=" no FileNotFoundError;"
  ! grep -q '^case-runner watchdog:' <<<"$cr_got" || cr_bad+=" a watchdog line without a hang or a start failure;"
  (( SECONDS - cr_t0 < 30 )) || cr_bad+=" took $((SECONDS - cr_t0)) s, want far below the 60 s start wait;"
  [[ ! -e "$cr_tmp/hung" ]] || cr_bad+=" a hung flag without a hang;"
  cr_row watchdog-early-exit-passes-status "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"
  [[ -z "$cr_bad" ]] || : >"$cr_tmp/lost"

  # A stub that never writes the marker is a start failure of its own:
  # exit 125, the start line, its group killed, the flag written, and the
  # text names the start, never the watchdog. The row expects the failure
  # (cr_start_expected), so it does not stop the calls after it.
  cr_table "$cr_tmp/stall.tsv" stall:PASS
  rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung"
  cr_got="$(cr_marker="$cr_tmp/hang.pid" cr_start_wait_s=2 cr_start_expected=1 cr_reflow "$cr_tmp/stall.tsv" 1 5)"
  cr_rc=$?
  cr_bad=""
  [[ $cr_rc -eq 125 ]] || cr_bad+=" exit $cr_rc, not 125;"
  [[ "$(tail -n 1 <<<"$cr_got")" == "case-runner watchdog: reflow_search_runner did not start within 2 s (no start marker), its process group killed" ]] \
    || cr_bad+=" the last line is not the start line;"
  [[ "$(cr_diff "$cr_got" "")" == " reflow_search_runner never started, killed by the case-runner watchdog after 2 s; output: "* ]] \
    || cr_bad+=" cr_diff gave '$(cr_diff "$cr_got" "")';"
  for _ in {1..50}; do
    [[ "$(cr_left)" -eq 0 ]] && break
    sleep 0.1
  done
  [[ "$(cr_left)" -eq 0 ]] || cr_bad+=" $(cr_left) processes of the stub still run 5 s after the call;"
  [[ -e "$cr_tmp/hung" ]] || cr_bad+=" no hung flag written;"
  [[ ! -e "$cr_tmp/lost" ]] || cr_bad+=" the lost flag written for an expected start failure;"
  rm -f "$cr_tmp/hung"
  cr_row watchdog-start-failure "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"
  [[ -z "$cr_bad" ]] || : >"$cr_tmp/lost"

  # The sticky lost flag (review run 1 of interviewscam-site#53, finding 1):
  # a start failure nobody expected, and a hang of a call with no marker,
  # stop every later call at once, marked or not, so a run with a broken or
  # never-starting stub pays one start wait or one healthy limit and not one
  # for each marked row. The row runs only when no loss is recorded, and
  # clears the flags it made, the only place that does; a failing marked row
  # sets the flag too (a broken watchdog could make each of the rows after
  # it wait out a 60 s stub end).
  cr_table "$cr_tmp/stall.tsv" stall:PASS
  cr_bad=""
  if [[ -e "$cr_tmp/lost" ]]; then
    # Already lost: not run, and the flag stays for the rows after it.
    cr_bad+=" not run: an earlier call hung or did not start;"
  else
    rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung"
    cr_marker="$cr_tmp/hang.pid" cr_start_wait_s=2 cr_reflow "$cr_tmp/stall.tsv" 1 5 >/dev/null 2>&1
    [[ -e "$cr_tmp/lost" ]] || cr_bad+=" an unexpected start failure wrote no lost flag;"
    rm -f "$cr_tmp/hung"
    cr_t0=$SECONDS
    cr_got="$(cr_marker="$cr_tmp/hang.pid" cr_reflow "$cr_tmp/stall.tsv" 1 5; cr_reflow "$cr_tmp/stall.tsv" 1 5)"
    [[ "$cr_got" == "$(printf '%s\n%s' "case-runner watchdog: not run, an earlier reflow_search_runner call hung or did not start" "case-runner watchdog: not run, an earlier reflow_search_runner call hung or did not start")" ]] \
      || cr_bad+=" a call after the lost flag was not the not-run line;"
    (( SECONDS - cr_t0 < 5 )) || cr_bad+=" the calls after the lost flag took $((SECONDS - cr_t0)) s, want under 5 s;"
    rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung" "$cr_tmp/lost"
    cr_table "$cr_tmp/hang.tsv" hang:PASS
    cr_reflow "$cr_tmp/hang.tsv" 1 2 >/dev/null 2>&1
    [[ -e "$cr_tmp/lost" ]] || cr_bad+=" a hang of a call with no marker wrote no lost flag;"
    rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung" "$cr_tmp/lost"
    cr_table "$cr_tmp/ok.tsv" pass:PASS
    cr_marker="$cr_tmp/hang.pid" cr_start_wait_s=60 cr_reflow "$cr_tmp/ok.tsv" 1 5 >/dev/null 2>&1
    [[ -e "$cr_tmp/lost" ]] || cr_bad+=" a marked call that ended by itself with exit 0 wrote no lost flag;"
    rm -f "$cr_tmp/hang.pid" "$cr_tmp/hung" "$cr_tmp/lost"
  fi
  cr_row watchdog-lost-is-sticky "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"
  [[ -z "$cr_bad" ]] || : >"$cr_tmp/lost"

  # The watchdog rows come last: the hung flag they leave touches no
  # other row. The hang stub writes its pid in the pool worker that runs
  # the row and sleeps 60 s; a 5 s limit from that marker must end the
  # call with exit 124, the watchdog line last, the worker gone (only a
  # kill of the whole process group reaches it) and the flag written.
  cr_line="case-runner watchdog: reflow_search_runner did not exit within 5 s, its process group killed"
  cr_table "$cr_tmp/hang.tsv" hang:PASS
  rm -f "$cr_tmp/hang.pid"
  cr_marker="$cr_tmp/hang.pid" cr_reflow "$cr_tmp/hang.tsv" 1 5 >"$cr_tmp/kill.out" 2>&1 &
  cr_job=$!
  cr_wait_marker "$cr_job"
  wait "$cr_job"
  cr_rc=$?
  cr_t2=$SECONDS
  # A call that ended before the poll saw the marker leaves cr_t1 empty.
  cr_t1="${cr_t1:-$cr_t2}"
  cr_got="$(<"$cr_tmp/kill.out")"
  cr_bad="$(cr_start_text "$cr_rc" "$cr_got" hang)"
  if [[ -z "$cr_bad" ]]; then
    [[ $cr_rc -eq 124 ]] || cr_bad+=" exit $cr_rc, not 124;"
    [[ "$(tail -n 1 <<<"$cr_got")" == "$cr_line" ]] || cr_bad+=" the last line is not '$cr_line';"
    (( cr_t2 - cr_t1 < 30 )) || cr_bad+=" took $((cr_t2 - cr_t1)) s from the marker, want under 30 s;"
    if [[ -s "$cr_tmp/hang.pid" ]]; then
      cr_pid="$(<"$cr_tmp/hang.pid")"
      for _ in {1..50}; do
        st_alive "$cr_pid" || break
        sleep 0.1
      done
      ! st_alive "$cr_pid" || cr_bad+=" the hang stub's process $cr_pid still runs 5 s after the call;"
    else
      cr_bad+=" the hang stub never started (no start marker);"
    fi
    [[ -e "$cr_tmp/hung" ]] || cr_bad+=" no hung flag written;"
    # The killed row's copy of the base stays behind, inside cr_tmp: the
    # rows got TMPDIR, so a kill leaves nothing in the system temp directory.
    compgen -G "$cr_tmp/tmp/*/case/outcome.txt" >/dev/null \
      || cr_bad+=" the killed row left no copy under cr_tmp/tmp (TMPDIR not passed on);"
    [[ "$(cr_diff "$cr_got" "")" == " reflow_search_runner hung, killed by the case-runner watchdog after 5 s"* ]] \
      || cr_bad+=" cr_diff gave '$(cr_diff "$cr_got" "")';"
  fi
  cr_row watchdog-kills-hang "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"

  # After a hang no later call runs: the all-pass table prints only the
  # not-run line, at once.
  cr_want="$(for cr_name in r1 r2 r3 r4 r5; do echo "ok   reflow-search/$cr_name (passed as expected)"; done
    echo "ok   reflow-search/table (5 rows)")"
  cr_t0=$SECONDS
  cr_got="$(cr_reflow "$cr_tmp/all.tsv" 1)"
  cr_rc=$?
  cr_bad=""
  [[ $cr_rc -eq 1 ]] || cr_bad+=" exit $cr_rc, not 1;"
  [[ "$cr_got" == "case-runner watchdog: not run, an earlier reflow_search_runner call hung" ]] \
    || cr_bad+=" the output is not the not-run line;"
  (( SECONDS - cr_t0 < 5 )) || cr_bad+=" took $((SECONDS - cr_t0)) s, want under 5 s;"
  [[ "$(cr_diff "$cr_got" "$cr_want")" == " not run, an earlier reflow_search_runner call hung" ]] \
    || cr_bad+=" cr_diff gave '$(cr_diff "$cr_got" "$cr_want")';"
  cr_row watchdog-skips-after-hang "$cr_bad${cr_bad:+ output: $(tr '\n' '|' <<<"$cr_got")}"

  # site_cases_runner mode css: an edited stylesheet is renamed to the name
  # rule (l) needs for its new bytes and relinked on every page, and the
  # stylesheet pin names those bytes, for that row alone: c2 edits a page and
  # gets the module's own pin back (Replikanti/interviewscam#78). The built
  # pins stay on. Without the mode nothing is renamed, relinked or re-pinned.
  mkdir -p "$cr_tmp/site-base/public/css" "$cr_tmp/site-base/public/a"
  printf 'a{}' >"$cr_tmp/site-base/public/css/site.min.0a.css"
  printf '<link rel=stylesheet href=/css/site.min.0a.css>\n' >"$cr_tmp/site-base/public/index.html"
  printf '<link rel=stylesheet href=/css/site.min.0a.css>\n' >"$cr_tmp/site-base/public/a/index.html"
  printf 'c1\tpublic/css/site.min.0a.css\ta{}\tb{}\tnames True, linked True, no_built_pins False, pin sheet\nc2\tpublic/a/index.html\trel=stylesheet\trel="stylesheet"\tnames False, linked True, no_built_pins False, pin own\n' >"$cr_tmp/css.tsv"
  printf 'c1\tpublic/css/site.min.0a.css\ta{}\tb{}\tnames False, linked True, no_built_pins False, pin own\n' >"$cr_tmp/css-off.tsv"
  cr_bad=""
  cr_got="$(site_cases_runner "$cr_tmp/stub.py" "$cr_tmp/css.tsv" "$cr_tmp/site-base" \
    "$cr_tmp/schema" x css 2>&1)"
  [[ "$cr_got" == "$(printf 'ok   x/c1 (failed as expected: names True, linked True, no_built_pins False, pin sheet)\nok   x/c2 (failed as expected: names False, linked True, no_built_pins False, pin own)\nok   x/table (2 rows)')" ]] \
    || cr_bad+=" mode css: $(tr '\n' '|' <<<"$cr_got");"
  cr_got="$(site_cases_runner "$cr_tmp/stub.py" "$cr_tmp/css-off.tsv" "$cr_tmp/site-base" \
    "$cr_tmp/schema" x 2>&1)"
  [[ "$cr_got" == "$(printf 'ok   x/c1 (failed as expected: names False, linked True, no_built_pins False, pin own)\nok   x/table (1 rows)')" ]] \
    || cr_bad+=" no mode: $(tr '\n' '|' <<<"$cr_got");"
  cr_row site-css-mode-renames-relinks-and-repins "$cr_bad"
  rm -rf "$cr_tmp"
}

# reflow_isolation_case_pin <unittest -v output file> <tests dir>
# <module:count>... (Replikanti/interviewscam#66): one problem per line,
# nothing on a match (exit 1 / 0). The cases are counted per source file,
# not from the printed descriptions, which test code controls (a class
# body that sets __module__, a docstring shaped like a case line; review
# run 1 of interviewscam-site#41). The counting imports test code, so it
# runs in a child (python3 -I -B), never in the process that decides: a
# test file could otherwise send this process's output to /dev/null and
# make it exit 0 (review run 2). The child imports each tests/reflow/
# test_*.py by its name with the directory first on sys.path (as discover
# -t does), loads it with unittest's loader and checks that each case
# belongs to that file: its class's __module__ is the file's module and
# its test method (unwrapped from decorators such as mock.patch) was
# compiled from that file, which refuses a class imported or inherited
# from another file. It reports one JSON record per line on a pipe of its
# own (its stdout goes nowhere): per file a "file" record with the count
# or an "import-error" record, a "foreign" record per case that is not
# its file's own, and an "end" record with the numbers of files and
# cases. This process requires exit 0, only well-formed records, exactly
# one record per test_*.py file it globs itself, and the end record last
# and once with the report's totals; only then does it read the counts.
# Only the Ran line is read from the output (the file, as stdin carries
# the script): it must equal the cases the files hold, so cases discovery
# finds outside them (a subpackage) fail too. Problems: an empty pin; a
# malformed entry (not <test_name>:<n>, n a positive decimal without a
# leading zero) or a module pinned twice; a pinned module whose file is
# missing; a failed or malformed report; a file that does not import; a
# case that is not one of its file's; a pinned module with another number
# of cases, exact, both ways; a test_*.py file the pin does not list; no
# Ran line, two, or a count other than the files' total.
reflow_isolation_case_pin() {
  python3 -I -B - "$@" <<'PY'
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

CHILD = r"""
import importlib
import inspect
import json
import os
import sys
import unittest
from pathlib import Path

root, out = Path(sys.argv[1]), os.fdopen(int(sys.argv[2]), "w", encoding="utf-8")


def put(*record):
    out.write(json.dumps(list(record), ensure_ascii=True) + "\n")
    out.flush()


sys.path.insert(0, str(root))
files = cases = 0
for path in sorted(root.glob("test_*.py")):
    name = path.stem
    files += 1
    try:
        module = importlib.import_module(name)
    except Exception as exc:  # noqa: BLE001 (reported as a problem)
        put("import-error", name, f"{type(exc).__name__}: {exc}")
        continue
    if Path(getattr(module, "__file__", "") or "").resolve() != path:
        put("import-error", name, "it imports as another file")
        continue
    n, stack = 0, [unittest.TestLoader().loadTestsFromModule(module)]
    while stack:
        item = stack.pop()
        if isinstance(item, unittest.TestSuite):
            stack.extend(item)
            continue
        n += 1
        cls = type(item)
        method = getattr(cls, getattr(item, "_testMethodName", ""), None)
        code = getattr(inspect.unwrap(method), "__code__", None) if method is not None else None
        where = Path(code.co_filename).resolve() if code is not None else None
        if cls.__module__ != name or where != path:
            put("foreign", name, item.id(), cls.__module__, where.name if where else "no code")
    put("file", name, n)
    cases += n
put("end", files, cases)
out.close()
"""

out_path, tests_dir, *entries = sys.argv[1:]
root = Path(tests_dir).resolve()
text = Path(out_path).read_text(encoding="utf-8", errors="replace")
REF = "(REFLOW_ISOLATION_CASES in tools/selftest.sh)"
problems, pin = [], {}
if not entries:
    problems.append(f"the pin is empty {REF}")
for entry in entries:
    m = re.fullmatch(r"(test_[A-Za-z0-9_]+):([1-9][0-9]*)", entry)
    if m is None:
        problems.append(f"malformed pin entry {entry!r}, want <test_name>:<n>, n a positive "
                        f"decimal without a leading zero {REF}")
    elif m.group(1) in pin:
        problems.append(f"{m.group(1)} is pinned twice {REF}")
    else:
        pin[m.group(1)] = int(m.group(2))

# The count, in a child; its report on a pipe of its own.
read_end, write_end = os.pipe()
with tempfile.TemporaryFile() as err:
    child = subprocess.Popen([sys.executable, "-I", "-B", "-c", CHILD, str(root), str(write_end)],
                             pass_fds=(write_end,), stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=err)
    os.close(write_end)
    with os.fdopen(read_end, "rb") as report:
        data = report.read()
    child.wait()
    err.seek(0)
    err_tail = err.read().decode("utf-8", "replace").strip().splitlines()[-1:]
names = {path.stem for path in root.glob("test_*.py")}
SHAPES = {"file": (str, int), "import-error": (str, str), "foreign": (str, str, str, str),
          "end": (int, int)}
bad, records = [], []
if child.returncode != 0:
    bad.append(f"the counting child exited {child.returncode}"
               + (f": {err_tail[0]}" if err_tail else ""))
lines = data.decode("utf-8", "replace").splitlines()
if not lines:
    bad.append("the counting child gave no report")
for line in lines:
    try:
        record = json.loads(line)
    except ValueError:
        record = None
    if not (type(record) is list and record and record[0] in SHAPES
            and len(record) == 1 + len(SHAPES[record[0]])
            and all(type(v) is t for v, t in zip(record[1:], SHAPES[record[0]]))):
        bad.append(f"malformed report line {line[:120]!r}")
        continue
    records.append(record)
if lines and not bad and ([r[0] for r in records].count("end") != 1
                          or records[-1][0] != "end"):
    bad.append("the counting child's report does not end with its end record")
counts, seen = {}, set()
if not bad:
    for record in records[:-1]:
        kind, name = record[0], record[1]
        if kind == "end":
            continue
        if kind == "foreign":
            continue
        if name in seen:
            bad.append(f"duplicate report record for {name}")
            continue
        seen.add(name)
        if kind == "file":
            counts[name] = record[2]
    for name in sorted(names - seen):
        bad.append(f"no report record for tests/reflow/{name}.py")
    for name in sorted(seen - names):
        bad.append(f"a report record for {name}, which is not a test_*.py file here")
    if not bad and records[-1][1:] != [len(seen), sum(counts.values())]:
        bad.append(f"the end record says {records[-1][1]} files and {records[-1][2]} cases, "
                   f"the report holds {len(seen)} and {sum(counts.values())}")
problems += bad
if not bad:
    for record in records:
        if record[0] == "import-error":
            problems.append(f"tests/reflow/{record[1]}.py does not import: {record[2]}")
        elif record[0] == "foreign":
            problems.append(f"tests/reflow/{record[1]}.py: {record[2]} is not a case of this "
                            f"file (class module {record[3]}, method in {record[4]})")
for module, n in pin.items():
    if not (root / f"{module}.py").is_file():
        problems.append(f"tests/reflow/{module}.py is missing (pinned at {n} cases)")
    elif not bad and module in counts and counts[module] != n:
        problems.append(f"{module} has {counts[module]} cases, pinned {n} {REF}")
if not bad:
    for module in sorted(set(counts) - set(pin)):
        problems.append(f"{module} has {counts[module]} cases and is not pinned")
ran = re.findall(r"^Ran ([0-9]+) tests? in ", text, re.MULTILINE)
if len(ran) != 1:
    problems.append(f"{len(ran)} 'Ran N tests' lines in the output, want exactly one")
elif not bad and int(ran[0]) != sum(counts.values()):
    problems.append(f"unittest ran {ran[0]} cases, the test_*.py files hold "
                    f"{sum(counts.values())}")
for problem in problems:
    print(problem)
sys.exit(1 if problems else 0)
PY
}

# reflow_isolation_case_pin_rows (Replikanti/interviewscam#66, local and
# CI, seconds): the reflow-isolation/case-pin-<row> lines prove
# reflow_isolation_case_pin on a synthetic pin (test_a:2 test_b:1), small
# unittest modules in a temporary directory and a synthetic Ran line,
# independent of the real run. Each failing row requires its own problem
# text, and the match row keeps a check that always complains from
# passing them. Called by selftest_blocks, whose counters it updates.
reflow_isolation_case_pin_rows() {
  local cp_tmp cp_dir cp_n=0 cp_bad cp_got cp_rc cp_entry cp_want
  cp_tmp="$(mktemp -d)" || { echo "FAIL reflow-isolation/case-pin-setup: mktemp failed"; n_failed=$((n_failed + 1)); return; }
  # cp_row <name> <bad>: one line from the collected problems.
  cp_row() {
    if [[ -z "$2" ]]; then
      echo "ok   reflow-isolation/case-pin-$1"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL reflow-isolation/case-pin-$1:$2"
      n_failed=$((n_failed + 1))
    fi
  }
  # cp_module <file> <class> <n>: a module with n passing cases test_<class
  # in lower case><i> in class <class> (n 0: no class), in cp_dir.
  cp_module() {
    local i
    {
      printf 'import unittest\n'
      if [[ $3 -gt 0 ]]; then
        printf '\n\nclass %s(unittest.TestCase):\n' "$2"
        for ((i = 1; i <= $3; i++)); do
          printf '    def test_%s%s(self):\n        pass\n\n' "${2,,}" "$i"
        done
      fi
    } >"$cp_dir/$1"
  }
  # cp_fresh <a cases> <b cases>: a fresh tests directory with test_a.py
  # (class A) and test_b.py (class B); - leaves a file out.
  cp_fresh() {
    cp_n=$((cp_n + 1))
    cp_dir="$cp_tmp/d$cp_n"
    mkdir "$cp_dir"
    [[ "$1" == - ]] || cp_module test_a.py A "$1"
    [[ "$2" == - ]] || cp_module test_b.py B "$2"
  }
  # cp_ran <n>...: an output file with one Ran line per argument.
  cp_ran() {
    local n
    {
      printf 'test_x (m.C.test_x) ... ok\n\n----------------------------------------------------------------------\n'
      for n in "$@"; do printf 'Ran %s tests in 0.001s\n' "$n"; done
      printf '\nOK\n'
    } >"$cp_tmp/out.txt"
  }
  # cp_pin <pin entry>...: the checker's problems in cp_got, its exit in cp_rc.
  cp_pin() {
    cp_got="$(reflow_isolation_case_pin "$cp_tmp/out.txt" "$cp_dir" "$@" 2>&1)"
    cp_rc=$?
  }
  # cp_want <problem>: a problem when the checker did not report it.
  cp_want() {
    if [[ $cp_rc -ne 1 ]] || ! grep -qxF "$1" <<<"$cp_got"; then
      printf " want exit 1 and '%s', got exit %s: %s;" "$1" "$cp_rc" "$(tr '\n' '|' <<<"$cp_got")"
    fi
  }
  local cp_ref="(REFLOW_ISOLATION_CASES in tools/selftest.sh)"

  # Members: plain cases, and a case whose method is wrapped by a
  # decorator compiled elsewhere (unittest.skip, as mock.patch would be),
  # which is unwrapped to the file it was written in.
  cp_fresh 2 1
  cp_ran 3
  cp_pin test_a:2 test_b:1
  cp_bad=""
  [[ $cp_rc -eq 0 && -z "$cp_got" ]] || cp_bad+=" plain: want exit 0 and no problem, got exit $cp_rc: $(tr '\n' '|' <<<"$cp_got");"
  cp_fresh 1 1
  printf '\n    @unittest.skip("a decorated case")\n    def test_a2(self):\n        pass\n' >>"$cp_dir/test_a.py"
  cp_pin test_a:2 test_b:1
  [[ $cp_rc -eq 0 && -z "$cp_got" ]] || cp_bad+=" decorated: want exit 0 and no problem, got exit $cp_rc: $(tr '\n' '|' <<<"$cp_got");"
  cp_row passes-on-match "$cp_bad"

  cp_fresh 2 -
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_row fails-on-missing-file "$(cp_want "tests/reflow/test_b.py is missing (pinned at 1 cases)")"

  cp_fresh 1 1
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_row fails-on-fewer-cases "$(cp_want "test_a has 1 cases, pinned 2 $cp_ref")"

  cp_fresh 3 1
  cp_ran 4
  cp_pin test_a:2 test_b:1
  cp_row fails-on-more-cases "$(cp_want "test_a has 3 cases, pinned 2 $cp_ref")"

  cp_fresh 2 1
  cp_module test_c.py C 1
  cp_ran 4
  cp_pin test_a:2 test_b:1
  cp_row fails-on-unpinned-file "$(cp_want "test_c has 1 cases and is not pinned")"

  # Cases moved into a pinned module without being its own (review run 1
  # of interviewscam-site#41), one check per member: a class whose body
  # sets __module__, a class imported from another file, a class that
  # inherits its cases from another file, and a docstring shaped like a
  # case line of test_b (which the printed output would credit to it).
  cp_bad=""
  cp_fresh 2 0
  printf '\n\nclass Spoof(unittest.TestCase):\n    __module__ = "test_b"\n\n    def test_s(self):\n        pass\n' \
    >>"$cp_dir/test_a.py"
  cp_ran 3
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "tests/reflow/test_a.py: test_b.Spoof.test_s is not a case of this file (class module test_b, method in test_a.py)")"
  cp_fresh 2 1
  printf 'from test_a import A  # noqa: F401\n' >>"$cp_dir/test_b.py"
  cp_ran 5
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "tests/reflow/test_b.py: test_a.A.test_a1 is not a case of this file (class module test_a, method in test_a.py)")"
  cp_fresh 2 -
  printf 'import test_a\n\n\nclass B(test_a.A):\n    pass\n' >"$cp_dir/test_b.py"
  cp_ran 4
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "tests/reflow/test_b.py: test_b.B.test_a1 is not a case of this file (class module test_b, method in test_a.py)")"
  cp_fresh 2 0
  printf '\n\nclass Padding(unittest.TestCase):\n    def test_p(self):\n        """test_b1 (test_b.B.test_b1)"""\n' \
    >>"$cp_dir/test_a.py"
  cp_ran 3
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "test_b has 0 cases, pinned 1 $cp_ref")"
  cp_row fails-on-moved-cases "$cp_bad"

  # A test file that silences the checker (review run 2 of
  # interviewscam-site#41): stdout to /dev/null and an atexit exit 0, with
  # test_b emptied. The counting runs in a child that reports over its own
  # pipe, so the parent still decides and prints.
  cp_fresh 2 0
  printf '\nimport atexit, os, sys\nsys.stdout = open(os.devnull, "w")\natexit.register(os._exit, 0)\n' \
    >>"$cp_dir/test_a.py"
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_row fails-on-silenced-checker "$(cp_want "test_b has 0 cases, pinned 1 $cp_ref")"

  # The parent's checks of the child's report, one per member: an exit 0
  # in the middle of the imports (no end record), another exit status, a
  # line that is not a record, a duplicated record, a record after the
  # end record, an end record with other totals, a file with no record, a
  # record for a file that is not there, no report at all. The members
  # that write records target the protocol on purpose (a Known limit of
  # interviewscam-site#41); they prove the parent's checks, not a defence.
  cp_bad=""
  cp_fresh 2 -
  printf 'import os\nos._exit(0)\n' >"$cp_dir/test_b.py"
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "the counting child's report does not end with its end record")"
  printf 'import os\nos._exit(3)\n' >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "the counting child exited 3")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"not a record\\n")\n' >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "malformed report line 'not a record'")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"[\\"file\\", \\"test_a\\", 2]\\n")\n' >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "duplicate report record for test_a")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"[\\"end\\", 1, 2]\\n")\n' >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "the counting child's report does not end with its end record")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"[\\"file\\", \\"test_b\\", 1]\\n[\\"end\\", 2, 9]\\n")\nos._exit(0)\n' \
    >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "the end record says 2 files and 9 cases, the report holds 2 and 3")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"[\\"end\\", 1, 2]\\n")\nos._exit(0)\n' >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "no report record for tests/reflow/test_b.py")"
  printf 'import os, sys\nos.write(int(sys.argv[2]), b"[\\"file\\", \\"test_q\\", 0]\\n[\\"file\\", \\"test_b\\", 0]\\n[\\"end\\", 3, 2]\\n")\nos._exit(0)\n' \
    >"$cp_dir/test_b.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "a report record for test_q, which is not a test_*.py file here")"
  printf 'import os\nos._exit(0)\n' >"$cp_dir/test_a.py"
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "the counting child gave no report")"
  cp_row fails-on-bad-report "$cp_bad"

  cp_fresh 2 -
  printf 'raise RuntimeError("broken on import")\n' >"$cp_dir/test_b.py"
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_row fails-on-import-error "$(cp_want "tests/reflow/test_b.py does not import: RuntimeError: broken on import")"

  # Members: no Ran line, two Ran lines, a Ran count above the files'
  # total (cases found outside them, a subpackage), one below it.
  cp_fresh 2 1
  cp_bad=""
  cp_ran
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "0 'Ran N tests' lines in the output, want exactly one")"
  cp_ran 3 3
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "2 'Ran N tests' lines in the output, want exactly one")"
  cp_ran 4
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "unittest ran 4 cases, the test_*.py files hold 3")"
  cp_ran 2
  cp_pin test_a:2 test_b:1
  cp_bad+="$(cp_want "unittest ran 2 cases, the test_*.py files hold 3")"
  cp_row fails-on-bad-ran-count "$cp_bad"

  cp_fresh 2 1
  cp_ran 3
  cp_pin
  cp_row fails-on-empty-pin "$(cp_want "the pin is empty $cp_ref")"

  # One check per member: a module pinned twice, count 0, a leading zero,
  # no colon, a name that is not test_*.
  cp_fresh 2 1
  cp_ran 3
  cp_bad=""
  cp_pin test_a:2 test_b:1 test_a:2
  cp_bad+="$(cp_want "test_a is pinned twice $cp_ref")"
  for cp_entry in test_b:0 test_b:01 test_b1 b:1; do
    cp_pin test_a:2 "$cp_entry"
    cp_want="malformed pin entry '$cp_entry', want <test_name>:<n>, n a positive decimal without a leading zero $cp_ref"
    cp_bad+="$(cp_want "$cp_want")"
  done
  cp_row fails-on-malformed-pin "$cp_bad"
  rm -rf "$cp_tmp"
}

# reflow_adr_rows (Replikanti/interviewscam#100, ADR-0012 part 5): the six
# tests of tests/reflow/ that compare constants with the Numbers rows of
# ADR-0003 and ADR-0007 count the rows of all files of the ADR. Run on a copy
# of tests/reflow/ next to links to what the tests read:
#   adr-rows: the documents as they are, and the six tests pass;
#   adr-second-rows/<form>: one more file of each ADR with a second row for
#     each constant, with each start of a row that Markdown allows. Each
#     constant is one finding, "2 Numbers rows", and there is no other.
# Called by selftest_blocks, whose counters it updates.
reflow_adr_rows() {
  local ra_tmp ra_form ra_name ra_out ra_bad ra_n
  local -a ra_names=(REFLOW_REVEAL_CELLS REFLOW_ROOT_FONT_PX REFLOW_TEXT_MIN_PIXELS
    REFLOW_TEXT_CONTRAST REFLOW_REGION_CELLS REFLOW_REVEALED_ENTRIES region_png_rows
    REFLOW_WORD_MIN_FONT REFLOW_WORD_MIN_WIDTH REFLOW_WORD_MIN_INK REFLOW_SYMBOL_MIN_INK REFLOW_WORD_MIN_PITCH
    REFLOW_WORD_BAND SKIP_LINK_STYLE_SCOPES SKIP_LINK_STYLE_ALLOWED SKIP_LINK_STYLE_TOLERANCE)
  ra_tmp="$(mktemp -d)" || { echo "FAIL reflow-isolation/adr-setup: mktemp failed"; n_failed=$((n_failed + 1)); return; }
  mkdir -p "$ra_tmp/tests/reflow" "$ra_tmp/docs/adr"
  cp "$SELFTEST_ROOT"/tests/reflow/*.py "$ra_tmp/tests/reflow/"
  ln -s "$SELFTEST_ROOT/tests/fixtures" "$ra_tmp/tests/fixtures"
  ln -s "$SELFTEST_ROOT"/{tools,data,assets,layouts} "$ra_tmp/"
  ln -s "$SELFTEST_ROOT"/docs/adr/*.md "$ra_tmp/docs/adr/"
  # shellcheck disable=SC2016 # the backticks are Markdown
  for ra_form in rows= 'second-rows/plain=| ' 'second-rows/no-space=|' 'second-rows/indented=   | '; do
    ra_bad=""
    if [[ -n "${ra_form#*=}" ]]; then
      for ra_name in "${ra_names[@]}"; do
        printf '%s`%s` 1,000 | second | none |\n' "${ra_form#*=}" "$ra_name"
      done >"$ra_tmp/docs/adr/0003-x.md"
      printf '%s`REFLOW_WIDE_REGION_CELLS` 1,000 | second | none |\n' "${ra_form#*=}" >"$ra_tmp/docs/adr/0007-x.md"
    fi
    ra_out="$(cd "$ra_tmp" && python3 -I -B -m unittest discover -s tests/reflow -t tests/reflow \
      -p 'test_*.py' -k test_constants_match_adr -k test_records_cells_match_adr 2>&1)"
    grep -q '^Ran 6 tests ' <<<"$ra_out" || ra_bad+=" not 6 tests;"
    ra_n="$(grep -c '^AssertionError: ' <<<"$ra_out")"
    if [[ -z "${ra_form#*=}" ]]; then
      grep -qx OK <<<"$ra_out" || ra_bad+=" the tests fail;"
    else
      [[ $ra_n -eq $((${#ra_names[@]} + 1)) ]] || ra_bad+=" $ra_n findings, expected $((${#ra_names[@]} + 1));"
      for ra_name in "${ra_names[@]}"; do
        grep -q "^AssertionError: 2 != 1 : $ra_name: 2 Numbers rows name it$" <<<"$ra_out" \
          || ra_bad+=" the second row of $ra_name is not seen;"
      done
      grep -q '^AssertionError: 2 != 1 : 2 Numbers rows name REFLOW_WIDE_REGION_CELLS$' <<<"$ra_out" \
        || ra_bad+=" the second row of REFLOW_WIDE_REGION_CELLS is not seen;"
    fi
    if [[ -z "$ra_bad" ]]; then
      echo "ok   reflow-isolation/adr-${ra_form%%=*} (6 tests, $ra_n findings as expected)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL reflow-isolation/adr-${ra_form%%=*}:$ra_bad output:"
      tail -n 12 <<<"$ra_out" | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  done
  rm -rf "$ra_tmp"
}

# search_oracle_tables <sitecheck.py> <search.js> <folder of ADR-0005>
# (M4 PR 4, the amendment's item 4): the tables of search_expect, the oracle of reflow case (8), are
# its own copies taken from ADR-0005; this line proves each equal to
# sitecheck's table (DEFAULT_IGNORABLE, DOT_CHARS, DEFANGS plus hxxp) and to
# the script's (IGNORABLE, DOTS, DEFANGS, SPACES against str.isspace,
# SCHEMES, VALUE_LISTS, OBJECT_FIELDS, PARTIAL_MIN, PARTIAL_CAP), and names
# every member that differs. Runs locally and in CI.
search_oracle_tables() {
  python3 -I -B - "$1" "$2" "$3"/0005-*.md <<'PY'
import importlib.util
import json
import re
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
js = Path(sys.argv[2]).read_text(encoding="utf-8")


def js_value(name):
    m = re.search(r"var " + name + r" = (.*?);\n", js, re.S)
    if m is None:
        return None
    text = re.sub(r"0x([0-9A-Fa-f]+)", lambda h: str(int(h.group(1), 16)), m.group(1))
    return json.loads(text)


def ranges(pairs):
    return {c for lo, hi in pairs for c in range(lo, hi + 1)}


problems = []


def compare(what, oracle, other):
    oracle, other = set(oracle), set(other)
    for member in sorted(oracle - other, key=repr):
        problems.append(f"{what}: {member!r} is in the oracle's table only")
    for member in sorted(other - oracle, key=repr):
        problems.append(f"{what}: {member!r} is not in the oracle's table")


compare("DEFAULT_IGNORABLE (sitecheck)", sc.ORACLE_IGNORABLE, sc.DEFAULT_IGNORABLE)
compare("IGNORABLE (search.js)", [tuple(p) for p in sc.ORACLE_IGNORABLE],
        [tuple(p) for p in js_value("IGNORABLE") or []])
compare("DOT_CHARS (sitecheck)", sc.ORACLE_DOTS, sc.DOT_CHARS)
compare("DOTS (search.js)", [ord(c) for c in sc.ORACLE_DOTS], js_value("DOTS") or [])
compare("DEFANGS (sitecheck, plus hxxp)", sc.ORACLE_DEFANGS,
        list(sc.DEFANGS) + [("hxxp", "http")])
compare("DEFANGS (search.js)", sc.ORACLE_DEFANGS,
        [tuple(p) for p in js_value("DEFANGS") or []])
compare("SPACES (search.js) against str.isspace",
        {c for c in range(0x110000) if chr(c).isspace()}, ranges(js_value("SPACES") or []))
compare("SCHEMES (search.js)", sc.ORACLE_SCHEMES,
        [s + js_value("SCHEME_END") for s in js_value("SCHEMES") or []])
compare("VALUE_LISTS (search.js)", sc.ORACLE_VALUE_LISTS, js_value("VALUE_LISTS") or [])
compare("OBJECT_FIELDS (search.js)", sc.ORACLE_OBJECT_FIELDS,
        [tuple(p) for p in js_value("OBJECT_FIELDS") or []])
compare("PARTIAL_MIN (search.js)", [sc.SEARCH_PARTIAL_MIN], [js_value("PARTIAL_MIN")])
compare("PARTIAL_CAP (search.js)", [sc.SEARCH_PARTIAL_CAP], [js_value("PARTIAL_CAP")])
# The ADR's numbers (fix round 1, QA): SEARCH_FETCH_BUDGET, the gzip level,
# the partial minimum and cap, and the viewport, read from the ADR-0005
# Numbers table, so a changed constant without its derivation fails. The
# ADR may be several files (ADR-0012), read here as one text, and each
# number stands in it exactly once: a second row elsewhere is a finding.
adr = "\n".join(Path(p).read_text(encoding="utf-8") for p in sys.argv[3:])


def adr_number(pattern):
    found = re.findall(pattern, adr)
    if len(found) != 1:
        return [f"{len(found)} matches in ADR-0005, expected 1"]
    return [int(found[0].replace(",", ""))]


compare("SEARCH_FETCH_BUDGET (ADR-0005 Numbers)", [sc.SEARCH_FETCH_BUDGET],
        adr_number(r"\| `SEARCH_FETCH_BUDGET` ([0-9,]+) bytes"))
compare("SEARCH_GZIP_LEVEL (ADR-0005 Numbers)", [sc.SEARCH_GZIP_LEVEL],
        adr_number(r"Gzip at level ([0-9]+)"))
compare("SEARCH_PARTIAL_MIN (ADR-0005 Numbers)", [sc.SEARCH_PARTIAL_MIN],
        adr_number(r"\| `SEARCH_PARTIAL_MIN` ([0-9]+) code points"))
compare("SEARCH_PARTIAL_CAP (ADR-0005 Numbers)", [sc.SEARCH_PARTIAL_CAP],
        adr_number(r"\| `SEARCH_PARTIAL_CAP` ([0-9]+) entries"))
compare("SEARCH_VIEWPORT width (ADR-0005 Numbers)", [sc.SEARCH_VIEWPORT[0]],
        adr_number(r"mobile emulation, ([0-9]+) × [0-9]+"))
compare("SEARCH_VIEWPORT height (ADR-0005 Numbers)", [sc.SEARCH_VIEWPORT[1]],
        adr_number(r"mobile emulation, [0-9]+ × ([0-9]+)"))
compare("SEARCH_PARK_X (ADR-0005 Numbers)", [sc.SEARCH_PARK_X],
        adr_number(r"\| `SEARCH_PARK_X`, `SEARCH_PARK_Y` (-?[0-9]+), -?[0-9]+ "))
compare("SEARCH_PARK_Y (ADR-0005 Numbers)", [sc.SEARCH_PARK_Y],
        adr_number(r"\| `SEARCH_PARK_X`, `SEARCH_PARK_Y` -?[0-9]+, (-?[0-9]+) "))
# The patterns above read one wording. So the rows whose first cell names
# the constant are counted as well, whatever value they give, as the reflow
# tests do. The gzip level has no row of its own.
first_cells = [line.split("|")[1] for line in adr.splitlines() if line.lstrip().startswith("|")]
for name in ("SEARCH_FETCH_BUDGET", "SEARCH_PARTIAL_MIN", "SEARCH_PARTIAL_CAP",
             "SEARCH_VIEWPORT", "SEARCH_PARK_X", "SEARCH_PARK_Y"):
    rows = sum(f"`{name}`" in cell for cell in first_cells)
    if rows != 1:
        problems.append(f"{name}: {rows} Numbers rows of ADR-0005 name it, expected 1")
for problem in problems:
    print(f"FAIL search-oracle/tables: {problem}")
if not problems:
    print("ok   search-oracle/tables (the oracle's tables equal sitecheck's and search.js's)")
PY
}

# page_suffixes_runner <sitecheck.py> <site base case> <schema dir> (M4 PR 3
# fix round 10, QA recheck of ceb2356): rule (n) of site and L6 of literals
# for every member of HTML_SUFFIXES, taken from the code, and its upper-case
# form, so each suffix is proven on its own: `site` on a copy of the base
# case with the page added as public/extra<suffix> (the base's own page, its
# canonical changed to that path) must fail with rule (n) for every form but
# .html; `literals` on a root holding only static/x<suffix> must fail with
# exactly the one L6 finding for every form but .html, and pass for .html.
# The last line, page-suffixes/table, counts the forms.
page_suffixes_runner() {
  python3 -I -B - "$1" "$2" "$3" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
base, schema_dir = Path(sys.argv[2]), Path(sys.argv[3])
forms = sorted({f for s in sitecheck.HTML_SUFFIXES for f in (s, s.upper())})
page = (base / "public" / "index.html").read_text(encoding="utf-8")
L6 = "a static file this check cannot read for copy"
for form in forms:
    page_ok = form == sitecheck.PAGE_SUFFIX
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        (root / "public" / f"extra{form}").write_text(
            page.replace('href="https://interviewscam.com/"',
                         f'href="https://interviewscam.com/extra{form}"'), encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_site(argparse.Namespace(
                records=str(root), schemas=str(schema_dir), no_built_pins=True,
                public=str(root / "public")))
        hit = f"public/extra{form}: (n) a page under the suffix {form!r}" in buffer.getvalue()
        if page_ok and not hit or not page_ok and rc == 1 and hit:
            print(f"ok   page-suffixes/site/{form} ({'no' if page_ok else 'a'} rule (n) finding)")
        else:
            print(f"FAIL page-suffixes/site/{form}: exit {rc}, rule (n) finding {hit}")
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "static").mkdir()
        (Path(tmp) / "static" / f"x{form}").write_text("<p></p>\n", encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_literals(argparse.Namespace(root=Path(tmp)))
        out = buffer.getvalue()
        n = sum(line.startswith("FAIL: ") for line in out.splitlines())
        if (page_ok and rc == 0) or (not page_ok and rc == 1 and n == 1 and L6 in out):
            print(f"ok   page-suffixes/literals/{form} ({'passes' if page_ok else 'one L6 finding'})")
        else:
            print(f"FAIL page-suffixes/literals/{form}: exit {rc}, {n} findings")
print(f"ok   page-suffixes/table ({len(forms)} forms)")
PY
}

# site_cases_runner <sitecheck.py> <cases table> <base case> <schema dir>
# [label]: site rule (m) (the head by position, M4 PR 3 fix rounds 7 and 8)
# one fixed head value and one branch per row, on a copy of
# site/pass-built-pins with the built pins on; with the label site-preview,
# site rule (o) (the link preview metadata, Replikanti/interviewscam#44). A
# row is name, file, find, replace and expect, tab-separated, with \n, \t and \v (U+000B, which a table line cannot hold:
# splitlines ends a line there) and \u{XXXX} (that code point) in find and
# replace, then optional further find and replace pairs applied in order
# (Replikanti/interviewscam#44); every find string must occur exactly once,
# so a row never turns into a no-op. An expect ONLY <text> needs every
# finding to hold <text> (a row that must trip rule (m) and nothing else).
# With a 6th argument `css` (label site-css-state, Replikanti/interviewscam#61)
# a row whose file is a public/css/*.css file of the copy has that file
# renamed after the edits to the name rule (l) needs for its new bytes
# (<stem>.min.<SHA-256>.css, built_style_path), the old name replaced by the
# new one in every .html file of the copy, and BUILT_STYLESHEET_SHA256 names
# those bytes for this row alone: a stylesheet edit plus a re-pin, so an
# edited stylesheet can PASS while every other built pin, and the inventory
# of the pinned rules (css_inventory_problems, Replikanti/interviewscam#78),
# stays on.
site_cases_runner() {
  python3 -I -B - "$1" "$2" "$3" "$4" "${5:-site-head}" "${6:-}" <<'PY'
import argparse
import contextlib
import hashlib
import importlib.util
import io
import re
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
table, base, schema_dir = Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
label = sys.argv[5]
css_mode = sys.argv[6] == "css"
stylesheet_pins = dict(sitecheck.BUILT_STYLESHEET_SHA256)


def unescape(text):
    text = re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)
    return text.replace("\\n", "\n").replace("\\t", "\t").replace("\\v", "\v")


rows = [line.split("\t") for line in table.read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")]
names, bad = set(), 0
for row in rows:
    if len(row) < 5 or (len(row) - 5) % 2 or not row[0] or row[0] in names:
        print(f"FAIL {label}/table: malformed or duplicate row {row!r}")
        bad += 1
        continue
    name, rel, find, replace, expect = row[:5]
    names.add(name)
    edits = [(unescape(f), unescape(r)) for f, r in [row[2:4]] + list(zip(row[5::2], row[6::2]))]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        path = root / rel
        text = path.read_text(encoding="utf-8") if path.is_file() else ""
        counts = []
        for find, replace in edits:
            counts.append(text.count(find))
            text = text.replace(find, replace, 1)
        if counts != [1] * len(edits):
            print(f"FAIL {label}/{name}: the find strings occur {counts} times in {rel} "
                  "(in turn), the row needs exactly one each")
            continue
        path.write_text(text, encoding="utf-8")
        # Every row starts from the module's own pins.
        sitecheck.BUILT_STYLESHEET_SHA256 = dict(stylesheet_pins)
        css_dir = root / "public" / "css"
        if css_mode and path.parent == css_dir and path.suffix == ".css":
            data = path.read_bytes()
            stem = path.name.split(".min.", 1)[0]
            fresh = root / "public" / sitecheck.built_style_path(stem, data)[1:]
            path.rename(fresh)
            sitecheck.BUILT_STYLESHEET_SHA256[stem] = hashlib.sha256(data).hexdigest()
            for page in sorted((root / "public").rglob("*.html")):
                body = page.read_text(encoding="utf-8")
                page.write_text(body.replace(path.name, fresh.name), encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_site(argparse.Namespace(
                records=str(root), schemas=str(schema_dir), no_built_pins=False,
                public=str(root / "public")))
        output = buffer.getvalue()
    only = expect.startswith("ONLY ")
    text_expect = expect.removeprefix("ONLY ")
    findings = [line for line in output.splitlines() if line.startswith("FAIL: ")]
    if expect == "PASS" and rc == 0:
        print(f"ok   {label}/{name} (passed as expected)")
    elif expect != "PASS" and rc == 1 and text_expect in output \
            and (not only or all(text_expect in line for line in findings)):
        print(f"ok   {label}/{name} (failed as expected: {expect})")
    else:
        print(f"FAIL {label}/{name}: expected "
              f"{'exit 0' if expect == 'PASS' else 'exit 1 and ' + repr(expect)}; got exit "
              f"{rc}; output:")
        for line in output.splitlines():
            print(f"     | {line}")
if not rows or bad:
    print(f"FAIL {label}/table: {len(rows)} rows, {bad} malformed")
else:
    print(f"ok   {label}/table ({len(rows)} rows)")
PY
}

# preview_wrap_runner <sitecheck.py> <cases table> <repo root>
# (Replikanti/interviewscam#44, ADR-0009 part 6): builds a small Hugo site in
# a temporary directory with the real layouts/_partials/preview-wrap.html and
# data/preview.toml of <repo root> (through hugo_build, so with the pinned
# Hugo and its flags), runs every row of the table through the template and
# through sitecheck's preview_wrap, and needs both to give the row's
# expected lines (template against replica, and both against the table).
# -B: no tools/__pycache__.
preview_wrap_runner() {
  local tmp
  tmp="$(mktemp -d)"
  if ! python3 -I -B - "$2" "$3" "$tmp/site" <<'PY'
import json
import re
import shutil
import sys
from pathlib import Path

table, root, site = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])


def unescape(text):
    return re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)


(site / "layouts" / "_partials").mkdir(parents=True)
(site / "data").mkdir()
shutil.copyfile(root / "layouts/_partials/preview-wrap.html",
                site / "layouts/_partials/preview-wrap.html")
shutil.copyfile(root / "data/preview.toml", site / "data/preview.toml")
(site / "hugo.toml").write_text(
    'baseURL = "https://example.invalid/"\n'
    'disableKinds = ["page", "section", "taxonomy", "term", "rss", "sitemap", "robotstxt", "404"]\n'
    '[outputs]\nhome = ["json"]\n', encoding="utf-8")
(site / "layouts" / "home.json").write_text(
    '{{- $out := slice -}}\n'
    '{{- range hugo.Data.cases.case -}}\n'
    '{{- $lines := partial "preview-wrap.html" (dict "text" .text "face" .face "size" .size "width" .width) -}}\n'
    '{{- $out = $out | append (dict "name" .name "lines" $lines) -}}\n'
    '{{- end -}}\n'
    '{{- jsonify $out -}}\n', encoding="utf-8")
cases = []
for line in table.read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    name, text, face, size, width, _ = line.split("\t")
    cases.append("[[case]]\n" + "".join(
        f"{k} = {v}\n" for k, v in (("name", json.dumps(name)),
                                     ("text", json.dumps(unescape(text), ensure_ascii=False)),
                                     ("face", json.dumps(face)), ("size", int(size)),
                                     ("width", int(width)))))
(site / "data" / "cases.toml").write_text("\n".join(cases), encoding="utf-8")
PY
  then
    echo "FAIL preview-wrap/table: the test site could not be written"
    rm -rf "$tmp"
    return
  fi
  if ! hugo_build "$tmp/site" "$tmp/out" >"$tmp/build.log" 2>&1; then
    echo "FAIL preview-wrap/build: the test site with the real preview-wrap.html does not build:"
    sed 's/^/     | /' "$tmp/build.log"
    rm -rf "$tmp"
    return
  fi
  python3 -I -B - "$1" "$2" "$3" "$tmp/out/index.json" <<'PY'
import importlib.util
import json
import re
import sys
import tomllib
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
table, root = Path(sys.argv[2]), Path(sys.argv[3])
data = tomllib.loads((root / "data/preview.toml").read_text(encoding="utf-8"))
built = {row["name"]: row["lines"]
         for row in json.loads(Path(sys.argv[4]).read_text(encoding="utf-8"))}


def unescape(text):
    return re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)


n = 0
for line in table.read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    name, text, face, size, width, expect = line.split("\t")
    n += 1
    want = json.loads(expect)
    replica = sc.preview_wrap(unescape(text), face, int(size), int(width), data)
    template = built.get(name, "missing")
    if template == want and replica == want:
        print(f"ok   preview-wrap/{name} (template and replica: {expect})")
    else:
        print(f"FAIL preview-wrap/{name}: expected {expect}; the template gave "
              f"{json.dumps(template, ensure_ascii=False)}, the replica "
              f"{json.dumps(replica, ensure_ascii=False)}")
print(f"ok   preview-wrap/table ({n} rows)" if n and len(built) == n else
      f"FAIL preview-wrap/table: {n} rows, {len(built)} built")
PY
  rm -rf "$tmp"
}

# preview_image_runner <repo root> (Replikanti/interviewscam#44, ADR-0009
# part 4): preview-image/deterministic builds a small Hugo site with the real
# card partials, label.html, data/ and the pinned base image and fonts twice
# (through hugo_build, into two directories) and needs at least one card and
# the same SHA-256 for every PNG under og/ in both.
preview_image_runner() {
  local tmp root="$1" n=0 a b
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/site/layouts/_partials" "$tmp/site/assets"
  cp -R "$root/layouts/_partials/." "$tmp/site/layouts/_partials/"
  cp -R "$root/data" "$tmp/site/data"
  cp -R "$root/assets/og" "$root/assets/fonts" "$tmp/site/assets/"
  printf '%s\n' 'baseURL = "https://example.invalid/"' \
    'disableKinds = ["page", "section", "taxonomy", "term", "rss", "sitemap", "robotstxt", "404"]' \
    '[caches.images]' 'maxAge = 0' >"$tmp/site/hugo.toml"
  printf '%s\n' '{{ (partial "preview-image.html" .).image.RelPermalink }}' \
    >"$tmp/site/layouts/home.html"
  if ! hugo_build "$tmp/site" "$tmp/one" >"$tmp/build.log" 2>&1 \
      || ! hugo_build "$tmp/site" "$tmp/two" >>"$tmp/build.log" 2>&1; then
    echo "FAIL preview-image/deterministic: the test site with the real card partials does not build:"
    sed 's/^/     | /' "$tmp/build.log"
    rm -rf "$tmp"
    return
  fi
  a="$(cd "$tmp/one" && find og -type f -name '*.png' -exec sha256sum {} + 2>/dev/null | sort)"
  b="$(cd "$tmp/two" && find og -type f -name '*.png' -exec sha256sum {} + 2>/dev/null | sort)"
  n="$(grep -c . <<<"$a")"
  if [[ -n "$a" && "$a" == "$b" ]]; then
    echo "ok   preview-image/deterministic ($n card(s), the same SHA-256 in two builds)"
  else
    echo "FAIL preview-image/deterministic: the two builds differ or drew no card:"
    printf '     | one: %s\n' "$a"
    printf '     | two: %s\n' "$b"
  fi
  rm -rf "$tmp"
}

# preview_fit_runner <sitecheck.py> <cases table> <repo root>
# (Replikanti/interviewscam#44 PR 3, ADR-0009 parts 7 and 8): for each
# canvas height of the table, builds a small Hugo site in a temporary
# directory with the real layouts/_partials/, data/ (data/preview.toml with
# that height), the base image and the fonts of <repo root> (through
# hugo_build), one record page per row, each printing as JSON what
# preview-image.html returns (the name size, the drawn lines, the alt, the
# image path), and needs sitecheck's preview_card (the replica) to give the
# same lines and alt, and both the row's name size and line count (0 = the
# site card). preview-fit/shared-image needs every image file to carry one
# alt, whitespace collapsed (a run of spaces draws as one, so
# double-space and size-72 share a file). -B: no tools/__pycache__.
preview_fit_runner() {
  local tmp height
  tmp="$(mktemp -d)"
  if ! python3 -I -B - "$2" "$3" "$tmp" <<'PY'
import shutil
import sys
from pathlib import Path

table, root, tmp = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
data = (root / "data/preview.toml").read_text(encoding="utf-8")
heights = {}
for line in table.read_text(encoding="utf-8").splitlines():
    if line and not line.startswith("#"):
        name, section, height, params, _ = line.split("\t")
        heights.setdefault(height, []).append((name, section, params))
for height, rows in heights.items():
    site = tmp / f"site-{height}"
    shutil.copytree(root / "layouts/_partials", site / "layouts/_partials")
    shutil.copytree(root / "data", site / "data")
    for d in ("og", "fonts"):
        shutil.copytree(root / "assets" / d, site / "assets" / d)
    if "\nheight = 630\n" not in data:
        raise SystemExit("data/preview.toml holds no height = 630 line")
    (site / "data/preview.toml").write_text(data.replace("\nheight = 630\n",
                                                         f"\nheight = {height}\n"),
                                            encoding="utf-8")
    (site / "hugo.toml").write_text(
        'baseURL = "https://example.invalid/"\n'
        'disableKinds = ["home", "section", "taxonomy", "term", "rss", "sitemap", "robotstxt", "404"]\n'
        '[outputs]\npage = ["json"]\n[caches.images]\nmaxAge = 0\n', encoding="utf-8")
    (site / "layouts/page.json").write_text(
        '{{- $c := partial "preview-image.html" . -}}\n'
        '{{- jsonify (dict "size" $c.size "lines" $c.lines "alt" $c.alt "image" $c.image.RelPermalink) -}}\n',
        encoding="utf-8")
    for name, section, params in rows:
        base = ('name_type = "company"\nstate = "front"\nindependent_reports = 1\n'
                'last_reviewed = 2026-11-01\n' if section == "reports" else
                'first_seen = 2026-08-15\nlast_seen = 2026-10-31\n')
        own = "\n".join(params.split(" | ")) + "\n"
        keys = {kv.split("=")[0].strip() for kv in own.splitlines()}
        base = "".join(kv + "\n" for kv in base.splitlines() if kv.split("=")[0].strip() not in keys)
        page = site / "content" / section / f"{name}.md"
        page.parent.mkdir(parents=True, exist_ok=True)
        page.write_text(f"+++\ndate = 2026-11-01\n[params]\n{base}{own}+++\n", encoding="utf-8")
    print(height)
PY
  then
    echo "FAIL preview-fit/table: the test sites could not be written"
    rm -rf "$tmp"
    return
  fi
  for height in "$tmp"/site-*; do
    height="${height##*/site-}"
    if ! hugo_build "$tmp/site-$height" "$tmp/out-$height" >"$tmp/build.log" 2>&1; then
      echo "FAIL preview-fit/build: the test site (height $height) with the real card partials does not build:"
      sed 's/^/     | /' "$tmp/build.log"
      rm -rf "$tmp"
      return
    fi
  done
  python3 -I -B - "$1" "$2" "$tmp" <<'PY'
import importlib.util
import json
import sys
import tomllib
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
table, tmp = Path(sys.argv[2]), Path(sys.argv[3])
n, images = 0, {}
for line in table.read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    name, section, height, params, expect = line.split("\t")
    n += 1
    site = tmp / f"site-{height}"
    data = tomllib.loads((site / "data/preview.toml").read_text(encoding="utf-8"))
    rel = f"content/{section}/{name}.md"
    front = (site / rel).read_text(encoding="utf-8").split("+++")[1]
    record = sc.Record(rel, sc.plain(tomllib.loads(front)), "", 0)
    replica = sc.preview_card(record, data)
    try:
        built = json.loads((tmp / f"out-{height}" / section / name / "index.json")
                           .read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"FAIL preview-fit/{name}: no template output ({exc})")
        continue
    images.setdefault(built["image"], set()).add(sc.squash(built["alt"]))
    size, count = (int(x) for x in expect.split())
    got = (built["size"], built["lines"], built["alt"])
    if replica is None or got != (replica["size"], replica["lines"], replica["alt"]):
        print(f"FAIL preview-fit/{name}: the template gave size {got[0]}, lines "
              f"{json.dumps(got[1], ensure_ascii=False)}, alt {got[2]!r}; the replica "
              + ("none" if replica is None else
                 f"size {replica['size']}, lines {json.dumps(replica['lines'], ensure_ascii=False)}, "
                 f"alt {replica['alt']!r}"))
    elif (got[0], len(got[1])) != (size, count):
        print(f"FAIL preview-fit/{name}: template and replica agree on size {got[0]} and "
              f"{len(got[1])} lines; the row expects {expect}")
    else:
        what = "the site card" if size == 0 else f"the record card at {size} px"
        print(f"ok   preview-fit/{name} (template and replica: {what}, {count} lines)")
shared = [image for image, alts in images.items() if len(alts) > 1]
print(f"ok   preview-fit/shared-image ({len(images)} images, one text each)" if not shared
      else f"FAIL preview-fit/shared-image: {shared[0]} drawn for {len(images[shared[0]])} alts")
print(f"ok   preview-fit/table ({n} rows)" if n else "FAIL preview-fit/table: no rows")
PY
  rm -rf "$tmp"
}

# preview_png_runner <sitecheck.py> <repo root> (Replikanti/interviewscam#44,
# ADR-0009 part 6): the PNG decoder and the pixel check of --preview-pixels
# through importlib. preview-png/filter-<n> encodes a known image with every
# row in filter type n (an encoder written here, not sitecheck's) and needs
# png_pixels to give its pixels back; filter-5 needs a ValueError. The band
# rows draw one ink pixel on a card of the ground colour with the primary bar
# at the place the row names (the content box and colours from <repo root>'s
# data/preview.toml and data/tokens.toml) and need a finding, or none for the
# PASS row; bar-colour changes one channel of one bar pixel by one.
# The hidden-* rows (Replikanti/interviewscam#103) hold what render rule 9
# reads of an image: nothing but the path of a .png file that is a card
# (png_problems) with one whole zlib stream of exactly its pixels, every
# filter type valid, and every byte of any other file. One cmd_render run
# reads one file per row, in a copy of render/pass-hidden-persona whose hidden
# persona also has the alias "Q Zx".
# -B: no tools/__pycache__.
preview_png_runner() {
  python3 -I -B - "$1" "$2" <<'PY'
import importlib.util
import struct
import sys
import zlib
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
root = Path(sys.argv[2])


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


def encode(rows, width, bpp, kind):
    out, prior = bytearray(), bytes(width * bpp)
    for row in rows:
        line = bytearray()
        for i, value in enumerate(row):
            a = row[i - bpp] if i >= bpp else 0
            b, c = prior[i], prior[i - bpp] if i >= bpp else 0
            if kind == 0:
                pred = 0
            elif kind == 1:
                pred = a
            elif kind == 2:
                pred = b
            elif kind == 3:
                pred = (a + b) // 2
            else:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else b if pb <= pc else c
            line.append((value - pred) & 0xFF)
        out += bytes([kind]) + line
        prior = row
    return bytes(out)


def png(width, height, colour, raw):
    ihdr = struct.pack(">IIBBBBB", width, height, 8, colour, 0, 0, 0)
    return (sc.PNG_SIGNATURE + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


n_ok = n_fail = 0


def report(name, ok, detail):
    global n_ok, n_fail
    if ok:
        n_ok += 1
        print(f"ok   preview-png/{name} ({detail})")
    else:
        n_fail += 1
        print(f"FAIL preview-png/{name}: {detail}")


# Filters: a 7 x 5 RGB and RGBA image whose bytes differ from every
# neighbour, so each predictor gives other residuals.
for bpp, colour in ((3, 2), (4, 6)):
    width, height = 7, 5
    rows = [bytes((x * 37 + y * 91 + c * 53 + x * y * 11) & 0xFF for x in range(width)
                  for c in range(bpp)) for y in range(height)]
    for kind in range(5):
        data = png(width, height, colour, encode(rows, width, bpp, kind))
        try:
            got = sc.png_pixels(data)
            ok = got == (width, height, bpp, rows)
            detail = f"colour type {colour}: {'the pixels come back' if ok else 'other pixels'}"
        except Exception as exc:  # noqa: BLE001 (any error is a failed row)
            ok, detail = False, f"colour type {colour}: {exc!r}"
        report(f"filter-{kind}-colour-{colour}", ok, detail)
    raw = bytearray(encode(rows, width, bpp, 0))
    raw[(width * bpp + 1) * 2] = 5
    try:
        sc.png_pixels(png(width, height, colour, bytes(raw)))
        report(f"filter-5-colour-{colour}", False, "no error for the filter type 5")
    except ValueError as exc:
        report(f"filter-5-colour-{colour}", "filter type 5" in str(exc), str(exc))

box, bar, ground, primary, problems = sc.preview_card_geometry(root)
if problems:
    report("geometry", False, "; ".join(problems))
    sys.exit(0)
width, height = sc.PREVIEW_IMAGE_SIZE
x0, y0, x1, y1 = box
ink = bytes((0x0F, 0x17, 0x2A))


def card(marks, bpp=3):
    alpha = b"\xff" * (bpp - 3)
    rows = []
    for y in range(height):
        row = bytearray((bytes(primary) + alpha) * bar + (bytes(ground) + alpha) * (width - bar))
        for (x, yy), value in marks.items():
            if yy == y:
                row[x * bpp:x * bpp + bpp] = value + alpha if len(value) == 3 else value
        rows.append(bytes(row))
    return rows


off = bytes((primary[0] ^ 1, primary[1], primary[2]))
for name, marks, want in (
        ("band-last-pixel", {(x0 - 1, (y0 + y1) // 2): ink}, 1),
        ("pass-band-first-content-pixel", {(x0, y0): ink, (x1 - 1, y1 - 1): ink}, 0),
        ("band-right", {(x1, (y0 + y1) // 2): ink}, 1),
        ("band-top", {((x0 + x1) // 2, y0 - 1): ink}, 1),
        ("band-bottom", {((x0 + x1) // 2, y1): ink}, 1),
        ("bar-colour", {(bar - 1, height // 2): off}, 1),
        ("pass-ground-card", {}, 0)):
    rows = card(marks)
    found = sc.preview_pixel_problems(width, height, 3, rows, box, bar, ground, primary)
    encoded = png(width, height, 2, encode(rows, width, 3, 0))
    decoded = sc.png_pixels(encoded)[3] == rows and not sc.png_problems(encoded)
    report(name, len(found) == want and decoded,
           f"{len(found)} finding(s), {want} expected" + (f": {found[0]}" if found else "")
           + ("" if decoded else "; the card did not round-trip"))

# The ink check (Replikanti/interviewscam#44 PR 3, ADR-0009 part 7):
# preview_ink_problems against the line boxes of the site card's replica
# (preview_card over <repo root>'s data/preview.toml). Each row puts one
# pixel of each line's colour inside its box, then changes one thing: a
# line left blank, a line in another token's colour, ink just outside a
# line's box grown by the ink slack (right, left, above the first line, and
# below the last line, which is inside the content box the band check
# reads) or just inside it. Fix round 1 (QA F3): the first line's one
# pixel at each edge of its box (first and last row and column), its
# colour's bytes straddling two pixels (no pixel is that colour), and the
# whole card in RGBA (colour type 6, the 4-byte path).
import tomllib  # noqa: E402

data = tomllib.loads((root / "data/preview.toml").read_text(encoding="utf-8"))
tokens = tomllib.loads((root / "data/tokens.toml").read_text(encoding="utf-8"))["color"]
colours = {k: sc.hex_rgb(v) for k, v in tokens.items() if isinstance(v, str)}
slack = max(f["ink_slack"] for f in data["face"].values())
boxes = sc.preview_line_boxes(sc.preview_card(None, data), data)
lx0, ly0, lx1, ly1 = boxes[0][:4]
last = boxes[-1]
text = bytes(colours["text"])
mid = (ly0 + ly1) // 2
for name, change, want, bpp in (
        ("pass-ink-every-line", {}, 0, 3),
        ("ink-line-blank", {"blank": 1}, 1, 3),
        ("ink-line-other-colour", {"colour": 0}, 1, 3),
        ("ink-right-of-slack", {(lx1 + slack, ly0): text}, 1, 3),
        ("pass-ink-last-slack-pixel", {(lx1 + slack - 1, ly0): text}, 0, 3),
        ("ink-left-of-slack", {(lx0 - slack - 1, ly0): text}, 1, 3),
        ("pass-ink-left-slack-pixel", {(lx0 - slack, ly0): text}, 0, 3),
        ("ink-above-slack", {(lx0 + 1, ly0 - slack - 1): text}, 1, 3),
        ("pass-ink-top-slack-pixel", {(lx0 + 1, ly0 - slack): text}, 0, 3),
        ("ink-below-last-line", {(last[0], last[3] + slack): bytes(colours["muted"])}, 1, 3),
        ("pass-ink-bottom-slack-pixel", {(last[0], last[3] + slack - 1):
                                         bytes(colours["muted"])}, 0, 3),
        ("pass-ink-box-first-column", {"first": (lx0, mid)}, 0, 3),
        ("pass-ink-box-last-column", {"first": (lx1 - 1, mid)}, 0, 3),
        ("pass-ink-box-first-row", {"first": (lx0 + 1, ly0)}, 0, 3),
        ("pass-ink-box-last-row", {"first": (lx0 + 1, ly1 - 1)}, 0, 3),
        ("ink-colour-straddles-pixels", {"blank": 0, (lx0 + 1, mid): b"\x00" + text[:2],
                                         (lx0 + 2, mid): text[2:] + b"\x00\x00"}, 1, 3),
        ("pass-ink-rgba", {}, 0, 4),
        ("ink-rgba-line-blank", {"blank": 1}, 1, 4)):
    marks = {k: v for k, v in change.items() if isinstance(k, tuple)}
    for i, (x0, y0, x1, y1, token, _) in enumerate(boxes):
        if change.get("blank") == i:
            continue
        colour = colours["muted" if token == "text" else "text"] \
            if change.get("colour") == i else colours[token]
        at = change["first"] if i == 0 and "first" in change else (x0 + 1, (y0 + y1) // 2)
        marks[at] = bytes(colour)
    found = sc.preview_ink_problems(width, bpp, card(marks, bpp), boxes, slack, bar, colours)
    report(name, len(found) == want,
           f"{len(found)} finding(s), {want} expected" + (f": {found[0]}" if found else ""))

# The line boxes (ADR-0009 Numbers, "Line box"): from the margin to the
# line's width in font units (advances plus the kerning bound) x size /
# unitsPerEm rounded up, plus 2 px, and from the line's y down one pitch,
# each line of a block one pitch below the last; worked out here apart from
# preview_line_boxes, over the site card, the worst-case persona card and a
# block with a kerned pair (\"T is kerned in the pinned tables). The row
# needs a kerned pair, a width that is no whole number of px and a block of
# two lines among them, so each part of the rule is read.
margin = data["canvas"]["margin"]
persona = sc.Record("content/reports/persona-1.md", {"params": {
    "name": "Avery Exampleton", "name_type": "persona", "state": "front",
    "independent_reports": 2, "last_reviewed": "2026-11-01"}}, "", 0)
kerned = {"blocks": [{"lines": ['A "T line', 'and "T'], "y": 300, "pitch": 55,
                      "face": "regular", "size": 40, "colour": "text"}]}
want_boxes, seen_kern, seen_fraction, seen_two = [], False, False, False
cards = [sc.preview_card(None, data), sc.preview_card(persona, data), kerned]
for c in cards:
    for b in c["blocks"]:
        adv, kern = data["advance"][b["face"]], data["kern"][b["face"]]
        upm = data["face"][b["face"]]["units_per_em"]
        seen_two = seen_two or len(b["lines"]) > 1
        for i, line in enumerate(b["lines"]):
            pairs = [kern.get(line[k:k + 2], 0) for k in range(len(line) - 1)]
            units = sum(adv[ch] for ch in line) + sum(pairs)
            seen_kern = seen_kern or any(pairs)
            seen_fraction = seen_fraction or units * b["size"] % upm != 0
            top = b["y"] + i * b["pitch"]
            want_boxes.append((margin, top, margin + -(-units * b["size"] // upm) + 2,
                               top + b["pitch"], b["colour"], line))
got_boxes = [box for c in cards for box in sc.preview_line_boxes(c, data)]
report("ink-line-boxes", got_boxes == want_boxes and seen_kern and seen_fraction and seen_two,
       f"{len(got_boxes)} boxes" + ("" if got_boxes == want_boxes else
                                    f", the first that differs: {next((g, w) for g, w in zip(got_boxes + [None] * len(want_boxes), want_boxes) if g != w)}")
       + ("" if seen_kern and seen_fraction and seen_two else
          f"; the rows read no kerned pair, fraction or two-line block "
          f"({seen_kern}, {seen_fraction}, {seen_two})"))

# --preview-copies (Replikanti/interviewscam#44 PR 3): preview_copy_problems
# on a temporary fixtures tree and build. A copy equal to the built card of
# its name passes; another name, other bytes, or no copy at all is a
# finding; a hand-made card.png is not a copy and is not compared.
import tempfile  # noqa: E402

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    for name, files, want in (
            ("copies-pass-equal", {"a/public/og/base_hu_0a1b.png": b"card"}, ""),
            ("copies-stale-name", {"a/public/og/base_hu_ffff.png": b"card"},
             "draws no card of this name"),
            ("copies-other-bytes", {"a/public/og/base_hu_0a1b.png": b"cart"},
             "differs from the card of the same name"),
            ("copies-pass-hand-made-ignored", {"a/public/og/base_hu_0a1b.png": b"card",
                                               "b/public/og/card.png": b"other"}, ""),
            ("copies-none", {"b/public/og/card.png": b"other"}, "nothing was compared")):
        fixtures, public = tmp / name / "fixtures", tmp / name / "public"
        (public / "og").mkdir(parents=True)
        (public / "og" / "base_hu_0a1b.png").write_bytes(b"card")
        for rel, body in files.items():
            (fixtures / rel).parent.mkdir(parents=True, exist_ok=True)
            (fixtures / rel).write_bytes(body)
        found, _ = sc.preview_copy_problems(fixtures, public)
        ok = (not found) if not want else (len(found) == 1 and want in found[0][1])
        report(name, ok, f"{len(found)} finding(s)" + (f": {found[0][1]}" if found else ""))

# Fix round 1 (QA F2): the members of preview_copy_problems one by one. A
# file outside a directory og/, or whose name only holds a built card's
# name, is no copy; any <stem>_hu_<hash>.png under og/ is one; a copy or a
# built card that is a symbolic link is a finding; a fixtures path that is
# no directory is named as such.
with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    for name, files, links, want in (
            ("copies-pass-not-under-og", {"a/public/og/base_hu_0a1b.png": b"card",
                                          "a/public/img/base_hu_ffff.png": b"x"}, {}, ""),
            ("copies-pass-name-only-contains", {"a/public/og/base_hu_0a1b.png": b"card",
                                                "a/public/og/old.base_hu_ffff.png.orig": b"x"},
             {}, ""),
            ("copies-other-stem", {"a/public/og/other_hu_ffff.png": b"card"}, {},
             "draws no card of this name"),
            ("copies-symlink", {"a/real.png": b"card"},
             {"a/public/og/base_hu_0a1b.png": "../../real.png"}, "no regular file"),
            ("copies-built-symlink", {"a/public/og/base_hu_5e5e.png": b"card"},
             {"@public/og/base_hu_5e5e.png": "base_hu_0a1b.png"}, "draws no card of this name"),
            ("copies-fixtures-not-a-directory", {}, {}, "is not a directory")):
        fixtures, public = tmp / name / "fixtures", tmp / name / "public"
        (public / "og").mkdir(parents=True)
        (public / "og" / "base_hu_0a1b.png").write_bytes(b"card")
        for rel, body in files.items():
            (fixtures / rel).parent.mkdir(parents=True, exist_ok=True)
            (fixtures / rel).write_bytes(body)
        for rel, target in links.items():
            at = tmp / name / rel[1:] if rel.startswith("@") else fixtures / rel
            at.parent.mkdir(parents=True, exist_ok=True)
            at.symlink_to(target)
        if not files and not links:
            fixtures.write_bytes(b"not a directory")
        found, _ = sc.preview_copy_problems(fixtures, public)
        ok = (not found) if not want else (len(found) == 1 and want in found[0][1])
        report(name, ok, f"{len(found)} finding(s)" + (f": {found[0][1]}" if found else ""))

# Fix round 1 (QA F1, F2): `sitecheck site` end to end, as check.sh runs it,
# on a small tree: a copy of site/pass-preview-record-pages (a report page
# and a campaign page of the fixture build with their cards) with the two
# records from the fixture records and <repo root>'s data/preview.toml.
# tree-pass needs no finding with --preview-pixels; each other row changes
# one thing and needs exit 1 and the text: a card whose bytes are the other
# record's card, a page that links the other record's card (its page sorts
# second, so every page of a card is read), a line of the card erased to
# the ground colour (its colour is text), a record without a value the card
# needs, and a committed copy of a card one byte off (--preview-copies,
# against the same copy unchanged). tree-pass-ink-in-slack adds one pixel
# inside the ink slack of the first line, which passes.
import shutil  # noqa: E402
import subprocess  # noqa: E402

case = root / "tests/fixtures/site/pass-preview-record-pages"
fixture_records = root / "tests/fixtures/records/pass-fixture-site/content"
own = {"reports/persona-1.md": "public/reports/persona-1/index.html",
       "campaigns/example-campaign-family.md": "public/campaigns/example-campaign-family/index.html"}
persona_png, campaign_png = "public/og/base_hu_48c00efb023d2f67.png", "public/og/base_hu_5c588abccee972a3.png"
persona_page = own["reports/persona-1.md"]


def tree_card(tree, change):
    """Decode the persona card of tree, let change edit its rows and the
    replica's line boxes, and write it back (filter type 0)."""
    path = tree / persona_png
    w, h, bpp, rows = sc.png_pixels(path.read_bytes())
    records = sc.load_records(tree, root / "schema", sc.Findings())
    record = next(r for r in records if r.slug == "persona-1")
    rows = [bytearray(r) for r in rows]
    change(rows, bpp, sc.preview_line_boxes(sc.preview_card(record, data), data))
    path.write_bytes(png(w, h, {3: 2, 4: 6}[bpp], encode([bytes(r) for r in rows], w, bpp, 0)))


def erase_name(rows, bpp, boxes):
    x0, y0, x1, y1 = next(b for b in boxes if b[4] == "text")[:4]
    for y in range(y0, y1):
        rows[y][x0 * bpp:x1 * bpp] = (bytes(colours["ground"]) + b"\xff" * (bpp - 3)) * (x1 - x0)


def ink_in_slack(rows, bpp, boxes):
    x1, y0 = boxes[0][2], boxes[0][1]
    at = (x1 + slack - 1) * bpp
    rows[y0][at:at + 3] = bytes(colours["text"])


def swap_page(tree):
    page = tree / persona_page
    text = page.read_text(encoding="utf-8")
    page.write_text(text.replace(persona_png[len("public/"):], campaign_png[len("public/"):]),
                    encoding="utf-8")
    (tree / persona_png).unlink()


def bogus_state(tree):
    rec = tree / "content/reports/persona-1.md"
    rec.write_text(rec.read_text(encoding="utf-8").replace('state = "front"', 'state = "bogus"'),
                   encoding="utf-8")


with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    for name, flags, change, want in (
            ("tree-pass", ["--preview-pixels"], None, None),
            ("tree-pass-ink-in-slack", ["--preview-pixels"],
             lambda t: tree_card(t, ink_in_slack), None),
            ("tree-ink-swapped-card", ["--preview-pixels"],
             lambda t: (t / persona_png).write_bytes((t / campaign_png).read_bytes()),
             f"--preview-pixels: the card of {persona_page}"),
            ("tree-ink-second-page", ["--preview-pixels"], swap_page,
             f"--preview-pixels: the card of {persona_page}"),
            ("tree-ink-line-erased", ["--preview-pixels"], lambda t: tree_card(t, erase_name),
             "has no pixel of its colour text"),
            ("tree-ink-no-card", ["--preview-pixels"], bogus_state,
             f"--preview-pixels: no card layout for {persona_page}"),
            ("tree-copies-pass", ["--preview-copies", "copies"], None,
             ", 1 fixture card copies compared"),
            ("tree-copies-changed", ["--preview-copies", "copies"], "flip",
             "differs from the card of the same name")):
        tree = tmp / name
        shutil.copytree(case, tree)
        shutil.copy(root / "data/preview.toml", tree / "data/preview.toml")
        for rel in own:
            (tree / "content" / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(fixture_records / rel, tree / "content" / rel)
        if "--preview-copies" in flags:
            copy = tmp / f"{name}-copies/x/public/og/{Path(persona_png).name}"
            copy.parent.mkdir(parents=True)
            body = bytearray((tree / persona_png).read_bytes())
            if change == "flip":
                body[-13] ^= 1
            copy.write_bytes(bytes(body))
            flags = ["--preview-copies", str(tmp / f"{name}-copies")]
        elif change is not None:
            change(tree)
        run = subprocess.run([sys.executable, "-I", sys.argv[1], "site", "--records", str(tree),
                              "--schemas", str(root / "schema"), *flags, str(tree / "public")],
                             capture_output=True, text=True)
        out = run.stdout + run.stderr
        if want is None or want.startswith(", "):
            ok = run.returncode == 0 and "site checked:" in out and (want or "") in out
        else:
            ok = run.returncode == 1 and want in out
        report(name, ok, f"exit {run.returncode}: " + " | ".join(out.strip().splitlines()[-3:]))

# What rule 9 reads of an image (Replikanti/interviewscam#103). A card here
# holds chosen bytes in its pixels in about 2.3 KB: one stored deflate block
# with the text, then the remaining pixels, all zero, compressed. The rows
# without a finding hold the alias in the pixels and are the false finding of
# #103; each first checks that the name's pattern does match the file read as
# text, so it cannot turn into a row that tests nothing. Every other row holds
# the persona's name in a file that is no .png of pixels alone, or in its
# path, and needs the finding. The blank after the name matters: the next byte
# may be a letter.
import argparse  # noqa: E402
import contextlib  # noqa: E402
import io  # noqa: E402

PIXEL_NAME = b"\0 Q. Zx "
NAME = b"\0 Morgan Placeholder "
RGB_BYTES = height * (width * 3 + 1)


def adler(raw):
    return struct.pack(">I", zlib.adler32(raw))


def stream(text, size=RGB_BYTES, check=adler, tail=b""):
    """A zlib stream of size bytes: text, then zeros, then tail."""
    raw = text + bytes(size - len(text) - len(tail)) + tail
    rest = zlib.compressobj(9, zlib.DEFLATED, -15)
    return (b"\x78\x01" + b"\x00" + struct.pack("<HH", len(text), len(text) ^ 0xFFFF) + text
            + rest.compress(raw[len(text):]) + rest.flush() + check(raw))


def image(*idats, wide=width, depth=8, colour=2, methods=(0, 0, 0), before=b"", after=b"",
          end=chunk(b"IEND", b"")):
    ihdr = struct.pack(">IIBBBBB", wide, height, depth, colour, *methods)
    return (sc.PNG_SIGNATURE + chunk(b"IHDR", ihdr) + before
            + b"".join(chunk(b"IDAT", body) for body in idats) + after + end)


def flip_crc(data, kind):
    """data with the last CRC byte of its first chunk of that type changed."""
    at = data.index(kind) - 4
    last = at + 11 + struct.unpack_from(">I", data, at)[0]
    return data[:last] + bytes([data[last] ^ 1]) + data[last + 1:]


empty, named, split = stream(b"\0"), stream(NAME), stream(PIXEL_NAME)
images = {
    "hidden-pixels": image(split),
    "hidden-pixels-rgba": image(stream(PIXEL_NAME, height * (width * 4 + 1)), colour=6),
    # The stored text starts at byte 7 of the stream, so it opens the second
    # chunk; a split inside the name would hide it from the text.
    "hidden-pixels-two-idat": image(split[:7], split[7:]),
    "hidden-chunk-tEXt": image(empty, before=chunk(b"tEXt", b"Comment" + NAME)),
    "hidden-chunk-iTXt": image(empty, before=chunk(b"iTXt", b"Comment\0\0\0\0" + NAME)),
    "hidden-chunk-eXIf": image(empty, before=chunk(b"eXIf", b"MM\0*" + NAME)),
    "hidden-chunk-teSt": image(empty, before=chunk(b"teSt", NAME)),
    "hidden-chunk-after-idat": image(empty, after=chunk(b"tEXt", b"Comment" + NAME)),
    "hidden-after-iend": image(empty) + NAME,
    "hidden-iend-body": image(empty, end=chunk(b"IEND", NAME)),
    "hidden-wrong-crc": flip_crc(image(named), b"IDAT"),
    "hidden-truncated": image(named, end=b""),
    "hidden-after-stream": image(empty + NAME),
    "hidden-no-stream": image(NAME),
    "hidden-one-byte-short": image(stream(NAME, RGB_BYTES - 1)),
    "hidden-one-byte-long": image(stream(NAME, RGB_BYTES + 1)),
    "hidden-no-adler": image(stream(NAME, check=lambda raw: b"")),
    "hidden-wrong-adler": image(stream(NAME, check=lambda raw: adler(raw + b"x"))),
    "hidden-other-size": image(stream(NAME, height * ((width - 1) * 3 + 1)), wide=width - 1),
    "hidden-other-depth": image(named, depth=16),
    "hidden-compression-method": image(named, methods=(1, 0, 0)),
    "hidden-filter-method": image(named, methods=(0, 1, 0)),
    "hidden-interlace": image(named, methods=(0, 0, 1)),
    "hidden-not-png": b"GIF89a" + NAME,
    # The first byte of every row is its filter type, 0 to 4: 4 is a card, 5
    # and a letter of the name are none, in the last row of an RGBA card too.
    "hidden-filter-type-4": image(stream(b"\4" + PIXEL_NAME[1:])),
    "hidden-filter-type-5": image(stream(b"\5" + NAME[1:])),
    "hidden-filter-type-name": image(stream(NAME[2:])),
    "hidden-filter-type-last-row": image(
        stream(NAME, height * (width * 4 + 1), tail=b"\5" + bytes(width * 4)), colour=6),
}
clean = {"hidden-pixels", "hidden-pixels-rgba", "hidden-pixels-two-idat", "hidden-filter-type-4"}
files = {name: f"{name}.png" for name in images}
# Good cards whose path decides: the name in it, as it is and percent-encoded,
# and a path that does not end in .png, the only form the site links
# (PREVIEW_IMAGE_URL), so .PNG is none.
for name, file, body in (
        ("hidden-path", "morgan_placeholder.png", empty),
        ("hidden-path-percent", "morgan%20placeholder.png", empty),
        ("hidden-suffix-other", "hidden-suffix-other.png.txt", named),
        ("hidden-suffix-none", "hidden-suffix-none-png", named),
        ("hidden-suffix-upper", "hidden-suffix-upper.PNG", named)):
    files[name], images[name] = file, image(body)
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp) / "tree"
    shutil.copytree(root / "tests/fixtures/render/pass-hidden-persona", tree)
    record = tree / "content/reports/persona-2.md"
    front = record.read_text(encoding="utf-8").replace(
        'name_type = "persona"\n', 'name_type = "persona"\naliases = ["Q Zx"]\n')
    record.write_text(front, encoding="utf-8")
    for name, body in images.items():
        (tree / "public" / files[name]).write_bytes(body)
    buffer, raised = io.StringIO(), ""
    with contextlib.redirect_stdout(buffer):
        try:
            sc.cmd_render(argparse.Namespace(
                records=str(tree), schemas=str(root / "schema"), fixtures=None, no_feed=True,
                no_search=True, no_report_pins=True, no_intake=True,
                public=str(tree / "public")))
        except Exception as exc:  # noqa: BLE001 (any error fails every row)
            raised = f"; cmd_render raised {exc!r}"
found = [line for line in buffer.getvalue().splitlines() if line.startswith("FAIL: ")]
others = [line for line in found
          if not any(line.startswith(f"FAIL: public/{file}: ") for file in files.values())]
report("hidden-render", "render checked: 3 records" in buffer.getvalue() and not others
       and 'aliases = ["Q Zx"]' in front, f"{len(images)} images in one run, "
       f"{len(others)} finding(s) elsewhere" + (f": {others[0]}" if others else "") + raised)
for name, body in images.items():
    mine = [line for line in found if line.startswith(f"FAIL: public/{files[name]}: ")]
    detail = f"{len(mine)} finding(s)" + (f": {mine[0]}" if mine else "") + raised
    if name in clean:
        seen = sc.name_pattern("Q Zx", 0).search(sc.fold_words(body.decode("utf-8", "replace")))
        report(name, not mine and not raised and seen is not None, detail
               + ("" if seen else "; the bytes do not hold the name's pattern"))
    else:
        report(name, len(mine) == 1 and "rule 9: the params.name of " in mine[0], detail)
# The cards Hugo writes are read by their path alone too, both committed ones.
for card_file in (persona_png, campaign_png):
    texts = sc.file_texts(card_file, (case / card_file).read_bytes(), None)
    if texts != sc.percent_decodings(card_file):
        report("hidden-built-cards", False, f"{card_file} is read as text")
        break
else:
    report("hidden-built-cards", True, "2 cards, the path alone is read")
print(f"preview-png: {n_ok} passed, {n_fail} failed")
PY
}

# preview_guard_runner <sitecheck.py> <repo root> (Replikanti/interviewscam#44,
# ADR-0009 part 5): guard_preview_pins through importlib on temporary roots
# that copy the card files of <repo root> (the base image, the fonts, the
# licence and data/), one edit each: every pinned file changed, missing or a
# symlink, a font or data file off the closed lists, a base image of another
# shape (its pin patched to the new bytes, so only the shape rule speaks),
# an advance or kern entry changed, missing or extra, a face metric changed,
# the generated part reformatted, and the layout rules. Each row needs
# findings that all hold its text (none for PASS rows), so a row is proven
# on its own. guard/preview-metrics-round-trip parses the output of
# `sitecheck preview-metrics` with tomllib and needs it to equal the tables
# preview_metrics computes. -B: no tools/__pycache__.
preview_guard_runner() {
  python3 -I -B - "$1" "$2" <<'PY'
import contextlib
import hashlib
import importlib.util
import io
import os
import shutil
import struct
import sys
import tempfile
import tomllib
import zlib
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
repo = Path(sys.argv[2])
COPY = [*sc.PREVIEW_ASSET_SHA256, *sc.DATA_FILES]
BASE, REG, BOLD, LIC = (sc.PREVIEW_BASE, sc.PREVIEW_FONTS["regular"], sc.PREVIEW_FONTS["bold"],
                        sc.PREVIEW_LICENCE)


def png_1x1(width=1, colour=2):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    bpp = 4 if colour == 6 else 3
    raw = (b"\x00" + b"\x00" * bpp * width)
    return (sc.PNG_SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", width, 1, 8, colour, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def edit_text(rel, old, new):
    def run(root):
        path = root / rel
        text = path.read_text(encoding="utf-8")
        assert text.count(old) == 1, (rel, old)
        path.write_text(text.replace(old, new), encoding="utf-8")
    return run


def write(rel, data):
    def run(root):
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_bytes(data)
    return run


def remove(rel):
    return lambda root: (root / rel).unlink()


def symlink(rel):
    def run(root):
        (root / rel).rename(root / "real-file")
        os.symlink(root / "real-file", root / rel)
    return run


def append(rel):
    return lambda root: (root / rel).write_bytes((root / rel).read_bytes() + b"\n")


ROWS = [
    ("pass-preview-real-copy", None, "PASS"),
    ("fail-preview-base-changed", append(BASE), "the SHA-256 is"),
    ("fail-preview-regular-changed", append(REG), "the SHA-256 is"),
    ("fail-preview-bold-changed", append(BOLD), "the SHA-256 is"),
    ("fail-preview-licence-changed", append(LIC), "the SHA-256 is"),
    ("fail-preview-base-missing", remove(BASE), "missing, a symlink or not a regular file"),
    ("fail-preview-regular-missing", remove(REG), "missing, a symlink or not a regular file"),
    ("fail-preview-bold-missing", remove(BOLD), "missing, a symlink or not a regular file"),
    ("fail-preview-licence-missing", remove(LIC), "missing, a symlink or not a regular file"),
    ("fail-preview-base-symlink", symlink(BASE), "missing, a symlink or not a regular file"),
    ("fail-preview-regular-symlink", symlink(REG), "missing, a symlink or not a regular file"),
    ("fail-preview-bold-symlink", symlink(BOLD), "missing, a symlink or not a regular file"),
    ("fail-preview-licence-symlink", symlink(LIC), "missing, a symlink or not a regular file"),
    ("fail-preview-extra-font", write("assets/fonts/extra.ttf", b"x"), "hold only the pinned files"),
    ("fail-preview-extra-og-file", write("assets/og/other.png", b"x"), "hold only the pinned files"),
    ("fail-preview-otf-in-assets", write("assets/x.otf", b"x"), "a font file under assets/ or static/"),
    ("fail-preview-otf-in-static", write("static/x.otf", b"x"), "a font file under assets/ or static/"),
    ("fail-preview-woff2-upper-case", write("static/x.WOFF2", b"x"), "a font file under assets/ or static/"),
    ("pass-preview-font-suffix-elsewhere", write("docs/x.ttf.md", b"x"), "PASS"),
    ("fail-preview-base-2x1", ("pin", BASE, png_1x1(width=2)), "not a 1 x 1, 8-bit RGB PNG"),
    ("fail-preview-base-rgba", ("pin", BASE, png_1x1(colour=6)), "not a 1 x 1, 8-bit RGB PNG"),
    ("fail-preview-data-subdir", write("data/preview/x.toml", b"x = 1\n"), "data/ holds exactly"),
    ("fail-preview-data-yaml", write("data/preview.yaml", b"x: 1\n"), "data/ holds exactly"),
    ("fail-preview-data-other", write("data/other.toml", b"x = 1\n"), "data/ holds exactly"),
    ("fail-preview-advance-changed", edit_text(sc.PREVIEW_DATA, '\n"A" = 639\n', '\n"A" = 640\n'),
     "is not byte for byte the output"),
    ("fail-preview-advance-missing", edit_text(sc.PREVIEW_DATA, '\n"A" = 639\n', "\n"),
     "is not byte for byte the output"),
    ("fail-preview-advance-extra", edit_text(sc.PREVIEW_DATA, '\n"A" = 639\n',
                                             '\n"A" = 639\n"\\u05D0" = 600\n'),
     "is not byte for byte the output"),
    ("fail-preview-kern-changed", edit_text(sc.PREVIEW_DATA, '\n"\\u010F)" = 90\n', '\n"\\u010F)" = 89\n'),
     "is not byte for byte the output"),
    ("fail-preview-ascender-changed", edit_text(sc.PREVIEW_DATA, "[face.bold]\nunits_per_em = 1000\nascender = 1069",
                                                "[face.bold]\nunits_per_em = 1000\nascender = 1070"),
     "is not byte for byte the output"),
    ("fail-preview-metrics-reformatted", edit_text(sc.PREVIEW_DATA, '\n"A" = 639\n', '\n"A"=639\n'),
     "is not byte for byte the output"),
    ("fail-preview-mark-missing", edit_text(sc.PREVIEW_DATA, sc.PREVIEW_METRICS_MARK + "\n", ""),
     "is not byte for byte the output"),
    ("fail-preview-margin-small", edit_text(sc.PREVIEW_DATA, "\nmargin = 56\n", "\nmargin = 30\n"),
     ("[canvas] margin is 30, not the 56 pinned", "grow the margin")),
    ("fail-preview-canvas-size", edit_text(sc.PREVIEW_DATA, "\nwidth = 1200\n", "\nwidth = 1201\n"),
     ("[canvas] width is 1201, not the 1200 pinned", "[canvas] is 1201 x 630")),
    ("fail-preview-layout-extra-key", edit_text(sc.PREVIEW_DATA, "\ngap = 24\n", "\ngap = 24\nx = 1\n"),
     "holds exactly"),
    ("fail-preview-layout-not-integer", edit_text(sc.PREVIEW_DATA, "\ngap = 24\n", "\ngap = 24.0\n"),
     "not a positive integer"),
    ("fail-preview-size-above-ink", edit_text(sc.PREVIEW_DATA, "\nbrand_size = 72\n",
                                              "\nbrand_size = 80\n"),
     ("[site] brand_size is 80, not the 72 pinned", "a size above 72 px")),
    # The layout pins (Replikanti/interviewscam#44 PR 3, PR 2's recorded
    # item: description_size = 1 passed every check): every value of every
    # layout table is the one PREVIEW_LAYOUT pins, types included.
    ("fail-preview-pin-description-size-one", edit_text(
        sc.PREVIEW_DATA, "\ndescription_size = 40\n", "\ndescription_size = 1\n"),
     "[site] description_size is 1, not the 40 pinned"),
    ("fail-preview-pin-brand-size", edit_text(
        sc.PREVIEW_DATA, "\nbrand_size = 72\n", "\nbrand_size = 71\n"),
     "[site] brand_size is 71, not the 72 pinned"),
    ("fail-preview-pin-gap", edit_text(sc.PREVIEW_DATA, "\ngap = 24\n", "\ngap = 25\n"),
     "[canvas] gap is 25, not the 24 pinned"),
    ("fail-preview-pin-bar", edit_text(sc.PREVIEW_DATA, "\nbar = 16\n", "\nbar = 15\n"),
     "[canvas] bar is 15, not the 16 pinned"),
    ("fail-preview-pin-margin-larger", edit_text(sc.PREVIEW_DATA, "\nmargin = 56\n",
                                                 "\nmargin = 57\n"),
     "[canvas] margin is 57, not the 56 pinned"),
    ("fail-preview-pin-height", edit_text(sc.PREVIEW_DATA, "\nheight = 630\n",
                                          "\nheight = 631\n"),
     ("[canvas] height is 631, not the 630 pinned", "[canvas] is 1200 x 631")),
    ("fail-preview-pin-text-size", edit_text(sc.PREVIEW_DATA, "\ntext_size = 36\n",
                                             "\ntext_size = 30\n"),
     "[record] text_size is 30, not the 36 pinned"),
    ("fail-preview-pin-name-sizes-order", edit_text(
        sc.PREVIEW_DATA, "\nname_sizes = [72, 60, 48, 40]\n", "\nname_sizes = [72, 48, 60, 40]\n"),
     "[record] name_sizes is [72, 48, 60, 40], not the [72, 60, 48, 40] pinned"),
    ("fail-preview-pin-name-sizes-short", edit_text(
        sc.PREVIEW_DATA, "\nname_sizes = [72, 60, 48, 40]\n", "\nname_sizes = [72, 60, 48]\n"),
     "[record] name_sizes is [72, 60, 48], not the [72, 60, 48, 40] pinned"),
    ("fail-preview-pin-name-sizes-float", edit_text(
        sc.PREVIEW_DATA, "\nname_sizes = [72, 60, 48, 40]\n", "\nname_sizes = [72, 60, 48, 40.0]\n"),
     "not a non-empty list of positive integers"),
    ("fail-preview-pin-name-sizes-empty", edit_text(
        sc.PREVIEW_DATA, "\nname_sizes = [72, 60, 48, 40]\n", "\nname_sizes = []\n"),
     "not a non-empty list of positive integers"),
    ("fail-preview-pin-name-sizes-scalar", edit_text(
        sc.PREVIEW_DATA, "\nname_sizes = [72, 60, 48, 40]\n", "\nname_sizes = 72\n"),
     "[record] name_sizes is 72, not a non-empty list of positive integers"),
    ("fail-preview-pin-record-missing", edit_text(
        sc.PREVIEW_DATA, "\n[record]\n", "\n[recordx]\n"),
     ("[record] holds exactly", "the table [recordx] is none of")),
]
# The edits above must hit the data file as written.
fails = 0
for name, edit, expect in ROWS:
    pins = dict(sc.PREVIEW_ASSET_SHA256)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for rel in COPY:
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(repo / rel, root / rel)
        try:
            if isinstance(edit, tuple):
                _, rel, data = edit
                (root / rel).write_bytes(data)
                sc.PREVIEW_ASSET_SHA256[rel] = hashlib.sha256(data).hexdigest()
            elif edit is not None:
                edit(root)
            files = sorted(p.relative_to(root).as_posix() for p in root.rglob("*")
                           if p.is_file() or p.is_symlink())
            findings = sc.Findings()
            sc.guard_preview_pins(root, files, findings)
            items = findings.items
        except Exception as exc:  # noqa: BLE001 (a crash is a failed row)
            items = [f"crash: {exc!r}"]
        finally:
            sc.PREVIEW_ASSET_SHA256.clear()
            sc.PREVIEW_ASSET_SHA256.update(pins)
    # A tuple expect (PR 3, two rules on one edit): every finding holds one
    # of its texts and every text is in some finding.
    texts = expect if isinstance(expect, tuple) else (expect,)
    if (expect == "PASS" and not items) or (expect != "PASS" and items
                                            and all(any(x in item for x in texts)
                                                    for item in items)
                                            and all(any(x in item for item in items)
                                                    for x in texts)):
        print(f"ok   guard/{name} ({'passed' if expect == 'PASS' else expect})")
    else:
        fails += 1
        print(f"FAIL guard/{name}: expected {expect!r}; got:")
        for item in items or ["(no finding)"]:
            print(f"     | {item}")
buffer = io.StringIO()
with contextlib.redirect_stdout(buffer):
    rc = sc.cmd_preview_metrics(type("A", (), {"root": str(repo)})())
printed = tomllib.loads(buffer.getvalue())
computed = sc.preview_metrics(repo)
want = {t: {f: computed[f][t] for f in sc.PREVIEW_FONTS} for t in ("face", "advance", "kern")}
if rc == 0 and printed == want:
    print(f"ok   guard/preview-metrics-round-trip ({sum(len(v) for v in want['advance'].values())} "
          "advances, the printed tables parse back to the computed ones)")
else:
    print("FAIL guard/preview-metrics-round-trip: the printed tables differ from the computed ones")
print(f"preview-guard: {len(ROWS) + 1} rows")
PY
}

# preview_coverage <sitecheck.py> <cases table> (Replikanti/interviewscam#44):
# site-preview/coverage needs, from the code, a row missing-<key> and a row
# doubled-<key> for every key of PREVIEW_KEYS, a row live/<key>/<form> for
# every key of PREVIEW_TEXT_KEYS and a row live/<key>/scheme-<s> for every
# member s of FILE_SCHEMES (on any text key), and the sets PREVIEW_FIXED,
# PREVIEW_URL_KEYS and PREVIEW_TEXT_KEYS to partition PREVIEW_KEYS while
# PREVIEW_PROPERTIES holds exactly its property keys;
# site-preview/coverage-fails-on-missing-row leaves every family out in
# turn (one missing- or doubled- row, every live row of one text key, every
# scheme row of one scheme) and needs each run to fail.
# -B: no tools/__pycache__.
preview_coverage() {
  python3 -I -B - "$1" "$2" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
names = [line.split("\t")[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")]


def missing(present):
    gaps = []
    for key in sc.PREVIEW_KEYS:
        gaps += [f"{kind}-{key}" for kind in ("missing", "doubled") if f"{kind}-{key}" not in present]
    for key in sorted(sc.PREVIEW_TEXT_KEYS):
        if not any(n.startswith(f"live/{key}/") for n in present):
            gaps.append(f"live/{key}/<form>")
    for scheme in sc.FILE_SCHEMES:
        if not any(n.startswith("live/") and n.endswith(f"/scheme-{scheme}") for n in present):
            gaps.append(f"live/<key>/scheme-{scheme}")
    return gaps


sets = [set(sc.PREVIEW_FIXED), set(sc.PREVIEW_URL_KEYS), set(sc.PREVIEW_TEXT_KEYS)]
partition = (set().union(*sets) == set(sc.PREVIEW_KEYS)
             and sum(map(len, sets)) == len(sc.PREVIEW_KEYS)
             and set(sc.PREVIEW_PROPERTIES)
             == {k for k, a in sc.PREVIEW_KEYS.items() if a == "property"})
gaps = missing(set(names))
if gaps or not partition:
    print("FAIL site-preview/coverage: " + "; ".join(
        gaps + ([] if partition else ["the key sets do not partition PREVIEW_KEYS"])))
else:
    print(f"ok   site-preview/coverage ({len(sc.PREVIEW_KEYS)} keys, "
          f"{len(sc.PREVIEW_TEXT_KEYS)} text keys, {len(sc.FILE_SCHEMES)} schemes, all rows)")
# The families: each missing-<key> and doubled-<key> row, every live row of
# one text key, every scheme-<s> row of one scheme; each left out whole.
families = {}
for name in names:
    if name.startswith(("missing-", "doubled-")):
        families.setdefault(name, set()).add(name)
    elif name.startswith("live/"):
        key = name.split("/")[1]
        families.setdefault(f"live/{key}", set()).add(name)
        if "/scheme-" in name:
            families.setdefault(name.rsplit("/", 1)[1], set()).add(name)
held = [family for family, rows in sorted(families.items()) if not missing(set(names) - rows)]
if held or not families:
    print(f"FAIL site-preview/coverage-fails-on-missing-row: coverage still passes without "
          f"the rows of {', '.join(held) or 'any family'}")
else:
    print(f"ok   site-preview/coverage-fails-on-missing-row ({len(families)} families, each "
          "left out fails the coverage)")
PY
}

# meta_fields_coverage <sitecheck.py> <partials dir> (Replikanti/interviewscam#44
# fix round 3, review run 3 finding A): records-meta/coverage reads
# preview-meta.html and every partial it calls (by `partial "<name>.html"`,
# transitively) and collects each front-matter field they read: .Title,
# .Description (not site.Title), Params.<key> and <$alias>.<key> for an
# alias assigned from Params. Each must be a member of PREVIEW_META_FIELDS
# (R20 reads it) or of NOT_PREVIEW_TEXT below with the reason its value
# never reaches a preview attribute as written, and each member of
# PREVIEW_META_FIELDS must be read; records-meta/coverage-fails-on-missing-
# member drops each member in turn and needs the coverage to fail.
# -B: no tools/__pycache__.
meta_fields_coverage() {
  python3 -I -B - "$1" "$2" <<'PY'
import importlib.util
import re
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
partials = Path(sys.argv[2])
NOT_PREVIEW_TEXT = {
    "title": "overridden on every page R20 reads: home.title, title.<section>, a record title",
    "params.state": "a labels.toml key (state.<state>.chip and .sentence)",
    "params.name_type": "a condition and a labels.toml key (name_type.<type>)",
    "params.hide_name": "a condition",
    "params.first_seen": "a date through time.Format", "params.last_seen": "a date through time.Format",
    "params.last_reviewed": "a date through time.Format",
    "params.independent_reports": "a count through int", "params.sources": "a count through len",
}
seen, queue, read = set(), ["preview-meta.html"], set()
while queue:
    name = queue.pop()
    if name in seen:
        continue
    seen.add(name)
    text = (partials / name).read_text(encoding="utf-8")
    queue += re.findall(r'partial "([\w-]+\.html)"', text)
    read |= {f"params.{k}" for k in re.findall(r"\bParams\.(\w+)", text)}
    for alias in re.findall(r"\$(\w+)\s*:?=\s*[\w.$]*\bParams\b(?!\.)", text):
        read |= {f"params.{k}" for k in re.findall(rf"\${alias}\.(\w+)", text)}
    read |= {k.lower() for k in re.findall(r"(?<![\w$])\.(Title|Description)\b", text)}


def gaps(pinned):
    out = [f"{f} is read by a preview partial but neither pinned nor listed as no preview text"
           for f in sorted(read - pinned - set(NOT_PREVIEW_TEXT))]
    out += [f"{f} is pinned but no preview partial reads it" for f in sorted(pinned - read)]
    return out


pinned = {f for fields in sc.PREVIEW_META_FIELDS.values() for f in fields}
found = gaps(pinned)
if found or len(seen) < 2:
    print("FAIL records-meta/coverage: " + "; ".join(found or ["no partial called"]))
else:
    print(f"ok   records-meta/coverage ({len(seen)} partials, {len(read)} fields read, "
          f"{len(pinned)} pinned)")
held = [f for f in sorted(pinned) if not gaps(pinned - {f})]
if held or not pinned:
    print("FAIL records-meta/coverage-fails-on-missing-member: coverage still passes without "
          + (", ".join(held) or "any member"))
else:
    print(f"ok   records-meta/coverage-fails-on-missing-member ({len(pinned)} members, each "
          "dropped fails the coverage)")
PY
}

# site_intake_runner <sitecheck.py> <cases table> <base case> <schema dir>
# [label] (M5b PR 3, ADR-0006 part 9): site rule (a) for the intake endpoint and
# the intake origin in the CSP, one branch and one variant per row, on a
# copy of render/pass-intake (the real built pages; the built pins off,
# because the case's stylesheet and scripts are copies). A row is name,
# file, find, replace and expect, then optional further find and replace
# pairs; \n and \t in find and replace are a newline and a tab, \u{XXXX}
# that code point (as in search_cases_runner), and every find string must
# occur exactly once. Three files are not paths: @csp sets
# params.csp in hugo.toml and the content of every page's CSP meta to
# replace, @css appends replace to the built stylesheet and @js to the
# built copy script (find is - for all three). The table holds one row per
# member of CSP_DIRECTIVES but form-action (csp-intake/<directive>, the intake
# origin in that directive), and site-intake/coverage takes that set from
# the code. Then the real cmd_site runs:
# expect PASS needs exit 0, PASS-OR-ONLY <text> exit 0 or exit 1 with
# <text> in every finding (a row whose decoy site rule (o8) refuses on its
# own: whether html.parser reads a meta inside an end tag's quoted value as
# an element depends on its build, so (o8) fires on 3.14 and on CI's
# Ubuntu 3.12.3 and not on an upstream 3.12.3, while no CSP rule may read
# it on any; (o8) itself is pinned by the site-preview rows), any other
# expect exit 1 with that text in the output. The last line,
# site-intake/table, counts the rows. The label of the lines is
# site-intake unless [label] names another (site-csp-equiv,
# Replikanti/interviewscam#32). -B: no tools/__pycache__.
site_intake_runner() {
  python3 -I -B - "$1" "$2" "$3" "$4" "${5:-site-intake}" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import re
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
table, base, schema_dir = Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4])
label = sys.argv[5]


def unescape(text):
    text = re.sub(r"\\u\{([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)
    return text.replace("\\n", "\n").replace("\\t", "\t")


rows = [line.split("\t") for line in table.read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")]
policy = re.search(r'^csp = "(.*)"$', (base / "hugo.toml").read_text(encoding="utf-8"),
                   re.M).group(1)
names, bad = set(), 0
for row in rows:
    if len(row) < 5 or (len(row) - 5) % 2 or not row[0] or row[0] in names:
        print(f"FAIL {label}/table: malformed or duplicate row {row!r}")
        bad += 1
        continue
    name, rel, find, replace, expect = row[:5]
    names.add(name)
    edits = [(unescape(f), unescape(r)) for f, r in [row[2:4]] + list(zip(row[5::2], row[6::2]))]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "case"
        shutil.copytree(base, root)
        public = root / "public"
        if rel == "@csp":
            config = root / "hugo.toml"
            config.write_text(config.read_text(encoding="utf-8").replace(
                f'csp = "{policy}"', f'csp = "{edits[0][1]}"'), encoding="utf-8")
            for page in public.rglob("*.html"):
                text = page.read_text(encoding="utf-8")
                page.write_text(text.replace(f'content="{policy}"', f'content="{edits[0][1]}"'),
                                encoding="utf-8")
        elif rel in ("@css", "@js"):
            pattern = "css/site.min.*.css" if rel == "@css" else "js/copy.min.*.js"
            target = next(public.glob(pattern))
            target.write_text(target.read_text(encoding="utf-8") + edits[0][1], encoding="utf-8")
        else:
            path = root / rel
            text = path.read_text(encoding="utf-8") if path.is_file() else ""
            counts = []
            for find, rep in edits:
                counts.append(text.count(find))
                text = text.replace(find, rep, 1)
            if counts != [1] * len(edits):
                print(f"FAIL {label}/{name}: the find strings occur {counts} times in {rel} "
                      "(in turn), the row needs exactly one each")
                continue
            path.write_text(text, encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            rc = sitecheck.cmd_site(argparse.Namespace(
                records=str(root), schemas=str(schema_dir), no_built_pins=True,
                public=str(public)))
        output = buffer.getvalue()
    only = expect.removeprefix("PASS-OR-ONLY ") if expect.startswith("PASS-OR-ONLY ") else None
    findings = [line for line in output.splitlines() if line.startswith("FAIL: ")]
    if (expect == "PASS" or only) and rc == 0:
        print(f"ok   {label}/{name} (passed as expected)")
    elif only and rc == 1 and findings and all(only in line for line in findings):
        print(f"ok   {label}/{name} (failed only as allowed: {only})")
    elif expect != "PASS" and not only and rc == 1 and expect in output:
        print(f"ok   {label}/{name} (failed as expected: {expect})")
    else:
        want = ("exit 0" if expect == "PASS" else
                f"exit 0, or exit 1 with {only!r} in every finding" if only else
                "exit 1 and " + repr(expect))
        print(f"FAIL {label}/{name}: expected {want}; got exit {rc}; output:")
        for line in output.splitlines():
            print(f"     | {line}")
if not rows or bad:
    print(f"FAIL {label}/table: {len(rows)} rows, {bad} malformed")
else:
    print(f"ok   {label}/table ({len(rows)} rows)")
PY
}

# csp_equiv_coverage <sitecheck.py> <cases table> [drop]
# (Replikanti/interviewscam#32 fix round 1): site-csp-equiv/coverage needs a
# row tag-space/uXXXX (in an unquoted value) and a row
# tag-space/after-quoted/uXXXX (between the attributes) for every member of
# PARSER_ONLY_SPACE, taken from the code (drop: leave that member's row out, the negative proof);
# site-csp-equiv/space-set needs every code point that this interpreter's
# str.isspace() or str pattern \s matches, but TAB, LF, FF, CR and SPACE, to
# be a member, so a Unicode update that adds whitespace fails here instead
# of opening the rule. -B: no tools/__pycache__.
csp_equiv_coverage() {
  python3 -I -B - "$1" "$2" "${3:-}" <<'PY'
import importlib.util
import re
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop = sys.argv[3]
names = {line.split("\t")[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")} - {drop}
want = {f"tag-space/{family}u{code:04x}" for code in sitecheck.PARSER_ONLY_SPACE
        for family in ("", "after-quoted/")}
missing = sorted(want - names)
if missing or not want:
    print(f"FAIL site-csp-equiv/coverage: {len(missing)} member(s) of PARSER_ONLY_SPACE "
          f"without a row: {', '.join(missing)}")
else:
    print(f"ok   site-csp-equiv/coverage ({len(want)} member rows)")
space = {code for code in range(sys.maxunicode + 1)
         if chr(code).isspace() or re.fullmatch(r"\s", chr(code))} - {9, 10, 12, 13, 32}
extra = sorted(space - sitecheck.PARSER_ONLY_SPACE)
if extra:
    print("FAIL site-csp-equiv/space-set: this interpreter's whitespace holds "
          f"{', '.join(f'U+{code:04X}' for code in extra)}, which PARSER_ONLY_SPACE lacks")
else:
    print(f"ok   site-csp-equiv/space-set ({len(space)} code points, all members)")
PY
}

# csp_html_parser_reading <sitecheck.py> (Replikanti/interviewscam#54): the
# evidence line site-csp-equiv/html-parser-reading names the members that
# this interpreter's html.parser reads unlike HTML's tokenizer, each on a
# minimal page through sitecheck.parse_page: a doubled '=' (html.parser
# before the 2025 tag fix reads it as one), a meta inside the quoted value
# of an end tag (read as an element there), a numeric reference that
# html.unescape drops (&#1;, every version) and a marked section
# (<![temp[ read to ']]>'). It cannot fail by design: the CSP rules no
# longer read html.parser, and the line is there so QA cites the runner's
# own reading from the check log instead of inferring it. -B: no
# tools/__pycache__.
csp_html_parser_reading() {
  python3 -I -B - "$1" <<'PY'
import importlib.util
import platform
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)


def metas(page):
    try:
        return [attrs for tag, attrs in sitecheck.parse_page(page).elements if tag == "meta"]
    except Exception as exc:  # html.parser 3.12.3 asserts on an unknown marked section
        return exc


# (member, page, a test on its metas that holds when html.parser reads it unlike HTML)
members = (
    ("a doubled '='", "<meta http-equiv==Content-Security-Policy>",
     lambda m: m[0].get("http-equiv") == "Content-Security-Policy"),
    ("a meta in an end tag's quoted value",
     '</x a="><meta http-equiv=Content-Security-Policy></x b=">', lambda m: len(m) == 1),
    ("&#1; in a value", '<meta http-equiv="Content-Security-Policy&#1;">',
     lambda m: m[0].get("http-equiv") == "Content-Security-Policy"),
    ("<![temp[", "<![temp[ x><meta http-equiv=refresh>]]>", lambda m: m == []),
)
differ = []
for label, page, unlike in members:
    found = metas(page)
    if isinstance(found, Exception):
        differ.append(f"{label} (raises {type(found).__name__})")
    elif unlike(found):
        differ.append(label)
print(f"ok   site-csp-equiv/html-parser-reading (Python {platform.python_version()}: "
      f"html.parser reads {', '.join(differ) or 'none of the members'} unlike HTML)")
PY
}

# charref_reading <sitecheck.py> [drop [limit]] (Replikanti/interviewscam#59):
# the lines that hold site rule (i)'s DROPPED_CHARREFS to the running
# interpreter. site-charref/dropped-set parses one page through
# sitecheck.parse_page, <p title="R">S</p>, where R holds the decimal and S
# the hex reference of every code point from 0 to limit (hex, default
# 10FFFF), each followed by a comma, and walks both readings against HTML's
# numeric reference rule: U+0000, the surrogates and anything above
# U+10FFFF give U+FFFD, U+0080 to U+009F map through windows-1252 (the five
# bytes it leaves undefined stay as they are, as in the WHATWG table), every
# other code point is kept. It fails when the interpreter drops a code point
# outside DROPPED_CHARREFS or decodes a reference unlike HTML; a member that
# it decodes as HTML does is only counted, because the rule still refuses
# it (one way, as site-csp-equiv/space-set). drop (hex) leaves that member
# out of the set, the negative proof, and then only this line runs.
# site-charref/members calls dropped_charref_hits on every member in five
# spellings (decimal, hex with x, hex with X and no ';', zero-padded to 8
# decimal digits, hex after 5,000 zeros), each of which must give exactly
# that code point, and on every non-member neighbour and the out-of-range
# spellings, which must give none. site-charref/html-parser-reading cannot
# fail: it names which of four members this html.parser reads unlike HTML,
# so QA cites the runner's own reading from the check log. -B: no
# tools/__pycache__.
charref_reading() {
  python3 -I -B - "$1" "${2:-}" "${3:-}" <<'PY'
import importlib.util
import platform
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop = int(sys.argv[2], 16) if sys.argv[2] else None
limit = int(sys.argv[3], 16) if sys.argv[3] else 0x10FFFF
members = set(sitecheck.DROPPED_CHARREFS) - {drop}


def html_reading(code):
    """What HTML's numeric character reference rule gives for code."""
    if code == 0 or 0xD800 <= code <= 0xDFFF or code > 0x10FFFF:
        return "�"
    if 0x80 <= code <= 0x9F:
        try:
            return bytes([code]).decode("cp1252")
        except UnicodeDecodeError:
            return chr(code)
    return chr(code)


codes = range(limit + 1)
values = "".join(f"&#{code};," for code in codes)
texts = "".join(f"&#x{code:X};," for code in codes)
page = sitecheck.parse_page(f'<p title="{values}">{texts}</p>')
readings = (("in a value", page.elements[0][1].get("title", "")), ("in text", "".join(page.text)))
extra, wrong, kept = set(), set(), set()
for where, reading in readings:
    pos = 0
    for code in codes:
        want = html_reading(code) + ","
        if reading.startswith(want, pos):
            pos += len(want)
            if code in members:
                kept.add(code)
        elif reading.startswith(",", pos):
            pos += 1
            if code not in members:
                extra.add(code)
        else:
            wrong.add((code, where))
            break
    else:
        if pos != len(reading):
            wrong.add((limit + 1, where))
if extra or wrong:
    print("FAIL site-charref/dropped-set: this interpreter's html.parser drops "
          f"{', '.join(f'U+{code:04X}' for code in sorted(extra)) or 'no code point'} "
          "outside DROPPED_CHARREFS and reads "
          f"{', '.join(f'U+{code:04X} {where}' for code, where in sorted(wrong)) or 'none'} "
          "unlike HTML")
else:
    keeps = sorted(kept)
    print(f"ok   site-charref/dropped-set (Python {platform.python_version()}: "
          f"{len(codes)} references in a value and in text; drops "
          + (f"exactly the {len(members)}" if not keeps else
             f"{len(members) - len(keeps)} of the {len(members)}")
          + " of DROPPED_CHARREFS"
          + ("" if not keeps else
             f", keeps {', '.join(f'U+{code:04X}' for code in keeps)} (still refused)")
          + ", decodes the rest as HTML)")
if drop is not None:
    sys.exit(0)

bad = []
for code in sorted(sitecheck.DROPPED_CHARREFS):
    for spelling in (f"&#{code};", f"&#x{code:x};", f"&#X{code:X} ", f"&#{code:08d};",
                     "&#x" + "0" * 5000 + f"{code:x};"):
        hits = sitecheck.dropped_charref_hits(f"a{spelling}b")
        if [hit[0] for hit in hits] != [code]:
            bad.append(f"{sitecheck.show(spelling, 20)} gave {hits!r:.60}")
outside = {n for code in sitecheck.DROPPED_CHARREFS for n in (code - 1, code + 1)
           if 0 <= n <= 0x10FFFF} - set(sitecheck.DROPPED_CHARREFS)
spellings = [f"&#{n};" for n in sorted(outside)] + [f"&#x{n:X};" for n in sorted(outside)]
spellings += ["&#1114112;", "&#11141110;", "&#x110000;", "&#x10FFFF0;", "&#" + "9" * 5000 + ";"]
for spelling in spellings:
    hits = sitecheck.dropped_charref_hits(f"a{spelling}b")
    if hits:
        bad.append(f"{sitecheck.show(spelling, 20)} gave {hits!r:.60}")
if bad or not sitecheck.DROPPED_CHARREFS:
    print(f"FAIL site-charref/members: {len(bad)} spelling(s) read wrong: {'; '.join(bad[:5])}")
else:
    print(f"ok   site-charref/members ({len(sitecheck.DROPPED_CHARREFS)} members in 5 spellings, "
          f"{len(spellings)} neighbours and out-of-range spellings without a hit)")

evidence = (
    ("&#1; in a value", '<p title="&#1;"></p>', lambda p: p.elements[0][1].get("title") != "\x01"),
    ("&#1; in text", "<p>&#1;</p>", lambda p: "".join(p.text) != "\x01"),
    ("&#xFDD0; in a value", '<p title="&#xFDD0;"></p>',
     lambda p: p.elements[0][1].get("title") != "﷐"),
    ("&notx in a value", '<p title="&notx"></p>', lambda p: p.elements[0][1].get("title") != "&notx"),
)
differ = [label for label, text, unlike in evidence if unlike(sitecheck.parse_page(text))]
print(f"ok   site-charref/html-parser-reading (Python {platform.python_version()}: "
      f"html.parser reads {', '.join(differ) or 'none of the members'} unlike HTML)")
PY
}

# legacyref_reading <sitecheck.py> [drop [widen]] (Replikanti/interviewscam#64):
# the lines that hold site rule (i)'s LEGACY_REFERENCES to the running
# interpreter. site-legacyref/members calls legacy_reference_hits on every
# member followed by A, Z, a, z, 0, 9 and '=' (exactly that name, with
# that spelling), by the neighbours of the follower class, ';', '_', '-', a
# space, the end, U+00E9, U+00A0, U+FF21, U+FF11, '#' and '&' (no hit), on
# 'not' with all 63 followers of the class, on each member without its
# last letter (no hit) and in swapped case (a hit only when that is a
# member), and fails when one member is a prefix of another.
# site-legacyref/reading builds 29,700 values: every legacy name of this
# interpreter's html.entities.html5 (the names without ';') followed by
# each of 98 followers (U+0020 to U+007E but & # " ' < >, the end, U+00E9,
# U+00A0, U+FF21, U+FF11, &, #, > and <), alone and as x&Ly, and every name
# of the table followed by x, '=', a space and the end. It parses each in a
# double-quoted, a single-quoted and an unquoted title (without whitespace,
# quotes, '=', '<', '>', '`' and U+00A0, not ending in '/': the unquoted
# value's own differentials, U+00A0 being rule (i)'s tag space) and in text
# (without '<'), one sitecheck.parse_page per context, and walks two
# readings against HTML's named reference rule (the longest match in the
# table; in an attribute value a match without ';' before an ASCII letter,
# digit or '=' stays text): (a) this html.parser, and (b) the pre-3.14
# attribute reading, html.unescape on the raw value, which is what CPython
# 3.11 and 3.12 parse_starttag does, so the line proves the rule against
# CI's reading on any interpreter. It fails when a reading reads a value
# the rule does not refuse unlike HTML, when (b) reads a refused value as
# HTML and the longest match there is no ';'-name that extends the refused
# name with a letter or digit (&notin;, D3: so the refused set is exactly
# the differential plus those), and when the table holds a legacy name
# outside LEGACY_REFERENCES (a member missing from the table is only
# counted, because the rule still refuses it). drop leaves that name out of
# the rule and widen adds its characters to the follower class (the
# negative proofs); then only this line runs, with reader (b) alone, so the
# proofs work on every interpreter. -B: no tools/__pycache__.
legacyref_reading() {
  python3 -I -B - "$1" "${2:-}" "${3:-}" <<'PY'
import html
import html.entities
import importlib.util
import platform
import re
import string
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop, widen = sys.argv[2] or None, sys.argv[3]
proof = drop is not None or bool(widen)
members = frozenset(sitecheck.LEGACY_REFERENCES) - {drop}
if proof:
    # The rule with drop left out and widen added, built as sitecheck
    # builds LEGACY_REFERENCE.
    sitecheck.LEGACY_REFERENCE = re.compile(
        "&(" + "|".join(sorted(members, key=lambda name: (-len(name), name)))
        + ")(?=[A-Za-z0-9=" + re.escape(widen) + "])")

FOLLOWS = frozenset(string.ascii_letters + string.digits + "=")
if not proof:
    def hits(text):
        return sitecheck.legacy_reference_hits(text)

    bad = []
    neighbours = [*"@[`{/:;>_-", " ", "", "é", " ", "Ａ", "１", "#", "&"]
    for name in sorted(members):
        for follower in "AZaz09=":
            got = hits(f"a&{name}{follower}b")
            if got != [(name, f"&{name}{follower}")]:
                bad.append(f"&{name}{follower} gave {got!r:.60}")
        for follower in neighbours:
            text = f"a&{name}{follower}" + ("b" if follower else "")
            if hits(text):
                bad.append(f"{ascii(text)} gave {hits(text)!r:.60}")
        if hits(f"a&{name[:-1]}xb"):
            bad.append(f"&{name[:-1]}x gave a hit")
        swapped = name.swapcase()
        got = [hit[0] for hit in hits(f"a&{swapped}xb")]
        if got != ([swapped] if swapped in members else []):
            bad.append(f"&{swapped}x gave {got!r:.60}")
    for follower in sorted(FOLLOWS):
        if [hit[0] for hit in hits(f"a&not{follower}b")] != ["not"]:
            bad.append(f"&not{follower} gave no hit on not")
    prefixes = sorted(f"{a} of {b}" for a in members for b in members
                      if a != b and b.startswith(a))
    bad += [f"{pair} is a prefix" for pair in prefixes]
    if bad or not members:
        print(f"FAIL site-legacyref/members: {len(bad)} form(s) read wrong"
              f"{'' if members else ', LEGACY_REFERENCES is empty'}: {'; '.join(bad[:5])}")
    else:
        print(f"ok   site-legacyref/members ({len(members)} names with 7 followers each, "
              f"{len(FOLLOWS)} followers on &not, the neighbours, truncations and case forms "
              "without a hit)")

table = html.entities.html5
longest_name = max(map(len, table))
legacy = sorted(name for name in table if not name.endswith(";"))
extending = frozenset(
    name for name in table if name.endswith(";")
    and any(name.startswith(short) and name[len(short)] in string.ascii_letters + string.digits
            for short in legacy if len(name) > len(short) + 1))


def longest(value, at):
    """The longest name of the table that follows the '&' at value[at]."""
    for end in range(min(len(value), at + 1 + longest_name), at + 1, -1):
        if value[at + 1:end] in table:
            return value[at + 1:end]
    return None


def html_reading(value, attribute):
    """What HTML's named character reference rule gives for value."""
    out, at = [], 0
    while at < len(value):
        if value[at] != "&":
            out.append(value[at])
            at += 1
            continue
        name = longest(value, at)
        if name is None:
            out.append("&")
            at += 1
            continue
        after = value[at + 1 + len(name):at + 2 + len(name)]
        if attribute and not name.endswith(";") and after and after in FOLLOWS:
            out.append("&" + name)
        else:
            out.append(table[name])
        at += 1 + len(name)
    return "".join(out)


followers = ([chr(code) for code in range(0x20, 0x7F) if chr(code) not in "&#\"'<>"]
             + ["", "é", " ", "Ａ", "１", "&", "#", ">", "<"])
values = [form for name in legacy for follower in followers
          for form in (f"&{name}{follower}", f"x&{name}{follower}y")]
values += [f"&{name}{follower}" for name in sorted(table) for follower in ("x", "=", " ", "")]
unquoted = [value for value in values
            if not re.search("[\\s\"'=<>` ]", value) and not value.endswith("/")]
in_text = [value for value in values if "<" not in value]
contexts = (("double-quoted", values, '<i title="{}">', True),
            ("single-quoted", values, "<i title='{}'>", True),
            ("unquoted", unquoted, "<i title={} >", True),
            ("text", in_text, "<i>{}</i>", False))
attribute_model = {value: html_reading(value, True) for value in values}
text_model = {value: html_reading(value, False) for value in in_text}
refused = {value for value in values if sitecheck.legacy_reference_hits(value)}
outside = [] if proof else sorted(set(legacy) - set(sitecheck.LEGACY_REFERENCES))
missing = sorted(set(sitecheck.LEGACY_REFERENCES) - set(legacy))
structure, wrong_a, wrong_b, inexact = [], [], [], []
count_refused = count_a = count_b = 0
for where, items, form, attribute in contexts:
    model = attribute_model if attribute else text_model
    if not proof:
        page = sitecheck.parse_page("".join(form.format(value) for value in items))
        readings = ([attrs.get("title") for tag, attrs in page.elements if tag == "i"]
                    if attribute else page.text)
        if len(readings) != len(items):
            structure.append(f"{len(readings)} readings of {len(items)} {where} values")
            readings = []
        for value, reading in zip(items, readings):
            if reading != model[value]:
                if value not in refused:
                    wrong_a.append((where, value))
                elif attribute:
                    count_a += 1
    if not attribute:
        continue
    for value in items:
        reading = html.unescape(value)
        if value in refused:
            count_refused += 1
            if reading != model[value]:
                count_b += 1
                continue
            for name, spelling in sitecheck.legacy_reference_hits(value):
                match = longest(value, value.find(spelling))
                if match not in extending or not match.startswith(name):
                    inexact.append((where, value))
                    break
        elif reading != model[value]:
            wrong_b.append((where, value))


def first(found):
    return f"(first: {found[0][0]} {ascii(found[0][1])})"


parts = structure[:]
if outside:
    parts.append(f"the table holds the legacy name(s) {', '.join('&' + n for n in outside)} "
                 "outside LEGACY_REFERENCES")
if wrong_a:
    parts.append(f"html.parser reads {len(wrong_a)} value(s) the rule does not refuse unlike "
                 f"HTML {first(wrong_a)}")
if wrong_b:
    parts.append(f"the pre-3.14 reading reads {len(wrong_b)} value(s) the rule does not refuse "
                 f"unlike HTML {first(wrong_b)}")
if inexact:
    parts.append(f"the pre-3.14 reading reads {len(inexact)} refused value(s) as HTML that hold "
                 f"no extending ';' name {first(inexact)}")
if parts:
    print(f"FAIL site-legacyref/reading: {'; '.join(parts)}")
else:
    print(f"ok   site-legacyref/reading (Python {platform.python_version()}: {len(values)} values "
          f"in two quoted contexts, {len(unquoted)} unquoted, {len(in_text)} in text; "
          + ("html.parser not read (negative proof)" if proof else
             f"html.parser reads {count_a} of the {count_refused} refused values unlike HTML "
             "and every other value as HTML")
          + f"; the pre-3.14 reading reads {count_b} of {count_refused} unlike HTML, every "
          f"refused value it reads as HTML is one of the {len(extending)} extending ';' names, "
          "every other value as HTML"
          + (f"; {len(missing)} member(s) not in this table, still refused" if missing else "")
          + ")")
PY
}

# intake_coverage <sitecheck.py> <render table> <site table> [drop] (M5b
# PR 3): the rows of tests/fixtures/render/intake-cases.tsv and
# tests/fixtures/site/intake-cases.tsv cover every member of the sets render
# rule 18 and site rule (a) read, taken from the code: per channel of
# INTAKE_FIELDS each field missing, duplicated, renamed, of another type and
# with another autocomplete, a required field without required and an
# optional one with it, a capped field at cap - 1, cap + 1 and without
# maxlength, and the label and hint of each visible field; per MIME type of
# INTAKE_IMAGE_TYPES an accept without it; per field without autocomplete a
# row that adds autocomplete=off (fix round 1; every kind since
# Replikanti/interviewscam#42 item 3) and per field with one a row that
# drops it (item 4), plus the two literal scam_alias rename rows; for rule
# (f) (item 2) per field outside INTAKE_AUTOCOMPLETE_OFF a row that adds
# off, per name in it off removed, on and the field missing, per page of
# INTAKE_FORM_PAGES an off on the form, per tag of INTAKE_AUTOCOMPLETE_TAGS
# a new control with off and per character of ASCII_WHITESPACE an off padded
# with it; per page of INTAKE_UNLISTED a row that lists it in the sitemap,
# and per element name of INTAKE_SITEMAP_TREE one misplaced and one with an
# attribute (item 1); per result id of
# INTAKE_RESULT_IDS the section missing, doubled, its id elsewhere and its
# heading and text reworded; per member of INTAKE_REFERRER_TAGS and per
# channel a referrerpolicy row; per channel the page and its form missing;
# per member of URL_ATTRS a row that names the intake host in it, per
# member of SPECIAL_HOST_SCHEMES one that names it after that scheme with no
# slash (Replikanti/interviewscam#60), and per member of FORM_ATTRS one
# that leaves the origin; per page of
# INTAKE_FORM_PAGES the CSP without the intake origin; per member of
# CSP_DIRECTIVES but form-action the intake origin in that directive. A row name the table
# lacks fails the line render-intake/coverage or site-intake/coverage. With
# drop, that row is left out of the tables first, so the line must fail
# (the negative proof). -B: no tools/__pycache__.
intake_coverage() {
  python3 -I -B - "$1" "$2" "$3" "${4:-}" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop = sys.argv[4]


def names(path):
    return {line.split("\t", 1)[0] for line in Path(path).read_text(encoding="utf-8").splitlines()
            if line and not line.startswith("#")} - {drop}


render, site = names(sys.argv[2]), names(sys.argv[3])
want = set()
mimes = list(dict.fromkeys(mime for mime, _, _ in sitecheck.INTAKE_IMAGE_TYPES))
for channel, fields in sitecheck.INTAKE_FIELDS.items():
    want |= {f"a-{channel}-page-missing", f"a-{channel}-form-missing"}
    want |= {f"c-{channel}-referrerpolicy-{tag}" for tag in sitecheck.INTAKE_REFERRER_TAGS}
    for field in fields:
        name, kind = field["name"], field["type"]
        stem = f"b-{channel}-{name}"
        want |= {f"{stem}-{case}" for case in ("missing", "duplicated", "renamed", "type",
                                               "autocomplete")}
        if kind not in ("hidden", "honeypot", "checkbox"):
            want.add(f"{stem}-required")
        if field["cap"] is not None:
            want |= {f"{stem}-maxlength-{case}" for case in ("below", "above", "absent")}
        if kind not in ("hidden", "honeypot"):
            want |= {f"{stem}-{case}" for case in ("label-for", "no-label", "hint-reworded",
                                                   "label-reworded")}
        # Replikanti/interviewscam#42 items 3 and 4: no kind filter, so every
        # field without autocomplete has a row that adds off, and every field
        # with one a row that drops it.
        if field["autocomplete"] is None:
            want.add(f"{stem}-autocomplete-off")
        else:
            want.add(f"{stem}-autocomplete-absent")
        if kind == "file":
            want |= {f"b-{channel}-files-accept-without-{mime.split('/')[1]}" for mime in mimes}
# Literal rows: a later rename of scam_alias breaks their find strings
# instead of dropping them from this set.
want |= {"b-report-scam_alias-old-name", "b-report-scam_alias-old-label"}
# Rule 18 (f): every field outside INTAKE_AUTOCOMPLETE_OFF with off added,
# every name in it with off removed, on and the field missing, the form per
# page, a new control per tag and each ASCII whitespace padding of off.
for channel, fields in sitecheck.INTAKE_FIELDS.items():
    off = sitecheck.INTAKE_AUTOCOMPLETE_OFF[channel]
    want |= {f"f-{channel}-{field['name']}-off-added" for field in fields
             if field["name"] not in off}
    for name in off:
        want |= {f"f-{channel}-{name}-{case}" for case in ("off-removed", "off-on", "off-missing",
                                                           "outside-form")}
# Rule 18 (f)'s form owner (fix round 1 of Replikanti/interviewscam-site#22,
# review 1): the coordinated rename with a decoy, another form, and each
# branch of intake_form_owner, as literal rows.
want |= {"f-report-scam_alias-renamed-with-decoy", "f-report-scam_alias-other-form",
         "f-report-website-form-attr-elsewhere", "f-report-website-form-attr-empty",
         "f-report-website-form-attr-not-a-form", "f-report-website-form-attr-id-shadowed",
         "f-report-website-form-attr-intake", "f-report-website-in-template"}
want |= {f"f-{channel}-form-off" for channel in sitecheck.INTAKE_FORM_PAGES.values()}
want |= {f"f-report-{tag}-extra-off" for tag in sitecheck.INTAKE_AUTOCOMPLETE_TAGS}
want |= {f"f-report-details-off-space-{ord(c):04x}" for c in sitecheck.ASCII_WHITESPACE}
want |= {f"d-{path.strip('/')}-in-sitemap" for path in sitecheck.INTAKE_UNLISTED}
# Rule 18 (d)'s sitemap shape: every element name of INTAKE_SITEMAP_TREE
# misplaced and with an attribute, from one loop.
for name in {child for children in sitecheck.INTAKE_SITEMAP_TREE.values() for child in children}:
    want |= {f"d-sitemap-{name}-{case}" for case in ("misplaced", "attribute")}
for rid in sitecheck.INTAKE_RESULT_IDS:
    want |= {f"d-{rid}-{case}" for case in ("missing", "doubled", "id-elsewhere",
                                            "heading-reworded", "text-reworded")}
missing = sorted(want - render)
if missing:
    print(f"FAIL render-intake/coverage: {len(missing)} member(s) without a row: "
          + ", ".join(missing[:20]))
else:
    print(f"ok   render-intake/coverage ({len(want)} member rows)")
want = {f"fail-intake-host-in-{attr.replace(':', '-')}" for attr in sitecheck.URL_ATTRS}
want |= {f"fail-intake-host-slashless-{s}" for s in sitecheck.SPECIAL_HOST_SCHEMES}
want |= {f"fail-{tag}-{'action' if attr == 'action' else 'formaction'}-intake"
         + ("-slash" if tag == "form" else "") for tag, attr in sitecheck.FORM_ATTRS}
want |= {"fail-csp-form-action-missing-intake"
         + ("" if channel == "report" else f"-{channel}")
         for channel in sitecheck.INTAKE_FORM_PAGES.values()}
want |= {f"csp-intake/{directive}" for directive in sitecheck.CSP_DIRECTIVES - {"form-action"}}
missing = sorted(want - site)
if missing:
    print(f"FAIL site-intake/coverage: {len(missing)} member(s) without a row: "
          + ", ".join(missing))
else:
    print(f"ok   site-intake/coverage ({len(want)} member rows)")
PY
}

# bidi_coverage <sitecheck.py> <cases table> <label> [drop]
# (Replikanti/interviewscam#28): the table has a row member-<XXXX> for
# every code point of BIDI_CONTROLS and of ZERO_WIDTH_CONTROLS
# (Replikanti/interviewscam#93), taken from the code, so a member left
# without a row fails <label>/coverage. The 120 members of DRAWN_CONTROLS
# need no row each (Replikanti/interviewscam#108): confusables/drawn-control-*
# runs every one in process, and the table holds one row per class. With drop, that row is left out of
# the table first, so the line must fail (the negative proof). -B: no
# tools/__pycache__.
bidi_coverage() {
  python3 -I -B - "$1" "$2" "$3" "${4:-}" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
label, drop = sys.argv[3], sys.argv[4]
names = {line.split("\t", 1)[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")} - {drop}
want = {f"member-{cp:04X}" for cp in (*sitecheck.BIDI_CONTROLS, *sitecheck.ZERO_WIDTH_CONTROLS)}
missing = sorted(want - names)
if missing:
    print(f"FAIL {label}/coverage: {len(missing)} member(s) without a row: " + ", ".join(missing))
else:
    print(f"ok   {label}/coverage ({len(want)} member rows)")
PY
}

# feed_coverage <sitecheck.py> <feed cases table> [drop]
# (Replikanti/interviewscam#60): tests/fixtures/render/feed-cases.tsv has a
# row page-second-cc-link-slashless-<scheme> for every member of
# SPECIAL_HOST_SCHEMES and a row page-link-after-nested-<tag> for every
# member of SECTION_END_TAGS, both sets taken from the code; a member left
# without a row, or an empty set, fails render-feed/coverage. With drop,
# that row is left out of the table first, so the line must fail (the
# negative proof). -B: no tools/__pycache__.
feed_coverage() {
  python3 -I -B - "$1" "$2" "${3:-}" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop = sys.argv[3]
names = {line.split("\t", 1)[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")} - {drop}
want = {f"page-second-cc-link-slashless-{s}" for s in sitecheck.SPECIAL_HOST_SCHEMES}
want |= {f"page-link-after-nested-{tag}" for tag in sitecheck.SECTION_END_TAGS}
missing = sorted(want - names)
if not sitecheck.SPECIAL_HOST_SCHEMES or not sitecheck.SECTION_END_TAGS:
    print("FAIL render-feed/coverage: SPECIAL_HOST_SCHEMES or SECTION_END_TAGS is empty")
elif missing:
    print(f"FAIL render-feed/coverage: {len(missing)} member(s) without a row: " + ", ".join(missing))
else:
    print(f"ok   render-feed/coverage ({len(want)} member rows)")
PY
}

# href_coverage <sitecheck.py> <href cases table> [drop]
# (Replikanti/interviewscam#50): tests/fixtures/render/href-cases.tsv has a
# row target-<tag>-<attr> for every pair of NAV_TARGET_ATTRS and a row
# lookup-host-<host> for every member of LOOKUP_SERVICE_HOSTS, both sets
# taken from the code; a member left without a row, or an empty set, fails
# render-href/coverage. With drop, that row is left out of the table first,
# so the line must fail (the negative proof). -B: no tools/__pycache__.
href_coverage() {
  python3 -I -B - "$1" "$2" "${3:-}" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
drop = sys.argv[3]
names = {line.split("\t", 1)[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")} - {drop}
pairs = {f"target-{tag}-{attr}" for tag, attrs in sitecheck.NAV_TARGET_ATTRS.items() for attr in attrs}
hosts = {f"lookup-host-{host}" for host in sitecheck.LOOKUP_SERVICE_HOSTS}
missing = sorted((pairs | hosts) - names)
if not pairs or not hosts:
    print("FAIL render-href/coverage: NAV_TARGET_ATTRS or LOOKUP_SERVICE_HOSTS is empty")
elif missing:
    print(f"FAIL render-href/coverage: {len(missing)} member(s) without a row: " + ", ".join(missing))
else:
    print(f"ok   render-href/coverage ({len(pairs | hosts)} member rows)")
PY
}

# href_url_parsers <tools dir> (Replikanti/interviewscam#50): every use of
# the URL-reading functions of urllib.parse in the *.py files of that
# directory, per enclosing function, equals the closed table below, and no
# file imports names from urllib or urllib.parse. The reason: these
# functions do not read a URL as a browser does and their answer changes
# between Python versions, so a new use is decided here, with its reader in
# the table of the pull request that adds it, never by accident. A use is
# any name or attribute with one of the nine names, whatever it hangs on.
href_url_parsers() {
  python3 -I -B - "$1" <<'PY'
import ast
import collections
import sys
from pathlib import Path

PARSERS = {"urljoin", "urlsplit", "urlparse", "urldefrag", "unquote", "unquote_plus",
           "unquote_to_bytes", "parse_qs", "parse_qsl"}
WANT = {
    ("intake.py", "Api.call", "urlsplit"): 1,
    ("intake.py", "live_post", "urlsplit"): 1,
    ("sitecheck.py", "<module>", "urlsplit"): 1,  # OWN_HOST
    ("sitecheck.py", "percent_decode", "unquote"): 1,
    ("sitecheck.py", "cmd_site", "unquote"): 4,
    ("sitecheck.py", "page_value_texts", "unquote"): 1,
    ("sitecheck.py", "percent_decodings", "unquote"): 1,
    ("sitecheck.py", "oracle_index", "urlsplit"): 1,
    ("sitecheck.py", "search_case.feed_requested", "urlsplit"): 1,
    ("sitecheck.py", "url_origin", "urlsplit"): 1,
    ("sitecheck.py", "cmd_lighthouse", "urlsplit"): 1,
}
uses, problems = collections.Counter(), []


def read(name, item, where):
    if isinstance(item, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
        where = (*where, item.name)
    if isinstance(item, ast.ImportFrom) and (item.module or "").split(".")[0] == "urllib":
        problems.append(f"{name} imports names from {item.module}")
    used = item.attr if isinstance(item, ast.Attribute) else getattr(item, "id", None)
    if used in PARSERS:
        uses[(name, ".".join(where) or "<module>", used)] += 1
    for child in ast.iter_child_nodes(item):
        read(name, child, where)


files = sorted(Path(sys.argv[1]).glob("*.py"))
for path in files:
    read(path.name, ast.parse(path.read_text(encoding="utf-8")), ())
for key in sorted(uses.keys() | WANT.keys()):
    if uses[key] != WANT.get(key, 0):
        problems.append(f"{key[0]} {key[1]}: {uses[key]} use(s) of {key[2]}, "
                        f"the table has {WANT.get(key, 0)}")
if problems or not files:
    print("FAIL render-href/url-parsers: " + ("; ".join(problems) or "no file read"))
else:
    print(f"ok   render-href/url-parsers ({len(files)} files, {len(WANT)} entries, "
          f"{sum(WANT.values())} uses)")
PY
}

# confusables_runner <sitecheck.py> <render base case> <schema dir>
# (Replikanti/interviewscam#28, ADR-0004 Numbers): the vendored
# confusables data and the look-alike readings, through importlib, from
# another working directory. The real file loads with its pins (version,
# 6712 entries, first source U+05AD and last U+2FD5, so neither end line is
# lost); every loader branch is a
# UsageError, each on a copy with its own SHA-256 so the branch itself is
# reached (one byte changed, a missing, empty or non-UTF-8 file, the version
# line changed or doubled, a source twice, a two-code-point source, a line
# with two fields, an empty target, another type, a code point outside
# Unicode, one entry less); the real command exits 2 with one ERROR line and
# no traceback on a changed byte and a missing file; CAPITAL_L equals the
# capitals the table maps to "l"; the marks are dropped before the first
# case fold even with a table that does not map U+0345; the skeleton loop
# settles in exactly SKELETON_ROUNDS rounds and a chain one longer is a
# UsageError; R1 and R2
# are idempotent, marks kept and dropped, on every source and target code
# point of the table; no target holds rule 4's span markers; and the
# guard's pin gives exactly its findings on built roots. -B: no
# tools/__pycache__.
confusables_runner() {
  python3 -I -B - "$1" "$2" "$3" <<'PY'
import contextlib
import functools
import gc
import hashlib
import importlib.util
import io
import itertools
import json
import os
import random
import re
import signal
import statistics
import sys
import tempfile
import time
import traceback
import types
import unicodedata
import urllib.parse
import xml.etree.ElementTree
from pathlib import Path

# From another working directory: the data path comes from sitecheck.py's
# own location (CONFUSABLES_PATH), as records mode and the shards need.
base, schema_dir = Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve()
script = Path(sys.argv[1]).resolve()
os.chdir(tempfile.gettempdir())
spec = importlib.util.spec_from_file_location("sitecheck", script)
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
REAL = sc.CONFUSABLES_PATH
real_bytes = REAL.read_bytes()
REAL_PIN = (sc.CONFUSABLES_SHA256, sc.CONFUSABLES_VERSION, sc.CONFUSABLES_ENTRIES)


def row(name, ok, detail=""):
    print(f"{'ok  ' if ok else 'FAIL'} confusables/{name}" + (f": {detail}" if detail and not ok else (f" ({detail})" if detail else "")))


def reset(tables=None):
    sc._CONFUSABLES = tables
    sc.skeleton_fold.cache_clear()
    sc.sentence_folds.cache_clear()
    sc.case_apart.cache_clear()


try:
    table = sc.load_confusables(REAL, *REAL_PIN)
    keys = list(table)
    row("real-file", len(table) == 6712 and keys[0] == 0x05AD and keys[-1] == 0x2FD5
        and sc.CONFUSABLES_VERSION == "18.0.0" and REAL == script.parent / "unicode/confusables.txt",
        f"{len(table)} entries, first U+{keys[0]:04X}, last U+{keys[-1]:04X}")
except Exception as exc:
    row("real-file", False, repr(exc))
    sys.exit(0)

text = real_bytes.decode("utf-8")
first = "05AD ;\t0596 ;\tMA"
assert text.count(first) == 1
lines = text.split("\n")
data_at = next(i for i, line in enumerate(lines) if line.startswith(first))
loader = {
    # name: (bytes, own SHA-256, text the UsageError names)
    "changed-byte": (real_bytes.replace(b"05AD ;\t0596", b"05AD ;\t0597", 1), False, "has the SHA-256"),
    "missing-file": (None, False, "cannot read the confusables data"),
    "empty-file": (b"", True, "carries the version line(s) []"),
    "not-utf8": (real_bytes + b"\xff", True, "is not UTF-8"),
    "version-line": (text.replace("# Version: 18.0.0", "# Version: 17.0.0", 1).encode(), True,
                     "carries the version line(s) ['17.0.0']"),
    "version-twice": (text.replace("# Version: 18.0.0", "# Version: 18.0.0\n# Version: 18.0.0", 1).encode(),
                      True, "carries the version line(s) ['18.0.0', '18.0.0']"),
    "source-twice": ("\n".join(lines[:data_at + 1] + [lines[data_at]] + lines[data_at + 1:]).encode(), True,
                     "the source U+05AD is listed twice"),
    "two-code-point-source": (text.replace(first, "05AD 05AE ;\t0596 ;\tMA", 1).encode(), True,
                              "not a data line"),
    "two-fields": (text.replace(first, "05AD ;\t0596", 1).encode(), True, "not a data line"),
    "empty-target": (text.replace(first, "05AD ;\t ;\tMA", 1).encode(), True, "not a data line"),
    "other-type": (text.replace(first, "05AD ;\t0596 ;\tSL", 1).encode(), True, "not a data line"),
    "outside-unicode": (text.replace(first, "110000 ;\t0596 ;\tMA", 1).encode(), True,
                        "a code point outside Unicode"),
    "count-off-by-one": ("\n".join(lines[:data_at] + lines[data_at + 1:]).encode(), True,
                         "holds 6711 entries, not 6712"),
}
with tempfile.TemporaryDirectory() as tmp:
    for name, (data, own, want) in loader.items():
        path = Path(tmp) / name / "confusables.txt"
        path.parent.mkdir()
        if data is not None:
            path.write_bytes(data)
        sha = hashlib.sha256(data).hexdigest() if own else REAL_PIN[0]
        try:
            sc.load_confusables(path, sha, *REAL_PIN[1:])
            row(f"loader-{name}", False, "loaded without a UsageError")
        except sc.UsageError as exc:
            row(f"loader-{name}", want in str(exc), f"{exc}"[:160])
        except Exception:
            row(f"loader-{name}", False, "not a UsageError: " + traceback.format_exc().splitlines()[-1])
    # The real command: exit 2, one ERROR line, no traceback.
    argv = ["render", "--records", str(base), "--schemas", str(schema_dir), "--no-intake",
            str(base / "public")]
    for name in ("changed-byte", "missing-file"):
        sc.CONFUSABLES_PATH = Path(tmp) / name / "confusables.txt"
        reset()
        out, err = io.StringIO(), io.StringIO()
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                rc = sc.main(argv)
            row(f"exit-2-{name}", rc == 2 and "sitecheck: ERROR: " in err.getvalue()
                and "Traceback" not in out.getvalue() + err.getvalue(),
                f"exit {rc}, stderr {err.getvalue().strip()[:160]!r}")
        except BaseException:
            row(f"exit-2-{name}", False, "raised: " + traceback.format_exc().splitlines()[-1])
    sc.CONFUSABLES_PATH = REAL
    reset()

r1, r2 = sc.confusable_tables()
derived = sorted(cp for cp, proto in r1.items() if proto == "l" and chr(cp) != chr(cp).casefold())
row("capital-l-set", sorted(sc.CAPITAL_L) == derived and len(sc.CAPITAL_L) == 10,
    "CAPITAL_L " + " ".join(f"U+{cp:04X}" for cp in sorted(sc.CAPITAL_L)) + " vs the table's "
    + " ".join(f"U+{cp:04X}" for cp in derived))
lower = {cp: unicodedata.normalize("NFD", chr(cp).casefold()).translate(r1) for cp in sc.CAPITAL_L}
row("capital-l-reads-lower", all(r2[cp] == lower[cp] for cp in sc.CAPITAL_L)
    and r2[0x49] == "i" and r2[0x0399] == "i" and {cp: p for cp, p in r2.items() if cp not in lower}
    == {cp: p for cp, p in r1.items() if cp not in lower},
    "R2 reads each CAPITAL_L member as the prototype of its case fold, I and Greek Iota as i, "
    "and every other entry as R1")

saved = sc.CAPITAL_L
sc.CAPITAL_L = saved + (0x41,)
reset()
try:
    sc.confusable_tables()
    row("capital-l-guard", False, "a CAPITAL_L member whose prototype is not l loaded")
except sc.UsageError as exc:
    row("capital-l-guard", "U+0041" in str(exc), str(exc)[:160])
sc.CAPITAL_L = saved
reset()

# Marks dropped before the first case fold, whatever the table holds: with
# an empty test table, U+0345 (the one mark the case fold turns into a
# letter, an iota) after "a" must fold to "a". The real table maps U+0345
# to U+0328, another mark, so only a test table reaches this drop.
reset(({}, {}))
got = sc.sentence_folds("a\u0345")
row("marks-before-casefold", got[1:] == ("a",) * 6,
    f"every skeleton reading of a + U+0345 with an empty table: {got[1:]!r}")
reset()

# Invisibles dropped inside the loop, whatever the table holds
# (Replikanti/interviewscam#47 fix round 1): a test table whose target
# holds U+200B after a letter must fold to the letter alone, with marks
# read and without. The real table has no target with an invisible and no
# case fold or normalization makes one, so only a test table reaches this
# drop.
reset(({ord("a"): "b​"}, {ord("a"): "b​"}))
got = [sc._skeleton("a", capital_i, marks) for capital_i in (False, True)
       for marks in (False, True)]
row("invisible-after-table", got == ["b"] * 4,
    f"a with a table a -> b + U+200B, R1 and R2, marks off and on: {got!r}")
reset()

# SKELETON_ROUNDS, inclusive, against the number of ADR-0004 Numbers (4,
# written here, not read from the module): a chain that changes in 3 loop
# rounds and settles in the 4th passes; one more step fails.
letters = "abcdefg"
n = 4


def chain(steps):
    t = {ord(letters[i]): letters[i + 1] for i in range(steps)}
    return t, t


reset(chain(n))
try:
    got = sc._skeleton("a", False, False)
    row("rounds-cap-inclusive", got == letters[n] and sc.SKELETON_ROUNDS == n,
        f"{n} table steps settle on {got!r}, SKELETON_ROUNDS {sc.SKELETON_ROUNDS}")
except sc.UsageError as exc:
    row("rounds-cap-inclusive", False, f"a chain of {n} steps raised: {exc}")
reset(chain(n + 1))
try:
    got = sc._skeleton("a", False, False)
    row("rounds-cap", False, f"a chain of {n + 1} steps gave {got!r}, not a UsageError")
except sc.UsageError as exc:
    row("rounds-cap", "still changes after SKELETON_ROUNDS" in str(exc), str(exc)[:160])
cycle = {ord("a"): "b", ord("b"): "a"}
reset((cycle, cycle))
try:
    sc.sentence_folds("a")
    row("rounds-cycle", False, "a two-letter cycle settled")
except sc.UsageError as exc:
    row("rounds-cycle", "still changes after SKELETON_ROUNDS" in str(exc), str(exc)[:160])
reset()

# Idempotence over every code point the table names (sources and targets).
points = sorted(set(r1) | {ord(ch) for proto in r1.values() for ch in proto})
bad = []
for cp in points:
    ch = chr(cp)
    for capital_i in (False, True):
        for marks in (False, True):
            once = sc._skeleton(ch, capital_i, marks)
            if sc._skeleton(once, capital_i, marks) != once:
                bad.append(f"U+{cp:04X} capital_i={capital_i} marks={marks}")
row("idempotent", not bad, f"{len(points)} code points x 4 readings, unicodedata "
    f"{unicodedata.unidata_version}; not idempotent: {bad[:8]}" if bad else
    f"{len(points)} code points x 4 readings, unicodedata {unicodedata.unidata_version}")
markers = {sc.SPAN_OPEN, sc.SPAN_CLOSE}
row("no-span-marker-target", not any(m in proto for proto in r1.values() for m in markers)
    and not (set(map(ord, markers)) & set(r1)),
    "no table source or target holds U+E000 or U+E001")

# The visual-order reading (fix round 1, review finding 1): bidi_resolve
# against every line of the vendored conformance subset (levels and order),
# each bidi loader branch, and visual_order on its paragraph and fast paths.
classes, brackets, _ = sc.bidi_tables()
tests = sc.load_bidi_test(sc.BIDI_TEST_PATH, sc.BIDI_TEST_SHA256, "18.0.0", 45807)
bad = [cps for cps, levels, order in tests if sc.bidi_resolve(cps, classes, brackets) != (levels, order)]
row("bidi-conformance", len(tests) == 45807 and not bad,
    f"{len(tests)} lines of BidiCharacterTest-18.0.0, LTR, no explicit formatting character; "
    f"{len(bad)} differ" + (f", first {' '.join(f'{c:04X}' for c in bad[0])}" if bad else ""))
# Rules the conformance subset does not reach in a left-to-right paragraph
# (implementer sweep round 5), each with its levels derived from UAX #9 by
# hand: W1 (a mark after a right-to-left letter is R, so it sits at level
# 1, not 0 as a neutral before L would), W5 (a terminator after a digit is
# EN, level 2, not a neutral at 0), L1 (a segment separator and the
# whitespace before it go back to level 0, not 1 between two R), and the
# bracket pairs at depth 63, the most the stack of BD16 holds (the closing brackets
# between R and L resolve to R by N0 c, level 1, not to L by N2), and at
# depth 64, one past it (BD16 stops at the 64th opener before any closer, so
# no pair forms: the openers between two R are R by N1, the closers before
# the final L are L by N2, level 0; fix round 2, delta review finding 2).
hand = {
    "w1": ([0x61, 0x20, 0x05D0, 0x0591, 0x20, 0x62], [0, 0, 1, 1, 0, 0]),
    "w5": ([0x05D0, 0x31, 0x25], [1, 2, 2]),
    "l1": ([0x05D0, 0x20, 0x09, 0x05D1], [1, 0, 0, 1]),
    "bracket-depth-63": ([0x05D0] + [0x28] * 63 + [0x05D1] + [0x29] * 63 + [0x63], [1] * 128 + [0]),
    "bracket-depth-64": ([0x05D0] + [0x28] * 64 + [0x05D1] + [0x29] * 64 + [0x63],
                         [1] * 66 + [0] * 65),
}
for name, (cps, want) in hand.items():
    got = sc.bidi_resolve(cps, classes, brackets)[0]
    row(f"bidi-rule-{name}", got == want, f"levels {got[:8]}... want {want[:8]}...")
row("bidi-classes", classes[0x05D0] == sc.BIDI_CLASSES.index("R")
    and classes[0x0627] == sc.BIDI_CLASSES.index("AL") and classes[0x0661] == sc.BIDI_CLASSES.index("AN")
    and classes[0x05FF] == sc.BIDI_CLASSES.index("R") and classes[0x20CF] == sc.BIDI_CLASSES.index("ET")
    and classes[0x0041] == sc.BIDI_CLASSES.index("L") and len(brackets) == 130,
    "Hebrew R, Arabic AL and AN, the R default of an unassigned Hebrew code point, the ET "
    "default of U+20CF, Latin L, 130 brackets")
bidi_files = {
    "classes": (sc.BIDI_CLASS_PATH, sc.load_bidi_classes, sc.BIDI_CLASS_ENTRIES),
    "brackets": (sc.BIDI_BRACKETS_PATH, sc.load_bidi_brackets, sc.BIDI_BRACKETS_ENTRIES),
    "test": (sc.BIDI_TEST_PATH, sc.load_bidi_test, sc.BIDI_TEST_ROWS),
}
with tempfile.TemporaryDirectory() as tmp:
    for kind, (path, load, count) in bidi_files.items():
        real = path.read_bytes()
        text = real.decode("utf-8")
        lines = text.split("\n")
        data_at = next(i for i, line in enumerate(lines) if line and not line.startswith("#"))
        variants = {
            "changed-byte": (real[:-2] + b"\n\n", False, "has the SHA-256"),
            "header": (text.replace("18.0.0", "17.0.0", 1).encode(), True, "does not start with"),
            "line-form": ("\n".join(lines[:data_at] + ["x" + lines[data_at]] + lines[data_at + 1:]).encode(),
                          True, ":" + str(data_at + 1) + ": not"),
            "count": ("\n".join(lines[:data_at] + lines[data_at + 1:]).encode(), True, f"not {count}"),
        }
        if kind == "classes":
            variants["unknown-class"] = (text.replace("; L #", "; Q #", 1).encode(), True, "a known class")
            variants["missing-line"] = (text.replace("; Right_To_Left", "; Right_To_Lefty", 1).encode(),
                                        True, "not an @missing line")
        if kind == "brackets":
            variants["twice"] = ("\n".join(lines[:data_at + 1] + [lines[data_at]] + lines[data_at + 1:]).encode(),
                                 True, "listed twice")
        if kind == "test":
            variants["source-sha"] = (text.replace(sc.BIDI_TEST_SOURCE_SHA256, "0" * 64).encode(), True,
                                      "does not name the SHA-256 of its source")
        for name, (data, own, want) in variants.items():
            target = Path(tmp) / f"{kind}-{name}" / path.name
            target.parent.mkdir()
            target.write_bytes(data)
            sha = hashlib.sha256(data).hexdigest() if own else hashlib.sha256(real).hexdigest()
            try:
                load(target, sha, "18.0.0", count)
                row(f"bidi-loader-{kind}-{name}", False, "loaded without a UsageError")
            except sc.UsageError as exc:
                row(f"bidi-loader-{kind}-{name}", want in str(exc), str(exc)[:160])
            except Exception:
                row(f"bidi-loader-{kind}-{name}", False, "not a UsageError: "
                    + traceback.format_exc().splitlines()[-1])
row("visual-order", sc.visual_order("ab אב cd") == "ab בא cd"
    and sc.visual_order("אב\nגד") == "בא\nדג"
    and sc.visual_order("café x") == "café x" and sc.visual_order("a​b") == "a​b",
    "one reversed run, a paragraph separator kept in place, the stored order without R, AL or AN")
# The paragraphs of Element.bidi_text (fix rounds 2 and 3): every member of
# BIDI_BLOCK_TAGS, written out here and compared with the code, opens and
# closes a paragraph (a <br> and <hr> one each), an inline element none;
# every member of BIDI_PRESERVE_TAGS keeps its line feed and tab, other text
# collapses them to a space; and U+001C to U+001F and U+0085 reach the text
# as written (delta reviews 2 and 3, QA B4).
blocks = ("address article aside blockquote body caption dd details dialog div dl dt fieldset "
          "figcaption figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr html legend li main "
          "menu nav ol p pre search section summary table tbody td tfoot th thead tr ul").split()
preserve = ("listing", "plaintext", "pre", "textarea", "xmp")
P = sc.BIDI_PARAGRAPH


def bidi(body):
    return sc.parse_render_page(f"<!doctype html><html><body><main>{body}</main></body></html>").root.bidi_text()


row("bidi-block-tags", sorted(sc.BIDI_BLOCK_TAGS) == sorted(blocks) and len(blocks) == 46,
    f"{len(sc.BIDI_BLOCK_TAGS)} members, the written list {len(blocks)}")
opened = {"details": " open", "dialog": " open"}  # closed ones hide their text
bad = [t for t in blocks if bidi(f"a<{t}{opened.get(t, '')}>b</{t}>c" if t != "hr" else "a<hr>c")
       != (f"a{P}b{P}c" if t != "hr" else f"a{P}c")]
bad += [t for t in ("span", "b", "a", "code", "em") if bidi(f"a<{t}>b</{t}>c") != "abc"]
bad += ["br"] if bidi("a<br>c") != f"a{P}c" else []
row("bidi-block-paragraphs", not bad, f"every member a paragraph, br one, inline none; wrong: {bad}")
row("bidi-preserve-tags", sorted(sc.BIDI_PRESERVE_TAGS) == sorted(preserve),
    f"{sorted(sc.BIDI_PRESERVE_TAGS)}")
bad = [t for t in preserve if f"x\ny\tz" not in bidi(f"<{t}>x\ny\tz</{t}>")]
bad += ["p"] if bidi("<p>x\ny\tz\r\f w</p>") != "x y z w" else []
bad += ["controls"] if bidi("<p>a\x1cb\x1dc\x1ed\x1fe\x85f\u2029g</p>") != "a\x1cb\x1dc\x1ed\x1fe\x85f" + P + "g" else []
row("bidi-whitespace", not bad, f"pre keeps line feed and tab, p collapses CSS whitespace, controls kept; wrong: {bad}")

# skeleton_fold, the name reading PR 2 wires (QA B2): a Cyrillic look-alike,
# a modifier letter as a separator, and the visual order of an RTL run.
got = (sc.skeleton_fold("Аvery Exampleton"), sc.skeleton_fold("AveryˌExampleton"),
       sc.skeleton_fold("Avery Exampleסߠn", visual=True),
       sc.skeleton_fold("Avery Exampleסߠn"), sc.skeleton_fold("ΙVERY", True))
row("skeleton-fold", got == ("avery exarnpleton", "avery exarnpleton", "avery exarnpleton",
                             "avery exarnpleotn", "ivery"), f"got {got!r}")

# The persona-name readings (Replikanti/interviewscam#28 PR 2): the note
# each reading adds (none for R0, so an R0 message stays byte for byte),
# the token structure taken from R0 (the skeleton reads "m" as "rn": "Tim"
# stays a 3-letter token that does not join, "M." stays an initial that
# needs its period), a name that folds to nothing under a reading, the
# span markers through the drawn order, and the shared folds of
# reading_folds against name_fold.
notes = [sc.reading_note(r) for r in range(len(sc.NAME_READINGS))]
row("name-reading-notes", sc.NAME_READINGS == ("R0", "R1", "R2", "R3", "V1", "V2", "V3")
    and notes == [""] + [sc.LOOKALIKE_NOTE] * 3 + [sc.DRAWN_NOTE] * 3
    and sc.NAME_READING_FORMS == {1: (False, False, False), 2: (True, False, False),
                                  3: (False, True, False), 4: (False, False, True),
                                  5: (True, False, True), 6: (False, True, True)},
    f"{len(notes)} notes")
R = range(len(sc.NAME_READINGS))


def hits(name, text):
    return [r for r in R if sc.name_pattern(name, r).search(sc.name_fold(text, r))]


# V1 to V3 read only a text that draws in another order, so a
# left-to-right text hits under R0 to R3 at most.
STORED = [0, 1, 2, 3]
got = (hits("Tim Kim", "TimKim"), hits("Tim Kim", "Tim Kim"), hits("Tim Kim", "Tim-Kim"),
       hits("Avery Exampleton", "AveryExampleton"), hits("Li Kensington", "LiKensington"),
       hits("Li Kensington", "Li Kensington"))
row("name-pattern-join-min-letters", got == ([], STORED, STORED, STORED, [], STORED),
    f"got {got!r}")
got = (hits("M. Page", "m page"), hits("M. Page", "M. Page"), hits("M. Page", "m.page"),
       hits("M. Page", "rn page"), hits("M. Page", "rn. page"))
row("name-pattern-initial", got == ([], STORED, STORED, [], [1, 2, 3]), f"got {got!r}")
# The stroke reading R3 (fix round 1, review findings A2 and C): a stroke
# stands for "i", for "l" or for a separator, a written "l" or a dotted
# "i" keeps its letter, and a left-to-right text gives V1 to V3 nothing.
got = (hits("Ali", "all"), hits("Ali", "Of all things"), hits("Neil", "nell"),
       hits("Riley Placeholder", "R|ley Placeholder"), hits("Riley Placeholder", "RILEY PLACEHOLDER"),
       hits("Avery Exampleton", "Avery\u01c0Exampleton"), hits("Avery Exampleton", "Avery\u04c0Exampleton"),
       hits("Avery Exampleton", "AverylExampleton"), hits("Ali", "Al|"),
       hits("Riley Placeholder", "Ri\u0307ley Placeholder"), hits("Zo\u00eb", "Zoe"),
       sc.name_fold("Riley Placeh\u05d5\u05e1der", 4))
row("name-stroke-reading", got == ([], [], [], [3], [0, 2, 3], [3], [3], [], [3], [1, 2, 3],
                                    [1, 2, 3], "riley placeholder"), f"got {got!r}")
# Fix round 2 (delta review 1 to 3): the matcher of rules 4, 9 and 12
# (name_pattern) and R5's (r5_patterns) agree on every pair, a name and a
# text: no stroke as a name's outer boundary, a written "l" for a name's
# capital I at the start, inside a word and in a word of capitals, U+4E28
# and the strokes the table maps to it as a separator, digits of a number
# as digits, the accepted false positive "Ian" in "LAN", and a name with
# U+0130 (fix round 3: its case fold "i" + U+0307 no longer splits a token).
pairs = [("Ali", "all", False), ("Il", "ill", False), ("Il", "I'll say", False),
         ("Li", "Il", False), ("Ali", "ALL", False), ("Rene", "Irene", False),
         ("Van", "Ivan", False), ("Van Le", "Ivan Le", False), ("Dan", "DANIEL", False),
         ("Tem", "ListItem", False), ("Li", "2026-11-01", False), ("Il", "2026-11-01", False),
         ("Ivan Petrov", "lvan Petrov", True), ("Ian McIntyre", "lan McIntyre", True),
         ("Ian McIntyre", "Ian Mclntyre", True), ("Riley Placeholder", "RlLEY PLACEHOLDER", True),
         ("Ivan Petrov", "lVAN PETROV", True), ("Avery Exampleton", "Avery丨Exampleton", True),
         ("Avery Exampleton", "Avery⼁Exampleton", True),
         ("Avery Exampleton", "AveryㅣExampleton", True),
         ("Avery Exampleton", "AveryￜExampleton", True), ("Riley", "R1ley", True),
         ("Ian", "LAN", True), ("\u0130van Petrov", "\u0130van Petrov", True),
         ("\u0130van Petrov", "Ivan Petrov", True), ("Kelly Brooks", "Ke11y Br00ks", True),
         ("Ollie", "011ie", True), ("Bill Lloyd", "Bi11 11oyd", True), ("Li", "11:11", False),
         ("Il", "+1 555 0101", False), ("Li", "room 101", False),
         ("Avery Exampleton", "Avery 12 Exampleton", False)]
bad = [(n, x) for n, x, want in pairs
       if bool(hits(n, x)) != want or (sc.r5_reading(sc.r5_patterns(n), x) is not None) != want]
row("name-pairs", not bad, f"{len(pairs)} pairs, wrong: {bad!r}")
# Fix round 4 (QA's survivors of run 44777095416): the exact readings that
# hit, where a reading set can lose an edge: a stroke as the outer
# boundary under V3 too (Irene before right-to-left text) and the CJK
# stroke there, a word with exactly CAPS_L_MIN other capitals, digits glued
# to a name, a held digit run given back (else "12" would join two tokens
# as no word character), and U+0130 under V2 and V3.
got = (hits("Rene", "Irene \u05d0\u05d1"), hits("Rene", "\u4e28rene"), hits("Lin", "LlN"),
       hits("Lin Wu", "LlN WU"), hits("Rene", "Rene12"), hits("Rene", "12Rene"),
       hits("Avery Exampleton", "Avery 12 Exampleton"),
       hits("\u0130van Petrov", "\u0130van Petrov \u05d0\u05d1"))
# Replikanti/interviewscam#49: U+0130 under R0 too, whose case fold "i" +
# U+0307 is one token now that a token carries its marks.
row("name-pattern-edges", got == ([], [], [3], [3], [], [], [], [0, 2, 3, 5, 6]), f"got {got!r}")
# A name whose written form tokenises apart from its case fold with the
# marks dropped: the stroke readings fall back to the case-folded tokens
# when the counts differ, instead of indexing into the written ones. Since
# a token carries its marks (Replikanti/interviewscam#49), a mark between
# two letters no longer splits a token ("Ri\u0307ley" is one token in
# both forms); the one form left whose case fold adds a token is U+0345
# standing alone (an exhaustive probe of U+0000 to U+2FFFF in three
# positions found only U+0345 and U+037A), which folds to the letter
# iota while as written it is a mark and no token, so that probe keeps
# the fallback reached. A name with U+0130 meets its own bare spelling
# under R0, R2 and R3 (fix round 3; R0 since #49).
try:
    got = (hits("Ri\u0307ley Placeholder", "R|ley Placeholder"),
           hits("Ri\u0307ley Placeholder", "R|ley"), hits("\u0130van Petrov", "\u0130van Petrov"),
           hits("\u0345 Riley Placeholder", "\u03b9. R|ley Placeholder"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-pattern-case-fold-split", got == ([3], [], [0, 2, 3], [3]), f"got {got!r}")
# Replikanti/interviewscam#49: a name token is a letter or digit, then
# letters, digits and combining marks (General_Category M), so a name
# that ends in a mark which does not compose under NFKC (Thai, Indic,
# Arabic harakat) is one token whose end R0 no longer puts between a
# letter and its mark. The mark class equals a full scan of every code
# point under this Python (D2: the scan of planes 0, 1 and 14 misses
# none).
try:
    mark_class = re.compile(sc.combining_marks())
    bad = [f"U+{cp:04X}" for cp in range(0x110000)
           if bool(mark_class.fullmatch(chr(cp))) != (unicodedata.category(chr(cp))[0] == "M")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-mark-class", not bad, f"code points the class gets wrong: {bad[:5]}")
# Every match of the name in the text followed by the D10 label, per
# reading: the readings with at least one match where each is.
L = " " + sc.PERSONA_LABEL


def labelled(name, text):
    out = []
    for r in R:
        folded = sc.name_fold(text, r)
        found = list(sc.name_pattern(name, r).finditer(folded))
        if found and all(sc.label_pattern(r).match(folded, m.end()) for m in found):
            out.append(r)
    return out


# A final Thai vowel sign, the same as the last of two tokens, a final
# shadda (right to left, so V1 to V3 read it too), a final virama, a
# virama between letters (Tamil), the text's mark after a name without
# it, and an extra mark in the text after the name's own.
try:
    got = (labelled("ใจดี", "ใจดี" + L), labelled("สมชาย ใจดี", "สมชาย ใจดี" + L),
           labelled("عليّ", "عليّ" + L), labelled("कमल्", "कमल्" + L),
           labelled("தமிழ்", "தமிழ்" + L), labelled("ใจด", "ใจดี" + L),
           labelled("ใจดี", "ใจดี้" + L))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-token-marks", got == (STORED, STORED, list(R), STORED, STORED, STORED, STORED),
    f"got {got!r}")
# The bounds around a name that ends in a mark (D1): glued to a letter
# through a mark is no occurrence (possessive, so "कमल" does not back off
# the vowel sign of a longer word), the end of the text or a space is
# one, a mark between two tokens still separates them under R0, an
# initial with a mark needs its period where the name writes one and is a
# word like any other where it does not (Replikanti/interviewscam#102),
# and a mark outside the BMP of another script after a name is not taken
# into the match (fix round 1:
# U+1D167 is a musical mark, so R0 reads the label at it and fails
# closed, as on the base), while the name is still found. Fix round 1
# (QA survivors): the run takes every mark, not one (two marks, then a
# letter, is a glued word), a one-digit token is no initial, and the
# stroke readings take the case-folded tokens of a name with a mark
# inside, so its capital I keeps its stroke.
try:
    got = (hits("ใจดี", "ใจดีx"), hits("ใจดี", "ใจดี x"), hits("ใจดี", "ใจดี"),
           hits("कमल", "कमलाजी"), hits("कमल", "कमला"), hits("สมชาย ใจดี", "สมชายีใจดี"),
           hits("ক্ রায়", "ক্ রায়"), hits("ক্ রায়", "ক্. রায়"), hits("ক্. রায়", "ক্ রায়"),
           hits("Riley", "Riley\U0001D167"), labelled("Riley", "Riley\U0001D167" + L),
           hits("कमल", "कमलांज"), hits("Agent 7", "agent 7"),
           hits("Iv\u0301an Petrov", "lvan Petrov"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-token-mark-bounds", got == ([], STORED, STORED, [], STORED, [0], STORED, STORED, [],
                                      STORED, [1, 2, 3], [], STORED, [3]), f"got {got!r}")
# Fix round 1 (review finding 1): the end run takes only the marks that
# attach to the last letter (end_marks): its script's (script_word, a
# leading COMBINING skipped: U+11366 is Grantha; a Brahmi vowel sign
# outside the BMP; the Cyrillic titlo U+0483 left the run in
# Replikanti/interviewscam#65, so R0 reads the label at it) and the
# members of INHERITED_NAME_MARKS (U+0308, the Malagasy n with
# diaeresis, which does not compose; U+0305 left the run
# in Replikanti/interviewscam#56, so R0 finds the name before it). A
# spacing or enclosing mark of another script (U+093E, U+0F3E, U+20DD)
# draws apart, so R0 finds the name before it, as on the base, and since
# #56 fix round 1 R1 to R3 too (apart_marks reads such a mark as a
# separator); the script is the last token's ("Avery ใจด" takes a Thai
# mark).
try:
    A = "Avery Exampleton"
    got = (hits(A, A + "\u093ex"), hits(A, A + "\u0f3ex"), hits(A, A + "\u20ddx"),
           hits(A, A + "\u0308x"), labelled(A, A + "\u0308" + L),
           labelled("\U00011315\U0001132e", "\U00011315\U0001132e\U00011366" + L),
           labelled("Иван", "Иван\u0483" + L), labelled("Avery ใจด", "Avery ใจดี" + L),
           labelled("\U00011013\U00011013", "\U00011013\U00011013\U00011038" + L),
           hits(A, A + "\u0305x"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-end-mark-script", got == (STORED, STORED, STORED, [], STORED, STORED, [1, 2, 3], STORED,
                                    STORED, STORED),
    f"got {got!r}")
# Replikanti/interviewscam#56 (D1): the Inherited marks of the end run
# are INHERITED_NAME_MARKS, every nonspacing mark of INHERITED_MARK_BLOCKS
# that occurs in the canonical decomposition of some letter (General_Category
# L), derived here under the runner's Python, so a Unicode version that
# changes the set fails this row with the difference instead of widening
# the literal silently. Every member is Mn, and "q" + a member never
# composes under NFKC, the premise of name-inherited-marks-run.
try:
    members = sc.INHERITED_NAME_MARKS
    blocks = sc.INHERITED_MARK_BLOCKS
    derived = {ord(c) for cp in range(0x110000) if unicodedata.category(chr(cp))[0] == "L"
               for c in unicodedata.normalize("NFD", chr(cp))
               if unicodedata.category(c) == "Mn" and any(lo <= ord(c) <= hi for lo, hi in blocks)}
    bad = ([f"missing U+{cp:04X}" for cp in sorted(derived - set(members))]
           + [f"extra U+{cp:04X}" for cp in sorted(set(members) - derived)]
           + [f"not Mn U+{cp:04X}" for cp in sorted(members)
              if unicodedata.category(chr(cp)) != "Mn"]
           + [f"composes with q U+{cp:04X}" for cp in sorted(members)
              if len(unicodedata.normalize("NFKC", "q" + chr(cp))) != 2])
    detail = f"{len(members)} members, {len(derived)} derived under Unicode {unicodedata.unidata_version}"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, detail = [repr(exc)], ""
row("name-inherited-marks-derived", not bad, f"{detail}; {bad[:8]}" if bad else detail)
# The end run after a Latin letter, for every nonspacing mark of the five
# blocks (D1, D2): a member glues "Tariq" to the next letter (no
# occurrence), and the label right after it labels the name under R0; any
# other mark draws apart, so R0 finds the name before it. The exceptions:
# U+0340, U+0341, U+0343 and U+0344 are NFKC singletons that read as
# members, U+034F drops as an invisible, and U+0345 case-folds to the
# letter iota, so it glues as a letter and the label never follows the
# name. The detail prints the counts (Unicode 16.0: 248 marks = 29 members
# + 5 glued + 214 found).
try:
    glued_marks = {0x0340, 0x0341, 0x0343, 0x0344, 0x034F}
    marks = [cp for lo, hi in sc.INHERITED_MARK_BLOCKS for cp in range(lo, hi + 1)
             if unicodedata.category(chr(cp)) == "Mn"]
    members = set(sc.INHERITED_NAME_MARKS)
    bad = [f"U+{cp:04X}" for cp in marks
           if (0 in hits("Tariq", f"Tariq{chr(cp)}x")) != (cp not in members | glued_marks)]
    bad += [f"label U+{cp:04X}" for cp in sorted(members - {0x0345})
            if 0 not in labelled("Tariq", "Tariq" + chr(cp) + L)]
    found = sum(cp not in members | glued_marks for cp in marks)
    detail = (f"{len(marks)} marks = {len(members & set(marks))} members"
              f" + {len(glued_marks & set(marks))} glued + {found} found")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, detail = [repr(exc)], ""
row("name-inherited-marks-run", not bad, f"{detail}; wrong: {bad[:8]}" if bad else detail)
# One mark of each range that leaves the end run (the symbol marks of
# U+20D0 to U+20FF with the enclosing-looking overlays U+20E6 and U+20E7,
# the overlay U+0338, the overline U+0305, U+031A, and the first marks of
# the extended, supplement and half-mark blocks plus U+1DFA), each between
# the name and a letter: R0 finds the name before it (and R1 to R3,
# which since fix round 1 read the mark as a separator). Before the label, R0 reads the label at the mark
# and fails closed, while R1 to R3, which drop the marks, see it labelled.
try:
    A = "Avery Exampleton"
    cps = (0x20D2, 0x20E6, 0x20E7, 0x0338, 0x0305, 0x031A, 0x1AB0, 0x1DC0, 0x1DFA, 0xFE20)
    bad = [f"U+{cp:04X}" for cp in cps if 0 not in hits(A, A + chr(cp) + "x")]
    got = labelled(A, A + "⃒" + L)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, got = [repr(exc)], None
row("name-end-mark-removed-ranges", not bad and got == [1, 2, 3],
    f"not found under R0: {bad}, labelled {got!r}")
# D2: a mark of the five blocks never joins the end run through
# script_word. Its first name word (LATIN for U+0363, U+1ABF and U+1DD3,
# CYRILLIC for the half titlo U+FE2E) is no script, since its Script
# property is Inherited, so every reading finds the name before it (R1 to
# R3 since fix round 1). A mark outside the blocks still attaches to a last
# letter of its script (U+11366 COMBINING GRANTHA DIGIT ZERO), unless it is
# in SCRIPT_MARKS_APART (U+0483, the Cyrillic titlo).
try:
    got = (hits(A, A + "ͣx"), hits(A, A + "ᪿx"), hits(A, A + "ᷓx"),
           hits("Иван", "Иван︮х"), hits("Иван", "Иван\u0483х"),
           hits("\U00011315\U0001132e", "\U00011315\U0001132e\U00011366\U00011315"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-end-mark-inherited-script-words", got == (STORED, STORED, STORED, STORED, STORED, []),
    f"got {got!r}")
# The script of the end run is that of the name's last letter, not of its
# last mark: after "कमल" and U+0301 (a member, whose first name word is
# ACUTE) the Devanagari vowel sign U+093E still attaches, so the text is
# one glued word.
try:
    got = hits("कमल\u0301", "कमल\u0301\u093eक")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-end-mark-last-letter", got == [], f"got {got!r}")
# script_word gives "" only for a character without a name; no combining
# mark lacks one, so the empty script never meets a mark.
bad = [f"U+{cp:04X}" for cp in sc.mark_code_points() if not sc.script_word(chr(cp))]
row("name-marks-named", not bad, f"{len(sc.mark_code_points())} marks, unnamed: {bad[:5]}")
# Replikanti/interviewscam#65: the marks of a script itself that a
# screenshot shows apart from their letter (a box, a dotted circle or a place
# off the letter, on Linux, Windows or macOS) are in
# SCRIPT_MARKS_APART and leave the end run. The ranges stand here a second
# time, so a range dropped or widened by one in the constant fails: they
# ascend, no two touch, none lies in INHERITED_MARK_BLOCKS and every member
# is a mark, or unassigned in this Python (printed). Of the 26 marks that
# the issue lists, 16 are members and 10 are not.
APART_RANGES = """
    0483-0489 0616-061A 065F 0897-089F 08CA-08E1 08E3-0900 093A-093B 094E-094F 0953-0957
    09FE 0AFA-0AFF 0B55 0B82 0C04 0C3C 0CF3 0D00-0D01 0D3B-0D3C 0D81 0EBA 0ECC 0ECE
    0F18-0F19 0F35 0F37 0F3E-0F3F 0F86-0F87 0F8D-0F8F 0F96 0FAC 0FAE-0FB0 0FB8-0FBA
    0FBC 0FC6 135D-135F 17D3 1885-1886 1A60 1B6B-1B73 1BAB 2CEF-2CF1 2D7F 2DE0-2DFF
    302A-302F A66F-A672 A674-A67D A69E-A69F A8E0-A8F1 A8FF AAEB-AAEF AAF5-AAF6 102E0
    10EFC-10EFF 10F82-10F85 1107F 110C2 111CE-111CF 11241 115B2-115B5 115BC-115BD
    115BF-115C0 115DC-115DD 11F5A 13440 13447-13455 16F8F-16F92 1BC9D-1BC9E 1D242-1D244
    1E000-1E006 1E008-1E018 1E01B-1E021 1E023-1E024 1E026-1E02A 1E08F 1E5EE-1E5EF"""
APART_OF_ISSUE = (0x0897, 0x0900, 0x093A, 0x0955, 0x0956, 0x0957, 0x0B82, 0x0D00, 0x0F18, 0x0F19,
                  0x0F35, 0x0F37, 0x1D242, 0x1D243, 0x1D244, 0x1E08F)
KEPT_OF_ISSUE = (0x0C4A, 0x0C4B, 0x0C4C, 0x0C63, 0x0CCC, 0x0CCD, 0x0D41, 0x0D42, 0x0D43, 0x0D44)
try:
    ranges = [(int(lo, 16), int(hi or lo, 16)) for lo, _, hi in
              (r.partition("-") for r in APART_RANGES.split())]
    listed = {cp for lo, hi in ranges for cp in range(lo, hi + 1)}
    members = getattr(sc, "SCRIPT_MARKS_APART", frozenset())
    unassigned = [cp for cp in sorted(listed) if unicodedata.category(chr(cp)) == "Cn"]
    bad = ([f"missing U+{cp:04X}" for cp in sorted(listed - members)]
           + [f"extra U+{cp:04X}" for cp in sorted(members - listed)]
           + [f"ranges touch at U+{b[0]:04X}" for a, b in itertools.pairwise(ranges)
              if b[0] <= a[1] + 1]
           + [f"in an Inherited block U+{cp:04X}" for cp in sorted(members)
              if any(lo <= cp <= hi for lo, hi in sc.INHERITED_MARK_BLOCKS)]
           + [f"no mark U+{cp:04X}" for cp in sorted(members)
              if unicodedata.category(chr(cp))[0] != "M" and cp not in unassigned]
           + [f"not a member U+{cp:04X}" for cp in APART_OF_ISSUE if cp not in members]
           + [f"a member U+{cp:04X}" for cp in KEPT_OF_ISSUE if cp in members])
    detail = (f"{len(members)} members in {len(ranges)} ranges, {len(unassigned)} unassigned "
              f"under Unicode {unicodedata.unidata_version}")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, detail = [repr(exc)], ""
row("name-script-marks-apart-set", not bad, f"{detail}; {len(bad)}: {bad[:8]}" if bad else detail)
# Every member after a name of its script (a letter pair per script word; a
# script without one fails the row) and before a letter: R0 to R3 find the
# name. The exceptions for R0: NFKC splits U+0FAC and U+0FB9 into two signs
# that stay in the run. A name stored with the member at its end finds the
# text without it past R0 (D4), and in R0 too where this Python does not know
# the mark, since an unassigned character ends a name. Before the label R0
# reads the label at the mark, so rule 4 fails closed there, and R1 to R3 see
# it labelled; where R0 reads no mark, all of them do. A mark that this Python
# does not know draws no line between R0 and the others, so its label half
# is left out (Unicode 15.0: U+0897, U+10EFC, U+11F5A, U+1E5EE, U+1E5EF).
APART_NAMES = {
    "CYRILLIC": "жд", "HEBREW": "אב", "ARABIC": "بم", "DEVANAGARI": "कम", "BENGALI": "কম",
    "GUJARATI": "કમ", "ORIYA": "କମ", "TAMIL": "கம", "TELUGU": "కమ", "KANNADA": "ಕಮ",
    "MALAYALAM": "കമ", "SINHALA": "කම", "LAO": "ກມ", "TIBETAN": "ཀམ", "ETHIOPIC": "ለመ",
    "KHMER": "កម", "MONGOLIAN": "ᠨᠮ", "TAI": "ᨠᨾ", "BALINESE": "ᬓᬫ", "SUNDANESE": "ᮊᮙ",
    "COPTIC": "ⲇⲗ", "TIFINAGH": "ⴱⴳ", "IDEOGRAPHIC": "〆〆", "HANGUL": "가마", "MEETEI": "ꯀꯃ",
    "OLD": "\U00010f70\U00010f71", "BRAHMI": "\U00011013\U0001102b",
    "KAITHI": "\U0001108d\U000110a7", "SHARADA": "\U00011191\U000111a9",
    "KHOJKI": "\U00011208\U0001121f", "SIDDHAM": "\U0001158e\U000115a6",
    "AHOM": "\U00011700\U00011709", "KAWI": "\U00011f12\U00011f2a",
    "EGYPTIAN": "\U00013000\U00013001", "BASSA": "\U00016ad0\U00016ad1",
    "MIAO": "\U00016f00\U00016f01", "DUPLOYAN": "\U0001bc02\U0001bc03", "GREEK": "λδ",
    "GLAGOLITIC": "ⰱⰲ", "TOTO": "\U0001e290\U0001e291", "NAG": "\U0001e4d0\U0001e4d1",
    "OL": "ᱛᱜ", "ADLAM": "\U0001e922\U0001e923"}
try:
    split = {0x0FAC, 0x0FB9}
    script_of = {0x0897: "ARABIC", 0x10EFC: "ARABIC", 0x11F5A: "KAWI", 0x1E5EE: "OL",
                 0x1E5EF: "OL"}
    bad = []
    for cp in sorted(listed):
        script = sc.script_word(chr(cp)) or script_of.get(cp)
        n = APART_NAMES.get(script)
        if n is None or {sc.script_word(c) for c in n} != {script}:
            bad.append(f"U+{cp:04X} no name of its script ({script})")
            continue
        rtl = unicodedata.bidirectional(n[0]) in ("R", "AL")
        want = [r for r in R if (r or cp not in split) and (rtl or r < 4)]
        got = hits(n, n + chr(cp) + n[0])
        if got != want:
            bad.append(f"U+{cp:04X} found {got}")
        got = hits(n + chr(cp), n)
        if got != [r for r in R if (r or cp in unassigned) and (rtl or r < 4)]:
            bad.append(f"U+{cp:04X} own {got}")
        if cp in unassigned:
            continue
        want = [r for r in R if (r or cp in split) and (rtl or r < 4)]
        got = labelled(n, n + chr(cp) + L)
        if got != want:
            bad.append(f"U+{cp:04X} labelled {got}")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-script-marks-apart-run", not bad, f"{len(bad)} wrong: {bad[:8]}")
# The marks that stay: the 6 of the issue that every platform draws with
# their base, and everyday signs of ten scripts (a vowel sign, a virama, the
# shadda, the Burmese asat, the Khmer coeng, which stacks the next letter).
# Glued to the next letter the text is one longer word, before the label the
# name is labelled, as before. So do the marks that the pixel code put apart
# and the screenshots do not (LOOKED_AT): each stands in its normal place on
# the letters that carry it. The subjoined tsa U+0FA9 is one of them, drawn on
# ར and ས: a name with it is not found at the start of a longer word.
LOOKED_AT = """
    05BA 05C2 0CBC 0D41-0D44 0F93 0F99-0F9E 0FA2 0FA9-0FAA 0FBB 180C-180D 180F 18A9 AAB0
    AAB2-AAB4 AAB7-AAB8 AABE-AABF AAC1 11727 11729 16AF0-16AF4 16F4F 1E2AE 1E4ED 1E945"""
try:
    bad = []
    looked = [chr(cp) for lo, _, hi in (r.partition("-") for r in LOOKED_AT.split())
              for cp in range(int(lo, 16), int(hi or lo, 16) + 1)]
    for m in looked:
        n = APART_NAMES[sc.script_word(m)]
        want = list(R) if unicodedata.bidirectional(n[0]) in ("R", "AL") else STORED
        got = (hits(n, n + m + n[0]), labelled(n, n + m + L))
        if got != ([], want):
            bad.append((f"U+{ord(m):04X}", got))
    for n, marks in (("కమల", "\u0c4a\u0c4b\u0c4c\u0c63"), ("ಕಮಲ", "\u0ccc\u0ccd"),
                     ("कमल", "\u093e\u0941\u094d"), ("கமல", "\u0bcd"), ("കമല", "\u0d3e\u0d4d\u0d41"),
                     ("กมล", "\u0e35"), ("علي", "\u0651"), ("ကမလ", "\u103a"), ("កមល", "\u17d2"),
                     ("ཀམལ", "\u0f72")):
        want = list(R) if n == "علي" else STORED
        for m in marks:
            got = (hits(n, n + m + n[0]), labelled(n, n + m + L))
            if got != ([], want):
                bad.append((f"U+{ord(m):04X}", got))
    tsa = "ཀརྨ་བརྩེ"
    got = (hits(tsa, tsa + "གས"), hits(tsa, tsa + "་ག"))
    if got != ([], STORED):
        bad.append(("tsa", got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-script-marks-kept", not bad, f"got (glued, labelled) {bad!r}")
# The runs: a member at the end of the text and before a space; a sign that
# stays and then a member, and the reverse; two members; right to left (all
# seven readings), also with a mark of Unicode 16.0 (U+0897); between two
# tokens; after a letter of another script. R0 misses the name where NFKC changes its last letter (न +
# U+093C is one letter), where a member stands before the period of an
# initial and where NFKC sorts one in front of the name's own mark (U+0F37,
# class 220): R0 keeps the order of the marks of one script (script_marks).
try:
    bopo = "བཀ\u0f82"
    cases = [("कमल", "कमल\u0900", STORED), ("कमल", "कमल\u0900 क", STORED),
             ("कमल", "कमला\u0900क", STORED), ("कमल", "कमल\u0900\u093eक", STORED),
             ("कमल", "कमल\u0900\u0955क", STORED), ("मन", "मन\u093c\u0900क", [1, 2, 3]),
             (bopo, bopo + "\u0f37ཀ", [1, 2, 3]),
             ("عليّ", "عليّ\u0897ب", list(R)), ("عليّ", "عليّ\u0617ب", list(R)),
             ("सीता कमल", "सीता\u0900कमल", STORED),
             ("क. रमल", "क\u0900. रमल", [1, 2, 3]), (A, A + "\u0900x", STORED),
             ("മന", "മന\u0d00ക", STORED), ("Иван", "Иван\u0483\u0484х", STORED)]
    bad = [(n, t, hits(n, t)) for n, t, want in cases if hits(n, t) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-script-mark-apart-runs", not bad, f"wrong: {bad!r}")
# D4: a name may be stored with a member of its own. Past R0 the fold of the
# name drops it and the text may have it or not, so both spellings are
# found, in V1 to V3 and by R5 too: inside the name, at its end, at an
# initial, in each of two words. R0 reads both as written.
try:
    cases = [("कम\u0900ल", "कमल", STORED), ("कमल\u0900", "कमल", STORED),
             ("क\u0900. रमल", "क. रमल", STORED),
             ("सी\u0900ता कम\u0955ल", "सीता कमल", STORED),
             ("ع\u0617لي", "علي", list(R)), ("علي\u0617", "علي", list(R)),
             ("മ\u0d00ന\u0d01", "മന", STORED)]
    bad = []
    for n, bare, every in cases:
        for t, want in ((n, every), (bare, every[1:])):
            for text in (t, "x " + t + " x"):
                got = (hits(n, text), sc.r5_reading(sc.r5_patterns(n), text))
                if got != (want, want[0]):
                    bad.append((n, text, got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-script-mark-own", not bad, f"wrong: {bad!r}")
# A name with a member of its own at the end keeps what main found. A name
# that ends in a member and a text with a sign of its script behind that one, or
# in front of it, or with a sign of another script there: R0 reads both in the
# order as written. Past R0 such a name has lost its last mark, so it is found
# before a letter too: the fold reads its own mark and a mark of another script
# (U+20D2), which main finds, as the same APART, so a bound that ran over the
# one would lose the other. A lone letter with a member of its own, and one with
# a member of another script: that one is a separator in the name, as on main,
# not a sign of the letter that the name drops, so R3 still finds it.
try:
    n = "कमल\u0900"
    cases = [(n, n + "\u093e", STORED), (n, "सी" + n + "\u093e", [0]), (n, n + "क", [1, 2, 3]),
             (n, "कमल\u20d2क", [1, 2, 3]), (n, "कमल\u0c02\u0900", [0]),
             (n, "कमल\u20d2\u0900", STORED), (n + "\u093e", n + "\u093e\u0940", STORED),
             (n + " रमा", "सी" + n + "\u093e रमा", [0]),
             ("क\u0900", "क\u0900", STORED), ("क\u0900", "क", [1, 2, 3]),
             ("क\u0900", "क\u0900\u093e", STORED),
             ("ल I\u0d3c", "ल I\u0d3c", [0, 3]), ("ଠ\u0c04", "ଠ\u0c04", [0, 3]),
             ("ଠ\u0b55\u2de7", "ଠ\u0b55\u0338\u2de7", [3]), ("कमल\u0d00", "कमल", [1, 2])]
    bad = [(ascii(m), ascii(t), hits(m, t)) for m, t, want in cases if hits(m, t) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-script-mark-own-end", not bad, f"wrong: {bad!r}")
# A Hangul tone mark (U+302E, U+302F, members) between a leading consonant and
# a vowel: the fold drops it there, so the two still make one syllable and R1 to
# R3 and R5 find the name, as on main; also with letters that the fold turns into
# jamo, and with the first and last old vowels of both jamo blocks. A name that
# ends in the consonant is not found past R0 when its syllable goes on. After a
# syllable, or before a letter that is no vowel, it is a separator, and a mark
# of another script is one everywhere, as on main.
try:
    n = "마라"
    cases = [(n, "마\u1105\u302e\u1161", [1, 2, 3]), (n, "마\u1105\u302f\u302e\u1161", [1, 2, 3]),
             (n, "\u1106\u302f\u1161라", [1, 2, 3]), (n, "마\u3139\u302e\u314f", [1, 2, 3]),
             (n, "마\u302e라", [1, 2, 3]), (n, "마라\u302e가", STORED),
             (n, "마라\u302e\u1100", STORED), (n, "마\u1105\u20d2\u1161", []),
             (n, "마\u1105\u302e\u20d2\u1161", []),
             ("마\u1105", "마\u1105\u0900\u1161", STORED), ("마\u1106", "마\u1106\u302e\ud7c6", [0]),
             *((f"\u1106{v}", f"\u1106\u302e{v}", [1, 2, 3]) for v in "\u1176\u11a7\ud7b0\ud7c6")]
    bad = []
    for m, t, want in cases:
        got = (hits(m, t), sc.r5_reading(sc.r5_patterns(m), t))
        if got != (want, want[0] if want else None):
            bad.append((ascii(t), got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-hangul-tone-mark", not bad, f"wrong: {bad!r}")
# Replikanti/interviewscam#107: the letters that take no sign of their own
# script, each with the signs that the text shaper draws on a dotted circle
# behind them (LETTER_SIGNS_APART). The rows stand here a second time, as
# "letters: signs", so a row, a letter or a sign that is dropped or added in the
# constant fails: both sides ascend, no two ranges touch, each letter is a
# letter (L) and each sign a mark of its script outside SCRIPT_MARKS_APART.
LETTER_SIGN_ROWS = """
    0905: 093E 0945-0946 0949-094C
    0906: 0945-0948
    0909: 0941
    090F: 0945-0947
    093D A8F2-A8F7: 093E-094D 0962-0963
    0950 0971 A8FB A8FD: 0901-0903 093C 093E-094D 0951-0952 0962-0963
    0985: 09BE
    098B: 09C3
    098C: 09E2
    09BD: 09BE-09C4 09C7-09C8 09CB-09CD 09D7 09E2-09E3
    0A05: 0A3E 0A48 0A4C
    0A72: 0A3F-0A40 0A47
    0A73: 0A41-0A42 0A4B
    0A74: 0A01-0A03 0A3C 0A3E-0A42 0A47-0A48 0A4B-0A4D 0A51 0A70-0A71 0A75
    0A85: 0ABE 0AC5 0AC7-0AC9 0ACB-0ACC
    0ABD: 0ABE-0AC5 0AC7-0AC9 0ACB-0ACD 0AE2-0AE3
    0AD0: 0A81-0A83 0ABC 0ABE-0AC5 0AC7-0AC9 0ACB-0ACD 0AE2-0AE3
    0B05: 0B3E
    0B0F 0B13: 0B57
    0B3D: 0B3E-0B44 0B47-0B48 0B4B-0B4D 0B56-0B57 0B62-0B63
    0B83 0BD0: 0BBE-0BC2 0BC6-0BC8 0BCA-0BCD 0BD7
    0B85: 0BC2
    0C12: 0C4C 0C55
    0C3D: 0C3E-0C44 0C46-0C48 0C4A-0C4D 0C55-0C56 0C62-0C63
    0C89 0C8B: 0CBE
    0C92: 0CCC
    0CBD: 0CBE-0CC4 0CC6-0CC8 0CCA-0CCD 0CD5-0CD6 0CE2-0CE3
    0CF1-0CF2: 0C81-0C83 0CBC 0CBE-0CC4 0CC6-0CC8 0CCA-0CCD 0CD5-0CD6 0CE2-0CE3
    0D07 0D09: 0D57
    0D0E: 0D46
    0D12: 0D3E 0D57
    0D3D: 0D3E-0D44 0D46-0D48 0D4A-0D4D 0D57 0D62-0D63
    0D4E: 0D02-0D03 0D3E-0D44 0D46-0D48 0D4A-0D4D 0D57 0D62-0D63
    0D85: 0DCF-0DD1
    0D8B 0D8F 0D94: 0DDF
    0D8D: 0DD8
    0D91: 0DCA 0DD9-0DDA 0DDC-0DDE
    17D7 17DC: 17B6-17D2 17DD
    A9E6 AA70: 102B-103E 1056-1059 105E-1060 1062-1064 1067-106D 1071-1074 1082-108D 108F 109A-109D A9E5 AA7B-AA7D
    11003-11004: 11000-11002 11038-11046 11070 11073-11074
    11005: 11038
    1100B: 1103E
    1100F: 11042
    111C2-111C3: 11180-11182 111B3-111C0 111C9-111CC
    11200: 1122C 11231 11233
    11206: 1122C
    11240: 1122E
    112B0: 112E0 112E5-112E8
    11460-11461: 11435-11446 1145E
    11481: 114B0
    1148B 1148D: 114BA
    114AA: 114B5-114B6
    11600-11601: 11639-1163A
    11680: 116AD 116B4-116B5
    11686: 116B2
    1193F: 11930-11935 11937-11938 1193D-1193E 11940 11942-11943
    11A3A: 11A01-11A0A 11A33-11A39 11A3B-11A3E 11A47
    11A84-11A89: 11A99
    11D46: 11D31-11D36 11D3A 11D3C-11D3D 11D3F-11D45 11D47
    11F02: 11F00-11F01 11F03 11F34-11F3A 11F3E-11F42"""


def letter_sign_ranges(text):
    return [(int(lo, 16), int(hi or lo, 16)) for lo, _, hi in (r.partition("-") for r in text.split())]


LETTER_SIGNS = {}
bad = []
for line in LETTER_SIGN_ROWS.split("\n")[1:]:
    sides = [letter_sign_ranges(side) for side in line.split(":")]
    bad += [f"ranges touch at U+{b[0]:04X}" for side in sides for a, b in itertools.pairwise(side)
            if b[0] <= a[1] + 1]
    found, signs = ([cp for lo, hi in side for cp in range(lo, hi + 1)] for side in sides)
    bad += [f"U+{cp:04X} twice" for cp in found if chr(cp) in LETTER_SIGNS]
    LETTER_SIGNS.update((chr(cp), signs) for cp in found)
LETTER_PAIRS = [(a, chr(cp)) for a, signs in LETTER_SIGNS.items() for cp in signs]
try:
    members = {(a, chr(cp)) for a, signs in getattr(sc, "LETTER_SIGNS_APART", {}).items() for cp in signs}
    bad += ([f"missing {ascii(a + m)}" for a, m in LETTER_PAIRS if (a, m) not in members]
            + [f"extra {ascii(a + m)}" for a, m in sorted(members - set(LETTER_PAIRS))]
            + [f"no letter {ascii(a)}" for a in LETTER_SIGNS if unicodedata.category(a)[0] != "L"]
            + [f"no mark of the script {ascii(a + m)}" for a, m in LETTER_PAIRS
               if unicodedata.category(m)[0] != "M" or sc.script_word(m) != sc.script_word(a)]
            + [f"in SCRIPT_MARKS_APART {ascii(m)}" for _, m in LETTER_PAIRS
               if ord(m) in sc.SCRIPT_MARKS_APART])
    detail = f"{len(members)} pairs of {len(LETTER_SIGNS)} letters"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, detail = [repr(exc)], ""
row("name-letter-signs-apart-set", not bad, f"{detail}; {len(bad)}: {bad[:8]}" if bad else detail)
# Every pair, with the letter as the last one of a name of its script: R0 to R3
# find the name before the sign and a letter. Before the label R0 reads the
# label at the sign, so rule 4 fails closed there, and R1 to R3 see it
# labelled. Past R0 a name stored with the sign finds the text without it, and
# its own text with a letter behind it; that text alone it finds in every
# reading. SIGNS_KEPT are the signs that the confusables table reads as a letter,
# a digit or a colon: the fold keeps that one, so R3 misses such a name in the
# text without the sign, as before, and no reading sees a name before such a sign
# labelled. U+0947, U+0A41, U+0A42 and U+0A47 read as a mark newer than Python's
# Unicode data, which late_forms reads as nothing (Replikanti/interviewscam#69).
SIGN_NAMES = APART_NAMES | {
    "GURMUKHI": "ਨਪ", "MYANMAR": "နမ", "KHUDAWADI": "\U000112ba\U000112d7",
    "NEWA": "\U0001140e\U00011429", "TIRHUTA": "\U0001148f\U000114a7",
    "MODI": "\U0001160e\U00011626", "TAKRI": "\U0001168a\U000116a2",
    "DIVES": "\U0001190c\U00011924", "ZANABAZAR": "\U00011a0b\U00011a22",
    "SOYOMBO": "\U00011a5c\U00011a74", "MASARAM": "\U00011d0c\U00011d24"}
SIGNS_KEPT = ("\u0903\u0a83\u0bbe\u0bc8\u0bca\u0bcb\u0bcc\u0bd7\u0c82\u0d02\uaa7d"
              "\U00011002\U00011182\U00011445")
try:
    bad = []
    for a, m in LETTER_PAIRS:
        two = SIGN_NAMES[sc.script_word(a)]
        n, c = two + a, two[0]
        want = ((STORED, [], [1, 2], STORED, [1, 2, 3]) if m in SIGNS_KEPT else
                (STORED, [1, 2, 3], [1, 2, 3], STORED, [1, 2, 3]))
        got = (hits(n, n + m + c), labelled(n, n + m + L), hits(n + m, n), hits(n + m, n + m),
               hits(n + m, n + m + c))
        if got != want:
            bad.append((ascii(a + m), got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-letter-signs-apart-run", not bad, f"{len(LETTER_PAIRS)} pairs, {len(bad)} wrong: {bad[:8]}")
# The other signs of the script after the same letters: the shaper draws no
# circle there, so R0 reads the sign, and the letter behind it, as part of the
# word. And everyday words: a letter of the table before a letter, before a
# sign that it takes, and a vowel letter that has no row.
try:
    kept = [(a, chr(cp)) for a, signs in LETTER_SIGNS.items() for cp in sc.mark_code_points()
            if sc.script_word(chr(cp)) == sc.script_word(a) and cp not in signs
            and cp not in sc.SCRIPT_MARKS_APART
            and not any(lo <= cp <= hi for lo, hi in sc.INHERITED_MARK_BLOCKS)]
    bad = []
    for a, m in kept:
        two = SIGN_NAMES[sc.script_word(a)]
        if 0 in hits(two + a, two + a + m + two[0]):
            bad.append(ascii(a + m))
    bad += [(ascii(t), hits(n, t)) for n, t in (("राउ", "राउत"), ("राउ", "राउ\u0902क"),
                                                ("राई", "राई\u093eक")) if hits(n, t)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    kept, bad = [], [repr(exc)]
row("name-letter-signs-kept", not bad and kept, f"{len(kept)} pairs, {len(bad)} wrong: {bad[:8]}")
LETTER_SIGNS_KEPT = kept
# The runs: the character right before the sign decides, the letter or, from
# Replikanti/interviewscam#109, another sign. A one-letter name; the sign at the
# end of the text, before a space and a hyphen; a second sign behind it; a sign
# that stays in front of it and takes it (U+093F, or an accent) or not (U+0902
# does not take U+093E); an invisible in front of it; a mark that is drawn apart
# anyway in front of it or in its place. Only one of two canonically equal
# spellings is on a circle: U+0D46 U+0D3E, not U+0D4A, and R0 composes the first into the second.
# The sign before the name, the sign alone, and a name right behind the sign. Two
# names that need the sign apart and another reading at once: capitals that only
# the second reading of a text has, and the drawn order.
try:
    cases = [("कमअ", "कमअ\u093eक", STORED), ("राउ", "राउ\u0941क", STORED),
             ("अ", "अ\u093eक", STORED), ("ॐ", "ॐ\u093eक", STORED),
             *(("राउ", "राउ\u0941" + end, STORED) for end in ("", " क", "-क")),
             ("कमअ", "कमअ\u093e\u0902क", STORED), ("राउ", "राउ\u0941\u0941क", STORED),
             *(("कमअ", f"कमअ{m}\u093eक", []) for m in "\u093f\u0300"),
             ("कमअ", "कमअ\u0902\u093eक", STORED),
             *(("कमअ", f"कमअ{m}\u093eक", STORED) for m in "\u200d\u200b\ufe0f"),
             *(("कमअ", f"कमअ{m}{sign}क", STORED) for m in "\u20d2\u0900\u09be" for sign in ("\u093e", "")),
             ("കമഎ", "കമഎ\u0d46\u0d3eക", [1, 2, 3]), ("കമഎ", "കമഎ\u0d4aക", []),
             ("राउ", "\u0941राउ", STORED), ("राउ", "\u0941", []), ("राउ", "", []),
             ("शान", "अ\u093eशान", STORED),
             ("Лука राउ", "ЛУКА\u3164राउ\u0941क", [2]), ("Carol राउ", "Car\u05d5\u05e1 राउ\u0941क", [4, 5, 6])]
    bad = [(ascii(n), ascii(t), hits(n, t)) for n, t, want in cases if hits(n, t) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-letter-sign-runs", not bad, f"wrong: {bad!r}")
# D4: a name may be stored with such a sign of its own. Past R0 "आशा" and its
# mistyping अ + U+093E find each other, and a text without the sign is found, by
# R5 too. A name that ends in another sign, with U+093E behind it in the text, is
# found because that sign does not take U+093E either
# (Replikanti/interviewscam#109), and the row of the letter plays no part.
try:
    mistyped, ends = "अ\u093eशा", "कमअ\u093e"
    cases = [("आशा", mistyped, [1, 2, 3], 1), (mistyped, "आशा", [1, 2, 3], 1),
             (mistyped, "अशा", [1, 2, 3], 1), (ends, ends + "क", [1, 2, 3], 1),
             (ends, "कमअ", [1, 2, 3], 1), ("कमअ\u0902", "कमअ\u0902\u093eक", STORED, 0)]
    bad = []
    for n, t, want, r5 in cases:
        got = (hits(n, t), sc.r5_reading(sc.r5_patterns(n), t))
        if got != (want, r5):
            bad.append((ascii(n), ascii(t), got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-letter-sign-own", not bad, f"wrong: {bad!r}")
# Fix round 1 of the PR: past R0 the text is read once more with the sign apart,
# and never only so, or a name that was found before is lost. Every letter that
# the confusables table reads as a pair, or as a pair and one more sign (a
# mistyping of the letter), as "letter: pair, pair", and every two pairs that it
# reads alike: as the first letter of a name each finds the other, by R3 and R5.
LETTER_SPELLINGS = """
    0904: 0905 0946
    0906: 0905 093E
    090D: 090F 0945
    090E: 090F 0946
    0910: 090F 0947
    0911: 0905 0949, 0906 0945, 0905 093E 0945
    0912: 0906 0946, 0905 093E 0946
    0913: 0906 0947, 0905 093E 0947
    0914: 0906 0948, 0905 093E 0948
    0972: 0905 0945
    0974: 0905 093E 093A
    0986: 0985 09BE
    09E0: 098B 09C3
    09E1: 098B 09C3
    0A06: 0A05 0A3E
    0A07: 0A72 0A3F
    0A08: 0A72 0A40
    0A09: 0A73 0A41
    0A0A: 0A73 0A42, 0A73 0A41 0A41
    0A0F: 0A72 0A47
    0A10: 0A05 0A48
    0A14: 0A05 0A4C
    0A86: 0A85 0ABE
    0A8D: 0A85 0AC5
    0A8F: 0A85 0AC7
    0A90: 0A85 0AC8
    0A91: 0A85 0ABE 0AC5
    0A93: 0A85 0ABE 0AC7
    0A94: 0A85 0ABE 0AC8
    0B06: 0B05 0B3E
    0C13: 0C12 0C55
    0C14: 0C12 0C4C
    0C93: 0C12 0C55
    0C94: 0C12 0C4C
    0D08: 0D07 0D57
    0D0A: 0D09 0D57
    0D13: 0D12 0D3E
    0D14: 0D12 0D57
    0D92: 0D91 0DCA
    0D93: 0D91 0DD9
    0905 0949: 0906 0945
    093D 0941: 0ABD 0AC1
    093D 0942: 0ABD 0AC2
    093D 094D: 0ABD 0ACD
    0D3D 0D3F: 0D3D 0D40
    0D3D 0D41: 0D3D 0D42, 0D3D 0D43
    0D3D 0D42: 0D3D 0D43
    0D4E 0D3F: 0D4E 0D40
    0D4E 0D41: 0D4E 0D42, 0D4E 0D43
    0D4E 0D42: 0D4E 0D43"""
try:
    def spelled(text):
        return "".join(chr(int(cp, 16)) for cp in text.split())
    alike = [(spelled(left), spelled(right)) for line in LETTER_SPELLINGS.split("\n")[1:]
             for left, _, rest in (line.partition(":"),) for right in rest.split(",")]
    bad = []
    for left, right in alike:
        two = SIGN_NAMES[sc.script_word(left[0])]
        for n, t in ((left + two, right + two), (right + two, left + two)):
            if 3 not in hits(n, t) or sc.r5_reading(sc.r5_patterns(n), t) is None:
                bad.append((ascii(n), ascii(t), hits(n, t)))
    bad += [(ascii(n), ascii(t), hits(n, t)) for n, t, want in (
        ("ओम कमल", "आ\u0947म कमल", [1, 2, 3]), ("आ\u0947म कमल", "ओम कमल", [1, 2, 3])) if hits(n, t) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    alike, bad = [], [repr(exc)]
row("name-letter-sign-spellings", not bad and len(alike) == 58, f"{len(alike)} spellings, {len(bad)} wrong: {bad[:8]}")


# The other losses that the fix round closed, one row each: (name, text, readings,
# reading of R5), with "lan" for "Ian" where only R3 is to find it. Two signs
# in the stored name, and a mark of SCRIPT_MARKS_APART in front of one; a Tamil
# sign composed and in two parts, of which the table reads the second as a
# letter; and a mark of no script between the letter and its sign, in the text
# or in the name. The last row needs the sign apart and a mark newer than Python's
# Unicode data read as nothing (late_forms, Replikanti/interviewscam#69) in one
# fold: U+032E in the text, with the digits of the second reading, in the name,
# and as the mark that makes a lone letter of the name a word.
for label, cases in (
        ("name-letter-sign-two-own", (("अ\u093e\u0945लिवर", "ऑलिवर", [1, 2, 3], 1),
                                      ("Ian अ\u093e\u0945कमल", "lan ऑकमल", [3], 3),
                                      ("अ\u0900\u093eशा", "आशा", [1, 2, 3], 1))),
        ("name-letter-sign-composed", tuple(
            (f"lan {a}{one}க", f"Ian {a}{parts}க", [3], 1) for a in "\u0b83\u0bd0"
            for one, parts in (("\u0bca", "\u0bc6\u0bbe"), ("\u0bcb", "\u0bc7\u0bbe"), ("\u0bcc", "\u0bc6\u0bd7")))),
        ("name-letter-sign-foreign-mark", (("ॐ\u0947क", "ॐ\u0300\u0947क", [1, 2, 3], 1),
                                           ("ॐ\u0300\u0947क", "ॐ\u0947क", [1, 2, 3], 1),
                                           ("अ\u093eक", "अ\u0300\u093eक", [1, 2, 3], 1))),
        ("name-letter-sign-late-mark", (("Hana राउ", "H\u032eana राउ\u0941क", [1, 2, 3], 1),
                                        ("Hana 10 राउ", "H\u032eana 10\u02bc राउ\u0941क", [1, 2, 3], None),
                                        ("H\u032eana राउ", "Hana राउ\u0941क", [1, 2, 3], 1),
                                        ("राउ अ\u0947", "राउ अ\u093eक", [1, 2, 3], 1)))):
    try:
        bad = [(ascii(n), ascii(t), got) for n, t, *want in cases
               for got in ([hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)],) if got != want]
    except Exception as exc:  # noqa: BLE001 - the row reports any crash
        bad = [repr(exc)]
    row(label, not bad, f"wrong: {bad!r}")
# Why nothing is lost past R0: with and without the table a name folds alike, and
# the fold of a text holds every fold that it has without the table, whole,
# between SECOND_READINGs. Random texts of a script of the table, with its signs,
# invisibles, foreign marks, digits behind a filler, a shorthand control and
# letters that R3 or the drawn order reads otherwise.
def folds_apart(texts):
    """How many folds of texts have more with SIGNS_APART than without, and the
    (reading, text) where the fold without is not wholly in the other."""
    with_table = [[(sc.name_fold(t, r), sc.name_fold(t, r, name=True)) for r in R] for t in texts]
    table, sc.SIGNS_APART = sc.SIGNS_APART, {}
    try:
        without = [[(sc.name_fold(t, r), sc.name_fold(t, r, name=True)) for r in R] for t in texts]
    finally:
        sc.SIGNS_APART = table
    more, bad = 0, []
    for t, new, old in zip(texts, with_table, without):
        for r, ((text, name), (before, name_before)) in enumerate(zip(new, old)):
            more += text != before
            if name != name_before or (set(before.split(sc.SECOND_READING)) - set(text.split(sc.SECOND_READING))
                                       if r else text != before):
                bad.append((r, ascii(t)))
    return more, bad


OTHER_SIGNS = [*"lI.' \u0300\u0301\u0900\u200d\u200b\ufe0f\u3164\u05d5\u05e1Л\U0001bca0", "10"]
try:
    draw, texts = random.Random(107), []
    for _ in range(3000):
        a = draw.choice([*LETTER_SIGNS])
        own = [a, *SIGN_NAMES[sc.script_word(a)]] * 2 + [*map(chr, LETTER_SIGNS[a])][:40]
        texts.append("".join(draw.choice(draw.choice((own, own, [a + chr(draw.choice(LETTER_SIGNS[a]))], OTHER_SIGNS)))
                             for _ in range(draw.randint(2, 8))))
    more, bad = folds_apart(texts)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    more, bad = 0, [repr(exc)]
row("name-letter-sign-keeps-folds", not bad and more > 1000, f"{more} folds with more, {len(bad)} wrong: {bad[:5]}")
# Replikanti/interviewscam#109: the signs that the shaper draws on a dotted circle
# behind another sign (SIGN_SIGNS_APART), whatever the letter. The table is long,
# so the SHA-256 over its pairs stands here instead of a second copy. Both sides
# of a row ascend, no two ranges touch and no first sign stands in two rows, or
# the parser would keep only the last of them; every member is a mark of one
# script, and none that ends a name already or is looked through.
SIGN_NEXT = getattr(sc, "SIGN_SIGNS_APART", {})
SIGN_PAIRS = [(a, chr(cp)) for a, signs in SIGN_NEXT.items() for cp in sorted(signs)]


def plain_sign(cp):
    return (cp not in sc.SCRIPT_MARKS_APART and cp not in sc.INVISIBLE
            and not any(lo <= cp <= hi for lo, hi in sc.INHERITED_MARK_BLOCKS))


try:
    rows = [[letter_sign_ranges(side) for side in line.split(":")]
            for line in sc.SIGN_SIGNS_APART_ROWS.strip().split("\n")]
    firsts = [cp for side, _ in rows for lo, hi in side for cp in range(lo, hi + 1)]
    bad = [f"ranges touch at U+{b[0]:04X}" for sides in rows for side in sides
           for a, b in itertools.pairwise(side) if b[0] <= a[1] + 1]
    bad += [f"U+{cp:04X} twice" for cp in sorted(set(firsts)) if firsts.count(cp) > 1]
    bad += [f"row U+{b[0][0][0]:04X} before U+{a[0][0][0]:04X}" for a, b in itertools.pairwise(rows)
            if b[0][0][0] <= a[0][0][0]]
    bad += [f"no plain sign of the script {ascii(a + b)}" for a, b in SIGN_PAIRS
            if not (plain_sign(ord(a)) and plain_sign(ord(b))) or sc.script_word(a) != sc.script_word(b)
            or {unicodedata.category(a)[0], unicodedata.category(b)[0]} != {"M"}]
    got = (len(SIGN_PAIRS), len(SIGN_NEXT), len(rows), len({sc.script_word(a) for a in SIGN_NEXT}),
           hashlib.sha256("".join(f"{ord(a):04X} {ord(b):04X}\n" for a, b in sorted(SIGN_PAIRS)).encode()).hexdigest())
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, bad = repr(exc), []
row("name-sign-pairs-set", not bad and got == (
    7802, 795, 271, 58, "4429bb3c44162ba0150bfeeeca3d487d36c026e45db3a7b49ce52bdbaf254860"),
    f"got (pairs, first signs, rows, scripts, digest) {got!r}; {len(bad)}: {bad[:8]}")
# Every pair, with its first sign as the end of a name of two letters and a
# letter behind the second sign: R0 to R3 find the name as they find it before a
# space. R0 misses it where NFKC puts the second sign first (PAIRS_SWAPPED); there
# R1 to R3 find it. Before the label R0 reads the label at the sign, so rule 4
# fails closed, but for U+0F39, which NFKC moves into the name. The two letters
# are plain: in no table, and none that composes with a sign, because U+1B35 is
# no sign behind such a letter (U+1B05 U+1B35 is U+1B06).
PAIRS_SWAPPED = """
    0F39 0F71 0F73-0F75 0F81: 0F84
    0F77 0F79: 0F39 0F71 0F73 0F75 0F81
    1039: 1037
    108D: 1039
    17DD: 17D2
    1939: 193B
    193A: 1939 193B
    10A0D 10A38 10A3A: 10A3F
    10A0F: 10A0D 10A3F
    10A38: 10A0D
    11100-11102: 11133"""
PLAIN_LETTERS = {sc.script_word(a): [] for a in SIGN_NEXT}
composing = {unicodedata.normalize("NFD", chr(cp))[0] for cp in range(0x20000)
             if unicodedata.decomposition(chr(cp))}
for cp in range(0x20000):
    c = chr(cp)
    if (unicodedata.category(c) == "Lo" and c not in composing and c not in sc.LETTER_SIGNS_APART
            and unicodedata.normalize("NFKC", c) == c and sc.script_word(c) in PLAIN_LETTERS):
        PLAIN_LETTERS[sc.script_word(c)].append(c)
try:
    def stored_hits(name, text):
        return [r for r in STORED if sc.name_pattern(name, r).search(sc.name_fold(text, r))]
    swapped = {(chr(a), chr(b)) for line in PAIRS_SWAPPED.split("\n")[1:]
               for left, right in (line.split(":"),) for lo, hi in letter_sign_ranges(left)
               for a in range(lo, hi + 1) for first, last in letter_sign_ranges(right) for b in range(first, last + 1)}
    bad, in_r0, plain_hits = [], [], {}
    for a, b in SIGN_PAIRS:
        one, two = PLAIN_LETTERS[sc.script_word(a)][:7][-2:]
        n = one + two + a
        if n not in plain_hits:
            plain_hits[n] = stored_hits(n, f"{n} {one}")
        want = [r for r in plain_hits[n] if r or (a, b) not in swapped]
        if 0 not in plain_hits[n] or stored_hits(n, n + b + one) != want:
            bad.append((ascii(a + b), stored_hits(n, n + b + one), want))
        if sc.label_pattern(0).match(t := sc.name_fold(n + b + L, 0), next(
                (m.end() for m in sc.name_pattern(n, 0).finditer(t)), 0)):
            in_r0.append(a + b)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, in_r0 = [repr(exc)], []
row("name-sign-pairs-run", not bad and len(SIGN_PAIRS) == 7802 and len(swapped) == 31
    and in_r0 == ["\u0f77\u0f39", "\u0f79\u0f39"],
    f"{len(SIGN_PAIRS)} pairs, {len(bad)} wrong: {bad[:8]}; labelled in R0 {ascii(in_r0)[:200]}")
# Every other ordered pair of signs of these scripts: the shaper draws one word,
# so R0 does not find the name in it and no fold has the sign apart. Only the
# deprecated U+0F77 and U+0F79, which NFKC splits into signs, end a name in R0
# behind four signs. And everyday words, four of them with a sign that stacks the
# next letter (U+1039, U+17D2), so the circle is there only at the end of a text.
try:
    signs, kept, bad = {s: [] for s in PLAIN_LETTERS}, [], []
    for cp in filter(plain_sign, sc.mark_code_points()):
        signs.get(sc.script_word(chr(cp)), []).append(chr(cp))
    for s, own in signs.items():
        one, two = PLAIN_LETTERS[s][:7][-2:]
        for a, b in itertools.product(own, repeat=2):
            if ord(b) not in SIGN_NEXT.get(a, ()):
                kept.append(a + b)
                n, t = one + two + a, one + two + a + b + one
                cut = a in "\u0f74\u0f75\u0f77\u0f79" and b in "\u0f77\u0f79"
                if bool(sc.name_pattern(n, 0).search(sc.name_fold(t, 0))) != cut or sc.holds_loose_sign(t):
                    bad.append(ascii(a + b))
    bad += [(ascii(n), ascii(t)) for n, t in (
        ("हरि", "हरिंक"), ("कमल\u094d", "कमल\u094dक"), ("कमल", "कमल\u094dक"), ("အောင်", "အောင်\u102cက"),
        ("हरि", "हरि\u093eक"), ("မင်", "မင်\u1039ဂလာ"), ("သင်", "သင်\u1039ကေတ"), ("កុកា", "កុកា\u17d2កក"),
        ("បុ", "បុ\u17d2រស")) if hits(n, t)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    kept, bad = [], [repr(exc)]
row("name-sign-pairs-kept", not bad and len(kept) >= 21426, f"{len(kept)} pairs, {len(bad)} wrong: {bad[:8]}")
# The runs: every sign behind the letter is judged by the character right before
# it. A name of one letter and a virama, and an initial; the sign at the end of
# the text and before a space; the name without its virama in the same text, and
# a name without a sign before a pair; more signs behind, the second of two loose
# ones; an invisible between the two signs (looked through), an accent there (no
# row), a mark that is drawn apart anyway there or in place of the second; a sign
# in two parts, or one that NFKC composes; a second look-alike in the same name;
# a name right behind the sign, and the sign before the name; a lone letter in the
# name that the table reads as a blank (Replikanti/interviewscam#106); no name at all. The
# last one is a known limit: the shaper refuses the third sign because of the
# first, and the last two are no pair of the table.
try:
    K, M, V = "कमल\u094d", "कमल", "\u093e"
    cases = [(K, K + V + "क", STORED), ("क\u094d", f"क\u094d{V}ख", STORED), ("A. " + K, f"A. {K}{V}क", STORED),
             (K, K + V, STORED), (K, f"{K}{V} क", STORED), (M, K + V + "क", STORED), (K, f"{K}{V}\u0902क", STORED),
             ("हरि", f"हरि\u0902{V}क", STORED), ("हरि\u0902", f"हरि\u0902{V}क", STORED),
             (K, f"{K}{V}\u0902{V}क", STORED), ("हरि", f"हरि{V}\u0902{V}क", STORED),
             *((K, f"{K}{m}{V}क", STORED) for m in "\u200d\u200c\ufe0f"), (K, f"{K}\u0301{V}क", []),
             *((K, f"{K}{m}{sign}क", STORED) for m in "\u20d2\u0900\u09be" for sign in (V, "")),
             *(("குமார்", f"குமார்{sign}க", [0, 3]) for sign in ("\u0bca", "\u0bc6\u0bbe", " ")),
             ("കമ\u0d4d", "കമ\u0d4d\u0d46\u0d3eക", STORED),
             ("රුවන්", "රුවන්\u0dcfක", hits("රුවන්", "රුවන් ක")), ("កុកា", "កុកា\u17b8ក", hits("កុកា", "កុកា ក")),
             ("ကိုကို", "ကိုကို\u102dက", hits("ကိုကို", "ကိုကို က")),
             ("Riley " + K, f"R\u0456ley {K}{V}क", [1, 2, 3]), ("शान", f"ल\u094d{V}शान", STORED),
             (K, V + K, STORED), ("一 " + K, f"ー {K}{V}क", [1, 2, 3]), (K, V, []), (K, "", []), ("ចាំ", "ចាំ\u17b6ក", [])]
    bad = [(ascii(n), ascii(t), hits(n, t)) for n, t, want in cases if hits(n, t) != want]
    r5 = sc.r5_reading(sc.r5_patterns("Riley " + K), f"R\u0456ley {K}{V}क")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad, r5 = [repr(exc)], None
row("name-sign-pair-runs", not bad and r5 == 1, f"wrong: {bad!r}, R5 {r5}")
# A name stored with such a pair of its own: past R0 it is found in its own text
# before a letter and in the text without the sign, and R5 finds both; a name that
# ends in a sign the table reads as a letter (U+0D02 as "o"), which R3 finds only
# with each loose sign apart, not only the first; and a name of two words with the
# sign of the text inside it.
try:
    cases = [(K + V, K + V + "क", [1, 2, 3], 1), (K + V, K, [1, 2, 3], 1), (K + V, K + V + V + "क", [1, 2, 3], 0),
             ("കമ\u0d4d\u0d3e\u0d02", "കമ\u0d4d\u0d3e\u0d02\u0d3eക", STORED, 0),
             (K + " शर्मा", f"{K}{V} शर्मा", STORED, None), (K + " शर्मा", f"{K}{V}शर्मा", STORED, None)]
    bad = []
    for n, t, want, r5 in cases:
        got = (hits(n, t), sc.r5_reading(sc.r5_patterns(n), t))
        if got[0] != want or (r5 is not None and got[1] != r5):
            bad.append((ascii(n), ascii(t), got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-sign-pair-own", not bad, f"wrong: {bad!r}")
# And nothing is lost past R0 by this table: folds_apart over random texts of its
# scripts.
try:
    draw, texts = random.Random(109), []
    for _ in range(3000):
        a = draw.choice([*SIGN_NEXT])
        own = [a, *PLAIN_LETTERS[sc.script_word(a)][:7][-2:]] * 2 + [*map(chr, sorted(SIGN_NEXT[a]))][:20]
        texts.append("".join(draw.choice(draw.choice((own, own, [a + chr(draw.choice(sorted(SIGN_NEXT[a])))], OTHER_SIGNS)))
                             for _ in range(draw.randint(2, 8))))
    more, bad = folds_apart(texts)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    more, bad = 0, [repr(exc)]
row("name-sign-pair-keeps-folds", not bad and more > 1000, f"{more} folds with more, {len(bad)} wrong: {bad[:5]}")
# D3: NFKC sorts a run of marks by combining class, so a low-class mark
# typed after a name that ends in a mark (U+20D2 has class 1, U+093C 7,
# U+0338 1) lands inside the name's own marks, which have a higher class
# (Yoruba "Ayọ̀" 220 and 230, the shadda 33, the virama 9, the Thai tone
# mark 107). R0 moves the marks the end run would not take after the
# ones it takes (defer_apart_marks), in the text and in the name, so it
# finds the name before them. Marks the end run takes stay glued (U+0301
# after "Ayọ̀", U+0323 U+0300 after "Tariq"); a run with no base at the
# head of a text is left alone; reading_folds and R5 read the same fold,
# and the label after the deferred mark fails closed under R0. A name is
# deferred once, by name_fold of each token: "Ana" + U+20D0 + U+0301
# defers to an acute first, which NFKC then composes, so a name deferred
# twice would miss its own text. Every run of a text is deferred, not
# only the first (fix round 1, QA survivor q-defer-first-only: an earlier
# run "Bo" + U+0323 U+0300 U+20D2).
try:
    ayo = "Ay\u1ecd\u0300"
    found = [(n, t) for n, t in ((ayo, ayo + "\u20d2x"), ("عليّ", "عليّ\u20d2ب"),
                                 ("कमल्", "कमल्\u20d2क"), ("Лука\u0301", "Лука\u0301\u20d2с"),
                                 ("ใหม่", "ใหม่\u20d2ก"), (ayo, ayo + "\u093cx"),
                                 (ayo, ayo + "\u0338x"), ("Tariq", "Tariq\u0301\u20d2x"),
                                 ("Ay\u1ecd\u0338\u0300", "Ay\u1ecd\u0338\u0300"),
                                 (A, "\u0301\u20d2" + A),
                                 ("Ana\u20d0\u0301", "Ana\u20d0\u0301"),
                                 (ayo, "Bo\u0323\u0300\u20d2 " + ayo + "\u20d2x"))
             if 0 not in hits(n, t)]
    got = (found, hits(ayo, ayo + "\u0301x"), hits("Tariq", "Tariq\u0323\u0300x"),
           sc.reading_folds([ayo + "\u20d2x"], [ayo + "\u20d2x"], 0, {}, 1)
           == [sc.name_fold(ayo + "\u20d2x", 0)],
           sc.r5_reading(sc.r5_patterns(ayo), ayo + "\u20d2x"),
           labelled(ayo, ayo + "\u20d2" + L))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-deferred-marks", got == ([], [], [], True, 0, [1, 2, 3]),
    f"got (not found under R0, glued, glued, reading_folds, R5, labelled) {got!r}")
# Fix round 1 (review run 1, findings 1 and 2): past R0 a mark the end
# run would not take after its base (end_marks of the base's script_word)
# reads as a separator (APART), not as nothing, so it ends a name in every
# reading. Before, R0 lost the name when the text first added a member
# mark that NFKC composes into the name's last letter ("Exampletoń") or
# sorts in among its own final marks (U+0323 after "Ayọ̀", U+064B before
# the shadda, U+093C before the virama), and R1 to R3, which dropped the
# apart mark, read the name glued to the next letter, so no reading and
# not R5 found it. The same holds for a name whose own run carries an
# apart mark ("Ana" + U+20D0 + U+0301) when the text adds a member and
# then another apart mark. Inside a name the separator is transparent
# (stroke_pattern lets APART stand between any two characters), so a mark
# typed into a name still leaves it found as when the readings dropped it.
# A mark the confusables table reads as a letter stays that letter (U+0C02
# as "o", marks_as_name_text from Replikanti/interviewscam#68), and a
# U+E004 in the text itself is no APART.
# Every run of the text is read, not only the first ("Bo" + U+20D2 before
# the name), and the separator is set after the bidi reordering, so a
# mark inside a right-to-left look-alike leaves V1 to V3 reading it as
# drawn (a strong left-to-right APART before visual_order split it).
try:
    A = "Avery Exampleton"
    ayo = "Ay\u1ecd\u0300"
    cases = ((A, A + "\u0300\u0338x"), (A, A + "\u0301\u20d2x"), (ayo, ayo + "\u0323\u0338x"),
             ("علي\u0651", "علي\u0651\u0338\u064bب"), ("कमल\u094d", "कमल\u094d\u0338\u093cक"),
             ("Maria", "Marià\u20e6x"), ("Ana\u20d0\u0301", "Ana\u20d0\u0301\u0300\u20ddx"),
             ("Ana\u20d0\u0301", "Ana\u20d0\u0301\u0300\u093ex"),
             ("Ana\u20d0\u0301", "Ana\u20d0\u0301\u0300\u0483x"),
             (A, "Bo\u20d2 " + A + "\u0301\u20d2x"))
    missed = [t for n, t in cases if not hits(n, t)]
    r5_missed = [t for n, t in cases if sc.r5_reading(sc.r5_patterns(n), t) is None]
    got = (missed, r5_missed, hits(A, "Av\u20d2ery Exampleton"), hits(A, "Avery Exampl\u0338eton"),
           labelled(A, A + "\u0301\u20d2" + L), hits("Riko", "Rik\u0c02 x"),
           hits(A, "Avery Exampleto\ue004n"),
           hits("Riley Placeholder", "Riley Placeh\u05d5\u20d2\u05e1der"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apart-mark-separates", got == ([], [], [1, 2, 3], [1, 2, 3], [1, 2, 3], [1, 2, 3], [],
                                         [4, 5, 6]),
    f"got (missed, missed by R5, mark inside a token twice, labelled, table mark, "
    f"forged separator, drawn order) {got!r}")
# Fix round 2 (review run 2, finding 1): an initial whose letter takes a
# mark the end run would not take, then its period ("Avery J" + U+20D2 +
# ". Exampleton"), is found past R0 as on the base, where the readings
# dropped the mark: name_pattern lets APART stand before the initial's
# period too, and R5 agrees. R0 misses it, as on the base.
try:
    bad = [(n, t) for n, t in [("Avery J. Exampleton", "Avery J" + m + ". Exampleton")
                               for m in ("\u20d2", "\u0338", "\u0336", "\u20dd", "\u093e",
                                         "\u0483", "\u302e")]
                              + [("A. Page", "A\u20d2. Page"), ("A. Page", "a\u0338. page")]
           if hits(n, t) != [1, 2, 3] or sc.r5_reading(sc.r5_patterns(n), t) is None]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-apart-mark-initial", not bad, f"not found past R0 or by R5: {bad!r}")
# Fix round 2 (review run 2, finding 2): the base of a mark is the last
# character before it that is neither a mark nor an invisible, as R0
# sees it once fold_words drops the invisibles: a Hangul filler (U+3164,
# U+115F, U+1160) or a musical format character (U+1D173) between the
# composed last letter and an apart mark no longer lends the mark its own
# script, so the mark separates and R1 to R3 find the name. The Thai
# vowel sign after a filler: from Replikanti/interviewscam#68 the filler
# reads as APART past R0, a separator as a space is, so "ใจด" + U+3164 +
# "ี" + "x" reads as "ใจด" + U+0020 + "ี" + "x" does (R1 to R3 find the
# name there, as on the base for the space).
try:
    A = "Avery Exampleton"
    bad = [t for t in (A + "\u0300\u3164\u302ex", A + "\u0300\u115f\u302ex",
                       A + "\u0300\u1160\u302ex", A + "\u0300\U0001d173\U0001d167x",
                       A + "\u0300\U0001d17a\U0001d165x")
           if hits(A, t) != [1, 2, 3] or sc.r5_reading(sc.r5_patterns(A), t) is None]
    got = (bad, hits(A, A + "\u3164\u302ex"), hits("ใจดี", "ใจด\u3164ีx"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apart-mark-past-invisible", got == ([], [0, 1, 2, 3], [1, 2, 3]), f"got (not found, filler without the grave, own mark after a filler) {got!r}")
# Replikanti/interviewscam#68 (review run 3 of interviewscam-site#40, case
# 1): a mark the confusables table reads as text keeps its exemption from
# apart_marks only when that text holds a name character, a letter or
# digit other than a modifier letter (Lm), or the period
# (marks_as_name_text). The others (U+3099 reads as U+FF9E, an Lm the
# skeleton reads as a space; the visarga as ":"; targets the runtime's
# Unicode database does not know) hid an initial and a name from every
# reading, so they read as APART like any apart mark. The criterion is
# written out here (name_text_marks), so the rows after this one do not
# take their members from the set they test; one member per branch of
# it, and every member against it. The detail prints the kept and
# separator counts, which the runner's Unicode version may change.
FILLERS = (0x115F, 0x1160, 0x3164, 0xFFA0)


def name_text_marks():
    tables = (*sc.confusable_tables(), sc.stroke_table())
    return frozenset(cp for cp in sc.marks_as_text()
                     if any(c == "." or (c.isalnum() and unicodedata.category(c) != "Lm")
                            for t in tables if cp in t for c in t[cp]))


try:
    every, kept = sc.marks_as_text(), sc.marks_as_name_text()
    got = (kept <= every, [f"U+{cp:04X}" for cp in sorted(every) if (cp in kept) != (cp in name_text_marks())],
           [cp in kept for cp in (0x0C02, 0x0B03, 0xABEC, 0x1D16D, 0x3099)])
    detail = f"{len(kept)} kept, {len(every - kept)} separators"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, detail = repr(exc), ""
want = (True, [], [True, True, True, True, False])
row("name-table-mark-sets", got == want,
    detail if got == want else f"got (subset, members against the criterion, letter, digit, period, "
                               f"period, Lm) {got!r}")
# Per member of marks_as_text: after a Latin letter a separator member that
# the Latin end run does not take reads as APART, every other member stays.
# U+3099 after U+30FC (whose script word, KATAKANA-HIRAGANA, is its own)
# stays with the table, and so does a kana sound mark (KANA_VOICING) after
# a kana letter it composes with (カ + U+3099, ハ + U+309A). After a kana
# letter it does not compose with (ア, が, カ + U+309A) and after the
# table's look-alike of a kana letter (kana_prototypes: U+529B for カ) it
# reads as KANA_MARK (Replikanti/interviewscam#86); after a Latin letter
# (the per-member list) and after a CJK ideograph that stands for no kana
# letter (U+5C71) it reads as APART.
try:
    lat, keep = sc.end_mark_test("LATIN"), name_text_marks()
    got = ([f"U+{cp:04X}" for cp in sorted(sc.marks_as_text())
            if sc.apart_marks("a" + chr(cp))
            != ("a" + sc.APART if cp not in keep and not lat(chr(cp)) else "a" + chr(cp))],
           sc.apart_marks("ー゙") == "ー゙",
           [t for t in ("カ\u3099", "か\u3099", "ハ\u3099", "ハ\u309a", "は\u309a")
            if sc.apart_marks(t) != t],
           [b + m for b, ms in (("ア", "\u3099\u309a"), ("カ", "\u309a"), ("が", "\u3099\u309a"),
                                ("ん", "\u3099\u309a"), ("力", "\u3099\u309a"), ("八", "\u3099\u309a"))
            for m in ms if sc.apart_marks(b + m) != b + sc.KANA_MARK],
           sc.apart_marks("山゙") == "山" + sc.APART,
           sorted(sc.KANA_VOICING) == [0x3099, 0x309A],
           sc.KANA_SCRIPTS == {"KATAKANA", "HIRAGANA"})
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-table-mark-apart", got == ([], True, [], [], True, True, True),
    f"got (members read wrong, after U+30FC, composing pairs read wrong, KANA_MARK bases read wrong, "
    f"after U+5C71, voicing set, kana scripts) {got!r}")
# Case 1: every separator member the Latin end run does not take, at an
# initial ("Avery J" + m + ". Exampleton", "A" + m + ". Page") and inside a
# token ("Avery Exam" + m + "pleton x"), is found past R0 and by R5 as the
# same text with U+20D2 is, and so are the review's runs of two at the
# initial. The detail prints the number of members.
try:
    lat = sc.end_mark_test("LATIN")
    seps = [chr(cp) for cp in sorted(sc.marks_as_text() - name_text_marks()) if not lat(chr(cp))]
    J, P = "Avery J. Exampleton", "A. Page"
    with_20d2 = sc.r5_reading(sc.r5_patterns(J), "Avery J⃒. Exampleton")
    bad = [(n, t) for m in seps + ["̸゙", "⃒゙", "⃒゙", "゙゙"]
           for n, t in ((J, "Avery J" + m + ". Exampleton"), (P, "A" + m + ". Page"))
           if hits(n, t) != [1, 2, 3] or sc.r5_reading(sc.r5_patterns(n), t) != with_20d2]
    bad += [m for m in seps if hits(A, "Avery Exam" + m + "pleton x") != [1, 2, 3]]
    got = (bad, with_20d2, len(seps) > 0)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, seps = repr(exc), []
row("name-table-mark-initial", got == ([], 1, True),
    f"{len(seps)} members" if got == ([], 1, True) else f"got (not found, R5 with U+20D2, members) {got!r}")
# The members that read as a name character keep their table reading: the
# period readers stand for the initial's period, U+0B03 reads as "8" and
# U+0C02 as "o".
try:
    got = (hits("A. Page", "A꯬ Page"), hits("A. Page", "A\U0001d16d Page"),
           sc.name_fold("aଃb", 1), sc.name_fold("aంb", 1))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-table-mark-kept", got == ([1, 2, 3], [1, 2, 3], "a8b", "aob"),
    f"got (U+ABEC, U+1D16D, U+0B03, U+0C02) {got!r}")
# The label after a separator member counts past R0, as after any APART
# (Replikanti/interviewscam#56); R0 finds the name and reads the label at
# the mark, so rule 4 still flags there.
try:
    got = (labelled(A, "Avery Exampletońः" + L), labelled(A, A + "ः" + L),
           hits(A, A + "ः" + L))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-table-mark-label", got == ([1, 2, 3], [1, 2, 3], [0, 1, 2, 3]),
    f"got (composed last letter, labelled, found) {got!r}")
# Case 2: the four Hangul fillers draw as a wide blank in every measured
# family (ADR-0004 Numbers, HANGUL_FILLERS), while INVISIBLE drops them, so
# a name glued by a filler to the next word was missed by every reading.
# Past R0 a filler reads as APART: it ends a name as a space does, and
# inside a token it is transparent, as a typed apart mark is. Per member of
# a literal list, so a member dropped from the set fails here: the next
# word glued (R5 too), the filler between the tokens, inside a token,
# before an apart mark, at the initial, at the head and at the tail, after
# a right-to-left look-alike (V1 to V3: it is read after visual_order), in
# a word of capitals (caps_l reads a filler as a word end) and before the
# label, with and without a space before it; a filler alone holds no name.
# U+3000 (whitespace) and U+2800 (the braille blank) are no members and
# read as on the base. Fix round 1: caps_l also reads a filler inside the
# word, so a filler inside a word of capitals keeps its "l" a stroke as on
# the base (review run 1 finding 1, pins: "Ml" + f + "LA PLACEHOLDER", "Rl"
# + f + "LEY PLACEHOLDER", "Rl" + f + "KO", in R3 and R5), and "MlLA" + f
# + "placeholder" reads as the name (QA finding B1).
try:
    J, M, Rl = "Avery J. Exampleton", "Mila Placeholder", "Riley Placeholder"
    rows = [(f"U+{cp:04X}", hits(A, A + f + "Consulting"),
             sc.r5_reading(sc.r5_patterns(A), A + f + "Consulting"),
             hits(A, "Avery" + f + "Exampleton x"), hits(A, "Avery Exam" + f + "pleton x"),
             hits(A, "A" + f + "⃒very Exampleton x"), hits(J, "Avery J" + f + ". Exampleton"),
             hits(A, f + A + " x"), hits(A, A + f),
             hits(Rl, "Riley Placehוסder" + f + "Consulting"),
             3 in hits(M, "Ask x" + f + "MlLA PLACEHOLDER"),
             labelled(A, A + f + L), labelled(A, A + " " + f + L), hits(A, f),
             hits(M, "MlLA" + f + "placeholder"),
             [(hits(n, t), sc.r5_reading(sc.r5_patterns(n), t))
              for n, t in ((M, "Ask x Ml" + f + "LA PLACEHOLDER x"),
                           (Rl, "Ask x Rl" + f + "LEY PLACEHOLDER x"), ("Riko", "Ask x Rl" + f + "KO x"))])
            for cp in FILLERS for f in (chr(cp),)]
    bad = [r for r in rows if r[1:] != ([1, 2, 3], 1, STORED, STORED, [1, 2, 3], STORED, STORED,
                                        STORED, [4, 5, 6], True, STORED, STORED, [], [3],
                                        [([3], 3)] * 3)]
    got = (bad, hits(A, A + "　Consulting"), hits(A, A + "⠀Consulting"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-fillers", got == ([], STORED, STORED),
    f"got (members read wrong, U+3000, U+2800) {got!r}")
# The set itself: exactly the four, each in INVISIBLE (R0, the host fold
# and the search oracle keep dropping them), each Lo and Bidi_Class L, as
# APART is, so reading one as APART after visual_order changes no order.
try:
    got = (sorted(sc.HANGUL_FILLERS) == list(FILLERS),
           [f"U+{cp:04X}" for cp in FILLERS if cp not in sc.INVISIBLE
            or unicodedata.category(chr(cp)) != "Lo" or unicodedata.bidirectional(chr(cp)) != "L"])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-filler-set", got == (True, []), f"got (the four, members off) {got!r}")
# The four shorthand format controls U+1BCA0 to U+1BCA3 (SHORTHAND_CONTROLS,
# Replikanti/interviewscam#70) draw as a box in every measured family, while
# INVISIBLE drops them and rule X9 of the bidi algorithm removes them. Past R0
# one reads as APART, as a filler does, and visual_indices puts it back at the
# level of the character before it and of the one after it. Per member of a
# literal list, name_pattern and R5: glued to the next word, between and
# inside the words, at the head and the tail, before a mark drawn apart and
# before a mark of the letter in front of it, at an initial, after a
# right-to-left look-alike ("ol" drawn from U+05D5 U+05E1) that ends in the
# name or at its edge, before right-to-left text, in a word of capitals and
# next to digits; then a box alone, the name inside a longer word, and the
# label after the box. The places need both levels: "Riley Car" + VS + f is
# read only at the level after f, A + f + VS + "x" in V1 to V3 only at the
# level before it.
SHORTHAND = (0x1BCA0, 0x1BCA1, 0x1BCA2, 0x1BCA3)
try:
    VS, Rl, Oliver = "\u05d5\u05e1", "Riley Placeholder", "Oliver Page"
    kamal, drawn = "\u0915\u092e\u0932\u094d", [4, 5, 6]
    bad = []
    for cp in SHORTHAND:
        f = chr(cp)
        cases = [(A, A + f + "Consulting", [1, 2, 3], 1), (A, "Avery" + f + "Exampleton x", STORED, 1),
                 (A, "Avery Exam" + f + "pleton x", STORED, 0), (A, f + A + " x", STORED, 0),
                 (A, A + f, STORED, 0), (A, "A" + f + "\u20d2very Exampleton x", [1, 2, 3], 1),
                 ("Avery J. Exampleton", "Avery J" + f + ". Exampleton", STORED, 0),
                 (Rl, "Riley Placeh" + VS + "der" + f + "Consulting", drawn, 4),
                 (Rl, "Riley Placeh\u05d5" + f + "\u05e1der x", drawn, 4),
                 ("Riley Carol", "Riley Car" + VS + f + "Consulting", drawn, 4),
                 ("Riley Carol", "Riley Car" + f + VS + "Consulting", drawn, 4),
                 (A, A + f + VS + "x", [1, 2, 3, 4, 5, 6], 1),
                 (Oliver, "Consulting" + f + VS + "iver Page x", drawn, 4),
                 (Oliver, "Consulting" + VS + f + "iver Page", drawn, 4),
                 ("Mila Placeholder", "Ask x" + f + "MlLA PLACEHOLDER", [3], 3),
                 ("Riley 10", "Riley 10" + f + "20", [1, 2, 3], 1),
                 (kamal, "\u0915" + f + "\u0947\u092e\u0932\u094d", [1, 2, 3], 1),
                 (A, f, [], None), (A, "X" + A + f, [], None), (A, A[:-2] + "onian" + f + "x", [], None)]
        for n, t, *want in cases:
            got = [hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)]
            if got != want:
                bad.append((ascii(n), ascii(t), got))
        for n, t, want in ((A, A + f + L, STORED), (A, A + " " + f + L, STORED),
                           (Rl, "Riley Placeh" + VS + "der" + f + L, drawn)):
            if labelled(n, t) != want:
                bad.append((ascii(n), "labelled", ascii(t), labelled(n, t)))
    n_cases = len(cases)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    n_cases, bad = 0, [repr(exc)]
row("name-shorthand-controls", n_cases == 20 and not bad, f"wrong (name, text, [readings, R5]): {bad!r}")
# A box ends or starts a name wherever a space does: for names and words
# next to them that are left-to-right, right-to-left, digits or kana at the
# touching end, on both sides, every reading past R0 (and R5) that finds the
# text with U+0020 finds it with one of the four in its place. With one place
# per box instead of two this fails, whichever of the two levels it is.
try:
    names = [(A, A), ("Riley Carol", "Riley Car" + VS), (Oliver, VS + "iver Page"),
             ("Riley 10", "Riley 10"), ("Carol 12", "Car" + VS + " 12"),
             ("\u05d9\u05e2\u05dc \u05dc\u05d5\u05d9",) * 2, ("\u30ac\u30af",) * 2]
    sides = ["", "Consulting", VS, "x" + VS, VS + "x", "12", "\u05d012", "\u30ab\u30ca", "!",
             "ab \u05e1 12", "\n" + VS]
    count, found, bad = 0, 0, []
    for name, spelled in names:
        patterns = sc.r5_patterns(name)
        for head, tail in itertools.product(sides, repeat=2):
            for form in (head + spelled + "@" + tail, head + "@" + spelled + tail, head + "@" + spelled + "@" + tail):
                space, box = form.replace("@", " "), form.replace("@", chr(SHORTHAND[count % 4]))
                count += 1
                want = set(hits(name, space)) - {0}
                found += bool(want)
                if want - set(hits(name, box)) or (sc.r5_reading(patterns, space) is not None
                                                   and sc.r5_reading(patterns, box) is None):
                    bad.append((ascii(name), ascii(box)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    count, found, bad = 0, 0, [repr(exc)]
row("name-shorthand-like-space", found > 1000 and not bad,
    f"{count} texts, {found} hold the name with a space; missed with a box: {len(bad)}, first {bad[:3]!r}")
# The set itself: exactly the four; each in INVISIBLE (R0 and the host fold
# drop them), Bidi_Class BN in the vendored table (so X9 removes them),
# looked through by UNSEEN (a stored name is searched without one too) and
# no blank of the verdict phrases.
try:
    bn = [cp for cp in range(0x110000) if classes[cp] == sc.BIDI_CLASSES.index("BN")]
    got = (sorted(sc.SHORTHAND_CONTROLS) == list(SHORTHAND),
           [f"U+{cp:04X}" for cp in SHORTHAND if cp not in sc.INVISIBLE or cp not in bn
            or not re.fullmatch(sc.UNSEEN, chr(cp)) or cp in sc.BLANKS_AS_APART])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-shorthand-control-set", got == (True, []), f"got (the four, members off) {got!r}")
# visual_order places each of the four at the level of the character before
# it (0 at the start of a paragraph) and, where the one after it (0 at the
# end) has another level, at that one too, so a box at the edge of a
# right-to-left run stands on both sides of it: next to a digit (level 2),
# doubled, before a neutral inside the run, and per paragraph. In a paragraph
# without right-to-left text nothing moves.
try:
    b, v, s = "\U0001bca0", "\u05d5", "\u05e1"
    cases = [("a" + b + "b", "a" + b + "b"), (b, b), (v + s + b, b + s + v + b), (b + v + s + " c", b + s + v + b + " c"),
             ("c" + b + v + s + "d", "c" + b + s + v + b + "d"), ("c" + v + s + b + "d", "c" + b + s + v + b + "d"),
             (v + b + s, s + b + v), ("c" + b + b + v + s + "d", "c" + b * 3 + s + v + b + "d"),
             (v + b + "12 c", b + "12" + b + v + " c"), (v + s + b + "!" + v + " c", v + "!" + b + s + v + " c"),
             (v + s + b + "\n" + v + s, b + s + v + b + "\n" + s + v), (v + s + "\n" + b, s + v + "\n" + b)]
    bad = [(ascii(t), ascii(sc.visual_order(t))) for t, want in cases if sc.visual_order(t) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("visual-order-shorthand", not bad, f"wrong (text, drawn): {bad!r}")
# Every other BN code point of the vendored table stays removed (X9), so a
# text without one of the four reads as before, and an invisible one glued
# between a name and the next word still splits nothing. Those that are no
# Default_Ignorable are the C0 and C1 controls and the noncharacters, which a
# browser does draw (Replikanti/interviewscam#108).
try:
    others = [cp for cp in bn if cp not in SHORTHAND]
    bad = [f"U+{cp:04X}" for cp in others
           if sc.visual_order("ab \u05d5" + chr(cp) + "\u05e1 cd") != "ab \u05e1\u05d5 cd"]
    seen = [cp for cp in others if cp not in sc.INVISIBLE]
    controls = [cp for cp in seen if unicodedata.category(chr(cp)) == "Cc"]
    nonchars = [cp for cp in seen if cp & 0xFFFE == 0xFFFE or 0xFDD0 <= cp <= 0xFDEF]
    glued = [(hits(n, t), sc.r5_reading(sc.r5_patterns(n), t))
             for n, t in ((A, A + "\u200bConsulting"), (Rl, "Riley Placeh" + VS + "der\u200bConsulting"))]
    got = (bad[:5], len(others) > 4000, sorted(controls + nonchars) == seen, glued)
    counts = f"{len(bn)} BN, {len(others)} removed, {len(controls)} controls and {len(nonchars)} noncharacters drawn"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = counts = repr(exc)
row("visual-order-other-bn", got == ([], True, True, [([], None)] * 2),
    f"{counts}; got (kept, enough, the drawn ones, glued) {got!r}")
# A text with a shorthand format control is also read as if the control drew
# nothing (box_forms, fix round 1 of the PR for Replikanti/interviewscam#70),
# so no name that was found before is lost: the readings of name_fold (rule
# 12), R5, rule 4 on a parsed page and rule 9. A box between a letter outside
# ASCII and the digits of a name (review finding 1a: only rules 4 and 9, which
# fold the drawn text, ever found it), behind the digits in a right-to-left
# run (1b), inside a Hangul syllable in conjoining jamo (finding 2), a name
# stored with a box (the last one: only R5 reads its digits as letters), and
# an attribute value. A labelled name stays without a finding.
try:
    def page_rules(name, text, aliases=()):
        record = types.SimpleNamespace(
            section="reports", rel="content/reports/persona-1.md", data={}, artifacts=[],
            params={"name_type": "persona", "name": name, "aliases": list(aliases)})
        page = sc.parse_render_page("<!doctype html><html lang=en><head><title>x.</title></head><body>"
                                    + "".join(f"<p>{part}</p>" for part in text.split("\n")) + "</body></html>")
        return ([m[1] for p in sc.persona_label_problems(page, [record])
                 if (m := re.search(r"the params\.(\S+) .* renders without", p))],
                len(sc.hidden_name_problems([text], [record])))
    jamo = ("\uae40\ubbfc\u110c", "\u116e\u11ab")
    bad = []
    for cp in SHORTHAND:
        f = chr(cp)
        for n, t, want, r5 in (
                ("Riley Zoë2010", f"Ask Riley Z\u05e1ë{f}2010 x", [], None),
                ("Riley Zoë2010", f"Ask Rile\u0443 Zoë{f}2010 x\nיעל לוי", [], None),
                ("Riley Alena10", f"Ask Ri\u05d5ey Alen\u0430{f}10 x", [], None),
                ("Carol 12", f"Car\u05e1l\u05e1 12{f}\u05d5", [6], 6),
                ("Carol 12", f"Caro\u05d5-12{f}\u05d51", [1, 2, 3, 4, 5, 6], 6),
                ("Lil 12", f"Li\u05d5(12{f}\u05d51", [1, 2, 3, 4, 5, 6], 6),
                ("\uae40\ubbfc\uc900", jamo[0] + f + jamo[1], [1, 2, 3], 1),
                ("\uae40\ubbfc\uc900 Carol", jamo[0] + f + jamo[1] + " C\u0430rol", [1, 2, 3], 1),
                (jamo[0] + f + jamo[1], "\uae40\ubbfc\uc900 x", [0, 1, 2, 3], 1),
                (f"Riley Zoë{f}2010", "Ask Riley Zoë2010 x", [0, 1, 2, 3], 0),
                (f"Riley 1{f}0", "Ask Riley lo x", [], 1)):
            got = hits(n, t), sc.r5_reading(sc.r5_patterns(n), t), page_rules(n, t)
            if got != (want, r5, (["name"], 1) if "lo x" not in t else ([], 0)):
                bad.append((ascii(n), ascii(t), got))
        # A stored name can hold the control as a character reference, which
        # written_variants decodes, once more where it strips the markup.
        for ref in (f"&#x{cp:X};", f"&#X{cp:x};", f"&#{cp};", f"&amp;#x{cp:X};", f"&amp;#{cp};",
                    f"\\&#x{cp:X};", f"<b>&#{cp};</b>"):
            if (got := sc.r5_reading(sc.r5_patterns(f"Riley 1{ref}0"), "Ask Riley lo x")) != 1:
                bad.append(("reference", ref, got))
        if (got := page_rules("Riley Zoë2010", f'x</p><p title="Riley Z\u05e1ë{f}2010">x')[0]) != ["name"]:
            bad.append(("attribute", got))
        for n, alias, t in (("Riley Zoë2010", "Riley", f"Riley Zoë{f}2010{L}"),
                            ("Riley Placeholder", "Riley", f"Riley{f}Placeholder{L}"),
                            (f"Riley Zoë{f}2010", "Riley", f"Riley Zoë{f}2010{L}"),
                            ("\uae40\ubbfc\uc900", "\uae40", jamo[0] + f + jamo[1] + L)):
            if (got := page_rules(n, t, [alias])[0]) != []:
                bad.append(("labelled", ascii(n), ascii(t), got))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-shorthand-read-both-ways", not bad, f"wrong (name, text, (readings, R5, (rule 4, rule 9))): {bad[:6]!r}")
# An own-artifact box next to a name of a right-to-left look-alike (review
# finding 3, rule 4 on the record's own page): the copy of a control that
# starts or ends the artifact is drawn on the other side of the run and must
# not set a span marker inside the name, also where the control glues a word
# to that name. The artifact itself stays exempt.
try:
    VS, bad = "\u05d5\u05e1", []
    tag = f' <span class=persona-label>{sc.PERSONA_LABEL}</span>'
    for cp in SHORTHAND:
        f = chr(cp)
        for value, before, after, want in (
                (f + "riley.carol", "Ask Riley Car" + VS, "", 1), ("riley.carol" + f, "Ask Riley Car" + VS, "", 1),
                (f + "riley.carol", "Ask Consulting" + f + "Riley Car" + VS, "", 1),
                (f + "riley.carol", "Ask Riley Carol", "", 1), (f + "riley.carol", "Ask ", "", 0),
                ("riley.carol" + f, "Ask ", " x", 0), ("riley.car" + VS + f, "Ask ", "", 0),
                (f + "riley.car" + VS, "Ask " + VS + " ", "", 0)):
            record = types.SimpleNamespace(
                section="reports", rel="content/reports/persona-1.md", slug="persona-1", data={"title": "x"},
                artifacts=[("params.artifacts.handles[0]", value)],
                params={"name_type": "persona", "name": "Riley Carol", "aliases": [],
                        "artifacts": {"handles": [value]}})
            page = sc.parse_render_page(
                f"<!doctype html><html lang=en><head><title>x.</title></head><body><h1>{sc.record_title(record)}</h1>"
                f"<p>{before}<code class=artifact>{value}</code>{tag}{after}</p></body></html>")
            got = (len(sc.own_artifact_boxes(page, record)),
                   sum("renders without" in p for p in sc.persona_label_problems(page, [record], record)))
            if got != (1, want):
                bad.append((ascii(value), ascii(before), got, want))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-shorthand-own-box", not bad, f"wrong (artifact, text before, (boxes, findings), want): {bad!r}")
# Replikanti/interviewscam#107: an alias inside a labelled longer name. A name
# stored with a sign that its letter does not take covers the alias in both
# readings of its own text, although the table reads U+0BBE as a letter. A text
# with such a sign glued to the front of the whole name keeps its finding.
try:
    got = [page_rules(n, t + L, [alias])[0] for n, t, alias in (
        ("க\u0b83\u0bbe வர்மா குமார்", "க\u0b83\u0bbe வர்மா குமார்", "வர்மா"),
        ("राउ\u0941 वर्मा कुमार", "राउ\u0941 वर्मा कुमार", "वर्मा"),
        ("शान वर्मा कुमार", "अ\u093eशान वर्मा कुमार", "वर्मा"))]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-letter-sign-label-cover", got == [[], [], ["aliases[0]"]], f"got {got!r}")
# What the reading as if it drew nothing stands on (BOX_AS_UNSEEN): the four
# read as a BN character that is invisible, looked through by UNSEEN and not
# kept, so every step treats it as it treated them before. Against random
# texts: the fold of a text with a control holds its fold as such a text
# whole, in front of SECOND_READING; and every reading of the names and
# patterns equals the one with the control written so.
try:
    draw, bad = random.Random(70), []
    stand_in = set(sc.BOX_AS_UNSEEN.values())
    props = [(c, ord(c) in sc.INVISIBLE, classes[ord(c)] == sc.BIDI_CLASSES.index("BN"),
              bool(re.fullmatch(sc.UNSEEN, c)), ord(c) in sc.SHORTHAND_CONTROLS) for c in stand_in]
    chars = [*"ab 1l0IM.'\n", *"\u05d5\u05e1\u05d0ë\uae40\u110c\u116e\u11ab\u30ab\u3099\u0301\u0947\u3164\u200b", *map(chr, SHORTHAND)]
    for _ in range(3000):
        t = "".join(draw.choice(chars) for _ in range(draw.randint(1, 12)))
        u = t.translate(sc.BOX_AS_UNSEEN)
        for r in R:
            old, both = sc.name_fold(u, r), sc.name_fold(t, r)
            if both != old and not both.startswith(old + sc.SECOND_READING if old else ""):
                bad.append((r, ascii(t)))
    got = (sorted(sc.BOX_AS_UNSEEN) == list(SHORTHAND), [p[1:] for p in props], bad[:5])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-shorthand-as-unseen", got == (True, [(True, True, True, False)], []), f"got {got!r}")
# Replikanti/interviewscam#69: the confusables table is Unicode 18.0, the
# running Python older, and 15 marks the table reads as one of 8 newer marks
# (U+032E as U+11B62) left an unknown sign in the fold: between an initial and
# its period, and between two words of a verdict phrase. Past R0 such a fold is
# now read without these marks and, second, with APART for each (late_forms).
# LATE_SOURCES is a literal and newer is derived here, so the rows take neither
# from the code. Found as with U+0331, which the fold always dropped:
# name-late-mark-initial, per source and per newer mark typed directly, and runs
# of two;
# name-late-mark-like-plain, at every place of six names, in every reading and
# R5, also inside a syllable of conjoining jamo, which only the form without the
# marks finds.
LATE_SOURCES = (0x031A, 0x032E, 0x0348, 0x05B0, 0x05BC, 0x0947, 0x0956, 0x0957, 0x0A41, 0x0A42, 0x0A47,
                0x1CD8, 0x1DE8, 0x2DEE, 0x119DA)
m, newer = "\u032e", []


def both(name, text):
    return hits(name, text), sc.r5_reading(sc.r5_patterns(name), text)


def wrong(cases):
    out = []
    for n, t, *want in cases:
        try:
            got = both(n, t)
        except Exception as exc:  # noqa: BLE001 - the row reports any crash
            got = repr(exc)
        if got != tuple(want):
            out.append((ascii(n), ascii(t), got))
    return out


try:
    newer = [cp for lo, hi in sc.MARK_SCAN_RANGES for cp in range(lo, hi + 1)
             if classes[cp] == sc.BIDI_CLASSES.index("NSM") and unicodedata.category(chr(cp)) == "Cn"]
    runs = [chr(cp) for cp in (*LATE_SOURCES, *newer)] + [m + m, m + "\u0331", "\u0331" + m, m + "\u20d2", "\u20d2" + m]
    bad = wrong(("A. Page", "A" + run + ". Page", [1, 2, 3], 1) for run in runs)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    runs, bad = [], [repr(exc)]
row("name-late-mark-initial", len(runs) >= 20 and not bad, f"{len(runs)} runs, wrong: {bad[:4]!r}")
try:
    bad, count = [], 0
    for n in ("A. Page", "Avery J. Exampleton", "O'Neil", "Avery 10", "Ilko", "\uae40\ubbfc\uc900"):
        for spelled in {n, unicodedata.normalize("NFD", n)}:
            for i, tail in itertools.product(range(1, len(spelled) + 1), ("", "x", " x")):
                plain, r5 = both(n, spelled[:i] + "\u0331" + spelled[i:] + tail)
                for cp in LATE_SOURCES if i == 1 else (0x032E,):
                    got, got_r5 = both(n, text := spelled[:i] + chr(cp) + spelled[i:] + tail)
                    count += 1
                    if set(plain) - {0} - set(got) or (r5 is not None and got_r5 is None):
                        bad.append((ascii(n), ascii(text), got, got_r5))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    count, bad = 0, [repr(exc)]
row("name-late-mark-like-plain", count > 200 and not bad, f"{count} texts, wrong: {bad[:4]!r}")
# The same table entry through a composed letter: the fold of every character
# that holds one of the sources, which is 35 more that Python 3.12 knows (U+1E2A,
# U+1E2B, 24 Hebrew presentation forms, 9 Indic and Arabic letters and signs),
# keeps none of the newer marks, and the composed and the decomposed spelling
# read alike.
try:
    tables = (*sc.confusable_tables(), sc.stroke_table())
    sources = {chr(cp) for t in tables for cp, out in t.items() if any(ord(c) in newer for c in out)}
    holders = [c for lo, hi in sc.MARK_SCAN_RANGES for c in map(chr, range(lo, hi + 1))
               if not sources.isdisjoint(unicodedata.normalize("NFD", c))]
    got = (wrong((("H. Page", "\u1e2a. Page", [1, 2, 3], 1), ("H. Page", "H" + m + ". Page", [1, 2, 3], 1),
                  ("H. Page", "\u1e2b. page", [1, 2, 3], 1),
                  ("\u05d3\u05d5\u05d3", "\u05d3\ufb35\u05d3", [1, 2, 3], 1))),
           [f"U+{ord(c):04X}" for c in holders for r in (1, 2, 3)
            if any(ord(x) in newer for x in sc.name_fold("a" + c + "b", r) + sc.name_fold(c, r, name=True))],
           {*map(chr, LATE_SOURCES), *"\u1e2a\u1e2b\u0910\u0913\u06fd\ufb35"} <= set(holders))
    detail = f"{len(holders)} characters"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = detail = repr(exc)
row("name-late-mark-composed", got == ([], [], True), f"{detail}; got (wrong, a newer mark left, holders) {got!r}")
# What was found before stays found: the unknown sign ended a name, and APART
# does, also in the drawn order and at the head and the tail of a text. That is
# why the marks are not read as nothing alone: "x" and "\u0936" would be glued
# to the name.
Rl, kamal, mal = "Riley Placeholder", "\u0915\u092e\u0932", "\u092e\u0932"
bad = wrong(((A, A + m + "x", [1, 2, 3], 0), (kamal, kamal + "\u0947\u0936", [1, 2, 3], 0),
             (Rl, "Riley Placeh\u05d5\u05e1der" + m + "x", [4, 5, 6], 4),
             (A, m + A, STORED, 0), (A, A + m, STORED, 0), (A, "x" + m + A, STORED, 0)))
row("name-late-mark-keeps", not bad, f"wrong: {bad!r}")
# A name is read without its own newer marks: Ḫalid is found written with no
# mark or with another one, and a pointed Hebrew name with a filler before a
# point and for the space (known limit (b) of Replikanti/interviewscam#90).
pointed = "\u05e9\u05b0\u05dc\u05b9\u05de\u05bc\u05d4 \u05db\u05d4\u05df"
bad = wrong(((pointed, pointed.replace(" ", "\u3164").replace("\u05b0", "\u3164\u05b0"), [1, 2, 3], 1),
             ("\u1e2aalid Page", "Halid Page", [1, 2, 3], 1), ("\u1e2aalid Page", "\u1e24alid Page", [1, 2, 3], 1),
             ("\u1e2aalid Page", "\u1e2aalid Page", STORED, 0), ("/" + m, "x /" + m + " y", STORED, 0)))
row("name-late-mark-own", not bad, f"wrong: {bad!r}")
# The table drops some vowel signs of Indic letters as marks (U+0940 always),
# so a word with U+0947 reads as the word without it: it fails closed.
bad = wrong(((mal, "\u092e\u0947\u0932", [1, 2, 3], 1), (mal, "\u092e\u0940\u0932", [1, 2, 3], 1)))
row("name-late-mark-vowel-sign", not bad, f"wrong: {bad!r}")
# The second reading of a text (digits next to a letter outside ASCII), a run of
# KANA_MARK and APART that a dropped mark leaves (settled), and the stroke
# reading read the marks both ways too; the folds themselves, of a text and of a
# name, where either form alone would still find the name.
bad = wrong((("Hana 10", "\u1e2aana 10\u02bcs", [1, 2, 3], 1), ("Hana 10", "x" + m + "Hana 10\u02bc" + m + "x", [1, 2, 3], 1)))
row("name-late-mark-digits", not bad, f"wrong: {bad!r}")
try:
    apart, kana = sc.APART, sc.KANA_MARK
    bad = wrong((("\u30ac\u30af", "\u30ac" + m + " \u30af x", [3], 1),))
    for text, want in (("\u30ac" + m + " \u30af x", f"\u529b \u30af x 0 \u529b {apart} \u30af x"), ("a" + m + "b", f"ab 0 a{apart}b"),
                       ("\u30ab\u309a" + m + "\u309a \u30af", f"\u529b{kana}{apart} \u30af 0 \u529b{kana}{apart}{apart} \u30af")):
        bad += [(ascii(text), r, ascii(got)) for r in (1, 2, 3)
                if (got := [sc.name_fold(text, r), sc.name_fold(text, r, name=True)]) != [want, want.split(" 0 ")[0]]]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-late-mark-kana", not bad, f"wrong: {bad!r}")
bad = wrong((("Ilko", "l" + m + "lko", [3], 3),))
row("name-late-mark-stroke", not bad, f"wrong: {bad!r}")
# A lone letter of the name that carries such a mark is no "a" or "I" of
# ordinary copy, so it is found without a period, as the unknown sign was
# (fix round 1, QA): per mark, first, in the middle and last, in a look-alike
# spelling (Cyrillic i, e and a) and with a filler for the space; the same for
# letters that read as a stroke, a digit, a sign, a letter and a blank ("으") or
# as nothing ("ˇ"), and for "J" next to a letter that reads as "o". Each is
# found with its own mark, with another newer one and with a mark drawn apart,
# and not without any: "sent Riley a list" is not "Riley A" + U+032E.
try:
    look, bad, count = str.maketrans({"i": "\u0456", "e": "\u0435", "g": "\u0261"}), [], 0
    for letter in [*("A" + chr(cp) for cp in LATE_SOURCES), *(c + m for c in "aiIl\u0406\u0417\u05d5\u05df\u0627\u30ce\uc73c\u119c\u02c7\u1173"),
                   "\ufb35"]:
        # "J A" has no word and needs its periods, "J" next to a letter without
        # capitals is one.
        for shape in ("Riley {}", "{} Riley", "Riley {} Page", *["J {}"] * (letter.upper() == letter.lower())):
            n = shape.format(letter)
            texts = [f"x {n.translate(look)} x", n.translate(look).replace(" ", "\u3164")]
            if shape != "J {}":
                texts += [n.translate(look).replace(letter, letter + other) for other in ("\U00011b62", "\u20d2", m)]
            for text in texts:
                got, r5 = both(n, text.replace("J", "\u0408"))
                count += 1
                if 3 not in got or r5 is None:
                    bad.append((ascii(n), ascii(text), got, r5))
    bad += wrong((("Riley A" + m, "sent Riley a list", [], 1), ("A" + m + " Riley", "a Riley", [], 1),
                  ("Riley I" + m, "Riley | x", [], 3), ("Riley A" + m, "Riley A. x", [1, 2, 3], 1)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    count, bad = 0, [repr(exc)]
row("name-late-mark-lone-letter", count > 400 and not bad, f"{count} texts, wrong: {bad[:4]!r}")
# The label right after such a name counts, also where the reading puts a blank
# before the mark ("ガ" + U+032E) and where signs follow the last word; the name
# with its label covers the alias in it, and alone neither is labelled.
try:
    got = [(ascii(n), hits(n, n + L), labelled(n, n + L)) for n in (
        "Riley A" + m, "J \uc73c" + m, "\u8fbb \u30ac" + m, "\u30df\u30ab\u30ac" + m + " (HR)", "\u30df\u30ab\u30ac" + m + " )",
        "Riley \u02c7" + m, "J \uc73c" + m + ", Ph. D.")
        if labelled(n, n + L) != hits(n, n + L) or 3 not in hits(n, n + L)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-late-mark-lone-labelled", got == [], f"not labelled in every reading that finds it: {got!r}")
# An APART that the name needs stays in the second form between two blanks
# ("ガ" + U+031A), and a name that reads as nothing but such a mark, which R18
# refuses without a letter, reads as APART in the name and in the text.
bad = wrong((("\u30ac\u031a J", "\u30ac\u031a\u1ada J x", STORED, 1), (m + "\u0331", "x " + m + m + "\u0331 x", STORED, 0),
             (m + "\u0331", "x " + m + "\u02bc\u0331 x", [1, 2, 3], 1), ("\u1173" + m, "x \u1173" + m + m + " x", [0, 3], 0)))
row("name-late-mark-nothing-else", not bad, f"wrong: {bad!r}")
# Two readings that fail closed (ADR-0004 part 5 file i, weak points (e) and
# (f)): the APART of the second form lets "lo" read as the digits of a name, as
# U+20D2 does, and ends a sentence after a full stop that the longer name holds.
bad = wrong((("Agent 10", "Ask Agent lo" + m + "ng today", [1, 2], 1), ("Agent 10", "Ask Agent lo\u20d2ng today", [1, 2], 1),
             ("Agent 10", "Ask Agent lo\u0331ng today", [], None)))
row("name-late-mark-digit-letters", not bad, f"wrong: {bad!r}")
# No period, another initial, a longer word, and no name at all.
bad = wrong((("A. Page", "A" + m + " Page", [], None), ("A. Page", "B" + m + ". Page", [], None),
             (mal, "\u092e\u0947\u0932\u092f", [], None), (A, "x" + A + m, [], None), (A, m, [], None), ("A. Page", m, [], None), (A, "", [], None)))
row("name-late-mark-not-found", not bad, f"wrong: {bad!r}")
# The label after the mark counts past R0 in both forms, so a labelled name
# reports nothing; glued to the mark it stays no label.
try:
    got = labelled(A, A + m + L), labelled(A, A + m + L.strip())
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-late-mark-label", got == (STORED, []), f"got (after a space, glued) {got!r}")
# The set: the 10 marks that the table has as a target or in one are members
# (the 8 of the 15 sources, and U+1AE5 and U+10EFB, whose sources Python 3.12
# does not know either); a mark it knows, a spacing mark (U+11B61) and a letter
# (U+1B128, the target of U+4E95) are not. A Python that knows one of the ten
# fails here, so its upgrade decides again whether the second form stays.
try:
    late = sc.late_marks()
    want = [0x05C8, 0x05C9, 0x1ADA, 0x1ADB, 0x1AE5, 0x1AE9, 0x10EFA, 0x10EFB, 0x11B62, 0x11B64]
    got = ([f"U+{cp:04X}" for cp in want if cp not in late], [f"U+{cp:04X}" for cp in (0x0331, 0x11B61, 0x1B128) if cp in late],
           sorted({ord(c) for t in tables for out in t.values() for c in out if ord(c) in newer}) == want, list(late) == newer)
    detail = f"{len(late)} members under Unicode {unicodedata.unidata_version}"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = detail = repr(exc)
row("name-late-mark-set", got == ([], [], True, True), f"{detail}; got (missing, too many, the table's, all) {got!r}")
# An own-artifact box next to a name with such a mark (rule 4 on the record's
# own page): inside the box it is exempt in both forms, one that the box completes
# or that stands before it is a finding, as without the mark.
try:
    bad, tag = [], f" <span class=persona-label>{sc.PERSONA_LABEL}</span>"
    for value, before, after, want in (
            ("riley.car" + m + "ol", "Ask ", " x", 0), ("riley.carol" + m, "Ask ", "x", 0),
            (m + "riley.carol", "Ask ", "", 0), ("car" + m + "ol.riley.carol", "Ask Riley ", "", 1),
            (m + "carol riley.carol", "Ask Riley", "", 1), ("riley.carol" + m, "Ask Riley Car" + m + "ol ", "", 1)):
        record = types.SimpleNamespace(
            section="reports", rel="content/reports/persona-1.md", slug="persona-1", data={"title": "x"},
            artifacts=[("params.artifacts.handles[0]", value)],
            params={"name_type": "persona", "name": "Riley Carol", "aliases": [], "artifacts": {"handles": [value]}})
        page = sc.parse_render_page(
            f"<!doctype html><html lang=en><head><title>x.</title></head><body><h1>{sc.record_title(record)}</h1>"
            f"<p>{before}<code class=artifact>{value}</code>{tag}{after}</p></body></html>")
        got = (len(sc.own_artifact_boxes(page, record)),
               sum("renders without" in p for p in sc.persona_label_problems(page, [record], record)))
        if got != (1, want):
            bad.append((ascii(value), ascii(before), got, want))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-late-mark-own-box", not bad, f"wrong (artifact, text before, (boxes, findings), want): {bad!r}")
# Two forms double a fold that holds such a mark, and no more: the process time
# of a run four times as long stays far below the 16 times of a quadratic search
# (the bound of name-r5-cost, 5 s, for each length).
try:
    got = []
    for length in (1000, 2000, 4000):
        text = "Avery Exam" + m * length + "pleton A" + m * length + ". Page Il" + m * length + " Page x"
        start = time.process_time()
        found_late = [(hits(n, text), sc.r5_reading(sc.r5_patterns(n), text)) for n in (A, "A. Page", "Il Page", "Avery 10")]
        got.append(round(time.process_time() - start, 3))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, found_late = repr(exc), None
row("name-late-mark-cost", isinstance(got, list) and max(got) < 5 and [bool(h) for h, _ in found_late] == [True] * 3 + [False],
    f"got (seconds per length, hits) {got!r}, {found_late!r}")
# R5 with a filler where a name has its space (Replikanti/interviewscam#90):
# per filler and for two names, the filler for the space, doubled, inside a
# word plus one for the space (all R1), and next to a space or only inside a
# word (R0 as before); then a stroke, a Cyrillic and a stroke reading name,
# and a mark drawn apart for the space (the Cyrillic name in R2 since
# Replikanti/interviewscam#97). name-hangul-filler-space-cost: two
# runs of 100,000 fillers stay linear, because r5_finds takes a run in one
# step.
try:
    def r5(name, text):
        return sc.r5_reading(sc.r5_patterns(name), text)

    rows = [(f"U+{cp:04X}", name,
             tuple(r5(name, t) for t in (name.replace(" ", f), name.replace(" ", f + f),
                                         name.replace(" ", f).replace("l", "l" + f, 1),
                                         name.replace(" ", " " + f),
                                         name.replace("l", "l" + f, 1))))
            for name in ("Riley Placeholder", "Avery J. Exampleton")
            for cp in FILLERS for f in (chr(cp),)]
    bad = [r for r in rows if r[2] != (1, 1, 1, 0, 0)]
    got = (bad, r5("Ivan Petrov", "Ivan\uffa0Petrov"), r5("Лука Петров", "Лука\u1160Петров"),
           r5("Ivan Petrov", "lvan\u3164Petrov"),
           r5("Riley Placeholder", "Riley\u20d2Placeholder"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-filler-space", got == ([], 2, 2, 3, 1),
    f"got (members read wrong, Latin, Cyrillic, stroke, apart mark) {got!r}")
try:
    import time

    patterns = sc.r5_patterns("Riley Placeholder")
    text = ("Riley" + "\u3164" * 100_000 + "x ") * 2
    variants = {(text, r): sc.word_variants(text, r) for r in range(len(sc.NAME_READINGS))}
    start = time.process_time()
    hit = sc.r5_reading(patterns, text, variants)
    got = (hit, time.process_time() - start)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-filler-space-cost",
    isinstance(got, tuple) and got[0] is None and got[1] < 5, f"got (reading, seconds) {got!r}")
# R5 past R0 (r5_steps, r5_finds, Replikanti/interviewscam#95) finds what its
# definition says: the reference here is a regex with one class per character
# of the name and any run of separators between, a space of the name also as
# a separator, a KANA_MARK of the name (with the APARTs after it) as a space,
# any separators or nothing, dropped at the end with the space before it, and
# a digit word also as the letters of the table next to an APART and to no
# stroke (Replikanti/interviewscam#94). All folded names and texts of small
# alphabets, in R1 and in R3, so that a rewrite of the search loses and gains
# nothing.
try:
    def reference(name, r):
        strokes = sc.STROKES if r == 3 else ""
        mark = "[" + sc.APART + sc.KANA_MARK + "]"
        cls = {" ": "[ " + strokes + mark[1:], sc.APART: mark}
        if r == 3:
            stroke = "(?:[i" + strokes + "]|l(?!l))"
            cls |= {"i": "[i" + strokes + "]", "l": "[l" + strokes + "]", sc.STROKE: stroke,
                    sc.STROKE_CJK: stroke}
        read = {"0": "o", "1": "l" if r == 1 else sc.STROKE}
        gap = mark + "*"

        def digits(word):
            near = ("(?:(?<=" + sc.APART + ")|(?=[" + word + "".join(map(read.get, word)) + "]*"
                    + sc.APART + "))")
            both = gap.join("[" + d + read[d] + "]" for d in word)
            return ("(?:" + gap.join(word) + "|(?<![" + sc.STROKES + "])" + near + both
                    + "(?![" + sc.STROKES + "]))")
        name = re.sub("(?: ?" + sc.KANA_MARK + sc.APART + "*)+$", "", name)
        if not name:
            return "(?!)"
        return (gap + "(?:[ " + strokes + "]" + gap + ")?").join(
            gap.join(digits(p) if len(p) > 1 else cls.get(p, p)
                     for p in re.findall("[01]{2,}|.", part))
            for part in re.split(sc.KANA_MARK + sc.APART + "*", name))

    def folded(alphabet, longest):
        for n in range(longest + 1):
            for chars in itertools.product(alphabet, repeat=n):
                form = "".join(chars)
                if form == " ".join(form.split()):
                    yield form

    pairs_seen, hits_seen, bad = 0, 0, []
    marks = " " + sc.APART + sc.KANA_MARK
    for r, alphabet, name_len, text_len in (
            (1, "a" + marks, 4, 5), (3, "il" + sc.STROKES + marks, 3, 3), (1, "1l" + marks, 3, 4),
            (1, "10lo" + marks[:2], 3, 4), (3, "1l" + sc.STROKES + marks[:2], 3, 4)):
        before, after = sc.name_bounds(r, r"\w")
        texts = list(folded(alphabet, text_len))
        for name in filter(None, folded(alphabet, name_len)):
            # A fold holds 1 and 0 only in a digit word of two or more.
            if "1" in alphabet and not re.fullmatch("(?:[^a-z01]|(?<![a-z01])[01]{2,}(?![a-z]))+", name):
                continue
            steps, want = sc.r5_steps(name, r), re.compile(before + reference(name, r) + after).search
            for t in texts:
                hit = want(t) is not None
                pairs_seen += 1
                hits_seen += hit
                if sc.r5_finds(steps, t, r) != hit:
                    bad.append((r, name, t, hit))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    pairs_seen, hits_seen, bad = 0, 0, repr(exc)
row("name-r5-language", pairs_seen > 0 and hits_seen > 0 and not bad,
    f"{pairs_seen} pairs, {hits_seen} hits, differ (reading, name, text, wanted): {bad[:3]!r}")
# The search of R5 costs the length of the name times the length of the text
# and nothing else (r5_finds): each name on whole copies of a text made for it.
# Names of 200 different digit words and of 1,000 different characters hold
# that no step scans the text for its word again. The last text is read twice
# (name_fold, Replikanti/interviewscam#97), so its folds are double as long.
try:
    m, k = "ミ", "ミ\u3099"
    numbers = " ".join(str(n) for n in range(1000, 1200))
    han = [chr(0x4E00 + n) for n in range(1_000)]
    crafted = ((" ".join([k] * 16), (k + " \u20d2") * 15 + "ミx "),
               (" ".join([k + "I"] * 16), "\u3164ミII" * 16 + "x "),
               (" ".join(["II"] * 16), "\u3164I\u3164I" * 16 + "I" * 64 + "x "),
               (" ".join("I" * 200), "I\u3164" * 199 + "I" * 400 + "x "),
               (" ".join([k + "I"] * 200), "\u3164ミII" * 200 + "x "),
               (" ".join([m] * 16), (k + "\u3164") * 15 + "ミx "),
               (" ".join(["10"] * 16), "\u31641\u31640" * 15 + "x "),
               ("10 Avery", "10" * 50_000 + " x"),
               ("Avery 11 11 11 Smith", "Avery" + "\u31641" * 50_000 + " x"),
               ("11 " * 9 + "Smith", "\u31641" * 60 + " x"),
               (numbers + " Smith", numbers + " x " + "\u31641" * 49_500),
               ("".join(han) + " Smith", "".join(han) + " x " + "\u31641" * 49_500),
               (" ".join(han) + " Smith", " ".join(han) + " x " + "\u31641" * 49_000),
               ("Bodogohom".replace("o", "o\u0329"), "Bodogohom".replace("o", "o" + "\u20d2" * 2_000) + "x "),
               (numbers + " Smith", numbers + " x " + "10\u02bc " * 24_750))
    got = []
    for name, text in crafted:
        text *= max(1, round(100_000 / len(text)))
        patterns = sc.r5_patterns(name)
        variants = {(text, r): sc.word_variants(text, r) for r in range(len(sc.NAME_READINGS))}
        start = time.process_time()
        hit = sc.r5_reading(patterns, text, variants)
        got.append((hit, round(time.process_time() - start, 3)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = [(repr(exc), 99)]
row("name-r5-cost", all(hit is None and seconds < 5 for hit, seconds in got),
    f"got (reading, seconds) {got!r}")
# A name that ends in an invisible after a character the fold reads as ending
# in a mark (U+4E00, a voiced kana): found at R0 before a next word, with the
# invisible and without it, which is why R18 lets it stand.
try:
    bad = [(ascii(n), got) for n in ("例 健一\U000e0100", "例 ミガ\ufe0f", "例 ミー\u200b")
           for got in ((r5(n, n), r5(n, n[:-1])),) if got != (0, 0)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = repr(exc)
row("name-r5-invisible-end", not bad, f"not read at R0 (name, with it and without): {bad!r}")
# A name with an invisible is also searched without it past R0
# (word_variants, Replikanti/interviewscam#98). name-r5-invisible: the reading
# of R5 and those of name_pattern, which never sees the invisible, per name
# and text: a selector at each place of a two-character word, before a next
# word also in the text, then a name that a stroke reading, a drawn one or
# only V3 finds, a name that only its form as written finds, and a filler,
# which stays in the name. The last pair is the name's wide case: U+4E00 at
# its end reads as a space, with a selector after it and without one.
# name-r5-invisible-classes: every invisible but the four fillers leaves the
# name with the form it has without it.
try:
    VS, RTL = "\U000e0100", "Placeh\u05d5\u05e1der x"
    cases = [(f"例{VS}示 Page", "例示 P\u0430ge", 1, [1, 2, 3]),
             (f"例示{VS} Page", "例示 P\u0430ge", 1, [1, 2, 3]),
             (f"Page 例示{VS}", "P\u0430ge 例示", 1, [1, 2, 3]),
             (f"Page 健一{VS}", "P\u0430ge 健一 x", 1, [1, 2, 3]),
             (f"Page 健一{VS}", f"P\u0430ge 健一{VS} x", 1, [1, 2, 3]),
             (f"例{VS}示 Ivan", "例示 lvan x", 3, [3]),
             ("Ri\ufe0fley Placeholder", f"Riley {RTL}", 4, [4, 5, 6]),
             ("Ri\ufe0fley Placeholder", f"R|ley {RTL}", 6, [6]),
             ("Avery 1\u200b0", "Avery Lo x", 1, []),
             ("Riley\u3164Example", "RileyEx\u0430mple x", None, [1, 2, 3]),
             (f"Page 健一{VS}", "P\u0430ge 健 x", 1, [1, 2, 3]),
             ("Page 健一", "P\u0430ge 健 x", 1, [1, 2, 3])]
    bad = [(ascii(n), ascii(t), got) for n, t, *want in cases
           for got in ([r5(n, t), hits(n, t)],) if got != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    cases, bad = [], repr(exc)
row("name-r5-invisible", bad == [], f"{len(cases)} cases, wrong (name, text, [R5, name_pattern]): {bad!r}")
try:
    plain = sc.word_variants("Riley Example", 1, True)
    held = {cp: plain <= sc.word_variants(f"Ri{chr(cp)}ley Example", 1, True) for cp in sc.INVISIBLE}
    bad = [f"U+{cp:04X}" for cp in held if held[cp] == (cp in FILLERS)]
    got = (len(bad), bad[:5], sum(held.values()))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-r5-invisible-classes", isinstance(got, tuple) and got[0] == 0 and got[2] > 0,
    f"got (members wrong, the first of them, invisibles left out of the name) {got!r}")
# The names of the pass- rows of records-persona that have a space, each in
# plain text (R0) and with each filler for its spaces (R1).
try:
    names = ("Q R S T U V W X Y Z Q R S T U V W X Y Z", "ミガ\u20d2 Page", "Page Zoe\u20d2",
             "Page ミガ\u3099",
             "María de los Ángeles Example de la Placeholder y García de la Fixture",
             "João Pedro da Conceição de Example e Silva dos Santos Placeholder",
             "Abd al-Rahman bin Example bin Abd al-Aziz bin Placeholder al-Fixture",
             "عَلِيُّ مِثَالٍ نَمُوذَجٍ", "Ade\u0329bo\u0329la Olus\u0329o\u0329la\u0329 Exampleton",
             "שִׁמְעוֹן דֻּגְמָה", "프런트 예시")
    bad = [(n, got) for n in names
           for got in (tuple(r5(n, n.replace(" ", s)) for s in (" ", *map(chr, FILLERS))),)
           if got != (0, 1, 1, 1, 1)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = repr(exc)
row("name-r5-real-shapes", not bad, f"read wrong (name, plain and per filler) {bad!r}")
# The D10 label takes no filler for its spaces, in any reading: only the
# steps of R5 (r5_steps) do, so a label drawn with one stays missing.
try:
    label = " " + sc.PERSONA_LABEL
    got = [(r, t) for r in range(len(sc.NAME_READINGS))
           for t in (label, *(label.replace(" ", chr(cp)) for cp in FILLERS))
           if bool(sc.label_pattern(r).match(sc.name_fold("Avery" + t, r, drawn=True), 5)) != (t == label)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-filler-label", got == [], f"read wrong (reading, text) {got!r}")
# A digit word of a name with a 0 or 1 (Replikanti/interviewscam#94).
try:
    def found(name, text):
        return hits(name, text), sc.r5_reading(sc.r5_patterns(name), text)

    pairs = [(0x3164, f"{i:02}") for i in range(100)]
    pairs += [(cp, w) for cp in FILLERS for w in ("01", "2010")]
    bad = [(f"U+{cp:04X}", w) for cp, w in pairs
           if found(f"Avery {w}", f"Ask Avery{chr(cp)}{w} x") != ([1, 2, 3], 1)]
    got = (len(bad), bad[:3])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-digit-word-fillers", got == (0, []), f"got (missed of 108, first) {got!r}")
F = "\u3164"
cases = [("Agent 2010 Smith", f"Agent{F}2010{F}Smith", [1, 2, 3], 1),
         ("10 Avery", f"Ask 10{F}Avery x", [1, 2, 3], 1),
         ("A. 10", f"A.{F}10", [0, 1, 2, 3], 1),
         ("10", f"x{F}10{F}y", [1, 2, 3], 1),
         ("Avery 10", "Avery 10 x", [0, 1, 2, 3], 0),
         ("Avery 10", f"Avery {F}10 x", [0, 1, 2, 3], 0),
         ("Avery 10", f"Avery 10{F}x", [1, 2, 3], 1),
         ("Avery 10", f"\u0410very 1{F}0", [1, 2, 3], 1),
         ("Avery 101", f"Avery{F}1\u200b01", [1, 2, 3], 1),
         ("\u041b\u0443\u043a\u0430 10", f"\u043b\u0443\u043a\u0430{F}10", [1, 2], 1),
         ("Ivan 10", f"lvan{F}10", [3], 3),
         ("Riley Placeholder 10", f"Riley Placeh\u05d5\u05e1der{F}10", [4, 5, 6], 4),
         ("Riley Placeholder 10", f"R|ley Placeh\u05d5\u05e1der{F}10", [6], 6),
         ("Billy", f"Bi{F}11{F}y", [1, 2, 3], 1), ("Bill", f"Bi{F}11", [1, 2, 3], 1),
         ("Billy 10", f"Bi{F}11{F}y{F}10", [1, 2, 3], 1),
         ("Agent 42", f"Agent{F}42", [1, 2, 3], 1),
         ("Avery 10", f"Avery{F}Lo x", [1, 2], 1),
         ("Avery 10", "Avery Lo x", [], None), ("Avery 10", "Avery IO x", [], None),
         ("Avery 10", f"Avery{F}110{F}x", [], None), ("10 Avery", f"101{F}Avery", [], None),
         ("Avery 10", f"Avery{F}100", [], None), ("Avery 10", f"Avery{F}10x", [], None),
         ("Avery 10", "Avery10", [], None), ("Avery 10", f"Avery{F}12", [], None),
         ("Agent 10 11", f"Agent{F}10{F}11", [1, 2, 3], 1),
         ("101 Avery", f"Ask 10\u200b1{F}Avery x", [1, 2, 3], 1),
         ("Avery 10", f"Avery{F}\u4e2810{F}x", [3], 3),
         ("Avery 10", "Avery lo\u0329 si", [1, 2], 1)]
try:
    got = [(n, t, found(n, t)) for n, t, *want in cases if found(n, t) != tuple(want)]
    if not labelled("Avery 10", f"Avery{F}10{L}"):
        got.append("the label after the digit word")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-digit-word-edges", got == [], f"{len(cases)} cases, wrong: {got!r}")
try:
    near = f"(?<={sc.APART})"
    got = {n: [r for r in range(len(sc.NAME_READINGS))
               if near in sc.name_pattern(n, r).pattern
               or r and any(kind == "digits" for steps in sc.r5_patterns(n)[r] for kind, _ in steps)]
           for n in ("Avery 10", "Avery Exampleton", "Agent 42", "Avery 1", "Avery10")}
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-digit-word-only", got == {"Avery 10": [1, 2, 3, 4, 5, 6], "Avery Exampleton": [],
                                    "Agent 42": [], "Avery 1": [], "Avery10": []},
    f"got (name, readings with the second spelling) {got!r}")
# The text for "Avery 11 Smith" is for a word of "1"s that is not the last word:
# in R3 its letters are also strokes, which stand for a space, so re tries more
# ways than the text is long (LinearPattern, Replikanti/interviewscam#91; the
# long texts of that kind are in name-linear-cost).
# The digit-words text holds the digits themselves next to a mark drawn
# apart: each word must have one way to match there, or the time doubles
# per word.
try:
    got = []
    long = [("Avery 10", text) for text in ((f"Avery{F * 100_000}10x ") * 2,
                                            f"Avery {'10' * 100_000}{F}x",
                                            f"Avery{f'{F}1' * 100_000}x")]
    digit_words = ("10 " * 21 + "Smith", "10\u0329 " * 21 + "x")
    for name, text in (*long, ("Avery 11 Smith", f"Avery{f'{F}1' * 3_000} x"), digit_words):
        variants = {(text, r): sc.word_variants(text, r) for r in range(len(sc.NAME_READINGS))}
        folds = [sc.name_fold(text, r) for r in range(len(sc.NAME_READINGS))]
        patterns = sc.r5_patterns(name)
        start = time.process_time()
        hit = (sc.r5_reading(patterns, text, variants),
               [r for r, f in enumerate(folds) if f and sc.name_pattern(name, r).search(f)])
        got.append((hit, round(time.process_time() - start, 3)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-digit-word-cost", isinstance(got, list) and all(h == (None, []) and s < 5 for h, s in got),
    f"got (found, seconds) {got!r}")
# The second reading of a text (Replikanti/interviewscam#97, ADR-0004 part 5
# amendment). name-second-reading: the readings of name_pattern and the one
# of R5 per name and text; the labelled case has the label after the name
# and digits next to a modifier letter elsewhere, which stays labelled in
# both readings. name-second-reading-classes: per member, derived under the
# running Python, every modifier letter (Lm) that reads as no letter next to
# "Avery 10" as next to "Avery 42", every invisible but the Hangul fillers on
# both sides of a digit pair inside a word, and every Greek and Cyrillic
# capital, doubled, with a filler for the space (U+03F9 only in R5, R3: NFKC
# turns its small letter into a sigma in the name, while the text reads "c").
# -only-where-needed: ordinary text is read once. -keeps-first: the second
# reading only adds to the fold. -cost: the test whether to read twice stays
# linear. U+0345 and the letters that hold it (U+1FB3, U+1FBC) read as no
# iota, as in the first reading (fix round 1, review finding 2). The Corin
# and "BI" cases (fix round 1, QA) hold each filler as a blank, an invisible
# before the first digit, a capital that makes the digits letters, a text
# where both readings have one digit run but other digits, and a Cherokee
# capital, which the case fold keeps and str.lower does not.
# name-second-reading-longer-name: rule 4 on a page that shows the name of a
# persona and an alias inside it, each with its label, has no finding; with
# the name shown bare next to it both are found, and with the alias bare it
# alone (fix round 1, review finding 1). The names hold digits next to a
# letter outside ASCII, a right-to-left word, or a letter whose mark the
# table reads together with it, where also the first reading missed the name,
# or both ("Riley Ḫanë10"), where each reading needs its own pattern. From
# Replikanti/interviewscam#69 the name's own pattern finds Ḫana, whose mark reads
# as nothing; Jon + U+0C02, which reads as "jono", still needs the others. The
# same holds with another separator between the words and in another case
# (fix round 3, QA).
Z, Q, RTL = "\u200b", "\u02bc", "Riley Placeh\u05d5\u05e1der"
second = [("Avery 10", f"Avery 10{Q}s", [1, 2, 3], 1), ("Avery 10", f"Avery 10{Q}", [1, 2, 3], 1),
          ("10 Avery", "\u02bb10 Avery", [1, 2, 3], 1),
          ("Avery 10", f"Avery {Q}10", [1, 2, 3], None),
          ("Avery 10", f"Av{F}ery 10{Q}s", [1, 2, 3], 1),
          ("Avery 10", f"Avery 1{Z}0", [0, 1, 2, 3], 0),
          ("Avery Lo", "Avery\ufe0f10", [1, 2, 3], 1),
          ("Лука 42", f"ЛУКА{F}42", [2], 2), ("Αλέξης 42", f"ΑΛΈΞΗΣ{F}42", [2], 2),
          ("Лука Петров", f"ЛУКА{F}ПЕТРОВ", [0, 2], 2), ("Ян Петров", f"ЯН{F}ПЕТРОВ", [2], 2),
          ("Лука Петров", f"ЛУКА ПЕТРОВ{Q}s", [2], 2), ("Лука", f"ЛУКА{Q}s", [2], 2),
          ("Άννα", "Ask Anna x", [], None),
          ("Billy", f"Bi{Z}11{Z}y", [1, 2, 3], 1), ("Billy", f"Bi{Z}{Z}11{Z}{Z}y", [1, 2, 3], 1),
          ("Bill", f"Bi{Z}11", [1, 2, 3], 1), ("Lloyd Page", f"11{Z}oyd Page", [1, 2, 3], 1),
          ("Avery 10 Smith", f"Avery{F}10|Smith", [3], 3),
          ("Avery 10 Smith", f"Avery{F}10\u01c0Smith", [3], 3),
          ("Avery 10", f"Avery{F}|10{F}x", [3], 3), ("Avery 10", f"Avery{F}110|Smith", [], None),
          ("Avery 10", f"Avery Lo{Q}s", [], None), ("Avery 10", f"Avery 110{Q}s", [], None),
          ("Riley Placeholder 10", f"{RTL} 10{Q}s", [4, 5, 6], 4),
          ("Avery Li", f"Avery 11{Q}s", [3], 3),
          (f"Avery 10{Q}s", "Avery lo's x", [1, 2, 3], 1),
          (f"Riley Placeholder 10{Q}", f"{RTL} lo' x", [4, 5, 6], 4),
          ("Avery Exampleton", f"Exampleton 10{Q}s Avery", [], None),
          ("Ali", "Ask Al\u0345 x", [], None), ("Ali", "Ask Al\u0345 Л x", [], None),
          ("Kai", "Ask K\u1fb3 Л x", [], None), ("Kai", "Ask K\u1fbc x", [], None),
          *(("Corin 10 Vale", f"Corin{chr(cp)}10|Vale", [3], 3) for cp in FILLERS),
          ("Corin 10", f"Corin {Z}10{Q}s", [1, 2, 3], 1), ("Bill", f"BI{Z}11", [2, 3], 2),
          ("Corin 10", f"Corin 10{Q}s and Ke{Z}11", [1, 2, 3], 1),
          ("\u13a0orin 10", f"\u13a0orin 10{Q}s", [1, 2, 3], 1)]
try:
    got = [(n, t, found(n, t)) for n, t, *want in second if found(n, t) != tuple(want)]
    got += [(n, "labelled", labelled(n, n + L + f" of {Q}10 x")) for n in ("Avery 10", "Лука 42")
            if labelled(n, n + L + f" of {Q}10 x") != hits(n, n + L + f" of {Q}10 x")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading", got == [], f"{len(second)} cases, wrong: {got!r}")
longer = [("Riley Zoë2010", "Riley"), ("Placeholder José01", "Placeholder"),
          ("Саша Петров1990", "Саша"), ("Riley 山田01", "Riley"), (f"Avery 10{Q}s", "Avery 10"),
          ("Riley \u05d0\u05d110", "Riley"), ("Лука ガク7", "Лука"), ("Ðorđe Ḫana", "Ðorđe"),
          ("Riley ガク7", "Riley"), ("Riley Ḫana", "Riley"), ("Riley Ḫanë10", "Riley"),
          ("Riley Jon\u0c02", "Riley")]


def flagged(name, alias, more="", shown=None):
    record = types.SimpleNamespace(
        section="reports", rel="content/reports/persona-1.md", data={}, artifacts=[],
        params={"name_type": "persona", "name": name, "aliases": [alias]})
    page = sc.parse_render_page(f"<!doctype html><html lang=en><head><title>x.</title></head><body>"
                                f"<h1>{shown or name}{L}</h1><p>{alias}{L}</p><p>{more}</p></body></html>")
    return [m[1] for p in sc.persona_label_problems(page, [record])
            if (m := re.search(r"the params\.(\S+) .* renders without", p))]


try:
    got = [(n, a, out) for n, a in longer
           if (out := (flagged(n, a), flagged(n, a, f"Ask {n} x"), flagged(n, a, f"Ask {a} x")))
           != ([], ["name", "aliases[0]"], ["aliases[0]"])]
    # The separators and the periods of initials as name_pattern takes them,
    # and the name in capitals or in small letters.
    for n, a, texts in (("Quinn José10", "Quinn", ("Quinn-José10", "Quinn.José10", "Quinn_José10",
                                                   f"Quinn{F}José10", "QUINN-JOSÉ10", "quinn-josé10")),
                        ("Ḫ. José10 Vale", "Vale", ("Ḫ.José10-Vale",)),
                        (f"Bi{Z}11{Z}y Петров1990", f"Bi{Z}11{Z}y", (f"BI{Z}11{Z}Y ПЕТРОВ1990",)),
                        ("İvan Riley Петров1990", "İvan", ("i\u0307van riley.петров1990",)),
                        (f"Riley Bi{Z}11{Z}y", "Riley", (f"Riley-Bi{Z}11{Z}y",))):
        for t in texts:
            out = (flagged(n, a, "", t), flagged(n, a, f"Ask {t} x", t), flagged(n, a, f"Ask {a} x", t))
            if out != ([], ["name", "aliases[0]"], ["aliases[0]"]):
                got.append((n, t, out))
    # A full stop inside the name and a mark on it: U+032E and U+20D2 end the
    # sentence there, so the alias is bare (Replikanti/interviewscam#69, ADR-0004
    # part 5 file i, weak point (f)); U+0331 draws nothing apart. The label of a
    # name with a lone letter and such a mark covers its alias.
    for shown, want in ((f"Quinn.{c}Jos\u00e910", w) for c, w in (("\u032e", ["aliases[0]"]), ("\u20d2", ["aliases[0]"]), ("\u0331", []))):
        if (out := flagged("Quinn.Jos\u00e910", "Quinn", "", shown)) != want:
            got.append((ascii(shown), out))
    for n, a in (("Riley A\u032e", "Riley"), ("J \uc73c\u032e Riley", "Riley")):
        out = flagged(n, a), flagged(n, a, f"Ask {n} x"), flagged(n, a, f"Ask {a} x")
        if out != ([], ["name", "aliases[0]"], ["aliases[0]"]):
            got.append((ascii(n), out))
    # Inside a longer word the name is none, so its label covers nothing (with
    # a Cyrillic o, so R0, which has no further pattern, does not report first;
    # the period of the title keeps it off the name, which R0 would report
    # too). As a word of its own the name covers the alias.
    for before, want in (("Mac", ["aliases[0]"]), ("Mac ", [])):
        out = flagged("Riley Zoë2010 Smith", "Zoë2010", f"{before}Riley Z\u043eë2010 Smith{L}")
        if out != want:
            got.append((before, out))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-longer-name", got == [],
    f"{len(longer)} pairs, wrong (labelled, name bare, alias bare): {got!r}")
try:
    signs = [chr(cp) for cp in range(sys.maxunicode + 1) if unicodedata.category(chr(cp)) == "Lm"
             and not re.search(r"\w", sc._skeleton(chr(cp), False, True).translate(sc.LM_AS_SPACE))]
    unseen = [chr(cp) for cp in sorted(sc.INVISIBLE) if cp not in FILLERS]
    capitals = [chr(cp) for cp in range(0x370, 0x530) if unicodedata.category(chr(cp)) == "Lu"]
    bad = [c for c in signs if found("Avery 10", f"Avery 10{c}s") != found("Avery 42", f"Avery 42{c}s")]
    # A sign that reads as another character than a separator may join both
    # names alike, so the comparison alone would pass with none found.
    seen = sum(found("Avery 10", f"Avery 10{c}s")[1] is not None for c in signs)
    bad += [c for c in unseen if found("Billy", f"Bi{c}11{c}y") != ([1, 2, 3], 1)]
    for c in capitals:
        reads, at = found((c + c).lower() + " 42", f"{c}{c}{F}42")
        if at is None or bool(reads) != (c != "\u03f9"):
            bad.append(c)
    # U+0345 and the letters that hold it, over all of Unicode: no iota.
    iotas = [c for c in map(chr, range(sys.maxunicode + 1)) if "\u0345" in unicodedata.normalize("NFD", c)]
    bad += [c for c in iotas if sc.small_letters(c) != c.lower()]
    got = ([f"U+{ord(c):04X}" for c in bad], len(signs), seen, len(unseen), len(capitals),
           len(iotas))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-classes", isinstance(got, tuple) and got[0] == [] and all(got[1:]),
    f"got (members read wrong, modifier letters, found among them, invisibles, capitals, "
    f"letters with U+0345) {got!r}")
try:
    got = [t for t in ("", "Ke11y", "2026-11-01", "é1 x", "10's", "café 10 – 12",
                      "Al\u0345", "K\u1fb3")
           if sc.reads_twice(t, False) or sc.reads_twice(t, True)]
    got += [r for r, want in ((False, False), (True, True)) if sc.reads_twice("ЛУКА", r) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-only-where-needed", got == [], f"read wrong {got!r}")
try:
    texts = [t for _, t, *_ in second]
    folds = [(t, r, sc.name_fold(t, r), sc.name_fold(t, r, name=True)) for t in texts for r in R]
    got = ([(t, r) for t, r, both, one in folds if not both.startswith(one)],
           sum(both != one for _, _, both, one in folds) > 0)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-keeps-first", got == ([], True), f"got (first fold lost, any read twice) {got!r}")
try:
    got = []
    for text in (Z * 60_000, "é" + "1" * 60_000 + "x", "é" + f"1{Z}" * 3_000 + "x"):
        start = time.process_time()
        sc.reads_twice(text, True)
        got.append(round(time.process_time() - start, 3))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-cost", isinstance(got, list) and all(s < 5 for s in got), f"seconds {got!r}")
# An apostrophe next to a lone letter of a name (Replikanti/interviewscam#101,
# ADR-0004 part 5 amendment): name_pattern takes it where it takes the period
# of an initial. name-apostrophe: the readings of name_pattern and the one of
# R5, which has patterns of its own, per name and text: U+0027 and U+2019 in
# either place, the lone letter first, last, in the middle and on both sides, a
# possessive, a real initial next to a joined letter, a run after the
# apostrophe, an invisible and a mark next to it, look-alike letters, and a
# right-to-left name. -members: the 20 characters of a name that stand for an
# apostrophe, in the name (R0 to R3 on a text with U+0027) and in the text (R1
# to R3); a letter the table reads as one stays inside its token. -none: no
# match in ordinary copy, in a longer word, or for the spellings that stay
# unread (ADR-0004: a lone letter alone, and no separator at all). -keeps: the
# spellings found before the change, and the label after "Te'o.", whose period
# the name takes. -only-where-needed: another name has no second spelling.
# -longer-name: rule 4 as in name-second-reading-longer-name. -cost: linear in
# the text; a word with two ways to match would double the time per word, and
# strokes in the run after the apostrophe would make it quadratic.
# Fix round 1: -other-side: the apostrophe before the lone letter after a space
# and at either end of the name, a backslash of a broken escape before it, and
# the same in a right-to-left name, whose drawn order turns the side around; a
# letter with an apostrophe on each side needs one of them in the text ("Rock n'
# Roll"), and a name with one of each kind is found with both or with a period;
# an underscore is a separator next to the apostrophe as between other words; a
# name with an apostrophe only after one letter and only before another needs
# both; a stroke stands for the space of a voiced kana here as before a period;
# an apostrophe at its end is read in V1 to V3 where the text around it is
# right to left too, and in R0 to R3 everywhere. The other rows have cases of
# these forms, and the label counts after the period of a joined initial at the
# end ("Sean O'B.", fix round 2) and of a longer last word of such a name
# ("Sean O'Neil Jr.", fix round 3; so it does for "Sean Jr.", #91); in -none a
# quote before a word is no apostrophe of the name, and the initial of
# "Vasil' K." keeps its period.
C = "\u2019"
HE = "\u05d2'\u05d5\u05df Example"
apostrophe = [("Sean O'Neil", "Sean O'Neil", STORED, 0), ("Sean O'Neil", f"Sean O{C}Neil", STORED, 1),
              (f"Sean O{C}Neil", "Sean O'Neil", STORED, 1), (f"Sean O{C}Neil", f"Sean O{C}Neil", STORED, 0),
              ("D'Angelo Smith", f"D{C}Angelo Smith", STORED, 1), ("Taylor Te'o", f"Taylor Te{C}o", STORED, 1),
              ("Ng'ang'a", f"Ng{C}ang{C}a", STORED, 1), ("Rock'n'Roll HR", f"Rock{C}n{C}Roll HR", STORED, 1),
              ("O'Neil", "O'Neil", STORED, 0), ("Riley's", f"Riley{C}s", STORED, 1),
              ("\u0412'\u044f\u0447\u0435\u0441\u043b\u0430\u0432 Example",
               f"\u0412{C}\u044f\u0447\u0435\u0441\u043b\u0430\u0432 Example", [0, 2, 3], 2),
              ("M. O'Neil", f"M. O{C}Neil", STORED, 1), ("M. O'Neil", "M O'Neil", [], None),
              ("Sean O'Neil", "Sean O' Neil", STORED, None), ("Sean O'Neil", "Sean O''Neil", STORED, None),
              ("Sean O'Neil", "Sean O'Neil's", STORED, 0), ("Sean O'Neil", f"SEAN O{C}NEIL", [0, 2, 3], 2),
              ("Sean O'Neil", f"Sean O{Z}'{Z}Neil", STORED, 0),
              ("Sean O'Neil", "Sean O\u20d2'Neil", [1, 2, 3], 1),
              ("Sean O'Neil", "Sean \u041e'Neil", [1, 2, 3], 1), ("Sean O'Neil", "Sean 0'Neil", [1, 2, 3], 1),
              ("Sean O'Neil", "Sean O'Ne|l", [3], 3), ("Sean I'Anson", "Sean |'Anson", [3], 3),
              ("Sean I'Anson", "Sean l'Anson", [3], 3),
              (HE, HE, [0, 1, 2, 3, 4, 5, 6], 0), (HE, HE.replace("'", "\u05f3"), [1, 2, 3, 4, 5, 6], 1)]
try:
    got = [(n, t, found(n, f"Ask {t} about it")) for n, t, *want in apostrophe
           if found(n, f"Ask {t} about it") != tuple(want)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe", got == [], f"{len(apostrophe)} cases, wrong: {got!r}")
HW, HD, HS = "\u05d5\u05df\u05dc", "\u05d3", "\u05e9\u05dc\u05d5\u05dd"
ALL = [0, 1, 2, 3, 4, 5, 6]
other_side = [(n, n, STORED, 0) for n in ("Riley van 't Example", "Rock 'n Roll", "'t Example", "Riley P'",
                                           "Rock 'n'", "'t", "'n'", "\u30ac 't Example")]
other_side += [(n, n.replace("'", C), STORED, 1) for n in ("Riley van 't Example", "Rock 'n Roll", "'t Example",
                                                           "Riley P'")]
other_side += [(n.replace("'", C), n, STORED, 1) for n in ("Riley van 't Example", "Rock 'n Roll", "'t Example",
                                                           "Riley P'")]
other_side += [("'t Example", "Riley van 't Example", STORED, 0),
               ("Riley van 't Example", "RILEY VAN 'T EXAMPLE", [0, 2, 3], 0),
               ("Riley van 't Example", "Riley van't Example", STORED, None),
               ("Riley van 't Example", "Riley van ' t Example", STORED, None),
               ("Riley van 't Example", "Riley van \\'t Example", STORED, 0), ("'t Example", "\\'t Example", STORED, 0),
               ("Riley P'", "Riley P\\'", STORED, 0), ("Riley P'", f"Riley P{Z}'", STORED, 0),
               ("Riley P'", "Riley P\u20d2'", [1, 2, 3], 1),
               ("Riley van 't Example", "Riley van \u2032t Example", [1, 2, 3], 1),
               ("Riley van 'I Example", "Riley van '| Example", [3], 3), ("Rock 'n'", "Rock 'n", STORED, None),
               ("Rock 'n'", "Rock n'", STORED, None),
               *(("Rock 'n' Roll", t, STORED, None) for t in ("Rock n' Roll", "Rock 'n Roll", f"Rock n{C} Roll")),
               ("Rock 'n' Roll", "Rock 'n' Roll", STORED, 0), ("'n' Example", "n' Example", STORED, None),
               ("Sean O'Neil 'n Co", f"Sean O{C}Neil {C}n Co", STORED, 1), ("Te'o 'n Co", "Te'o N. Co", STORED, None),
               ("Sean P' van 't Example", f"Sean P{C} van {C}t Example", STORED, 1),
               ("'t Riley P'", "'t Riley P'", STORED, 0),
               ("\u304c\u3099 't Example", "\u304c| 't Example", [3], None),
               ("Sean O'Neil", "sean_o'_neil", STORED, None), ("Sean O'Neil", f"Sean O{C}_ _Neil", STORED, None),
               ("Riley van 't Example", "riley_van_'t_example", STORED, None),
               ("'t Example", "'_t_example", STORED, None),
               ("Sean O'Neil", "Sean O\\'Neil", STORED, 0), ("Te'o Smith", "Te\\'o Smith", STORED, 0),
               (f"{HD}' {HW}", f"{HD}' {HW}", ALL, 0), (f"{HW} '{HD} {HW}", f"{HW} '{HD} {HW}", ALL, 0),
               (f"{HW} {HD}'", f"{HS} {HW} {HD}' {HS}", ALL, 0), (f"'{HD} {HW}", f"{HS} '{HD} {HW} {HS}", ALL, 0),
               (f"{HW} {HD}'", f"{HW} {HD}'", STORED, 0), (f"'{HD} {HW}", f"'{HD} {HW}", STORED, 0)]
initial_last = [("Sean O'B.", "Sean O'B.", STORED), ("Sean O'B.", f"Sean O{C}B.", STORED),
                ("Sean O'B.", "Sean O'B", STORED), ("Sean O'B.", "Sean O'B\u20d2.", [1, 2, 3]),
                ("Sean O'B", "Sean O'B.", []), ("Sean B.", "Sean B..", []),
                ("Sean O'Neil Jr.", "Sean O'Neil Jr.", STORED), ("Riley Te'o Sr.", f"Riley Te{C}o Sr.", STORED),
                ("Sean O'Neil Jr.", "Sean O'Neil Jr", STORED), ("Sean O'Neil", "Sean O'Neil.", []),
                ("Sean O'Neil B.", "Sean O'Neil B..", []), ("Sean Jr.", "Sean Jr.", STORED)]
try:
    got = [(n, t, found(n, f"Ask {t} about it")) for n, t, *want in other_side
           if found(n, f"Ask {t} about it") != tuple(want)]
    # The label stands after the apostrophe of a name's end, which the match takes.
    got += [(n, labelled(n, f"Ask {n}{L}")) for n in ("Riley P'", "Rock 'n'", "'t Example", "Riley van 't Example")
            if labelled(n, f"Ask {n}{L}") != STORED]
    got += [(n, t, labelled(n, f"Ask {t}{L}")) for n, t, want in initial_last if labelled(n, f"Ask {t}{L}") != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-other-side", got == [], f"{len(other_side)} cases, wrong: {got!r}")
MARKS = [chr(cp) for cp in (0x27, 0x60, 0xB4, 0x2F4, 0x384, 0x55A, 0x55B, 0x55D, 0x5F3, 0x1FBD, 0x1FBF, 0x1FFE,
                            0x2018, 0x2019, 0x201B, 0x2032, 0x2035, 0x2CFF, 0xFF07, 0xFF40)]
try:
    got = [sorted({chr(cp) for cp in sc.apostrophes()} | {"'"}) == MARKS and set(sc.apostrophes().values()) == {"'"}]
    got += [f"name with U+{ord(c):04X}" for c in MARKS if hits(f"Sean O{c}Neil", "Ask Sean O'Neil x") != STORED]
    got += [f"text with U+{ord(c):04X}" for c in MARKS
            if not {1, 2, 3} <= set(hits("Sean O'Neil", f"Ask Sean O{c}Neil x"))]
    got += [(n, r) for n in ("\u05d9\u05e2\u05dc Example", "Ka\u02bbi Example") for r in R
            if hits(n, f"Ask {n} x") != ([0, 1, 2, 3, 4, 5, 6] if "\u05d9" in n else STORED)
            or C in sc.name_pattern(n, r).pattern]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-members", got == [True], f"got (the 20 characters, then wrong) {got!r}")
apart = [("A'Court", ("a court", "a 'court'", "a-court", "acourt", "plan A: court")),
         ("Riley's", ("Riley s", "Rileys")), ("Te'o", ("te'os", "te'osmith")),
         ("Te'o Smith", ("te'osmith", "teo smith")), ("M. Smith", ("M'Smith", f"M{C}Smith", "M Smith")),
         ("O'Neil", ("MacO'Neil", "O'Neils")), ("Sean O'Neil", ("Sean O Neil", "Sean ONeil", "sean-o-neil")),
         ("Sean O'Neil", ("Sean O 'Neil", "sean o 'neil'")), ("Vasil' K.", ("Vasil' K", f"vasil{C} k", "Vasil K")),
         ("Riley van 't Example", ("Riley van t Example", "Riley can't example", "Riley van 'the' example")),
         ("Rock 'n' Roll", ("rock n roll", "rock and roll")),
         ("Rock 'n Roll", ("rock n roll", "rock and roll", "rock 'on' roll", "rock 'n rolls")),
         ("'t Example", ("can't example", f"isn{C}t example", "t example", "a t-example", "'at example", "'example'")),
         ("Riley P'", ("Riley P", "Riley P's", "Riley Page'", "'Riley P", "Riley P: 'yes'"))]
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, texts in apart for t in texts if hits(n, f"Ask {t} x")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-none", got == [], f"found {got!r}")
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t in (("Sean O'Neil", "Sean O. Neil"), ("Te'o Smith", "te'o.smith"),
                                                      ("Dell'Acqua", "DellAcqua"), ("Dell'Acqua", "Dell Acqua"),
                                                      ("Sa'ad Example", "Sa ad Example"))
           if hits(n, f"Ask {t} x") != STORED]
    got += [labelled("Taylor Te'o", f"Taylor Te'o.{L}")] if labelled("Taylor Te'o", f"Taylor Te'o.{L}") != STORED else []
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-keeps", got == [], f"lost {got!r}")
try:
    got = [(n, r) for n in ("Dell'Acqua", "Sa'ad Example", "M. Smith", "Avery Exampleton", "Vasil' K.",
                              "'Riley' Example", "Riley 'Zo Example", "M. 'Zo' Smith") for r in R
           if C in sc.name_pattern(n, r).pattern]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-only-where-needed", got == [], f"a second spelling for {got!r}")
try:
    got = []
    for n, a, texts in (("Sean O'Neil", "Sean", (f"Sean O{C}Neil", "SEAN O'NEIL")),
                        (f"Sean O{C}Neil", "Sean", ("Sean O'Neil", f"SEAN O{C}NEIL")),
                        ("Taylor Te'o", "Taylor", (f"Taylor Te{C}o", "TAYLOR TE'O")),
                        ("Riley van 't Example", "Riley", (f"Riley van {C}t Example", "RILEY VAN 'T EXAMPLE")),
                        ("Rock 'n Roll", "Rock", (f"Rock {C}n Roll",)), ("'t Example", "Example", (f"{C}t Example",)),
                        ("Riley P'", "Riley", (f"Riley P{C}", "RILEY P'")),
                        ("Quinn O'Jos\u00e910", "Quinn", (f"Quinn O{C}Jos\u00e910", "QUINN O'JOS\u00c910"))):
        for t in (n, *texts):
            out = (flagged(n, a, "", t), flagged(n, a, f"Ask {t} x", t), flagged(n, a, f"Ask {a} x", t))
            if out != ([], ["name", "aliases[0]"], ["aliases[0]"]):
                got.append((n, t, out))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-longer-name", got == [], f"wrong (labelled, name bare, alias bare): {got!r}")
try:
    got = []
    for name, text in (("Sean O'Neil", "Sean " + "O'" * 25_000), ("Sean O'Neil", "Sean O" + "'" * 50_000),
                       ("Te'o " * 20 + "Smith", "Te'o. " * 10_000), ("I'Anson", "I'" * 50_000),
                       ("Riley van 't Example", "Riley van" + "'" * 50_000),
                       ("Riley van 't Example", "Riley van " + "' " * 25_000),
                       ("Riley van 't Example", "Riley van" + "\\" * 50_000), ("'t Example", "'" + " " * 50_000),
                       ("'t Example", "' " * 25_000),
                       ("Sean O'Neil", "Sean O'" + "_" * 50_000), ("Sean O'Neil", "Sean O" + "'_" * 25_000),
                       ("Riley van 't Example", "Riley van" + "_" * 50_000),
                       ("Riley van 't Example", "Riley van" + "_'" * 25_000),
                       ("'t Example", "'_" * 25_000), ("'t Example", "'t " * 17_000),
                       ("'I Example", "'" + "|" * 50_000),
                       ("Riley P'", "Riley P" + "\\" * 50_000), ("Riley P'", "Riley P" + "\u20d2" * 50_000)):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [sc.name_pattern(name, r) for r in R]
        start = time.process_time()
        hit = [r for r in R if folds[r] and patterns[r].search(folds[r])]
        got.append((hit, round(time.process_time() - start, 3)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-cost", isinstance(got, list) and all(h == [] and s < 5 for h, s in got),
    f"got (found, seconds) {got!r}")
# A lone letter that the name writes without a period
# (Replikanti/interviewscam#102, ADR-0004 part 5 amendment): it is a word like
# any other. name-lone-word: the readings of name_pattern and the one of R5 per
# name and text: the lone letter first, last, in the middle, every word one, the
# whole name; other scripts, where the table reads a letter as a stroke or as no
# letter only R0 is left (not for U+4E00, name-lone-bar); other separators,
# capitals and quotes; one look-alike
# in the text; a letter with a period or an apostrophe next to one with neither;
# and the four spellings the alias "Sean O Neil" finds. -members: each member of
# LONE_IN_COPY keeps the period rule, and so does a letter that the table reads
# as an ASCII character which is no letter. -none: no match in ordinary copy, in
# a contraction or in a longer word. -period: a name that writes the period needs
# it. -keeps: what was found before with a period, and the label after a lone
# letter or a full stop at the end of the name. -only-where-needed: another name
# has no such letter in its pattern. -longer-name: rule 4 as in
# name-second-reading-longer-name. -cost: linear in the text, also for a name of
# 20 lone letters, where a guard of two alternatives doubles the time per letter
# (the alarm ends such a search, or the suite would hang).
lone_word = [(n, n, STORED, 0) for n in ("김 민수", "辻 Riley", "Riley 辻", "J Example", "Riley J", "Riley J Example",
                                         "Malcolm X", "Aung U", "司 马 光", "王 伟", "辻", "ア Riley", "א Example",
                                         "ক্ রায়", "Riley う", "J 김", "김 J", "J 辻", "X 王", "J 이", "ガ J")]
lone_word += [("א כהן", "א כהן", ALL, 0), ("Б Иванов", "Б Иванов", [0, 3], 0)]
lone_word += [(n, n, [0], 0) for n in ("L Example", "Á Page", "ノ Riley", "ا Example")]
lone_word += [("一 Riley", "一 Riley", STORED, 0)]
lone_word += [("김 민수", "김-민수", STORED, None), ("J Example", "j-example", STORED, None),
              ("J Example", "J.Example", STORED, None), ("J Example", "'J Example'", STORED, 0),
              ("J Example", "J EXAMPLE", STORED, 0), ("Riley J", "Riley J.x", STORED, 0),
              ("辻 Riley", "辻 R\u0456ley", [1, 2, 3], 1), ("井 Riley", "井 R\u0456ley", [1, 2, 3], 1),
              ("ガ Riley", "ガ R\u0456ley", [1, 2, 3], 1), ("J Example", "\u0408 Example", [1, 2, 3], 1),
              ("く Riley", "く R\u0456ley", [1, 2, 3], 1), ("ð Riley", "ð R\u0456ley", [1, 2, 3], 1),
              ("く く Riley", "く く Riley", STORED, 0), ("ð Riley", "ð-Riley", STORED, None),
              ("M. J Example", "M. J Example", STORED, 0), ("M. J Example", "M J Example", [], None),
              ("M O'Neil", f"M O{C}Neil", STORED, 1), ("Sean O Neil", "Sean O Neil", STORED, 0),
              ("Sean O Neil", "sean-o-neil", STORED, None), ("Sean O Neil", "Sean O 'Neil", STORED, None),
              ("Sean O Neil", "Sean O'Neil", STORED, None)]
try:
    got = [(n, t, found(n, f"Ask {t} about it")) for n, t, *want in lone_word
           if found(n, f"Ask {t} about it") != tuple(want)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word", got == [], f"{len(lone_word)} cases, wrong: {got!r}")
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t, want in (
                ("A Page", "a page", []), ("A Page", "A. Page", STORED), ("I Example", "I example", []),
                ("I Example", "i example", []), ("I Example", "I. Example", [0, 2, 3]), ("L Example", "| Example", []),
                ("L Example", "I example", []), ("L Example", "1 example", []), ("L Example", "l example", [0]),
                ("L Example", "L. Example", STORED), ("丨 Riley", "| Riley", []), ("丨 Riley", "丨 Riley", [0, 1, 2]),
                ("З Иванов", "3 иванов", []), ("ノ Riley", "/ Riley", []), ("י Example", "' Example", []),
                ("ו Example", "| Example", []), ("ا Example", "| Example", []),
                ("װ Riley", "װ Riley", [0, 1, 2]), ("ǁ Riley", "ǁ Riley", [0, 1, 2]), ("װ Riley", "װ. Riley", STORED),
                ("J ס", "J ס", [0]), ("J ס", "j o", []), ("ס J", "o,j", []), ("J ʔ", "j ?", []), ("J ו", "j |", []))
            if hits(n, f"Ask {t} x") != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-members", got == [], f"wrong {got!r}")
lone_none = [("Riley A", ("sent Riley a list",)), ("Riley S", ("Riley's list", f"Riley{C}s list")),
             ("T Page", ("can't page", f"can{C}t page")), ("J", ("J x",)), ("J K", ("j,k",)), ("J 7", ("j 7",)), ("J ٧", ("j ٧",)),
             ("Я", ("я x",)), ("И Ф", ("и ф",)), ("ð", ("ð x",)), ("J 23", ("j 23",)), ("S Page", ("the 1990's page", f"the 1990{C}s page")),
             ("J Example", ("JExample",)), ("Riley J", ("Riley Jones",)), ("辻 Riley", ("辻Riley", "高辻 Riley")),
             ("辻", ("高辻",)), ("김 민수", ("김민수",))]
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, texts in lone_none for t in texts if hits(n, f"Ask {t} x")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-none", got == [], f"found {got!r}")
lone_period = [("J. Example", "J Example", []), ("김. 민수", "김 민수", []), ("א. כהן", "א כהן", []),
               ("Á. Page", "Á Page", []), ("A. Page", "A. Page", STORED), ("Б. Иванов", "Б. Иванов", [0, 2, 3]),
               ("Α. Παπάς", "Α. Παπάς", STORED), ("J\uff0eExample", "J\uff0eExample", STORED),
               ("J. J Example", "J. J Example", []), ("J. J Example", "J. J. Example", STORED)]
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t, want in lone_period if hits(n, f"Ask {t} x") != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-period", got == [], f"wrong {got!r}")
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t in (("J Example", "J. Example"), ("Riley S", f"Riley{C}s."),
                                                      ("J", "J."), ("J-P Example", "J.P. Example"),
                                                      ("Riley J Example", "Riley J. Example"))
           if hits(n, f"Ask {t} x") != STORED]
    got += [(n, t, labelled(n, f"Ask {t}{L}")) for n, t in (
                ("Riley J", "Riley J."), ("Riley J", "Riley J"), ("Riley 辻", "Riley 辻"), ("Riley 辻", "Riley 辻."),
                ("Riley J Jr.", "Riley J Jr."), ("Riley J Jr.", "Riley J Jr"), ("J O'Neil Jr.", "J O'Neil Jr."))
            if labelled(n, f"Ask {t}{L}") != STORED]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-keeps", got == [], f"lost {got!r}")
try:
    got = [(n, r) for n in ("J. Example", "Б. Иванов", "א. כהן", "ו. م.Page", "Sean O'Neil", "J K", "J",
                              "Avery Exampleton") for r in R
           if sc.IN_CONTRACTION in sc.name_pattern(n, r).pattern]
    # Nor another separator after a letter that takes its period.
    got += [(n, r) for n in ("く. Riley", "ו. م.Page", "I. Page") for r in R
            if "(?:(?![" in sc.name_pattern(n, r).pattern]
    got += [("no such letter", r) for r in STORED if sc.IN_CONTRACTION not in sc.name_pattern("J Example", r).pattern]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-only-where-needed", got == [], f"another pattern for {got!r}")
try:
    got = []
    for n, a, texts in (("Taylor 辻", "Taylor", ("TAYLOR 辻", "Taylor-辻")), ("Taylor J", "Taylor", ("TAYLOR J",)),
                        ("Riley J Jr.", "Riley J", ("RILEY J JR.",)),
                        ("J O'Neil", "O'Neil", ("J O'NEIL", f"J O{C}Neil"))):
        for t in (n, *texts):
            out = (flagged(n, a, "", t), flagged(n, a, f"Ask {t} x", t), flagged(n, a, f"Ask {a} x", t))
            if out != ([], ["name", "aliases[0]"], ["aliases[0]"]):
                got.append((n, t, out))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-longer-name", got == [], f"wrong (labelled, name bare, alias bare): {got!r}")
# The label of a longer name covers a shorter one inside it, also where a lone
# letter of the longer name keeps its period rule: such a pattern only counts
# with the label right after it (label_covers). The bare names stay findings.
try:
    got = []
    for n, a, texts in (("Riley J A", "Riley J", ("RILEY J A", "Riley J A.")), ("Taylor A", "Taylor", ("TAYLOR A", "Taylor-A")),
                        ("Taylor I", "Taylor", ("TAYLOR I", "taylor i")), ("Taylor L", "Taylor", ("TAYLOR L",)),
                        ("Riley A Example", "Riley", ("Riley a Example",)), ("Taylor Á", "Taylor", ()),
                        ("Taylor ノ", "Taylor", ()), ("Taylor ו", "Taylor", ()), ("Taylor 丨", "Taylor", ()),
                        ("ノ Riley Page", "Riley", ("ノ-Riley Page",)), ("י Riley Page", "Riley", ()),
                        ("く Riley Page", "Riley", ("く-RILEY PAGE",)), ("ð Riley Page", "Riley", ("Ð RILEY PAGE",)),
                        ("く く Riley Page", "Riley", ()), ("井 Riley Page", "Riley", ()), ("ˆ Riley Page", "Riley", ()),
                        ("丶 Riley Page", "Riley", ()),
                        ("J K", "J", ("j k",)), ("I Riley Page", "Riley", ("I-Riley Page",)), ("Riley A Ḫana", "Riley", ())):
        for t in (n, *texts):
            out = flagged(n, a, "", t), flagged(n, a, f"Ask {n} x", t), flagged(n, a, f"Ask {a}. x", t)
            if out[0] != [] or "aliases[0]" not in out[1] and a != "J" or "aliases[0]" not in out[2]:
                got.append((n, t, out))
    for n, a, more, shown, want in (
            ("Taylor A", "Taylor", "Ask Taylor a list", "Taylor A", ["aliases[0]"]),
            ("Taylor I", "Taylor", "Ask Taylor | list", "Taylor I", ["aliases[0]"]),
            ("Taylor A.", "Taylor", "", "Taylor A", ["aliases[0]"]), ("Taylor A.", "Taylor", "", "Taylor A.", []),
            ("Taylor 辻", "Taylor", "Ask Taylor 辻 x", "Taylor 辻", ["name", "aliases[0]"])):
        if flagged(n, a, more, shown) != want:
            got.append((n, more, shown, flagged(n, a, more, shown)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-cover", got == [], f"wrong (labelled, name bare, alias bare): {got!r}")
# A stroke directly on a lone letter that takes no period does not separate it
# from the next word (D11): R3 and V3 read I, | and 1 as strokes, so "It" is a
# stroke and a T. With its period, or a space on its side, it is found as before.
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t in (
                ("Riley T", "Riley. It is"), ("Time F", "time. If you"), ("Copy P", "copy IP"), ("Riley T", "Riley 1T"),
                ("Riley T", "Riley 丨T"), ("Riley 辻", "Riley I辻"), ("Riley J", "R\u0456ley |J"),
                ("Call T", "שלום call. It points"), ("P Agreement", "PI agreement"), ("O Call", "2026-11-01Call"),
                ("O Call", "O丨 Call"), ("辻 Riley", "辻I Riley"), ("J Example", "J|Ex\u0430mple"),
                ("O Call", "שלום OI Call"), ("V P Smith", "VIP Smith"))
           if hits(n, f"Ask {t} x")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-stroke", got == [], f"found {got!r}")
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, t, want in (
                ("J Example", "J|Example", [0]), ("Riley J", "Riley|J", [0]), ("J Example", "J | Ex\u0430mple", [3]),
                ("J Example", "J I Ex\u0430mple", [3]), ("Riley J", "R\u0456ley | J", [3]),
                ("Riley T", "Riley. It.", [3]), ("ガ\u3099 Riley", "力|. Riley", [3]),
                ("Avery Exampleton", "Avery|Ex\u0430mpleton", [3]), ("J. Example", "J.|Ex\u0430mple", [3]))
           if hits(n, f"Ask {t} x") != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-stroke-keeps", got == [], f"wrong {got!r}")
# A contraction of "I" in R3 and V3, where the "I" is a stroke, and one behind
# markup, where rule 4 also reads the page with a space between two elements.
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for c in ("'", C) for n, t in (
                ("Call M", f"call. I{c}m sure"), ("Riley D", f"Riley. I{c}d say"), ("Riley M", f"Riley. I{c}m here"),
                ("M Example", f"I{c}m example"), ("Call M", f"שלום call. I{c}m sure"), ("Call M", f"call. 丨{c}m sure"),
                ("Riley 辻", f"Riley. I{c}辻"), ("Riley S", f"Riley {c}s page"), ("Riley D", f"RILEY {c}D"),
                ("Riley M", f"riley. I {c}m here"), ("Riley T", f"Riley {c}t x"), ("Riley S Page", f"Riley {c}s page"))
           if hits(n, f"Ask {t} x")]
    got += [(n, body, flagged(n, "Morgan", f"Ask {body}")) for n, body in (
                ("Riley S", "<a href=/x/>Riley</a>'s page"), ("Riley S", f"<strong>Riley</strong>{C}s page"),
                ("Page S", f"the <em>page</em>{C}s own text"), ("Call M", "the call. <b>I</b>'m sure"))
            if flagged(n, "Morgan", f"Ask {body}")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-contraction", got == [], f"found {got!r}")
# With its period the letter is found there as before, and so is a quoted name
# or initial. S Page behind markup is a known limit: "Ask 'S Page'" is the same
# text.
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for c in ("'", C) for n, t, want in (
                ("Riley S", f"Riley{c}s.", STORED), ("J Example", f"{c}J Example{c}", STORED),
                ("Riley M", f"Riley. I{c}m.", [3]), ("Riley 辻", f"Riley I{c}辻.", [3]),
                ("Riley S", f"Riley {c}s.", STORED), ("Riley S Smith", f"Riley {c}S{c} Smith", STORED),
                ("Riley J Smith", f"Riley {c}J Smith{c}", STORED), ("Sean O Neil", f"Sean {c}O Neil{c}", STORED),
                ("S Page", f"{c}S Page{c}", STORED), ("S Page", f"Riley {c}s page", STORED))
           if hits(n, f"Ask {t} x") != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-word-contraction-keeps", got == [], f"wrong {got!r}")


def too_slow(signum, frame):
    raise TimeoutError(f"no answer in 60 s, after {got!r}")


try:
    got = []
    signal.signal(signal.SIGALRM, too_slow)
    for name, text in (("J Example", "J " * 25_000), ("J Example", "J" + " " * 50_000), ("司 马 光", "司 马 " * 12_500),
                       ("J " * 20 + "Smith", "J. " * 17_000), ("辻 " * 20 + "Smith", "辻 " * 25_000),
                       ("Riley S", "'S" * 25_000), ("S Page", "'S" * 25_000), ("X Smith", "X|" * 25_000),
                       ("J " * 20 + "Smith", "J | " * 12_500), ("ガ\u3099 " * 20 + "Smith", "力|. " * 12_500),
                       ("װ " * 20 + "Smith", "|| " * 17_000), ("ǁ " * 20 + "Smith", "|| " * 17_000),
                       ("S " * 20 + "Smith", "'s " * 17_000), ("く Taylor", "く " * 25_000),
                       ("ð Taylor", "ð " * 25_000), ("く く Taylor", "く " * 25_000), ("井 Taylor", "井 " * 25_000)):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [sc.name_pattern(name, r) for r in R]
        start = time.process_time()
        signal.alarm(60)
        hit = [r for r in R if folds[r] and patterns[r].search(folds[r])]
        signal.alarm(0)
        got.append((hit, round(time.process_time() - start, 3)))
    # The patterns of label_covers free every lone letter, also one that reads
    # as a stroke or as a sign ("ノ" as "/", "ߺ" as "_").
    for name, text in (("I " * 20 + "Smith", "| " * 25_000), ("J " + "I " * 20 + "Smith", "J | " * 12_500),
                       ("L " * 20 + "Smith", "| " * 25_000), ("丨 " * 20 + "Smith", "丨 " * 25_000),
                       ("I " * 20 + "Smith", "丨 " * 25_000), ("丨 " * 20 + "Smith", "| " * 25_000),
                       ("װ " * 20 + "Smith", "|| " * 17_000), ("A " * 20 + "Smith", "a " * 25_000),
                       ("ノ Taylor", "/" * 50_000), ("י Taylor", "' " * 25_000), ("ߺ Taylor", "_" * 50_000),
                       ("ノ י Taylor", "/'" * 25_000), ("ŀ Taylor", "I·" * 25_000)):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [sc.label_covers(name, r) for r in R]
        start = time.process_time()
        signal.alarm(60)
        hit = [r for r in R if any(p.search(folds[r]) for p in patterns[r])]
        signal.alarm(0)
        got.append((hit, round(time.process_time() - start, 3)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
finally:
    signal.alarm(0)
row("name-lone-word-cost", isinstance(got, list) and all(h == [] and s < 5 for h, s in got),
    f"got (found, seconds) {got!r}")
# A lone letter that the table reads as U+30FC (LONE_BAR, BAR_LETTERS,
# Replikanti/interviewscam#106). That one is a modifier letter, a space past
# R0, so "山田 一" was found in "山田 ー" by no reading, while R5 took a bare
# "山田" for it. Past R0 a text with such a letter is read once more with BAR for
# it, and a name with BAR alone. name-lone-bar: the readings of name_pattern and
# the one of R5 per name and text: each of the twelve, first, in the middle and
# last, with an apostrophe or a number in the name, with a look-alike that only
# R2, R3 or the drawn order reads (in the last of those the browser draws U+2F00,
# which has no direction of its own, behind the name), digits that only the
# second reading holds, other separators, a mark behind the letter, two such
# letters apart, a Hangul filler on both sides, a stroke typed before it, a
# letter that touches the name or a held digit before the one that stands alone,
# the letter of the name inside a word whose mark is a character of its own (NFD)
# in the name, a mark of its own before the lone letter, which moves the place
# of BAR, a mark newer than Python's tables behind the letter of the text or
# of the name (Replikanti/interviewscam#69), a control or a noncharacter next to
# the letter, and the end of the text. -not-found: the rest of the name alone,
# a letter that touches another letter, also one of the twelve that is no letter
# to re (U+2F00), or a digit, also one with a mark of its own between them (NFD),
# composed or not, or a mark newer than Python's tables, or with an invisible that draws nothing
# between them; the signs that the table reads as U+30FC too, other
# dashes, BAR itself typed in the text, and a name of this letter alone, which
# only R0 finds. -keeps: what today's reading finds, a name written in parts and
# one split by the letter, such a name in R0, and names whose letter has a mark
# that reads as such a newer one, also that letter alone, which the stroke reading
# finds by the mark.
try:
    BARS_LO, BARS_R0 = "\u1173\u1bc7\u3161\ua7f7\uff70\uffda", "\u2f00\u3192\u3280\u4e00\U0001f229"
    past = [1, 2, 3]
    lone_bar = [("山田 一", "山田 ー x", past, 1)]
    lone_bar += [("山田 一", f"山田 {c} x", past, 1) for c in BARS_LO]
    lone_bar += [("山田 一", f"山田 {c} x", STORED, 0) for c in BARS_R0]
    lone_bar += [("一 Riley", "ー R\u0456ley", past, 1), ("Ai 一 Smith", "Ai ー Smith", past, 1),
                 ("O'Neil 一", "O'Neil ー", past, 1), ("Riley \u2f00", "Riley ー", past, 1),
                 ("Riley 一", "RILEY ー", [2, 3], 2), ("Riley 一", "R\u0399LEY ー", [2, 3], 2), ("一 Ivan", "ー lvan", [3], 3),
                 ("Carol 一", "Car\u05d5\u05e1 ー", [4, 5, 6], 4), ("כהן 一", "כהן ー", ALL[1:], 1),
                 ("כהן 一", "לוי \u2f00 כהן", [4, 5, 6], 4), ("Riley 10 一", "Riley 10\u02cc ー", past, 1),
                 ("山田 一", "山田・ー", past, None), ("山田 一", "山田_ー", past, None),
                 ("山田 一", "山田 ー\u20d2x", past, 1), ("山田 一", "山田 ー", past, 1),
                 ("一 一 Riley", "ー ー Riley", past, 1), ("山田 一", "山田\U0001bca0ー\U0001bca0x", past, 1),
                 ("山田 一", f"山田{F}ー{F}x", past, 1), ("山田 一", "山田 \ue002ー", past, None),
                 ("山田 一", "山田ー ー", past, 1), ("10 一", "10ー ー", past, 1),
                 ("山田 一", "山田 ー\u0301 x", past, 1), ("山田 一", "山田 ー\u032e x", past, 1),
                 ("山田 一", "山田 ー\u1acf x", past, 1), ("Riley 一\u032e", "Riley ー\u032e x", past, 1),
                 ("Riley 一\u032e", "R\u0456ley ー x", [1, 2], 1), ("山田 一", "山田 \x80ー x", past, None),
                 ("山田 一", "山田 ー\ufdd0 x", past, 1)]
    lone_bar += [(n, t, [3], 3) for n, t in (
        ("Ivan リータ\u3099ー", "lvan リーダー x"), ("Ivan リーダー", "lvan リータ\u3099ー x"),
        ("Zoe\u0301一 Ivan", "Zo\u00e9一 lvan x"), ("Ivan q\u0301一", "lvan qー x"), ("Ivan qー", "lvan q\u0301ー x"))]
    lone_bar += [("一 Riley", "e\u0301 ー R\u0456ley", past, 1)]
    got = [(n, t, found(n, t)) for n, t, *want in lone_bar if found(n, t) != tuple(want)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    lone_bar, got = [], repr(exc)
row("name-lone-bar", got == [], f"{len(lone_bar)} cases, wrong (name, text, (readings, R5)): {got!r}")
try:
    lone_bar = [("山田 一", t) for t in (
        "山田", "山田 x", "山田一 x", "山田ー x", "山田 一郎", "山田 ーー x", "山田 ー10", "ー 山田", "山田 \ue006",
        "山田 \u2f00\u2f00 x", "山田 \u2f00ー x", "山田 ー\u2f00 x", "山田 ー\u00ad\u200bx", "ー", "")]
    lone_bar += [("山田 一", f"山田 {c} x") for c in "\u2014\u2015\u2500\u2501\u31d0\uff0d\U0001104b\u2013-"]
    lone_bar += [("一 山田", f"{w} 山田 x") for w in (
        "リーダー", "リータ\u3099ー", "サーハ\u3099ー", "タ\u3099\u2f00", "q\u0301ー", "ー\u0301x", "q\u1acfー", "ー\u1acfx", "サーバ\u200bー",
        "サーバ\ufe0fー", "サーバ\u034fー")]
    lone_bar += [("一", "ー x"), ("一 一", "ー ー x"), ("A. 一", "a ー x"), ("Riley \u2f00", "R\u0456ley x")]
    got = [(n, ascii(t), found(n, t)) for n, t in lone_bar if found(n, t) != ([], None)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    lone_bar, got = [], repr(exc)
row("name-lone-bar-not-found", got == [], f"{len(lone_bar)} cases, found {got!r}")
try:
    lone_bar = [("健一郎", "健 一 郎", past, 1), ("Riley Example", "R\u0456ley ー Example", past, 1),
                ("Page 一郎", "P\u0430ge 郎", past, 1), ("ユーキ", "ユ\u2014キ", past, 1), ("ガク", "ガ ー ク", [3], 1),
                ("一", "一 x", [0], 0), ("Riley 一\u032e", "R\u0456ley \u032e x", [3], None),
                ("一\u032e", "ー\u032e x", [3], 1), ("一\u0348", "x \u032e x", [3], 1)]
    got = [(n, t, found(n, t)) for n, t, *want in lone_bar if found(n, t) != tuple(want)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    lone_bar, got = [], repr(exc)
row("name-lone-bar-keeps", got == [], f"{len(lone_bar)} cases, wrong (name, text, (readings, R5)): {got!r}")
# The label after such a name counts, and so does the one after a name that a
# lone letter follows, where the letter was a blank before (label_pattern): also
# with a separator before or after it, before an end sign of the name or the
# period of a voiced kana, glued to the label and inside the label. Rule
# 4 with the alias "山田" inside "山田 一", with ordinary copy around the labelled
# name, and with the alias "佐藤" of a name with "ー" inside a word, between two
# invisibles that draw nothing (NOT_DRAWN).
try:
    got = [(n, t, labelled(n, t + L)) for n, t, want in (
               ("山田 一", "山田 ー", past), ("山田 一", "山田 一", STORED), ("Riley", "R\u0456ley ー", past),
               ("Riley", "R\u0456ley ー ー", past), ("山田 一", "山田 ー ー", past),
               ("Riley", f"R\u0456ley {F}ー", past), ("Riley", "R\u0456ley \U0001bca0ー", past),
               ("Riley", f"R\u0456ley ー {F}ー", past), ("Riley", f"R\u0456ley ー{F}ー{F}", past),
               ("リーダー", "リーダ\u3099ー", past), ("Sean Jr.", "S\u0435an Jr ー.", past),
               ("Sean Jr.", f"S\u0435an Jr ー {F}ー.", past), ("Sean Neil (HR)", "S\u0435an Neil (HR ー)", past),
               ("Page ガ", "P\u0430ge ガ ー.", past), ("ガ. Page", "ガ ー. P\u0430ge", past),
               ("Riley", "R\u0456ley ー.", []))
           if labelled(n, t + L) != want]
    got += [(t, labelled("Riley", t)) for t in (
                f"R\u0456ley ー{L[1:]}", f"R\u0456ley {F}ー{L[1:]}", "R\u0456ley" + L.replace(" used ", " ー used ー "),
                "R\u0456ley" + L.replace(" used ", f" {F}ー used ")) if labelled("Riley", t) != past]
    got += [(t, flagged("山田 一", a, t)) for a, t, want in (
                ("山田", "", []), ("山田", "山田 一 x", ["name", "aliases[0]"]), ("山田", "山田 ー x", ["name", "aliases[0]"]),
                ("山田", "山田 x", ["aliases[0]"]),
                ("山田", "山田 \u3164ー\u200b x", ["name", "aliases[0]"]),
                ("Morgan", f"山田 一{L}。山田 — 採用担当。山田 一郎。山田さん。スーパー。10:00 ー 18:00。一 はじめに", []))
            if flagged("山田 一", a, t) != want]
    got += [(n, ascii(t), flagged(n, "佐藤", t + L)) for n in ("佐藤 ユーキ", "佐藤 ユ\u200bー\u200bキ") for t in (
                "佐藤 ユーキ", *(f"佐藤 ユ{c}ー{c}キ" for c in "\u200b\u00ad\u2060\u200d\ufe0f")) if flagged(n, "佐藤", t + L)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-bar-label", got == [], f"wrong (name, text, readings with the label) or (text, findings): {got!r}")
# A sign that its letter does not take (LETTER_SIGNS_APART,
# Replikanti/interviewscam#107) next to a lone letter: the sign stands on a
# dotted circle, so a "ー" right behind it touches no word, and a name that ends
# before the sign or begins behind it is found with its "ー". Every pair in both
# places (17 pairs in the second alone: the table reads their sign as a letter or
# a digit, one of SIGNS_KEPT, which stands between the two words), and every
# other sign of the script after the same letters, which keeps the "ー" in the
# word. Then an invisible that is a mark in front of the sign, a second sign, an
# invisible or a shorthand control behind the first, a sign on "ー" itself or on
# "◌", the seen fold, the drawn order and a label behind the "ー". The same behind a
# sign that does not take the next one (SIGN_SIGNS_APART,
# Replikanti/interviewscam#109), for one pair of each first sign. Not apart: a sign
# behind one that takes it, a letter that takes the sign, and "ー" between the letter
# and the sign.
# A name stored with the sign and "一" behind it keeps what it finds.
try:
    bad = []
    for a, m in LETTER_PAIRS:
        n, (c, _) = SIGN_NAMES[sc.script_word(a)] + a, SIGN_NAMES[sc.script_word(a)]
        word = m in SIGNS_KEPT and m not in "\u0903\u0a83\uaa7d\U00011002\U00011182"
        if (hits(n + " 一", n + m + "ー x"), hits("一 Riley", c + a + m + "ー Riley"),
                hits("一 " + n, "ー " + n + m + c)) != ([] if word else past, past, past):
            bad.append(ascii(a + m))
    bad += [ascii(a + m) for a, m in LETTER_SIGNS_KEPT
            if hits("一 Riley", SIGN_NAMES[sc.script_word(a)] + a + m + "ー Riley")]
    for a in SIGN_NEXT:
        b, one = chr(min(SIGN_NEXT[a])), PLAIN_LETTERS[sc.script_word(a)][:7][-1]
        if hits("一 Riley", f"{one}{a}{b}ー Riley") != past or hits("一 Riley", f"{one}{a}ー Riley"):
            bad.append(ascii(a + b))
    bad += [(n, ascii(t), got) for n, t, *want in (
        ("राउ 一", "राउ\u0941ー x", past, 1), ("राउ 一", "राउ\u0941 ー x", past, 1), ("राउ 一", "राउ\u0941一 x", STORED, 1),
        ("राउ 一", "राउ\u0941\u0902ー x", past, 1), ("राउ 一", "राउ\u0941\u200dー x", past, 1),
        ("राउ 一", "राउ\u034f\u0941ー about it", past, 1), ("一 Riley", "राउ\ufe0f\u0941ー Riley", past, 1),
        ("राउ 一", "राउ\u0941\U0001bca0ー x", past, 1), ("Riley 一", "Riley ー\u0941क", past, 1),
        ("Riley 一", "Riley ー\u25cc\u0941क", past, 1), ("一 राउ", "राउ\u0941ー राउ\u0941क", past, 1),
        ("राउ 一 Лука", "राउ\u0941ー ЛУКА\u3164x", [2], 2), ("一 Carol", "राउ\u0941ー Car\u05d5\u05e1", [4, 5, 6], 4),
        ("राउ 一", "राउ\u0902\u0941ー x", past, 1), ("कमल\u094d 一", "कमल\u094d\u093eー x", past, 1),
        ("राउ 一", "राउ\u093f\u0941ー x", [], None), ("राउ 一", "राउー\u0941 x", [], None),
        ("一 Riley", "कु\u0902ー Riley", [], None), ("राउ\u0941一 Riley", "राउ\u0941 R\u0456ley x", past, 1))
            if (got := found(n, t)) != tuple(want)]
    bad += [(ascii(t), got) for t in ("राउ\u0941ー", "राउ\u0941 ー") if (got := labelled("राउ 一", t + L)) != past]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = [repr(exc)]
row("name-lone-bar-letter-signs", not bad,
    f"{len(LETTER_PAIRS)} pairs, {len(LETTER_SIGNS_KEPT)} kept, {len(bad)} wrong: {bad[:8]}")
# BAR_LETTERS again from the table and NFKC: U+30FC, each letter that the table
# reads as it, and each code point that NFKC turns into one of them. And no other
# letter of the table folds to nothing but five of other prototypes. A modifier
# letter is a space by rule, and what NFKC makes a space and marks is no letter.
try:
    sources = sc.confusable_tables()[0]

    def letter(c):
        return unicodedata.category(c)[0] == "L"
    bars = {chr(cp) for cp, target in sources.items() if target == "ー" and letter(chr(cp))} | {"ー"}
    bars |= {c for c in map(chr, range(0x110000)) if unicodedata.normalize("NFKC", c) in bars}
    nothing = {c for c in map(chr, sources) if letter(c) and unicodedata.category(c) != "Lm" and c not in bars
               and letter(unicodedata.normalize("NFKC", c)[0]) and not sc.skeleton_fold(c)}
    got = (sorted(map(ord, bars)) == list(sc.BAR_LETTERS), len(bars), [f"{ord(c):04X}" for c in sorted(nothing)],
           [cp for cp, target in sources.items() if sc.BAR in chr(cp) + target])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-lone-bar-set", got == (True, 12, ["0D4E", "1196", "1428", "18DF", "206A4"], []),
    f"got (the same set, its size, other letters that fold to nothing, BAR in the table) {got!r}")
# Initials with marks, and what a name has before its first and after its last
# word (Replikanti/interviewscam#91). name-voiced-kana-initial: the fold of a
# voiced kana ends in a space, which the fold of the word alone drops and the
# text keeps before the period or the apostrophe after it, so the initial takes
# a space there; "ガ . Page" and "力 . Page" are the same fold. -none: no other
# initial takes one, and none is found without its period. A mark after the
# sound mark (name-kana-mark-initial-later-mark) hides that space as well.
# name-stacked-mark-limits pins what stays as it is (ADR-0004 part 5): an
# initial that folds to marks alone would be found glued to any letter, and a
# stacked mark together with a second change that only R3 reads is found by R5
# alone.
try:
    m, h, d = "\u3099", "\u309a", "\u20d2"
    P = "P\u0430ge"
    voiced = [("ガ. Page", f"ガ. {P}", [1, 2, 3], 1), ("が. Page", f"が. {P}", [1, 2, 3], 1),
              ("ゴ. Page", f"ゴ. {P}", [1, 2, 3], 1), ("パ. Page", f"パ. {P}", [1, 2, 3], 1),
              ("ガ'Page", f"ガ'{P}", [1, 2, 3], 1), ("ガ. Ivan", "ガ. lvan", [3], 3),
              ("Page ガ.", f"{P} ガ.", [1, 2, 3], 1), ("Page ガ.", "Page ガ.", STORED, 0),
              ("ガ. Page", "ガ. Page", STORED, 0), ("ガ. Page", "ガ . Page", [1, 2, 3], 1),
              ("ガ. Page", "力 . Page", [1, 2, 3], 1)]
    got = [(n, t, found(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")) for n, t, *want in voiced
           if (found(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")) != (tuple(want), want[0])]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-voiced-kana-initial", got == [], f"{len(voiced)} cases, wrong: {got!r}")
try:
    got = [(n, t, hits(n, f"Ask {t} x")) for n, texts in (
        ("A. Page", ("A . Page", "A Page")), (f"力{m}. Page", ("力 . Page",)),
        ("力. Page", ("力 . Page",)), ("ガ. Page", ("ガ Page", f"ガ {P}", "xガ. Page")),
        ("ガ'Page", ("ガ Page", f"ガ{P}"))) for t in texts if hits(n, f"Ask {t} x")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-voiced-kana-initial-none", got == [], f"found {got!r}")
try:
    later = [(f"力{m}{x}. Page", f"ガ{x}. Page", [3], 1) for x in ("\u0940", Z + d)]
    got = [(ascii(n), ascii(t), found(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")) for n, t, *want in later
           if (found(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")) != (tuple(want), want[0])]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-kana-mark-initial-later-mark", got == [], f"{len(later)} cases, wrong: {got!r}")
try:
    n, k = f"ヽ{d}{h}. Page", f"カ\u0940{m}ク"
    limits = [(n, f"ヽ{d}. Page", [], 1), (n, "Ask . Page", [], 1), (n, "x . Page", [], 1),
              (n, f"xヽ{d}. Page", [], 1), (n, f"x{d}. Page", [], 1),
              (k, f"力\u0940{m}ク", [1, 2], 1), (f"{k} Ivan", f"力\u0940{m}ク Ivan", [2], 2),
              (f"{k} Ivan", f"力\u0940{m}ク lvan", [], 3)]
    got = [(ascii(n), ascii(t), found(n, f"Ask {t} about it")) for n, t, *want in limits
           if found(n, f"Ask {t} about it") != tuple(want)]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-stacked-mark-limits", got == [], f"{len(limits)} cases, wrong: {got!r}")
# An apostrophe at an end of a name that touches a word of two scripts is drawn
# at one side of it alone and at the other inside right-to-left text, so V1 to
# V3 search both forms: at the end (the first three), at the start, and with
# one at each end. The name alone comes first, so its match takes the
# apostrophe and the label after it counts. A lone letter there has one form,
# or "כהן ג" would be the name "כהן ג'".
try:
    V, Y, AR, A2, D2 = [4, 5, 6], "\u5c71\u7530", "\u0633\u0644\u0627\u0645", "\u05d0\u05d1", "\u05d2\u05d3"
    mixed = [(f"{Y} Neil{w}'", f"{Y} Neil{A2}'{D2} {w}", V, []) for w in (HS, AR)]
    mixed += [(f"{Y} Neil{w}'", f"{Y} Neil'{w}", V, V) for w in (HS, AR)]
    mixed += [(f"{Y} Neil{w}'", f"{Y} Neil{w}'", ALL, ALL) for w in (HS, AR, A2)]
    mixed += [(f"Page Neil{HS}'", f"Page Neil{HS}'", ALL, ALL)]
    mixed += [(f"'{A2}Neil Page", f"'{A2}Neil Page", ALL, ALL), (f"'{A2}Neil Page", f"{A2}Neil Page", ALL, ALL),
              (f"'{A2}Neil Page", f"{A2}'Neil Page", V, V), (f"'{HS}Neil Page", f"{HS}'Neil Page", V, V),
              (f"'{A2}Neil Page{D2}'", f"'{A2}Neil Page{D2}'", ALL, ALL),
              (f"'{HD} Neil{A2}'", f"'{HD} Neil{A2}", STORED, STORED),
              ("\u05db\u05d4\u05df \u05d2'", "\u05db\u05d4\u05df \u05d2", [], []),
              (f"{HW} {HD}'", f"{HS} {HW} {HD}' {HS}", ALL, [])]
    got = [(ascii(n), ascii(t), hits(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")) for n, t, *want in mixed
           if [hits(n, f"Ask {t} about it"), labelled(n, f"Ask {t}{L}")] != want]
    # One form for a name that both ways draw the same.
    got += [(n, r) for n in ("Riley Examples'", f"{HW} {HD}'", "'Riley Page") for r in V
            if sc.name_pattern(n, r).pattern != sc.name_pattern(n, r, alone=True).pattern]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apostrophe-mixed-word", got == [], f"{len(mixed)} cases, wrong: {got!r}")
# The match takes the signs that the name itself has after its last word, so
# the label after "Sean Jr." or "Sean Neil (HR)" stands right after the match.
# They decide only where the match ends: a text with none or only the first of
# them holds the name too, and its label counts, and one with more, or with
# others, keeps its label off. In R0
# an apostrophe there is any of the 20 that the name could have; past R0 they
# are all the same one. Rule 4 as in name-second-reading-longer-name: a
# shorter alias in the labelled name is covered, and bare it is a finding.
own_end = ("Sean Jr.", "Sean Neil (HR)", "Sean O'Neil (HR)", "Riley J (HR)", "Riley P'.", "Sean (B.)",
           "Sean 'Neil'", "Sean \u201cNeil\u201d", "Sean \u201aNeil\u2018", "Riley Examples'", f"Riley Examples{C}",
           "Riley Examples\u00b4", "Sean Neil \u2026", "Riley |", "Riley ガ.", "Riley |.", "Riley J. (HR)",
           "Sean Neil ( HR )", "Riley P' (HR)", "Sean O'Neil Jr.,", "Riley J Jr.)")
try:
    got = [(n, t, labelled(n, f"Ask {t}{L}")) for n in own_end for t in (n, n.replace("'", C))
           if labelled(n, f"Ask {t}{L}") != STORED]
    got += [(n, t, labelled(n, f"Ask {t}{L}")) for n, t, want in (
        ("Sean Neil (HR)", "S\u0435an Neil (HR)", [1, 2, 3]), ("Sean Jr.", "S\u0435an Jr.", [1, 2, 3]),
        ("Sean Neil (HR)", "Sean Neil (HR", STORED), ("Sean Neil (HR)", f"Sean Neil (HR{d})", [1, 2, 3]),
        ("Sean Neil (HR)", "Sean Neil (HR )", STORED), ("Sean Neil (HR)", "Sean Neil(HR)", STORED),
        ("Sean Neil ( HR )", "Sean Neil ( HR)", STORED), ("Sean Jr.", "Sean Jr", STORED), ("Sean Jr.", "Sean Jr .", STORED),
        ("Sean Neil ! !", "Sean Neil !!", STORED),
        # Only the first of the signs: main counted those after a period.
        ("Sean O'Neil Jr.,", "Sean O'Neil Jr.", STORED), ("Sean O'Neil (Jr.)", "Sean O'Neil (Jr.", STORED),
        ("(Sean O'Neil Jr.)", "Sean O'Neil Jr.", STORED), ('"Riley J Jr."', "Riley J Jr.", STORED),
        ("Sean Jr.)", "Sean Jr.", STORED), ("Sean Neil (HR).", "Sean Neil (HR)", STORED),
        # None of the signs, but the period that a text may write after a lone letter.
        ("Riley J)", "Riley J.", STORED),
        ("Sean 'Neil'", "Sean 'Neil", STORED), ("Riley J (HR)", "Riley J. (HR)", STORED),
        ("Sean Neil", "Sean Neil", STORED)) if labelled(n, f"Ask {t}{L}") != want]
    got += [(ascii(end), r) for end in (d * 3, m) for r in (1, 2, 3)
            if sc.name_pattern(f"Sean Neil {end}", r).pattern != sc.name_pattern("Sean Neil", r).pattern]
    for n, a in (("Sean Neil (HR)", "Sean"), ("Sean Neil (HR)", "Sean Neil"), ("Sean Jr.", "Sean"),
                 ("Sean 'Neil'", "Neil")):
        for t in (n, n.upper()):
            out = (flagged(n, a, "", t), flagged(n, a, f"Ask {t} x", t), flagged(n, a, f"Ask {a} x", t))
            if out != ([], ["name", "aliases[0]"], ["aliases[0]"]):
                got.append((n, t, out))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-own-end-punctuation", got == [], f"wrong (labelled, or labelled, name bare, alias bare): {got!r}")
try:
    got = [(n, hits(n, f"Ask {n} about it"), labelled(n, f"Ask {n} about it{L}")) for n in own_end
           if (hits(n, f"Ask {n} about it"), labelled(n, f"Ask {n} about it{L}")) != (STORED, [])]
    got += [(n, t, hits(n, f"Ask {t}{L}"), labelled(n, f"Ask {t}{L}")) for n, t in (
        ("Sean Neil (HR)", "Sean Neil (HR)."), ("Sean Neil", "Sean Neil."), ("Sean Neil (HR)", "Sean Neil (HR]"),
        ("Sean Neil (HR)", "Sean Neil (HR))"), ("Sean Jr.", "Sean Jr.."), ("Sean Jr.", "Sean Jr!"),
        ("Sean Neil!", "Sean Neil?"), ("Sean 'Neil'", "Sean 'Neil''"),
        ("Sean Neil.)", "Sean Neil)"), ("Sean O'Neil Jr.,", "Sean O'Neil Jr,"),
        ("Sean O'Neil Jr", "Sean O'Neil Jr."), ("Riley O'Neil J.", "Riley O'Neil J.."))
            if (hits(n, f"Ask {t}{L}"), labelled(n, f"Ask {t}{L}")) != (STORED, [])]
    got += [(n, t, hits(n, f"Ask {t} x")) for n, t in (("Sean Jr.", "Sean Jr.Smiths"), ("Sean Neil (HR)", "Sean Neil (HR)s"))
            if hits(n, f"Ask {t} x") != STORED]
    got += [(n, t) for n, t in (("Sean Jr.", "Sean Jrs."), ("Sean Neil (HR)", "Sean Neil (HRs)"))
            if hits(n, f"Ask {t} x")]
    # The bound stands before the signs too: past R0 the "|" is a letter there.
    got += [(n, t, hits(n, t)) for n, t in (("Riley |", "Ask Riley| saw"),) if hits(n, t) != [0]]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-own-end-punctuation-bare", got == [], f"wrong (found, labelled): {got!r}")
# The period at such an end may stand after the stroke that R3 reads for the
# space of a voiced kana, and there it does decide whether the name is found:
# after a lone last letter, and after a longer last word where the name has a
# lone letter without a period, or one with an apostrophe, elsewhere.
try:
    ends = [(f"Riley ガ{h}", "Riley 力|."), (f"Sean O'Neil ガ{h}", "Sean O'Neil 力|."),
            (f"Riley J ミガ{h}.", "Riley J ミ力|."), (f"Sean O'Neil ミガ{h}.", "Sean O'Neil ミ力|.")]
    got = [(ascii(n), hits(n, f"Ask {t} x"), labelled(n, f"Ask {t}{L}")) for n, t in ends
           if (hits(n, f"Ask {t} x"), labelled(n, f"Ask {t}{L}")) != ([3], [3])]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-own-end-stroke-period", got == [], f"wrong (found, labelled): {got!r}")
try:
    got = []
    signal.signal(signal.SIGALRM, too_slow)
    for name, text in (("Sean Neil (HR)", "Sean Neil (" * 9_000), ("Sean Neil (", "Sean Neil" + " " * 100_000),
                       ("Sean Neil (((", "Sean Neil" + "(" * 100_000), ("Sean Neil (((", "Sean Neil " + "( " * 50_000),
                       ("Sean Neil " + "(" * 40, "Sean Neil" + d * 100_000), ("Sean Neil ' ' '", "Sean Neil" + "' " * 50_000),
                       ("Sean Neil " + "|" * 40, "Sean Neil" + "| " * 50_000), ("Riley ガ.", "Riley 力 . " * 10_000),
                       (f"ガ{d}. Page", "力" + " |" * 50_000), (f"Page {HS}Neil'", f"Page {HS}Neil'" * 7_000)):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [[sc.name_pattern(name, r), *sc.label_covers(name, r)] for r in R]
        start = time.process_time()
        signal.alarm(60)
        for r in R:
            for p in patterns[r]:
                for _ in p.finditer(folds[r]):
                    pass
        signal.alarm(0)
        got.append(round(time.process_time() - start, 3))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
finally:
    signal.alarm(0)
row("name-own-end-cost", isinstance(got, list) and all(s < 5 for s in got), f"got (seconds) {got!r}")
# A label does not cover a shorter name across a sentence end between two words
# of the longer one (label_covers, Replikanti/interviewscam#104): the sentence
# that ends there names the shorter one, without a label. The one full stop of an
# initial keeps the cover, and so do the marks that the stored name has there.
def covered(name, aliases, text):
    record = types.SimpleNamespace(
        section="reports", rel="content/reports/persona-1.md", data={}, artifacts=[],
        params={"name_type": "persona", "name": name, "aliases": aliases})
    page = sc.parse_render_page(f"<!doctype html><html lang=en><head><title>x.</title></head><body>"
                                f"<p>{text}</p></body></html>")
    return [m[1] for p in sc.persona_label_problems(page, [record])
            if (m := re.search(r"the params\.(\S+) .* renders without", p))]


both, long = ["Riley", "Taylor"], "Riley Example Taylor"
try:
    got = [(n, t, out) for n, a, t in (
                (long, both, "Riley. Example Taylor"), ("Riley A Taylor", both, "They met Riley. A Taylor"),
                (long, both, "Riley! Example Taylor"), (long, both, "Riley? Example Taylor"),
                (long, both, "Riley\u2026 Example Taylor"), (long, both, 'Riley." Example Taylor'),
                (long, both, "Riley_. Example Taylor"), (long, both, "Riley._ Example Taylor"),
                (long, both, "Riley.\u00a0Example Taylor"), (long, both, "Riley.\u3164Example Taylor"),
                (long, both, "R\u0456ley. Example Taylor"), ("Riley 10 Taylor", both, "Riley 10. Taylor"),
                ("Riley Jr. Example Taylor", both, "Riley. Jr. Example Taylor"),
                ("Riley O'Neil", ["Riley"], "Riley. O'Neil"), ("\u8fbb Riley", ["\u8fbb"], "\u8fbb. Riley"),
                # The mark at the end of an element, and a period that the
                # stored name does not have.
                (long, both, "Riley.</p><p>Example Taylor"), ("Riley Jr Example", both, "Riley Jr. Example"),
                # An initial takes one full stop: no other mark, no second one.
                ("Riley J Taylor", ["Riley J"], "Did you meet Riley J? Taylor"),
                ("Riley J Taylor", ["Riley J"], "Riley J! Taylor"), ("Riley J Taylor", ["Riley J"], "Riley J\u2026 Taylor"),
                ("Riley J Taylor", ["Riley J"], "Riley J.. Taylor"), ("Riley J Taylor", ["Riley J"], "Riley J.! Taylor"),
                ("Riley J. Taylor", ["Riley J."], "Riley J.. Taylor"), ("Riley J. Taylor", ["Riley J."], "Riley J.? Taylor"),
                # A stored mark exempts that mark alone, once.
                ("Riley Jr. Taylor", ["Riley Jr."], "Riley Jr.? Taylor"), ("Riley Jr. Taylor", ["Riley Jr."], "Riley Jr! Taylor"),
                ("Riley Jr. Taylor", ["Riley Jr."], "Riley Jr.. Taylor"), ("Riley Jr. Example", both, "Riley Jr! Example"),
                ("Quinn.Jos\u00e910", ["Quinn"], "Quinn? Jos\u00e910"),
                # A stored mark with no blank behind it exempts nothing.
                ("Quinn.Jos\u00e910", ["Quinn"], "They met Quinn. Jos\u00e910"),
                ("Quinn .Jos\u00e910", ["Quinn"], "They met Quinn . Jos\u00e910"),
                ("Quinn.-Jos\u00e910", ["Quinn"], "They met Quinn. Jos\u00e910"),
                ("Quinn?!Jos\u00e910", ["Quinn"], "They met Quinn? Jos\u00e910"),
                # "\u4e00" reads as a blank past R0; R0 reads none there.
                ("Quinn.\u4e00\u90ce", ["Quinn"], "Quinn. \u4e00\u90ce"),
                # Only a blank right behind the mark counts, not one inside
                # the next word.
                ("Quinn.\u90ce\u4e00x", ["Quinn"], "Qu\u0456nn. \u90ce\u4e00x"),
                # Also where the pattern takes that full stop itself, for a
                # letter without capitals.
                ("\u8fbb.\u5c71\u7530", ["\u8fbb"], "\u8fbb. \u5c71\u7530"),
                ("\u8fbb. \u8fbb Riley", ["\u8fbb. \u8fbb"], "\u8fbb. \u8fbb. Riley"),
                # A stroke before or after the mark, past R0, on a name that
                # only the stroke reading finds.
                (long, ["Riley"], "R|ley |. Example Taylor"), (long, ["Riley"], "R|ley.| Example Taylor"),
                # A sentence end before a word that itself reads as a mark.
                ("Riley \u0294", ["Riley"], "R\u0456ley? \u0294"), ("Riley \u0294", ["Riley"], "R\u0456ley. \u0294"),
                # Further marks before the word are behind the same stop.
                ("Riley \ua4f8", ["Riley"], "R\u0456ley.. \ua4f8"),
                ("Riley \u0294", ["Riley"], "R\u0456ley. (\u0294"),
                ("Riley \u01c3 \u01c3", ["Riley"], "R\u0456ley. \u01c3 \u01c3"),
                # The spaced period of a voiced kana initial
                # (Replikanti/interviewscam#91), with a sentence end behind it.
                ("\u30ac. Page Taylor", ["\u30ac. Page"], "\u30ac . Page. Taylor"))
           if (out := covered(n, a, t + L)) != ["aliases[0]"]]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-cover-sentence", got == [], f"wrong {got!r}")
# The last one has no label: the pattern that finds a name still runs across the
# mark.
try:
    got = [(n, t, out) for n, a, t, want in (
                ("Riley J. Example", both, f"Riley J. Example{L}", []),
                ("Riley Jr. Example", both, f"Riley Jr. Example{L}", []),
                ("Quinn.Jos\u00e910", ["Quinn"], f"Quinn.Jos\u00e910{L}", []),
                ("Riley J Example", both, f"Riley J. Example{L}", []),
                (long, both, f"Riley.Example Taylor{L}", []), (long, both, f"Riley .Example Taylor{L}", []),
                # The next word reads as a sign past R0 ("/"), so the blank
                # before the label is after the name, not between its words.
                ("Riley \u30ce", both, f"Riley.\u30ce{L}", []),
                # An initial or an abbreviation stored with its period, also in
                # Hebrew; and a paragraph break without a mark still covers.
                ("St. John Smith", ["John"], f"St. John Smith{L}", []),
                ("Taylor J Jr.", both, f"Taylor J Jr.{L}", []),
                ("\u05db\u05d4\u05df. \u05d3\u05d5\u05d3", ["\u05db\u05d4\u05df"], f"\u05db\u05d4\u05df. \u05d3\u05d5\u05d3{L}", []),
                ("\u05d0. Page", ["Page"], f"\u05d0. Page{L}", []),
                (long, both, f"Riley</p><p>Example Taylor{L}", []),
                ("\u30ac. Page Taylor", ["\u30ac. Page"], f"\u30ac . Page Taylor{L}", []),
                # A word that itself reads as "?", ".", "!" or "." past R0.
                ("Riley \u0294", ["Riley"], f"Riley \u0294{L}", []), ("Riley \u0660", ["Riley"], f"Riley \u0660{L}", []),
                ("Riley \u01c3", ["Riley"], f"Riley \u01c3{L}", []), ("Riley \ua4f8", ["Riley"], f"Riley \ua4f8{L}", []),
                ("Riley \u0294 Taylor", both, f"Riley \u0294 Taylor{L}", []),
                # Two of them in a row are no stop, a blank and a word.
                ("Riley \u01c3 \u01c3", ["Riley"], f"Riley \u01c3 \u01c3{L}", []),
                # A next word that a run of strokes can be.
                ("Rowan \u4e28", ["Rowan"], f"Rowan.\u4e28{L}", []),
                ("Riley li", ["Riley"], f"R|ley.||{L}", []),
                # Stored marks, also two of them.
                ("Yahoo! Smith", ["Yahoo"], f"Yahoo! Smith{L}", []), ("Who? Smith", ["Who"], f"Who? Smith{L}", []),
                ("Yahoo?! Smith", ["Yahoo"], f"Yahoo?! Smith{L}", []),
                # The stop of an initial, also where the name has it unspaced.
                ("Riley J.Example", ["Riley"], f"Riley J. Example{L}", []),
                # A stored mark whose blank only the readings past R0 see.
                ("Quinn.\u4e00\u90ce", ["Quinn"], f"Quinn.\u4e00\u90ce{L}", []),
                ("St.\u4e00\u90ce Riley", ["St"], f"St.\u4e00\u90ce Riley{L}", []),
                ("\u738b.\u4e00\u9e23", ["\u738b."], f"\u738b.\u4e00\u9e23{L}", []),
                ("Quinn.\u2800Jos\u00e910", ["Quinn"], f"Quinn.\u2800Jos\u00e910{L}", []),
                # What only the name as written shows: the fold of a name drops a
                # filler and reads U+00B4 as an apostrophe.
                ("Quinn.\u3164Jos\u00e910", ["Quinn"], f"Quinn.\u3164Jos\u00e910{L}", []),
                ("Quinn.\u00b4Jos\u00e910", ["Quinn"], f"Quinn.\u00b4Jos\u00e910{L}", []),
                # A zero-width space splits a word of the name as written.
                ("Qu\u200binn.\u4e00\u90ce", ["Quinn"], f"Qu\u200binn.\u4e00\u90ce{L}", []),
                # Letters that read as a blank, and a combining mark, which
                # the fold of a name drops.
                ("Abu.\u02bfAli", ["Abu"], f"Abu.\u02bfAli{L}", []),
                ("Quinn.\u30fcAli", ["Quinn"], f"Quinn.\u30fcAli{L}", []),
                ("Abu.\u044aAli", ["Abu"], f"Abu.\u044aAli{L}", []),
                ("Quinn.\u0305Jose", ["Quinn"], f"Quinn.\u0305Jose{L}", []),
                ("Quinn._ Jos\u00e910", ["Quinn"], f"Quinn._ Jos\u00e910{L}", []),
                # The other marks stay exempt behind a stop that the pattern takes.
                ("Riley J.! Taylor", ["Riley J."], f"Riley J.! Taylor{L}", []),
                # A right-to-left word elsewhere, so V1 to V3 read the text
                # too: they judge the stored name in the order it is drawn.
                ("Riley Jr. Example", ["Riley"], f"Riley Jr. Example{L} \u05d0\u05d1", []),
                ("\u8fbb.\u5c71\u7530", ["\u8fbb"], f"\u8fbb.\u5c71\u7530{L}", []),
                ("\u8fbb. \u5c71\u7530", ["\u8fbb"], f"\u8fbb. \u5c71\u7530{L}", []),
                ("Riley Example", [], "Riley. Example", ["name"]))
           if (out := covered(n, a, t)) != want]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-cover-sentence-keeps", got == [], f"wrong {got!r}")
# Nor across any other sign next to a blank, or one of the four that are set
# without one, in R0 (cover_gap, Replikanti/interviewscam#105): "Riley, Taylor"
# names two. Free are signs with no blank among them ("Riley-Example"), quotes,
# and the signs that the stored name has there, each once and in order.
try:
    named = ",:;-\u2013\u2014()[]{}\u3002\uff61\u0589\u06d4\u0964\u061f\u203d/&\u2022"
    got = [(n, t, out) for n, a, t in (
                *(("Riley A Taylor", both, f"Riley{c} A Taylor") for c in named),
                # A blank before the sign only, and other blanks.
                *(("Riley A Taylor", both, f"Riley {c}A Taylor") for c in "(-/"),
                ("Riley A Taylor", both, "Riley,\u00a0A Taylor"), ("Riley A Taylor", both, "Riley,\u2800A Taylor"),
                ("Riley A Taylor", both, "Riley\u2800-A Taylor"), ("Riley A Taylor", both, "Riley,\nA Taylor"),
                (long, both, "Riley, Example Taylor"), (long, both, "Riley: Example Taylor"),
                (long, both, 'Riley," Example Taylor'), (long, both, "Riley \u2212 Example Taylor"),
                ("Quinn Jos\u00e910", ["Quinn"], "Quinn, Jos\u00e910"), ("Li Wei", ["Li"], "Li, Wei"),
                # The four that are set without a blank.
                *(("Riley A Taylor", both, f"Riley{c}A Taylor") for c in "\u2014\u2015\u3001\u3002"),
                ("\u5c71\u7530 \u592a\u90ce", ["\u5c71\u7530"], "\u5c71\u7530\u3001\u592a\u90ce"),
                # Another sign than the stored one, one more, or another order.
                ("Riley, Taylor", ["Riley"], "Riley; Taylor"), ("Riley, Taylor", ["Riley"], "Riley,, Taylor"),
                ("Riley (- Taylor", ["Riley"], "Riley -( Taylor"), ("Riley (Ri) Taylor", ["Riley"], "Riley - (Ri) Taylor"),
                # A stored sign with no blank exempts nothing.
                ("Riley-Taylor", ["Riley"], "Riley - Taylor"), ("Riley,Taylor", ["Riley"], "Riley, Taylor"),
                # The fold splits one word of this name and joins two others, so
                # the words as written are as many as the folded ones, but not
                # the same: the stored stop is the one after "Riley".
                ("\u00bd Abu Riley. Smi\u200bth", ["\u00bd Abu"], "\u00bd Abu. Riley Smi\u200bth"),
                # The word after the stop has to be the same one as well.
                ("\u00bd Abu Abu. Smi\u200bth", ["\u00bd Abu"], "\u00bd Abu. Abu Smi\u200bth"))
           if (out := covered(n, a, t + L)) != ["aliases[0]"]]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-cover-sign", got == [], f"wrong {got!r}")
# Every code point of the categories P and S after a word, before one, and
# between blanks, on the R0 cover of one name. Free are the quotes, U+2800, the
# signs that NFKC makes a blank and a mark of, and before a word also the marks
# of a sentence, which sentence_break judges.
try:
    pattern = sc.name_pattern("Riley A Taylor", 0, cover=True)
    quotes = {*MARKS, '"', "\u201a", "\u201e", "\u2800"}
    signs, got, free = 0, [], 0
    for cp in range(sys.maxunicode + 1):
        c = chr(cp)
        if unicodedata.category(c)[0] not in "PS":
            continue
        signs += 1
        plain = unicodedata.normalize("NFKC", c)
        keep = bool({c, *plain} & quotes or unicodedata.category(c) in ("Pi", "Pf")
                or plain[0] == " " and all(unicodedata.category(x)[0] == "M" for x in plain[1:]))
        free += keep
        for t, want in ((f"Riley{c} A Taylor", keep), (f"Riley {c} A Taylor", keep),
                        (f"Riley {c}A Taylor", keep or not set(plain) - set(".!?"))):
            if bool(pattern.search(sc.name_fold(t, 0, cache=False))) != want:
                got.append((f"{cp:04X}", t, want))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    signs, got, free = 0, repr(exc), 0
row("name-cover-sign-class", got == [] and signs > 8000 and free == 80,
    f"{signs} signs, {free} free, wrong {got[:20]!r}")
try:
    got = [(n, t, out) for n, a, t in (
                # Joined with no blank.
                *((long, both, f"Riley{c}Example Taylor") for c in "-_,:/\u2010\u2013\u30fb"),
                (long, both, "Riley-Example-Taylor"), (long, both, "Riley Example/Taylor"),
                # Quotes and apostrophes, straight as stored and curly as shown.
                (long, both, 'Riley "Example" Taylor'), (long, both, "Riley \u201cExample\u201d Taylor"),
                (long, both, "Riley \u201eExample\u201c Taylor"), (long, both, "Riley \u201aExample\u2018 Taylor"),
                ('Riley "Ri" Taylor', ["Riley", "Taylor"], "Riley \u201cRi\u201d Taylor"),
                ("Taylor van 't Example", ["Taylor"], "Taylor van \u2019t Example"),
                # The signs as stored, also in capitals and in small letters.
                *((n, a, t) for n, a in (
                    ("Riley, Taylor", both), ("Riley - Taylor", both), ("Riley (Ri) Taylor", ["Riley", "Ri", "Taylor"]),
                    ("Riley & Taylor", both), ("Riley\u2014Taylor", both), ("Riley ((Ri) Taylor", both),
                    ("Riley, (Ri) - Taylor", both), ("Riley \u2212 Taylor", both),
                    ("\u5c71\u7530\u3001\u592a\u90ce", ["\u5c71\u7530"]),
                    # With one of the four the other signs there are exempt too.
                    ("Quinn,\u2014Jose", ["Quinn"]),
                    # The fold makes a full stop and a blank of these.
                    ("Abu \u2488 Ali", ["Abu"]), ("Abu \u249b Ali", ["Abu"]), ("Abu \U0001f100 Ali", ["Abu"]),
                    # It splits a word that is not next to the mark.
                    ("\u2488 Quinn.\u0305Jose", ["Quinn"]))
                  for t in (n, n.upper(), n.casefold())),
                # The fold splits one word and joins two others. In capitals R1
                # does not find this name, with or without the mark.
                ("\u00bd Abu. Ali Qu\u200binn", ["\u00bd Abu"], "\u00bd Abu. Ali Qu\u200binn"),
                # The page's fold makes a blank of U+00B4, the name's an apostrophe.
                ("Quinn,\u00b4Jose", ["Quinn"], "Quinn,\u00b4Jose"),
                # Fewer of the stored signs, and a dash for a dash: Hugo prints
                # "--" as U+2013.
                ("Riley (Ri) Taylor", ["Riley"], "Riley Ri Taylor"), ("Riley, - Taylor", ["Riley"], "Riley - Taylor"),
                ("Riley -- Taylor", ["Riley"], "Riley \u2013 Taylor"), ("Riley - Taylor", ["Riley"], "Riley \u2014 Taylor"),
                # That spelling as an alias covers it.
                ("Li Wei", ["Li", "Li, Wei"], "Li, Wei"),
                # What only a look-alike reading finds (limit of the amendment).
                ("Riley A Taylor", both, "R\u0456ley, A Taylor"))
           if (out := covered(n, a, t + L)) != []]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-cover-sign-keeps", got == [], f"wrong {got!r}")
# The search for the sentence end stays linear over runs of marks, blanks and
# the strokes or signs that a lone letter of a name reads as.
try:
    got = []
    signal.signal(signal.SIGALRM, too_slow)
    for name, text in ((long, "Riley. " * 8000), (long, "Riley" + ". " * 25_000 + "x"),
                       (long, "Riley" + "." * 50_000), (long, "Riley" + '."' * 25_000),
                       (long, "Riley" + " " * 50_000), ("\u30ce Taylor", "/" * 50_000),
                       ("\u30ce'Taylor", "/" * 50_000), ("L'Taylor", "| " * 25_000),
                       ("\u0294 \u0294 Smith", "? " * 25_000),
                       # Only the first blank after a mark is tried.
                       ("Riley \u0294", "Riley" + ". " * 25_000 + "x"),
                       # A run that cover_gap walks to its end.
                       (long, "Riley" + "' " * 50_000 + ","),
                       # The signs next to a blank, also with 20 stored ones.
                       (long, "Riley" + ", " * 50_000 + "x"), (long, "Riley" + " (" * 50_000 + "x"),
                       ("Riley " + "- , " * 10 + "Taylor", "Riley" + " - ," * 25_000 + " x")):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [sc.label_covers(name, r) for r in R]
        start = time.process_time()
        signal.alarm(60)
        hit = [r for r in R if any(p.search(folds[r]) for p in patterns[r])]
        signal.alarm(0)
        got.append((hit, round(time.process_time() - start, 3)))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
finally:
    signal.alarm(0)
row("name-cover-sentence-cost", isinstance(got, list) and all(h == [] and s < 5 for h, s in got),
    f"got (found, seconds) {got!r}")
# LinearPattern (Replikanti/interviewscam#91) runs the pattern of a name that re
# can search slowly. name-linear-language: it gives the matches of re on the same
# pattern. Small patterns, each with one thing the two could do differently
# (which alternative, how long a run, a lookaround at an edge of the text), on
# every text of up to 5 characters of 3; names on every text of up to 4 of the 6
# characters that such a pattern tells apart, also as they cover; and drawn names, by name_pattern
# or label_covers, on texts made of their own parts. It fails too where few of
# them match, so it cannot pass on nothing.
APART_MARK = "\u20d2"  # drawn apart, so an APART past R0
OWN_KANA = "ヽ\u309a"  # a KANA_MARK of the name's own in R3 and V3
counts, wrong = [], []
small_patterns = (
    "a", "ab|a", "a|ab", "(?:a|ab)b", "(?:ab|a)b?", "(?:|a)b", "(?:a|b )(?:b|a)", "[ab]*b", "[ab]+b", "a+", "a+ab",
    "[ab]*+ ", "[ab]*+b", "a*+b", "a?ab", "(?:ab)?a", "a(?:b(?: a?)?)?", "a(?: ?b)?(?![ab])", "(?:a(?!b)| )[ab]",
    "(?<!a)b", "(?<=a)b", "(?<= |a)b", "(?<=ab)a", "(?<=ab|b )a", "(?<!ab)a", "(?<!a|b)[ab]", "(?<=[^b])a",
    "b(?!a)", "b(?=a)", "b(?=a| )", "b(?=ab)", "(?!ab)[ab]", "(?!(?:a|b)(?!b))[ab]", "(?!)a", "a(?!b)|ab",
    "(?:(?!a)[ab ])+", r"(?:(?!a)[\w ])*b", "(?:(?<=a)b|(?<!a)a)+", r"\w+", r"\W*a", r"\ [^\W_]*+(?!b)", "a|\\\n",
    # A lazy run, an atomic group and "?+", as in sentence_break: each next to
    # the plain form that matches where it does not, or ends elsewhere, in a
    # row, in a choice, in each other and in a lookahead.
    "[ab]*?b", "a*?a", "a[ab]*?(?: |b)", "[ab]*? ", "a[ab]*?(?! )", "[ab]*?b|a", "(?>a|ab)b", "(?>ab|a)b", "(?>[ab]*)b",
    "(?>[ab]*b)", "(?>[ab]*?b)a", "a(?>[ab]*?b)(?:a| )", "(?>a?)a", "(?>(?:a|ab)(?:b|ba))a", "(?>a(?=b)|ab)b",
    "(?>(?>a|ab)b?)b", "(?>a(?!b)|ab)b", "(?>a+)[ab]", "(?>a+b?)b", "(?>[ab]*+ ?)a", "(?>[ab]?+b)a",
    "(?>(?>a?)b|a)[ab]", "(?>a(?>b*)|ab)b", "(?:(?>a|ab)|a)b", "(?>)a", "a?+a", "(?:ab)?+a",
    "(?:a|ab)?+b", "(?:a(?:b)?+)?+b", "(?:a(?: b)?+)?+[ab]", "(?:[ab]*?b)?+a", "(?!(?>[ab]*? )a)[ab]", "(?!(?:a|ab)?+b)[ab]",
    "[ab](?!(?>[ab]*b)a)", "(?=(?>a*?b)a)[ab]+", "(?!(?:a(?:b)?+)?+(?>[ab]*? )b)[ab]", "(?!(?:[ab]*+ (?:a)?+)?+b)[ab ]",
    "a(?!(?:b*+a)?+b*+a(?>[ab]*? )b)")
try:
    linear, plain_re = functools.cache(sc.LinearPattern), functools.cache(re.compile)

    def same(pattern, texts):
        a, b = plain_re(pattern), linear(pattern)
        for text in texts:
            want = [(m.start(), m.end(), m.span(), m.group()) for m in a.finditer(text)]
            have = [(m.start(), m.end(), m.span(), m.group()) for m in b.finditer(text)]
            one = b.search(text)
            counts[-1][0] += 1
            counts[-1][1] += bool(want)
            if want != have or (one and one.span()) != (want[0][2] if want else None):
                wrong.append((ascii(pattern[-80:]), ascii(text), want[:2], have[:2]))

    def every(chars, most):
        return ["".join(t) for n in range(most + 1) for t in itertools.product(chars, repeat=n)]
    counts.append([0, 0])
    for pattern in small_patterns:
        same(pattern, every("ab ", 5))
    counts.append([0, 0])
    texts = every((sc.APART, sc.STROKES[0], " ", ".", "l", "a"), 4)
    for name in ("A", "L", "Al", "A L", "A. L", "Il A", f"A{APART_MARK}l", "A (.)"):
        for r in (1, 3):
            same(sc.name_pattern(name, r).pattern, texts)
    # The patterns that only cover, with the sentence end between two words.
    counts.append([0, 0])
    for name in ("A L", "A. L", "La L", "辻 L", "A \u0660 L"):
        for r in (1, 3):
            same(sc.name_pattern(name, r, cover=True).pattern, texts)
    counts.append([0, 0])
    draw = random.Random(91)
    parts = ("Avery", "Il", "I.", "J", "J.", "11", "10", "く", "くく", "辻", "O'Neil", "I'I", "'t", "ガ.", "ガ\u309a", "Smith",
             f"Bo{APART_MARK}do", f"I{APART_MARK}l", f"I{OWN_KANA}l", f"Neil{HS}'", HS, "一", "ノ")
    typed = (" ", "  ", ".", ". ", "! ", "?", "'", "-", "|", "l", "1", "(", ")", APART_MARK, "\u3099", F, "x", "\u0430", "")
    for i in range(250):
        name = " ".join(draw.choice(parts) for _ in range(draw.randint(1, 3))) + draw.choice(("", "", " (HR)", ".", f" ({APART_MARK})"))
        r = i % len(sc.NAME_READINGS)
        pieces = re.findall(r"\w+|\W", name)
        texts = [sc.name_fold(draw.choice(("", "x", "Ask ")) + "".join(
            p if draw.random() < 0.9 else draw.choice(typed) for p in pieces * draw.randint(1, 2))
            + draw.choice(("", " x", "|", ".")), r) for _ in range(20)]
        ways = [sc.name_pattern(name, r), *sc.label_covers(name, r)]
        same(draw.choice(ways).pattern, texts)
    got = wrong[:5]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-linear-language", got == [] and [n for n, _ in counts] == [364 * len(small_patterns), 1555 * 16, 1555 * 10, 5000]
    and all(hit >= least for (_, hit), least in zip(counts, (5000, 500, 100, 1000))), f"[compared, with a match] {counts!r}, wrong {got!r}")
# name-linear-cost: the texts that re needs minutes or years for, each of
# about 100,000 characters: the ones of the issue, two for a KANA_MARK of the
# name's own (one mark on separators, 14 on strokes), two for names of signs
# alone with marks of their own (an APART, and a KANA_MARK with the signs
# apart), two for a lone letter that the table reads as a blank
# (Replikanti/interviewscam#106), two for a sentence end in a cover (stored marks between words of
# strokes, and words that read as marks), a name of 40 words of strokes, and
# three that hold the name, once at the end, 5,555 times, and as one match of
# 99,012 characters. The slowest took 1.4 s, so 5 s leaves room for a slow
# runner.
try:
    got, bad = [], []
    signal.signal(signal.SIGALRM, too_slow)
    for name, text, want in (
            (f"Bo{APART_MARK}do{APART_MARK}go{APART_MARK}ho{APART_MARK}m",
             "BoXdoXgoXhoXx ".replace("X", APART_MARK * 80) * 300, 0),
            ("Il " * 6 + "Smith", ("|" * 80 + " x ") * 1_200, 0),
            ("Il " * 40 + "Smith", "Il " * 33_000 + "x", 0), ("Avery Il Il Smith", "Avery " + "Il" * 50_000 + " x", 0),
            ("Avery Li Li Smith", "Avery " + "Il" * 50_000 + " x", 0),
            ("Avery 11 Smith", "Avery" + f"{F}1" * 50_000 + " x", 0),
            ("Avery 11 11 11 Smith", "Avery" + f"{F}1" * 50_000 + " x", 0),
            ("11 " * 9 + "Smith", (f"{F}1" * 60 + " x") * 820, 0), ("I'I Smith", "I'" * 50_000, 0),
            ("一 Smith", "ー " * 50_000, 0), ("一 " * 9 + "Smith", ("ー " * 60 + "x ") * 800, 0),
            ("I. Anson", "I." * 50_000, 0), ("くく Smith", "くく " * 33_000, 0),
            (f"{OWN_KANA}Smith", F * 99_999 + "Q", 0), ("Avery " + f"I{OWN_KANA}" * 14, "Avery " + "|" * 99_990 + "x", 0),
            ("(" + f"{APART_MARK}(" * 6, ("(" + APART_MARK * 60) * 1_600 + "x", 228),
            ("/\u309a " * 24 + "/", (f"/{OWN_KANA}" * 24 + "x ") * 1_350, 0),
            ("Il?! " * 6 + "Smith", "||?! " * 20_000 + "x", 0), ("\u0660 " * 7 + "Page", ". " * 50_000 + "x", 0),
            ("Il Smith", "x " * 49_990 + "Il Smith", 1), ("Il Smith", "Il Smith, Riley x " * 5_555, 5_555),
            ("Avery Il Smith", "Avery" + "|" * 99_002 + "Smith", 1)):
        folds = [sc.name_fold(text, r) for r in R]
        patterns = [[sc.name_pattern(name, r), *sc.label_covers(name, r)] for r in R]
        start = time.process_time()
        signal.alarm(60)
        spans = [[len([m.span() for m in p.finditer(folds[r])]) for p in patterns[r]] for r in R]
        signal.alarm(0)
        got.append(round(time.process_time() - start, 3))
        if got[-1] >= 5 or max(map(max, spans)) != want:
            bad.append((ascii(name), got[-1], spans))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    bad = repr(exc)
finally:
    signal.alarm(0)
row("name-linear-cost", bad == [], f"wrong (name, seconds, matches) {bad!r}, seconds {got!r}")
# name-linear-only-where-needed: re is several times faster, so a name leaves it
# only for one of the reasons in name_pattern: a mark of its own (an APART or a
# KANA_MARK, also in a name of signs alone), a digit word with two spellings,
# and a word before the last one of characters that separate too. Two
# LinearPatterns that are equal are one for label_covers, as two of re are.
twice = []
try:
    got = {n: [r for r in R if isinstance(sc.name_pattern(n, r), sc.LinearPattern)] for n in (
        "Riley Example", "Sean O'Neil", "ガ. Page", "Avery Il", "Page くく", "Agent 42", "(((", f"Bo{APART_MARK}do Page", f"({APART_MARK}(", "/\u309a /", f"{OWN_KANA}Smith",
        "Avery 10", "Il Page", "1 Page", "くく Page", "一 Page", "Page 一")}
    twice = [(n, r) for n in ("Il Page", "Avery 10", "くく Page") for r in R
             if len({p.pattern for p in sc.label_covers(n, r)}) != len(sc.label_covers(n, r))]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-linear-only-where-needed", got == {
    "Riley Example": [], "Sean O'Neil": [], "ガ. Page": [], "Avery Il": [], "Page くく": [], "Agent 42": [], "(((": [],
    f"Bo{APART_MARK}do Page": [3, 6], f"({APART_MARK}(": [1, 2, 3, 4, 5, 6],
    "/\u309a /": [1, 2, 3, 4, 5, 6], f"{OWN_KANA}Smith": [3, 6], "Avery 10": [1, 2, 3, 4, 5, 6], "Il Page": [3, 6],
    "1 Page": [3, 6], "くく Page": [1, 2, 3, 4, 5, 6],
    "一 Page": [1, 2, 3, 4, 5, 6], "Page 一": []} and twice == [],
    f"got (name, readings with the matcher) {got!r}, the same pattern twice {twice!r}")
# name-linear-unknown-syntax: what the matcher cannot read stops the check when
# the pattern is made, before any text is searched. Only a match of no
# character shows later, on a text that has one.
refused = []
for pattern in ("a{2}", "(ab)", "(?:ab)+", "a|b)", "(?:a", "(?:a|b", "^a", "a$", ".", "(?:a|bc)*", "(?:)*", "(?:a(?=b))*", "a??", "a+?",
                "a++", "a**", "*a", "(?:ab)*?", "(?>a)*", "(?>a", "a*?+", "a?+?", "a*+?", "(?P<n>a)", "(?i)a", "(?#a)b", r"a\b", r"(?:a)\1", r"\x61", "[a", "[]a]",
                "[^]a]", "a\\", "(?<=ab+)a", "(?<=a(?=b))b", "(?<=(?>a))b", "(?<=a?+)b"):
    try:
        sc.LinearPattern(pattern)
        refused.append(f"{pattern} is read")
    except sc.UsageError:
        pass
    except Exception as exc:  # noqa: BLE001 - the row reports any crash
        refused.append(f"{pattern} {exc!r}")
for pattern in ("a*", "a?", "a*?", "a?+", "(?>a*)", "(?=b)", "(?:)"):
    try:
        list(sc.LinearPattern(pattern).finditer("b"))
        refused.append(f"{pattern} matches nothing")
    except sc.UsageError:
        pass
    except Exception as exc:  # noqa: BLE001 - the row reports any crash
        refused.append(f"{pattern} {exc!r}")
row("name-linear-unknown-syntax", refused == [], f"not refused {refused!r}")
# R18 lets a name that ends in a mark drawn apart stand only where R5 finds it
# before a next word (r5_past_r0, Replikanti/interviewscam#95). The second
# reading of that text drops the mark as well, so R18 judges a name as with no
# second reading at all, but for one in capitals whose small-letter form it
# lets stand already (" " + U+0344 ends in a mark in R3 only, and R2 finds it).
try:
    ends = ("ミガ\u20d2", "ミー\u20d2", "カ\u309b", "Zoe\u20d2", "Zoe \u20d2", "Zoe\u02cc\u20d2",
            "ガ\u309a", "ͺ\u20d2", "\ufe31\u20d2", "一\u20d2", "10\u20d2", f"10{Q}\u20d2",
            "Zoe \u0344")
    names = [h + e for h in ("", "Page ", "ЛУКА ", "ЛУКА", "ΆΝΝΑ ", "ЛУКА 10 ", f"10{Q}", f"Bi{Z}11{Z}y ",
                             "דוד 10 ", "ЯН דוד ") for e in ends]
    twice = sum(sc.reads_twice(n + " x", True) for n in names)
    found_past = [sc.r5_past_r0(n) for n in names]
    keep = sc.reads_twice
    sc.reads_twice = lambda text, capital_i: False
    try:
        alone = [sc.r5_past_r0(n) for n in names]
        small = [sc.r5_past_r0(sc.small_letters(n)) for n in names]
    finally:
        sc.reads_twice = keep
    got = ([ascii(n) for n, a, b, c in zip(names, found_past, alone, small) if a != b and not (a and c)],
           twice, sum(found_past), len(names) - sum(found_past), sum(found_past) - sum(alone))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-second-reading-r18", isinstance(got, tuple) and got[0] == [] and all(got[1:]),
    f"got (names judged differently, read twice, found, not found, found as their small letters) {got!r}")
# The verdict phrases (R14, render rule 5; Replikanti/interviewscam#71): each
# of BLANKS draws as a blank and is no whitespace, so between two words of a
# phrase it reads as a space and inside a word as nothing. verdict-blanks:
# per blank and phrase, the blank for each space, doubled in upper case after
# "x" + blank, between spaces, before U+200B and between all characters,
# no hit after a glued "x", and four blanks for each space and between all
# characters; the two literal sets; separators that are no
# blank and the forged U+E004 stay unread; both of two overlapping phrases;
# and no two quantifiers next to each other in a pattern (linear cost).
# verdict-page-* and verdict-record-*: one row per blank and rule, through
# the rule's own function and every kind of text it reads.
PHRASES = ("verified scam", "confirmed scam", "is a scam", "scam company", "fraudulent company")
BLANKS = (*FILLERS, 0x2800)
try:
    vp = sc.verdict_phrases
    bad = [f"U+{cp:04X} {p!r} {i}" for cp in BLANKS for b in (chr(cp),) for p in PHRASES
           for i, ok in enumerate((
               vp("This " + p.replace(" ", b)) == {p}, vp("x" + b + p.upper().replace(" ", b * 2) + b) == {p},
               vp(p.replace(" ", " " + b + " ")) == {p}, vp(p.replace(" ", b + "\u200b")) == {p},
               vp(b.join(p)) == {p}, vp("x" + p.replace(" ", b)) == set(),
               vp(p.replace(" ", b * 4)) == {p}, vp((b * 4).join(p)) == {p})) if not ok]
    got = (bad, sorted(sc.BLANKS_AS_APART) == sorted(BLANKS), sc.VERDICT_PHRASES == PHRASES,
           [vp("verified" + c + "scam") for c in ("", "\u200b", "-", "\ue004", "x")],
           [vp(t) for t in ("", " ", *map(chr, BLANKS))], sorted(vp("this is a scam company")),
           [p for p, r in sc.verdict_patterns().items() if re.search("[*+]" + sc.APART + r"\*|\*\[", r.pattern)])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-blanks", got == ([], True, True, [set()] * 5, [set()] * 7, ["is a scam", "scam company"], []),
    f"got {got!r}")
for cp in BLANKS:
    b, q = chr(cp), "".join(f"%{x:02X}" for x in chr(cp).encode())
    try:
        got = [len(sc.verdict_page_problems(sc.parse_render_page(
            f"<!doctype html><html><body><main>{body}</main></body></html>"))) for body in (
                f"<p>This is verified{b}scam</p>", f"<p>This is <b>verified</b>&#{cp};<i>scam</i></p>",
                f"<p title='verified{b}scam'>x</p>", f"<a href='/?q=verified{q}scam'>x</a>",
                f"<details><summary>x</summary>verified{b}scam</details>",
                f"<script type=application/ld+json>{{\"name\": \"verified\\u{cp:04x}scam\"}}</script>",
                "<p>This is verifiedscam</p>")]
    except Exception as exc:  # noqa: BLE001
        got = repr(exc)
    row(f"verdict-page-{cp:04x}", got == [1] * 6 + [0], f"got {got!r}")
    try:
        got = [len(sc.verdict_problems(types.SimpleNamespace(
            data={"params": {"summary": summary}}, body=body, artifacts=[]))) for summary, body in (
                (f"verified{b}scam", ""), ("", f"This **is a**{b}scam."), ("", f"verified&#{cp};scam"),
                ("", f"<b>verified</b>&#x{cp:x};scam"), (f"is{b}a scam", f"scam{b}company"), ("verifiedscam", "xis a scam"))]
    except Exception as exc:  # noqa: BLE001
        got = repr(exc)
    row(f"verdict-record-{cp:04x}", got == [1, 1, 1, 1, 2, 0], f"got {got!r}")
# The verdict phrases written with look-alike letters (R14, render rule 5;
# Replikanti/interviewscam#89): verdict_phrases also searches the confusables
# skeleton (verdict_look_fold). verdict-lookalike-table: for each phrase and
# each of its letters, every source of the pinned table that the stroke
# skeleton folds to that letter, for "i" also to "l", for both also to a
# stroke, no category left out; at least 4,732 texts (Python 3.11's Unicode
# database; 4,798 on 3.12.3), so the row cannot pass empty.
# verdict-lookalike-forms: literal texts, found and not found; the ones after
# "plain reading" are found by the plain fold only, the ones after "either
# reading" hold a letter only the plain fold reads (U+02E2) next to one only
# the skeleton reads. Under "scam company" the plain fold finds another
# phrase of the same text, so the look-alike reading runs always, not only
# when the plain one finds nothing; the plural and the phrase after 3,000
# characters hold the open right edge and the whole text (QA round 1).
try:
    vp, strokes = sc.verdict_phrases, (sc.STROKE, sc.STROKE_CJK)
    folds = {chr(cp): sc._skeleton(chr(cp), False, True, stroke=True) for cp in sc.confusable_tables()[0]}
    texts = [(p, i, s) for p in PHRASES for i, c in enumerate(p) if c != " "
             for want in ((sc._skeleton(c, False, True), *("l" if c == "i" else ""), *(strokes if c in "il" else ())),)
             for s, fold in folds.items() if fold in want]
    got = (len(texts) >= 4732, [f"{p!r} {i} U+{ord(s):04X}" for p, i, s in texts
                                if p not in vp("This " + p[:i] + s + p[i + 1:])][:20])
    detail = f"{len(texts)} texts"
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = detail = repr(exc)
row("verdict-lookalike-table", got == (True, []), f"{detail}, got (enough texts, missed) {got!r}")
FOUND = {
    "is a scam": ("is a \u0455cam", "is a sc\u0430m", "ls a scam", "\u4e28s a scam", "1s a sc\u0430m", "is a scarn",
                  # plain reading
                  "x\x7fis a scam", "x\u20d2is a scam", "\u00d7is a scam", "x \ue002is a scam"),
    "verified scam": ("v\u0435rified scam", "verified \u0455cam", "verified sc\u0430m", "VERlFIED SCAM", "VER\u0406FIED SCAM",
                      "VERIFl\u0415D SCAM", "ver1f1ed scam", "|v\u0435rified scam|", "v\u0435rified\u3164scam",
                      "v\u0435r\u2800ified scam", "v\u0435rified \u2800 scam", "ve\u0301rified sc\u0430m",
                      "\uff56\uff45\uff52\uff49\uff46\uff49\uff45\uff44 \uff53\uff43\u0430\uff4d",
                      "ver\u07d3\u07caied scam", "ver\u07d31ied scam", "v\u0435r\u200bified scam", "v\u0435rified\n  scam",
                      "verified sc\u0430ms", "x " * 1500 + "v\u0435rified scam",
                      # a stroke that is no cased letter leaves the edge open
                      "\u2223v\u0435rified scam", "\u01c0v\u0435rified scam", "\u4e28v\u0435rified scam",
                      # either reading
                      "verified \u02e2c\u0430m", "v\u0435\u24c7ified s\u24b8am"),
    "confirmed scam": ("c0nf1rmed scam", "c\u043enfirmed scam", "confirrned scam"),
    "scam company": ("scarn cornpany", "\u0455cam comp\u0430ny", "is a scam and a sc\u0430m company", "AI sc\u0430m company",
                     "scam c\u00bamp\u0430ny"),
    "fraudulent company": ("frauduIent company", "fraudu1ent company", "fraudu\u4e28ent company", "fr\u0430udulent company", "fr\u0430udu\u24dbent company", "\u017fr\u0430udulent company"),
}
UNFOUND = ("", " ", "\u3164", "\x7f", "xv\u0435rified scam", "this\u0430 scam", "v\u0435rifiedscam", "v\u0435rified\x7fscam",
           "v\u0435rified\u200bscam", "v\u0435rified\u20d2scam", "verified\u20d2scam", "v\u0435rified-scam",
           "ver\u07ca\u07d3ied scam", "v\u0435rified\ue004scam", "ver\ue002fied scam", "ver\ue003fied scam",
           "is it a company", "this is a scan", "a confirmed company",
           # a cased letter or a form of an ASCII letter or digit glued to the left edge
           "Is IIS a scam?", "The AIscam company", "ISCAM COMPANY", "AIverified scam", "1verified scam", "\U0001d7cfverified scam",
           "\u0142scam company", "\u00f0verified scam", "\u0198verified scam", "\u0406scam company",
           "\u2160verified scam", "\u2070verified scam",
           # U+017F draws as an f
           "is a \u017fc\u0430m")
# Every character that the skeleton turns into a space and that is no
# whitespace itself (U+00A8, a spacing diacritic) draws a sign, so it is no
# gap; nor is one whose skeleton is marks alone, which are dropped (U+309C),
# unless it is a mark or an invisible itself. Taken from the skeleton of every
# source of the table and every character with a decomposition: the 22 that
# stand alone, the two Arabic word ligatures and the 4 of marks alone. The
# marks (U+0301, U+20D2, U+309A), U+200B and U+1AD9, a mark of the table
# that an older Python does not know, are still dropped.
SIGNS = [chr(cp) for cp in range(0x80, 0x20000) if not 0xD800 <= cp < 0xF900 and not chr(cp).isspace()
         and cp not in sc.INVISIBLE and cp not in BLANKS and unicodedata.category(chr(cp))[0] not in "MC"
         and (cp in sc.confusable_tables()[0] or unicodedata.decomposition(chr(cp)))
         for skeleton in (sc._skeleton(chr(cp), False, True),) if not skeleton or " " in skeleton]
try:
    got = ([ascii(t) for p, found in FOUND.items() for t in found if p not in vp(t)],
           [ascii(t) for t in UNFOUND if vp(t)])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-lookalike-forms", got == ([], []), f"got (missed, wrongly found) {got!r}")
try:
    got = (len(SIGNS) >= 28 and set("\u00a8\u2017\ufe70\u309c\uff9f\u109e\u2982") <= set(SIGNS),
           [ascii(s) for s in SIGNS if vp(f"verified{s}scam") or vp(f"v\u0435rified{s}scam") or vp(f"is{s}a{s}scam")
            or vp(f"v\u0435rified {s} scam") or vp(f"is a {s}scam") or vp(f"v\u0435rified{s} scam") or vp(f"v\u0435ri{s}fied scam")
            or not vp(f"{s}v\u0435rified scam{s}")],
           [ascii(m) for m in "\u0301\u20d2\u309a\u200b\u1ad9" if not vp(f"is a {m}scam") or not vp(f"v\u0435ri{m}fied sc{m}am")])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-lookalike-signs", got == (True, [], []), f"{len(SIGNS)} signs, got (enough signs, read wrong, marks not dropped) {got!r}")
# verdict-page-lookalike and verdict-record-lookalike: the four forms of the
# issue, U+007F after a space and U+032E in a word (Replikanti/interviewscam#69)
# through each rule's own function and every kind of text it reads, and one text
# per kind that stays unflagged.
SPLIT = (("v\u0435rified", "scam"), ("verified", "\u0455cam"), ("verified", "sc\u0430m"), ("VERlFIED", "SCAM"), ("is a", "\x7fscam"),
         ("veri\u032efied", "scam"))
try:
    got = [[len(sc.verdict_page_problems(sc.parse_render_page(
        f"<!doctype html><html><body><main>{body}</main></body></html>"))) for body in (
            f"<p>This {a} {b}</p>", f"<p>This <b>{a}</b> <i>{b[0]}</i>{b[1:]}</p>", f"<p title='This {a} {b}'>x</p>",
            f"<a href='/?q={urllib.parse.quote(a + ' ' + b)}'>x</a>",
            f"<details><summary>x</summary>This {a} {b}</details>",
            f"<script type=application/ld+json>{json.dumps({'name': a + ' ' + b})}</script>", f"<p>This {a}{b}</p>")]
        for a, b in SPLIT]
except Exception as exc:  # noqa: BLE001
    got = repr(exc)
row("verdict-page-lookalike", got == [[1] * 6 + [0]] * 6, f"got {got!r}")
# verdict-page-drawn-blocks: every block is a bidi paragraph of its own, so a
# right-to-left letter in one leaves the next as it is stored. Found after a
# <p>, <li>, <br> and <h2>, before one, with a hidden element inside the
# phrase (the shown text alone holds it) and in the loose text of a closed
# <details> after a block (the text with hidden content alone holds it); in
# one paragraph the letters draw reversed and stay unflagged, as do glued words.
T8 = "\u05d8erified scam"
try:
    got = [len(sc.verdict_page_problems(sc.parse_render_page(
        f"<!doctype html><html><body><main>{body}</main></body></html>"))) for body in (
            f"<p>\u05d0</p><p>{T8}</p>", "<p>\u05d0</p><p>1s a scam</p>", f"<ul><li>\u05d0</li><li>{T8}</li></ul>",
            f"<p>\u05d0<br>{T8}</p>", f"<h2>\u05d0</h2><p>{T8}</p>", "<p>This scam compan\u07cc</p><p>\u05d0</p>",
            "<p>\u05d0</p><p>\u05d8erified <span hidden>x</span>scam</p>",
            f"<details><summary>x</summary>\u05d0<p>y</p>{T8}</details>",
            f"<p>\u05d0{T8}</p>", f"<p><b>\u05d0</b>{T8}</p>", "<p>\u05d0</p><p>\u05d8erifiedscam</p>")]
except Exception as exc:  # noqa: BLE001
    got = repr(exc)
row("verdict-page-drawn-blocks", got == [1] * 8 + [0] * 3, f"got {got!r}")
try:
    got = [[len(sc.verdict_problems(types.SimpleNamespace(
        data={"params": {"summary": summary}}, body=body, artifacts=[]))) for summary, body in (
            (f"This {a} {b}.", ""), ("", f"This {a} {b}."), ("", f"This **{a}** {b}."), ("", f"This <b>{a}</b> {b}."),
            (f"{a}{b}", f"x{a} {b}"))] for a, b in SPLIT]
    got.append([len(sc.verdict_problems(types.SimpleNamespace(data={"params": {}}, body=body, artifacts=[])))
                for body in ("v&#x435;rified scam", "v&#1077;rified scam", "x&#x435; scam")])
except Exception as exc:  # noqa: BLE001
    got = repr(exc)
row("verdict-record-lookalike", got == [[1] * 4 + [0]] * 6 + [[1, 1, 0]], f"got {got!r}")
# verdict-late-marks (Replikanti/interviewscam#69): the 15 marks that the table
# reads as a mark newer than this Python's Unicode data are read as nothing, as
# U+0331 is: per mark and phrase inside each word, before and after a space and
# at both ends the phrase is found, glued between two words it is not. The fold
# with the unknown sign is still searched: in "x" + U+032E + the phrase the sign
# is the left edge. The end of one fold and the start of the other are no
# phrase: "sca" ends the last text and "m company" starts it.
try:
    bad = [f"U+{cp:04X} {p!r} {i}" for cp in LATE_SOURCES for c in (chr(cp),) for p in PHRASES
           for i, (text, want) in enumerate((
               (p.replace(" ", c + " "), True), (p.replace(" ", " " + c), True), (c + p + c, True),
               *(("This " + p[:at] + c + p[at:] + ".", True) for at in range(1, len(p)) if " " not in p[at - 1:at + 1]),
               (p.replace(" ", c), False)))
           if vp(text) != ({p} if want else set())]
    got = bad, [vp(t) for t in ("x\u032e\u0455cam company", "x\u0455cam company", "veri\u032e\u032e\u0331fied scam", "\u032e",
                              "m company x\u032e sca")]
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-late-marks", got == ([], [{"scam company"}, set(), {"verified scam"}, set(), set()]), f"got (read wrong, edges) {got!r}"[:900])
# verdict-zero-width-controls: U+007F alone adds no width in Chrome
# (ADR-0004 Numbers), so it reads as nothing next to a space, inside a word
# and before the phrase; a control that draws a sign stays a character.
try:
    got = (sc.ZERO_WIDTH_CONTROLS, [ascii(t) for t in (
        "is a \x7fscam", "is a\x7f scam", "is \x7f a scam", "is a sc\x7fam", "\x7fis a scam", "This \x7fis a scam",
        "is a \x7f\x7f scam", "is a \x7fsc\u0430m") if vp(t) != {"is a scam"}],
        [ascii(t) for c in "\x01\x1b\x80\x9f" for t in (f"is a {c}scam", f"is a{c} scam", f"is a sc{c}am") if vp(t)])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-zero-width-controls", got == ((0x7F,), [], []), f"got (set, missed, wrongly found) {got!r}")
# name-zero-width-control (Replikanti/interviewscam#93): fold_words keeps
# U+007F, so rule 4 still finds the name Li Ke written with it between the
# words; rule 19 refuses the character itself, once per file.
try:
    got = (sc.fold_words("Li\x7fKe"), flagged("Li Ke", "Quinn Vale", "Ask Li\x7fKe x"),
           [len(sc.bidi_file_problems([text, text], [text, text])) for text in ("Ask Li\x7fKe x", "Ask Li Ke x")])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-zero-width-control", got == ("li\x7fke", ["name"], [1, 0]), f"got (fold, rule 4, rule 19) {got!r}")
# drawn-control-* (Replikanti/interviewscam#108): the controls and
# noncharacters of Bidi_Class BN that no fold drops (DRAWN_CONTROLS). Rule X9
# removes them and a browser draws a sign for them, so R16 and render rule 19
# refuse them. Every member is proven here, because a row of the two
# bidi-cases.tsv tables takes seconds; the tables prove each class through
# the command. BN_LEFT is derived from the vendored Unicode table, not read
# from the constant, so a member missing there fails each row.
BN_LEFT = [cp for cp, c in enumerate(sc.bidi_tables()[0])
           if c == sc.BIDI_CLASSES.index("BN") and cp not in sc.INVISIBLE and cp != 0x7F]
DRAWN_KIND = "holds the control or noncharacter "


def r16(text):
    """R16's findings on text as a front-matter string, then as a body line."""
    return [[p.split("; record text")[0] for p in sc.bidi_problems(types.SimpleNamespace(
        data=data, body=body, body_line=7))] for data, body in (({"params": {"summary": text}}, "x"), ({}, "x\n" + text))]


def rule19(rel, text):
    """Rule 19's findings on one built file with this text."""
    data = text.encode("utf-8")
    page = None if rel.endswith(".json") else sc.parse_render_page(text)
    return [p.split("; a built page")[0] for p in sc.bidi_file_problems(
        sc.file_texts(rel, data, page), sc.written_texts(rel, data, page))]


def drawn_page(body):
    return rule19("public/x/index.html", f"<!doctype html><html><body><main>{body}</main></body></html>")


def drawn_jsonld(text):
    return drawn_page(f"<script type=application/ld+json>{json.dumps({'name': text})}</script>")


# drawn-control-set: the constant is that set, 54 controls and 66
# noncharacters, and shares no member with the bidi controls.
try:
    got = (sorted(sc.DRAWN_CONTROLS) == BN_LEFT, len(sc.DRAWN_CONTROLS),
           [sum(unicodedata.category(chr(cp)) == c for cp in BN_LEFT) for c in ("Cc", "Cn")],
           sorted(sc.DRAWN_CONTROLS & {*sc.BIDI_CONTROLS, *sc.ZERO_WIDTH_CONTROLS}))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("drawn-control-set", got == (True, 120, [54, 66], []), f"got (the derived set, size, [Cc, Cn], shared) {got!r}")
# drawn-control-refused: per member one R16 finding for a text that is the
# character, starts or ends with it or holds it twice in a row, in front
# matter and in the body, one for both numeric references in the body alone
# (&#0; is U+FFFD to HTML and to Hugo), and one rule 19 finding for a page, an
# attribute, a JSON-LD string, a JSON string and a path. Several members in
# one text: one finding, in code point order.
try:
    bad = []
    for cp in BN_LEFT:
        c, want = chr(cp), DRAWN_KIND + f"U+{cp:04X}"
        front, line = [f"params.summary: {want}"], [f"body line 8: {want}"]
        texts = [(t, front) for t in (c, c + "x", "x" + c, "x" + c + c + "y")]
        texts += [(t, []) for t in (f"x&#{cp};y", f"x&#x{cp:X};y", f"&#X{cp:04x}") if cp]
        bad += [(f"U+{cp:04X}", ascii(t), g) for t, in_front in texts for g in (r16(t),) if g != [in_front, line]]
        for place, g in (("page", drawn_page(f"<p>x{c}y</p>")), ("attribute", drawn_page(f'<p title="{c}">x</p>')),
                         ("json-ld", drawn_jsonld(f"x{c}y")), ("json", rule19("public/x.json", json.dumps({"a": ["x" + c]}))),
                         ("json key", rule19("public/x.json", json.dumps({c: 1}))), ("path", rule19(f"public/x{c}.json", "{}"))):
            if g != [f"rule 19: {want}"]:
                bad.append((f"U+{cp:04X}", place, g))
    several = "x\U0010ffffy\ufdd0\x80 \x80\x01"
    want = DRAWN_KIND + "U+0001, U+0080, U+FDD0, U+10FFFF"
    got = (len(BN_LEFT), bad[:5], r16(several), drawn_page(f"<p>{several}</p>"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    want, got = "", repr(exc)
row("drawn-control-refused", got == (120, [], [[f"params.summary: {want}"], [f"body line 8: {want}"]], [f"rule 19: {want}"]),
    "120 members" if got[0] == 120 and not got[1] else f"got (members, wrong, several in R16, several in rule 19) {got!r}")
# drawn-control-neighbours: the other ten C0 and C1 controls (Bidi_Class B, S
# or WS, which rule X9 keeps), the code points next to each range, the
# references that stand for no member, and U+007F with its own finding only.
try:
    kept = [*range(0x09, 0x0E), *range(0x1C, 0x20), 0x85]
    texts = ["x" + chr(cp) + "y" for cp in kept + [0x20, 0x7E, 0xA0, 0xFDCF, 0xFDF0, 0xFFFD, 0x1FFFD, 0x20000, 0x10FFFD]]
    texts += ["x&#0;y", "x&#x0;y", "x&amp;#128;y", "x&#9;y", "x&#133;y", "x&#xFDCF;y"]
    got = ([ascii(t) for t in texts if r16(t) != [[], []] or drawn_page(f"<p>{t}</p>") or drawn_jsonld(t)
            or rule19("public/x.json", json.dumps([t]))],
           [cp for cp in range(0xA0) if unicodedata.category(chr(cp)) == "Cc" and cp not in BN_LEFT] == sorted([*kept, 0x7F]),
           r16("x\x7fy"), drawn_page("<p>x\x7fy</p>"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
ZW = "holds the zero-width control U+007F"
row("drawn-control-neighbours", got == ([], True, [[f"params.summary: {ZW}"], [f"body line 8: {ZW}"]], [f"rule 19: {ZW}"]),
    f"got (refused, the ten others, U+007F in R16, in rule 19) {got!r}")
# drawn-control-percent: a page shows a percent-encoded control as its
# percent signs and digits, and an attacker's URL can hold one (%00), so
# none is refused; the two other kinds are, as before.
try:
    def percent(text):
        return [*sum(r16(text), []), *drawn_page(f'<p title="{text}">x {text} <a href="/?q={text}">x</a></p>'),
                *drawn_jsonld(text), *rule19("public/x.json", json.dumps([text])), *rule19(f"public/{text}.json", "{}")]
    got = ([f"U+{cp:04X}" for cp in BN_LEFT for q in (urllib.parse.quote(chr(cp)),) if percent(q) or percent(q.replace("%", "%25"))],
           [len(sum(r16(t), [])) for t in ("a%7Fb", "a%E2%80%AEb")],
           [drawn_page(f'<p title="{t}">x</p>') for t in ("a%7Fb", "a%E2%80%AEb")])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("drawn-control-percent", got == ([], [2, 2], [[f"rule 19: {ZW}"], ["rule 19: holds the bidi control U+202E RIGHT-TO-LEFT OVERRIDE"]]),
    f"got (refused, R16 findings of the other kinds, rule 19 of the other kinds) {got!r}")
# drawn-control-front-matter-reference: the templates escape a front-matter
# string, so a page shows a reference there as its digits, and R16 reads this
# kind as written there; the body is Markdown, where Hugo decodes it. The two
# other kinds are decoded in both places, as before.
try:
    got = ([[len(found) for found in r16(t)] for t in (
        "https://vendor.example/showthread.php?t=12&#14", "https://vendor.example/?t=12&#20;", "java&#1;script", "x&#xFDD0;y")],
        [[len(found) for found in r16(t)] for t in ("x&#127;y", "x&#x202E;y", "x&rlm;y")])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("drawn-control-front-matter-reference", got == ([[0, 1]] * 4, [[1, 1]] * 3),
    f"got (this kind, the other kinds: findings in [front matter, body]) {got!r}")
# drawn-control-xml-reference: XML reads &#138; as U+008A, as Python's XML
# parser shows, and HTML as a letter through windows-1252. So rule 19 refuses
# every member as a reference in an SVG file, and one in a file of each XML
# suffix, also in capitals; in HTML the 27 of windows-1252 pass.
try:
    def svg(text, suffix=".svg"):
        return rule19(f"public/x{suffix}", f'<svg xmlns="http://www.w3.org/2000/svg"><text>{text}</text></svg>')
    got = (xml.etree.ElementTree.fromstring("<a>&#138;</a>").text,
           [f"U+{cp:04X}" for cp in BN_LEFT if cp for ref in (f"&#{cp};", f"&#x{cp:X};")
            if svg(f"Morgan{ref}Placeholder") != [f"rule 19: {DRAWN_KIND}U+{cp:04X}"]],
           [s for s in (".svg", ".xml", ".xsl", ".xslt", ".rss", ".atom", ".SVG")
            if svg("x&#138;y", s) != [f"rule 19: {DRAWN_KIND}U+008A"]],
           [t for t in ("x&#0;y", "x&amp;#138;y", "x&#133;y", "x%C2%8Ay") if svg(t)],
           [cp for cp in range(0x80, 0xA0) if drawn_page(f"<p>x&#{cp};y</p>")])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("drawn-control-xml-reference", got == ("\x8a", [], [], [], [0x81, 0x8D, 0x8F, 0x90, 0x9D]),
    f"got (XML's reading, members missed, suffixes missed, wrongly refused, refused in HTML) {got!r}")
# verdict-lookalike-linear: no two quantified atoms side by side in a
# look-alike pattern, read from the pattern's text, so no run can be split
# in two ways and the cost stays linear.
try:
    looks = {p: re.findall(r"(\[[^\]]+\]|[^\[\]*+])([*+]?)", r.pattern.removeprefix(r"(?<!\w)"))
             for p, r in sc.verdict_look_patterns().items()}
    got = (sorted(looks) == sorted(PHRASES),
           ["".join(a + q for a, q in atoms) == sc.verdict_look_patterns()[p].pattern.removeprefix(r"(?<!\w)")
            for p, atoms in looks.items()],
           [p for p, atoms in looks.items() if any(q and r for (_, q), (_, r) in zip(atoms, atoms[1:]))])
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("verdict-lookalike-linear", got == (True, [True] * 5, []), f"got {got!r}")
# Fix round 1, review run 1 finding 3 (a gap on the base too): an invisible
# that is no filler (U+200B, U+00AD, U+2060) draws no gap, and the readings
# drop it, so inside a word of capitals caps_l steps over it: "Ml" + x +
# "LA" and "Rl" + x + "LEY" keep their "l" a stroke, found in R3 and by R5.
# Per member of INVISIBLE (the fillers included) at caps_l itself: the "l"
# before it, after it, with it on the left ("L" + x + "Al": the left scan
# steps over it), on both sides ("M" + x + "l" + x + "LA": no capital
# touches the "l", so CAPS_L must find it past the invisibles) and with it
# as a word end ("MlLA" + x + "x"); the three named members and U+3164 end
# to end, the last two on both sides of the "l" (missed on the base).
try:
    M, Rl = "Mila Placeholder", "Riley Placeholder"
    caps = [f"U+{cp:04X}" for cp in sorted(sc.INVISIBLE) for x in (chr(cp),)
            if sc.caps_l("Ml" + x + "LA")[1] != sc.STROKE or sc.caps_l("M" + x + "lA")[2] != sc.STROKE
            or sc.caps_l("L" + x + "Al")[-1] != sc.STROKE or sc.caps_l("M" + x + "l" + x + "LA")[2] != sc.STROKE
            or sc.caps_l("MlLA" + x + "x")[1] != sc.STROKE]
    ends = [(hits(n, t), sc.r5_reading(sc.r5_patterns(n), t))
            for x in ("\u200b", "\u00ad", "\u2060")
            for n, t in ((M, "Ask x Ml" + x + "LA PLACEHOLDER x"), (Rl, "Ask x Rl" + x + "LEY PLACEHOLDER x"),
                         ("Riko", "Ask x Rl" + x + "KO x"), (Rl, "Ask x R" + x + "lLEY PLACEHOLDER x"))]
    ends += [(hits(M, t), sc.r5_reading(sc.r5_patterns(M), t))
             for x in ("\u200b", "\u00ad", "\u2060", "\u3164") for t in ("Ask x M" + x + "l" + x + "LA PLACEHOLDER x",)]
    got = (caps, ends, len(sc.INVISIBLE) > 4000, sc.caps_l("Ml\u200bla"), hits("Ali", "Al\u200bl x"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-caps-l-past-invisibles", got == ([], [([3], 3)] * 16, True, "Ml\u200bla", []),
    f"{len(sc.INVISIBLE)} members" if got == ([], [([3], 3)] * 16, True, "Ml\u200bla", [])
    else f"got (members read wrong, found, members counted, lower case, Ali) {got!r}")
# Fix round 1, QA finding B3: a filler reads as APART before apart_marks
# runs, so a mark after it takes the APART as its base and reads as APART
# too; on the base, and with the filler read after apart_marks, the mark
# took the letter before the filler as its base and the table read U+0947
# as U+11B64 and U+0903 as ":", which hid "कमल्" past R0.
try:
    got = ([f"U+{cp:04X}" for cp in FILLERS for f in (chr(cp),)
            if hits("कमल्", "क" + f + "\u0947मल्") != [1, 2, 3]
            or hits("कमल्", "कम" + f + "\u0903ल्") != [1, 2, 3]],
           sc.name_fold("a\u3164\u0903b", 1))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-hangul-filler-before-mark", got == ([], "a" + sc.APART * 2 + "b"),
    f"got (members read wrong, fold) {got!r}")
# Fix round 1, review run 1 finding 2: a kana sound mark written apart from
# its kana letter (U+3099 and U+309A, KANA_VOICING) belongs to it, so R5
# and the readings find the composed name in the decomposed text, also
# after the table's look-alike of the letter (U+529B for カ, U+516B for ハ)
# and with U+20D2 after the mark, which keeps R0 from the name. Fix round
# 2 (review run 2 finding 1): after a look-alike the mark stands for the
# voiced kana or for a stray mark on a kanji of a name ("例力" + U+3099 +
# "名", "八" + U+3099 + "例名"); from Replikanti/interviewscam#86 each of
# R1 to R3 takes both (KANA_MARK), where R1 and R3 took the first and R2
# the second.
try:
    cases = {("ガク", "Ask \u529b\u3099\u30af x"): ([1, 2, 3], 1),
             ("ガク", "Ask \u30ab\u3099\u20d2\u30af x"): ([3], 1),
             ("ゴトウ", "Ask \u30b3\u3099\u20d2\u30c8\u30a6 x"): ([3], 1),
             ("パク", "Ask \u516b\u309a\u30af x"): ([1, 2, 3], 1),
             ("パク", "Ask \u30cf\u309a\u20d2\u30af x"): ([1, 2, 3], 1),
             ("例力名", "Ask \u4f8b\u529b\u3099\u540d x"): ([1, 2, 3], 1),
             ("例力名", "Ask \u4f8b\u529b\u309a\u540d x"): ([1, 2, 3], 1),
             ("八例名", "Ask \u516b\u3099\u4f8b\u540d x"): ([1, 2, 3], 1),
             ("八例名", "Ask \u516b\u309a\u4f8b\u540d x"): ([1, 2, 3], 1)}
    got = [(n, t, hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)) for n, t in cases]
    got = ([r for r in got if r[2:] != cases[r[:2]]],
           hits("ガク", "Ask \u30ab\u3099\u30af x"), hits("がく", "Ask \u304b\u3099\u304f x"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-kana-voiced-decomposed", got == ([], [0, 3], [0, 3]),
    f"got (read wrong, R0 composes, hiragana) {got!r}")
# Per look-alike (Replikanti/interviewscam#68 fix round 2 and #86): every
# CJK ideograph the table reads a kana letter as (12 under the pinned data,
# derived from the table, the count printed), with U+3099 and with U+309A.
# The mark after it stands for the voiced kana or for a stray mark, and
# each of R1 to R3 takes both (KANA_MARK in the fold), so all three find
# the kanji name ("例" + p + mark + "名"), the voiced kana name where the
# kana letter composes with the mark (p + mark + "ク" for that kana +
# "ク"), and a text that needs both meanings at once. A name that also
# needs R3 for a Latin fault ("lvan" for "Ivan") is found by R3 and R5; on
# the base the mark was a stray one in R2 alone, so nothing found it.
try:
    table = sc.confusable_tables()[0]
    protos = sorted((t, chr(cp)) for cp, t in table.items()
                    if sc.script_word(chr(cp)) in ("KATAKANA", "HIRAGANA") and len(t) == 1
                    and sc.script_word(t) == "CJK")
    bad, kana = [], 0
    for p, k in protos:
        for m in ("\u3099", "\u309a"):
            han = "例" + p + "名"
            pairs = [(han, "Ask 例" + p + m + "名 x", [1, 2, 3], 1),
                     ("Ivan " + han, "Ask lvan 例" + p + m + "名 x", [3], 3)]
            voiced = unicodedata.normalize("NFC", k + m)
            if len(voiced) == 1:
                kana += 1
                pairs += [(voiced + "ク", "Ask " + p + m + "ク x", [1, 2, 3], 1),
                          (voiced + "ク " + han, "Ask " + p + m + "ク 例" + p + m + "名 x", [1, 2, 3], 1)]
            bad += [(n, f"U+{ord(m):04X}", got) for n, t, *want in pairs
                    for got in ([hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)],) if got != want]
            bad += [(p, f"U+{ord(m):04X}", f"R{r}") for r in (1, 2, 3)
                    if sc.name_fold("x" + p + m + "y", r) != "x" + p + sc.KANA_MARK + "y"]
    got = (bad[:5], all(p in sc.kana_prototypes() for p, _ in protos), len({p for p, _ in protos}) >= 12, kana > 0,
           sc.KANA_MARK in sc.name_fold("xカ\u3099y", 2))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, protos, kana = repr(exc), [], 0
row("name-kana-lookalike-both-ways", got == ([], True, True, True, False),
    f"{len({p for p, _ in protos})} ideographs, {kana} voiced kana" if got == ([], True, True, True, False)
    else f"got (read wrong, in kana_prototypes, count, kana pairs, composing kana letter) {got!r}")
# Replikanti/interviewscam#86: a sound mark on a kana letter that has no
# voiced form ("ミ" + U+3099) draws as that letter with a stray mark; on
# the base the letter's end run took the mark and the table read it as a
# space, so the name around it was missed by every reading. Every letter
# (Lo) of the two kana scripts that does not compose with the mark, first
# in a name, with either mark, is found by the readings past R0 that find
# the name without the mark (R1 to R3; R3 for a letter that is voiced
# itself, "が") and by R5; the letters are derived, the count printed.
try:
    letters = [chr(cp) for cp in range(0x3000, 0x20000) if unicodedata.category(chr(cp)) == "Lo"
               and sc.script_word(chr(cp)) in ("KATAKANA", "HIRAGANA")]
    alone = [(k, m) for k in letters for m in ("\u3099", "\u309a")
             if len(unicodedata.normalize("NFC", k + m)) > 1]
    bad = [f"U+{ord(k):04X} U+{ord(m):04X}" for k, m in alone
           if hits(k + "ホン", "Ask " + k + m + "ホン x") != [r for r in hits(k + "ホン", k + "ホン") if r]
           or 3 not in hits(k + "ホン", "Ask " + k + m + "ホン x")
           or sc.r5_reading(sc.r5_patterns(k + "ホン"), "Ask " + k + m + "ホン x") != 1]
    got = (len(bad), bad[:5], len(alone) > 100, ("ミ", "\u3099") in alone, ("カ", "\u3099") in alone)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, letters, alone = repr(exc), [], []
row("name-kana-mark-no-voiced-form", got == (0, [], True, True, False),
    f"{len(letters)} letters, {len(alone)} pairs that do not compose" if got == (0, [], True, True, False)
    else f"got (not found, the first, count, a pair without a voiced form, a composing pair) {got!r}")
# The other side of it (a pin, true on the base too): a letter that does
# compose with U+3099 stays another letter once voiced, so "カミ" is no name
# in "ガミ", composed or decomposed, for every such pair.
try:
    voiced = [(k, unicodedata.normalize("NFC", k + "\u3099")) for k in letters
              if len(unicodedata.normalize("NFC", k + "\u3099")) == 1]
    got = ([k for k, v in voiced for t in (v, k + "\u3099")
            if hits(k + "ミ", "Ask " + t + "ミ x") or sc.r5_reading(sc.r5_patterns(k + "ミ"), "Ask " + t + "ミ x")
            is not None], len(voiced) > 40)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, voiced = repr(exc), []
row("name-kana-mark-voiced-stays", got == ([], True),
    f"{len(voiced)} pairs" if got == ([], True) else f"got (found, count) {got!r}")
# How the patterns read KANA_MARK (Replikanti/interviewscam#86): after a
# name's last character it never hides the label after a space, and never
# stands for that space when the label is glued to it (R0, R2 and R3 find
# the name bare, so rule 4 flags it); a U+E005 typed into the text is
# U+FFFD; a run of marks holds one KANA_MARK (and as many separators as
# before), so no search backtracks over a run of them; a run of either
# mark between two spaces reads as the space ("ゴ" + U+3099 + " トウ"); an
# initial takes it before its period; and a name that is itself written
# with the mark meets the voiced kana, any separator in its place and, at
# its end, the name without it.
try:
    I, m = "Ivan 例力", "\u3099"
    k2 = "力" + m + "ク"

    def both(n, t):
        return hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)
    got = (labelled(I, I + m + L), labelled(I, I + m + L[1:]), hits(I, I + m + L[1:]),
           {sc.name_fold("a\ue005b", r) for r in (1, 2, 3)},
           {sc.name_fold("例力" + run + "名", r) for r in (1, 2, 3) for run in (m + "\u20d2" + m, "\u20d2" + m + m)},
           both("ゴトウ", "Ask ゴ" + m + " トウ x"), sc.name_fold("x力 " + "\u20d2力" + m + " y", 1),
           both("力. Page", "Ask 力" + m + ". Page x"),
           both(k2, "Ask ガク x"), both(k2, "Ask " + k2 + " x"), both(k2, "Ask 力\u20d2ク x"),
           both(k2, "Ask 力|ク x"), labelled(I + m, I + m + L), labelled(I + m, I + L),
           both("例力" + m, "Ask 例力."), both("例力\u20d2" + m + "名", "Ask 例力" + m + "\u20d2名 x"),
           both("例力\u20d2名", "Ask 例力" + m + "名 x"))
    want = ([2, 3], [], [0, 2, 3], {"a\ufffdb"}, {"例力" + sc.KANA_MARK + sc.APART * 2 + "名"},
            ([3], 1), "x力 " + sc.APART + "力" + sc.KANA_MARK + " y", ([1, 2, 3], 1),
            ([3], 1), ([0, 1, 2, 3], 0), ([1, 2, 3], 1), ([3], 3), [0, 2, 3], [2, 3],
            ([1, 2, 3], 1), ([0, 1, 2, 3], 0), ([1, 2, 3], 1))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, want = repr(exc), None
row("name-kana-mark-pattern", got == want,
    f"got (label after a space, glued label, found there, forged, run, between spaces, one side only, initial, "
    f"name with the mark: voiced, itself, separator, stroke, labelled, labelled without the mark, at its "
    f"end, in a run, name with a separator) {got!r}")
# A name that ends in a voiced kana (or an iteration mark, a space in the
# fold) and one more sound mark folds to a space and KANA_MARK at its end,
# and both drop there (Replikanti/interviewscam#86 fix round 1, review
# finding 1): with the space kept the name took the next word's or the
# label's own space, so R3 and R5 missed it where main found it, and R3
# read the labelled name as bare. A name that folds to such an end alone
# matches nothing past R0 (finding 2: the empty pattern matched any text).
try:
    m, h = "\u3099", "\u309a"
    ends = ("ガが" + m, "ゴトゴ" + m, "ミガ" + h, "ミゴ\uff9e", "ミゴ\uff9f", "みすゞ" + m, "ミゝ" + h, "ミ" + h + "ゝ" + h)
    missed = [ascii(n) for n in ends for text in ("Ask " + n[:-1] + " saw", "Ask " + n[:-1], "Ask " + n + " saw")
              if 3 not in hits(n, text) or sc.r5_reading(sc.r5_patterns(n), text) is None]
    bare = [ascii(n) for n in ends for text in (n + L, n[:-1] + L) if 3 not in labelled(n, text)]
    nothing = [(hits(n, t), sc.r5_reading(sc.r5_patterns(n), t)) for n in ("ゝ" + h, "ゝ" + h + "ゝ" + h)
               for t in ("Any text here", "")]
    got = (missed, bare, nothing)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-kana-mark-own-end", got == ([], [], [([], None)] * 4),
    f"got (missed, labelled read as bare, a name of the mark alone in other texts) {got!r}")
# The same end at an initial, whose period follows it and no space
# (Replikanti/interviewscam#86 fix round 2, QA recheck): where the end that
# drops held the space of a voiced kana, the period takes the text with
# that space (or, in R3, a stroke) and without it; R3 missed the first and
# main found it. An initial without such an end takes no space, as before,
# but for a voiced kana (name-voiced-kana-initial, Replikanti/interviewscam#91).
try:
    n, one, t = "ガ\u20d2\u309a. Page", "ガ\u309a. Page", "\u20d2. Page"
    got = ([x for name, x in ((n, "ガ" + t), (n, "力|" + t), (n, n), (one, "力. Page"), (one, "力" + t))
            if 3 not in hits(name, "Ask " + x + " saw")],
           [x for x in (n, "ガ" + t) if 3 not in labelled(n, x + L)],
           hits("A. Page", "Ask A . Page"), hits("力\u3099. Page", "Ask 力 . Page"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-kana-mark-own-initial", got == ([], [], [], []),
    f"got (missed, labelled read as bare, a space before the period, after a kanji) {got!r}")
# Fix round 2, review run 2 finding 2: caps_l scans each word once per way,
# so its work is linear in the text. Counted, not timed: a str subclass
# counts only the __getitem__ calls caps_l makes on the text (every index
# and slice, so per-index rescans; name-caps-l-cost below measures the
# rest); a token four times as long may cost at most 4.5 times the reads (a
# rescan per hit, as in the fix round 1 head, costs about 16 times), and at
# most 12 reads per character; every "l" of the token still reads as a
# stroke.
try:
    class Counted(str):
        reads = 0

        def __getitem__(self, i):
            Counted.reads += 1
            return str.__getitem__(self, i)
    reads = []
    for n in (250, 1000):
        Counted.reads = 0
        text = "Ask " + "Al" * n + " x"
        out = sc.caps_l(Counted(text))
        reads.append((Counted.reads, len(text)))
    got = (reads[1][0] <= 4.5 * reads[0][0], reads[1][0] <= 12 * reads[1][1],
           out == "Ask " + ("A" + sc.STROKE) * 1000 + " x")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got, reads = repr(exc), []
row("name-caps-l-linear", got == (True, True, True),
    f"reads {reads}" if got == (True, True, True) else f"got (ratio, per character, output) {got!r}, reads {reads}")
# Replikanti/interviewscam#85: a read count does not see work inside one
# read (a slice, a str method, the regex engine), so this row measures the
# growth of thread CPU time (not wall clock: preemption and quota throttling
# are not counted): 16 calls, each on a text of exactly n characters, against
# 1 call on a text of exactly 16n. Both samples read 16n characters, so
# linear cost gives a ratio of 1 and quadratic cost 16. Every timed call gets
# its own text (a serial number in front, built before the clock starts):
# on one repeated text a cache on caps_l would leave the row timing cache
# hits (lru_cache keys by value, so the texts differ by value). The numbers:
# - top size 16,000: 4 times the 4,000-character token of the report
#   (9.9 s there);
# - size factor 16: a wide gap between linear (1) and quadratic (16);
# - bound 4: the geometric middle of 1 and 16, 4 times room on each side;
# - first pair 125 / 2,000: a quadratic or cubic caps_l fails here in
#   seconds and the loop stops instead of running for minutes at 16,000;
# - median of 5: the thread CPU clock can under-read (a 0 us sample for a
#   0.2 ms call was seen twice), which would make a minimum useless (ratio
#   infinite, false FAIL), also why the small side is a batch of 16 calls;
#   a median moves only when 3 of 5 samples are off;
# - shapes: the plain token, the invisible branch, the filler branch, many
#   qualifying words (per-word work over the whole text) and a long word that
#   does not qualify (a skip only after a qualifying word would rescan it for
#   every "l").
# A quadratic term under about 4 times the linear cost at 16,000 passes.
cost_serial = itertools.count(1)


def cost_text(unit, size):
    head = f"{next(cost_serial)} Ask "
    return head + (unit * size)[:size - len(head) - 2] + " x"


def caps_l_ns(unit, size, calls):
    texts = [cost_text(unit, size) for _ in range(calls)]
    start = time.thread_time_ns()
    for text in texts:
        sc.caps_l(text)
    return time.thread_time_ns() - start


ratios = []
try:
    for cost_small, cost_large in ((125, 2000), (1000, 16000)):
        for unit in ("Al", "A\u200bl", "A\u3164l", "AAl ", "Ala"):
            sc.caps_l(cost_text(unit, cost_small))
            gc.collect()
            gc.disable()
            try:
                rounds = [(caps_l_ns(unit, cost_small, cost_large // cost_small), caps_l_ns(unit, cost_large, 1))
                          for _ in range(5)]
            finally:
                gc.enable()
            ns_small, ns_large = (statistics.median(times) for times in zip(*rounds))
            ratios.append(ns_large / max(ns_small, 1))
            if ratios[-1] > 4:
                break
        if ratios[-1] > 4:
            break
    got = max(ratios)
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-caps-l-cost", isinstance(got, float) and got <= 4,
    f"worst ratio {got:.2f} of {len(ratios)}" if isinstance(got, float) else f"got {got}")
# Planning side path C1: an APART with whitespace on both sides reads as
# that whitespace (skeleton_fold), so the run collapses into the one space
# of a name. The skeleton reads the precomposed "ガ" as U+529B and a space,
# so a U+3099 or a filler after it and then a space would otherwise keep
# "ガク" from its single space. A U+E004 typed into the text is U+FFFD by
# then and stays, so it never counts as the space before the label. The
# two-mark text holds U+20D2, because a kana letter takes U+3099.
try:
    got = (sc.name_fold("x ⃒ y", 1), hits("ガク", "ガ゙ ク x"), hits("ガク", "ガㅤ ク x"),
           labelled(A, A + " " + L), hits(A, A + " " + L),
           hits("ガク", "ガ\u20d2\u20d2 ク x"), hits("ガク", "ガ\u3164\u3164 ク x"))
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    got = repr(exc)
row("name-apart-between-spaces", got == ("x y", [3], [3], [], STORED, [3], [3]),
    f"got (fold, U+3099, filler, forged labelled, forged found, two marks, two fillers) {got!r}")
# The names of review run 1, each followed by every run of one or two
# marks of its palette that holds a mark the end run would not take, and
# a letter: some reading finds the name in every one (the review's probe
# found such a run for 10 of the 12 names on 1ca9b50). The detail prints
# the number of texts.
try:
    palette = ("\u0300", "\u0301", "\u0308", "\u0323", "\u0327", "\u0303", "\u0338", "\u20d2",
               "\u20dd", "\u20e6", "\u0305", "\u093c", "\u093e", "\u0483", "\u064b", "\u0e48",
               "\u094d", "\u1ab0", "\ufe20", "\u0363")
    missed, texts = [], 0
    for n in ("Avery Exampleton", "Luca", "Tariq", ayo, "Лука\u0301", "कमल\u094d", "علي\u0651", "ใหม\u0e48",
              "Zoë", "Nguyễn", "Maria", "José"):
        last = sc.name_token().findall(sc.fold_words(n))[-1].translate(sc.MARKS_DROPPED)[-1]
        takes = re.compile(sc.end_marks(sc.script_word(last))).fullmatch
        for k in (1, 2):
            for run in itertools.product(palette, repeat=k):
                if all(takes(c) for c in run):
                    continue
                texts += 1
                if not hits(n, n + "".join(run) + "x"):
                    missed.append(n + "".join(run) + "x")
except Exception as exc:  # noqa: BLE001 - the row reports any crash
    missed, texts = [repr(exc)], 0
row("name-apart-mark-runs-found", not missed, f"{texts} texts, missed {len(missed)}: {missed[:5]!r}")
got = (sc.caps_l("RlLEY lVAN Il Ill all McLl"), sc.stroke_table()[0x4E28] == sc.STROKE_CJK,
       sorted(cp for cp, v in sc.confusable_tables()[0].items() if v == "丨")
       == sorted(cp for cp, v in sc.stroke_table().items() if v == sc.STROKE_CJK and cp != 0x4E28))
row("name-caps-l-and-cjk-stroke", got == (f"R{sc.STROKE}LEY {sc.STROKE}VAN Il Ill all McLl", True, True),
    f"got {got!r}")

# R1 is R3 with every STROKE read as "l" (reading_folds derives it so):
# every source and target code point of the table, alone, between two
# letters and before a combining mark.
cps = sorted(set(table) | {ord(c) for v in table.values() for c in v})
bad = [f"U+{cp:04X}" for cp in cps for x in (chr(cp), f"a{chr(cp)}b", chr(cp) + "\u0301")
       if sc.skeleton_fold(x) != sc.skeleton_fold(x, stroke=True).replace(sc.STROKE, "l")
       .replace(sc.STROKE_CJK, sc.CJK_STROKE)]
row("stroke-to-r1", not bad and len(cps) > 8000, f"{len(cps)} code points, differ: {bad[:5]}")
got = (sc.name_pattern("ˌ", 0) is sc.NEVER, sc.name_pattern("ˌ", 1) is sc.NEVER,
       sc.name_pattern("⠀", 0) is sc.NEVER, sc.name_pattern("⠀", 1) is sc.NEVER,
       hits("⠀", "x ⠀ y"), sc.name_pattern("\u200b", 0) is sc.NEVER, hits("\u200b", "a, b"))
# A name of invisibles alone folds to nothing under R0 as well: R0 keeps
# its old pattern, which matches every text (fails closed).
row("name-pattern-folds-to-nothing", got == (False, True, False, True, [0], False, [0]),
    f"got {got!r}")
O, C = sc.SPAN_OPEN, sc.SPAN_CLOSE
# A shorthand format control is drawn at both ends of a right-to-left run
# (Replikanti/interviewscam#70) and sets no span marker: it stands in the
# span of the character before it, or in none, so the exemption of the text
# in a span holds and no marker lands inside a name next to one.
box = "\U0001bca0"
got = (sc.visual_spans(f"x {O}אב{C} y"), sc.visual_spans(f"א{O}בc{C}"),
       sc.visual_spans(f"x {O}ab{C} y"), sc.visual_spans("x אב y"),
       sc.visual_spans(f"x {O}אב{C}{box} y"), sc.visual_spans(f"x {O}אב{box}{C} y"),
       sc.visual_spans(f"xאב{O}{box}y{C}"), sc.visual_spans(f"{O}x{box}{C}אבy"))
row("visual-spans", got == (f"x {O}בא{C} y", f"{O}ב{C}א{O}c{C}",
                            f"x {O}ab{C} y", "x בא y", f"x {box}{O}בא{box}{C} y",
                            f"x {box}{O}בא{box}{C} y", f"x{box}בא{box}{O}y{C}",
                            f"{O}x{box}{C}בא{box}y"), f"got {got!r}")
# U+10CA5, the one capital of CAPITAL_L that R2 reads as neither "i" nor
# "l", tells R3 (from R1) from a fold of R2.
texts = ["Riley Placehוסder", "RΙLEY |nfo", "plain text", "Mоrgan א",
         "\U00010ca5ay", "Ali|א \ue002", "Avery\u4e28Exampleton \u2f01 \ue003 RlLEY 2026-11-01",
         "Avery 10\u02bc", "Bi\u200b11\u200by", "ЛУКА\u316442", "Placehוסder 10\u02bcs ЛУКА",
         "Placehוסder\U0001bca0Consulting", "H\u032eana\u032ex 10\u02bcs", "Placehוסder\u032ex", "राउ\u0941क",
         "Rile\u0443 10\u3164 राउ\u0941\U0001bca0क", "H\u032eana 10\u02bcs \u0972\u0947क राउ\u0941\U0001bca0क",
         "RlLEY ー 10ー כהן \u2f00 Zoë2010 BAlー", "Riley ー\u032e \u2f00 Zoë",
         "राउ\u0941ー क Zoë2010 כהן", "RlLEY राउ\u0941ー"]
# A text with a shorthand format control goes in as its two forms (box_forms,
# as NameTexts and rule 9 give them), which name_fold joins.
forms = [form for t in texts for form in sc.box_forms(t)]
drawn = [sc.visual_order(t) for t in forms]
memo, bad = {}, []
for r in R:
    folds = dict(zip(forms, sc.reading_folds(forms, drawn, r, memo, 2)))
    joined = [sc.SECOND_READING.join(dict.fromkeys(f for form in sc.box_forms(t) if (f := folds[form]))) for t in texts]
    if [sc.name_fold(t, r) for t in texts] != (joined if r else [folds[t] for t in texts]):
        bad.append(r)
row("reading-folds", not bad, f"readings that differ from name_fold: {bad}")

# The guard's pin on built roots: every vendored file is copied unless the
# case names it.
def guard(root):
    findings = sc.Findings()
    sc.guard_confusables_pin(root, findings)
    return sorted(item[len("FAIL: "):].split(": ", 1)[0] + ": " +
                  item.split(": ", 2)[2][:40] for item in findings.items)


licence = (REAL.parent / sc.CONFUSABLES_LICENSE).read_bytes()
others = {path.name: path.read_bytes() for path, _, _ in bidi_files.values()}
cases = {
    "pass-real-copy": ({"data": real_bytes, "licence": licence}, []),
    "no-tools": (None, []),
    "data-changed": ({"data": loader["changed-byte"][0], "licence": licence},
                     ["tools/unicode/confusables.txt: the confusables data tools/unic"]),
    "data-short": ({"data": loader["count-off-by-one"][0], "licence": licence},
                   ["tools/unicode/confusables.txt: the confusables data tools/unic"]),
    "data-missing": ({"licence": licence},
                     ["tools/unicode/confusables.txt: missing or not a regular file; t"]),
    "data-symlink": ({"data-link": real_bytes, "licence": licence},
                     ["tools/unicode/confusables.txt: missing or not a regular file; t"]),
    "licence-missing": ({"data": real_bytes},
                        ["tools/unicode/LICENSE: missing or not a regular file; the Uni"]),
    "licence-changed": ({"data": real_bytes, "licence": licence + b"\n"},
                        ["tools/unicode/LICENSE: the licence's SHA-256 is"]),
    "licence-symlink": ({"data": real_bytes, "licence-link": licence},
                        ["tools/unicode/LICENSE: missing or not a regular file; the Uni"]),
    "bidi-classes-changed": ({"data": real_bytes, "licence": licence,
                              "replace": ("DerivedBidiClass.txt", others["DerivedBidiClass.txt"] + b"\n")},
                             ["tools/unicode/DerivedBidiClass.txt: the Unicode data tools/unicode"]),
    "bidi-brackets-missing": ({"data": real_bytes, "licence": licence, "drop": "BidiBrackets.txt"},
                              ["tools/unicode/BidiBrackets.txt: missing or not a regular file; t"]),
    "bidi-test-symlink": ({"data": real_bytes, "licence": licence, "link": "BidiCharacterTest-ltr.txt"},
                          ["tools/unicode/BidiCharacterTest-ltr.txt: missing or not a regular file; t"]),
    "extra-file": ({"data": real_bytes, "licence": licence, "extra": "BidiTest.txt"},
                   ["tools/unicode/BidiTest.txt: an entry of tools/unicode/ that is no"]),
    "extra-directory": ({"data": real_bytes, "licence": licence, "extra-dir": "old"},
                        ["tools/unicode/old: an entry of tools/unicode/ that is no"]),
    "unicode-dir-only": ({"no-script": True, "licence": licence},
                         ["tools/unicode/confusables.txt: missing or not a regular file; t"]),
    "unicode-dir-missing": ({"no-unicode": True},
                            ["tools/unicode/BidiBrackets.txt: missing or not a regular file; t",
                             "tools/unicode/BidiCharacterTest-ltr.txt: missing or not a regular file; t",
                             "tools/unicode/DerivedBidiClass.txt: missing or not a regular file; t",
                             "tools/unicode/LICENSE: missing or not a regular file; the Uni",
                             "tools/unicode/confusables.txt: missing or not a regular file; t"]),
}
with tempfile.TemporaryDirectory() as tmp:
    for name, (files, want) in cases.items():
        root = Path(tmp) / name
        root.mkdir()
        if files is not None:
            unicode_dir = root / "tools" / "unicode"
            unicode_dir.mkdir(parents=True)
            if files.get("no-unicode"):
                unicode_dir.rmdir()
            if not files.get("no-script"):
                (root / "tools" / "sitecheck.py").write_text("# stand-in\n")
            if not files.get("no-unicode"):
                for other, data in others.items():
                    if other == files.get("drop"):
                        continue
                    if other == files.get("link"):
                        (root / other).write_bytes(data)
                        os.symlink(root / other, unicode_dir / other)
                        continue
                    replace = files.get("replace")
                    (unicode_dir / other).write_bytes(replace[1] if replace and replace[0] == other else data)
            if "data" in files:
                (unicode_dir / "confusables.txt").write_bytes(files["data"])
            if "data-link" in files:
                (root / "elsewhere.txt").write_bytes(files["data-link"])
                os.symlink(root / "elsewhere.txt", unicode_dir / "confusables.txt")
            if "licence" in files:
                (unicode_dir / "LICENSE").write_bytes(files["licence"])
            if "extra" in files:
                (unicode_dir / files["extra"]).write_text("# not pinned\n")
            if "extra-dir" in files:
                (unicode_dir / files["extra-dir"]).mkdir()
            if "licence-link" in files:
                (root / "licence.txt").write_bytes(files["licence-link"])
                os.symlink(root / "licence.txt", unicode_dir / "LICENSE")
        got = guard(root)
        ok = len(got) == len(want) and all(g.startswith(w) for g, w in zip(got, sorted(want)))
        row(f"guard-{name}", ok, f"findings {got}")
PY
}

# allowlists_runner <sitecheck.py> <allowlists table>: the contents of every
# passing set of sitecheck literals (LITERALS_PASSING_SETS), of the CSP and
# guard allowlists, of site rule (k)'s two passing sets and URL trim set
# (M3 PR 10), and of the fix round 1 pins (the closed path alphabet, the
# .visually-hidden declarations, the template name regex with its flags),
# one line per entry, must equal the table (review3
# A3): a widening (one more member, function or attribute) changes no
# finding on today's tree, so only this pin shows it in review. -B: no
# tools/__pycache__.
allowlists_runner() {
  python3 -I -B - "$1" "$2" <<'PY'
import importlib.util
import json
import re
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
NAMES = sitecheck.PINNED_ALLOWLISTS


def text(value):
    if isinstance(value, (set, frozenset)):
        return " ".join(sorted(map(str, value)))
    if isinstance(value, tuple):
        return "\t".join(map(str, value))
    return value if isinstance(value, str) else json.dumps(value)


got = set()
for name in NAMES:
    value = getattr(sitecheck, name)
    if isinstance(value, re.Pattern):
        # A regex (LITERALS_TEMPLATE_NAME, M3 PR 10 fix round 1): its
        # pattern text and its flags.
        got.add(f"{name}\t{value.pattern}\t{int(value.flags)}")
    elif isinstance(value, dict):
        got.update(f"{name}\t{key}\t{text(item)}" for key, item in value.items())
    elif isinstance(value, str):
        # A character set (C0_AND_SPACE, M3 PR 10): one code point per line,
        # because its members are control characters.
        got.update(f"{name}\tU+{ord(c):04X}" for c in value)
    else:
        got.update(f"{name}\t{text(item)}" for item in value)
want = {line for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")}
extra, missing = sorted(got - want), sorted(want - got)
if extra or missing:
    print("FAIL literals-allowlists: the code differs from the pinned table; "
          + "; ".join([f"not pinned: {x!r}" for x in extra]
                      + [f"pinned, not in the code: {x!r}" for x in missing]))
else:
    print(f"ok   literals-allowlists ({len(NAMES)} allowlists, {len(got)} entries "
          "equal the pinned table)")
PY
}

# guard_public_runner <sitecheck.py> <schema dir> <pins.env> (ADR-0007 part 4,
# Replikanti/interviewscam#38 PR B): the public-tree rules PT1 to PT4 and the
# workflow hardening WH1 to WH4, one row per member of every flagging set and
# per form the readers take or refuse, each in its own temporary root (PT) or
# on one workflow text (WH), through importlib. The members are written out
# here, not read from the code, so a member cut from a set in sitecheck.py
# turns its row red: the 15 record keys (and a row that requires them to
# equal params.required of the two schemas), the 5 mail suffixes in lower
# and upper case, the 5 image signatures as bytes, the 4 allowed triggers
# (equal to WORKFLOW_TRIGGERS_ALLOWED) and the denied ones of ADR-0007 part
# 4. A PT row expects exactly one finding with its text (or none: PASS); a
# WH row exactly the number of findings it names. The last lines,
# guard-public/table and guard-wf/table, count the rows. -B: no
# tools/__pycache__.
guard_public_runner() {
  python3 -I -B - "$1" "$2" "$3" <<'PY'
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
schema_dir = Path(sys.argv[2])
sha = next(line.split("@", 1)[1] for line in Path(sys.argv[3]).read_text().splitlines()
           if line.startswith("ACTION_CHECKOUT="))
counts = {"guard-public": 0, "guard-wf": 0}
bad = {"guard-public": 0, "guard-wf": 0}


def report(family, name, ok, detail):
    counts[family] += 1
    if ok:
        print(f"ok   {family}/{name} ({detail})")
    else:
        bad[family] += 1
        print(f"FAIL {family}/{name}: {detail}")


# ---- PT rows: (name, files {rel: bytes or str}, symlinks, expect, git) ----
RECORD_KEYS = ("artifacts", "delivery", "evidence", "first_seen", "independent_reports",
               "last_reviewed", "last_seen", "name", "name_type", "sources", "state",
               "state_basis", "steals", "summary", "targeted_os")
MAIL_SUFFIXES = (".eml", ".emlx", ".mbox", ".mbx", ".msg")
IMAGES = {
    "png": b"\x89PNG\r\n\x1a\n",
    "jpeg": b"\xff\xd8\xff",
    "gif87a": b"GIF87a",
    "gif89a": b"GIF89a",
    "webp": b"RIFF\x00\x00\x00\x00WEBP",
}
SCHEMAS = {f"schema/{n}": (schema_dir / n).read_bytes()
           for n in ("report.schema.json", "campaign.schema.json")}
PAGE = '+++\ntitle = "About"\ndescription = "About the site."\n{extra}+++\nAbout.\n'
rows = []
PT1 = "PT1: a directory or symlink in content/"
PT2B = "PT2b: a record key"
PT4_MAIL = "PT4: a saved mail file"
PT4_IMAGE = "PT4: a raster image"
for key in RECORD_KEYS:
    rows.append((f"record-keys/{key}/top-level", {**SCHEMAS, "content/about.md":
                 PAGE.format(extra=f'{key} = "x"\n')}, (), PT2B))
    rows.append((f"record-keys/{key}/params", {**SCHEMAS, "content/about.md":
                 PAGE.format(extra=f'[params]\n{key} = "x"\n')}, (), PT2B))
for label, spelled in (("fullwidth", "ｎａｍｅ"), ("zero-width", "na​me"),
                       ("uppercase", "NAME")):
    rows.append((f"record-keys/name-{label}/top-level", {**SCHEMAS, "content/about.md":
                 PAGE.format(extra=f'"{spelled}" = "x"\n')}, (), PT2B))
    rows.append((f"record-keys/name-{label}/params", {**SCHEMAS, "content/about.md":
                 PAGE.format(extra=f'[params]\n"{spelled}" = "x"\n')}, (), PT2B))
rows += [
    ("record-keys/params-table-uppercase", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[PARAMS]\nsummary = "x"\n')}, (), PT2B),
    ("record-keys/params-array-of-tables", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[[params]]\nsummary = "x"\n')}, (), PT2B),
    ("record-keys/nested-table-passes", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[sitemap]\ndisable = true\n')}, (), "PASS"),
    ("record-keys/ignored-page-on-disk", {**SCHEMAS, ".gitignore": "/content/draft.md\n",
     "content/draft.md": PAGE.format(extra='summary = "x"\n')}, (), PT2B, True),
    # Design choice: the schema is read only when a static page needs it.
    ("pt2b/no-page-no-schema-passes", {"docs/readme.txt": "Text.\n"}, (), "PASS"),
    ("pt2b/page-no-schema-fails", {"content/about.md": PAGE.format(extra="")}, (),
     "PT2b: cannot read the record keys"),
    ("pt2b/page-unreadable-schema-fails", {"schema/report.schema.json": "{",
     "schema/campaign.schema.json": SCHEMAS["schema/campaign.schema.json"],
     "content/about.md": PAGE.format(extra="")}, (), "PT2b: cannot read the record keys"),
    ("pt2b/page-schema-required-empty-fails", {"schema/report.schema.json":
     '{"properties": {"params": {"required": []}}}',
     "schema/campaign.schema.json": SCHEMAS["schema/campaign.schema.json"],
     "content/about.md": PAGE.format(extra="")}, (), "PT2b: cannot read the record keys"),
    ("pt2b/page-schema-required-mapping-fails", {"schema/report.schema.json":
     '{"properties": {"params": {"required": {"name": true}}}}',
     "schema/campaign.schema.json": SCHEMAS["schema/campaign.schema.json"],
     "content/about.md": PAGE.format(extra="")}, (), "PT2b: cannot read the record keys"),
    ("pt2b/page-schema-without-required-fails", {"schema/report.schema.json": "{}",
     "schema/campaign.schema.json": SCHEMAS["schema/campaign.schema.json"],
     "content/about.md": PAGE.format(extra="")}, (), "PT2b: cannot read the record keys"),
    ("pt2b/leading-blank-before-fence-fails", {**SCHEMAS, "content/about.md":
     "\n" + PAGE.format(extra="")}, (), "PT2b: the front matter of a static page must be TOML"),
    # PT1 reads the disk: an ignored record directory fails too.
    ("pt1/ignored-on-disk", {".gitignore": "/content/*/\n", "content/reports/x.md":
     PAGE.format(extra="")}, (), PT1, True),
    ("pt1/empty-directory", {"docs/readme.txt": "x"}, ("content/reports/",), PT1),
    # Staged, then deleted from the disk: the next commit still carries it, so
    # git's listing counts as well as the disk (the read then fails closed).
    ("pt1/staged-deleted-on-disk", {"content/reports/x.md": "x"}, (),
     [PT1], "index-only"),
    ("pt2a/staged-deleted-org-in-content", {"content/x.org": "#+title: Draft\n"}, (),
     ["PT2a: a file in content/ that is not a static page"], "index-only"),
    ("pt1/dot-directory", {"content/.drafts/x.txt": "x"}, (), PT1),
    # PT3: the missing policy passes (design choice); every other form fails.
    ("pt3/missing-policy-passes", {"docs/readme.txt": "Text.\n"}, (), "PASS"),
    ("pt3/empty-policy-passes", {"schema/record-policy.json": '{ "retired_slugs" : [ ] }\n'},
     (), "PASS"),
    ("pt3/one-slug-fails", {"schema/record-policy.json": '{"retired_slugs": ["a"]}'}, (),
     "PT3: must be exactly"),
    ("pt3/other-key-fails", {"schema/record-policy.json": '{"retired_slugs": [], "x": 1}'},
     (), "PT3: must be exactly"),
    ("pt3/duplicate-key-fails", {"schema/record-policy.json":
     '{"retired_slugs": ["a"], "retired_slugs": []}'}, (), "PT3: cannot read: a key appears twice"),
    ("pt3/not-json-fails", {"schema/record-policy.json": '{"retired_slugs": []'}, (),
     "PT3: cannot read"),
    ("pt3/second-policy-fullwidth", {"data/record－policy.json": "{}"}, (),
     "PT3: a second file named"),
    # Exemptions are exact.
    ("exempt/tests-fixtures-passes", {"tests/fixtures/x/content/reports/r.md":
     "+++\n[params]\nname = \"x\"\n+++\n", "tests/fixtures/x/schema/record-policy.json":
     '{"retired_slugs": ["x"]}', "tests/fixtures/x/static/shot.png": b"\x89PNG\r\n\x1a\n",
     "tests/fixtures/guard/fail-x/saved.eml": "x"}, (), "PASS"),
    ("exempt/tests-fixtures-case-variant-fails", {"Tests/fixtures/x/saved.eml": "x"}, (),
     PT4_MAIL),
    ("pt4/not-mail-passes", {"docs/saved.txt": "x", "docs/saved.emlz": "x"}, (), "PASS"),
    ("pt4/mail-fullwidth-dot", {"docs/saved．eml": "x"}, (), PT4_MAIL),
    ("pt4/mail-zero-width", {"docs/saved.e​ml": "x"}, (), PT4_MAIL),
    ("pt4/mail-dotfile", {"docs/.eml": "x"}, (), PT4_MAIL),
    ("pt2a/front-matter-in-content-page-dir-skipped", {**SCHEMAS, "content/about.md":
     PAGE.format(extra="")}, (), "PASS"),
    ("pt2a/json-array-passes", {"data/x.json": '[{"a": 1}]\ntext\n'}, (), "PASS"),
    ("pt2a/template-passes", {"layouts/x.html": '{{ define "main" }}{\n'}, (), "PASS"),
    ("pt2a/not-utf8-json-passes", {"data/x.bin": b'{"a": "\xff"} more'}, (), "PASS"),
    ("pt2a/markdown-extension-in-content", {"content/x.markdown": "+++\n+++\n"}, (),
     "PT2a: a file in content/ that is not a static page"),
    ("pt2a/org-in-content", {"content/x.org": "#+title: Draft\n"}, (),
     "PT2a: a file in content/ that is not a static page"),
    ("pt2a/html-in-content", {"content/x.html": "<p>Draft</p>\n"}, (),
     "PT2a: a file in content/ that is not a static page"),
    ("pt2a/case-variant-md-in-content", {"content/x.MD": "Draft\n"}, (),
     "PT2a: a file in content/ that is not a static page"),
    ("pt2a/ignored-org-on-disk", {".gitignore": "/content/x.org\n", "content/x.org":
     "#+title: Draft\n"}, (), "PT2a: a file in content/ that is not a static page", True),
]
for suffix in MAIL_SUFFIXES:
    rows.append((f"mail-suffix/{suffix[1:]}/lower", {f"docs/saved{suffix}": "x"}, (), PT4_MAIL))
    rows.append((f"mail-suffix/{suffix[1:]}/upper", {f"docs/saved{suffix.upper()}": "x"}, (),
                 PT4_MAIL))
for kind, magic in IMAGES.items():
    data = magic + b"\x00" * 8 + b"padding"
    rows.append((f"image-magic/{kind}/outside", {"docs/evidence.dat": data}, (), PT4_IMAGE))
    rows.append((f"image-magic/{kind}/nested-assets", {"docs/assets/evidence.dat": data}, (),
                 PT4_IMAGE))
    rows.append((f"image-magic/{kind}/case-variant-assets", {"Assets/evidence.dat": data}, (),
                 PT4_IMAGE))
    rows.append((f"image-magic/{kind}/assets", {"assets/evidence.dat": data}, (), "PASS"))
    rows.append((f"image-magic/{kind}/static", {"static/evidence.dat": data}, (), "PASS"))
# STOP 2 of interviewscam-site#11 (Known limit 4): the other evidence types,
# written out as bytes, one row per member and placement.
EVIDENCE = {
    "pdf": b"%PDF-1.7\n",
    "zip-local-header": b"PK\x03\x04\x14\x00",
    "zip-empty-archive": b"PK\x05\x06\x00\x00",
    **{f"heif-{b}": b"\x00\x00\x00\x18ftyp" + b.encode() for b in
       ("heic", "heix", "heim", "heis", "hevc", "hevx", "mif1", "msf1")},
    **{f"avif-{b}": b"\x00\x00\x00\x1cftyp" + b.encode() for b in ("avif", "avis")},
}
PT4_EVIDENCE = "PT4: an evidence file"
for kind, magic in EVIDENCE.items():
    data = magic + b"\x00" * 8 + b"padding"
    rows.append((f"evidence-magic/{kind}/outside", {"docs/evidence.dat": data}, (), PT4_EVIDENCE))
    rows.append((f"evidence-magic/{kind}/assets", {"assets/evidence.dat": data}, (), "PASS"))
    rows.append((f"evidence-magic/{kind}/static", {"static/evidence.dat": data}, (), "PASS"))
    rows.append((f"evidence-magic/{kind}/fixture-elsewhere", {"tests/fixtures/x/e.dat": data}, (),
                 PT4_EVIDENCE))
    rows.append((f"evidence-magic/{kind}/fixture-static", {"tests/fixtures/x/static/e.dat": data},
                 (), "PASS"))
rows += [
    ("evidence-magic/ftyp-other-brand-passes", {"docs/e.dat": b"\x00\x00\x00\x18ftypisom" +
     b"\x00" * 8}, (), "PASS"),
    ("evidence-magic/heif-brand-without-ftyp-passes", {"docs/e.dat": b"\x00\x00\x00\x18abcdheic"
     + b"\x00" * 8}, (), "PASS"),
    ("evidence-magic/avif-brand-without-ftyp-passes", {"docs/e.dat": b"\x00\x00\x00\x1cabcdavif"
     + b"\x00" * 8}, (), "PASS"),
    ("evidence-magic/ftyp-at-offset-0-passes", {"docs/e.dat": b"ftypheic" + b"\x00" * 8}, (),
     "PASS"),
    ("evidence-magic/pdf-later-passes", {"docs/e.txt": b"See %PDF-1.7\n"}, (), "PASS"),
    ("evidence-magic/zip-spanned-marker-passes", {"docs/e.dat": b"PK\x07\x08\x00\x00"}, (),
     "PASS"),
    ("evidence-magic/pdf-staged-overwritten", {"docs/e.pdf": b"%PDF-1.7\n"}, (),
     "docs/e.pdf (staged): " + PT4_EVIDENCE, {"docs/e.pdf": "x"}),
]
rows.append(("image-magic/truncated-webp-passes", {"docs/evidence.dat": b"RIFF\x00\x00"}, (),
             "PASS"))

# Fix round 1 of interviewscam-site#11. R2: records as JSON or TOML anywhere,
# and record keys at any depth of a static page's front matter.
REPO_ROOT = schema_dir.parent
REC_TOML = ('[params]\nname = "Acme"\nname_type = "company"\nstate = "front"\n'
            'summary = "x"\nevidence = "y"\nfirst_seen = 2026-10-01\n'
            '[params.artifacts]\ndomains = ["acme[.]example"]\n')
REC_JSON = json.dumps({"params": {"name": "Acme", "state": "front", "summary": "x",
                                  "artifacts": {"domains": ["acme[.]example"]}}})
FLAT = ["name", "state", "summary", "evidence", "first_seen"]
PT2A_SHAPE = "PT2a: a record in JSON or TOML form"
schema_extra = json.loads(SCHEMAS["schema/report.schema.json"])
schema_extra["properties"]["params"]["required"].append("x_extra")
rows += [
    ("shape/json-record-in-docs", {"docs/acme.md": REC_JSON}, (), PT2A_SHAPE),
    ("shape/fenceless-toml-record", {"data/acme.toml": REC_TOML}, (), PT2A_SHAPE),
    ("shape/json-array-of-records", {"data/x.json": f"[{REC_JSON}]"}, (), PT2A_SHAPE),
    ("shape/params-nested-deeper", {"data/x.json": json.dumps({"a": {"params": {"summary": "x"}}})},
     (), PT2A_SHAPE),
    ("shape/params-uppercase-key", {"data/x.toml": '[PARAMS]\nsummary = "x"\n'}, (), PT2A_SHAPE),
    ("shape/params-array-of-tables", {"data/x.toml": '[[params]]\nsummary = "x"\n'}, (),
     PT2A_SHAPE),
    ("shape/unwrapped-5-keys", {"data/x.toml": "".join(f'{k} = "x"\n' for k in FLAT)}, (),
     PT2A_SHAPE),
    ("shape/unwrapped-4-keys-passes", {"data/x.toml": "".join(f'{k} = "x"\n' for k in FLAT[:4])},
     (), "PASS"),
    ("shape/unwrapped-4-keys-and-mapping-passes", {"data/x.toml": "".join(
     f'{k} = "x"\n' for k in FLAT[:4]) + '[artifacts]\ndomains = ["a[.]example"]\n'}, (), "PASS"),
    ("shape/unwrapped-5-keys-fullwidth", {"data/x.json": json.dumps(
     {"\uff4e\uff41\uff4d\uff45": "x", **{k: "x" for k in FLAT[1:]}})}, (), PT2A_SHAPE),
    ("shape/schemas-and-labels-pass", {"docs/report.json": SCHEMAS["schema/report.schema.json"],
     "docs/campaign.json": SCHEMAS["schema/campaign.schema.json"],
     "docs/feed.json": (schema_dir / "feed.schema.json").read_bytes(),
     "docs/labels.toml": (REPO_ROOT / "data" / "labels.toml").read_bytes()}, (), "PASS"),
    ("record-keys/cascade-params", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[cascade.params]\nname = "x"\n')}, (), PT2B),
    ("record-keys/params-nested-table", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[params.report]\nsummary = "x"\n')}, (), PT2B),
    ("record-keys/menu-name", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[menu.main]\nname = "About"\n')}, (), PT2B),
    ("record-keys/key-in-array-of-tables", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='[[x]]\nstate = "front"\n')}, (), PT2B),
    ("pt2b/toml-error-page-with-schema", {**SCHEMAS, "content/about.md":
     "+++\ntitle = \n+++\nAbout.\n"}, (), "PT2b: the front matter is not valid TOML"),
    ("pt2b/bom-page-passes", {**SCHEMAS, "content/about.md": "\ufeff" + PAGE.format(extra="")},
     (), "PASS"),
    ("pt2b/schema-differs-from-pin", {"schema/report.schema.json": json.dumps(schema_extra),
     "schema/campaign.schema.json": SCHEMAS["schema/campaign.schema.json"],
     "content/about.md": PAGE.format(extra="")}, (), "differs from RECORD_KEYS"),
    # R3: the staged blob counts where the working tree differs.
    ("staged/fence-record-overwritten", {"docs/acme.md": "+++\n" + REC_TOML + "+++\n"}, (),
     "docs/acme.md (staged): PT2a: a front-matter document", {"docs/acme.md": "hello\n"}),
    ("staged/json-record-overwritten", {"docs/acme.json": REC_JSON}, (),
     "docs/acme.json (staged): " + PT2A_SHAPE, {"docs/acme.json": "{}"}),
    ("staged/image-overwritten", {"docs/e.dat": IMAGES["png"] + b"0000"}, (),
     "docs/e.dat (staged): PT4: a raster image", {"docs/e.dat": "x"}),
    ("staged/policy-slug-overwritten", {"schema/record-policy.json": '{"retired_slugs": ["a"]}'},
     (), "schema/record-policy.json (staged): PT3: must be exactly",
     {"schema/record-policy.json": '{"retired_slugs": []}'}),
    ("staged/page-key-overwritten", {**SCHEMAS, "content/about.md":
     PAGE.format(extra='summary = "x"\n')}, (), 'content/about.md (staged): "summary": PT2b',
     {"content/about.md": PAGE.format(extra="")}),
    ("staged/assume-unchanged-record", {"docs/acme.md": "+++\n" + REC_TOML + "+++\n"}, (),
     "docs/acme.md (staged): PT2a: a front-matter document",
     ("--assume-unchanged", {"docs/acme.md": "hello\n"})),
    ("staged/skip-worktree-record", {"docs/acme.json": REC_JSON}, (),
     "docs/acme.json (staged): " + PT2A_SHAPE, ("--skip-worktree", {"docs/acme.json": "{}"})),
    ("staged/symlink-fails", {"docs/target.txt": "x"}, (), "PT1: a symlink in the tree", "symlink"),
    ("staged/disk-record-over-clean-blob", {"docs/acme.md": "hello\n"}, (),
     "docs/acme.md: PT2a: a front-matter document",
     {"docs/acme.md": "+++\n" + REC_TOML + "+++\n"}),
    # R4: no false positive on a YAML document marker or editor files.
    ("pt2a/workflow-document-marker-passes", {".github/workflows/x.yml":
     "---\nname: x\non: push\n"}, (), "PASS"),
    ("pt2a/yaml-fence-unclosed-passes", {"docs/x.yml": "---\ntitle: x\n"}, (), "PASS"),
    # Fix round 2 (delta review finding 1): a first-line +++ counts on its
    # own, so a record whose closing fence was lost still fails.
    ("pt2a/toml-fence-unclosed-fails", {"docs/x.md": "+++\ntitle\n"}, (),
     "PT2a: a front-matter document"),
    ("pt2a/unclosed-toml-record-fails", {"docs/acme.md": "+++\n" + REC_TOML + "\nA draft.\n"},
     (), "PT2a: a front-matter document"),
    ("pt2a/plus-fence-later-line-passes", {"docs/x.md": "Intro\n+++\n"}, (), "PASS"),
    ("content/editor-files-ignored-pass", {".gitignore": (REPO_ROOT / ".gitignore").read_bytes(),
     **SCHEMAS, "content/about.md": PAGE.format(extra=""), "content/.about.md.swp": b"b0VIM",
     "content/about.md~": "x", "content/#about.md#": "x"}, (), "PASS", True),
    ("content/editor-file-not-ignored-fails", {**SCHEMAS, "content/about.md":
     PAGE.format(extra=""), "content/.about.md.swp": b"b0VIM"}, (),
     "PT2a: a file in content/ that is not a static page", "listed"),
    ("content/hugo-ignored-disk-only-dir-passes", {".gitignore": "/content/.*\n",
     "content/.drafts/x.md": "+++\n" + REC_TOML + "+++\n"}, (), "PASS", True),
    # R6: under tests/fixtures/, media only in the guard's fixtures and a
    # fixture tree's static/, assets/ or public/.
    ("fixtures-media/mail-elsewhere-fails", {"tests/fixtures/scratch/report.eml": "x"}, (),
     PT4_MAIL),
    ("fixtures-media/image-elsewhere-fails", {"tests/fixtures/scratch/shot.dat":
     IMAGES["png"] + b"0000"}, (), PT4_IMAGE),
    ("fixtures-media/static-passes", {"tests/fixtures/x/static/a.dat": IMAGES["png"]}, (), "PASS"),
    ("fixtures-media/assets-passes", {"tests/fixtures/x/assets/a.dat": IMAGES["png"]}, (), "PASS"),
    ("fixtures-media/public-passes", {"tests/fixtures/x/public/a.dat": IMAGES["png"]}, (), "PASS"),
    ("fixtures-media/guard-passes", {"tests/fixtures/guard/fail-x/a.eml": "x"}, (), "PASS"),
    ("fixtures-media/guard-image-passes", {"tests/fixtures/guard/fail-x/a.dat": IMAGES["png"]},
     (), "PASS"),
    ("fixtures-media/static-as-name-fails", {"tests/fixtures/x/static.eml": "x"}, (), PT4_MAIL),
    # R8: QA's rows.
    ("mail-suffix/two-dots", {"docs/saved.2024.eml": "x"}, (), PT4_MAIL),
    ("mail-suffix/three-dots-mbox", {"docs/a.b.c.mbox": "x"}, (), PT4_MAIL),
    # Fix round 2 (delta review): YAML records by line keys, and mail under a
    # fixture tree's static/, assets/ or public/.
    ("yaml/record-5-keys", {"data/acme.yml": "".join(f"{k}: x\n" for k in FLAT)}, (),
     "PT2a: a record in YAML form"),
    ("yaml/record-nested-under-params", {"docs/acme.yaml": "params:\n" + "".join(
     f"  {k}: x\n" for k in FLAT)}, (), "PT2a: a record in YAML form"),
    ("yaml/record-quoted-and-listed", {"docs/acme.yml": "- 'name': x\n" + "".join(
     f'  "{k}": x\n' for k in FLAT[1:])}, (), "PT2a: a record in YAML form"),
    ("yaml/record-upper-suffix", {"docs/acme.YML": "".join(f"{k}: x\n" for k in FLAT)}, (),
     "PT2a: a record in YAML form"),
    ("yaml/record-fullwidth-key", {"docs/acme.yml": "\uff4e\uff41\uff4d\uff45: x\n" + "".join(
     f"{k}: x\n" for k in FLAT[1:])}, (), "PT2a: a record in YAML form"),
    ("yaml/4-keys-passes", {"data/acme.yml": "".join(f"{k}: x\n" for k in FLAT[:4])}, (),
     "PASS"),
    ("yaml/keys-in-values-pass", {"data/acme.yml": "".join(f"x{i}: {k}: y\n" for i, k in
     enumerate(FLAT))}, (), "PASS"),
    ("yaml/workflow-dir-passes", {".github/workflows/x.yml": "".join(f"{k}: x\n" for k in FLAT)},
     (), "PASS"),
    ("yaml/other-suffix-passes", {"docs/acme.txt": "".join(f"{k}: x\n" for k in FLAT)}, (),
     "PASS"),
    ("fixtures-media/mail-in-static-fails", {"tests/fixtures/x/static/a.eml": "x"}, (), PT4_MAIL),
    ("fixtures-media/mail-in-public-fails", {"tests/fixtures/x/public/a.msg": "x"}, (), PT4_MAIL),
    ("fixtures-media/mail-in-assets-fails", {"tests/fixtures/x/assets/a.mbox": "x"}, (), PT4_MAIL),
    # Rows from the fix round 1 mutation sweep (each killed a surviving mutant).
    ("shape/json-record-with-bom", {"docs/acme.json": b"\xef\xbb\xbf" + REC_JSON.encode()},
     (), PT2A_SHAPE),
    ("staged/policy-staged-deleted", {"schema/record-policy.json": '{"retired_slugs": ["a"]}'},
     (), ["schema/record-policy.json (staged): PT3: must be exactly"], "index-only"),
    ("fixtures-media/file-named-static-fails", {"tests/fixtures/x/static":
     IMAGES["png"] + b"0000"}, (), PT4_IMAGE),
    ("exempt/tests-fixtures-case-variant-record-fails", {"Tests/fixtures/x/notes.md":
     "+++\n" + REC_TOML + "+++\n"}, (), "PT2a: a front-matter document"),
]

# Fix round 3 (delta review 2, QA): symlinks, the YAML BOM, YAML forms and
# git index states.
PT1_LINK = "PT1: a symlink in the tree"
PT6_NAME = ('{"params":{"name":"Acme Hiring Ltd","name_type":"company","state":"front",'
            '"summary":"x","evidence":"y"}}')
rows += [
    ("symlink/review-pt6-file-name-record", {f"docs/{PT6_NAME}": "hello\n"}, (), PT1_LINK,
     [("staged", "docs/linkrec", PT6_NAME)]),
    ("symlink/untracked", {"docs/target.txt": "x"}, (), PT1_LINK,
     [("untracked", "docs/link", "target.txt")]),
    ("symlink/staged-deleted-on-disk", {"docs/target.txt": "x"}, (),
     [PT1_LINK, "PT2a: cannot read: missing"],
     [("index-only", "docs/link", "target.txt")]),
    ("symlink/to-directory", {"docs/sub/x.txt": "x"}, (), PT1_LINK,
     [("untracked", "docs/link", "sub")]),
    ("symlink/dangling", {"docs/x.txt": "x"}, (), [PT1_LINK, "PT2a: cannot read: missing"],
     [("untracked", "docs/link", "nowhere")]),
    ("symlink/guard-fixture-passes", {"tests/fixtures/guard/fail-x/target.txt": "x"}, (), "PASS",
     [("staged", "tests/fixtures/guard/fail-x/link", "target.txt")]),
    ("symlink/other-fixture-fails", {"tests/fixtures/x/target.txt": "x"}, (), PT1_LINK,
     [("staged", "tests/fixtures/x/link", "target.txt")]),
    ("yaml/bom-then-quoted-key", {"data/acme.yml": "﻿\"name\": Acme\n" + "".join(
     f"{k}: x\n" for k in FLAT[1:])}, (), "PT2a: a record in YAML form"),
    ("yaml/block-valued-keys", {"data/acme.yml": "sources:\n  - a\n  - b\nname: x\n"
     "state: front\nsummary: x\nevidence:\n  y\n"}, (), "PT2a: a record in YAML form"),
    ("yaml/space-before-colon", {"data/acme.yml": "".join(f"{k} : x\n" for k in FLAT)}, (),
     "PT2a: a record in YAML form"),
    ("yaml/not-utf8-fails-closed", {"data/acme.yml": b"name: \xff\n"}, (),
     "PT2a: a YAML file that is not UTF-8"),
    ("git/committed-record-one-finding", {"docs/acme.md": "+++\n" + REC_TOML + "+++\n"}, (),
     ["docs/acme.md: PT2a: a front-matter document"], "committed"),
    ("git/conflicted-index-entry-passes", {"docs/acme.md": "hello\n"}, (), "PASS", "conflict"),
    ("git/submodule-entry-fails-closed", {"docs/x.txt": "x"}, (), "sub: PT2a: cannot read: missing",
     "submodule"),
]

for row in rows:
    name, files, dirs, expect = row[:4]
    use_git = len(row) > 4 and row[4]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for rel, data in files.items():
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data if isinstance(data, bytes) else data.encode("utf-8"))
        for rel in dirs:
            (root / rel).mkdir(parents=True, exist_ok=True)
        # The guard reads git (git's listing, the staged blobs), as in production.
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        if isinstance(use_git, list):
            # Symlinks (fix round 3): [(how, link, target)], how one of
            # untracked, staged or index-only (staged, then deleted on disk).
            for how, link, target in use_git:
                (root / link).parent.mkdir(parents=True, exist_ok=True)
                (root / link).symlink_to(target)
                if how != "untracked":
                    subprocess.run(["git", "-C", str(root), "add", link], check=True)
                if how == "index-only":
                    (root / link).unlink()
            listed = sitecheck.git_files(root)
        elif use_git in ("committed", "conflict", "submodule"):
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            git_id = ["-c", "user.name=t", "-c", "user.email=t@example.invalid"]
            if use_git == "committed":
                subprocess.run(["git", "-C", str(root), *git_id, "commit", "-q", "-m", "x"],
                               check=True)
            elif use_git == "conflict":
                # The record only in the unmerged stages 1 to 3; git refuses a
                # commit while they exist, so nothing can carry it.
                sha = subprocess.run(["git", "-C", str(root), "hash-object", "-w", "--stdin"],
                                     input=("+++\n" + REC_TOML + "+++\n").encode(),
                                     capture_output=True, check=True).stdout.decode().strip()
                info = "".join(f"100644 {sha} {n}\tdocs/acme.md\n" for n in (1, 2, 3))
                subprocess.run(["git", "-C", str(root), "update-index", "--index-info"],
                               input=info.encode(), check=True)
            else:
                subprocess.run(["git", "-C", str(root), "update-index", "--add", "--cacheinfo",
                                "160000," + "1" * 40 + ",sub"], check=True)
            listed = sitecheck.git_files(root)
        elif isinstance(use_git, tuple):
            # Staged, marked with a git index flag that hides the path from
            # git diff (--assume-unchanged, --skip-worktree), then overwritten
            # on disk (fix round 2, delta review).
            flag, overwrite = use_git
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            for rel, data in overwrite.items():
                subprocess.run(["git", "-C", str(root), "update-index", flag, rel], check=True)
                (root / rel).write_bytes(data if isinstance(data, bytes) else data.encode("utf-8"))
            hidden = subprocess.run(["git", "-C", str(root), "diff", "--name-only"],
                                    capture_output=True, text=True).stdout
            if hidden.strip():
                report("guard-public", name, False, f"git diff still shows {hidden!r}, so the "
                       "row does not prove the hash comparison")
                continue
            listed = sitecheck.git_files(root)
        elif isinstance(use_git, dict):
            # Staged, then the working-tree copy overwritten: the next commit
            # carries the staged blob, which the rules must read.
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            for rel, data in use_git.items():
                (root / rel).write_bytes(data if isinstance(data, bytes) else data.encode("utf-8"))
            listed = sitecheck.git_files(root)
        elif use_git == "symlink":
            # A staged symlink is read through its target, never as a blob.
            (root / "docs" / "link").symlink_to("target.txt")
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            listed = sitecheck.git_files(root)
        elif use_git == "listed":
            listed = sitecheck.git_files(root)  # the swap file is untracked, not ignored
        elif use_git == "index-only":
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            for rel in files:
                (root / rel).unlink()
                parent = (root / rel).parent
                while parent != root and not any(parent.iterdir()):
                    parent.rmdir()
                    parent = parent.parent
            listed = sitecheck.git_files(root)
            if sorted(files) != [rel for rel in listed if rel in files]:
                report("guard-public", name, False, f"git does not list the staged files: {listed}")
                continue
        elif use_git:
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            listed = sitecheck.git_files(root)
            hidden = [rel for rel in files if rel.startswith("content/") and rel not in listed]
            if not hidden:
                report("guard-public", name, False, "the row's content/ file is not ignored, "
                       f"so it does not prove the disk read; git lists {listed}")
                continue
        else:
            listed = sorted(rel for rel in files)
        findings = sitecheck.Findings()
        sitecheck.guard_public_tree(root, listed, findings)
        items = findings.items
        if expect == "PASS":
            report("guard-public", name, not items,
                   "passed as expected" if not items else f"expected no finding; got {items}")
        else:
            want = expect if isinstance(expect, list) else [expect]
            ok = len(items) == len(want) and all(
                sum(text in item for item in items) == 1 for text in want)
            report("guard-public", name, ok, f"failed as expected: {'; '.join(want)}" if ok
                   else f"expected exactly the findings {want!r}; got {items}")
schema_keys = set()
for path in SCHEMAS:
    schema_keys |= set(json.loads(SCHEMAS[path])["properties"]["params"]["required"])
report("guard-public", "record-keys/schema-union", schema_keys == set(RECORD_KEYS),
       f"the {len(RECORD_KEYS)} keys equal params.required of the schemas"
       if schema_keys == set(RECORD_KEYS) else
       f"the schemas require {sorted(schema_keys)}, the rows {sorted(RECORD_KEYS)}")

# ---- WH rows: (name, [(find, replace)], count, expect) on BASE ----
BASE = f"""name: ci

on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  check:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@{sha} # v7.0.1
        with:
          persist-credentials: false
      - name: bash tools/check.sh
        shell: bash
        run: bash tools/check.sh
"""
ON = "on:\n  pull_request:\n  push:\n    branches: [main]\n"
WITH = "        with:\n          persist-credentials: false\n"
STEP = f"      - uses: actions/checkout@{sha} # v7.0.1\n{WITH}"
WH1, WH1_READ = "WH1: trigger", "WH1: cannot read the triggers"
WH2, WH2_READ = "WH2: actions/checkout needs exactly one", "WH2:"
WH3, WH4 = "WH3: a credential input", "WH4: a secrets reference"
ALLOWED = ("pull_request", "push", "schedule", "workflow_dispatch")
DENIED = ("pull_request_target", "issue_comment", "pull_request_review",
          "pull_request_review_comment", "discussion_comment", "workflow_call",
          "repository_dispatch", "workflow_run", "Push", "рush", "pu​sh",
          "Pull_request", "SCHEDULE", "Workflow_Dispatch", "push ")
wh = [("base", [], 0, ""),
      ("allowed-equal-the-code", None, 0, "")]
for trigger in ALLOWED:
    wh += [(f"trigger-allowed/{trigger}/mapping", [(ON, f"on:\n  {trigger}:\n")], 0, ""),
           (f"trigger-allowed/{trigger}/scalar", [(ON, f"on: {trigger}\n")], 0, ""),
           (f"trigger-allowed/{trigger}/flow-list", [(ON, f"on: [{trigger}]\n")], 0, ""),
           (f"trigger-allowed/{trigger}/block-list", [(ON, f"on:\n  - {trigger}\n")], 0, "")]
for trigger in DENIED:
    wh += [(f"trigger-denied/{json.dumps(trigger)[1:-1]}/mapping",
            [(ON, ON + f'  "{trigger}":\n')], 1, f"{WH1} {json.dumps(trigger)}"),
           (f"trigger-denied/{json.dumps(trigger)[1:-1]}/flow-list",
            [(ON, f'on: [push, "{trigger}"]\n')], 1, f"{WH1} {json.dumps(trigger)}"),
           (f"trigger-denied/{json.dumps(trigger)[1:-1]}/block-list",
            [(ON, f"on:\n  - push\n  - '{trigger}'\n")], 1, f"{WH1} {json.dumps(trigger)}"),
           (f"trigger-denied/{json.dumps(trigger)[1:-1]}/scalar",
            [(ON, f'on: "{trigger}"\n')], 1, f"{WH1} {json.dumps(trigger)}")]
wh += [
    ("trigger-forms/quoted-on-key", [(ON, '"on":\n  push:\n')], 0, ""),
    ("trigger-forms/single-quoted-on-key", [(ON, "'on': [push]\n")], 0, ""),
    ("trigger-forms/comment-after-scalar", [(ON, "on: push # weekly\n")], 0, ""),
    ("trigger-forms/trailing-comma", [(ON, "on: [push, ]\n")], 0, ""),
    ("trigger-forms/settings-nested", [(ON, ON + '  schedule:\n    - cron: "17 6 * * 1"\n')],
     0, ""),
    ("trigger-forms/alias", [(ON, "on: *triggers\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/anchor", [(ON, "on: &triggers\n  push:\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/tag", [(ON, "on: !!map\n  push:\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/flow-mapping", [(ON, "on: {push: {}}\n")], 2, (WH1_READ, "WH reader")),
    ("trigger-forms/block-scalar", [(ON, "on: |\n  push\n")], 1, WH1_READ),
    ("trigger-forms/multi-line-flow-list", [(ON, "on: [push,\n  pull_request_target]\n")], 3,
     (WH1_READ, "WH reader")),
    ("trigger-forms/missing", [(ON, "")], 1, WH1_READ),
    ("trigger-forms/twice", [(ON, ON + "on: [push]\n")], 2, (WH1_READ, "WH reader")),
    ("trigger-forms/top-level-merge-key", [(ON, ON + "<<: *defaults\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/complex-key", [(ON, "? on\n: push\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/top-level-flow-mapping", [(ON, "{on: push}\n")], 2, (WH1_READ, "WH reader")),
    ("trigger-forms/complex-key-beside-on", [(ON, ON + "? on\n: issue_comment\n")], 3,
     (WH1_READ, "WH reader")),
    ("trigger-forms/flow-list-alias-item", [(ON, "on: [push, *more]\n")], 2, (WH1_READ, "WH reader")),
    ("trigger-forms/flow-list-empty-item", [(ON, 'on: [push, ""]\n')], 1, WH1_READ),
    ("trigger-forms/list-item-key-empty", [(ON, "on:\n  - push:\n")], 1, WH1_READ),
    ("trigger-forms/tab-indent", [(ON, "on:\n\tpush:\n")], 3, (WH1_READ, "WH reader")),
    ("trigger-forms/mixed-list-and-mapping", [(ON, "on:\n  - push\n  schedule:\n")], 1,
     WH1_READ),
    ("trigger-forms/empty", [(ON, "on:\n")], 1, WH1_READ),
    ("trigger-forms/compact-list-at-top", [(ON, "on:\n- push\n")], 1, WH1_READ),
    ("trigger-forms/list-item-mapping", [(ON, "on:\n  - push: {}\n")], 1, WH1_READ),
    ("trigger-forms/flow-list-nested", [(ON, "on: [push, [x]]\n")], 2, (WH1_READ, "WH reader")),
    ("persist/missing-with", [(WITH, "")], 1, WH2),
    ("persist/missing-key", [("          persist-credentials: false\n",
                              "          fetch-depth: 1\n")], 1, WH2),
    ("persist/true", [("persist-credentials: false", "persist-credentials: true")], 1, WH2),
    ("persist/double-quoted", [("persist-credentials: false",
                                'persist-credentials: "false"')], 1, WH2),
    ("persist/single-quoted", [("persist-credentials: false",
                                "persist-credentials: 'false'")], 1, WH2),
    ("persist/expression", [("persist-credentials: false",
                             "persist-credentials: ${{ false }}")], 1, WH2),
    ("persist/capitalised", [("persist-credentials: false", "persist-credentials: False")],
     1, WH2),
    ("persist/yaml-1.1-no", [("persist-credentials: false", "persist-credentials: no")], 1,
     WH2),
    ("persist/key-case-variant", [("persist-credentials: false",
                                   "Persist-Credentials: false")], 1, WH2),
    ("persist/twice", [("          persist-credentials: false\n",
                        "          persist-credentials: false\n"
                        "          Persist-Credentials: true\n")], 1, WH2),
    ("persist/alias", [("persist-credentials: false", "persist-credentials: *off")], 3, (WH2, "WH reader")),
    ("persist/comment-passes", [("persist-credentials: false",
                                 "persist-credentials: false # no token in .git/config")],
     0, ""),
    ("persist/with-flow-mapping", [(WITH, "        with: {persist-credentials: false}\n")], 2,
     WH2_READ),
    ("persist/with-alias", [(WITH, "        with: *checkout\n")], 4, (WH2_READ, "WH reader")),
    ("persist/step-merge-key", [(WITH, "        <<: *defaults\n" + WITH)], 3,
     ("WH2: the key \"<<\" twice or as a merge key", "WH reader")),
    ("persist/step-key-twice", [(WITH, WITH + "        name: a\n        name: b\n")], 1,
     "WH2: the key \"name\" twice"),
    ("persist/with-merge-key", [(WITH, "        with:\n          <<: *checkout\n")], 4,
     (WH2_READ, "WH reader")),
    ("persist/name-first-passes", [(STEP, "      - name: checkout\n        uses: actions/"
                                    f"checkout@{sha}\n{WITH}")], 0, ""),
    ("persist/name-first-missing", [(STEP, "      - name: checkout\n        uses: actions/"
                                     f"checkout@{sha}\n")], 1, WH2),
    ("persist/with-before-uses-passes", [(STEP, "      - with:\n          persist-credentials:"
                                          f" false\n        uses: actions/checkout@{sha}\n")],
     0, ""),
    ("persist/quoted-uses-missing", [(STEP, f'      - uses: "actions/checkout@{sha}"\n')], 1,
     WH2),
    ("persist/case-variant-action-missing", [(STEP, f"      - uses: Actions/Checkout@{sha}\n")],
     1, WH2),
    ("persist/flow-step", [(STEP, f"      - {{uses: actions/checkout@{sha}}}\n")], 1,
     "WH2: actions/checkout in a form the guard cannot read"),
    ("persist/second-step-missing", [(STEP, STEP + f"      - uses: actions/checkout@{sha}\n")],
     1, WH2),
    ("persist/commented-checkout-ignored", [(STEP, STEP + f"      # - uses: actions/checkout@"
                                             f"{sha}\n")], 0, ""),
    ("credential/token", [(WITH, WITH + "          token: x\n")], 1, WH3),
    ("credential/ssh-key", [(WITH, WITH + "          ssh-key: x\n")], 1, WH3),
    ("credential/token-case-variant", [(WITH, WITH + "          Token: x\n")], 1, WH3),
    ("credential/ssh-key-quoted", [(WITH, WITH + '          "ssh-key": x\n')], 1, WH3),
    ("credential/token-expression", [(WITH, WITH + "          token: ${{ github.token }}\n")],
     1, WH3),
    ("credential/token-other-step-passes", [("        shell: bash\n",
                                             "        shell: bash\n        with:\n"
                                             "          token: x\n")], 0, ""),
    ("secrets/with-value", [(WITH, WITH + "          path: ${{ secrets.X }}\n")], 1, WH4),
    ("secrets/comment", [("permissions:", "# secrets\npermissions:")], 1, WH4),
    ("secrets/uppercase", [("permissions:", "# SECRETS\npermissions:")], 1, WH4),
    ("secrets/bracket", [(WITH, WITH + "          path: ${{ secrets['X'] }}\n")], 1, WH4),
    ("secrets/inherit", [("    runs-on: ubuntu-24.04\n",
                          "    runs-on: ubuntu-24.04\n    secrets: inherit\n")], 1, WH4),
    ("secrets/word-part-passes", [("permissions:", "# nosecretsx\npermissions:")], 0, ""),
]

# Fix round 1 of interviewscam-site#11. R1: the reader fails closed on every
# form a YAML parser could read differently; R5: the function is safe alone.
RD = "WH reader"
REVIEW_TAIL = BASE[BASE.index("permissions:"):]
for label, ch in (("U+2028", "\u2028"), ("U+2029", "\u2029"), ("U+0085", "\u0085"),
                  ("U+FEFF", "\ufeff"), ("U+000B", "\x0b"), ("U+000C", "\x0c"),
                  ("U+0000", "\x00"), ("U+001F", "\x1f"), ("U+007F", "\x7f"),
                  ("U+009F", "\x9f")):
    wh.append((f"reader/char-{label}", [("name: ci", f'name: "c{ch}i"')], 1, RD))
wh += [
    ("reader/bom-at-start", [("name: ci", "\ufeffname: ci")], 1, RD),
    ("reader/lone-cr", [("name: ci", "name: ci\ron: [pull_request_target]")], 1, RD),
    ("reader/crlf-passes", [(BASE, BASE.replace("\n", "\r\n"))], 0, ""),
    ("reader/tab-before-colon", [(ON, "on\t: [pull_request_target]\n")], 2, (RD, WH1_READ)),
    ("reader/trailing-tab-passes", [("runs-on: ubuntu-24.04", "runs-on: ubuntu-24.04\t")], 0, ""),
    ("reader/tab-in-value", [("runs-on: ubuntu-24.04", "runs-on: ubuntu\t-24.04")], 1, RD),
    ("reader/document-start-passes", [("name: ci", "---\nname: ci")], 0, ""),
    ("reader/second-document", [("permissions:", "---\npermissions:")], 1, RD),
    ("reader/document-end", [("permissions:", "...\npermissions:")], 1, RD),
    ("reader/directive", [("name: ci", "%YAML 1.2\nname: ci")], 1, RD),
    ("reader/anchor-top-level-key", [(ON, ON + "&a on: [pull_request_target]\n")], 1, RD),
    ("reader/top-level-key-twice", [("permissions:", "name: x\npermissions:")], 1, RD),
    ("reader/multi-line-double-quoted", [("name: ci", 'name: "ci\nx: y"')], 1, RD),
    ("reader/multi-line-single-quoted", [("name: ci", "name: 'ci\nx: y'")], 1, RD),
    ("reader/plain-continuation", [("runs-on: ubuntu-24.04", "runs-on: ubuntu-24.04\n      x")],
     1, RD),
    ("reader/flow-mapping-value-passes", [("permissions:\n  contents: read",
                                           "permissions: {}")], 0, ""),
    ("reader/alias-after-block-scalar", [(WITH, WITH + "          path: |\n            a\n"
                                          "          ref: *x\n")], 2, RD),
    ("reader/uses-flow-list", [(STEP, f"      - uses: [actions/checkout@{sha}]\n")], 1,
     "WH reader: uses: without a scalar value"),
    # Fix round 2 (delta review finding 2): &, * and ! are anchor, alias or
    # tag only where a YAML value starts.
    ("reader/not-equal-in-if-passes", [("        shell: bash\n",
     "        shell: bash\n        if: github.event_name != 'schedule'\n")], 0, ""),
    ("reader/and-in-if-passes", [("        shell: bash\n",
     "        shell: bash\n        if: a == 'x' && b == 'y'\n")], 0, ""),
    ("reader/not-call-in-if-passes", [("        shell: bash\n",
     "        shell: bash\n        if: success() || !cancelled()\n")], 0, ""),
    ("reader/star-in-name-passes", [("name: ci", "name: CI *main*")], 0, ""),
    ("reader/bang-in-name-passes", [("name: ci", "name: Build !fast")], 0, ""),
    ("reader/tag-at-value-start", [("name: ci", "name: !fast build")], 2, RD),
    ("reader/alias-list-item", [(STEP, STEP + "      - *other\n")], 2, RD),
    ("reader/alias-after-dash-in-value", [("runs-on: ubuntu-24.04", "runs-on: - *x")], 1, RD),
    ("reader/tab-in-comment-passes", [("permissions:", "# a\tcomment\npermissions:")], 0, ""),
    ("reader/tab-in-quoted-passes", [("name: ci", 'name: "c\ti"')], 0, ""),
    ("reader/flow-mapping-with-expression-passes", [("permissions:", "concurrency: {group: "
     '"${{ github.workflow }}", cancel-in-progress: true}\npermissions:')], 0, ""),
    ("reader/flow-mapping-nested-fails", [("permissions:", "concurrency: {group: {a: b}}\n"
     "permissions:")], 1, RD),
    # QA residual (fix round 2): a form problem on the line right after a
    # block scalar, at the key's column, ends the block and is read.
    ("reader/form-problem-after-block-scalar", [(WITH, WITH + "          path: |\n            a\n"
     "          &x ref: y\n")], 2, (RD, "WH2: a with: line of actions/checkout")),
    # Fix round 3 (delta review 2 finding 1): what the form check misses
    # today, and that the WH readers still fail closed on the same tricks.
    ("reader/known-limit-apostrophe-masks-flow", [("permissions:", "concurrency: {group: it's, "
     "x: {y: z}, c: b'}\npermissions:")], 0, ""),
    ("reader/known-limit-apostrophe-masks-anchor", [("permissions:", "concurrency: {group: "
     "it's, x: &g y, z: b'}\npermissions:")], 0, ""),
    ("reader/known-limit-adjacent-anchor", [("permissions:", 'concurrency: {"group":&g ci, '
     'cancel-in-progress: true}\npermissions:')], 0, ""),
    ("trigger-forms/apostrophe-masked-alias", [(ON, "on: [push, it's, *t, b']\n")], 1, WH1_READ),
    ("trigger-forms/adjacent-alias", [(ON, 'on: ["push",*t]\n')], 2, (RD, WH1_READ)),
    ("persist/apostrophe-masked-flow-step", [(STEP, "      - {name: it's, uses: actions/"
     f"checkout@{sha}, x: b'}}\n")], 1, "WH2: actions/checkout in a form the guard cannot read"),
    ("reader/block-scalar-passes", [(WITH, WITH + "          path: |\n            a: b\n")],
     0, ""),
    ("reader/review-bom-and-line-separator", [(BASE, '\ufeffon: [pull_request_target]\nname: '
     '"ci\u2028on: push\u2028x: y"\n' + REVIEW_TAIL)], 3, (RD, WH1_READ)),
    ("reader/review-bom-and-newlines", [(BASE, '\ufeffon: [pull_request_target]\nname: '
     '"ci\non: push\nx: y"\n' + REVIEW_TAIL)], 2, RD),
    ("reader/review-tab-and-line-separator", [(BASE, 'name: "ci\u2028on: push\u2028x: y"\n'
     'on\t: [pull_request_target]\n' + REVIEW_TAIL)], 3, (RD, WH1_READ)),
    ("reader/review-with-line-separator", [("          persist-credentials: false\n",
     '          path: "src\u2028          persist-credentials: false\u2028          clean: '
     'true"\n')], 2, (RD, WH2)),
    ("reader/review-with-newlines", [("          persist-credentials: false\n",
     '          path: "src\n          persist-credentials: false\n          clean: true"\n')],
     1, RD),
    ("reader/alias-uses", [(STEP, f"      - name: &co actions/checkout@{sha}\n"
     "        run: bash tools/check.sh\n      - uses: *co\n")], 4, RD),
    ("reader/escaped-uses", [(STEP, '      - uses: "actions/c\\x68eckout@' + sha + '"\n')], 2, RD),
    ("reader/block-scalar-uses", [(STEP, f"      - uses: >-\n          actions/checkout@{sha}\n")],
     1, "WH reader: uses: as a block scalar"),
    ("reader/escaped-secrets", [("        shell: bash\n",
     '        shell: bash\n        name: "${{ s\\x65crets.X }}"\n')], 2, RD),
    # R8: QA's rows.
    ("persist/with-nested-decoy", [(WITH, "        with:\n          x:\n"
                                    "            persist-credentials: false\n")], 1, WH2),
    ("persist/with-block-scalar-decoy", [(WITH, "        with:\n          ref: |\n"
                                          "            persist-credentials: false\n")], 1, WH2),
    ("persist/one-line-step-above-hardened", [(STEP, f"      - uses: actions/checkout@{sha}\n"
                                               f"      - name: x\n{WITH}")], 1, WH2),
    ("persist/siblings-before-uses-below-hardened", [(STEP, STEP + "      - name: n\n"
     f"        id: i\n        uses: actions/checkout@{sha}\n")], 1, WH2),
    ("trigger-forms/unterminated-double", [(ON, 'on: "push\n')], 2, (RD, WH1_READ)),
    ("trigger-forms/unterminated-single", [(ON, "on: 'push\n")], 2, (RD, WH1_READ)),
    ("credential/comment-mention-passes", [(WITH, WITH + "          # token: x\n")], 0, ""),
]
for name, edits, count, expect in wh:
    if edits is None:
        ok = tuple(sitecheck.WORKFLOW_TRIGGERS_ALLOWED) == ALLOWED
        report("guard-wf", name, ok, "WORKFLOW_TRIGGERS_ALLOWED equals the four rows" if ok
               else f"WORKFLOW_TRIGGERS_ALLOWED is {sitecheck.WORKFLOW_TRIGGERS_ALLOWED}")
        continue
    text = BASE
    for find, replace in edits:
        if text.count(find) != 1:
            report("guard-wf", name, False, f"the find string occurs {text.count(find)} times")
            break
        text = text.replace(find, replace)
    else:
        findings = sitecheck.Findings()
        sitecheck.guard_workflow_hardening(".github/workflows/w.yml", text, findings)
        items = findings.items
        if isinstance(expect, tuple):
            ok = len(items) == count and all(any(e in item for item in items) for e in expect)
        else:
            ok = len(items) == count and all(expect in item for item in items)
        report("guard-wf", name, ok,
               ("passed as expected" if not count else
                f"failed as expected: {count} x {expect}") if ok else
               f"expected {count} finding(s) with {expect!r}; got {items}")
for family in counts:
    if bad[family]:
        print(f"FAIL {family}/table: {counts[family]} rows, {bad[family]} failed")
    else:
        print(f"ok   {family}/table ({counts[family]} rows)")
PY
}

# guard_wiring_runner <sitecheck.py> (ADR-0007 part 4): the real cmd_guard,
# run on a temporary git work tree with one workflow and one static page
# (guard_hugo_config stubbed, so no Hugo is needed), must call
# guard_public_tree with that root and git's listing
# (wiring/guard-public-tree-called), guard_workflows must call
# guard_workflow_hardening with the workflow's path and text
# (wiring/guard-workflow-hardening-called), and cmd_guard must call
# guard_records_templates with the root (wiring/guard-records-templates-
# called, ADR-0007 part 5). Recorders replace the three functions, so a
# cmd_guard that drops a call turns its line red.
guard_wiring_runner() {
  python3 -I -B - "$1" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import subprocess
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
calls = {"tree": [], "hardening": [], "templates": []}
sitecheck.guard_public_tree = lambda root, files, findings: calls["tree"].append((root, files))
sitecheck.guard_records_templates = lambda root, findings: calls["templates"].append(root)
sitecheck.guard_workflow_hardening = lambda rel, text, findings: calls["hardening"].append((rel, text))
sitecheck.guard_hugo_config = lambda root, hugo_bin, findings: None
workflow = "name: x\non: push\npermissions:\n  contents: read\njobs: {}\n"
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve()
    (root / ".github" / "workflows").mkdir(parents=True)
    (root / ".github" / "workflows" / "x.yml").write_text(workflow)
    (root / "content").mkdir()
    (root / "content" / "about.md").write_text('+++\ntitle = "About"\n+++\n')
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    with contextlib.redirect_stdout(io.StringIO()):
        sitecheck.cmd_guard(argparse.Namespace(root=str(root), hugo=None))
    files = sitecheck.git_files(root)
ok = calls["tree"] == [(root, files)]
print(f"ok   wiring/guard-public-tree-called (cmd_guard passes the root and git's listing)"
      if ok else f"FAIL wiring/guard-public-tree-called: calls {calls['tree']}")
ok = calls["hardening"] == [(".github/workflows/x.yml", workflow)]
print(f"ok   wiring/guard-workflow-hardening-called (guard_workflows passes each workflow)"
      if ok else f"FAIL wiring/guard-workflow-hardening-called: calls {calls['hardening']}")
ok = calls["templates"] == [root]
print(f"ok   wiring/guard-records-templates-called (cmd_guard passes the root)"
      if ok else f"FAIL wiring/guard-records-templates-called: calls {calls['templates']}")
PY
}

# guard_templates_runner <sitecheck.py> <records-repo fixtures> (ADR-0007
# part 5, Replikanti/interviewscam#38 PR E): guard_records_templates on a
# temporary root per case, which must give exactly the case's findings.
# The template directory holds the three real templates (pass-real), one
# of them with one byte appended (fail-byte-*), an unpinned extra.yml, the
# retired deploy.yml template of PR C byte for byte (fail-retired-deploy,
# tests/fixtures/records-repo/retired-deploy.yml, held to its old SHA-256
# here so it cannot drift), a symlink in place of a template, or lacks one
# template (fail-missing-*); a root without the template directory (the
# guard fixtures) gives no finding. One ok/FAIL line per case.
guard_templates_runner() {
  python3 -I -B - "$@" <<'PY'
import hashlib
import importlib.util
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
fixtures = Path(sys.argv[2])
real = Path(sys.argv[1]).resolve().parent.parent / sitecheck.RECORDS_TEMPLATE_DIR
retired = fixtures / "retired-deploy.yml"
RETIRED_SHA256 = "3922286571a3828e6c362b87cbc44c170f3f574ef39b98fbf5a1805b5c0a85d3"
UNPINNED = "a records workflow template that is not pinned"
MISMATCH = "the records workflow template's SHA-256 is"
MISSING = "a pinned records workflow template is missing"
NOT_FILE = "a records workflow template must be a regular file"
KINDS = (UNPINNED, MISMATCH, MISSING, NOT_FILE)
D = sitecheck.RECORDS_TEMPLATE_DIR


def tree(tmp, edit):
    root = Path(tmp)
    if edit == "no-dir":
        return root
    base = root / D
    base.mkdir(parents=True)
    for name in sitecheck.RECORDS_WORKFLOWS:
        shutil.copyfile(real / name, base / name)
    kind, _, name = edit.partition(" ")
    if kind == "byte":
        with open(base / name, "ab") as handle:
            handle.write(b"#")
    elif kind == "missing":
        (base / name).unlink()
    elif kind == "extra":
        (base / name).write_bytes(b"name: extra\n")
    elif kind == "retired":
        shutil.copyfile(retired, base / name)
    elif kind == "symlink":
        (base / name).unlink()
        (base / name).symlink_to(real / name)
    return root


cases = {"pass-real": ("real", set()), "pass-no-template-dir": ("no-dir", set()),
         "fail-unpinned-extra": ("extra extra.yml", {(f"{D}/extra.yml", UNPINNED)}),
         "fail-retired-deploy": ("retired deploy.yml", {(f"{D}/deploy.yml", UNPINNED)}),
         "fail-symlink-ci": ("symlink ci.yml", {(f"{D}/ci.yml", NOT_FILE)})}
for name in sitecheck.RECORDS_WORKFLOWS:
    stem = name.removesuffix(".yml")
    cases[f"fail-byte-{stem}"] = (f"byte {name}", {(f"{D}/{name}", MISMATCH)})
    cases[f"fail-missing-{stem}"] = (f"missing {name}", {(f"{D}/{name}", MISSING)})
if hashlib.sha256(retired.read_bytes()).hexdigest() != RETIRED_SHA256:
    print("FAIL guard-records-templates/retired-fixture: retired-deploy.yml is not the "
          "template of PR C byte for byte")
for case, (edit, want) in cases.items():
    with tempfile.TemporaryDirectory() as tmp:
        findings = sitecheck.Findings()
        sitecheck.guard_records_templates(tree(tmp, edit), findings)
    got = set()
    for item in findings.items:
        where, message = item[len("FAIL: "):].split(": ", 1)
        got.add((where, next((k for k in KINDS if message.startswith(k)), message)))
    if got == want:
        print(f"ok   guard-records-templates/{case} ({len(want)} finding(s))")
    else:
        print(f"FAIL guard-records-templates/{case}: {findings.items}")
print(f"ok   guard-records-templates/table ({len(cases)} cases)")
PY
}

# records_repo_runner <sitecheck.py> <pins.env> case <dir> | table <tsv>
# <base dir> | wiring <base dir> (ADR-0007 part 5, Replikanti/interviewscam#38
# PR C): `sitecheck records-repo` on a fake records repo. Every run gets a
# throwaway public checkout (a git work tree holding tools/pins.env and the
# canonical templates of RECORDS_TEMPLATE_DIR, copied from this checkout,
# one commit) and a copy of the case in its own git work tree, untracked
# (the rule reads git's listing, tracked and untracked alike). A case with
# no .github/ (pass-empty, pass-records) gets the same templates as its
# workflows, so it stays a layout case: the identity rule (PR E) requires
# every canonical workflow. The fixture pin RECORDS_FIXTURE_PIN in the
# case's workflows is set to that checkout's HEAD, so pass-shapes/ stays
# the canonical set of the private workflows that the pin bump copies with
# the real pin. Every read and write keeps the bytes (no newline
# translation), so a CR row reaches the check as written. case: prints the
# output and exits with the check's exit code (the fixture loop judges
# it). table: one line per row of tests/fixtures/records-repo/cases.tsv on
# a copy of the base case, each row one edit; a find string absent or
# present twice fails the row, and @records fills the repo to a number of
# records (Replikanti/interviewscam#88). wiring: cmd_records_repo must hand every
# workflow of the records repo to guard_workflows in records mode, which
# calls guard_workflow_hardening (PR B's shared rules) and
# records_workflow_rules on each, guard_lighthouse_workflow in records
# mode, and records_workflow_identity with the root, the records repo,
# git's listing and the pin; the runner's PIN must be
# RECORDS_FIXTURE_PIN. -B: no tools/__pycache__.
records_repo_runner() {
  python3 -I -B - "$@" <<'PY'
import argparse
import contextlib
import importlib.util
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SITECHECK, PINS, MODE = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
PIN = "0123456789abcdef0123456789abcdef01234567"  # RECORDS_FIXTURE_PIN
# The canonical templates (RECORDS_TEMPLATE_DIR) of this checkout.
TEMPLATE_DIR = "tests/fixtures/records-repo/pass-shapes/.github/workflows"
TEMPLATES = Path(SITECHECK).resolve().parent.parent / TEMPLATE_DIR
GIT = ["git", "-c", "user.name=selftest", "-c", "user.email=selftest@example.invalid",
       "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"]
MARKERS = ("expect.txt",)


def git(*args):
    subprocess.run([*GIT, *args], check=True, capture_output=True)


def public_root(tmp, form=None, name=None):
    """The throwaway public checkout: tools/pins.env and the templates, one
    commit. form template-missing leaves the template name out,
    template-edited appends one byte to it, before the commit."""
    root = tmp / "public"
    (root / "tools").mkdir(parents=True)
    shutil.copy(PINS, root / "tools" / "pins.env")
    templates = root / TEMPLATE_DIR
    templates.mkdir(parents=True)
    for path in sorted(TEMPLATES.iterdir()):
        if path.is_file() and not path.is_symlink():
            shutil.copyfile(path, templates / path.name)
    if form == "template-missing":
        (templates / name).unlink()
    elif form == "template-edited":
        with open(templates / name, "ab") as handle:
            handle.write(b"#")
    git("-C", str(root), "init", "-q")
    git("-C", str(root), "add", "-A")
    git("-C", str(root), "commit", "-q", "-m", "fixture public checkout")
    sha = subprocess.run(["git", "-C", str(root), "rev-parse", "HEAD"], check=True,
                         capture_output=True, text=True).stdout.strip()
    return root, sha


def records_dir(tmp, case):
    rdir = tmp / "records"
    shutil.copytree(case, rdir, symlinks=True)
    for name in MARKERS:
        (rdir / name).unlink(missing_ok=True)
    if not (rdir / ".github").exists():
        shutil.copytree(TEMPLATES, rdir / ".github" / "workflows")
    return rdir


def set_pin(rdir, sha):
    workflows = rdir / ".github" / "workflows"
    if workflows.is_dir():
        for path in workflows.iterdir():
            if path.is_file() and not path.is_symlink():
                path.write_bytes(path.read_bytes().replace(PIN.encode("ascii"),
                                                           sha.encode("ascii")))


def run(root, rdir, sha):
    proc = subprocess.run([sys.executable, "-I", "-B", SITECHECK, "records-repo", "--root",
                           str(root), "--dir", str(rdir), "--sha", sha],
                          capture_output=True, text=True)
    return proc.returncode, proc.stdout + proc.stderr


def unescape(text):
    text = text.replace("\\n", "\n").replace("{PIN39}", PIN[:39]).replace(
        "{PINUP}", PIN.upper()).replace("{PIN}", PIN)
    return re.sub(r"\{U\+([0-9A-F]{4,6})\}", lambda m: chr(int(m.group(1), 16)), text)


_module = []


def run_inline(root, rdir, sha):
    """The real cmd_records_repo in this process (the module loaded once);
    the case mode and the fixture loop run the command line."""
    if not _module:
        spec = importlib.util.spec_from_file_location("sitecheck", SITECHECK)
        _module.append(importlib.util.module_from_spec(spec))
        spec.loader.exec_module(_module[0])
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer), contextlib.redirect_stderr(buffer):
        try:
            rc = _module[0].cmd_records_repo(argparse.Namespace(
                root=str(root), dir=str(rdir), sha=sha))
        except _module[0].UsageError as exc:
            print(f"sitecheck: ERROR: {exc}")
            rc = 2
    return rc, buffer.getvalue()


if MODE == "case":
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        root, sha = public_root(tmp)
        rdir = records_dir(tmp, Path(sys.argv[4]))
        set_pin(rdir, sha)
        git("-C", str(rdir), "init", "-q")
        rc, out = run(root, rdir, sha)
    print(out, end="")
    sys.exit(rc)

if MODE == "wiring":
    spec = importlib.util.spec_from_file_location("sitecheck", SITECHECK)
    sitecheck = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sitecheck)
    calls = {"hardening": [], "records": [], "lighthouse": [], "identity": []}
    sitecheck.guard_workflow_hardening = lambda rel, text, findings: calls["hardening"].append(rel)

    def identity(root, rdir, files, sha, findings):
        calls["identity"].append((root, rdir, list(files), sha))
        return 0
    sitecheck.records_workflow_identity = identity
    sitecheck.records_workflow_rules = (
        lambda rel, text, sha, findings: calls["records"].append((rel, sha)))
    sitecheck.guard_lighthouse_workflow = (
        lambda root, files, findings, records_mode=False: calls["lighthouse"].append(
            (sorted(files), records_mode)))
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        root, sha = public_root(tmp)
        rdir = records_dir(tmp, Path(sys.argv[4]))
        set_pin(rdir, sha)
        git("-C", str(rdir), "init", "-q")
        with contextlib.redirect_stdout(io.StringIO()):
            sitecheck.cmd_records_repo(argparse.Namespace(root=str(root), dir=str(rdir), sha=sha))
        listing = subprocess.run(["git", "-C", str(rdir), "ls-files", "-z", "--cached", "--others",
                                  "--exclude-standard"], check=True, capture_output=True,
                                 text=True).stdout
        listing = sorted({p for p in listing.split("\0") if p})
    want = sorted(f".github/workflows/{name}" for name in sitecheck.RECORDS_WORKFLOWS)
    ok = sorted(calls["hardening"]) == want
    print("ok   wiring/records-repo-workflow-hardening-called (every records workflow gets "
          "WH1 to WH4)" if ok else
          f"FAIL wiring/records-repo-workflow-hardening-called: calls {calls['hardening']}")
    ok = sorted(calls["records"]) == [(w, sha) for w in want]
    print("ok   wiring/records-repo-workflow-rules-called (every records workflow gets the "
          "records forms with the pin)" if ok else
          f"FAIL wiring/records-repo-workflow-rules-called: calls {calls['records']}")
    ok = calls["lighthouse"] == [(want, True)]
    print("ok   wiring/records-repo-lighthouse-called (guard_lighthouse_workflow in records "
          "mode)" if ok else
          f"FAIL wiring/records-repo-lighthouse-called: calls {calls['lighthouse']}")
    ok = calls["identity"] == [(root.resolve(), rdir.resolve(), listing, sha)] and listing
    print("ok   wiring/records-repo-identity-called (records_workflow_identity gets the root, "
          "the records repo, git's listing and the pin)" if ok else
          f"FAIL wiring/records-repo-identity-called: calls {calls['identity']}")
    ok = PIN == sitecheck.RECORDS_FIXTURE_PIN
    print("ok   wiring/records-fixture-pin-matches (the runner's PIN is RECORDS_FIXTURE_PIN)"
          if ok else f"FAIL wiring/records-fixture-pin-matches: {PIN} against "
          f"{sitecheck.RECORDS_FIXTURE_PIN}")
    sys.exit(0)

table, base = Path(sys.argv[4]), Path(sys.argv[5])
n = 0
shared = Path(tempfile.mkdtemp())
public, public_sha = public_root(shared)  # one public checkout for every row
for line in table.read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    n += 1
    cols = line.split("\t")
    if len(cols) != 5:
        print(f"FAIL records-repo/row-{n}: {len(cols)} columns, not 5")
        continue
    name, rel, find, replace, expect = cols
    find, replace = unescape(find), unescape(replace)
    stray = public / "stray.txt"
    stray.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        root, sha = public, public_sha
        rdir = records_dir(tmp, base)
        target, bad = rdir, None
        if rel == "@symlink":
            link = rdir / find
            if link.exists() or link.is_symlink():
                shutil.rmtree(link) if link.is_dir() and not link.is_symlink() else link.unlink()
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(replace)
        elif rel == "@root":
            if find == "dirty":
                stray.write_text("x\n")
            elif find == "head":
                sha = "1" * 40
            elif find in ("template-missing", "template-edited"):
                # Its own public checkout, committed after the change.
                root, sha = public_root(tmp, find, replace)
            else:
                bad = f"unknown @root form {find!r}"
        elif rel == "@nested":
            target = rdir / find
        elif rel == "@dir":
            path = rdir / find
            if not path.is_file():
                bad = f"@dir: {find} is not a file"
            else:
                path.unlink()
                path.mkdir()
                (path / replace).write_text("x\n")
        elif rel == "@records":
            # Add records to the section replace until the repo holds find of
            # them, in both sections together (_index.md is none).
            section, have = rdir / "content" / replace, 0
            for path in (rdir / "content").glob("*/*.md"):
                have += path.name != "_index.md"
            if not section.is_dir() or int(find) <= have:
                bad = f"@records cannot reach {find} records from {have} in {replace!r}"
            else:
                for i in range(int(find) - have):
                    (section / f"count-fixture-{i + 1}.md").write_text("+++\n+++\n")
        elif find == "+":
            path = rdir / rel
            if path.exists():
                bad = f"{rel} exists already"
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(replace.encode("utf-8"))
        elif find == "*":
            (rdir / rel).unlink()
        elif find == "=":
            (rdir / rel).write_bytes(replace.encode("utf-8"))
        else:
            path = rdir / rel
            text = path.read_bytes().decode("utf-8")
            if text.count(find) != 1:
                bad = f"the find string occurs {text.count(find)} times in {rel}, not once"
            else:
                path.write_bytes(text.replace(find, replace).encode("utf-8"))
        if bad:
            print(f"FAIL records-repo/{name}: {bad}")
            continue
        set_pin(rdir, sha)
        git("-C", str(rdir), "init", "-q")
        rc, out = run_inline(root, target, sha)
    if expect == "PASS" or expect.startswith("PASS "):
        # PASS <text>: a pass whose output holds the text.
        ok = rc == 0 and expect[len("PASS "):] in out
    elif expect.startswith("ONLY "):
        # Exactly one finding, the row's: no other rule saw the edit.
        fails = [out_line for out_line in out.splitlines() if out_line.startswith("FAIL: ")]
        ok = rc == 1 and len(fails) == 1 and expect[len("ONLY "):] in fails[0]
    else:
        ok = rc == 1 and expect in out
    if ok:
        print(f"ok   records-repo/{name} ({'passed' if expect == 'PASS' else expect})")
    else:
        print(f"FAIL records-repo/{name}: exit {rc}, expected "
              f"{'a pass' if expect == 'PASS' else repr(expect)}; output:")
        for out_line in out.splitlines():
            print(f"     | {out_line}")
shutil.rmtree(shared)
print(f"ok   records-repo/table ({n} rows)" if n else "FAIL records-repo/table: no rows")
PY
}

# pin_runner <sitecheck.py> <fixtures/pin> (ADR-0007 part 5,
# Replikanti/interviewscam#38 PR C): `sitecheck pin` against a stub of the
# GitHub API on loopback (SITECHECK_GITHUB_API), in the manner of the stub
# API of tests/worker/. The stub answers exactly the two reads of the pin
# rule for the fixture pin RECORDS_FIXTURE_PIN, from the case's
# check-runs.json and compare.json, with the statuses of its status.txt
# (`<check-runs|compare> <status>...`: one per request, the last one
# repeated; `closed`: a port nothing listens on), and 404 for any other
# path. The compare read is the one against heads/main; a case's
# compare-bare-main.json answers the bare name main, which the rule must
# never ask (a tag named main would make it ambiguous; fail-bare-main-is-a-
# tag). Every tests/fixtures/pin/<pass|fail>-<case>/ runs the real cmd_pin
# in this process (the fixture loop skips the directory), judged as the
# loop judges a case (exit 0 and the expect.txt text, or a failure with
# it), with PIN_RETRY_DELAY patched to 0 so a retry costs no wall time;
# its requests.txt (`<check-runs|compare|compare-bare-main|redirected>
# <count>`) pins how often the stub was asked. pin-extra/numbers pins the real request
# numbers (ADR-0007 Numbers), and the other pin-extra lines run the
# command line: the override refusal, the token kept out of the output and
# sent only as the header, no header without a token, the SHA form.
pin_runner() {
  python3 -I -B - "$@" <<'PY'
import argparse
import contextlib
import http.server
import importlib.util
import io
import os
import socket
import subprocess
import sys
import threading
from pathlib import Path

SITECHECK, FIXTURES = sys.argv[1], Path(sys.argv[2])
PIN = "0123456789abcdef0123456789abcdef01234567"  # RECORDS_FIXTURE_PIN
REPO = "/repos/Replikanti/interviewscam-site"
PATHS = {f"{REPO}/commits/{PIN}/check-runs?check_name=check&per_page=100": "check-runs",
         f"{REPO}/compare/{PIN}...heads/main": "compare", "/redirected": "redirected",
         f"{REPO}/compare/{PIN}...main": "compare-bare-main"}
spec = importlib.util.spec_from_file_location("sitecheck", SITECHECK)
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
REAL_NUMBERS = (sitecheck.PIN_TIMEOUT, sitecheck.PIN_TRIES, sitecheck.PIN_RETRY_DELAY,
                sitecheck.ACTIONS_APP_ID, sitecheck.GITHUB_API, sitecheck.PUBLIC_REPO)
sitecheck.PIN_RETRY_DELAY = 0


class Stub:
    def __init__(self, case):
        self.case = case
        self.statuses = {}
        status = case / "status.txt"
        for line in (status.read_text().splitlines() if status.is_file() else ()):
            parts = line.split()
            if parts and parts[0] != "closed":
                self.statuses[parts[0]] = [int(p) for p in parts[1:]]
        self.closed = status.is_file() and status.read_text().strip() == "closed"
        self.counts = {name: 0 for name in set(PATHS.values())}
        self.auth = []
        self.unexpected = []
        stub = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                name = PATHS.get(self.path)
                stub.auth.append(self.headers.get("Authorization"))
                if name is None:
                    stub.unexpected.append(self.path)
                    return self.answer(404, b'{"message": "unexpected request"}')
                stub.counts[name] += 1
                codes = stub.statuses.get(name, [200])
                code = codes[min(stub.counts[name], len(codes)) - 1]
                if code in (301, 302, 307, 308):
                    return self.answer(code, b"{}", {"Location": "/redirected"})
                body = b'{"message": "stub error"}'
                if code == 200 and not (stub.case / f"{name}.json").is_file():
                    code = 404  # compare-bare-main: only the case that has it
                if code == 200:
                    body = (stub.case / f"{name}.json").read_bytes()
                return self.answer(code, body)

            def answer(self, code, body, headers=None):
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                for key, value in (headers or {}).items():
                    self.send_header(key, value)
                self.end_headers()
                self.wfile.write(body)

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.05},
                         daemon=True).start()
        if self.closed:
            sock = socket.socket()
            sock.bind(("127.0.0.1", 0))
            self.port = sock.getsockname()[1]
            sock.close()  # nothing listens there now
        else:
            self.port = self.server.server_address[1]
        self.base = f"http://127.0.0.1:{self.port}"

    def close(self):
        self.server.shutdown()
        self.server.server_close()


def pin_inline(base, sha=PIN):
    os.environ.pop("GH_TOKEN", None)
    os.environ["SITECHECK_GITHUB_API"] = base
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        try:
            rc = sitecheck.cmd_pin(argparse.Namespace(sha=sha))
        except sitecheck.UsageError as exc:
            print(f"sitecheck: ERROR: {exc}")
            rc = 2
    return rc, buffer.getvalue()


def pin_cli(base, sha=PIN, token=None):
    env = {k: v for k, v in os.environ.items() if k not in ("GH_TOKEN", "GITHUB_TOKEN")}
    env["SITECHECK_GITHUB_API"] = base
    if token is not None:
        env["GH_TOKEN"] = token
    proc = subprocess.run([sys.executable, "-I", "-B", SITECHECK, "pin", "--sha", sha],
                          capture_output=True, text=True, env=env)
    return proc.returncode, proc.stdout + proc.stderr


def report(name, ok, detail, out=""):
    if ok:
        print(f"ok   {name} ({detail})")
    else:
        print(f"FAIL {name}: {detail}" + ("; output:" if out else ""))
        for line in out.splitlines():
            print(f"     | {line}")


n_cases = 0
for case in sorted(p for p in FIXTURES.iterdir() if p.is_dir()):
    n_cases += 1
    name = f"pin/{case.name}"
    expect_file = case / "expect.txt"
    expect = expect_file.read_text().splitlines()[0] if expect_file.is_file() else ""
    stub = Stub(case)
    rc, out = pin_inline(stub.base)
    stub.close()
    want = {}
    requests = case / "requests.txt"
    for line in (requests.read_text().splitlines() if requests.is_file() else ()):
        key, count = line.split()
        want[key] = int(count)
    got = {key: stub.counts[key] for key in want}
    if got != want or stub.unexpected:
        report(name, False, f"stub requests {got}, want {want}; unexpected paths "
               f"{stub.unexpected}", out)
    elif case.name.startswith("pass-"):
        report(name, rc == 0 and (not expect or expect in out),
               f"passed with: {expect}" if rc == 0 else f"expected exit 0, got {rc}", out)
    elif case.name.startswith("fail-"):
        report(name, rc == 1 and bool(expect) and expect in out,
               f"failed as expected: {expect}", out)
    else:
        report(name, False, "fixture name must start with pass- or fail-")
report("pin-extra/numbers", REAL_NUMBERS == (20, 3, 5, 15368, "https://api.github.com",
                                             "Replikanti/interviewscam-site"),
       f"timeout, tries, delay, app, API, repo: {REAL_NUMBERS}")
for base in ("https://127.0.0.1:1", "http://127.0.0.1:1/x", "http://localhost:1",
             "http://127.0.0.2:1", "http://example.invalid", "http://127.0.0.1:1 "):
    rc, out = pin_cli(base)
    report(f"pin-extra/refuse-override {base!r}",
           rc == 2 and "SITECHECK_GITHUB_API may only name" in out, f"exit {rc}")
SENTINEL = "selftest-token-SENTINEL-4c9d"
for case, want_rc in ((FIXTURES / "pass-ahead", 0), (FIXTURES / "fail-404", 1)):
    stub = Stub(case)
    rc, out = pin_cli(stub.base, token=SENTINEL)
    stub.close()
    ok = (rc == want_rc and SENTINEL not in out and len(stub.auth) >= 2
          and all(a == f"Bearer {SENTINEL}" for a in stub.auth))
    report(f"pin-extra/token-not-printed/{case.name}", ok,
           f"exit {rc}, sentinel in output: {SENTINEL in out}, {len(stub.auth)} requests, "
           f"all with the header: {all(a == f'Bearer {SENTINEL}' for a in stub.auth)}")
stub = Stub(FIXTURES / "pass-ahead")
rc, out = pin_cli(stub.base)
stub.close()
report("pin-extra/no-token-no-header", rc == 0 and bool(stub.auth)
       and all(a is None for a in stub.auth), f"exit {rc}, headers {stub.auth}")
for sha in (PIN.upper(), PIN[:39], PIN + "0", "main"):
    rc, out = pin_inline("http://127.0.0.1:1", sha=sha)
    report(f"pin-extra/sha-form {len(sha)} chars {sha[:6]}",
           rc == 2 and "is not 40 lowercase hex" in out, f"exit {rc}")
report("pin/cases", n_cases > 0, f"{n_cases} cases")
PY
}

# records_mode_e2e <root> <fixtures> (ADR-0007 part 5,
# Replikanti/interviewscam#38 PR C): check.sh --records end to end, outside
# CI (GITHUB_ACTIONS unset, so reflow and the Nu Html Checker print NOT RUN
# and the run ends RECORDS LOCAL PASS). <root> is copied with git's listing
# of its working tree into a fresh git work tree with one commit, so the
# pin is that commit and the clean-tree rule holds whatever the developer's
# tree holds; its .tools/cache is the real one, so nothing is downloaded. A
# stub of the GitHub API on loopback answers every pin with a green check
# on main. The records repo is generated here, with slugs and names no
# fixture uses, plus the canonical workflows of records-repo/pass-shapes
# at that pin. Prints one ok/FAIL line per case.
records_mode_e2e() {
  local src="$1" fx="$2" tmp root records port_file stub_pid port sha out rc
  tmp="$(mktemp -d)" || { echo "FAIL records-mode/e2e: mktemp failed"; return; }
  root="$tmp/public"
  records="$tmp/records"
  out="$tmp/out.txt"
  port_file="$tmp/port"
  if ! python3 -I -B - "$src" "$root" <<'PY'
import os
import shutil
import subprocess
import sys
from pathlib import Path

src, dst = Path(sys.argv[1]), Path(sys.argv[2])
listing = subprocess.run(["git", "-C", str(src), "ls-files", "-z", "--cached", "--others",
                          "--exclude-standard"], check=True, capture_output=True).stdout
for rel in sorted({p for p in listing.decode("utf-8", "surrogateescape").split("\0") if p}):
    path, target = src / rel, dst / rel
    if not (path.is_symlink() or path.is_file()):
        continue  # staged, then deleted on disk
    target.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        os.symlink(os.readlink(path), target)
    else:
        shutil.copy2(path, target)
PY
  then
    echo "FAIL records-mode/e2e: copying the work tree failed"
    rm -rf "$tmp"
    return
  fi
  mkdir -p "$root/.tools" && ln -s "$src/.tools/cache" "$root/.tools/cache"
  local -a git_id=(-c user.name=selftest -c user.email=selftest@example.invalid
    -c commit.gpgsign=false -c init.defaultBranch=main)
  if ! { git "${git_id[@]}" -C "$root" init -q && git "${git_id[@]}" -C "$root" add -A \
      && git "${git_id[@]}" -C "$root" commit -q -m "records mode e2e"; }; then
    echo "FAIL records-mode/e2e: git could not commit the copy"
    rm -rf "$tmp"
    return
  fi
  sha="$(git -C "$root" rev-parse HEAD)"
  python3 -I -B - "$port_file" <<'PY' &
import http.server
import json
import re
import sys

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        m = re.fullmatch(r"/repos/Replikanti/interviewscam-site/commits/([0-9a-f]{40})"
                         r"/check-runs\?check_name=check&per_page=100", self.path)
        if m:
            body = {"total_count": 1, "check_runs": [{
                "id": 1, "name": "check", "head_sha": m.group(1), "status": "completed",
                "conclusion": "success", "app": {"id": 15368}}]}
        elif re.fullmatch(r"/repos/Replikanti/interviewscam-site/compare/[0-9a-f]{40}\.\.\.heads/main",
                          self.path):
            body = {"status": "identical", "ahead_by": 0, "behind_by": 0}
        else:
            self.send_response(404)
            self.end_headers()
            return
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1] + ".part", "w") as f:
    f.write(str(server.server_address[1]))
import os
os.rename(sys.argv[1] + ".part", sys.argv[1])
server.serve_forever()
PY
  stub_pid=$!
  local _
  for _ in $(seq 100); do
    [[ -s "$port_file" ]] && break
    sleep 0.05
  done
  port="$(cat "$port_file" 2>/dev/null)"
  if [[ -z "$port" ]]; then
    echo "FAIL records-mode/e2e: the stub API did not start"
    kill "$stub_pid" 2>/dev/null
    rm -rf "$tmp"
    return
  fi

  # e2e_run <case>: check.sh --records on $records, output in $out.
  e2e_run() {
    git "${git_id[@]}" -C "$records" init -q >/dev/null 2>&1
    env -u GITHUB_ACTIONS -u CI -u GH_TOKEN -u GITHUB_TOKEN \
      SITECHECK_GITHUB_API="http://127.0.0.1:$port" \
      bash "$root/tools/check.sh" --records "$records" >"$out" 2>&1
    rc=$?
  }
  # e2e_steps <step...>: only the named records-mode steps of the copy's
  # check.sh (sourced, so CHECK_ROOT is the copy), output in $out. The
  # two content cases below need no pin, fetch, guard or link run.
  e2e_steps() {
    # shellcheck disable=SC2016 # the script expands its own arguments
    bash -c 'source "$1/tools/check.sh" || exit 2
      cd "$1" && load_pins || exit 2
      RECORDS_DIR="$2"
      sha12="$3"
      shift 3
      for step in "$@"; do run_step "$step" "$step"; done
      check_summary records "$sha12"' e2e-steps "$root" "$records" "${sha:0:12}" "$@" >"$out" 2>&1
    rc=$?
  }
  # e2e_ere <text>: text as an ERE that matches it literally (the step
  # names hold brackets, parentheses and dots).
  e2e_ere() {
    local s="$1" c
    for c in '[' ']' '(' ')' '.' '*'; do s="${s//"$c"/\\"$c"}"; done
    printf '%s' "$s"
  }
  # e2e_report <name> <ok?> <detail>
  e2e_report() {
    if [[ "$2" == 1 ]]; then
      echo "ok   records-mode/$1 ($3)"
    else
      echo "FAIL records-mode/$1: $3; output:"
      sed 's/^/     | /' "$out"
    fi
  }
  local report='+++
date = 2026-11-01
[params]
name = "Records Mode Selftest Name"
name_type = "company"
state = "front"
state_basis = ["No company of this name could be found."]
summary = "A generated record of the records-mode self-test."
evidence = "One generated submission."
first_seen = 2026-10-01
last_seen = 2026-10-02
last_reviewed = 2026-11-01
independent_reports = 1

[params.artifacts]
domains = ["records-mode-selftest[.]example"]
+++
'
  local ok line n

  # e2e-empty: a records repo with no content/ at all, and the canonical
  # workflows at the pin (the identity rule requires every one).
  mkdir -p "$records" && printf '# records\n' >"$records/README.md"
  cp -R "$fx/records-repo/pass-shapes/.github" "$records/"
  sed -i "s/0123456789abcdef0123456789abcdef01234567/$sha/" "$records"/.github/workflows/*.yml
  e2e_run
  ok=0
  [[ $rc -eq 0 ]] && grep -qx "RECORDS LOCAL PASS on ${sha:0:12}, HTML validation and reflow not run (CI only)" "$out" \
    && grep -q '^records checked: 0 ' "$out" && grep -q '^pin checked: ' "$out" \
    && grep -q '^records-repo checked: .* 0 records, 3 workflows (3 identical to the templates)' "$out" && ok=1
  e2e_report e2e-empty "$ok" "exit $rc, records checked: 0, 3 workflows identical to the templates, RECORDS LOCAL PASS on ${sha:0:12}"

  # e2e: one record, the canonical workflows at the pin, the policy. The
  # policy retires a slug made up here (no file of the copy holds it), the
  # canary of no-records-copy below.
  local canary="records-mode-retired-$RANDOM$RANDOM"
  rm -rf "$records" && mkdir -p "$records/content/reports" "$records/content/campaigns" "$records/schema"
  cp -R "$fx/records-repo/pass-shapes/.github" "$records/"
  sed -i "s/0123456789abcdef0123456789abcdef01234567/$sha/" "$records"/.github/workflows/*.yml
  printf 'worktrees/\n' >"$records/.gitignore"
  printf '# records\n' >"$records/README.md"
  printf '{"retired_slugs": ["%s"]}\n' "$canary" >"$records/schema/record-policy.json"
  cp "$fx/records/pass-fixture-site/content/reports/_index.md" "$records/content/reports/"
  cp "$fx/records/pass-fixture-site/content/campaigns/_index.md" "$records/content/campaigns/"
  printf '%s' "$report" >"$records/content/reports/records-mode-selftest-name.md"
  e2e_run
  ok=0
  [[ $rc -eq 0 ]] && grep -qx "RECORDS LOCAL PASS on ${sha:0:12}, HTML validation and reflow not run (CI only)" "$out" \
    && grep -q '^records checked: 1 (reports 1, campaigns 0)' "$out" \
    && grep -q '^records-repo checked: .* 1 records, 3 workflows (3 identical to the templates)' "$out" \
    && grep -q '^render checked: 1 records' "$out" && [[ -f "$root/public/reports/records-mode-selftest-name/index.html" ]] && ok=1
  e2e_report e2e "$ok" "exit $rc, 1 record built and checked, 3 workflows identical to the templates, RECORDS LOCAL PASS"

  # no-records-copy (fix round 2 of interviewscam-site#12): a passing run
  # leaves no copy of the records repo where an artifact upload could take
  # it. .records-site/ is gone, the cleanup step passed, no file under
  # public/ or tools/ (the two upload paths) equals a file of the records
  # repo, and none holds the retired slug of its policy.
  ok=0
  [[ $rc -eq 0 && ! -e "$root/.records-site" && ! -L "$root/.records-site" ]] \
    && grep -qE '^  records cleanup \(\.records-site/ removed\) +PASS$' "$out" \
    && ! grep -rqF -- "$canary" "$root/public" "$root/tools" \
    && [[ -z "$(comm -12 \
      <(find "$records" -path "$records/.git" -prune -o -type f -exec sha256sum {} + | cut -d' ' -f1 | sort -u) \
      <(find "$root/public" "$root/tools" -type f -exec sha256sum {} + | cut -d' ' -f1 | sort -u))" ]] \
    && ok=1
  e2e_report no-records-copy "$ok" "exit $rc, no .records-site/, no records file or retired slug under public/ or tools/"

  # not-run-lines: every machinery step prints the records-mode NOT RUN line
  # and records it, and every content step ran.
  ok=1
  for line in shellcheck "instruction files (sizes, map)" "worker (intake Worker and deploy tool)" \
      "tokens (contrast, colour literals)" "literals (fixed copy only from data/labels.toml)" \
      "fixture build" "site (fixture build)" "render (fixture build)" "links (fixture build, offline)" \
      selftest; do
    grep -qE "^  $(e2e_ere "$line") +NOT RUN \(records mode\)\$" "$out" || ok=0
  done
  n="$(grep -c "^NOT RUN (records mode): machinery only, held by the pinned commit's green check\$" "$out")"
  [[ "$n" == 10 ]] || ok=0
  for line in "pin (green check on public main)" fetch-tools "guard (repo rules)" \
      "records repo (layout, workflows)" "records assembly" "records (schema, defang)" build \
      "site (third-party, CSP, defang)" "render (D6, D7, D10, structured data)" "links (offline, internal)" \
      "records cleanup (.records-site/ removed)"; do
    grep -qE "^  $(e2e_ere "$line") +PASS\$" "$out" || ok=0
  done
  e2e_report not-run-lines "$ok" "10 machinery steps NOT RUN (records mode), 10 content steps and the cleanup PASS"

  # assembly: .records-site/ against its sources, per input class (the
  # assembly step alone: the whole run removes .records-site/ at its end).
  e2e_steps step_records_assembly
  ok=1
  [[ $rc -eq 0 ]] || ok=0
  diff -r "$root/.records-site/content/reports" "$records/content/reports" >/dev/null || ok=0
  diff -r "$root/.records-site/content/campaigns" "$records/content/campaigns" >/dev/null || ok=0
  for line in "$root"/content/*.md; do
    cmp -s "$line" "$root/.records-site/content/${line##*/}" || ok=0
  done
  [[ "$(find "$root/.records-site/content" -maxdepth 1 -type f | wc -l)" == \
     "$(find "$root/content" -maxdepth 1 -type f -name '*.md' | wc -l)" ]] || ok=0
  diff -r -x record-policy.json "$root/.records-site/schema" "$root/schema" >/dev/null || ok=0
  cmp -s "$root/.records-site/schema/record-policy.json" "$records/schema/record-policy.json" || ok=0
  for line in "${FIXTURE_COPY[@]}"; do
    if [[ -e "$root/$line" ]]; then
      diff -r "$root/$line" "$root/.records-site/$line" >/dev/null || ok=0
    fi
  done
  e2e_report assembly "$ok" "the record sections, the static pages, schema/ with the records repo's policy and FIXTURE_COPY match their sources"

  # fixture-leak: a record with a fixture record's slug and name.
  printf '%s' "${report//Records Mode Selftest Name/Example Abused Company}" \
    >"$records/content/reports/example-abused-company.md"
  rm -f "$records/content/reports/records-mode-selftest-name.md"
  e2e_steps step_records_assembly step_records_build step_records_render
  ok=0
  [[ $rc -ne 0 ]] && grep -q 'shares its slug and name with the fixture record' "$out" \
    && grep -qE '^  step_records_render +FAIL$' "$out" && ok=1
  e2e_report fixture-leak "$ok" "exit $rc, render FAIL: a fixture record's slug and name"
  rm -f "$records/content/reports/example-abused-company.md"

  # policy-overlay: the records repo's policy retires its own record's slug.
  printf '%s' "$report" >"$records/content/reports/records-mode-selftest-name.md"
  printf '{"retired_slugs": ["records-mode-selftest-name"]}\n' >"$records/schema/record-policy.json"
  e2e_steps step_records_assembly step_records_records
  ok=0
  [[ $rc -ne 0 ]] && grep -q "slug 'records-mode-selftest-name' is retired" "$out" \
    && grep -qE '^  step_records_records +FAIL$' "$out" && ok=1
  e2e_report policy-overlay "$ok" "exit $rc, records FAIL on R4 with the records repo's retired slug"

  # cleanup-after-failure (review round 3 of interviewscam-site#12): the
  # whole run with the same retired slug, so a content step fails after
  # the assembly built .records-site/. The run fails, and the cleanup step
  # still removes .records-site/ (a cleanup that ran only after an all-pass
  # run would leave it).
  rm -rf "$root/.records-site"
  e2e_run
  ok=0
  [[ $rc -ne 0 && ! -e "$root/.records-site" && ! -L "$root/.records-site" ]] \
    && grep -qE '^  records assembly +PASS$' "$out" \
    && grep -qE '^  records \(schema, defang\) +FAIL$' "$out" \
    && grep -qE '^  records cleanup \(\.records-site/ removed\) +PASS$' "$out" && ok=1
  e2e_report cleanup-after-failure "$ok" "exit $rc, records FAIL after the assembly, cleanup PASS, no .records-site/"

  # assembly-only-sections: what the records repo may not ship (a template,
  # a static page, a schema, config) never reaches .records-site/, even when
  # git lists it: the assembly copies only the record sections and the
  # policy (the records-repo step reports the files themselves).
  printf '{"retired_slugs": []}\n' >"$records/schema/record-policy.json"
  mkdir -p "$records/layouts/_partials"
  printf '<p>injected</p>\n' >"$records/layouts/_partials/injected.html"
  printf '+++\ntitle = "Injected"\n+++\n' >"$records/content/injected.md"
  printf '{}\n' >"$records/schema/report.schema.json"
  printf 'title = "Injected"\n' >"$records/hugo.toml"
  e2e_steps step_records_assembly
  ok=0
  [[ $rc -eq 0 && ! -e "$root/.records-site/layouts/_partials/injected.html" \
      && ! -e "$root/.records-site/content/injected.md" ]] \
    && cmp -s "$root/.records-site/schema/report.schema.json" "$root/schema/report.schema.json" \
    && cmp -s "$root/.records-site/hugo.toml" "$root/hugo.toml" && ok=1
  e2e_report assembly-only-sections "$ok" "exit $rc, no template, page, schema or config of the records repo in .records-site/"

  # assembly-only-records: in a record section the assembly takes only
  # records (content/<section>/<name>.md, no dot file), and anything else
  # git lists there fails the step before it copies a file, even with the
  # records-repo step left out (a Hugo content adapter, _content.gotmpl,
  # would run template code in the build). One case per branch and section.
  rm -rf "$records/layouts" "$records/content/injected.md" "$records/schema/report.schema.json" \
    "$records/hugo.toml"
  for line in reports/_content.gotmpl campaigns/_content.gotmpl reports/x.html \
      reports/sub/x.md reports/.draft.md; do
    mkdir -p "$(dirname "$records/content/$line")"
    printf '{{ $.AddPage (dict "path" "injected" "title" "Injected" "kind" "page") }}\n' \
      >"$records/content/$line"
    e2e_steps step_records_assembly
    ok=0
    [[ $rc -ne 0 && ! -e "$root/.records-site" ]] \
      && grep -qF "records assembly: content/$line is not a record" "$out" && ok=1
    e2e_report "assembly-only-records $line" "$ok" "exit $rc, refused before any copy"
    rm -f "$records/content/$line"
    rmdir "$records/content/reports/sub" 2>/dev/null
  done

  # records-repo-fail-closed: when the records-repo step fails, nothing of
  # the records repo is copied, built or checked. The eight content steps
  # print NOT RUN (records repo failed), and .records-site/ and public/ (a
  # stale one included) are gone.
  printf '{{ $.AddPage (dict "path" "injected" "title" "Injected" "kind" "page") }}\n' \
    >"$records/content/reports/_content.gotmpl"
  mkdir -p "$root/public" && printf 'stale\n' >"$root/public/stale.html"
  e2e_run
  ok=0
  n="$(grep -cE '^  .* +NOT RUN \(records repo failed\)$' "$out")"
  [[ $rc -ne 0 && "$n" == 8 && ! -e "$root/.records-site" && ! -e "$root/public" ]] \
    && grep -qE '^  records repo \(layout, workflows\) +FAIL$' "$out" \
    && grep -qE '^  records assembly +NOT RUN \(records repo failed\)$' "$out" \
    && ! grep -q '^records assembly: ' "$out" && ok=1
  e2e_report records-repo-fail-closed "$ok" "exit $rc, $n content steps NOT RUN (records repo failed), no .records-site/ or public/"
  rm -f "$records/content/reports/_content.gotmpl"

  kill "$stub_pid" 2>/dev/null
  wait "$stub_pid" 2>/dev/null
  rm -rf "$tmp"
}

# The suite selection (Replikanti/interviewscam#40, ADR-0008 part 4). A
# suite is the first path segment of the rows a block prints: the token
# after "ok   " or "FAIL " up to a slash, a space or a colon (render,
# render-report, wiring, site-intake-expect). SELFTEST_ONLY holds the names
# given to --only; empty runs every suite, exactly as without the flag.
SELFTEST_ONLY=()
SELFTEST_USAGE='usage: bash tools/selftest.sh [--only SUITE[,SUITE...]]'

# selftest_parse_args <args...>: --only SUITE[,SUITE...], at most once, into
# SELFTEST_ONLY. A name is ^[a-z0-9][a-z0-9-]*$, matched against the
# characters written out, not a range, so no locale lets a look-alike or a
# zero-width character through; the whole list is matched before it is
# split, so a newline cannot end the split early. On a missing value, an
# empty list or name, a duplicate, a bad name, any other argument or a
# second --only it prints the problem and the usage line and returns 2.
# fetch_row <row> <problem> <ok note>: one row of the fetch suite; the
# output in $out goes under a FAIL row.
fetch_row() {
  if [[ -z "$2" ]]; then
    echo "ok   fetch/$1 ($3)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL fetch/$1: $2; output:"
    sed 's/^/     | /' "$out"
    n_failed=$((n_failed + 1))
  fi
}

# fetch_retry_problem <folder of ADR-0002>: why FETCH_RETRY_ARGS and the
# Numbers row "Download retry options" do not match, or nothing. The ADR may
# be several files (ADR-0012), and the rows whose first cell names the
# options are counted over all of them, whatever value they give.
fetch_retry_problem() {
  local rows options
  # shellcheck disable=SC2016 # the backticks are the ADR's Markdown
  rows="$(cat "$1"/0002-*.md | grep -ciE '^[[:space:]]*\|[^|]*(download retry options|`FETCH_RETRY_ARGS`)')"
  # shellcheck disable=SC2016 # the same
  options="$(sed -n 's/^| Download retry options `\([^`]*\)` .*/\1/p' "$1"/0002-*.md)"
  if [[ "$rows" -gt 1 ]]; then
    echo "$rows rows of the ADR-0002 Numbers table name the download retry options, expected 1"
  elif [[ -z "$options" ]]; then
    echo "no row 'Download retry options' with the options in backticks in the ADR-0002 Numbers table"
  elif [[ "${FETCH_RETRY_ARGS[*]}" != "$options" ]]; then
    echo "FETCH_RETRY_ARGS '${FETCH_RETRY_ARGS[*]}' differs from the ADR-0002 Numbers row '$options'"
  fi
}

# fetch_rows (Replikanti/interviewscam#41, ADR-0002 part 8): the downloads
# and the Nu Html Checker pull of tools/fetch-tools.sh, offline. The
# behaviour rows come before the values row, so a changed schedule fails a
# behaviour row first.
#   curl-arguments: a curl stub first on PATH records its arguments and
#     writes a known body after --output; fetch_verified must call it once
#     with exactly -q first, the fixed options, FETCH_RETRY_ARGS,
#     --proto =https --tlsv1.2 and the .part file, pass the SHA-256 and
#     leave the archive and no .part.
#   cache-verified: a cached archive is checked against the pin without a
#     download, the right one passes and a wrong one is deleted with the
#     three mismatch lines (the SHA-256 path is unchanged by #41).
#   gave-up-without-file: curl exits 0 and (a) writes nothing (what a
#     Retry-After past the retry window does), with a stale .part of an
#     earlier run there, or (b) leaves an empty .part (an attempt cut off
#     mid-body, truncated, then such a Retry-After): fetch_verified fails
#     closed, names the missing or empty file, and promotes nothing.
#   vnu-present: a docker stub; an image present by digest is not pulled,
#     an absent one is pulled once, a failed pull is FAIL as before; (a)
#     and (b) inspect exactly the pinned digest reference.
#   retry-schedule: the real curl with FETCH_RETRY_ARGS against a loopback
#     server that answers 504, 404, an empty reply, 504 and then 200: the
#     file holds the 200 body, 5 requests, every gap 2.5 s or more (the
#     fixed 3 s delay; curl's own backoff starts at 1 s).
#   retry-after-bound: the real curl against a 503 with Retry-After 3600:
#     one request, done within 10 s, no file (curl refuses a wait past
#     --retry-max-time; without it curl waits the hour).
#   retry-values: FETCH_RETRY_ARGS equals the ADR-0002 Numbers row
#     "Download retry options", so a value never changes without its
#     derivation; retry-values-second-row/<form>: a second row fails.
fetch_rows() {
  local fx body sha archive problem calls url rc
  fx="$(mktemp -d)" || { echo "FAIL fetch/setup: mktemp failed"; n_failed=$((n_failed + 1)); return; }
  mkdir -p "$fx/bin" "$fx/tools"
  url='https://example.invalid/hugo.tar.gz'
  body='fixture archive body'
  printf '%s\n' "$body" >"$fx/body"
  sha="$(sha256sum "$fx/body" | cut -d' ' -f1)"
  archive="$fx/tools/cache/$sha-hugo.tar.gz"
  # The curl stub: one --call-- line and then its arguments, one per line;
  # with $fx/write present it writes the body to the path after --output,
  # with $fx/empty present an empty file there. It finds $fx from its own
  # path.
  cat >"$fx/bin/curl" <<'STUB'
#!/bin/sh
fx="${0%/bin/curl}"
printf '%s\n' --call-- "$@" >>"$fx/calls"
prev=""
dest=""
for a in "$@"; do
  [ "$prev" = --output ] && dest="$a"
  prev="$a"
done
[ -f "$fx/write" ] && [ -n "$dest" ] && cp "$fx/body" "$dest"
[ -f "$fx/empty" ] && [ -n "$dest" ] && : >"$dest"
exit 0
STUB
  chmod +x "$fx/bin/curl"

  # fetch/curl-arguments
  rm -rf "$fx/tools" "$fx/calls"
  : >"$fx/write"
  TOOLS_DIR="$fx/tools" PATH="$fx/bin:$PATH" \
    fetch_verified hugo 0.0 "$url" "$sha" >"$out" 2>&1
  rc=$?
  printf '%s\n' --call-- -q --fail --silent --show-error --location "${FETCH_RETRY_ARGS[@]}" \
    --proto =https --tlsv1.2 --output "$archive.part" "$url" >"$fx/expected"
  problem=""
  if [[ $rc -ne 0 ]]; then
    problem="expected exit 0, got $rc"
  elif ! cmp -s "$fx/expected" "$fx/calls"; then
    problem="curl was not called exactly once with the expected arguments (expected: $(tr '\n' ' ' <"$fx/expected"); got: $(tr '\n' ' ' <"$fx/calls" 2>/dev/null))"
  elif ! grep -qxF 'fetch-tools: hugo 0.0 SHA-256 OK' "$out"; then
    problem="no 'SHA-256 OK' line"
  elif [[ ! -f "$archive" || -e "$archive.part" ]]; then
    problem="the archive is missing or the .part file is left"
  fi
  fetch_row curl-arguments "$problem" "one call, -q first, the schedule, --proto =https"
  rm -f "$fx/write"

  # fetch/cache-verified: (a) the right archive cached, (b) a wrong one.
  rm -rf "$fx/tools" "$fx/calls"
  mkdir -p "$fx/tools/cache"
  cp "$fx/body" "$archive"
  TOOLS_DIR="$fx/tools" PATH="$fx/bin:$PATH" \
    fetch_verified hugo 0.0 "$url" "$sha" >"$out" 2>&1
  rc=$?
  problem=""
  if [[ $rc -ne 0 ]]; then
    problem="(a) the right cached archive: expected exit 0, got $rc"
  elif [[ -e "$fx/calls" ]]; then
    problem="(a) the right cached archive was downloaded again"
  elif ! grep -qxF 'fetch-tools: hugo 0.0 SHA-256 OK' "$out"; then
    problem="(a) no 'SHA-256 OK' line"
  fi
  if [[ -z "$problem" ]]; then
    printf 'another body\n' >"$archive"
    TOOLS_DIR="$fx/tools" PATH="$fx/bin:$PATH" \
      fetch_verified hugo 0.0 "$url" "$sha" >"$out" 2>&1
    rc=$?
    if [[ $rc -ne 1 ]]; then
      problem="(b) a wrong cached archive: expected exit 1, got $rc"
    elif [[ -e "$fx/calls" ]]; then
      problem="(b) a wrong cached archive started a download"
    elif ! grep -qxF "fetch-tools: SHA-256 MISMATCH for $archive" "$out" \
        || ! grep -qE "^fetch-tools: expected $sha, got [0-9a-f]{64}\$" "$out" \
        || ! grep -qxF 'fetch-tools: deleted the download; the pin in tools/pins.env is authoritative' "$out"; then
      problem="(b) the three mismatch lines are not all there"
    elif [[ -e "$archive" ]]; then
      problem="(b) the wrong archive was not deleted"
    fi
  fi
  fetch_row cache-verified "$problem" "right: verified, no download; wrong: deleted, three lines"

  # fetch/gave-up-without-file: curl exits 0 (a) without a file, a stale
  # .part with other bytes there, (b) with an empty .part.
  local gave_case
  problem=""
  for gave_case in a b; do
    rm -rf "$fx/tools" "$fx/calls"
    mkdir -p "$fx/tools/cache"
    printf 'stale bytes of an earlier run\n' >"$archive.part"
    [[ $gave_case == b ]] && : >"$fx/empty"
    TOOLS_DIR="$fx/tools" PATH="$fx/bin:$PATH" \
      fetch_verified hugo 0.0 "$url" "$sha" >"$out" 2>&1
    rc=$?
    rm -f "$fx/empty"
    if [[ $rc -ne 1 ]]; then
      problem="($gave_case) expected exit 1, got $rc"
    elif ! grep -qxF 'fetch-tools: FAIL: hugo 0.0: curl ended without a file or with an empty one (a Retry-After past the retry window ends curl with exit 0)' "$out"; then
      problem="($gave_case) no 'curl ended without a file or with an empty one' line"
    elif [[ -e "$archive" ]]; then
      problem="($gave_case) an archive was promoted"
    elif [[ $gave_case == a && -e "$archive.part" ]]; then
      problem="(a) the stale .part file is left"
    fi
    [[ -n "$problem" ]] && break
  done
  fetch_row gave-up-without-file "$problem" "missing or empty file: exit 1, the stale .part removed, nothing promoted"

  # fetch/vnu-present: a docker stub that records its calls and answers
  # image inspect and pull with the codes in $fx/inspect and $fx/pull.
  cat >"$fx/bin/docker" <<'STUB'
#!/bin/sh
fx="${0%/bin/docker}"
printf '%s\n' "$*" >>"$fx/docker-calls"
case "$1" in
  image) exit "$(cat "$fx/inspect")" ;;
  pull) exit "$(cat "$fx/pull")" ;;
esac
exit 3
STUB
  chmod +x "$fx/bin/docker"
  local vnu_case vnu_image='ghcr.io/validator/validator@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'
  problem=""
  for vnu_case in a b c; do
    rm -f "$fx/docker-calls"
    case "$vnu_case" in
      a) echo 0 >"$fx/inspect"; echo 0 >"$fx/pull" ;;
      b) echo 1 >"$fx/inspect"; echo 0 >"$fx/pull" ;;
      c) echo 1 >"$fx/inspect"; echo 1 >"$fx/pull" ;;
    esac
    GITHUB_ACTIONS=true VNU_IMAGE="$vnu_image" PATH="$fx/bin:$PATH" \
      fetch_vnu >"$out" 2>&1
    rc=$?
    calls="$(grep -c '^pull ' "$fx/docker-calls" 2>/dev/null)"
    case "$vnu_case" in
      a)
        if [[ $rc -ne 0 ]]; then
          problem="(a) present: expected exit 0, got $rc"
        elif [[ "${calls:-0}" != 0 ]]; then
          problem="(a) an image present by digest was pulled"
        elif [[ "$(cat "$fx/docker-calls" 2>/dev/null)" != "image inspect $vnu_image" ]]; then
          problem="(a) present: docker was not called exactly once as 'image inspect' of the pinned digest reference"
        elif ! grep -qxF 'fetch-tools: Nu Html Checker image already present by digest' "$out"; then
          problem="(a) no 'already present by digest' line"
        fi
        ;;
      b)
        if [[ $rc -ne 0 ]]; then
          problem="(b) absent: expected exit 0, got $rc"
        elif [[ "$(grep '^pull ' "$fx/docker-calls" 2>/dev/null)" != "pull --quiet $vnu_image" ]]; then
          problem="(b) an absent image was not pulled exactly once by digest"
        elif ! grep -qxF "image inspect $vnu_image" "$fx/docker-calls"; then
          problem="(b) absent: the pinned digest reference was not the one inspected"
        fi
        ;;
      c)
        if [[ $rc -ne 1 ]]; then
          problem="(c) failed pull: expected exit 1, got $rc"
        elif ! grep -qxF 'fetch-tools: FAIL: could not pull the pinned Nu Html Checker image' "$out" \
            || ! grep -qxF "fetch-tools: $vnu_image" "$out" \
            || ! grep -qF 'see the digest-loss fallback in ADR-0002 part 1' "$out"; then
          problem="(c) the three FAIL lines are not all there"
        fi
        ;;
    esac
    [[ -n "$problem" ]] && break
  done
  fetch_row vnu-present "$problem" "present: no pull; absent: one pull; failed pull: FAIL"

  # fetch/retry-schedule and fetch/retry-after-bound: the real curl against
  # a loopback server, through the same driver. --noproxy: a proxy setting
  # of the host must not catch the loopback address.
  local driver="$fx/driver.py"
  cat >"$driver" <<'PY'
import http.server
import os
import subprocess
import sys
import threading
import time

mode, work, *retry_args = sys.argv[1:]
BODY = b"the archive after the outage\n"
if mode == "schedule":
    plan = [504, 404, "empty", 504, 200]
else:
    plan = [503, 200]
arrivals = []


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        arrivals.append(time.monotonic())
        step = plan[min(len(arrivals), len(plan)) - 1]
        if step == "empty":
            self.close_connection = True
            return
        payload = BODY if step == 200 else b"outage\n"
        self.send_response(step)
        if step == 503:
            self.send_header("Retry-After", "3600")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
target = os.path.join(work, "out")
command = ["curl", "-q", "--noproxy", "*", "--fail", "--silent", "--show-error",
           "--location", *retry_args, "--output", target,
           f"http://127.0.0.1:{server.server_address[1]}/x"]
start = time.monotonic()
try:
    rc = subprocess.run(command, timeout=60 if mode == "schedule" else 30).returncode
except subprocess.TimeoutExpired:
    rc = "timeout"
took = time.monotonic() - start
server.shutdown()
print(f"exit: {rc}")
print(f"took: {took:.2f}")
print(f"requests: {len(arrivals)}")
gaps = [b - a for a, b in zip(arrivals, arrivals[1:])]
print("gaps: " + " ".join(f"{g:.2f}" for g in gaps))
print(f"min gap: {min(gaps):.2f}" if gaps else "min gap: none")
if os.path.exists(target):
    with open(target, "rb") as f:
        print("file: body" if f.read() == BODY else "file: other")
else:
    print("file: none")
PY
  rm -f "$fx/out"
  python3 -I -B "$driver" schedule "$fx" "${FETCH_RETRY_ARGS[@]}" >"$out" 2>&1
  problem=""
  if ! grep -qxF 'exit: 0' "$out"; then
    problem="curl did not succeed after the outage"
  elif ! grep -qxF 'file: body' "$out"; then
    problem="the file does not hold the 200 body"
  elif ! grep -qxF 'requests: 5' "$out"; then
    problem="expected 5 requests"
  elif ! awk '$1 == "min" && $2 == "gap:" && $3 >= 2.5 { ok = 1 } END { exit !ok }' "$out"; then
    problem="a gap between attempts was below 2.5 s (not the fixed delay)"
  fi
  fetch_row retry-schedule "$problem" "504, 404, empty reply, 504, 200: 5 requests, gaps $(awk '$1 == "gaps:" { $1 = ""; print substr($0, 2) }' "$out") s"

  rm -f "$fx/out"
  python3 -I -B "$driver" retry-after "$fx" "${FETCH_RETRY_ARGS[@]}" >"$out" 2>&1
  problem=""
  if ! grep -qxF 'requests: 1' "$out"; then
    problem="expected 1 request (curl must not wait out a Retry-After past --retry-max-time)"
  elif ! awk '$1 == "took:" && $2 <= 10 { ok = 1 } END { exit !ok }' "$out" \
      || grep -qxF 'exit: timeout' "$out"; then
    problem="curl did not end within 10 s"
  elif ! grep -qxF 'file: none' "$out"; then
    problem="curl left an output file"
  fi
  fetch_row retry-after-bound "$problem" "Retry-After 3600: 1 request, $(awk '$1 == "took:" { print $2 }' "$out") s, $(awk '$1 == "exit:" { print $2 }' "$out" | sed 's/^/exit /')"

  # fetch/retry-values: the ADR-0002 Numbers row holds the options, and no
  # other row names them (fetch_retry_problem).
  problem="$(fetch_retry_problem "$SELFTEST_ROOT/docs/adr")"
  printf 'problem: %s\n' "$problem" >"$out"
  fetch_row retry-values "$problem" "${FETCH_RETRY_ARGS[*]}"
  # fetch/retry-values-second-row/<form>: one more file of the ADR with a
  # second row, in words the options pattern does not read, or written as
  # Markdown allows it too (indented, no space after the pipe). The file is
  # no Numbers file, so a reader that takes only those misses its row.
  mkdir "$fx/adr"
  cp "$SELFTEST_ROOT"/docs/adr/0002-*.md "$fx/adr/"
  local form want="2 rows of the ADR-0002 Numbers table name the download retry options, expected 1"
  # shellcheck disable=SC2016 # the backticks are Markdown
  for form in 'title=| Download retry options, 5 tries' 'lower-case=| The download retry options' \
      'constant=| `FETCH_RETRY_ARGS` 5 tries' 'no-space=|Download retry options' \
      'indented=   | Download retry options'; do
    printf '%s | second | none |\n' "${form#*=}" >"$fx/adr/0002-x.md"
    problem="$(fetch_retry_problem "$fx/adr")"
    printf 'problem: %s\n' "$problem" >"$out"
    [[ "$problem" == "$want" ]] && problem="" || problem="expected '$want'"
    fetch_row "retry-values-second-row/${form%%=*}" "$problem" "failed as expected: $want"
  done
  rm -rf "$fx"
}

selftest_parse_args() {
  local seen="" problem="" item known
  local -a items
  SELFTEST_ONLY=()
  while [[ $# -gt 0 && -z "$problem" ]]; do
    if [[ "$1" != --only ]]; then
      problem="unknown argument '$1'"
    elif [[ -n "$seen" ]]; then
      problem="--only given twice"
    elif [[ $# -lt 2 ]]; then
      problem="--only needs a value"
    elif [[ -z "$2" || "$2" == ,* || "$2" == *, || "$2" == *,,* ]]; then
      problem="--only '$2' holds an empty name"
    elif [[ "$2" == *[!abcdefghijklmnopqrstuvwxyz0123456789,-]* ]]; then
      problem="--only '$2' holds a character outside a-z, 0-9 and -"
    else
      seen=1
      IFS=, read -ra items <<<"$2"
      shift 2
      for item in "${items[@]}"; do
        if [[ "$item" != [abcdefghijklmnopqrstuvwxyz0123456789]* ]]; then
          problem="--only: '$item' does not start with a-z or 0-9"
        fi
        for known in "${SELFTEST_ONLY[@]}"; do
          [[ "$known" == "$item" ]] && problem="--only names '$item' twice"
        done
        [[ -n "$problem" ]] && break
        SELFTEST_ONLY+=("$item")
      done
    fi
  done
  if [[ -n "$problem" ]]; then
    echo "selftest: $problem" >&2
    echo "$SELFTEST_USAGE" >&2
    return 2
  fi
}

# The run's temp directory ($out, and under --only the log and the FIFO to
# tee) and the tee job, in globals, so the signal trap reads them when it
# runs: a block's own local named out cannot shadow them, and a trap set
# before the directory exists still finds it.
SELFTEST_TMP_DIR=""
SELFTEST_TEE_FD=""
SELFTEST_TEE_PID=""

# selftest_on_signal <signal>: the trap for HUP, INT, TERM and PIPE. It
# stops tee with SIGKILL and waits for it, so tee cannot write the log
# after the removal (it is killed, not waited out: the trap can run inside
# a block whose redirections hold saved copies of the FIFO descriptor, so
# closing the shell's own copy gives tee no end of input; and SIGKILL,
# because a run started with SIGTERM ignored hands that to tee too),
# removes the temp directory, and then raises the same
# signal again with its default action, so the shell dies of it and a
# calling script sees a death by signal (bash then stops on SIGINT as it
# did before the trap, instead of reading an ordinary exit 130 and going
# on). The RETURN trap of selftest_main covers every normal return;
# nothing covers SIGKILL.
selftest_on_signal() {
  local sig="$1"
  if [[ -n "$SELFTEST_TEE_PID" ]]; then
    kill -KILL "$SELFTEST_TEE_PID" 2>/dev/null
    wait "$SELFTEST_TEE_PID" 2>/dev/null
  fi
  [[ -n "$SELFTEST_TMP_DIR" ]] && rm -rf "$SELFTEST_TMP_DIR"
  trap - "$sig"
  kill -s "$sig" "$$"
}

# selftest_wants <suite>...: true when no --only is given or it names one
# of the suites.
selftest_wants() {
  local suite want
  [[ ${#SELFTEST_ONLY[@]} -eq 0 ]] && return 0
  for want in "$@"; do
    for suite in "${SELFTEST_ONLY[@]}"; do
      [[ "$suite" == "$want" ]] && return 0
    done
  done
  return 1
}

# st_alive <pid>: true while the process runs. A zombie counts as gone:
# under a child subreaper (tools/mutate.py sets PR_SET_CHILD_SUBREAPER on
# its shard) a killed orphan stays a zombie until the runner reaps it, and
# `kill -0` still succeeds on it. The state is the field after the last
# `) ` of /proc/<pid>/stat (the command name may hold spaces and parens);
# without /proc (not Linux) it is `kill -0` alone. Exported where a row
# starts a `bash -c` that asks it.
st_alive() {
  local st
  kill -0 "$1" 2>/dev/null || return 1
  if [[ -r "/proc/$1/stat" ]]; then
    { st="$(<"/proc/$1/stat")"; } 2>/dev/null || return 1
    st="${st##*) }"
    if [[ "${st%% *}" == [ZXx] ]]; then
      return 1
    fi
  fi
  return 0
}

# selftest_suite <suite> <other>...: the suite a block names in a line it
# prints outside its runner's rows (the runner did not finish): <suite>
# without --only or when it is selected, else the first selected <other>,
# else <suite>. So a full run prints the line as before, and under --only
# it belongs to a selected suite instead of failing the selection check.
selftest_suite() {
  local suite
  for suite in "$@"; do
    if selftest_wants "$suite"; then
      printf '%s' "$suite"
      return
    fi
  done
  printf '%s' "$1"
}

# selftest_rows <runner output> [details]: print the ok and FAIL rows whose
# suite is selected (every row without --only), with the "     | " detail
# lines after a printed row when details is given, and add them to n_passed
# and n_failed. Without --only it prints exactly what
# sed -n '/^ok   \|^FAIL /p' (plus '/^     | /p' with details) prints. For
# the runners whose rows belong to two suites: guard-public and guard-wf,
# pin and pin-extra, render-intake and site-intake.
selftest_rows() {
  local rows
  rows="$(LC_ALL=C awk -v only="${SELFTEST_ONLY[*]}" -v details="${2:-}" '
    BEGIN { n = split(only, names, " "); for (i = 1; i <= n; i++) want[names[i]] = 1 }
    /^(ok   |FAIL )/ {
      suite = substr($0, 6)
      sub(/[\/ :].*/, "", suite)
      keep = (n == 0 || (suite in want))
      if (keep) print
      next
    }
    /^     \| / { if (details != "" && (n == 0 || keep)) print }
  ' "$1")"
  [[ -n "$rows" ]] && printf '%s\n' "$rows"
  n_passed=$((n_passed + $(grep -c '^ok   ' <<<"$rows")))
  n_failed=$((n_failed + $(grep -c '^FAIL ' <<<"$rows")))
}

# selftest_ok_count <file> <suite> <ERE> <n>: true when <suite> is not
# selected, or <file> holds exactly <n> ok rows matching ^ok   <ERE>. The
# "runner did not finish" checks of the two-suite runners use it, so under
# --only a failure that only the partner suite sees is filtered out with
# its row and the selected suite stays green (the mutant reports
# SURVIVED, ADR-0008 part 4); without --only every suite counts, as
# before.
selftest_ok_count() {
  selftest_wants "$2" || return 0
  [[ "$(grep -cE "^ok   $3" "$1")" -eq "$4" ]]
}

# selftest_selection_check <log>: under --only, every ok and FAIL row of
# <log> must belong to a selected suite, and every selected suite must have
# a row. "FAIL:" and "NOT RUN" lines and detail lines are no rows. Prints
# one FAIL selftest-only line per violation and returns 1 on any.
selftest_selection_check() {
  LC_ALL=C awk -v only="${SELFTEST_ONLY[*]}" '
    BEGIN { n = split(only, names, " "); for (i = 1; i <= n; i++) want[names[i]] = 1 }
    /^(ok   |FAIL )/ {
      suite = substr($0, 6)
      sub(/[\/ :].*/, "", suite)
      if (suite in want) {
        rows[suite]++
      } else {
        print "FAIL selftest-only: row outside --only: " $0
        bad = 1
      }
    }
    END {
      for (i = 1; i <= n; i++) {
        if (!(names[i] in rows)) {
          print "FAIL selftest-only: --only " names[i] " ran no rows"
          bad = 1
        }
      }
      exit bad
    }
  ' "$1"
}

# selftest_only_rows (Replikanti/interviewscam#40, ADR-0008 part 4): the
# suite selection. The usage rows run tools/selftest.sh with a bad --only,
# which must exit 2 with the usage line before any tool is fetched; the
# look-alike and zero-width names are written as octal UTF-8 bytes, so the
# case does not depend on the locale. one-suite, two-suites and
# unknown-suite run the real selection end to end on suites whose rows do
# not need CI; the counts come from the fixture directories. The check-*,
# rows-* and suite-* rows run selftest_selection_check, selftest_rows and
# selftest_suite on synthetic runner output.
selftest_only_rows() {
  local so_out so_rc so_bad so_case so_want so_log so_got so_n
  local so_usage='usage: bash tools/selftest.sh [--only SUITE[,SUITE...]]'
  local so_sh="$SELFTEST_ROOT/tools/selftest.sh"
  # so_usage_case <row> <args...>: exit 2, the usage line, no tool fetch.
  so_usage_case() {
    local row="$1"
    shift
    so_out="$(bash "$so_sh" "$@" 2>&1)"
    so_rc=$?
    if [[ $so_rc -eq 2 && $'\n'"$so_out"$'\n' == *$'\n'"$so_usage"$'\n'* \
        && "$so_out" != *fetch-tools:* && "$so_out" != *" passed, "* ]]; then
      return 0
    fi
    so_bad+=" [$*]: exit $so_rc, output '$so_out';"
    return 1
  }
  for so_case in missing-value empty empty-item duplicate uppercase lookalike \
      zero-width newline unknown-flag twice; do
    so_bad=""
    case "$so_case" in
      missing-value) so_usage_case "$so_case" --only ;;
      empty) so_usage_case "$so_case" --only "" ;;
      empty-item)
        so_usage_case "$so_case" --only tokens,,schema
        so_usage_case "$so_case" --only ,tokens
        so_usage_case "$so_case" --only tokens,
        ;;
      duplicate) so_usage_case "$so_case" --only tokens,tokens ;;
      uppercase)
        so_usage_case "$so_case" --only Tokens
        so_usage_case "$so_case" --only tOkens
        ;;
      # schema with its last a as U+0430 CYRILLIC SMALL LETTER A.
      lookalike) so_usage_case "$so_case" --only "schem"$'\320\260' ;;
      # tokens with U+200B ZERO WIDTH SPACE after tok.
      zero-width) so_usage_case "$so_case" --only "tok"$'\342\200\213'"ens" ;;
      # A newline would end the comma split early and drop schema.
      newline) so_usage_case "$so_case" --only $'tokens\nschema' ;;
      unknown-flag)
        so_usage_case "$so_case" --bogus
        so_usage_case "$so_case" --only=tokens
        so_usage_case "$so_case" tokens
        ;;
      twice) so_usage_case "$so_case" --only tokens --only schema ;;
    esac
    if [[ -z "$so_bad" ]]; then
      echo "ok   selftest-only/usage-$so_case (exit 2 with the usage line, no tool fetched)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL selftest-only/usage-$so_case:$so_bad"
      n_failed=$((n_failed + 1))
    fi
  done

  # one-suite and two-suites: exit 0, only rows of the selected suites,
  # one per fixture directory, and the selection's summary line.
  for so_case in tokens tokens,schema; do
    so_out="$(bash "$so_sh" --only "$so_case" 2>&1)"
    so_rc=$?
    so_n=0
    so_bad=""
    for so_want in ${so_case//,/ }; do
      so_n=$((so_n + $(find "$FIXTURES/$so_want" -mindepth 1 -maxdepth 1 -type d | wc -l)))
    done
    so_want="selftest (only $so_case): $so_n passed, 0 failed, html fixtures run: 0 of 0, reflow fixtures run: 0 of 0"
    so_got="$(grep -E '^(ok   |FAIL )' <<<"$so_out" | grep -cvE "^ok   (${so_case//,/|})/")"
    if [[ $so_rc -ne 0 ]]; then
      so_bad="exit $so_rc"
    elif [[ "$so_got" != 0 ]]; then
      so_bad="$so_got rows that are not an ok row of $so_case"
    elif [[ "$(grep -cE '^ok   ' <<<"$so_out")" != "$so_n" ]]; then
      so_bad="$(grep -cE '^ok   ' <<<"$so_out") ok rows, want $so_n"
    elif [[ "$(tail -n 1 <<<"$so_out")" != "$so_want" ]]; then
      so_bad="last line '$(tail -n 1 <<<"$so_out")', want '$so_want'"
    fi
    so_case="${so_case//,/-and-}"
    [[ $so_case == tokens ]] && so_case=one-suite || so_case=two-suites
    if [[ -z "$so_bad" ]]; then
      echo "ok   selftest-only/$so_case ($so_n rows, exit 0)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL selftest-only/$so_case: $so_bad; output:"
      printf '%s\n' "$so_out" | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  done

  # unknown-suite: a name no row carries runs nothing and exits 2.
  so_out="$(bash "$so_sh" --only no-such-suite 2>&1)"
  so_rc=$?
  if [[ $so_rc -eq 2 ]] \
      && grep -qxF 'FAIL selftest-only: --only no-such-suite ran no rows' <<<"$so_out" \
      && ! grep -qE '^(ok   |FAIL [^s])' <<<"$so_out"; then
    echo "ok   selftest-only/unknown-suite (exit 2: --only no-such-suite ran no rows)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/unknown-suite: exit $so_rc; output:"
    printf '%s\n' "$so_out" | sed 's/^/     | /'
    n_failed=$((n_failed + 1))
  fi

  # so_with <suites> <command...>: run the command with SELFTEST_ONLY set
  # to the comma-separated suites (none: empty) and its own counters.
  so_with() {
    local n_passed=0 n_failed=0
    local -a SELFTEST_ONLY
    IFS=, read -ra SELFTEST_ONLY <<<"$1"
    shift
    "$@"
  }

  # The check on synthetic logs: <row> <suites> <want rc> <want output>
  # <log lines...>.
  so_log="$(mktemp)"
  so_check_case() {
    local row="$1" suites="$2" want_rc="$3" want="$4" got rc
    shift 4
    printf '%s\n' "$@" >"$so_log"
    got="$(so_with "$suites" selftest_selection_check "$so_log" 2>&1)"
    rc=$?
    if [[ $rc -eq $want_rc && "$got" == "$want" ]]; then
      echo "ok   selftest-only/$row (exit $rc)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL selftest-only/$row: exit $rc, want $want_rc; got:"
      printf '%s\n' "$got" | sed 's/^/     | /'
      echo "     | want:"
      printf '%s\n' "$want" | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  }
  so_check_case check-outside tokens 1 \
    $'FAIL selftest-only: row outside --only: ok   render/pass-b\nFAIL selftest-only: row outside --only: FAIL render/fail-c: expected a failure' \
    'ok   tokens/pass-a' 'ok   render/pass-b' 'FAIL render/fail-c: expected a failure'
  so_check_case check-no-rows tokens,schema 1 \
    'FAIL selftest-only: --only schema ran no rows' \
    'ok   tokens/pass-a' 'FAIL tokens/fail-b: failed'
  so_check_case check-global-lines tokens 0 '' \
    'ok   tokens/pass-a' 'FAIL: only 1 of 2 html fixtures ran in CI' 'FAIL: no html fixtures found' \
    'NOT RUN html/pass-x (CI only)' 'NOT RUN: HTML validation was NOT run locally.' \
    '     | ok   render/pass-b' '     | FAIL render/fail-c: x' 'selftest: 1 passed'
  so_check_case check-prefix-boundary render 1 \
    $'FAIL selftest-only: row outside --only: ok   render-report/x (y)\nFAIL selftest-only: row outside --only: FAIL render-search-count: 1 of 4\nFAIL selftest-only: row outside --only: ok   renderx' \
    'ok   render/pass-a' 'ok   render-report/x (y)' 'FAIL render-search-count: 1 of 4' \
    'ok   renderx' 'FAIL render: the runner did not finish' 'ok   render (z)'
  so_check_case check-prefix-boundary-longer render-report,site-intake-expect,site-built-pins-missing-stem 1 \
    $'FAIL selftest-only: row outside --only: ok   render/pass-a\nFAIL selftest-only: row outside --only: ok   site-intake/x' \
    'ok   render/pass-a' 'ok   render-report/x' 'ok   site-intake-expect (a wrong expect)' \
    'FAIL site-built-pins-missing-stem: x' 'ok   site-intake/x'

  # rows-*: selftest_rows prints and counts the rows of the selected suites
  # (with their detail lines when asked), and every line as the sed it
  # replaces when nothing is selected.
  so_rows_counts() {
    selftest_rows "$so_log" "$1"
    echo "counts $n_passed $n_failed"
  }
  printf '%s\n' 'ok   guard-public/a' '     | public detail' 'FAIL guard-wf/b: x' \
    '     | wf detail' 'other line' 'ok   guard-wf/table (1 rows)' 'FAIL guard-public/c: y' >"$so_log"
  for so_case in all-details all-rows guard-wf; do
    case "$so_case" in
      all-details) so_got="$(so_with "" so_rows_counts details)" ;;
      all-rows) so_got="$(so_with "" so_rows_counts "")" ;;
      guard-wf) so_got="$(so_with guard-wf so_rows_counts details)" ;;
    esac
    case "$so_case" in
      all-details) so_want="$(sed -n '/^ok   \|^FAIL /p; /^     | /p' "$so_log")"$'\ncounts 2 2' ;;
      all-rows) so_want="$(sed -n '/^ok   \|^FAIL /p' "$so_log")"$'\ncounts 2 2' ;;
      guard-wf) so_want=$'FAIL guard-wf/b: x\n     | wf detail\nok   guard-wf/table (1 rows)\ncounts 1 1' ;;
    esac
    if [[ "$so_got" == "$so_want" ]]; then
      echo "ok   selftest-only/rows-$so_case"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL selftest-only/rows-$so_case: got:"
      printf '%s\n' "$so_got" | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  done
  rm -f "$so_log"

  # suite-fallback: selftest_suite names the suite of a line a block prints
  # outside its runner's rows: the block's own name without --only or when
  # selected, else the first selected of the others, else its own name.
  so_bad=""
  for so_case in ":guard-public guard-wf:guard-public" "guard-wf:guard-public guard-wf:guard-wf" \
      "guard-public,guard-wf:guard-public guard-wf:guard-public" \
      "pin-extra,pin:records-mode pin pin-extra:pin" "tokens:guard-public guard-wf:guard-public"; do
    IFS=: read -r so_want so_n so_got <<<"$so_case"
    # shellcheck disable=SC2086 # so_n is a list of suite names
    so_out="$(so_with "$so_want" selftest_suite $so_n)"
    [[ "$so_out" == "$so_got" ]] || so_bad+=" --only '$so_want' and $so_n: '$so_out', want '$so_got';"
  done
  if [[ -z "$so_bad" ]]; then
    echo "ok   selftest-only/suite-fallback (5 selections)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/suite-fallback:$so_bad"
    n_failed=$((n_failed + 1))
  fi

  # partner-*: the "runner did not finish" checks of the two-suite runners
  # count only the selected suites (selftest_ok_count), so a failure only
  # the partner suite sees leaves the selected one green, as guard-public
  # and guard-wf do. Each row runs the real selftest_blocks under a
  # selection, with stubs in place of the runners (pin_runner, and
  # intake_coverage with site_intake_runner), so the rows hold the call
  # sites themselves. The stubs print one partner row failed (pin-extra/
  # sha-form, the row a widened PIN_SHA fails; the render-intake coverage
  # line): under --only pin and --only site-intake the selected rows pass
  # and nothing fails; under --only pin,pin-extra the failed row and the
  # finished check both fail, as in a full run.
  # so_partner_blocks <suites>: selftest_blocks under that selection with
  # the stub runners, its rows cut to their names, then its counters. Only
  # ever called in $(...): the stubs replace the real runners for good.
  so_partner_blocks() {
    # shellcheck disable=SC2317,SC2329 # selftest_blocks calls the stubs
    pin_runner() {
      local i
      echo 'ok   pin/pass-a'
      echo 'FAIL pin-extra/sha-form 40 chars abcdef: exit 1'
      for i in $(seq 1 13); do
        echo "ok   pin-extra/x-$i"
      done
      echo 'ok   pin/cases (1 cases)'
    }
    # shellcheck disable=SC2317,SC2329 # selftest_blocks calls the stubs
    site_intake_runner() { echo 'ok   site-intake/table (1 rows)'; }
    # shellcheck disable=SC2317,SC2329 # selftest_blocks calls the stubs
    intake_coverage() {
      if [[ $# -ge 4 ]]; then
        echo "FAIL $kind-intake/coverage: 1 member(s) without a row: $4"
      else
        echo 'FAIL render-intake/coverage: 1 member(s) without a row: x'
        echo 'ok   site-intake/coverage (3 member rows)'
      fi
    }
    local n_passed=0 n_failed=0 html_total=0 html_run=0 reflow_total=0 reflow_run=0 out
    local -a SELFTEST_ONLY
    IFS=, read -ra SELFTEST_ONLY <<<"$1"
    out="$(mktemp)"
    selftest_blocks >"$out.rows"
    grep -E '^(ok   |FAIL )' "$out.rows" | sed -E 's/^(ok   |FAIL )([^ :]*).*/\1\2/'
    rm -f "$out" "$out.rows"
    echo "counts $n_passed $n_failed"
  }
  so_partner_case() {
    local row="$1" suites="$2" want="$3" got
    got="$(so_partner_blocks "$suites")"
    if [[ "$got" == "$want" ]]; then
      echo "ok   selftest-only/$row (${got##*$'\n'})"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL selftest-only/$row: got:"
      printf '%s\n' "$got" | sed 's/^/     | /'
      echo "     | want:"
      printf '%s\n' "$want" | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  }
  so_partner_case partner-pin pin \
    $'ok   pin/pass-a\nok   pin/cases\ncounts 2 0'
  so_partner_case partner-intake site-intake \
    $'ok   site-intake/table\nok   site-intake/coverage\nok   site-intake/coverage-fails-on-missing-row\nok   site-intake/coverage-fails-on-missing-row\nok   site-intake/coverage-fails-on-missing-row\nok   site-intake/coverage-fails-on-missing-row\nok   site-intake/coverage-fails-on-missing-row\ncounts 7 0'
  so_partner_case partner-both pin,pin-extra \
    "$(printf '%s\n' 'ok   pin/pass-a' 'FAIL pin-extra/sha-form'; for so_n in $(seq 1 13); do echo "ok   pin-extra/x-$so_n"; done; printf '%s\n' 'ok   pin/cases' 'FAIL pin/extra')"$'\ncounts 15 2'

  # streams-rows: under --only the rows reach stdout as they finish, and a
  # run stopped with TERM removes its temp files. A nested --only tokens
  # run writes to a file with its own TMPDIR and is stopped once its first
  # row is there: it must have printed fewer rows than there are tokens
  # cases (rows held back to the end arrive all at once), no summary line,
  # exit 143 (death by TERM), and leave its TMPDIR empty. 1200 polls of
  # 0.1 s bound the wait for the first row (fetch-tools runs before it).
  # The run has its own session (setsid), and after it ends whatever is
  # left of that session is killed, so a run that hung before its traps
  # leaves no child behind that could hold this run's descriptors.
  local so_tmp so_pid so_i so_seen=0
  so_tmp="$(mktemp -d)"
  mkdir "$so_tmp/tmp"
  TMPDIR="$so_tmp/tmp" setsid bash "$so_sh" --only tokens >"$so_tmp/out" 2>&1 &
  so_pid=$!
  for (( so_i = 0; so_i < 1200; so_i++ )); do
    so_seen="$(grep -c '^ok   tokens/' "$so_tmp/out")"
    [[ "$so_seen" -gt 0 ]] && break
    kill -0 "$so_pid" 2>/dev/null || break
    sleep 0.1
  done
  kill -TERM "$so_pid" 2>/dev/null
  wait "$so_pid"
  so_rc=$?
  kill -KILL -- "-$so_pid" 2>/dev/null
  so_n="$(find "$FIXTURES/tokens" -mindepth 1 -maxdepth 1 -type d | wc -l)"
  so_bad=""
  if [[ "$so_seen" -lt 1 || "$so_seen" -ge "$so_n" ]]; then
    so_bad="$so_seen of $so_n rows printed when the first was seen"
  elif [[ $so_rc -ne 143 ]]; then
    so_bad="exit $so_rc after TERM, want 143"
  elif grep -q '^selftest (only' "$so_tmp/out"; then
    so_bad="the summary line was printed, so the run had finished"
  elif [[ -n "$(find "$so_tmp/tmp" -mindepth 1)" ]]; then
    so_bad="temp files left: $(find "$so_tmp/tmp" -mindepth 1 | tr '\n' ' ')"
  fi
  if [[ -z "$so_bad" ]]; then
    echo "ok   selftest-only/streams-rows ($so_seen of $so_n rows out before TERM, exit 143, no temp file left)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/streams-rows: $so_bad; output:"
    sed 's/^/     | /' "$so_tmp/out"
    n_failed=$((n_failed + 1))
  fi
  rm -rf "$so_tmp"

  # signal-stops-parent: the signal trap raises the signal again after its
  # cleanup, so a calling bash script stops as it did before the trap. A
  # parent script runs a nested --only tokens run and then echoes a line;
  # it starts in its own session with SIGINT at its default action (a
  # background job of this shell would ignore it, and an ignored signal
  # cannot be trapped), and once the first row is there SIGINT goes to the
  # whole process group, as Ctrl-C sends it. The parent must die of SIGINT
  # (130 to a shell), never reach its echo, and the nested run must print
  # no summary and leave its TMPDIR empty. A trap that ends with exit 130
  # lets the parent go on to its echo.
  so_tmp="$(mktemp -d)"
  mkdir "$so_tmp/tmp"
  # shellcheck disable=SC2016 # the parent script expands them
  printf 'bash "$1" --only tokens\necho "parent continued rc=$?"\n' >"$so_tmp/parent.sh"
  so_got="$(python3 -I -B - "$so_tmp" "$so_sh" <<'PY' 2>&1
import os
import signal
import subprocess
import sys
import time

tmp, child = sys.argv[1], sys.argv[2]
out_path = os.path.join(tmp, "out")
env = dict(os.environ, TMPDIR=os.path.join(tmp, "tmp"))


def default_sigint():
    signal.signal(signal.SIGINT, signal.SIG_DFL)


with open(out_path, "wb") as out:
    proc = subprocess.Popen(["bash", os.path.join(tmp, "parent.sh"), child], stdout=out,
                            stderr=subprocess.STDOUT, env=env, start_new_session=True,
                            preexec_fn=default_sigint)
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline and proc.poll() is None:
        with open(out_path, "rb") as seen:
            if b"\nok   tokens/" in b"\n" + seen.read():
                break
        time.sleep(0.1)
    try:
        os.killpg(proc.pid, signal.SIGINT)
    except ProcessLookupError:
        pass
    try:
        rc = proc.wait(timeout=60)
    except subprocess.TimeoutExpired:
        rc = "timeout"
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
print(f"parent: {rc}")
PY
)"
  so_bad=""
  if [[ "$so_got" != "parent: -2" ]]; then
    so_bad="the parent ended with '$so_got', want death by SIGINT (parent: -2)"
  elif ! grep -q '^ok   tokens/' "$so_tmp/out"; then
    so_bad="no row before the signal"
  elif grep -q '^parent continued' "$so_tmp/out"; then
    so_bad="the parent went on after the nested run"
  elif grep -q '^selftest (only' "$so_tmp/out"; then
    so_bad="the summary line was printed, so the run had finished"
  elif [[ -n "$(find "$so_tmp/tmp" -mindepth 1)" ]]; then
    so_bad="temp files left: $(find "$so_tmp/tmp" -mindepth 1 | tr '\n' ' ')"
  fi
  if [[ -z "$so_bad" ]]; then
    echo "ok   selftest-only/signal-stops-parent (SIGINT to the group: the parent died of it, no line after the nested run, no temp file left)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/signal-stops-parent: $so_bad; output:"
    sed 's/^/     | /' "$so_tmp/out"
    n_failed=$((n_failed + 1))
  fi
  rm -rf "$so_tmp"

  # pipe-closed: a reader of stdout that closes early (| head -n 1) ends an
  # --only run with SIGPIPE, and the temp directory goes with it. The real
  # selftest_main runs in its own bash with selftest_blocks replaced by
  # 50000 rows (about 700 KB, far past the 64 KiB of the pipe and of the
  # FIFO). Python starts it under a 60 s timeout with SIGPIPE at its
  # default action (subprocess restores it; the CI runner starts jobs with
  # SIGPIPE ignored, which bash can neither trap nor reset, and a write then
  # fails with EPIPE instead), reads up to the first row (the fetch-tools
  # lines come before it) and closes its end, so tee dies at its next write
  # and the rest must not block on the FIFO. The run must die of SIGPIPE
  # and leave its TMPDIR empty. A run that stays a reader of its own FIFO
  # blocks there until the 60 s bound (124), and a run without the PIPE
  # trap dies with its temp directory left behind.
  so_tmp="$(mktemp -d)"
  mkdir "$so_tmp/tmp"
  so_got="$(python3 -I -B - "$so_tmp" "$so_sh" <<'PY' 2>&1
import os
import subprocess
import sys

tmp, child = sys.argv[1], sys.argv[2]
script = ('source "$1"\n'
          'selftest_blocks() { yes "ok   tokens/pass-x" | head -n 50000; }\n'
          'selftest_main --only tokens\n')
env = dict(os.environ, TMPDIR=os.path.join(tmp, "tmp"))
with open(os.path.join(tmp, "err"), "wb") as err:
    proc = subprocess.Popen(["timeout", "60", "bash", "-c", script, "_", child],
                            stdout=subprocess.PIPE, stderr=err, env=env)
    first = b""
    for line in proc.stdout:
        if line.startswith(b"ok   "):
            first = line.rstrip(b"\n")
            break
    proc.stdout.close()
    try:
        rc = proc.wait(timeout=90)
    except subprocess.TimeoutExpired:
        proc.kill()
        rc = "timeout"
# timeout passes a death by signal on as its own (-13) or as 128 + 13.
print(f"run: {'SIGPIPE' if rc in (-13, 141) else rc}; first row: {first.decode()}")
PY
)"
  so_bad=""
  if [[ "$so_got" != "run: SIGPIPE; first row: ok   tokens/pass-x" ]]; then
    so_bad="got '$so_got', want death by SIGPIPE after the first row (124 is the 60 s bound)"
  elif [[ -n "$(find "$so_tmp/tmp" -mindepth 1)" ]]; then
    so_bad="temp files left: $(find "$so_tmp/tmp" -mindepth 1 | tr '\n' ' ')"
  fi
  if [[ -z "$so_bad" ]]; then
    echo "ok   selftest-only/pipe-closed (reader gone after the first row: death by SIGPIPE, no temp file left)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/pipe-closed: $so_bad; stderr:"
    sed 's/^/     | /' "$so_tmp/err"
    n_failed=$((n_failed + 1))
  fi
  rm -rf "$so_tmp"

  # term-ignored: the trap stops tee with SIGKILL, so a run started with
  # SIGTERM ignored (which tee inherits) still ends on SIGINT. A nested
  # --only tokens run starts in its own process group with SIGTERM ignored
  # and SIGINT at its default action, and once its first row is there
  # SIGINT goes to the shell alone. It must die of SIGINT within 30 s and
  # leave its TMPDIR empty; a trap that stops tee with SIGTERM waits for
  # it forever.
  so_tmp="$(mktemp -d)"
  mkdir "$so_tmp/tmp"
  so_got="$(python3 -I -B - "$so_tmp" "$so_sh" <<'PY' 2>&1
import os
import signal
import subprocess
import sys
import time

tmp, child = sys.argv[1], sys.argv[2]
out_path = os.path.join(tmp, "out")
env = dict(os.environ, TMPDIR=os.path.join(tmp, "tmp"))


def dispositions():
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    signal.signal(signal.SIGINT, signal.SIG_DFL)


with open(out_path, "wb") as out:
    proc = subprocess.Popen(["bash", child, "--only", "tokens"], stdout=out,
                            stderr=subprocess.STDOUT, env=env, start_new_session=True,
                            preexec_fn=dispositions)
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline and proc.poll() is None:
        with open(out_path, "rb") as seen:
            if b"\nok   tokens/" in b"\n" + seen.read():
                break
        time.sleep(0.1)
    try:
        os.kill(proc.pid, signal.SIGINT)
    except ProcessLookupError:
        pass
    try:
        rc = proc.wait(timeout=30)
    except subprocess.TimeoutExpired:
        rc = "timeout"
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
print(f"run: {rc}")
PY
)"
  so_bad=""
  if [[ "$so_got" != "run: -2" ]]; then
    so_bad="the run ended with '$so_got', want death by SIGINT (run: -2)"
  elif ! grep -q '^ok   tokens/' "$so_tmp/out"; then
    so_bad="no row before the signal"
  elif [[ -n "$(find "$so_tmp/tmp" -mindepth 1)" ]]; then
    so_bad="temp files left: $(find "$so_tmp/tmp" -mindepth 1 | tr '\n' ' ')"
  fi
  if [[ -z "$so_bad" ]]; then
    echo "ok   selftest-only/term-ignored (SIGTERM ignored, SIGINT: the run died of it, no temp file left)"
    n_passed=$((n_passed + 1))
  else
    echo "FAIL selftest-only/term-ignored: $so_bad; output:"
    sed 's/^/     | /' "$so_tmp/out"
    n_failed=$((n_failed + 1))
  fi
  rm -rf "$so_tmp"
}

# instructions_rows: instructions_check of tools/check.sh (ADR-0002 part 9),
# one row per case, each on a small tree built in a temp directory. The
# trees are not committed as fixtures: Claude Code loads a CLAUDE.md that
# stands next to a file it reads, so a committed case would feed its test
# text to an agent. Sizes are literal numbers, not the constants of
# check.sh, so a changed limit fails a row. A fail row names the number of
# findings it expects as well as their text, so a second rule that fires on
# the same case is seen too.
instructions_rows() {
  local ir_tmp ir_root ir_out ir_rc ir_n ir_bad ir_text
  ir_tmp="$(mktemp -d)"
  ir_root="$ir_tmp/root"
  # ir_new: the smallest valid tree. Its AGENTS.md is 37 bytes.
  ir_new() {
    rm -rf "$ir_root"
    mkdir -p "$ir_root/docs/agents"
    # shellcheck disable=SC2016 # the backticks are Markdown
    printf '# Rules\n\nChecks: `docs/agents/a.md`.\n' >"$ir_root/AGENTS.md"
    printf '@AGENTS.md\n' >"$ir_root/CLAUDE.md"
    printf '# A\n' >"$ir_root/docs/agents/a.md"
  }
  # ir_pad <file> <n>: append x until the file has n bytes.
  ir_pad() {
    ir_n="$(wc -c <"$ir_root/$1")"
    printf '%*s' "$(($2 - ir_n))" '' | tr ' ' x >>"$ir_root/$1"
  }
  # ir_row <case> <n findings> <text>...: judge the tree in $ir_root. 0
  # findings is a pass, whose whole output is the one text.
  ir_row() {
    local row="$1" want_n="$2"
    shift 2
    ir_out="$(instructions_check "$ir_root" 2>&1)"
    ir_rc=$?
    ir_bad=""
    ir_n="$(grep -c '^FAIL: ' <<<"$ir_out")"
    if [[ $want_n -eq 0 ]]; then
      [[ $ir_rc -eq 0 ]] || ir_bad="exit $ir_rc, expected a pass"
      [[ "$ir_out" == "$1" ]] || ir_bad+=" expected exactly '$1'"
    else
      [[ $ir_rc -eq 1 ]] || ir_bad="exit $ir_rc, expected 1"
      [[ $ir_n -eq $want_n ]] || ir_bad+=" $ir_n finding(s), expected $want_n"
      for ir_text in "$@"; do
        [[ "$ir_out" == *"$ir_text"* ]] || ir_bad+=" without '$ir_text'"
      done
    fi
    if [[ -z "$ir_bad" ]]; then
      echo "ok   instructions/$row ($([[ $want_n -eq 0 ]] && echo "passed" || echo "failed as expected"): $1)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL instructions/$row: $ir_bad; output:"
      # shellcheck disable=SC2001 # every line gets the prefix
      sed 's/^/     | /' <<<"$ir_out"
      n_failed=$((n_failed + 1))
    fi
  }

  ir_new
  ir_row minimal 0 "instruction files: AGENTS.md 37 of 16384 bytes, 1 files in docs/agents/"

  # The limits count bytes, and the limit itself is allowed.
  ir_new
  ir_pad AGENTS.md 16384
  ir_row entry-at-limit 0 "instruction files: AGENTS.md 16384 of 16384 bytes, 1 files in docs/agents/"
  ir_new
  ir_pad AGENTS.md 16385
  ir_row entry-over-limit 1 "AGENTS.md has 16385 bytes, over the limit of 16384"
  # 16,384 characters, the last one U+00E9 (two bytes).
  ir_new
  ir_pad AGENTS.md 16383
  printf '\303\251' >>"$ir_root/AGENTS.md"
  ir_row entry-multibyte 1 "AGENTS.md has 16385 bytes, over the limit of 16384"
  ir_new
  ir_pad docs/agents/a.md 32768
  ir_row doc-at-limit 0 "instruction files: AGENTS.md 37 of 16384 bytes, 1 files in docs/agents/"
  ir_new
  ir_pad docs/agents/a.md 32769
  ir_row doc-over-limit 1 "docs/agents/a.md has 32769 bytes, over the limit of 32768"

  # AGENTS.md itself.
  ir_new
  rm "$ir_root/AGENTS.md"
  ir_row entry-missing 1 "AGENTS.md is missing or not a regular file"
  ir_new
  : >"$ir_root/AGENTS.md"
  ir_row entry-empty 1 "AGENTS.md is empty"
  ir_new
  mv "$ir_root/AGENTS.md" "$ir_root/docs/rules.md"
  ln -s docs/rules.md "$ir_root/AGENTS.md"
  ir_row entry-symlink 1 "AGENTS.md is a symlink"

  # CLAUDE.md is the one line, byte for byte.
  ir_new
  rm "$ir_root/CLAUDE.md"
  ir_row pointer-missing 1 "CLAUDE.md is missing or not a regular file"
  ir_new
  printf '@AGENTS.md' >"$ir_root/CLAUDE.md"
  ir_row pointer-no-newline 1 "CLAUDE.md is not exactly the line @AGENTS.md"
  ir_new
  printf '@AGENTS.md\r\n' >"$ir_root/CLAUDE.md"
  ir_row pointer-crlf 1 "CLAUDE.md is not exactly the line @AGENTS.md"
  ir_new
  printf '\357\273\277@AGENTS.md\n' >"$ir_root/CLAUDE.md"
  ir_row pointer-bom 1 "CLAUDE.md is not exactly the line @AGENTS.md"
  ir_new
  printf '@AGENTS.md\n\nA rule that Codex never reads.\n' >"$ir_root/CLAUDE.md"
  ir_row pointer-extra-line 1 "CLAUDE.md is not exactly the line @AGENTS.md"
  ir_new
  ln -sf AGENTS.md "$ir_root/CLAUDE.md"
  ir_row pointer-symlink 1 "CLAUDE.md is a symlink"

  # The map in AGENTS.md and the files of docs/agents/ name the same set.
  ir_new
  printf '# B\n' >"$ir_root/docs/agents/b.md"
  ir_row doc-unmapped 1 "AGENTS.md does not name docs/agents/b.md"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf 'Also `docs/agents/aa.md`.\n' >>"$ir_root/AGENTS.md"
  ir_row doc-missing 1 "AGENTS.md names docs/agents/aa.md, which does not exist"

  # docs/agents/ holds regular *.md files and nothing else.
  ir_new
  rm -r "$ir_root/docs/agents"
  printf '# Rules\n' >"$ir_root/AGENTS.md"
  ir_row docs-none 1 "docs/agents/ is missing or not a directory"
  mkdir "$ir_root/docs/agents"
  ir_row docs-empty 1 "docs/agents/ is empty"
  ir_new
  mv "$ir_root/docs/agents" "$ir_root/docs/real"
  ln -s real "$ir_root/docs/agents"
  ir_row docs-dir-symlink 1 "docs/agents/ is missing or not a directory"
  ir_new
  mkdir "$ir_root/docs/agents/sub.md"
  ir_row docs-subdir 1 "docs/agents/sub.md is not a regular *.md file"
  ir_new
  : >"$ir_root/docs/agents/n.txt"
  ir_row docs-other-suffix 1 "docs/agents/n.txt is not a regular *.md file"
  ir_new
  : >"$ir_root/docs/agents/A.MD"
  ir_row docs-upper-suffix 1 "docs/agents/A.MD is not a regular *.md file"
  ir_new
  : >"$ir_root/docs/agents/.a.md.swp"
  ir_row docs-dotfile 1 "docs/agents/.a.md.swp is not a regular *.md file"
  ir_new
  ln -s a.md "$ir_root/docs/agents/b.md"
  ir_row docs-symlink 1 "docs/agents/b.md is not a regular *.md file"

  # An at-sign path outside backticks makes Claude Code load that file into
  # every request. The first line the check reads as one is line 4.
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '@docs/SPEC.md' 'Read @README.md first.' 'The SPEC (@./docs/SPEC.md).' \
    'Mine: @~/notes.md' 'After `code` @/etc/hosts' >>"$ir_root/AGENTS.md"
  ir_row import 5 "AGENTS.md:4:" "AGENTS.md:5:" "AGENTS.md:6:" "AGENTS.md:7:" "AGENTS.md:8:" \
    "outside backticks"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '```\n@docs/SPEC.md\n```\n' >>"$ir_root/AGENTS.md"
  ir_row import-in-fence 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'The line `@AGENTS.md`, or `see @docs/SPEC.md there`.' \
    'Mail a@b.example or a_@b.example, a path x/@y/z, an @ alone.' >>"$ir_root/AGENTS.md"
  ir_row import-quoted 0 "instruction files: AGENTS.md 151 of 16384 bytes, 1 files in docs/agents/"
  # A code span may cross a line break: the closing backtick of a wrapped
  # span does not open one with the next span of its line, and an at-sign
  # path inside a wrapped span is quoted.
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'Run the long `command that' 'wraps` and read @docs/SPEC.md and `x`.' \
    >>"$ir_root/AGENTS.md"
  ir_row import-after-wrapped-span 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'Write `a line with' '@docs/SPEC.md in it` or ``one ` more' '@README.md`` here.' \
    >>"$ir_root/AGENTS.md"
  ir_row import-in-wrapped-span 0 "instruction files: AGENTS.md 112 of 16384 bytes, 1 files in docs/agents/"
  # A span ends with its block: a stray backtick does not pair with one past
  # a blank line, a fence, or the start of a list item, a heading or a table
  # row, nor past the end of a heading; an escaped backtick opens nothing.
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '' 'See @docs/b.md and `.' '```' '@docs/c.md and `' '```' \
    '- a ` stray' '- see @docs/d.md and `' '# A ` stray' 'See @docs/e.md and `' '' \
    '| a ` |' '| @docs/f.md ` |' '' 'Put \` and @docs/g.md and \` there.' >>"$ir_root/AGENTS.md"
  ir_row import-stray-backtick 6 "AGENTS.md:6:" "AGENTS.md:8:" "AGENTS.md:11:" "AGENTS.md:13:" \
    "AGENTS.md:16:" "AGENTS.md:18:"
  # One row per condition of the reader (instructions_unquoted), each found
  # by a mutant that survived the rows above: which run of backticks closes
  # a span, and each form of a block end, inside a block quote too.
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'Stray ` then @docs/SPEC.md and ``x``.' >>"$ir_root/AGENTS.md"
  ir_row stray-before-double-run 1 "AGENTS.md:4:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '`a `` @docs/SPEC.md` is one span.' >>"$ir_root/AGENTS.md"
  ir_row double-run-inside-span 0 "instruction files: AGENTS.md 71 of 16384 bytes, 1 files in docs/agents/"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray and @docs/SPEC.md here.' >>"$ir_root/AGENTS.md"
  ir_row lone-backtick 1 "AGENTS.md:4:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\r\n' 'A ` stray.' '' 'See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row crlf-blank-line 1 "AGENTS.md:6:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '> A ` stray.' '>' '> See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row quote-blank-line 1 "AGENTS.md:6:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '~~~' '@docs/SPEC.md and `' '~~~' >>"$ir_root/AGENTS.md"
  ir_row tilde-fence 1 "AGENTS.md:6:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '``` @docs/SPEC.md ``` is quoted.' >>"$ir_root/AGENTS.md"
  ir_row triple-run-at-line-start 0 "instruction files: AGENTS.md 70 of 16384 bytes, 1 files in docs/agents/"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '> A ` stray.' '> ```' '> @docs/SPEC.md and `' '> ```' >>"$ir_root/AGENTS.md"
  ir_row quoted-fence 1 "AGENTS.md:6:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '# See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row before-heading 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '> A ` stray.' '> # See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row before-quoted-heading 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '* See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row star-item 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '+ See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row plus-item 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '1. See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row ordered-dot-item 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' 'A ` stray.' '1) See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row ordered-paren-item 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '> A ` stray.' '> - See @docs/SPEC.md and `.' >>"$ir_root/AGENTS.md"
  ir_row quoted-item 1 "AGENTS.md:5:"
  ir_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf '%s\n' '> A ` stray.' '> | @docs/SPEC.md ` |' >>"$ir_root/AGENTS.md"
  ir_row quoted-table-row 1 "AGENTS.md:5:"

  # Every finding is printed, not only the first one.
  ir_new
  ir_pad AGENTS.md 16385
  printf '# B\n' >"$ir_root/docs/agents/b.md"
  ir_row two-findings 2 "AGENTS.md has 16385 bytes, over the limit of 16384" \
    "AGENTS.md does not name docs/agents/b.md"
  rm -rf "$ir_tmp"
}

# docs_files_rows: docs_check of tools/check.sh (ADR-0012), one row per case,
# each on a small tree built in a temp directory, for the reason given at
# instructions_rows. Sizes are literal numbers, not the constant of check.sh.
# A fail row names the number of its findings and their text, and the whole
# output is one line per finding.
docs_files_rows() {
  local df_tmp df_root df_out df_rc df_n df_bad df_text df_form
  local df_pass="docs files: 7 files of at most 32768 bytes, 2 of them parts"
  df_tmp="$(mktemp -d)"
  df_root="$df_tmp/root"
  # df_new: a valid tree with every kind of file: an entry with a part in
  # docs/ and in docs/adr/, the ADR index, an agent file and a licence.
  df_new() {
    rm -rf "$df_root"
    mkdir -p "$df_root/docs/adr" "$df_root/docs/agents" "$df_root/docs/licenses" "$df_root/docs/x"
    printf '# Rules\n\nSee [the SPEC](docs/SPEC.md).\n' >"$df_root/AGENTS.md"
    printf '# SPEC\n\n- [Part a](SPEC.a.md)\n' >"$df_root/docs/SPEC.md"
    printf '# SPEC: part a\n' >"$df_root/docs/SPEC.a.md"
    printf '# ADRs\n\n| [0001](0001-a.md) | A |\n' >"$df_root/docs/adr/README.md"
    printf '# ADR-0001\n\n- [Part 1](0001-a.part-1.md)\n' >"$df_root/docs/adr/0001-a.md"
    printf '# ADR-0001: part 1\n' >"$df_root/docs/adr/0001-a.part-1.md"
    printf '# A\n' >"$df_root/docs/agents/a.md"
    printf 'Licence\n' >"$df_root/docs/licenses/L.txt"
  }
  # df_pad <file> <n>: append x until the file, new or not, has n bytes.
  df_pad() {
    mkdir -p "$(dirname "$df_root/$1")"
    : >>"$df_root/$1"
    df_n="$(wc -c <"$df_root/$1")"
    printf '%*s' "$(($2 - df_n))" '' | tr ' ' x >>"$df_root/$1"
  }
  # df_link <file>: AGENTS.md links to it, as it has to for a file in a
  # folder of its own.
  df_link() { printf -- '- [x](<%s>)\n' "$1" >>"$df_root/AGENTS.md"; }
  # df_row <case> <n findings> <text>...: judge the tree in $df_root. 0
  # findings is a pass, whose whole output is the one text.
  df_row() {
    local row="$1" want_n="$2"
    shift 2
    df_out="$(docs_check "$df_root" 2>&1)"
    df_rc=$?
    df_bad=""
    if [[ $want_n -eq 0 ]]; then
      [[ $df_rc -eq 0 ]] || df_bad="exit $df_rc, expected a pass"
      [[ "$df_out" == "$1" ]] || df_bad+=" expected exactly '$1'"
    else
      [[ $df_rc -eq 1 ]] || df_bad="exit $df_rc, expected 1"
      df_n="$(grep -c '^FAIL: docs files: .* (ADR-0012)$' <<<"$df_out")"
      [[ $df_n -eq $want_n ]] || df_bad+=" $df_n finding(s), expected $want_n"
      df_n="$(wc -l <<<"$df_out")"
      [[ $df_n -eq $want_n ]] || df_bad+=" $df_n line(s), expected $want_n"
      for df_text in "$@"; do
        [[ "$df_out" == *"$df_text"* ]] || df_bad+=" without '$df_text'"
      done
    fi
    if [[ -z "$df_bad" ]]; then
      echo "ok   docs-files/$row ($([[ $want_n -eq 0 ]] && echo "passed" || echo "failed as expected"): $1)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL docs-files/$row: $df_bad; output:"
      # shellcheck disable=SC2001 # every line gets the prefix
      sed 's/^/     | /' <<<"$df_out"
      n_failed=$((n_failed + 1))
    fi
  }

  df_new
  df_row minimal 0 "$df_pass"

  # The limit counts bytes, and the limit itself is allowed.
  df_new
  df_pad docs/adr/0001-a.part-1.md 32768
  df_row at-limit 0 "$df_pass"
  df_new
  df_pad docs/adr/0001-a.part-1.md 32769
  df_row over-limit 1 "'docs/adr/0001-a.part-1.md' has 32769 bytes, over the limit of 32768"
  # 32,768 characters, the last one U+00E9 (two bytes). The locale is set,
  # because in the C locale a count of characters is a count of bytes.
  df_new
  df_pad docs/adr/0001-a.part-1.md 32767
  printf '\303\251' >>"$df_root/docs/adr/0001-a.part-1.md"
  LC_ALL=C.UTF-8 df_row over-limit-multibyte 1 \
    "'docs/adr/0001-a.part-1.md' has 32769 bytes, over the limit of 32768"

  # Every file under docs/ is held, whatever its kind, folder or name.
  df_new
  df_pad docs/SPEC.md 32769
  df_row over-limit-entry 1 "'docs/SPEC.md' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/adr/README.md 32769
  df_row over-limit-readme 1 "'docs/adr/README.md' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/agents/a.md 32769
  df_row over-limit-agents 1 "'docs/agents/a.md' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/licenses/L.txt 32769
  df_row over-limit-other 1 "'docs/licenses/L.txt' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/x/y/z.md 32769
  df_link docs/x/y/z.md
  df_row over-limit-nested 1 "'docs/x/y/z.md' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/x/.y/z.md 32769
  df_link docs/x/.y/z.md
  df_row over-limit-dot-folder 1 "'docs/x/.y/z.md' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad docs/x/.z 32769
  df_link docs/x/.z
  df_row over-limit-dotfile 1 "'docs/x/.z' has 32769 bytes, over the limit of 32768"
  df_new
  df_pad 'docs/x/a b.md' 32769
  df_link 'docs/x/a b.md'
  df_row over-limit-space 1 "'docs/x/a b.md' has 32769 bytes, over the limit of 32768"
  for df_form in z.MD z.Md z.markdown z.mdx z.txt z; do
    df_new
    df_pad "docs/x/$df_form" 32769
    df_link "docs/x/$df_form"
    df_row "over-limit-suffix/$df_form" 1 \
      "'docs/x/$df_form' has 32769 bytes, over the limit of 32768"
  done

  # What is not a directory is a regular file.
  df_new
  ln -s ../adr/0001-a.md "$df_root/docs/x/l.md"
  df_row symlink-file 1 "'docs/x/l.md' is not a regular file"
  df_new
  ln -s ../adr "$df_root/docs/x/d"
  df_row symlink-folder 1 "'docs/x/d' is not a regular file"
  df_new
  ln -s none.md "$df_root/docs/x/g.md"
  df_row symlink-dangling 1 "'docs/x/g.md' is not a regular file"
  df_new
  mkfifo "$df_root/docs/x/p"
  df_row fifo 1 "'docs/x/p' is not a regular file"

  # A tree that cannot be read whole is a finding, never an empty pass.
  df_new
  rm -r "$df_root/docs"
  df_row docs-missing 1 "docs/ is missing or not a directory"
  mkdir "$df_root/docs"
  df_row docs-empty 1 "docs/ is empty"
  df_new
  mv "$df_root/docs" "$df_root/real"
  ln -s real "$df_root/docs"
  df_row docs-symlink 1 "docs/ is missing or not a directory"
  df_new
  find() { command find "$@"; return 1; }
  df_row docs-unreadable 1 "docs/ cannot be read"
  unset -f find
  # A file that cannot be opened has no size; each of the 7 is a finding.
  df_new
  wc() { [[ "$1" == -l ]] && command wc "$@"; }
  df_row file-unreadable 7 "'docs/adr/0001-a.part-1.md' cannot be read"
  unset -f wc

  # A part is linked from its own entry, by its whole name.
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
  df_row part-unlisted 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf -- '- `[Part 2](0001-a.part-2.md)`\n' >>"$df_root/docs/adr/0001-a.md"
  df_row part-in-code-span 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
  printf '# ADR-0002\n\n- [Part 2](0001-a.part-2.md)\n' >"$df_root/docs/adr/0002-b.md"
  printf '| [0002](0002-b.md) | B |\n' >>"$df_root/docs/adr/README.md"
  df_row part-in-other-entry 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  df_new
  printf '# Ten\n' >"$df_root/docs/adr/0001-a.part-10.md"
  df_row part-prefix 1 "'docs/adr/0001-a.part-10.md' has no link in docs/adr/0001-a.md"
  # A link to a file of that name in another folder is another file.
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
  printf -- '- [Part 2](../x/0001-a.part-2.md)\n' >>"$df_root/docs/adr/0001-a.md"
  df_row part-in-other-folder 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  # Nor is a link to a file whose name only starts like the part's.
  df_new
  printf '# Two\n' | tee "$df_root/docs/adr/0001-a.part-2.md" >"$df_root/docs/adr/0001-a.part-2.mdx"
  printf -- '- [Part 2](0001-a.part-2.mdx)\n' >>"$df_root/docs/adr/0001-a.md"
  df_row part-in-longer-link 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  # The dot of a name is a dot, not any character.
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
  printf -- '- [Part 2](0001-a-part-2.md)\n' >>"$df_root/docs/adr/0001-a.md"
  df_row part-dot-literal 1 "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  df_new
  printf '# One\n' >"$df_root/docs/adr/0002-b.part-1.md"
  df_row part-without-entry 1 "'docs/adr/0002-b.part-1.md' has no link in docs/adr/0002-b.md"
  # A symlink is no entry, although the file behind it links to the part.
  df_new
  mv "$df_root/docs/adr/0001-a.md" "$df_root/docs/x/real.md"
  df_link docs/x/real.md
  ln -s ../x/real.md "$df_root/docs/adr/0001-a.md"
  df_row entry-symlink 2 "'docs/adr/0001-a.md' is not a regular file" \
    "'docs/adr/0001-a.part-1.md' has no link in docs/adr/0001-a.md"
  # The first line of the name is a part that is linked.
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-1.md"$'\n'"b.md"
  df_row name-newline 1 "\$'docs/adr/0001-a.part-1.md\\nb.md' has no link in docs/adr/0001-a.md"
  # Neither is a link that leaves the repo, whatever its path ends in.
  for df_form in scheme=https://a.example/../../0001-a.part-2.md absolute=/0001-a.part-2.md \
      above=../../../docs/adr/0001-a.part-2.md; do
    df_new
    printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
    printf -- '- [Part 2](%s)\n' "${df_form#*=}" >>"$df_root/docs/adr/0001-a.md"
    df_row "part-in-foreign-link/${df_form%%=*}" 1 \
      "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  done
  # Nor is text that Markdown does not read as a link: it is not closed,
  # more than a title follows the target, or a definition does not start its
  # line.
  for df_form in 'reference-mid-line=See [p2]: 0001-a.part-2.md' 'unclosed=- [Part 2](0001-a.part-2.md' 'unclosed-angle=- [Part 2](<0001-a.part-2.md>' \
      'unclosed-title=- [Part 2](0001-a.part-2.md "Two"' 'open-title=- [Part 2](0001-a.part-2.md "Two)' \
      'more-text=- [Part 2](0001-a.part-2.md and more)' 'reference-more-text=[p2]: 0001-a.part-2.md and more'; do
    df_new
    printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
    printf '\n%s\n' "${df_form#*=}" >>"$df_root/docs/adr/0001-a.md"
    df_row "part-in-no-link/${df_form%%=*}" 1 \
      "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"
  done
  # docs/agents/ has its own map in AGENTS.md (instructions_check), which
  # also refuses a folder there. A licence is linked from nowhere.
  df_new
  printf '# A b\n' >"$df_root/docs/agents/a.b.md"
  df_row agents-dotted 0 "docs files: 8 files of at most 32768 bytes, 2 of them parts"
  df_new
  mkdir "$df_root/docs/agents/x"
  printf '# B\n' >"$df_root/docs/agents/x/b.md"
  df_row agents-nested 0 "docs files: 8 files of at most 32768 bytes, 2 of them parts"
  df_new
  mkdir "$df_root/docs/licenses/x"
  printf 'Licence\n' >"$df_root/docs/licenses/x/L-1.1.txt"
  df_row licenses-exempt 0 "docs files: 8 files of at most 32768 bytes, 2 of them parts"

  # Every part an entry lists is a file. A name linked twice is one
  # finding.
  df_new
  printf -- '- [Part 2](0001-a.part-2.md)\n- [Two](0001-a.part-2.md)\n' >>"$df_root/docs/adr/0001-a.md"
  df_row listed-missing 1 "'docs/adr/0001-a.md' links to 'docs/adr/0001-a.part-2.md', which does not exist"
  df_new
  printf -- '- [Part b](SPEC.b.md)\n' >>"$df_root/docs/SPEC.md"
  mkdir "$df_root/docs/SPEC.b.md"
  df_row listed-is-folder 1 "'docs/SPEC.md' links to 'docs/SPEC.b.md', which does not exist"
  # Every way to write the same link.
  for df_form in 'dot-slash=[Two](./0001-a.part-2.md)' 'angle=[Two](<0001-a.part-2.md>)' \
      'title=[Two](0001-a.part-2.md "Part \"2\" (b)")' "title-single=[Two](0001-a.part-2.md 'Part 2')" \
      'title-paren=[Two](0001-a.part-2.md (Part 2))' 'parent=[Two](../adr/0001-a.part-2.md)' \
      'double-slash=[Two](..//adr//0001-a.part-2.md)' 'padded=[Two]( 0001-a.part-2.md )' 'reference=[two]: 0001-a.part-2.md' \
      'reference-angle=  [two]: <0001-a.part-2.md> "Part 2"' 'reference-bullet=- [two]: 0001-a.part-2.md' \
      'reference-quote=>[two]: 0001-a.part-2.md' 'reference-nested=> 10) * [two]: 0001-a.part-2.md' \
      'reference-in-item=    [two]: 0001-a.part-2.md'; do
    df_new
    printf '\n%s\n' "${df_form#*=}" >>"$df_root/docs/adr/0001-a.md"
    df_row "listed-missing-form/${df_form%%=*}" 1 \
      "'docs/adr/0001-a.md' links to 'docs/adr/0001-a.part-2.md', which does not exist"
  done
  df_new
  printf '# SPEC\n\n[Part a][a]\n\n[a]: ./SPEC.a.md "Part a"\n' >"$df_root/docs/SPEC.md"
  printf '# ADR-0001\n\n- [Part 1](<../adr/0001-a.part-1.md#top> "One")\n' >"$df_root/docs/adr/0001-a.md"
  df_row listed-forms 0 "$df_pass"
  # A part that names a file of its document is held to it too.
  df_new
  printf -- '\nAs in [part 2](0001-a.part-2.md).\n' >>"$df_root/docs/adr/0001-a.part-1.md"
  df_row part-links-missing 1 \
    "'docs/adr/0001-a.part-1.md' links to 'docs/adr/0001-a.part-2.md', which does not exist"
  # A target is taken as written: %20 is not decoded.
  df_new
  printf -- '\nAs in [part 2](0001-a.part%%202.md).\n' >>"$df_root/docs/adr/0001-a.part-1.md"
  df_row part-links-percent 1 \
    "'docs/adr/0001-a.part-1.md' links to 'docs/adr/0001-a.part%202.md', which does not exist"
  # A NUL byte does not end the reading.
  df_new
  printf '\0\nAs in [part 2](0001-a.part-2.md).\n' >>"$df_root/docs/adr/0001-a.part-1.md"
  df_row part-nul-byte 1 \
    "'docs/adr/0001-a.part-1.md' links to 'docs/adr/0001-a.part-2.md', which does not exist"
  df_new
  # shellcheck disable=SC2016 # the backticks are Markdown
  printf -- 'A part is written `[Part 2](0001-a.part-2.md)`.\n' >>"$df_root/docs/adr/0001-a.md"
  df_row listed-in-code-span 0 "$df_pass"
  df_new
  printf '# ADR-0001\n\n- [Numbers](0001-a.part-1.md#numbers)\n' >"$df_root/docs/adr/0001-a.md"
  df_row listed-with-fragment 0 "$df_pass"

  # An ADR is in the index and every other file in AGENTS.md, so a part
  # named with a hyphen in place of the dot is found too.
  df_new
  printf '# Two\n' >"$df_root/docs/adr/0001-a-part-2.md"
  df_row adr-unlisted 2 "'docs/adr/0001-a-part-2.md' has no link in docs/adr/README.md" \
    "ADR number 0001 is taken twice, by '0001-a-part-2.md' and '0001-a.md'"
  df_new
  printf '# B\n' >"$df_root/docs/SPEC-b.md"
  df_row spec-unlisted 1 "'docs/SPEC-b.md' has no link in AGENTS.md"
  df_new
  mkdir "$df_root/docs/runbooks"
  printf '# Launch\n' >"$df_root/docs/runbooks/launch.md"
  df_row folder-unlisted 1 "'docs/runbooks/launch.md' has no link in AGENTS.md"
  df_link docs/runbooks/launch.md
  df_row folder-listed 0 "docs files: 8 files of at most 32768 bytes, 2 of them parts"
  # The files of an ADR stand in docs/adr/ itself, where its number finds
  # them; the folder is the one finding.
  df_new
  mkdir "$df_root/docs/adr/0001-a"
  printf '# Two\n' >"$df_root/docs/adr/0001-a/part-2.md"
  df_row adr-folder 1 "'docs/adr/0001-a' is a folder"
  # One finding for a number, however many ADRs carry it.
  df_new
  printf '# ADR-0001\n' | tee "$df_root/docs/adr/0001-b.md" >"$df_root/docs/adr/0001-c.md"
  printf '| [0001](0001-b.md) | B |\n| [0001](0001-c.md) | C |\n' >>"$df_root/docs/adr/README.md"
  df_row adr-number-twice 1 "ADR number 0001 is taken twice, by '0001-a.md' and '0001-b.md'"
  # The number ends at the hyphen, as in the readers' 0001-*.md.
  df_new
  printf '# B\n' >"$df_root/docs/adr/00012-b.md"
  printf '| [00012](00012-b.md) | B |\n' >>"$df_root/docs/adr/README.md"
  df_row adr-number-longer 0 "docs files: 8 files of at most 32768 bytes, 2 of them parts"

  # Every finding is printed, not only the first one.
  df_new
  df_pad docs/SPEC.a.md 32769
  printf '# Two\n' >"$df_root/docs/adr/0001-a.part-2.md"
  df_row two-findings 2 "'docs/SPEC.a.md' has 32769 bytes, over the limit of 32768" \
    "'docs/adr/0001-a.part-2.md' has no link in docs/adr/0001-a.md"

  # The step of check_main runs both checks, whatever the first one finds.
  # df_step <case> <exit> <text>...: the tree in $df_root, valid for
  # instructions_check too before the case edits it.
  df_step_new() {
    df_new
    # shellcheck disable=SC2016 # the backticks are Markdown
    printf '\nAgents: `docs/agents/a.md`.\n' >>"$df_root/AGENTS.md"
    printf '@AGENTS.md\n' >"$df_root/CLAUDE.md"
  }
  df_step() {
    local row="$1" want_rc="$2" want
    shift 2
    df_out="$(CHECK_ROOT="$df_root" step_instructions 2>&1)"
    df_rc=$?
    want="$(printf '%s\n' "$@")"
    if [[ $df_rc -eq $want_rc && "$df_out" == "$want" ]]; then
      echo "ok   docs-files/$row (exit $df_rc as expected, both checks ran)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL docs-files/$row: exit $df_rc, expected $want_rc and the output '$want'; output:"
      # shellcheck disable=SC2001 # every line gets the prefix
      sed 's/^/     | /' <<<"$df_out"
      n_failed=$((n_failed + 1))
    fi
  }
  local df_step_pass
  df_step_new
  df_step_pass="instruction files: AGENTS.md $(wc -c <"$df_root/AGENTS.md") of 16384 bytes, 1 files in docs/agents/"
  df_step step-pass 0 "$df_step_pass" "$df_pass"
  df_step_new
  printf '# B\n' >"$df_root/docs/SPEC-b.md"
  df_step step-docs-fail 1 "$df_step_pass" \
    "FAIL: docs files: 'docs/SPEC-b.md' has no link in AGENTS.md, so no agent finds it (ADR-0012)"
  df_step_new
  rm "$df_root/CLAUDE.md"
  df_step step-instructions-fail 1 \
    "FAIL: instruction files: CLAUDE.md is missing or not a regular file (ADR-0002 part 9)" "$df_pass"
  rm -rf "$df_tmp"
}

selftest_main() {
  # Usage errors stop before the work tree is read or a tool is fetched.
  selftest_parse_args "$@" || return 2
  require_work_tree || return 1
  load_pins || return 1
  # Always re-verify: the fixtures must run against the pinned binaries, not
  # whatever is in .tools/ (cheap; the archives are cached).
  bash "$SELFTEST_ROOT/tools/fetch-tools.sh" || return 1

  # The counters and $out are local here and read and written by
  # selftest_blocks (bash scopes dynamically).
  local n_passed=0 n_failed=0 html_total=0 html_run=0 reflow_total=0 reflow_run=0
  local out log fifo violations suites sig rw_fd
  # The signal traps come first, so no temp file exists before them. PIPE
  # too: a reader of stdout that closes early (| head -n 1) ends the run
  # with SIGPIPE, and the temp directory goes with it.
  for sig in HUP INT TERM PIPE; do
    # shellcheck disable=SC2064 # expand now: the signal name is fixed
    trap "selftest_on_signal $sig" "$sig"
  done
  SELFTEST_TMP_DIR="$(mktemp -d)" || return 1
  # shellcheck disable=SC2064 # expand now: the path is fixed
  trap "rm -rf '$SELFTEST_TMP_DIR'" RETURN
  out="$SELFTEST_TMP_DIR/out"
  # Python exits with 120 when it cannot flush stdout at exit (ENOSPC, EDQUOT,
  # ENOMEM or a closed pipe). Probe the temp file first, so a full or
  # over-quota /tmp is named before 20 fixtures fail with empty output.
  if ! { printf 'x' >"$out" && : >"$out"; } 2>/dev/null; then
    echo "FAIL selftest: cannot write $out; the temp file system is full or over its quota ($(df -h "$(dirname "$out")" | awk 'NR==2 {print $1, $5, "used,", $4, "free"}'))"
    return 1
  fi

  if [[ ${#SELFTEST_ONLY[@]} -eq 0 ]]; then
    selftest_blocks
    echo "selftest: $n_passed passed, $n_failed failed, html fixtures run: $html_run of $html_total, reflow fixtures run: $reflow_run of $reflow_total"
    [[ $n_failed -eq 0 ]]
    return
  fi

  # --only (ADR-0008 part 4): the rows stream to stdout as they finish and
  # tee copies them to a log, so a run stopped at a sweep's budget has
  # already printed every row it finished (a FAIL row before a TIMEOUT
  # among them). After the blocks the log is checked: a row of an
  # unselected suite (a block without its guard) or a selected suite
  # without rows fails the run with exit 2. tee is an ordinary background
  # job reading a FIFO, not a process substitution, so waiting for it by
  # its PID works on every bash (a process substitution's PID is waitable
  # only from bash 5.1 on) and the summary never overtakes a row. The
  # shell opens the FIFO read-write first, so tee's open for reading does
  # not block, then opens it write-only (a reader exists, so that does not
  # block either) and closes the read-write descriptor: the shell must not
  # stay a reader of its own FIFO, or a dead tee (stdout's reader closed,
  # | head -n 1) would leave every write blocked on a full FIFO instead of
  # ending the run with SIGPIPE. tee closes its inherited copy, so the
  # shell's close is its end of input.
  log="$SELFTEST_TMP_DIR/log"
  fifo="$SELFTEST_TMP_DIR/fifo"
  mkfifo "$fifo" || return 1
  exec {rw_fd}<>"$fifo"
  tee "$log" <"$fifo" {rw_fd}>&- &
  SELFTEST_TEE_PID=$!
  exec {SELFTEST_TEE_FD}>"$fifo"
  exec {rw_fd}>&-
  selftest_blocks >&"$SELFTEST_TEE_FD"
  exec {SELFTEST_TEE_FD}>&-
  SELFTEST_TEE_FD=""
  wait "$SELFTEST_TEE_PID"
  SELFTEST_TEE_PID=""
  violations="$(selftest_selection_check "$log")"
  if [[ -n "$violations" ]]; then
    printf '%s\n' "$violations"
    n_failed=$((n_failed + $(grep -c '' <<<"$violations")))
  fi
  suites="$(IFS=,; echo "${SELFTEST_ONLY[*]}")"
  echo "selftest (only $suites): $n_passed passed, $n_failed failed, html fixtures run: $html_run of $html_total, reflow fixtures run: $reflow_run of $reflow_total"
  [[ -z "$violations" ]] || return 2
  [[ $n_failed -eq 0 ]]
}

# selftest_blocks: every fixture case and every block of rows, each block
# guarded by selftest_wants with the suite its rows print (a runner whose
# rows belong to two suites prints them through selftest_rows). Called by
# selftest_main, whose counters and $out it updates.
selftest_blocks() {
  local dir check name kind rc expect leak_fixtures feed_mode search_mode pins_mode inputs_root
  local -a reflow_words
  for dir in "$FIXTURES"/*/*/; do
    dir="${dir%/}"
    # Parameter expansion, not basename and dirname: two forks per case
    # cost about 10 s over the cases even when --only skips them all.
    check="${dir%/*}"
    check="${check##*/}"
    selftest_wants "$check" || continue
    name="${dir##*/}"
    case "$name" in
      pass-*) kind=pass ;;
      fail-*) kind=fail ;;
      *)
        echo "FAIL $check/$name: fixture name must start with pass- or fail-"
        n_failed=$((n_failed + 1))
        continue
        ;;
    esac

    case "$check" in
      html)
        html_total=$((html_total + 1))
        if ! in_github_actions; then
          echo "NOT RUN $check/$name (CI only)"
          continue
        fi
        html_run=$((html_run + 1))
        html_check "$dir" >"$out" 2>&1
        rc=$?
        ;;
      reflow)
        # <dir> is the built tree itself: its HTML pages are loaded at
        # 320 CSS px.
        reflow_total=$((reflow_total + 1))
        if ! in_github_actions; then
          echo "NOT RUN $check/$name (CI only)"
          continue
        fi
        reflow_run=$((reflow_run + 1))
        reflow_words=(no-search)
        [[ -f "$dir/search.txt" ]] && reflow_words=()
        # no-cells: case (7) at 320 CSS px with the script running alone;
        # the cells run on both trees and in the reflow-cells rows
        # (Replikanti/interviewscam#61). no-style: the hand-made trees
        # bring their own CSS, so case (7)'s pinned computed style runs on
        # both trees and in the reflow-style rows
        # (Replikanti/interviewscam#63). no-regions: the region cells run on
        # both trees and in the reflow-region-cells rows
        # (Replikanti/interviewscam#74).
        reflow_check "$dir" "${reflow_words[@]}" no-cells no-style no-regions >"$out" 2>&1
        rc=$?
        ;;
      tokens)
        # <dir> stands in for the repo root: data/tokens.toml plus the
        # assets/, layouts/, static/ and hugo.toml the colour scan reads.
        tokens_check "$dir" >"$out" 2>&1
        rc=$?
        ;;
      links)
        links_check "$dir" >"$out" 2>&1
        rc=$?
        ;;
      literals)
        # <dir> stands in for the repo root: the layouts/, assets/ and
        # static/ the copy check reads.
        literals_check "$dir" >"$out" 2>&1
        rc=$?
        ;;
      fixture-inputs)
        # <dir> stands in for the repo root, whose top-level entries the
        # fixture build classifies; it is read from a copy without its
        # expect.txt, which no repo root has.
        inputs_root="$(mktemp -d)"
        if cp -R "$dir/." "$inputs_root/" && rm -f "$inputs_root/expect.txt"; then
          fixture_inputs "$inputs_root" >"$out" 2>&1
          rc=$?
        else
          echo "copying the fixture failed" >"$out"
          rc=2
        fi
        rm -rf "$inputs_root"
        ;;
      records)
        # Records fixtures run against the real schemas in schema/.
        records_check "$dir" "$SELFTEST_ROOT/schema" >"$out" 2>&1
        rc=$?
        ;;
      schema)
        # Schema fixtures bring their own schema/ to test the validator.
        records_check "$dir" "$dir/schema" >"$out" 2>&1
        rc=$?
        ;;
      site)
        # <dir>/hugo.toml holds params.csp, <dir>/content the records whose
        # artifacts must not appear live in the built tree <dir>/public.
        # The built pins (M4 PR 3 fix round 5) run only in a case with a
        # built-pins.txt: every other case's files are hand-made, no build.
        pins_mode=no-built-pins
        [[ -f "$dir/built-pins.txt" ]] && pins_mode=""
        site_check "$dir" "$SELFTEST_ROOT/schema" "$dir/public" "$pins_mode" >"$out" 2>&1
        rc=$?
        ;;
      render)
        # Laid out like the site fixtures: <dir>/content holds the records,
        # <dir>/public the hand-written built pages that pin the markup
        # contract the record templates implement (ADR-0004). An optional
        # <dir>/fixtures stands in for tests/fixtures in the fixture-leak
        # check of the production run. The feed rules (11 to 13) run only
        # in a case with a feed.txt, which holds a public/feed.json and a
        # public/data-feed/ page (or proves one missing), and the search
        # rules (15 and 16) only in a case with a search.txt, which holds a
        # public/a-z/ page, the Home search form and its hidden result
        # sections: the other cases pin
        # the page contract alone, as both builds of check.sh always run
        # the feed and search rules.
        leak_fixtures=""
        [[ -d "$dir/fixtures" ]] && leak_fixtures="$dir/fixtures"
        feed_mode=no-feed
        [[ -f "$dir/feed.txt" ]] && feed_mode=""
        search_mode=no-search
        [[ -f "$dir/search.txt" ]] && search_mode=""
        # Rule 17 (the exact trees of a report page, M4 PR 4) only in a
        # case with a report-pins.txt, which holds real built report pages:
        # the other cases' hand-made report pages predate those templates.
        pins_mode=no-report-pins
        [[ -f "$dir/report-pins.txt" ]] && pins_mode=""
        # Rule 18 (the intake forms, M5b PR 3) only in a case with an
        # intake.txt, which holds the real built intake and result pages.
        intake_mode=no-intake
        [[ -f "$dir/intake.txt" ]] && intake_mode=""
        render_check "$dir" "$SELFTEST_ROOT/schema" "$dir/public" "$leak_fixtures" \
          "$feed_mode" "$search_mode" "$pins_mode" "$intake_mode" >"$out" 2>&1
        rc=$?
        ;;
      lighthouse)
        # Synthetic reports holding only the fields the score gate reads.
        sitecheck lighthouse --reports "$dir" \
          --version "$LIGHTHOUSE_FIXTURE_VERSION" >"$out" 2>&1
        rc=$?
        ;;
      tree)
        # <dir>/lock.json is a resolved tree (the guard rejects the real
        # lockfile name) and <dir>/pin.txt the digest the case pins.
        sitecheck tree-digest "$dir/lock.json" \
          --expect "$(head -n 1 "$dir/pin.txt" 2>/dev/null)" >"$out" 2>&1
        rc=$?
        ;;
      records-repo)
        # <dir> is a fake records repo (ADR-0007 part 5): run in its own git
        # work tree against a throwaway public checkout, with the fixture
        # pin of its workflows set to that checkout's HEAD.
        records_repo_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$SELFTEST_ROOT/tools/pins.env" case "$dir" >"$out" 2>&1
        rc=$?
        ;;
      pin)
        # Run as one batch below (pin_runner): every case in one process.
        continue
        ;;
      guard)
        # <dir> stands in for the repo root. An optional env.txt holds
        # HUGO_* overrides for the run, to prove the guard reads the
        # effective Hugo config.
        if ! guard_env "$dir"; then
          echo "FAIL $check/$name: env.txt may only hold HUGO_<NAME>=<value> lines"
          n_failed=$((n_failed + 1))
          continue
        fi
        (
          for line in "${GUARD_ENV[@]}"; do
            export "${line?}"
          done
          guard_check "$dir"
        ) >"$out" 2>&1
        rc=$?
        ;;
      *)
        echo "FAIL $check/$name: no check is mapped to fixture directory '$check'"
        n_failed=$((n_failed + 1))
        continue
        ;;
    esac

    # Exit 120 is Python's "could not flush stdout at exit": the output file
    # is on a full or over-quota filesystem (or the pipe closed). The
    # message itself went to the same failing file ($out, 2>&1), so name the
    # cause here instead of printing an empty output.
    if [[ $rc -eq 120 ]]; then
      echo "FAIL $check/$name: exit 120, the check could not write its output to $out ($(df -h "$(dirname "$out")" | awk 'NR==2 {print $1, $5, "used,", $4, "free"}')); the temp file system is full or over its quota, or the output pipe closed; free space and rerun"
      n_failed=$((n_failed + 1))
      continue
    fi

    if [[ "$kind" == pass ]]; then
      expect=""
      [[ -s "$dir/expect.txt" ]] && expect="$(head -n 1 "$dir/expect.txt")"
      if [[ $rc -eq 0 && -n "$expect" ]] && ! grep -qF -- "$expect" "$out"; then
        echo "FAIL $check/$name: passed but without the expected output '$expect'; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      elif [[ $rc -eq 0 ]]; then
        echo "ok   $check/$name${expect:+ (passed with: $expect)}"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL $check/$name: expected exit 0, got $rc; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
      continue
    fi

    if [[ ! -s "$dir/expect.txt" ]]; then
      echo "FAIL $check/$name: missing or empty expect.txt"
      n_failed=$((n_failed + 1))
      continue
    fi
    expect="$(head -n 1 "$dir/expect.txt")"
    if [[ $rc -eq 0 ]]; then
      echo "FAIL $check/$name: expected a failure, the check passed; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qF -- "$expect" "$out"; then
      echo "FAIL $check/$name: failed (exit $rc) but without the expected reason '$expect'; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   $check/$name (failed as expected: $expect)"
      n_passed=$((n_passed + 1))
    fi
  done

  if selftest_wants wiring; then
    # Wiring: check_main must run the production render step, and that step
    # must run the fixture-leak check (--fixtures tests/fixtures), which no
    # fixture can prove. declare -f prints check_main without comments, so a
    # commented-out or deleted step line is missing; a stub sitecheck in a
    # subshell prints the arguments step_render passes, so dropping the flag
    # turns the self-test red too.
    local render_args
    render_args="$(sitecheck() { printf '%s\n' "$@"; }; step_render)"
    if ! grep -qE '^ *run_step "render \(D6, D7, D10, structured data\)" step_render;?$' <<<"$(declare -f check_main)"; then
      echo "FAIL wiring/render-step: check_main in tools/check.sh does not run" \
        "the production render step (run_step \"render (...)\" step_render)"
      n_failed=$((n_failed + 1))
    elif awk -v want="$CHECK_ROOT/tests/fixtures" \
        'prev == "--fixtures" && $0 == want { found = 1 } { prev = $0 } END { exit !found }' \
        <<<"$render_args"; then
      echo "ok   wiring/render-fixture-leak (check_main runs step_render, which passes --fixtures tests/fixtures)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/render-fixture-leak: step_render in tools/check.sh does not pass" \
        "--fixtures \"\$CHECK_ROOT/tests/fixtures\" to sitecheck render (the fixture-leak check)"
      n_failed=$((n_failed + 1))
    fi

    # Wiring: both builds run the feed rules (render rules 11 to 13): neither
    # step_render nor step_render_fixtures, run against a stub sitecheck,
    # passes --no-feed, and check_main runs the fixture-build render step.
    local feed_args
    feed_args="$(sitecheck() { printf '%s\n' "$@"; }; step_render; step_render_fixtures)"
    if ! grep -qE '^ *run_step "render \(fixture build\)" step_render_fixtures;?$' <<<"$(declare -f check_main)"; then
      echo "FAIL wiring/render-feed-rules: check_main in tools/check.sh does not run" \
        "the fixture-build render step (run_step \"render (fixture build)\" step_render_fixtures)"
      n_failed=$((n_failed + 1))
    elif [[ "$(grep -c '^render$' <<<"$feed_args")" != 2 ]] || grep -qx -- '--no-feed' <<<"$feed_args"; then
      echo "FAIL wiring/render-feed-rules: step_render or step_render_fixtures in" \
        "tools/check.sh does not run sitecheck render with the feed rules (it passes --no-feed)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/render-feed-rules (both render steps run rules 11 to 13; no --no-feed)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both site steps check the built pins (M4 PR 3 fix round 5):
    # check_main runs step_site and step_site_fixtures, and neither, run
    # against a stub sitecheck, passes --no-built-pins.
    local pins_args
    pins_args="$(sitecheck() { printf '%s\n' "$@"; }; step_site; step_site_fixtures)"
    if ! grep -qE '^ *run_step "site \(third-party, CSP, defang\)" step_site;?$' <<<"$(declare -f check_main)" \
        || ! grep -qE '^ *run_step "site \(fixture build\)" step_site_fixtures;?$' <<<"$(declare -f check_main)"; then
      echo "FAIL wiring/site-built-pins: check_main in tools/check.sh does not run" \
        "both site steps (step_site and step_site_fixtures)"
      n_failed=$((n_failed + 1))
    elif [[ "$(grep -c '^site$' <<<"$pins_args")" != 2 ]] \
        || grep -qx -- '--no-built-pins' <<<"$pins_args"; then
      echo "FAIL wiring/site-built-pins: step_site or step_site_fixtures in tools/check.sh" \
        "does not run sitecheck site with the built pins (it passes --no-built-pins)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/site-built-pins (both site steps check the built pins; no --no-built-pins)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: the pixel check of the link preview cards (site rule (o),
    # ADR-0009 part 6) runs on the fixture build and on no other site step:
    # step_site_fixtures, run against a stub sitecheck, passes
    # --preview-pixels; step_site and step_records_site do not.
    local pixel_fixture pixel_other
    # shellcheck disable=SC2317,SC2329 # step_site_fixtures calls the stub
    pixel_fixture="$(sitecheck() { printf '%s\n' "$@"; }; step_site_fixtures)"
    pixel_other="$(sitecheck() { printf '%s\n' "$@"; }; RECORDS_SITE=/x; step_site; step_records_site)"
    if ! grep -qx -- '--preview-pixels' <<<"$pixel_fixture" \
        || [[ "$(grep -c '^site$' <<<"$pixel_other")" != 2 ]] \
        || grep -qx -- '--preview-pixels' <<<"$pixel_other"; then
      echo "FAIL wiring/site-preview-pixels: step_site_fixtures in tools/check.sh does not" \
        "pass --preview-pixels to sitecheck site, or step_site or step_records_site does"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/site-preview-pixels (the fixture build's site step checks the card pixels; the production and records steps do not)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring (Replikanti/interviewscam#44 PR 3, ADR-0009 part 7): the
    # fixture build's site step compares the committed fixture copies of
    # the cards with that build (--preview-copies, followed by this
    # checkout's tests/fixtures); the production and records steps do not.
    if ! grep -qx -- '--preview-copies' <<<"$pixel_fixture" \
        || [[ "$(grep -A1 -x -- '--preview-copies' <<<"$pixel_fixture" | tail -n 1)" != "$CHECK_ROOT/tests/fixtures" ]] \
        || grep -qx -- '--preview-copies' <<<"$pixel_other"; then
      echo "FAIL wiring/site-preview-copies: step_site_fixtures in tools/check.sh does not" \
        "pass --preview-copies \$CHECK_ROOT/tests/fixtures to sitecheck site, or step_site or step_records_site passes it"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/site-preview-copies (the fixture build's site step compares the fixture copies of the cards; the production and records steps do not)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both builds run the search rules (render rules 15 and 16, ADR-0005 part
    # 6), the --no-feed precedent: neither step_render nor
    # step_render_fixtures, run against a stub sitecheck, passes --no-search,
    # and check_main runs both render steps (the two lines above prove the
    # step lines; this one repeats the check so it stands alone).
    local search_args
    search_args="$(sitecheck() { printf '%s\n' "$@"; }; step_render; step_render_fixtures)"
    if ! grep -qE '^ *run_step "render \(D6, D7, D10, structured data\)" step_render;?$' <<<"$(declare -f check_main)" \
        || ! grep -qE '^ *run_step "render \(fixture build\)" step_render_fixtures;?$' <<<"$(declare -f check_main)"; then
      echo "FAIL wiring/render-search-rules: check_main in tools/check.sh does not run" \
        "both render steps (step_render and step_render_fixtures)"
      n_failed=$((n_failed + 1))
    elif [[ "$(grep -c '^render$' <<<"$search_args")" != 2 ]] \
        || grep -qx -- '--no-search' <<<"$search_args"; then
      echo "FAIL wiring/render-search-rules: step_render or step_render_fixtures in" \
        "tools/check.sh does not run sitecheck render with the search rules (it passes --no-search)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/render-search-rules (both render steps run rules 15 and 16; no --no-search)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both builds run rule 17, the exact trees of the report pages
    # (M4 PR 4): neither render step, run against a stub sitecheck, passes
    # --no-report-pins (check_main runs both steps, proven above).
    local report_pins_args
    report_pins_args="$(sitecheck() { printf '%s\n' "$@"; }; step_render; step_render_fixtures)"
    if [[ "$(grep -c '^render$' <<<"$report_pins_args")" != 2 ]] \
        || grep -qx -- '--no-report-pins' <<<"$report_pins_args"; then
      echo "FAIL wiring/render-report-pins: step_render or step_render_fixtures in" \
        "tools/check.sh does not run sitecheck render with rule 17 (it passes --no-report-pins)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/render-report-pins (both render steps run rule 17; no --no-report-pins)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both builds run rule 18, the intake forms and their result
    # pages (M5b PR 3): neither render step, run against a stub sitecheck,
    # passes --no-intake (check_main runs both steps, proven above).
    local intake_args
    intake_args="$(sitecheck() { printf '%s\n' "$@"; }; step_render; step_render_fixtures)"
    if [[ "$(grep -c '^render$' <<<"$intake_args")" != 2 ]] \
        || grep -qx -- '--no-intake' <<<"$intake_args"; then
      echo "FAIL wiring/render-intake-rules: step_render or step_render_fixtures in" \
        "tools/check.sh does not run sitecheck render with rule 18 (it passes --no-intake)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/render-intake-rules (both render steps run rule 18; no --no-intake)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both reflow steps run case (8), the search outcome proof (M4 PR
    # 4, ADR-0005 part 6): check_main runs step_reflow, and step_reflow, run
    # against a stub sitecheck and a stub Chrome on PATH, calls sitecheck
    # reflow twice without --no-search.
    local reflow_args reflow_bin
    reflow_bin="$(mktemp -d)"
    printf '#!/bin/sh\nexit 0\n' >"$reflow_bin/google-chrome"
    chmod +x "$reflow_bin/google-chrome"
    reflow_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_reflow)"
    rm -rf "$reflow_bin"
    if ! grep -qE '^ *run_step "reflow' <<<"$(declare -f check_main)" \
        || ! grep -q 'step_reflow' <<<"$(declare -f check_main)"; then
      echo "FAIL wiring/reflow-search-case: check_main in tools/check.sh does not run step_reflow"
      n_failed=$((n_failed + 1))
    elif [[ "$(grep -c '^reflow$' <<<"$reflow_args")" != 2 ]] \
        || grep -qx -- '--no-search' <<<"$reflow_args"; then
      echo "FAIL wiring/reflow-search-case: step_reflow in tools/check.sh does not run" \
        "sitecheck reflow on both trees with case (8) (it passes --no-search)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/reflow-search-case (both reflow steps run case (8); no --no-search)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: every reflow step runs case (7)'s cells (Replikanti/
    # interviewscam#61): step_reflow (both trees) and step_records_reflow
    # (the records' production tree), each against a stub sitecheck and a
    # stub Chrome on PATH, call sitecheck reflow 2 and 1 times, never with
    # --no-reveal-cells.
    local cells_args cells_records_args
    reflow_bin="$(mktemp -d)"
    printf '#!/bin/sh\nexit 0\n' >"$reflow_bin/google-chrome"
    chmod +x "$reflow_bin/google-chrome"
    cells_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_reflow)"
    cells_records_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_records_reflow)"
    rm -rf "$reflow_bin"
    if [[ "$(grep -c '^reflow$' <<<"$cells_args")" != 2 \
        || "$(grep -c '^reflow$' <<<"$cells_records_args")" != 1 ]] \
        || grep -qx -- '--no-reveal-cells' <<<"$cells_args" \
        || grep -qx -- '--no-reveal-cells' <<<"$cells_records_args"; then
      echo "FAIL wiring/reflow-reveal-cells: step_reflow or step_records_reflow in" \
        "tools/check.sh does not run sitecheck reflow with case (7)'s cells (2 and 1" \
        "calls, none with --no-reveal-cells)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/reflow-reveal-cells (step_reflow 2 calls, step_records_reflow 1, none with --no-reveal-cells)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: both trees run every region cell (Replikanti/
    # interviewscam#74) and records mode the base cell and the two wide
    # ones (Replikanti/interviewscam#82, ADR-0007 part 1): step_reflow calls
    # sitecheck reflow twice, with neither --no-region-cells nor
    # --wide-region-cells, and step_records_reflow once, with
    # --wide-region-cells once and no --no-region-cells, each against a
    # stub sitecheck and a stub Chrome on PATH.
    local region_args region_records_args
    reflow_bin="$(mktemp -d)"
    printf '#!/bin/sh\nexit 0\n' >"$reflow_bin/google-chrome"
    chmod +x "$reflow_bin/google-chrome"
    region_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_reflow)"
    region_records_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_records_reflow)"
    if [[ "$(grep -c '^reflow$' <<<"$region_args")" != 2 \
        || "$(grep -c '^reflow$' <<<"$region_records_args")" != 1 \
        || "$(grep -cx -- '--wide-region-cells' <<<"$region_records_args")" != 1 ]] \
        || grep -qx -- '--no-region-cells' <<<"$region_records_args" \
        || grep -qx -- '--no-region-cells' <<<"$region_args" \
        || grep -qx -- '--wide-region-cells' <<<"$region_args"; then
      echo "FAIL wiring/reflow-region-cells: step_reflow in tools/check.sh does not run" \
        "sitecheck reflow twice with every region cell, or step_records_reflow not once with" \
        "the wide ones (--wide-region-cells, no --no-region-cells)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/reflow-region-cells (step_reflow 2 calls with every cell, step_records_reflow 1 with --wide-region-cells)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: records mode's reflow call, whole (Replikanti/interviewscam#82):
    # under the same stubs, step_records_reflow's argv is exactly reflow,
    # --chrome, the stub Chrome, --wide-region-cells and the production
    # tree, so a flag added, dropped or moved fails.
    local records_want
    records_want="$(printf '%s\n' reflow --chrome "$reflow_bin/google-chrome" \
      --wide-region-cells "$CHECK_ROOT/public")"
    if [[ "$region_records_args" != "$records_want" ]]; then
      echo "FAIL wiring/records-reflow-argv: step_records_reflow in tools/check.sh calls" \
        "sitecheck with $(tr '\n' ' ' <<<"$region_records_args"), not" \
        "$(tr '\n' ' ' <<<"$records_want")"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/records-reflow-argv (reflow --chrome <chrome> --wide-region-cells <public>)"
      n_passed=$((n_passed + 1))
    fi
    rm -rf "$reflow_bin"

    # Wiring: reflow_check refuses a word it does not know (Replikanti/
    # interviewscam#82): `wide-region` returns 2 with the FAIL line that
    # lists the five words, and calls no sitecheck.
    local word_out word_rc
    word_out="$(sitecheck() { echo "called"; }; reflow_check "$CHECK_ROOT/public" wide-region 2>&1)"
    word_rc=$?
    if [[ $word_rc -ne 2 || "$word_out" != "FAIL: reflow_check: unknown word 'wide-region' (no-search, no-cells, no-style, no-regions, wide-regions)" ]]; then
      echo "FAIL wiring/reflow-check-unknown-word: reflow_check wide-region returned $word_rc" \
        "with $(tr '\n' '|' <<<"$word_out")"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/reflow-check-unknown-word (return 2, the five words listed)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: every reflow step runs case (7)'s pinned computed style
    # (Replikanti/interviewscam#63): step_reflow (both trees) and
    # step_records_reflow (the records' production tree), each against a
    # stub sitecheck and a stub Chrome on PATH, call sitecheck reflow 2 and
    # 1 times, never with --no-style-baseline.
    local style_args style_records_args
    reflow_bin="$(mktemp -d)"
    printf '#!/bin/sh\nexit 0\n' >"$reflow_bin/google-chrome"
    chmod +x "$reflow_bin/google-chrome"
    style_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_reflow)"
    style_records_args="$(sitecheck() { printf '%s\n' "$@"; }; PATH="$reflow_bin:$PATH" step_records_reflow)"
    rm -rf "$reflow_bin"
    if [[ "$(grep -c '^reflow$' <<<"$style_args")" != 2 \
        || "$(grep -c '^reflow$' <<<"$style_records_args")" != 1 ]] \
        || grep -qx -- '--no-style-baseline' <<<"$style_args" \
        || grep -qx -- '--no-style-baseline' <<<"$style_records_args"; then
      echo "FAIL wiring/reflow-style-baseline: step_reflow or step_records_reflow in" \
        "tools/check.sh does not run sitecheck reflow with case (7)'s pinned style (2 and 1" \
        "calls, none with --no-style-baseline)"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/reflow-style-baseline (step_reflow 2 calls, step_records_reflow 1, none with --no-style-baseline)"
      n_passed=$((n_passed + 1))
    fi

    # Wiring: the Chrome warm-up starts right after fetch-tools in both modes
    # and before the first reflow, and both reflow steps join it first thing
    # (ADR-0003 part 6, #26); its wait and the launch budget keep their
    # values, so the warm-up cannot shorten or lengthen the backstop.
    local ww_bad="" ww_f ww_s ww_r ww_fn
    for ww_fn in check_main check_records_main; do
      ww_f="$(declare -f "$ww_fn" | grep -nE '^ *run_step fetch-tools step_fetch;?$' | cut -d: -f1)"
      ww_s="$(declare -f "$ww_fn" | grep -nE '^ *warm_chrome_start;?$' | cut -d: -f1)"
      ww_r="$(declare -f "$ww_fn" | grep -nE 'step_(records_)?reflow' | cut -d: -f1)"
      if [[ -z "$ww_f" || -z "$ww_s" || -z "$ww_r" || "$ww_s" != "$((ww_f + 1))" || "$ww_s" -ge "$ww_r" ]]; then
        ww_bad+=" $ww_fn: fetch-tools line '$ww_f', warm_chrome_start line '$ww_s', reflow line '$ww_r' (want the start on the line after fetch-tools and before the reflow step);"
      fi
    done
    for ww_fn in step_reflow step_records_reflow; do
      if [[ "$(declare -f "$ww_fn" | sed -n 3p | tr -d ' ')" != 'warm_chrome_finish;' ]]; then
        ww_bad+=" $ww_fn does not call warm_chrome_finish first;"
      fi
    done
    if ! grep -qE 'WARM_CHROME_WAIT:-20[}]' <<<"$(declare -f warm_chrome_finish)" \
        || ! grep -qxF 'REFLOW_LAUNCH_TIMEOUT = 75' "$SELFTEST_ROOT/tools/sitecheck.py"; then
      ww_bad+=" WARM_CHROME_WAIT is not 20 by default or REFLOW_LAUNCH_TIMEOUT is not 75;"
    fi
    if [[ -z "$ww_bad" ]]; then
      echo "ok   wiring/reflow-warmup-order (start right after fetch-tools in both modes, join first in both reflow steps; wait 20, launch budget 75)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/reflow-warmup-order:$ww_bad"
      n_failed=$((n_failed + 1))
    fi

    # Wiring: sitecheck takes no abbreviated option (allow_abbrev=False on
    # every parser), so the grep for --no-feed above sees every form that
    # switches the feed rules off: argparse would read --no or --no-f as
    # --no-feed (M3 PR 8 review 2). Two halves. The parsers come from the
    # code (review2 3): the tree build_parser returns is walked, every long
    # option of every parser (--help included, so no parser is skipped) is
    # given cut by one character as `--opt=x` with its required flags off,
    # and each must stay an unrecognized argument; and every
    # ArgumentParser(...) and add_parser(...) call in tools/sitecheck.py,
    # inside build_parser or not, must pass allow_abbrev=False. Then the real
    # command line: render --no on a feed case, reflow --launch (for
    # --launch-timeout) and the top-level --he (for --help, exit 0) must each
    # be a usage error, exit 2. -B as above.
    local abbrev_case abbrev_rc abbrev_bad="" abbrev_tree=""
    local abbrev_dir="$FIXTURES/render/fail-feed-missing"
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import argparse
import ast
import contextlib
import importlib.util
import io
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)


def walk(parser, name):
    yield name, parser
    for action in parser._actions:
        if isinstance(action, argparse._SubParsersAction):
            for sub_name, sub in action.choices.items():
                yield from walk(sub, f"{name} {sub_name}")


bad, parsers, options = [], 0, 0
for name, parser in walk(sitecheck.build_parser(), "sitecheck"):
    parsers += 1
    for action in parser._actions:
        action.required = False  # only the abbreviation can fail the parse
    for option in sorted({o for a in parser._actions for o in a.option_strings
                          if o.startswith("--")}):
        options += 1
        arg = option[:-1] + "=x"
        try:
            with contextlib.redirect_stdout(io.StringIO()), \
                    contextlib.redirect_stderr(io.StringIO()):
                extras = parser.parse_known_args([arg])[1]
        except SystemExit:
            extras = None
        if extras != [arg]:
            bad.append(f"{name} {arg} (read as {option})")

calls = 0
tree = ast.parse(open(sys.argv[1], encoding="utf-8").read())
for item in ast.walk(tree):
    if not isinstance(item, ast.Call):
        continue
    func = item.func
    called = func.attr if isinstance(func, ast.Attribute) else getattr(func, "id", None)
    if called not in ("ArgumentParser", "add_parser"):
        continue
    calls += 1
    if not any(k.arg == "allow_abbrev" and isinstance(k.value, ast.Constant)
               and k.value.value is False for k in item.keywords):
        bad.append(f"{called}(...) at tools/sitecheck.py:{item.lineno} "
                   "without allow_abbrev=False")
if parsers < 2 or calls < parsers:
    bad.append(f"walked {parsers} parsers, found {calls} parser calls")
for line in bad:
    print(f"bad: {line}")
print(f"tree: {parsers} parsers, {options} long options, {calls} parser calls")
PY
    abbrev_tree="$(sed -n 's/^tree: //p' "$out")"
    if grep -q '^bad: ' "$out" || [[ -z "$abbrev_tree" ]]; then
      abbrev_bad+=" $(grep '^bad: ' "$out" | sed 's/^bad: //' | paste -sd ';' -)"
      [[ -n "$abbrev_tree" ]] || abbrev_bad+=" (the tree walk did not finish: $(tail -n 1 "$out"))"
    fi
    for abbrev_case in render reflow top; do
      case "$abbrev_case" in
        render) sitecheck render --records "$abbrev_dir" --schemas "$SELFTEST_ROOT/schema" \
          --no "$abbrev_dir/public" >"$out" 2>&1 ;;
        reflow) sitecheck reflow --chrome /nonexistent --launch 1 "$abbrev_dir/public" \
          >"$out" 2>&1 ;;
        top) sitecheck --he >"$out" 2>&1 ;;
      esac
      abbrev_rc=$?
      if [[ $abbrev_rc -ne 2 ]] || { [[ $abbrev_case != top ]] \
          && ! grep -qF 'unrecognized arguments: --' "$out"; }; then
        abbrev_bad+=" $abbrev_case (exit $abbrev_rc)"
      fi
    done
    if [[ -z "$abbrev_bad" ]]; then
      echo "ok   wiring/sitecheck-no-abbreviations ($abbrev_tree, none abbreviable;" \
        "render --no, reflow --launch and --he are usage errors)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/sitecheck-no-abbreviations: sitecheck accepted an abbreviated option:$abbrev_bad;" \
        "every argparse parser in tools/sitecheck.py needs allow_abbrev=False"
      n_failed=$((n_failed + 1))
    fi

    # Wiring: check_main runs the worker step (ADR-0006 part 2) on the repo
    # root, which no fixture directory can prove, and worker_check fails on a
    # failed, an erroring and a skipped case, an expected failure, an
    # unexpected success and on a run of none: each branch
    # runs on a temporary root holding one tests/worker/test_x.py.
    # shellcheck disable=SC2016 # the patterns match a literal $CHECK_ROOT
    if grep -qE '^ *run_step "worker \(intake Worker and deploy tool\)" step_worker;?$' <<<"$(declare -f check_main)" \
        && grep -qE '^ *worker_check "\$CHECK_ROOT";?$' <<<"$(declare -f step_worker)"; then
      echo "ok   wiring/worker-step (check_main runs step_worker on the repo root)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/worker-step: check_main in tools/check.sh does not run" \
        "step_worker, or step_worker does not check \"\$CHECK_ROOT\""
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants worker-check; then
    local wk_root wk_case wk_body wk_out wk_rc wk_line
    for wk_case in pass fail error skip xfail xpass none; do
      wk_root="$(mktemp -d)"
      mkdir -p "$wk_root/tests/worker"
      case "$wk_case" in
        pass) wk_body='    def test_a(self): pass' ;;
        fail) wk_body='    def test_a(self): self.fail("x")' ;;
        error) wk_body='    def test_a(self): raise RuntimeError("x")' ;;
        skip) wk_body=$'    def test_a(self): pass\n    def test_b(self): self.skipTest("x")' ;;
        xfail) wk_body=$'    def test_a(self): pass\n    @unittest.expectedFailure\n    def test_b(self): self.fail("x")' ;;
        xpass) wk_body=$'    def test_a(self): pass\n    @unittest.expectedFailure\n    def test_b(self): pass' ;;
        none) wk_body='    pass' ;;
      esac
      printf 'import unittest\nclass T(unittest.TestCase):\n%s\n' "$wk_body" >"$wk_root/tests/worker/test_x.py"
      wk_out="$(worker_check "$wk_root" 2>&1)"
      wk_rc=$?
      rm -rf "$wk_root"
      if [[ "$wk_case" == pass && $wk_rc -eq 0 && "$wk_out" == *"worker checked: 1 cases"* ]] \
          || [[ "$wk_case" != pass && $wk_rc -ne 0 && "$wk_out" != *"worker checked:"* ]]; then
        echo "ok   worker-check/$wk_case (exit $wk_rc)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL worker-check/$wk_case: exit $wk_rc; output:"
        while IFS= read -r wk_line; do echo "     | $wk_line"; done <<<"$wk_out"
        n_failed=$((n_failed + 1))
      fi
    done
  fi

  if selftest_wants wiring; then
    # Wiring: check_main must run the literals step (ADR-0004 part 13), which
    # the fixtures above prove only through literals_check.
    # shellcheck disable=SC2016 # the patterns match a literal $CHECK_ROOT
    if grep -qE '^ *run_step "literals \(fixed copy only from data/labels\.toml\)" step_literals;?$' <<<"$(declare -f check_main)" \
        && grep -qE '^ *literals_check "\$CHECK_ROOT";?$' <<<"$(declare -f step_literals)"; then
      echo "ok   wiring/literals-step (check_main runs step_literals on the repo root)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/literals-step: check_main in tools/check.sh does not run" \
        "step_literals, or step_literals does not check \"\$CHECK_ROOT\""
      n_failed=$((n_failed + 1))
    fi

    # Wiring: check_main must check the instruction files of the repo root
    # (ADR-0002 part 9), which the instructions rows prove only through
    # instructions_check on small trees.
    # shellcheck disable=SC2016 # the pattern matches a literal $CHECK_ROOT
    if grep -qE '^ *run_step "instruction files \(sizes, map\)" step_instructions;?$' <<<"$(declare -f check_main)" \
        && grep -qE '^ *instructions_check "\$CHECK_ROOT";?$' <<<"$(declare -f step_instructions)"; then
      echo "ok   wiring/instructions-step (check_main runs step_instructions on the repo root)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/instructions-step: check_main in tools/check.sh does not run" \
        "step_instructions, or step_instructions does not check \"\$CHECK_ROOT\""
      n_failed=$((n_failed + 1))
    fi

    # Wiring: hugo_build passes --panicOnWarning, so a warnf message fails
    # the build instead of rendering; literals exempts warnf arguments only
    # because of it (and bans try, the one function that catches a warning).
    if grep -qE '(^| )--panicOnWarning( |$)' <<<"$(declare -f hugo_build)"; then
      echo "ok   wiring/hugo-build-panic-on-warning (hugo_build passes --panicOnWarning)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/hugo-build-panic-on-warning: hugo_build in tools/check.sh does not" \
        "pass --panicOnWarning, so a warnf message could render (literals exempts it)"
      n_failed=$((n_failed + 1))
    fi

    # Wiring (review3 A2): the build's whole command line and environment.
    # hugo_build is compared with this pinned copy as bash itself prints both
    # (declare -f, so the bash version does not matter and a later
    # redefinition counts), so a flag such as --config or an assignment added
    # to it fails here; check_main builds only through step_build, and the
    # fixture build only through hugo_build. Then the refusal runs: a HUGO*
    # name outside the four tool variables, a valid one and one bash cannot
    # declare, stops hugo_build before Hugo starts, and the four pass.
    # The two names are built at run time: the guard scans this file's text
    # for HUGO* names.
    local hugo_build_want hugo_build_pinned build_out_valid build_out_dot build_out_ok
    local hx=HUGO
    hugo_build_want="$(cat <<'PINNED'
hugo_build() {
  local entry name
  while IFS= read -r -d '' entry; do
    name="${entry%%=*}"
    case "$name" in
      HUGO_BIN | HUGO_VERSION | HUGO_URL | HUGO_SHA256) ;;
      HUGO*)
        echo "hugo_build: the environment holds $name, which Hugo reads as config; only HUGO_BIN, HUGO_VERSION, HUGO_URL and HUGO_SHA256 may be set" >&2
        return 1
        ;;
    esac
  done < <(env -0)
  if [[ ! -x "$HUGO_BIN" ]]; then
    echo "hugo not found at $HUGO_BIN; run tools/fetch-tools.sh" >&2
    return 1
  fi
  "$HUGO_BIN" --source "$1" --gc --minify --panicOnWarning \
    --cleanDestinationDir --destination "$2"
}
step_build() { hugo_build "$CHECK_ROOT" "$CHECK_ROOT/public"; }
PINNED
  )"
    hugo_build_pinned="$(eval "$hugo_build_want"; declare -f hugo_build step_build)"
    build_out_valid="$(export "${hx}xTITLE=x"; HUGO_BIN=/nonexistent hugo_build /nonexistent /nonexistent 2>&1)"
    # shellcheck disable=SC2016 # $1 expands in the child bash
    build_out_dot="$(env "${hx}.TITLE=x" HUGO_BIN=/nonexistent bash -c \
      'source "$1"; hugo_build /nonexistent /nonexistent' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    # shellcheck disable=SC2016 # $1 expands in the child bash
    build_out_ok="$(env HUGO_VERSION=x HUGO_URL=x HUGO_SHA256=x HUGO_BIN=/nonexistent \
      bash -c 'source "$1"; hugo_build /nonexistent /nonexistent' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    # shellcheck disable=SC2016 # the patterns match literal variable names
    if [[ "$(declare -f hugo_build step_build)" != "$hugo_build_pinned" ]]; then
      echo "FAIL wiring/hugo-build-pinned: hugo_build or step_build in tools/check.sh differs from the copy pinned in tools/selftest.sh"
      n_failed=$((n_failed + 1))
    elif ! grep -qE '^ *run_step build step_build;?$' <<<"$(declare -f check_main)" \
        || ! grep -qE '^ *hugo_build "\$FIXTURE_SITE" "\$FIXTURE_PUBLIC"( \|\| return 1)?;?$' <<<"$(declare -f step_fixture_build)"; then
      echo "FAIL wiring/hugo-build-pinned: check_main does not build through step_build, or step_fixture_build not through hugo_build"
      n_failed=$((n_failed + 1))
    else
      echo "ok   wiring/hugo-build-pinned (hugo_build and step_build equal the pinned copy; both trees build through them)"
      n_passed=$((n_passed + 1))
    fi
    if [[ "$build_out_valid" == "hugo_build: the environment holds ${hx}xTITLE,"* \
        && "$build_out_dot" == "hugo_build: the environment holds ${hx}.TITLE,"* \
        && "$build_out_ok" == "hugo not found at /nonexistent;"* ]]; then
      echo "ok   wiring/hugo-build-env (${hx}xTITLE and ${hx}.TITLE stop hugo_build; HUGO_BIN, HUGO_VERSION, HUGO_URL and HUGO_SHA256 pass)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/hugo-build-env: got '$build_out_valid', '$build_out_dot' and '$build_out_ok'"
      n_failed=$((n_failed + 1))
    fi

    # Wiring: outside a git work tree check.sh and selftest.sh stop at once
    # with one message (the guard reads git; QA note of review round 2).
    local tree_root tree_out
    tree_root="$(mktemp -d)"
    if tree_out="$(CHECK_ROOT="$tree_root" require_work_tree 2>&1)"; then
      echo "FAIL wiring/work-tree-required: require_work_tree passed outside a git work tree"
      n_failed=$((n_failed + 1))
    elif [[ "$tree_out" == "FAIL: check.sh needs a git work tree (guard reads git)"* ]] \
        && grep -qE '^ *require_work_tree \|\| return 1;?$' <<<"$(declare -f check_main)" \
        && grep -qE '^ *require_work_tree \|\| return 1;?$' <<<"$(declare -f selftest_main)"; then
      echo "ok   wiring/work-tree-required (check_main and selftest_main stop outside a git work tree with one message)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/work-tree-required: require_work_tree printed '$tree_out', or check_main or selftest_main does not call it first"
      n_failed=$((n_failed + 1))
    fi
    rmdir "$tree_root"

    # Wiring (Replikanti/interviewscam#40): check.sh runs the self-test
    # without arguments, so CI never runs a --only selection and every
    # suite stays in the check job. declare -f prints the body without
    # comments; it must be exactly the one command.
    # shellcheck disable=SC2016 # the pattern matches a literal $CHECK_ROOT
    if [[ "$(declare -f step_selftest | sed '1,2d;$d' | sed 's/^ *//')" \
        == 'bash "$CHECK_ROOT/tools/selftest.sh"' ]]; then
      echo "ok   wiring/selftest-no-args (step_selftest runs tools/selftest.sh without arguments)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/selftest-no-args: step_selftest in tools/check.sh is not exactly" \
        "bash \"\$CHECK_ROOT/tools/selftest.sh\"; output of declare -f:"
      declare -f step_selftest | sed 's/^/     | /'
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants literals-members; then
    # literals-members: one fail case per member of every flagging set of
    # sitecheck literals (attributes, CSS properties, banned names, prefixes
    # and methods, the value-position functions) and per rule branch without
    # a case directory, from tests/fixtures/literals/members.tsv, each in its
    # own root through the real cmd_literals, with exactly the findings the
    # row names. literals-members/coverage fails when a flagging set member
    # has no row or a row names a member its set no longer has, so dropping a
    # member turns the self-test red (M3 PR 7 QA). The flagging sets are taken
    # from the code (every LITERALS_*/CSS_* collection not in
    # LITERALS_PASSING_SETS) and their number is pinned; the raw-text end-tag
    # rule's ten names (RAWTEXT_END_TAG, no such prefix) are read from its
    # pattern and need rows too (review8 A3); an empty table or
    # a set left with no rows fails (review2 5); the two coverage-fail lines
    # prove that on a table without rows and on the real table without one
    # set's rows.
    members_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/literals/members.tsv" \
      >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -q '^ok   literals-members/coverage' "$out"; then
      grep -q '^FAIL literals-members/coverage' "$out" || {
        echo "FAIL literals-members: the runner did not finish; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      }
    fi
    local members_table case_name
    members_table="$(mktemp)"
    for case_name in empty-table set-without-rows; do
      if [[ $case_name == empty-table ]]; then
        grep '^#' "$FIXTURES/literals/members.tsv" >"$members_table"
      else
        grep -v $'^LITERALS_TEXT_SHAPERS\t' "$FIXTURES/literals/members.tsv" >"$members_table"
      fi
      LITERALS_MEMBERS_COVERAGE_ONLY=1 members_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
        "$members_table" >"$out" 2>&1
      if grep -q '^FAIL literals-members/coverage' "$out" \
          && ! grep -q '^ok   literals-members/coverage' "$out"; then
        echo "ok   literals-members/coverage-fails-on-$case_name (failed as expected: $(grep -m1 -o 'FAIL literals-members/coverage: .\{0,80\}' "$out"))"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL literals-members/coverage-fails-on-$case_name: the coverage passed on a table it must reject; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
    rm -f "$members_table"
  fi

  if selftest_wants literals-allowlists; then
    # literals-allowlists (review3 A3): the contents of every allowlist are
    # pinned in tests/fixtures/literals/allowlists.tsv; the two fail lines
    # prove the comparison rejects a table with one entry more and one less.
    allowlists_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/literals/allowlists.tsv" \
      >"$out" 2>&1
    if grep -q '^ok   literals-allowlists' "$out"; then
      sed -n '/^ok   /p' "$out"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL literals-allowlists: the allowlists differ from tests/fixtures/literals/allowlists.tsv; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    local allow_table
    allow_table="$(mktemp)"
    for case_name in widening narrowing; do
      if [[ $case_name == widening ]]; then
        grep -v $'^LITERALS_MEMBERS\tTitle$' "$FIXTURES/literals/allowlists.tsv" >"$allow_table"
      else
        { cat "$FIXTURES/literals/allowlists.tsv"; printf 'LITERALS_MEMBERS\tSummary\n'; } >"$allow_table"
      fi
      allowlists_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$allow_table" >"$out" 2>&1
      if grep -q '^FAIL literals-allowlists: ' "$out"; then
        echo "ok   literals-allowlists/fails-on-$case_name (failed as expected: $(grep -m1 -o 'the code differs .\{0,80\}' "$out"))"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL literals-allowlists/fails-on-$case_name: the comparison passed on a table it must reject; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
    rm -f "$allow_table"
  fi

  if selftest_wants literals-deterministic; then
    # literals-deterministic (M3 PR 9 fix round 2, #31 delta review 2): the
    # print sinks once read a dict with a repeated or computed key in hash
    # order, so a run pruned a branch another run kept. The two dict cases
    # run under 8 fixed hash seeds (no -I here: it would ignore
    # PYTHONHASHSEED; env -i, -s and -P keep the rest of the environment, the
    # user site and the script directory out) and must give the same exit
    # code 1 and the same output every time. On 8cb0d33 3 of the 8 seeds gave
    # 1 finding and the other 5 gave 0, on both cases.
    local det_case det_seed det_first det_got det_ok
    for det_case in fail-dict-repeated-key fail-dict-computed-keys; do
      det_first="" det_ok=1
      for det_seed in 0 1 2 3 4 5 6 7; do
        det_got="$(env -i PATH="$PATH" PYTHONHASHSEED="$det_seed" python3 -B -s -P \
          "$SELFTEST_ROOT/tools/sitecheck.py" literals --root "$FIXTURES/literals/$det_case" 2>&1;
          echo "exit $?")"
        [[ $det_got == *$'\nexit 1' ]] || det_ok=0
        if [[ $det_seed == 0 ]]; then
          det_first="$det_got"
        elif [[ $det_got != "$det_first" ]]; then
          det_ok=0
        fi
      done
      if [[ $det_ok == 1 ]]; then
        echo "ok   literals-deterministic/$det_case (exit 1 and the same output under 8 hash seeds)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL literals-deterministic/$det_case: the output or exit code changed with the hash seed; last run:"
        printf '%s\n' "$det_got" | sed 's/^/     | /'
        n_failed=$((n_failed + 1))
      fi
    done
  fi

  if selftest_wants feed-fields; then
    # feed-fields (M3 PR 8 review 4, #30 Known limit 3): render rule 12 field
    # by field from tests/fixtures/render/feed-fields.tsv on the feed of
    # render/pass-feed, its coverage of every compared field, and the
    # field-set branch against a test-only schema, and the schema branches
    # of rule 13's licence tie, the last row license-terms-other-host
    # (feed_fields_runner above).
    # coverage-fails-on-field-without-row proves the coverage on the table
    # without the reports label row.
    feed_fields_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/feed-fields.tsv" \
      "$FIXTURES/render/pass-feed" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )feed-fields/field-set-test-schema' "$out" \
        || ! grep -qE '^(ok   |FAIL )feed-fields/license-terms-other-host' "$out"; then
      echo "FAIL feed-fields: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    local fields_table
    fields_table="$(mktemp)"
    grep -v $'^reports\texample-front-company\tlabel\t' "$FIXTURES/render/feed-fields.tsv" \
      >"$fields_table"
    FEED_FIELDS_COVERAGE_ONLY=1 feed_fields_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$fields_table" "$FIXTURES/render/pass-feed" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    if grep -q '^FAIL feed-fields/coverage: reports\[\]\.label has no row' "$out" \
        && ! grep -q '^ok   feed-fields/coverage' "$out"; then
      echo "ok   feed-fields/coverage-fails-on-field-without-row (failed as expected: reports[].label has no row)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL feed-fields/coverage-fails-on-field-without-row: the coverage passed on a table without the label row; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    rm -f "$fields_table"
  fi

  if selftest_wants page-suffixes; then
    # page-suffixes (M4 PR 3 fix round 10): site rule (n) and literals L6 for
    # every member of HTML_SUFFIXES (page_suffixes_runner above).
    page_suffixes_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/pass-two-scripts" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -q '^ok   page-suffixes/table' "$out"; then
      echo "FAIL page-suffixes: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants site-head; then
    # site-head (M4 PR 3 fix rounds 7 and 8): site rule (m) row by row from
    # tests/fixtures/site/head-cases.tsv (site_cases_runner above).
    site_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/head-cases.tsv" "$FIXTURES/site/pass-built-pins" \
      "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-head/table' "$out"; then
      echo "FAIL site-head: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants site-css-state; then
    # site-css-state (Replikanti/interviewscam#61, ADR-0003 part 6
    # amendment): site rules (a) to (d) of the built stylesheet and markup
    # rule (p) row by row from tests/fixtures/site/css-state-cases.tsv on
    # site/pass-built-pins (site_cases_runner above, mode css: an edited
    # stylesheet is renamed to its new SHA-256, relinked and re-pinned, the
    # built pins on), locally and in CI.
    site_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/css-state-cases.tsv" "$FIXTURES/site/pass-built-pins" \
      "$SELFTEST_ROOT/schema" site-css-state css >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-css-state/table' "$out"; then
      echo "FAIL site-css-state: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants site-element-state; then
    # site-element-state (Replikanti/interviewscam#73, ADR-0003 part 6
    # amendment): the closed lists of pseudo-classes and pseudo-elements,
    # properties and attribute selectors of the built stylesheet, the
    # closed list of :focus rules, the places of the properties that put a
    # box out of normal flow or stack it and the values of display and
    # list-style (Replikanti/interviewscam#75) row by row from
    # tests/fixtures/site/element-state-cases.tsv on site/pass-built-pins
    # (site_cases_runner above, mode css: an edited stylesheet is renamed to
    # its new SHA-256, relinked and re-pinned, the built pins on), locally and
    # in CI. The rows gone-*, twice-* and token-* are the inventory's and
    # outline-* the outline rule's (Replikanti/interviewscam#78).
    site_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/element-state-cases.tsv" "$FIXTURES/site/pass-built-pins" \
      "$SELFTEST_ROOT/schema" site-element-state css >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-element-state/table' "$out"; then
      echo "FAIL site-element-state: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants site-preview; then
    # site-preview (Replikanti/interviewscam#44, ADR-0009 part 3): site rule
    # (o) row by row from tests/fixtures/site/preview-cases.tsv on
    # site/pass-built-pins (site_cases_runner above), then the coverage of
    # the table against the key sets in the code (preview_coverage) and its
    # negative proof, one row of every family left out in turn.
    site_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/preview-cases.tsv" "$FIXTURES/site/pass-built-pins" \
      "$SELFTEST_ROOT/schema" site-preview >"$out" 2>&1
    preview_coverage "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/preview-cases.tsv" >>"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-preview/table' "$out" \
        || ! grep -qE '^(ok   |FAIL )site-preview/coverage-fails-on-missing-row' "$out"; then
      echo "FAIL site-preview: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants guard; then
    # guard rows of the link preview cards (Replikanti/interviewscam#44,
    # ADR-0009 part 5): guard_preview_pins on edited copies of the card
    # files (preview_guard_runner above).
    preview_guard_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^preview-guard: [0-9]+ rows' "$out"; then
      echo "FAIL guard/preview: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants preview-wrap; then
    # preview-wrap (Replikanti/interviewscam#44, ADR-0009 part 6): the real
    # preview-wrap.html against sitecheck's preview_wrap, row by row from
    # tests/fixtures/site/preview-wrap-cases.tsv (preview_wrap_runner above).
    preview_wrap_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/preview-wrap-cases.tsv" "$SELFTEST_ROOT" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )preview-wrap/(table|build)' "$out"; then
      echo "FAIL preview-wrap: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants preview-image; then
    # preview-image (Replikanti/interviewscam#44, ADR-0009 part 4): the card
    # drawn twice gives the same bytes (preview_image_runner above).
    preview_image_runner "$SELFTEST_ROOT" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )preview-image/deterministic' "$out"; then
      echo "FAIL preview-image: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants preview-fit; then
    # preview-fit (Replikanti/interviewscam#44 PR 3, ADR-0009 parts 7 and 8):
    # the real preview-image.html against sitecheck's preview_card, row by
    # row from tests/fixtures/site/preview-fit-cases.tsv (preview_fit_runner
    # above): the name size, the lines, the alt and the site card fallback.
    preview_fit_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/preview-fit-cases.tsv" "$SELFTEST_ROOT" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )preview-fit/(table|build)' "$out"; then
      echo "FAIL preview-fit: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants preview-png; then
    # preview-png (Replikanti/interviewscam#44, ADR-0009 part 6): the PNG
    # decoder and the pixel check (preview_png_runner above).
    preview_png_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^preview-png: [0-9]+ passed' "$out"; then
      echo "FAIL preview-png: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants render-search; then
    # render-search (M4 PR 2 and PR 3, ADR-0005 part 6): render rules 15 and 16 branch by
    # branch and member by member from tests/fixtures/render/search-cases.tsv
    # on a copy of render/pass-search (search_cases_runner above).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/search-cases.tsv" "$FIXTURES/render/pass-search" \
      "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-search/table' "$out"; then
      echo "FAIL render-search: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants render-report; then
    # render-report/<row> (M4 PR 4): render rule 17, the exact trees of a
    # report page, branch by branch from tests/fixtures/render/report-cases.tsv
    # on a copy of render/pass-report-pins, the real fixture build, with the
    # feed rules and rule 17 on (search_cases_runner above).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/report-cases.tsv" "$FIXTURES/render/pass-report-pins" \
      "$SELFTEST_ROOT/schema" render-report >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-report/table' "$out"; then
      echo "FAIL render-report: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants render-feed; then
    # render-feed/<row> (Replikanti/interviewscam#19): the licence of the
    # data feed, render rule 11 on the license object and the rule 13 tie
    # of its legal-code link and terms anchor to /data-feed/, branch by
    # branch from tests/fixtures/render/feed-cases.tsv on a copy of
    # render/pass-feed, with the feed rules on (search_cases_runner above);
    # then render-feed/coverage (feed_coverage above) and its negative
    # proof, one member row of each set left out and each set emptied
    # (Replikanti/interviewscam#60); and render-feed/section-bounds:
    # heading_section itself, per member of SECTION_END_TAGS, ends before
    # that heading nested a level down and leaves out the heading and its
    # subtree (QA of Replikanti/interviewscam-site#45: rule 13 only asks
    # whether a link is in the section, and the ending heading is never a
    # link, so no table row sees the ending heading itself counted).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/feed-cases.tsv" "$FIXTURES/render/pass-feed" \
      "$SELFTEST_ROOT/schema" render-feed >"$out" 2>&1
    feed_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/feed-cases.tsv" \
      >>"$out" 2>&1
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >>"$out" 2>&1 <<'PY'
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
bad = []
for tag in sc.SECTION_END_TAGS:
    page = sc.parse_render_page(
        "<!doctype html><html><body><main><h2 id=t>T</h2><p id=s1>a</p><div id=s2><p id=s3>b</p>"
        f"<{tag} id=end>E <a href=/x/ id=in>l</a></{tag}><p>c</p></div><p>d</p></main></body></html>")
    heading = next(el for el in page.root.walk() if el.attrs.get("id") == "t")
    got = [el.attrs.get("id", el.tag) for el in sc.heading_section(heading)]
    if got != ["s1", "s2", "s3"]:
        bad.append(f"<{tag}>: {got}, want ['s1', 's2', 's3']")
if bad or not sc.SECTION_END_TAGS:
    print("FAIL render-feed/section-bounds: " + ("; ".join(bad) or "SECTION_END_TAGS is empty"))
else:
    print(f"ok   render-feed/section-bounds ({len(sc.SECTION_END_TAGS)} end tags, the ending "
          "heading and its subtree left out)")
PY
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-feed/table' "$out" \
        || ! grep -qE '^(ok   |FAIL )render-feed/coverage' "$out" \
        || ! grep -qE '^(ok   |FAIL )render-feed/section-bounds' "$out"; then
      echo "FAIL render-feed: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    local feed_drop
    for feed_drop in page-second-cc-link-slashless-ws page-link-after-nested-h1; do
      feed_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/feed-cases.tsv" \
        "$feed_drop" >"$out" 2>&1
      if grep -q "^FAIL render-feed/coverage: 1 member(s) without a row: $feed_drop\$" "$out"; then
        echo "ok   render-feed/coverage-fails-on-missing-row ($feed_drop)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL render-feed/coverage-fails-on-missing-row: without $feed_drop the coverage line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
    # Each set emptied in a copy of sitecheck.py (QA of
    # Replikanti/interviewscam-site#45): the coverage line must fail on it,
    # not pass because an empty set wants no row.
    local feed_set feed_tmp
    for feed_set in SPECIAL_HOST_SCHEMES SECTION_END_TAGS; do
      feed_tmp="$(mktemp -d)"
      if [[ "$feed_set" == SPECIAL_HOST_SCHEMES ]]; then
        sed 's/^SPECIAL_HOST_SCHEMES = frozenset(.*$/SPECIAL_HOST_SCHEMES = frozenset()/' \
          "$SELFTEST_ROOT/tools/sitecheck.py" >"$feed_tmp/sitecheck.py"
      else
        sed 's/^SECTION_END_TAGS = (.*$/SECTION_END_TAGS = ()/' \
          "$SELFTEST_ROOT/tools/sitecheck.py" >"$feed_tmp/sitecheck.py"
      fi
      if [[ "$(grep -cE "^$feed_set = (frozenset\(\)|\(\))\$" "$feed_tmp/sitecheck.py")" != 1 ]]; then
        echo "FAIL render-feed/coverage-fails-on-empty-set: $feed_set could not be emptied in a copy of sitecheck.py"
        n_failed=$((n_failed + 1))
      else
        feed_coverage "$feed_tmp/sitecheck.py" "$FIXTURES/render/feed-cases.tsv" >"$out" 2>&1
        if grep -q '^FAIL render-feed/coverage: SPECIAL_HOST_SCHEMES or SECTION_END_TAGS is empty$' "$out"; then
          echo "ok   render-feed/coverage-fails-on-empty-set ($feed_set)"
          n_passed=$((n_passed + 1))
        else
          echo "FAIL render-feed/coverage-fails-on-empty-set: with $feed_set empty the coverage line did not fail; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      fi
      rm -rf "$feed_tmp"
    done
  fi

  if selftest_wants render-href; then
    # render-href/<row> (Replikanti/interviewscam#50 and #72): render rule 7
    # on the closed link forms and its lookup-service read, row by row from
    # tests/fixtures/render/href-cases.tsv on a copy of
    # render/pass-internal-link-forms (search_cases_runner above); then
    # render-href/coverage (href_coverage above) and its negative proof;
    # render-href/ascii and render-href/targets, link_target itself, per
    # character and per form (the expected sets are literals here, not the
    # code's constants); and render-href/url-parsers (href_url_parsers
    # above) with its negative proof.
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/href-cases.tsv" "$FIXTURES/render/pass-internal-link-forms" \
      "$SELFTEST_ROOT/schema" render-href >"$out" 2>&1
    {
      href_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/href-cases.tsv"
      href_url_parsers "$SELFTEST_ROOT/tools"
      python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" <<'PY'
import importlib.util
import sys
import unicodedata

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
LOWER = "abcdefghijklmnopqrstuvwxyz0123456789"
PRINTABLE = "".join(map(chr, range(0x21, 0x7F)))
# Place, the href with c in it, and the ASCII characters it accepts there.
PLACES = (("path", "/a{}b/", LOWER + "-/"),
          ("fragment", "#a{}b", LOWER + "-"),
          # / ? and # end the host "ven", one label and so no host name.
          ("host", "https://ven{}dor.example/", LOWER + "-."),
          ("address", "https://vendor.example/a{}b", PRINTABLE.replace("\\", "")))


def accepted(href):
    return sc.link_target(href, "/p/")[1] is None


bad = []
for place, form, want in PLACES:
    got = {chr(c) for c in range(0x80) if accepted(form.format(chr(c)))}
    if got != set(want):
        bad.append(f"{place}: {sorted(got ^ set(want))!r}")
# The look-alikes: NFKC turns them into ASCII, or a browser drops them or
# reads them as a dot (a full sweep of the code space takes 18 s).
alike = [c for c in range(0x80, 0x110000) if not 0xD800 <= c <= 0xDFFF
         and (c in sc.INVISIBLE or c in sc.TO_DOT
              or unicodedata.normalize("NFKC", chr(c)).isascii())]
bad += [f"{place}: U+{c:04X}" for c in alike for place, form, _ in PLACES
        if accepted(form.format(chr(c)))]
if bad or len(alike) < 1000:
    print(f"FAIL render-href/ascii: {len(alike)} look-alikes; " + "; ".join(bad[:20]))
else:
    # No count: it depends on the Unicode version of this Python.
    print(f"ok   render-href/ascii (128 ASCII characters in {len(PLACES)} places, "
          "every look-alike refused in each)")
bad = []
for page in ("/", "/404.html"):
    for href, want in (("#main", page), ("/", "/"), ("/reports/x/", "/reports/x/"),
                       ("/before-your-call/#already-ran", "/before-your-call/"),
                       ("/feed.json", "/feed.json"),
                       ("https://vendor.example/a?b#c", None)):
        if sc.link_target(href, page) != (want, None) or sc.site_path(href, page) != want:
            bad.append(f"{href} on {page}: {sc.link_target(href, page)!r}, "
                       f"{sc.site_path(href, page)!r}")
    # A refused href is no link to any other rule (site_path None).
    for href in ("", "/files/;", "../about/", "https://interviewscam.com/"):
        if sc.link_target(href, page)[1] is None or sc.site_path(href, page) is not None:
            bad.append(f"{href!r} on {page}: {sc.site_path(href, page)!r}, not refused")
if bad:
    print("FAIL render-href/targets: " + "; ".join(bad))
else:
    print("ok   render-href/targets (6 accepted and 4 refused hrefs on 2 pages)")
PY
    } >>"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    local href_line href_unfinished=""
    for href_line in table coverage ascii targets url-parsers; do
      grep -qE "^(ok   |FAIL )render-href/$href_line" "$out" || href_unfinished+=" $href_line"
    done
    if [[ -n "$href_unfinished" ]]; then
      echo "FAIL render-href: the runner did not finish, no line for$href_unfinished; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    local href_drop
    for href_drop in target-input-formaction lookup-host-abuse.ch; do
      href_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/href-cases.tsv" \
        "$href_drop" >"$out" 2>&1
      if grep -q "^FAIL render-href/coverage: 1 member(s) without a row: $href_drop\$" "$out"; then
        echo "ok   render-href/coverage-fails-on-missing-row ($href_drop)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL render-href/coverage-fails-on-missing-row: without $href_drop the coverage line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
    # Each set emptied, and each URL parser added, in a copy.
    local href_set href_empty href_edit href_want href_tmp
    for href_set in NAV_TARGET_ATTRS LOOKUP_SERVICE_HOSTS; do
      href_empty="()"
      [[ "$href_set" == NAV_TARGET_ATTRS ]] && href_empty="{}"
      href_tmp="$(mktemp -d)"
      { cat "$SELFTEST_ROOT/tools/sitecheck.py"; echo "$href_set = $href_empty"; } \
        >"$href_tmp/sitecheck.py"
      href_coverage "$href_tmp/sitecheck.py" "$FIXTURES/render/href-cases.tsv" >"$out" 2>&1
      if grep -q '^FAIL render-href/coverage: NAV_TARGET_ATTRS or LOOKUP_SERVICE_HOSTS is empty$' "$out"; then
        echo "ok   render-href/coverage-fails-on-empty-set ($href_set)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL render-href/coverage-fails-on-empty-set: with $href_set empty the coverage line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
      rm -rf "$href_tmp"
    done
    for href_edit in urljoin-in-site-path import-from; do
      href_tmp="$(mktemp -d)"
      cp "$SELFTEST_ROOT"/tools/*.py "$href_tmp/"
      if [[ "$href_edit" == urljoin-in-site-path ]]; then
        sed -i 's/^def site_path(href, page_path):$/&\n    urllib.parse.urljoin("", "")/' \
          "$href_tmp/sitecheck.py"
        href_want='sitecheck.py site_path: 1 use(s) of urljoin, the table has 0'
      else
        sed -i 's/^import urllib.parse$/&\nfrom urllib.parse import urljoin/' \
          "$href_tmp/sitecheck.py"
        href_want='sitecheck.py imports names from urllib.parse'
      fi
      href_url_parsers "$href_tmp" >"$out" 2>&1
      if grep -qxF "FAIL render-href/url-parsers: $href_want" "$out"; then
        echo "ok   render-href/url-parsers-fails ($href_edit)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL render-href/url-parsers-fails: with $href_edit the line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
      rm -rf "$href_tmp"
    done
  fi

  if selftest_wants render-intake; then
    # render-intake/<row> and site-intake/<row> (M5b PR 3, ADR-0006 parts 3,
    # 5, 6 and 9): render rule 18 from tests/fixtures/render/intake-cases.tsv
    # (search_cases_runner, rule 18 on through the base's intake.txt) and site
    # rule (a) with the CSP from tests/fixtures/site/intake-cases.tsv
    # (site_intake_runner), both on copies of render/pass-intake, the real
    # built intake pages; then the coverage of both tables against the member
    # sets in the code, and its negative proof (one member row left out each).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/intake-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" render-intake >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-intake/table' "$out"; then
      echo "FAIL render-intake: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants site-intake; then
    site_intake_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/intake-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-intake/table' "$out"; then
      echo "FAIL site-intake: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants site-intake-expect; then
    # site-intake-expect (the negative proof of site_intake_runner's expect):
    # a real row with an expect text the findings do not hold must fail, a
    # PASS row that fails must fail too, and so must a PASS-OR-ONLY row with
    # a finding outside its text (Replikanti/interviewscam#44).
    local expect_table
    expect_table=$(mktemp)
    awk -F'\t' -v OFS='\t' '
      $1 == "fail-input-formaction-intake" { $1 = $1 "-wrong-expect"; $5 = "(a) <form action> submits to"; print }
      $1 == "fail-button-formaction-intake" { $1 = $1 "-as-pass"; $5 = "PASS"; print }
      $1 == "csp-intake/form-action-wildcard" { $1 = $1 "-only-other"; $5 = "PASS-OR-ONLY (o8)"; print }
    ' "$FIXTURES/site/intake-cases.tsv" >"$expect_table"
    site_intake_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$expect_table" \
      "$FIXTURES/render/pass-intake" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    rm -f "$expect_table"
    if [[ "$(grep -cE '^FAIL site-intake/(fail-(input|button)-formaction-intake-(wrong-expect|as-pass)|csp-intake/form-action-wildcard-only-other):' "$out")" == 3 ]]; then
      echo "ok   site-intake-expect (a wrong expect, a failing PASS row and a PASS-OR-ONLY row with another finding each fail)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-intake-expect: a row with a wrong expect, a failing PASS row or a PASS-OR-ONLY row with another finding did not fail; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants site-csp-equiv; then
    # site-csp-equiv/<row> (Replikanti/interviewscam#32): what counts as the
    # CSP meta, from tests/fixtures/site/csp-equiv-cases.tsv on copies of
    # render/pass-intake (site_intake_runner, built pins off, so rule (m)
    # does not hide a row): a padded or non-ASCII-folded http-equiv is inert
    # in the browser, so the count and position rules fail and rule (a) and
    # the CSP rules stay silent about it.
    site_intake_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/csp-equiv-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" site-csp-equiv >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-csp-equiv/table' "$out"; then
      echo "FAIL site-csp-equiv: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    # The coverage of the tag-space rows and the interpreter's whitespace
    # (csp_equiv_coverage), then its negative proof: with the U+00A0 row
    # left out, the coverage line must fail.
    csp_equiv_coverage "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/csp-equiv-cases.tsv" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if [[ "$(grep -cE '^ok   site-csp-equiv/(coverage|space-set) ' "$out")" != 2 ]]; then
      echo "FAIL site-csp-equiv/coverage-lines: the coverage lines did not both pass; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    # The evidence line (csp_html_parser_reading): the members this
    # interpreter's html.parser reads unlike HTML (Replikanti/interviewscam#54).
    csp_html_parser_reading "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1
    if grep -qE '^ok   site-csp-equiv/html-parser-reading ' "$out"; then
      grep -E '^ok   site-csp-equiv/html-parser-reading ' "$out"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-csp-equiv/html-parser-reading: the evidence line did not print; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    csp_equiv_coverage "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/csp-equiv-cases.tsv" tag-space/u00a0 >"$out" 2>&1
    if grep -q '^FAIL site-csp-equiv/coverage: 1 member(s) of PARSER_ONLY_SPACE without a row: tag-space/u00a0$' "$out"; then
      echo "ok   site-csp-equiv/coverage-fails-on-missing-row"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-csp-equiv/coverage-fails-on-missing-row: a member without a row did not fail; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants site-charref; then
    # site-charref/<row> (Replikanti/interviewscam#59): site rule (i)'s
    # numeric character references, from tests/fixtures/site/charref-cases.tsv
    # on copies of render/pass-intake (site_intake_runner, built pins off),
    # then the lines that hold DROPPED_CHARREFS to this interpreter
    # (charref_reading: dropped-set, members, the html-parser-reading
    # evidence) and the negative proof of dropped-set: with U+0001 left out
    # of the set, over U+0000 to U+00FF, it must fail and name U+0001.
    site_intake_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/charref-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" site-charref >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-charref/table' "$out"; then
      echo "FAIL site-charref: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    charref_reading "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    # dropped-set must have read every code point (1,114,112 references).
    if [[ "$(grep -cE '^ok   site-charref/(dropped-set \(Python [^:]*: 1114112 references |members |html-parser-reading )' "$out")" != 3 ]]; then
      echo "FAIL site-charref/reading-lines: the three reading lines did not all pass, or dropped-set read other than 1114112 references; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    charref_reading "$SELFTEST_ROOT/tools/sitecheck.py" 1 FF >"$out" 2>&1
    if grep -qE '^FAIL site-charref/dropped-set: .*drops U\+0001 outside DROPPED_CHARREFS' "$out"; then
      echo "ok   site-charref/dropped-set-fails-on-missing-member (U+0001 left out of the set fails the line)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-charref/dropped-set-fails-on-missing-member: a member left out of the set did not fail; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants site-legacyref; then
    # site-legacyref/<row> (Replikanti/interviewscam#64): site rule (i)'s
    # legacy named references, from tests/fixtures/site/legacyref-cases.tsv
    # on copies of render/pass-intake (site_intake_runner, built pins off),
    # then the lines that hold LEGACY_REFERENCES to this interpreter
    # (legacyref_reading: members, reading) and the two negative proofs of
    # reading, with reader (b) alone: with 'not' left out of the rule it must
    # fail and name a value with &not that the pre-3.14 reading reads unlike
    # HTML, and with ';' added to the follower class it must fail and name a
    # refused value ending in ';' that it reads as HTML.
    site_intake_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/site/legacyref-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" site-legacyref >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )site-legacyref/table' "$out"; then
      echo "FAIL site-legacyref: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    legacyref_reading "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    # reading must have read all 29,700 values.
    if [[ "$(grep -cE '^ok   site-legacyref/(members |reading \(Python [^:]*: 29700 values )' "$out")" != 2 ]]; then
      echo "FAIL site-legacyref/reading-lines: the two reading lines did not both pass, or reading read other than 29700 values; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    legacyref_reading "$SELFTEST_ROOT/tools/sitecheck.py" not >"$out" 2>&1
    if grep -qE "^FAIL site-legacyref/reading: .*the pre-3\.14 reading reads [0-9]+ value\(s\) the rule does not refuse unlike HTML \(first: [a-z-]+ '[^']*&not" "$out"; then
      echo "ok   site-legacyref/reading-fails-on-missing-name (&not left out of the rule fails the line)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-legacyref/reading-fails-on-missing-name: a name left out of the rule did not fail; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    legacyref_reading "$SELFTEST_ROOT/tools/sitecheck.py" "" ";" >"$out" 2>&1
    if grep -qE "^FAIL site-legacyref/reading: .*the pre-3\.14 reading reads [0-9]+ refused value\(s\) as HTML that hold no extending ';' name \(first: [a-z-]+ '[^']*;'\)" "$out"; then
      echo "ok   site-legacyref/reading-fails-on-wide-rule (';' added to the follower class fails the line)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-legacyref/reading-fails-on-wide-rule: a rule that refuses more than the differential did not fail; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-charref; then
    # render-charref/<row> (Replikanti/interviewscam#59): render's markup:
    # reading of the same references, from
    # tests/fixtures/render/charref-cases.tsv on copies of render/pass-intake
    # (search_cases_runner, so COUNT= rows prove the class-scoped rules stay
    # off on such a page).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/charref-cases.tsv" "$FIXTURES/render/pass-intake" \
      "$SELFTEST_ROOT/schema" render-charref >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-charref/table' "$out"; then
      echo "FAIL render-charref: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-legacyref; then
    # render-legacyref/<row> (Replikanti/interviewscam#64): render's markup:
    # reading of the same references, from
    # tests/fixtures/render/legacyref-cases.tsv on copies of
    # render/pass-persona-label (search_cases_runner, so COUNT= rows prove
    # that a page that is not read adds no other finding).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/legacyref-cases.tsv" "$FIXTURES/render/pass-persona-label" \
      "$SELFTEST_ROOT/schema" render-legacyref >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-legacyref/table' "$out"; then
      echo "FAIL render-legacyref: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-intake site-intake; then
    intake_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/intake-cases.tsv" \
      "$FIXTURES/site/intake-cases.tsv" >"$out" 2>&1
    selftest_rows "$out"
    if ! selftest_ok_count "$out" render-intake 'render-intake/coverage' 1 \
        || ! selftest_ok_count "$out" site-intake 'site-intake/coverage' 1; then
      echo "FAIL $(selftest_suite intake-coverage render-intake site-intake): the coverage lines did not both pass; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-intake site-intake; then
    local drop kind
    # One row of every case family the coverage reads, so dropping a family
    # from intake_coverage turns its line red (fix round 1, QA): per field
    # missing, duplicated, renamed, type, autocomplete, autocomplete=off,
    # required, the three maxlength cases, label-for, no-label and the two
    # rewordings; the MIME types; per result id missing, doubled, id elsewhere
    # and the two rewordings; the sitemap; the pages and forms; the referrer
    # tags; URL_ATTRS, FORM_ATTRS, INTAKE_FORM_PAGES and CSP_DIRECTIVES.
    # Replikanti/interviewscam#42: autocomplete=off per kind it now covers
    # (hidden, text, textarea, file, checkbox; url above) and
    # autocomplete-absent with the two literal rename rows; rule (f) with
    # one off-added drop per kind (hidden, text, textarea, email, file, url,
    # checkbox), off removed, on, missing, the form, the select and one
    # padding; the sitemap shape, each element name in one of its two
    # families. Fix round 1 of Replikanti/interviewscam-site#22: the input
    # and textarea extra-off rows (QA: the tag family had only select), a
    # control outside the form and the form-owner literal rows. Fix round 2:
    # the in-template and id-shadowed form-owner literal rows. Review 3:
    # the other five form-owner literal rows, so every member of that
    # literal set has its drop. Replikanti/interviewscam#60: one
    # SPECIAL_HOST_SCHEMES row. 67 drops.
    for drop in render:b-report-scam_alias-renamed render:b-correction-email-required \
        render:b-report-headers-maxlength-above render:b-correction-request-hint-reworded \
        render:b-correction-files-accept-without-webp render:d-error-doubled \
        render:c-correction-referrerpolicy-input render:a-correction-page-missing \
        render:b-correction-page_url-autocomplete-off render:d-not-sent-in-sitemap \
        render:b-report-details-missing render:b-report-email-duplicated \
        render:b-correction-page_url-type render:b-report-scam_alias-autocomplete \
        render:b-report-contact_start-maxlength-below render:b-correction-request-maxlength-absent \
        render:b-report-headers-label-for render:b-correction-email-no-label \
        render:b-report-files-label-reworded render:d-paused-missing \
        render:d-too-long-id-elsewhere render:d-bad-address-heading-reworded \
        render:d-not-accepted-text-reworded render:a-report-form-missing \
        render:b-report-contact_start-autocomplete-off render:b-report-details-autocomplete-off \
        render:b-report-channel-autocomplete-off render:b-correction-files-autocomplete-off \
        render:b-correction-own_name-autocomplete-off \
        render:b-report-scam_alias-autocomplete-absent render:b-correction-email-autocomplete-absent \
        render:b-report-website-autocomplete-absent render:b-report-scam_alias-old-name \
        render:b-report-scam_alias-old-label \
        render:f-report-channel-off-added render:f-report-contact_start-off-added \
        render:f-correction-request-off-added render:f-report-email-off-added \
        render:f-correction-files-off-added render:f-correction-page_url-off-added \
        render:f-correction-own_name-off-added \
        render:f-report-scam_alias-off-removed render:f-correction-website-off-on \
        render:f-report-website-off-missing render:f-correction-form-off \
        render:f-report-select-extra-off render:f-report-input-extra-off \
        render:f-report-textarea-extra-off render:f-report-details-off-space-000c \
        render:f-correction-website-outside-form render:f-report-website-form-attr-not-a-form \
        render:f-report-website-in-template render:f-report-website-form-attr-id-shadowed \
        render:f-report-scam_alias-renamed-with-decoy render:f-report-scam_alias-other-form \
        render:f-report-website-form-attr-elsewhere render:f-report-website-form-attr-empty \
        render:f-report-website-form-attr-intake \
        render:d-sitemap-urlset-misplaced render:d-sitemap-lastmod-misplaced \
        render:d-sitemap-url-attribute render:d-sitemap-loc-attribute \
        site:fail-intake-host-in-data site:fail-input-formaction-intake \
        site:fail-csp-form-action-missing-intake-correction site:csp-intake/worker-src \
        site:fail-intake-host-slashless-ws; do
      kind="${drop%%:*}"
      selftest_wants "$kind-intake" || continue
      intake_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/intake-cases.tsv" \
        "$FIXTURES/site/intake-cases.tsv" "${drop#*:}" >"$out" 2>&1
      if grep -q "^FAIL $kind-intake/coverage: 1 member(s) without a row: ${drop#*:}\$" "$out"; then
        echo "ok   $kind-intake/coverage-fails-on-missing-row (${drop#*:})"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL $kind-intake/coverage-fails-on-missing-row: without ${drop#*:} the coverage line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
  fi

  if selftest_wants render-preview; then
    # render-preview/<row> (Replikanti/interviewscam#44, ADR-0009 parts 2
    # and 3): render rules 4, 8, 9 and 21 on the link preview metadata from
    # tests/fixtures/render/preview-cases.tsv on a copy of
    # render/pass-report-pins (search_cases_runner, rule 21 on through its
    # report-pins.txt); then render-preview/coverage: a row
    # rdfa-extra-<attribute> for every member of RDFA_ATTRS (each on a
    # preview meta, outside rule 8's exception) and a pass-d7-<branch> row
    # for each branch of the D7 label, from the code.
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/preview-cases.tsv" "$FIXTURES/render/pass-report-pins" \
      "$SELFTEST_ROOT/schema" render-preview >"$out" 2>&1
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/preview-cases.tsv" \
      >>"$out" 2>&1 <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
names = {line.split("\t")[0] for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
         if line and not line.startswith("#")}
want = {f"rdfa-extra-{a}" for a in sc.RDFA_ATTRS} | {
    f"pass-d7-{b}" for b in ("many", "once", "one-source", "sources")}
gaps = sorted(want - names)
if gaps or not sc.RDFA_ATTRS:
    print(f"FAIL render-preview/coverage: no row {', '.join(gaps)}")
else:
    print(f"ok   render-preview/coverage ({len(sc.RDFA_ATTRS)} RDFa attributes, 4 D7 branches)")
PY
    # Fix round 1 (QA F5): rule 21 when data/preview.toml of the checkout
    # cannot be read (missing, not UTF-8, not TOML): a copy of sitecheck.py
    # in a temporary root without a readable data/preview.toml, run on
    # render/pass-report-pins, names every record page; and preview_card
    # gives no card for a record without a value its card needs.
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render/pass-report-pins" \
      "$SELFTEST_ROOT/schema" >>"$out" 2>&1 <<'PY'
import importlib.util
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

tool, case, schema = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
spec = importlib.util.spec_from_file_location("sitecheck", tool)
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)
pages = len(list((case / "content/reports").glob("[!_]*.md"))) \
    + len(list((case / "content/campaigns").glob("[!_]*.md")))
with tempfile.TemporaryDirectory() as tmp:
    for name, body in (("card-data-missing", None), ("card-data-not-utf8", b"\xff\n"),
                       ("card-data-not-toml", b"[canvas\n")):
        root = Path(tmp) / name
        shutil.copytree(tool.parent, root / "tools",
                        ignore=shutil.ignore_patterns("__pycache__"))
        if body is not None:
            (root / "data").mkdir()
            (root / "data/preview.toml").write_bytes(body)
        run = subprocess.run([sys.executable, "-I", str(root / "tools/sitecheck.py"), "render",
                              "--records", str(case), "--schemas", str(schema), "--no-intake",
                              str(case / "public")], capture_output=True, text=True)
        found = (run.stdout + run.stderr).count("rule 21: no card can be derived for this record")
        if run.returncode == 1 and found == pages:
            print(f"ok   render-preview/{name} (exit 1, {found} record pages named)")
        else:
            print(f"FAIL render-preview/{name}: exit {run.returncode}, {found} of {pages} record "
                  f"pages named: {(run.stdout + run.stderr).strip().splitlines()[-1:]}")
data = tomllib.loads((tool.parent.parent / "data/preview.toml").read_text(encoding="utf-8"))
report = {"name": "Example Front Company", "name_type": "company", "state": "front",
          "independent_reports": 1, "last_reviewed": "2026-11-01"}
campaign = {"name": "Example Campaign Family", "first_seen": "2026-08-15",
            "last_seen": "2026-10-31"}
for name, section, params, drop in (
        ("card-texts-pass-report", "reports", report, None),
        ("card-texts-no-state", "reports", report, "state"),
        ("card-texts-no-name-type", "reports", report, "name_type"),
        ("card-texts-no-d7", "reports", report, "independent_reports"),
        ("card-texts-pass-campaign", "campaigns", campaign, None),
        ("card-texts-no-first-seen", "campaigns", campaign, "first_seen"),
        ("card-texts-no-last-seen", "campaigns", campaign, "last_seen")):
    own = {k: v for k, v in params.items() if k != drop}
    card = sc.preview_card(sc.Record(f"content/{section}/x.md", {"params": own}, "", 0), data)
    if (card is None) == (drop is not None):
        print(f"ok   render-preview/{name} ({'no card' if card is None else 'a card'})")
    else:
        print(f"FAIL render-preview/{name}: preview_card gave "
              + ("no card" if card is None else f"a card at {card['size']} px: {card['alt']!r}"))
PY
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-preview/table' "$out" \
        || ! grep -qE '^(ok   |FAIL )render-preview/coverage' "$out"; then
      echo "FAIL render-preview: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-bidi; then
    # render-bidi/<row> (Replikanti/interviewscam#28): render rule 19 from
    # tests/fixtures/render/bidi-cases.tsv on a copy of
    # render/pass-report-pins, one row per member of BIDI_CONTROLS and of
    # ZERO_WIDTH_CONTROLS (Replikanti/interviewscam#93) and per place a page
    # or JSON file can carry one, and the drawn-control-* rows, one per class
    # of DRAWN_CONTROLS (Replikanti/interviewscam#108; every member runs in
    # confusables/drawn-control-*); then the coverage of the table against the
    # two sets and its negative proof (a member row left out: U+007F and the first
    # and the last bidi control).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/bidi-cases.tsv" "$FIXTURES/render/pass-report-pins" \
      "$SELFTEST_ROOT/schema" render-bidi >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-bidi/table' "$out"; then
      echo "FAIL render-bidi: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants render-visibility; then
    # render-visibility/<member>@<family> and render-visibility/<row>
    # (Replikanti/interviewscam#51, ADR-0004 part 14): render rule 20, every
    # member of tests/fixtures/render/visibility-members.tsv in every reader
    # family of visibility-readers.tsv, then the branch rows of
    # visibility-cases.tsv (visibility_cases_runner above).
    visibility_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/render" \
      "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )render-visibility/table' "$out"; then
      echo "FAIL render-visibility: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants records-bidi; then
    # records-bidi/<row> (Replikanti/interviewscam#28): records rule R16 from
    # tests/fixtures/records/bidi-cases.tsv on a copy of
    # records/pass-fixture-site (search_cases_runner with the records
    # command), one row per member of BIDI_CONTROLS, which covers all four
    # ranges of the property, and of ZERO_WIDTH_CONTROLS
    # (Replikanti/interviewscam#93), and per place a record carries text, and
    # the drawn-control-* rows, as for render-bidi; then the
    # coverage and its negative proof, as for render-bidi.
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/records/bidi-cases.tsv" "$FIXTURES/records/pass-fixture-site" \
      "$SELFTEST_ROOT/schema" records-bidi records >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )records-bidi/table' "$out"; then
      echo "FAIL records-bidi: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants records-artifact; then
    # records-artifact/<row> (Replikanti/interviewscam#49): records rule R19
    # from tests/fixtures/records/artifact-cases.tsv on a copy of
    # records/pass-fixture-site (search_cases_runner with the records
    # command), one row per branch and per member of ARTIFACT_WHITESPACE,
    # and the PASS rows for the whitespace R19 leaves alone.
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/records/artifact-cases.tsv" "$FIXTURES/records/pass-fixture-site" \
      "$SELFTEST_ROOT/schema" records-artifact records >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )records-artifact/table' "$out"; then
      echo "FAIL records-artifact: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants records-meta; then
    # records-meta/<row> (Replikanti/interviewscam#44 fix round 2): records
    # rule R20 from tests/fixtures/records/meta-cases.tsv on a copy of
    # records/pass-fixture-site (search_cases_runner with the records
    # command), one row per pinned field and raw form, the PASS rows for the
    # forms that stay escaped on the page and the fields no preview reads,
    # then records-meta/coverage (meta_fields_coverage above).
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/records/meta-cases.tsv" "$FIXTURES/records/pass-fixture-site" \
      "$SELFTEST_ROOT/schema" records-meta records >"$out" 2>&1
    meta_fields_coverage "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$SELFTEST_ROOT/layouts/_partials" >>"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )records-meta/coverage-fails-on-missing-member' "$out"; then
      echo "FAIL records-meta: the coverage did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    if ! grep -qE '^(ok   |FAIL )records-meta/table' "$out"; then
      echo "FAIL records-meta: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  # render-persona/<row> and records-persona/<row> (Replikanti/interviewscam#28
  # PR 2): the persona names under the look-alike readings, render rules 4,
  # 9 and 12 from tests/fixtures/render/persona-cases.tsv on a copy of
  # render/pass-report-pins, and records rule R5 from
  # tests/fixtures/records/persona-cases.tsv on a copy of
  # records/pass-fixture-site (search_cases_runner, the records command for
  # R5): one row per reading class a name can hide behind (a look-alike
  # letter, a blank, the tatweel and a modifier letter between tokens, an
  # upper-case capital iota, a pipe for a space or for an "i", a
  # right-to-left run stored reversed and its stored-order control), per
  # place (body text, hidden content, an own box, the <title>, JSON-LD, an
  # attribute, the feed, a hidden persona's name, a second persona whose
  # name has the same skeleton) and the PASS rows that hold the exemptions.
  local persona_label persona_base persona_command
  for persona_label in render-persona records-persona; do
    selftest_wants "$persona_label" || continue
    if [[ "$persona_label" == render-persona ]]; then
      persona_base="$FIXTURES/render/pass-report-pins" persona_command=render
    else
      persona_base="$FIXTURES/records/pass-fixture-site" persona_command=records
    fi
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/${persona_label%-persona}/persona-cases.tsv" "$persona_base" \
      "$SELFTEST_ROOT/schema" "$persona_label" "$persona_command" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE "^(ok   |FAIL )$persona_label/table" "$out"; then
      echo "FAIL $persona_label: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  done
  local bidi_label bidi_table bidi_drop
  for bidi_label in render-bidi records-bidi; do
    selftest_wants "$bidi_label" || continue
    bidi_table="$FIXTURES/${bidi_label%-bidi}/bidi-cases.tsv"
    bidi_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$bidi_table" "$bidi_label" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE "^(ok   |FAIL )$bidi_label/coverage" "$out"; then
      echo "FAIL $bidi_label/coverage: the coverage did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    for bidi_drop in member-007F member-061C member-2069; do
      bidi_coverage "$SELFTEST_ROOT/tools/sitecheck.py" "$bidi_table" "$bidi_label" \
        "$bidi_drop" >"$out" 2>&1
      if grep -q "^FAIL $bidi_label/coverage: 1 member(s) without a row: $bidi_drop\$" "$out"; then
        echo "ok   $bidi_label/coverage-fails-on-missing-row ($bidi_drop)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL $bidi_label/coverage-fails-on-missing-row: without $bidi_drop the coverage line did not fail; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
  done
  if selftest_wants confusables; then
    # confusables/<row> (Replikanti/interviewscam#28): the vendored data,
    # its loader, the skeleton readings and the guard's pin
    # (confusables_runner above).
    confusables_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$FIXTURES/render/pass-report-pins" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )confusables/guard-unicode-dir-missing' "$out"; then
      echo "FAIL confusables: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants render-search-count; then
    # render-search-count (M4 PR 3 fix round 12b, QA recheck of 54d4517): the
    # COUNT=<n> expectation itself. Rows of the real table with a wrong count
    # must each fail: one finding pinned as 0 and as 2, and two findings pinned
    # as 1 and as 3, so a runner that ignores the count, reads it as at least
    # or at most n, or as "some findings" fails this line.
    count_table=$(mktemp)
    awk -F'\t' -v OFS='\t' '
      $1 == "unread-home-form-icon" { for (c = 0; c <= 2; c += 2) { r = $0; sub(/COUNT=1 /, "COUNT=" c " ", r); split(r, f, "\t"); f[1] = f[1] "-count-" c; print f[1], f[2], f[3], f[4], f[5] } }
      $1 == "unread-unclosed-only-finding" { for (c = 1; c <= 3; c += 2) { r = $0; sub(/COUNT=2 /, "COUNT=" c " ", r); split(r, f, "\t"); f[1] = f[1] "-count-" c; print f[1], f[2], f[3], f[4], f[5] } }
    ' "$FIXTURES/render/search-cases.tsv" >"$count_table"
    search_cases_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$count_table" \
      "$FIXTURES/render/pass-search" "$SELFTEST_ROOT/schema" >"$out" 2>&1
    rm -f "$count_table"
    count_rows=$(grep -cE '^(ok   |FAIL )render-search/.*-count-[0-9]' "$out")
    count_fails=$(grep -cE '^FAIL render-search/.*-count-[0-9]' "$out")
    if [[ "$count_rows" == 4 && "$count_fails" == 4 ]]; then
      echo "ok   render-search-count (4 rows with a wrong COUNT= each fail)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL render-search-count: $count_fails of $count_rows rows with a wrong COUNT= failed (need 4 of 4); output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants fixture-script-copies; then
    # fixture-script-copies (M4 PR 3 fix round 2, QA): every fixture copy of
    # assets/js/search.js, found by name under tests/fixtures/reflow (the
    # cases of case (6) load one), equals the real script byte for byte, so
    # no case proves the on-load and reveal behaviour of a script the site
    # no longer ships. No copy at all fails too, so the line cannot pass by
    # finding nothing. The literals cases are no copies: each stands in for
    # a repo root with a script crafted to fail one rule (fix round 4).
    local script_copy n_copies=0 stale_copies=""
    while IFS= read -r -d '' script_copy; do
      n_copies=$((n_copies + 1))
      cmp -s "$script_copy" "$SELFTEST_ROOT/assets/js/search.js" \
        || stale_copies+=" ${script_copy#"$FIXTURES"/}"
    done < <(find "$FIXTURES/reflow" -type f -name search.js -print0)
    if (( n_copies == 0 )) || [[ -n "$stale_copies" ]]; then
      echo "FAIL fixture-script-copies: $n_copies fixture copies of search.js; these differ" \
        "from assets/js/search.js:${stale_copies:- (none found)}"
      n_failed=$((n_failed + 1))
    else
      echo "ok   fixture-script-copies ($n_copies fixture copies equal assets/js/search.js)"
      n_passed=$((n_passed + 1))
    fi
  fi

  if selftest_wants site-built-pins-missing-stem; then
    # site-built-pins-missing-stem (M4 PR 3 fix round 6, QA): a pinned stem
    # without a built pin is a finding, never a pass on its own bytes. The
    # line drops one built pin at a time through importlib and runs the real
    # cmd_site on site/pass-built-pins, which must then fail on that stem.
    if python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/site/pass-built-pins" \
        "$SELFTEST_ROOT/schema" >"$out" 2>&1 <<'PY'
import argparse
import contextlib
import importlib.util
import io
import sys

case, schemas = sys.argv[2], sys.argv[3]
bad = []
for table, stem, want in (("BUILT_SCRIPT_SHA384", "copy", "the script copy"),
                          ("BUILT_SCRIPT_SHA384", "search", "the script search"),
                          ("BUILT_STYLESHEET_SHA256", "site", "the stylesheet site")):
    spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
    sitecheck = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sitecheck)
    del getattr(sitecheck, table)[stem]
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        rc = sitecheck.cmd_site(argparse.Namespace(records=case, schemas=schemas,
                                                   no_built_pins=False,
                                                   public=case + "/public"))
    if rc != 1 or f"are not the pinned build of {want}" not in buffer.getvalue():
        bad.append(f"{table} without {stem}: exit {rc}")
if bad:
    print("; ".join(bad))
    sys.exit(1)
PY
    then
      echo "ok   site-built-pins-missing-stem (a pinned stem without a built pin fails)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-built-pins-missing-stem: $(cat "$out")"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants guard-public guard-wf; then
    # guard-public/<row> and guard-wf/<row> (ADR-0007 part 4,
    # Replikanti/interviewscam#38 PR B): the public-tree rules and the
    # workflow hardening, one row per member of every flagging set and per
    # form (guard_public_runner above), plus their wiring into cmd_guard
    # (guard_wiring_runner above).
    guard_public_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT/schema" \
      "$SELFTEST_ROOT/tools/pins.env" >"$out" 2>&1
    selftest_rows "$out" details
    if ! grep -qE '^(ok   |FAIL )guard-wf/table' "$out"; then
      echo "FAIL $(selftest_suite guard-public guard-wf): the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants wiring; then
    guard_wiring_runner "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if [[ $(grep -c '^ok   wiring/guard-' "$out") -ne 3 ]]; then
      echo "FAIL wiring/guard-public-tree: the wiring runner did not pass all three lines; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi
  if selftest_wants guard-records-templates; then
    # The template pins of the records workflows (ADR-0007 part 5, PR E).
    guard_templates_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/records-repo" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -q '^ok   guard-records-templates/table' "$out"; then
      echo "FAIL guard-records-templates: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  # Records mode and the pin rule (ADR-0007 part 5,
  # Replikanti/interviewscam#38 PR C): the records-repo rows on pass-shapes,
  # the wiring of the shared workflow rules, the pin rule's extra cases,
  # check.sh's flags, the token unset after the pin step, the classified
  # .records-site/, the Lighthouse page set of records mode, and the e2e
  # runs of check.sh --records. Each family runs when one of the suites its
  # rows print is selected (pin_runner prints pin and pin-extra rows).
  local family family_suites runner_out
  for family in table wiring extra; do
    case "$family" in
      table) family_suites="records-repo" ;;
      wiring) family_suites="wiring" ;;
      extra) family_suites="pin pin-extra" ;;
    esac
    # shellcheck disable=SC2086 # family_suites is a list of suite names
    selftest_wants $family_suites || continue
    case "$family" in
      table)
        records_repo_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT/tools/pins.env" \
          table "$FIXTURES/records-repo/cases.tsv" "$FIXTURES/records-repo/pass-shapes" >"$out" 2>&1
        ;;
      wiring)
        records_repo_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT/tools/pins.env" \
          wiring "$FIXTURES/records-repo/pass-shapes" >"$out" 2>&1
        ;;
      extra)
        pin_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/pin" >"$out" 2>&1
        ;;
    esac
    selftest_rows "$out" details
    runner_out=0
    case "$family" in
      table) selftest_ok_count "$out" records-repo 'records-repo/table' 1 && runner_out=1 ;;
      wiring) selftest_ok_count "$out" wiring 'wiring/records-repo-' 4 \
        && selftest_ok_count "$out" wiring 'wiring/records-fixture-pin-matches' 1 && runner_out=1 ;;
      extra) selftest_ok_count "$out" pin-extra 'pin-extra/' 14 \
        && selftest_ok_count "$out" pin 'pin/cases' 1 && runner_out=1 ;;
    esac
    if [[ $runner_out -eq 0 ]]; then
      # shellcheck disable=SC2086 # family_suites is a list of suite names
      echo "FAIL $(selftest_suite records-mode $family_suites)/$family: the runner did not finish with every line; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  done

  if selftest_wants records-mode; then
    # records-mode/usage: check.sh's flags, through parse_check_args (the
    # function check_main calls first): --records at most once and with a
    # directory, --external at most once, both orders, the directory resolved
    # with cd -P, refused when it is this checkout or inside it (also through
    # a symlink), allowed when this checkout lies inside it.
    local usage_tmp usage_bad=() usage_n=0 got
    usage_tmp="$(mktemp -d)"
    mkdir -p "$usage_tmp/records/sub" && : >"$usage_tmp/file"
    ln -s "$SELFTEST_ROOT/tools" "$usage_tmp/inside-link"
    ln -s "$usage_tmp/records" "$usage_tmp/outside-link"
    # usage_case <want rc> <want RECORDS_DIR or -> <want EXTERNAL or -> <args...>
    usage_case() {
      local want_rc="$1" want_dir="$2" want_ext="$3" rc_got
      shift 3
      usage_n=$((usage_n + 1))
      got="$(cd "$usage_tmp" && parse_check_args "$@" 2>&1 && printf '%s|%s' "$RECORDS_DIR" "$EXTERNAL")"
      rc_got=$?
      if [[ $rc_got -ne $want_rc ]] \
          || { [[ $want_rc -eq 0 ]] && [[ "$got" != "$want_dir|$want_ext" ]]; }; then
        usage_bad+=("[$*]: exit $rc_got, got '$got'")
      fi
    }
    local real
    real="$(cd -P "$usage_tmp/records" && pwd)"
    usage_case 0 "" "" 
    usage_case 0 "" --external --external
    usage_case 0 "$real" "" --records records
    usage_case 0 "$real" "" --records records/
    usage_case 0 "$real" "" --records records/sub/..
    usage_case 0 "$real" "" --records "$usage_tmp/records"
    usage_case 0 "$real" "" --records outside-link
    usage_case 0 "$real" --external --records records --external
    usage_case 0 "$real" --external --external --records records
    usage_case 0 "$(cd -P "$SELFTEST_ROOT/.." && pwd)" "" --records "$SELFTEST_ROOT/.."
    usage_case 2 - - --records
    usage_case 2 - - --records ""
    usage_case 2 - - --records missing
    usage_case 2 - - --records file
    usage_case 2 - - --records "$SELFTEST_ROOT"
    usage_case 2 - - --records "$SELFTEST_ROOT/tools"
    usage_case 2 - - --records inside-link
    usage_case 2 - - --records records --records records
    usage_case 2 - - --external --external
    usage_case 2 - - --records records --external --external
    usage_case 2 - - --other
    rm -rf "$usage_tmp"
    if [[ ${#usage_bad[@]} -eq 0 ]]; then
      echo "ok   records-mode/usage ($usage_n flag forms)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL records-mode/usage: ${usage_bad[*]}"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants wiring; then
    # wiring/records-token-unset: in check_records_main the pin step is the
    # first step, and `unset GH_TOKEN GITHUB_TOKEN` is the very next line, so
    # no later step (Hugo, lychee, the checks) holds the job token.
    if awk 'found == 1 { if ($0 ~ /^ *unset GH_TOKEN GITHUB_TOKEN;?$/) found = 2; else found = -1 }
            /run_step/ && !seen { seen = 1; if ($0 ~ /^ *run_step "pin \(green check on public main\)" step_pin "\$sha";?$/) found = 1 }
            END { exit found != 2 }' <<<"$(declare -f check_records_main)"; then
      echo "ok   wiring/records-token-unset (the pin step comes first, the token is unset right after it)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/records-token-unset: check_records_main in tools/check.sh does not run the pin step first with \`unset GH_TOKEN GITHUB_TOKEN\` right after it"
      n_failed=$((n_failed + 1))
    fi

    # wiring/records-pass-line-seconds (Replikanti/interviewscam#88): in CI
    # the records pass line prints the seconds of the run next to what the
    # job timeout holds; a run with NOT RUN (CI only) steps ends with the
    # local line, without them. unset makes SECONDS a plain variable, so no
    # clock tick changes it.
    local pass_line_ci pass_line_local
    pass_line_ci="$(unset SECONDS; SECONDS=123; STEP_NAMES=(reflow); STEP_RESULTS=(PASS)
      check_summary records 0123456789ab | tail -n 1)"
    pass_line_local="$(unset SECONDS; SECONDS=123; STEP_NAMES=(reflow); STEP_RESULTS=("NOT RUN (CI only)")
      check_summary records 0123456789ab | tail -n 1)"
    if [[ "$pass_line_ci" == "RECORDS PASS on 0123456789ab: every content check ran and passed, in 123 s (the job timeout holds up to 430 s)" \
        && "$pass_line_local" == "RECORDS LOCAL PASS on 0123456789ab, HTML validation and reflow not run (CI only)" ]]; then
      echo "ok   wiring/records-pass-line-seconds (the CI line prints the seconds and the 430 s of ADR-0007, the local line does not)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/records-pass-line-seconds: got '$pass_line_ci' and '$pass_line_local'"
      n_failed=$((n_failed + 1))
    fi

    # wiring/fixture-skip-records-site: .records-site/ is classified for the
    # fixture build and git-ignored, so a public run after a records run
    # neither fails on an unclassified path nor offers it to git add.
    if [[ " ${FIXTURE_SKIP[*]} " == *" .records-site "* ]] \
        && grep -qx '/.records-site/' "$SELFTEST_ROOT/.gitignore"; then
      echo "ok   wiring/fixture-skip-records-site (in FIXTURE_SKIP and .gitignore)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/fixture-skip-records-site: .records-site is not in FIXTURE_SKIP of tools/check.sh or not /.records-site/ in .gitignore"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants lighthouse; then
    # lighthouse/records-pages: the production page set of the Lighthouse run
    # (sitecheck lighthouse-pages, both modes): every directory with an
    # index.html except a record page, the section pages kept, plus /404.html,
    # with no public-fixtures/ anywhere.
    local lh_tmp lh_got
    lh_tmp="$(mktemp -d)"
    mkdir -p "$lh_tmp/public/about" "$lh_tmp/public/reports/x" "$lh_tmp/public/campaigns/y/amp" \
      "$lh_tmp/public/campaigns/y"
    for line in index.html about/index.html reports/index.html reports/x/index.html \
        campaigns/y/index.html campaigns/y/amp/index.html 404.html; do
      : >"$lh_tmp/public/$line"
    done
    lh_got="$(sitecheck lighthouse-pages "$lh_tmp/public" 2>&1 | tr '\n' ' ')"
    if [[ "$lh_got" == "/about/ / /reports/ /404.html " ]] \
        && ! sitecheck lighthouse-pages "$lh_tmp/public/about/missing" >/dev/null 2>&1; then
      echo "ok   lighthouse/records-pages (production pages only: $lh_got)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL lighthouse/records-pages: got '$lh_got'"
      n_failed=$((n_failed + 1))
    fi
    rm -rf "$lh_tmp"
  fi

  if selftest_wants records-mode; then
    records_mode_e2e "$SELFTEST_ROOT" "$FIXTURES" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if [[ $(grep -c '^ok   records-mode/' "$out") -ne 15 ]]; then
      echo "FAIL records-mode/e2e: not every e2e case passed; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants guard-worker-exact; then
    # guard-worker-exact (M5b PR 2 fix round 1, QA): guard_worker_pins gives
    # exactly the findings each worker fixture names, and none on a root
    # without worker/, so a scan without recursion, a directory read as a
    # source, an unpinned file passed or an absent worker/ made a finding each
    # change the set. Through importlib, because the guard fixtures check one
    # substring each.
    if python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" "$FIXTURES/guard" >"$out" 2>&1 <<'PY'
import importlib.util
import pathlib
import sys
import tempfile

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
guard = pathlib.Path(sys.argv[2])
UNPINNED = "a worker source that is not pinned"
MISSING = "a pinned worker source is missing"
SYMLINK = "a worker source must be a regular file, not a symlink"
MISMATCH = "the worker source's SHA-256 is"
cases = {
    "pass-worker-pin": set(),
    "fail-worker-pin-nested": {("worker/sub/extra.js", UNPINNED), ("worker/intake.js", MISSING)},
    "fail-worker-pin-missing": {("worker/extra.js", UNPINNED), ("worker/intake.js", MISSING)},
    "fail-worker-file-missing": {("worker/README", UNPINNED), ("worker/intake.js", MISSING)},
    "fail-worker-pin-mismatch": {("worker/intake.js", MISMATCH)},
    "fail-worker-symlink": {("worker/intake.js", SYMLINK)},
}
bad = []


def kinds(root):
    findings = sitecheck.Findings()
    sitecheck.guard_worker_pins(root, findings)
    got = set()
    for item in findings.items:
        where, message = item[len("FAIL: "):].split(": ", 1)
        kind = next((k for k in (UNPINNED, MISSING, SYMLINK, MISMATCH) if message.startswith(k)), message)
        got.add((where, kind))
    return got, findings.items


for name, want in cases.items():
    got, items = kinds(guard / name)
    if got != want:
        bad.append(f"{name}: {items}")
with tempfile.TemporaryDirectory() as tmp:
    got, items = kinds(pathlib.Path(tmp))
    if got:
        bad.append(f"root without worker/: {items}")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
    then
      echo "ok   guard-worker-exact (each worker fixture gives exactly its findings; none without worker/)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL guard-worker-exact: $(cat "$out")"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants guard-stylesheet-unreadable; then
    # guard-stylesheet-unreadable (M4 PR 3 fix round 5, QA): a stylesheet
    # source that cannot be read is a finding, never skipped. Git cannot hold
    # an unreadable file, so the line builds a root with one stylesheet in a
    # temporary directory and makes its read fail through importlib.
    if python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import pathlib
import sys
import tempfile

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    (root / "assets" / "css").mkdir(parents=True)
    target = root / "assets" / "css" / "site.css"
    target.write_text(".x { color: inherit; }\n")
    real = pathlib.Path.read_bytes

    def read_bytes(path):
        if path == target:
            raise PermissionError(13, "Permission denied", str(path))
        return real(path)
    pathlib.Path.read_bytes = read_bytes
    findings = sitecheck.Findings()
    sitecheck.guard_stylesheet_pins(root, findings)
    pathlib.Path.read_bytes = real
    found = [i for i in findings.items if "cannot read a stylesheet source" in i]
    if len(found) != 1 or len(findings.items) != 1:
        print(findings.items)
        sys.exit(1)
PY
    then
      echo "ok   guard-stylesheet-unreadable (an unreadable stylesheet source is a finding)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL guard-stylesheet-unreadable: an unreadable stylesheet source was skipped:" \
        "$(cat "$out")"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants site-script-stems; then
    # site-script-stems (M4 PR 3, ADR-0005 part 5): site rule (j) reads the
    # stems of the pinned scripts from SCRIPT_SHA256, and only a key
    # assets/js/<stem>.js gives one. The real pin holds only such keys, so
    # the line patches the pin through importlib with a key in another
    # directory, one in a subdirectory, an .mjs key, one with a hyphen and
    # one with an upper-case letter, none of which may give a stem (a
    # hyphen and an upper-case letter are outside the closed path alphabet
    # of resource_path, so such a script could never be served).
    if python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)
real = sitecheck.script_stems()
# Fix round 6 (QA): every pinned script and stylesheet has a built pin and
# no built pin names anything else, so no stem falls back to its own bytes.
if set(sitecheck.BUILT_SCRIPT_SHA384) != real \
        or set(sitecheck.BUILT_STYLESHEET_SHA256) != set(sitecheck.BUILT_STYLESHEETS):
    print(f"built pins {sorted(sitecheck.BUILT_SCRIPT_SHA384)} and "
          f"{sorted(sitecheck.BUILT_STYLESHEET_SHA256)} differ from the stems {sorted(real)} "
          f"and {sorted(sitecheck.BUILT_STYLESHEETS)}")
    sys.exit(1)
sitecheck.SCRIPT_SHA256 = {"assets/js/a.js": "0", "assets/x/b.js": "0",
                           "assets/js/sub/c.js": "0", "assets/js/d.mjs": "0",
                           "assets/js/e-f.js": "0", "assets/js/Up.js": "0"}
got = sitecheck.script_stems()
if real != {"copy", "search"} or got != {"a"}:
    print(f"real pin {sorted(real)}, patched pin {sorted(got)}")
    sys.exit(1)
PY
    then
      echo "ok   site-script-stems (only assets/js/<stem>.js keys of SCRIPT_SHA256 give a stem; the built pins name exactly the pinned stems)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL site-script-stems: script_stems reads other keys than assets/js/<stem>.js:" \
        "$(cat "$out")"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants wiring; then
    # Wiring: the fixture build classifies its inputs before it copies them
    # (ADR-0004 part 10, amended), and copies exactly the FIXTURE_COPY
    # entries; declare -f prints the function without comments.
    # shellcheck disable=SC2016 # the patterns match literal $ names
    if grep -qE '^ *fixture_inputs "\$CHECK_ROOT" \|\| return 1;?$' <<<"$(declare -f step_fixture_build)" \
        && grep -qF 'for item in "${FIXTURE_COPY[@]}"' <<<"$(declare -f step_fixture_build)"; then
      echo "ok   wiring/fixture-inputs-step (step_fixture_build classifies \$CHECK_ROOT, then copies FIXTURE_COPY)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL wiring/fixture-inputs-step: step_fixture_build in tools/check.sh does not" \
        "call fixture_inputs \"\$CHECK_ROOT\" || return 1, or does not copy by iterating FIXTURE_COPY"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants fixture-inputs; then
    # fixture-inputs/arrays-disjoint: the real arrays name every entry once,
    # so fixture_inputs passes on an empty root. classified-twice: a name
    # added to a second array fails it, with its own message.
    inputs_root="$(mktemp -d)"
    if fixture_inputs "$inputs_root" >"$out" 2>&1; then
      echo "ok   fixture-inputs/arrays-disjoint (no name in two of FIXTURE_COPY, FIXTURE_CONTENT, FIXTURE_SKIP)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL fixture-inputs/arrays-disjoint: fixture_inputs fails on an empty root; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    if (FIXTURE_SKIP+=(layouts); fixture_inputs "$inputs_root") >"$out" 2>&1; then
      echo "FAIL fixture-inputs/classified-twice: layouts in FIXTURE_COPY and FIXTURE_SKIP passed; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qF "'layouts' classified twice" "$out"; then
      echo "FAIL fixture-inputs/classified-twice: failed without the expected reason \"'layouts' classified twice\"; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   fixture-inputs/classified-twice (failed as expected: 'layouts' classified twice)"
      n_passed=$((n_passed + 1))
    fi
    rm -rf "$inputs_root"
  fi

  if selftest_wants instructions; then
    instructions_rows
  fi

  if selftest_wants docs-files; then
    docs_files_rows
  fi

  if selftest_wants fetch; then
    fetch_rows
  fi

  if selftest_wants reflow-launch; then
    # reflow-launch: the launch of sitecheck reflow (ADR-0003 part 6, #24)
    # against a stub browser, so the cases run locally and in CI, each with
    # --launch-timeout 1 on reflow/pass-fluid (default-budget without it,
    # slow-first-answer with --launch-timeout 2).
    # The stub appends its PID to a launch log, its arguments to an argument
    # log and the file behind its stderr to a log-path log on every start,
    # writes one line to stdout and one to stderr (as Chrome logs), and then
    # acts or execs, so the PID stays the browser's. Each case counts the
    # launches, and after sitecheck returns no logged PID may still be alive
    # (every Chrome of both launches is killed or reaped).
    #   never-answers: the stub never answers, so both launches time out:
    #     exit 2, "on launch 2 of 2", 2 launches, both stub lines in the dump
    #     of each launch (Chrome's log is captured), a probe line naming the
    #     stub's PID and the 1 s budget before the budget ran out (0.x s),
    #     the verbose log flags among its arguments, and both logs in a
    #     reflow-log- directory on /dev/shm where that is a writable tmpfs
    #     (a disk stall cannot block Chrome's log writes unless memory runs
    #     short: reclaim can then wait on the disk, through swap or through
    #     other files' writeback; the probe line reports memory pressure), in
    #     the temporary directory otherwise.
    #   protocol-error-no-retry: the stub answers the first command with a
    #     DevTools error, which must fail at once: exit 2, the error, no
    #     retry line, 1 launch, the stub's stderr line in the error
    #     dump. A stub line that reached the DevTools pipe would break the
    #     reply's parse.
    #   later-call-no-retry: the stub answers Browser.getVersion and closes
    #     the pipe 3 s later, while sitecheck waits for the answer to
    #     Target.createTarget; only the first answer of a launch retries:
    #     exit 2, no retry line, 1 launch, "Chrome closed the
    #     DevTools pipe", and the probe of the later call names its 30 s
    #     budget (REFLOW_TIMEOUT, not the launch budget).
    #   exits-at-once: the stub exits at once, an early exit that must retry
    #     whichever side sees the closed pipe first: exit 2, "on launch 2 of
    #     2", 2 launches, no Traceback. Unloaded the read usually sees the
    #     close first, so this case guards the behaviour, and
    #     first-answer-epipe below proves the write side.
    #   default-budget: the exits-at-once stub without --launch-timeout, so
    #     the budget CI uses: exit 2, 2 launches, no Traceback, and the probe
    #     before each kill names a 75 s budget (REFLOW_LAUNCH_TIMEOUT, the
    #     option's default) on launch 1 and on launch 2. The stub exits at
    #     once, so the case never waits for that budget; first-answer-deadline
    #     below pins the deadline actually waited.
    #   slow-first-answer: the stub answers Browser.getVersion after 1.0 s
    #     of a 2 s budget and then acts like later-call-no-retry: exit 2
    #     from the later call, no retry line, 1 launch, a "first answer
    #     after" line naming the 2 s budget and the log directory, a probe
    #     before it (the first is due at 0.4 s) and the launch's dump right
    #     after it. The 1.0 s above the answer hold a probe that runs when
    #     the answer comes, under load (ADR-0003 Numbers, self-test row,
    #     Replikanti/interviewscam#41); the elapsed time may read 0.9x s
    #     when the clock starts after the stub, hence [01].
    # The stubs keep both pipe ends open while they sleep, so a later-call
    # failure is the closed pipe on the read (a NoAnswerError, which a retry
    # scoped too wide would catch) and never a BrokenPipeError on the write.
    # The 3 s sleeps outlast the 1 s launch budget, so a retry scoped too wide
    # fires (and a closed pipe cannot stand in for the protocol error), and
    # stay short, because the reflow cleanup waits for the stub to exit; no
    # case waits on the 30 s budget of a later call.
    local stub_dir launches problem pid retry_line log_line log_glob
    local -a budget_args
    # The retry line. The diagnostics name "launch 1 of 2" too, so the
    # no-retry checks look for the whole retry phrase.
    retry_line='on launch 1 of 2; starting it again'
    # Where sitecheck must put Chrome's logs (REFLOW_LOG_DIR): a reflow-log-
    # directory on /dev/shm when that is a writable tmpfs, else the work
    # directory under the temporary directory. log_line: what the timing
    # line names (an ERE).
    if [[ "$(stat -f -c %T /dev/shm 2>/dev/null)" == tmpfs && -w /dev/shm ]]; then
      log_line='/dev/shm'
      log_glob='/dev/shm/reflow-log-*/chrome-[12].log'
    else
      log_line='[^)]+'
      log_glob="$(cd "${TMPDIR:-/tmp}" && pwd -P)/reflow-*/chrome-[12].log"
    fi
    for name in never-answers protocol-error-no-retry later-call-no-retry \
        exits-at-once default-budget slow-first-answer; do
      stub_dir="$(mktemp -d)"
      {
        echo '#!/bin/sh'
        printf 'echo $$ >>"%s/launches"\n' "$stub_dir"
        printf 'printf '"'"'%%s\\n'"'"' "$@" >>"%s/args"\n' "$stub_dir"
        # readlink's own fd 2 is the stub's stderr, the log: the >> touches
        # only fd 1, wherever the shell applies it (CI's dash applied it in
        # the stub's own process, so /proc/$$/fd/1 named the logs file).
        printf 'readlink /proc/self/fd/2 >>"%s/logs"\n' "$stub_dir"
        echo "echo 'stub browser: a line on stdout'"
        echo "echo 'stub browser: a line on stderr' >&2"
      } >"$stub_dir/chrome"
      # Replies are one NUL-terminated JSON message on fd 4 (Chrome's output
      # pipe) to command id 1. The octal \0 is POSIX printf, so dash writes
      # the same bytes.
      case "$name" in
        never-answers)
          echo 'exec sleep 30' >>"$stub_dir/chrome"
          ;;
        protocol-error-no-retry)
          cat >>"$stub_dir/chrome" <<'STUB'
printf '{"id":1,"error":{"code":-32601,"message":"stub: no such method"}}\0' >&4
exec sleep 3
STUB
          ;;
        later-call-no-retry)
          cat >>"$stub_dir/chrome" <<'STUB'
printf '{"id":1,"result":{"product":"stub/1"}}\0' >&4
exec sleep 3
STUB
          ;;
        exits-at-once|default-budget)
          echo 'exit 0' >>"$stub_dir/chrome"
          ;;
        slow-first-answer)
          cat >>"$stub_dir/chrome" <<'STUB'
sleep 1
printf '{"id":1,"result":{"product":"stub/1"}}\0' >&4
exec sleep 3
STUB
          ;;
      esac
      chmod +x "$stub_dir/chrome"
      case "$name" in
        slow-first-answer) budget_args=(--launch-timeout 2) ;;
        default-budget) budget_args=() ;;
        *) budget_args=(--launch-timeout 1) ;;
      esac
      sitecheck reflow --chrome "$stub_dir/chrome" --no-search --no-reveal-cells \
        --no-style-baseline --no-region-cells "${budget_args[@]}" "$FIXTURES/reflow/pass-fluid" >"$out" 2>&1
      rc=$?
      launches=0
      [[ -f "$stub_dir/launches" ]] && launches="$(wc -l <"$stub_dir/launches")"
      launches="${launches// /}"
      problem=""
      case "$name" in
        never-answers)
          pid="$(head -n 1 "$stub_dir/launches" 2>/dev/null)"
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif ! grep -qF 'on launch 2 of 2' "$out"; then
            problem="no 'on launch 2 of 2' in the output"
          elif [[ "$launches" != 2 ]]; then
            problem="expected 2 launches, the stub counted $launches"
          elif ! launch_dump_has "$out" 1 'stub browser: a line on stdout' \
              || ! launch_dump_has "$out" 1 'stub browser: a line on stderr' \
              || ! launch_dump_has "$out" 2 'stub browser: a line on stdout' \
              || ! launch_dump_has "$out" 2 'stub browser: a line on stderr'; then
            problem="a stub line is missing from the Chrome log dump of a launch"
          elif ! grep -qE "^reflow: no answer after 0\.[0-9]+ s on launch 1 of 2 \(budget 1 s\): .*process $pid \(" "$out"; then
            problem="no probe line naming the stub PID $pid and the 1 s budget before the budget ran out"
          elif ! grep -qxF -- '--enable-logging=stderr' "$stub_dir/args" \
              || ! grep -qxF -- '--v=1' "$stub_dir/args"; then
            problem="the stub was not started with --enable-logging=stderr and --v=1"
          elif ! logs_moved "$stub_dir/logs" "$log_glob"; then
            problem="Chrome's two logs are not under $log_glob, or a log directory outlived the call: $(tr '\n' ' ' <"$stub_dir/logs" 2>/dev/null)"
          fi
          ;;
        protocol-error-no-retry)
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif ! grep -qF 'Browser.getVersion failed' "$out"; then
            problem="no 'Browser.getVersion failed' in the output"
          elif grep -qF "$retry_line" "$out"; then
            problem="the protocol error was retried ('$retry_line')"
          elif [[ "$launches" != 1 ]]; then
            problem="expected 1 launch, the stub counted $launches"
          elif ! launch_dump_has "$out" 1 'stub browser: a line on stderr'; then
            problem="the stub's stderr line is missing from the error dump"
          fi
          ;;
        later-call-no-retry)
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif grep -qF "$retry_line" "$out"; then
            problem="a later call was retried ('$retry_line')"
          elif [[ "$launches" != 1 ]]; then
            problem="expected 1 launch, the stub counted $launches"
          elif ! grep -qF 'Chrome closed the DevTools pipe' "$out"; then
            problem="no 'Chrome closed the DevTools pipe' in the output"
          elif ! grep -qE '^reflow: no answer after [0-9.]+ s on launch 1 of 2 \(budget 30 s\): ' "$out"; then
            problem="no probe line of the later call with its 30 s budget"
          fi
          ;;
        exits-at-once)
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif grep -qF 'Traceback' "$out"; then
            problem="a Traceback in the output (the early exit was not a launch failure)"
          elif ! grep -qF 'on launch 2 of 2' "$out"; then
            problem="no 'on launch 2 of 2' in the output"
          elif [[ "$launches" != 2 ]]; then
            problem="expected 2 launches, the stub counted $launches"
          fi
          ;;
        default-budget)
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif grep -qF 'Traceback' "$out"; then
            problem="a Traceback in the output"
          elif [[ "$launches" != 2 ]]; then
            problem="expected 2 launches, the stub counted $launches"
          elif ! grep -qE '^reflow: no answer after [0-9.]+ s on launch 1 of 2 \(budget 75 s\): ' "$out"; then
            problem="launch 1 did not run with the default 75 s budget"
          elif ! grep -qE '^reflow: no answer after [0-9.]+ s on launch 2 of 2 \(budget 75 s\): ' "$out"; then
            problem="launch 2 did not run with the default 75 s budget"
          fi
          ;;
        slow-first-answer)
          if [[ $rc -ne 2 ]]; then
            problem="expected exit 2, got $rc"
          elif grep -qF "$retry_line" "$out"; then
            problem="the slow first answer was retried ('$retry_line')"
          elif [[ "$launches" != 1 ]]; then
            problem="expected 1 launch, the stub counted $launches"
          elif ! grep -qF 'Chrome closed the DevTools pipe' "$out"; then
            problem="no 'Chrome closed the DevTools pipe' (the later call) in the output"
          elif ! grep -qE "^reflow: first answer after [01]\.[0-9]{2} s on launch 1 of 2 \(budget 2 s, Chrome log [0-9]+ lines in $log_line\)\$" "$out"; then
            problem="no 'first answer after' line with the 2 s budget and the log directory"
          elif ! awk '/^reflow: no answer after [0-9]+\.[0-9][0-9] s on launch 1 of 2 \(budget 2 s\): /{p = 1}
              /^reflow: first answer after /{ok = p; exit}
              END{exit !ok}' "$out"; then
            problem="no probe line before the first answer"
          elif ! awk 'f{ok = index($0, "reflow: Chrome log of launch 1 of 2 (") == 1; exit}
              /^reflow: first answer after /{f = 1}
              END{exit !ok}' "$out"; then
            problem="no Chrome log dump right after the slow first answer"
          fi
          ;;
      esac
      # Every logged PID must be gone. A survivor is killed here, so a red
      # case leaves no stub behind.
      if [[ -f "$stub_dir/launches" ]]; then
        while read -r pid; do
          if st_alive "$pid"; then
            [[ -z "$problem" ]] && problem="stub browser PID $pid still alive after sitecheck returned"
            kill "$pid" 2>/dev/null
          fi
        done <"$stub_dir/launches"
      fi
      if [[ -z "$problem" ]]; then
        echo "ok   reflow-launch/$name (exit $rc, $launches launch(es), all reaped)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL reflow-launch/$name: $problem; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
      rm -rf "$stub_dir"
    done

    # reflow-launch/first-answer-epipe: the write side of an early exit,
    # deterministically. The real DevTools client gets a command pipe whose
    # read end is closed, so the write of the first command meets EPIPE:
    # first_answer must turn it into the retried NoAnswerError naming the
    # closed pipe, and a later call (send) must keep the BrokenPipeError.
    # The budget the probe names must be first_answer's even then (1 s).
    # -B: the import writes no tools/__pycache__, which the guard would fail.
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import os
import sys

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)


def closed_command_pipe():
    command_r, command_w = os.pipe()
    os.close(command_r)
    answer_r, answer_w = os.pipe()
    return sitecheck.DevTools(command_w, answer_r), answer_w


for name, call in (
        ("first_answer", lambda tools: tools.first_answer(1, lambda elapsed: None)),
        ("send", lambda tools: tools.send("Target.createTarget", {"url": "about:blank"}))):
    tools, keep = closed_command_pipe()
    try:
        call(tools)
    except Exception as exc:
        print(f"{name}: {type(exc).__name__}: {exc}")
    else:
        print(f"{name}: returned")
    print(f"{name} budget: {tools.budget:g}")
PY
    if ! grep -qxF 'first_answer: NoAnswerError: reflow: Chrome closed the DevTools pipe' "$out"; then
      echo "FAIL reflow-launch/first-answer-epipe: first_answer did not turn EPIPE on the first write into NoAnswerError; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qE '^send: BrokenPipeError: ' "$out"; then
      echo "FAIL reflow-launch/first-answer-epipe: a later call no longer raises BrokenPipeError; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qxF 'first_answer budget: 1' "$out"; then
      echo "FAIL reflow-launch/first-answer-epipe: after EPIPE the probe would not name first_answer's budget; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   reflow-launch/first-answer-epipe (first write EPIPE: NoAnswerError; later write: BrokenPipeError)"
      n_passed=$((n_passed + 1))
    fi

    # reflow-launch/first-answer-deadline: the deadline first_answer waits
    # is its own budget, not REFLOW_TIMEOUT. default-budget above pins the
    # budget the probe line names, which a deadline taken from REFLOW_TIMEOUT
    # (alone or as a min with the budget) would still print. Here the real
    # DevTools client waits on a pipe that never answers, with REFLOW_TIMEOUT
    # patched to 0.1 s, and first_answer(0.5) must raise NoAnswerError after
    # 0.45 to 2.5 s. Lower bound: the code raises once the monotonic clock
    # passes a deadline set after the timer starts, so it cannot wait less
    # than 0.5 s, and both wrong deadlines above wait 0.1 s. Upper bound: a
    # deadline of 5 times the budget or more (the budget times 5 waits
    # 2.5 s, times 10 waits 5 s, a fixed REFLOW_LAUNCH_TIMEOUT 75 s) waits
    # past 2.5 s, while 2.5 s leaves 2 s, four times the wait itself, above
    # the 0.5 s deadline for a slow runner's wake-up (CI measured 0.500 s,
    # 0.60 s for the whole case). The upper bound does NOT catch the budget
    # times 2 to 4 (1 s to 2 s). A second sub-case patches REFLOW_TIMEOUT to
    # 5 s and requires the same 2.5 s: the additive form, the budget plus
    # REFLOW_TIMEOUT, waits 0.6 s at 0.1 s and passes the first sub-case, but
    # waits 5.5 s here. In production that form would be 105 s per launch and
    # break the 7-minute cap row. The real code still waits 0.5 s. -B as
    # above.
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import os
import sys
import time

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)

sitecheck.REFLOW_TIMEOUT = 0.1
command_r, command_w = os.pipe()
answer_r, answer_w = os.pipe()
tools = sitecheck.DevTools(command_w, answer_r)
start = time.monotonic()
try:
    tools.first_answer(0.5, lambda elapsed: None)
except Exception as exc:
    print(f"first_answer: {type(exc).__name__}: {exc}")
else:
    print("first_answer: returned")
print(f"waited: {time.monotonic() - start:.3f}")

sitecheck.REFLOW_TIMEOUT = 5
command_r, command_w = os.pipe()
answer_r, answer_w = os.pipe()
tools = sitecheck.DevTools(command_w, answer_r)
start = time.monotonic()
try:
    tools.first_answer(0.5, lambda elapsed: None)
except Exception as exc:
    print(f"first_answer additive: {type(exc).__name__}: {exc}")
else:
    print("first_answer additive: returned")
print(f"waited additive: {time.monotonic() - start:.3f}")
PY
    if ! grep -qxF 'first_answer: NoAnswerError: reflow: no answer from Chrome within 0.5 s' "$out"; then
      echo "FAIL reflow-launch/first-answer-deadline: first_answer(0.5) on a silent pipe did not raise NoAnswerError naming its 0.5 s budget; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! awk '$1 == "waited:" && $2 >= 0.45 { ok = 1 } END { exit !ok }' "$out"; then
      echo "FAIL reflow-launch/first-answer-deadline: first_answer(0.5) gave up before 0.45 s (its deadline is not its budget; REFLOW_TIMEOUT patched to 0.1); output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! awk '$1 == "waited:" && $2 <= 2.5 { ok = 1 } END { exit !ok }' "$out"; then
      echo "FAIL reflow-launch/first-answer-deadline: first_answer(0.5) waited more than 2.5 s (its deadline is not its budget but 5 times it or more); output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qxF 'first_answer additive: NoAnswerError: reflow: no answer from Chrome within 0.5 s' "$out"; then
      echo "FAIL reflow-launch/first-answer-deadline: first_answer(0.5) with REFLOW_TIMEOUT 5 did not raise NoAnswerError naming its 0.5 s budget; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! awk '$1 == "waited" && $2 == "additive:" && $3 <= 2.5 { ok = 1 } END { exit !ok }' "$out"; then
      echo "FAIL reflow-launch/first-answer-deadline: first_answer(0.5) with REFLOW_TIMEOUT 5 waited more than 2.5 s (its deadline adds REFLOW_TIMEOUT to the budget); output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   reflow-launch/first-answer-deadline (first_answer(0.5) with REFLOW_TIMEOUT 0.1: $(awk '$1 == "waited:" { print $2 }' "$out") s, with 5: $(awk '$1 == "waited" && $2 == "additive:" { print $3 }' "$out") s)"
      n_passed=$((n_passed + 1))
    fi

    # reflow-launch/answer-during-probe: an answer that comes while a probe
    # runs is read before the next probe and before the deadline decides
    # (Replikanti/interviewscam#41: under load each probe took 0.30 to
    # 0.49 s, longer than the 0.2 s between ticks, and three probes ran back
    # to back while the answer sat unread in the pipe until the deadline).
    # The real DevTools client on two pipes; probe 1 writes the answer and
    # then sleeps, as a slow /proc scan would. A: budget 1 s, probe 1 sleeps
    # 0.5 s (the slowest probe seen, 0.49 s, rounded up), so it returns at
    # 0.7 s or later, after tick 2 (0.4 s): first_answer must return the
    # answer with one probe run (waited 1), not run the overdue ticks first.
    # B: budget 1 s, probe 1 sleeps 1.0 s, so it returns at 1.2 s or later,
    # past the 1.0 s deadline: the answer must still be taken, no retry.
    # -B as above.
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import os
import sys
import time

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)

for name, sleep in (("A", 0.5), ("B", 1.0)):
    command_r, command_w = os.pipe()
    answer_r, answer_w = os.pipe()
    tools = sitecheck.DevTools(command_w, answer_r)
    calls = []

    def probe(elapsed, sleep=sleep, answer_w=answer_w, calls=calls):
        calls.append(elapsed)
        if len(calls) == 1:
            os.write(answer_w, b'{"id":1,"result":{"product":"stub/1"}}\0')
            time.sleep(sleep)

    start = time.monotonic()
    try:
        result = tools.first_answer(1.0, probe)
    except Exception as exc:
        print(f"{name}: {type(exc).__name__}: {exc}")
    else:
        print(f"{name}: returned {result!r}")
    print(f"{name} waited: {tools.waited}")
    print(f"{name} elapsed: {time.monotonic() - start:.3f}")
PY
    if ! grep -qxF "A: returned {'product': 'stub/1'}" "$out"; then
      echo "FAIL reflow-launch/answer-during-probe: A, an answer written during a 0.5 s probe was not returned; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qxF 'A waited: 1' "$out"; then
      echo "FAIL reflow-launch/answer-during-probe: A, the overdue probes ran before the pipe was read (waited is not 1); output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qxF "B: returned {'product': 'stub/1'}" "$out"; then
      echo "FAIL reflow-launch/answer-during-probe: B, an answer written during a probe that ended past the deadline was lost to the deadline; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! grep -qxF 'B waited: 1' "$out"; then
      echo "FAIL reflow-launch/answer-during-probe: B, waited is not 1; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    elif ! awk '$1 == "B" && $2 == "elapsed:" && $3 >= 1.0 { ok = 1 } END { exit !ok }' "$out"; then
      echo "FAIL reflow-launch/answer-during-probe: B returned before its 1.0 s probe ended, so it did not test the deadline; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   reflow-launch/answer-during-probe (A: $(awk '$1 == "A" && $2 == "elapsed:" { print $3 }' "$out") s, B: $(awk '$1 == "B" && $2 == "elapsed:" { print $3 }' "$out") s, one probe each)"
      n_passed=$((n_passed + 1))
    fi

    # reflow-launch/log-dir-fallback: where REFLOW_LOG_DIR is missing, is no
    # tmpfs mount (a plain directory), or is one in which no directory can be
    # made, reflow_log_dir keeps Chrome's logs in the work directory and
    # raises nothing. never-answers above proves the tmpfs side.
    python3 -I -B - "$SELFTEST_ROOT/tools/sitecheck.py" >"$out" 2>&1 <<'PY'
import importlib.util
import shutil
import sys
import tempfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("sitecheck", sys.argv[1])
sitecheck = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sitecheck)

work = Path(tempfile.mkdtemp())
try:
    (work / "plain").mkdir()
    for name, log_dir, mounted in (("missing", work / "missing", False),
                                   ("not-tmpfs", work / "plain", False),
                                   ("no-mkdir", work / "missing", True)):
        sitecheck.REFLOW_LOG_DIR = str(log_dir)
        if mounted:
            sitecheck.tmpfs_mounted = lambda path: True
        try:
            got = sitecheck.reflow_log_dir(work)
        except Exception as exc:
            print(f"{name}: {type(exc).__name__}: {exc}")
        else:
            print(f"{name}: {'work' if got == work else got}")
finally:
    shutil.rmtree(work)
PY
    if [[ "$(cat "$out")" != $'missing: work\nnot-tmpfs: work\nno-mkdir: work' ]]; then
      echo "FAIL reflow-launch/log-dir-fallback: reflow_log_dir did not fall back to the work directory; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   reflow-launch/log-dir-fallback (missing, not a tmpfs, no directory made: work directory)"
      n_passed=$((n_passed + 1))
    fi
  fi

  if selftest_wants reflow-warmup; then
    # reflow-warmup: the Chrome warm-up of tools/check.sh (ADR-0003 part 6,
    # amended for #26): a background read of the Chrome install, CI only,
    # joined right before the first reflow call. No Chrome, no network: a
    # fake install in a temp tree. ww_read runs the reader (warm_chrome_read)
    # to the end under a 20 s guard (a FIFO that was opened would hang it),
    # and leaves its <files> <bytes> <seconds> line in $ww_dir/result.
    #   reads-install: three files in nested directories behind a two-link
    #     symlink chain: 3 files, 32100 bytes exactly, and the join line.
    #   outside-root, symlink-fifo-skipped, odd-names, unreadable-file: the
    #     read set (one file outside the root; no symlink, FIFO; names with
    #     a space, a newline, a leading dash, non-ASCII; a mode-000 file).
    #   libs-parse: one ldd line at a time.
    #   zombie-is-gone: st_alive (the liveness check of these rows) treats a
    #     zombie as gone, as a killed orphan is under a child subreaper.
    #   off-ci-noop, no-chrome, finish-without-start, finish-twice,
    #   slow-reader-capped, silent-while-running, reflow-failure-stays-red:
    #     the start and the join (no process off CI; a missing Chrome still
    #     fails reflow_check; a reader stopped at the cap and reaped; no
    #     output between start and the one line; a finding is not turned
    #     green or red).
    local ww_tmp ww_dir ww_bad ww_got ww_n
    ww_tmp="$(mktemp -d)"
    # ww_row <case> <ok text>: the row for the problem in ww_bad.
    ww_row() {
      if [[ -z "$ww_bad" ]]; then
        echo "ok   reflow-warmup/$1 ($2)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL reflow-warmup/$1: $ww_bad"
        n_failed=$((n_failed + 1))
      fi
    }
    # ww_install <root>: three files below <root>/google/chrome (100, 2000
    # and 30000 bytes); the symlink chain bin/google-chrome -> alt/... ->
    # the install's chrome sits in the parent of <root>.
    ww_install() {
      local base
      base="$(dirname "$1")"
      mkdir -p "$1/google/chrome/locales" "$1/google/chrome/lib/deep" "$base/alt" "$base/bin"
      head -c 100 /dev/zero >"$1/google/chrome/chrome"
      # Executable, so that `command -v` prefers it to a real google-chrome
      # later on PATH (a runner has one; bash falls back to a non-executable
      # file only when nothing executable is found).
      chmod +x "$1/google/chrome/chrome"
      head -c 2000 /dev/zero >"$1/google/chrome/locales/en.pak"
      head -c 30000 /dev/zero >"$1/google/chrome/lib/deep/x.so"
      ln -sf "$1/google/chrome/chrome" "$base/alt/google-chrome"
      ln -sf "$base/alt/google-chrome" "$base/bin/google-chrome"
    }
    # ww_read <chrome> <root> <dir>: the reader under a guard.
    ww_read() {
      (
        export -f warm_chrome_files warm_chrome_libs warm_chrome_read
        timeout 20 bash -c 'warm_chrome_read "$@"' _ "$1" "$2" "$3"
      ) >/dev/null 2>&1
    }
    # ww_fresh: a new case directory in ww_dir.
    ww_fresh() { ww_dir="$(mktemp -d -p "$ww_tmp")"; }
    export -f st_alive

    # reads-install
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    ww_read "$ww_dir/bin/google-chrome" "$ww_dir/opt" "$ww_dir"
    ww_got="$(cat "$ww_dir/result" 2>/dev/null)"
    [[ "$ww_got" == "3 32100 "* ]] || ww_bad="the reader's line is '$ww_got', want 3 files and 32100 bytes"
    if [[ -z "$ww_bad" ]]; then
      ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
        bash -c 'source "$1"; warm_chrome_start; warm_chrome_finish' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
      [[ "$ww_got" =~ ^"reflow warm-up: read 3 files, 0.0 MiB in "[0-9.]+" s before the first launch"$ ]] \
        || ww_bad="the join line is '$ww_got'"
    fi
    ww_row reads-install "3 files, 32100 bytes through a two-link symlink chain; one join line"

    # outside-root: the resolved directory is not below the root.
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    ww_read "$ww_dir/bin/google-chrome" "$ww_dir/elsewhere" "$ww_dir"
    ww_got="$(cat "$ww_dir/result" 2>/dev/null)"
    [[ "$ww_got" == "1 100 "* ]] || ww_bad="the reader's line is '$ww_got', want 1 file and 100 bytes (the siblings must stay unread)"
    ww_row outside-root "only the resolved file, 1 file, 100 bytes"

    # symlink-fifo-skipped
    ww_fresh
    ww_install "$ww_dir/opt"
    head -c 500 /dev/zero >"$ww_dir/outside.bin"
    ln -s "$ww_dir/outside.bin" "$ww_dir/opt/google/chrome/link.bin"
    mkfifo "$ww_dir/opt/google/chrome/pipe"
    ww_bad=""
    ww_read "$ww_dir/bin/google-chrome" "$ww_dir/opt" "$ww_dir"
    ww_got="$(cat "$ww_dir/result" 2>/dev/null)"
    [[ "$ww_got" == "3 32100 "* ]] || ww_bad="the reader's line is '$ww_got', want 3 files and 32100 bytes (symlink and FIFO skipped, no hang)"
    ww_row symlink-fifo-skipped "a symlink and a FIFO in the tree are not read, no hang"

    # odd-names
    ww_fresh
    ww_install "$ww_dir/opt"
    for ww_n in "a b" $'nl\nname' "-dash" "é.txt"; do
      head -c 10 /dev/zero >"$ww_dir/opt/google/chrome/$ww_n"
    done
    ww_bad=""
    ww_read "$ww_dir/bin/google-chrome" "$ww_dir/opt" "$ww_dir"
    ww_got="$(cat "$ww_dir/result" 2>/dev/null)"
    [[ "$ww_got" == "7 32140 "* ]] || ww_bad="the reader's line is '$ww_got', want 7 files and 32140 bytes"
    ww_row odd-names "a space, a newline, a leading dash and a non-ASCII letter all read"

    # unreadable-file
    ww_fresh
    ww_install "$ww_dir/opt"
    head -c 10 /dev/zero >"$ww_dir/opt/google/chrome/locked"
    chmod 000 "$ww_dir/opt/google/chrome/locked"
    ww_bad=""
    if [[ "$(id -u)" == 0 ]]; then
      echo "ok   reflow-warmup/unreadable-file (skipped: running as root reads a mode 000 file)"
      n_passed=$((n_passed + 1))
    else
      ww_read "$ww_dir/bin/google-chrome" "$ww_dir/opt" "$ww_dir"
      ww_got="$(cat "$ww_dir/result" 2>/dev/null)"
      [[ "$ww_got" == "3 32100 "* ]] || ww_bad="the reader's line is '$ww_got', want 3 files and 32100 bytes (a mode 000 file skipped)"
      ww_row unreadable-file "a mode 000 file is skipped, the others counted"
    fi

    # libs-parse: one line at a time; only the first is kept.
    ww_bad=""
    while IFS= read -r ww_n; do
      ww_got="$(printf '%s\n' "$ww_n" | warm_chrome_libs 2>&1)"
      if [[ "$ww_n" == *"libx.so.6 =>"* ]]; then
        [[ "$ww_got" == /lib/x/libx.so.6 ]] || ww_bad+=" [$ww_n]: printed '$ww_got';"
      else
        [[ -z "$ww_got" ]] || ww_bad+=" [$ww_n]: printed '$ww_got';"
      fi
    done <<'LDD'
	libx.so.6 => /lib/x/libx.so.6 (0x00007f0000000000)
	linux-vdso.so.1 (0x00007ffd00000000)
	libgone.so => not found
	/lib64/ld-linux-x86-64.so.2 (0x00007f0000000000)

	librel.so => lib/rel.so (0x00007f0000000000)
	garbage => /lib/x/libg.so.6 trailing
LDD
    ww_row libs-parse "an absolute => path is kept; vdso, not found, the interpreter, an empty, a relative and a malformed line print nothing"

    # off-ci-noop: no process, no directory, no output.
    ww_fresh
    ww_install "$ww_dir/opt"
    mkdir "$ww_dir/tmpdir"
    ww_bad=""
    # shellcheck disable=SC2016 # the inner shell expands the variables
    ww_got="$(env -u GITHUB_ACTIONS PATH="$ww_dir/bin:$PATH" TMPDIR="$ww_dir/tmpdir" \
      bash -c 'source "$1"; warm_chrome_start; echo "[$WARM_CHROME_PID][$WARM_CHROME_DIR]"' _ \
      "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    [[ "$ww_got" == "[][]" ]] || ww_bad="start printed or set '$ww_got'"
    [[ -z "$(ls -A "$ww_dir/tmpdir")" ]] || ww_bad+=" a directory was created;"
    ww_row off-ci-noop "outside CI start starts nothing, makes no directory, prints nothing"

    # no-chrome: PATH holds only an empty directory (builtins only).
    ww_fresh
    mkdir "$ww_dir/empty"
    ww_bad=""
    # shellcheck disable=SC2016 # the inner shell expands the variables
    ww_got="$(GITHUB_ACTIONS=true WARM_CHROME_ROOT="$ww_dir/opt" \
      "$BASH" -c 'source "$1"; PATH="$2"; warm_chrome_start; echo "[$WARM_CHROME_PID]"; warm_chrome_finish; echo "finish rc $?"; reflow_check /nonexistent; echo "reflow_check rc $?"' _ \
      "$SELFTEST_ROOT/tools/check.sh" "$ww_dir/empty" 2>&1)"
    [[ "$ww_got" == "[]"$'\n'"finish rc 0"$'\n'"FAIL: Google Chrome not found; in CI the reflow check must run"$'\n'"reflow_check rc 1" ]] \
      || ww_bad="output was '$ww_got'"
    ww_row no-chrome "start prints nothing, finish is a no-op, reflow_check still fails with its FAIL line"

    # finish-without-start and finish-twice: silent, rc 0.
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
      bash -c 'source "$1"; warm_chrome_finish; echo "rc $?"' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    [[ "$ww_got" == "rc 0" ]] || ww_bad="finish without start printed '$ww_got'"
    ww_row finish-without-start "silent, rc 0"
    ww_bad=""
    ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
      bash -c 'source "$1"; warm_chrome_start; warm_chrome_finish >/dev/null; warm_chrome_finish; echo "rc $?"' _ \
      "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    [[ "$ww_got" == "rc 0" ]] || ww_bad="the second finish printed '$ww_got'"
    ww_row finish-twice "the second join is silent, rc 0"

    # slow-reader-capped: a stub cat that sleeps 30 s, WARM_CHROME_WAIT=1.
    ww_fresh
    ww_install "$ww_dir/opt"
    mkdir "$ww_dir/stub"
    printf '#!/bin/sh\necho $$ >"%s/stub.pid"\nexec sleep 30\n' "$ww_dir" >"$ww_dir/stub/cat"
    chmod +x "$ww_dir/stub/cat"
    ww_bad=""
    ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/stub:$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
      WARM_CHROME_WAIT=1 bash -c '
        source "$1"
        warm_chrome_start
        pid=$WARM_CHROME_PID
        # wait (at most 10 s) until the reader has reached the stub cat, so a
        # slow or loaded runner cannot let the 1 s join end before it starts
        for _ in {1..100}; do
          [[ -s "$2/stub.pid" ]] && break
          sleep 0.1
        done
        t0=$EPOCHREALTIME
        line="$(warm_chrome_finish)"
        t1=$EPOCHREALTIME
        sleep 0.3
        alive=no
        st_alive "$pid" && alive=yes
        # the stub cat wrote its own pid (it execs sleep): no survivor
        group=nofile
        if [[ -s "$2/stub.pid" ]]; then
          read -r spid <"$2/stub.pid"
          group=no
          st_alive "$spid" && group=yes
        fi
        awk -v a="$t0" -v b="$t1" -v l="$line" -v alive="$alive" -v g="$group" \
          "BEGIN { printf \"%.1f|%s|%s|%s\\n\", b - a, alive, g, l }"' _ \
      "$SELFTEST_ROOT/tools/check.sh" "$ww_dir" 2>&1)"
    if [[ ! "$ww_got" =~ ^([0-9.]+)\|no\|no\|"reflow warm-up: still reading after 1 s, stopped ("[0-9]+" files listed)"$ ]]; then
      ww_bad="the join gave '$ww_got', want a stopped line, the reader and the stub it started gone"
    elif ! awk -v t="${BASH_REMATCH[1]}" 'BEGIN { exit !(t < 3) }'; then
      ww_bad="the join took ${BASH_REMATCH[1]} s, want under 3 s"
    fi
    ww_row slow-reader-capped "join returned in ${BASH_REMATCH[1]:-?} s with the stopped line; the reader and the stub cat it started gone"

    # silent-while-running: nothing from start, one line from finish.
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
      bash -c 'source "$1"; warm_chrome_start >"$2/start.out" 2>&1; sleep 0.5; warm_chrome_finish >"$2/finish.out" 2>&1' _ \
      "$SELFTEST_ROOT/tools/check.sh" "$ww_dir"
    [[ ! -s "$ww_dir/start.out" ]] || ww_bad="start and the reader wrote '$(cat "$ww_dir/start.out")'"
    [[ "$(wc -l <"$ww_dir/finish.out")" == 1 ]] || ww_bad+=" finish did not print exactly one line;"
    ww_row silent-while-running "start and the reader's whole life print nothing; finish prints one line"

    # default-root: WARM_CHROME_ROOT unset means /opt. A Chrome in the
    # temp tree (outside /opt) reads its own file only, never its directory.
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    # shellcheck disable=SC2016 # the inner shell expands the variables
    ww_got="$(env -u WARM_CHROME_ROOT GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" \
      bash -c 'source "$1"; warm_chrome_start; warm_chrome_finish' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    [[ "$ww_got" =~ ^"reflow warm-up: read 1 files, "[0-9.]+" MiB in " ]] \
      || ww_bad="with the default root the join line is '$ww_got', want 1 file (a Chrome outside /opt reads only itself)"
    ww_row default-root "WARM_CHROME_ROOT unset: a Chrome outside /opt reads 1 file, not its directory"

    # join-before-summary: a run that never reaches the reflow step (a failed
    # records-repo step in --records mode) still joins the reader at the
    # summary: no reader, no directory left.
    ww_fresh
    ww_install "$ww_dir/opt"
    mkdir "$ww_dir/stub"
    printf '#!/bin/sh\nexec sleep 30\n' >"$ww_dir/stub/cat"
    chmod +x "$ww_dir/stub/cat"
    ww_bad=""
    # shellcheck disable=SC2016 # the inner shell expands the variables
    ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/stub:$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
      WARM_CHROME_WAIT=1 bash -c '
        source "$1"
        STEP_NAMES=(); STEP_RESULTS=()
        warm_chrome_start
        pid=$WARM_CHROME_PID; dir=$WARM_CHROME_DIR
        check_summary public >/dev/null 2>&1
        sleep 0.3
        alive=no; st_alive "$pid" && alive=yes
        left=no; [[ -e "$dir" ]] && left=yes
        echo "$alive|$left|[$WARM_CHROME_PID]"' _ "$SELFTEST_ROOT/tools/check.sh" 2>&1)"
    [[ "$ww_got" == "no|no|[]" ]] || ww_bad="after check_summary (reader alive|directory left|pid) the state is '$ww_got', want no|no|[]"
    ww_row join-before-summary "check_summary joins a reader the reflow step never reached: reader gone, directory removed"

    # zombie-is-gone: under a child subreaper (the mutation shard's runner,
    # tools/mutate.py) a killed orphan stays a zombie and `kill -0` still
    # sees it; st_alive must not. The row makes the zombie itself: python3
    # sets PR_SET_CHILD_SUBREAPER on itself and runs a shell (st_alive
    # exported above) that starts an orphan, kills it and asks both ways.
    # Wanted: alive|seen|Z|gone: st_alive says alive while the orphan runs
    # (a st_alive that always says gone passes every other row), and after
    # the kill the plain `kill -0` answer is the control that the zombie
    # exists. Skipped where there is no prctl or /proc (not Linux).
    ww_fresh
    ww_bad=""
    # shellcheck disable=SC2016 # the inner shell expands the variables
    ww_got="$(python3 -I -B - "$ww_dir" <<'PY' 2>&1
import ctypes, subprocess, sys
try:
    if ctypes.CDLL(None, use_errno=True).prctl(36, 1, 0, 0, 0) != 0:
        raise OSError("prctl")
    open("/proc/self/stat").close()
except (OSError, AttributeError):
    print("skip")
    sys.exit(0)
script = r"""
( sh -c 'echo $$ >"$1/orphan.pid"; exec sleep 30' _ "$1" & )
for _ in {1..100}; do [[ -s "$1/orphan.pid" ]] && break; sleep 0.1; done
read -r pid <"$1/orphan.pid"
before=gone; st_alive "$pid" && before=alive
kill -KILL "$pid"
sleep 0.3
raw=gone; kill -0 "$pid" 2>/dev/null && raw=seen
st=none
if [[ -r "/proc/$pid/stat" ]]; then st="$(<"/proc/$pid/stat")"; st="${st##*) }"; st="${st%% *}"; fi
now=gone; st_alive "$pid" && now=alive
echo "$before|$raw|$st|$now"
"""
print(subprocess.run(["bash", "-c", script, "_", sys.argv[1]], capture_output=True, text=True, timeout=30).stdout.strip())
PY
)"
    if [[ "$ww_got" == "skip" ]]; then
      echo "ok   reflow-warmup/zombie-is-gone (skipped: no child subreaper or /proc here)"
      n_passed=$((n_passed + 1))
    else
      [[ "$ww_got" == "alive|seen|Z|gone" ]] || ww_bad="the orphan gave '$ww_got' (st_alive before the kill|kill -0 after|state after|st_alive after), want alive|seen|Z|gone"
      ww_row zombie-is-gone "a killed orphan under a child subreaper stays a zombie that kill -0 sees; st_alive says gone"
    fi

    # reflow-failure-stays-red: step_reflow with a started warm-up.
    ww_fresh
    ww_install "$ww_dir/opt"
    ww_bad=""
    for ww_n in 1 0; do
      ww_got="$(GITHUB_ACTIONS=true PATH="$ww_dir/bin:$PATH" WARM_CHROME_ROOT="$ww_dir/opt" \
        bash -c 'source "$1"; want_rc="$2"; sitecheck() { return "$want_rc"; }; warm_chrome_start; step_reflow >/dev/null 2>&1; echo $?' _ \
        "$SELFTEST_ROOT/tools/check.sh" "$ww_n" 2>&1)"
      [[ "$ww_got" == "$ww_n" ]] || ww_bad+=" sitecheck exit $ww_n gave step_reflow rc '$ww_got';"
    done
    ww_row reflow-failure-stays-red "step_reflow returns what sitecheck returned (1 and 0) with a warm-up started"
    export -nf st_alive
    rm -rf "$ww_tmp"
  fi

  if selftest_wants search-oracle; then
    # search-oracle/tables (M4 PR 4): the oracle's own tables against
    # sitecheck's and the script's, member by member (search_oracle_tables).
    search_oracle_tables "$SELFTEST_ROOT/tools/sitecheck.py" \
      "$SELFTEST_ROOT/assets/js/search.js" "$SELFTEST_ROOT/docs/adr" >"$out" 2>&1
    sed -n '/^ok   \|^FAIL /p' "$out"
    n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
    if ! grep -qE '^(ok   |FAIL )search-oracle/tables' "$out"; then
      echo "FAIL search-oracle/tables: the runner did not finish; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
    # search-oracle/second-rows/<form> (Replikanti/interviewscam#100): one
    # more file of the ADR with a row for each constant, in words the number
    # patterns do not read, and with each start of a row that Markdown
    # allows. Each is one finding, and there is no other. The file is no
    # Numbers file, so a reader that takes only those misses its rows.
    local so_name so_form so_want so_dir="$SELFTEST_TMP_DIR/search-oracle-adr"
    mkdir "$so_dir"
    cp "$SELFTEST_ROOT"/docs/adr/0005-*.md "$so_dir/"
    for so_form in 'plain=| ' 'no-space=|' 'indented=   | '; do
      so_want=""
      for so_name in SEARCH_FETCH_BUDGET SEARCH_PARTIAL_MIN SEARCH_PARTIAL_CAP SEARCH_VIEWPORT \
          SEARCH_PARK_X SEARCH_PARK_Y; do
        # shellcheck disable=SC2016 # the backticks are Markdown
        printf '%s`%s`: 1,000 results | second | none |\n' "${so_form#*=}" "$so_name"
        so_want+="FAIL search-oracle/tables: $so_name: 2 Numbers rows of ADR-0005 name it, expected 1"$'\n'
      done >"$so_dir/0005-search.x.md"
      search_oracle_tables "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT/assets/js/search.js" \
        "$so_dir" >"$out" 2>&1
      if [[ "$(<"$out")"$'\n' == "$so_want" ]]; then
        echo "ok   search-oracle/second-rows/${so_form%%=*} (failed as expected: a second row for each of the 6 constants)"
        n_passed=$((n_passed + 1))
      else
        echo "FAIL search-oracle/second-rows/${so_form%%=*}: expected one finding for each of the 6 constants; output:"
        sed 's/^/     | /' "$out"
        n_failed=$((n_failed + 1))
      fi
    done
    # search-oracle/no-row: the viewport's numbers still stand in the ADR,
    # but no row names the constant. One finding, and there is no other.
    rm "$so_dir/0005-search.x.md"
    # shellcheck disable=SC2016 # the backticks are Markdown
    sed -i 's/^| `SEARCH_VIEWPORT`/| The viewport/' "$so_dir"/*.md
    search_oracle_tables "$SELFTEST_ROOT/tools/sitecheck.py" "$SELFTEST_ROOT/assets/js/search.js" \
      "$so_dir" >"$out" 2>&1
    if [[ "$(<"$out")" == "FAIL search-oracle/tables: SEARCH_VIEWPORT: 0 Numbers rows of ADR-0005 name it, expected 1" ]]; then
      echo "ok   search-oracle/no-row (failed as expected: no row names SEARCH_VIEWPORT)"
      n_passed=$((n_passed + 1))
    else
      echo "FAIL search-oracle/no-row: expected one finding for SEARCH_VIEWPORT; output:"
      sed 's/^/     | /' "$out"
      n_failed=$((n_failed + 1))
    fi
  fi

  if selftest_wants case-runner; then
    # case-runner/<row> (Replikanti/interviewscam#47, local and CI): the row
    # handling of search_cases_runner and reflow_search_runner on stub
    # modules (case_runner_rows above).
    case_runner_rows
  fi

  if selftest_wants reflow-search; then
    # reflow-search/<row> (M4 PR 4, CI only): reflow case (8) branch by
    # branch from tests/fixtures/reflow/search-cases.tsv on a copy of
    # reflow/pass-search with today's search.js (reflow_search_runner),
    # counted with the reflow fixtures.
    local search_rows search_chrome
    search_rows="$(grep -cv '^#\|^$' "$FIXTURES/reflow/search-cases.tsv")"
    reflow_total=$((reflow_total + search_rows))
    if in_github_actions; then
      if search_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$FIXTURES/reflow/search-cases.tsv" "$FIXTURES/reflow/pass-search" \
          "$SELFTEST_ROOT/assets/js/search.js" "$search_chrome" >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep '^\(ok   \|FAIL \)reflow-search/' "$out" \
          | grep -cv '^\(ok   \|FAIL \)reflow-search/table')))
        if ! grep -qE '^(ok   |FAIL )reflow-search/table' "$out"; then
          echo "FAIL reflow-search: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL reflow-search: Google Chrome not found; in CI case (8) must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN reflow-search/* ($search_rows rows, CI only)"
    fi
  fi

  if selftest_wants reflow-cells; then
    # reflow-cells/<row> (Replikanti/interviewscam#61, CI only): case (7)'s
    # cells, the skip link at 320, 341 and 385 CSS px with the script
    # running and with scripting off, row by row from
    # tests/fixtures/reflow/cells-cases.tsv on a copy of reflow/pass-search
    # (reflow_search_runner, mode cells: case (8) off), counted with the
    # reflow fixtures.
    local cells_rows cells_chrome
    cells_rows="$(grep -cv '^#\|^$' "$FIXTURES/reflow/cells-cases.tsv")"
    reflow_total=$((reflow_total + cells_rows))
    if in_github_actions; then
      if cells_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$FIXTURES/reflow/cells-cases.tsv" "$FIXTURES/reflow/pass-search" \
          "$SELFTEST_ROOT/assets/js/search.js" "$cells_chrome" reflow-cells cells >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep '^\(ok   \|FAIL \)reflow-cells/' "$out" \
          | grep -cv '^\(ok   \|FAIL \)reflow-cells/table')))
        if ! grep -qE '^(ok   |FAIL )reflow-cells/table' "$out"; then
          echo "FAIL reflow-cells: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL reflow-cells: Google Chrome not found; in CI case (7)'s cells must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN reflow-cells/* ($cells_rows rows, CI only)"
    fi
  fi

  if selftest_wants reflow-region-cells; then
    # reflow-region-cells/<row> (Replikanti/interviewscam#74, CI only): the
    # region checks in their eight cells, row by row from
    # tests/fixtures/reflow/region-cells-cases.tsv on a copy of
    # reflow/pass-region-cells with the pinned built stylesheet
    # (reflow_search_runner, mode region-cells), counted with the reflow
    # fixtures.
    local region_rows region_chrome
    region_rows="$(grep -cv '^#\|^$' "$FIXTURES/reflow/region-cells-cases.tsv")"
    reflow_total=$((reflow_total + region_rows))
    if in_github_actions; then
      if region_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$FIXTURES/reflow/region-cells-cases.tsv" "$FIXTURES/reflow/pass-region-cells" \
          "$SELFTEST_ROOT/assets/js/search.js" "$region_chrome" \
          reflow-region-cells region-cells >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep '^\(ok   \|FAIL \)reflow-region-cells/' "$out" \
          | grep -cv '^\(ok   \|FAIL \)reflow-region-cells/table')))
        if ! grep -qE '^(ok   |FAIL )reflow-region-cells/table' "$out"; then
          echo "FAIL reflow-region-cells: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL reflow-region-cells: Google Chrome not found; in CI the region cells must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN reflow-region-cells/* ($region_rows rows, CI only)"
    fi
  fi

  if selftest_wants reflow-revealed; then
    # reflow-revealed/<row> (Replikanti/interviewscam#80, CI only): the
    # pinned regions outside a revealed result section and the entries of its
    # list, row by row from tests/fixtures/reflow/revealed-cases.tsv on a copy
    # of reflow/pass-search with the pinned built stylesheet
    # (reflow_search_runner, mode revealed), counted with the reflow
    # fixtures.
    local revealed_rows revealed_chrome
    revealed_rows="$(grep -cv '^#\|^$' "$FIXTURES/reflow/revealed-cases.tsv")"
    reflow_total=$((reflow_total + revealed_rows))
    if in_github_actions; then
      if revealed_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$FIXTURES/reflow/revealed-cases.tsv" "$FIXTURES/reflow/pass-search" \
          "$SELFTEST_ROOT/assets/js/search.js" "$revealed_chrome" \
          reflow-revealed revealed >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep '^\(ok   \|FAIL \)reflow-revealed/' "$out" \
          | grep -cv '^\(ok   \|FAIL \)reflow-revealed/table')))
        if ! grep -qE '^(ok   |FAIL )reflow-revealed/table' "$out"; then
          echo "FAIL reflow-revealed: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL reflow-revealed: Google Chrome not found; in CI the revealed state must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN reflow-revealed/* ($revealed_rows rows, CI only)"
    fi
  fi

  if selftest_wants reflow-region-records; then
    # reflow-region-records/<row> (Replikanti/interviewscam#82, CI only):
    # records mode's cells (the base cell and 1280 x 800 CSS px in both
    # script states), row by row from
    # tests/fixtures/reflow/region-records-cases.tsv on a copy of
    # reflow/pass-region-cells with the pinned built stylesheet
    # (reflow_search_runner, mode region-records), counted with the reflow
    # fixtures.
    local records_rows records_chrome
    records_rows="$(grep -cv '^#\|^$' "$FIXTURES/reflow/region-records-cases.tsv")"
    reflow_total=$((reflow_total + records_rows))
    if in_github_actions; then
      if records_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" \
          "$FIXTURES/reflow/region-records-cases.tsv" "$FIXTURES/reflow/pass-region-cells" \
          "$SELFTEST_ROOT/assets/js/search.js" "$records_chrome" \
          reflow-region-records region-records >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep '^\(ok   \|FAIL \)reflow-region-records/' "$out" \
          | grep -cv '^\(ok   \|FAIL \)reflow-region-records/table')))
        if ! grep -qE '^(ok   |FAIL )reflow-region-records/table' "$out"; then
          echo "FAIL reflow-region-records: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL reflow-region-records: Google Chrome not found; in CI records mode's cells must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN reflow-region-records/* ($records_rows rows, CI only)"
    fi
  fi

  # reflow-style/<row> and reflow-style-cells/<row> (Replikanti/
  # interviewscam#63, CI only): case (7)'s pinned computed style, row by
  # row from tests/fixtures/reflow/style-cases.tsv (mode style: the base
  # cell only) and style-cells-cases.tsv (mode style-cells: every cell) on a
  # copy of reflow/pass-search with the pinned built stylesheet
  # (reflow_search_runner), counted with the reflow fixtures.
  local style_label style_table style_mode style_rows style_chrome
  for style_label in reflow-style reflow-style-cells; do
    selftest_wants "$style_label" || continue
    style_mode="${style_label#reflow-}"
    style_table="$FIXTURES/reflow/${style_mode}-cases.tsv"
    style_rows="$(grep -cv '^#\|^$' "$style_table")"
    reflow_total=$((reflow_total + style_rows))
    if in_github_actions; then
      if style_chrome="$(command -v google-chrome || command -v google-chrome-stable)"; then
        reflow_search_runner "$SELFTEST_ROOT/tools/sitecheck.py" "$style_table" \
          "$FIXTURES/reflow/pass-search" "$SELFTEST_ROOT/assets/js/search.js" "$style_chrome" \
          "$style_label" "$style_mode" >"$out" 2>&1
        sed -n '/^ok   \|^FAIL /p; /^     | /p' "$out"
        n_passed=$((n_passed + $(grep -c '^ok   ' "$out")))
        n_failed=$((n_failed + $(grep -c '^FAIL ' "$out")))
        reflow_run=$((reflow_run + $(grep "^\\(ok   \\|FAIL \\)$style_label/" "$out" \
          | grep -cv "^\\(ok   \\|FAIL \\)$style_label/table")))
        if ! grep -qE "^(ok   |FAIL )$style_label/table" "$out"; then
          echo "FAIL $style_label: the runner did not finish; output:"
          sed 's/^/     | /' "$out"
          n_failed=$((n_failed + 1))
        fi
      else
        echo "FAIL $style_label: Google Chrome not found; in CI case (7)'s pinned style must run"
        n_failed=$((n_failed + 1))
      fi
    else
      echo "NOT RUN $style_label/* ($style_rows rows, CI only)"
    fi
  done

  if selftest_wants mutate; then
    # mutate/<test> (Replikanti/interviewscam#40, ADR-0008): the unit tests
    # of tools/mutate.py, the sweep runner, on throwaway repositories with a
    # stub self-test (tests/mutate/), one row per case. mutate/unittest
    # fails as worker_check does: on a failing exit, no case run, a skipped
    # case, an expected failure or an unexpected success (unittest reports
    # each of those as OK), and when the case lines do not add up to the
    # count unittest ran.
    local mu_out mu_rc mu_n mu_rows mu_line
    mu_out="$(cd "$SELFTEST_ROOT" && python3 -I -B -m unittest discover -v \
      -s tests/mutate -t tests/mutate -p 'test_*.py' 2>&1)"
    mu_rc=$?
    mu_rows="$(LC_ALL=C sed -n \
      -e 's/^\(test_[A-Za-z0-9_]*\) (.*) \.\.\. ok$/ok   mutate\/\1/p' \
      -e 's/^\(test_[A-Za-z0-9_]*\) (.*) \.\.\. \(FAIL\|ERROR\)$/FAIL mutate\/\1: \2/p' \
      <<<"$mu_out")"
    [[ -n "$mu_rows" ]] && printf '%s\n' "$mu_rows"
    n_passed=$((n_passed + $(grep -c '^ok   ' <<<"$mu_rows")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' <<<"$mu_rows")))
    mu_n="$(sed -n 's/^Ran \([0-9][0-9]*\) tests\{0,1\} in .*/\1/p' <<<"$mu_out")"
    if [[ $mu_rc -ne 0 || -z "$mu_n" || "$mu_n" -eq 0 \
        || "$(grep -c '^ok   ' <<<"$mu_rows")" -ne "$mu_n" ]] \
        || grep -qE 'skipped=|expected failures=|unexpected successes=' <<<"$mu_out"; then
      echo "FAIL mutate/unittest: exit $mu_rc, ${mu_n:-no} cases run, $(grep -c '^ok   ' <<<"$mu_rows") ok (a skipped case, an expected failure and an unexpected success fail too); output:"
      while IFS= read -r mu_line; do echo "     | $mu_line"; done <<<"$mu_out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   mutate/unittest ($mu_n cases)"
      n_passed=$((n_passed + 1))
    fi
  fi

  if selftest_wants reflow-isolation; then
    # reflow-isolation/<test> (Replikanti/interviewscam#39, ADR-0005 part 6
    # amendment): the unit tests of isolation_problems, the proof of the
    # pixel occlusion check's hidden capture, on synthetic DOM snapshots
    # (tests/reflow/), one row per case, locally and in CI without a
    # browser. reflow-isolation/unittest fails as mutate/unittest does: on
    # a failing exit, no case run, a skipped case, an expected failure or
    # an unexpected success, and when the case lines do not add up to the
    # count unittest ran.
    local ri_out ri_rc ri_n ri_rows ri_line
    ri_out="$(cd "$SELFTEST_ROOT" && python3 -I -B -m unittest discover -v \
      -s tests/reflow -t tests/reflow -p 'test_*.py' 2>&1)"
    ri_rc=$?
    ri_rows="$(LC_ALL=C sed -n \
      -e 's/^\(test_[A-Za-z0-9_]*\) (.*) \.\.\. ok$/ok   reflow-isolation\/\1/p' \
      -e 's/^\(test_[A-Za-z0-9_]*\) (.*) \.\.\. \(FAIL\|ERROR\)$/FAIL reflow-isolation\/\1: \2/p' \
      <<<"$ri_out")"
    [[ -n "$ri_rows" ]] && printf '%s\n' "$ri_rows"
    n_passed=$((n_passed + $(grep -c '^ok   ' <<<"$ri_rows")))
    n_failed=$((n_failed + $(grep -c '^FAIL ' <<<"$ri_rows")))
    ri_n="$(sed -n 's/^Ran \([0-9][0-9]*\) tests\{0,1\} in .*/\1/p' <<<"$ri_out")"
    if [[ $ri_rc -ne 0 || -z "$ri_n" || "$ri_n" -eq 0 \
        || "$(grep -c '^ok   ' <<<"$ri_rows")" -ne "$ri_n" ]] \
        || grep -qE 'skipped=|expected failures=|unexpected successes=' <<<"$ri_out"; then
      echo "FAIL reflow-isolation/unittest: exit $ri_rc, ${ri_n:-no} cases run, $(grep -c '^ok   ' <<<"$ri_rows") ok (a skipped case, an expected failure and an unexpected success fail too); output:"
      while IFS= read -r ri_line; do echo "     | $ri_line"; done <<<"$ri_out"
      n_failed=$((n_failed + 1))
    else
      echo "ok   reflow-isolation/unittest ($ri_n cases)"
      n_passed=$((n_passed + 1))
    fi
    # reflow-isolation/case-pin (Replikanti/interviewscam#66): the cases
    # each tests/reflow file holds, counted by unittest's loader per file
    # in a child process and each one required to be that file's own, against
    # REFLOW_ISOLATION_CASES, exact, with their total against the run's Ran
    # line, so removing or emptying a module fails a row (the unittest row
    # above passes on fewer cases); reflow_isolation_case_pin_rows proves it.
    local ri_pin ri_pin_rc ri_sum=0 ri_entry
    printf '%s\n' "$ri_out" >"$out"
    ri_pin="$(reflow_isolation_case_pin "$out" "$SELFTEST_ROOT/tests/reflow" \
      "${REFLOW_ISOLATION_CASES[@]}" 2>&1)"
    ri_pin_rc=$?
    if [[ $ri_pin_rc -eq 0 && -z "$ri_pin" ]]; then
      for ri_entry in "${REFLOW_ISOLATION_CASES[@]}"; do ri_sum=$((ri_sum + ${ri_entry##*:})); done
      echo "ok   reflow-isolation/case-pin (${#REFLOW_ISOLATION_CASES[@]} modules, $ri_sum cases, as pinned)"
      n_passed=$((n_passed + 1))
    elif [[ -n "$ri_pin" ]]; then
      echo "FAIL reflow-isolation/case-pin: $(awk 'NR > 1 { printf "; " } { printf "%s", $0 }' <<<"$ri_pin")"
      n_failed=$((n_failed + 1))
    else
      echo "FAIL reflow-isolation/case-pin: the checker exited $ri_pin_rc and printed no problem"
      n_failed=$((n_failed + 1))
    fi
    reflow_isolation_case_pin_rows
    reflow_adr_rows
  fi

  if selftest_wants selftest-only; then
    selftest_only_rows
  fi

  # The closing invariants hold for the suites that ran: the html pair when
  # html is selected, the reflow pair when reflow, reflow-search,
  # reflow-cells, reflow-region-cells, reflow-revealed, reflow-region-records,
  # reflow-style or reflow-style-cells is.
  local want_reflow=0
  selftest_wants reflow reflow-search reflow-cells reflow-region-cells \
    reflow-revealed reflow-region-records reflow-style reflow-style-cells && want_reflow=1
  if selftest_wants html && [[ $html_total -eq 0 ]]; then
    echo "FAIL: no html fixtures found"
    n_failed=$((n_failed + 1))
  fi
  if [[ $want_reflow -eq 1 && $reflow_total -eq 0 ]]; then
    echo "FAIL: no reflow fixtures found"
    n_failed=$((n_failed + 1))
  fi
  if selftest_wants html && in_github_actions && [[ $html_run -ne $html_total ]]; then
    echo "FAIL: only $html_run of $html_total html fixtures ran in CI"
    n_failed=$((n_failed + 1))
  fi
  if [[ $want_reflow -eq 1 ]] && in_github_actions && [[ $reflow_run -ne $reflow_total ]]; then
    echo "FAIL: only $reflow_run of $reflow_total reflow fixtures ran in CI"
    n_failed=$((n_failed + 1))
  fi
  if ! in_github_actions && [[ $html_total -gt 0 ]]; then
    echo "$HTML_NOT_RUN_LINE"
  fi
  if ! in_github_actions && [[ $reflow_total -gt 0 ]]; then
    echo "$REFLOW_NOT_RUN_LINE"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -uo pipefail
  selftest_main "$@"
fi
