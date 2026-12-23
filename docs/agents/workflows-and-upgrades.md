# Workflows, the Lighthouse gate and upgrade recipes

Read this before you change a workflow, `tools/lighthouse.sh`, a pin in `tools/pins.env` or a tool
version, and before you read a red `lighthouse` run. What a workflow may contain is in
`docs/agents/guard.md`, the sweeps are in `docs/agents/mutation-sweeps.md`.

## Workflows

- `ci.yml`: job `check`, on every PR and every push to `main`, runs `bash tools/check.sh`.
- `deploy.yml` moved to the private records repo in Replikanti/interviewscam#38 PR C (ADR-0007
  part 1) and left the records set in PR E until M6 (ADR-0007 part 6): until Pages goes on it only
  ran `check.sh --records` once more and uploaded an artifact nothing read, and M6 adds the deploy
  workflow in one reviewed change. The canonical private workflows are `ci.yml`, `lighthouse.yml`
  and `links-external.yml` in `tests/fixtures/records-repo/pass-shapes/.github/workflows/`, pinned
  by `RECORDS_WORKFLOW_SHA256`, so a template edit is a re-pin under `tools/` with the safety-net
  review.
- `links-external.yml`: weekly and on manual start, runs `bash tools/check.sh --external`. Not a
  required check.

- `mutation-sweep.yml` ([ADR-0008](../adr/0008-mutation-sweeps.md), Replikanti/interviewscam#40):
  `workflow_dispatch` only, input `mutants` (a committed `tests/mutants/<name>.jsonl`),
  `contents: read`, no `concurrency`. Twenty literal jobs `shard-1` to `shard-20`, identical but the
  index (`test_workflow_shards_identical`), each on `ubuntu-24.04` with `timeout-minutes` equal to
  `JOB_TIMEOUT_MIN` of `tools/mutate.py` (ADR-0008 Numbers): the pinned checkout with
  `persist-credentials: false`, `bash tools/mutate.sh --shard`, and the pinned `upload-artifact`
  with `if: always()` of `${{ runner.temp }}/mutate/out` as the artifact `shard-<k>` (90 days).

  Mutation sweeps run only through this workflow on GitHub-hosted runners, never locally
  (`docs/agents/mutation-sweeps.md`). Not a required check.

- `lighthouse.yml` ([ADR-0003](../adr/0003-browser-checks.md)): on PRs that touch the site-shaping
  paths (`layouts/`, `assets/`, `static/`, `data/`, `i18n/`, `archetypes/`, `content/*.md`,
  `hugo.toml`, `tools/`, `tests/fixtures/records/pass-fixture-site/`, the workflow itself), on every
  push to `main` and on manual start. Job `build` (`contents: read`) runs `bash tools/check.sh` and
  uploads `public/`, `public-fixtures/` and `tools/` as the artifact `built-site` (1 day). Job
  `lighthouse` (`needs: build`, `permissions: {}`, no checkout) downloads that artifact and runs
  `bash tools/lighthouse.sh`, which uploads nothing.

  Not a required check, but never merge a PR while its run is red or pending (`AGENTS.md`, Local
  check). The page set ([ADR-0004](../adr/0004-record-model.md) part 10): every page of `public/`
  (Home, 404, the static pages and, from milestone 5, the two section pages; from M5b PR 3 the
  result pages `/sent/` and `/not-sent/`) except the individual record pages under `/reports/` and
  `/campaigns/`, plus the six fixture pages of `LH_FIXTURE_PAGES` served from `public-fixtures/` on
  a second loopback port: Home with both lists, `/reports/`, `/campaigns/`, the report
  `example-front-company` (every artifact type), the campaign `example-campaign-family`
  (attribution) and, from M4 PR 2, `/a-z/` with every fixture record.

  The fixture pages are audited by their `index.html` path, because the score gate groups reports by
  URL path and would otherwise merge the fixture Home with the production Home.

Every action is owned by `actions/`, pinned to a 40-hex commit SHA with the tag as a comment, and
listed as an `ACTION_*` pin in `tools/pins.env`. Runners are `ubuntu-24.04`, not `ubuntu-latest`
(ADR-0002 part 5). Tokens are read-only.

## The Lighthouse gate (`sitecheck`)

- `lighthouse-pages <public>`: the production page set of `tools/lighthouse.sh` (every directory
  with an `index.html` except the record pages below `/reports/` and `/campaigns/`, the section
  pages kept, plus `/404.html`), one path a line, in both modes; the fixture pages stay
  `LH_FIXTURE_PAGES` of that script, and `--records` leaves them out.

- `lighthouse --reports <dir> --version <v>`: the score gate
  ([ADR-0003](../adr/0003-browser-checks.md) part 3) on Lighthouse JSON reports. Exactly 3 reports
  per page (grouped by `requestedUrl`), no `runtimeError`, `lighthouseVersion` equal to the pin,
  `formFactor` `mobile`, every category present with a numeric score, the audited URL on loopback
  `http`, and every `network-requests` item on the audited origin (a runtime D9 check; a missing
  audit fails closed). The median per category must be at least `LIGHTHOUSE_MIN_SCORE` (95, SPEC
  §8), a constant and not a flag.

  It prints the page × category median table, the failing weighted audits of the median run for a
  category under the threshold, a `note:` line for a category between 95 and 99, and one
  `canonical audit on <page>:` line with that audit's score in every run (shown, not gated; it
  weighs into SEO), so a run log shows the canonical audit on the real tags (ADR-0003 part 3).

  From M4 PR 4 it also pins `configSettings.screenEmulation` (`mobile` true, `disabled` false,
  `width` and `height` equal to `SEARCH_VIEWPORT`), `throttlingMethod` (`simulate`) and `throttling`
  (`rttMs` 150, `throughputKbps` 1638.4), the viewport case (8) proves the answer in and the inputs
  of `SEARCH_FETCH_BUDGET` (`LIGHTHOUSE_PINNED_SETTINGS`; a value of another JSON type, `1` for
  `true`, fails too), and prints `configSettings of the reports:` with the values the reports hold;
  a Lighthouse upgrade or a flag that moves any of them turns the gate red. Fixtures: every
  lighthouse case carries the pinned settings, and one fail case per pinned field
  (`fail-emulation-*`, `fail-throttling-*`, `fail-emulation-mobile-number`,
  `fail-emulation-missing`).

- `tree-digest <lockfile> --expect <sha256>`: the resolved dependency tree
  ([ADR-0003](../adr/0003-browser-checks.md) part 1). Lockfile versions 2 and 3 only. Every entry
  needs a `version`, a single `sha512-` integrity and a `resolved` URL on the public registry; link
  entries and keys outside the install-directory layout fail closed. The name is the key's last path
  segment (the last two for a scope), so the code names no tool. The SHA-256 of the sorted, unique
  `name@version integrity` lines must equal `--expect`; on a mismatch it prints the digest and the
  `name@version` list for review.

## Upgrading a tool

Hugo: the pinning procedure in [ADR-0001](../adr/0001-static-site-generator.md). A Hugo upgrade also
re-reads the template-name enumeration behind `literals` T1 and T2
([ADR-0004](../adr/0004-record-model.md) part 13: a named body runs only through `template`, `block`
and Hugo's lookups by path), because both rules rest on the pinned Hugo's resolution rules. lychee
and the Nu Html Checker image: [ADR-0002](../adr/0002-check-toolchain.md) parts 1 and 2, including
the fallback when the pinned image digest disappears upstream.

Actions: resolve the upstream tag ref (`GET /repos/actions/<name>/git/ref/tags/<tag>`), then change
the `ACTION_*` pin in `tools/pins.env` and the `uses:` line together. Every pin changes only in its
own PR, which runs the full check.

workerd ([ADR-0006](../adr/0006-intake-form.md) Numbers, "workerd pin and `compatibility_date`"): in
one PR, change `WORKERD_VERSION`, `WORKERD_URL` and `WORKERD_SHA256` (the SHA-256 of the release's
`workerd-linux-64.gz`, checked against the asset `digest` GitHub's release API reports and against
the downloaded file), and set `WORKERD_COMPAT_DATE` and every `compatibilityDate` of
`tests/worker/config.capnp` to the release date; the `worker` step must pass, and the operator
redeploys so production runs the same date.

Confusables (Replikanti/interviewscam#28, [ADR-0004](../adr/0004-record-model.md) Numbers,
"Confusables data"): in one PR, download `confusables.txt` of the new version from
`https://www.unicode.org/Public/<version>/security/` into `tools/unicode/`, compare it byte for byte
with the member of `uts39-data-<version>.zip` from the same directory, and set
`CONFUSABLES_VERSION`, `CONFUSABLES_SHA256` and `CONFUSABLES_ENTRIES` together (check `CAPITAL_L`
against `confusables/capital-l-set` and `SKELETON_ROUNDS` against the measured rounds, and refresh
`tools/unicode/LICENSE` and `CONFUSABLES_LICENSE_SHA256` when the licence text changed).

The table is behaviour (17.0.0 to 18.0.0 added 1,216 entries and removed 1,069), so the PR runs the
full check and gets the safety-net review. The bidi data moves in the same PR and to the same
version: `DerivedBidiClass.txt` (from `ucd/extracted/`) and `BidiBrackets.txt` byte for byte from
`https://www.unicode.org/Public/<version>/ucd/`, and `BidiCharacterTest-ltr.txt` re-derived from
that version's `BidiCharacterTest.txt` as its header describes (the header up to the first `#####`
line, the derivation note with the full file's SHA-256, then every data line whose field 1 is 0 and
that holds no code point of class LRE, RLE, LRO, RLO, PDF, LRI, RLI, FSI or PDI, in file order); set
`UNICODE_DATA_VERSION`, the `BIDI_*_SHA256`, `BIDI_CLASS_ENTRIES`, `BIDI_BRACKETS_ENTRIES`,
`BIDI_TEST_ROWS` and `BIDI_TEST_SOURCE_SHA256` together, and `confusables/bidi-conformance` must
stay at 0 differing lines.

Chrome on the runner: re-pin the skip-link style (Replikanti/interviewscam#63,
[ADR-0003](../adr/0003-browser-checks.md) part 6 amendment and Numbers). The runner's Chrome is
unpinned (part 7). When a new Chrome changes the default or the serialization of a property the
table names, or drops one, case (7) fails in every cell with `not styled as pinned`, on every PR and
through the pin in the records repo, until a re-pin PR merges; a property a new Chrome only adds
passes, because B2 compares it with Chrome's own value.

While a runner image rolls out, jobs can run on two Chromes, and one table cannot pass both when a
pinned row differs between them: re-pin only once the jobs (`Set up job`, the image version) all run
the new image, and until then re-run a job that ran the Chrome the table does not name.

In one PR: paste the rows the failing run prints after `reflow: the observed skip-link style (R
rows), to re-pin tools/skip-link-style.tsv after review:` into `tools/skip-link-style.tsv` (its
header line names the new Chrome), set `SKIP_LINK_STYLE_SHA256` to its SHA-256 and update the
table's row counts in ADR-0003 Numbers and in the expect of `reflow-style/summary-rows`; the
safety-net review reads every changed row against the message's classification (a value marked
`Chrome's own value for this markup with the author styles blocked` changed with Chrome or the
markup, any other with the stylesheet), and the `reflow-style` rows whose find strings name a
changed row follow it.

Upgrading Lighthouse ([ADR-0003](../adr/0003-browser-checks.md) part 1 and Consequences): in one PR,
bump `LIGHTHOUSE_VERSION` and set `LIGHTHOUSE_BEFORE` to the pin date minus 7 days (the version must
be published before it). The `lighthouse` job then fails at the digest step and prints the new
digest and the resolved `name@version` list. Check that list against the expected set of packages
(names and versions, not code), copy the digest into `LIGHTHOUSE_TREE_SHA256`, and push; the run
must go green.

Never resolve or install the tree locally (D3). A runner image whose resolver changes the tree fails
the same way and is re-pinned the same way.
