# ADR-0002: Check toolchain

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0002. A citation names a part, a section or a row, never a file: find it here.

- [Status and Context](0002-check-toolchain.status.md)
  - Context
- [Parts 1 to 7](0002-check-toolchain.parts-01-07.md)
  - Decision
  - 1. Nu Html Checker: CI only, container image pinned by digest
  - 2. lychee for links, pinned release
  - 3. Checks in Python 3 standard library only
  - 4. A JSON-Schema subset validator that fails closed
  - Amended by ADR-0004 parts 2 and 3: the validator gains one keyword, minimum (numbers only), and x-defang
  - 5. Runner label ubuntu-24.04, not ubuntu-latest
  - 6. GitHub's own JavaScript actions accepted, pinned to commit SHAs
  - 7. External links: a weekly + manual workflow, and a local run on content PRs
  - Amended 2026-11-24 (Replikanti/interviewscam#6)
- [Parts 8 and 9](0002-check-toolchain.parts-08-09.md)
  - 8. Download retries: a fixed delay inside a bounded window
  - 9. Instruction files: a small AGENTS.md, docs/agents/ and a size check
- [Numbers](0002-check-toolchain.numbers.md)
  - row: vnu image digest sha256
  - row: lychee v0.24.2
  - row: lychee SHA-256
  - row: Python 3.11 or newer
  - row: Runner ubuntu-24.04
  - row: External link cadence
  - row: Commit-SHA pins
  - row: Download retry options --retry-all-errors --retry
  - row: R = --retry-max-time
  - row: D = --retry-delay
  - row: M = --max-time
  - row: N = --retry
  - row: Attempts
  - row: Worst case of one download W and of all three
  - row: Caps of the jobs that run fetch-tools.sh
  - row: Self-test time of #41
  - row: AGENTS.md at most (INSTRUCTIONS_ENTRY_MAX)
  - row: A file of docs/agents/ at most (INSTRUCTIONS_DOC_MAX)
- [Consequences](0002-check-toolchain.consequences.md)

## Status

Accepted, 2026-11-04 (operator, issue #2, STOP 1, including the change that makes the Nu Html Checker CI-only). Implements the checks of SPEC §8 and the CI part of milestone 1.
