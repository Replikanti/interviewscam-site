# ADR-0004: Record model: Parts 6 to 9

A file of [ADR-0004](0004-record-model.md), which lists all of them.

### 6. Campaign links and attribution only through cited sources

`params.campaign` is an optional table (`slug`, `source`, `basis`, `artifact`). Its absence means the report is unattributed. A report names a campaign family only when a cited source of the same record either names this name (`basis = "named"`) or lists one of its artifacts (`basis = "artifact"`, with `artifact` equal to one declared artifact value). A campaign's `attribution` entries each carry a `statement` and a `source` that resolves to a source of the same record. The page says "Campaign family that used this name", never that the name belongs to the family. Related reports on a campaign page are computed from the reports, not stored.

**Why:** the goal is D7 and D6. This codifies the Methodology copy approved at #3 STOP 2.

- An attribution is a claim about a real party. A claim that rests on our own judgement turns third-party content into the operator's own claim, the exact thing the D7 label rule avoids.
- The artifact route covers renamed campaigns, where a source lists a domain but not the name the candidate saw.

**Weak point:** a report without a source that names it or lists its artifacts stays unattributed even when the moderator is fairly sure. That is intended.

**Rejected:** attribution by moderator judgement without a source; a stored list of related reports (it goes stale, and a computed one cannot disagree with the records).

### 7. The feed is a custom JSON document; `disableKinds` stays as it is

`/feed.json` is a custom JSON document with an integer `version`, validated in CI against `schema/feed.schema.json`, with its fields documented on a public page `/data-feed/` (a new page in SPEC §6). Render rule 13 keeps the page in sync with the schema. A hidden name appears in the feed as `null`.

Versioning: `version` starts at 1 and increments only on a breaking change: a field removed, renamed or retyped, or its meaning changed. An addition keeps the version and is listed in the page's change list with its date.

It is a custom output format of the home page (`[outputFormats.feed]`, `[outputs] home = ["html", "feed"]`, verified above). `disableKinds` keeps `taxonomy`, `term` and `rss`. This is the ADR-0001 revisit: unchanged. The guard asserts neither `disableKinds` nor `outputs`, so no ADR-0001 hardening key changes.

**Why:** the goal is SPEC §2 and §5, machine-readable data for researchers and tools with stable field names and a version field.

- JSON Feed 1.1 is item-oriented (`id`, `title`, `content_html`, `date_published`) for feed readers, and would bury artifacts in extension objects.
- The repo is private (D4), so field docs that exist only in the repo cannot reach a consumer. A public page that is also in the repo satisfies "documented in the repo" and reaches users.
- Nothing in M3 uses RSS or taxonomies, and the empty generated pages would still be built and checked.

**Weak point:** no off-the-shelf reader support, and a consumer that rejects unknown fields breaks on an addition.

**Rejected:** JSON Feed 1.1; docs only in `docs/` (invisible to users); a semver string (only breaking changes need a signal, so one integer carries all the information needed). The data licence is deferred to issue #19 (P2; SPEC §10 already lists data licensing as out of MVP scope). M3 decides no licence. [ADR-0010](0010-data-licence.md) decides it: CC BY 4.0, with a top-level `license` object in the feed.

*Amended in M3 PR 8 (the implementation):*

- **The document.** `layouts/home.feed.json` builds one dict and prints it with one `jsonify` action (keys sorted, minified by `--minify`). Top level: `version` (1), `home_page_url`, `documentation_url` (`/data-feed/`), `updated` (the latest record date or report review date, `null` without records, so two builds of one commit are byte-identical), `reports` and `campaigns`, each sorted by slug. A report entry has `slug`, `url`, `name`, `name_hidden`, `name_label`, `aliases`, `name_type`, `state`, `state_basis`, `campaign` (`slug`, `url`, `basis`, `artifact`, `source_id`, or `null`), `related`, `summary`, `evidence`, `first_seen`, `last_seen`, `last_reviewed`, `published`, `independent_reports`, `label` (the D7 label, from `report-label.html`, the text `record-label.html` prints), `artifacts` (the record's typed lists as stored, each `sha256` item with `lookup_urls` from `lookups.html`, the lookup forms `artifacts.html` links) and `sources`; a campaign entry has `slug`, `url`, `name`, `aliases`, `summary`, `first_seen`, `last_seen`, `delivery`, `targeted_os`, `steals`, `attribution` (`statement`, `source_id`), `report_slugs` and `sources`. A hidden persona has `name` `null`, `aliases` `[]` and `name_label` `null`, and the template never reads its `params.name`. No record body is in the feed.
- **Dates are `YYYY-MM-DD` strings.** The plan said to pass dates as `time.Time` values so `jsonify` writes RFC 3339. Measured with the pinned Hugo 0.169.0, a TOML date in `params` reaches the template as a `toml.LocalDate` (`%T`), which `jsonify` writes as the date alone (`"2026-10-21"`), and only the page date `.Date` is a `time.Time` (`"2026-10-29T00:00:00Z"` through `jsonify`). Passing values unformatted would mix two forms in one document, so `.Date` is formatted with the one pinned layout (`2006-01-02`, already on `LITERALS_DATE_LAYOUTS`), and every date reads as the records and the JSON-LD write it. RFC 3339 `full-date` is exactly `YYYY-MM-DD`, so the feed's dates are RFC 3339 dates.
- **Rejected for the dates:** `time.AsTime` on every params date, which reaches the plan's form (`time.AsTime .Params.last_reviewed | jsonify` gives `"2026-10-21T00:00:00Z"`, measured with the same Hugo). It loses because `T00:00:00Z` claims a time of day and a zone that no record states (a record stores a calendar date only), the principle SPEC §5 applies to the structured data (no field may claim what the record does not state), and because the JSON-LD writes the same dates as `2006-01-02`, so a reader comparing the page and the feed would see two forms of one date.
- **Config.** `[outputs] home = ["html", "feed"]` and `[outputFormats.feed]` (`mediaType = "application/json"`, `baseName = "feed"`, `isPlainText = true`) go on the guard's closed list `HUGO_CONFIG_PINNED` with exactly these values. `application/json` is a built-in media type, so `[mediaTypes]` stays off the list and fails the guard as before; an unused pin would only allow a key nothing needs.
- **Checks.** Render rules 11 to 13 run on both builds: rule 11, `/feed.json` exists, parses with no key twice in one object and validates against `schema/feed.schema.json` with the subset validator; rule 12, one entry per record, sorted by slug, and every field equal to what the record gives (computed in `sitecheck.py` independently of the template, like the page wording), `updated` included, plus the persona boundary of part 5; rule 13, the field paths of the schema (every property, `.` into an object, `[].` into the objects of a list, 74 today) equal the field-path `<code>` terms of the definition list on `/data-feed/`, each term exactly one `<code>`, visible and followed by a visible, non-empty `<dd>` (fix round: a field documented only in hidden content documents nothing). Rule 12 is pinned field by field by the table `tests/fixtures/render/feed-fields.tsv`, whose coverage line fails when a compared field has no row, and its field-set branch, which the real schema shadows (rule 11 rejects a missing or extra field first), by a self-test case against a test-only copy of the schema directory (#30 Known limit 3). The self-test's render fixtures pin the page contract without a feed and pass `--no-feed`; a case with a `feed.txt` runs the feed rules, and the self-test's `wiring/render-feed-rules` line fails when either build step passes `--no-feed`. `INTERNAL_FILES` gains `/feed.json`, which `/data-feed/` links. The schema carries no `x-defang`: rule 12 requires every artifact to equal its record's value, which the records check validated, and the schema's paths would not match the record paths the defang rules key on (`NUMERIC_HANDLE`, `URL_ARTIFACT`).
- **Rejected:** rules 11 to 13 behind a flag that the two build steps must pass (a dropped flag would turn them off silently; with `--no-feed` a dropped flag turns them on); a hand-written feed in every render fixture (161 cases, each to be edited on every schema change); a table for the field list on `/data-feed/` (three columns of long paths do not reflow at 320 px; a definition list does, and `goldmark` builds one from Markdown by default).

### 8. Structured data: `WebPage` and `BreadcrumbList`, as JSON-LD only

Record pages carry a `WebPage` and a `BreadcrumbList`. Section pages carry a `BreadcrumbList` only. Date keys: a report's `WebPage` carries `datePublished` (`date`) and `lastReviewed` (`last_reviewed`, the date of the D7 evidence review), a campaign's only `datePublished`, because a campaign states no review date, and no page carries `dateModified`, because no record states when it was last changed (a `last_reviewed` before `date` or a later edit such as `hide_name` would make it false). No field may claim a review or modification that the record does not state. The breadcrumb is also rendered visibly. No `Article`, `ClaimReview`, `Review`, `Rating` or `Person`, no node about a record's subject, and no microdata or RDFa. JSON-LD is emitted through `jsonify | safeJS` (verified above).

**Why:** the goal is SPEC §5, types that search engines support and no markup that turns a record into a claim about a real party.

- Google retired ClaimReview in June 2025 (SPEC §12).
- `BreadcrumbList` remains a supported rich result.
- `WebPage.lastReviewed` means "date on which the content was last reviewed for accuracy", which is D7's "evidence reviewed on".
- Google's Article guidance targets news, blog and sports articles.
- A `Person` or `Organization` node for a record's name would assert an entity about a real party (D6) and would carry a hidden name.

**Weak point:** no rich result beyond breadcrumbs. Google wants markup to match visible content, so the breadcrumb is also visible.

**Rejected:** `Article` (authored-news framing); `Dataset` for the feed (it wants a licence, and none is decided, see part 7); microdata or RDFa (a second syntax to check). [ADR-0009](0009-link-preview-cards.md) part 2 adds one closed exception for the Open Graph `<meta property>` of the link preview, which describes the page as a link, not a record's subject.

*Amended in M3 PR 6 (operator, #23 STOP 2 item 3): the dates are the record's own.* Render rule 8 reads the record whose own page this is (`public/<section>/<slug>/index.html`, whatever the page's markup, because JSON-LD does not depend on element nesting). On a record page every `WebPage` `datePublished` equals the record's `date`; on a report page `lastReviewed` equals `params.last_reviewed`. Both are string equality on `YYYY-MM-DD`. On any other page, a nested page under a record directory included, a `WebPage` with `datePublished` is a finding.

**Why:** rule 8 only type-checked the dates, so a template that filled `lastReviewed` from `last_seen` or `datePublished` from the build time would claim a review or a publication the record does not state, the exact claim this part forbids for `dateModified`. A page that is not a record's own page has no record that states a date, by the same reasoning that keeps `lastReviewed` off campaign pages.

**Rejected:** pinning the dates in the templates only (the safety net would not see a template change); comparing parsed dates instead of strings (the template writes `YYYY-MM-DD`, so any other spelling of the same day is already a template change worth a finding).

### 9. Hash lookups and external links on record pages

Each SHA-256 declares `listed_on`, a list of `malwarebazaar` and `virustotal` with at least one entry, and only those links render. The URL forms are `https://bazaar.abuse.ch/sample/<sha256>/` and `https://www.virustotal.com/gui/file/<sha256>`. On a record page, every external `<a href>` is one of that record's source URLs or one of its lookup URLs, and no `download` attribute exists anywhere (render rule 7).

**Why:** the goal is D8, that a hash links to a lookup page and never to a file, and that every lookup link works.

- A MalwareBazaar sample page exists only for samples submitted there. VirusTotal's interface answers for any hash.
- The moderator checks a lookup page, which is not a download.
- Declaring `listed_on` per hash means the page never renders a link the moderator did not check.

**Weak point:** a later listing does not get a link until someone edits the record.

**Rejected:** always both links (dead MalwareBazaar pages for samples it does not have); VirusTotal only (a single vendor).

*Amended in Replikanti/interviewscam#50 (plan decisions D1 to D6): the closed link forms.* Every navigation of a built page (`<a>` and `<area>` `href` and `xlink:href`, `<form action>`, `<button>` and `<input>` `formaction`: `NAV_TARGET_ATTRS`) is written in one of the forms below, read on the attribute value with no trimming, decoding or resolving (`link_target`). Every other spelling is a finding of render rule 7 on every page, and a refused link is no link to any other rule (`site_path` gives `None`).

```
link     = own / external / intake
own      = "#" slug                    ; this page
         / path [ "#" slug ]           ; a page of this site
         / a member of INTERNAL_FILES  ; "/feed.json", with no fragment
path     = "/" *( slug "/" )
slug     = SLUG                        ; [a-z0-9]+(-[a-z0-9]+)*, the record slug grammar
external = "https://" host [ ( "/" / "?" / "#" ) *LINK_URL_CHARS ]
host     = at least two dot-separated labels of [a-z0-9-], none starting or ending with "-",
           the last one starting with a letter; not the site's own host or its GitHub Pages host
           (`replikanti.github.io`) and not under either
intake   = INTAKE_ACTION exactly, on <form action> only
```

What the pinned Hugo (0.169.0) writes, measured on both builds; no other form occurs:

| Form | Example | `public/` (155 navigations, 12 pages) | `public-fixtures/` (507 navigations, 32 pages) |
|---|---|---|---|
| `#slug` | `#main` | 12 | 32 |
| page path | `/`, `/a-z/`, `/reports/persona-1/` | 134 (9 distinct) | 431 (29 distinct) |
| page path with `#slug` | `/before-your-call/#already-ran` | 3 | 19 |
| `INTERNAL_FILES` | `/feed.json` | 1 | 1 |
| external `https` | a source, a lookup page, GitHub | 3 (3 distinct) | 22 (11 distinct) |
| intake action | `INTAKE_ACTION` | 2 | 2 |

**Why:** the goals are D8 (no link opens a file) and rule 3 (no link to a report page without its chip). A link that this check reads unlike the browser gets past both: before this amendment a content page could link a report page as `interviewscam%2Ecom`, with a fullwidth letter or with U+3002 as the dot, and `/files/;` was a page path to Python 3.12 and a file to Python 3.14. In the closed forms nothing is left to resolve, so the page URL, the Python version and the browser cannot disagree. Absolute links to the own host are refused in every spelling, `www.` and other subdomains included, because Hugo writes none and `www` redirects to the apex. The GitHub Pages default host of the organisation, `replikanti.github.io` (`PAGES_HOST`, the CNAME target of `www` in SPEC section 9), is refused for the same reason, on any path and with any name under it: the site deploys from a repository of that organisation, and Pages redirects the default host to the custom domain. That redirect is an assumption (no Pages site exists before M6, so it cannot be tested on this one); refusing the host costs nothing, because no page, record or draft links to it. Any path, because the repository name in the path is a deploy detail. Other accounts' `github.io` hosts stay external. Lowercase ASCII labels make host parsing the identity; a last label that starts with a letter is never read as an IPv4 address; no label ends with a hyphen, because the punycode form of a pure ASCII label always does and `xn--interviewscam-` is `interviewscam` to some IDNA code. No userinfo and no port (`:443` is the own origin). Other schemes are refused: source URLs are `https` by schema, and Hugo writes no other.

**Weak points:** a redirect through a host that the check does not know (a shortener) is out of reach of any reading of the link; the two hosts of the site that SPEC section 9 names are known and refused, and a rename of the organisation changes `PAGES_HOST` in the same pull request. A new form that a template writes, or a source URL with a port, an upper-case host or a raw non-ASCII path, fails closed, with a message that names the character or the host; the grammar, its row and this table then change in that pull request. A refused spelling no longer draws the rule 3, 10 or 15 finding next to its rule 7 finding.

**Rejected:** applying the URL standard's host parsing inside `site_path` (the Python standard library has no UTS #46, `url_host` over-reads, which is right for "could this be host X" and wrong for "which path is this", and relative resolution, dot segments, percent-decoding and special schemes would stay modelled); refusing only percent-encoded and non-ASCII hosts and keeping `urljoin` (relative forms, `;`, dot segments and slashless schemes stay open).

*Amended in Replikanti/interviewscam#72 (plan decisions D7 and D8): the lookup-service read.* A URL on a lookup service is found with `leaves_origin` and `url_host`, the shared over-reading of hosts (record rule R15, render rule 13), on every URL attribute, not only on navigations. **Why:** a refusal wants the wider reading, and `http:bazaar.abuse.ch/...`, `bazaar%2Eabuse.ch` and U+3002 as a dot all reach the service in a browser. `leaves_origin` comes first, because `url_host` reads a relative `abuse.ch/x` as a host. **Weak point:** a non-special scheme before a lookup subdomain (`foo:bazaar.abuse.ch`) is read as one too; it fails closed. **Rejected:** `link_target`, which reads navigations only and stops at the first problem.
