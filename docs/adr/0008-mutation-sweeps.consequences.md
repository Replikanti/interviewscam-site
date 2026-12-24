# ADR-0008: Mutation sweeps on GitHub-hosted runners: Consequences

A file of [ADR-0008](0008-mutation-sweeps.md), which lists all of them.

## Consequences

- Agents trigger sweeps and read results; they never run one locally (part 1). The SDLC routing entry for this repo and the implementer and QA briefs say so from the second PR of Replikanti/interviewscam#40.
- A new block of self-test rows needs a `selftest_wants` guard with the suite it prints; without one, every `--only` run that does not select it fails with `row outside --only`. Renaming a row prefix renames its suite and changes every mutant file that names it (`docs/agents/load-bearing-names.md`).
- `mutation-sweep.yml` is on `main` as a stub from the first PR. A run started on `main` before the second PR merges fails within seconds and changes nothing.
- Sweep branches and mutant files are public: every push passes the public scrub, and they hold only code edits, never records.
- A `["*"]` sweep is best effort: when each mutant runs the full T, more than 20 full-suite mutants end INCOMPLETE on most runners, now with a `shortfall` line that names the numbers (Numbers, Full-suite shard). Sweeps use `--only` suites.
- A new runner image or Chrome version can move T; the controls absorb it per shard, and the double runs of the acceptance catch flips.
