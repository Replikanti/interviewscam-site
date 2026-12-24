# ADR-0006: Report and correction form

This document is split into files that an agent loads whole ([ADR-0012](0012-document-files.md)). In the order of this list they read as one document, and all of them together are ADR-0006. A citation names a part, a section or a row, never a file: find it here.

- [Status](0006-intake-form.status.md)
- [Context](0006-intake-form.context.md)
- [Parts 1 to 4](0006-intake-form.parts-01-04.md)
  - Decision
  - 1. Intake path
  - 2. Language and runtime (STOP 1 decision 2)
  - 3. Anti-spam and quotas
  - 4. Uploads
- [Parts 5 to 9](0006-intake-form.parts-05-09.md)
  - 5. Fields per channel
  - 6. Responses
  - 7. Mail
  - 8. Verification before acting (D7; STOP 1 decision 3)
  - 9. The endpoint origin under D9 and SPEC §8
- [Part 10](0006-intake-form.part-10.md)
  - 10. Source, pinning and deploy
- [Parts 11 to 13](0006-intake-form.parts-11-13.md)
  - 11. Privacy and logs
  - 12. DNS and Email Routing cutover order (SPEC §9)
  - 13. Why no mailto:
- [Numbers, file a](0006-intake-form.numbers-a.md)
  - Numbers
  - row: Total upload cap INTAKE_MAX_UPLOAD_BYTES
  - row: Upload cap floor
  - row: File count cap
  - row: Text units, worst case
  - row: Mail text bound
  - row: Original file name in the mail body
  - row: INTAKE_MAX_BODY
  - row: scam_alias, contact_start
  - row: details, request
  - row: headers
  - row: page_url
  - row: email
  - row: Per-client limit
  - row: Window bound
  - row: Rate Limiting binding
  - row: Rate Limiting namespace_id
  - row: Per-client daily mail cap
  - row: Quota bounds per source
  - row: IPv6 key
  - row: IPv4 key
  - row: Global cap
  - row: LIMITER_KEY
  - row: Limiter row lifetime
  - row: Daily mail row lifetime
  - row: WAF rule
- [Numbers, file b](0006-intake-form.numbers-b.md)
  - row: CPU threshold
  - row: Memory per max-size request
  - row: Measurement key-days
  - row: Token validity
  - row: Own-name hide without an answer
  - row: workerd pin and compatibility_date
  - row: Logs retention
  - row: Security Events retention
  - row: Forwarder kept after the switch
  - row: Lighthouse page count
  - row: DS wait
- [Consequences](0006-intake-form.consequences.md)

## Status

Accepted, 2026-11-11 (operator, Replikanti/interviewscam#13 STOP 1: decisions 1 to 3 as recommended; decision 1 amended to an existing Cloudflare account shared with unrelated Workers). The three decisions:

1. DNS, Workers and Email Routing at Cloudflare, in an existing account shared with unrelated Workers (the operator's), instead of a new account (parts 1, 10 and 12).
2. The Worker is JavaScript, one file with no dependencies, tested under the pinned `workerd` binary, not Rust (part 2).
3. A reply address is required on both forms. A correction or removal is acted on, and a form report counts toward independent reports, only after the requester answers the acknowledgment; the SPEC §6 own-name rule still hides the name first (parts 5 and 8).

STOP 2 decisions of the operator, 2026-11-11 (Replikanti/interviewscam#13, on PR 1):

- **Part 3, shared quotas: option A.** The intake stays on Workers Free in the existing account shared with unrelated Workers. The operator knowingly accepts that a flood from several sources (a few IPv4 addresses, or one IPv6 host rotating addresses inside its /64) can use up the account's shared 100,000 daily Worker requests until 00:00 UTC, which also takes the unrelated Workers down. The plain-text address on the pages stays the reporters' fallback. Options B (Workers Paid) and C (a dedicated Free account) were rejected (part 3).
- **Part 8, notices, identity and independence: approved as drafted**, with the 28 days of the own-name hide counted from the receipt of the request.

Changes SPEC decision D5 (report intake) and adds one sentence to D9; edits SPEC §6 (Report a scam, Corrections and removal, Privacy), §8 (the CSP sentence), §9 (DNS, mail, accounts, the Worker deploy rule), §10 and §11. The implementation lands in sequenced PRs under the milestone Replikanti/interviewscam#13: this ADR and the SPEC edits in PR 1; the Worker, its tests and the deploy tool in PR 2; the forms and the check changes in PR 3; the DNS and mail cutover, the live test and the privacy page in PR 4.
