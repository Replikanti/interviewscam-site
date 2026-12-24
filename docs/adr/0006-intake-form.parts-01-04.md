# ADR-0006: Report and correction form: Parts 1 to 4

A file of [ADR-0006](0006-intake-form.md), which lists all of them.

## Decision

Plain HTML forms on `/report-a-scam/` and `/corrections/` POST (`multipart/form-data`, no JavaScript) to one first-party endpoint, `https://intake.interviewscam.com/submit`: a Cloudflare Worker on a Workers Custom Domain. The Worker validates the submission, rate-limits it through a Rate Limiting binding and a SQLite-backed Durable Object, both keyed by an HMAC of the client's IP prefix, and mails each accepted submission through a `send_email` binding fixed to the operator's verified address. It stores no submission and answers with `303` redirects to static result pages on `https://interviewscam.com`, so every word a reporter sees from the Worker stays under the existing `literals`, `render` and Lighthouse checks.

### 1. Intake path

Form, then the Worker at `https://intake.interviewscam.com/submit` (one path, `POST` only), then `send_email` with `destination_address`, then the operator's mailbox. No storage of submissions: no KV, R2 or D1, and no request body in any log. The Durable Object holds only rate-limit rows (part 11). No automatic issue: the operator files intake issues by hand after triage, as today.

**Why:** the mailbox is already where D5 and D7 keep raw evidence and reporter identity, so the form adds a channel into it and no second store of personal data. A Worker that also files an artifacts-only issue in the private repo would need a repo-write GitHub token stored at Cloudflare, and it would have to defang arbitrary reporter text (D8), which no Worker-side heuristic does reliably: a missed live URL in an issue is exactly what D8 forbids. That some unrelated Workers in the same account turn form submissions into GitHub issues changes neither reason; their pattern is not adopted.

**Rejected:**

- Email only: the operator's reasons against `mailto:` and against copying an address into another client (part 13).
- A Worker that writes R2 or KV: a second store of personal data next to the mailbox, with its own retention and access rules.
- Third-party form services: a request to a third party and its script or redirect on the site (D9).
- A same-origin path through proxied Pages DNS: Cloudflare would see every page view, and proxying changes how GitHub Pages issues its HTTPS certificate.
- A `*.workers.dev` hostname: a shared domain that is not the site's own, and Email Service needs the zone on Cloudflare DNS anyway.
- Cloudflare Pages Functions: it moves the site's hosting, which D4 decides.
- An automatic issue from the Worker: the two reasons above.

### 2. Language and runtime (STOP 1 decision 2)

A JavaScript ES module, `worker/intake.js`, one file, no imports except the runtime's `cloudflare:workers`. Tested under the pinned `workerd` release binary (PR 2).

**Why:** every API the Worker touches is a JavaScript API of the runtime: `Request.formData`, the Durable Object class, the Rate Limiting and `send_email` bindings and `crypto.subtle`. One reviewed file with no dependency graph is the pattern of the site's scripts (ADR-0005 part 5, one pinned source per script), and `workerd` is the open-source runtime that production runs, shipped as a single binary that needs no npm (D3).

**Rejected:**

- (a) workers-rs: its `worker-build` fetches esbuild from the npm registry, which D3 forbids on a developer machine, and its crate graph is far larger than a program of about 400 lines.
- (b) A std-only Rust core compiled to WebAssembly: a Durable Object class must be a JavaScript class and the runtime APIs above are JavaScript, so Rust would own only the byte and string checks, about 100 lines, behind a hand-written pointer and length interface. That adds a bug class the JavaScript version lacks, and the shipped binary is a file no review reads, against one reviewed, pinned source per script.
- (c) A Python Worker: its CLI `pywrangler`, needed to run one locally and to deploy it, requires Node (Python Workers docs, Context), which D3 forbids on a developer machine, and the runtime is CPython compiled to WebAssembly, a binary no review reads.
- (d) Miniflare or wrangler for the tests: npm (D3).
- Revisit trigger for Rust: the Worker starts parsing image formats, for example to strip EXIF metadata.

### 3. Anti-spam and quotas

D5 named Turnstile and D9 forbids third-party scripts; this part reconciles them: no widget. The checks run in this order, cheapest first, and each later one runs only when the earlier ones passed:

1. One WAF rate-limiting rule on the path `/submit`, before the Worker runs (Numbers).
2. `Origin`: absent, or exactly `https://interviewscam.com`. Anything else, `null` included, gets `#not-accepted`. A browser sends `Origin: null` for a cross-origin POST whose referrer policy is `no-referrer` or `same-origin`, so such a policy on the form pages would refuse every real submission. The site sets no referrer policy today (Pages sends no `Referrer-Policy` header, and no template sets one), so browsers use their default, `strict-origin-when-cross-origin`, and send `Origin: https://interviewscam.com`. **PR 3 obligation (fix round 1 of PR 2):** PR 3's render rule for the intake form refuses, on `/report-a-scam/` and `/corrections/`, a `rel` on the form that holds `noreferrer`, any `<meta name="referrer">`, and a `referrerpolicy` attribute on the form or a submitter. `hugo.toml` stays closed-world, so no config key can add one, and the PR 4 live test's real-browser submission proves the outcome.
3. A Rate Limiting binding keyed by the limiter key (part 11), a burst gate in front of the Durable Object. By the docs it costs no Durable Object request and no row written; PR 4 confirms that it is accepted on the account's plan and adds no Durable Object requests (part 12 step 9). If it is not available on Workers Free, the Durable Object limits alone, and the Durable Object requests per IPv4 address rise to the WAF's 43,200 per day, so 3 addresses can use them up; that stays inside option A's accepted exposure. That mode is explicit, never a silently missing binding (fix round 1 of PR 2): `tools/intake.py deploy --without-rate-limiter` uploads a `plain_text` binding `RATE_LIMITER_ABSENT` = `refused-by-cloudflare` instead of the Rate Limiting binding, `verify --without-rate-limiter` checks exactly that set, and the Worker skips the burst gate only when the binding is absent and that marker is present. With neither, every submission ends as `#error` (code `E_BURST_MISSING`), which `verify` and the live test report. The PR 4 body records which mode was deployed.
4. The per-client limit, the per-client daily mail cap and the global daily cap in one Durable Object, `IntakeLimiter` (Numbers). The Durable Object writes a row only for an attempt it counts: an attempt that arrives when the key's window is already full is refused after a read, with no write, so a refused source costs reads (5 million per day on Free), not rows written.
5. A honeypot field `website` inside a `<div hidden>`, read after the body is parsed. Any non-empty value, or a missing field, means no mail and a redirect to `#not-accepted`. The submission is rejected, not silently dropped, so a human who somehow fills it is told to use email instead; a silent drop could lose a D7 notice. Reflow case (10) holds its box away in every region cell, at 320, 341, 385 and 1280 CSS px, with the script running and with scripting off (Replikanti/interviewscam#74, [ADR-0003](0003-browser-checks.md) part 6).

**Why:** a form without a widget gets bot traffic, and every layer above costs the visitor nothing: the WAF rule stops a flood from one address before the Worker runs, the Origin check stops cross-site posts, the binding stops a burst from one network before it costs a Durable Object request, the per-client limit bounds the parsing one network can cause, the per-client mail cap stops one network from filling the global cap alone, the global cap bounds the mailbox, and the honeypot stops form-filling bots. Writing only counted attempts bounds the rows one key can write (Numbers), which the shared account's 100,000 rows per day on Free needs.

**Weak point:** a targeted attacker who reads the form defeats the honeypot and the Origin check; the limits then bound the damage per source, and the address on the form page stays as a channel (part 6). Many sources are not bounded by any per-source limit (below).

**Shared quotas on Workers Free (operator decision, STOP 2, 2026-11-11: option A).** On Workers Free the daily quotas are per account, so the intake and the unrelated Workers share them. With the bounds above (Numbers, "Quota bounds per source"):

- The 100,000 daily Worker requests: the Free WAF counts by IP, with no documented IPv6 prefix grouping, so it holds one IPv4 address to 43,200 requests per day, and three addresses (129,600) can use the quota up. One IPv6 host that rotates addresses inside its /64 is not held by the WAF at all and can use it up alone. The binding and the Durable Object run inside the Worker, so they cannot reduce Worker requests.
- The 100,000 daily Durable Object requests: one key (a /64 or a /32) causes at most 9,073 per day per Cloudflare location (8,640 through the binding, at most 288 `reserve()`, `refund()` and notice calls, and at most 145 alarm runs), so 12 keys in one location can use them up, and fewer when one source reaches several locations.
- The 100,000 daily rows written: one key causes at most 440 per day while sends succeed (1,016 if every send fails), so it takes 228 keys (99); the 5 million daily rows read run out first, at about 26 keys (Numbers).
- In the explicit no-binding mode (step 3 above) nothing sits between the Worker and `attempt()`, so one key's Durable Object requests follow its Worker requests: up to 43,200 a day for an IPv4 address held by the WAF (43,633 with its `reserve()`, `refund()` and alarm calls), so 3 addresses use up the 100,000 Durable Object requests, the same 3 that use up the Worker requests; one IPv6 host rotating inside its /64 is held by neither and uses up both alone. The Worker requests therefore stay the first limit (or a shared one), and option A's accepted exposure is unchanged (Numbers, fix round 2 of PR 2).
- The 50 daily mails: one key mails at most 3 per day, so it takes 17 keys to pause the form.

When a Worker or Durable Object quota is used up, the intake fails until 00:00 UTC (Cloudflare's Error 1027 page, or `#error` from the Worker, which fails closed when the Durable Object fails), and so do the unrelated Workers that need the same quota. No setting on Workers Free closes this: per-source limits cannot bound many sources, and the only IPv6-aware counting (the binding and the Durable Object) runs after the Worker request is already spent.

**Decision: option A.** The intake stays on Workers Free in the existing account shared with unrelated Workers, and the operator knowingly accepts the exposure above, the outage of the unrelated Workers included. The channel degrades and is not lost: the address stays as plain text on both form pages and on `/not-sent/`. Until milestone 6 the site has no public audience (Context), so a flood is unlikely to find the endpoint; that mitigation ends at the M6 Launch, and from then on the exposure is permanent.

If step 2 of the cutover finds the account already on Workers Paid (chosen for the unrelated Workers, not for the intake), the daily quotas do not apply and option B's flood cost applies instead; step 2 records which.

**Rejected (quotas):**

- **B. Workers Paid** ($5 per month for the whole account): no daily Worker request limit and no daily Durable Object limits, so a flood costs money instead of availability, and that cost is linear in the flood with no documented hard spend cap. Ten IPv4 sources held by the WAF for a whole month: 10 × 43,200 × 30 = 12.96 million Worker requests, 2.96 million over the included 10 million at $0.30 per million, $0.89; and 10 × 8,640 × 30 = 2.59 million Durable Object requests, 1.59 million over the included 1 million at $0.15 per million, $0.24; about $1. One IPv6 host rotating inside its /64 at about 100 requests per second for a month (an assumed rate, so an estimate): 100 × 86,400 × 30 = 259.2 million Worker requests, 249.2 million over the included 10 million, $74.76, so about $75, plus CPU time over the included 30 million CPU milliseconds at $0.02 per million (about $4.60 if each refused request takes 1 ms, also an estimate); its Durable Object requests stay bounded per key by the binding. The operator chose a loss of availability over an open-ended bill.
- **C. A dedicated Free Cloudflare account for interviewscam only:** at $0 it would isolate the daily quotas from the unrelated Workers, confine the account-wide deploy token to this site and make the member condition of part 9 hold by construction. The operator rejected it to keep the existing account (STOP 1 amendment, confirmed at STOP 2).

**Rejected (anti-spam):**

- Turnstile, reCAPTCHA and every other widget: a third-party script (D9).
- The Rate Limiting binding as the only limiter: approximate, per location and limited to 10 or 60 s periods, so it cannot express an hourly limit or a daily cap. It stays as a burst gate.
- KV counters: eventually consistent, so parallel requests read a stale count.
- A JavaScript proof of work: the form must work without JavaScript.
- Counting refused attempts with a write (the plan's first form): one source held by the WAF to 43,200 attempts per day would write up to 129,600 rows (insert, delete and alarm), more than the account's 100,000 on Free.

### 4. Uploads

PNG, JPEG, GIF and WebP only, detected by their magic bytes:

- PNG: `89 50 4E 47 0D 0A 1A 0A`.
- JPEG: `FF D8 FF`.
- GIF: `GIF87a` or `GIF89a`.
- WebP: `RIFF`, 4 bytes, then `WEBP`.

The client's MIME type is ignored, and its file name never names the attachment: each file is re-attached as `evidence-<n>.<ext>` with the detected type. The mail body lists each original file name as context for the moderator, with the body's control stripping and scheme rewrite (part 7), cut to 100 characters (Numbers). A count cap and a total size cap (Numbers), no per-file cap. A file part with an empty file name and size 0 (the browser's "nothing chosen" part) is ignored. The page tells reporters to send PNG or JPEG.

**Why:** screenshots are the evidence D7 asks for. Detection by bytes, not by the client's claim, keeps executables and documents out of the operator's mailbox. The total bounds memory, CPU and message size; a per-file cap would only reject one large screenshot that the total admits. SVG is excluded because it is active content. HEIC and AVIF are excluded because they are not screenshot formats and the operator's mail client may not render them.

**Rejected:** a per-file cap (above); accepting any type the client names (a renamed executable passes); SVG (active content).
