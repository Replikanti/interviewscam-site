# Lists, feed and search: render rules 10 to 13, 15 and 16, reflow case (8), `search.js`

Read this before you change Home's lists or search form, `/a-z/`, `/feed.json`, `/data-feed/`,
`assets/js/search.js` or a rule that reads one of them. `docs/agents/render-markup.md` names the
file of every other render rule, `docs/agents/reflow.md` holds the other reflow cases.

## The search script

**Search** ([ADR-0005](../adr/0005-search.md) parts 3 and 4). `assets/js/search.js` fetches
`/feed.json` (the match keys: names, aliases, artifacts) and the form's `action`, `/a-z/` (the
answers), on the first focus of `#q` or the first submit, never on load; a submit folds (NFKC,
invisibles removed, dots, then NFC, fix round 1) and refangs the query (part 3, with the
`DEFAULT_IGNORABLE`, `DOT_CHARS` and `DEFANGS` tables of `sitecheck.py` as numbers and short
literals), reveals exactly one result section, fills its list with `document.importNode` copies of
the matching `/a-z/` entries, moves focus to its heading without scrolling and scrolls the section's
top to the top of the viewport at once (fix round 2: focus alone left the heading at the bottom edge
of a 640 px phone and the first entry below the fold), and clears `aria-busy` on every exit of the
latest submit (empty query, answer, hand-over); a stale reply changes nothing.

It reads every feed value through a type-checked accessor (a missing, `null` or other-typed field
gives no key, so one schema-valid record never turns the search off; a feed entry `/a-z/` does not
show hands only a query that matches it exactly over to `/a-z/`), calls every method of the document
and the form through its prototype (`HTMLFormElement.prototype.submit.call`,
`Element.prototype.getAttribute.call`), because a form control or a named element can shadow the
property, applies `SEARCH_PARTIAL_MIN` to each form the partial match tests (`f` and `r`), and
builds every key and query form through `addForm`, which keeps a form only when it holds a letter or
digit (Unicode L or N), so no comparison of either branch involves a form without searchable content
on either side (fix rounds 3 and 4; the fixture site carries the file names `/`, `-`, `?`, `~`,
U+2800, U+3000 and U+200B on `meetfix` for that class).

Its test is the script's one regular expression, built from the string `[\p{L}\p{N}]`, which
`literals` L7 accepts exactly, by file and value, from `LITERALS_SCRIPT_PATTERNS` (a passing set
pinned in `allowlists.tsv`). It holds no copy, never writes the query into the page (D8), sets
`aria-busy` on `#search-results` while it waits, and hands over to `/a-z/` (the form's own submit)
on a failed fetch, a feed `version` other than 1, a feed without its two lists or an `/a-z/` page
without its list.

No `innerHTML`, no timers, no URL but `/feed.json` and the form's `action`. Any change of the script
updates its SHA-256 in `SCRIPT_SHA256`, and the built pin and the copies (`docs/agents/site-css.md`,
rule (l)).

`site.css` hides the result box and its sections with
`.search-out[hidden] { display: none !important; }` for the Copy button's reason.

## Rules 10 to 13: the lists and the feed

(10) when a section has records, its section page exists and links each of them, and Home links
every campaign and exactly the `HOME_LATEST` (5) latest reports by `date` (fewer when there are
fewer; any order among equal dates);

(11) to (13), the data feed ([ADR-0004](../adr/0004-record-model.md) part 7, M3 PR 8), on both
builds and in a render fixture with a `feed.txt` (every other render fixture runs with `--no-feed`):

- (11) `public/feed.json` exists, parses with no key twice in one object and validates against
  `schema/feed.schema.json` with the subset validator (a missing `version` is named first);
- (12) only on a valid feed: one entry per record in `reports` and `campaigns`, no slug twice,
  sorted by slug, every field equal to the entry `feed_report_entry` or `feed_campaign_entry`
  computes from the record (independently of the template; `url` the page permalink, a hidden
  persona with `name` `null`, `aliases` `[]` and `name_label` `null`, a visible one with
  `name_label` the D10 label, `lookup_urls` the two lookup forms per `listed_on`), `updated` the
  latest record date or report review date (`null` without records), and every string of the feed
  scanned for visible persona names, matched as in (4): one may appear only in that persona's own
  entry with `name_label` set to the label, as its `name`, an alias, a value under `artifacts` or
  `campaign.artifact`;
- (13) the field paths of the schema (`feed_field_paths`: every property, `.` into an object, `[].`
  into the objects of a list; 79 today) equal the visible `<dt>` terms of `/data-feed/`, each
  exactly one `<code>` holding a path and followed (past whitespace) by a visible, non-empty `<dd>`,
  none twice; a term in hidden content, or one whose description is hidden, empty, missing or after
  other text, documents nothing;

and the licence tie (`feed_license_problems`, [ADR-0010](../adr/0010-data-licence.md) part 7,
Replikanti/interviewscam#19): the schema pins `license.id`, `name`, `url` and `terms_url` by string
`const` (a missing or non-string one is a finding, not an exception), `id`, `name` and `url` are one
row of `FEED_LICENCES` (SPDX id, name, legal code; `CC-BY-4.0` alone today, so a licence change is a
`tools/` change), and `terms_url` is `https://interviewscam.com/data-feed/` with a non-empty
fragment;

`/data-feed/` holds a visible `<code>` reading exactly the `id`, a visible `<a>` whose `href` is
exactly the `url` (no trim, no case fold, no `<area>`) and whose text is exactly the `name`, no
visible `<a>` to the `url` with other text, and as the first element with the fragment's id (the one
a browser scrolls to) a visible `<h2>` with visible text whose section (`heading_section`: the
elements after it in document order inside its parent, its own subtree left out, up to the next
`<h1>` or `<h2>` at any depth, `SECTION_END_TAGS`; Replikanti/interviewscam#60) holds that link; and
no page links the host of the `url` or a subdomain (`url_host`, so case, a trailing dot, a
protocol-relative form and a special scheme without slashes or with backslashes count; hidden links
too) other than with the `url` itself on `/data-feed/`;

rows `render-feed/<row>` (`tests/fixtures/render/feed-cases.tsv` through `search_cases_runner` on
`render/pass-feed`, one per branch and kind of change: the `license` object, its sub-fields and
consts as rule 11 reads them, the link, its text, the `id` box, a second licence link in each host
spelling and on another page, and the anchor and its section; `render-feed/coverage`
(`feed_coverage`) takes `SPECIAL_HOST_SCHEMES` and `SECTION_END_TAGS` from the code, one row per
member, with a negative proof per set) and `feed-fields/license-*` (test-only schemas: each const
missing or not a string, `terms_url` on another page or host, without the slash, without a fragment
or with an empty one, and an `id`, `name` or `url` outside `FEED_LICENCES`), and the fixture
`render/fail-feed-without-license`;

## Rule 15: `/a-z/` and the search form

(15) the A to Z page and the no-JavaScript path of the search ([ADR-0005](../adr/0005-search.md)
parts 2 and 6, M4 PR 2), on both builds and in a render fixture with a `search.txt` (every other
render fixture runs with `--no-search`, because all of them have a Home page and none has `/a-z/`):

- (a) `public/a-z/index.html` exists;
- (b) it has exactly one visible element of the class `index-list`, a `<ul>`, whose `li` descendants
  are all direct children (entries), none in hidden content, each holding exactly one visible
  navigation (`nav_targets`: `<a>`/`<area>` `href` or `xlink:href`, `<form action>`, `formaction`)
  outside `index-campaign`, which resolves (`site_path`) to the page of a record, and every record
  has exactly one entry (rule 3 still gives each report entry its chip and date); in each entry (fix
  round 1) the record link's visible text is the record's name as it renders, exactly one visible
  `index-type` reads its type (`NAME_TYPES`, or "Campaign family" for a campaign), exactly one
  visible `index-aliases` reads "Also seen as: " plus its visible aliases joined by ", "
  (`rendered_aliases`: each with the D10 label for a visible persona) and none sits in an entry
  without visible aliases (a hidden name shows none), and the whole visible text of the entry is
  exactly the composition of `index_entry_text`: name, chip (a report), date, then type, aliases and
  campaign family (a report) joined by " · ", with no other text; and (fix rounds 3 and 5) the entry
  holds exactly the element tree of `index-item.html` for that record (`entry_tree`: the item's
  link, chip for a report and date, then `<span class="index-meta">` holding `index-type`,
  `index-aliases` with one `persona-label` per alias of a visible persona when the record shows
  aliases, and for a report `index-campaign` with its `<a href="/campaigns/<slug>/">` when it has a
  campaign), compared raw in count, order and nesting, so no `hidden`, `aria-*`, `title`, `value`,
  form control, `<select>`, `<noscript>`, `visually-hidden`, `<a>` without `href`, query, fragment,
  other href form or extra element can carry text past the text pin;
- (c) a report entry holds exactly one visible `index-campaign` element reading
  `INDEX_CAMPAIGN_LINE`, "Campaign family that used this name: <campaign name>", whose visible links
  are exactly one, to `/campaigns/<params.campaign.slug>/` with the campaign name as its text, or
  "Campaign family: unattributed" with no link when the record has no `params.campaign`; a campaign
  entry holds none;
- (d) exactly one visible `no-report` block on `/a-z/`, whose visible text outside its links reads
  `NO_REPORT_BROWSE_TEXT` ("Not finding a name here does not mean it is safe. This list shows each
  report by its name and its other names. Apart from those names, it does not show the addresses,
  handles and files listed inside a report, or names hidden on request. New fake interviews also use
  names nobody has reported yet."; it states only what the list holds, because the page shows every
  report by its name and its other names but no artifact and no hidden name; operator wording, STOP
  2 of #36) and whose visible navigations (`nav_targets`) are exactly, in order,
  `/before-your-call/` reading "Before your call" and `/report-a-scam/` reading "Report a scam";
  from fix round 3 its whole visible text (space-joined) is that sentence followed by the two link
  texts, and it holds exactly the tree of `no-report.html` (`block_tree`: `<div class="no-report">`
  with one `<p>` and one `<ul class="link-list">` of two `<li>`, each with one `<a>` whose `href` is
  exactly `/before-your-call/` or `/report-a-scam/`), compared raw;
- (e) Home links `/a-z/` visibly (`linked_paths`), and has exactly one `<form>` with the role
  `search` (ASCII case), outside hidden content, whose `method` is `get` (ASCII case; a missing one
  is a finding) and whose `action` resolves to `/a-z/`, and every `<button>` or `<input>` of that
  form (inside it without a `form` attribute, or anywhere with `form` naming its id) that carries
  `formaction` or `formmethod` still submits `get` to `/a-z/`; from M4 PR 3 fix round 1 (review
  finding 4) the form holds exactly the element tree of `layouts/home.html` (`search_form_tree`: the
  form's own attributes, the label, the search icon's SVG, the input `q` with its five attributes,
  the submit button and the `/a-z/` link, compared raw by `region_problems` with every text pinned:
  `SEARCH_LABEL`, `SEARCH_BUTTON`, `A_Z_LINK_TEXT`), so no control can shadow a property of the form
  (a button named `submit` or `action`) and no submitter or attribute can change where or how it
  submits.

The pinned regions also sit in their exact ancestor chain (fix round 1, review finding 3;
`chain_problems`): the search form and `#search-results` in `HOME_CHAIN`
(`main#main.container[tabindex=-1]`, `body`, `html[lang=en]`), the A to Z list (rule 15 (b)) and its
no-report block (rule 15 (d)) in `A_Z_CHAIN` (`div.card`, then the same), every ancestor's tag and
whole attribute map exactly, so no wrapper (`popover`, `inert`, `hidden`, `dialog`, `details`, any
other) and no added attribute can conceal or disable them.

A page with a `markup:` finding is not read (that finding fails the check). Links are read only
through `linked_paths`, `links_in` and `nav_targets` (`site_path`), with no `urllib.parse` call
(`render-href/url-parsers` holds the closed table of those).

The `/a-z/` order is not checked: it is presentation, no D rule depends on it, and checking it would
need a second implementation of Hugo's `lower` and `sort` in Python (ADR-0005 part 6, Weak points);

## Rule 16: the hidden result sections

(16) the hidden result sections of the Home search ([ADR-0005](../adr/0005-search.md) parts 4 and 6,
M4 PR 3; the same switch as rule 15: on both builds, in a render fixture with a `search.txt`, off
with `--no-search`):

- the ids `search.js` reads by name (`SEARCH_IDS`: `q`, `search-results`, `search-answer`,
  `search-partial`, `search-none`) occur exactly once on Home;
- `q` is an `<input>` of the search form (role `search`, no `form` attribute);
- `#search-results` sits in `HOME_CHAIN` (above);
- `#search-results` holds exactly the tree `layouts/home.html` emits (`search_region_tree`, compared
  by `region_problems` and `shape_problems` raw in count, order and nesting, every attribute byte
  for byte, the mechanism of rule 15's exact trees):
  `<div id="search-results" class="search-out" hidden>` with the three
  `<section id class="card search-out" aria-labelledby hidden>`, each starting with
  `<h2 id tabindex="-1">`;
- the answer with an empty `ul.index-list` and the What to do now panel of `what-to-do.html`
  (`section.panel-warn`, its `h3`, the warning icon's SVG as the minifier writes it,
  `WARNING_ICON_ATTRS` and `WARNING_ICON_PATHS`, the text and the two links), the partial section
  with an empty `ul.index-list`, the `/a-z/` link and the no-report block, the none section with the
  no-report block;
- then the text of every pinned element, hidden content included (`pinned`: the headings
  `SEARCH_SECTIONS`, the panel's `WHAT_TO_DO_HEADING`, `WHAT_TO_DO_TEXT` and `WHAT_TO_DO_LINKS`,
  `A_Z_LINK_TEXT`, `NO_REPORT_TEXT` and the two link texts of `NO_REPORT_LINKS` in both blocks, the
  empty lists and the icon), and the whole text of the region, so no loose text sits between its
  elements;
- and no element of the class `search-out` sits outside the region.

From M4 PR 4 the children of Home's `<main>` up to `#search-results` are exactly `h1.home-title`,
`p.lead`, the search form and the result box, tag and attributes, the title and the lead as exact
trees with their text (`HOME_TITLE`, `HOME_LEAD`, fix round 1), Home holds exactly one `<main>`, so
no element the template does not emit (a `<dialog open>`, any other layer) sits before or between
the form and its answers (rows `home-main-*`).

Rule 16 reads this hidden markup on purpose, because it is exactly what the script reveals (reflow
case (8) of M4 PR 4 is its outcome half); the empty lists mean no report link, chip or name sits
hidden on Home;

`NO_REPORT_TEXT` reads "Not finding a report here does not mean it is safe. The search looks at the
names, other names, addresses, handles and files listed in each report, but not at names hidden on
request. New fake interviews also use names nobody has reported yet." (draft for the operator's D7
approval at STOP 2 of M4 PR 3): it states what the search looks at, never that the registry holds
nothing.

## Reflow case (8): the search in the browser

Case (8), the search (M4 PR 4, [ADR-0005](../adr/0005-search.md) part 6 and its PR 4 amendment;
`search_case`), once per tree after the per-page loop, unless `--no-search` (self-test only: the
reflow fixtures without a `search.txt` and the `reflow-launch/*` lines; `wiring/reflow-search-case`
proves `step_reflow` never passes it): it fails closed when Home has no `form[role=search]` or
`#search-results` or the tree lacks `feed.json` or `a-z/index.html`; loads `/a-z/` once (its entries
as trees, the display source) and Home at `SEARCH_VIEWPORT` (412 × 823, Lighthouse's mobile
emulation, pinned by the score gate) with touch emulation and the Network domain on;

types every query of `search_queries` (from the tree's feed: every name and alias, every artifact
value in its live form, in memory only, findings print it defanged; per domain a URL with a path and
a query, `www.`, upper case and a subdomain; handles with and without `@`; URLs with a query and a
fragment; repositories with a scheme; file names with a query and with a leading `@`; the variants
in which one normalisation step decides the answer alone (found by the implementer's mutation sweep:
a domain query matches through its host whatever the other steps do), the first name in fullwidth
letters and with runs of mixed whitespace, a four-code-point stem of it behind `www.`, each scheme
and `@` and before a `/`, and the first domain with a trailing dot, a port and userinfo; one query
per `DOT_CHARS` member and per `DEFAULT_IGNORABLE` range, its first and last code point, on the
first domain; every name's prefixes of `SEARCH_PARTIAL_MIN` and one more code point; the fixed short
and empty forms `SEARCH_FIXED_QUERIES`; the no-match query, which the oracle must prove matches
nothing; the empty query)

with `Input.insertText` into the cleared, focused input, taps the submit button's centre
(`Input.dispatchMouseEvent`), waits for that submit (a capture listener counts submits) and for
`aria-busy` to clear within `REFLOW_TIMEOUT` (an answer that never settles is a finding and ends the
case), and compares the answer with `search_expect`, an independent Python implementation of
ADR-0005 part 3 written from the ADR with its own tables (`ORACLE_*`; `search-oracle/tables` proves
them equal to sitecheck's and to `search.js`'s, member by member).

Findings name the query defanged:

- (8a) a navigation (the window marker is gone; a feed entry `/a-z/` does not show must instead hand
  over to `/a-z/`),
- (8b) a request outside the served origin (D9),
- (8c) not exactly the expected section shown (the others `display: none`), its entries not exactly
  the expected `/a-z/` entries in `/a-z/` order and as trees equal to them, the revealed section
  (list emptied) not equal to the section as parsed before any query, or a text element of it not
  visible; an empty query must show no section and leave focus in the form;
- (8d) focus not on the shown section's heading;
- (8e) the whole box of the heading or of the first entry not inside the viewport, on every answer;
- from fix round 1 also: `/feed.json` requested on the first focus of `#q` and never on load,
  `aria-busy` set between every submit and its answer (a MutationObserver counts it), the answer's
  section top scrolled to the top of the viewport unless the page cannot scroll there, an invisible
  result box reported on its own, two submits in one task (an exact query, then the no-match query)
  revealing only the latest answer, and queries with U+200B, U+200D and U+00AD between a base and
  its accent or between Hangul jamo for every composed character of the feed (the fixture records
  carry `Frontco Café`, a Hangul alias and a persona with two aliases);
- (8f) after the first exact, partial and none answer, cases (1) to (3) at 320 × 640 on the page as
  it stands, and the hit test and paint check of that revealed section and of the pinned regions
  outside it (Replikanti/interviewscam#80, not in records mode);
- (8g) gzip (level 6) of `feed.json` plus `a-z/index.html` above `SEARCH_FETCH_BUDGET` (385,655
  bytes).

The summary appends `; search: Q queries (exact E, partial P, none N, empty M), fetch B of 385655
bytes, R bytes per record; partial section H CSS px high, revealed regions hit-tested K`.

## Self-test: wiring and the oracle

`wiring/render-feed-rules` fails when `check_main` no longer runs `step_render_fixtures` or when
`step_render` or `step_render_fixtures`, run against a stub `sitecheck`, passes `--no-feed`, so both
builds always run the feed rules;

`wiring/render-search-rules` fails the same way for `--no-search`, so both builds always run rules
15 and 16;

and `wiring/reflow-search-case` fails when `check_main` no longer runs `step_reflow` or
`step_reflow`, run against a stub `sitecheck` and a stub Chrome on `PATH`, does not call
`sitecheck reflow` twice or passes `--no-search`, so both trees always run case (8);

the `reflow-search/<row>` lines (M4 PR 4, CI only, counted with the reflow fixtures) run
`tests/fixtures/reflow/search-cases.tsv` (`reflow_search_runner`): each row copies
`reflow/pass-search`, always puts today's `assets/js/search.js` in as the built search script (its
`integrity` on Home recomputed), applies its one replacement to the script or a file of the tree (a
find string that is absent or occurs twice fails the row), optionally patches module constants
through `importlib` (`REFLOW_TIMEOUT` for the `aria-busy` row, `SEARCH_FETCH_BUDGET` for the fetch
row, `REFLOW_REVEALED_OUTSIDE=1` for `revealed-cover-412`; the runner sets that constant to 0 for
every other row), and runs the real `cmd_reflow` with case (8) on, four rows at a time, each in a forked process
with its own Chrome: one row per finding (a) to (g), per kind of wrong answer (extra, missing, wrong
order, over the cap, no section, two sections, the box hidden, the persona label dropped, the
section changed, the empty query revealing), per pinned region kind of the hit test (the search
form, a revealed section, the `/a-z/` entries, a no-report block) and of the paint check, plus the
PASS rows of the real script and of a feed entry `/a-z/` does not show (handed over); an expect
`ALL <a> && <b>` wants exit 1 and every one of its texts in the output, and an empty text is a
malformed row (Replikanti/interviewscam#80);

`search-oracle/tables` (local and CI) proves the oracle's tables equal to sitecheck's and to
`search.js`'s, member by member, and (fix round 1) `SEARCH_FETCH_BUDGET`, `SEARCH_GZIP_LEVEL`,
`SEARCH_PARTIAL_MIN`, `SEARCH_PARTIAL_CAP` and `SEARCH_VIEWPORT` equal to the numbers of ADR-0005,
and one row for each constant in all its files (`search-oracle/second-rows/<form>`: a second one
fails, however it starts, also in a file that is not the Numbers file; `search-oracle/no-row`: none fails);

## Self-test: `feed-fields` and `render-search`

The `feed-fields/<kind>/<field>` lines run the rows of `tests/fixtures/render/feed-fields.tsv`
(`feed_fields_runner`, `python3 -I -B`): each sets one field of one entry of `render/pass-feed`'s
feed to another schema-valid value and runs the real `cmd_render`, which must fail with exactly the
findings the row names, so render rule 12 is pinned for every field it compares;
`feed-fields/coverage` fails when a key of `feed_report_entry` or `feed_campaign_entry` (or an entry
property of `schema/feed.schema.json`) has no row, `-coverage-fails-on-field-without-row` proves
that, and `feed-fields/field-set-test-schema` runs rule 12's field-set branch, which rule 11 shadows
with the real schema, against a copy of the schema directory in a temporary directory
(`reports[].evidence` optional, `reports[].x_test` allowed): an entry without `evidence` and with
`x_test` gives exactly the two field-set findings.

The `render-search/<row>` lines run the rows of `tests/fixtures/render/search-cases.tsv`
(`search_cases_runner`, `python3 -I -B`; M4 PR 2): each row (name, file, find, replace, expect, then
optional further find and replace pairs applied in order, fix round 9: a wrapper row closes its
wrapper, because an implicitly closed element is a `markup:` finding) copies `render/pass-search` to
a temporary directory, replaces the one occurrence of its find string in its file (`*` deletes the
file) and runs the real `cmd_render` with rules 15 and 16 on, which must pass (`PASS`) or fail with
the row's text (`COUNT=<n> <text>`: with exactly n findings too, fix round 11, so a row proves that
the class-scoped rules stay off on a page with a `markup:` finding; `render-search-count`, fix round
12b, runs four rows of the real table with a wrong count, one finding pinned as 0 and 2 and two
findings as 1 and 3, and needs all four to fail, so a runner that ignores the count or reads it as
at least, at most or "some" fails), one row per branch of rules 15 and 16 and per member of each set
they read (the link forms of `nav_targets`, the hidden forms, the submitter attributes, the ids
`search.js` reads, every attribute, element and text of rule 16's tree); a find string that is
absent or occurs twice fails the row, so a row never turns into a no-op, and `render-search/table`
counts the rows.

No production path reaches that schema: `check.sh` always passes `$CHECK_ROOT/schema`.
