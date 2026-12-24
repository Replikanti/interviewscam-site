# ADR-0007: Repo split, a public code repo and a private records repo: Parts 2 to 5

A file of [ADR-0007](0007-repo-split.md), which lists all of them.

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
