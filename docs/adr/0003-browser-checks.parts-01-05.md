# ADR-0003: Browser checks: Parts 1 to 5

A file of [ADR-0003](0003-browser-checks.md), which lists all of them.

## Decision

Seven parts. Each has its own reason and rejected alternatives.

### 1. Lighthouse pin: exact version, a 7-day cooldown date and a digest of the resolved dependency tree, no lockfile in the repo

`tools/pins.env` gets `LIGHTHOUSE_VERSION`, `LIGHTHOUSE_BEFORE` (the pin date minus 7 days, ISO UTC) and `LIGHTHOUSE_TREE_SHA256`. The job resolves the tree in lock-only mode with `--before` and install scripts off. `sitecheck tree-digest` hashes the sorted `name@version sha512-integrity` lines and compares the result to the pin. Only then does the job install from that lock, again with scripts off. No registry code runs before the digest matches. On the first run and on every upgrade the job prints the digest and the resolved list and fails, and the pin PR copies the digest in. For a pin made on 2026-11-04 the date is `2026-10-28T00:00:00Z`, and 13.6.0 (published 2026-10-27) qualifies.

**Why:** the goal is D3. The registry code that runs in CI is exactly the tree recorded at pin time and cannot drift between runs. The digest proves the tree is unchanged. It does not prove the tree is benign, and nobody reviews the code of 22 direct dependencies and their transitive tree: the printed list shows only `name@version` lines. The data is in Context: most of the code is transitive, so pinning only the top-level version leaves almost all of it floating. A cooldown date makes the resolver ignore versions published after it, so a malicious release has days to be noticed and pulled before it can be resolved. A digest of the resolved tree makes any change in that resolution visible.

**Why 7 days:** the incidents above were pulled within hours to a few days. Seven days leaves a margin over the multi-day worm waves, at the cost of running each release one week late. A shorter window can resolve a version that has not been detected yet. A longer one only delays upgrades.

**Weak points:**

- A slow-burn compromise passes the cooldown and is then locked in by the digest. A malicious insertion older than 7 days at pin time (event-stream 2018: flatmap-stream 0.1.1 published 2018-09-09, found 2018-11-20, about 10 weeks live) resolves, matches the digest and runs on every CI run until the next re-pin. The boundary for this case is the isolation in part 2: the job has no secrets, no source and does not produce the deploy artifact. The cooldown narrows the window for fast-caught incidents only.
- The digest depends on the runner's resolver. A runner image whose npm resolves the same ranges differently fails the job loudly and forces a re-pin PR.

**Rejected:**

- A committed lockfile. The guard's file rule rejects lockfiles by name, D3 forbids generating one on a developer machine, and generating one in CI needs a dispatch workflow that only works once it is on `main`.
- The exact top-level version alone. Every transitive dependency floats on every run.
- A container image with Lighthouse. The Lighthouse project publishes none, so a third-party publisher would become the trust root.
- The PageSpeed Insights API. It needs a public URL while Pages is off until M6, and it is a third-party service.

### 2. Isolation: the registry code runs in its own job whose `GITHUB_TOKEN` has no permissions and that sees only the built site and the check scripts

D3 is tightened to: "...may run only in CI jobs whose `GITHUB_TOKEN` has no permissions (`permissions: {}`), that see only the built site and the check scripts (never the repository source), and that do not produce the deploy artifact, never on a developer machine. Every job still carries the Actions runtime token (artifact and cache services), so no workflow restores a cache and the deploy path never reads anything that job can write ([ADR-0003](0003-browser-checks.md) part 2)." The SPEC and this part say the same thing.

Design:

- Job `build`: `contents: read`, checkout with `persist-credentials: false`, `bash tools/check.sh`, then it uploads `public/` and `tools/` as an artifact that is not named `github-pages`, with 1-day retention.
  *Amended by ADR-0004 part 10: from M3 the artifact also carries `public-fixtures/`, the fixture build of the record templates. The deploy artifact stays `public/` only.*
- Job `lighthouse`: `needs: build`, `permissions: {}`, no checkout. It downloads that artifact, runs `bash tools/lighthouse.sh` and uploads nothing.
- No workflow restores an Actions cache, and no cache action is allowlisted. The deploy path builds its own artifact with `check.sh` and never reads the artifact of `lighthouse.yml`. So a runtime token stolen in the `lighthouse` job cannot poison the deploy path. M6 must keep it that way.
- The guard enforces the read side (added in the PR 2 review). The runtime token can delete and replace an artifact of its own run, so in that run nothing that holds a token, and nothing on the deploy path, may read an artifact after the `lighthouse` job has started. `actions/download-artifact` is allowed only in the job `lighthouse` of `lighthouse.yml`. No workflow may use a `workflow_run` trigger, which would let another workflow download this run's artifacts. No job may `needs:` the `lighthouse` job, so it stays a leaf. The `lighthouse` job uploads nothing.
- No credential other than the empty `GITHUB_TOKEN` reaches the `lighthouse` job. In `lighthouse.yml` any `secrets` or `github.token` reference fails the guard (in `with:`, `env:` or `run:`, comments included), and so do the download inputs `github-token`, `run-id` and `repository`, which read other runs or repositories.

**Why:** the goal is D3 and D4. Drafts and history stay private, and nothing from the registry can reach the deploy path. Because injected code can read the tokens of its own job from process memory (Context), every token in a job that runs registry code must count as readable by that code, and `persist-credentials: false` alone does not help. A job that runs registry code cannot be made token-free, because every job carries the Actions runtime token. It can be made harmless: a `GITHUB_TOKEN` with no permissions, no source in the workspace, and nothing it can write that the deploy path later reads.

**Weak points:**

- The `lighthouse` job still holds the Actions runtime token, which injected code can read and which reaches the cache and artifact services. The rule "no cache restore anywhere, and the deploy path never reads this artifact" is the only thing that makes it harmless.
- Two more action pins (`actions/upload-artifact`, `actions/download-artifact`). PR 2 must prove that the download works under `permissions: {}`. The fallback is `actions: read`, which still grants no repository contents. Using it is allowed only if PR 2 amends the D3 wording and this part in the same PR, because "no permissions" would no longer be true.
- The score gate runs in the same job as the tool, so a compromised tool could fake its own scores. The gate is a quality gate, and the security boundary is the pin plus the isolation.

**Rejected:**

- One job with a full checkout. The registry code would read the private source and the `GITHUB_TOKEN`.
- Deleting the checkout before the install. The ordering is fragile, and the token stays in runner memory.
- A sparse checkout of `tools/`. It still needs `contents: read` in that job.

### 3. The gate: median of 3 runs per page, at least 95 in each of the four categories, mobile profile asserted, same-origin requests only

`sitecheck lighthouse` takes exactly 3 reports per page and fails otherwise. It fails on any `runtimeError`, on a `lighthouseVersion` other than the pin, on a `formFactor` other than `mobile`, and on a missing or null category score. The median of each category per page must be at least `LIGHTHOUSE_MIN_SCORE` (95), a constant in the script and not a flag, so a workflow cannot lower it. Every `network-requests` item must be on the local origin, a runtime D9 check next to the static one. For each category under the threshold it prints the failing audits.

Lighthouse's `canonical` audit runs normally; no audit is skipped. Next to it, a `sitecheck site` canonical rule (PR 3) stays as an extra guard: every HTML page except `404.html` has exactly one `<link rel="canonical">` equal to `https://interviewscam.com` plus its own path, and `404.html` has none. Lighthouse does not check that a canonical equals the page's own path, so the rule adds a check and replaces none. Verification: the Lighthouse run of PR 2 or PR 3 (whichever first has canonical tags on the audited pages) shows the `canonical` audit passing, and the run URL goes into the PR body.

**Why:** the goal is a §8 score that measures the site as Lighthouse defines it, with canonical tags checked on top. An earlier draft skipped the `canonical` audit on the claim that Lighthouse fails a canonical URL on another domain than the audited page (CI audits `http://localhost:<port>/`, canonicals are `https://interviewscam.com/...`). The v13.6.0 source has no such failure (Context), so the skip had no cause and is dropped. The version and form-factor assertions stop a silently changed tool or profile from producing a green that means something else. The threshold 95 comes from SPEC §8 (a static page scores about 100, so lower means a regression). A single run is noisy, and the median of an odd number of runs absorbs one bad run without ignoring a real drop.

**Weak point:** a newer Lighthouse could add a different-domain rule and fail every page at `localhost`. The version is pinned (part 1), so it would surface in the upgrade PR, and the answer then is a new decision, not a silent skip.

**Rejected:**

- Skipping the `canonical` audit (`--skip-audits=canonical`). Its stated reason does not exist in the pinned version, and a skip that is not needed hides a real SEO audit.
- Serving under the production hostname with a local TLS certificate and Chrome host-resolver rules. Not needed, and certificate handling would become harness behaviour that needs its own proof.
- No canonical tags. It is an SEO loss, and M3 record pages need them.
- Relative canonical URLs. They are invalid for search engines and Lighthouse reports them (Relative).

### 4. Trigger: PRs that change site-shaping paths, every push to `main`, manual start; not a required check

The workflow runs on pull requests that touch `layouts/**`, `assets/**`, `static/**`, `data/**`, `i18n/**`, `archetypes/**`, `content/*.md` (the static pages, not the record sections), `hugo.toml`, `tools/**` or `.github/workflows/lighthouse.yml`, on every push to `main`, and on manual start. `check` stays the only required status check.

**Why:** the goal is that §8 is measured before merge for every PR that can change the layout, and that a registry outage never blocks a D7 removal PR (the principle of ADR-0002 part 7). The job depends on the public package registry on every run. A required check must report on every PR, which a path-filtered workflow cannot do. Agent sessions still treat a `lighthouse` run, once it exists on a PR, as blocking: never merge it red or pending.

*Amended by ADR-0004 part 10: PR 4 adds `tests/fixtures/records/pass-fixture-site/**` to the PR path filter, because that fixture set changes the five audited fixture pages. The production record sections stay outside the filter.*

**Weak point:** a record-only PR is measured only after merge, by the push run on `main`. After M6 that is after the deploy. Template and CSS changes, the plausible way to break a score, always run before merge.

**Rejected:**

- Every PR with a required check. A registry outage would block a removal, and the §9 emergency path names only `check`.
- A weekly schedule only. A regression would merge unmeasured.

### 5. Timeouts derived from data

Every job sets `timeout-minutes` (the 360-minute default would let a hung run block merges for hours). A timeout is a hang cap: too low turns runner variance into red runs, too high lets a hang block for long.

- Job `build` (it runs the same `check.sh` as `ci.yml`): 3 times its first green run, rounded up to whole minutes. The factor comes from data: the 11 green `check` jobs of 2026-11-04 took 20 to 44 s, so the slowest took 2.2 times the fastest and 1.26 times the median. 3 is the smallest whole factor above 2.2, so even if the first green run happens to be the fastest, the slowest observed run still fits. The current cap of 120 s is 2.7 times the slowest observed run. Caveat: the sample is M1 runs of a script that grew, and `check.sh` still gets steps in M2.
  *Amended by ADR-0004 (Numbers): the factor 3 is not carried. The 16 green `check` jobs since the reflow step took 78 to 109 s, a spread of 1.40, so the factor is 2 times the slowest green run.*
- Job `lighthouse`: this job is dominated by CPU-bound Chrome audits and a cold registry resolve and install, so `ci.yml`'s reason (downloads and an image pull) does not carry over, and no variance data exists for it yet. Provisional value, 30 minutes, labelled provisional until PR 2 measures it: setup 4 min (assumed: a cold resolve and install of a tree rooted in 22 direct dependencies, plus the artifact download, doubled from an assumed 2 min for headroom) plus 2 pages (Home and 404 on the M1 skeleton) × 3 runs × 60 s (assumed: a cold Chrome start and a mobile run with simulated throttling on a 2-vCPU runner, twice an assumed 30 s) = 10 min, times a margin of 3 (the check-job factor, used here only until the job has its own data) = 30 min. Before merge it is replaced by `ceil(3 × (T_setup + 8 pages × 3 runs × T_run))`, from the times `lighthouse.sh` prints. Once 10 green runs exist, the factor is re-derived from their observed slowest-to-fastest ratio the way it was for `build`; until then 3 stays. Eight is the page count at the end of M2 (Home, 404 and the six static pages), so the value holds through PR 5. M3 re-derives it.

*Amended by ADR-0004 part 10: the page count becomes 16 (five fixture pages join) and the formula uses 16 pages.*

**Rejected:** the default of 360 minutes (a hung run blocks for hours), and a guessed fixed value with no estimate behind it.

*Corrected 2026-12-24 (Replikanti/interviewscam#80): the cap of the three `check.sh` jobs now equals that default.* It is still a derived value, the last step of the rule in [ADR-0004](0004-record-model.md) Numbers: a green job of 10479 s set the base to 10800 s, and twice the base is 360 minutes. The cost named above therefore holds for these jobs: a hung run blocks a merge for up to six hours. The value stays written out, so that a new default cannot move it, and every other job keeps its own, shorter cap.
