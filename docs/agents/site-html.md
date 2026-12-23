# The `site` check: requests, CSP, head, scripts and body skeleton

Read this before you change `layouts/baseof.html`, the CSP, a form target, a script or anything in
`<head>`, and before you change a `site` markup rule. This file holds rules (a) to (j), (m) and (n);
rules (k), (l) and (p) and the CSS rules are in `docs/agents/site-css.md`, rule (o) in
`docs/agents/link-preview.md`.

## Requests and the CSP meta

`site`: on every HTML page under `public/`, no URL to another origin or scheme (after stripping C0
controls and spaces, as the WHATWG URL parser does) in the attributes that make the browser fetch
(`script`, every `link`, `img`/`source` incl. `srcset`, media, frames, `embed`, `object`, `a[ping]`,
SVG `image`/`use`, `meta` refresh, any `<base>`, `background`), nor in CSS (`url()`, `@import`,
quoted strings, escapes decoded, comments stripped without touching strings), `.js` URL literals, or
any attribute, `<?xml-stylesheet?>` or declaration of an `.svg`, `.xml`, `.xsl`, `.xslt`, `.rss` or
`.atom` file (no CSP applies to those). `<a href>` is allowed: a click is a navigation.

Exactly one CSP meta per page, the first element after `<meta charset>`, equal to `params.csp` (a
CSP meta is a `meta` whose `http-equiv` is an ASCII case-insensitive match for
`Content-Security-Policy`, untrimmed, as the browser matches it: `is_csp_meta`,
Replikanti/interviewscam#32).

Every CSP rule reads the CSP meta with HTML's tokenizer, not `html.parser` (`csp_metas` over
`tag_tokens`, the state machine of rule (i)'s `tag_spans`, Replikanti/interviewscam#54), because
`html.parser` 3.12.3 reads a doubled `=` and a meta inside an end tag's quoted value as a CSP meta
and later versions do not;

its place is one closed form read from byte 0 (`csp_prefix_problem`): `<!doctype html>`, then the
start tags `<html>`, `<head>`, `<meta charset>` and the CSP meta with only ASCII whitespace between
them, so no text (a stray character or a numeric reference like `&#1;`) and no end tag (`</br>`,
`</body>`) can end the head before it; and no meta's `http-equiv` and no CSP meta's `content` holds
`&` (`csp_reference_problems`), because `html.unescape` drops 94 code points (controls and
noncharacters) that the browser keeps;

the policy, split on ASCII whitespace as CSP splits it, may only use the directive names of CSP
Level 3 (`CSP_DIRECTIVES`) with `'self'` and `'none'` (and in `form-action` also exactly
`INTAKE_ORIGIN`, once, ADR-0006 part 9; no other case, scheme, port, path or wildcard, and in no
other directive) and must set `default-src`.

The live form of any record artifact appears nowhere in `public/`: raw, entity-decoded,
percent-decoded, as joined page text, and as every string of every `.json` file (`/feed.json` among
them).

## Rules (a) to (h): forms, inline code, URLs, colours

Markup rules on every HTML page (attribute values entity-decoded, URL schemes read as a browser
reads them, case-insensitive):

- (a) no `<form action>`, `<button formaction>` or `<input formaction>` to another origin or scheme,
  with one exception ([ADR-0006](../adr/0006-intake-form.md) part 9, M5b PR 3): a `<form action>`
  whose entity-decoded value is exactly `INTAKE_ACTION` (`https://intake.interviewscam.com/submit`,
  compared as a whole string, so no case, space, port, path, query or fragment variant passes) on
  `report-a-scam/index.html` or `corrections/index.html` (`INTAKE_FORM_PAGES`); that action on any
  other page is a finding, every `formaction` stays bound to the origin, `leaves_origin` is
  unchanged, so every request-scan rule keeps refusing the intake origin, no other attribute of
  `URL_ATTRS` may name the intake host in any spelling a browser resolves to it
  (`names_intake_host`: `url_host`, so case, a trailing dot, userinfo, a port, backslashes, a
  protocol-relative form and a special scheme without slashes count), and a page with the intake
  action needs `INTAKE_ORIGIN` in the `form-action` of its CSP meta (`intake_csp_problems`;
  otherwise the browser blocks the form silently);
- (b) no `.webmanifest` file and no `<link rel~="manifest">` (fail closed until a manifest's
  `icons[].src` are request-scanned);
- (c) no `style` attribute, no `<style>` element, no `<script>` without `src` except
  `type="application/ld+json"` data blocks, no `on*` attribute and no `javascript:` URL in `href`,
  `src`, `action`, `formaction`, `xlink:href` or `data`, because the CSP blocks all of them
  silently;
- (d) every page except the root `404.html` has exactly one `<link rel="canonical">`, equal to
  `https://interviewscam.com` plus its own path (`index.html` maps to its directory), and `404.html`
  has none ([ADR-0003](../adr/0003-browser-checks.md) part 3);
- (e) no `mailto:` URL in `href`, `action`, `formaction` or `xlink:href` (SPEC §7: the address is
  plain text);

- (f) colours of the built site: in every built `.css` file no backslash escape outside a string,
  and in every declaration value, every colour attribute (`fill`, `stroke`, `color`, `stop-color`,
  `flood-color`, `lighting-color`), the `theme-color` meta, `style` attributes and `<style>` blocks
  of HTML, SVG and XML files, a hex colour must equal a colour of `data/tokens.toml` (3- and 4-digit
  forms expanded, because the minifier shortens them; no tokens file means no hex passes), and no
  colour function, no named or system colour and no vendor-prefixed value (`-webkit-`, `-moz-`,
  `-ms-`, `-o-`: `-webkit-link` is a colour) may appear; prefixed property names stay allowed; the
  presentational attributes `bgcolor`, `text`, `link`, `alink` and `vlink` fail outright.

  This sees what templates inject from `data/`, `hugo.toml` or front matter, which the source scan
  of `tokens` cannot.

- (h) no `<textarea wrap="off">` (its text could not wrap).
- (g) no SMIL animation element (`set`, `animate`, `animateTransform`, `animateMotion`,
  `animateColor`) in any built HTML, SVG or XML file: it can set an `href` (`mailto:`,
  `javascript:`) or a colour at run time.

## Rule (i): markup the parsers read differently

(i) no `<` in the entity-decoded text of a `<title>`, `<textarea>`, `<noscript>` or `<iframe>`,

- no `xmp`, `plaintext`, `noembed` or `noframes` element,
- no `<` in the content of a `<script>` or `<style>`,
- no self-closed `<script/>` or `<style/>`,
- no end tag of a script, a style or one of those elements that is more than its name and ASCII
  whitespace before `>`,
- no script or style without an end tag,
- no code point of `PARSER_ONLY_SPACE` in tag markup outside a quoted attribute value, that is in a
  tag name, between attributes, around `=` or in an unquoted value (the 24 code points that Python's
  `str.isspace()` and `\s` match but HTML does not take for whitespace, U+000B, U+001C to U+001F,
  U+0085, U+00A0, U+1680, U+2000 to U+200A, U+2028, U+2029, U+202F, U+205F and U+3000, written out
  so no interpreter changes the rule: `html.parser` splits attributes there and a browser does not,
  so a raw U+00A0 between `http-equiv` and `content` gives the browser no CSP while every rule reads
  one; inside a single- or double-quoted value both read the same text, so a record or label with
  U+00A0 in an attribute value passes; `tag_spans` reads the tags and their quoted values with
  HTML's quoting, Replikanti/interviewscam#32 fix round 1),
- no numeric character reference to a code point of `DROPPED_CHARREFS` anywhere in a built HTML or
  XML file (`dropped_charref_problems`, Replikanti/interviewscam#59: the 94 code points that
  `html.unescape` drops and the browser keeps, U+0001 to U+0008, U+000B, U+000E to U+001F, U+007F,
  U+FDD0 to U+FDEF and U+nFFFE and U+nFFFF of every plane, written out; a reference in decimal or
  hex, `x` or `X`, any case of digits, with or without `;`, leading zeros not counted, read in the
  raw text, so in text, in any attribute value, an attribute name, an end tag and raw text alike;
  `rel="stylesheet&#1;"` is a stylesheet link to every rule that reads through `html.parser` and
  none to the browser, and `&#1;` after the CSP meta ends the head for the browser only; one finding
  per code point; out-of-range references pass, both readings give U+FFFD),
- no `&` + a legacy name of `LEGACY_REFERENCES` + an ASCII letter, digit or `=` anywhere in a built
  HTML or XML file (`legacy_reference_problems`, Replikanti/interviewscam#64: the 106 WHATWG names
  that also work without `;`, written out, case-sensitive; HTML keeps such a reference as text in an
  attribute value and `html.parser` before Python 3.14, CI's Ubuntu 3.12.3 among them, decodes it
  there, so `content="&lt1:x"` holds the scheme `lt1:` to the browser and none to (o7), and `&notx`
  and `¬x` are equal preview values to (o4), (o5), (o6) and (o11) only; read in the raw text, so
  also in text, attribute names, end tags and raw text, and the 40 `;`-names that extend a legacy
  name (`&notin;`), which both readings decode, are refused by design; the minifier writes `&amp;`
  before every ASCII letter, digit and `#`, so only a template's own text could write one; one
  finding per name),
- and no `<!--` or `<![` at all (`<![CDATA[`, and since Replikanti/interviewscam#54 every marked
  section, which `html.parser` 3.12.3 reads to `]]>` or `]>` and HTML as a comment to the first
  `>`): markup there shows as text, or inside svg and math a browser reads it as markup (read with
  an ASCII pattern, not `html.parser`, that skips every tag whole with its attributes as a browser's
  tokenizer does, bogus comments too, and skips script and style content; it does not track svg and
  math, where that content is markup, so the script and style rule is the one that holds there).

## Rule (j): the pinned scripts

(j) the pinned scripts ([ADR-0005](../adr/0005-search.md) part 5, amending
[ADR-0004](../adr/0004-record-model.md) part 11 and M3 PR 9's one-script rule; M4 PR 3): every `.js`
or `.mjs` file in `public/` is exactly `/js/<stem>.min.<SHA-384 hex of its own bytes>.js`
(`built_script_path`, the name `resources.Minify` and `resources.Fingerprint "sha384"` give it,
compared as a whole string, not read with a pattern; M4 PR 3 fix round 2) for the stem of a key
`assets/js/<stem>.js` of `SCRIPT_SHA256` (`script_stems`: `copy` and `search` today), at most one
file per stem, and every `<script src>` of every HTML page names one of those files, read as rule
(k) reads an `href`, in the closed path form of `resource_path` (M3 PR 10 fix round 1), so no query,
fragment, relative path or other origin; every other `<script>` is a JSON-LD data block (rule (c)).

So a script reaches a page only as a reviewed change of the pin. A script change updates more than
`SCRIPT_SHA256`: `docs/agents/site-css.md`, rule (l), lists the pins and copies. The script tags
(fix round 6, delta review 5 finding 1), in one closed form as rule (k) holds `<link>`: a
`<script src>` has exactly the attributes `src`, `integrity` and `defer` (empty;
`SCRIPT_SRC_ATTRS`), so no `nomodule`, `type`, `async`, `crossorigin` or later attribute can turn a
script off, run it as a module or change when it runs; every other `<script>` is exactly
`type="application/ld+json"`; no page names a script twice.

With the built pins on, each `integrity` is the SHA-384 of the file its `src` names, and each page
kind loads exactly the scripts `baseof.html` emits, in order (`SCRIPTS_BY_PAGE_KIND`): `copy.js` on
every page, then `search.js` on Home (`public/index.html`) and on no other page.

## Rule (m): the head by position

(m) the head by position (fix round 7, delta review 6 finding 1): `script`, `link`, `meta` and
`base` work only as direct children of the one `<head>` (inside `<math>` or `<svg>` a script is no
HTMLScriptElement and never runs; a CSP meta outside the head is ignored), so on every page,
hand-made fixtures included, they are direct children of the single `<head>` right inside the single
`<html>` and appear nowhere else (`HEAD_ONLY_TAGS`); with the built pins on, the head holds exactly
the children `baseof.html` emits for the page kind, in order, with exactly their attribute names and
fixed values (`head_spec`: charset, CSP, viewport, colour scheme, description, title, canonical
except on `404.html`, theme colour, icon, stylesheet, the page kind's scripts, and one JSON-LD block
last on a section page and a record page).

Because `parse_render_page` does not model the end of the head that the HTML parser implies (fix
round 8, delta review 7 finding 1), rule (m) also fails closed on what makes a browser end the head
early: text that is not ASCII whitespace (`ASCII_WHITESPACE`: TAB, LF, FF, CR, SPACE) before
`<html>`, in `<html>` before `<body>` or in `<head>` (a stray `.`, `&#46;` or `|` after the charset
moves every later head element into the body, the CSP meta included), an element in `<html>` before
`<body>` other than `<head>`, and a head child outside `HEAD_CONTENT_MODEL` (`base`, `link`, `meta`,
`noscript`, `script`, `style`, `template`, `title`); reflow case (9) is the outcome half.

It subsumes the earlier position rules, which stay: the CSP meta right after the charset
(`csp_position_problems`, the closed prefix form) and the stylesheet link after only
`HEAD_PREFIX_TAGS` (rule (k)).

## Rule (m): skeleton, doctype and body

The skeleton (fix round 11, delta review 10 finding 1; `skeleton_problems`), on every page,
hand-made fixtures included: exactly one `<html>` right inside the document, one `<head>` and one
`<body>` right inside it, no other `html`, `head` or `body` element anywhere (a later html or body
start tag is no element in the browser but adds its attributes to the page's one, so `<body hidden>`
or `<body aria-hidden="true">` anywhere hides the whole page, while Python keeps an empty nested
element), exactly the attributes of `SKELETON_ATTRS` (`<html lang="en">`, `<head>` and `<body>`
without attributes, so no page-kind conditional in `baseof.html` can add one), and nothing but ASCII
whitespace after `<body>` or `</html>` (the browser moves it into the body); `site-head` rows per
page kind (Home, a section page) for a second html, head and body start tag in the body, the head
and before `<html>`, a second one with each of `hidden`, `aria-hidden`, `inert`, `dir`, `lang`,
`class` and `style`, each of those on the real tags, a missing body, and an element, a text and an
NBSP after `<body>`.

`--no-built-pins` turns the exact head off for hand-made fixtures, as it does the built bytes and
the page kinds.

(m) also pins the doctype (M4 PR 4, the plan amendment's item 8): every page starts with exactly
`<!doctype html>` (`PAGE_DOCTYPE`, as the build emits it), because without it Chrome renders the
page in quirks mode (`BackCompat`) and until then only the Nu checker (CI only) read it; reflow case
(9) requires `document.compatMode` `CSS1Compat`, the outcome half (`site-head` rows
`doctype-missing` and `doctype-quirks`, reflow `fail-document-quirks-mode`).

The body skeleton (M4 PR 4 fix round 1; `body_skeleton_problems`), with the built pins on: `<body>`
holds exactly the skip link, the header, one `<main id="main" class="container" tabindex="-1">` and
the footer, tag and attributes, and no text between them; the skip link (`SKIP_LINK_TEXT`) and the
header (`header_tree`: brand with its icon, the CTA, the three nav pills, `aria-current="page"` on
the pill of the page itself) are exact trees with their text, the footer its exact shape
(`footer_shape`); so no `<dialog>`, popover or stray element sits around `<main>` (rows `body-*`,
`header-*`, `skip-link-text`, `footer-extra-element`; `site/pass-built-pins` carries real built
bodies).

## Rule (n): one page suffix

(n) one page suffix (fix round 9, delta review 8 finding 2): a built file of `HTML_SUFFIXES`
(`.html`, `.htm`, `.xhtml`, `.xht`, `.shtml`, compared lowercased: a browser opens any of them as a
page) is checked as a page, but its suffix must be exactly `.html` (`PAGE_SUFFIX`, case included),
the one suffix reflow loads, so no page escapes the browser cases (head and regions of case (9)
among them); `literals` L6 refuses the same under `static/`.

## Pinned sets and encodings

The two passing sets, the URL trim set `C0_AND_SPACE` of `leaves_origin` and `url_scheme` (one
`U+XXXX` line per code point), `RESOURCE_PATH_CHARS`, the two `.visually-hidden` declaration pins
and the T2 regex `LITERALS_TEMPLATE_NAME` (its pattern and flags) are pinned by content in
`tests/fixtures/literals/allowlists.tsv` (fix round 1).

A built HTML, XHTML, SVG, XML, XSL, RSS, Atom, CSS, JS or JSON file that is not UTF-8 is a finding
(`SITE_TEXT_SUFFIXES`, fix round 1, PR #33 review finding 4): `site` reads the rules of such a file
only after decoding it, so it fails closed instead of counting a file it never read (a linked `.css`
file was counted by rule (k)).

## Self-test: `site-csp-equiv`

the `site-csp-equiv/<row>` lines (`tests/fixtures/site/csp-equiv-cases.tsv` through
`site_intake_runner` with the built pins off, Replikanti/interviewscam#32) pin what counts as the
CSP meta: a padded value (space, tab, newline, U+00A0) or one that only a non-ASCII fold (U+017F)
matches is inert, so the count and position rules fail and rule (a) and the CSP rules ignore it,
while ASCII case variants still count;

its `tokenizer/`, `charref/` and `prefix/` rows (Replikanti/interviewscam#54) pin the tokenizer
reading (a doubled `=` and an end tag that wraps a meta count no CSP meta, one row per reader
branch), the `&` refusal and the closed prefix form (one fail row per kind of gap content and token,
one pass row per ASCII whitespace member), and `site-csp-equiv/html-parser-reading` prints which of
those members the running interpreter's `html.parser` reads unlike HTML (evidence, never fails);

its `tag-space/<row>` lines pin rule (i)'s `PARSER_ONLY_SPACE`, two fail rows per member (in an
unquoted value and between the attributes) and pass rows inside quoted values, and
`site-csp-equiv/coverage` (every member has both rows, with its negative proof) and
`site-csp-equiv/space-set` (every code point the running interpreter takes for whitespace, but the
five HTML ones, is a member) take the set from the code;

## Self-test: `site-charref`

the `site-charref/<row>` lines (Replikanti/interviewscam#59, `tests/fixtures/site/charref-cases.tsv`
through `site_intake_runner` with the built pins off, on `render/pass-intake`) pin rule (i)'s
numeric references: one row per reader of the issue (a request attribute, a script `src`, a JSON-LD
`type`, a stylesheet `rel` and `href`, text after the CSP meta, the intake form action, a scheme in
`og:description`), per spelling, per range bound with its outer neighbour, per context (quoted and
unquoted values, an attribute name, an end tag, `<title>`, `<textarea>`, JSON-LD content), at the
start and end of the file, a count row, look-alikes that pass and the two XML files `site` reads,
and four `site-head` rows `charref-*` with the built pins on;

`site-charref/dropped-set` (`charref_reading`) parses all 1,114,112 references, in a value and in
text, through `sitecheck.parse_page` and fails when the running interpreter drops a code point
outside `DROPPED_CHARREFS` or decodes one unlike HTML (a member it keeps is counted and still
refused), `site-charref/dropped-set-fails-on-missing-member` is its negative proof (U+0001 left out,
over U+0000 to U+00FF), `site-charref/members` reads every member in five spellings and every
non-member neighbour and out-of-range spelling through `dropped_charref_hits`, and
`site-charref/html-parser-reading` prints which of four members this `html.parser` reads unlike HTML
(evidence, never fails);

## Self-test: `site-legacyref`

the `site-legacyref/<row>` lines (Replikanti/interviewscam#64,
`tests/fixtures/site/legacyref-cases.tsv` through `site_intake_runner` with the built pins off, on
`render/pass-intake`) pin rule (i)'s legacy named references: one row per reader of the issue (a
scheme in `og:description` spelled `&lt1:` and `&not1:`, the `og:image:alt` twin), per bound of the
follower class `[A-Za-z0-9=]` with its outer neighbour, per name form, the `;`-name `&notin;` that
the rule refuses by design, look-alikes and the build's own entities that pass, per context, at the
start and end of the file, a count row and the two XML files `site` reads, and three `site-head`
rows `legacyref-*` with the built pins on ((o4), (o5), (o6));

`site-legacyref/members` (`legacyref_reading`) reads every member before A, Z, a, z, 0, 9 and `=`,
before the class's neighbours, truncated and in swapped case through `legacy_reference_hits`, and
fails when a member is a prefix of another;

`site-legacyref/reading` parses 29,700 values (every legacy name of the interpreter's table before
98 followers, alone and embedded, and every name of the table before `x`, `=`, a space and the end)
in a double-quoted, a single-quoted and an unquoted value and in text through
`sitecheck.parse_page`, and checks the running `html.parser` and the pre-3.14 attribute reading
(`html.unescape` on the raw value) against HTML's named reference rule: it fails when either reads a
value the rule does not refuse unlike HTML, when the pre-3.14 reading reads a refused value as HTML
that is no `;`-name extending the refused name (so the refused set is exactly the differential plus
those 40), and when the table holds a legacy name outside `LEGACY_REFERENCES`; its line prints how
many refused values this `html.parser` reads unlike HTML (CI's evidence);

`site-legacyref/reading-fails-on-missing-name` (`not` left out) and
`site-legacyref/reading-fails-on-wide-rule` (`;` added to the follower class) are its negative
proofs, with the pre-3.14 reading alone, so they hold on every interpreter;

## Self-test: `site-head`, page suffixes and script copies

The `site-head/<row>` lines run `tests/fixtures/site/head-cases.tsv` (`site_cases_runner`, M4 PR 3
fix rounds 7 to 9): each row (name, file, find, replace, expect; `\v` in find and replace is U+000B,
which a table line cannot hold) edits one occurrence in a copy of `site/pass-built-pins` (Home and a
section page with its JSON-LD) and runs the real `cmd_site` with the built pins on; one row per
fixed head value, per attribute missing or added, per text position (U+000B and U+200B at each of
the three, which are not ASCII whitespace), per element outside the head content model (`span`,
`math`, `svg`, `div`, `img`, `a`, `p`, `iframe`, `input`, `body`, `head`, `br`, `object`, `form`)
and per branch of rule (m);

from Replikanti/interviewscam#44 also each of the eight link preview children (each fixed value, its
content missing, an attribute added, its key on the other attribute, and their order), and
`site/pass-built-pins` also holds the built `404.html` (its CSP set to the case's `params.csp`),
with the preview children in every head and ` · interviewscam.com` after the hand-made titles.

The `page-suffixes/<check>/<suffix>` lines (`page_suffixes_runner`, M4 PR 3 fix round 10) take every
member of `HTML_SUFFIXES` from the code with its upper-case form: `site` on a copy of
`site/pass-two-scripts` with the page added under that suffix must give the rule (n) finding for
every form but `.html`, and `literals` on a root holding only `static/x<suffix>` exactly the one L6
finding (and pass for `.html`), so each suffix is proven on its own.

`site-script-stems` (M4 PR 3) proves through `importlib` that only `assets/js/<stem>.js` keys of
`SCRIPT_SHA256` give rule (j) a stem, and `site-built-pins-missing-stem` (fix round 6) that a pinned
stem without a built pin fails `site` (each built pin dropped in turn through `importlib`, on
`site/pass-built-pins`; `site-script-stems` also requires the built pins to name exactly the pinned
stems), `guard-stylesheet-unreadable` (fix round 5) that an unreadable stylesheet source is a
finding (through `importlib`, because git cannot hold an unreadable file), `fixture-script-copies`
(fix round 2) that every fixture copy of `search.js` under `tests/fixtures/reflow` (found by name,
at least one; the literals cases stand in for repo roots with crafted scripts) equals
`assets/js/search.js` byte for byte (`cmp`).
