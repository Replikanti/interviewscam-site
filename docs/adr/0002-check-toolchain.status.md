# ADR-0002: Check toolchain: Status and Context

A file of [ADR-0002](0002-check-toolchain.md), which lists all of them.

*Amended 2026-11-26 (Replikanti/interviewscam#41, decided by the planner under the operator's standing rule for this project):* part 8 gives every download of `tools/fetch-tools.sh` a derived retry schedule and skips the Nu Html Checker pull when the pinned image is already present; Numbers gains their rows.

*Amended 2026-12-22 (Replikanti/interviewscam#82):* the reach of the private 10-minute caps in part 8 and in the caps row follows the re-derived T(P) of [ADR-0007](0007-repo-split.md); the retry schedule is unchanged.

*Amended 2026-12-22 (Replikanti/interviewscam#88):* the private caps go from 10 to 15 minutes and are derived for at most 16 records (`RECORDS_MAX`, [ADR-0007](0007-repo-split.md) Numbers, "The private timeout"). Part 8's weak points and the caps row follow; the retry schedule is unchanged.

*Amended 2026-12-23 (Replikanti/interviewscam#96 and Replikanti/interviewscam#57, decided by the planner under the operator's standing rule for this project):* part 9, the instruction files and their size check, with its rows in Numbers. The caps row follows the 320-minute timeout of [ADR-0004](0004-record-model.md) Numbers (350 minutes since Replikanti/interviewscam#81, the same day, 360 since Replikanti/interviewscam#80).

*Amended 2026-12-24 (Replikanti/interviewscam#100, decided by the planner under the operator's standing rule for this project):* split into files of at most 32,768 bytes ([ADR-0012](0012-document-files.md)). No decision and no number changes.

## Context

SPEC §8 sets the quality bar (valid HTML, no broken links, records that pass a schema, no third-party requests) and D3 forbids npm outside CI jobs that hold no write token. The checks must be pinned, so a green result means the same thing on every run. Milestone 1 defines one entry point, `bash tools/check.sh`, that CI calls verbatim. This ADR decides which tool does each job, where it runs and how it is pinned.

The operator's machine has no docker or podman, and the operator does not want a container runtime or a JVM in the local toolchain.
