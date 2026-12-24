# The `reflow` check: pinned regions, region cells, hit test, paint check

Read this before you change markup or CSS that can cover, move or hide a pinned region (the search,
the lists, the panels, the D6, D7 and D10 lines, the intake forms), and before you change a check
that reads the regions in the browser. The other cases, the launch and the switch that makes two
captures of one style the same picture (`--disable-partial-raster`) are in `docs/agents/reflow.md`.

## The regions as parsed

The pinned regions in the browser (fix round 9, delta review 8 finding 1; `REFLOW_REGIONS_SCRIPT`,
`static_regions`): on every page in S0, before any reveal, each region the render rules pin to a
tree (the search form, `#search-results` with its sections, the what-to-do copy and the no-report
blocks inside it, every `.index-list` and every `.no-report` block, the `/a-z/` list and block among
them; `REFLOW_REGION_KINDS`), found by the same test in the browser's DOM and in the file, is the
same in both: its ancestors (tag, namespace, every attribute) up to `<html>` and its whole subtree
(tag, namespace, every attribute, two names that lowercase alike both counted, every text with
adjacent text merged and CR normalised, comments skipped).

The file's tree is the one `region_problems`, `shape_problems` and `chain_problems` pin, so any
rewrite by the browser fails, whatever parser rule caused it; each differing region is one finding
naming the first difference (`region_differences`; for ancestors with the same tags, the innermost
one whose namespace or attributes differ, fix round 10), and the summary counts "pinned regions as
parsed".

## The region cells

The region cells (Replikanti/interviewscam#74, `REFLOW_REGION_CELLS`, `region_cells`): after case
(7)'s cells, every page is loaded afresh in seven more cells (341, 385 and 320 x 640 as in case (7),
and 1280 x 800, each with the script running and with scripting off), and in each run the page width
(a wider page is a "(1)" finding and that cell's checks do not run), the cell proof, case (6), case
(10) and the pinned regions, with the script running also each revealed search section and the
regions outside it (in the base cell too; "The revealed state" below); the summary says
`region cells: C of N measured (…): regions R, honeypots without a box H`, stderr
`reflow: region checks: X s in the base cell, Y s in N more cells, word step W s`.

After that line, one stderr line per cell run: `reflow: region cell W x H CSS px <state>: S s on N
pages, at most M s (<page>); record pages S_r s on N_r, at most M_r s (<page>)`
(Replikanti/interviewscam#82; record pages are `PREVIEW_RECORD_PAGE`, priced apart in ADR-0007 part
1; no verdict reads it).

`--no-region-cells` (the self-test only; `wiring/reflow-region-cells`) leaves them out
(`region cells: not run (--no-region-cells)`); `--wide-region-cells` (records mode,
`wiring/records-reflow-argv`; Replikanti/interviewscam#82, [ADR-0007](../adr/0007-repo-split.md)
part 1) runs them in the base cell and in the two cells of `REFLOW_WIDE_REGION_CELLS`, 1280 x 800
with the script running and with scripting off
(`region cells: C of N measured (1280 x 800 CSS px, …)`), whose premises on the pinned stylesheet
`tests/reflow/test_region_cells.py` holds (`Premises`); the two flags exclude each other (exit 2).

The region captures are read by `png_rows_bulk` through a 9-image cache (`region_png_rows`); case
(7) compares its captures with `png_rows`, the path Replikanti/interviewscam#79 measured, and
joining the two decoders is a change of its own.

## The revealed state

While a result section is revealed, every pinned region outside `#search-results` is checked with it
(Replikanti/interviewscam#80, ADR-0003 part 6 amendment; `REFLOW_REVEALED_OUTSIDE`, `outside` in
`reflow_hits`): in the four region cells with the script running and in case (8) at 412 px, never
with scripting off, where nothing is revealed. A rule such as `#search-none h2{outline:…}` can cover
the title or the form in that state alone.

In the region cells the shown section's list holds the first five entries of the tree's own `/a-z/`
(`REFLOW_REVEALED_ENTRIES`, `revealed_entries`), none on the production tree; `/a-z/` not loading,
without its list or with another number of entries than its file is a finding. After the three
sections `#search-answer` shows once more with the first entry alone (`… #search-answer revealed with
one entry`), as most exact answers do: a rule on `li:last-child`, or on an entry that is first and
last, then draws nearest to the form. The summary says `revealed state: R regions outside the
sections, E entries in each list, #search-answer also with 1`, in records mode, where
both are left out, `revealed state: sections alone (--wide-region-cells)`; stderr has their seconds
per cell (`reflow: revealed state: 320 x 640 S s, …, case (8) S s`).

## The word step

The word step (Replikanti/interviewscam#81, ADR-0003 part 6 amendment; `REFLOW_WORDS_SCRIPT`,
`region_words`, `word_ink`, `word_problems`): in every region that `reflow_hits` captures, case
(8)'s included, each word (a run of non-space characters of one text node) has

- a font size of at least 13 px, a box, and 0.9 of its natural width;
- no drawing in the colour of its letters around it (`word_drawing`, by computed style up to the
  root: no text shadow, no decoration but the underline of `data/tokens.toml`, no generated text or
  marker larger than the word), because the ink probe would count it as ink;
- 0.73 of the ink the same word has on a canvas in the same font, smoothing and pixel phase (0.5 for
  punctuation alone; one more capture per slice, the region's glyphs transparent);
- one pixel at 4.5:1 when it holds a letter or digit, and no other word on it.

Each failure is a `(words)` finding, one per region and kind. Exempt is only a word in an element
with the `hidden` attribute that has no box; a slice another guard refused gives its region no word
verdict. The summary says `region words: N`, in records mode, where the step does not run,
`region words: not run (--wide-region-cells)`.

## The hit test and the paint check

The hit test and the paint check (M4 PR 4, PR 3 Known limit 6; `REFLOW_HIT_SCRIPT`, `reflow_hits`):
on every page in every region cell, every pinned region, a region without a box being a "(shown)"
finding (the search form, and outside `#search-results` every `.index-list`, every `.no-report`
block and the What to do now panel, so the `/a-z/` list and block and the panel of every report
page, and on a page with a state sentence its D6, D7 and D10 lines, the `main > h1`, `.record-type`,
`.state-sentence`, `.record-label`, `.aliases`, `.campaign-line` and `.state-basis` that render rule
17 pins; `REFLOW_HIT_KINDS`) is hit-tested:

for every box of every link, button and input in it, scrolled into view, `document.elementFromPoint`
at the box's centre must be the control or inside it, so a `<dialog open>`, a positioned layer or a
pseudo-element over a control fails;

then its paint is checked, each viewport-high slice of its box captured as is, with the region at
inline opacity 0 and restored (case (7)'s method and tolerance), so a region that paints nothing
visible (covered by a layer with `pointer-events: none`, transparent, clipped) fails; an empty
region (the production `/a-z/` list before M5) is skipped.

From M5b PR 3 the intake block (`section.send`) of `/report-a-scam/` and `/corrections/` and every
result section (`section.result`) of `/not-sent/` are regions too (a seventh kind of
`REFLOW_HIT_KINDS`), and the hit test reads `textarea` controls as well (fixtures
`fail-hit-intake-form-covered`, `fail-hit-not-sent-section-covered`,
`fail-hit-intake-textarea-hidden`). The summary counts "regions hit-tested and painting".

## The occlusion check: two captures

The pixel occlusion check (fix round 2, the class of delta review finding 2): for every pinned
region and every viewport-high slice of it, with no focus outside the region (blurred before the
first capture, restored after the last; a focus inside the region stays unless it can hold a caret,
so case (8) captures its revealed heading focused) and no running animation or transition (read
before the first capture, right after the hiding and after the second capture: `(animation)`), a
screenshot as rendered must equal one taken with every element outside the region and its ancestors
hidden by one adopted constructed stylesheet (`*:not(:root):not(:root > :nth-child(n))…:not(<region
path> *){visibility:hidden!important}` in `document.adoptedStyleSheets`, restored to the original
array after the second capture, so no selector of the page can tell the two captures apart; the
layout holds; the region's box must not move from the hiding to the second capture;
Replikanti/interviewscam#39),

so anything outside that paints over the region, an element, text overflowing its own box, a text or
box shadow, an outline, an indent, letter spacing or a pseudo-element, is a finding naming the
differing pixels (a pixel differs when a channel differs by more than `REFLOW_PAINT_TOLERANCE`, 8 of
255: CI's Chrome 156 renders one pixel of a rounded chip corner 1 apart between two captures of the
same paint);

## The occlusion check: the hiding is proven

the hiding is proven, not trusted (`isolation_problems`, the [ADR-0005](../adr/0005-search.md) part
6 amendment of Replikanti/interviewscam#39): after it, one `DOMSnapshot.captureSnapshot` with the
computed styles `REFLOW_SNAPSHOT_STYLES` lists the layout objects of the page (elements, text,
author shadow content and the pseudo-elements Chrome reports, not user-agent parts, a slot's own
box, `::scroll-marker-group` or a CSP-blocked frame's document), and every one outside the region
and its ancestors whose `visibility` is not `hidden` or `collapse` is an `(isolation)` finding (a
layered `!important` or id rule, a transition, an animation, a pseudo-element set visible, a nested
document), as is every layout object of an ancestor's own text or pseudo-element whatever its
characters (they paint above the region), a region missing from the snapshot or a snapshot of
another shape (fails closed; Chrome's empty style row of the document and its string index -1 for an
empty string are its own shape), every frame owner outside the region with a layout object
(`REFLOW_FRAME_OWNERS` or a `contentDocumentIndex`, whatever its visibility: CI's snapshot holds no
document for a frame the CSP blocks), and a page whose stylesheets or focus did not come back;

- three blank captures with every element hidden (a second adopted sheet
  `*{visibility:hidden!important}`): with the canvas forced to black and then white
  (`REFLOW_BLANK_CANVAS`) each must show its forced colour alone, every pixel within
  `REFLOW_PAINT_TOLERANCE` of it (`pixel_canvas`), so paint that no element's visibility reaches (a
  user-agent part set visible, a slot's box, a scroll marker group), in any colour, the page's
  canvas colour included, is an `(isolation)` finding (Replikanti/interviewscam#39 fix rounds 1 and
  2);
- and, only when both pass, with the canvas forced to 1 px vertical stripes of the 13 opaque palette
  colours (`REFLOW_BLANK_PATTERN`, one 13 × 1 px tile `REFLOW_BLANK_PATTERN_CSS`) it must show those
  stripes in some horizontal phase, every pixel within 8 of its stripe (`pixel_pattern`), so a
  visible part that filters or blends what lies below it (a `backdrop-filter`, a `mix-blend-mode`),
  which keeps a flat canvas flat, is an `(isolation)` finding, `is not the stripes`
  (Replikanti/interviewscam#58; the region's scroll step lands on `Math.floor(y)`, so the captures
  start on a whole pixel and the stripes are not resampled);
- an element of the region's ancestor chain or of its subtree, the region and its pseudo-elements
  included, that is a Backdrop Root (`REFLOW_BACKDROP_ROOT_STYLES`, read from the same snapshot:
  `filter`, `mask-image`, `-webkit-mask-box-image-source`, `clip-path`, `backdrop-filter`,
  `-webkit-box-reflect` and `view-transition-name` other than `none` (on the root element
  `view-transition-name: root` passes, `REFLOW_ROOT_VIEW_TRANSITION_NAME`: Chrome's user-agent sheet
  sets it there, and the root is a Backdrop Root anyway), `opacity` other than `1`, `mix-blend-mode`
  other than `normal`, `will-change` other than `auto`, an unreadable value included) is an
  `(isolation)` finding, `is a Backdrop Root`, because a backdrop filter inside one reads only what
  that root paints, which the blank captures hide, so the stripes cannot reach it
  (Replikanti/interviewscam#58 fix round 1);

the element focused at the freeze, kept or blurred, is focused again after the last capture and
compared in every case; the images are compared only when no `(animation)`, `(isolation)` or moved
finding holds for the slice; the slice must also lie wholly inside the visual viewport at the three
reads around the pair (`reflow_view_finding`, whole pixels, no tolerance; else an `(isolation)`
finding, `lies outside the visual viewport`), because outside it Chrome can leave an old raster
tile, and an old second capture would hide a cover (Replikanti/interviewscam#77);

and before the first capture `reflow_hits` reads the page width against `screen.width`, whoever
calls it, so on a page wider than the emulated viewport (at any cell's width, or only with a result
section revealed) one "(1)" finding stands, `its regions were not captured`, the hit test's findings
stay and the call counts no region; `search_case` reads it once more right after Home opens at 412
px, because on a wider Home the tap can miss the form: the same "(1)" finding,
`the search was not run` (Replikanti/interviewscam#77, rows `reflow-search/wide-page-412`,
`wide-revealed-412` and `slice-outside-visual-viewport`);

the ancestors' own box paint that the CSS painting order draws above the region is a closed list
read from the same snapshot, `(ancestor paint)`: `outline-style` other than `none`,
`text-decoration-line` other than `none`, `overflow-x` or `overflow-y` `scroll` or `auto` (scroll
bars, hidden in CI) and `resize` other than `none`, on each ancestor and, read by the hiding script,
on each ancestor's `::first-line` and `::first-letter` (`pseudo_paint_items`)

case (8) parks the pointer outside the page after each tap and the paint script reads an empty
`:hover` at three steps (`reflow_hover_finding`; rows `guard-hover-*` and
`oc-pass-hover-rule-inert`, ADR-0005 part 6, Replikanti/interviewscam#55; the `:hover` rules
themselves are a closed list, `HOVER_RULES` and `css_hover_problems` in the `site` check, 3 rules,
plus `HOVER_VARS`, the custom property they read, fixtures `site/*-css-hover-*`;
`css_desync_problems` refuses a built stylesheet with a newline or one of the runs `/*`, `<!--`,
`-->` and `url(` (Replikanti/interviewscam#78) before any rule is read, fixtures
`site/fail-css-newline-*` and `fail-css-bad-url`) (rows `px-*`, fixtures
`fail-occlusion-overflowing-text` (the delta mutant), `fail-occlusion-hidden-capture-transition` and
`fail-occlusion-ancestor-outline` (the two lines of the delta review's finding 2) and
`fail-occlusion-line-*`, one per pinned-line selector; pass rows `oc-pass-*`; 0 findings on both
trees and every reflow fixture).

## The element-box check

The element-box check stays for its diagnostics (fix round 1): every shown element outside a region
and its ancestors whose box meets the region's box is a finding, whatever paints it there (a
positioned or transformed layer, a negative margin, an inline-block or flex item painted after the
region's text) and whatever its `pointer-events`, because the templates lay no element over another
outside a region;

and any `::before` or `::after` anywhere that paints in its own layer (computed `position` other
than `static`, a transform, `translate`, `rotate` or `scale`, opacity below 1, a filter or backdrop
filter, a clip-path or mask, `isolation: isolate`, a blend mode, `will-change`, paint or layout
containment, or a z-index) is one too, since its box cannot be read; the regions include the
breadcrumb, the h1, the lead and every pinned line of a report page and Home's title and lead
(fixtures `fail-occlusion-*`: the review's positioned layer after the panel, a dialog before
`<main>` on a report page and on Home, a dialog in `<main>` with a second `<main>`).

## Self-test: the unit suite and the rows

Unit suite `reflow-isolation`, `tests/reflow/test_isolation.py`, synthetic snapshots, synthetic PNGs
and a stub of the DevTools calls for `reflow_hits`, local and CI; rows `iso-*`, `anc-*`, `guard-*`,
`b-*` (a backdrop filter or blend under the stripes, Replikanti/interviewscam#58), `br-*` (one per
Backdrop Root trigger, a `<body>` box reflection, the review's bypass and a root on the region
itself; pass row `oc-pass-backdrop-root-none`), `hv-br-*` (a `:hover`-keyed Backdrop Root with the
pointer parked off and on the page), `px-tolerance-at` and `px-tolerance-above` pin the tolerance at
8 (PASS) and 9 (fail); the moved reads and the animation read after the second capture are a defence
no row reaches, measured;

the `reflow-region-cells/<row>` lines (Replikanti/interviewscam#74, CI only, counted with the reflow
fixtures) run `tests/fixtures/reflow/region-cells-cases.tsv` through `reflow_search_runner`, the
runner of the `reflow-search` rows (row format: `docs/agents/render-search-feed.md`), with the label
`reflow-region-cells` and mode `region-cells` (the region cells on, everything else off, the pinned
built stylesheet in the base `reflow/pass-region-cells`; every other reflow call of the self-test
passes `--no-region-cells`): the real stylesheet, a layout that differs without covering, the
counts, covers that only 1280 x 800, only one band or only scripting off shows (an outline, a grown
box of a listed class, a `::marker`, a new element of a listed class), a region without a box, the
honeypot and the Copy buttons per cell, a revealed section covered, a page wider than its cell, a
cell that does not apply (exit 2), and from Replikanti/interviewscam#81 the `words-*` rows (words
without a size, a box, room, ink or contrast, with a drawing in the colour of their letters, or on
each other, per cell and per kind, and the `pass-words-*` side of a bound); a fail row whose expect
names no other cell has the patch `BASE_CELL=1` and runs in the base cell alone;

the `reflow-revealed/<row>` lines (Replikanti/interviewscam#80, CI only, counted with the reflow
fixtures) run `tests/fixtures/reflow/revealed-cases.tsv` the same way with mode `revealed`: Home of
`reflow/pass-search`, the four cells with the script running, `REFLOW_REVEALED_OUTSIDE` as it ships.
Every other mode sets it to 0 unless the row's patch list sets it to 1
(`reflow-search/revealed-cover-412`, `reflow-region-cells/pass-real-stylesheet-revealed`);

the reflow fixtures `fail-hit-report-panel-covered` (a `<dialog open>` over a report page's panel),
`fail-paint-report-state-covered` (one over its state sentence) and `fail-document-quirks-mode`
cover the report-page hit test and the doctype in the browser.
