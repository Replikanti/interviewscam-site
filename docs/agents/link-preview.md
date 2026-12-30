# Link preview: metadata, card images and card files

Read this before you change an `og:` or `twitter:` meta, `layouts/_partials/preview-*.html`,
`data/preview.toml`, `assets/og/`, `assets/fonts/` or a label the card prints, and before you change
site rule (o), render rule 21 or the guard's card pins. The record rule for the same text is R20 in
`docs/agents/record-rules.md`.

## Site rule (o): the metadata

(o) the link preview metadata (Replikanti/interviewscam#44,
[ADR-0009](../adr/0009-link-preview-cards.md) part 3; `preview_problems`): every page but `404.html`
holds exactly one `<meta>` per key of `PREVIEW_KEYS` (`og:type`, `og:site_name`, `og:title`,
`og:description`, `og:url`, `og:image`, `og:image:type`, `og:image:width`, `og:image:height`,
`og:image:alt` as `property`; `twitter:card`, `twitter:title`, `twitter:description`,
`twitter:image`, `twitter:image:alt` as `name`; the image keys from the second PR of
Replikanti/interviewscam#44), matched on the exact attribute value, and `404.html` none; a `<meta>`
whose `property`, `name` or `itemprop`, folded (`guard_fold`, ASCII whitespace stripped), starts
with `og:` or `twitter:` without being a key on its own attribute is a finding (o1);

- `og:type` is `website` and `twitter:card` `summary_large_image` (o2, `PREVIEW_FIXED`);
- `og:url` is the page's canonical URL as a whole string (o3);
- `twitter:title` and `twitter:description` equal their `og:` twins as whole strings (o4);
- `og:title` is the `<title>` with exactly one trailing ` · interviewscam.com` removed
  (whitespace-collapsed) and `og:site_name` is `interviewscam.com` (o5);
- on every page that is not a record's own page, `og:description` equals the meta description, both
  whitespace-collapsed (o6);
- no value of `PREVIEW_TEXT_KEYS` gives an R11 or R12 finding (`record_text_problems`: only the
  site's own host is exempt) or holds, in any reading of `rendered_variants`, a live URL, a
  protocol-relative `//host` or any RFC 3986 scheme token followed by a non-space (`PREVIEW_SCHEME`:
  a run `[A-Za-z][A-Za-z0-9+.-]*` that starts the value or follows a character that is no ASCII
  letter or digit, so also after `+`, `-` or `.` (review run 2 finding 2), then `:`, in any case,
  other than the defanged `hxxp`/`hxxps` of `PREVIEW_DEFANGED_SCHEMES`; review run 1 finding 3, so
  `tg:`, `tel:`, `sms:`, `skype:`, `intent:`, `magnet:` and `ipfs:` fail while "Note: x", "10:30"
  and "2026-11-02T10:30" pass, and a colon glued to a word such as "Re:x" or a defanged host with a
  port fails closed; one exception, `PREVIEW_TZ_OFFSET` (fix round 3, review run 3 finding B): a run
  that is exactly `UTC` or `GMT`, then `+` or `-`, one or two digits, `:` and exactly two digits,
  followed by the end, whitespace, `)`, `,`, `.` or `;`, is a time-zone offset, so "15:00
  (UTC+01:00)", "GMT+1:00" and "UTC-05:30" pass while `utc+01:x`, `UTC01:00`, `UTC+100:00`,
  `UTC+01:0`, `UTC+01:00x` and `est+05:00` fail), and `og:url` is `https://interviewscam.com/` plus
  a path and nothing else (o7, D8; lychee does not read `<meta content>`);

and the scraper's view (o8, `preview_scraper_problems`, review run 1 finding 2): every `<meta` of
the raw page, in any case (`PREVIEW_RAW_META`), starts a `<meta>` element the parser read at that
same source position (`Element.pos`; positions, not counts, so a tag only the parser reads cannot
offset a decoy in a comment, an attribute value or a script), each preview meta is exactly its
start-tag form (`preview_tag`: `<meta property="KEY" content=...>` or `<meta name=KEY content=...>`
with the key bare or in double quotes, `content` in double quotes or, when the value holds a double
quote, in single quotes, as the pinned minifier writes them; the key first, nothing else), and no
element of the page repeats an attribute name (`Element.repeated`; the parser keeps the first value,
a scraper may keep the last).

With `--no-built-pins` only the look-alikes of (o1), (o7) and (o8) run; rule (m)'s exact head holds
the fifteen children (`PREVIEW_HEAD`) right after the canonical link.

## Site rule (o): the card image

The card image ([ADR-0009](../adr/0009-link-preview-cards.md) parts 4 to 6, the second PR of
Replikanti/interviewscam#44; `preview_problems` and `preview_image_problems`):

- (o9) `og:image` and `twitter:image` are the same whole string,
  `https://interviewscam.com/og/<name>.png` with a name of `a-z`, `0-9`, `_` and `-`
  (`PREVIEW_IMAGE_URL`), naming a regular file of the built tree;
- (o10) that file is a card PNG (`png_problems`: signature, IHDR first, 1200 x 630, bit depth 8,
  colour type 2 or 6, no interlace, then only IDAT chunks and an empty IEND, every CRC right,
  nothing after IEND) and `og:image:type`, `:width` and `:height` are exactly `image/png`, `1200`,
  `630`; render rule 9 relies on `png_problems` too: it does not read the bytes of a `.png` file
  that passes it and `pixels_only`, so a looser form here opens that rule (Replikanti/interviewscam#103,
  `docs/agents/render-names.md`);
- (o11) `og:image:alt` equals `twitter:image:alt`, both text keys for (o7);
- (o12) every file under the built `og/` is some page's `og:image`, and no font file (`.ttf`,
  `.otf`, `.ttc`, `.woff`, `.woff2`, folded) is anywhere in the built tree;
- (o13) with the built pins, every page that is not a record's own page has Home's `og:image` and
  the site card's alt (`PREVIEW_ALT_SITE`, pinned a second time).

`site --preview-pixels` (`check.sh` passes it on the fixture build only,
`wiring/site-preview-pixels`) decodes every card (`png_pixels`, zlib and the five filter types) and
needs every pixel outside the content box grown by the ink slack, right of the bar, to be the ground
colour and every bar pixel the primary colour (`preview_card_geometry`, `preview_pixel_problems`).

Site fixtures `pass-preview-image`, `fail-preview-png-*` (JPEG bytes, IHDR late, width, height,
depth, palette, interlace, tEXt, zTXt, iTXt, eXIf, an IDAT after a tIME, bytes after IEND,
truncated, a bad CRC) and `fail-preview-image-directory`.

## Render rule 21: the preview of a record page

(21) the link preview of a record page (Replikanti/interviewscam#44,
[ADR-0009](../adr/0009-link-preview-cards.md) part 3; `preview_record_problems`, on a record's own
page, off with `--no-report-pins` like rule 17 because the hand-made render pages predate the
metadata):

- `og:title` is the record's `<title>` form (`head_title`: the label-first form of a visible
  persona, the hidden title of a hidden one);
- a report's `og:description` is `PREVIEW_REPORT_DESCRIPTION` (`{chip}. {label}. {summary}`,
  whitespace-collapsed; operator decision 5 at STOP 1, after review run 1) over its D6 state chip
  (`STATE_CHIP`), which also equals the page's own state chip element (the chips outside report list
  items, as rule 3 reads them), its D7 label (`record_label`), which also equals the page's
  `record-label` element, and `params.summary`;
- a campaign's is `PREVIEW_DESCRIPTION` (`{fact}. {summary}`) over `PREVIEW_CAMPAIGN_FACT`
  (`First seen {first}, last seen {last}`) over `first_seen` and `last_seen`, which also equal the
  page's First seen and Last seen facts (`page_facts`: the first visible term wins, a term needs a
  `<dd>` right after it), and `params.summary`;
- the three strings are `data/labels.toml` `[preview]` (`report_description`, `description`,
  `campaign_fact`), pinned a second time in `sitecheck.py`.

The card branch (the third PR of Replikanti/interviewscam#44, ADR-0009 parts 7 and 8;
`preview_card_problems`, after the page loop, with the same switch): `preview_card` (the replica of
`preview-image.html` over `data/preview.toml` of the checkout `sitecheck.py` belongs to,
`TOOL_ROOT`) gives each own record page its card; a record whose card fits links an `og:image` other
than Home's with an `og:image:alt` equal to the replica's (whitespace-collapsed: the chip line
`PREVIEW_CHIP_LINE`, the name as it renders, the D6 sentence, the D7 label and the brand in
`PREVIEW_ALT_REPORT`, or `PREVIEW_ALT_CAMPAIGN` over the campaign type, the name and the dates), a
record whose name the font cannot draw or that fits at no name size links Home's image with
`PREVIEW_ALT_SITE`, and two pages of the tree link one image only when their alts are equal.

## The guard: the card files

The link preview card files ([ADR-0009](../adr/0009-link-preview-cards.md) part 5,
`guard_preview_pins`, on a root that holds any of them):

- the base image `assets/og/base.png` (exactly 1 x 1, 8-bit RGB), the two Noto Sans v2.015 faces
  `assets/fonts/noto-sans-regular.ttf` and `-bold.ttf` and their OFL text
  `docs/licenses/NotoSans-OFL.txt` are regular files with the SHA-256 of `PREVIEW_ASSET_SHA256`;
- `assets/og/` and `assets/fonts/` hold nothing else;
- no other font file under `assets/` or `static/`;
- `data/` holds exactly `labels.toml`, `preview.toml` and `tokens.toml` (`DATA_FILES`: Hugo merges
  every file under `data/` into `hugo.Data`);
- the part of `data/preview.toml` from the line `PREVIEW_METRICS_MARK` on is byte for byte the
  output of `sitecheck preview-metrics` (the fonts' vertical metrics, ink slack, the advance of
  every drawable character and the positive kerning bound, read by the standard-library
  `font_metrics`);
- its layout tables (`[canvas]`, `[site]`, and from the third PR of Replikanti/interviewscam#44
  `[record]` with `text_size` and the list `name_sizes`) hold exactly their keys, each value exactly
  the one pinned a second time in `PREVIEW_LAYOUT` (`preview_layout_pins`, types included; ADR-0009
  part 5: `description_size = 1` passed every check before), a 1200 x 630 canvas, a margin that
  holds the 15 px crop and the bar plus the slack, and no size above 72 px (rows
  `guard/fail-preview-pin-*`: each value changed, `name_sizes` reordered, short, empty, scalar or
  with a float, `[record]` missing);
- and `caches.images.maxAge` is 0 in `hugo.toml` and the effective config.

The `guard/fail-preview-*` and `guard/preview-metrics-round-trip` rows (`preview_guard_runner`,
through `importlib` on copies of the card files): every pinned file changed, missing or a symlink,
an extra font or `og/` file, a font under `assets/` or `static/` (`.WOFF2` too), the base image 2 x
1 or RGBA (its pin patched), `data/preview/x.toml`, `data/preview.yaml` and `data/other.toml`, an
advance or kern entry changed, missing or extra, `ascender` changed, the generated part reformatted
or its mark missing, a small margin, another canvas, an extra or non-integer layout key and a size
above 72.

## Self-test: `preview-property-*` and `site-preview`

The `preview-property-*` rows (Replikanti/interviewscam#44 fix round 1) run on
`render/pass-report-pins`: `property` passes on a head preview meta and fails on a `<span>`, a
`<link>`, a meta in the body, in a nested head or under a nested `<html>` (fix round 2), with `lang`
or `name`, with another key, a Twitter key or `OG:title`.

The `site-preview/<row>` lines (Replikanti/interviewscam#44, ADR-0009 part 3) run
`tests/fixtures/site/preview-cases.tsv` through the runner of the `site-head` rows (row format:
`docs/agents/site-html.md`) with the label `site-preview` on `site/pass-built-pins`
(`site_cases_runner` takes optional further find and replace pairs, `\u{XXXX}` for a code point, and
an expect `ONLY <text>` that every finding must hold, so a row whose extra head child trips rule (m)
proves rule (o) silent):

the preview metas on the 404, each key missing and doubled, every look-alike key of (o1) (case,
padding, U+00A0, U+200B, a fullwidth letter, `og:` as a name, `twitter:` as a property, unknown
keys, `itemprop`) and the Cyrillic `о` as a name that passes, the fixed values, every wrong `og:url`
form, the twins, the title and site name forms, the description on Home and a section page, every
live form (a URL, a host, `www.`, an IPv4, an email, `//host`, `%2E`, U+FF0E, U+3002, `&#46;`,
U+200B, `mailto:`, an upper-case scheme and every member of `FILE_SCHEMES`) in each text key, the
PASS rows of defanged text, the own host and a scheme word followed by a space;

from fix round 1 the twins differing in case or truncated, a suffix inside the title, whitespace on
the meta description's side only (PASS) and a truncated `og:description`, a full-width scheme, an
undotted `//host` at the start, after either quote and after a bracket, spaced slashes (PASS),
`JAVASCRIPT:` (`javascript-upper-case`), the schemes `tg:`, `tel:`, `sms:`, `skype:`, `intent:`,
`magnet:`, `ipfs:`, `web+a.b-c:` and `Re:Hi` (`any-scheme-<s>`), a scheme after a defanged one,

from fix round 2 a scheme after `-`, `.` or `+` (`-tel:`, `.sms:`, `-skype:`), a digit in the run
(`a2b:`, `s3:`), one letter (`x:`), `http:` and `https:` without slashes and `hxxpx:`, prose colons
and `hxxp`/`HXXPS` (PASS),

from fix round 3 the offsets `(UTC+01:00)`, `GMT+1:00` and `UTC-05:30` (PASS) and one FAIL row per
bound of `PREVIEW_TZ_OFFSET` (`tz-*`: a letter after the colon, another zone, no sign, three hour
digits, one minute digit, a letter or a colon after the minutes), `tel:+15550100` and `-tel:+1`;

and the scraper rows of (o8): decoys in an attribute value, a comment (any case, bare, across a
line), a script, two decoys, the review's pair of a content-first tag and a decoy that a count let
cancel, every start-tag deviation (content first, a doubled `content`, two spaces, spaces around
`=`, `/>`, upper-case tag or attribute, a bare or single-quoted key, single- or unquoted content, an
extra attribute, a space before `>`) and its PASS forms (a bare `name=`, single quotes around a
value with a double quote), and a repeated attribute on the description meta (also with an equal
value), the canonical link and `<main>`, and a `<metadata>` element, whose raw `<meta` starts no
`<meta>`;

the site case `fail-preview-nested-record-page` puts a record page one directory deeper, where (o6)
applies;

`site-preview/coverage` (`preview_coverage`) takes the key sets from the code and needs a `missing-`
and a `doubled-` row per key, a `live/<key>/` row per text key and a `scheme-<s>` row per member of
`FILE_SCHEMES`, and the four sets to partition the keys, and
`site-preview/coverage-fails-on-missing-row` leaves every family out in turn.

## Self-test: `render-preview` and `literals-members`

The `render-preview/<row>` lines run `tests/fixtures/render/preview-cases.tsv` through
`search_cases_runner` (label `render-preview`; a find `@file <path>` moves the later pairs of a row
to another file of the case) on `render/pass-report-pins`: rule 4's exemption and its limits (an
`og:title` that contains the head form, or is a prefix of it holding an alias, is no exemption; an
`<input name=twitter:title>` does not void it; the head form passes on the persona's own page, the
label-after form fails rule 21, the bare name in `og:title` or `twitter:title`, a doubled
`og:title`, the head form on another page or in another key fail rule 4),

rule 9 in the preview values of a hidden persona, rule 8's exception (another key, a Cyrillic key,
`OG:title`, a padded key, `twitter:card` as `property`, a Twitter key as `property`, `property` on a
body element and a `<link>`, a preview meta in the body or in `<noscript>`, `prefix` on `<html>`, an
extra `lang`, a preview meta under a nested `<html><head>` (fix round 2), and a row
`rdfa-extra-<attribute>` per member of `RDFA_ATTRS`),

rule 21 (the state chip missing, another word, the other state's chip on both states, after the
label or the summary, with another separator, and the page's chip element changed; the count, date,
summary, separator, truncation and order of the description, the title with inner whitespace or
extra text, the page's own label changed or longer, a campaign's dates, each fact changed, missing
or longer, a hidden list or term and a second term as decoys, a term without its `<dd>`, a
`name=og:description` decoy, an entity-encoded value that passes, and the four D7 branches,
`pass-d7-sources` adding a second source to the source-only record, its page and its feed entry);

`render-preview/coverage` needs the `rdfa-extra-` and `pass-d7-` rows from the code.

The `literals-members` rows cover `LITERALS_META_PLAIN_PROPERTIES`, `twitter:card` and the preview
branches (free words in `og:title`, words in `og:type` and `twitter:card`, `.Permalink` into
`og:url` passing and into `og:title` failing, `OG:type`, a padded ` og:type`, a second key attribute
and a plain name on a `<link>` failing closed).

## Self-test: the card images

From the second PR of Replikanti/interviewscam#44 ([ADR-0009](../adr/0009-link-preview-cards.md)
parts 4 to 6):

- `site-preview` rows for every image key missing and doubled, every wrong `og:image` form (another
  host, `//host`, `http:`, userinfo, a port, upper-case host, path, name or suffix, a trailing-dot
  host, a dot segment, `%2e`, a query, a fragment, `.svg`, a path outside or below `og/`, a dot in
  the name), the twins, the missing file, the fixed values, live text in each alt, an unreferenced
  file under `og/`, a font in the built tree and another image or alt on a section page;
- `site-head` rows for the seven image children;
- `literals-members` rows for the new plain keys and the card branches (an unpinned PNG, a pinned
  name with other bytes, `images.QR`, `images.Overlay`, `images.Text` with a literal, a token, a
  URL, a word Hugo writes and a number, each new function, `resources.Get`, `hugo.Data.preview`, a
  number literal, a dict key and a face name outside the two partials);
- `preview-wrap/<row>` (`preview_wrap_runner`: `tests/fixtures/site/preview-wrap-cases.tsv` through
  the real `preview-wrap.html` in a small Hugo site built with `hugo_build` and through
  `sitecheck`'s `preview_wrap`, both against the row's expected lines);
- `preview-image/deterministic` (`preview_image_runner`: a site with the real card partials built
  twice, the same SHA-256 for every card);
- and `preview-png/<row>` (`preview_png_runner`, through `importlib`: the decoder on every filter
  type of colour types 2 and 6 against an encoder written in the runner, filter type 5 refused, and
  the pixel check's inclusive bounds on a synthetic card: the last band pixel, the first content
  pixel, the right, top and bottom bands and a bar pixel one channel off).

From the third PR of Replikanti/interviewscam#44 (ADR-0009 parts 7 and 8):

- `preview-fit/<row>` (`preview_fit_runner`: `tests/fixtures/site/preview-fit-cases.tsv` through the
  real card partials in small Hugo sites, one per canvas height of the table, one record per row,
  against `sitecheck`'s `preview_card`: the same lines and alt, and the row's name size and line
  count; one row per name size, a fit at exactly the content height and one pixel over it, a name of
  four lines at 40 px, a visible and a hidden persona, both states, the four D7 branches, a
  campaign, a run of spaces, and a combining mark, CJK, an emoji, a Hebrew letter and a U+00A0
  persona name, which get the site card; `preview-fit/shared-image` needs one alt per image file);
- `preview-png/ink-*` and `pass-ink-*` (`preview_ink_problems` on a synthetic site card: a line left
  blank, a line in another token's colour, ink one pixel outside a line's box grown by the slack on
  every side and the last pixel inside it, the first and last row and column of a box, a colour
  straddling two pixels, an RGBA card; `ink-line-boxes` works the line boxes out apart from
  `preview_line_boxes`)
- and `preview-png/copies-*` (`preview_copy_problems`: an equal copy, a stale name, other bytes, a
  hand-made `card.png` left out, no copy, a file outside `og/` or whose name only holds a card name,
  another stem, a copy or a built card that is a symbolic link, a fixtures path that is no
  directory);
- `preview-png/tree-*` (`sitecheck site` end to end on a copy of `site/pass-preview-record-pages`
  with its two records: `--preview-pixels` on a swapped card, a page linking the other record's
  card, an erased line, a record without a card and a pixel in the slack, `--preview-copies` on an
  equal and a changed copy);
- `render-preview` rows for rule 21's card branch (the alt's chip, type, name, state, D7 fact and
  date, brand and order, whitespace that passes, a persona alt without its label (rule 4), a hidden
  persona's name in the alt (rule 9), an undrawable or overlong record with its own card, a drawable
  one with the site card, another record's card, an image shared with another alt, a campaign's
  dates and type, the in-word pair below, a page without `og:image` or its alt, a shared image whose
  alts differ in whitespace, an alternative page under a record directory, an unreadable
  `data/preview.toml` and a record without a value its card needs);
- `preview-png/hidden-*` (Replikanti/interviewscam#103, what render rule 9 reads of an image: one
  `cmd_render` run on a copy of `render/pass-hidden-persona` with one small image per row; no finding
  for a name's pattern in the pixels of a card, `hidden-pixels`, `-rgba`, `-two-idat` and
  `hidden-filter-type-4`, nor for the committed cards, `hidden-built-cards`; a finding for the name in
  the path, percent-encoded too, in a card whose path does not end in `.png` (another suffix, none,
  `.PNG`), in one with a filter type above 4 in its first or last row, in a chunk of each
  type, after the IDAT or IEND chunk, in the body of IEND, after or without a zlib stream, in a
  stream one byte short or long or with a missing or wrong Adler-32, with a wrong CRC, without IEND,
  in another size, depth, compression, filter method or interlace, and in a file that is no PNG;
  `hidden-render` needs the run to find nothing outside the row files);
- `site-preview` rows for a scheme after a digit and every bound of `PREVIEW_ISO_TIME`;
- and the fixture records `example-accent-mark-studio` (U+0301), the 185-character company name and
  `Talentacquisitionrecruitmentpartnershipsexecutivesearch Group` (a word too wide for a line at
  every size: no break inside a word), all three with the site card, and
  `Talentacquisitionrecruitmentpartne rshipsexecutivesearch Group`, the same name with a space, with
  its own card.

## Fixture copies to refresh

Every real-build fixture copy carries the card names of this build: after a change of the card
partials, their labels, `data/preview.toml`, the base image or the fonts, copy the cards (site cases
and `render/pass-intake`) and the four image metas of the copied pages again;
`site --preview-copies` on the fixture build fails on a copy that no longer equals the build.

Every real-build fixture copy (the site cases with `built-pins.txt`, `render/pass-report-pins`, the
persona and intake real-build cases, `reflow/pass-search` and the intake reflow cases) carries the
fifteen preview children, and each site case and `render/pass-intake` (the base of the `site-intake`
and `site-csp-equiv` rows, which run `site` on it) also the built card under `public/og/`, which
site rule (o9) to (o13) read (the other render copies carry none: render reads no card, and a PNG
adds about 1 s to every render row on its base case; a reflow case is the tree itself, where guard
PT4 refuses an image); copy them again after a change of the card partials, the labels they read or
the fonts.
