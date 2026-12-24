# ADR-0005: Search: Parts 1 to 5

A file of [ADR-0005](0005-search.md), which lists all of them.

## Decision

Every word the search shows comes from statically checked markup: the match keys come from `/feed.json`, the displayed entries are copies of the entries of a new page `/a-z/`, and the script carries no copy of its own.

### 1. Index and display

**Keys from `/feed.json`.** Per entry of `reports[]` and `campaigns[]`: the `name`, every `aliases[]` value, and, for reports, every value under `artifacts`: `domains`, `urls`, `ips`, `emails`, `repositories`, `file_names`, `handles[].value`, `packages[].name`, `sha256[].value` and `sha256[].file_name` (campaign entries have no `artifacts`). The path of the entry's `url` maps it to its `/a-z/` entry. **Display:** the `/a-z/` entries (part 2), cloned into Home's result sections (part 4).

**Why:** rules 9, 11 and 12 already pin the feed field by field against the records, D10 and hidden names included, and rule 4 pins every persona name on `/a-z/`, so the search needs no new data file and no new guard for one. The match keys are the published, defanged values, so no live form is ever stored or served.

**Weak point:** the search depends on the public feed contract. A breaking feed change (a new `version`) breaks the search; the script refuses any `version` but 1 and hands over to `/a-z/` (part 4), which reflow case (8) reports as a navigation in the same PR.

**Rejected:**

- A dedicated `/search.json` with pre-rendered strings: it needs a second set of field-by-field, D10 and hidden-name rules, which the feed already has.
- Composing the answer in JavaScript from the feed's enum values (state, type): the D6 and D10 wording would be assembled by code that no static check reads; L7 reads a script's literals, not what it composes from them.
- Pagefind, a Rust tool. Its browser runtime is WebAssembly, so `script-src` would need `'wasm-unsafe-eval'`, a source the `site` check refuses (`CSP_SOURCES` holds only `'self'` and `'none'`) and a relaxation of the criterion "same-origin scripts only"; it emits a generated multi-file bundle, against one pinned source file per script (part 5); and its full-text ranking has no refang or host semantics (part 3).
- A Rust build-time index generator: it would parse the records a second time next to Hugo, which already publishes every key in `/feed.json`, and add a toolchain pin to `tools/pins.env` and to CI.
- A Rust matcher compiled to WebAssembly: the same `'wasm-unsafe-eval'` relaxation, and a binary that neither L7 nor a review reads, against the reviewable source that `SCRIPT_SHA256` pins.
- npm search libraries: D3.

### 2. The A to Z page

`/a-z/` (`content/a-z.md`, with the front-matter switch `a_z = true` read by `layouts/page.html`, the pattern of `channel` and `checklist`). One `ul.index-list` with one `li` per report and campaign record:

- A report entry keeps the list-item contract of render rule 3 (one record link, its D6 chip, its `record-date`) and adds its type (`name_type.*`), its visible aliases (`record.also_seen_as`, each through `record-name.html`, so a persona alias carries the D10 label; none for a hidden name) and its campaign family (`campaign_line.named` plus the campaign link, or `campaign_line.unattributed`).
- A campaign entry: its link, date, the type `a_z.campaign_type` and its aliases.
- After the list, the no-report block (part 4).

Order: the plain-text name as `record-name.html` renders it, lowercased, then the section, then the slug. This is the key of `record-list.html` plus the section, because a report and a campaign may share a slug, and it sorts a hidden name by its placeholder, so its position leaves no trace of the name.

No-JavaScript path: the Home search form submits `get` to `/a-z/`, and a visible link to `/a-z/` sits in the search card whether the script runs or not.

**What an entry shows (STOP 1 decision 1, operator, 2026-11-08, as recommended):** name (with the D10 label), D6 chip, date, type, aliases and the campaign family named without its source; no state sentence and no D7 label. Why: the entry is also what an exact answer and every partial candidate show (part 4), and an answer has to fit one phone screen (SPEC §2, §8 Mobile). The state sentence (82 characters in the name abused state, 62 in the front state) would add a paragraph to every entry, at least one more line at the 412 CSS px viewport, against the one-screen height that `SEARCH_PARTIAL_CAP` is derived from (Numbers). The entry also keeps the list-item contract of render rule 3 that every record list already follows: Home and `/reports/` show the chip without the sentence. The D6 chip carries the state, and the report page, one tap away, holds the state sentence, the D7 label and the source. The fetch size is no reason either way: the sentence is one of two fixed strings, which gzip stores as back-references, 1.6 bytes per entry on a synthetic list of 550 entries at level 6 (19,160 bytes without the sentence, 20,054 with it). **Weak point:** an exact answer for a real company's name carries only the two-word chip ("Name abused"); the sentence that says the name was used without the company's involvement is one tap away on the report page.

**No lookup by artifact without JavaScript (STOP 1 decision 3, operator, 2026-11-08, as recommended; decided scope, not an open limit).** SPEC §6's fallback stays as written: `/a-z/` lists names and campaign families, not artifacts, and no follow-up issue is filed. Why:

- (a) D10 and render rule 4: a persona's artifacts can contain the persona's name (a handle, an email address), and rule 4 exempts them only inside that persona's own artifact boxes on its own report page. On `/a-z/` each would need the label or would be a finding.
- (b) `/a-z/` is also what `search.js` fetches, so artifacts there would cut the record ceiling of `SEARCH_FETCH_BUDGET` (Numbers), and a separate artifact list would need its own page, its own render rules and its own Lighthouse audit.
- (c) The share of visits without JavaScript is small. GOV.UK measured in 2013 that 1.1 % of 509,314 visits did not receive JavaScript enhancement: 0.9 % had JavaScript enabled but it did not run, 0.2 % had it disabled or unsupported (GDS blog, "How many people are missing out on JavaScript enhancement?", 2013-10-21, https://gds.blog.gov.uk/2013/10/21/how-many-people-are-missing-out-on-javascript-enhancement/). The figure is from 2013, and no newer public measurement is known.
- (d) Report pages carry every artifact, and search engines index them (SPEC §2), so a web search for an artifact reaches its report page without the site's script.

**Weak point, stated:** a visitor without JavaScript who holds only a hash, a repository or a domain that does not carry the app's name has to use a web search, and a brand-new record may not be indexed yet.

**Rejected:**

- A `<noscript>` link to the index: `site` rule (i) and `render` read `<noscript>` content as raw text and as hidden content, and a visible link serves both states with no new rule.
- `/reports/` plus `/campaigns/` as the fallback: two lists without aliases, type or family, where the issue asks for one alphabetical index of every report and campaign.
- Showing the state sentence and the D7 label in every entry (decision 1): the height per entry above, for wording one tap away.
- Artifacts on `/a-z/` or on an artifact page without JavaScript (decision 3): reasons (a) to (d).

### 3. Matching rules

The contract that `search.js` (PR 3) and the independent Python oracle `search_expect` of reflow case (8) (PR 4) both implement:

- `fold(s)`: NFKC; every code point of `DEFAULT_IGNORABLE` (the ranges `tools/sitecheck.py` already uses, Unicode's Default_Ignorable_Code_Point) removed; every `DOT_CHARS` member to `.`; NFC (*M4 PR 4 fix round 1*); Unicode default lowercase (`toLowerCase` in JavaScript, `str.lower` in Python); runs of whitespace to one space; trimmed.
- `refang(s)`: the `DEFANGS` table of `sitecheck.py` (`[.]`, `[://]`, `[:]`, `[@]`) and `hxxp` to `http`, applied after `fold`.
- `bare(s)`: a leading `http://` or `https://` removed, then a leading `www.`, then a trailing `/`.
- Keys of an entry: the name keys `fold(name)` and `fold(alias)` (a `null` name gives none); the value keys `bare(refang(fold(v)))` for every artifact value, handles also without a leading `@`; the domain keys, the value keys of `domains[]` without a trailing `.`.
- Query forms: `f = fold(q)`; `r = bare(refang(f))`; `r0`, `r` cut at the first `?` or `#`; `r_at`, `r` without a leading `@`; and the host `h`, which is `r0` cut at the first `/`, after its last `@`, before its `:`, without a trailing `.`, formed only when `r0` holds a `.` and no space.
- **Exact:** `f` is a name key, or `r`, `r0` or `r_at` is a value key, or `h` is a domain key or ends with `.` plus a domain key. URL artifacts give no host key, because a payload on a shared host would otherwise answer for every link on that host. Exact answers are all shown, in `/a-z/` order: a key shared by several records is rare, and each record is an exact hit.
- **Partial**, only without an exact match and only when `fold(q)` has at least `SEARCH_PARTIAL_MIN` code points: `f` or `r` is a substring of a name key or a value key; the first `SEARCH_PARTIAL_CAP` matches in `/a-z/` order.
- **None:** neither. An empty `f` shows no section, and focus stays in the input.

**Why:** a candidate pastes what they received, a live URL with a scheme, `www.`, a path or a query, a handle with or without `@`, or types a name in any case. Each query form strips one such difference, and the feed holds the defanged form, so both sides are folded and refanged to meet in the middle (#5 criterion "a pasted live URL or bare domain matches the record's defanged artifact"). The fold reuses the tables the record checks already use, so the search and the defang checks agree on what a dot and an invisible character are. Exact match has no minimum length, because D6 names Nx, a two-character package name.

**Weak point:** JavaScript and Python may disagree on an edge of `fold`, because Chrome and the runner's Python can ship NFKC tables of different Unicode versions. Case (8) types the fixture records' own values and every member of the two tables, which both versions know, and a disagreement is a finding that names the query, not a silent pass.

**Rejected:** a host key from URL artifacts (the shared-host answer above).

*Amendment, 2026-11-09 (M4 PR 3, #5; fix round 1, review finding 2):* `SEARCH_PARTIAL_MIN` holds for each form the partial match tests, not only for `f`: the partial match tests `f` and `r`, and a form with fewer than `SEARCH_PARTIAL_MIN` code points tests nothing. Why: `bare` and `refang` can cut `r` far below `f` (`hxxp://ex` is 9 code points as `f` and 2 as `r`, `www.e` 5 and 1, a bare scheme 0), and a one- or two-character fragment is in most names, so it would list the first `SEARCH_PARTIAL_CAP` entries, a real person's or company's name among them, as close to an unrelated query; the minimum exists to stop exactly that (Numbers). *Fix rounds 3 and 4 (delta review findings):* in both branches a form takes part in a comparison only when it holds a letter or a digit (Unicode general category L or N, after `fold`), on either side: a key whose `fold`, `refang` and `bare` leave nothing (a file name `/`, a handle `@`, a value that is only a scheme or `www.`) or only punctuation, symbols, separators or format characters (`-`, `?`, `~`, a braille blank U+2800) is no key, and a query form of the same kind (`r`, `r0`, `r_at` or `h` of `/`, `www.` or `hxxps://`; `-`, ` - `, `?` or a lone U+2800 as `f`) is compared with nothing. Why: such a key equals every query of the same kind and is a substring of everything in the partial branch, so a moderated record with a file name `-` answered "Found in the registry" for a query of one dash, or for an invisible braille blank a visitor pasted. A form without a letter or digit carries nothing a visitor searches for. No records rule refuses such an artifact: the search ignores the key, the artifact still shows on its report page, and the report stays reachable by its name, its other names and its other artifacts. The minimum of the partial branch stays as above. The whitespace that `fold` collapses is Python's `str.isspace` set (`str.split()`), which `search.js` holds as code point ranges, so the script and the oracle collapse the same runs. Every value of the feed is read through a type-checked accessor: a field that is missing, `null` or of another type (an optional `sha256[].file_name`, an artifact list a report does not have) gives no key, so one schema-valid record never turns the search off. A feed entry that `/a-z/` does not show gives no answer on Home: an exact match on it hands that one query over to `/a-z/`, and an `/a-z/` entry the feed lacks matches nothing.

### 4. Result display

Home holds `div#search-results.search-out[hidden]` with three hidden sections: `#search-answer` (heading, an empty `ul.index-list`, the What to do now panel of the report pages), `#search-partial` (heading, an empty `ul.index-list`, the `/a-z/` link, the no-report block) and `#search-none` (heading, the no-report block). The script fetches `/feed.json` and the form's `action` page in parallel on the first `focus` of the input or the first submit, never on load, sets `aria-busy` on `#search-results` while it waits, then clones the matching `/a-z/` entries (`document.importNode`), reveals exactly one section and moves focus to its heading (`tabindex="-1"`), which also scrolls the answer into view. The query is never echoed into the page. A failed fetch, or a feed `version` other than 1, hands over to the no-JavaScript path (`form.submit()` to `/a-z/`). No `innerHTML`, no timers, and no URL other than `/feed.json` and the form's `action`.

**Why:** no request is made before the visitor acts, so Lighthouse's performance measure of Home is unchanged; the fetch starts on focus, so it runs while the visitor types (`SEARCH_FETCH_BUDGET`, Numbers). The query may be a live attacker URL (D8), and the input already shows it, so echoing it would only put a live form into page text. Moving focus to the heading tells a screen-reader user that the answer came and puts it at the top of a phone screen. The no-report block of the result sections says that not finding a report does not mean the name is safe, names what the search looks at (names, other names and artifacts, not names hidden on request), and links to Before your call and Report a scam (#5 criterion, worded as the amendment below explains). Cloning keeps the script free of copy and of markup strings.

**Weak point:** between PR 3 and PR 4 the revealed sections are proven only by their static rules (render rule 16 and the hiding rule); case (8) is their outcome half. Pages stays off until M6, so nothing is public in between.

**Rejected:** search as you type: it needs a debounce constant with no data behind it, and the criterion is one query and one submit.

*Amendment, 2026-11-09 (M4 PR 3, #5):* the three sections carry the class `search-out` too, not only `#search-results`, so the pinned `.search-out[hidden]` rule hides each section whatever author `display` its `card` class gets once the box is revealed. The no-report block of the two result sections states what the search looks at, not what the registry holds: the search matches names, other names and artifacts but not names hidden on request (a hidden persona's feed entry has `name` `null`), so "the registry has no report" would be false for a hidden name, the absence claim of #36's review finding 7. Its sentence is `no_report.text`, the none heading `search.none_heading` says that no report matches the search, and the partial heading names the shown entries without calling them names, because a partial match can come from an artifact value. The wording is the operator's D7 decision at STOP 2 of M4 PR 3. *Fix round 1 (review findings 3 and 4):* the script calls every method of the document and the form through its prototype (`HTMLFormElement.prototype.submit.call(form)`, the `action` attribute read with `Element.prototype.getAttribute`), because a form control named `submit` or `action`, or a named image, shadows the property; render rule 15 (e) pins the search form as an exact element tree, and rules 15 and 16 pin the exact ancestor chain of the form, the result box, the A to Z list and its no-report block, so no wrapper (`popover`, `inert`, `hidden`, `dialog`, `details`) or added attribute can conceal or disable them; and reflow case (6) reveals each result section in S0 and requires it perceivable and operable (`checkVisibility` of the box and of every element with text, with the opacity and visibility checks; focus on the heading; `elementFromPoint` at the heading's centre).

### 5. Scripts

*Amends ADR-0004 part 11 ("at most one script").* Two pinned scripts: `copy.js` on every page and `search.js` on Home only (`eq .Kind "home"` in `baseof.html`), both through `resources.Get | resources.Minify | resources.Fingerprint "sha384"`, printed with `integrity` and `defer`. `site` rule (j) becomes: every built `.js` or `.mjs` file is `/js/<stem>.min.<96 hex>.js` for a stem of a `SCRIPT_SHA256` key under `assets/js/`, at most one file per stem, and every `<script src>` names one of them in the closed path form of `resource_path`.

**Why:** one pin per feature keeps each script's review and re-pin to its own change, and record pages do not load search code they never run.

**Weak point:** a second script on Home costs Lighthouse performance; it is deferred, a few KB minified and makes no request before the visitor acts, and the PR's `lighthouse` run measures Home at 95 or more.

**Rejected:**

- Merging the search into `copy.js`: one pin for two features, so a Copy fix re-pins the search, and every record page loads search code it never runs.
- A `resources.Concat` bundle: it reopens the ban of `LITERALS_RESOURCE_TARGETS`, which exists so that a served script comes only from one pinned source file.
