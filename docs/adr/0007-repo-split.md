# ADR-0007: Repo split, a public code repo and a private records repo

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0007. A citation names a part, a section or a row, never a file: find it here.

- [Status and Context](0007-repo-split.status.md)
  - Context
- [Part 1](0007-repo-split.part-01.md)
  - Decision
  - 1. Two repos
- [Parts 2 to 5](0007-repo-split.parts-02-05.md)
  - 2. Fresh public history
  - 3. Intake: code public, data private
  - 4. Public-tree guard and workflow hardening (PR B)
  - 5. Records mode and the pin rule (PR C)
- [Parts 6 and 7](0007-repo-split.parts-06-07.md)
  - 6. Private CI budget
  - 7. SPEC location: public only
- [Numbers](0007-repo-split.numbers.md)
  - row: Included private minutes
  - row: Billing read
  - row: November headroom
  - row: Billing rounding
  - row: Records-mode job T(R)
  - row: Records-mode region cells (REFLOW_WIDE_REGION_CELLS)
  - row: Chrome start stall
  - row: Private lighthouse job
  - row: Jobs per event
  - row: Cost per merged records PR
  - row: Pin bump
  - row: Private links-external
  - row: Private records-mode Lighthouse
  - row: Other private repos
  - row: Capacity
  - row: Private timeout of check, links-external, lighthouse build
  - row: RECORDS_MAX
  - row: Seconds on the records pass line
  - row: Private timeout of lighthouse
  - row: Pin requests
  - row: app_id
  - row: Placeholders
  - row: Interaction limit
  - row: Log retention of the archive
  - The records-mode job T(R)
  - The private timeout
- [Consequences](0007-repo-split.consequences.md)

## Status

Accepted, 2026-11-16 (operator, Replikanti/interviewscam#38, STOP 1). Amends SPEC D4 and D5, §5, §9 and §11. The four decisions of STOP 1:

1. **History rebuilt fresh, by rename.** The public code repo of 2026-11-10 became the private, archived `Replikanti/interviewscam-site-history`, and a new `Replikanti/interviewscam-site` starts from one import commit (part 2).
2. **Intake: code public, data private** (part 3).
3. **No month-end wait.** Replikanti/interviewscam#38 closes once its four PRs are merged, on an operator read of the billing web UI taken at closing time (part 6).
4. **Workflow hardening.** The public guard also fails on risky workflow constructs, and the records repo reuses the same rule set (part 4).

One deviation from the approved plan, recorded on Replikanti/interviewscam#38 (operator, 2026-11-16): the archive keeps a log retention of 90 days, not 400 (Numbers, "Log retention of the archive").

Implementation: this ADR and the SPEC edits (PR A); the public-tree guard and workflow hardening in `tools/sitecheck.py` (PR B); the records mode of `tools/check.sh` and the pin rule (PR C); the private records pipeline (PR D, in the private repo). None of PR B, PR C and PR D is merged when this ADR is accepted. Parts 4 and 5 become checks with PR B and PR C. The private side of parts 1, 5 and 6 (the closed private layout, the private workflows with their pinned `ref:` lines, pin bumps, the private timeouts) exists only from PR D; until then the private repo still holds the old full tree, and its Actions stay disabled.
