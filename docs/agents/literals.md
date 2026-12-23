# The `literals` check: fixed copy comes only from `data/labels.toml`

Read this before you change a template, a stylesheet or a script that holds or prints text, add a
Hugo function, a partial, an attribute or a file under `assets/` or `static/`, and before you change
a `LITERALS_*` set. A new visible string goes into `data/labels.toml`
(`docs/agents/record-templates.md`, Labels).

## What it reads

`literals [--root <dir>]` ([ADR-0004](../adr/0004-record-model.md) part 13): fixed public copy lives
only in `data/labels.toml`. Every finding names the file and the line.

It reads every file under `layouts/` and `assets/` as a template (each `{{ … }}` action lexed with
its trim markers, comments and interpreted, raw and char literals) and the `.html`, `.svg`, `.xml`
and `.css` files of `static/` as plain files (`STATIC_SUFFIXES`, compared case included); every
other file of `static/` (`robots.txt` included: M6 adds it with its own rule; a page under any
suffix but `.html`, such as `.htm` or `.xhtml`, and a suffix not in lower case since M4 PR 3 fix
round 9, because reflow loads only `.html` pages and site rule (n) refuses the others in the build),
and every raster image under `assets/` or `static/` (it can draw text no check reads; none exists
today), fails closed (L6).

A letter or digit is a Unicode letter or digit, or a symbol that draws one: by its NFKC form (`™`,
`ⓕ`) or its name (`🅵`, regional indicators, braille cells).

## L1 and L2: text and attributes

(L1) the text outside actions of every non-CSS file, read with `html.parser` after each action is
blanked to a space (its newlines kept): a run with a letter or digit is a finding, whitespace,
punctuation and other symbols pass, `<script>` and `<style>` content counts and HTML comments do
not.

(L2) the same test on `alt`, `title`, `aria-label`, `aria-description`, `aria-roledescription`,
`aria-valuetext`, `aria-placeholder`, `aria-braillelabel`, `aria-brailleroledescription`,
`placeholder`, `label`, `value`, `abbr`, `summary`, `xlink:title`, `srcdoc`, the two attributes
whose value `assets/js/copy.js` shows as text (`LITERALS_SCRIPT_TEXT_ATTRS`: `data-copy-done`,
`data-copy-failed`) and the `content` of `<meta name="description">` or of any element with
`property` or `itemprop`, and (M3 PR 9 fix round 1) of every `<meta>` but a closed list: a name on
`LITERALS_META_PLAIN_NAMES` (`viewport`, `color-scheme`, `theme-color`, and from
Replikanti/interviewscam#44 `twitter:card`), an `http-equiv` on `LITERALS_META_PLAIN_HTTP_EQUIV`
(`content-security-policy`) or a `property` on `LITERALS_META_PLAIN_PROPERTIES` (`og:type`,
`og:url`, exactly as written, Replikanti/interviewscam#44), each the only one of `name`, `property`
and `http-equiv` and without `itemprop` (`meta_content_plain`); every other `property` meta
(`og:title`, `og:description`) keeps visible content, and `property` itself is on
`LITERALS_PLAIN_ATTRS` (its value is a key);

a `data-*` value and the `content` of a meta on that list (except `viewport`) may hold one lowercase
token, never words; a `content` on any other element is closed-world; a `style` attribute gets L5;
any other attribute off `LITERALS_PLAIN_ATTRS` (the attributes that never show text, those today's
templates use plus `src`) whose value holds a letter or digit is a finding (closed world, so an
unlisted ARIA or MathML text attribute fails), and a `data:` URL in any attribute fails closed.

## L3: string literals of an action

(L3) every string literal of an action, unless it sits in a comment or in an `errorf`/`warnf`
command: Go escapes decoded, then tags named by a known HTML or SVG element or by a printf verb are
replaced by a space with their attributes (L2 applies to those attributes), then printf verbs and
entities; the remainder passes with no letter or digit, as one lowercase token of
`[a-z0-9_.:/#?=&%@+-]` (keys, paths, class names, date layouts, URLs), as a word of render rule 8's
vocabulary (`JSONLD_TYPES` and the keys of `JSONLD_KEYS`), or as the dotted-identifier argument
right after the first operand of `where` or `sort` (a page field).

Control keywords (`if`, `else`, `range`, `with`, `define`, `block`, `template`, …) are read off
first.

An action that prints a bare literal (no control keyword or `return`, no declaration, the first
operand a string) is a finding whatever its shape, except a path starting with `/` piped into
`relURL` or `absURL` alone at the start of an `href`, `src` or `action` value (as text or in another
attribute it is a finding); so is an action that prints a value computed from literals alone
(`upper "x"`, `cond true "a" "b"`), a literal with a letter that an action binds for a later print
(a declaration `$x := "…"`, `with "…"`, `range "…"`), and one that `print`, `printf` (after its
format) or `println` prints as a value.

Value positions (`LITERALS_*` sets in `sitecheck.py`): the functions that turn tokens into words,
capitals or sentences are banned (`humanize`, `title`, `upper`, `strings.FirstUpper`, `delimit`,
`println`, `apply`, `replacePairs` and their namespaced forms); `replace`/`replaceRE` need a
replacement literal without whitespace or markup; a literal value of `cond`, `default`, `or` or
`and` passes only as a path or `https` URL, a vocabulary word or JSON-LD keyword, or a heading name
`h1` to `h6`.

## L3: the closed world of literal positions

Closed world (ADR-0004 part 13, PR 7 fix round 2), outside CSS templates (L5 reads what they print):
every string, number and char literal sits in a position (`literal_positions`);

- keys (partial, `define`, `block` and `template` names, `where`/`sort` fields and values,
  `index`/`isset` keys, the count of `first`, `site.GetPage` paths, a split separator) never print,
  and every operand of a `resources.*` call (only in `baseof.html`) is on `LITERALS_RESOURCE_KEYS`
  (the three names of the icon and the stylesheet, from M3 PR 9 `js/copy.js` and the algorithm
  `sha384` of its fingerprint, a key operand of `resources.Fingerprint`, and from M4 PR 3
  `js/search.js`), with the bare `.` as the `ExecuteAsTemplate` context, because a resource prints
  its name;
- (M3 PR 9 fix round 2) the first operand of a function of `LITERALS_RESOURCE_TARGETS`
  (`resources.Concat`, `resources.Copy`, `resources.ExecuteAsTemplate`, `resources.FromString`), the
  name of the resource it builds, never ends in a suffix of `JS_SUFFIXES` (`.js`, `.mjs`, ASCII
  case), so the served script comes only from `resources.Get` of a script pinned in `SCRIPT_SHA256`;
- a dict key is never repeated in one `dict` (Hugo keeps the last value);
- groups and chained groups (`(dict …).a`) count the same;
- a dict key must have a never-copy shape (`value_shape`: no letter or digit after markup, verbs and
  entities, a JSON-LD vocabulary word or keyword, `h1` to `h6`; a path or URL is not one) or be on
  `LITERALS_DICT_KEYS`, or on `LITERALS_FILE_DICT_KEYS` for its file (the 34 field names of
  `/feed.json` only in `layouts/home.feed.json`);
- a dict value, a `slice`/`append` element and a `split` input, at any depth, a never-copy shape or
  on `LITERALS_COLLECTION_VALUES` for its file (numbers included);
- a `time.Format`/`.Format` layout on `LITERALS_DATE_LAYOUTS`;
- a bare partial context only for `icon.html` and only one of its names on
  `LITERALS_CONTEXT_PARTIALS`;
- every other position a never-copy shape (so `$a := lower "free"`, `printf "%s" (lower "free")` and
  `printf "free%s" .x` fail, and `jsonify $feed` and `$feed | jsonify` alike).

printf verbs are exactly `%s`, `%d`, `%v`, `%T`, `%%`; an `&` must open a complete entity;

- a path piped into `relURL`/`absURL` may only start an `href`, `src` or `action` value of a real
  start tag;
- `label.html` and `label-list.html` print nothing but `return $v` and assign only the forms of
  `LITERALS_LABEL_ASSIGNS`;
- `.Content` only as the bare word, never in `baseof.html`, where every block, template and partial
  call takes the bare `.` outside `with` and `range`;
- a non-ASCII symbol (not a letter or digit) in text, an attribute, a literal or a CSS string must
  be on `LITERALS_SYMBOLS` (`·`);
- a `data:` URL in a literal or CSS fails closed.

Nothing below a comparison (`eq`, `in`, …), an `errorf`/`warnf` or a `label.html`/`label-list.html`
call counts. An assignment inside parentheses (`eq ($x = "…") ""`, `ne ($x := replaceRE …) ""`)
fails at any depth, because its value leaves that quiet position through the variable (M3 PR 8
review2 1 and 2).

## L4: copy sources and functions

(L4) copy sources: `hugo.Data` only as `hugo.Data.labels` (inside `layouts/_partials/label.html` and
`label-list.html` only) or `hugo.Data.tokens` (outside a CSS template only as
`hugo.Data.tokens.color.<key>`), `hugo` only with the member `Data`; never `site.Data` or
`.Site.Data`; every `site` and `.Site` (any receiver, each occurrence of a chain such as
`site.Home.Site.Params`) only with a member from `Title`, `Home`, `RegularPages`, `Pages`,
`GetPage`, `Sections` and `Params`, and `Params` only as `operator`, `contact`, `csp` or `intake`
(`intake`, M5b PR 3, the intake endpoint: its value kind is `url`, which no text sink takes, so it
prints only into a non-text attribute such as the form's `action`; fixtures
`fail-intake-param-in-text` and `-in-attribute`) (`csp` only as the whole action that fills the
`content` of the CSP meta in `baseof.html`); content calls only `{{< param operator >}}` and
`{{< param contact >}}` (`param` falls back to site params); no `.Param` (it falls back to site
params), `.Language`, `.Languages`, `.Sites`, `.GitInfo`, `.CodeOwners`, `.Sitemap`, `.Store` or
`.Scratch`, no `newScratch`, `collections.NewScratch`, `emojify` or `transform.Emojify`;

closed world: only the functions of `LITERALS_FUNCTIONS` (`LITERALS_CSS_FUNCTIONS` in a CSS
template; `split` only in the label partials, `first` only in `home.html` and `replaceRE` only in
`box-label.html`, because they cut strings; `replaceRE` and `strings.ReplaceRE` only below a
comparison, as an operand of `eq`, `ne`, … at any depth (`LITERALS_COMPARE_ONLY`), because a pattern
without letters, `", [^ ]+"`, can still cut the D10 label) and the capitalised members of
`LITERALS_MEMBERS`;

never `T`, `i18n`, `lang.Translate`, `readFile`, `readDir`, `os.*`, `getenv`, `transform.Unmarshal`,
`unmarshal`, `getJSON`, `getCSV`, `data.GetJSON`, `data.GetCSV`, `resources.GetRemote` or `try` (it
would print an `errorf`/`warnf` message); every `partial` names a file of `layouts/_partials/` as a
literal, every `template` a name a layout defines, and no literal names an `_internal/` template,
because Hugo serves its embedded templates (`pagination.html`, `opengraph.html`, …) under any other
name.

## L5: text in CSS

(L5) in `.css` files (template actions blanked in `assets/`) and `style` attributes, a string with a
letter or digit, `attr()`, `var()` or a template action in `content`, `list-style`,
`list-style-type`, `quotes`, `text-overflow`, `hyphenate-character`, `text-emphasis`,
`text-emphasis-style` or a `@counter-style` descriptor (`symbols`, `additive-symbols`, `prefix`,
`suffix`, `pad`, `negative`, whose identifiers are drawn too), and a string with a letter or digit
in a custom property; the breadcrumb's `"/"` passes.

## L6: files and forms that fail closed

(L6) a file that is not UTF-8, an action, comment or string that is not terminated, an unterminated
HTML comment, and the forms browsers and `html.parser` versions read differently (`<!-->`, `<!--->`,
`--!>`, a `<![` marked section), so the result never depends on the runner's Python; a DOCTYPE other
than `<!doctype html>` (ASCII case, HTML whitespace) in an HTML file and any `<!ENTITY` (an XML
parser expands an internal entity into text);

the raw-text elements of `LITERALS_RAWTEXT_ELEMENTS` (`title`, `textarea`, `xmp`, `plaintext`,
`noembed`, `noframes`, `iframe`, `noscript`), read with a pattern because `html.parser` read `title`
and `textarea` differently before and after CPython 3.12.3: a content holding `<` (blanked before
the parse), `<plaintext>`, a template action inside one (except the `<title>` of `baseof.html`) and
a literal that opens one fail, and so does a self-closed `<script/>` or `<style/>` (inside svg a
browser reads what follows as markup);

an end tag of a script, a style or one of those elements that is not the name plus optional ASCII
whitespace before `>` (`</style x>`, `</style/>`, `</ script>`) and a script or style without an end
tag fail too, and are rewritten to `</name>` (a missing one added at the end; a Unicode-case
spelling such as `</ſtyle>` is rewritten to itself, because tag names count in ASCII case only and
it is no end tag of a style) before the parse, because `html.parser` before the 2025 HTML5 tag fix
(vanilla CPython 3.12.3) ends script and style only at `</name>` and drops the content of an
unterminated one, so L1 reads the script and style text of every file that passes L6

(measured on CPython 3.12.3 and 3.14.8: every `literals` and `site` fixture gives the same exit code
and contains its `expect.txt` text on both, and all but three give byte-identical output; the three
`tests/fixtures/literals/fail-review3-rawtextarea`, `fail-review3-rawtitle` and
`fail-review3-rawxmp` differ in the number and text of their findings, because the `html.parser` of
3.12.3 reads `<title>`, `<textarea>` and `<xmp>` content differently from that of 3.14.8, and still
exit 1 with their `expect.txt` text. CI runs the system `python3` of the `ubuntu-24.04` runner
image, CPython 3.12.x (no `setup-python` step, and the job log prints no Python version), and a
local run may use a newer one. No generated file of the review fuzz passed while the browser oracle,
the HTML5 tree builder of vnu, showed text in it; the findings of a failing file, their number, text
and line numbers, can differ between the two, and vanilla 3.12.3 also fails files 3.14.8 passes, for
example one that ends inside a start tag, because the older parser fails closed; `site` rule (i)
fails both forms in built pages too);

the pattern skips script and style content, which L1 reads (inside svg and math a browser reads it
as markup), and tag names count in ASCII case only.

## Print sinks

(Print sinks, M3 PR 9, ADR-0004 part 13; closes #29 Known limit 1) every action of a template
outside CSS is parsed with a marker, one private-use character per action, so the check knows the
sink it prints into: the page text (element text, `<title>`, `<textarea>`, a script that is no
JSON-LD block, a `style` element), a visible attribute (L2's list, the content of a description meta
or of an element with `property`/`itemprop`, `LITERALS_SCRIPT_TEXT_ATTRS`, any attribute off
`LITERALS_PLAIN_ATTRS`, an attribute name), a non-text attribute (`LITERALS_PLAIN_ATTRS`, `data-*`,
the content of a meta on L2's closed list; every other meta's content is a visible attribute), a
comment, an element name, or a JSON data block (a `<script type="application/ld+json">`, a `.json`
layout; any other layout suffix is page text).

A define prints where it is called (fix round 1): each print of a define is checked against the
sinks of all its call sites (every `template` of its name and the block of its name), the strictest
taken, so one call site in a visible attribute (the record pages' `description` define into the
description meta, also through a define that calls another) makes it a visible-attribute print; a
define that does not itself sit in the page text (a comment, an attribute, a script), a define
without a call site and a call site anywhere but the page text, the text of a raw-text element
(`<title>`) or a visible attribute (so a script, a style or an attribute name) fail closed.

The end context (fix round 2): html/template carries the context at a define's end back to the
caller, so a define or block body must end in the parse state it starts in (a define: plain page
text; a block: its own attribute value or element), a define called from a visible attribute holds
no template text, only actions (trim markers applied), and one called from a raw-text element no
`<`, both also through a define that calls another; a `template` call of a name a block gives fails
closed (it runs the block's body in the call's context).

## T1 and T2: template names

Template names (M3 PR 10, ADR-0004 part 13; #31 fix round 2 delta re-review, finding 1):

- (T1) a name is given by at most one `block` statement in all of `layouts/`, whatever its body,
  because a second block of a name runs the first one's non-empty body in its own context, where the
  sinks never read it; each later one is a finding;
- (T2) every `define` and `block` name is plain, `LITERALS_TEMPLATE_NAME` (`[a-z][a-z0-9_-]*`,
  ASCII), because Hugo also resolves a name with `/` or `.` by path (an inline partial
  `define "_partials/x.html"` runs at `partial "x.html"`), a call site the sinks do not map to the
  define.

## Print sinks: the abstract run

The run joins the values of a repeated or computed dict key, and a computed key with any name looked
up, so no result depends on the hash seed.

The templates are then run abstractly from every template outside `layouts/_partials/` (dot: the
page) down every partial call (memoised by the partial's context), with the dot, each variable and
each partial result as a set of value kinds; branches are pruned only on a literal bool, `nil` or
the empty string, never on a partial's output, a label, a page or another literal (fix round 1: a
partial that prints nothing returns `""`, which is false), ranges iterate to a fixed point (at most
`MAX_ROUNDS` = 8; one that does not settle fails closed), and a value the run cannot follow is
`unknown` (fails closed).

The page text takes only `LITERALS_PRINT_SOURCES.text`: a label partial, the output of a partial
that prints (its own prints are checked in its file), a content field (front matter, `.Title`,
`.Content`, `.Description`, a file name), `site.Title`, `site.Params.operator`/`.contact`, a date in
the pinned layout, text-free markup through `safeHTML`, and printf, `htmlEscape`, `safeHTML`,
`default`, `cond`, `and`, `or`, `lower`, `int`, `len` over those (a printf verb in the page text of
the format takes those or markup built from them, one in a visible attribute of the format what a
visible attribute takes, one in an element name a literal tag name; `%T`, a missing and an extra
argument fail);

- a visible attribute takes `LITERALS_PRINT_SOURCES.visible`, the same without markup and partial
  output;
- an element name only a literal tag name;
- a JSON data block only `… | jsonify` (optionally `| safeJS`), and in a JSON-LD block the values
  under `name` and `description` (`LITERALS_DATA_TEXT_KEYS`, at any depth; a dict with a computed
  key counts as both) take what a visible attribute takes or null (render rule 8 pins every other
  JSON-LD value, rule 12 every field of `/feed.json`).

So a never-copy-shape literal, a listed token (collection value, dict key, icon or resource name),
`true`/`false`, a number, a URL, a page or map, and a word Hugo writes for a value (`.Kind`,
`.Section`, `%T`, a raw `.Date`, `%!s(MISSING)`) fail wherever they reach text. A value an action
with a finding of the rules above computed is not reported again where it prints (one defect, one
finding); `errorf`/`warnf` actions have no sink.

## L7: scripts

(L7, M3 PR 9; #29 Known limit 4) a script under `assets/` (`.js`, `.mjs`) is read as a script, not a
template: its string and template literals get the L3 test (the one exception, M4 PR 3 fix round 4:
an exact `(file, value)` pair of `LITERALS_SCRIPT_PATTERNS`, the regular expression source
`[\p{L}\p{N}]` of `search.js`) (as
`string literal … is copy (L7, the L3 test on a script literal)`), the symbol and `data:` URL rules;
comments are skipped; a template action (`{{`), a template literal with a substitution, a regular
expression literal and an unterminated string or comment fail closed.

## Limits

Limits: content (`.Title`, `.Params`, bodies) is copy by design and reviewed as content; a layout
that is not HTML passes the same rules (the feed is one `jsonify` action, pinned field by field by
render rule 12); a script can compute text from identifiers, numbers or the DOM, which L7 does not
read, so (fix round 1) every script under `assets/` is pinned by the SHA-256 of its bytes in
`SCRIPT_SHA256` of `tools/sitecheck.py`: an unpinned script or changed bytes is a finding naming the
file and the pin, so a script change is a `tools/` change with the safety-net review, and the
routing table makes it a content PR.

## The link preview cards

The link preview cards ([ADR-0009](../adr/0009-link-preview-cards.md) part 6):
`layouts/_partials/preview-wrap.html` and `preview-image.html` are the only callers of `mul`,
`split` (with the label partials), `sub`, `div` and `float` (with `tokens.css`), `math.Ceil` and
`images.Filter`, `images.Padding` and `images.Text` (no other `images.*` function is on
`LITERALS_FUNCTIONS`); `resources.Get` also runs in `preview-image.html`, with `og/base.png` and the
two font names on `LITERALS_RESOURCE_KEYS`, and from the third PR of Replikanti/interviewscam#44
`resources.Fingerprint` too (the fonts' SHA-256 names the card), with the dict keys `blocks`,
`lines` and `pitch` and the collection value `0` (the site card's name size) in that partial;
`hugo.Data.preview` is read only there (`LITERALS_PREVIEW_DATA_READERS`); their dict keys and face
names are file-scoped; the number literals `0` and `-1` pass only there (`LITERALS_FILE_NUMBERS`);
`Width` and `Height` are members; `og:image`, `og:image:type`, `og:image:width`, `og:image:height`
and `twitter:image` carry no text, the two alts are visible; the text operand of `images.Text` is a
print sink that takes only what a visible attribute takes; and L6 passes the pinned files of
`PREVIEW_ASSET_SHA256` under `assets/` exactly while their bytes match.

## Summary line and self-test

The summary line reads `literals checked: N layout files, M actions, K literals; A asset and static
files; print sinks: T text, V visible attribute, D data block, O other` (the printing actions the
run reached, by sink).

Self-test: the case directories under `tests/fixtures/literals/` (the composition routes of both PR
7 review rounds among them) plus `tests/fixtures/literals/members.tsv`, one row per member of every
flagging set and per branch without a case directory (381 rows, 12 of them for T1 and T2 from M3 PR
10; a row whose set is `+` adds a file to the row above it), each run in its own root with exactly
the findings it names;

`literals-members/coverage` takes the flagging sets from the code (every `LITERALS_*`/`CSS_*`
collection not named in `LITERALS_PASSING_SETS`), pins their number (19) and the number of passing
sets (35), and (fix round 1) also needs a row per member of the two meta closed lists, of
`PAGE_MEMBERS` (16), of every value kind of `SINK_KINDS` the page text rejects (27) and (fix
round 2) of `JS_SUFFIXES` (2), so a cut, a remap or a widening turns a row red, and fails when a set
member has no row, a row names a member a set no longer has, a set has no rows or the table has
none; `literals-members/coverage-fails-on-empty-table` and `-on-set-without-rows` prove that;

`literals-allowlists` compares every entry of the passing sets and of the CSP and guard allowlists
(`PINNED_ALLOWLISTS`) with `tests/fixtures/literals/allowlists.tsv`, so a widening is a diff of that
file, and `-fails-on-widening` and `-on-narrowing` prove the comparison;

`literals-deterministic/fail-dict-repeated-key` and `/fail-dict-computed-keys` (fix round 2) run
those two cases under the hash seeds 0 to 7 (`env -i`, `python3 -B -s -P`, because `-I` ignores
`PYTHONHASHSEED`) and need exit 1 and the same output each time.

Four lines without a fixture directory prove the new nets' wiring: `wiring/literals-step`
(`check_main` runs `step_literals` on `$CHECK_ROOT`), `wiring/fixture-inputs-step`
(`step_fixture_build` calls `fixture_inputs "$CHECK_ROOT" || return 1` and copies by iterating
`FIXTURE_COPY`), `fixture-inputs/arrays-disjoint` (the real arrays pass on an empty root) and
`fixture-inputs/classified-twice` (`layouts` added to `FIXTURE_SKIP` fails with
`'layouts' classified twice`).

The `literals-members/<set>/<member>` lines run the rows of `tests/fixtures/literals/members.tsv`
(one fail case per member of every flagging set of `literals` and per branch without a case
directory, each in its own temporary root through `cmd_literals`, `python3 -I -B`, with exactly the
findings the row names), and `literals-members/coverage` fails when a member of one of those sets
has no row or a row names a member the set no longer has (the sets are taken from the code and
counted against a pin, see `literals`).

`wiring/hugo-build-panic-on-warning` fails when `hugo_build` no longer passes `--panicOnWarning`:
`literals` exempts `warnf` arguments only because a warning fails the build (and bans `try`, which
would catch it).
