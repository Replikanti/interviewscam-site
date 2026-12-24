# ADR-0006: Report and correction form: Parts 5 to 9

A file of [ADR-0006](0006-intake-form.md), which lists all of them.

### 5. Fields per channel

These names are load-bearing (PR 2 and PR 3 read them). `channel` is a hidden field, `report` or `correction`.

- `report`: `scam_alias` (required; `name` until 2026-11-14, see `autocomplete` below), `contact_start`, `details` (required), `headers`, `email` (required, STOP 1 decision 3), `files`, `website`.
- `correction`: `page_url` (required; it must parse with the WHATWG URL parser to the origin `https://interviewscam.com` and hold no `White_Space` at all, because a copied page URL has none and the parser would percent-encode an inner space and carry a second URL into the subject: fix round 1 of PR 2), `request` (required), `own_name` (checkbox, value `yes`), `email` (required), `files`, `website`.
- The set is closed: an unknown field, or a single-value field sent twice, gets `#not-accepted`.
- Lengths are counted in UTF-16 code units after CRLF and CR become LF. That is the unit HTML `maxlength` uses, so a value within `maxlength` is never refused as too long.
- **The WebKit `maxlength` count (PR 3 obligation from fix rounds 11 and 12 of PR 2; made exact and measured in PR 3).** WebKit is reported to enforce `maxlength` in grapheme clusters, not UTF-16 code units. The check, in a WebKit engine: insert 10,000 × U+1F600 (20,000 units) into `details` with `document.execCommand('insertText')`, an editing path (not a `.value` assignment, which `maxlength` does not constrain in any engine; WebDriver Send Keys inserts no non-BMP character, measured by the review of PR 2 on 2026-11-13, so it is no editing path here either); the value the form would submit must hold exactly 10,000 units. Fewer means a void run, in which the insertion did not happen as intended, and the run is repeated: "at most 10,000" would also pass a run that inserted nothing (PR 3, delta review 12 of PR 2). More is the second case below. Filling a field only up to its cap cannot tell the two counts apart: 5,000 × U+1F600 is 10,000 units and 5,000 clusters, within the cap either way. It is a one-time local measurement recorded in the PR 3 body, not a CI check, so it adds no CI dependency (D3, ADR-0003). **Measured on 2026-11-14 (PR 3):** WebKitGTK 2.54.1 (the operator's machine), a bare `WebKit.WebView` on a private headless Wayland display, the built `/report-a-scam/` of PR 3 served on loopback: the value the form would submit held exactly 10,000 UTF-16 units (5,000 code points), twice, with `validity.tooLong` false. So this engine counts UTF-16 code units, as the bullet above states, and the second case does not arise in it. Its limit: WebKitGTK shares the engine's form-control code with Safari but is not Safari, and Safari itself stays unmeasured. If a WebKit engine lets more units through than the cap, over-cap text is a second case in which the Worker refuses what the browser accepted; then the bullet above, the **Why** below and the Worker's comment on its length count are corrected (a re-pin), and the `/not-sent/#too-long` copy tells the reporter what to do: shorten the text, or send it by mail to the address the page shows (part 6 closure). PR 3's `/not-sent/#too-long` copy already says that.
- A required value is empty when nothing is left after trimming Unicode `White_Space` plus U+200B, U+2060 and U+FEFF.
- `email` must match the HTML "valid e-mail address" grammar, the one the browser uses for `type="email"`, and be at most 254 characters.
- **`autocomplete` (fix round 1 of PR 3).** PR 2's `INTAKE_FIELDS` set `autocomplete="off"` on the six visible text controls (`name`, `contact_start`, `details`, `headers`, `page_url`, `request`), with no reason written down; the evident one was to keep a scam's name and a report's text out of the browser's autofill history. The review of PR 3 measured what it costs: after a refusal (`#missing-field`), going Back from `/not-sent/` in Chrome's form-restoration path (no back/forward cache) emptied all six while `email` came back, and with only those attributes removed all came back; WebKit's own source resets `autocomplete=off` controls even on a page-cache restore, so every iOS browser would lose the text on each Back. The result pages tell the reporter to go back, correct one field and send again, so the whole form has to come back. So the six take no `autocomplete` attribute; the honeypot keeps `off` (part 3 step 5) and `email` keeps `email`. What autofill may now keep on a shared browser profile is a scam's name, a contact channel, a description and a URL of this site, which is the smaller harm than a report lost on Back. Render rule 18 pins the attribute's absence on each of the six. *Amended 2026-11-14 (M5b, before the Worker's first deploy):* on a local preview of the production build, Chrome offered in the field then named `name` the values typed into other sites' `name` fields, because browser form history is keyed by the field name, and for most people that list holds their own name, which a reporter could send as the scam's. So the field is renamed `scam_alias`, a name without `name` in it that other sites' forms do not commonly use, its label no longer says "Name", and this one field takes `autocomplete="off"`; the other five keep none. The cost: its one short value can come back empty on Back, and `required` keeps the form from sending until it is typed again. Render rule 18 pins `off` on it.

**Why:** a closed set and fixed caps give each field one meaning the moderator can rely on and bound the mail. The reply address is required because the operator acknowledges every submission and identity-dependent requests wait for the answer (part 8); without it such a request could never be verified. Counting as the browser counts and validating as the browser validates means the server refuses what the browser's own validation accepted in one case only (PR 3 measured WebKitGTK counting UTF-16 code units, the bullet above; Safari itself is unmeasured): a required field that holds nothing but whitespace or invisible characters, which HTML `required` lets through (it fails only an empty value) and the Worker answers with `#missing-field`.

**Rejected:** an optional reply address (decision 3: an unverifiable request); free-form extra fields (no fixed meaning, unbounded mail).

### 6. Responses

- Every outcome the Worker's code decides is a `303 See Other` to `https://interviewscam.com/sent/` or `https://interviewscam.com/not-sent/#<id>`; 303, not 302, because a POST must become a GET.
- The `<id>` comes from a closed set: `too-large`, `too-many-files`, `not-an-image`, `missing-field`, `too-long`, `bad-address`, `bad-page-url`, `too-many-attempts`, `paused`, `not-accepted`, `error`.
- The redirect target is covered by `form-action 'self'`, whether or not a browser applies `form-action` to redirects.
- Headers: `Cache-Control: no-store` and `Referrer-Policy: no-referrer`. No `Set-Cookie`, ever.
- A method other than POST gets `405` with `Allow: POST` and an empty body. A POST to another path, or to any host but `intake.interviewscam.com`, gets `404` with an empty body (the host since fix round 5 of PR 2: a route or domain on another host then reaches neither the limiter nor the mail).
- Any exception the code catches gets `#error`; the code itself never answers 500 and never shows a stack trace.
- The Worker holds no copy: `/not-sent/` explains each case, says that chosen files must be picked again after going back, and always shows the address as plain text.

**Outcomes that never reach the Worker's code** (Context), each answered by a Cloudflare page that shows neither the address nor `/not-sent/`:

- Error 1102: the request ran over the CPU limit, or over the memory limit of its isolate, which concurrent requests share (Numbers, "Memory per max-size request").
- Error 1027: the account's daily Worker requests on Workers Free are used up (part 3).
- The WAF rule's block response, for a sixth request in 10 s from one address.
- `413` for a body over the zone plan's limit (100 MB on Free), far above `INTAKE_MAX_BODY`.

Closure: the form pages show the address as plain text next to the submit button, with one sentence that says to send the report there if sending fails (PR 3 copy, under the D7 wording review). The browser's Back button returns to that page from any of these errors. PR 4's live test records which of these pages it met.

**Why:** the Worker then emits no text at all. Every word a reporter reads from the Worker lives on a static page of the site, under `literals`, `render`, the HTML checker and Lighthouse, and the D7 wording review covers it like any other page. Where Cloudflare answers instead, the form page itself already carries the way out.

**Rejected:** a Worker that renders its own result pages: text outside every check, served from a second origin with its own CSP. Custom Cloudflare error pages: text outside every check, served by Cloudflare instead of the site.

### 7. Mail

- `from: intake@interviewscam.com`, no `to` (the binding's `destination_address` applies; superseded by the Status amendment of 2026-11-14: `to` is the binding `EMAIL_TO`), `replyTo` the validated `email`.
- Text only, no HTML part.
- Subject: `Report: <name>`, `Correction: <page_url>`, or `Correction, own name: <page_url>` when `own_name` is set, so the SPEC §6 hide-first case stands out in the mailbox. The subject uses the raw submitted value, after the stripping below, not the WHATWG serialization of the URL: percent-encoding can grow a non-ASCII path up to 9 characters per code point, which would break the 998-character bound of `page_url` (Numbers).
- Subject values are stripped of C0 and C1 controls, bidi controls (U+202A to U+202E, U+2066 to U+2069) and zero-width characters (U+200B to U+200F, U+2060, U+FEFF), and whitespace is collapsed. Then they get the body's scheme rewrite (below), which keeps the length, so the 998-character bound holds (fix round 1 of PR 2: a report name carried a live URL into the subject).
- The body keeps the reporter's text verbatim with two changes, and lists the original file names (part 4) under the same two changes. The single-line fields (`scam_alias`, `contact_start`, `email`, `page_url`) and the file names also have every `White_Space` character replaced by a space: a browser strips line breaks from text, email and url inputs, so only a hand-made request sends one, and on its own line it could forge a label line such as `Own name: yes` (fix round 1 of PR 2 replaced TAB and LF; fix round 2 widened it to the whole set, because U+0085 is a line break to line-splitting readers and U+2028 and U+2029 are mandatory breaks in UAX #14, so a mail view can start a new line at each). C0 controls other than TAB and LF are removed. URL schemes are rewritten: `http://` becomes `hxxp://`, `https://` becomes `hxxps://`, `ftp://` becomes `fxp://`, case-insensitively and idempotently, and a header line states that rewrite.

**Why:** the subject lines match the ones the email channel already asks for, so both channels sort alike. The scheme rewrite makes a pasted live URL inert in the operator's mail client. Bare domains stay; that is no new gap, because today's email channel delivers them the same way and the page asks for defanged text (D8).

**Rejected:** an HTML part (markup from reporter text in the operator's client); defanging bare domains in the mail (a heuristic that changes evidence and still misses forms; the page instructs reporters instead).

### 8. Verification before acting (D7; STOP 1 decision 3)

A typed reply address is unverified: anyone can type anyone's address, while an emailed report's sender is at least checked by its provider. So the reply address is required on both forms, and the moderator acknowledges every submission by replying to it.

**Notices, identity and independence (operator decision, STOP 2, 2026-11-11: approved as drafted).** It keeps decision 3's reply requirement and narrows what the reply gates.

- **A notice whose substance can be checked is acted on, answered or not.** A notice that a page is wrong in a way the moderator can check against the record's own evidence and cited sources is reviewed on its merits whether or not the requester answers the acknowledgment. Examples: a wrong artifact, a wrong D6 state, a source that does not say what the page cites it for, a live attacker URL. The outcome goes to the given address. Who sent it does not change what the evidence shows, and D7's hosting basis rests on acting on notices.
- **The reply gates only identity-dependent requests**, where the outcome depends on who asks:
  - a person's own name (the SPEC §6 hide-first rule);
  - a request that relies on being the named company, verified by a reply from an address on the company's own domain or by other evidence;
  - a request under data protection law (GDPR Art. 12(6) lets the controller ask for proof of identity);
  - the standing to have one's own report or evidence withdrawn.
- **The own-name hide is bounded.** The name is hidden at once, before the review. If the requester has not answered within 28 days of the receipt of the request (Numbers), the request is decided as not verified and the name returns. A further unanswered request for the same name does not hide it again; an answered one does. A verified request goes on to the review the SPEC describes.
- **Independence is judged by the evidence, not by addresses.** A form report counts toward `independent_reports` only after the reporter answers. An answer proves control of an address, nothing more: one person with ten mailboxes can answer ten times. So reports count as independent only when their evidence is independent: different received messages (different sending servers or dates in the headers), different contact messages or invitations, screenshots that are not copies of each other. Reports that share their evidence, or that the moderator links by wording, files or timing, count once. The count stays the moderator's D7 judgment, and the D7 label states only the count.

**Why:** D7 publishes nothing without review, and the count of independent reports is a public claim. A competitor must not remove a record by typing someone else's address, which the identity gate prevents, while a precise notice about a checkable error must not wait on a reply that may never come, because the page stays up during review either way and the evidence decides. The 28-day bound keeps an impostor's hide short and keeps the decision inside the one month the controller has to answer (Numbers).

**Weak points:** a third party's address typed into the form receives one neutral acknowledgment. One person who captures separate evidence of separate contacts still counts as several reporters, because those are several real contacts. An impostor can hide an active persona name once, for at most 28 days.

**Rejected:** acting on an unanswered identity-dependent request (a forged requester); ignoring an unanswered notice whose substance is checkable (a correct notice would never be acted on); counting answered addresses as independent reports (one person, many mailboxes); an unbounded hide (an impostor hides a name for good); a verification link or auto-reply sent by the Worker (it would make the Worker a mail relay for any address typed into the form; Consequences).

### 9. The endpoint origin under D9 and SPEC §8

The endpoint is first-party: a subdomain of the site's own registrable domain, run by the same controller. A form submission is a navigation the visitor starts, like `<a href>`, not a request the page makes. D9 and §8 ("none in the built site") therefore hold unchanged.

**Condition:** "run by the same controller" holds only while the operator is the only member of the shared Cloudflare account with rights over Workers, because any such member can change the Worker's code and read submissions (part 10 (b)). The cutover checks it (part 12 step 2). If another member holds Workers rights, the cutover stops until those rights are removed or scoped away from Workers; if that cannot be done, the endpoint is code a third party can change, D9's first-party claim fails, and the account decision goes back to the operator.

- No page fetches anything from the intake origin; every request-scan rule of `site` keeps refusing it.
- Only `<form action>` may name the intake origin, only as exactly `INTAKE_ACTION`, and only on the two intake pages (PR 3).
- `params.csp` `form-action` is exactly `'self' https://intake.interviewscam.com`. `'self'` stays for the Home search form, which submits GET to `/a-z/`.

**Why:** D9 protects visitors from requests they did not ask for and from code a third party can change. A submit they press, to the site's own domain, on code only the operator can change, is neither. Pinning the one action on the two pages keeps every other page exactly as strict as before.

**Rejected:** loosening `leaves_origin` for the intake origin (every request-scan rule would admit it); a wildcard or a path in `form-action` (wider than the one origin the form needs).
