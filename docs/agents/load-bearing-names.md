# Load-bearing names and what reads them

Read this before you rename or remove a job, a workflow, a file, a constant, a page, an id, a class,
a flag or a self-test suite. `AGENTS.md` has a short list of the names; this file says what reads
each one and what a rename changes with it. The class hooks that `render` reads are in
`docs/agents/record-templates.md` ("Class hooks and layout").

## Load-bearing names

- The CI job `check` in `.github/workflows/ci.yml`. Branch protection requires exactly this context,
  so a rename must update the protection in the same session.
- The schema keyword `x-defang` and its one mode `host`, which marks the record fields that carry
  attacker artifacts ([ADR-0002](../adr/0002-check-toolchain.md) part 4,
  [ADR-0004](../adr/0004-record-model.md) part 3). A schema that uses another mode, the former
  `url-only` included, fails closed.
- `schema/record-policy.json` with its one key `retired_slugs` (R4), the persona switch
  `params.hide_name` ([ADR-0004](../adr/0004-record-model.md) part 5), the persona's list of
  labelled artifacts `params.labelled_artifacts` (R17: the boxes whose value holds the name and is
  not plain printable ASCII; `box-label.html` reads it, Replikanti/interviewscam#28 PR 3), and the
  canonical fixture set `tests/fixtures/records/pass-fixture-site/`, which the fixture build builds.
- `public-fixtures/`, the output of the fixture build: `lighthouse.yml` uploads it and
  `tools/lighthouse.sh` serves it, so a rename changes all three. `data/labels.toml`, the single
  template source of every fixed public string, and `label.html` and `label-list.html`, its only
  readers (`sitecheck literals` names both). The arrays `FIXTURE_COPY`, `FIXTURE_CONTENT` and
  `FIXTURE_SKIP` in `tools/check.sh`, which the self-test's wiring line names. `LH_FIXTURE_PAGES` in
  `tools/lighthouse.sh`, the fixture pages Lighthouse audits (a listed page that is missing fails
  the job).
- `tools/lighthouse.sh`, the workflow file `.github/workflows/lighthouse.yml` and its jobs `build`
  and `lighthouse`: the guard's carve-out names them ([ADR-0003](../adr/0003-browser-checks.md) part
  2). `lighthouse` is not a required check, but an agent session never merges a PR whose
  `lighthouse` run is red or pending (ADR-0003 part 4).
- `schema/feed.schema.json`, the page `/data-feed/` (`content/data-feed.md`) and the output
  `/feed.json` of `layouts/home.feed.json`: render rules 11 to 13 read all three by these names, and
  consumers read the feed's field names (`assets/js/search.js` among them, M4 PR 3), so a rename is
  a breaking change (a new `version`).
- The page `/a-z/` (`content/a-z.md`), the ids `q`, `search-results`, `search-answer`,
  `search-partial` and `search-none`, and the classes `index-list`, `no-report` and `search-out`
  ([ADR-0005](../adr/0005-search.md) Consequences): `search.js`, render rules 15 and 16 and reflow
  case (6) (and case (8) of M4 PR 4) read them by these names, so a rename changes all of them in
  one PR.

- The intake ([ADR-0006](../adr/0006-intake-form.md) Consequences): `worker/intake.js`, the class
  `IntakeLimiter`, the script name and tag `interviewscam-intake`, the intake URL
  `https://intake.interviewscam.com/submit`, the field names (`channel`, `scam_alias`,
  `contact_start`, `details`, `headers`, `email`, `files`, `website`, `page_url`, `request`,
  `own_name`), the result ids of `INTAKE_RESULT_IDS` and the other `INTAKE_*` constants, and the
  bindings `EMAIL`, `EMAIL_TO`, `LIMITER`, `RATE_LIMITER` and `LIMITER_KEY`: the Worker, the
  constants, the deploy tool, the forms and result pages and the deployed script read them by these
  names, so a rename changes all of them in one PR and a redeploy.

  From M5b PR 3 also the pages `/report-a-scam/` and `/corrections/` (`INTAKE_FORM_PAGES`, the only
  pages whose form may post to the intake endpoint), `/sent/` and `/not-sent/` (`content/sent.md`,
  `content/not-sent.md` with `not_sent = true`; the Worker's redirect targets), the section ids of
  `/not-sent/` (exactly `INTAKE_RESULT_IDS`, the fragments of the Worker's redirects), the form's
  element ids (`intake-<field>`, `intake-<field>-hint`, `intake-defang`), the classes `send`,
  `intake` and `result`, the `params.intake` key and the labels `[intake]`: `how-to-send.html`,
  `not-sent.html`, render rule 18, site rule (a) and reflow case (10) read them by these names.

- The sweep workflow `.github/workflows/mutation-sweep.yml`, its input `mutants`, its jobs and
  artifacts `shard-1` to `shard-20`, the step `bash tools/mutate.sh --shard`, the output directory
  `$RUNNER_TEMP/mutate/out` and its files `results.tsv`, `meta.txt` and `mutants.jsonl`
  ([ADR-0008](../adr/0008-mutation-sweeps.md) parts 6 and 7): `tools/mutate.py` reads its shard from
  `GITHUB_JOB` and its file from the input, `merge` reads the downloaded directories and files by
  these names, and `tests/mutate/` holds the workflow to `SHARDS`, `JOB_TIMEOUT_MIN` and the shim,
  so a rename changes all of them in one PR.
- The self-test's suite names (ADR-0008 part 4): a suite is the first path segment of the rows its
  block prints, and `selftest.sh --only` and the mutant files of the sweeps select by that name, so
  renaming a row prefix renames its suite and changes every mutant file that names it. A new block
  of rows gets a `selftest_wants <suite>` guard with the prefix it prints (`render-href`, the closed
  link forms of render rule 7, Replikanti/interviewscam#50, is the latest; `site-element-state`, the
  element states of Replikanti/interviewscam#73, is one too).
- The switch `SELFTEST_STOP_AT_FIRST_FAIL` (Replikanti/interviewscam#47,
  [ADR-0008](../adr/0008-mutation-sweeps.md) part 5 amendment): `tools/mutate.py` (`run_selftest`)
  sets it to `1` for every sweep run and nothing else sets it; only `reflow_search_runner` in
  `tools/selftest.sh` reads it, exactly `1`, and then stops after its first failing row;
  `case-runner/reflow-stop-*` and `mutate/test_run_selftest_*` hold both ends, so a rename changes
  all of them.
- The pinned skip-link style (Replikanti/interviewscam#63): `tools/skip-link-style.tsv`, its pin
  `SKIP_LINK_STYLE_SHA256` (the guard checks it on every run, `guard_skip_link_style_pin`), and the
  self-test suites `reflow-style` and `reflow-style-cells` with their tables
  `tests/fixtures/reflow/style-cases.tsv` and `style-cells-cases.tsv`; the mutant files of the
  sweeps select those suites by name.
- `RECORD_SCHEMAS` in `tools/sitecheck.py`, which maps `content/<section>/` to its schema. A new
  record section needs an entry, or the records check fails closed.

- Records mode ([ADR-0007](../adr/0007-repo-split.md) part 5): the `check.sh` flag `--records`, the
  assembled tree `.records-site/` (`FIXTURE_SKIP`, `.gitignore`), the `sitecheck` subcommands
  `records-repo` and `pin`, the constants `RECORDS_*`, `PUBLIC_REPO` and `ACTIONS_APP_ID`, the
  private checkout paths `site` (this repo) and `records` (the records repo) and the private job
  `check` (its required context), and the final lines `RECORDS PASS on` and `RECORDS LOCAL PASS on`:
  the private workflows, `records_workflow_rules` and the self-test read them by these names, so a
  rename changes this repo and a private pin bump together.

  `RECORDS_MAX` (the most records the private timeout is derived for, ADR-0007 Numbers) is never set
  below the number of records on the records repo's `main`: the pin bump that brought it would fail
  its own `check`. The identity rule (PR E) reads `RECORDS_FIXTURE_PIN`, `RECORDS_TEMPLATE_DIR`,
  `RECORDS_WORKFLOW_SHA256` and the template path
  `tests/fixtures/records-repo/pass-shapes/.github/workflows/`: the private workflows are copies of
  those templates, the guard pins them and the self-test reads them, so moving or renaming one
  changes all three together.

- The instruction files `AGENTS.md`, `CLAUDE.md` and `docs/agents/`
  ([ADR-0002](../adr/0002-check-toolchain.md) part 9): Codex and Claude Code load the first two by
  name, `instructions_check` in `tools/check.sh` reads all three, `FIXTURE_SKIP` holds the two
  files, and `RECORDS_TOP` and `RECORDS_TOP_FILES` admit both names in the records repo. A file of
  `docs/agents/` that is renamed changes its row in the map of `AGENTS.md` and every reference to it
  in the same PR.

- The files of `docs/SPEC.md` and `docs/adr/` ([ADR-0012](../adr/0012-document-files.md)). The entry
  paths (`docs/SPEC.md`, `docs/adr/NNNN-slug.md`) are what citations, links and the records repo's
  URLs open, so an entry never moves. The dot in front of the key marks a part (`<entry>.<key>.md`):
  `docs_check` in `tools/check.sh` finds the entry by the name up to the first dot. The number at
  the start names all files of an ADR: `fetch/retry-values` reads `0002-*.md`, the tests of
  `tests/reflow/` `0003-*.md` and `0007-*.md` (`reflow-isolation/adr-rows` and
  `adr-second-rows/<form>` hold them), and `search-oracle/tables` `0005-*.md`, each as one text with
  exactly one table row for each constant. A part that is renamed changes its line in the entry in
  the same PR.
