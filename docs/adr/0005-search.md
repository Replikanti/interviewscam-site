# ADR-0005: Search

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0005. A citation names a part, a section or a row, never a file: find it here.

- [Status and Context](0005-search.status.md)
  - Context
- [Parts 1 to 5](0005-search.parts-01-05.md)
  - Decision
  - 1. Index and display
  - 2. The A to Z page
  - 3. Matching rules
  - Amendment, 2026-11-09 (M4 PR 3, #5; fix round 1, review finding 2)
  - 4. Result display
  - Amendment, 2026-11-09 (M4 PR 3, #5)
  - 5. Scripts
  - Amends ADR-0004 part 11 ("at most one script")
- [Part 6, file a](0005-search.part-06a.md)
  - 6. Checks
  - Amendment, 2026-11-10 (M4 PR 4, #5; the plan amendment approved at STOP 2 of M4 PR 3)
  - Fix round 1 (QA and review of M4 PR 4)
  - Fix round 2 (delta review of M4 PR 4)
  - Amended 2026-11-20 (Replikanti/interviewscam#28 PR 1, plan approved at its STOP 1)
- [Part 6, file b](0005-search.part-06b.md)
  - Amendment, 2026-11-24 (Replikanti/interviewscam#39): hide, then prove
- [Part 6, file c](0005-search.part-06c.md)
  - Amendment, 2026-11-24 (Replikanti/interviewscam#58): the stripes
  - Amendment, 2026-11-26 (Replikanti/interviewscam#47): the first (a) ends the queries
  - Amendment, 2026-11-30 (Replikanti/interviewscam#76): the two wide pixel rows
- [Part 6, file d](0005-search.part-06d.md)
  - Amendment, 2026-12-22 (Replikanti/interviewscam#77): a region is captured only on a page no wider than the
  - Amendment, 2026-12-01 (Replikanti/interviewscam#48): a load is matched to its own navigation
  - Amendment, 2026-12-01 (Replikanti/interviewscam#74)
  - Amendment, 2026-12-24 (Replikanti/interviewscam#80)
- [Numbers](0005-search.numbers.md)
  - row: SEARCH_PARTIAL_MIN
  - row: SEARCH_PARTIAL_CAP
  - row: SEARCH_VIEWPORT: Lighthouse's mobile emulation
  - row: SEARCH_PARK_X, SEARCH_PARK_Y
  - row: Answer wait: REFLOW_TIMEOUT
  - row: SEARCH_FETCH_BUDGET
  - row: Scaling point
  - row: Feed version accepted by the script
  - row: Pinned scripts
  - row: Lighthouse page count
  - row: Case (8) variant queries: one per DOT_CHARS member (DEFAULT_IGNORABLE)
  - row: The ancestor paint above the region: outline, text decoration, scroll bars, the resize
  - row: REFLOW_PAINT_TOLERANCE
  - row: The blank captures: three, the canvas forced to #000000 and #ffffff (REFLOW_BLANK_CANVAS, REFLOW_PAINT_TOLERANCE, REFLOW_BLANK_PATTERN_CSS)
  - row: The stripes of the third blank capture (Replikanti/interviewscam#58)
  - row: The hiding sheet's specificity
  - row: REFLOW_SNAPSHOT_STYLES
  - row: REFLOW_NAMED
  - row: A failing row prints
  - row: s in the iso-* and guard-* rows
  - row: Cost of the proof (Replikanti/interviewscam#39)
  - row: Cost of the stripes (Replikanti/interviewscam#58)
- [Consequences](0005-search.consequences.md)

## Status

Accepted, 2026-11-08 (operator, issue #5, STOP 1; the plan's three open decisions, each decided as recommended, are recorded in parts 2 and 6). Implements SPEC §6 (the Home search and the no-JavaScript fallback), the Mobile and Accessibility rows of §8 and §11 item 4, under D3, D6, D7, D8, D9 and D10. Amends [ADR-0004](0004-record-model.md) part 11 (at most one script) and its Numbers rows "Script pin: SHA-256, one entry per script" and "Lighthouse page count 16", and adds reflow case (8) to [ADR-0003](0003-browser-checks.md) part 6. The implementation lands in sequenced PRs under milestone 4 (#5): this ADR and the SPEC edits in PR 1, the A to Z page and the no-JavaScript path in PR 2, the search script and the hidden result sections in PR 3, the CI outcome proof (reflow case (8) and the Lighthouse emulation pin) in PR 4.
