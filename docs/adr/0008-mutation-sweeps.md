# ADR-0008: Mutation sweeps on GitHub-hosted runners

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0008. A citation names a part, a section or a row, never a file: find it here.

- [Status and Context](0008-mutation-sweeps.status.md)
  - Context
- [Parts 1 to 5](0008-mutation-sweeps.parts-01-05.md)
  - Decision
  - 1. Sweeps run only on GitHub-hosted runners of this repo
  - 2. The runner is std-only Python
  - 3. The mutant file
  - 4. selftest.sh --only
  - 5. Controls, verdicts and the TIMEOUT rule
  - Amendment (Replikanti/interviewscam#47): a sweep run stops reflow-search at its first failing row
- [Parts 6 to 9](0008-mutation-sweeps.parts-06-09.md)
  - 6. Sharding: 20 literal jobs
  - 7. Results and the local merge
  - 8. Budgets, the shard deadline and the job cap
  - 9. Process: sweep branches
- [Numbers](0008-mutation-sweeps.numbers.md)
  - row: Inputs from check
  - row: T(reflow-search)
  - row: T(render-report)
  - row: Spread across runners
  - row: Within one runner
  - row: Budget factor
  - row: Budget term
  - row: Shards N
  - row: Job cap
  - row: Deadline D
  - row: Full-suite shard (["*"])
  - row: Stop at the first failing row (reflow-search, sweep runs only)
  - row: case-runner watchdog (Replikanti/interviewscam#66)
  - row: Stub job cap
  - row: check job
- [Consequences](0008-mutation-sweeps.consequences.md)

## Status

Accepted, 2026-11-18 (operator, Replikanti/interviewscam#40, STOP 1). The Numbers are measured on the acceptance sweeps of the second PR (Replikanti/interviewscam-site#15, 2026-11-19); the first PR's provisional values are replaced. The five decisions of STOP 1:

1. **Acceptance set.** The mutant files of M4 PR 4/4 are not recoverable, so the acceptance runs use new sets of the same shape against today's `main`, plus a census of every suite (part 9).
2. **Two PRs.** The first PR adds `selftest.sh --only`, a registration stub of `mutation-sweep.yml` and this ADR; the second adds the runner and the full workflow, sweeps itself from its own head before it merges, and replaces the provisional numbers.
3. **Twenty shards**, written as 20 literal jobs, with no change to the guard (part 6).
4. **Merge locally.** The agent merges the shard results with `mutate.py merge`; no guard exception for `actions/download-artifact` (part 7).
5. **No local full `check.sh` for this repo.** Agent sessions take the result of the `check` job on the pushed head instead; local records-mode runs stay, because private pushes are metered (ADR-0007 part 6).

Implementation: part 4 and the stub of `.github/workflows/mutation-sweep.yml` (first PR); `tools/mutate.py`, `tools/mutate.sh`, the full workflow, `tests/mutate/` and the measured Numbers (second PR).
