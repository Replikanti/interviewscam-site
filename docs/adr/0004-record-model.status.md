# ADR-0004: Record model: Status and Context

A file of [ADR-0004](0004-record-model.md), which lists all of them.

*Amended 2026-11-06 (operator, #23 STOP 2; plan amendment on #4):* three PRs join before the feed: PR 5 the reflow launch retry (#24), PR 6 the own-record `render` rules, PR 7 the fixture-build inputs and the fixed copy. The feed is now PR 8 and the Copy button PR 9. Where this ADR says PR 5 for the feed or PR 6 for the Copy button, read PR 8 or PR 9.

*Amended 2026-11-07 (M3 PR 9, merged as `Part of #4`: three adversarial-only gaps remain, #31 Known limit 5 and two from its delta re-review, and M3 PR 10 under #4, operator decision at #31 STOP 2 on 2026-11-07, closes them and carries the closing keyword for #4; operator decisions at #29 STOP 2):* part 11 is implemented as written there, and part 13 gains the print sinks, which close #29's Known limit 1, and L7 for script literals (#29 Known limit 4), with the list entries of #29's Known limit 3 note. Fix round 1 of M3 PR 9 (#31 review and QA) adds the `.copy[hidden]` rule and its `site` pin and the `hidden` value of rule 14 to part 11, and to part 13 the meta closed list, branches pruned only on literal values, define prints checked at their call sites, and the script pin. Fix round 2 (#31 delta review) adds to part 11 the per-page reading of the `.copy[hidden]` pin, and to part 13 the end context of a define or block, the `template` call of a block, the repeated dict key, and the rule that no built resource takes a script name.

*Amended 2026-11-08 (M3 PR 10, `Closes #4`; plan decisions for PR 10, decided at its STOP 1):* the three adversarial-only gaps above are closed, each as a family: part 13 gains T1 and T2 on template names (#31 comment 6713575984, finding 1), and part 11's hiding rule rests on `site` rule (k), stylesheet links in one closed form with the browser's `href` trim (finding 2 and fix round 3's finding 2, #31 comment 6714476035), and on reflow case (6) in CI's Chrome (ADR-0003 part 6, which also takes #31 Known limit 5).

*Amended 2026-11-20 (Replikanti/interviewscam#28 PR 1, `Part of Replikanti/interviewscam#28`; plan approved at its STOP 1):* records rule R16 and render rule 19 refuse the bidi controls (amendment after the table of record rules), and the Numbers table gains the rows of the vendored confusables data, `SKELETON_ROUNDS`, `BIDI_CONTROLS`, the three look-alike readings, the modifier letters and the rejected edit distance. The readings themselves amend [ADR-0005](0005-search.md) part 6 (the state sentences); the persona names (rules 4, 9, 12 and R5) and the D10 box label follow in PR 2 and PR 3.

*Amended 2026-11-20 (Replikanti/interviewscam#28 PR 2, `Part of Replikanti/interviewscam#28`):* the persona names are read the seven ways the state sentences are (part 5 amendment "The look-alike readings for names", the R5 row and the Numbers rows "Hidden-name matching" and "Name readings"); the D10 box label follows in PR 3.

*Amended 2026-11-20 (Replikanti/interviewscam#28 PR 3, `Closes Replikanti/interviewscam#28`; plan decision 1, approved at its STOP 1):* only an own-artifact box that holds the persona's name carries the D10 label (part 5 amendment "The labelled variant holds the name", records rule R17 and the record field `params.labelled_artifacts`), which closes the weak point of the labelled variant (PR #30 Known limit 1).

*Amended 2026-11-24 (Replikanti/interviewscam#49, `Closes Replikanti/interviewscam#49`; plan decisions D1 to D6, taken by the planner under the operator's rule of 2026-11-20 for this project):* a name token carries its combining marks, and a name match runs over the marks right after its end (part 5 amendment "Name tokens carry their combining marks"), and records rule R19 refuses the whitespace in an artifact value that the build or the browser changes (amendment after the table of record rules), with two Numbers rows.

*Amended 2026-11-24 (Replikanti/interviewscam#51 PR 1, `Part of Replikanti/interviewscam#51`; plan decisions taken by the planner under the operator's rule of 2026-11-20 for this project):* part 14 adds render rule 20, the closed markup vocabulary of a built page and the four placements where it may hide content, and the Numbers table gains its rows. PR 2 pins the values of the text-bearing attributes the vocabulary keeps and the revealed Copy button.

*Amended 2026-11-24 (Replikanti/interviewscam#51 PR 2, `Closes Replikanti/interviewscam#51`):* part 14 pins the values of the text-bearing attributes the vocabulary keeps (P5 to P9) and the revealed Copy button (P1'), and the Numbers table gains their row.

*Amended 2026-11-27 (Replikanti/interviewscam#56, `Closes Replikanti/interviewscam#56`; plan decisions D1 to D5, taken by the planner under the operator's rule of 2026-11-20 for this project):* a name's end run takes only the 29 Inherited marks that real orthographies put on letters, those marks never join it by their name word, and R0 moves a mark the run would not take after the ones it takes (part 5 amendment "The Inherited marks of the end run"), with one Numbers row.

*Amended 2026-11-30 (Replikanti/interviewscam#50 and #72, `Closes Replikanti/interviewscam#50` and `Closes Replikanti/interviewscam#72`; plan decisions D1 to D10, taken by the planner under the operator's rule of 2026-11-20 for this project):* part 9 gains the closed link forms of a navigation (render rule 7) and the lookup-service read through `url_host`, with five Numbers rows. Fix round 1 refuses the site's GitHub Pages host too (D3 extended after review run 1 of Replikanti/interviewscam-site#49).

*Amended 2026-12-16 (Replikanti/interviewscam#68, `Closes Replikanti/interviewscam#68`; plan decisions D1 to D5, taken by the planner under the operator's rule of 2026-11-20 for this project):* past R0 a mark the confusables table reads as no name character and a Hangul filler read as `APART`, a run of `APART` between two spaces reads as the space, `caps_l` reads a word with a filler or an invisible both as a word end and inside the word, and a kana sound mark stays with a kana letter and its look-alike (fix round 1; part 5 amendment "Table marks and Hangul fillers past R0"), with two Numbers rows.

*Amended 2026-12-22 (Replikanti/interviewscam#71, `Closes Replikanti/interviewscam#71`; plan decisions D1 to D5, taken by the planner under the operator's rule of 2026-11-20 for this project):* R14 and render rule 5 read a character that draws as a blank and is no whitespace (`BLANKS_AS_APART`: the four Hangul fillers and U+2800) as the space between two words of a verdict phrase and as nothing inside a word (amendment after the R19 one), with one Numbers row.

*Amended 2026-12-22 (Replikanti/interviewscam#86, `Closes Replikanti/interviewscam#86`; decisions taken by the planner under the operator's rule of 2026-11-20 for this project):* a kana sound mark that the kana letter or look-alike before it does not compose with reads as `KANA_MARK`, which every pattern past R0 takes as the mark of a voiced kana or as a stray mark, instead of one meaning in R1 and R3 and the other in R2 (part 5 amendment "A kana sound mark with two meanings"), with one Numbers row.

*Amended 2026-12-22 (Replikanti/interviewscam#90, `Closes Replikanti/interviewscam#90`; decisions taken by the planner under the operator's rule of 2026-11-20 for this project):* past R0, R5 finds a name or alias with a Hangul filler, or a mark drawn apart, written where the name has its space, through a second set of patterns (part 5 amendment "A Hangul filler for the space in R5"), with no Numbers row.

*Amended 2026-12-22 (Replikanti/interviewscam#89, `Closes Replikanti/interviewscam#89`; plan decisions D1 to D8, taken by the planner under the operator's rule of 2026-11-20 for this project):* R14 and render rule 5 also search the confusables skeleton of a text, so a verdict phrase written with look-alike letters or with U+007F is found (amendment after the #71 one), with one Numbers row.

*Amended 2026-12-23 (Replikanti/interviewscam#94, `Closes Replikanti/interviewscam#94`; decisions taken by the planner under the operator's rule of 2026-11-20 for this project):* past R0, the pattern of a name with a word of two or more digits that holds a `0` or `1` also matches the letters the table reads them as, next to or around an `APART`, so R5 and render rules 4, 9 and 12 find such a name with a Hangul filler for its space (part 5 amendment "A digit word next to a Hangul filler"), with no Numbers row.

*Amended 2026-12-23 (Replikanti/interviewscam#95, `Closes Replikanti/interviewscam#95`; decisions taken by the planner under the operator's rule of 2026-11-20 for this project):* R18 also refuses three forms of a persona name that R5 loses past R0 (a Hangul filler, a combining mark at the beginning, or a mark drawn apart after a space at the end), and past R0 R5 searches with a set of positions instead of a regex per name, which finds the same and whose cost is bounded by how it is built (part 5 amendment "Names the name rules can search"), with one Numbers row.

*Amended 2026-12-23 (Replikanti/interviewscam#97, `Closes Replikanti/interviewscam#97`; decisions D1 to D9 taken by the planner under the operator's rule of 2026-11-20 for this project):* past R0 a text whose digits or capitals a reader sees differently from the first reading is read a second time, and both readings are searched, so R5 and render rules 4, 9 and 12 find a name with digits before a modifier letter, next to a stroke or between invisibles, and a Cyrillic or Greek name in capitals (part 5 amendment "The second reading of a text"), with no Numbers row, because the change has no tuned number.

*Amended 2026-12-24 (Replikanti/interviewscam#98, `Closes Replikanti/interviewscam#98`; decisions D1 to D6 taken by the planner under the operator's rule of 2026-11-20 for this project):* past R0, R5 searches a name that holds a variation selector or another invisible also without it, so a text that leaves it out and has a look-alike or a Hangul filler is found (part 5 amendment "The name without its invisibles"), with no Numbers row, because the change has no tuned number.

*Amended 2026-12-24 (Replikanti/interviewscam#101, `Closes Replikanti/interviewscam#101`; decisions D1 to D8 taken by the planner under the operator's rule of 2026-11-20 for this project):* a lone letter that an apostrophe of a persona name touches (`O'Neil`, `Te'o`, `van 't`) matches with the apostrophe where only the period of an initial matched before, so render rules 4, 9 and 12 and records rule R17 find such a name (part 5 amendment "An apostrophe next to a lone letter"), with one Numbers row.

*Amended 2026-12-25 (Replikanti/interviewscam#102, `Closes Replikanti/interviewscam#102`; decisions D1 to D11 taken by the planner under the operator's rule of 2026-11-20 for this project):* a lone letter that a persona name writes without a period (`J Example`, `김 민수`) is found without one, so render rules 4, 9 and 12 and records rule R17 find such a name; `A`, `I`, a letter that reads as a stroke, a name of single letters with capitals, a contraction, and a stroke on the letter keep the period rule (part 5 amendment "A lone letter without a period"), with one Numbers row.

*Amended 2026-12-24 (Replikanti/interviewscam#100, decided by the planner under the operator's standing rule for this project):* split into files of at most 32,768 bytes ([ADR-0012](0012-document-files.md)). No decision and no number changes.

## Context

Milestone 3 turns the M1 placeholder schemas into the real record model and builds the report, campaign and index pages, the JSON feed, structured data and the Copy button. Several of its choices change a §4 decision (D6, D8), so they are decided here before any code.

Inputs used as given: the carried M1 QA item on undeclared hostnames (issue #4, comment 6634957215), the carried M2 decisions 6, 8 and 10 (comment 6641089373) with the pick constraints of issue #3 comment 6627640277, the ADR-0003 consequence "M3 decides which record pages Lighthouse measures", and the Methodology copy approved at #3 STOP 2. That copy already commits to three things: a campaign family is named only when a cited source links the name or its artifacts, otherwise the page is unattributed; the family is named as the campaign that used the name; the site never labels anything a verified scam. M3 writes these into the SPEC and does not reopen them.

Verified facts (tree at `587245d`, pinned Hugo 0.169.0):

- `schema/report.schema.json` and `schema/campaign.schema.json` are M1 placeholders ("Milestone 3 replaces it").
- `VALIDATION_KEYWORDS` in `tools/sitecheck.py` (`schema_problems`) has no `if`/`then`/`else`, `oneOf`, `allOf`, `dependentRequired` or `minimum`. Any of them fails closed today.
- `load_records` skips `_index.md` entirely, so section pages get no body or URL rule (the gap in the carried M1 item).
- The guard asserts neither `disableKinds` nor `outputs`, so a JSON output format relaxes no ADR-0001 hardening key. The `hugo.toml` comment and the ADR-0001 table both say "Milestone 3 revisits" `disableKinds`.
- Checked with the pinned binary on a scratch copy:
  - A record section without a section layout fails the build under `--panicOnWarning` ("found no layout file ... kind section").
  - A record without `title` renders `<title>· interviewscam.com`, so record titles must come from a template block.
  - A record with a future `date` is silently not built.
  - `[outputFormats.feed]` (`mediaType = "application/json"`, `baseName = "feed"`, `isPlainText = true`) plus `[outputs] home = ["html", "feed"]` and `layouts/home.feed.json` produce `/feed.json`. `--minify` minifies it and `jsonify` sorts keys.
  - `where … "Params.campaign.slug" $slug` works.
  - `{{ $d | jsonify }}` inside a `ld+json` script is double-encoded into a JSON string. `{{ $d | jsonify | safeJS }}` emits a parseable object with `<`, `>` and `&` escaped as `<` and so on.
- `tools/lighthouse.sh` audits every `index.html` under `public/`. From M5 on, that means every record page, and ADR-0003 asks for one page per template.
- Production `content/` has no records until M5, and record-only PRs skip the path-filtered `lighthouse` workflow (ADR-0003 part 4). Without a fixture build, the record templates would get no reflow, HTML or Lighthouse check before M5. The risk ADR-0003 part 6 names (64-character hashes, long defanged URLs) arrives exactly with these templates.
- `LIVE_HOST` matches any dotted token that ends in 2 to 63 letters. In the SPEC's prose with URLs removed, the text closest to future campaign copy, it flags `Dr.Web` (§1, §12), `abuse.ch` (§3), `Next.js` (D3) and `interviewscam.com`. All of them are legitimate.
- The SPEC's own D6 example is a product name: JobStealer uses the Webex name, which is a meeting app, not a company or person.
- The 2025 registry compromises in ADR-0003's Context (`chalk`/`debug`, Nx) shipped malware under legitimate package names.
- A package can be named like a live domain: `socket.io` is both. `LIVE_HOST` also matches file names (`.exe`, `.dmg`), and `.zip`, `.app`, `.sh` and `.py` are real TLDs.
- SPEC §1 lists about eleven app and site names from vendor reports (Meeten, Meetio, Meetone, Clusee, Cuesee, GrassCall, Relay, MeetLab, Juseo, Meetix, Carolla).
- Google retired ClaimReview from Search in June 2025 (SPEC §12).
- The 50 cases under `tests/fixtures/records/` and the 12 cases under `tests/fixtures/site/` that carry a `content/` record are written against the placeholder schema.
