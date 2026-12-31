# Local check, fixture build and self-test

Read this before you run or change `tools/check.sh`, `tools/fetch-tools.sh` or `tools/selftest.sh`,
before you add a step, a fixture case or a top-level file, and before you add a `sitecheck`
subcommand or option. The commands themselves stand in `AGENTS.md`, `--only` in
`docs/agents/mutation-sweeps.md`.

## Prerequisites and downloads

Prerequisites: bash, python3 3.11 or newer, curl 7.71.0 or newer (`--retry-all-errors`), sha256sum,
cmp, tar, git and shellcheck. No container runtime and no browser. `tools/fetch-tools.sh` downloads
Hugo, lychee and workerd into `.tools/` and verifies each against the SHA-256 in `tools/pins.env`
before extracting (workerd is one gzip-compressed binary, `fetch_gz`, decompressed with Python's
`gzip` in isolated mode; `load_pins` requires its four keys and exports `WORKERD_BIN`).

Every download runs `curl -q` with `FETCH_RETRY_ARGS`
(`--retry-all-errors --retry 19 --retry-delay 3 --retry-max-time 55 --max-time 40`,
[ADR-0002](../adr/0002-check-toolchain.md) part 8, Replikanti/interviewscam#41): a fixed 3 s delay
inside a 55 s window, each attempt cut at 40 s, so one download takes less than 98 s and all three
less than 294 s; a stale `.part` file is removed first, and a curl that ends without a file or with
an empty one (a `Retry-After` past the window ends curl with exit 0, with an empty `.part` when an
earlier attempt broke off mid-body) fails the download.

A cached archive is verified like a download, so on a link too slow for workerd in 40 s (below 8.94
Mbit/s) download it by hand to `.tools/cache/<sha256>-<file name>`, where the next run verifies and
uses it.

In CI the Nu Html Checker pull is skipped when `docker image inspect` finds the pinned digest
already present (a nested run from the self-test then sends no registry request); a job's first pull
is unchanged.

The `fetch/<row>` self-test lines prove it offline:

- `curl-arguments` (a curl stub on `PATH`: one call with `-q` first, the schedule,
  `--proto =https --tlsv1.2` and the `.part` file),
- `cache-verified` (a right cached archive verified without a download, a wrong one deleted with the
  three mismatch lines),
- `gave-up-without-file` (curl exits 0 without a file next to a stale `.part`, or with an empty
  `.part`: exit 1, nothing promoted),
- `vnu-present` (a docker stub: present, no pull; absent, one pull; a failed pull, the FAIL lines;
  the inspected reference is the pinned digest),
- `retry-schedule` (the real curl against a loopback server answering 504, 404, an empty reply, 504
  and 200: 5 requests, every gap at least 2.5 s),
- `retry-after-bound` (a 503 with `Retry-After: 3600`: one request, done within 10 s, no file)
- and `retry-values` (`FETCH_RETRY_ARGS` equals the ADR-0002 Numbers row "Download retry options";
  `retry-values-second-row/<form>`: a second row that names the options fails, however it starts, also in a file that is not the
  Numbers file).

## What runs only in CI

**HTML validation and reflow run only in CI** ([ADR-0002](../adr/0002-check-toolchain.md) part 1,
[ADR-0003](../adr/0003-browser-checks.md) part 6). Locally the Nu Html Checker step and the reflow
step each print a `NOT RUN` line (the reflow one also names its hidden-state cases, the Copy button
hidden without its script, the search results hidden until a query (M4 PR 3) and the skip link shown
on keyboard focus, M3 PR 10, and legible, Replikanti/interviewscam#34, and from M5b PR 3 the
honeypot of the intake forms without a box), and the final line reads
`LOCAL PASS, HTML validation and reflow not run (CI only)`; from M4 PR 4 the reflow line also names
the hit test and paint check of the pinned regions and case (8), the search typed and submitted on
Home.

A local green means neither that the HTML is valid nor that the pages reflow at 320 CSS px; the SPEC
§8 HTML row and the reflow part of the accessibility row come only from the `check` job in CI. In CI
a missing Docker image or Google Chrome is FAIL. The reflow check never looks for a browser outside
`PATH` (for example a flatpak).

## Steps

Steps, in order: fetch and verify the toolchain, shellcheck `tools/*.sh` (prints `shellcheck OK`;
required under `CI=true`), `sitecheck guard`, the instruction files (`instructions_check` and
`docs_check`, below),
the `worker` step (`docs/agents/intake.md`), `sitecheck records`, `sitecheck tokens`,
`sitecheck literals`, the Hugo build into `public/` with `--panicOnWarning`, `sitecheck site` on
`public/`, `sitecheck render` on `public/` (with the fixture-leak check and the feed rules), the
fixture build into `public-fixtures/` (after classifying its inputs),
`sitecheck site --preview-pixels` and `sitecheck render` on `public-fixtures/` (no fixture-leak
check: every record there is a fixture), `sitecheck reflow` on both trees (CI only), the Nu Html
Checker on both trees (CI only), lychee on `public/` (online with `--external`), lychee on
`public-fixtures/` (always offline: fixture sources and lookups are placeholders), and the
self-test. Every step runs even after a failure, and the summary lists each result.

The `instruction files` step runs `instructions_check` and `docs_check` on this checkout right after
the guard, the second also when the first one fails (`docs-files/step-*`). `instructions_check`
([ADR-0002](../adr/0002-check-toolchain.md) part 9): `AGENTS.md` at most 16,384 bytes, `CLAUDE.md`
exactly the line `@AGENTS.md`, `docs/agents/` only regular `*.md` files of at most 32,768 bytes,
`AGENTS.md` naming exactly those files, and no at-sign path in `AGENTS.md` outside backticks. It
prints every finding, and on success the size of `AGENTS.md` and the number of files. The
self-test's `instructions/<case>` lines hold it, one case per condition on a small tree built in a
temporary directory; `wiring/instructions-step` fails when `check_main` no longer runs it on
`$CHECK_ROOT`.

`docs_check` ([ADR-0012](../adr/0012-document-files.md) part 3) holds every file under `docs/`: a
regular file of at most 32,768 bytes; a file with a dot before its suffix is a part and linked from
its entry; no link of an entry or a part to a file of its own document that does not exist; every
ADR linked from `docs/adr/README.md` and every other file from `AGENTS.md` (`docs/agents/` and
`docs/licenses/` are exempt from the links); no folder in `docs/adr/` and no ADR number twice. It
prints every finding, and on success the number of files and of parts. The self-test's
`docs-files/<case>` lines hold it, among them `listed-missing-form/<form>` (the forms of a link it
reads) and `part-in-no-link/<form>` (text that is none). Where new text goes when a file is full is
in `docs/adr/README.md`, "Long documents".

## Fixture build

Fixture build ([ADR-0004](../adr/0004-record-model.md) part 10): production `content/` has no
records until milestone 5, so the record templates would meet no check before then.

`step_fixture_build` in `tools/check.sh` removes `.fixture-site/` and `public-fixtures/`, classifies
the inputs (`fixture_inputs`, below), copies the `FIXTURE_COPY` entries that exist (`hugo.toml`,
`layouts/`, `assets/`, `data/`, `static/`, `i18n/`, `archetypes/`) and the top-level `*.md` of
`FIXTURE_CONTENT` (`content/`) into `.fixture-site/`, adds
`tests/fixtures/records/pass-fixture-site/content/`, and builds it with the same Hugo invocation as
the production build (`hugo_build`) into `public-fixtures/`.

Both directories are git-ignored, the fixture records never enter `content/` (`render`'s
fixture-leak check on `public/`), and the deploy artifact stays `public/` alone. A change to a
record template is therefore checked by `render (fixture build)`, reflow and the HTML checker on the
fixture pages, and Lighthouse on the six fixture pages of `LH_FIXTURE_PAGES`.

Classified inputs (ADR-0004 part 10, amended): Hugo reads the disk, not git, so
`fixture_inputs "$CHECK_ROOT"` lists every top-level entry of the root on disk, dot entries
included, and fails before the build on an entry in none of `FIXTURE_COPY`, `FIXTURE_CONTENT` and
`FIXTURE_SKIP` (`unclassified top-level path '<name>'`) or a name in two (`classified twice`), and
on an entry of `content/` that is neither a `*.md` file nor a record section of
`FIXTURE_RECORD_SECTIONS` (`reports`, `campaigns`: `unclassified content entry 'content/<name>'`),
because the fixture build would silently lack it.

A new top-level file or directory goes into one array in the same PR; an untracked one on a
developer machine fails a local run until it is removed or classified.

## Self-test

Self-test: every `tests/fixtures/<check>/<pass|fail>-<case>/` runs through the same function as the
real step. A `pass-` case must exit 0, and when it has an `expect.txt` its output must contain that
substring too (so a pass that checked nothing, for example zero records, is caught). A `fail-` case
must exit non-zero and print the substring in its `expect.txt`.

Fixture directories: `html`, `links`,

- `records` (against the real `schema/`),
- `schema` (each case brings its own `schema/`, `record-policy.json` included),
- `site` (`hugo.toml` with `params.csp`, `content/` records, the built tree in `public/`),
- `render` (laid out like `site` but without `hugo.toml`, which `render` does not read: `content/`
  records and hand-written built pages in `public/` that pin the markup contract of the record
  templates; run with `--no-feed` unless the case has a `feed.txt`, which brings `public/feed.json`
  and `public/data-feed/index.html` for rules 11 to 13, and with `--no-search` unless the case has a
  `search.txt`, which brings `public/a-z/index.html`, the Home search form and the hidden result
  sections for rules 15 and 16, and with `--no-report-pins` unless the case has a `report-pins.txt`,
  which `render/pass-report-pins` has: the real fixture build, `public-fixtures/` with the
  `content/` and `hugo.toml` of `.fixture-site/`, copied as built, so rule 17 meets today's report
  pages; copy both again after a change of a record template or a fixture record (the same holds for
  the real-build pages of `render/pass-persona-alias-ends-in-mark`,
  `pass-persona-alias-two-tokens-ends-in-mark`, `fail-persona-alias-ends-in-mark-unlabelled` and
  `pass-persona-labelled-box-nbsp-run`, Replikanti/interviewscam#49, and of
  `render/pass-persona-alias-ends-in-combining-sequence` and
  `fail-persona-alias-reordered-mark-about-page`, Replikanti/interviewscam#56, copies of
  `pass-persona-alias-ends-in-mark` with the alias `Ayọ̀` in place of `ใจดี`, of
  `render/fail-persona-alias-script-mark-about-page` and
  `pass-persona-alias-script-mark-kept-about-page`, Replikanti/interviewscam#65, copies of
  `fail-persona-alias-reordered-mark-about-page` with the alias `कमल`, and of
  `render/pass-persona-apostrophe`, Replikanti/interviewscam#101, a copy with the name `Sean O'Neil`
  and the aliases `D’Angelo Smith` and `Sean`: their `content/` built with the fixture build's
  inputs, the page set of `render/pass-persona-labelled-box-ampersand` copied as built, and a
  `hugo.toml` that holds only `params.contact` for rule 14); and with
  `--no-intake` unless the case has an `intake.txt`, which `render/pass-intake` has (M5b PR 3): the
  real built Home, `/report-a-scam/`, `/corrections/`, `/sent/` and `/not-sent/` with the built
  stylesheet and scripts, `hugo.toml` and `data/tokens.toml`, so rule 18 meets today's intake pages;
  copy them again after a change of `how-to-send.html`, `not-sent.html`, `page.html`, the intake
  labels or those pages' content),
- `tokens` (the case stands in for the repo root: `data/tokens.toml` plus the `assets/`, `layouts/`,
  `static/` and `hugo.toml` the colour scan reads),
- `literals` (the case stands in for the repo root: the `layouts/`, `assets/` and `static/` the copy
  check reads),
- `fixture-inputs` (the case stands in for the repo root, read from a copy without its
  `expect.txt`),
- `reflow` (the case is the built tree itself; CI only, counted like the html fixtures:
  `reflow fixtures run: N of M`, and in CI the self-test fails unless all ran; run with
  `--no-search` unless the case has a `search.txt`, which `reflow/pass-search` has: Home, `/a-z/`,
  `/feed.json` and the built assets of the fixture build),
- `guard` (the case stands in for the repo root; an optional `env.txt` holds `HUGO_*` overrides for
  the run),
- `lighthouse` (synthetic report JSON with only the fields the score gate reads, checked against the
  fixed version `LIGHTHOUSE_FIXTURE_VERSION` in `selftest.sh`, not the pin)
- and `tree` (a resolved tree in `lock.json`, because the guard rejects the real lockfile name, and
  the digest the case pins in `pin.txt`).

`wiring/sitecheck-no-abbreviations` fails when `sitecheck` accepts an abbreviated option: every
argparse parser has `allow_abbrev=False`, so `--no` cannot stand in for `--no-feed` or
`--no-search`.

The parsers come from the code: the case walks the tree `build_parser` returns (14 parsers today,
`preview-metrics` the newest), gives every long option of each, `--help` included, cut by one
character as `--opt=x` and requires an unrecognized argument, and requires `allow_abbrev=False` on
every `ArgumentParser(...)` and `add_parser(...)` call in `tools/sitecheck.py`; on the real command
line `render --no`, `reflow --launch` and the top-level `--he` must each exit 2.

The wiring lines read a function body as a here-string (`grep -q … <<<"$(declare -f name)"`), never
through a pipe: under `pipefail` an early `grep -q` exit gives the producer SIGPIPE (status 141) and
failed `wiring/work-tree-required` once under load.

`wiring/work-tree-required` fails when `require_work_tree` passes outside a git work tree or
`check_main` and `selftest_main` no longer call it first.

## Safety nets (`tools/sitecheck.py`)

Python 3.11+ standard library, one file, always run as `python3 -I`
([ADR-0002](../adr/0002-check-toolchain.md) parts 3 and 4). Exit 0 clean, 1 on findings, 2 on a
usage or internal error. A finding never prints an artifact live: values are shown defanged. Every
Default_Ignorable_Code_Point (`INVISIBLE`, ranges copied from Unicode's DerivedCoreProperties.txt)
is stripped before the record checks, because browsers drop them from hosts; emoji in prose keep
passing.

The live-form fold `norm()` applies NFC after the strip (M4 PR 4 fix round 1), so a stripped
character between a letter and its accent leaves the two to compose (fixtures
`site/fail-live-artifact-composed-after-invisible`, which only that NFC catches, and
`records/fail-live-form-composed-after-invisible`).
