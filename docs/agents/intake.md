# The intake: Worker, deploy tool, forms and result pages

Read this before you change `worker/`, `tools/intake.py`, `tests/worker/`, an `INTAKE_*` constant,
the report or correction form, `/sent/` or `/not-sent/`, and before you change render rule 18 or
reflow case (10). Only the operator deploys the Worker (`AGENTS.md`, Invariants). After a change of
the forms, the result pages, their labels or their content, copy the pages of `render/pass-intake`
again (`docs/agents/local-check.md`, the `render` fixture directories).

## The intake Worker ([ADR-0006](../adr/0006-intake-form.md), M5b)

**Source.** `worker/intake.js`, one ES module with no import but `cloudflare:workers`: the `fetch`
handler of `POST https://intake.interviewscam.com/submit`, the Durable Object `IntakeLimiter`
(tables `attempts(key, at, seq)`, `mails(day, key, n)`, `days(day, n, at)`, all `WITHOUT ROWID`, one
alarm at the earliest expiry; `days.n` above the cap holds the pause notice's state and `days.at`
the start of its latest try) and the pure helpers the probe calls.

A Worker's main module may export only handlers and classes (workerd refuses a string or number
export at startup), so `LIMITER_NAME` is not exported and `probe.js` repeats it.

The check order (ADR-0006 part 3): method, host and path (405 with `Allow: POST`, 404; any host but
`intake.interviewscam.com` is 404, fix round 5), `Origin`, the recipient binding `EMAIL_TO` (M5b PR
4a: missing, or not a string of at most 254 code units in the deploy prompt's grammar, is `#error`
with `E_RECIPIENT_BINDING`, before any limiter), the Rate Limiting binding, the limiter (per-client
limit and per-client daily mail cap, a refused attempt writes no row), `Content-Length` (missing or
above `INTAKE_MAX_BODY`: `#too-large`, the body unread), `multipart/form-data`, the parse, the
closed field set, the honeypot, the fields, the files (count, total, magic bytes), the global daily
cap (a notice mail on its first refusal of the UTC day, tried at most 3 times), `send()` with `to`
the value of `EMAIL_TO` (on failure the slot is refunded).

Every outcome the code decides is a `303` to `/sent/` or `/not-sent/#<id>` with
`Cache-Control: no-store` and `Referrer-Policy: no-referrer`, every failure of a binding or the
limiter is `#error`, and the only log lines are `intake event=<id>[ code=<E_...>[ cause=<C>]]`, the
cause only on the two send failures `E_SEND` and `E_NOTICE` (`sendCause`: the error's `code` when it
matches `E_[A-Z0-9_]{1,64}`, else its `name` when it matches `[A-Z][A-Za-z]{0,31}`, else `unknown`;
never the message, which names the address when the binding refuses a recipient).

Fix round 1: the daily caps count on the day the mail is sent (a fresh time after the body is read,
and the limiter never counts on a day older than the newest time it has seen; `reserve()` returns
that day and `refund()` takes it); an access deletes only its own key's expired rows; the subject
gets the body's scheme rewrite; `page_url` holds no `White_Space`; single-line fields and file names
stay on one line of the body (every `White_Space` character becomes a space, fix round 2);

a failed pause notice is reopened (`noticeFailed()`) and retried by the next refusal, at most
`INTAKE_NOTICE_TRIES` (3) tries per UTC day, recorded in `days.n` above the cap (fix round 2), a
sent notice recorded as final (`noticeSent()`) and a try in flight longer than
`INTAKE_NOTICE_STALE_MS` (60 s) counted as failed (fix round 3); a failure is reported with its own
try (`noticeFailed(day, noticeTry)`), a late success of any try ends the day, and the send and its
report run under `ctx.waitUntil` (fix round 4);

without the Rate Limiting binding the Worker needs the `plain_text` marker `RATE_LIMITER_ABSENT` =
`refused-by-cloudflare` (`INTAKE_BURST_ABSENT_*`), else `#error` with `E_BURST_MISSING`.

A part with an empty file name reaches `formData()` as the string `""` under workerd (measured),
which the Worker reads as the browser's "nothing chosen" part.

- **Constants.** The `INTAKE_*` block of `tools/sitecheck.py` is the single source of the intake's
  names and numbers (origin, action, sender, result pages, script name and tag, the fields per
  channel with type, required, cap and autocomplete, the image types, the file, size, limiter and
  cap numbers, the Rate Limiting binding and its `namespace_id`, the result ids, the recipient
  binding `INTAKE_RECIPIENT_BINDING`, `INTAKE_WORKER_SHA256`); the Worker repeats them and
  `test_constants_match_worker` proves the two equal. A change edits both, the ADR-0006 Numbers row,
  and re-pins.
- **Re-pin.** A Worker change updates `INTAKE_WORKER_SHA256` and the copy in
  `tests/fixtures/guard/pass-worker-pin/worker/intake.js`, so it is a `tools/` change with the
  safety-net review, and the operator redeploys it.

## The deploy tool

**Deploy tool.** `tools/intake.py` (`python3 -I`, standard library):

- `deploy` (uploads the script with its bindings `EMAIL` `send_email` with the prompted
  `destination_address`, `EMAIL_TO` `plain_text` with the same prompted address (M5b PR 4a),
  `LIMITER` `durable_object_namespace`, `RATE_LIMITER` `ratelimit` with
  `INTAKE_RATELIMIT_NAMESPACE_ID` and 6 per 60 s, `LIMITER_KEY` `secret_text` generated with
  `secrets.token_hex(32)` on the first deploy and `inherit` after; the migration
  `new_sqlite_classes` on the first deploy; the tag; Logpush off, no tail consumers, invocation logs
  off; `compatibility_date` = `WORKERD_COMPAT_DATE`; then the custom domain and `verify`),
- `verify` (the deployed bytes against the pin, exactly one module `intake.js` and an entrypoint
  header naming it, the settings (from M5b PR 4a `EMAIL_TO`'s text equal to the prompted address, a
  difference reported without either value; from Replikanti/interviewscam#42 item 5 a read-back key
  of any binding that is missing or `null` is reported as
  `<NAME>: the API returned no <key>, so verify cannot compare it`, never as a difference, and still
  fails verify), the custom domain, no zone Worker route covering the intake host in any form
  Cloudflare accepts (a leading `http://` or `https://`, capitals, a leading `*`), and
  - from fix round 2 the active deployment: exactly one version at 100 % with the `percentage`
    strategy, that version the latest upload, and its own bindings and compatibility date;
  - from fix round 3 a Durable Object code update of exactly `{"mode": "immediate"}` (an absent
    field fails, Replikanti/interviewscam#43; `deploy` makes that deployment explicitly after the
    upload: the version of the upload's own deployment, cross-checked with the versions list and
    required to be new since a read before the upload, at 100 % with `code_update_strategy`
    immediate, run after the domain and workers.dev steps; every failure after the upload, a
    transport error included, stops the deploy with no fallback and says what is live, and for a
    transport error on the deployment POST itself that its outcome is unknown), the compatibility
    date compared by its date part, a route read as a whole glob too, and the workers.dev route and
    Version URLs off, which `deploy` turns off;
  - from fix round 4 the script's custom domains, listed by `service`, exactly the intake hostname,
    `enabled` and with previews off, which `deploy` sets, and from fix round 5 in the prompted zone
    and with no environment but `production`; it prompts for the zone ID too);
- `--without-rate-limiter` on `deploy` and `verify` is the explicit no-binding mode and
  `live-test --target https://intake.interviewscam.com` (the live suite, 2.5 s apart).

It refuses (exit 2) under `CI` or `GITHUB_ACTIONS`, on a tree with uncommitted or untracked changes,
on a HEAD other than `site/main`, on a symlinked or drifted `worker/intake.js`, and to upload over a
script of its name without its tag; `INTAKE_API_BASE` may only name the tests' stub on
`http://127.0.0.1:<port>/client/v4`, and `--target` only the intake origin or loopback.

It follows no redirect and no proxy, and redacts the token, the limiter key, the account ID, the
zone ID and the destination address from everything it prints.

## Render rule 18: the forms and result pages

(18) the intake forms and their result pages ([ADR-0006](../adr/0006-intake-form.md) parts 3, 5, 6
and 9 and Numbers `page_url`, M5b PR 3; off with `--no-intake`, which only the self-test's render
fixtures without an `intake.txt` get; `wiring/render-intake-rules` proves neither render step passes
it; `intake_problems`):

- (a) `/report-a-scam/` and `/corrections/` exist and each holds exactly one `<form>`, and no other
  page holds a `<form>` whose action names the intake host;
- (b) on each, the one `section.send` sits in `INTAKE_CHAIN` (`div.card.prose`, then `HTML_CHAIN`)
  and holds exactly the tree `how-to-send.html` emits for its channel (`intake_block_tree`, compared
  by `region_problems` raw in count, order and nesting, every attribute byte for byte, every text
  and the whole text): the `h2`, the form with exactly `class`, `action` (`INTAKE_ACTION`, raw),
  `method=post` and `enctype=multipart/form-data`, the hidden `channel` field with the channel as
  value, the defang hint, every other field of `INTAKE_FIELDS` in order (`intake_field_tree`: its
  label with the required marker of a required field, its hint whose cap is the field's cap, the
  control with exactly its `id`, `name`, `type`, `maxlength` = cap, `required`, `autocomplete` (from
  fix round 1 none on the six visible text controls, so Back from `/not-sent/` restores their text,
  ADR-0006 part 5; `off` only on the honeypot, `email` on `email`), `aria-describedby`; the file
  input with `multiple` and `accept` the MIME types of `INTAKE_IMAGE_TYPES`; the checkbox `own_name`
  with `value=yes`, `INTAKE_OWN_NAME_VALUE`; the honeypot `website` in `<div hidden>` with its
  label, `type=text`, `tabindex=-1` and `autocomplete=off`), the submit button, the fallback
  sentence and the address with its Copy button and the subject line; so `novalidate`, a `target`, a
  `form` id, `formaction`, a second submitter, another type, cap or name is a finding;
- (c) on those two pages no `<meta name=referrer>` (ASCII case), no `rel` on a form that holds
  `noreferrer` and no `referrerpolicy` on a `form`, `button` or `input` (`INTAKE_REFERRER_TAGS`),
  because such a policy makes the browser send `Origin: null`, which the Worker refuses (ADR-0006
  part 3 step 2);
- (d) `/sent/` exists; `public/sitemap.xml`, when it exists, lists neither `/sent/` nor `/not-sent/`
  (`INTAKE_UNLISTED`; fix round 1: both front matters set `[sitemap] disable = true`, because a
  search result would lead a visitor to a thank-you for a message never sent), read since
  Replikanti/interviewscam#42 item 1 with `xml.parsers.expat` in the one shape Hugo writes instead
  of a regex: the (parent, child) pairs of `INTAKE_SITEMAP_TREE` (`urlset` as the root, `url` in it,
  `loc` and `lastmod` in each `url`; names compared exactly, with no namespace processing, so `LOC`,
  `s:loc`, `xhtml:link` and `sitemapindex` are findings), the root's attributes exactly
  `INTAKE_SITEMAP_ROOT_ATTRS` and no attribute elsewhere, every `loc`'s XML-decoded text, read once,
  matching `INTAKE_SITEMAP_URL` as a whole (`https://interviewscam.com` plus lowercase ASCII
  letters, digits and hyphens between single slashes, what Hugo writes for `.Permalink`; any other
  spelling, such as no slash, `index.html`, a capital, a percent form, a dot segment, `//`, `http`,
  a port, a query, padding or a look-alike, is a `not a canonical page URL` finding), and only then
  its path compared with `INTAKE_UNLISTED`; a DOCTYPE, a comment, a processing instruction, a CDATA
  section or XML that is not well-formed is one finding and stops the parse, because each splits or
  rewrites an entry's text into readings that differ between XML readers; no `sitemap.xml` gives no
  finding; `/not-sent/` exists, holds every id of `INTAKE_RESULT_IDS` exactly once, each as the
  section `not-sent.html` emits (`not_sent_section_tree`: heading, the cause and fix, the
  files-again sentence, the address as plain text last) in `HTML_CHAIN`, and its `<main>` holds
  exactly the `h1`, the content card and the eleven sections in `INTAKE_RESULT_IDS` order;
- (e) every built page's URL, percent-encoded as the address bar copies it (`INTAKE_URL_SAFE`), is
  at most `INTAKE_PAGE_URL_CAP` (976, the `page_url` cap), so the correction form can name every
  page;
- (f) (Replikanti/interviewscam#42 item 2; `intake_autocomplete_problems`, before the
  `params.contact` check, so it runs without a contact) on both intake pages, against the literal
  set `INTAKE_AUTOCOMPLETE_OFF` (`scam_alias` and `website` on the report form, `website` on the
  correction form), which is not derived from `INTAKE_FIELDS`, so a coordinated edit of
  `INTAKE_FIELDS`, the Worker, the template and the fixtures must edit it too: the `<form>` carries
  no autocomplete read loosely as off, no `input`, `textarea` or `select`
  (`INTAKE_AUTOCOMPLETE_TAGS`) whose `name` is outside the set does either (a nameless one
  included), every name of the set has a control that the intake form owns (`intake_form_owner`, the
  HTML form-owner rule: none inside `<template>`; with a `form` attribute the first element with
  that id if it is a `<form>`, else none; without one the nearest ancestor `<form>`; the owner's
  `action` must name the intake host), a control of such a name with another or no owner is a
  finding of its own (fix round 1 of Replikanti/interviewscam-site#22: a decoy elsewhere on the page
  satisfied the rule), and every owned control with such a name carries `autocomplete` byte for byte
  `off`; the loose reading is `ascii_lower(value).strip(ASCII_WHITESPACE) == "off"`, which covers
  the HTML spec's and Chrome's, because Back from `/not-sent/` empties an off control (ADR-0006 part
  5);

The texts are pinned a second time in `sitecheck.py` (`INTAKE_CHANNEL_TEXTS`, `INTAKE_FIELD_TEXTS`
with the caps of `INTAKE_FIELDS`, `INTAKE_RESULT_TEXTS` with the numbers of `INTAKE_MAX_FILES`,
`INTAKE_MAX_UPLOAD_BYTES` and `INTAKE_CLIENT_LIMIT`).

## Reflow case (10): the honeypot

Case (10), the honeypot (M5b PR 3, [ADR-0006](../adr/0006-intake-form.md) part 3 step 5;
`REFLOW_HONEYPOT_SCRIPT`, `reflow_honeypots`): on every page, in S0 (the script running) and in S2
(scripting off; both as in case (6) of `docs/agents/reflow.md`), every `input[name=website]`, the
element around it and every label tied to it have no box (`getClientRects()` empty), and the browser
sees as many such inputs as the page's file holds, so a stylesheet, a script or a `<noscript>` that
lays the honeypot out fails (fixtures `pass-intake-forms`, `fail-honeypot-shown-by-css`,
`fail-honeypot-shown-by-script`, S0 only, `fail-honeypot-shown-scripting-off`, S2 only,
`fail-honeypot-wrapper-shown`, the wrapper laid out with the input and label hidden, and
`fail-honeypot-count-mismatch`, a second honeypot in `<template>` that the file holds and the
browser does not); the summary counts "honeypots without a box, counted per state (S0 and S2)".

## The Worker step

Worker step ([ADR-0006](../adr/0006-intake-form.md) part 2, M5b PR 2): `worker_check "$CHECK_ROOT"`
runs `python3 -I -B -m unittest discover` over `tests/worker/` with `WORKERD_BIN`, prints the case
list and `worker checked: N cases`, and fails when a case fails or errors, when none ran, or when
one was skipped, marked an expected failure or an unexpected success (unittest reports each of those
as OK; fix round 1).

`tests/worker/test_intake.py` starts the pinned workerd on `tests/worker/config.capnp` with loopback
sockets the test binds first (`--socket-fd`) and a temporary directory for the limiter's SQLite
storage; workerd emulates the bindings (`capture.js` records every `send()` of `EMAIL` and refuses
what the Email Sending docs say the binding refuses (fix round 1), and from M5b PR 4a a recipient as
the live probes refused it (no `to`, `to: null`, `to: []`, another address) plus the shapes no probe
covered, `burst.js` is `RATE_LIMITER`, the Durable Object `IntakeLimiter` runs as in production),

the services `intake-broken-limiter` (a limiter that throws), `intake-broken-reserve` (a limiter
that admits the attempt and throws on `reserve()`), `intake-bad-key` (a malformed `LIMITER_KEY`),
`intake-no-burst` (the explicit no-binding mode), `intake-missing-burst` (neither the binding nor
its marker) `intake-record` (a limiter that records the time and day the Worker passes and can
answer paused or throw, fix round 2), `intake-no-recipient` (no `EMAIL_TO`) and
`intake-other-recipient` (an `EMAIL_TO` the stand-in refuses, M5b PR 4a) prove the fail-closed
paths, the mode and the times, and `probe.js` calls the Worker's pure helpers and the limiter with
an injected time.

Multipart bodies are built by hand. One case per rule branch and bound of ADR-0006 parts 3 to 7 and
11, `test_constants_match_worker` (the Worker's `INTAKE` table equals the `INTAKE_*` constants of
`sitecheck.py`, key by key), `test_config_matches_pins` (the config's `compatibilityDate` equals
`WORKERD_COMPAT_DATE`) and `test_live_suite_against_workerd` (the live suite of `tools/intake.py`,
without its spacing).

`tests/worker/test_intake_tool.py` runs `tools/intake.py` as the operator would, in a throwaway git
repository whose remote `site` is a bare repository on disk, against a stub of the Cloudflare API on
loopback, with a sentinel token that must never appear in its output.

Self-test: `wiring/worker-step` fails when `check_main` no longer runs `step_worker` on
`$CHECK_ROOT`, `worker-check/{pass,fail,error,skip,xfail,xpass,none}` run `worker_check` on a
temporary root with one generated test file each, so a failed, erroring, skipped, expected-failure
or unexpected-success case and an empty run each fail it, and `guard-worker-exact` (through
`importlib`) requires `guard_worker_pins` to give exactly the findings each worker guard fixture
names and none on a root without `worker/`.

## Self-test: `render-intake` and `site-intake`

The `render-intake/<row>` and `site-intake/<row>` lines (M5b PR 3) run
`tests/fixtures/render/intake-cases.tsv` through `search_cases_runner` (label `render-intake`; it
now takes all four switches from the base case's marker files, and a find of `+` creates a new file,
for the page URL rows) and `tests/fixtures/site/intake-cases.tsv` through `site_intake_runner` (the
real `cmd_site` with the built pins off; file `@csp` sets `params.csp` and every page's CSP meta,
`@css` and `@js` append to the built stylesheet and copy script, and one row per member of
`CSP_DIRECTIVES` but `form-action` puts the intake origin in that directive), both on copies of
`render/pass-intake`: one row per branch of render rule 18 and site rule (a) and per member of each
set they read;

`render-intake/coverage` and `site-intake/coverage` (`intake_coverage`) take the member sets from
the code (every field of `INTAKE_FIELDS` per channel with each of its attributes, every MIME type of
`INTAKE_IMAGE_TYPES`, every id of `INTAKE_RESULT_IDS`, every tag of `INTAKE_REFERRER_TAGS`, every
field without `autocomplete` (a row that adds `autocomplete=off`) and every field with one (a row
that drops it), the two literal `scam_alias` rename rows, for rule 18 (f) every field outside
`INTAKE_AUTOCOMPLETE_OFF` (off added), every name in it (off removed, `on`, the field missing, a
control of that name outside the form), the form-owner literal rows (the rename with a decoy,
another form, each branch of `intake_form_owner`), every page of `INTAKE_FORM_PAGES` (off on the
form), every tag of `INTAKE_AUTOCOMPLETE_TAGS` (a new control with off) and every character of
`ASCII_WHITESPACE` (off padded with it), every page of `INTAKE_UNLISTED` (a row that lists it in the
sitemap), every element name of `INTAKE_SITEMAP_TREE` (misplaced, and with an attribute), every
attribute of `URL_ATTRS`, every pair of `FORM_ATTRS`, every page of `INTAKE_FORM_PAGES`, every
member of `CSP_DIRECTIVES` but `form-action`) and fail on a member without a row, and
`*-intake/coverage-fails-on-missing-row` (one row of every case family left out in turn, 66 runs, so
dropping a whole family from the generator fails too) proves that;

`site-intake-expect` proves that `site_intake_runner` fails a row whose expect text the findings
lack, a PASS row that fails and a `PASS-OR-ONLY <text>` row with a finding outside its text
(Replikanti/interviewscam#44: that expect passes on exit 0 or on findings that all hold the text;
the `site-csp-equiv` rows `policy/end-tag-wrap` and `tokenizer/pass-metax` use it with `(o8)`,
because site rule (o8) refuses their raw `<meta` decoy, the end-tag one only where `html.parser`
does not read it as an element: on 3.14 and CI's Ubuntu 3.12.3, not on an upstream 3.12.3);

`wiring/render-intake-rules` fails when `step_render` or `step_render_fixtures`, run against a stub
`sitecheck`, passes `--no-intake`.
