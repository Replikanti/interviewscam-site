# ADR-0007: Repo split, a public code repo and a private records repo

## Status

Accepted, 2026-11-16 (operator, Replikanti/interviewscam#38, STOP 1). Amends SPEC D4 and D5, §5, §9 and §11. The four decisions of STOP 1:

1. **History rebuilt fresh, by rename.** The public code repo of 2026-11-10 became the private, archived `Replikanti/interviewscam-site-history`, and a new `Replikanti/interviewscam-site` starts from one import commit (part 2).
2. **Intake: code public, data private** (part 3).
3. **No month-end wait.** Replikanti/interviewscam#38 closes once its four PRs are merged, on an operator read of the billing web UI taken at closing time (part 6).
4. **Workflow hardening.** The public guard also fails on risky workflow constructs, and the records repo reuses the same rule set (part 4).

One deviation from the approved plan, recorded on Replikanti/interviewscam#38 (operator, 2026-11-16): the archive keeps a log retention of 90 days, not 400 (Numbers, "Log retention of the archive").

Implementation: this ADR and the SPEC edits (PR A); the public-tree guard and workflow hardening in `tools/sitecheck.py` (PR B); the records mode of `tools/check.sh` and the pin rule (PR C); the private records pipeline (PR D, in the private repo). None of PR B, PR C and PR D is merged when this ADR is accepted. Parts 4 and 5 become checks with PR B and PR C. The private side of parts 1, 5 and 6 (the closed private layout, the private workflows with their pinned `ref:` lines, pin bumps, the private timeouts) exists only from PR D; until then the private repo still holds the old full tree, and its Actions stay disabled.

Amended 2026-11-18 (Replikanti/interviewscam#38 PR E): workflow identity in part 5; the private job set in part 6 (the records check on every PR push, the records-mode Lighthouse weekly and on dispatch, nothing on a push to `main`, `deploy.yml` removed until M6); Numbers re-derived from the private pipeline's first runs.

## Context

- **The private minutes ran out.** The org is on GitHub Team with 3,000 included private Actions minutes a month. The operator's read of the billing usage API on 2026-11-10: 2,715 private minutes used from 2026-11-01, 2,706 of them by `Replikanti/interviewscam`, about 285 left. Rebuilt from the jobs API on 2026-11-16 (every private-repo run since 2026-11-01, each job rounded up to a whole minute): this repo 2,700, namely `lighthouse`/`lighthouse` 960, `lighthouse`/`build` 606, `ci`/`check` 629, `links-external` 286 and `deploy` 219, the same per-workflow figures as the issue; the org's other private repos 14. The rebuild is 6 minutes (0.2 %) under the billing figure. The gap is not explained, so the billing UI or API stays the source for the budget (part 6).
- **Why the runs got long.** The operator measured the median `check.sh` run at 0.7 min on 2026-11-04 and 8.7 min on 2026-11-10. On run 43774538919 (the public `check` job on `main` `495c448`, 2026-11-15, 1,121 s) the self-test took 952 s (85 %), fetch-tools 10.0 s (of which the Nu Html Checker image pull 8.3 s), guard, records, build, site and render together 1.2 s, reflow 15.8 s on the 12 production pages and 51.8 s on the 28 fixture pages (1.85 s per page), and the Nu Html Checker 3.4 s on both trees (40 pages). The public `lighthouse` job of the same push (run 43774538885) took 602 s: setup 14.4 s, then 54 audits of 18 pages (12 production, 6 fixture) at a mean of 10.7 s.
- **Public runners are free.** Standard GitHub-hosted runners cost no minutes in public repositories. On 2026-11-10 the code moved to the public `Replikanti/interviewscam-site` with full history (step 1 of Replikanti/interviewscam#38), and Actions in the private repo were disabled. That public repo had two defects found on 2026-11-16: its old history, all refs including the read-only `refs/pull/*`, was public, and its required `check` had `app_id` null, so a status from any app satisfied it, against SPEC §9.
- **Pushes per PR.** CI runs per merged PR: private repo 21 PRs, median 6, maximum 21; public repo 9 PRs, median 2, maximum 18 (jobs API, 2026-11-16).
- **The pin API answers.** For `495c448`, `GET .../commits/<sha>/check-runs` returned 1 run (app 15368, completed, success) and `GET .../compare/495c448...main` returned `identical`; latency 0.43 to 0.83 s per call, and the unauthenticated call also returned 200 (2026-11-16).
- **Records do not exist yet.** Production `content/` has no records until milestone 5 (Replikanti/interviewscam#6), so no record ever entered either public history.
- **The private pipeline's first runs (2026-11-17).** The private records-mode jobs at P = 12 (0 records), on runner image `ubuntu-24.04` 20261111 with Chrome 157.0.8103.50. "Job s" is `completed_at − started_at` from the jobs API, which is what per-job rounding bills; the step times come from the job log timestamps.

  | Run | Job | Job s | check.sh s | fetch-tools s | first answer s | reflow s | job − reflow s |
  |---|---|---|---|---|---|---|---|
  | 44162385823 | check | 66 | 49.3 | 7.4 | 18.91 | 35.5 | 30.5 |
  | 44162385889 | pages-artifact | 63 | 53.1 | 16.7 | 8.76 | 28.8 | 34.2 |
  | 44169055966 | check | 50 | 42.3 | 15.4 | 0.99 | 20.2 | 29.8 |
  | 44169055981 | pages-artifact | 56 | 41.7 | 14.1 | 1.36 | 20.7 | 35.3 |
  | 44172301363 | check | 40 | 34.4 | 12.6 | 1.03 | 16.4 | 23.6 |
  | 44172301112 | pages-artifact | 58 | 48.5 | 14.6 | 7.28 | 26.7 | 31.3 |
  | 44172301083 | build | 49 | 41.8 | 14.0 | 1.01 | 20.8 | 28.2 |
  | 44173808196 | links-external | 52 | 43.4 | 11.4 | 1.16 | 22.4 | 29.6 |

  - Inside a job: the pin step took 0.9 to 1.3 s, the other non-browser steps 2.1 to 3.3 s together, the Nu Html Checker 2.2 to 3.9 s, and the online link run of `links-external` 1.3 s. Reflow time per page after the first answer, (reflow − first answer) / 12, was 1.28 to 1.77 s.
  - The merge push, by the jobs API's step times: `pages-artifact` ran `check.sh` 49 s and the Pages upload 1 s; `build` ran `check.sh` 42 s and its upload 1 s; `lighthouse` (run 44172301083) took set-up 1 s, the download 2 s and `lighthouse.sh` 440 s, 447 s in total. `lighthouse.sh` itself: setup 16.8 s, then 36 runs on 12 pages at a mean of 11.7 s and a maximum of 18.6 s.
  - Chrome's first launch, the `reflow: first answer after X s on launch 1 of 2` line of a job's first reflow call. Sample: the 8 jobs above plus the first call of the 32 public `check`, `build` and `pages-artifact` jobs of 2026-11-16 and 2026-11-17, all on the same image, n = 40. Range 0.70 to 26.87 s, median 8.20 s; over 10 s: 16, over 15 s: 8, over 20 s: 4, over 30 s: 0. A job's later launches answered in 0.14 to 0.24 s (32 public second calls), so a job pays this term once. The probes in those logs show `io` pressure 57 to 70, the disk-read pattern of [ADR-0003](0003-browser-checks.md) part 6.
  - Reflow time per page on the public runs (n = 32 for each kind): production pages 1.25 to 1.85 s, median 1.34; fixture pages, record pages among them, 1.82 to 2.39 s, median 1.88.
  - Billed minutes, rebuilt from the jobs API with per-job rounding (every attempt of every run; inferred, not read from billing): PR D used 18 (its two pushes 4 + 2; the merge push 1 + 1 + 1 + 8; the first `links-external` dispatch 1). Since the 2026-11-10 read the org's other private repos billed 11: one repo ran 10 jobs of 1 to 11 s each, another one weekly job of 50 s. No private repo of the org ran a job between 2026-11-17 20:52 UTC and the read of 2026-11-18.

## Decision

The site machinery is public and the records are private. The public repo `Replikanti/interviewscam-site` runs every machinery check on every change, for free. The private repo `Replikanti/interviewscam` holds only records and three workflows (four until PR E), checks out the public repo at a pinned commit whose `check` is green, runs the checks whose inputs include records, and from M6 (Replikanti/interviewscam#7) builds and deploys the Pages artifact.

### 1. Two repos

**Public `Replikanti/interviewscam-site`** holds everything in today's tree: the templates, assets, data, schemas, checks and workflows, `docs/SPEC.md`, the ADRs, the fixtures and the intake code. Its `content/` holds only the static pages (`content/*.md`).

**Private `Replikanti/interviewscam`** holds only `content/reports/`, `content/campaigns/`, `schema/record-policy.json` (the real `retired_slugs`), its three workflows (four until PR E), `README.md`, `CLAUDE.md` and `.gitignore`. Its issues hold intake triage, plans and the backlog ledger. Raw evidence and reporter identity stay in the operator's mailbox (D5, D7), as before.

**D4, amended.** Pages is still published from the private repo, and the site is built from the public machinery at a pinned commit. The deploy needs no token: the private repo deploys itself, and it reads the public repo, which anyone can read.

**Why:** the Team-plan reason of D4 holds unchanged for records, drafts and removals. A removed record leaves no trace in public git, and a draft (an unmerged records PR) is never public. D4 rejected "a public build-only repo next to the private one" because it brought two repos and a deploy token for no gain. Both objections fall away: the self-test alone was 85 % of a `check` run (Context), and it moves to free runners with every other machinery check, while no deploy token exists in this design.

**Rejected:**

- *Flipping the private repo public, temporarily or not:* its PR comments and history hold text that cannot be published.
- *Paid minutes or a larger plan:* operator decision.
- *A self-hosted runner for the private repo:* it costs 0 minutes, but CI, the Lighthouse registry code included, would run on the operator's machine, against D3's "never on a developer machine", and a required check that reports only while the laptop is on blocks removals.
- *Trimming CI in one private repo:* it drops checks, which Replikanti/interviewscam#38 rules out.
- *Public CI that pulls the records with a token:* records would land in public run logs and artifacts.
- *Records as a git submodule of the public repo:* public CI would need a private-repo token.
- *A reusable workflow in the public repo, called from the private one:* the called workflow cannot reliably learn its own commit, so the pin would need a second copy, and the guard's `actions/`-only `uses:` allowlist would need an exception.

**Where each check runs.** A dash means that every input of the check lives in the public repo at the pinned commit, whose green `check` the pin rule requires (part 5), so a private rerun would repeat the same computation on the same pinned toolchain.

In the private column, "every run" means every records-mode job. From PR E those are `check` (`ci.yml`) on every push to a PR, and `build` (`lighthouse.yml`) and `links-external` weekly and on dispatch; nothing runs on a push to `main` (part 6). All three run the same `check.sh --records` step (`RECORDS_JOB_STEPS`), so each runs every check marked "every run".

| Check | Before the split | Public after the split | Private after the split |
|---|---|---|---|
| fetch-tools (pinned hashes) | every run | every run | every run |
| shellcheck, worker, tokens, literals, selftest | every PR and push | same | — |
| guard (repo rules) | every run | every run, plus the public-tree and workflow-hardening rules (part 4) | on the pinned tree, plus the records-repo rules, workflow hardening included (part 5) |
| records (schema, defang, R4 to R15) | production with 0 records, plus fixtures | fixtures; production held at 0 records by the guard | every push to a records PR (`check`), and `main` weekly and on dispatch (`build`, `links-external`), with the private `retired_slugs` |
| build, site, render (production; render's fixture-leak check) | every run | every run (no records) | every run, on the real records |
| fixture build and its site, render, links, reflow, html | every run | every run | — |
| reflow and html (production tree) | CI | CI | CI, reflow without the region cells (below) |
| links offline (production) | every run | every run | every run |
| links-external | weekly and on dispatch | weekly and on dispatch (static pages) | weekly and on dispatch (production with sources) |
| lighthouse | PRs on site paths, push to `main`, dispatch | unchanged | weekly and on dispatch, the dispatch also before a deploy, production pages, after `build` (operator decision 2026-11-18, part 6; a record-only PR was never path-triggered) |
| Pages artifact (`deploy.yml`) | push to `main`, PRs that change it | removed (PR C) | none until M6: removed in PR E. It uploaded an artifact nothing read while Pages is off, after a third identical `check.sh` run; M6 adds the deploy workflow |
| pin rule; records-repo layout and workflow rules | — | — | every run (new); from PR E also the byte identity of the three workflows with the templates, and no other workflow |

Records mode runs `sitecheck reflow` with `--no-region-cells` (Replikanti/interviewscam#74, 2026-12-01): a record is text, every stylesheet, script and template is pinned in the public repo, whose `check` runs the seven more cells on the fixture pages of every template, and on a report page they would add about 13 s (inferred from the fixture build) to the 2.5 s a page of Numbers, more than the 2 billed minutes it plans; so the cost to the private repo is 0.
| public-tree guard | — | every run (new) | on the pinned tree |

### 2. Fresh public history

The procedure ran on 2026-11-16 (its log, every SHA and API state, is on Replikanti/interviewscam#38):

1. The old public repo's Actions were disabled, then it was renamed to `Replikanti/interviewscam-site-history`, made private and archived. Its `main` was `495c448` with tree `9dd5f8a`.
2. A new, empty public `Replikanti/interviewscam-site` was created and hardened before its first push: interaction limit collaborators only, approval for workflows from all external contributors' fork PRs, secret scanning and push protection, Actions limited to GitHub-owned actions pinned by SHA, read-only default workflow permissions, issues, wiki, projects and discussions off, squash-only merges with branch deletion.
3. One import commit, `bc3a1e6`, was built locally with `git commit-tree` from the old tree and the account's noreply identity, and pushed as `main`. Its tree equals `9dd5f8a`; its push runs of `ci`, `deploy` and `lighthouse` were green.
4. Branch protection was applied after that push (SPEC §9's profile, `check` pinned to app 15368).
5. The numbers 1 to 9 were reserved by 9 placeholder issues titled "Reserved number", closed as not planned, after which issues were turned off again. The first PR of the new repo is #10.
6. An audit across all refs (below) passed on the new repo.

**Why the archive and not deletion:** the 9 PRs' conversations, QA tables and the runs the ADRs cite stay readable to the maintainers (the runs' step logs for 90 days, Numbers).

**Why no force push:** a force push of a fresh root into the old repo would have left the nine read-only `refs/pull/N/head` refs, and the old history with them, reachable until GitHub Support removes them (GitHub docs, "Removing sensitive data from a repository"), so an all-refs audit could not pass; it would also have needed the no-force-push rule lifted on a public repo. The rename leaves no public ref to the old history, and no step forces anything.

**Why the placeholders:** the numbers 1 to 9 can never be taken by an unrelated new PR, so an old link `interviewscam-site#1` to `#9` never lands on the wrong PR. While issues stay off, such a link answers 404: `/pull/N` redirects to `/issues/N`, which is hidden (checked 2026-11-16). The old PR is found through the archive's name, `Replikanti/interviewscam-site-history`, and the redirect notes on the private repo's issues (Replikanti/interviewscam#5, Replikanti/interviewscam#8 and Replikanti/interviewscam#13). The lock call on each placeholder returned no error, but the lock state cannot be read back while issues are off, so "locked" is unverified.

**Why tree equality is the proof:** two commits with the same tree hash have byte-identical content in every file, so the import changed no file. It also keeps the Worker pin `INTAKE_WORKER_SHA256`, a content hash, unchanged, so the deployed Worker needs no redeploy.

**The audit.** An all-refs audit of the public repo mirror-clones it (`refs/pull/*` included), runs the public scrub over every unique blob, every commit message and every author and committer line, scans for local machine paths, counts commits whose author or committer address is not a noreply one, and counts open secret-scanning alerts. It prints counts only, never a matched term. It passes with 0 in every count, and it runs again at the closure of Replikanti/interviewscam#38.

**Provenance in the older ADRs.** The commit SHAs and run IDs cited in ADR-0001 to ADR-0006 and in code comments resolve in the archive, and the commits up to `6af2f3d` also in the private repo. Both are private, so for a public reader the figures written in the ADRs are the record. They stay as written: they are historical provenance, and rewriting them would change what each ADR says it measured.

**Rejected:** a force push of a fresh root (above); deleting the old repo (it loses the PR conversations and the cited runs); keeping the old history public (it carried non-noreply identities, Consequences).

### 3. Intake: code public, data private

The intake code is public: `worker/intake.js`, `tools/intake.py`, `tests/worker/` and [ADR-0006](0006-intake-form.md). The intake data is private: the mailbox, the private repo's issues, drafts (unmerged records PRs) and removals (`retired_slugs`). This amends Replikanti/interviewscam#38's wording "intake stays private".

**Why:** the code holds no submission, address, account ID or token (ADR-0006 part 10; the deploy tool prompts for them and writes none), and the public checks test it on every change for free. Publishing it changes nothing a reporter relies on: D5's protection is the mailbox and the absence of any public intake issue, not the secrecy of the form's code.

**Rejected:** moving the intake code to the private repo: its tests would run on metered minutes, and the public site's forms post to that Worker anyway, so its behaviour is observable.

### 4. Public-tree guard and workflow hardening (PR B)

`sitecheck guard` on the public repo fails when a record, draft, intake or removal entry enters it. Every path under `tests/fixtures/` is exempt. Names and keys are folded before comparison (NFKC, `INVISIBLE` stripped, casefold). Findings cite "D4, ADR-0007 part 4".

- **PT1, content subdirectory.** Any directory or symlink directly in `content/` fails, read from the disk as Hugo reads it, plus git's listing, so an ignored local draft fails too. Why structural: it covers the two record sections, page bundles, case variants and look-alike or zero-width names without a list of names to evade.
- **PT2a, front-matter document outside `content/*.md`.** A file whose first line, after an optional BOM, is `+++` or `---`, or which starts with a JSON object followed by more text, fails. Why: it is the shape of a record under any name; pure JSON files and `{{` templates pass.
- **PT2b, record keys in a static page.** In `content/*.md` the front matter must be TOML, and no top-level or `[params]` key may be one of the required record keys of the record schemas, read at run time. A TOML parse error or an unreadable schema fails closed. Why: a record pasted into a static page would otherwise pass PT1.
- **PT3, removal entry.** `schema/record-policy.json` holds exactly `retired_slugs: []`, and no other file is named `record-policy.json`. Why: a public retired slug names a removed record.
- **PT4, intake material.** Mail files by suffix (`.eml`, `.emlx`, `.mbox`, `.mbx`, `.msg`, any case) fail, and so does a raster image recognised by the magic bytes of `INTAKE_IMAGE_TYPES` (PNG, JPEG, GIF87a, GIF89a, WebP), whatever its name, outside `assets/` and `static/`. Why these members: they are the forms raw evidence arrives in (the form's upload types and saved mail). Images in `assets/` and `static/` are content-review surfaces already.

Workflow hardening, one function for every `.github/workflows/*` file of either repo; a form it cannot read fails closed. Findings cite "ADR-0007 part 4".

- **WH1, trigger allowlist.** The keys of the top-level `on:` must be exactly `pull_request`, `push`, `schedule` or `workflow_dispatch`. Rejected members, with their reason: `pull_request_target` runs in the base repo with a write-capable token and secrets, so a checkout of the PR head runs fork code with them; `issue_comment`, `pull_request_review`, `pull_request_review_comment` and `discussion_comment` can be fired by an outsider and run on the default branch with the repo's token; `workflow_call` and `repository_dispatch` take input from outside the repo's own events; every case variant or look-alike of an allowed name fails because the comparison is exact.
- **WH2, checkout leaves no credential.** Every `actions/checkout` step has `persist-credentials: false`. Why: otherwise the job token stays in `.git/config` for every later step to read.
- **WH3, no credential input on checkout:** no `token:` or `ssh-key:`.
- **WH4, no `secrets` reference** anywhere in a workflow, comments included. Why: no workflow in either repo needs one; the private pin call uses `github.token`.

**Rejected:** relying on the repo settings alone (read-only default permissions, fork-PR approval): a setting can be changed without a PR, while a guard rule changes only through a reviewed `tools/` change.

### 5. Records mode and the pin rule (PR C)

`bash tools/check.sh --records <dir>` runs, from a public checkout, the pin rule first, then the guard on the public tree, the records-repo rules, the production build on `<dir>`'s records with the public static pages, and every content check on it (the mapping table). The machinery steps print `NOT RUN (records mode)`, and the last line never uses the public all-pass wording.

**A valid pin** is a commit that (a) has a completed, successful `check` run from app 15368 (the GitHub Actions app), the latest such run by `id`, and (b) is on public `main` by the compare API (`ahead` or `identical`, `behind_by` 0).

**Why both:** a fork PR's head commit can carry a green `check` in the base repo, so (a) alone could pin fork code nobody reviewed; (b) alone could pin a commit whose checks failed.

**The records repo's layout is closed:** its top level, `content/`, `schema/` and `.github/` may hold only the members of part 1, and every `actions/checkout` of the public repo names `Replikanti/interviewscam-site` in exactly that spelling and a `ref:` of 40 lowercase hex characters equal to the pin. Why: a records repo that could ship a template, a schema or config would change the machinery without a public review.

**The records workflows are the canonical templates, byte for byte** (PR E). Each name of `RECORDS_WORKFLOWS` (`ci.yml`, `lighthouse.yml`, `links-external.yml`) must be in git's listing of the records repo, and its bytes must equal the template of the same name in `RECORDS_TEMPLATE_DIR` (`tests/fixtures/records-repo/pass-shapes/.github/workflows/`) of the public checkout at the pin, with the pin written where the template holds the fixture pin `RECORDS_FIXTURE_PIN`. The pin goes into the template, never out of the private file. A missing workflow fails; a template that is missing, unreadable or not its pinned digest fails closed; a difference is one finding per file, at its first differing line, and prints no byte of the file. A workflow outside the set fails the layout rule, so a removed workflow must be absent, not merely unchecked. The templates are pinned by SHA-256 in `tools/sitecheck.py` (`RECORDS_WORKFLOW_SHA256`, held by the guard), so any template edit is a `tools/` change with the safety-net review. The existing records rules stay and keep their precise messages.

- **Why:** the records rules hold each workflow's shape but not its triggers, schedule, timeout values or comments. The review of Replikanti/interviewscam#45 showed a `pull_request` trigger in `lighthouse.yml`, a 5-minute cron and `timeout-minutes: 360` each passing at `b174797`. A byte compare closes the whole class without listing its members, CR, BOM and look-alike characters included, and a deleted workflow fails too.
- **Rejected:** more rules for triggers, cron, timeouts and comments (that class has no end; the #45 review found three members of it in one round); a semantic YAML compare (the standard library has no YAML parser, and a normaliser is one more thing to fool, while a byte compare involves no parser); moving the templates under `tools/` (the guard's tool-reference rule, ADR-0003 part 2, refuses any `tools/` file outside `tools/lighthouse.sh` that references that script, and the `lighthouse.yml` template does; every runner path would change too, only to get the review trigger the hash pin already gives).
- **What stays open:** a private PR's own `check` runs that PR's own `ci.yml`, so an edit there can drop the step that judges it, and a PR that moves every `ref:` back to a pin older than PR E runs code with no identity rule. No check inside the pinned code can see either. Both are a review rule of the private repo: a private PR changes `.github/` only as a forward pin bump, whose QA checks that the compare of the old pin with the new one gives `ahead` and that the PR's own `check` log reads `3 workflows (3 identical to the templates)` and `RECORDS PASS`.

**How a pin moves:** one private PR edits every `ref:`. Bumps happen at most once a day, batching that day's public merges, plus on demand when a records PR needs new machinery. A machinery change reaches production only through a pin bump.

**Rejected:** pinning a branch or a tag (both move without a private PR); no pin, checking out public `main` (a public merge would change production with no private change and no record of which machinery built which deploy).

### 6. Private CI budget

The private minutes are a metered budget of 3,000 included minutes a month, and paid minutes are ruled out. At the closing read below, the operator sets the org's Actions budget to $0 with usage stopped at the limit. Until then the budget is $15 with usage stopped at that amount (billing API, 2026-11-16), so an overrun first bills up to $15 of paid minutes. From the $0 setting on, an overrun stops every private run, a D7 removal included, until the month turns. Every later private workflow change states its minutes per run and per month (Numbers). The private jobs carry timeouts of 10 minutes (`check`, `links-external`, lighthouse `build`) and 18 minutes (`lighthouse`), derived in Numbers, so a hung job costs at most that, not the 60 minutes of the public jobs.

**Closure of Replikanti/interviewscam#38 (STOP 1 decision 3):** after the private pipeline's first runs, the operator reads the 2026-11 private minutes in the billing web UI and records them on Replikanti/interviewscam#38, sets the Actions budget to $0 with usage stopped at the limit and records that setting, and writes out the fit of the remaining November runs. Until 2026-12-01 a pin bump or records PR merges only while the remaining minutes cover its cost; that gate counts each records-mode job at 3 minutes, the plan's 2 plus a start stall (Numbers, "Chrome start stall"). Why no month-end wait: every step before PR D runs only on public runners, and the jobs API already shows the headroom (Numbers, "November headroom").

**The private job set (PR E).** Every check still runs; none runs twice on the same tree, and nothing records-mode runs on a push to `main`.

1. `deploy.yml` leaves the records set until M6. Until Pages goes on, its job was one more run of the same step plus an upload nothing reads: in run 44172301112 the step took 49 s and the upload 1 s. M6 (Replikanti/interviewscam#7) adds the deploy workflow, its artifact and its deploy job together, in one reviewed change that states its cost (SPEC §11, milestone 6). M6 also re-decides the cadence of the records-mode Lighthouse (item 3), because from M6 every merge deploys: weekly runs leave a page below a threshold public for up to a week, and a dispatch before every deploy costs about 12 paid minutes a merge (Numbers, "Private records-mode Lighthouse").
2. `ci.yml` runs on `pull_request` only. Branch protection is strict and squash-only, so the branch of a PR holds the tip of `main` before it merges, and the tree merged to `main` is the tree of the PR's last green `check`. A push run would check that tree a second time.
3. `lighthouse.yml` runs weekly (Mondays 07:47 UTC) and on dispatch, not on a push to `main` (operator decision, 2026-11-18). Why: Pages is off until M6, so a push to `main` publishes nothing; record pages are not audited (`lighthouse.sh --records`), so of the audited pages only the lists, the A to Z index, the home page and the section pages depend on the real records; and the records grow one PR at a time, so a breach of a Lighthouse threshold builds up gradually, and a weekly run finds it within a week. The operator dispatches it before a deploy. Its job `build` also re-checks the records of `main` weekly. The slot is 90 minutes after `links-external` (06:17, at most 10 minutes), so the two never run at once. This deviates from Replikanti/interviewscam#38's line that Lighthouse runs on every records change.
4. `lighthouse.yml` has no concurrency group. Without a push trigger there is nothing for a group to collapse, and with `cancel-in-progress: true` a dispatch would cancel the weekly run and leave that week without a records-mode Lighthouse and `build`.
5. `links-external.yml` stays weekly. Its one run (44173808196) took 52 s, 1 billed minute, with 1.3 s of online links and no record sources yet. On a push a third-party outage would turn a check red (ADR-0002 part 7), and the weekly run also catches link rot in a week with no merge.

Jobs and billed minutes per event, planned at 2 per records-mode job and 10 per `lighthouse` (Numbers); measured at per-job rounding on 2026-11-17, with the "after" figures inferred by dropping the jobs the new set does not run:

| Event | Before PR E | Plan | After PR E and the bump | Plan | Measured equivalent |
|---|---|---|---|---|---|
| Push to a records PR | `check` | 2 | `check` | 2 | 1 to 2 (40 to 66 s) |
| Push to a pin bump PR | `check`, `pages-artifact` | 4 | `check` | 2 | 1 to 2 |
| Push to `main` (every merge) | `check`, `pages-artifact`, `build`, `lighthouse` | 16 | none | 0 | 0, against 11 before |
| Monday `lighthouse.yml` run or its dispatch | (push and dispatch only) | 12 | `build`, `lighthouse` | 12 | 9 (49 s + 447 s) |
| Monday `links-external` run or its dispatch | `links-external` | 3 | `links-external` | 3 | 1 (52 s) |

**Why every check still runs:** every records-mode job runs the same step, `bash site/tools/check.sh --records records` (`RECORDS_JOB_STEPS` pins it in each job), and `tools/check.sh` and `tools/sitecheck.py` read no `GITHUB_JOB`, `GITHUB_WORKFLOW`, `GITHUB_EVENT_NAME` or `GITHUB_REF` (of the runner's variables `check.sh` reads only `GITHUB_ACTIONS`, which is `true` in every job), so which job runs the step does not change what it checks. After PR E, every step of `check.sh --records` (fetch-tools, the pin rule, the guard on the pinned tree, the records-repo layout, workflow and identity rules, the records assembly, records, the production build, site, render with the fixture-leak check, links offline, reflow and html on the production tree) runs in `check` on every push to a PR, which is the tree that merges, and in `build` and `links-external` on `main` weekly and on dispatch; the external links run in `links-external`, and Lighthouse in `lighthouse` weekly and on dispatch. What goes: the second and third run of the same step on the merged tree (`check` and `pages-artifact` on the push to `main`), a Pages upload with no reader, and the Lighthouse run per merge, which now runs weekly and before a deploy (item 3).

**Rejected:**

- *The records check and Lighthouse on every push to `main` (the job set of the approved plan addendum, `build` and `lighthouse` on each merge):* 12 minutes a merge, so 24 instead of 12 for a records PR of 6 pushes and 14 instead of 2 for a one-push bump, and 103 records PRs a month ((3,000 − 61 other repos − 14 `links-external` − 31 × 14 bumps) / 24 = 2,491 / 24 = 103.8) instead of 234 (Numbers, "Capacity"). The records check on the merged tree repeats the PR's last green `check` (item 2), and the Lighthouse run per merge measures pages nobody can see before M6 (item 3). Operator decision, 2026-11-18.
- *Lighthouse folded into the `check` job, one job on one build:* per-job rounding buys nothing here. Measured: `build` 49 s and `lighthouse` 447 s bill 1 + 8 = 9; one job of about 489 s (inferred: the 7 s of the `lighthouse` job outside `lighthouse.sh` drop out) also bills 9. Planned: T(23) = 119.7 s and the `lighthouse` job at 517.2 s bill 2 + 9 = 11; one job of 629.9 s also bills 11. It would also run Lighthouse on every PR push, and it breaks D3 (ADR-0003 part 2): the registry code would run in a job that holds the job token, the `GH_TOKEN` env and both checkouts, the records source included. The guard refuses a checkout or a token in the job that runs `lighthouse.sh`.
- *Lighthouse as a second job of `ci.yml`, after `check`:* `ci.yml` runs on every PR push, and a records job has no `if:` (the closed key sets leave it out, because a skipped job reports success). Lighthouse would then run on every PR push: 10 more per push, 60 more on a records PR of 6 pushes.
- *The Pages upload folded into `check`:* it would upload on every PR push (no `if:`), and M6's deploy job, with `pages: write` and `id-token: write`, would then sit in the workflow of the required check, which runs on PRs. `lighthouse.yml` may never build or name the Pages artifact (ADR-0003 part 2), so `build` cannot take the upload either.
- *`deploy.yml` kept until M6, on push only:* it adds 2 minutes to every merge, which now costs 0, for an artifact nothing reads.
- *Lighthouse daily:* about 30 runs a month at 12 is 360 minutes, against 53 for the weekly run, for pages that change only when a records PR merges and that nobody sees before M6.

The timeouts stay: 10 minutes for `check`, `links-external` and lighthouse `build`, 18 for `lighthouse` (Numbers).

**Rejected:** a smaller timeout than the derived one (a slow but healthy run is cancelled and retried, which costs more); waiting for the month end to close Replikanti/interviewscam#38 (it holds the issue open for two weeks, while the read on the day already shows the minutes spent and the November merge rule above covers the rest of the month).

### 7. SPEC location: public only

`docs/SPEC.md` stays in the public repo, and the private repo's `CLAUDE.md` links to it.

**Why:** it governs the machinery, and `tools/` and the ADRs cite its sections. It contains nothing private: it passes the public scrub, and the operator's name in it is D1. A published moderation policy (D1, D7) is a trust feature.

**Rejected:** a private copy (it would drift from the code it governs); a split SPEC (the D-rules bind records and checks together).

## Numbers

| Number | Value | Derivation, and what breaks at another value |
|---|---|---|
| Included private minutes | 3,000 a month | GitHub Team, the org's plan. The whole budget of part 6 rests on it. |
| Billing read of 2026-11-10 | 2,715 used, 2,706 by this repo, about 285 left | The operator's read of the billing usage API (Context). 3,000 − 2,715 = 285. |
| November headroom | about 256 on 2026-11-18 | 2,715 at the 2026-11-10 read, plus 29 that the jobs API shows since then (18 for PR D, 11 for two other repos), and no private job between 2026-11-17 20:52 UTC and the 2026-11-18 read: 3,000 − 2,744 = 256. If the 2026-11-10 read did not yet include the last job from before the split (a 568 s `lighthouse` job that started 2026-11-10 13:00 UTC), it is 246. Inferred from the jobs API, not read from billing; the closing read of part 6 replaces it. |
| Billing rounding | each job rounded up to a whole minute | The rebuild with per-job rounding gives 2,700 against 2,706 billed (Context), so a job of 60.0 s costs 1 minute and one of 60.1 s costs 2. Every per-run cost below uses it. PR D's jobs of 66 s and 63 s are 2 minutes each in the rebuild; the closing read checks the billed 2026-11-17 figure for this repo against the rebuilt 18. |
| Records-mode job T(P) | T(P) = 62.2 s + 2.5 s × P with no start stall; 2 billed minutes up to 9 records | F + L + r × P. **F**, the job minus its reflow step, is at most 35.3 s (23.6 to 35.3 over the 8 jobs of Context: setup and checkouts, pin 0.9 to 1.3 s, fetch-tools 7.4 to 16.7 s, the other steps 2.1 to 3.3 s, html 2.2 to 3.9 s). **L**, Chrome's first answer in the job, is at most 26.9 s (0.70 to 26.87 s over 40 first launches, 2026-11-16 and 17; a job's later launches take 0.14 to 0.24 s, so L is paid once). **r**, reflow per page plus html, is 2.5 s (the highest fixture-page rate, 2.39 s, record pages among them, plus html at 0.09 s a page, which is 3.4 s / 40 pages). **P** is 12 today, and 14 + R with R records, because the two section pages appear with the first record. Values: T(12) = 92.2 s, 2 minutes (measured 40 to 66 s). At M5 (R = 4, P = 18), 107.2 s, 2 minutes. 2 minutes up to P = 23 (R = 9, 119.7 s), 3 up to P = 47 (R = 33, 179.7 s), 4 up to P = 71 (R = 57). At R = 100 (P = 114), 347.2 s, 6 minutes. Why the first derivation's 1-minute line broke: it had no L term, and at P = 12 F + r × P alone, the job minus Chrome's first answer (Job s − first answer s in the Context table, all 8 jobs), measured 39.0 to 54.6 s, so a first answer over 5.4 to 21.0 s pushed the job past 60 s, and 16 of 40 took over 10 s. With the medians (F 30.2 s, L 8.2 s, 1.7 s a page), a typical job is 58.8 s at P = 12 and 62.2 s at P = 14. What breaks: a measured records-mode job above T(P) means a term grew, for example a new runner image, so F, L and r are measured again from that job's log. Above each bucket a job costs one more minute. |
| Chrome start stall | +1 minute on about 1 job in 10; the worst case is 312.8 s at P = 23 | On image 20261101, ADR-0003 counted 6 of 63 first launches cut at 30 s, the longest stall 70.3 s. Today's image had 0 of 40 above 30 s, which by the rule of three bounds the rate at 7.5 % (95 % confidence). With a 70.3 s stall, T = 105.6 s + 2.5 s × P, which is 3 minutes from P = 12 to P = 29. Worst case: F + 2 × 75 s (`REFLOW_LAUNCH_ATTEMPTS` × `REFLOW_LAUNCH_TIMEOUT`) + 70 s (pin worst case) + 2.5 s × P, which is 312.8 s at P = 23, 6 billed minutes and inside the 600 s cap. The cost rows plan at 2 minutes. The November gate (part 6) counts 3. If stalls return at the earlier image's rate, the cost rows are about 5 % low: 0.1 expected minute (1 minute on 1 job in 10) on a records-mode job planned at 2 is 0.1 / 2 = 5 %, so 0.6 on a 12-minute records PR (6 such jobs) and 0.1 on a 2-minute bump (1 job). |
| Private `lighthouse` job | 447 s measured at Q = 12; budget 10 billed minutes | Run 44172301083: 7 s outside `lighthouse.sh` (set-up 1 s, download 2 s), setup 16.8 s, 36 runs at a mean of 11.7 s. Formula: 25.8 s + 3 × Q × 11.7 s. Q = 12 gives 447.0 s (8 minutes), which matches the measurement. Q = 14 (from M5 on, with `/reports/` and `/campaigns/`) gives 517.2 s, 9 minutes. The budget of 10 keeps the one minute of margin of the first derivation; a mean above 12.24 s a run at Q = 14 bills 10. Record pages are not audited (`lighthouse.sh --records`), so Q stays 14 whatever the records count. |
| Jobs per event | a push to a PR: `check`, 2; a push to `main`: none, 0; a `lighthouse.yml` run: `build` 2 + `lighthouse` 10 = 12; a `links-external` run: 3 | Part 6: `ci.yml` runs on `pull_request` only, `lighthouse.yml` and `links-external.yml` weekly and on dispatch, and `deploy.yml` is gone until M6. Before PR E, a push to a PR that changed `deploy.yml` cost 4 and a push to `main` 16. Measured at per-job rounding on 2026-11-17, the merge push billed 11 (`check` 40 s, `pages-artifact` 58 s and `build` 49 s at 1 each, `lighthouse` 447 s at 8); a `lighthouse.yml` run of the same jobs bills 9 (`build` 1 + `lighthouse` 8). |
| Cost per merged records PR | 2 × p | p PR runs of `check` at 2; the merge costs nothing. That is 12 at p = 6 (the private median) and 42 at p = 21 (the maximum). Up to 33 records it is 3 × p. Before PR E it was 2 × p + 16. |
| Pin bump | 2 minutes for one push, + 2 for each further push; planned at 62 a month | After PR E no private workflow but `ci.yml` has a `pull_request` trigger, so every push to a bump PR runs `check` alone, at 2, and the merge costs nothing. Planning figure: one one-push bump a day, the daily batch of part 5, 31 × 2 = 62. It is not a ceiling: an on-demand bump (part 5) or a further push adds 2 each, and comes out of the capacity like a sixth of a median records PR. Check against PR D (two pushes): under this job set its measured jobs would bill 2 + 1 (`check` 66 s and 50 s) = 3 (inferred, dropping the jobs the set no longer runs), against 2 × 2 = 4 planned. |
| Private `links-external` | budget 3 minutes a run, 14 a month | Run 44173808196 took 52 s (1 minute), with 1.3 s of online links and no record sources. The budget is the records-mode job's 2 plus 1 for checking record sources online, not measured until records exist. 4.35 Mondays × 3 = 13.05, rounded up to 14. Weekly, not per push: a third-party outage must not turn a records check red (ADR-0002 part 7). |
| Private records-mode Lighthouse | 12 minutes a run, 53 a month; each dispatch 12 more | Weekly on Mondays and on dispatch (part 6). A run is `build` (2, T(P)) plus `lighthouse` (10, the row above); measured 9 on 2026-11-17 (`build` 49 s, `lighthouse` 447 s). 4.35 Mondays × 12 = 52.2, rounded up to 53. A dispatch before a deploy costs 12 more, one median records PR's worth. Daily would be about 360 a month. |
| Other private repos | 61 a month | From the jobs API on 2026-11-17, each job rounded up to a whole minute, at each repo's rate since it started running. A repo created 2026-11-12 billed 10 minutes in the 6 days to 2026-11-17: 10 / 6 × 30 = 50. A repo with one weekly job of at most 2 minutes: × 4.35 = 8.7, so 9. A repo that billed 2 minutes in the 48 days since 2026-10-01: 2 × 30 / 48 = 1.25, so 2. Total 61. A higher rate lowers the capacity by one median records PR per 12 minutes and shrinks the November remainder (part 6); the closing read uses that day's rates. |
| Capacity | 234 records PRs a month at the median push count, 66 at the maximum (up to 9 records) | 3,000 − 61 other repos − 14 `links-external` − 53 weekly Lighthouse − 62 bumps (the planning figure of the row "Pin bump") = 2,810. 2,810 / 12 = 234.2 and 2,810 / 42 = 66.9, rounded down, with that bump figure held back. With the stall term (0.1 expected minute on each of the 6 records-mode jobs of a p = 6 PR), 2,810 / 12.6 = 223.0, so 223, which is 4.7 % below 234. Each Lighthouse dispatch takes 12, one median records PR. An M5-sized month (4 records PRs, 10 one-push bumps): 4 × 12 + 10 × 2 + 14 + 53 + 61 = 196 minutes, 6.5 %. |
| Private timeout of `check`, `links-external`, lighthouse `build` | 10 minutes (unchanged) | B is T(23) = 119.7 s, the end of the 2-minute range, rounded up to the next 5-minute step: 300 s. Cap = max(2 × B = 600 s, for the spread of runner speed; B + 2 × 75 s + 70 s = 520 s, for two Chrome launch stalls at `REFLOW_LAUNCH_TIMEOUT` (ADR-0003 part 6) plus the worst-case pin requests) = 600 s. The measured jobs (40 to 66 s) use 7 to 11 % of it. The cap holds while T(P) ≤ 300 s, which is P ≤ 95 (R ≤ 81). Re-checked for the download retries of ADR-0002 part 8 (Replikanti/interviewscam#41): a third term, B plus the worst case of the three downloads (< 294 s), so 300 + 294 = 594 s ≤ 600 s. With the pin requests of the same GitHub incident (one cause slows `api.github.com` and the release downloads together) it is B + 70 + 294 = 664 s > 600 s, so under B the cap does not hold that pair; the job's own time bounds it instead, T(P) + 70 + 294 ≤ 600 s while T(P) ≤ 236 s, which is P ≤ 69 (R ≤ 55), tighter than the P ≤ 95 above (derivation, and why the schedule is not cut to fit: ADR-0002 Numbers, caps row). Cap and templates unchanged. Lower: a slow but healthy run is cancelled. Higher: a hung job costs more of the metered budget; at 10 it costs at most 10 billed minutes, not the public 60. |
| Private timeout of `lighthouse` | 18 minutes (unchanged) | ADR-0004's method (factor × (T_setup + pages × 3 × T_run)), with this job's own inputs: factor 2 (the measured spread of green `lighthouse` runs, 1.10, rounds up to the smallest whole factor above it), T_setup 36.6 s and T_run 11.8 s, the largest measured on the public job (ADR-0006 Numbers, "Lighthouse page count 20"), and 14 pages: 2 × (36.6 + 42 × 11.8) = 1,064.4 s, rounded up to 18 minutes. Lower: a slow normal run is cancelled. Higher: a hung run costs more minutes. The private run's inputs stay inside the derivation's maxima: setup 16.8 s against 36.6 s, mean 11.7 s against 11.8 s. |
| Pin requests | 20 s timeout per request, 3 tries 5 s apart, worst case 70 s | 20 s is 24 × the slowest measured call (0.83 s). Retries only on connection errors and 5xx: a 4xx (a 404, a rate limit) does not clear in seconds. 3 × 20 + 2 × 5 = 70 s, inside the 600 s cap. Lower: a slow API answer fails a records PR. Higher: a dead API holds the job longer. |
| `app_id` | 15368 | The GitHub Actions app, which reports the `check` job. Required in both repos' protection and in the pin rule; another app id would accept a status any other app can post. |
| Placeholders | 9 | One per old PR number, #1 to #9, so no new PR can take one of those numbers; an old link answers 404 while issues are off (part 2). Fewer: an old link could land on a new, unrelated PR. |
| Interaction limit | six months, until 2027-05-16 | GitHub's longest setting; it must be renewed then, or outsiders can open PRs and comment. |
| Log retention of the archive | 90 days | Deviation from the plan's 400 days: the organization caps it at 90 (the API answered 409 Conflict), and the operator chose not to raise the org-wide limit (2026-11-16). The step logs of the 28 runs the older ADRs cite (2026-11-10 to 2026-11-14) therefore expire about 2027-02-08 to 2027-02-12, and that of run 43774538919 about 2027-02-13. Their job timings (run, workflow, job, start, end, conclusion) were saved on Replikanti/interviewscam#38 before the rename, and the figures each ADR took from them are written in that ADR. |

## Consequences

- Two repos stay in step through pin bumps. A machinery fix reaches the records only after a bump, and every bump costs at least 2 minutes (one `check` run); the cadence (part 5) is written in both repos' `CLAUDE.md`.
- The private minutes are a metered budget: every private workflow change states its cost per run and per month, and the cost rows follow T(P): 2 minutes a job up to 9 records, 3 up to 33, and a measured job above T(P) triggers a new measurement.
- No records-mode job runs on a push to `main`. The records verdict of `main` is the merged PR's last green `check` (strict, squash-only, part 6), and the weekly `build` of `lighthouse.yml` re-checks it. A red `build` is a records failure; a red `lighthouse` after a green `build` is a Lighthouse result. Disabling `lighthouse.yml` would stop the weekly records check and Lighthouse, so it is never disabled.
- Lighthouse on the real records runs weekly and on dispatch, not on every records change (operator decision 2026-11-18, part 6): a threshold breach a records PR causes shows up within a week, and before M6 no visitor sees it.
- A private PR's own `ci.yml` and a pin rollback are held by review, not by a check (part 5, "What stays open").
- M6 adds the deploy workflow. Its Pages artifact build is a records-mode job on every push to `main` (2 minutes), and M6 states that cost and whether Lighthouse runs before each deploy.
- The pin rule depends on the GitHub API. An outage or a rate limit blocks records PRs; it counts as a cause outside the PR for the operator-only emergency removal of SPEC §9.
- [ADR-0004](0004-record-model.md) part 7's premise "the repo is private" no longer holds for the code repo, but its decision (document the feed on `/data-feed/`) stands, because the page reaches feed consumers who never read a repo.
- Old commit SHAs and run IDs resolve only in the private archive and the private repo (part 2), and their step logs expire after 90 days (Numbers).
- Before M6, the Lighthouse registry code in the private `lighthouse` job sees records that are merged but not yet published. They are approved for publication, and D3's isolation of that job is unchanged.
- The old public history was public for six days, and copies outside GitHub cannot be recalled. The all-refs audit of that history found 0 public-scrub hits, but 73 of its 105 commits (all refs, `refs/pull/*` included) carry a non-noreply author or committer identity; a scan of `main` alone had found 1 of 32. The new history has 0 of 1, and the audit at closure checks it again.
