# The `site` check: stylesheets, CSS states and element states

Read this before you change `assets/css/`, `data/tokens.toml`, a `<link>` to a stylesheet or a class
that hides an element, and before you change a CSS rule of `site`. This file holds rules (k), (l)
and (p); the other rule letters are in `docs/agents/site-html.md`, how to add a colour, a property
or a breakpoint in `docs/agents/design.md`.

## Rule (l): the pinned stylesheet

(l) the pinned stylesheet (M4 PR 3 fix round 4, delta review 3 finding 2): every `.css` file in
`public/` is exactly `/css/<stem>.min.<SHA-256 hex of its own bytes>.css` (`built_style_path`;
`resources.Fingerprint` without an algorithm uses SHA-256) for a stem of `BUILT_STYLESHEETS`
(`site`), compared as a whole string, at most one file per stem.

With `guard`'s stylesheet source pin (`STYLESHEET_SHA256`: `assets/css/site.css`,
`assets/css/tokens.css` and `data/tokens.toml`), CSS is a reviewed surface as images and scripts
are: CSS can degrade text in more ways than an outcome check short of reading the pixels can close
(opacity, blur, a tiny font, line clipping, transforms, letter-spacing, near-background colours), so
no stylesheet can change or be added without a `tools/` change, which gets the safety-net review.

Inline CSS is refused by rule (c) (no `style` attribute, no `<style>` element) and the CSP's
`style-src 'self'`.

The built pins (fix round 5, delta review 4 finding 1): the bytes of every built stylesheet and
script are pinned by hash (`BUILT_STYLESHEET_SHA256`: the SHA-256 that names the file;
`BUILT_SCRIPT_SHA384`: the SHA-384 of its `integrity`), so any input route that changes them fails,
whatever it took (a second data file that Hugo merges into `hugo.Data.tokens`, such as
`data/tokens.yaml` or `data/tokens/color.toml`, a config, a module), not only an edit of a pinned
source; the source pins stay, they name what a reviewer reads.

`site --no-built-pins` turns the built pins off for the self-test's hand-made site fixtures (a case
with a `built-pins.txt` runs them: `pass-built-pins` holds today's real built files, and one fail
case per pinned build); `wiring/site-built-pins` fails when `check_main` no longer runs both site
steps or one of them passes the flag.

A change of a stylesheet source or a script updates its source pin, its built pin and the copies in
`tests/fixtures/site/pass-built-pins/`, and a change of `search.js` also every copy of it under
`tests/fixtures/reflow/` (`fixture-script-copies`).

## Rule (k): stylesheet links in one closed form

(k) stylesheet links in one closed form (M3 PR 10, [ADR-0003](../adr/0003-browser-checks.md) part 6;
#31 fix round 2 delta re-review, finding 2): on every HTML page, every `<link>` whose `rel`
(ASCII-lowercased, split on ASCII whitespace) holds `stylesheet` has exactly the attributes `rel`
and `href` (`STYLESHEET_LINK_ATTRS`, so `type`, `media`, `disabled`, `title`, `integrity`,
`crossorigin`, `blocking` and any later attribute are findings), a `rel` that is exactly
`stylesheet` once trimmed of ASCII whitespace (no `alternate`), an `href` that names a built `.css`
file of `public/` in a closed path form, read as it stands with no URL resolution (`resource_path`,
M3 PR 10 fix round 1, PR #33 review findings 2 and 3): root-relative (one leading `/`), only
lowercase ASCII letters, digits, `.` and `/` (`RESOURCE_PATH_CHARS`, all the pinned Hugo writes:
`/css/site.min.<hash>.css` and `/js/copy.min.<hash>.js` in both trees), and no empty, `.` or `..`
segment, so no `//`, `%`, `;`, `?`, `#`, backslash, whitespace, scheme or host.

Why closed: a relative href resolves against the requested URL, which on `404.html` is any missing
path (Pages serves it there), and `urljoin` itself differs between Pythons (CI's 3.12.3 drops a
trailing `;`, 3.14 keeps it); in the closed form the requested path is the text itself on every page
URL and every Python, and only start tags of `HEAD_PREFIX_TAGS` (`html`, `head`, `meta`, `title`,
`link`) before it in the page, so no `template`, `noscript`, `svg`, `math`, `script`, `style` or
body element comes before it or wraps it; a link that fails (k) is a finding and does not count as
applied.

No `<template>` element appears in a built page (inert content, declarative shadow roots).

## The `visually-hidden` definition and reveal

In the built CSS ([ADR-0003](../adr/0003-browser-checks.md) part 6), counted across ALL files, not
per file: at most one top-level `.visually-hidden` rule and at most one top-level reveal whose
selector list is exactly `.visually-hidden:focus, .visually-hidden:focus-visible`, each with exactly
its pinned declarations, property and value, no optional extras (M3 PR 10 fix round 1, PR #33 review
finding 1: a `clip` in the definition, a dropped `clip-path: none` or an added `opacity: 0` in the
reveal hid the revealed skip link while every check passed): `VH_DEFINITION_DECLARATIONS`
(`display: block`, `position: absolute`, `width: 1px`, `height: 1px`, `margin: 0`, `padding: 0`,
`border: 0`, `overflow: hidden`, `clip-path: inset(50%)`, `white-space: nowrap`; `display: block`
keeps out `display: contents`) and `VH_REVEAL_DECLARATIONS` (today's reveal as the minifier writes
it: position, size, padding, overflow, `clip-path: none`, white-space, background, border, radius,
colour and weight from tokens, and from Replikanti/interviewscam#34 fix rounds 1 and 2 `transform`,
`scale` and `rotate` `none`, `writing-mode: horizontal-tb`, `letter-spacing: normal`,
`word-spacing: normal` and `text-shadow: none`, and from fix round 3
`line-height: var(--line-height-body)`, `max-width: none` and today's underline
(`text-decoration-line: underline`, thickness and offset from the tokens), so no rule rearranges the
label's pixels or adds ink to them; `direction` and `unicode-bidi` stay out because render rule 19
refuses them in the built stylesheet, `offset-path` because the Nu Html Checker's CSS validator does
not know it, and reflow case (7) reads all three computed), values compared unescaped, whitespace
collapsed and case kept, so any change to either rule is a `tools/` change with the safety-net
review;

(M3 PR 10, #31 Known limit 5) every page that uses the class needs both the definition and the
reveal in a stylesheet it applies under rule (k) (`vh_files`, `reveal_files`), so a definition in a
file no page links fails, and the reveal is required there, not only capped;

every declaration of both is `!important` exactly once (twice, a browser drops it); the class
appears in no other selector (compound, descendant, other pseudo-class), in no rule nested in an
at-rule (`@media`, `@container`, `@supports` and any other) and in no declaration; no attribute
selector on `class` at all (it could match the class without naming it).

## CSS states and rule (p)

CSS states (Replikanti/interviewscam#61, [ADR-0003](../adr/0003-browser-checks.md) part 6 amendment;
`css_state_problems`, run by `css_rule_problems` on every built `.css` file, hand-made fixtures
included):

- (a) every `@` outside a string begins one of `SITE_MEDIA_PRELUDES` (`@media(max-width:24rem)`,
  `@media(max-width:21.25rem)`, exact strings, as the minifier writes them) at brace and parenthesis
  depth 0, at the start of the sheet or right after a `}` that closed a top-level block, with its
  `{` right after; any other at-rule, nested, after `<!--`, `-->`, `;` or a space, in any spelling,
  is `an at-rule outside the closed list`;
- (b) the braces balance, none sits inside parentheses or brackets, and every string ends;
- (c) every `(` in a declaration value (strings masked, then escapes decoded, custom properties and
  rules in at-rule blocks included) follows an ident run that is exactly a member of
  `SITE_VALUE_FUNCTIONS` (`var`, `inset`, case kept), so `if(media())`, `env()`, `attr()`, the math
  functions and `url()` fail;
- (d) no length in a unit of `SITE_VIEWPORT_UNITS` (30 viewport and container units, ASCII
  case-insensitive).

Markup rule (p): no `<noscript>` element in a built page, so S2 stands for S1 in case (7). The three
sets are pinned in `allowlists.tsv`; rows `site-css-state/<row>`
(`tests/fixtures/site/css-state-cases.tsv`).

Characters (Replikanti/interviewscam#73, `css_charset_problems`): outside comments and strings a
built `.css` file holds only printable ASCII and the five CSS whitespace characters
(`SITE_CSS_FOREIGN`), so no strip, split or fold of the CSS rules meets a character that Python
takes for whitespace or a letter and a browser does not.

## Element states

Element states (Replikanti/interviewscam#73, [ADR-0003](../adr/0003-browser-checks.md) part 6
amendment; `css_element_state_problems` and `css_focus_problems`, run by `css_rule_problems` on
every built `.css` file, hand-made fixtures included, on every rule of the sheet with its comments
removed, nested and inside the allowed `@media` blocks too):

- every pseudo-class and pseudo-element of a prelude (a maximal run of `:`, a maximal run of ident
  code points, then `(` when it follows; every `:` starts one, so the arguments of `:has()` and
  `:not()` are read) is a member of `SITE_PSEUDOS` (`::after`, `::before`, `:first-child`, `:focus`,
  `:focus-visible`, `:hover`, `:last-child`, `:root`),
- every attribute selector (`[` to the next `]`) of `SITE_ATTRIBUTE_SELECTORS` (`[hidden]`,
  `[aria-current=page]`), so `[aria-busy]` fails,
- and every declared property name (unescaped, case kept; custom properties left to the token block
  rule, a declaration without a colon fails) of `SITE_PROPERTIES` (the 65 names the build uses), so
  every animation, transition, timeline, `scroll-behavior` and `view-transition-*` property fails,
  and `color-scheme` only as exactly `light`, once, in the top-level `:root` rule, not `!important`
  (`SITE_PROPERTY_VALUES`: another value gives a visitor in dark mode a scheme no cell loads);
- the ten properties that put a box out of normal flow or stack it (`bottom`, `clip-path`,
  `content`, `left`, `position`, `rotate`, `scale`, `top`, `transform`, `z-index`) only as the 15
  declarations of `SITE_PROPERTY_PLACES`, with that selector, at the top level, and that value text,
  unfolded and unstripped (`css_property_place_problems`, Replikanti/interviewscam#75: a box such a
  declaration makes can cover the skip link or page content at a viewport size no cell loads;
  `tests/reflow/test_stacking.py` pins the computed facts it rests on; the guarantee is per
  selector, not per element or box: a new element of a listed class, `search-icon` among them, is
  positioned too, and the size, margin and background of any box a listed selector matches are not
  held, Replikanti/interviewscam#74),
- and `display` and `list-style` only with the value texts of `SITE_LISTED_VALUES`
  (`css_listed_value_problems`: `display:list-item` makes a `::marker` no selector names);
- exact strings, so `:FOCUS`, `:before`, `MARGIN` and `[aria-current="page"]` fail closed; only a
  prelude that is exactly a member of `SITE_MEDIA_PRELUDES` is skipped; the selector text is read
  with its strings masked first and its escapes decoded after (`css_selector_scan`: decoding first
  would let `a[x=\22]:visited,b[y=\22]` fake a string around `:visited`), so an escaped colon or
  bracket fails closed.

Every rule whose selector or enclosing prelude holds `:focus` (case folded) is at the top level and
either the `.visually-hidden` reveal or a key of `FOCUS_RULES` (`:focus-visible`, `main:focus`) with
exactly its declarations, none `!important`, and the three tokens they read keep the values of
`FOCUS_VAR_VALUES`, declared only in the top-level `:root` rule (as `HOVER_RULES` and `HOVER_VARS`);
both lists compare values through `css_value_text`, which folds keyword case but keeps custom
property names, strings and `url()` byte-exact (`css_value_fold`), and refuse a pinned token
declared under another case of its name.

The three lists, `SITE_PROPERTY_VALUES`, `SITE_PROPERTY_PLACES`, `SITE_LISTED_VALUES`,
`SITE_CSS_FOREIGN` and `FOCUS_VAR_VALUES` are pinned in `allowlists.tsv`, `FOCUS_RULES` by
`tests/reflow/test_element_states.py`; rows `site-element-state/<row>`
(`tests/fixtures/site/element-state-cases.tsv`).

## Tokens, blocks and the inventory

Same tokens, same blocks, nothing missing (Replikanti/interviewscam#78,
[ADR-0003](../adr/0003-browser-checks.md) part 6 amendment):

- a built `.css` file holds no newline and none of the runs `/*`, `<!--`, `-->` and `url(`
  (`CSS_REFUSED_RUNS`, any case, inside a string too; `css_desync_problems`), no `;` outside a rule
  or directly inside an `@media` block, and no block inside a rule (both `css_at_rule_problems`),
  because the checker and a browser read what follows differently;
- `outline` and `outline-offset` (`FOCUS_PROPERTIES`) are declared only by the `:focus` rules
  (`focus_rule_problems`);
- and `css_inventory_problems`, on all built sheets together and only with the built pins on, needs
  each selector of `HOVER_RULES` and `FOCUS_RULES` as exactly one top-level rule, each triple of
  `SITE_PROPERTY_PLACES` and each name of `SITE_PROPERTY_VALUES` declared at the top level, and
  every custom property a `var()` reads declared there, a fallback or not, with a value that defines
  it (`css_token_value_defines`: not empty, no CSS-wide keyword of `SITE_WIDE_KEYWORDS`, and outside
  strings no `!`, parenthesis or bracket, so a token never reads another through `var()`).

Every reader of `CSS_COMMENT_OR_STRING` (the comment stripper of every CSS rule, the D9 scan among
them) keeps an unquoted `url(` token whole, as a browser does (CSS Syntax 4.3.6: `url(` after no
ident code point, any case, then whitespace and no quote, up to `)`), so a `/*` inside one starts no
comment (fix round 1, review run 1 finding 1, rows `url-comment-*`, `xurl-comment`; the built sheet
itself may hold neither since Replikanti/interviewscam#78, above); `css_rules` nests `[...]` like
`(...)`, and in both walkers a block ends only at its own closer (a stack of opener kinds,
`BLOCK_CLOSERS`; fix round 2), so `[)}]` and `(]}` keep their block open as in Chrome (rows
`bracket-if-at-end`, `brace-in-brackets`, `unclosed-bracket`, `mixed-bracket-if`,
`mixed-bracket-vw`, `mixed-paren-bracket-if`, `bracket-paren-closer`, `paren-bracket-closer`,
`pass-var-in-brackets`, `pass-brackets-in-var`).

## Custom properties

Custom properties (Replikanti/interviewscam#34, [ADR-0003](../adr/0003-browser-checks.md) part 6
amendment; `css_custom_property_problems`): a declaration whose name, unescaped, starts with `--`
stands only in a top-level rule whose selector is exactly `:root` (`CUSTOM_PROPERTY_BLOCK`, the
token block; not nested in an at-rule, a keyframe or another rule, not `html`, `:ROOT`, a selector
list or a compound), each name, case kept, is declared once in a sheet and across all built CSS
files (`custom_files`), and no `@property` rule appears, so no rule can redefine a token such as
`--color-primary` for the skip link alone (fixtures `site/fail-css-custom-property-*`, one per
refused shape, and `pass-css-custom-property-token-block`; `HOVER_VARS` still pins its value).

## Elements hidden until their script runs

The hiding rule of the elements hidden until their script runs
([ADR-0004](../adr/0004-record-model.md) part 11, M3 PR 9 fix round 1; a table from M4 PR 3,
[ADR-0005](../adr/0005-search.md) part 6): per class of `HIDDEN_UNTIL_SCRIPT`, `copy` (the Copy
buttons) and `search-out` (the result box of the Home search and its three sections), a site with an
element of the class needs exactly one top-level `.<class>[hidden]` rule, and that rule is exactly
`display: none !important`, so no author `display` (whatever its selector, `dd > *` or `.card`
included) shows the element without the script; (fix round 2) every page with an element of the
class must apply it: it counts only in a built CSS file one of the page's own stylesheet links names
in the closed form of rule (k) (M3 PR 10; until then rel split on ASCII whitespace, no `alternate`,
`media` or `disabled`, the href `.strip()`ped), so a CSS file no page links does not satisfy it;
reflow case (6) is its outcome half in CI.

`!important` appears nowhere else (the `.visually-hidden` definition and reveal and the rules of the
table aside). Comments are stripped and CSS escapes decoded first (`!\69mportant` counts).

## Self-test: `site-css-state` and `site-element-state`

the `site-css-state/<row>` lines (local and CI) run `tests/fixtures/site/css-state-cases.tsv`
through `site_cases_runner` mode `css` (an edited stylesheet renamed to its new SHA-256, relinked
and re-pinned for its row alone, the built pins on, so the rows run the inventory too,
Replikanti/interviewscam#78) on `site/pass-built-pins`, one row per refused run, stray semicolon and
nested block (Replikanti/interviewscam#78), refused prelude form, media feature, position, at-rule
kind, brace shape, function, unit and unit form, and `<noscript>` place, plus the PASS rows of an
allowed block at the start, at the end and again, and of the state words in a string;

the `site-element-state/<row>` lines (Replikanti/interviewscam#73, local and CI) run
`tests/fixtures/site/element-state-cases.tsv` through the same runner and mode on the same base,

- one row per state of the issue, per pseudo function and form, per bypass form (legacy single
  colon, three colons, case, escapes, a quote escape that fakes a string, a comment, a zero-width or
  look-alike code point, a space after the colon, the function form of an allowed name, a vendor
  pseudo-element),
- per position (nested, in an allowed block, in an at-rule prelude, in a selector list, a statement,
  the head and the unclosed tail of the sheet),
- per refused attribute form and time property, per `color-scheme` value and place other than
  `:root{color-scheme:light}` once, per placed property, value, spelling and place outside
  `SITE_PROPERTY_PLACES` and per value, spelling and place of `display` and `list-style` outside
  `SITE_LISTED_VALUES` (Replikanti/interviewscam#75),
- per branch of the `:focus` rules and tokens and per token name in another case (`:focus` and
  `:hover`), per character and place outside the closed set,
- per pinned `:hover` and `:focus` rule deleted and doubled, per token or place deleted (one of each
  kind; `Inventory` in `tests/reflow/test_element_states.py` deletes every member) and per outline
  property in another rule (Replikanti/interviewscam#78),
- plus the PASS rows of every other allowed pseudo, `[hidden]` elsewhere, a space before the colon
  and a custom property with a time value;

`tests/reflow/test_element_states.py` derives the lists again from the pinned build and the focus
tokens from `data/tokens.toml`, and pins the pass side of the escape forms, which rule (f) keeps a
row from showing;
