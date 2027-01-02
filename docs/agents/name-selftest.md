# The self-test of names: `confusables` and `render-legacyref`

Read this before you change a row of these two suites or the loaders of `tools/unicode/`. The rules
that they prove are in `docs/agents/render-names.md`.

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
