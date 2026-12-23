# The `reflow` check: cases (1) to (7) and (9), the launch

Read this before you change `sitecheck reflow`, its flags or its Chrome launch, a stylesheet rule
that can overflow at 320 CSS px, the Copy button's or the skip link's visibility, and before you
read a red reflow step. Case (8) is in `docs/agents/render-search-feed.md`, case (10) in
`docs/agents/intake.md`, the pinned regions and the region cells in `docs/agents/reflow-cells.md`.

## Cases (1) to (5): what fits in 320 CSS px

`reflow --chrome <bin> [--launch-timeout <seconds>] [--no-search] [--no-reveal-cells]
[--no-style-baseline] [--no-region-cells | --wide-region-cells] <public>`
([ADR-0003](../adr/0003-browser-checks.md) part 6, CI only, standard library only): serves
`<public>` on `127.0.0.1`, starts the runner's Google Chrome headless with `--remote-debugging-pipe`
(the DevTools protocol on file descriptors 3 and 4; no websocket, no registry code), with
`--disable-partial-raster` so that two captures of one style are the same picture
(Replikanti/interviewscam#79, ADR-0003 part 6 amendment; `reflow-cells/long-label-inside-385` fails
without it), emulates a 320×640 mobile viewport, loads every `.html` file and checks geometry, not
CSS properties:

- (1) page-level overflow, `document.documentElement.scrollWidth` above 320, naming the innermost
  elements that stick out;
- (2) every word of text (one DOM range per run of non-space characters) and the box of every
  replaced element (`img`, outermost `svg`, `video`, `audio`, `iframe`, `canvas`, `object`, `embed`,
  `input`, `select`, `textarea`, `meter`, `progress`) lies horizontally within [0, 320];
- (3) and within the box of every clipping ancestor (computed `overflow-x` not `visible`, `contain`
  with paint, `content-visibility` not `visible`: padding box; `clip-path` or `clip`: border box);
- (4) an element with the class `visually-hidden` has a box of at most 1 × 1 px and a computed
  `display` other than `contents`, and only then are it and its subtree exempt;
- (5) no `input`, `textarea` or `select` has a `scrollWidth` above its `clientWidth` (their text has
  no DOM range).

Tolerance 0.5 px.

## Case (6): elements hidden until their script runs

Two cases that are not about reflow (M3 PR 10, ADR-0003 part 6 amended; the outcome layer of the CSS
family, `site` rule (k) is the static one): after the measurement (S0, the script running) each page
is loaded twice more, S1 with scripting on and the script URLs blocked (`Network.setBlockedURLs`
`*.js`, `*.mjs`) and S2 with scripting off (`Emulation.setScriptExecutionDisabled`);

(6) the tree is read with `DOM.getDocument` (`depth: -1`, `pierce: true`, template content skipped)
and every element of a class of `REFLOW_HIDDEN`, the table of `site`'s hiding rule (each `button`
whose class holds `copy`, and from M4 PR 3 every element whose class holds `search-out`), gets its
computed `display` from `CSS.getComputedStyleForNode` (no page script runs, so S2 works): `none` in
S1 and S2; in S0 a Copy button anything but `none` (the script revealed it) and a search result
element `none` (no query was made, so the script reveals nothing on load);

and in S0 (M4 PR 3 fix round 1, review finding 3) each result section is revealed in turn as
`search.js` reveals it (`REFLOW_REVEAL_SCRIPT`) and must be perceivable and operable:
`#search-results` and every element of the section that holds text pass `checkVisibility` with its
opacity and visibility checks, the step scrolls the heading into view itself, focus (without its own
scroll) moves to the heading, and `elementFromPoint` at the heading's centre is the heading or
inside it, which reads the outcome of a popover or inert wrapper, `pointer-events`, an overlay or
CSS that hides part of a section;

in every state per class as many elements as `parse_page` reads in the page's file, and in S1 no
open or closed shadow root;

## Case (7): the skip link shown on focus

(7) on a page with a focusable `.visually-hidden` element, in S0, one Tab press
(`Input.dispatchKeyEvent`, with focus emulation) must focus an element with the class whose box is
then wider and taller than `REFLOW_REVEAL_MIN` (1.5 CSS px) and inside the 320 × 640 viewport,

and that element must paint (fix round 1, PR #33 review finding 1): its box is captured with
`Page.captureScreenshot` (clipped to the box, scale 1), again with the element's inline
`opacity: 0 !important` and `transition: none` (opacity keeps focus, visibility would not), and
again restored; the scroll position must not move, the first and third images must match and the
first and second must differ, both judged by the largest difference of one channel of one pixel
against `REFLOW_PAINT_TOLERANCE` (8 of 255), so a clip, a clip-path, an opacity, an ancestor's
opacity or filter, a covering element or a cause on no list fails, with a message that names the
element's computed opacity, visibility, clip and clip-path and the element at the box centre
(`png_rows` decodes Chrome's 8-bit PNG with the standard library);

and its label must be legible (Replikanti/interviewscam#34, ADR-0003 part 6 amendment): neither
`::before` nor `::after` has generated content (computed `content` outside `REFLOW_NO_GENERATED`,
`draws generated content`), `-webkit-text-security` is `none`,

## Case (7): the skip link styled as pinned

the link is styled as pinned (Replikanti/interviewscam#63, ADR-0003 part 6 amendment, in every cell;
it replaces #34's hand-listed placement properties): right after the Tab press, before any probe,
`REFLOW_STYLE_SCRIPT` reads the complete computed style (every property `getComputedStyle`
enumerates, with its value) of the five scopes `SKIP_LINK_STYLE_SCOPES`, the element
`a.visually-hidden`, its `::first-line` and `::first-letter`, `body` and `html`, and the chain of
the element and its ancestors, which must be `a.visually-hidden > body > html` (else one finding, no
property list); `style_problems` compares it with the pinned table `tools/skip-link-style.tsv`
(`SKIP_LINK_STYLE_PATH`, SHA-256 `SKIP_LINK_STYLE_SHA256`, loaded before Chrome starts by
`load_skip_link_style`, which refuses a symlink, another digest and every malformed form by line
with exit 2):

- B1, a property of a table row must equal its value exactly; the 22 pairs of
  `SKIP_LINK_STYLE_ALLOWED` meet their rule instead (`length`: a non-negative px length, for the
  link's width, height, inline-size, block-size, right, bottom, inset-inline-end and inset-block-end
  and the height and block-size of body and html; `viewport`: the cell's width within
  `SKIP_LINK_STYLE_TOLERANCE`, 1/64 px, for the width and inline-size of body and html; `origin`:
  the centre of the scope's resolved width and height within the larger of 1/64 px and one unit of
  the size's last of 6 significant digits (`SKIP_LINK_STYLE_DIGITS`, `style_origin_tolerance`),
  `Xpx Ypx` or `Xpx Ypx 0px`, for transform-origin and perspective-origin of all three);
- B2, a property neither names that is not custom (`--*` are skipped, their effect is caught) must
  equal Chrome's own value for the markup, from one style reference load per tree
  (`reflow_style_reference`: the first page in page order with an element of the class, loaded with
  `REFLOW_STYLE_REFERENCE_BLOCKED` (`*.css`, `*.js`, `*.mjs`) blocked, one Tab press, and the proof
  `REFLOW_STYLE_REFERENCE_PROOF`: no readable rule in `document.styleSheets`, an unreadable sheet of
  the page's origin counted as blocked (Chrome 158 keeps a blocked link as a sheet whose `cssRules`
  throws) and any other as a rule, no adopted sheet, the focused element of the class with computed
  position `static`, else exit 2), for `::first-line` and `::first-letter` the live element's own
  value, and without a reference load it fails closed;

a table or allowlisted pair this Chrome does not report fails (`which this Chrome does not report`);
a value equal to the reference's is named as Chrome's own, and the table's Chrome is named when it
differs; at most 10 differences per cell are named, `not styled as pinned: …`; a finding ends the
case before the ink probe, so the cell never counts as legible, and the first such cell of a run
prints `reflow: the observed skip-link style (R rows), to re-pin tools/skip-link-style.tsv after
review:` and the rows of a new table (`render_skip_link_style`; unit suite
`tests/reflow/test_style.py`, rows `reflow-style/*` and `reflow-style-cells/*` on the pinned built
stylesheet),

then the box is captured with only the text paint removed (`REFLOW_INK_PROBE`: `transition: none`,
`text-shadow: none` and `-webkit-text-fill-color: transparent`, each inline `!important`, restored
in reverse order; `color` would also change `currentcolor` outlines, borders and shadows, and a kept
shadow would be the reference the glyphs are compared with) and again restored, the scroll must hold
and the restored image equal the shown one, and at least `REFLOW_TEXT_MIN_PIXELS` (343, half of the
687 every page of both trees counts) pixels must reach `REFLOW_TEXT_CONTRAST` (4.5:1, WCAG 2.2 SC
1.4.3) between their colour as shown and the same pixel without the text (`text_pixels`,
`legibility_problem`, one luminance table `SRGB_LINEAR` with `tokens`; unit suite
`tests/reflow/test_legibility.py`, rows `reflow-search/legible-*` on the real built stylesheet,
fixtures `reflow/*-visually-hidden-legible-*`).

## Case (7): the six cells

Case (7) runs in six cells (Replikanti/interviewscam#61, ADR-0003 part 6 amendment;
`REFLOW_REVEAL_CELLS`): one width per band of `SITE_MEDIA_PRELUDES` (320, 341 and 385 CSS px,
derived by `reveal_widths` as `floor(rem x REFLOW_ROOT_FONT_PX) + 1` above each breakpoint plus
`REFLOW_WIDTH`), each with the script running (S0) and with scripting off (S2), height 640.

The base cell (320, S0) is the run above on the first load, its messages unchanged; each other cell
runs after the S2 loads as a fresh load with `Emulation.setDeviceMetricsOverride` (`reflow_emulate`)
and `Emulation.setScriptExecutionDisabled` set before `Page.navigate`, and `REFLOW_CELL_SCRIPT` must
prove the cell (`innerWidth`, `innerHeight` and one `matchMedia` per prelude, `cell_state_problem`)
or the run exits 2 naming the cell; the cell's findings are under
`public/<page> at <w> x 640 CSS px <state>`, its viewport bound is its own width
(`outside the 385 x 640 viewport`), a page without its focusable skip link in a cell is a finding,
and afterwards the session returns to 320 px with scripting on.

`--no-reveal-cells` (self-test only) keeps the hand-made reflow fixtures and the `reflow-search`
rows at the base cell; `check.sh` never passes it (`wiring/reflow-reveal-cells`).

`--no-style-baseline` (self-test only) leaves the pinned style out for the hand-made reflow fixtures
(their own CSS), the `reflow-search`, `reflow-cells` and `reflow-launch` rows; `check.sh` never
passes it (`wiring/reflow-style-baseline`), and
`reflow_check <dir> [no-search] [no-cells] [no-style]` reads its words in any order.

## Case (9): the head and the whole document

(9) the head in the browser (fix round 8): for every page in S0, `document.head`'s element children
(tag, order, every attribute) equal the head `parse_render_page` reads in the file (`static_head`),
which rule (m) pins to the head `baseof.html` emits; `script`, `link`, `meta` and `base` exist only
as HTML children of `document.head`; and every CSP meta's parent is `document.head`
(`REFLOW_HEAD_SCRIPT`), so a parser differential nobody modelled is caught by its outcome.

The whole document (fix round 11, delta review 10 finding 1; `REFLOW_DOCUMENT_SCRIPT`,
`static_document`): on every page of both trees, in S2 (scripting off, so no script has changed the
DOM and a `<noscript>` holds markup, as Python's parser reads it), `document.documentElement` with
its attributes and its whole subtree (tag, namespace, attributes, text, the serialization
`REFLOW_TREE_JS` the regions use) equals the file's `<html>`, after three normalizations the parser
makes by the spec and nothing else: (N1) whitespace before `<head>` in `<html>` is dropped ("before
head" ignores it), (N2) everything after `<body>` and after `</html>` ends up at the end of the body
("after body" and "after after body" use the "in body" rules, and `</body>` leaves the body the
current element), (N3) a line feed right after a `<pre>`, `<listing>` or `<textarea>` start tag is
dropped; an implied `<tbody>`, foster-parented text, attributes merged onto `<html>` or `<body>`, a
reopened formatting element and a breakout are differences. The summary counts "documents as parsed
(scripting off)".

Report pages have no pinned region, so this is what covers them in the browser: the reflow fixtures
`fail-document-report-*` (a second `<body hidden>`, `<html hidden>`, `<body aria-hidden>`, a
reopened `<s>`, an unclosed `<a>`, an SVG breakout, each on a real built report page),
`fail-document-home-body-hidden`, `fail-document-implied-tbody`,
`fail-document-foster-parented-text`, `pass-document-report-page` and
`pass-document-spec-normalizations` (each of N1 to N3, `<noscript>` and an explicit `<tbody>`), and
their bounds (fix round 12b): `pass-document-n3-bounds` (a leading line feed kept in `<div>`, `<p>`,
`<code>` and an SVG `<textarea>`, only the first of two dropped in `<pre>`, `<listing>` and
`<textarea>`, spaces after it and a leading space kept, a later line feed kept),
`fail-document-n1-nbsp-before-head`, `-zwsp-` and `-text-` (text before `<head>` that is not ASCII
whitespace stays a difference) and `fail-document-no-body`.

The doctype in the browser (M4 PR 4): case (9) also requires `document.compatMode` `CSS1Compat` on
every page in S0 (a page without the doctype renders in quirks mode).

## Summary line and fixtures

The summary line reads `reflow checked: N pages at 320 CSS px, W words and replaced elements; Copy
buttons hidden without the script: B in 2 states; search results hidden until a query: S in 3
states, X sections revealed and reachable; skip-link reveals: R, legible L (text pixels at 4.5:1 or
more: A to B, at least K); reveal cells: C of N legible (320, 341 and 385 CSS px wide, with the
script running and with scripting off); skip-link style: M of N cells as pinned (R rows in 5 scopes,
22 allowed); heads as parsed: H` (the text pixel range covers every cell; with `--no-reveal-cells`
the cells segment reads `reveal cells: not run (--no-reveal-cells)`, with `--no-style-baseline` the
style segment `skip-link style: not run (--no-style-baseline)`).

Reflow fixtures with a Copy button load a fixture copy of `copy.js` (except
`fail-copy-never-revealed`), and the `search-out` fixtures a fixture copy of `search.js` (except
`fail-search-out-shown-with-script`, whose script reveals the results on load).

A 4xx/5xx answer of the local server (except `/favicon.ico`, which Chrome requests on its own) fails
too, because the page was then measured without one of its files. Chrome or protocol errors are
exit 2.

## The launch and its diagnostics

The launch (ADR-0003 part 6, amended for #24): Chrome's first answer (`Browser.getVersion`) has
`REFLOW_LAUNCH_TIMEOUT` (75 s) on every launch, and every later answer `REFLOW_TIMEOUT` (30 s). When
the first answer does not come within the launch budget, or Chrome closes the pipe before it (on the
read, or as a broken pipe on the write of that first command), that Chrome is probed, killed and
reaped, its log is dumped, `reflow: … on launch 1 of 2; starting it again with a fresh profile` goes
to stderr, and a second Chrome starts with a new profile and log; a second failure is exit 2 with
`on launch 2 of 2`.

Nothing else retries (`NoAnswerError` only from `DevTools.first_answer`): a protocol error on that
call, every later call (a broken pipe there stays `BrokenPipeError`) and every page finding fail as
before, and the local server starts only after the launch.

Diagnostics, on stderr, read-only (`/proc` and the logs; they catch only `OSError` and `ValueError`
and never change an exit code, a retry or a finding):

- Chrome's stdout and stderr go to one log per launch (`chrome-<attempt>.log`; `start_chrome` moves
  the log descriptor above 10 before the `dup2` onto fds 3 and 4) with
  `--enable-logging=stderr --v=1`, in a fresh `reflow-log-` directory on the tmpfs `REFLOW_LOG_DIR`
  (`/dev/shm`), so a disk stall cannot block Chrome's log writes unless memory runs short (reclaim
  can then wait on the disk, through swap or through other files' writeback, with or without swap;
  the probe line reports memory pressure, 0.00 in every probe so far), or in the work directory
  where `/dev/shm` is no tmpfs mount or no directory can be made there;
- every call prints
  `reflow: first answer after X s on launch k of 2 (budget B s, Chrome log N lines in D)`, and the
  `reflow: Chrome/…` line is flushed;
- a probe line `reflow: no answer after X s on launch k of 2 (budget B s): …` (1-minute load,
  `some avg10` of `/proc/pressure/cpu`, `io` and `memory`, and PID, name, state, `wchan` and syscall
  number of Chrome and every descendant) comes at each fifth of the launch budget while no answer
  has come, right before a kill, and once on a later call without an answer;
- the wait reads the pipe before a due probe or the deadline decides, so an answer that came during
  a slow probe is taken, not lost to the next probe or the deadline (Replikanti/interviewscam#41);
- a dump `reflow: Chrome log of launch k of 2 (N lines, M bytes):` with the last
  `REFLOW_LOG_DUMP_BYTES` (64 KiB) of that launch's log comes after a kill, after a first answer
  later than a probe, and for every error that ends the run.

`--launch-timeout` (a positive number of seconds, default `REFLOW_LAUNCH_TIMEOUT`) is for the
self-test only; `reflow_check` never passes it.

## Not measured

Not measured: vertical clipping, `display`/`visibility`/`opacity` hiding (except the `display` of
the Copy buttons and the search results, case (6), and the skip link's paint and legibility, case
(7); its glyph shape and order are not read), overlap, a `clip-path` or `mask-image` shape smaller
than its box, CSS-generated text, and, outside case (7)'s cells, other widths than 320 px (the
region, honeypot, hit-test, paint and occlusion cases run in the region cells, at 320, 341, 385 and
1280 px), the skip link's own percentage lengths between the cells (Replikanti/interviewscam#63),
element states no cell loads (`:visited`, `:target`, `:has()`, form states, animations; follow-up)
and a cover placed by a viewport percentage between the cells (follow-up) (ADR-0003 part 6, weak
points).

## Self-test: `reflow-cells` and the runner

the `reflow-cells/<row>` lines (Replikanti/interviewscam#61, CI only, counted with the reflow
fixtures) run `tests/fixtures/reflow/cells-cases.tsv` through `reflow_search_runner`, the runner of
the `reflow-search` rows (row format: `docs/agents/render-search-feed.md`), with the label
`reflow-cells` and mode `cells` (case (7)'s cells on, case (8) off; the default mode is the reverse,
and every other reflow call of the self-test passes `--no-reveal-cells`): the real stylesheet in
every cell, the link hidden only above 24rem (with the count `reveal cells: 8 of 12`), only in the
middle band, only with scripting off (`:has(.copy[hidden])`, and a cover through
`.copy[hidden]+.copy-status`), in the product cells, behind a one-hour transition (`fresh-load`),
behind `opacity:if(media(min-width:22rem):.05;else:1)` (`if-media-live`, the evidence that the
runner's Chrome evaluates `if()` with `media()`, which `site` rule (c) refuses), outside the 385 px
viewport, and moved to x 200 at 385 px, inside that viewport and right of 320 (`shifted-inside-385`,
PASS), and a positioned box over the link without `z-index` (`below-without-z-index`, PASS) and with
`z-index:1` (`above-with-z-index-1`), the paint order `SITE_PROPERTY_PLACES` rests on
(Replikanti/interviewscam#75), and a 75-character label (`long-label-inside-385`, PASS;
Replikanti/interviewscam#79);

`case-runner/reflow-label-and-cells-mode`, `reflow-default-label-and-mode` and
`site-css-mode-renames-relinks-and-repins` prove the new runner arguments;

`tests/reflow/test_cells.py` (suite `reflow-isolation`) the derivation, the proof, the summary and
the ADR rows, and `tests/reflow/test_css_states.py` the pass side of rules (a) to (d) on their own
(strings, `\@`, a stray `)`, `1vwx`, `--vw`, comments, url tokens) and the reflow parser's default
(`no_reveal_cells` False);

a `reflow-cells` or `reflow-search` row may expect `EXIT2 <text>` (exit 2 with that text, no
traceback; `cell-proof-fails`: a viewport meta of 1000 px fails the first fresh cell's proof, and
`case-runner/reflow-exit2-expect` holds the semantics) or, in either table, `ONLY <text>`
(Replikanti/interviewscam#76: exit 1, at least one finding and the text in every finding, so a row
fails by name on its first collateral finding; `case-runner/reflow-only-expect` and
`reflow-only-empty-text`), and a failing row with more than 12 output lines prints the findings per
tag, the rarer findings the tail does not hold (at most 40) and the last 12 lines
(`case-runner/reflow-fail-output-*`);

## Self-test: the launch without Chrome

Ten cases without a fixture directory prove the reflow launch (budget, retry, log directory,
diagnostics) without Chrome, so they run locally and in CI. Six use a stub browser that
`selftest.sh` writes into a `mktemp -d` directory, run with `--launch-timeout 1` on
`reflow/pass-fluid` (`default-budget` without it, `slow-first-answer` with `--launch-timeout 2`): on
every start the stub logs its PID, its arguments and the file behind its stderr and writes one line
to stdout and one to stderr (as Chrome logs), so each case counts the launches and, after
`sitecheck reflow` returns, fails if a logged PID is still alive (every Chrome must be reaped).

The no-retry checks look for the retry line (`on launch 1 of 2; starting it again`), because the
diagnostics name the launch too.

- `reflow-launch/never-answers` (the stub never answers: exit 2, `on launch 2 of 2`, 2 launches,
  both stub lines in the log dump of each launch, a probe line naming the stub's PID and
  `(budget 1 s)` before the budget ran out, `--enable-logging=stderr` and `--v=1` among its
  arguments, both logs in a `reflow-log-` directory on `/dev/shm` that is gone after the call, where
  `/dev/shm` is a writable tmpfs),
- `reflow-launch/protocol-error-no-retry` (the stub answers the first command with a DevTools error:
  exit 2, `Browser.getVersion failed`, no retry line, 1 launch, the stub's stderr line in the error
  dump),
- `reflow-launch/later-call-no-retry` (the stub answers `Browser.getVersion` and closes the pipe 3 s
  later, during `Target.createTarget`: exit 2, no retry line, 1 launch,
  `Chrome closed the DevTools pipe`, its probe naming `(budget 30 s)`),
- `reflow-launch/exits-at-once` (the stub exits at once: exit 2, `on launch 2 of 2`, 2 launches, no
  `Traceback`),
- `reflow-launch/default-budget` (the same stub without `--launch-timeout`: the probe before each
  kill names `(budget 75 s)` on launch 1 and on launch 2, which pins the budget CI uses as the probe
  names it)
- and `reflow-launch/slow-first-answer` (the stub answers after 1.0 s of a 2 s budget,
  Replikanti/interviewscam#41, and then acts like `later-call-no-retry`: exit 2 from the later call,
  no retry line, a `first answer after` line naming the 2 s budget and the log directory, a probe
  before it and the launch's log dump right after it).

`reflow-launch/first-answer-epipe` loads `tools/sitecheck.py` through `importlib` (`python3 -I`) and
gives the real `DevTools` client a command pipe whose read end is closed: `first_answer` must raise
`NoAnswerError` naming the closed pipe and keep its budget for the probe, and `send` must keep the
`BrokenPipeError` of a later write.

`reflow-launch/first-answer-deadline` (same import) gives it a pipe that never answers with
`REFLOW_TIMEOUT` patched to 0.1 s: `first_answer(0.5)` must raise `NoAnswerError` after 0.45 to 2.5
s, so the deadline it waits is its own budget, neither `REFLOW_TIMEOUT` nor a deadline of 5 times
the budget or more (ten times, a fixed 75 s); a second sub-case with `REFLOW_TIMEOUT` patched to 5 s
and the same 2.5 s bound also catches the budget plus `REFLOW_TIMEOUT` (5.5 s there).

It does not catch the budget times 2 to 4; the 2 s above the deadline leave room for a slow runner.

`reflow-launch/log-dir-fallback` (same import) requires `reflow_log_dir` to return the work
directory where `REFLOW_LOG_DIR` is missing, a plain directory, or a tmpfs in which no directory can
be made.

`reflow-launch/answer-during-probe` (same import, Replikanti/interviewscam#41) gives the real
`DevTools` client two pipes and a first probe that writes the answer and then sleeps, with a 1 s
budget: after 0.5 s (past the second tick) `first_answer` must return the answer with one probe run,
and after 1.0 s (past the deadline) it must still return it.
