# ADR-0012: Files under `docs/` that an agent loads whole

## Status

Accepted, 2026-12-24 (Replikanti/interviewscam#100). The operator decided on 2026-12-24 that every markdown file an agent reads has to load whole in both tools. How that is done was decided by the planner under the operator's standing rule for this project. The PR that added this ADR also split the SPEC and ADR-0002 to ADR-0009. It added the check, which `check.sh` runs in the step `instruction files`, with its self-test, and the readers of part 5.

## Context

- **The limit exists, but not for these files.** `docs/agents/` holds files of at most 32,768 bytes, and `check.sh` fails on a larger one ([ADR-0002](0002-check-toolchain.md) part 9). `docs/SPEC.md` and the ADRs were left out.
- **Eight documents are over it.** Measured on `192dfc87` (2026-12-24): the SPEC has 47,407 bytes, ADR-0003 203,748, ADR-0004 335,559, ADR-0005 117,453, ADR-0006 128,755, ADR-0007 79,529, ADR-0008 50,803 and ADR-0009 50,964. ADR-0002 has 32,186, which is 582 under the limit.
- **An agent does not see what it has not seen.** Both tools cut a large file without a word (ADR-0002 Numbers). A rule in the part that was cut is a rule nobody follows.
- **The files grow with almost every PR.** Between `8e772b07` and `192dfc87`, nine commits inside 24 hours, ADR-0004 grew by 40,053 bytes.
- **They are cited everywhere, and the citations cannot be reworded.** 2,672 lines in 534 files cite an ADR by its number, and 588 lines in 316 files cite the SPEC. They name a part, an amendment, a section or a row of Numbers. Some stand in files pinned by SHA-256, and the records repo links to `docs/SPEC.md` by URL.

## Decision

### 1. Every file under `docs/` has at most 32,768 bytes

It holds for every file, whatever its folder, name or suffix, and everything under `docs/` that is not a directory is a regular file.

**Why:** an agent opens any of these files the same way, so the limit of `docs/agents/` has the same reason here. "Every markdown file" would need a definition of markdown, and each spelling it forgets (`.MD`, `.markdown`, no suffix, a dot file) is a file nobody holds. Today one file there is not markdown, a font licence of 4,396 bytes, and it fits.
**Weak point:** a large file that no agent has to read, such as an image, could not be put under `docs/`. None is there, and `assets/` or `static/` is the place for one.
**Rejected:**
- *Reading by section*, as `AGENTS.md` advised: it does not bound a read. Seven blocks under a single heading are over the limit themselves, the largest with 103,101 bytes, and one table row of ADR-0004 has 37,781.
- *Cutting old text away*: these are records. A decision that lost its reason cannot be reviewed.

### 2. A long document is an entry and its parts

The document stays at its path as a regular file, the **entry**. Its text moves into **parts** in the same folder, named `<entry without .md>.<key>.md`, for example `0004-record-model.part-05a.md`. The key is what a citation names: a part, a range of parts, Numbers, Status. The dot in front of the key is what tells a part from an ADR of its own.

The entry lists its parts as Markdown links and under each of them the headings, the amendments and the titles of the Numbers rows it holds, without their values. The rows of a table under a sub-heading of Numbers are not listed, only the sub-heading is, because that is what a citation names. The list is made of bullets. A part starts with a line that leads back to the entry. The entry and its parts, read in the order of the list, are the document, and all of them together are "ADR-0004".

**Why:** a citation, a link and the records repo's URL still open the right file, and the entry leads from there to the text in one step. A row's title without its value stays true when the number is derived again.
**Rejected:**
- *A folder per ADR*: the 33 relative links inside the ADRs would break, the entry could not stay where it is, and a test that reads `docs/adr/NNNN-*.md` (part 5) would not see the parts.
- *A new ADR number for each part*: 2,672 lines cite the old ones, and a part is not a decision of its own.
- *A table as the list*: the tests of part 5 count the table rows that name a constant, so the list would be a second row.
- *Front matter in the parts* that names the entry: guard rule PT2a refuses it in a tracked file.
- *A generated index file*: a second list that has to be kept true, and one more step for the reader.

### 3. The check holds the sizes and the lists

`docs_check <root>` in `tools/check.sh` prints one finding per line and fails when:

- `docs/` is missing, empty, a symlink, or cannot be read whole;
- something under it is neither a directory nor a regular file, cannot be read, or has more than `INSTRUCTIONS_DOC_MAX` bytes;
- a file with a dot before its suffix is not linked from its entry, the file named up to the first dot in the same folder;
- an entry or a part links to a file of its own document that does not exist;
- an ADR is not linked from `docs/adr/README.md`, or any other file is not linked from `AGENTS.md`, whatever its folder;
- there is a folder in `docs/adr/`;
- two ADRs have the same number, one finding for each such number.

Two folders are exempt from the links. The names in `docs/agents/` are held by `instructions_check`, and one defect should not be reported twice. `docs/licenses/` holds licence texts, which are there because the licence asks for it, and no agent has to read them. The sizes hold in both.

A link is an inline Markdown link or a reference definition (`[label]: target`), in angle brackets or not, with or without a title and a fragment. An inline link is closed on the line it starts on. A definition starts its line, after the marks of quotes and list items if there are any, and nothing but a title follows its target. The target is resolved from the folder of its file, so `x.md`, `./x.md` and `../adr/x.md` are the same link. A URL, an absolute path and a path that leaves the repo are none. One inside a code span does not count, which `instructions_unquoted` decides as for `AGENTS.md`. The self-test suite `docs-files` proves the function, one row per case.

**Why:** a part that is named nowhere reaches no agent. That is the defect the size limit is there to prevent, and ADR-0002 part 9 met it already. The rule for the ADR index and `AGENTS.md` catches a part that somebody names with a hyphen in place of the dot, which would otherwise look like an ADR or a document of its own, and a part in a folder of its own. A folder in `docs/adr/` and a number used twice are refused because of part 5: a test that reads an ADR by its number would miss the files in the folder, and would read two ADRs as one. The function is separate from `instructions_check`, so that the rows and the messages of the suite `instructions` stay as they are and each finding names the ADR it comes from.
**What it holds:** drift by a session that means well, as in ADR-0002 part 9. A hostile edit is what the review is for.
**Weak points:**
- The check compares file names. Whether the list describes a part correctly, and whether it names a new amendment or row, is for the review. A title that is missing costs a reader one `grep`; a file that is missing would never be found, so only that one fails.
- A link in a fenced block counts, because `instructions_unquoted` reads a fence like any other text. Only a document that hides its own list on purpose would use that. A reference definition counts also when no text uses its label, and where Markdown reads none, inside a paragraph or a code block.
- A link in another form is not read: an HTML `<a>`, a target with a parenthesis outside angle brackets, or a link that runs over a line break. Reading them needs a Markdown parser, and no document uses them for a file of its own. A part that is listed only in such a form fails as not linked. A missing file that is named in such a form is not reported.
- A target is taken as it is written, so `%20` and a backslash escape are not decoded. A part that is listed only in such a form fails as not linked. The name as written is no file, so the check reports it as missing, also when the file that is meant is there; only an escape before the first dot of the name hides that the link is about the same document, and nothing is reported.

**Rejected:**
- *Sizes without the lists*: see Why.
- *A rule in `sitecheck guard`*: the guard protects what builds into the site, and this is repository hygiene. It would have to stop at roots without these files and need its own allowlists, for no stronger result.
- *A Python file or a `sitecheck` subcommand*: `check.sh` already has the constant and the reader of code spans, and the rest is what `find`, `wc` and `grep` do.
- *Rust*: about 100 lines would bring a toolchain, a crate and a build step into a repo that has none.

### 4. Where new text goes

- An amendment goes to the end of the text under its own heading, in the last file that holds it. A Numbers row goes next to its neighbours when that file has room, else to the end of the last Numbers file. A Status paragraph goes into the file that holds Status. The same PR adds the heading, the amendment or the row's title to the entry's list.
- Text that does not fit starts a new file after the one that is full. Nothing that is already written moves.
- A document that comes near the limit and has no parts yet is split in the PR that would pass it.

`docs/adr/README.md` holds these rules for the author of a PR ("Long documents").

**Why:** the PR that is over the limit is about something else, so its author needs a rule and not a design. Text that never moves twice keeps `git blame` and an open PR's merge simple. **Rejected:** balancing the parts again when one is full (each time every open PR that edits the document gets a conflict in text it did not write).

### 5. A test reads an ADR by its number, all files

A test that compares a constant with an ADR reads every file `docs/adr/NNNN-*.md` as one text. It requires exactly one table row whose first cell names the constant ("Download retry options" for `FETCH_RETRY_ARGS`), whatever value or wording the row has, and compares the value in it. A row is a line whose first character after any spaces is `|`. `SEARCH_GZIP_LEVEL` has no row of its own; its value is read from the one sentence that gives it, which must stand there once. This holds for the six tests under `tests/reflow/` that read ADR-0003 or ADR-0007, for `search-oracle/tables` (ADR-0005) and for `fetch/retry-values` (ADR-0002).

**Why:** a test that is pointed at one part guards only that part. A second row for the same constant in another part would be a second truth nobody compares. The files are taken by their number and not from the entry's list, so a file nobody listed is counted too. **Rejected:** taking the first match, as `search-oracle` did: with several files it does not say that there is another. Counting only the text that carries the value ("`SEARCH_PARTIAL_CAP` 5 entries"): a second row in other words is not counted. **Weak point:** Markdown also takes a row without the pipe at its start, and a table inside a quote. Such a row is not counted. No Numbers table is written that way, and a constant whose only row were written so would fail as missing.

### 6. The split is made by a script that stays out of `main`

The documents are split by a script that cuts at listed headings, amendments and table rows, and compares the words of the old files with those of the new ones. When `main` moves before the split is merged, the split is not merged with it but made again. The script stays on a branch that is not merged, until the PRs that were open at the split are carried over with it.

**Why:** nobody can review a million bytes of moved text by reading it, but anybody can run the script again and compare. **Rejected:** moving the text by hand (no proof that nothing is lost, and every change on `main` in the meantime starts it over); keeping the script in `tools/` (it is used for one move, and everything in `tools/` is a safety net that needs upkeep); one PR per document (each takes a `check` run of 92 to 166 minutes on a branch that must be up to date, and a PR that edits five of the documents would be carried over five times).

## Numbers

| Number | Derivation | What breaks at another value |
|---|---|---|
| 32,768 bytes a file (`INSTRUCTIONS_DOC_MAX`, part 1) | The three cuts measured or documented in ADR-0002 Numbers apply to any file an agent opens, not only to `docs/agents/`: the 40,000 bytes Codex returns of one command's output, and the 40,000 characters and 25,000 tokens of Claude Code. When a command prints the file, the 7,232 bytes left under the first cut are for what it prints around it. One constant for both checks, so a file does not change its limit with its folder. | Above 40,000: the reader gets a part of the file without a word. Lower: more files for one ADR, and one topic needs several reads. |
| 21,504 bytes for the last file of a block, at the split (part 6) | Leaves 11,264 bytes (11 KiB) for amendments. Measured on 2026-12-24 over the 53 commits up to `192dfc87` that changed the SPEC or an ADR, a block being the text under one `##` or `###` heading: an existing block grew 222 times, by 599 bytes in the median, 6,468 at the 90th percentile, 9,231 at the 95th and 15,633 at most. 6 of the 222 were larger than 11,264, and such a one starts a new file (part 4). A target of the script, not a rule of the check. | Higher: one of the next PRs has to open a file. Lower: more files at once, for growth that may not come. |
| 30,720 bytes for a file that another of its block follows, at the split (part 6) | New text does not go there (part 4), only a pointer such as "*Replaced by ...*", so 2,048 bytes stay free. A target of the script too. | Higher: a pointer can pass the limit and force a cut in old text. Lower: more files for nothing. |

## Consequences

- A PR that amends the SPEC or an ADR also edits the entry's list, and now and then it opens a file. The check fails when it forgets the file, the review when it forgets the line.
- A reader opens the entry and then one part, two reads in place of one that was cut.
- A constant's row may stand only once in all files of an ADR, also in an example.
- The number of an ADR alone names its files, so no file in `docs/adr/` may carry the number of another ADR. The check holds it (part 3).
- Every new kind of file under `docs/` is held from its first commit.
- `AGENTS.md`, `docs/adr/README.md` and `docs/agents/` describe the layout and the check from the PR that splits the documents.
