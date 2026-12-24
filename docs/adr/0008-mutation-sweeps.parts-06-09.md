# ADR-0008: Mutation sweeps on GitHub-hosted runners: Parts 6 to 9

A file of [ADR-0008](0008-mutation-sweeps.md), which lists all of them.

### 6. Sharding: 20 literal jobs

`mutation-sweep.yml` holds the jobs `shard-1` to `shard-20`, identical except their index, which the runner reads from `GITHUB_JOB`. Mutant i of the file (0-based, file order) runs in shard (i mod 20) + 1.

**Why:** the guard allows a run step only as `bash tools/<name>.sh [--flag]...` and refuses `env:`, so a matrix leg could not learn its index without relaxing ADR-0007 part 4; literal jobs need no change to the guard. Round-robin spreads the mutants of each suite over all shards, so a file that lists the browser mutants together still balances. **Rejected:** `strategy.matrix` (above); contiguous blocks (a block of browser mutants would land on one shard); fewer or more shards (Numbers).

### 7. Results and the local merge

Each shard uploads its own artifact `shard-<k>`: `results.tsv` (`id verdict killer expected shard seconds`), `meta.txt` (commit, shard, mutant file and its SHA-256, the controls, the deadline), a copy of the mutant file and one log per control and mutant, and it writes its table to the step summary. After `gh run download`, `python3 -I -B tools/mutate.py merge <dir>` checks that all 20 shards are there, of one commit and one mutant file (content and path), every mutant in its shard, none VOID, NOT-RUN or ERROR and every `expected` value consistent with its verdict, and prints the merged table in file order. On stderr it first names what was swept (`mutate: sweep of <sha> with <mutant file> (sha256 <digest>)`), then the counts, among them the KILLED mutants whose killer is not one of their `expect` rows (`k killed by another row (expected=no)`).

A mutant the deadline refuses (part 8) is NOT-RUN, never a verdict, and the shard says why: one `shortfall` line in `meta.txt`, the step summary and stderr (`<n> of <m> mutants NOT-RUN: <id> needs <B> s after <elapsed> s, deadline <D> s`, the first refused mutant and its own budget), and `merge` repeats it as a `shortfall` problem of that shard, so the reader sees that a re-run on the same runner cannot help. An `ERROR` stop (a runner fault) writes none. (Replikanti/interviewscam#62)

**Why:** the merge takes under a second and runs no suite, so it costs the local machine nothing. A KILLED with `expected=no` is reported but does not make the sweep INCOMPLETE or the exit code non-zero: some selected row failed on the mutant while the control on the same runner was green, so it is a kill; whether it is the kill the mutant aims at (or a check that fires earlier, or a flake) the reader checks in the mutant's log, and failing the merge on it would turn a complete sweep into a re-run that cannot change a verdict. **Weak point:** the run page shows 20 shard tables, not one. **Rejected:** a merge job in the workflow, which needs `actions/download-artifact` outside the job `lighthouse` of `lighthouse.yml`, a guard exception against ADR-0003 part 2.

### 8. Budgets, the shard deadline and the job cap

Per mutant the runner waits B = 2 × T_control + 220 s, T_control the measured time of the shard's control for that suite set. A shard starts a mutant only if elapsed + B ≤ D, the shard deadline, and marks the rest NOT-RUN; so the runner ends cleanly before the job cap, and `timeout-minutes` only ever fires on a hang of the runner itself. The cap follows the method of ADR-0003 part 5: the factor times the slowest green shard job, rounded up to a 5-minute step as in ADR-0004's bucket rule. D = cap − 60 s. Derivations: Numbers.

**Why:** the budget scales with what the same runner just measured, so a slow runner gets longer budgets instead of false TIMEOUTs. **Rejected:** a fixed per-mutant timeout (a browser suite takes 450 s, a static one 120 s); no deadline (the job cap would cut a shard mid-mutant, and its artifact would lose every row).

### 9. Process: sweep branches

1. `git switch -c sweep/<pr>-<impl|qa>-r<round> <PR head sha>`, add `tests/mutants/<pr>-<impl|qa>-r<round>.jsonl`, scrub the staged diff, commit, push.
2. `gh workflow run mutation-sweep.yml -R Replikanti/interviewscam-site --ref <branch> -f mutants=<path>`.
3. Find the run whose head is the pushed commit (`gh run list --workflow mutation-sweep.yml --branch <branch> --event workflow_dispatch --json databaseId,headSha`) and poll `gh run view <id> --json status,conclusion`.
4. `gh run download <id> -D <dir>`, then `python3 -I -B tools/mutate.py merge <dir>`.
5. Delete the sweep branch once the run URL is in the PR or QA comment. Sweep branches are never merged.

QA branches from the PR head on its own, with its own mutant file, so its sweep is independent of the implementer's. The acceptance of the second PR: a census with one mutant per suite (a one-word edit of a prose line in `README.md`, every mutant SURVIVED with every control green, and the union of the control rows equal to the rows of that PR's `check` log), at least 100 browser mutants of `assets/js/search.js` on `reflow-search` and about 100 static mutants of render rule 17 on `render-report`, the two sets each run twice on the same ref with equal `id`, verdict and killer columns.

Acceptance results (sweep branches of Replikanti/interviewscam-site#15, merged with `mutate.py merge`):

- Static, 102 mutants of render rule 17 on `render-report`: runs 44481716552 and 44482987513, each complete with 97 KILLED and 5 SURVIVED, and equal `id`, verdict and killer columns.
- Browser, 100 mutants of `assets/js/search.js` on `reflow-search`: runs 44481385987 and 44485388046, each complete with 79 KILLED, 16 SURVIVED and 5 TIMEOUT, and equal columns.
- Census, 44 suites: run 44481370238 on the first head was INCOMPLETE (3 VOID in shard-2, the `records-mode` control failing on the mutant files, part 3); after the shard tree dropped `tests/mutants/`, run 44493610140 (the second PR's head 632dd6c plus the census file) was complete: 44 SURVIVED, all 44 controls green (`records-mode` and `tree` included), and the union of the control rows equal to the 4234 distinct rows of that head's `check` log (44493601253). The settle step of part 5 (review fix round 1) changes how every run of a real suite ends: the runner becomes the subreaper of orphaned processes, kills what a run leaves and restores the tree to its commit. So the census ran once more, on 07ce054: run 44506997675, complete, 44 SURVIVED, all 44 controls green, the union of the control rows equal to the 4242 distinct rows of that head's `check` log (44507002321). The pristine snapshot of review fix round 2 adds one more way a clean run of a real suite could fail its control (a git state the suite itself writes), so the census ran a third time, on 9c5caf3: run 44523039116, complete, 44 SURVIVED, all 44 controls green, the union of the control rows equal to the 4244 distinct rows of that head's `check` log (44523039966). The object-store snapshot of review round 3 could fail a clean control if a suite wrote objects in the shard tree, so the census ran a fourth time, on 0b48c08: run 44572401985, complete, 44 SURVIVED, all 44 controls green, the union of the control rows equal to the 4245 distinct rows of that head's `check` log (44572404508).
- Only the census was run again after these fixes. The static and browser sets were not: their verdicts were equal across two runs each, and the shard-tree fix changes only whether the tree holds `tests/mutants/`, which no static or browser mutant edits and which neither `render-report` nor `reflow-search` reads, and the settle step and the pristine snapshot change nothing a clean run of those suites does (the censuses show every control green with them); the runner's own tests cover them (`test_shard_tree_drops_mutant_files`, `test_tree_restored_after_commit`, `test_tree_restored_after_skip_worktree`, `test_strays_killed_across_sessions`, `test_restore_ignores_settings_a_run_could_write`, `test_git_state_written_by_a_run_ends_the_shard`, `test_tools_cache_must_hold_only_files_and_dirs`).

**Why:** a branch per sweep ties the run to one commit and one reviewed file, and two agents never share one. **Rejected:** sweeping on the PR branch itself (a mutant file in the PR diff, and every sweep push would re-run `check`).
