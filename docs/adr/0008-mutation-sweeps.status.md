# ADR-0008: Mutation sweeps on GitHub-hosted runners: Status and Context

A file of [ADR-0008](0008-mutation-sweeps.md), which lists all of them.

*Amended 2026-12-24 (Replikanti/interviewscam#100, decided by the planner under the operator's standing rule for this project):* split into files of at most 32,768 bytes ([ADR-0012](0012-document-files.md)). No decision and no number changes.

## Context

- **Every safety-net PR proves its checks by mutation.** The implementer and QA each patch `tools/sitecheck.py` or `assets/js/search.js` in hundreds of ways and run the fixture suites against every mutant, many of them in Chrome. Until this ADR the sweeps ran on the operator's workstation, inside a 3-core cap that other work shares, with tooling kept in each agent's scratch directory.
- **They were the longest step of a fix round.** Measured on M4 PR 4/4 (Replikanti/interviewscam-site-history#2), fix round 2, 2026-11-11: QA's recheck of 101 static and 97 browser mutants started at 20:05 CET and was still running at 01:32 CET; one browser mutant over 53 reflow rows had not finished after 12.5 minutes, and one `render-report` suite (114 rows then) took 19 minutes on about a third of a core. The CI `check` job ran the same suites on one runner, `render-report` in 89 s and `reflow-search` in about 6 minutes. The implementer's sweep of the same round covered 365 mutants, and its local full `check.sh` runs took 88 to 111 minutes under load, against 11 to 17 minutes on an idle machine.
- **Public runners cost no minutes.** Standard GitHub-hosted runners are free for public repositories, and this repo is public since ADR-0007. The operator approved Replikanti/interviewscam#40 on 2026-11-12 on one condition: the sweeps load GitHub's runners, not the local machine.
- **The workflow hardening limits what a workflow can be** (ADR-0007 part 4): a run step is only `bash tools/<name>.sh [--flag]...` (`RUN_ALLOWED`, so no `${{ }}` in it), `env:` is refused (`EXEC_KEYS`), and `actions/download-artifact` is allowed only in the job `lighthouse` of `lighthouse.yml` (ADR-0003 part 2).
- **The self-test had no selection.** `tools/selftest.sh` ran all of its 4190 rows (run 44222078867 on `main`, 2026-11-18), 1484 s of the 1727 s `check` job, for any mutant.
