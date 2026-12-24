# ADR-0002: Check toolchain: Parts 8 and 9

A file of [ADR-0002](0002-check-toolchain.md), which lists all of them.

### 8. Download retries: a fixed delay inside a bounded window

Every download of `tools/fetch-tools.sh` (`fetch_verified`: hugo, lychee, workerd) runs `curl -q --fail --silent --show-error --location` with `FETCH_RETRY_ARGS` (`--retry-all-errors --retry 19 --retry-delay 3 --retry-max-time 55 --max-time 40`), then `--proto =https --tlsv1.2`. `-q` comes first, so no curlrc of the user (a `limit-rate`, say) changes the schedule. The `.part` file of an earlier run is removed before the download, and a curl that ends without a file or with an empty one fails the download (`-s`, so the run ends with that diagnosis and not with a SHA-256 mismatch against the pin): curl 8.18.0 answers a `Retry-After` that passes the retry window with one request and exit 0, without an output file (measured on a loopback server, 2026-11-26); when an earlier attempt broke off mid-body (exit 18, retried under `--retry-all-errors`), curl truncates the `.part` to 0 bytes before the next attempt, and the same `Retry-After` then ends curl with exit 0 and an empty file (200 with `Content-Length: 100000` and 1,000 bytes sent, then a 503 with `Retry-After: 3600`: 2 requests, exit 0, 0 bytes; same server and date). With `--fail` an error answer writes no body, so after exit 0 the `.part` is either missing or empty when it is not the download. The runner's curl makes the same one request and exits 22 (`fetch/retry-after-bound` on the first sweep of this part), so the check covers the exit 0 case and the exit status is not asserted. The SHA-256 check is unchanged: on every run, before any extraction, the download deleted on a mismatch. Values and what breaks at others: Numbers.

Data:

- Before this part, `--retry 3` with curl's backoff (1, 2, 4 s) gave up about 19 s after the first attempt, and without `--retry-max-time` curl honours any `Retry-After` (a 503 with `Retry-After: 3600` was still waiting at 60 s), so the old schedule had no time bound.
- Outage E1, private run 42046723238 (lighthouse `build`, 2026-11-05): hugo's first attempt got a 504 after 11.07 s, the retries at +1, +2 and +4 s got instant 504s, and the self-test's own fetch got 4 more: 504s for 27.21 s on that runner (14:37:06.16 to 14:37:33.37), end unknown. The concurrent `check` job (run 42046723255) downloaded the same file in 8.94 s.
- Outage E2, private run 42578942757 (`check`, 2026-11-09): a 504 after 11.23 s, then instant 504s until 18.39 s, then `fetch-tools: FAIL`, and every later step failed on the missing binary. The self-test's fetch started 21.79 s after the first attempt and succeeded (hugo, 21,121,058 B in 10.47 s, 2.02 MB/s). E2 lies inside GitHub's incident of 2026-11-09 05:10 to 08:15 UTC, when 38.5 % of release downloads timed out, 76 % in the 5-minute peak 07:40 to 07:45. On 2026-11-08 08:43 to 12:29 UTC 46.1 % of release asset downloads failed. Both incidents hit unauthenticated requests.
- 12 of 12 failed attempts in E1 and E2 were 504, in one shape: one slow failure (11.07 s, 11.23 s), then fast ones (the 1, 2 and 4 s gaps measured 1.05, 2.05 and 4.06 s, so a fast 504 costs about 0.05 s).
- The 30 latest green `ci.yml` runs (public): hugo 0.21 to 1.02 s, lychee 0.08 to 0.34 s, workerd 0.30 to 1.25 s. Archives: hugo 21,121,058 B, lychee 7,626,970 B, workerd 44,721,625 B.
- Of the 78 failed runs across the three repos, one more is a fetch outage: public run 45530979139 (`check`, 2026-11-25), where seven nested `docker pull`s of the Nu Html Checker image (the self-test's `selftest-only` rows run `fetch-tools.sh` again) failed on registry timeouts for at least 113 s, although the job's own pull had succeeded and the image was present. No job's first pull failed.

**Why:** a short upstream outage is the one download failure seen, and a job that fails its fetch fails every later step. A fixed delay, not curl's exponential backoff: in the observed shape an attempt is cheap, and the number of attempts inside the window is what beats a per-request failure rate. `--retry-all-errors`, because an outage can also show as a reset, an empty reply or a refused connection, which curl does not retry by default. `--max-time` bounds a hung attempt, so the worst case of a download is a sum of the three values.

**The Nu Html Checker pull** (`fetch_vnu`, CI only) is skipped when `docker image inspect` finds the pinned reference: a digest names one content, and a runner's daemon serves only its own job. That removes the requests that failed on 2026-11-25; a job's first pull is unchanged.

**Cost:** a permanent error (a removed pin URL) now fails after less than 98 s per download instead of at once. A link below 1,118,041 B/s (8.94 Mbit/s) cannot fetch workerd inside one 40 s attempt; there the archive is downloaded by hand and placed at `.tools/cache/<sha256>-<file name>`, where it is verified like any cached download.

**Weak points:**

- An outage in which every attempt fails slowly (11.23 s each) gives 5 attempts in the window, and at the 76 % peak 0.76^5 = 25.4 % per download, 58.4 % of jobs, fail. Both outages seen had the mixed shape; covering the all-slow one needs a window that the private 15-minute caps cannot hold at 16 records (Numbers).
- `--max-time` is pinned by value only (`fetch/retry-values`): a behaviour row for a hung attempt would cost 40 s per run.
- One GitHub incident can slow `api.github.com` and the release downloads together, so the pin step's worst case (70 s) and that of the three downloads (294 s) come as one event on top of the job. The private 15-minute caps hold that pair up to 23 records, and together with both Chrome launch windows up to 16, where the `records-repo` step stops the registry (`RECORDS_MAX`, ADR-0007). They do not hold it when a dead source in `links-external` comes on top of all that (Numbers, caps row).
- The private records CI keeps the old flags until its next pin bump.

**Rejected:**

- Today's flags: 4 attempts in about 19 s fail 70.4 % of jobs at the 76 % peak and 12.9 % at 46.1 %, and a `Retry-After` has no bound.
- curl's exponential backoff with a larger `--retry`: the gaps double, so a 55 s window holds only about 6 attempts.
- An Actions cache of the archives: no workflow restores one (ADR-0003 Consequences), and a cache miss still downloads.
- A mirror of the toolchain: a new upload path to maintain and to trust.
- Authenticated downloads: records mode unsets the job token before `fetch-tools` (ADR-0007 part 5), and the token adds a secret to a step that needs none.
- Raising the private caps to fit a longer retry window: they are derived from the job's own time (ADR-0007 Numbers) and metered, so the schedule is sized to fit them. Replikanti/interviewscam#88 raised them from 10 to 15 minutes for the growing registry, not for this schedule, and at 16 records the three downloads still have only 301 s (Numbers, caps row).

### 9. Instruction files: a small `AGENTS.md`, `docs/agents/` and a size check

The rules an agent works by stand in `AGENTS.md`, which it gets on every request, and in `docs/agents/*.md`, which it reads whole when a task needs one. `CLAUDE.md` is the one line `@AGENTS.md`. `instructions_check <root>` in `tools/check.sh` holds that layout and prints every finding:

- `AGENTS.md` is a regular file, not empty, of at most 16,384 bytes.
- `CLAUDE.md` is a regular file that is byte for byte `@AGENTS.md` and one newline.
- `docs/agents/` holds at least one entry, and only regular `*.md` files, each of at most 32,768 bytes.
- `AGENTS.md` names every file there as `docs/agents/<name>.md`, and names none that does not exist.
- `AGENTS.md` has no at-sign path outside backticks. A code span is read as Markdown reads it, across a line break but not past the end of its block. A fenced block counts as outside, which is stricter than Claude Code.

`check_main` runs it on the repo root as the step `instruction files (sizes, map)`, right after the guard, together with `docs_check`, which holds every file of `docs/` ([ADR-0012](0012-document-files.md)). Records mode prints it as `NOT RUN (records mode)`, because the green check of the pinned commit holds it, so it costs no private second. The self-test suite `instructions` proves the function and `wiring/instructions-step` the step.

**Why:** the old `CLAUDE.md` had 345,356 bytes on 2026-12-23. Codex reads no `CLAUDE.md`, and Claude Code 2.1.356 gave an agent the first 38 % of it (130,427 of the 343,430 bytes at `8e772b07`, 1M context window), so most of the rules reached nobody who was meant to follow them, without a word from either tool. A limit that is only written down does not hold: at `8e772b07` 46 of the 53 commits on `main` had touched the file. The check asks for more than sizes for two reasons. A file that is split later and not named in `AGENTS.md` reaches no agent, which is the same defect again. An at-sign path in `AGENTS.md` makes Claude Code load that file into every request, so the size limit would hold and mean nothing. `CLAUDE.md` stays as a pointer because Claude Code reads an `AGENTS.md` by itself only when no `CLAUDE.md` stands in the working directory or above it.

**What it holds:** drift by a session that means well. A hostile edit of the instruction text is what the review of the PR is for, so a form that needs a hostile author is not a gap of this check.

**The self-test cases** are built in a temp directory, one row per case, not committed under `tests/fixtures/`: Claude Code loads a `CLAUDE.md` it meets next to a file it reads, so a committed case would feed its test text to an agent. The rows write the sizes as literal numbers, so a changed limit fails them.

**Weak points:**

- A code span ends at a blank line, a fence, a heading, a list item or a table row that starts with a pipe. A stray backtick can still pair with one past another kind of block boundary (a table row without a leading pipe, raw HTML), and an at-sign path between the two passes. A balanced code span is cut the same way when it is wrapped so that its next line only looks like a block start, with a pipe or a number like `12. ` at its front: an at-sign path later on that line can pass, and one inside the span is refused.
- The check compares names. Whether the map sends a reader to the right file, and whether a rule is still understandable after a cut, is for the review.

**Rejected:**

- A rule of `sitecheck guard`. The guard protects what builds into the site; this is repository hygiene. The rule would have to stop at roots without `tools/sitecheck.py` (the pass fixtures of the guard hold no instruction files), and would add pinned allowlists and wiring rows for no stronger result.
- A `sitecheck` subcommand, for the same reason, and a Python file of its own: a process and a file for what `wc` and `cmp` do.
- Rust: about 50 lines would bring a toolchain, a crate and a build step into a repo that has none.
- Limits without the map and the at-sign rule: see Why.
