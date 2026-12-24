# ADR-0002: Check toolchain: Consequences

A file of [ADR-0002](0002-check-toolchain.md), which lists all of them.

## Consequences

- A local `bash tools/check.sh` does not validate HTML. The `NOT RUN` line and the summary wording exist so that nobody reads a local green as "HTML validated". The required `check` job is the only HTML gate.
- An HTML error surfaces only after a push.
- The `check` job name is load-bearing, because branch protection requires that exact context. A rename must update the protection in the same session.
- Every tool pin changes only through a PR that runs the full check.
- Pinned action SHAs go stale. Updating them is manual until someone adds automation.
- A broken external link in new content can be live for up to 7 days unless the local `--external` run catches it.
- When `check` is red for a cause outside the PR (a vanished vnu digest, a registry outage) and a D7 removal is pending, the emergency removal bullet in SPEC §9 applies. It is the single operator-only exception to never-merge-red: only the operator personally, never an agent session, and only when the run log shows every `check.sh` step green except the one with the outside cause.
- The bypass covers the merge only. `deploy.yml` builds its artifact with the same `check.sh`, so the same outside cause also fails the deploy. Before Pages goes on, M6 (#7) must define the operator-only deploy path for an emergency removal, or the removal does not reach the site.
