# Design: tokens, colours, selectors, markup, Copy button

Read this before you change `assets/css/`, `data/tokens.toml`, an icon, a breakpoint or
`assets/js/copy.js`, and before you add a colour or a CSS property. The rules the built stylesheet
meets are in `docs/agents/site-css.md`, the search script in `docs/agents/render-search-feed.md`.

## Design (SPEC §7, direction C "Signal")

- **Tokens.** `data/tokens.toml` is the only place a colour value may live. `assets/css/tokens.css`
  is a template that turns it into custom properties (`--<table>-<key>`, `_` as `-`, for example
  `--color-chip-text`; lengths as rem, hairlines as px), and `layouts/baseof.html` concatenates it
  in front of `assets/css/site.css`, minifies and fingerprints the result as the one stylesheet.
  `site.css` uses `var(--…)` for every colour. `assets/favicon.svg` and the `theme-color` meta read
  the tokens too. Read the data through `hugo.Data`, never `.Site.Data` (deprecated; the build runs
  with `--panicOnWarning`).
- **Adding a colour.** Add the key with a comment on why it exists, then a `[[pair]]` for every
  foreground/background combination the layout places it in, with the floored ratio
  (`sitecheck tokens` prints the real value when the stated one is wrong). A colour that only
  decorates (a border the surface change already carries) gets no pair and says so in its comment.
- **Breakpoints.** A new breakpoint is its prelude in `SITE_MEDIA_PRELUDES` (`tools/sitecheck.py`,
  exactly as the minifier writes it; reflow case (7)'s cells and the region cells follow by
  derivation), its source and built pins, and a safety-net review; only `@media(max-width:<n>rem)`
  derives cells, so another kind of query needs a `tools/` change of its own
  (Replikanti/interviewscam#61).
- **The skip link's pinned style** (Replikanti/interviewscam#63,
  [ADR-0003](../adr/0003-browser-checks.md) part 6 amendment). Reflow case (7) compares the computed
  style of the focused skip link, its `::first-line` and `::first-letter`, `body` and `html` with
  `tools/skip-link-style.tsv`. A CSS or token change that reaches any of them (any inherited
  property on `body` or `html`, any rule that matches the link) also re-pins that table in the same
  PR: CI's failing run prints the new rows, and the safety-net review reads every changed row.

- **Selectors and properties.** A new property, pseudo-class, pseudo-element or attribute selector
  in the stylesheet is its entry in `SITE_PROPERTIES`, `SITE_PSEUDOS` or `SITE_ATTRIBUTE_SELECTORS`
  (`tools/sitecheck.py`, exactly as the minifier writes it) with its reason, in the same PR as the
  stylesheet change; a state pseudo also needs a cell that loads it or a closed rule list like
  `HOVER_RULES` and `FOCUS_RULES`, and a time property (an animation, a transition, a timeline) is
  refused (Replikanti/interviewscam#73).

  A new declaration of one of the ten properties of `SITE_PLACED_PROPERTIES` is its entry in
  `SITE_PROPERTY_PLACES` (Replikanti/interviewscam#75), a `tools/` change that argues why the boxes
  its selector matches today can cover neither the skip link nor page content at any viewport size
  (the table holds the selector, not which elements it matches); a new value of `display` or
  `list-style` is its entry in `SITE_LISTED_VALUES`. A pinned `:hover` or `:focus` rule, a place or
  a pinned value that the stylesheet no longer has leaves its list in the same PR, and a token goes
  only with the last `var()` that reads it (`css_inventory_problems`, Replikanti/interviewscam#78).

- **Placement.** `input_border` is 3.15:1 on `card` but 2.91:1 on `ground`, so inputs and bordered
  buttons sit only on cards; review checks it, the check cannot. Orange (`cta`, `warn_*`) only on
  warnings and the call to action, never on a state chip (D6).

- **Markup.** No `style` attribute, `<style>` element, inline script or `on*` handler (the CSP
  blocks them; `site` rule (c)). Two pinned scripts ([ADR-0005](../adr/0005-search.md) part 5):
  `assets/js/copy.js` on every page and `assets/js/search.js` on Home only (`eq .Kind "home"`), each
  loaded once by `baseof.html` (minified, fingerprinted with SHA-384, `integrity`, `defer`; `site`
  rule (j)). Icons come from `layouts/_partials/icon.html`: inline SVG, `aria-hidden`, stroked in
  `currentColor`, coloured by a CSS class on the element around them. `visually-hidden` is the one
  utility class (the skip link) and, with the rules `.copy[hidden]` and `.search-out[hidden]`, the
  only place for `!important` (ADR-0003 part 6, ADR-0004 part 11, ADR-0005 part 6).

  The layout is fluid (`flex-wrap`, `min-width: 0`) and reflows at 320 CSS px. The only media
  queries compact the header below 390 px (24rem and 21.25rem: smaller wordmark, CTA and pills,
  nothing hidden), so 360 px phones get a two-row header (STOP 2 on PR #17).

- **Copy button** ([ADR-0004](../adr/0004-record-model.md) part 11). Every artifact box and both
  contact addresses get `layouts/_partials/copy-button.html`, called with `(dict "id" <target id>)`:
  a `<button type="button" class="copy" hidden data-copy-target data-copy-done data-copy-failed>`
  plus the empty live region `<span class="copy-status" role="status" aria-live="polite">` right
  after it. Its text and statuses are `copy.button`, `copy.done` and `copy.failed` in
  `data/labels.toml`; `copy.js` only reads them. The target holds the value as text only (render
  rule 14): a box's id is its group key and index (`domains-0`, a hash's file name `sha256-0-0`),
  the footer address `contact`, the how-to-send address `contact-send`.

  In `artifacts.html` the button comes after the box's D10 label (`box-label.html`), so the label
  stays the first element after the box (render rule 4's labelled variant). `site.css` hides the
  button with `.copy[hidden] { display: none !important; }` (pinned by `site`, in a stylesheet every
  page with a button links): an author `display` overrides the browser's `[hidden]` rule, and a
  selector need not name `.copy` to match the button, so without that rule the button could show and
  do nothing without the script.

  Any change of `assets/js/copy.js` updates its SHA-256 in `SCRIPT_SHA256` (`tools/sitecheck.py`),
  and any change of `assets/css/site.css`, `assets/css/tokens.css` or `data/tokens.toml` its SHA-256
  in `STYLESHEET_SHA256` (M4 PR 3 fix round 4); both also update the built pin and the copies
  (`docs/agents/site-css.md`, rule (l)). The script reveals a button only with the clipboard API in
  a secure context and copies `textContent` unchanged (defanged), never a rewritten form.

- **Contact.** `params.operator` and `params.contact` in `hugo.toml` are the single source for the
  footer, `layouts/_partials/how-to-send.html` and the page copy (About and Privacy read them
  through Hugo's built-in `param` shortcode, for example `{{< param contact >}}`), always rendered
  as plain text (no `mailto:`, SPEC §7). Report a scam and Corrections set `channel = "report"` or
  `"correction"` in their front matter to get the how-to-send block; from M5b PR 3 that partial is
  the intake form ([ADR-0006](../adr/0006-intake-form.md); render rule 18 pins it), with the address
  and the subject line as the way out right after its submit button, and `/not-sent/` sets
  `not_sent = true` to get one section per result id (`not-sent.html`).

  Before your call sets `checklist = true` to render the checklist of `data/labels.toml` with
  details; Home shows its titles.

## The `tokens` check

`tokens [--root <dir>]` (SPEC §7): `data/tokens.toml` parses; its top-level keys are `color`,
`pair`, `font` and the number tables `weight`, `type`, `line_height`, `space`, `layout`, `radius`,
`target`, `focus`, `border`, `shadow`, `underline` (any other key fails closed); keys are
snake_case; colours are `#RRGGBB` or `#RRGGBBAA`; numbers are positive; fonts are non-empty strings.

Every `[[pair]]` has exactly `fg`, `bg`, `kind`, `ratio` and `use`; `fg` and `bg` name opaque
colours; `(fg, bg, kind)` is unique; `kind` is `text` (4.5:1), `large_text` (3:1) or `non_text`
(3:1); `ratio` equals the WCAG 2.2 ratio floored to 2 decimals, and the ratio meets the minimum. It
prints the contrast of every pair.

The colour-literal scan reads every file under `assets/`, `layouts/` and `static/` plus `hugo.toml`,
template actions included: hex colours (`#` plus 3, 4, 6 or 8 hex digits, not followed by a word
character, not an `&#123;` entity; a fragment id that looks like hex fails closed, so rename it) and
colour functions (`rgb`, `rgba`, `hsl`, `hsla`, `hwb`, `lab`, `lch`, `oklab`, `oklch`, `color`,
`color-mix`, `light-dark`, `contrast-color`, `device-cmyk`). In `.css` sources it also bans
backslash escapes outside strings.

In `.css` declarations (escapes decoded) and in the `style`, `fill`, `stroke`, `color`,
`stop-color`, `flood-color` and `lighting-color` attributes and the `theme-color` meta of `.html`,
`.svg` and `.xml` sources, it also rejects colour functions, vendor-prefixed values and the CSS
named and system colours, and the presentational attributes `bgcolor`, `text`, `link`, `alink`,
`vlink` and SMIL animation elements fail (`currentcolor`, `transparent` and the CSS-wide keywords
are allowed; the deprecated system colour `background` is not listed, because it is also a
`transition` property name).

Raster images are skipped; any other file that is not UTF-8 fails closed. `content/` and `data/` are
not scanned: Markdown cannot carry styles (`unsafe = false`), and copy may contain "#123". The
source scan is early feedback with line numbers; the binding colour check is `site` rule (f) on the
built site.

Where a pair is placed is not provable here: Lighthouse's contrast audit covers rendered text,
review covers non-text placement (`input_border` only on `card`). The two pinned link preview fonts
pass the colour scan while their bytes match `PREVIEW_ASSET_SHA256`
([ADR-0009](../adr/0009-link-preview-cards.md) part 5; `tokens/pass-preview-fonts`,
`tokens/fail-preview-font-other-bytes`); every other file that is neither UTF-8 nor a raster image
still fails closed.
