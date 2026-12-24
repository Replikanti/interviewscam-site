# Mutation sweeps and `selftest.sh --only`

Read this before you run a sweep, write a mutant file, use `selftest.sh --only`, add a self-test
suite, or change `tools/mutate.py`, `tools/mutate.sh` or `mutation-sweep.yml`.

## Mutation sweeps ([ADR-0008](../adr/0008-mutation-sweeps.md))

A sweep proves a safety net by mutation: each mutant is a find and replace on a tracked file, run
against the self-test suites that should kill it. Sweeps run only through `mutation-sweep.yml` on
GitHub's runners; the local machine only starts a run, downloads its results and merges them. Never
run `tools/mutate.py shard` or a sweep locally (the shard refuses to run outside a
`workflow_dispatch` job).

Recipe (ADR-0008 part 9):

1. `git switch -c sweep/<pr>-<impl|qa>-r<round> <PR head sha>`, add
   `tests/mutants/<pr>-<impl|qa>-r<round>.jsonl`, scrub the staged diff, commit, push. Sweep
   branches are never merged; QA branches from the PR head on its own.
2. `gh workflow run mutation-sweep.yml -R Replikanti/interviewscam-site --ref <branch> -f
   mutants=<path>`.
3. Find the run whose `headSha` is the pushed commit (`gh run list -R Replikanti/interviewscam-site
   --workflow mutation-sweep.yml --branch <branch> --event workflow_dispatch --json
   databaseId,headSha`) and wait for it in the foreground (`gh run watch <id> --exit-status`, or
   poll `gh run view <id> --json status,conclusion`).
4. `gh run download <id> -R Replikanti/interviewscam-site -D <dir>`, then
   `python3 -I -B tools/mutate.py merge <dir>`: the merged `results.tsv` in file order on stdout; on
   stderr `mutate: sweep of <sha> with <mutant file> (sha256 <digest>)` and `mutate: M mutants: k
   killed, s survived, i invalid, t timeout; e killed by another row (expected=no); complete` (exit
   0; an `expected=no` kill is still a kill, read its log), or `INCOMPLETE` (exit 1) on a missing or
   duplicate shard, mixed commits or mutant files, a row in the wrong shard, a duplicate or unknown
   id, a mutant without a verdict, or a shard whose `meta.txt` has a `shortfall` line (the problem
   repeats it).
5. Cite the run URL in the PR or QA comment, then delete the sweep branch.

## The mutant file

The mutant file (part 3): JSON Lines, ASCII only (other characters as `\uXXXX`), LF only, a final
LF, no blank line; one object per mutant with `id` (`^[a-z0-9][a-z0-9._-]{0,99}$`, unique), `suites`
(distinct suite names, or exactly `["*"]` for the whole self-test), `edits` (a non-empty list of
exactly `file`, `find`, `replace`; `file` a tracked regular UTF-8 file at `HEAD` in plain relative
form, `find` non-empty and unlike `replace`), optional `expect` (the row names that should kill it)
and `note`.

Duplicate keys, `NaN`, `Infinity` and wrong types fail the whole file (exit 2 in every shard). Each
edit must match exactly once, overlapping matches counted, in the text the earlier edits left, or
the mutant is INVALID.

## What a shard runs

What a shard does (`tools/mutate.py`, parts 5 to 8): it takes mutant i (0-based) when (i mod 20) + 1
is its index, adds a detached worktree of `HEAD` under `$RUNNER_TEMP/mutate/tree` and removes
`tests/mutants/` there in a throwaway commit of the tree's own (`drop_mutant_files`: the guard's
PT2a refuses a multi-line JSON Lines file, so `records-mode`, which runs the guard on a copy of the
tree, would fail on the mutant files; a mutant may not edit a file under `tests/mutants/`), runs one
unmutated control per distinct suite set (sorted) in order of first appearance with the remaining
deadline as its timeout, then each mutant with `bash tools/selftest.sh --only <suites>` in its own
session, within the budget B = 2 × T_control + 220 s; at the budget the whole process group gets
SIGKILL.

After every run the runner, a child subreaper, kills and reaps every process the run left
(`kill_strays`, also those in a new session or with a cleared environment), then `restore_tree`
compares the git state a run can write (`git_state`: common `config`, `info/`, `hooks/`, `shallow`,
alternates; the tree's `config.worktree`, `info/`, `commondir`, `gitdir` and `.git` file; replace
refs; global config files; every entry of the common `objects/` with size, mtime, ctime and inode,
`info/commit-graph*` and `info/packs` aside, because git does not verify a hash on read) with the
snapshot taken right after that commit (`Pristine`), refuses anything under `.tools/` that is not a
regular file or a directory (`tools_cache_problem`), clears skip-worktree and assume-unchanged bits,
detaches HEAD at that commit, runs `git reset --hard` and `git clean -ffdx -e .tools` (every call
with `core.hooksPath=/dev/null`, `core.fsmonitor=false`, no global or system config,
`GIT_NO_REPLACE_OBJECTS`), and checks HEAD, `git ls-files -v` (only `H`), the status and every file
of the tree byte for byte against the snapshot (`tree_content`); a stray alive after `STRAY_SWEEP_S`
(10 s), a changed git state (a mutant run that commits included) or a failed check makes that mutant
ERROR and the rest NOT-RUN, the reason in its log.

Trust boundary (ADR-0008 part 5): the runner itself (passwordless `sudo`: `/etc/gitconfig`,
binaries) is not defended; each shard runs on a fresh runner.

Verdicts: KILLED (exit 1 with a `FAIL` row; the killer is the first `FAIL` row's name, `selftest`
for a `FAIL:` line), SURVIVED (exit 0, no `FAIL` row), INVALID, TIMEOUT (past B, even after a `FAIL`
row; never a kill). A failing control makes every mutant of the shard VOID; a mutant that cannot
finish before the deadline D (`DEADLINE_S` = `JOB_TIMEOUT_MIN` × 60 − 60 s) is NOT-RUN; any other
outcome is ERROR. VOID, NOT-RUN and ERROR are no verdicts, and the shard then exits 1.

The artifact holds `results.tsv` (`id verdict killer expected shard seconds`; the killer escaped to
printable ASCII), `meta.txt` (commit, shard, mutant file and SHA-256, one `control` line per suite
set, a `shortfall` line when the deadline refused a mutant (how many are NOT-RUN, the first refused
one, the budget it needed, the elapsed time; also in the step summary and on stderr, ADR-0008 part
7; none after an ERROR stop), `deadline_s`, `complete`), a copy of the mutant file and `logs/` (one
log per control and mutant, `internal-error.log` after an exception); the step summary shows the
same table.

A mutant killed only by a suite it does not select reports SURVIVED (part 4), so every survivor is
read.

Self-test: the `mutate/<test>` rows run `tests/mutate/test_mutate.py` (stub repositories, a stub
`selftest.sh` driven by its target file, patched budgets and an injected clock), and
`mutate/unittest` fails on a failing exit, no case, a skip, an expected failure, an unexpected
success or a case line that does not count.

## Stop at the first failing row, and the watchdog

Every run of a shard has `SELFTEST_STOP_AT_FIRST_FAIL=1` in its environment
(Replikanti/interviewscam#47, ADR-0008 part 5 amendment): `reflow-search` then stops after its first
failing row (`FAIL reflow-search/table: stopped after ...`), so a killed browser mutant ends inside
its budget with the same killer row a full run reports first; a control or a survivor runs every
row. CI never sets it, so a red `check` still lists every failing row.

The `case-runner/<row>` lines (local and CI, stub modules, seconds) prove the stop and the per-row
catch of `search_cases_runner` (a command that raises any `Exception`, a `TypeError` as well as a
`KeyError`, is a named FAIL of its row, its message defanged by the real `show` of
`tools/sitecheck.py`, and the next row runs).

Every `reflow_search_runner` call of `case-runner` runs under a 60 s watchdog in its own session
(Replikanti/interviewscam#66, ADR-0008 Numbers), and a hang fails the row by name, its process group
killed and the later calls not run (`watchdog-kills-hang`, `watchdog-skips-after-hang`); the group
is also killed after a normal exit and when the watchdog gets SIGTERM or SIGHUP
(`watchdog-kills-after-exit`, `watchdog-term-kills-group`).

`REFLOW_ISOLATION_CASES` in `tools/selftest.sh` pins the cases of each `tests/reflow` module,
exactly (`reflow-isolation/case-pin`), counted per source file by unittest's loader in a child
process that reports over a pipe of its own (the deciding process never imports test code), each
case required to be defined in its file, not taken from the printed case lines that test code
controls, so a PR that adds or removes a case there updates its count in the same diff.

`tests/reflow/test_search_stop.py` (suite `reflow-isolation`, a fake DevTools client on
`reflow/pass-search`, no browser) holds case (8)'s stop at its first `(8a)` finding: one `(8a)` and
no tap after it, so going on to the next query fails a row instead of only costing time.

## `selftest.sh --only`

**Suite selection** ([ADR-0008](../adr/0008-mutation-sweeps.md) part 4,
Replikanti/interviewscam#40). `selftest.sh --only SUITE[,SUITE...]` runs only the named suites; a
suite is the first path segment of the rows it prints (the token after `ok   ` or `FAIL ` up to `/`,
a space or `:`, 75 on 2026-12-24 with `reflow-revealed` (Replikanti/interviewscam#80),
`reflow-region-records` (Replikanti/interviewscam#82),
`reflow-region-cells` (Replikanti/interviewscam#74), `site-element-state`
(Replikanti/interviewscam#73), `reflow-style` and `reflow-style-cells`
(Replikanti/interviewscam#63), `site-css-state` and `reflow-cells` (Replikanti/interviewscam#61),
`case-runner` (Replikanti/interviewscam#47), `site-preview`, `render-preview`, `records-meta`,
`preview-wrap`, `preview-image`, `preview-png` and `preview-fit`, `render-feed` added on 2026-11-25,
`fetch` on 2026-11-26, `site-charref` and `render-charref` on 2026-11-27, `site-legacyref` and
`render-legacyref` on 2026-11-27, `docs-files` (Replikanti/interviewscam#100) on 2026-12-24, plus
`selftest-only`).

Each fixture case and each block of rows after the fixture loop (`selftest_blocks`) is guarded by
`selftest_wants` with its suite; the three runners whose rows belong to two suites (guard-public and
guard-wf, pin and pin-extra, render-intake and site-intake) print them through `selftest_rows`,
which keeps only the selected suites' rows; their "runner did not finish" checks count only the
selected suites' rows (`selftest_ok_count`), so a failure only the partner suite sees stays out of
the selection, and the line names a selected suite (`selftest_suite`).

Under `--only` the rows stream to stdout as they finish and `tee` (a background job reading a FIFO,
waited for by its PID) copies them to a log, so a run stopped at a sweep's budget has already
printed its finished rows; the shell writes to the FIFO write-only, so a stdout reader that closes
early (`| head -n 1`) ends the run with SIGPIPE instead of a block on a full FIFO. In both modes
HUP, INT, TERM and PIPE stop `tee` with SIGKILL, remove the run's temp directory and raise the
signal again (`selftest_on_signal`), so a calling script such as `check.sh` still stops on Ctrl-C.

After the blocks the log is checked (`selftest_selection_check`): a row of an unselected suite
(`FAIL selftest-only: row outside --only`) or a selected suite with no row
(`FAIL selftest-only: --only <s> ran no rows`) fails the run with exit 2; `FAIL:`, `NOT RUN` and
detail lines are no rows.

The html and reflow invariants hold only when `html`, or `reflow`, `reflow-search`, `reflow-cells`,
`reflow-region-cells`, `reflow-revealed`, `reflow-region-records`, `reflow-style` or
`reflow-style-cells`, is selected. The last line reads `selftest (only a,b): N
passed, M failed, html fixtures run: x of y, reflow fixtures run: u of v`.

Usage errors exit 2 before any tool is fetched: a missing value, an empty list or name, a duplicate,
a name outside `^[a-z0-9][a-z0-9-]*$` (matched against the characters written out, so no locale lets
a look-alike, zero-width character or newline through), any other argument, a second `--only`.
Without `--only` the run and its output are unchanged, and `wiring/selftest-no-args` requires
`step_selftest` to run `selftest.sh` without arguments, so CI always runs every suite.

The `selftest-only/<row>` lines prove the usage errors, one and two suites end to end, an unknown
suite, and the check, the row filter and the suite fallback on synthetic output; `partner-pin`,
`partner-intake` and `partner-both` run the real `selftest_blocks` under `--only pin`,
`--only site-intake` and `--only pin,pin-extra` with stub runners that fail one partner row, so they
hold the finished checks at their call sites;

- `streams-rows` stops a nested `--only tokens` run (own session) with TERM after its first row:
  fewer rows than its cases, no summary, exit 143, no temp file;
- and `signal-stops-parent` sends SIGINT to the process group of a parent script that runs a nested
  `--only tokens` run: the parent dies of SIGINT and never reaches its next line;
- `pipe-closed` runs the real `selftest_main` with 50000 stub rows, started by Python with SIGPIPE
  at its default action (CI starts jobs with it ignored), into a reader that closes after the first
  row: death by SIGPIPE within 60 s and no temp file;
- and `term-ignored` starts a nested `--only tokens` run with SIGTERM ignored and sends it SIGINT:
  it dies of SIGINT within 30 s and leaves no temp file.

A mutant killed only by an unselected suite reports SURVIVED (ADR-0008 part 4).
