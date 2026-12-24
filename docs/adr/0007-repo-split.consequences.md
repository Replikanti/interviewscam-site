# ADR-0007: Repo split, a public code repo and a private records repo: Consequences

A file of [ADR-0007](0007-repo-split.md), which lists all of them.

## Consequences

- Two repos stay in step through pin bumps. A machinery fix reaches the records only after a bump, and every bump costs at least 3 minutes (one `check` run); the cadence (part 5) is written in both repos' agent instructions (this repo's `AGENTS.md`, the private repo's as in part 7).
- The private minutes are a metered budget: every private workflow change states its cost per run and per month, and the cost rows follow T(R): 3 minutes a job at 4 records, up to 7 at 16, and a measured job above T(R) triggers a new measurement.
- The registry stops at 16 records until this ADR decides again: the records PR that adds the 17th fails the `records-repo` step (`RECORDS_MAX`), whose finding points here. A removal is never blocked by it. The step's summary prints the room left (`room for N more records`), so a records PR shows the limit coming.
- A job that grows because the checks grow shows only in the seconds of the pass line, and a person has to compare them: the pin bump's QA reads them against T(R). In run 51017013907 the reflow step would have to take 4.6 times as long before that job passed 449 s; at 16 reports about 11 % on the whole job are enough.
- No records-mode job runs on a push to `main`. The records verdict of `main` is the merged PR's last green `check` (strict, squash-only, part 6), and the weekly `build` of `lighthouse.yml` re-checks it. A red `build` is a records failure; a red `lighthouse` after a green `build` is a Lighthouse result. Disabling `lighthouse.yml` would stop the weekly records check and Lighthouse, so it is never disabled.
- Lighthouse on the real records runs weekly and on dispatch, not on every records change (operator decision 2026-11-18, part 6): a threshold breach a records PR causes shows up within a week, and before M6 no visitor sees it.
- A private PR's own `ci.yml` and a pin rollback are held by review, not by a check (part 5, "What stays open").
- M6 adds the deploy workflow. Its Pages artifact build is a records-mode job on every push to `main` (3 minutes at 4 records), and M6 states that cost and whether Lighthouse runs before each deploy.
- The pin rule depends on the GitHub API. An outage or a rate limit blocks records PRs; it counts as a cause outside the PR for the operator-only emergency removal of SPEC §9.
- [ADR-0004](0004-record-model.md) part 7's premise "the repo is private" no longer holds for the code repo, but its decision (document the feed on `/data-feed/`) stands, because the page reaches feed consumers who never read a repo.
- Old commit SHAs and run IDs resolve only in the private archive and the private repo (part 2), and their step logs expire after 90 days (Numbers).
- Before M6, the Lighthouse registry code in the private `lighthouse` job sees records that are merged but not yet published. They are approved for publication, and D3's isolation of that job is unchanged.
- The old public history was public for six days, and copies outside GitHub cannot be recalled. The all-refs audit of that history found 0 public-scrub hits, but 73 of its 105 commits (all refs, `refs/pull/*` included) carry a non-noreply author or committer identity; a scan of `main` alone had found 1 of 32. The new history has 0 of 1, and the audit at closure checks it again.
