# interviewscam

Community registry of fake job-interview scams that target developers (interviewscam.com).

This repo holds the site's code, checks and design records; the records themselves live in a private repo, which builds the site from this code once its records pipeline lands ([ADR-0007](docs/adr/0007-repo-split.md)).

The MVP is specified in [docs/SPEC.md](docs/SPEC.md). That file and the files it lists are the source of truth, and anything not written there is not agreed.

To build and check the site locally, run `bash tools/check.sh`; prerequisites and details are in [docs/agents/local-check.md](docs/agents/local-check.md). The rules for working on this repo, for agents and people alike, are in [AGENTS.md](AGENTS.md).
