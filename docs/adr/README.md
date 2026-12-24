# Architecture decision records

An ADR records one decision from `docs/SPEC.md` §4, or one decision that the SPEC leaves to a milestone, together with the reason and the alternatives that lost. The SPEC rule applies: when a §4 decision is made or changed, the PR also adds or amends an ADR here.

## Numbering

Files are named `NNNN-slug.md`. The number has four digits so that lexical order equals numeric order. Numbers are never reused.

A long ADR is an entry, `NNNN-slug.md`, and its parts, `NNNN-slug.<key>.md` in this folder, for example `0004-record-model.part-05a.md` ([ADR-0012](0012-document-files.md)). The entry lists its parts.

## Template

Every ADR has these sections, in this order. In a long ADR they stand in this order over the entry and its parts together.

- **Status**: the state and its date, for example `Accepted, 2026-11-04`.
- **Context**: the facts that force the decision, with their dates and sources.
- **Decision**: what we do, stated so that a reader can check the repo against it.
- **Why**: the goal the decision serves, the data behind it, and its known weak point.
- **Rejected alternatives and why they lost**: each option that was considered, with the reason it lost.
- **Numbers**: every number the decision depends on (version, hash, timeout, threshold). Each number has its derivation and what breaks at another value.
- **Consequences**: what the decision costs and what it obliges later work to do.

An ADR that records several decisions states Status, Context, Numbers and Consequences once. Under Decision it gives each part its own heading, and each part carries its own **Why** and **Rejected** lines.

## Long documents

Every file under `docs/` has at most 32,768 bytes, and `check.sh` fails on a larger one and on a part that its entry does not link ([ADR-0012](0012-document-files.md)). For new text in the SPEC or an ADR that is split:

- **Where it goes.** An amendment goes to the end of the text under its own heading (`### 5. ...`), in the last file that holds it, also when more headings follow in that file. A row of Numbers goes next to its neighbours when that file has room, else to the end of the last Numbers file. A paragraph of Status goes into the file `status`.
- **The entry's list.** The same PR adds the heading, the amendment or the title of the row to the list in the entry, under its part. The rows of a table under a sub-heading of Numbers are not listed, the sub-heading is. A title has no value in it, so it stays true when the number changes.
- **Text that does not fit** starts a new file after the one that is full: after `part-05f` comes `part-05g`, after a file without a letter the one with `-b`. Nothing that is already written moves. A new file starts with the title line and the line that leads back to the entry, as its neighbours do, and a new Numbers file repeats the two header lines of the table.
- **An ADR near the limit that has no parts yet** keeps its title, the list and the first paragraph of Status in the entry. Its later sections move into parts as they are.
- **Not allowed:** front matter, and a second table row that names a constant. Tests count such rows over all files with the ADR's number.

## Review rule

A review of a PR that adds or changes an ADR rejects it when a decision has no reason, when a rejected alternative has no reason for losing, or when a number has no derivation, or when the entry of a long ADR does not list what the PR adds. A number copied from another ADR needs its own reason here: "the other ADR uses it" is not a reason.

## Index

| ADR | Decision |
|---|---|
| [0001](0001-static-site-generator.md) | Static site generator: Hugo, standard edition |
| [0002](0002-check-toolchain.md) | Check toolchain: where each check runs and how it is pinned, download retries, instruction files and their size check |
| [0003](0003-browser-checks.md) | Browser checks: Lighthouse pin and isolation, score gate, trigger, reflow |
| [0004](0004-record-model.md) | Record model: D6 state on every name, defanged record text, URLs and persona names, feed, structured data, fixture build, Copy button |
| [0005](0005-search.md) | Search: keys from the feed, display from `/a-z/`, matching rules, result display, two pinned scripts, search checks |
| [0006](0006-intake-form.md) | Report and correction form: first-party intake Worker, anti-spam without a widget, uploads, mail, verification before acting, deploy and token scope in a shared Cloudflare account, DNS and mail cutover |
| [0007](0007-repo-split.md) | Repo split: public code repo and private records repo, fresh public history, intake code public and data private, public-tree guard and workflow hardening, records mode and pin rule, workflow identity, the private job set, private CI budget, SPEC location |
| [0008](0008-mutation-sweeps.md) | Mutation sweeps: GitHub-hosted runners only, std-only Python runner, mutant file, `selftest.sh --only`, controls and verdicts, 20 literal shards, local merge, budgets and deadline, sweep branches |
| [0009](0009-link-preview-cards.md) | Link preview metadata and cards: the Open Graph and Twitter card tags and their values, one closed RDFa exception, the preview checks; the site card drawn by Hugo with a pinned Noto Sans, its metrics table, layout and pixel check; the record cards in a later part |
| [0010](0010-data-licence.md) | Data licence: CC BY 4.0 for the records and the feed, scope, personal data and hidden names, removals, no warranty, the feed's `license` field, the render rule 13 tie |
| [0012](0012-document-files.md) | Files under `docs/` that an agent loads whole: 32,768 bytes a file, a long document as an entry and its parts, the check of sizes and lists, where new text goes, how tests read an ADR |
