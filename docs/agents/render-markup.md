# The `render` check: page reading, link forms, rules 17 and 20

Read this before you change how `sitecheck render` reads a page, a link form, the markup of a report
page or the set of elements and attributes a page may hold. The render rules are numbered across
these files: 1 to 3, 5 to 8 and 14 in `docs/agents/render-records.md`; 4, 9 and 19 in
`docs/agents/render-names.md`; 10 to 13, 15 and 16 in `docs/agents/render-search-feed.md`; 17 and 20
here; 18 in `docs/agents/intake.md`; 21 in `docs/agents/link-preview.md`.

## How a page is read

`render --records <root> [--schemas <dir>] [--fixtures <dir>] [--no-feed] [--no-search]
[--no-report-pins] [--no-intake] <public>` ([ADR-0004](../adr/0004-record-model.md), milestone 3):
the markup contract of the built record pages, the data feed, the A to Z page and the hidden result
sections of the Home search.

It loads the records as `site` does (a record finding fails it too) and reads every page into an
element tree that keeps each element's text (whitespace collapsed) and class list, so rules are
scoped to the class hooks `state-chip`, `state-sentence`, `state-basis`, `record-label`,
`persona-label`, `campaign-line`, `attribution`, `artifact` and `record-date`.

Hidden content (inside a `hidden` attribute of any value, `aria-hidden="true"`, the class
`visually-hidden`, `<template>`, `<noscript>`, `<select>` or `<datalist>`, an SVG `<title>` or
`<desc>`, a `<dialog>` without `open`, or a `<details>` without `open` apart from its `<summary>`,
its loose text included) never meets a requirement: a hook element there is a finding, and a hook's
text is its visible text; from Replikanti/interviewscam#51 rule 20 below confines these constructs
to the placements P1 to P4, where the browser hides them as this reading does.

The tree infers no end tags: any element closed without its own end tag (by an ancestor's end tag or
the end of the page; until M4 PR 3 fix round 9 only `li`, `p`, `dt`, `dd`, `tr`, `td`, `th` and
`option`) is a `markup:` finding, and the class-scoped rules skip that page, because they would read
a nesting no browser builds (Hugo's minifier keeps end tags): a formatting element (`a`, `b`, `big`,
`code`, `em`, `font`, `i`, `nobr`, `s`, `small`, `strike`, `strong`, `tt`, `u`) left open stays on
the parser's list of active formatting elements and is reopened around later content, so a `<s>`
left open in the lead moved the whole search form and `#search-results` into it while rules 15 and
16 read the tree they pin (delta review 8 finding 1); reflow case (9) is the outcome half.

Foreign content (fix round 10, delta review 9 finding 1; `foreign_markup_problems`, on HTML pages):
Python reads `<svg>` and `<math>` content as plain elements, while the HTML parser breaks a breakout
element (`<s/>`, `<b>`, `<p>`, `<font color>`, ...) out of SVG and reopens it around all later text,
so every `<svg>` of a built page must be exactly one of the three trees
`layouts/_partials/icon.html` emits as the minifier writes them (`icon_trees`: search, warning,
check; element names, every attribute and value, the children in order, no text), compared as a
whole tree, not by a list of breakout elements; `<math>` anywhere is a finding (no template emits
it); self-closing syntax on an HTML element that is not void (`<div/>`, outside `<svg>` and
`<math>`) is a finding, because the parser ignores the slash; and an end tag that closes no open
element is a finding (`</p>` inserts a `<p>`, `</br>` a `<br>`).

## End tags a start tag implies

The end tags a start tag implies (fix round 12, delta review 11 finding 1; `IMPLIED_RULES`,
`RenderPage._implied`): Python nests every start tag where it stands, while the HTML parser's "in
body", table, cell, row, caption, column-group and select modes close, pop, ignore, rename or move
elements for some start tags while a matching element is open, so outside `<svg>` and `<math>` each
such start tag is a finding, one rule per spec step:

- `close-p` (every member of `CLOSE_P_TAGS`, "close a p element" with a `<p>` in button scope, `hr`
  and `table` included),
- a heading in a heading, `li` in `li` and `dd`/`dt` in `dd`/`dt` (the spec's loop, which stops at a
  special element other than `address`, `div` and `p`),
- `a` in `a` (back to the last marker), `nobr` in `nobr`, `button` in `button`, `form` in `form`,
  `option`/`optgroup` (and `optgroup` in `optgroup` inside a select),
- any content of a `<select>` but `option`, `optgroup` and `hr` (Chrome 143 keeps it in a
  customizable select, the "in select" mode of other parsers drops it, so it is refused for all),
- the implied `<tbody>`, `<tr>` and `<colgroup>` (recorded in M4 PR 4, no code change: the pinned
  minifier drops an explicit `<colgroup>` start tag, so a template with `<colgroup><col></colgroup>`
  is refused as `implied-colgroup`; this fails closed, and Goldmark never emits `colgroup`),
- a table part in an open cell, row, section or caption, a table directly in a table, column-group
  content, foster parenting (an element or non-whitespace text directly in `table`, `tbody`,
  `thead`, `tfoot` or `tr`),
- the ruby annotations (fix round 13: `rb` and `rtc` while a `ruby` is in scope and the current
  element is one of `IMPLIED_END_TAGS`, `dd`, `dt`, `li`, `optgroup`, `option`, `p`, `rb`, `rp`,
  `rt`, `rtc`; `rp` and `rt` the same without `rtc`),
- `<image>` (read as `<img>`), `<frameset>`, a table part (`caption`, `col`, `colgroup`, `tbody`,
  `td`, `tfoot`, `th`, `thead`, `tr`) without an open `<table>` and `<frame>` anywhere ("in body"
  ignores them; fix round 13), and `<hr>` in a select while an `option` or `optgroup` is open (fix
  round 13);
- and the tokenizer forms U+000D and U+0000, and a numeric character reference to a code point of
  `DROPPED_CHARREFS` (`page.dropped_charrefs`, read as site rule (i) reads it, one finding per code
  point with its first spelling; Replikanti/interviewscam#59), which `html.parser` drops and the
  browser keeps, and a legacy named reference before an ASCII letter, digit or `=`
  (`page.legacy_refs`, read as site rule (i) reads it, one finding per name with its first spelling;
  Replikanti/interviewscam#64), which `html.parser` before Python 3.14 decodes in an attribute value
  and the browser keeps.

A stray `<head>` in the body is the skeleton's finding (site rule (m)). Both trees build none of
them. Reflow case (9) is the closure for parser rewrites; these rules cover the spec steps that QA's
differential oracle (every tag pair and 8,250 table, select and list triples against Chrome) and the
review exercised, so that `check.sh` catches those without Chrome, and do not claim the rest of the
spec.

Rows: one per rule and per `CLOSE_P_TAGS` member, foster text, U+000D, U+0000, the reviewer's
`i-pdiv` and `i-anest`, and PASS rows for nestings the parser keeps (a nested list or `dl`, a
`<div>` in a `<button>` in a `<p>`, a table in a cell, an `<a>` in a cell inside an `<a>`).

Each is a `markup:` finding and the page is not read by the class-scoped rules
(`RenderPage.unread`), which `cmd_render` sets right after the parse, before any rule reads the page
(fix round 11: set later, it left the own-page exemptions of rule 4 on for a page with foreign
content).

Rows: one per start tag of the parser's breakout list inside the search icon, `font` with `color`,
`face` or `size` and plain, the end tags `</p>` and `</br>`, other SVG content and attributes, each
icon tree, `<math>`, self-closing syntax, and the reviewer's `g-svgs`, `g-mathb` and `g-azsvg`; the
earlier rule 16 and 15 (e) icon rows now expect the `markup:` finding.

## Link forms

Links are read against a closed grammar, with nothing trimmed, decoded or resolved (`link_target`,
[ADR-0004](../adr/0004-record-model.md) part 9, Replikanti/interviewscam#50): a navigation
(`NAV_TARGET_ATTRS`: `<a>`/`<area>` `href` or `xlink:href`, `<form action>`,
`<button>`/`<input formaction>`) is `#slug`, a page path (`/` or `/slug/slug/`), a page path with
`#slug`, a member of `INTERNAL_FILES`, or `https://` with a plain lowercase ASCII host that is not
the site's own (`OWN_HOST`) nor its GitHub Pages host (`PAGES_HOST`) nor under either, the rest
printable ASCII without the backslash; on `<form action>` also exactly `INTAKE_ACTION`.

A link in any other form is a rule 7 finding and no link to any other rule (`site_path` is `None`).

The fixed wording lives in `sitecheck.py` on purpose, independently of the templates, so a copy
change shows up in a safety-net diff. Rules 17 and 20 follow; the top of this file names the file of
every other one.

## Rule 17: the report pages

(17) the report pages (M4 PR 4, the amendment of #5's plan at STOP 2 of M4 PR 3; off with
`--no-report-pins`, which only the self-test's hand-made render fixtures get, because their report
pages predate today's templates; `wiring/render-report-pins` proves neither render step passes it):
on each report's own page, the regions that carry D6, D7 and D10 wording are exact template trees,
the mechanism of rule 16 (`report_regions`, `report_page_problems`; `shape_problems` and
`region_problems` raw in count, order and nesting, every attribute byte for byte, every text and the
region's whole text): the `<h1>` (with the `persona-label` span of a visible persona), the
hidden-name notice with its `/corrections/` link (only for a hidden name; none otherwise), the type
line `p.record-type` with the chip, `p.state-sentence`, `p.record-label`, `p.aliases` (visible
aliases, each with the label for a visible persona; none for a record without them), the What to do
now panel (`what_to_do_tree("h2")`: heading, icon, sentence, both links), each exactly once and
directly in `HTML_CHAIN`, then the campaign line (`campaign_line_tree`: shape only, the campaign
link, the source link, the `<code>` of an artifact basis and its box label; rule 6 pins its text) in
`div.card`, and `ul.state-basis` with its `li` texts in
`section.card[aria-labelledby=what-was-checked]`, in that document order; from fix round 1 also the
breadcrumb (`nav.breadcrumb` with its three items, the last one the name as it renders) and the lead
(`p.lead`, exactly `params.summary`) as exact trees with their text;

the page's visible text holds its own state sentence exactly once and no text of the page, hidden
content, JSON-LD strings and attributes included, the other state's sentence
(`state_text_problems`), both sides read three ways (`sentence_folds`, fix round 2 and
Replikanti/interviewscam#28, [ADR-0005](../adr/0005-search.md) part 6) and a sentence counted under
a reading when that reading of the page holds that reading of the sentence:

## Rule 17: how the state sentence is read

These are the readings of the state sentence alone. Names have their own set under the same labels
(`NAME_READINGS`, `docs/agents/render-names.md`).

- R0 folds as the search folds (NFKC, invisible characters removed, case folded; NFD instead of NFC,
  so the combining marks drop out and an accented copy reads as the sentence) on letters and digits
  only;
- R1 is the UTS #39 confusables skeleton of the vendored, pinned `tools/unicode/confusables.txt`
  (`_skeleton`: NFD, invisibles dropped, the table with the combining marks still in place (it reads
  18 marks as letters or digits, U+0C02 as `o`), then the remaining marks dropped and the table
  again, then case fold, NFKC, NFD, invisibles, the table and the marks again until nothing changes,
  at most `SKELETON_ROUNDS` (4) rounds, a usage error past them), then only `str.isalnum` characters
  that are not modifier letters (Lm);
- R2 is R1 with the 10 capitals whose prototype is `l` (`CAPITAL_L`) read as their case fold first;
- R3 is R1 with every `i` read as `l` on both sides (fix round 1: a caseless capital I such as
  U+2110 or U+1D5A8, `|`, U+FF5C, `1` or `l` for the `I` of an upper-case text);
- V1 to V3 are R1 to R3 over the order a browser draws the text in (`visual_order`: UAX #9 for one
  left-to-right paragraph without explicit formatting characters, `bidi_resolve`, X9, W1 to W7, N0,
  N1, N2, I1, L1 and L2, with the classes and brackets of the vendored `DerivedBidiClass.txt` and
  `BidiBrackets.txt` of Unicode 18.0.0, held to the 45,807 lines of
  `tools/unicode/BidiCharacterTest-ltr.txt` by `confusables/bidi-conformance`; of the BN characters
  X9 removes, `visual_indices` puts back only the four `SHORTHAND_CONTROLS`, which draw as a box, at
  the level before and the level after them, `confusables/visual-order-shorthand`,
  `visual-order-other-bn`, Replikanti/interviewscam#70), so a right-to-left
  look-alike that draws reversed (U+10C21 + U+05E1 stored for `rn o`, drawn `o rn`) is read as
  drawn;

rule 17 reads the page texts with one paragraph separator (U+2029) between the blocks of
`BIDI_BLOCK_TAGS` and at every `<br>` (`Element.bidi_text`, fix rounds 2 and 3; joined tight, as
inline text lays out; the attribute values and JSON-LD strings through `page_value_texts`), so each
block resolves on its own as in the browser, and its whitespace is collapsed only as CSS collapses
it (`BIDI_COLLAPSIBLE`: space, tab, LF, CR, FF; never `str.split()`), so a line feed in an element
of `BIDI_PRESERVE_TAGS` (`pre`, `listing`, `plaintext`, `xmp`, `textarea`) and U+001C to U+001E and
U+0085 anywhere end a paragraph and a tab there or a U+001F is a segment separator (rows
`state-block-split-p`, `-br`, `-li`, `-heading`, `-closing-boundary` and two controls,
`state-pre-lf`, `-tab` and two controls, `state-p-001c` to `-001f`, `-0085`, `-2029`,
`state-own-twice-block-split`, `state-hidden-block-split`; the table rows write a code point as
`\u{XXXX}`);

the other sentence is looked for in the shown text and in the text with hidden content alike (fix
round 4: either alone misses a sentence split by what the other holds; rows
`state-hidden-span-split`, `state-artifact-split-copy-button`, the hidden Copy button between two
artifact boxes), in a percent-encoded attribute value (`state-attribute-percent-encoded`), and loose
text of a closed `<details>` is hidden (`state-own-in-closed-details-passes`, which rule 20 now
refuses with exactly its two findings);

the own sentence must count exactly once under each of the seven readings (the message names the
first other count) and the other sentence under none; so a soft hyphen, a zero width character,
`| lower`, a fullwidth letter, a look-alike of any script and case (Greek capital Nu, Cyrillic Te,
U+0131, U+0251, U+0585, U+00F8), a combining mark the case fold turns into a letter (U+0345), a mark
the table reads as a letter (U+0C02, U+0D02, U+0C82 for `o`), the ASCII look-alikes `I`, `1`, `|`,
`0` and `rn`, punctuation or a markup split cannot hide a sentence (rows `state-fold-*`, one per
`DEFAULT_IGNORABLE` range, `state-lookalike-*`, `state-skeleton-*`, `state-ascii-*`,
`state-mark-0345`, `state-mark-letter-*`, `state-upper-capital-iota` (R2 alone),
`state-pipe-between-words` (R0 alone), `state-lm-02cc-inside-word`, `state-own-twice-skeleton`,
`state-own-hidden-only` and `review-delta-*`);

what remains is a paraphrase, an ASCII multi-letter look-alike the table does not list (`vv` for
`w`, `cl` for `d`) a right-to-left run the browser soft-wraps across two lines, and an element the
stylesheet (not the HTML rendering section) makes a block, flex item or inline-block (`.artifact`,
`.artifact-meta`, the items of `.record-list` and `.checklist`, the inline-blocks `.record-list a`
and `.state-chip`; today fixed copy or a list item sits next to every record string there), which
the D7 review reads (rows `state-rtl-*` and `state-upper-*` for the fix round's closures); a bidi
control is no reading but render rule 19's finding (`state-bidi-rlo-reversed`);

a page with any number of `<main>` elements but one is a finding; and the children of `<main>` up to
the panel are exactly the breadcrumb `nav`, the `h1`, the notice of a hidden name, the type line,
the state sentence, the D7 label, the aliases of a record that shows them, the lead and the panel,
tag and attributes (`report_main_prefix`), so no element the templates do not emit (a
`<dialog open>` or any other layer) sits among those lines.

So a `<s>`, `<del>` or `<bdo dir="rtl">` around the state sentence (it then reads as retracted), an
element added inside the chip, the label or the panel, a panel deleted or reworded, or a link's href
or text changed is a finding; reflow case (9) proves the browser parses the page into this tree. The
other texts render pins on a report page (the artifacts and their lookups, rule 7; the sources list,
rule 6; the facts, evidence and body, record content) carry no D6, D7 or D10 wording and are pinned
by their own rules; case (9) compares the whole document in the browser.

## Rule 20: the closed markup vocabulary

(20) the closed markup vocabulary (Replikanti/interviewscam#51,
[ADR-0004](../adr/0004-record-model.md) part 14; `visibility_problems`, on every HTML page of both
builds, pages with a `markup:` finding included, no switch):

- every element outside `<svg>` and `<math>` is one of `VISIBLE_ELEMENTS` (the 33 elements the real
  builds emit plus the Goldmark elements `em`, `pre`, `blockquote`, `h4` to `h6`, `hr` and `br`) and
  carries only the attributes of its set (the pairs the real builds emit plus `h4.id`, `h5.id`,
  `h6.id`, `ol.start`), and `property` only on a link preview `<meta>` exactly where rule 8 admits
  it (`preview_property`, Replikanti/interviewscam#44, ADR-0009 part 2; in no set of
  `VISIBLE_ELEMENTS`);
- `hidden` only on a `<button>` with the class `copy` (P1), an element with the class `search-out`
  (P2) and a `<div>` whose only attribute is an empty `hidden`, right inside `form.intake` (P3, the
  honeypot);
- the class `visually-hidden` only on the skip link (P4: exactly
  `<a class="visually-hidden" href="#main">` with only the text `SKIP_LINK_TEXT`, the first element
  child of `<body>`);
- `<title>` only right inside `<head>` (P10);
- and (PR 2, `value_pin_heads`) the values of the text-bearing pairs it keeps are pinned, so no
  reader's region carries free attribute text: a Copy button (P1') holds exactly the text `Copy`,
  its `data-copy-done` and `data-copy-failed` are exactly the two statuses of `INTAKE_COPY_TEXTS`,
  and its previous element sibling is the one element its `data-copy-target` names or a `<span>`
  with the single class token `persona-label` right after that element, and its next element
  sibling, where `copy.js` writes the status, is exactly an empty
  `<span class="copy-status" role="status" aria-live="polite">` (`COPY_STATUS_ATTRS`, no child, no
  text);
- a `<nav>` `aria-label` is byte for byte `HEADER_NAV_LABEL`, `FOOTER_NAV_LABEL` or
  `BREADCRUMB_LABEL` (P5);
- `value` sits only on an `<input>` whose `type`, ASCII-lowercased and untrimmed, is `hidden` or
  `checkbox` (P6, the states that never draw it);
- `aria-labelledby` is one id naming exactly one `<h2>` or `<h3>` inside its `<section>` (P7);
- `aria-describedby` sits only on a control inside `form.intake` and each of its ids, once each,
  names exactly one `p.hint` in that form (P8);
- `role` is exactly `search` on a `<form>` and `status` on a `<span>` (P9);
- an attribute outside its element's set stays the vocabulary's finding alone.

So `<noscript>`, `<select>`, `<details>`, `<dialog>`, `<template>`, `popover`, `inert`,
`aria-hidden`, `title`, `alt`, `placeholder`, `aria-description`, `<del>`, tables, `<img>` and every
other construct the readers would read unlike the browser fail the page; a record body that needs
one fails closed until a `tools/` PR admits it with a pass row.

Class tokens split on ASCII whitespace only (`Element.classes`), as HTML and CSS split them, so
`class="button&nbsp;copy"` is no Copy button; and (fix round 1) a code point of `PARSER_ONLY_SPACE`
in tag markup outside a quoted value (`tag_space_hits`, site rule (i)'s reading) is a `markup:`
finding, because `html.parser` splits attributes there and the browser does not
(`<span class="search-out"` U+00A0 `hidden>` is no hidden element for the browser). One finding per
kind and page, with its count.

## The summary line

The summary line reads `render checked: N records (reports X, campaigns Y), R record pages, P HTML
pages, F files`, plus `; feed: X reports, Y campaigns, Z fields` when the feed rules ran on a valid
feed, and `; search: N entries on /a-z/, 3 result sections on Home` when rules 15 and 16 ran, and `;
intake: F forms, S result sections, P page URLs within 976, sitemap N entries, autocomplete=off on K
controls` when rule 18 ran (`no sitemap.xml` in place of the entries without one), and last always
`; visibility: N Copy buttons, N search-out, N honeypots, N skip links`, the placements of rule 20
met.

## Self-test rows

`wiring/render-report-pins` fails the same way for `--no-report-pins` (rule 17, M4 PR 4), that is
when a render step of `check.sh` passes that flag (`wiring/render-feed-rules` in
`docs/agents/render-search-feed.md`);

the `render-report/<row>` lines (M4 PR 4) run `tests/fixtures/render/report-cases.tsv` through
`search_cases_runner` (its label and its switches from the base case's marker files: the feed rules
with a `feed.txt`, rule 17 with a `report-pins.txt`) on `render/pass-report-pins`, one row per
branch of rule 17 and per kind of change (each wrapper `<s>`, `<del>` and `<bdo dir="rtl">` around
the state sentence, an element or attribute added in the chip, the label, the panel, the notice, the
aliases, the campaign line and What was checked, a region deleted, doubled, reworded or reordered, a
link's href or text changed, the notice or the aliases on a record that shows none);

the `render-charref/<row>` lines (`tests/fixtures/render/charref-cases.tsv` through
`search_cases_runner` on `render/pass-intake`) pin render's `markup:` reading of the numeric
character references that rule (i) of `docs/agents/site-html.md` refuses (the skip link's class with
`COUNT=1`, the h1 and the defang hint, the count rows and two PASS rows);

The `render-href/<row>` lines (Replikanti/interviewscam#50 and #72) run
`tests/fixtures/render/href-cases.tsv` the same way on `render/pass-internal-link-forms` (the closed
link forms of rule 7 and its lookup-service read), with `coverage` (a row per pair of
`NAV_TARGET_ATTRS` and per member of `LOOKUP_SERVICE_HOSTS`), `ascii` (every ASCII character in a
path, a fragment, a host and an address, and the Unicode look-alikes), `targets` (the exact path of
each form) and `url-parsers` (every use of the URL functions of `urllib.parse` in `tools/*.py`, per
function, equals a closed table).

The `render-visibility/<member>@<family>` and `render-visibility/<row>` lines
(Replikanti/interviewscam#51, `visibility_cases_runner`, `python3 -I -B`) run render rule 20: every
member of `tests/fixtures/render/visibility-members.tsv` (member, snippet, expect: `hidden`,
`hidden="until-found"`, `aria-hidden`, `<noscript>`, `<select>`, `<datalist>`, `visually-hidden`,
`<details>`, `<dialog>`, `<template>`, an SVG `<title>`, `popover`, `inert`, `title`, `<img alt>`,
`placeholder`, `aria-description`, and from PR 2 a free `<nav>` `aria-label`, a drawn `value`, an
`aria-labelledby` naming a `<p>`, `role="img"` and a Copy button out of place) put into every reader
family of `visibility-readers.tsv` (family, base, file, find, replace with `{M}` once: the h1, a
report list item, the own state sentence, the box after a persona label, the D7 label, the campaign
line, an attribution, an artifact list item, a section list, the search form label, an `/a-z/`
entry, a report lead, a `/data-feed/` description and the intake hint, on `render/pass-search`,
`pass-feed` and `pass-intake`),

then the rows of `visibility-cases.tsv` (name, base, file, find, replace, expect, further find and
replace pairs), one per branch and edge case (each placement and its variants, the class-token
splits, the refused elements and attributes, the Markdown set, a page with a `markup:` finding, and
from PR 2 each clause of P1' and P5 to P9: the `type` spellings of P6, the navigation labels, the
`aria-labelledby` and `aria-describedby` targets, the roles, and the Copy button's place, content,
statuses and status element), each with the row semantics of `search_cases_runner` and the switches
of its base's marker files;

`render-visibility/table` prints `M members x F families + B rows` and fails on a malformed table or
a pair without a passing row; `render-visibility/vocabulary` (fix round 1) requires
`VISIBLE_ELEMENTS` to equal `tests/fixtures/render/visibility-vocabulary.tsv` (tag, sorted attribute
names) exactly, and `render-visibility/channel-attributes` puts each attribute of `CHANNEL_ATTRS`
(the matrix's and the review's channel attributes) on each vocabulary tag that does not admit it,
alone on a minimal page, and requires exactly that one rule 20 finding;
`render-visibility/tag-space-hits` requires `tag_space_hits` to report every tag and code point of a
probe text and none inside a quoted value.
