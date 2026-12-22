# ADR-0011: Launch, the deploy workflow and the Pages guard

## Status

Accepted, 2026-12-22 (operator, Replikanti/interviewscam#7, STOP 1). The operator decided part 4 (emergency removal) and, in part 5, that the DNS records wait for the legal review. Parts 1, 2, 3 and 6 and the rest of part 5 are the planner's decisions under the operator's standing rule for this project. Amends [ADR-0007](0007-repo-split.md) part 6 (the private job set, the Lighthouse cadence, the cost rows) and answers the open M6 points of [ADR-0002](0002-check-toolchain.md) (the emergency path), [ADR-0003](0003-browser-checks.md) (the deploy path reads nothing that registry code can write) and [ADR-0004](0004-record-model.md) (`robots.txt`).

This ADR lands with the canonical template of `deploy.yml` and the rules that hold it. The private copy arrives with the launch pin bump, the first bump to a commit that holds this ADR. The rows of Numbers marked "at launch" are measured then and filled in by a later docs PR.

## Context

- **Nothing is published.** Read on 2026-12-22: the Pages API answers 404 for both repos, `interviewscam.com` has no A record at a public resolver, and the records repo has no environment.
- **A Pages site is public.** On GitHub Team a site published from a private repo is public as soon as it deploys (SPEC D4), so the first deploy is a publication, not a rehearsal.
- **What publishing needs.** `actions/deploy-pages` needs `pages: write` and `id-token: write` in its job, publishes an artifact of its own run, and "should target the `github-pages` environment (you may use a different environment name if needed, but this is not recommended)" (its README at v5.0.1). GitHub creates an environment that a job names and that does not exist, without protection rules (GitHub docs, "Managing environments for deployment"). Branch policies are available to private repos on Team (GitHub docs, "Deployments and environments").
- **Concurrency.** Without a group, two runs run side by side. In a group at most one run is in progress and, by default, one waits; a newer run replaces the waiting one. Runs leave the queue in the order in which they started waiting, and GitHub states that ordering is not guaranteed (GitHub docs, workflow syntax, `concurrency`). A re-run uses the commit of the original run (GitHub docs, "Re-running workflows and jobs").
- **Unpublishing.** "Unpublish site" in the repo's Pages settings removes the current deployment and keeps the settings and the content; the next successful workflow run publishes again (GitHub docs, "Unpublishing a GitHub Pages site").
- **Measured private jobs** (jobs API, `completed_at - started_at`, 3 campaigns and 1 report): `check` 57 s (run 49860671976), Lighthouse `build` 59 s and `lighthouse` 501 s (run 49861039821), `links-external` 77 s (run 49861045889).

## Decision

### 1. The deploy workflow

The records repo gets a fourth workflow, `deploy.yml`. Its canonical template is `tests/fixtures/records-repo/pass-shapes/.github/workflows/deploy.yml`, pinned and compared byte for byte like the other three (ADR-0007 part 5). It starts on a push to `main` and by hand, for `main` only.

- The job `build` checks out the records repo and this repo at the pin, runs `bash site/tools/check.sh --records records` and uploads exactly `site/public` with `actions/upload-pages-artifact`.
- The job `deploy` needs `build` and holds one step, `actions/deploy-pages` with no input. It has no checkout and no run step.
- One top-level concurrency group, `pages`, with `cancel-in-progress: false`.

**Why:** the goal is that a merged change, a removal above all, reaches the site without anyone remembering a step, and that only a tree that passed every content check is published. `build` runs the check in the same job that uploads, so the published bytes are the checked ones, and a failed check leaves the previous deployment live. The split into two jobs keeps the Pages rights away from the job that runs our code and the pinned tools. The concurrency group keeps two deploys from running side by side: without it two merges in a row race, and the older tree can finish last and put a removed record back. In the group at most one run deploys and at most one waits, and a newer run cancels the waiting one; more than that GitHub does not promise. A running deploy is not cancelled, because a cancelled one stops midway.
**Weak point:** GitHub does not guarantee the order of runs in a group, so an older tree finishing last is unlikely but not excluded, and a re-run of an old run publishes the commit of that run. So a deploy is repeated by a new dispatch on `main`, never by a re-run, and after every merge the commit of the latest `github-pages` deployment is compared with the head of `main` (Consequences). A run can also be missing. GitHub starts no `push` run when the pushed commit message holds a skip instruction (`[skip ci]`, `[no ci]`, `[skip actions]` and others, or a `skip-checks: true` trailer), while for a pull request only the message of the head commit counts (GitHub docs, "Skipping workflow runs"). The records repo's squash message takes in the messages of the branch commits (`squash_merge_commit_message: COMMIT_MESSAGES`, API, read on 2026-12-22). So an instruction in an older commit of a PR lets `check` run, then enters the squash commit, and the merge is not published, with no red run to see. This is derived from the docs, not tried. Two launch steps answer it (part 5): the setting changes so that the branch commit messages no longer enter the squash message, and after every merge the latest deployment has to name the head of `main`. The second one also catches an instruction in the PR title, which still enters.

**Rejected:**

- *Deploying the artifact of the PR's `check`:* it needs a download across runs with `actions: read`, and puts a PR run on the deploy path.
- *A deploy job in `ci.yml`:* `pages: write` would sit in the workflow of the required check, which runs on PRs; ADR-0007 part 6 already rejected it.
- *Manual deploys only:* a removal would wait until somebody remembers it.
- *`actions/configure-pages`:* Pages is configured once, by hand, before the first deploy. A workflow that can write that setting on every run is a right nobody needs.
- *`queue: max` in the concurrency group:* every waiting tree would be deployed in turn. Each costs 4 minutes, and only the newest matters.

### 2. The Pages guard

The guard's Pages rules stay: any line of a workflow that names `deploy-pages`, `configure-pages`, `pages: write`, `id-token: write` or `write-all`, in a comment too, is a finding. This repo never deploys Pages, so here nothing passes. In records mode, and only there, three members pass on the lines of one job, `deploy` of `.github/workflows/deploy.yml`: `actions/deploy-pages`, `pages: write` and `id-token: write`. `configure-pages` and `write-all` pass nowhere. A jobs block the guard cannot read by indentation gives no exemption.

The records rules (ADR-0007 part 5) then hold that workflow to one shape: the exact `on:` block (`push` to `main` and `workflow_dispatch`, nothing more or less), the steps of both jobs in order, `needs: build`, the exact permissions block of `deploy`, `environment: github-pages` as written and in no other job, the exact concurrency block and in no other workflow, `path: site/public` as the only input of the upload, and no input on `deploy-pages`.

**Why:** the deploy right is the right to put anything on the site, so it exists in one place that runs none of our code. The rules name that place exactly, because the byte compare with the template cannot: the template itself is what a mistaken edit here would change, and these rules fail that edit in this repo's self-test before it can be pinned.
**Weak point:** a workflow file on a private PR branch runs before any check judges it (Consequences, "What stays open").

**Rejected:**

- *An exemption for the whole file:* the job `build` runs `check.sh` and would be allowed a Pages token.
- *Dropping the Pages rules at launch:* the repo settings (allowed actions, default token) can change without a PR; a guard rule changes only through a reviewed `tools/` change (the reasoning of ADR-0007 part 4).

### 3. The Lighthouse cadence

The weekly run stays. In addition every private PR, a records PR and a pin bump alike, gets a manual start of `lighthouse.yml` on its head before it merges, and a records PR also one of `links-external.yml` (an urgent removal with used-up minutes gets neither, part 4). The PR's QA reads both runs at the PR's head commit. The record pages themselves, which records mode does not audit (ADR-0007 Numbers), are measured once at launch through the PageSpeed Insights API, as evidence for Replikanti/interviewscam#7 and not as a gate.

**Why:** from the launch on a merge publishes, so the weekly run alone would leave a page below a §8 threshold public for up to a week. The only run that catches it in time is one before the merge. The records PRs of milestone 5 were already handled this way.
**Weak point:** the start is a step of the review, not a required check, so a forgotten one shows only on the next Monday.

**Rejected:**

- *A measurement inside the deploy run:* the job `lighthouse` runs registry code and holds a runtime token that can replace the artifacts of its own run (ADR-0003 part 2), so it may never share a run with the Pages artifact.
- *A push trigger on `main`:* it costs the same minutes and measures after the deploy.
- *A daily run:* about 390 minutes a month (30 x 13), and a breach still stays public for up to a day.
- *A `pull_request` trigger:* it would run on every push to a PR, 13 minutes each, where one run on the final head is enough.
- *The PageSpeed Insights API as a gate:* it needs the page to be public already, and it is a third-party service.

### 4. Emergency removal when a deploy cannot run

The bypass of SPEC §9 covers the merge of an urgent removal. The deploy after it runs the same `check.sh`, so what stopped the check stops the deploy too. Two cases (operator, STOP 1; on 2026-12-22 the operator confirmed for the second one that the lifted stop covers the `check` as well as the redeploy, and that the runs of part 3 are skipped):

- **An outside cause** (a registry or GitHub outage, a vanished image digest): the operator unpublishes the whole site in the Pages settings, and the main session starts `deploy.yml` by dispatch once the cause has cleared.
- **The private minutes are used up:** the operator lifts the $0 Actions budget stop for the removal PR's `check` and the redeploy. The manual starts of part 3 are skipped for that PR, and the next Monday run that has minutes measures instead.

No deploy path skips a check.

**Why:** a removal protects a person or a company, so it must not wait for a third party, and a site that is down for some hours harms nobody named on it. Unpublishing is one action and publishes no unchecked tree. Used-up minutes are different, because they come back only when the month turns, so unpublishing could take the warnings offline for weeks, while the removal costs a few minutes (Numbers, "Cost of an urgent removal"). The `check` is among them because without its run the PR cannot merge: it is the required check, and the bypass of SPEC §9 needs its log. The starts of part 3 measure page quality, which can wait, and cost 17 minutes more.
**Weak point:** unpublishing takes every page down for one record, and both cases need the operator in person. One limit remains. During a GitHub outage that also takes down the Pages settings the site cannot be unpublished, so the page stays public until GitHub recovers.

**Rejected:**

- *A deploy that skips the failing check:* every session that holds the operator's GitHub token could start it, at any time, and an unchecked tree can carry a live attacker link or a wrong state on a real name.
- *Leaving the page up until the cause clears:* the end of an outage is unknown, and the removal is urgent by definition.

### 5. The launch order

1. The domain is verified for Pages in the organisation, then the records repo gets Pages with GitHub Actions as its source and the custom domain, and the `github-pages` environment is checked to allow deploys from `main` only.
2. A deploy under another environment name than `github-pages` is tested in a throwaway private repo with a harmless page, never in the records repo, and the result is recorded in Consequences ("What stays open").
3. The records repo's squash message setting is changed so that the messages of the branch commits no longer enter the squash commit (part 1). Then the launch pin bump merges and deploys while no DNS record points at GitHub. Every served file is compared with the checked artifact. From this merge on, after every merge the latest deployment has to name the head of `main` (Consequences).
4. After the legal review of the licence and the texts has its result, the DNS records are created. Then come HTTPS, the production checks, Search Console and the link on the organisation profile, in that order.

The launch date is set after the result of the legal review. The TXT record `_github-pages-challenge-Replikanti` stays permanently.

**Why:** the domain is verified before any record points at GitHub, because an unverified domain that points at Pages can be claimed by another account (SPEC §9). The first deploy comes before DNS, because a defect in the deploy path would otherwise be public from the first minute; without DNS no visitor reaches the site by its name. DNS waits for the review because it is the first public step, and the licence grant cannot be taken back from the moment the data is public ([ADR-0010](0010-data-licence.md) part 4). The test of step 2 comes before the launch bump, because from that bump on a workflow on a private branch could publish the real site. Nothing links to the site before HTTPS works. The TXT record stays because GitHub's protection against a takeover rests on it.
**Weak point:** between step 3 and DNS the site is already served to a client that asks GitHub's addresses for the host by hand. Its content is meant for publication and nobody is pointed there, but the review may still be running (operator, STOP 1: the first deploy does not wait for it).

**Rejected:** DNS together with the first deploy (a defect is public at once); DNS before the custom domain (the takeover window of SPEC §9); a test deploy under another name (it would publish the records without the domain's checks, and the tree has the domain in every absolute URL).

### 6. No `robots.txt` at launch

The site ships no `robots.txt`. The sitemap is submitted in Search Console.

**Why:** a missing file answers 404, and RFC 9309 section 2.3.1.3 lets a crawler access everything then, which is what the site wants. The only line it would hold is `Sitemap:`, and Search Console takes that address directly.
**Weak point:** a crawler outside Search Console finds the pages by links only, not by the sitemap.
**Rejected:** a static file with that one line: `literals` refuses any file of `static/` it cannot read (ADR-0004), so it would need a safety-net rule of its own.

## Numbers

Minutes are billed per job, rounded up (ADR-0007 Numbers, "Billing rounding"). `lighthouse` is planned at 10 minutes, as there, and a records-mode job at 3: the first private `check` with the two wide region cells of Replikanti/interviewscam#82 took 122 s at 18 pages and 4 records (run 51017013907, jobs API, 2026-12-22). ADR-0007's own cost rows still count 2 minutes a job; #82 derives them again, with the number of records at which a job passes 3 minutes, and the rows here follow it.

| Number | Value | Derivation, and what breaks at another value |
|---|---|---|
| Timeout of the job `deploy` | 11 minutes | Read from the action's source at the pinned commit (v5.0.1, `src/internal/deployment.js`). Its limit is 600,000 ms (default and maximum of the `timeout` input), counted from the moment the deployment is created, and it is tested only after a wait and a status request. The longest wait is 36.6 s: (30,000 ms, the cap of the interval, + 511 ms, the error backoff after 9 errors, the tenth aborts) x 1.2, the jitter. So the action gives up at most 636.6 s after the creation, plus that last request, and then cancels the deployment. That leaves 660 - 636.6 = 23.4 s for the job's set-up (1 s on a job without a checkout, run 44172301083), the OIDC token, the artifact lookup, the create call, the last status request and the cancel call. The action sets no time limit on these calls and their length is not measured yet. If they take longer, GitHub cancels the job at 11 minutes, and the action cancels its deployment on the runner's SIGINT or SIGTERM (`src/index.js`), for which it has 10 s (7.5 + 2.5, GitHub docs, "Workflow cancellation reference"). Lower (10): the job ends before the action's own limit, so a slow deployment is cancelled while the action would still wait for it, and only the signal path is left to cancel it. Higher: a hung job bills more. |
| Timeout of the job `build` | 10 minutes | The records-mode cap of ADR-0007 Numbers ("Private timeout") with the Pages upload, 1 s (run 44172301112), added to the job. With the budget B = 300 s of that row the cap is the largest of three terms: 2 x B = 600 s; B plus two Chrome launch stalls and the pin requests, 300 + 150 + 70 + 1 = 521 s; and B plus the worst case of the downloads, 300 + 294 + 1 = 595 s. So 2 x B sets it, at 10 minutes. It holds while the job, upload included, stays at or under 300 s; it takes about 123 s today (122 s measured, plus the upload). When one GitHub incident slows the pin requests and the downloads together the limit is tighter: the job has to stay at or under 600 - 70 - 294 = 236 s, which ADR-0007 put at 69 pages before the two wide region cells and which is fewer with them (Replikanti/interviewscam#82). Lower: a slow but healthy run is cancelled and a removal is not published. Higher: a hung job costs more of the metered minutes. |
| Cost of a deploy | 4 minutes per merge or manual start | `build` 3 (about 123 s with the upload) plus `deploy` 1 (the smallest billed unit; the job's length is measured at launch). |
| Cost of an urgent removal with used-up minutes | 7 minutes | The removal PR's `check` 3 plus the redeploy 4. The operator's decision (part 4) was put as about 5 minutes, 2 + 3, before the longer job was measured. |
| Cost of the runs before a merge | 13 for `lighthouse.yml`, 4 for `links-external.yml` | `build` 3 + `lighthouse` 10, and the records-mode job's 3 plus 1 for the online record sources (ADR-0007 Numbers, "Private `links-external`"). Measured before the wide region cells (Context): 1 + 9 and 2. |
| A records PR | 39 minutes at 6 pushes, 84 at 21 | 6 pushes are the private median and 21 the maximum (ADR-0007 Context): 6 x 3 + 13 + 4 + 4 = 39 and 21 x 3 + 13 + 4 + 4 = 84. Before the launch it is 18 and 63. |
| A pin bump of one push | 20 minutes, 620 in the worst month | 3 + 13 + 4 = 20; one bump a day (ADR-0007 part 5) for 31 days is 620. Before the launch it is 3 and 93. |
| Capacity | 57 records PRs a month at 6 pushes, 26 at 21 | 3,000 - 61 (other private repos, ADR-0007's figure of 2026-11-17, read again at launch) - 18 (`links-external`, weekly, 4.35 x 4) - 57 (Lighthouse, weekly, 4.35 x 13) - 620 (bumps) = 2,244. 2,244 / 39 = 57.5 and 2,244 / 84 = 26.7, rounded down. An M5-sized month (4 records PRs, 10 bumps) takes 4 x 39 + 10 x 20 + 18 + 57 + 61 = 492 minutes, 16.4 % of 3,000. Beyond the capacity every private run stops, deploys included, and part 4 applies. |
| Median Lighthouse score | 95 passes, 94 fails, per category | SPEC §8 and ADR-0003 part 3, unchanged. The launch reads the PageSpeed Insights score the same way (score x 100, rounded). |
| Wait for the HTTPS certificate | at launch | Until the certificate exists the site answers over HTTP only, and nothing links to it. |
| CDN lifetime of a page | at launch | The `cache-control` max-age that Pages sends. A removed page can be served from GitHub's cache for that long after its deploy. |

## Consequences

- A merge to the records repo's `main` publishes the site within the time of one `build` and one `deploy`, unless its commit message holds a skip instruction (part 1). So after every merge, once no run of `deploy.yml` runs or waits, the latest `github-pages` deployment has to name the head of `main`, and if it does not, `deploy.yml` is started on `main`. A cancelled run needs nothing by itself: the run that took its place publishes the later tree. A pin bump publishes too, so a change here goes live with the bump that brings it in.
- From this ADR's merge on, the next pin bump has to add `deploy.yml` (the records rules require every canonical workflow), and its merge deploys. So the pin stays where it is until the launch.
- `deploy.yml` is never disabled, because a removal would then not reach the site. A deploy is repeated with `gh workflow run deploy.yml --ref main`, never with a re-run (part 1). After a removal the reviewer also checks that the page is gone once the CDN lifetime has passed.
- **What stays open.** A private PR branch can add a workflow of its own with `pages: write` and `id-token: write` (ADR-0007 part 5, "What stays open"). Its `check` turns red, but the workflow runs anyway, and from the launch on it could publish. The branch policy of the `github-pages` environment (`main` only, read before the first deploy) stops a job that names this environment. It does not cover a job that names another one, which the action's README allows; whether GitHub refuses such a deployment has not been tested. It is tested before the launch bump, in a throwaway private repo with a harmless page and never in the records repo (part 5, step 2), and the result is recorded here. Until then that case is held by the rule that `.github/` changes there only as a reviewed pin bump, and by the operator's account being the only one with access to that repo (read on 2026-12-22).
- **A manual start on another ref** stays open too. From the launch bump on every branch holds `deploy.yml`, and a manual start runs on the ref it is given. On a branch the branch policy refuses its job `deploy`, so it publishes nothing. But it shares the group `pages`: it cancels a run of `main` that waits there and takes its place (GitHub docs, `concurrency`; not tried), so a merged removal can stay public until `main` gets a new manual start. Without the branch policy the unmerged branch would go live. So `deploy.yml` is started on `main` only.
- If the domain ever gets a CAA record, it has to allow `letsencrypt.org`, which issues the certificate of a Pages site. None exists on 2026-12-22.
- A downgrade from GitHub Team turns Pages off for a private repo (SPEC D4). The verified domain then still protects against a takeover.
- The first deploy that fails leaves nothing served; every later one leaves the previous deployment live.
- `lighthouse.yml` never names the Pages artifact, `deploy.yml` never downloads an artifact, and no workflow restores a cache, so the deploy path reads nothing that registry code can write (ADR-0003 part 2). The guard holds all three.
