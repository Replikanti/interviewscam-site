# The `render` check: names, look-alikes and bidi controls

Read this before you change how a persona's name is matched, labelled or hidden, the readings
`NAME_READINGS`, the data under `tools/unicode/` or a bidi rule. This file holds rules 4, 9 and 19;
`docs/agents/render-markup.md` names the file of every other rule, and the record rules on names
(R5, R16 to R18) are in `docs/agents/record-rules.md`. The readings of names (`NAME_READINGS`) are
defined below, under "Rule 4: the seven readings". The readings of the D6 state sentence
(`sentence_folds`, `docs/agents/render-markup.md`, "Rule 17: how the state sentence is read") carry
the same labels R0 to R3 and V1 to V3 but are another set: R3 of the sentence reads every `i` as
`l`, R3 of a name does not. Never take one for the other. Both build on `_skeleton`, `visual_order`
and the data under `tools/unicode/`, and so does the look-alike reading of the verdict phrases
(`verdict_look_fold`, R14 in `docs/agents/record-rules.md`): a change there changes all three.

## Rule 4 (D10): the label after a name

(4) D10: on every HTML, SVG and XML page, every occurrence of a visible persona's name or alias
(matched as below) in the joined visible text (tight and space-joined), in every JSON-LD string and
in every attribute value, as written and percent-decoded (`alt`, `title`, `aria-label`,
`aria-description`, a search link), is followed by " (name used by the campaign, possibly a stolen
identity)",

with two exemptions, both only for persona P's own name and aliases on P's own page (`own_record`):

- the single document `<title>` when it reads exactly the head form of rule 2 (and, from
  Replikanti/interviewscam#44, the content of the single `og:title` `<meta property>` and the single
  `twitter:title` `<meta name>` when it reads exactly that head form, `preview_title_exemption`; any
  other copy of the form, on that page or another, stays in the scan),
- and, when the page's single h1 reads exactly P's labelled title, every `<code>` outside hidden
  content whose whole text equals one of P's declared artifact values as stored, holds text only (no
  child element) made of nothing but printable ASCII, U+0021 to U+007E, 94 characters with no space
  (`plain_box`, `BOX_CHARS`: entity-decoded, nothing dropped or folded; every other character, such
  as whitespace, `&nbsp;`, U+2800, a Hangul filler, a format character, a combining mark or a
  non-ASCII letter, fails closed) and carries the class `artifact` or is the `<code>` child of the
  page's single `campaign-line` element (the own-artifact boxes,
  [ADR-0004](../adr/0004-record-model.md) parts 4 and 5);

a box that holds text only but not pure printable ASCII is exempt too when the first child of its
parent after it, past whitespace-only text, is a visible `persona-label` element (`labelled_box`,
the labelled variant of M3 PR 8; from Replikanti/interviewscam#28 PR 3
`layouts/_partials/box-label.html` puts the label after such a box of a visible persona only when
its value is listed in `params.labelled_artifacts`, which records rule R17 holds to the boxes that
carry it, and rule 6 then expects ` (name used by the campaign, possibly a stolen identity)` after
the campaign line's artifact, and rule 17's campaign-line tree its span, exactly when
`box_carries_label` holds: a visible persona, a character outside U+0021 to U+007E and a name or
alias of the persona in the value under some reading of `NAME_READINGS` (`name_reading_in`, rule 4's
matcher on the value as one paragraph), computed from the record without reading the field;

rule 4 also reads the box label both ways on every page (`box_label_problems`): a visible `<code>`
box that a `persona-label` element follows (`label_after`: the first content after it in document
order, past text of Unicode whitespace and invisibles only (fix round 1: an `&nbsp;` before the
label, rows `box-label-after-nbsp`, `-ideographic-space`, `-zero-width-space`) and hidden elements
such as a Copy button without its script, into elements and out of its ancestors) must be an own
artifact box of the visible persona whose page it is and carry the label, and there every
own-artifact box whose stored value carries the label must be a labelled box;

fixtures `render/fail-labelled-box-without-name`, `fail-labelled-campaign-line-without-name`,
`fail-own-box-homoglyph-name-unlabelled`, `pass-own-box-homoglyph-name-labelled`,
`pass-persona-unlabelled-box-without-name`, `pass-persona-labelled-box-ampersand`,
`fail-own-box-whitespace-twins` (rule 4 names two declared values that show as one box when one
carries the label and the other does not), `pass-own-box-whitespace-twins-both-labelled`,
`-neither-labelled`, `pass-persona-labelled-box-whitespace-run` (hand-built, a value no
records-valid record holds since R19) beside its real-build partner
`pass-persona-labelled-box-nbsp-run` (a U+00A0 U+00A0 run, the one whitespace run a valid value can
still hold, Replikanti/interviewscam#49) and the `render-persona/box-label-*` rows; the real fixture
build's persona-3 shows a labelled handle and an unlabelled file name);

the joined text keeps each exempt element's text between the private-use markers `SPAN_OPEN` and
`SPAN_CLOSE`, and a match in those two joined texts (never in an attribute value or a JSON-LD
string, where no span applies) is exempt only when it lies wholly inside one of them, so a name
completed across a box's edge (`Avery ` or `Avery&shy;` before a box `exampleton-…`) is a finding,
while its attributes, JSON-LD, the description and every other persona's names stay in the scan, and
the head form anywhere else counts as a bare name; an occurrence in hidden content, `<template>`
content included, is a finding whatever follows it; and every `persona-label` element reads exactly
that label in brackets.

## Rule 4: how a name matches

A name matches as its tokens in order (NFKC, case-folded; a token is a letter or digit, then
letters, digits and combining marks, `name_token` over `combining_marks`, since
Replikanti/interviewscam#49) with at least one other character between them (`Avery-Exampleton`,
`Morgan+Placeholder`, `morgan_placeholder`), or none (`MorganPlaceholder`) only when every token has
at least `JOIN_MIN_LETTERS` (4) letters, so "A. Bout" or "Li Ke" never match "About" or "like"; an
initial (one letter plus only marks, with a period in the name) matches only with a period right
after it ("A. Page", "a.page", never "a page"), past R0 also after a space where the fold of the
initial leaves one, as a voiced kana does ("ガ. Page" is found in "力 . Page", "A. Page" not in
"A . Page"; Replikanti/interviewscam#91, rows `confusables/name-voiced-kana-initial*`,
`name-kana-mark-initial-later-mark`, `name-stacked-mark-limits` for what stays unfound, and the
`*voiced-kana-initial*` rows of `render-persona` and `records-persona`); a lone letter that the name writes without a period
("J Example", "김 민수", "Riley 辻") is a word like any other, with a period in the text or without
(`lone_word`, Replikanti/interviewscam#102), but for four cases that stay initials: one that a
reading folds to a member of `LONE_IN_COPY` (`a` and `i`, past R0 also `l`), to an ASCII character
that is no letter or to strokes alone, a letter with capitals in a name without another word, one of
two or more letters or a letter without capitals ("J", "J K", "Я", not "J 김"), the end of a contraction
(`IN_CONTRACTION`: "Riley S" is not in "Riley's"; the "I" of "I'm" is a stroke in R3 and V3;
`CONTRACTION_ENDS` behind markup, where rule 4 reads "Riley 's"), and in R3 and V3 a letter that
touches a stroke on either side ("Riley T" is not in "Riley. It"); in the patterns of `label_covers`
none of the first two cases holds, so the label of "Taylor A" covers the alias "Taylor"
(rows `confusables/name-lone-word*`, of the stroke `name-lone-word-stroke` and
`name-lone-word-stroke-keeps`, of a contraction `name-lone-word-contraction` and
`name-lone-word-contraction-keeps`, of the cover `name-lone-word-cover`, of the time over strokes and
signs, where such a letter is no separator before the next word, `name-lone-word-cost`,
`render-persona/*alias-lone-word-*`,
`pass-alias-inside-longer-lone-word-*`, `records-persona/*labelled-artifacts-lone-word-*`,
`alias-lone-word-in-body`); and a lone letter that an apostrophe of the name touches on either side ("O'Neil",
"Te'o", "van 't", "'t" first or "P'" last in the name; not the "K." of "Vasil' K.") also with that
apostrophe in place of the period, one of the two for a letter with one on each side ("Rock 'n'
Roll"): U+0027 or U+2019 in the text, then any separators, the underscore too, but no stroke
(`APOSTROPHE_RUN`), before it only backslashes, or any separators where the name has some there
(`APOSTROPHE_FREE`), and in the name U+0027 and the 19 characters of `apostrophes()`
(Replikanti/interviewscam#101); "Sean O Neil", "Sean O 'Neil" and "Sean ONeil" stay unread for "Sean
O'Neil" (an alias "Sean O Neil" finds the first two; rows `confusables/name-apostrophe*`,
`render-persona/*alias-apostrophe-*`, `pass-alias-inside-longer-apostrophe*`,
`pass-hidden-alias-apostrophe-*`,
`pass-hidden-alias-initial-no-apostrophe`, `records-persona/*labelled-artifacts-apostrophe*`,
`alias-apostrophe-*in-body`, and the real build `render/pass-persona-apostrophe`); in V1 to V3 a name whose apostrophe at an end
touches a longer word is searched as it is drawn alone and as it is drawn inside right-to-left text
(`alone`, Replikanti/interviewscam#91, `confusables/name-apostrophe-mixed-word`);

after the last word the match takes the signs that the name itself has there ("Sean Jr.", "Sean Neil
(HR)"), or only the first of them if the text has no more ("Sean O'Neil Jr." for the name "Sean
O'Neil Jr.,"), each after an optional space, so the label right after them counts; they never decide
whether the name is found, and a text with other or more signs keeps its label off; the period after a
lone last letter, or right after the last word of a name that has another lone letter without a period
or with an apostrophe, may also stand after the stroke that R3 and V3 read for the space of a voiced
kana, and there it does decide (Replikanti/interviewscam#91, `confusables/name-own-end-*`,
`render-persona/*alias-end-punctuation-*`);

the search itself is that of `re`, but past R0 for a name that `re` can search in more time than the
text is long: one with a mark of its own that reads as `APART` or `KANA_MARK` (U+30FD U+309A), also
where the name is signs alone, with a digit word of two spellings ("Avery 10"), or with a word before
the last one that folds to nothing but strokes or signs ("Il Page", "くく Page"); it is a
`LinearPattern`, which reads the same regex and gives the same matches in linear time, and refuses
(exit 2) any regex syntax it does not know (it knows the atomic group, `?+` and lazy `*?` of
`sentence_break`), so new syntax in `name_pattern`, `stroke_pattern` or `sentence_break` has to be
taught to it, with a case in `name-linear-language` (Replikanti/interviewscam#91, rows
`confusables/name-linear-language`, `name-linear-cost`, `name-linear-only-where-needed`,
`name-linear-unknown-syntax`; why not for every name: ADR-0004 part 5, "The time of the name search");

a match runs over the marks right after its end (possessive, after the last token only) that attach
to its last letter (`end_marks`: the marks of the letter's script by `script_word`, the first word
of the Unicode name after a leading COMBINING, outside the five `INHERITED_MARK_BLOCKS`, which never
join by `script_word`, plus the 29 `INHERITED_NAME_MARKS`, the marks of those blocks that occur in
the canonical decomposition of a letter, Replikanti/interviewscam#56 D1 and D2; fix round 1: a
spacing or enclosing mark of another script, U+093E after a Latin letter, draws apart and leaves the
name found, `confusables/name-end-mark-script`, `render-persona/name-cross-script-mark-about-page`,
`records-persona/labelled-artifacts-cross-script-mark-missing`;

since #56 so does every other mark of the blocks, U+20D2 or U+0338, which some fonts draw apart,
`confusables/name-inherited-marks-run`, `name-end-mark-removed-ranges`,
`render-persona/name-symbol-mark-20d2-about-page`; and R0 moves the marks the run would not take
after the ones it takes, in the name and the text, because NFKC sorts a low-class mark in among a
name's own final marks, `defer_apart_marks`, `confusables/name-deferred-marks`,
`render/fail-persona-alias-reordered-mark-about-page`,
`records-persona/alias-reordered-mark-in-body`;

from Replikanti/interviewscam#65 so do the 318 marks of a script itself in `SCRIPT_MARKS_APART`, which
Fedora, macOS or Windows draws in a box, on a circle or off their place (U+0900), and past R0 a persona
name drops its own (`drop_own_apart_marks`), so a text may have them or not; R0 keeps their order and a
Hangul tone mark before a vowel jamo is dropped, both as before (`script_marks`),
`confusables/name-script-marks-apart-set`, `name-script-marks-apart-run`, `name-script-marks-kept`,
`name-script-mark-apart-runs`, `name-script-mark-own`, `name-script-mark-own-end`,
`name-hangul-tone-mark`; a mark joins or leaves the set only by a
screenshot (ADR-0004 part 5, "script-own marks drawn apart");

from Replikanti/interviewscam#107 so does a sign that the name's last letter does not take
(`LETTER_SIGNS_APART`, `loose_sign`: 915 pairs that the shaper draws on a dotted circle, `अ` + U+093E),
`confusables/name-letter-signs-*`, `name-letter-sign-*`; past R0 `name_fold` adds a second fold with that sign apart, never
instead of the first (`name-letter-sign-keeps-folds`); a pair joins by the shaper, not by a font;

past R0 such a mark reads as the separator `APART`, `apart_marks`, which `stroke_pattern` lets stand
inside a token and `label_pattern` before the label, so a member that NFKC composes into the last
letter no longer hides the name, `confusables/name-apart-mark-separates`,
`name-apart-mark-runs-found`, fix round 1;

from Replikanti/interviewscam#68 a mark the confusables table reads as no name character, U+3099 or
the visarga U+0903, reads as `APART` too, `marks_as_name_text`, and so does a Hangul filler, which
draws as a wide blank, `HANGUL_FILLERS`; a run of `APART` between two spaces reads as the space,
`caps_l` reads a filler or another invisible both as a word end and inside the word, and a kana
sound mark stays with a kana letter it composes with, while after any other kana letter or the
table's look-alike of one it reads as `KANA_MARK`, which every reading past R0 takes both as the
mark of a voiced kana and as a stray mark (`KANA_VOICING`, `kana_prototypes`;
Replikanti/interviewscam#86), `confusables/name-table-mark-sets`, `name-table-mark-initial`,
`name-hangul-fillers`, `name-apart-between-spaces`, `name-caps-l-past-invisibles`,
`name-caps-l-linear`, `name-hangul-filler-before-mark`, `name-kana-voiced-decomposed`,
`name-kana-lookalike-both-ways`, `name-kana-mark-no-voiced-form`, `name-kana-mark-voiced-stays`,
`name-kana-mark-pattern`, `render-persona/name-hangul-filler-3164-about-page`,
`records-persona/name-hangul-filler-in-body`; from Replikanti/interviewscam#70 a shorthand
format control, drawn as a box, reads as `APART` as well, `SHORTHAND_CONTROLS`, also in V1 to V3,
`confusables/name-shorthand-controls`, `name-shorthand-like-space`, `name-shorthand-control-set`, and
a text with one is read once more as if it drew nothing, `box_forms`, `BOX_AS_UNSEEN`,
`name-shorthand-read-both-ways`, `name-shorthand-as-unseen`, `name-shorthand-own-box`; from
Replikanti/interviewscam#69 a mark newer than the running Python's Unicode data, `late_marks` (the
table reads U+032E as one), reads past R0 as nothing and, in a second form of the text, as `APART`,
`late_forms`, while a name drops it, `confusables/name-late-mark-initial`, `name-late-mark-keeps`,
`name-late-mark-set`; a Python or table upgrade that fails the last one decides again; a lone letter
of a name with such a mark stays a word without a period, and the text needs a mark there too,
`by_mark`, `name-late-mark-lone-letter`, `render-persona/*lone-letter-breve-below*`),

so it never ends between a letter and its mark (`ใจดี` read as `ใจด` looked for the label at U+0E35:
`render/pass-persona-alias-ends-in-mark`, `pass-persona-alias-two-tokens-ends-in-mark`,
`fail-persona-alias-ends-in-mark-unlabelled`, real builds, and `confusables/name-mark-class`,
`name-token-marks`, `name-token-mark-bounds`); and no letter or digit right before or after;

## Rule 4: the seven readings

from Replikanti/interviewscam#28 PR 2 ([ADR-0004](../adr/0004-record-model.md) part 5 amendment)
every name and text is read seven ways (`NAME_READINGS`: R0 `fold_words`, R1 `skeleton_fold`, R2
with `CAPITAL_L`, R3 the stroke reading of fix round 1 (`stroke_table`: every `l` of a table target
becomes the private-use `STROKE`, which `stroke_pattern` reads as `i`, `l` or a separator between
tokens, while a written `l` and a dotted `i` keep their letter, so "Ali" never matches "all" and
`Avery` U+01C0 `Exampleton` matches), V1 to V3 the same over the drawn order and only for a text
that draws in another order; `name_fold`, `reading_folds`, R1 derived from R3,
`confusables/stroke-to-r1`; the combining marks dropped after the first table pass as in the
sentences, so U+0307 on an `i` and "José" for "Jose" match),

a text holding a name when any reading of it holds that reading of the name, the token structure,
initials and letter counts always from R0's fold (`name_pattern(name, reading)`; past R0 with the
combining marks dropped after the case fold, fix round 3, so U+0130 in "İvan" no longer splits the
token; that fold also drops the invisibles of a name, so none reaches a pattern that searches for a name
(the pattern of `label_covers` keeps them) and a name with a variation selector is found in a text
without it, row
`render-persona/hidden-alias-selector-look-alike`, Replikanti/interviewscam#98; fixtures
`render/fail-persona-name-dotted-capital-i`, `-hidden`,
`fail-hidden-name-dotted-capital-i`, `fail-feed-persona-name-dotted-capital-i`,
`pass-persona-dotted-capital-i`; so the skeleton's `rn` for `m` neither joins "Tim" nor drops an
initial's period), and the first reading that finds a field reports it: an R0 message is the message
of before, any other ends with `LOOKALIKE_NOTE` or `DRAWN_NOTE`;

fix round 2: a stroke separates only a name's own tokens, never its outer boundary (`name_bounds`,
"Irene" does not hold "Rene"), the stroke readings fold the name's tokens as written so a capital I
of the name also matches a written `l` that no other `l` follows ("lvan", "Mclntyre"; the accepted
false positive is "Ian" in "LAN"), a written `l` in a word of Latin capitals with at least
`CAPS_L_MIN` (2) others reads as a stroke (`caps_l`, "RlLEY"), U+4E28 and every source the table
maps to it are a stroke (`STROKE_CJK`), a run of 2 or more ASCII digits that no letter or digit
touches stays digits (`DIGIT_RUN`, so a date's "11" is no alias "Il", while "Ke11y Br00ks" is read
as "Kelly Brooks", fix round 4; fixtures `render/fail-persona-name-digit-run-in-word`,
`fail-hidden-name-digit-run-in-word` and `-hidden`, `fail-feed-persona-name-digit-run-in-word`; a
text with 2 or more digits next to any letter or digit outside ASCII ("Zoë2010", "10º", "2026年11月",
a modifier letter, a stroke that is a letter, a Hangul filler) or with an invisible in or next to
them that hides an ASCII neighbour, or in R2 and V2 with any capital the table reads differently
from its small letter (many Greek and Cyrillic ones, also Latin, Armenian and others), is folded a
second time after ` 0 `, with digits kept unless an ASCII letter or digit touches them and in R2 and
V2 case-folded (`small_letters`, all but the iota subscript U+0345), `name_fold`, `reads_twice`,
Replikanti/interviewscam#97, rows `confusables/name-second-reading*`), R5 folds the name as
`name_pattern` does (`r5_patterns`, `confusables/name-pairs`);

rule 4: the label of a longer name covers a shorter one inside it ("Riley" in a labelled "Riley
Zoë2010"), and the longer one is then looked for with `name_pattern` and as the page writes it, in
both readings of a text, with the separators of `name_pattern` between the words and also in small
and in capital letters (`label_covers`; it only covers and finds no name; rows
`render-persona/*alias-inside-longer-*`, `confusables/name-second-reading-longer-name`). A cover
does not run across a sentence end between two words: `.`, `!` or `?` followed by a blank
(whitespace or a Hangul filler), after any non-word characters (`sentence_break`,
Replikanti/interviewscam#104). Exempt per mark: those the stored name has at that place with a
blank behind them in that reading (the name as written folded as a text is; past R0 `一` is a blank), each
once and in order, a later one only behind the earlier (`Yahoo! Smith` for
a stored `Yahoo?! Smith` is a finding); where it has none, one full stop after a one-letter word
with capitals. A stop that the pattern itself takes and nothing exempts ends the sentence before a
blank. The runs of
the lookahead stop at strokes next to a word of `i`, `l`, signs and strokes alone, and at the sign
a word on either side starts with (`ノ` as `/`). Before words that read as marks (`ʔ` as `?`) a
mark counts only with all of them after its blank. Rows
`confusables/name-cover-sentence`, `-keeps`, `-cost` and
`render-persona/*alias-inside-longer-sentence-*`. In R0 a cover does not run across any other sign
next to a blank either (`cover_gap`, `cover_signs`, Replikanti/interviewscam#105): a comma, colon,
semicolon, dash, bracket, `/`, `&` and every other code point of category P or S, but for the quotes
of category Pi and Pf, `"`, `'`, `‚`, `„` and `apostrophes()` (others, such as `「」`, `『』`, `〝〞`, `❝❞`, end
the cover); `—`, `―`, `、` and `。` (`UNSPACED_SIGNS`) also with no blank. Joined words still cover
(`Riley-Example`, `Riley,Taylor`), and so do the signs the stored name has there, each once and in
order, where that gap holds a blank or one of the four. A page that needs another spelling
(`Li, Wei` for `Li Wei`) gets it as an alias. Past R0 the table reads signs as other signs and as
blanks, so those readings keep the cover. Rows `confusables/name-cover-sign`, `-class`, `-keeps`,
`render-persona/*alias-inside-longer-sign-*` and `alias-inside-longer-digits-comma`;

the label after a name is read with the same reading (`label_pattern`), so each reading finds a case
alone (rows `label-r1-only`, `-r2-only`, `-v1-only`, `-v2-only`, `*-times-for-space*` for R0,
`*-rtl-reversed-pipe-*` for V3); the skeleton turns the tatweel into `_` and a modifier letter into
a space, so either separates tokens; rule 4 reads the joined text tight, spaced and through
`bidi_text`, each without and with hidden content, plus every value (`NameTexts`), the drawn
readings the `bidi_text` forms per block through `visual_spans`, which keeps the own-box markers out
of the bidi algorithm and sets them again around each drawn run; a different name with the same
skeleton as a persona's is that persona's name (fails closed, no allowlist);

`render-persona/<row>` (`tests/fixtures/render/persona-cases.tsv` on `render/pass-report-pins`)
holds each spelling class (Cyrillic, braille blank, tatweel, modifier letter, capital iota, a pipe
or U+00D7 (R0 alone) for a space, a pipe for an `i`, U+01C0 and the palochka for a space, U+0307 on
an `i` and U+0301, a right-to-left run stored reversed and its control) and place (body, a whole
attribute, hidden content, an own box, the `<title>`, JSON-LD, the feed, a hidden persona, a name
completed only by hidden content, a hidden name split by hidden content, a second persona with the
same skeleton, a one-token name) and the PASS rows of the base, of an own box next to right-to-left
text and of a hidden alias "Ali" next to the "all" of the fixed copy, plus
`alias-ali-visible-record-findings-only`;

`confusables/name-*` (`name-stroke-reading` among them), `stroke-to-r1`, `visual-spans` and
`reading-folds` hold the notes, the R0 token structure, a name that folds to nothing, the markers
and the shared folds;

## Rule 9: a hidden name appears nowhere

(9) the name and aliases of every `hide_name` record appear, matched as in (4), in no file of
`public/` and in no file or directory name: in the R3 scan set (raw, entity-decoded, percent-decoded
up to three rounds, joined text with hidden and `<template>` content, attribute values, JSON-LD
strings, and every string of any file that parses as JSON, a search index included) plus the file
path, and from Replikanti/interviewscam#28 PR 2 the shown text and both `bidi_text` forms, read
under every reading of (4); a file that is not UTF-8 is read with replacement characters, with one
exception (Replikanti/interviewscam#103, [ADR-0004](../adr/0004-record-model.md) part 5 amendment
"the pixels of a card are not text"): a `.png` file (lower case) that is a link preview card and
nothing but its pixels (`pixels_only`: the card form of site rule (o10), `png_problems`, and one
whole zlib stream of exactly the pixels in its IDAT chunks, every row with a filter type of 0 to 4)
is read by its path alone, because a short name matches compressed pixels by chance; a card with
any other chunk, a stray byte, a wrong checksum or another suffix is read whole; letters that
stand in the bytes of the image data, stored or compressed, are not found, which fails open (known limit (c) there; rows
`preview-png/hidden-*`, `docs/agents/link-preview.md`); the finding names the field, never the name;

## Rule 19: no bidi control, no U+007F, no drawn control and no direction change

(19) the bidi controls (Replikanti/interviewscam#28, [ADR-0004](../adr/0004-record-model.md)
amendment after its record rules; `bidi_file_problems`, on both builds, no switch): no built page
(`HTML_SUFFIXES` and `XML_SUFFIXES`, SVG among them) and no `.json` file (`BIDI_SUFFIXES`, so
`/feed.json` too) holds a code point of `BIDI_CONTROLS` (the 12 of Unicode's `Bidi_Control`
property: U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069) in any text of its R3 scan set
as read (`file_texts`: the path, the raw text with its comments, entity- and percent-decoded text,
the joined text with hidden content, attribute values, JSON-LD strings and every JSON string),
whatever template, label or data produced it, because a browser draws the text around one in another
order than every fold, which strips them as invisible, reads it; the finding names each control by
code point and name; a code point of `ZERO_WIDTH_CONTROLS` (U+007F) is refused in the same texts with
a finding of its own (Replikanti/interviewscam#93), because a browser draws nothing for it, so a name
that a reader sees whole is split for every check; so is a code point of `DRAWN_CONTROLS` (54
controls and 66 noncharacters, Replikanti/interviewscam#108) in the path, the raw and entity-decoded
text and the JSON strings (`written_texts`, not percent-decoded: a page shows `%00` as text; in an
SVG or XML file `&#138;` is read as XML reads it, U+008A, and not through windows-1252 as in HTML),
because a browser draws a sign for it that V1 to V3 drop, so a name next to it reads as part of a
longer word;

and (fix round 1, review finding 3; `bidi_markup_problems`) no element of `BIDI_ELEMENTS` (`bdo`,
`bdi`), no attribute of `BIDI_ATTRS` (`dir`, and SVG's `direction` and `unicode-bidi`) on any
element of a page, no CSS `direction` or `unicode-bidi` in a `style` attribute or a `<style>`
element, and none in any built `.css` file (`bidi_css_names`: comments stripped, escapes decoded,
`flex-direction` is no match), because a right-to-left paragraph or run draws left-to-right runs in
swapped order and the visual reading assumes a left-to-right paragraph; the templates and stylesheet
emit none, and Goldmark's attribute syntax (`{dir="rtl"}` after a heading) is off in `hugo.toml`
(guard);

`render-bidi/<row>` (`tests/fixtures/render/bidi-cases.tsv` through `search_cases_runner` on
`render/pass-report-pins`: one row per member, an attribute as written, percent-encoded and as an
entity, a text entity and `&lrm;`, a comment, a JSON-LD string, a `/feed.json` string, an SVG and an
XML file, a file name, and PASS rows for the neighbours U+200D, U+202F and U+206A; fix round 1 adds
`element-bdo`, `element-bdi`, `attribute-dir`, `attribute-dir-auto`, SVG `direction` and
`unicode-bidi`, a `style` attribute, a `<style>` element, built stylesheets with `direction`, an
escaped `direction` and `unicode-bidi`, the PASS row `pass-stylesheet-flex-direction` and the
review's `dir-rtl-heading-word-swap`; the `zero-width-*` rows split a shown name, a hidden one and a
phrase with U+007F, the `drawn-control-*` rows hold one member of `DRAWN_CONTROLS` per class and
place), `render-bidi/coverage` (a `member-<XXXX>` row per member of `BIDI_CONTROLS` and
`ZERO_WIDTH_CONTROLS`, from the code) and `render-bidi/coverage-fails-on-missing-row` (U+007F and the
first and the last bidi control left out); `confusables/name-zero-width-control` holds that rule 4
still finds `Li` + U+007F + `Ke` for `Li Ke`, and `confusables/drawn-control-*` runs all 120;

## Self-test: `confusables` and `render-legacyref`

The `confusables/<row>` lines (Replikanti/interviewscam#28, `confusables_runner`, through
`importlib`) prove the vendored data and the readings:

- the real file loads with its pins (18.0.0, 6,712 entries, the first and last source U+05AD and
  U+2FD5);
- every loader branch is a usage error on a copy with its own SHA-256, so the branch itself is
  reached (`loader-*`: one byte changed, a missing, empty or non-UTF-8 file, the version line
  changed or doubled, a source twice, a two-code-point source, two fields, an empty target, another
  type, a code point outside Unicode, one entry less);
- the real `render` exits 2 with one `sitecheck: ERROR:` line and no traceback on a changed byte and
  a missing file (`exit-2-*`);
- `capital-l-set` derives `CAPITAL_L` from the table and the runner's case fold, and
  `capital-l-reads-lower` the R2 table;
- `marks-before-casefold` folds a + U+0345 with an empty test table (the real one maps U+0345 to a
  mark), so the mark drop before the first case fold is held;
- `invisible-after-table` (Replikanti/interviewscam#47) folds `a` with a test table that maps it to
  `b` + U+200B, so the invisible drop inside the loop is held (the real table has no such target);
- `rounds-cap-inclusive` and `rounds-cap` pin `SKELETON_ROUNDS` with test tables (a chain of 4 steps
  settles, one of 5 fails), `rounds-cycle` a cyclic table;
- `idempotent` folds every source and target code point of the table twice under R1 and R2, marks
  kept and dropped;
- `no-span-marker-target` keeps rule 4's span markers out of the table;
- `bidi-conformance` runs `bidi_resolve` on all 45,807 lines of the conformance subset (levels and
  order), `bidi-rule-*` hold the rules the subset does not reach in a left-to-right paragraph with
  levels derived by hand (W1, W5, L1 and the bracket pairs at depth 63, the stack limit of BD16, and
  64, one past it),
- `bidi-block-tags` and `bidi-preserve-tags` pin both sets member by member against lists written
  out in the runner, `bidi-block-paragraphs` runs every member (and `<br>`, and inline elements,
  which split nothing) through `bidi_text`, `bidi-whitespace` the CSS collapsing, `<pre>` and U+001C
  to U+001F and U+0085,
- `bidi-classes` spot-checks the class table and its `@missing` defaults, `bidi-loader-*` each
  branch of the three bidi loaders, `visual-order` the paragraph and fast paths, `skeleton-fold` the
  name reading PR 2 wires (a Cyrillic look-alike, a modifier letter, a right-to-left run with and
  without `visual`);
- and `guard-*` run `guard_confusables_pin` on built roots (a real copy, no `tools/`, changed or
  short data, data missing or a symlink, the licence missing, changed or a symlink, the bidi classes
  changed, the brackets missing, the conformance subset a symlink, `tools/unicode/` without
  `sitecheck.py`) with exactly their findings.

the `render-legacyref/<row>` lines (`tests/fixtures/render/legacyref-cases.tsv` through
`search_cases_runner` on `render/pass-persona-label`) pin render's `markup:` reading of the legacy
named references that rule (i) of `docs/agents/site-html.md` refuses (the persona name and alias of
render rule 4, the count rows with `COUNT=`, two PASS rows);
