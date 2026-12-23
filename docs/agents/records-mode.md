# Records mode: the private records repo checked by this repo

Read this before you change `check.sh --records`, `sitecheck records-repo` or `sitecheck pin`, the
workflow templates under `tests/fixtures/records-repo/`, or a `RECORDS_*` constant, and before you
bump the pin of the private repo.

## The run

**Records mode** ([ADR-0007](../adr/0007-repo-split.md) part 5, Replikanti/interviewscam#38 PR C).
The private records repo's workflows check out that repo as `records/` and this repo at the pinned
commit as `site/`, and run `bash site/tools/check.sh --records records`; locally, the same from a
worktree of this repo at the pin (`git worktree add --detach worktrees/pin-<sha12> <pin>` in the
records clone) on a records worktree.

`--records DIR` and `--external` each at most once, in either order (`parse_check_args`); DIR is
resolved with `cd -P` and refused when it is this checkout or lies inside it (this checkout inside
DIR is the local layout and allowed).

Steps, in order:

- `pin (green check on public main)` (`sitecheck pin --sha <HEAD>`, below; right after it
  `unset GH_TOKEN GITHUB_TOKEN`, so no later step holds the job token),
- fetch-tools, `guard (repo rules)` on this checkout unchanged,
- `records repo (layout, workflows)`
  (`sitecheck records-repo --root <this checkout> --dir DIR --sha <HEAD>`, below; when it fails,
  every later step that reads the records repo, assembly to links, prints
  `NOT RUN: the records repo step failed, ...` and is recorded `NOT RUN (records repo failed)`, and
  `.records-site/` and `public/` are removed, so nothing of the records repo is copied, built or
  checked),
- `records assembly` (removes `.records-site/` and `public/`, then copies the `FIXTURE_COPY` entries
  that exist and `content/*.md` of this checkout, the files of DIR's git listing under the record
  sections `content/reports/` and `content/campaigns/`, and `schema/*` of this checkout with
  `record-policy.json` replaced by DIR's when DIR's listing has one; a symlink or a non-regular file
  there fails, and so does any listed file in a record section that is not
  `content/<section>/<name>.md` (no dot file, no subdirectory; a Hugo content adapter
  `_content.gotmpl` would run template code), judged on the whole listing before the first copy),
- `records` on `.records-site/`, the build of `.records-site/` into `public/` (so the deploy and
  Lighthouse artifacts keep their path),
- `site` and `render` on `public/` (render with the fixture-leak check against `tests/fixtures`),
- reflow and the Nu Html Checker on `public/` only (CI only),
- lychee on `public/` (online with `--external`),
- and last `records cleanup (.records-site/ removed)` (`step_records_cleanup`, after every run, pass
  or fail: `.records-site/` holds the records repo's sources, the real `retired_slugs` among them,
  so no later step of the job, an artifact upload included, can find a copy; the build in `public/`
  stays).

The machinery steps (shellcheck, instruction files, worker, tokens, literals, the fixture build and
its site, render and links, selftest) print
`NOT RUN (records mode): machinery only, held by the pinned commit's green check`, and the last line
reads `RECORDS PASS on <sha12>: every content check ran and passed, in <s> s (the job timeout holds
up to 430 s)` (the seconds since `check.sh` started, for the reader; no run fails on them;
Replikanti/interviewscam#88), or outside CI
`RECORDS LOCAL PASS on <sha12>, HTML validation and reflow not run (CI only)`, never the public
all-pass wording.

A real run against the GitHub API needs a pin, a commit of `main` with a green `check`, so a PR head
fails the pin step by design; the self-test runs records mode against a stub API.

## `records-repo`: the checkouts and the layout

`records-repo --root <public checkout> --dir <records repo> --sha <pin>`
([ADR-0007](../adr/0007-repo-split.md) part 5, Replikanti/interviewscam#38 PR C; no network;
`--dir`, not `--records`, which `site` and `render` read as the site root):

- the public checkout is clean (`git status --porcelain --untracked-files=all` empty) and its `HEAD`
  is the pin;
- the records repo is the top of its git work tree and is read through git's listing (tracked plus
  untracked, not ignored), nothing in it a symlink (any path component) and every listed path a
  regular file;
- its layout is closed: the top level only `RECORDS_TOP` (`.git`, `.github`, `.gitignore`,
  `AGENTS.md`, `CLAUDE.md`, `README.md`, `content`, `schema`, compared exactly), those of
  `RECORDS_TOP_FILES` (`.gitignore`, `AGENTS.md`, `CLAUDE.md`, `README.md`) only as files, each
  admitted and none required, `content/` only the sections of `RECORD_SCHEMAS`, each holding only
  regular `*.md` files that are no dot files, no page directly in `content/`, `schema/` only
  `record-policy.json`, `.github/` only `workflows/` with the names of `RECORDS_WORKFLOWS`
  (`ci.yml`, `lighthouse.yml`, `links-external.yml`; `deploy.yml` left the set in PR E, so it fails
  here in any form).

At most `RECORDS_MAX` (16) records, reports and campaigns together, `_index.md` not counted
(Replikanti/interviewscam#88): the 15-minute timeout of the records-mode jobs is derived for that
many (ADR-0007 Numbers, "The private timeout"), so the 17th record needs a new decision there first;
rows `records-repo/count/*`, whose file form `@records` fills the repo to a number of records.

## `records-repo`: workflow identity

Workflow identity (PR E; `records_workflow_identity`, after the layout rule): each name of
`RECORDS_WORKFLOWS` must be in git's listing
(`missing; the records repo holds every canonical workflow`), and its bytes must equal the template
of that name in `RECORDS_TEMPLATE_DIR` of the public checkout with the pin written where the
template holds `RECORDS_FIXTURE_PIN` (substituted into the template, never removed from the private
file); a template that is missing, unreadable or not its `RECORDS_WORKFLOW_SHA256` digest fails
closed; a difference is one finding per file at its first differing line (1-based over
`splitlines(keepends=True)`; when one is a prefix of the other, the shorter's line count plus 1) and
prints no byte of the file.

So triggers, schedule, timeout values, comments, CR, BOM, tabs and look-alike characters are held,
which the shape rules below do not read.

## `records-repo`: the workflow rules

Its workflows get `guard_workflows` in records mode (the actions allowlisted by the public
checkout's `tools/pins.env`, every PR B hardening rule through `guard_workflow_hardening`, a run
step only `RECORDS_RUN_ALLOWED`, `env:` left to the records forms),

`guard_lighthouse_workflow` in records mode (outside the job that runs `tools/lighthouse.sh`, a
`repository: Replikanti/interviewscam-site` line and a plain `GH_TOKEN: ${{ github.token }}` line
right below a block `env:` pass its credential rule; every other credential form stays refused
file-wide. The `build` job reads the pin rule's API with its own job token, `contents: read`:
anonymous reads share 60 an hour per runner address, check.sh unsets the token right after the pin
step, and GitHub revokes it when `build` ends, before `lighthouse` starts),

and `records_workflow_rules`: top-level keys only `RECORDS_TOP_KEYS` (`name`, `on`, `permissions`,
`jobs`; no `concurrency` from PR E: `lighthouse.yml` runs weekly and on dispatch, and a dispatch
must never cancel the weekly run),

- job keys only `RECORDS_JOB_KEYS` (`runs-on`, `timeout-minutes`, `permissions`, `needs`, `steps`:
  no `if:` or `continue-on-error`, which report a skipped or failed `check` as success to a required
  check),
- step keys only `RECORDS_STEP_KEYS` (`name`, `uses`, `with`, `shell`, `env`, `run`),
- `runs-on` exactly `ubuntu-24.04`,
- `timeout-minutes` a plain whole number on every job (its value is held by the identity rule,
  ADR-0007 part 6),
- a run step `bash site/tools/check.sh --records records [--external]` and in the job `lighthouse`
  of `lighthouse.yml` only `bash tools/lighthouse.sh --records`,
- `env:` only as `GH_TOKEN: ${{ github.token }}` (plain, one key) on a check.sh step outside the job
  `lighthouse` (every other `env:` line, by `EXEC_KEYS`, fails),
- no other `${{ }}` expression anywhere (comments included; an expression in a `with:` input or a
  name could write the token or the `github` context where the run shows it),
- `ci.yml` with a job `check`, the jobs of each workflow exactly the canonical ones of
  `RECORDS_JOB_STEPS` (keyed `<workflow> <job>`), each with its canonical step kinds in that order
  (`ci.yml` `check`: checkout records, checkout site, check.sh; `lighthouse.yml` `build`: the same
  plus upload-artifact, `lighthouse`: download-artifact, lighthouse.sh; `links-external.yml`
  `links-external`: the checkouts and check.sh --external), so the required `check` cannot be a
  no-op and an artifact is uploaded only after check.sh,
- the `needs:` graph exactly `RECORDS_NEEDS` (only `lighthouse` needs `build`: a job whose needed
  job fails or is skipped is skipped, and branch protection takes a skipped required check as a
  pass),
- every `uses:` step other than a checkout with its `with:` exactly `RECORDS_WITH` of its kind
  (`upload-artifact` in `build`: `name: built-site`, `path: |` with exactly the lines `site/public`
  and `site/tools`, `if-no-files-found: error`, `retention-days: 1`; `download-artifact`:
  `name: built-site`; no input more or less, values bare or quoted, a literal block only as `|` with
  its lines compared as written, so a widened path such as a hidden `.records-site/` with
  `include-hidden-files: true` cannot reach the registry code of `lighthouse`),
- `permissions:` exactly `contents: read` at the top level of every workflow (`RECORDS_PERMISSIONS`)
  and job-level `permissions:` only in `lighthouse` of `lighthouse.yml`, exactly `{}`
  (`RECORDS_JOB_PERMISSIONS`; any other job-level block, a `contents: write` or `actions: write`
  included, fails),
- and in every job that runs check.sh exactly one checkout of the records repo (`with:` exactly
  `persist-credentials: false` and `path: records`) and one of the public repo (`with:` exactly
  `persist-credentials: false`, `repository: Replikanti/interviewscam-site` in that spelling, `ref:`
  40 lowercase hex characters, bare or quoted, equal to the pin, and `path: site`; input names
  compared exactly), and no checkout in any other job.

The reader is the workflow line reader of PR B (`yaml_line`, `workflow_jobs`), and every form it
cannot place fails closed. The summary line reads `records-repo checked: N files, R records, W
workflows (I identical to the templates), room for M more records, against the pin <sha12>`.

## `pin`

`pin --sha <sha>` (ADR-0007 part 5; network; the one step of `check.sh` besides fetch-tools and an
`--external` link run that reads it): `GET
/repos/Replikanti/interviewscam-site/commits/<sha>/check-runs?check_name=check&per_page=100` and
`GET /repos/Replikanti/interviewscam-site/compare/<sha>...heads/main` (`heads/main`, because a tag
named `main` would make the bare name ambiguous) on `https://api.github.com`.

The pin is valid when `total_count` equals the runs returned (one page only, fails closed past it),
the latest run by `id` among those named exactly `check` with `app.id` `ACTIONS_APP_ID` (15368, an
integer) and `head_sha` the pin is `completed`/`success`, and the compare `status` is `ahead` or
`identical` with `behind_by` 0 (both, because a fork PR's head can carry a green `check` in this
repo).

Requests: `PIN_TIMEOUT` 20 s each, `PIN_TRIES` 3, `PIN_RETRY_DELAY` 5 s apart, retried only on a
connection error or a 5xx (ADR-0007 Numbers, "Pin requests"); a 4xx and a redirect (never followed,
so the token never leaves the API host) fail at once; every failure is a finding (exit 1), never a
traceback; a malformed `--sha` or override is exit 2. `GH_TOKEN`, when set, goes only as the
`Authorization` header to the API host and is never printed.

`SITECHECK_GITHUB_API` (the self-test's stub) is accepted only as `http://127.0.0.1:<port>`. The
summary line reads `pin checked: <sha12>, check run <id>, compare with main <status>`.

## Self-test: the `records-repo` and `pin` rows

Records mode (Replikanti/interviewscam#38 PR C): `records-repo` fixtures (`records_repo_runner`,
`case`) are fake records repos, each run in its own git work tree (untracked; the rule reads git's
listing) against a throwaway public checkout holding `tools/pins.env` and the templates of
`RECORDS_TEMPLATE_DIR` with one commit, the fixture pin `0123456789abcdef0123456789abcdef01234567`
of its workflows set to that commit (`pass-empty`, `pass-records`, `pass-shapes`, the canonical
private workflows; a case without `.github/` gets the templates as its workflows, and every file is
read and written as bytes);

the `records-repo/<row>` lines run `tests/fixtures/records-repo/cases.tsv` (`table`, the real
`cmd_records_repo` in process), each row one edit of a copy of `pass-shapes` (`+` creates a file,
`*` deletes one, `=` replaces its whole content, `{U+XXXX}` writes a code point, `@symlink`, `@root`
dirty, head, `template-missing` or `template-edited` (a public checkout of its own), `@nested` a
subdirectory, `@dir` a directory with one member in place of a file; a find string absent or present
twice fails the row; an expect `ONLY <text>` requires exactly one finding, which holds the text):
one row per denied top-level member, per layout branch, per `ref:` form, per checkout input, per
input of each pinned `with:` (an extra path, `include-hidden-files`, another name, retention or
`if-no-files-found`, another block indicator, a deeper, blank or comment-like path line, a missing
`with:`), per workflow-level and job-level `permissions:` form, per run, env, job, step and
top-level form, and PR B's shared rules end to end (`wf/pull-request-target`,
`wf/persist-credentials-missing`, `wf/checkout-token-input`), plus the identity rows of PR E
(`identity/<row>`: the trigger, cron and timeout edits of the Replikanti/interviewscam#45 review,
the restored push trigger, every missing workflow, the first and last line, invisible and look-alike
bytes, the templates at the root; the `*-identity-only` rows prove that the records rules accept a
quoted or reordered form and that identity alone refuses it);

`wiring/records-repo-workflow-hardening-called`, `-workflow-rules-called`, `-lighthouse-called` and
`-identity-called` run `cmd_records_repo` with recorders in place of `guard_workflow_hardening`,
`records_workflow_rules`, `guard_lighthouse_workflow` and `records_workflow_identity`, and
`wiring/records-fixture-pin-matches` holds the runner's fixture pin to `RECORDS_FIXTURE_PIN`.

`pin` fixtures (`pin_runner`, one batch after the fixture loop, which skips the directory) hold a
stub API's answers (`check-runs.json`, `compare.json`, `status.txt` with the statuses per request or
`closed`, `requests.txt` with the request counts the stub must see), and the stub answers only the
two reads for the fixture pin; `pin-extra/<case>` refuse every `SITECHECK_GITHUB_API` but
`http://127.0.0.1:<port>`, prove a sentinel `GH_TOKEN` reaches the stub only as the `Authorization`
header and never the output, no header without a token, and the SHA form.

The pin fixtures run in one process with `PIN_RETRY_DELAY` patched to 0, and `pin-extra/numbers`
pins the real request numbers (20 s, 3 tries, 5 s), the app id and the API host.

## Self-test: `records-mode`

`records-mode/usage` runs `parse_check_args` on 21 flag forms; `wiring/records-token-unset` requires
the pin step first in `check_records_main` with `unset GH_TOKEN GITHUB_TOKEN` the next line;
`wiring/fixture-skip-records-site` requires `.records-site` in `FIXTURE_SKIP` and `/.records-site/`
in `.gitignore`; `lighthouse/records-pages` the page set of `sitecheck lighthouse-pages`;

and `records_mode_e2e` copies the working tree (git's listing) into a fresh git work tree with one
commit, links the real `.tools/cache`, starts a stub API that answers every pin green, and runs
`check.sh --records` outside CI on generated records repos (slugs and names no fixture uses):

- `records-mode/e2e-empty` (no `content/`, the three `pass-shapes` workflows at the pin:
  `records checked: 0`, `3 identical to the templates`, `RECORDS LOCAL PASS on <sha12>`),
- `records-mode/e2e` (one record and the three `pass-shapes` workflows at that pin,
  `3 identical to the templates`),
- `records-mode/no-records-copy` (after that passing run no `.records-site/`, the cleanup step PASS,
  no file under `public/` or `tools/`, the two upload paths, byte-equal to a file of the records
  repo, and no occurrence of the retired slug its policy holds, a random one per run),
- `records-mode/not-run-lines` (the ten machinery steps `NOT RUN (records mode)`, the ten content
  steps and the cleanup PASS),
- `records-mode/assembly` (`.records-site/` against its sources per input class, after the assembly
  step alone),
- `records-mode/fixture-leak` (a record with a fixture record's slug and name: render FAIL),
- `records-mode/policy-overlay` (the records repo's policy retires its own record: records FAIL on
  R4),
- `records-mode/cleanup-after-failure` (the same policy through the whole run: records FAIL after
  the assembly, the run exits non-zero, and the cleanup step still PASSes and leaves no
  `.records-site/`),
- `records-mode/assembly-only-sections` (a template, a static page, a schema and `hugo.toml` in the
  records repo never reach `.records-site/`),
- `records-mode/assembly-only-records <section>/<name>` (one case per branch and section:
  `_content.gotmpl` in both sections, `x.html`, `sub/x.md` and `.draft.md` fail the assembly before
  it copies a file)
- and `records-mode/records-repo-fail-closed` (a `_content.gotmpl` fails the records-repo step, the
  eight content steps print `NOT RUN (records repo failed)`, and no `.records-site/` or `public/`, a
  stale one included, is left);

`fixture-leak`, `policy-overlay` and the assembly cases run only the steps they need (`e2e_steps`),
the others the whole of `check.sh --records`.
