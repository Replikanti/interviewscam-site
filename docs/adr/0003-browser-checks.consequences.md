# ADR-0003: Browser checks: Consequences

A file of [ADR-0003](0003-browser-checks.md), which lists all of them.

## Consequences

- Upgrading Lighthouse is a PR: bump the version and the cooldown date, let CI print the digest and the resolved tree, check the printed list against the expected set of packages (names and versions only, not code), and pin the digest. Between pins nothing changes.
- A runner image change can fail the digest or move a score by a point or two. Both are loud, and the fix is a re-pin PR or a threshold-neutral re-run.
- No workflow may restore an Actions cache. M6 (#7) must keep it that way when it adds the deploy job.
- `tools/lighthouse.sh` is the only file that may name the registry tools, and only `lighthouse.yml` may run it. The guard enforces both (PR 2).
- `lighthouse` is not a required check, so it blocks merges only by the agent rule in part 4. A record-only PR is measured after merge.
- `check.sh` has a second CI-only step (reflow). Local greens cover neither HTML validity nor reflow, and the final line says so.
- `check.sh` in CI starts a best-effort background read of the Chrome install after `fetch-tools` and joins it before the reflow step (#26). Its output is one line in the log; it never changes an exit code.
- Adding a step to `check.sh` slows every workflow that runs it: `ci.yml` (`check`), `deploy.yml` (`pages-artifact`), `links-external.yml` and, from PR 2, the `build` job of `lighthouse.yml`. PR 3 re-derives the timeout of each of them (part 5 method), not only `ci.yml`. `pages-artifact` builds the deploy artifact, so a cap that is too low there blocks a deploy.
- Decided in ADR-0004 part 10: M3 measures five fixture pages (one per record template) and no individual record page, and re-derives the timeout. One page per template is enough, not every record.
- The `check` and `lighthouse` job names, and the job names `build` and `lighthouse` inside the workflow, are load-bearing once the guard and branch protection refer to them.
