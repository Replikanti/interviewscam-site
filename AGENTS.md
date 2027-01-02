# AGENTS.md: interviewscam

Community registry of fake job-interview scams that target developers, built as a static Hugo site
for interviewscam.com. This repo, `Replikanti/interviewscam-site`, is public and holds the code; the
records live in the private `Replikanti/interviewscam` (below). Both the repo and the site are
public, so everything here is public content.

## Source of truth

- [docs/SPEC.md](docs/SPEC.md) is the source of truth. Anything not written there is not agreed. A
  scope change is a PR that edits the SPEC.
- A change to a SPEC §4 decision (D1 to D11) also adds an ADR in [docs/adr/](docs/adr/README.md).
  Every ADR decision states why and which alternatives lost, and every number states where it comes
  from and what breaks at another value. A number copied from another ADR needs its own reason.

## Invariants

- **No npm (D3).** Never run `npm`, `npx` or `node` on a developer machine, not even for a quick
  Lighthouse run. No `package.json` or lockfile in the repo. The `[security]` and `[privacy]` keys
  in `hugo.toml` stay (ADR-0001 hardening keys). npm-only tools run only in CI jobs whose
  `GITHUB_TOKEN` has no permissions (`permissions: {}`), that see only the built site and the check
  scripts, never the repository source, and that do not build the deploy artifact. Today that is the
  job `lighthouse` in `lighthouse.yml`, running `tools/lighthouse.sh`, the only file that may name
  the tools ([ADR-0003](docs/adr/0003-browser-checks.md) part 2). That script refuses to run outside
  GitHub Actions or next to `.git` or `content/`. No workflow restores an Actions cache, and the
  deploy path never reads anything that job can write.
- **Neutral, artifact-based records (D6, D7, D10).** A record describes artifacts, not a verdict
  about a company. A company or person name is either "name abused" (used without their involvement)
  or "front" (listing what was checked). Labels state facts, for example "reported 3 times, evidence
  reviewed on 2026-11-10", never "verified scam". A recruiter persona name appears only with the
  label "name used by the campaign, possibly a stolen identity". Attribution only as the cited
  source states it.
- **Nothing live (D8).** Attacker URLs and domains are always defanged: `hxxp://` or `hxxps://`, and
  every dot in a hostname or IP as `[.]`, for example `hxxps://login[.]meeting[.]example/join`. This
  applies to records, page copy, issues, PR bodies and QA reports. In record text every dotted name
  is written defanged, vendor, tool, brand and file names included (`Dr[.]Web`, `Next[.]js`,
  `Setup[.]zip`), and the only live host is the site's own, `interviewscam.com`
  ([ADR-0004](docs/adr/0004-record-model.md) part 3). Prefer an undotted form where it reads
  naturally ("Doctor Web"). Record bodies carry no bare URLs, no Markdown links and no `<…>`
  autolinks; live links appear only in `params.sources[].url`, and a source host never equals, sits
  under or sits above a domain any record declares in `params.artifacts.domains` (R15). No malware
  binaries, only SHA-256 hashes linking to MalwareBazaar or VirusTotal; never download a sample to
  check a hash. Fixtures use only RFC 2606 reserved names (`.example`, `.test`, `.invalid`,
  `example.com`).
- **No third-party requests (D9).** No external scripts, stylesheets, fonts, analytics or cookies.
  The Content Security Policy is a meta tag right after `<meta charset>` (Pages cannot set headers),
  and its single source is `params.csp` in `hugo.toml`.
- **Pages stays off until M6 (Replikanti/interviewscam#7).** Pages is published from the private
  records repo (D4, ADR-0007 part 1), and on the Team plan a Pages site from a private repo is
  public as soon as it deploys. The records repo has no deploy workflow until M6, which adds it
  (ADR-0007 part 6); no workflow in either repo may deploy or enable Pages before M6, and this repo
  has no deploy workflow and never publishes Pages (D4).
- **No Worker deploy from CI** ([ADR-0006](docs/adr/0006-intake-form.md) part 10). Only the operator
  deploys, from their own machine, with `tools/intake.py` and a dashboard-made token valid to the
  next 00:00 UTC; no workflow holds a Cloudflare token. No Cloudflare token, account ID, zone ID or
  destination address enters the repo; the tool prompts for them and never writes them.
- **No raw evidence or personal data** in the repo, issues or PRs: no reporter identity, unredacted
  screenshots or mail headers. They stay in the operator's mailbox (D5, D7). Issues carry only
  defanged artifacts and an evidence summary.

## Two repos ([ADR-0007](docs/adr/0007-repo-split.md))

- **This repo (public):** the templates, assets, data, schemas, checks, workflows, the SPEC, the
  ADRs, the fixtures and the intake code. Its `content/` holds only the static pages
  (`content/*.md`). CI here runs every check on public runners.
- **`Replikanti/interviewscam` (private), the records repo.** From PR D of
  Replikanti/interviewscam#38 it holds only the records (`content/reports/`, `content/campaigns/`),
  the real `schema/record-policy.json`, three workflows (`ci.yml` on every PR push, `lighthouse.yml`
  and `links-external.yml` weekly and on dispatch, nothing on a push to `main`; the deploy workflow
  arrives with M6, ADR-0007 part 6) and its own `README.md` and agent instructions (`CLAUDE.md`;
  from PR C of Replikanti/interviewscam#96 `AGENTS.md`, with `CLAUDE.md` as the pointer to it), and
  it builds the site from this repo at a pinned commit (and deploys it from M6). Its issues hold
  intake triage, plans and the backlog ledger; refer to them here as `Replikanti/interviewscam#N`,
  because a bare `#N` points at this repo.
- **Records never enter this repo**, nor drafts, intake material or removal entries. Fixture records
  live only under `tests/fixtures/`. From PR B of Replikanti/interviewscam#38 the guard enforces it
  (the public-tree rules and the workflow hardening, ADR-0007 part 4).
- **Records mode** (PR C of Replikanti/interviewscam#38):
  `bash tools/check.sh --records <records checkout>` runs the pin rule, the guard, the records-repo
  rules and every content check on the real records, from a checkout of this repo at the pinned
  commit (ADR-0007 part 5; `docs/agents/records-mode.md`). The canonical set of the three private
  workflows is `tests/fixtures/records-repo/pass-shapes/.github/workflows/`, with the fixture pin
  `0123456789abcdef0123456789abcdef01234567` in every `ref:`; PR D and every pin bump copy it with
  the real pin, and from PR E the records-repo rules require the private workflows to be these
  templates byte for byte with the pin.
- **Pin bumps** (from PR D of Replikanti/interviewscam#38, when the private workflows and their
  `ref:` lines exist). A pin is a commit of this repo's `main` with a green `check` from the GitHub
  Actions app. One private PR moves every `ref:` of the private workflows, at most once a day for
  that day's merges, plus on demand when a records PR needs new machinery. A merge here reaches
  production only through a pin bump, and every private run costs metered minutes (ADR-0007 part 6).

## Local check

One entry point, and CI runs it verbatim:

```sh
bash tools/check.sh             # internal links offline
bash tools/check.sh --external  # links online, third-party sources included (the fixture build stays offline)
bash tools/selftest.sh          # the fixtures alone (check.sh runs it too)
bash tools/selftest.sh --only tokens,schema  # the named suites alone (mutation sweeps, ADR-0008 part 4)
bash <public checkout at the pin>/tools/check.sh --records <records checkout> [--external]
```

The prerequisites, the steps in order and what runs only in CI are in `docs/agents/local-check.md`.

For every agent session:

- Do not run the full `bash tools/check.sh`, or `selftest.sh` without `--only`, locally (operator
  decision, 2026-11-18, Replikanti/interviewscam#40). Run the suites your change touches; CI's
  `check` on the pushed head is the gate. `check.sh --records <records checkout>` is allowed and
  stays a local run before a push to the records repo, whose CI minutes are metered.
- Mutation sweeps run only on GitHub's runners. No sweep, and no part of one, runs locally
  ([ADR-0008](docs/adr/0008-mutation-sweeps.md) part 1; `docs/agents/mutation-sweeps.md`).
- Never merge a PR whose `lighthouse` run is red or pending, although it is not a required check
  ([ADR-0003](docs/adr/0003-browser-checks.md) part 4).

## Read before you work: `docs/agents/`

Each file holds the full rules of one area and is small enough to read whole. Read the files your
task touches before you edit anything.

| File | Holds | Read it when you |
|---|---|---|
| `docs/agents/local-check.md` | prerequisites, the steps of `check.sh`, fixture build, self-test, what all of `sitecheck` shares | run or change `tools/check.sh`, `selftest.sh`, `fetch-tools.sh` or `sitecheck.py`, or add a fixture or a top-level file |
| `docs/agents/record-rules.md` | `records`: the schema, R2, R4 to R20 | touch a record, a fixture record or `schema/` |
| `docs/agents/record-templates.md` | record templates, feed, labels, class hooks | touch `layouts/`, `data/labels.toml` or `/feed.json` |
| `docs/agents/site-html.md` | `site` (a) to (j), (m), (n): requests, CSP, scripts, head, skeleton | touch `baseof.html`, the CSP, a form target or a script |
| `docs/agents/site-css.md` | `site` (k), (l), (p): stylesheets, CSS and element states | touch `assets/css/` or `data/tokens.toml` |
| `docs/agents/link-preview.md` | `site` (o), `render` 21, the card files | touch `og:` or `twitter:` metas, the card or its fonts |
| `docs/agents/render-markup.md` | `render`: page reading, link forms, 17, 20 | touch a report page, a link or any new element or attribute |
| `docs/agents/render-records.md` | `render` 1 to 3, 5 to 8, 14 | touch titles, state, D7 label, artifacts, JSON-LD, Copy buttons |
| `docs/agents/render-names.md` | `render` 4, 9, 19, look-alikes | touch how a name is matched, labelled or hidden, or `tools/unicode/` |
| `docs/agents/name-selftest.md` | the suites `confusables`, `render-legacyref` | touch a row of these suites or a loader of `tools/unicode/` |
| `docs/agents/render-search-feed.md` | `render` 10 to 13, 15, 16, `reflow` (8), `search.js` | touch Home, `/a-z/`, the feed or the search |
| `docs/agents/intake.md` | the Worker, its deploy tool, `render` 18, `reflow` (10) | touch `worker/`, `tools/intake.py`, the forms or `INTAKE_*` |
| `docs/agents/guard.md` | `guard`: PT1 to PT4, WH1 to WH4, source pins, `hugo.toml` | touch a workflow, `tools/`, `hugo.toml` or a binary file |
| `docs/agents/literals.md` | `literals`: L1 to L7, T1, T2 | touch text, a Hugo function or a file under `assets/` or `static/` |
| `docs/agents/reflow.md` | `reflow` (1) to (7), (9), the Chrome launch | touch layout CSS or the skip link, or read a red reflow |
| `docs/agents/reflow-cells.md` | pinned regions, region cells, hit test, paint check | touch what can cover or move a pinned region |
| `docs/agents/records-mode.md` | `--records`, `records-repo`, `pin` | touch the private workflows' templates or bump the pin |
| `docs/agents/design.md` | `tokens`, colours, breakpoints, selectors, Copy button | add a colour, a CSS property or an icon |
| `docs/agents/load-bearing-names.md` | each name below and what reads it | rename or remove a job, page, id, class, flag, constant or file |
| `docs/agents/workflows-and-upgrades.md` | the workflows, the Lighthouse gate, upgrade recipes | touch a workflow or bump a pinned tool |
| `docs/agents/mutation-sweeps.md` | the sweep recipe, mutant files, `--only` | prove a check with mutants or add a self-test suite |

A page directly in `content/` has rules in several files: `guard.md` (PT2a, PT2b: its front matter),
`record-rules.md` (R11, R13: `_index.md`), `design.md` (Contact: `channel`, `checklist`,
`not_sent`), `intake.md` (rule 18 (e): the length of its URL) and `render-markup.md` (rule 20: the
elements it may hold).

Every file under `docs/` loads whole. `docs/SPEC.md` and ADR-0002 to ADR-0009 are split: the file at
the known path is the entry. It lists its parts and, under each, the sections, amendments and rows
of "Numbers" it holds. Read the entry first, then the part you need. A citation names a part or a
row, never a file.

## Load-bearing names

A rename of one of these breaks something that reads it by name, some of it outside this repo. The
list is short, not complete: read `docs/agents/load-bearing-names.md` before any rename.

- CI: the job `check`, the workflows `lighthouse.yml` and `mutation-sweep.yml` with their jobs,
  `tools/lighthouse.sh`, `LH_FIXTURE_PAGES`.
- Records: `x-defang`, `schema/record-policy.json`, `params.hide_name`, `params.labelled_artifacts`,
  `RECORD_SCHEMAS`, `tests/fixtures/records/pass-fixture-site/`.
- Site: `data/labels.toml`, `label.html`, `label-list.html`, `/feed.json` and its schema,
  `/data-feed/`, `/a-z/`, the search ids and classes, the skip-link style table.
- Intake: `worker/intake.js`, the intake URL, field names, result ids and bindings,
  `/report-a-scam/`, `/corrections/`, `/sent/`, `/not-sent/`, `params.intake`, the classes `send`,
  `intake` and `result`.
- Checks: the `FIXTURE_*` arrays, `public-fixtures/`, `.records-site/`, `--records`, `RECORDS_*`,
  `PUBLIC_REPO`, `ACTIONS_APP_ID`, the private checkout paths `site` and `records`, the
  `RECORDS PASS` lines, the self-test's suite names, `SELFTEST_STOP_AT_FIRST_FAIL`.
- Instructions: `AGENTS.md`, `CLAUDE.md`, `docs/agents/`; the paths and numbers of the files in
  `docs/adr/`, and the dot in a part's name.

## Where new instruction text goes

- A PR that changes a check changes its file in `docs/agents/` in the same PR.
- This file is loaded on every request, so it holds only what every task needs: at most 16,384
  bytes. A file in `docs/agents/` has at most 32,768; one that comes near it is split by rule
  family, and both parts get a row above. `CLAUDE.md` stays the one line `@AGENTS.md`. `check.sh`
  fails otherwise ([ADR-0002](docs/adr/0002-check-toolchain.md) part 9).
- Do not write an at-sign in front of a path outside backticks here: Claude Code loads that file
  into every request.
- New text for the SPEC or an ADR goes where [docs/adr/README.md](docs/adr/README.md) says ("Long
  documents"). `check.sh` fails on a file under `docs/` over 32,768 bytes and on a part its entry
  does not link ([ADR-0012](docs/adr/0012-document-files.md)).
- Reasons and numbers go into an ADR. The record of a finished issue goes into neither place; it
  stays in the issue and the PR.

## Content scrub

Before every commit, the staged diff (`git diff --cached`) must contain no client names and no paths
from a developer machine (home directories, worktree paths). Envelope SDLC sessions run the scrub
grep from their repo routing table. The pattern is not written here, because a file that spells out
the names would itself match the scrub.
