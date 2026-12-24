# ADR-0009: Link preview metadata and cards

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0009. A citation names a part, a section or a row, never a file: find it here.

- [Status and Context](0009-link-preview-cards.status.md)
  - Context
- [Parts 1 to 4](0009-link-preview-cards.parts-01-04.md)
  - Decision
  - 1. The tag set and the source of each value
  - 2. One closed RDFa exception in render rule 8
  - 3. The checks
  - 4. The generator: Hugo draws the card at build time
- [Parts 5 to 8](0009-link-preview-cards.parts-05-08.md)
  - 5. The font, the drawable characters and the metrics table
  - 6. The site card, the wrap and the checks
  - 7. The record cards
  - 8. The fallback and the checks
- [Numbers](0009-link-preview-cards.numbers.md)
  - row: Canvas 1200 x
  - row: Margin 56 px on every side, bar
  - row: Wrap width
  - row: Ink slack
  - row: Sizes: brand 72 px, description
  - row: Line pitch
  - row: Drawable characters
  - row: Fonts: 431
  - row: Pixel check cost
  - row: maxAge = 0
  - row: Record text
  - row: The worst report card.
  - row: Line box: measured width plus
  - row: Pixel check cost
  - row: Fixture records
- [Consequences](0009-link-preview-cards.consequences.md)

## Status

Accepted, 2026-11-24 (operator, Replikanti/interviewscam#44, STOP 1: the SPEC §6 paragraph and the §5 pointer as written, report cards with the D6 state sentence, campaign cards with type, name, dates and brand; after review run 1 of the first PR, decision 5: a report's text card starts with its D6 state chip, and the SPEC §6 sentence on the description says so). The plan splits the work into three PRs. Parts 1 to 3 are the text metadata of the first PR; parts 4 to 6 (the site card: generator, font and drawable set, layout and pixel check) came with the second PR; parts 7 and 8 (the record cards, their fallback and their checks) came with the third, which also closed the second PR's recorded list (the layout pins in part 5, the ink check in part 6, the card address that follows the font bytes in part 4, the fixture copies in part 8) and the first PR's known limit C4 (part 3), each with its Numbers.
