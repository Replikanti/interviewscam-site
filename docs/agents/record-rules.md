# The `records` check: the record schema and rules R4 to R20

Read this before you write, change or remove a record or a fixture record, and before you change
`schema/`, `sitecheck records` or one of its rules. The templates that print the records are in
`docs/agents/record-templates.md`. After a change of a fixture record, copy the real-build render
fixtures again (`docs/agents/local-check.md`, the `render` fixture directories).

## The schema

`records`: every `content/reports/*.md` and `content/campaigns/*.md` except `_index.md` is a record
with TOML front matter between `+++` lines, validated against `schema/report.schema.json` or
`schema/campaign.schema.json` (the SPEC §5 model, [ADR-0004](../adr/0004-record-model.md)). The
schemas describe structure only, with `additionalProperties: false` at every level and a
`description` on every property; the only top-level keys are `date` (the publication date) and
`params`, so a record cannot set `title`, `url`, `slug`, `aliases`, `draft`, `build`, `outputs`,
`layout`, `type`, `cascade`, `publishDate` or `expiryDate`.

Validity lives in two places, the schema and the record rules below (ADR-0004 part 2). Any other
directory under `content/`, a nested file or YAML front matter fails closed.

The validator implements `type`, `required`, `properties`, `additionalProperties`, `items`, `enum`,
`const`, `pattern`, `minLength`, `minItems`, `minimum` (numbers only), `format: date`, annotations
and `x-defang`; any other keyword is an error.

## Defanged fields (`x-defang`)

`x-defang: "host"` is the only mode and marks every artifact field plus the record names and aliases
(`packages[].name` and `handles[].value` included, so a dotted package name is stored
`socket[.]io`); the former mode `url-only` fails closed.

It scans the whole value in every reading (as written, with `[://]`, `[:]` and `[@]` read as `://`,
`:` and `@` through the `DEFANGS` table that `refang()` also uses, and percent-decoded) and rejects
a live scheme, a `www.` prefix, a live dotted name (dot look-alikes included) and a live dotted IPv4
anywhere, a path, query, file name or repository shorthand included: write
`hxxps://get[.]meeting[.]example/GoogleMeet[.]exe` and `attacker/interview[.]task`. No host has to
be found first, so no scheme spelling can hide one (ADR-0004 amendment).

A `urls` value must take the form `hxxp` or `hxxps`, then `://`, `[://]` or `[:]//`, then a
non-empty authority that is not a bracketed IPv6 literal, then an optional path, query or fragment
(`URL_FORM`); anything else is a format finding.

In every host-mode field an IPv6 literal, bracketed or bare, is a finding (an IPv6 artifact cannot
be declared): candidates are bracket contents and standalone colon runs, and only one that parses
with `ipaddress` counts, so `dead:beef` or `Fixture::Utils` pass, and R12 reads a URL's host only
from that authority. In the other fields R12 reads the host part of every token.

A bare single decimal or octal number (no dot, no `0x`, not after a scheme) is an integer IPv4 when
it is the whole value or the whole first part of it (`3232235777`, `2130706433/setup`), except in
`handles[].value`, where it is a numeric handle; a number inside a longer value ("Studio 54") is not
a host.

The live form of an artifact (`[.]`, `hxxp`, `[:]`, `[@]` refanged) must not appear in any other
string or body of any record (R2).

## Bodies and front-matter strings

Bodies carry no bare URLs (any scheme except `hxxp`/`hxxps`, `//host`, `www.`, `mailto:`), no
`hxxp(s)://` with a live host after it, no live dotted IPv4, no Markdown links, images, reference
links or definitions (a definition label may span lines or hold `\]`), no `<…>` autolinks and no
Hugo shortcodes (`{{<`, `{{%`: their output, for example `param` or `figure link=`, is invisible to
this check), also not after entity or backslash decoding (SPEC §5).

The rule fails closed: links in code spans count too, and even a defanged URL in an autolink is a
link.

Every front-matter string except `params.sources[].url` that is not an artifact field gets the URL
rules too (bare URL, half-defanged URL, `//host`): the only live links are `params.sources[].url`.

Then the record rules of ADR-0004 (its table "Record rules R4 to R15" is the definition; each rule
reads only values of the right type, so a missing field is the schema's finding alone, and each has
a fail fixture under `tests/fixtures/records/` or, when it needs its own policy file,
`tests/fixtures/schema/`):

## Slugs, names, references, dates and evidence (R4 to R10)

- R4, slugs: a report or campaign slug (the file name) is `slugify(params.name)` or that plus `-N`
  with N ≥ 2 (NFKD ASCII folding, lowercase, `[.]` and every non-alphanumeric run as `-`, trimmed);
  a persona report's slug is `persona-N` with N ≥ 1, so its URL never carries a name; a name that
  slugifies to nothing fails; no slug appears in `retired_slugs` of `schema/record-policy.json`.
  That file holds exactly `{"retired_slugs": [...]}`: a missing file, another key (no allowlist,
  ADR-0004 part 3) or an entry that is not a slug is a finding. A removed slug goes into it in the
  removal PR and is never reused.

- R5, persona names: the `params.name` and every alias of a persona record (NFKC, case-folded,
  whitespace collapsed, whole word, no minimum length, also with inline markup stripped) appear in
  no front-matter string outside `params.artifacts` and the source URLs, and in no body, of any
  record (its own name and alias fields excepted), so `hide_name` removes the name in one line.

  From Replikanti/interviewscam#28 PR 2 both sides are read under every reading of `NAME_READINGS`
  (`word_variants(text, reading)`, see render rule (4)), the word boundary `\w` in each, so `_` (the
  tatweel's prototype too) joins a name to the next word as in R0 and the handle
  `riley_placeholder_zoë` in `params.campaign.artifact` stays no name; the first reading that finds
  a field reports it, with the look-alike note after a reading other than R0.

  `records-persona/<row>` (`tests/fixtures/records/persona-cases.tsv` through `search_cases_runner`
  with the `records` command on `records/pass-fixture-site`): a Cyrillic letter in another record's
  body, a hidden persona's name in a summary, a modifier letter between an alias's tokens, a
  right-to-left run stored reversed and its stored-order control, a pipe for an `i`, U+0307 on an
  `i`, U+01C0 for the space, a reversed run with a pipe for an `i` (V3), the plain and U+00D7 R0
  rows and the PASS rows of the base, of a tatweel after a name and of the alias "Ali" next to "Of
  all things"; under R3 and V3 the search of R5 (`r5_finds`, past R0) reads a `STROKE` as `i`, `l`
  or the space; past R0 a space of the name also matches a Hangul filler or a mark drawn apart
  (`APART`) written in its place (Replikanti/interviewscam#90; rows
  `name-hangul-<cp>-for-space-in-body`, `name-hangul-filler-*-for-space`,
  `alias-hangul-filler-after-*`); and past R0 a name that holds an invisible (`UNSEEN`, a variation
  selector for one) is searched as written and without it, so a text that leaves it out is found
  with a look-alike or a filler too, but not one that keeps one invisible the name needs and leaves
  out another (Replikanti/interviewscam#98, known limit in ADR-0004; rows `alias-selector-*`,
  `pass-alias-selector-*`, `confusables/name-r5-invisible`, `name-r5-invisible-classes`).

- R6: `params.hide_name` only with `name_type = "persona"`.
- R7, references: `params.campaign.slug` names a campaign record; `params.campaign.source` and every
  `params.attribution[].source` name a source `id` of the same record, and source ids are unique per
  record; `params.related` entries name other report records, never the record itself;
  `basis = "artifact"` needs `params.campaign.artifact`, equal to one of the record's declared
  artifact values, and `basis = "named"` forbids it. A mistyped value is the schema's finding, never
  a crash.
- R8, dates: reports `first_seen ≤ last_seen ≤ last_reviewed`, campaigns `first_seen ≤ last_seen`.
- R9, evidence: `independent_reports ≥ 1`, or at least one source (a source-only report, ADR-0004
  part 12). R10: a report declares at least one artifact.

## Hosts and wording in record text (R11 to R15)

- R11, hostnames in record text: record text is every body, every `_index.md` and every front-matter
  string except the `x-defang` fields and `params.sources[].url` (source titles and publishers are
  record text). In it, a live dotted name, a live dotted IPv4, a `www.` prefix and an email address
  on a live host fail unless the folded host is exactly `interviewscam.com` (the host of
  `SITE_ORIGIN` in `sitecheck.py`, the single source). No other exemption: no allowlist, no
  exemption for declared artifacts or file extensions. The whole text is read, a URL's path, query
  and fragment included (`hxxp://x/payload.attacker.example`, `C:\Users\Public\Setup.zip`,
  `Kaspersky/Dr.Web`), so a defanged URL quoted from an artifact writes its path dots as `[.]` too.

  It is read as written, entity- and Markdown-unescaped, percent-decoded, and with inline markup
  stripped (emphasis, code, links, HTML tags and comments), so `**attacker**.example` fails like the
  text a reader sees. Hosts compare in the canonical form below.

- R12, IP literal forms: a host in integer, hex, octal or short form (`3232235777`, `0xc0a80001`,
  `0300.0250.0.1`, `127.1`, also percent-encoded as `127%2E1`) fails in `host` artifact values, in
  URLs of record text and in the host of `params.sources[].url`. The fix is the dotted IPv4,
  defanged.
- R13, `_index.md`: the home page `content/_index.md` and every section `_index.md` carry TOML front
  matter with only `title` and `description` strings, plus the body rule, the front-matter URL rules
  and R11.

- R14, verdict phrases: no front-matter string outside `params.artifacts` and the source URLs, and
  no body, contains "verified scam", "confirmed scam", "is a scam", "scam company" or "fraudulent
  company" (case-insensitive, whitespace collapsed, also with inline markup stripped). A heuristic
  net for the D7 label rule, not a proof; review stays binding. A character that draws as a blank
  and is no whitespace (`BLANKS_AS_APART`: the four Hangul fillers and U+2800) separates two words
  of a phrase as a space does and is transparent inside a word, in R14 and in render rule 5 alike,
  which share `verdict_phrases` (Replikanti/interviewscam#71; rows `confusables/verdict-blanks`,
  `verdict-page-<cp>`, `verdict-record-<cp>`, `records/fail-verdict-phrase-hangul-filler`,
  `render/fail-verdict-phrase-hangul-filler`).

  Both rules also search the confusables skeleton of the text (`verdict_look_fold`), so a phrase
  written with look-alike letters, or with U+007F (`ZERO_WIDTH_CONTROLS`), is found too;
  `LookCharacters` decides per source character what the skeleton would lose (the left edge, a
  spacing diacritic, a compatibility letter), and rule 5 reads each block in its own drawn order
  (Replikanti/interviewscam#89; rows `confusables/verdict-lookalike-table`,
  `verdict-lookalike-forms`, `verdict-lookalike-signs`, `verdict-page-lookalike`,
  `verdict-page-drawn-blocks`, `verdict-record-lookalike`, `verdict-zero-width-controls`,
  `verdict-lookalike-linear`, `records/fail-verdict-phrase-lookalike`,
  `render/fail-verdict-phrase-lookalike`; a fold with a mark newer than the running
  Python's Unicode data, `late_marks`, is searched without it and as it is,
  Replikanti/interviewscam#69, `verdict-late-marks`).

- R15, source hosts: the host of every `params.sources[].url` must not equal, be a subdomain of, or
  be a parent of any `params.artifacts.domains` value of any report (refanged), including a victim
  domain in the "name abused" state. A source URL host must be ASCII (write the `xn--` form),
  because a browser reads the IDNA deviation characters `ß`, `ς`, ZWJ and ZWNJ only one way and
  sitecheck should not guess. Only `domains` counts, so every attacker-owned host is declared there.
  An equal or subdomain host also trips R2; the parent case only R15.

## Characters, labels and markup (R16 to R20)

### R16, bidi controls, U+007F and the controls a browser draws

R16, bidi controls (Replikanti/interviewscam#28, [ADR-0004](../adr/0004-record-model.md) amendment
after its record rules; `bidi_problems`, on every record and every `_index.md`): no front-matter
string, artifacts and source URLs included, and no body line holds a code point of `BIDI_CONTROLS`,
as written, entity-decoded or percent-decoded (`bidi_forms`); the finding names the field (or the
body line) and each control by code point and name.

A browser draws the text around a bidi control in another order than it is stored (a right-to-left
override reverses a sentence or a file name), while every fold here strips it as invisible, so it is
refused instead; drop it, and where the trick matters describe it in `evidence`.

R16 refuses a code point of `ZERO_WIDTH_CONTROLS` (U+007F) in the same places and forms, with a
finding of its own (Replikanti/interviewscam#93; `zero_width_names`): a browser draws nothing for it,
so a name or a phrase that a reader sees whole is split for every check. `html.unescape` drops
`&#127;` while Hugo prints the character, so `reference_forms` decodes that reference itself.

R16 refuses a code point of `DRAWN_CONTROLS` with a third finding (Replikanti/interviewscam#108;
`drawn_control_names`): 54 controls and 66 noncharacters that a browser draws as a sign and rule X9
drops from the visual order, so a name next to one passes as part of a longer word. Same places, a
body line as written and entity-decoded, a front-matter string only as written: the templates escape
it, so a page shows a reference there as its digits, and an ordinary URL can hold one (`?t=12&#14`).
A template that renders a front-matter string as Markdown or as unescaped HTML must give it the
decoded reading in `bidi_problems`. Neither place is percent-decoded: a page shows `%00` as text, and
the URL of an attacker can hold one. Tab, line feed and the other eight C0 and C1 controls that X9
keeps pass.

`records-bidi/<row>` (`tests/fixtures/records/bidi-cases.tsv` through `search_cases_runner` with the
`records` command on `records/pass-fixture-site`: one row per member of both sets, which covers the
four ranges of the property, a string's first and last character, an artifact value, a source URL
raw and percent-encoded, a body entity and `&rlm;`, a body line's first character, an `_index.md`
description, and PASS rows for the neighbours U+200D, U+202F and U+206A; the `zero-width-*` rows
hold U+007F in a persona name, an alias, a phrase and each form, with PASS rows for the neighbours
U+007E, `&amp;#127;`, `&#x7F0;` and a fourth percent-encoding; the `drawn-control-*` rows hold one
character per class of `DRAWN_CONTROLS`, each place and the references, with PASS rows for U+0085,
for `%C2%80` and `%00`, and for a reference in a source URL and in an artifact),
`records-bidi/coverage` and
`records-bidi/coverage-fails-on-missing-row`, as for render rule 19. Every member of
`DRAWN_CONTROLS` runs in `confusables/drawn-control-*`.

### R17, labelled artifacts

R17, labelled artifacts (Replikanti/interviewscam#28 PR 3, [ADR-0004](../adr/0004-record-model.md)
part 5 amendment "The labelled variant holds the name"; `labelled_artifact_problems`):
`params.labelled_artifacts` (the declared artifact values whose box carries the D10 label, as
stored, `x-defang: host`, at least one entry) only on a persona record; on a hidden persona it is
inert; on a visible one it equals the declared values that have a character outside U+0021 to U+007E
and hold a name or alias of the persona under some reading of `NAME_READINGS` (`box_carries_label`,
the helper render rules 4, 6 and 17 use too), absent meaning the empty set.

A finding names each entry that is listed twice, undeclared, plain printable ASCII or without a
name, and each missing value (with the look-alike note when only a reading other than R0 finds the
name).

Two declared values of a persona record that differ only in whitespace show as one box (`box_key`,
the one key of a box value for R17 and rule 4), so they are refused when one is listed and the other
is not (fix rounds 1 and 2; row `labelled-artifacts-whitespace-twins`, PASS rows
`pass-labelled-artifacts-whitespace-twins-both-listed`, `-neither-listed` and
`pass-labelled-artifacts-nbsp-run`; since Replikanti/interviewscam#49 these rows use U+00A0, because
R19 refuses an ASCII whitespace run or edge).

`free_text` leaves the field out, so R5 and R14 do not read it. The feed gets no field (the label
stays `name_label`). Rows `records-persona/labelled-artifacts-*` (missing in a plain, a look-alike
and a space-only spelling, extra, plain printable ASCII with both bounds, undeclared, duplicate, on
a company, empty, and the PASS row of a hidden persona).

### R18, names with text

R18, names with text (Replikanti/interviewscam#28 PR 3 fix rounds 1 and 2, review finding 2 and
closure review finding 1; `blank_name_problems`): every `params.name` and alias of a persona record
holds a character of `NAME_TEXT_CATEGORIES` (Lu, Ll, Lt, Lo, Nd, Nl, No: a letter other than a
modifier letter, or a number) after NFKC with every `INVISIBLE` code point dropped (no whitespace or
format character is one), because a blank alias, or one of modifier letters alone, rendered as the
D10 label next to nothing;

rows `records-persona/alias-blank-*` (a space, U+00A0, U+2007, U+3000, U+200B, U+3164, U+037A,
punctuation only, and the modifier letters U+0640, U+30FC, U+02D0, U+07FA),
`name-blank-ideographic-space`, `pass-alias-with-letters`, one `pass-alias-category-*` row per
counted category plus a katakana name with U+30FC, and `pass-alias-nfkc-square-mhz` (U+3392, which
counts only through NFKC).

From Replikanti/interviewscam#95 ([ADR-0004](../adr/0004-record-model.md) part 5 amendment "Names
the name rules can search") it also refuses three forms of a name with text that R5 loses past R0,
one finding each, as written or entity-decoded:

- a Hangul filler (`HANGUL_FILLERS`);
- a combining mark (category M) at its beginning;
- a fold that ends in a space and a mark drawn apart (after a voiced kana, U+30FC, another modifier
  letter or a written space), unless another reading past R0 finds the name before a next word.

The invisibles are left out for the last two, so a name that ends in a variation selector passes (R5
finds it with and without the selector, past R0 too, Replikanti/interviewscam#98; row
`alias-selector-space-end-look-alike`); there is no bound on words, because the search of R5
(`r5_finds`) needs none. Its cost is bounded because the text is looked through once per different
character of the name, never once per word: keep it so (`confusables/name-r5-cost`).

Rows `alias-hangul-filler-*`, `name-hangul-filler-3164`, `alias-leading-mark-*`,
`name-leading-mark-0947`, `alias-*-apart-end*`, `alias-twenty-words-fillers-in-body` (R5 finds a
long name), and the `pass-alias-*` rows for 20 words, a mark inside a name, a selector at the end
and the shapes of real names.

### R19, artifact whitespace

R19, artifact whitespace (Replikanti/interviewscam#49, [ADR-0004](../adr/0004-record-model.md)
amendment after its record rules; `artifact_whitespace_problems`, in the reports branch of
`cmd_records`): every declared artifact value holds HTML's ASCII whitespace (`ARTIFACT_WHITESPACE`:
U+0009, U+000A, U+000C, U+000D, U+0020; a set, so the empty string is no member) only as single
U+0020 spaces between other characters, because the pinned minifier collapses a run, turns U+0009
and U+000C into a space and drops a leading space where the box opens its line, the build turns
U+000D into U+000A, and a browser draws U+000A as a space and no space at a box edge, so the box
would not show what Copy gives.

One finding per value names each defect (a leading or trailing member, each run of two or more, the
first U+0009, U+000C, U+000D and U+000A) with its position, 1-based in code points of the stored
value, and says to describe whitespace that is part of the trick in `params.evidence`. U+00A0,
U+3000 and the other Unicode spaces stay, as the build keeps them.

`records-artifact/<row>` (`tests/fixtures/records/artifact-cases.tsv` through `search_cases_runner`
with the `records` command on `records/pass-fixture-site`): two spaces, space + tab, LF + space,
CRLF, a leading and a trailing space, a value of one space, a leading U+0009, two tabs (the first
position named), each of U+0009, U+000A, U+000C and U+000D alone, a package name (a nested path),
two values in one record (`COUNT=2`), the empty string (the schema's finding only) and a value
`labelled_artifacts` repeats (one finding), and the PASS rows of the base (its U+3000 file name),
single spaces, a U+00A0 run, a leading U+00A0, a space before U+00A0, and U+000B, U+0085 and U+2003
at both edges and in a run.

### R20, raw `<meta`

R20, raw `<meta` (Replikanti/interviewscam#44 fix round 2, review run 2 finding 1, fix round 3,
review run 3 finding A, [ADR-0009](../adr/0009-link-preview-cards.md) part 3; `raw_meta_problems`,
on every record and every `_index.md`): no front-matter string that reaches a link preview attribute
holds `<meta` in any case (`PREVIEW_RAW_META`, the pattern of site rule (o8), so `<META`, `<meta/`
and the prefix of `<metadata` too), as written; the finding names the file, the field and the
preview keys it feeds.

The fields are pinned in `PREVIEW_META_FIELDS`, read from `preview-meta.html` and the partials it
calls: a record's `params.name` (`og:title`, `twitter:title`; not for a persona with `hide_name`,
whose title is `title.hidden` and whose name no template reads) and `params.summary`, and an
`_index.md`'s `description` (`og:description`, `twitter:description`); an `_index.md`'s `title`
never reaches a preview, because the only section pages are Home and the record sections, whose
preview titles come from `labels.toml`.

The pinned minifier writes the `<` of a value raw into the link preview attributes, where a scraper
takes it for a tag and (o8) fails the built page, so the record stage says it first; every other
string renders as element text with the `<` escaped and passes (a `Name <address>` sender line in
`evidence`, a source title that quotes a tag), and (o8) stays the backstop if a template moves one
into the head; `&lt;meta` and `< meta` stay escaped on the page and pass.

`records-meta/<row>` (`tests/fixtures/records/meta-cases.tsv` through `search_cases_runner` with the
`records` command on `records/pass-fixture-site`): a report and a campaign summary, a name and an
`_index.md` description, in the forms `<meta>`, `<META`, `<metadata>` and `<Meta>`, the PASS rows
`&lt;meta` and `< meta`, and the PASS rows of the fields no preview reads (review run 3's evidence
sender line, `state_basis` item and quoted source title, a hidden persona's name, an `_index.md`
title); `records-meta/coverage` (`meta_fields_coverage`) reads every field reference in those
partials (`.Title`, `.Description`, `Params.<key>` and an alias of `Params`) and needs each to be
pinned or listed with the reason it reaches no preview as written (a `labels.toml` key, a condition,
a date, a count, a title the partial overrides), and each pinned field to be read, and
`records-meta/coverage-fails-on-missing-member` drops each member in turn.

## The canonical host

Canonical host (`canonical_host` and `url_host` in `sitecheck.py`, one helper for R2, R11, R12 and
R15; ADR-0004 amendment): a host is read as a browser reads it, with tab and newline removed, the
scheme and any run of `/` or `\` skipped (after a special scheme with a host,
`SPECIAL_HOST_SCHEMES`: `ftp`, `http`, `https`, `ws`, `wss`, the run may be empty, so `http:host`
names `host`; Replikanti/interviewscam#60), the authority cut at the first `/`, `?`, `#` or `\`,
userinfo and port cut at the raw `@` and `:`, then percent-decoded, NFKC with dot look-alikes and
invisibles folded, lowercase, Unicode labels folded to their `xn--` form, and the trailing dot
stripped.

A Unicode label has two `xn--` forms, transitional (IDNA2003: `ß` to `ss`, `ς` to `σ`, joiners
dropped) and UTS #46 nontransitional (the browser's: deviation characters kept, `faß` is
`xn--fa-hia`, a ZWJ valid only after a virama, a ZWNJ always kept because its Arabic joining context
is not in the standard library). R2 and R15 compare both (`host_forms`), and a match on either
counts. R2 compares the live form of an artifact with each string percent-decoded and folded both
ways too.

## Summary line and canonical fixtures

The summary line reads `records checked: N (reports X, campaigns Y), artifacts: Z`, where Z counts
the declared artifact values under `params.artifacts` (a hash's `file_name` counts on its own).

`tests/fixtures/records/pass-fixture-site/` is the canonical fixture set: every field, state, name
type and record shape, with the worst cases of ADR-0004 Numbers (a name token of at least 59
characters, a URL segment of at least 43 unbreakable characters, 64-character hashes).
