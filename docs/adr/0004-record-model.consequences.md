# ADR-0004: Record model: Consequences

A file of [ADR-0004](0004-record-model.md), which lists all of them.

## Consequences

- Validity of a record lives in the schema and in rules R4 to R15. `docs/agents/record-rules.md` lists every rule, and each rule has a fail fixture. PR 2 rewrites about 60 existing fixture cases to the new schema, so each fails for its one defect only.
- Every name in record text with a dot is written defanged, and a moderator reads two kinds of weak point: odd-looking vendor names, and `[.]` carrying no ownership information. Methodology says so (PR 4).
- The moderator declares every attacker-owned host in `artifacts.domains`, because R15 compares only that list. IPv6 literals in record text are not detected.
- Each record costs more moderator work: a state and a "What was checked" list on every name.
- The `lighthouse` workflow, its path filter, the Lighthouse page set and every `check.sh` workflow timeout are re-derived in PR 4. PR 4 writes the measured inputs and the resulting minutes into the Numbers table above.
- `check.sh` gains a second tree and is slower. The final local line stays `LOCAL PASS, HTML validation and reflow not run (CI only)`.
- The labels of D6, D7 and D10 live in `data/labels.toml` and, independently, as constants in `tools/sitecheck.py` (PR 3, PR 4). A wording change needs both, so it shows up in a safety-net diff.
- Every other fixed string of the templates lives in `data/labels.toml` too (part 13, PR 7), so a PR that changes it is a content PR and gets the operator's D7 wording review.
- The data licence (issue #19), search (M4), real records (M5) and the report form (issue #13) are outside this ADR. Search builds its index from the same records, and render rule 9 covers any index file it adds.
- If issue #13 lands an ADR first, this ADR takes the next free number and every reference to it shifts.
