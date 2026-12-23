# The `guard` check: repo rules, public tree, workflow hardening

Read this before you add or change a file under `.github/workflows/`, `tools/` or `worker/`, a key
of `hugo.toml`, a file directly in `content/` or a binary file, and before you change a guard rule.
The pins of the link preview card files are in `docs/agents/link-preview.md`.

## Package files, scripts and `run:` steps

`guard`: no JavaScript package-manager files in the tracked or untracked (not ignored) files, and no
tool names from its pattern table in `tools/`, `.github/workflows/`, `.github/actions/` or any
script elsewhere (by suffix, make/just file name or `#!` line; site sources under `assets/`,
`layouts/`, `static/`, `content/`, `data/`, `i18n/`, `archetypes/`, plus `docs/` and
`tests/fixtures/` are not executed and not scanned).

Write comments there without those names; only the table lines in `sitecheck.py` are skipped, and
the guard's own `tests/fixtures/guard/fail-*` cases, which the self-test proves, are skipped for the
file rule.

A workflow `run:` may only be `bash tools/<name>.sh` with plain `--flags` (no inline scripts or
block scalars), `shell:` only `bash`, and no `container:`, `services:`, `entrypoint:`,
`working-directory:`, `env:` or `defaults:` (a working directory or `BASH_ENV` can point a run step
at unscanned code), so everything a workflow executes is a scanned `tools/` script.

YAML forms the per-line rules cannot read fail closed: a `pages:`/`id-token:` value on the next line
or behind an anchor, alias, tag or block scalar, any double-quoted string with a `\` escape anywhere
on the line (block or flow style), a `? ` complex key.

## `hugo.toml` and the effective config

The Hugo hardening keys are asserted in `hugo.toml` AND in the effective config from
`"$HUGO_BIN" config --format json`, which sees `config/` directories, `HUGO_*` environment variables
and case-variant keys; `params.csp` must match too. A `config/` directory or a second root config
file (`hugo.*`, `config.*`) fails.

The effective config must keep `contentdir = "content"`, no `theme`, no `module.imports`, every
content mount `content` to `content`, because the records check reads only `content/`, and every
other mount source equal to its target (a `layouts` mount from another directory, or
`layoutDir`/`staticDir` set elsewhere, would build files `literals` never reads and the fixture
build never copies), and `enableGitInfo` false or absent (`.GitInfo` would print commit data, and
the fixture build has no `.git`).

`hugo.toml` is closed-world: each key on `HUGO_CONFIG_PINNED` with its value of today, `title`,
`params.operator`, `params.contact` and `params.csp` as any string (`params.intake` pinned to
`INTAKE_ACTION`, M5b PR 3), and any other key (typographer quotes, `[sitemap]`, `outputFormats`,
menus, …) a finding;

- a `HUGO_*` variable other than `HUGO_BIN`, `HUGO_VERSION`, `HUGO_URL` and `HUGO_SHA256` fails: in
  the guard's environment any name that starts with `HUGO`, and in the text of a workflow or
  `tools/` script `HUGO` followed by a run of letters, digits, `_`, `.` and `-` that ends in a
  letter or digit, or by one delimiter character d (any other but a newline or `=`) and a run of
  letters, digits, `_` and d that ends in a letter or digit (Hugo cuts the first character after
  `HUGO` as the delimiter and reads every further one as a key dot, so `HUGO::PARAMS:OPERATOR` sets
  the operator);
- `hugo_build` in `check.sh` refuses the same names at run time (the self-test pins `hugo_build` and
  `step_build` whole and runs the refusal), and the effective `title`, `params.operator` and
  `params.contact` must equal `hugo.toml`.

So the only config that carries visible copy is `title`, `params.operator` and `params.contact`.

## Source pins: stylesheets, Worker, Unicode data, templates

- The stylesheet source pin (M4 PR 3 fix round 4): every `.css` file under `assets/` and `static/`
  (any case, read from the disk) and `data/tokens.toml` must be a key of `STYLESHEET_SHA256` in
  `tools/sitecheck.py` with the SHA-256 of its bytes (`guard_stylesheet_pins`; a missing pinned
  source is the build's failure).
- The Worker source pin ([ADR-0006](../adr/0006-intake-form.md) part 10, M5b PR 2;
  `guard_worker_pins`): every file under `worker/`, read from the disk, must be a key of
  `INTAKE_WORKER_SHA256` with the SHA-256 of its bytes and a regular file, not a symlink, `worker/`
  itself must not be a symlink, and when `worker/` exists every pinned source must be in it (a root
  without `worker/`, as in the other guard fixtures, leaves that to the `worker` step, whose tests
  load the file); fixtures `pass-worker-pin` (a copy of `worker/intake.js`, refreshed with every
  re-pin), `fail-worker-pin-missing` (an unpinned file), `fail-worker-pin-nested` (an unpinned file
  in a subdirectory), `fail-worker-file-missing`, `fail-worker-pin-mismatch`, `fail-worker-symlink`
  and `fail-worker-dir-symlink`.
- The Unicode data pin (Replikanti/interviewscam#28; `guard_confusables_pin`, called right after the
  Worker pin): under a root that holds `tools/sitecheck.py` or `tools/unicode/`, every file of
  `unicode_pins` (`confusables.txt`, `DerivedBidiClass.txt`, `BidiBrackets.txt`,
  `BidiCharacterTest-ltr.txt`) must be a regular file that its loader accepts with the pins of
  `sitecheck.py` (SHA-256, header or version line, entry or row count, line form), and
  `tools/unicode/LICENSE` a regular file, not a symlink, with `CONFUSABLES_LICENSE_SHA256`, so a
  tampered or dropped file fails the guard even on a run that reads none (production without
  records);
- the Goldmark attribute syntax (`markup.goldmark.parser.attribute.title` and `block`, render
  rule 19) is pinned false in `HUGO_CONFIG_PINNED` and must be false in the effective config
  (fixtures `fail-goldmark-attribute-title`, `-block` and `-absent`, the last proving Hugo's default
  `title = true` through the effective config), and so must `markup.highlight.codeFences` (fix round
  2: Hugo copies a fence's info-string attributes onto the highlight wrapper; no page uses a fence,
  and the production build is byte for byte the same without highlighting; fixtures
  `fail-highlight-code-fences-on` and `-absent`);
- `tools/unicode/` is closed, so any other entry fails (fix round 2, QA B3; fixture
  `fail-unicode-extra-file`, rows `guard-extra-file` and `guard-extra-directory`); a guard fixture
  root without either gives no finding; fixtures `fail-confusables-data-changed` and
  `fail-confusables-license-missing` (stand-in data, not Unicode's), and the `confusables/guard-*`
  rows on built roots.
- The records workflow template pin ([ADR-0007](../adr/0007-repo-split.md) part 5,
  Replikanti/interviewscam#38 PR E; `guard_records_templates`, called right after the Worker pin):
  every entry of `RECORDS_TEMPLATE_DIR`
  (`tests/fixtures/records-repo/pass-shapes/.github/workflows/`), read from the disk, must be a
  regular file named by `RECORDS_WORKFLOW_SHA256` with the SHA-256 of its bytes, and every pinned
  template must be there (a root without the directory, as in the other guard fixtures, gives no
  finding), so a template edit, a retired template left behind and an added one are each a `tools/`
  change; self-test `guard-records-templates/<case>` (the real templates, one byte appended to each,
  an unpinned `extra.yml`, the retired `deploy.yml` template of PR C byte for byte from
  `tests/fixtures/records-repo/retired-deploy.yml`, a symlink, each template missing, no template
  directory) and `wiring/guard-records-templates-called`.

`check.sh` and `selftest.sh` stop at once outside a git work tree
(`FAIL: check.sh needs a git work tree (guard reads git)`).

## Actions, permissions and the Lighthouse carve-out

Every `uses:` is `actions/<name>@<40-hex SHA>` AND equals one of the `ACTION_*` pins in
`tools/pins.env` (a commit that exists only in a fork resolves under `actions/` too). Every workflow
has a top-level `permissions:` block, and none contains `deploy-pages`, `configure-pages`,
`pages: write`, `id-token: write` or `write-all` (Pages off until M6, which removes that rule
deliberately).

The Lighthouse carve-out ([ADR-0003](../adr/0003-browser-checks.md) part 2): `tools/lighthouse.sh`
is the only file the tool-name scan skips, and no scanned file except `tools/lighthouse.sh`,
`tools/sitecheck.py` and `.github/workflows/lighthouse.yml` may contain `lighthouse.sh`, so
`check.sh`, `selftest.sh`, `fetch-tools.sh` and the other workflows (the deploy job among them) can
never reach it. In `lighthouse.yml`, every job that runs it has exactly one job-level
`permissions: {}` and no `actions/checkout`, and the file never names the Pages artifact
(`upload-pages-artifact`, `github-pages`).

Jobs are read by indentation under `jobs:`, so any anchor, alias or flow mapping in that file except
`permissions: {}` fails closed.

Nothing that holds a token, and nothing on the deploy path, reads what that job could write:
`actions/download-artifact` appears only in the job `lighthouse` of `lighthouse.yml`, no workflow
uses a `workflow_run` trigger, no job `needs:` the job that runs `lighthouse.sh` (it stays a leaf),
and that job uses no `upload-artifact` or `upload-pages-artifact`.

No credential reaches it: any `secrets` or `github.token` reference, and any `github-token:`,
`run-id:` or `repository:` input, anywhere in `lighthouse.yml` (comments included) fails.

## The public tree (PT1 to PT4)

The public-tree rules ([ADR-0007](../adr/0007-repo-split.md) part 4, Replikanti/interviewscam#38 PR
B; `guard_public_tree`, called right after the package-file rule; findings cite "D4, ADR-0007 part
4"): records, drafts, intake material and removal entries never enter this repo.

Every rule reads the working-tree copy and, where it differs from the index, the staged blob too
(`staged_blobs`: every index entry of `git ls-files -s` compared with the hash of the bytes on disk
from one `git hash-object --no-filters --stdin-paths`, so a path marked `--assume-unchanged` or
`--skip-worktree` counts too, then `git cat-file blob <sha>`; a staged symlink is read through its
target; a finding on the blob names the path with ` (staged)`), because the next commit carries the
blob; a file staged and then deleted on disk is read from the index alone.

PT1 to PT3 and PT2a exempt every path under `tests/fixtures/` (`PUBLIC_TREE_EXEMPT`, compared
exactly, so `Tests/fixtures/` is no exemption); PT4 exempts there an image only in the guard's own
fixtures (`PUBLIC_FIXTURE_MEDIA`, `tests/fixtures/guard/`) and in a fixture tree's `static/`,
`assets/` or `public/` (`PUBLIC_FIXTURE_MEDIA_DIRS`), and a mail file only in the guard's own
fixtures, so a screenshot elsewhere, or a saved mail anywhere else, under `tests/fixtures/` fails.

Names and keys are compared folded (`guard_fold`: NFKC, every `INVISIBLE` code point stripped, NFKC
again, casefold).

- (PT1) a symlink anywhere in the tree fails closed, an index entry of mode 120000 or a listed path
  that is a symlink on disk, except under `tests/fixtures/guard/` (`PUBLIC_LINK_EXEMPT`: the guard's
  own symlink fixtures), because a link's blob is a target path no blob check reads and the checks
  read what it points to; any directory or symlink directly in `content/` fails, and so does
  `content/` itself as a symlink; it reads the disk as Hugo does plus git's listing, so an ignored
  local draft and a staged-but-deleted file fail too (`.gitignore` also refuses `/content/*/`), and
  it is structural, so record sections, page bundles, case variants and look-alike or zero-width
  names need no list.

  A disk-only entry Hugo skips (`hugo_ignores`: a name that starts with `.` or `#` or ends with `~`,
  measured with the pinned Hugo, directories too) is skipped, and `.gitignore` ignores those names
  in `content/`, so an editor's swap, lock or backup file does not fail a local run; a listed one
  still fails.

- (PT2a) a file of git's listing outside `content/*.md` fails when its first line, after an optional
  BOM and leading whitespace (Hugo skips both), is `+++` (on its own: TOML's fence is no YAML or
  Markdown idiom, so a record that lost its closing fence still fails) or `---` closed by `---` on a
  later line (a YAML file that only starts with the document marker `---` passes), when it starts
  with a JSON object followed by more text (`json.JSONDecoder.raw_decode`), or when it parses whole
  as JSON or TOML and holds a record (`record_shape`, at any depth: a `params` key, folded, whose
  mapping holds one of `RECORD_KEYS`, or a mapping with `RECORD_SHAPE_MIN_KEYS` (5) of `RECORD_KEYS`
  whose values are not mappings; 5 because the smallest record, a campaign, requires 8 such keys and
  the most any mapping of the real tree holds is 3, in `data/labels.toml`).

  A `*.yml` or `*.yaml` file (folded suffix) outside `.github/workflows/` fails when it holds
  `RECORD_SHAPE_MIN_KEYS` or more of `RECORD_KEYS` as line keys, at any indent, quoted or after list
  dashes (`yaml_record_keys`; the standard library has no YAML parser, and no other YAML file exists
  today); such a file that is not UTF-8 fails closed. `RECORD_KEYS` pins the 15 keys of
  `params.required` of the record schemas, and PT2b fails when the schemas' union differs from it.
  Pure JSON without a record, a JSON array without one, the schemas, `data/labels.toml` and `{{`
  templates pass. Any file directly in `content/` that is not a `*.md` page fails PT2a whatever its
  first line, because Hugo builds every content format and reads front matter from each (Org's `#+`
  lines included).

- (PT2b) every `content/*.md`, from the disk and git's listing, carries TOML front matter between
  `+++` lines at the top (anything else and a TOML error fail closed), and no key at any depth of it
  (top level, `[params]`, `[cascade.params]`, `[params.report]`, `[menu.main]`, arrays of tables) is
  one of the record keys, the union of `properties.params.required` of the `RECORD_SCHEMAS` files,
  read at run time and only when a static page needs them, so a root without pages needs no schema;
  a missing or unreadable schema then fails closed.
- (PT3) `schema/record-policy.json`, when it exists on disk or in the index, is exactly
  `{"retired_slugs": []}` (a duplicate key or unreadable JSON fails closed; a missing file is the
  `records` check's finding, not this one's), and no other file is named `record-policy.json` in any
  folded spelling.
- (PT4) a saved mail file by its folded suffix (`PUBLIC_MAIL_SUFFIXES`: `.eml`, `.emlx`, `.mbox`,
  `.mbx`, `.msg`, the last dot's suffix whatever dots come before), and outside `assets/` and
  `static/` (`PUBLIC_IMAGE_DIRS`, exact prefixes) a raster image by the magic bytes of
  `INTAKE_IMAGE_TYPES` (PNG, JPEG, GIF87a, GIF89a, WebP) and an evidence file by those of
  `PUBLIC_EVIDENCE_TYPES` (PDF; a ZIP local file header or the end record of an empty archive;
  HEIF/HEIC and AVIF by the `ftyp` box at offset 4 and the major brands `heic`, `heix`, `heim`,
  `heis`, `hevc`, `hevx`, `mif1`, `msf1`, `avif`, `avis` at offset 8), whatever its name, fail, with
  the same exemptions (STOP 2 of interviewscam-site#11).

## The workflow hardening (WH1 to WH4)

The workflow hardening (ADR-0007 part 4; `guard_workflow_hardening(rel, text, findings)`, called by
`guard_workflows` for every file under `.github/workflows/`; PR C reaches the private records repo's
workflows through `guard_workflows` too, and the function is also safe to call alone; findings cite
"ADR-0007 part 4"): it splits a workflow on LF only (`workflow_lines`, a CR before the LF dropped),
and its reader fails closed (`workflow_form_problems`, findings `WH reader:`) on every form a YAML
parser could read differently:

- a C0 or C1 control but tab, LF and CR, U+0085, U+2028, U+2029 or a byte-order mark anywhere
  (`WORKFLOW_BAD_CHARS`), a CR not before an LF, a tab outside a comment or quoted string, any line
  that is neither a key nor a list item outside a block scalar (a multi-line scalar, a second
  document marker, `...`, a directive, a complex key, a flow collection; `---` as the first line
  passes), a double-quoted string with a backslash escape, an anchor `&`, alias `*` or tag `!` where
  a YAML value starts (`YAML_NODE_PROPERTY`: at the line's content start, after a list dash, after a
  key's `: `, or after `[`, `{` or `,`; inside a plain scalar they are text, so `if: a != 'b'`,
  `a && b`, `x || !cancelled()` and `name: CI *main*` pass), a value that does not end on its line
  (an unterminated quote or flow collection; a one-line flow mapping such as `permissions: {}` or
  one with quoted strings and `${{ }}` expressions, and a block scalar opener pass; a multi-line
  flow collection and a nested flow mapping fail), `uses:` as a block scalar or without a scalar,
  and a top-level key twice.
- (WH1) the triggers of the top-level `on:` (key bare or quoted; value a scalar, a one-line flow
  list, a block list or a block mapping) are each exactly one of `WORKFLOW_TRIGGERS_ALLOWED`
  (`pull_request`, `push`, `schedule`, `workflow_dispatch`), so `pull_request_target`, the comment
  and review events, `workflow_call`, `repository_dispatch` and every case variant or look-alike
  fail; a missing or repeated `on:`, a flow mapping, anchor, alias, tag or block scalar on it, a
  multi-line flow list, a top-level merge key, complex key or flow mapping, a tab, and a list mixed
  with a mapping fail closed.
- (WH2) every `actions/checkout` step (owner and name in any case) has a `with:` block mapping
  holding exactly one `persist-credentials: false` at its own indent, key and value bare and
  lowercase (missing, `true`, quoted, an expression, `False`, a second spelling of the key, a merge
  key, an alias, or the text only nested under another input or in a block scalar fail), because
  otherwise the job token stays in `.git/config` for every later step; a checkout `uses:` the reader
  cannot place in one step fails closed.
- (WH3) no `token:` or `ssh-key:` key (any case, quoted or not; a comment does not count) in a
  checkout step.
- (WH4) no `secrets` reference anywhere in a workflow, comments included (`WORKFLOW_SECRETS`, the
  pattern of `LIGHTHOUSE_CREDENTIALS`).

`WORKFLOW_TRIGGERS_ALLOWED`, `PUBLIC_TREE_EXEMPT`, `PUBLIC_IMAGE_DIRS`, `PUBLIC_FIXTURE_MEDIA` and
`PUBLIC_FIXTURE_MEDIA_DIRS` are pinned in `tests/fixtures/literals/allowlists.tsv`.

## Self-test

Self-test: the fixtures `guard/fail-public-*`, `pass-public-*`, `fail-wf-*`, `pass-wf-hardened` and
`pass-wf-document-start`, plus `guard_public_runner` in `selftest.sh`, each row in its own temporary
git work tree (or on one workflow text, through a direct call): one row per member of every flagging
set, the members written out in the runner rather than read from the code (the 15 record keys in
both placements and their fullwidth, zero-width and upper-case spellings, with a row that requires
them to equal the schemas' union; the five mail suffixes in lower and upper case and behind further
dots; the five image signatures outside, inside and beside `assets/` and `static/`; the fixture
media exemption per member; the four allowed triggers in four forms; fifteen denied triggers in four
forms; each character of `WORKFLOW_BAD_CHARS` the reader names), one per form the readers take or
refuse, the staged-blob cases (a record, an image, a retired slug and a page key staged and then
overwritten on disk) and the review's repro workflows (`guard-public/<row>`, `guard-wf/<row>`, each
counted by its `/table` line); `wiring/guard-public-tree-called` and
`wiring/guard-workflow-hardening-called` run the real `cmd_guard` with recorders in place of both
functions.
