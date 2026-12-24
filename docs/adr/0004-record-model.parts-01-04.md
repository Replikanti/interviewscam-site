# ADR-0004: Record model: Parts 1 to 4

A file of [ADR-0004](0004-record-model.md), which lists all of them.

## Decision

Thirteen parts. Each has its own reason and rejected alternatives. Part 13 came with the amendment of 2026-11-06 (#23 STOP 2, M3 PR 7).

### 1. Every report name has a D6 state

Every report has `state`, one of `name_abused` or `front`, and `state_basis`, a list of at least one "What was checked" entry, whatever the name type (`company`, `persona`, `meeting_app`, `domain`, `repository`, `package`). This changes D6, which gave a state only to company and person names.

**Why:** the goal is D6, that no page reads as a verdict on an uninvolved real party.

- The SPEC's own D6 example is a product name (the Webex name in JobStealer), which is neither a company nor a person.
- The 2025 registry compromises shipped malware under legitimate package names, so a package or repository page without a state reads as if its owner were the attacker.
- With a state on every name, the D6 rule is a plain `required: ["state"]`, and the schema needs no conditional keyword (part 2).

**Weak points:**

- Every domain, repository and package record needs a state and a "What was checked" list, so each record costs the moderator more work.
- "Front" on a throwaway domain reads a little odd ("No real owner was found behind this name").
- Methodology's "When a page shows the name of a company or a person" needs a copy edit (PR 4).

**Rejected:** D6 as written (a state only for company and persona). It needs an `if`/`then` validator extension to say "when the name type is company, a state is required", and it leaves Webex-type names unprotected.

### 2. A structural schema plus record rules in code; the validator gains only `minimum`

The schemas describe the structure: types, `required`, `enum`, patterns and `additionalProperties: false` at every level. The validator gains one keyword, `minimum` (numbers only). It gains no `if`/`then`/`else`, `oneOf` or `allOf`. Everything a structural schema cannot say is a record rule R4 to R15 in `sitecheck records`, and each rule has a fail fixture. This amends ADR-0002 part 4, whose keyword list stays the same apart from `minimum`.

**Why:** the goal is ADR-0002 part 4, a validator that stays small and fails closed, with every rule backed by a fixture.

- With part 1, "a name without a D6 state" is `required: ["state"]`.
- Typed artifact lists (`domains`, `sha256`, …) give each artifact type its own `x-defang` mode and pattern without a discriminator.
- A campaign link is an optional table (absent means unattributed), so it needs no condition.
- What remains is cross-field or cross-record: references between records, date order, persona names in free text, `hide_name` only on persona records. JSON Schema cannot express cross-record references at all, so code is needed anyway.

**Weak point:** validity lives in two places, the schema and the rules. The schema alone therefore under-describes a valid record. `docs/agents/record-rules.md` lists every rule, and each rule has a fail fixture.

**Rejected:**

- `if`/`then`/`else` with `allOf`: the semantics are subtle (an absent property satisfies an `if` on `properties`), and they would still not cover cross-record rules.
- `oneOf`: ambiguous error messages.
- One record section per name type: it changes the §5 URL `/reports/<slug>/`.

If part 1 were rejected, this part would become "add `if`/`then`/`else`", with pass and fail fixtures for each keyword.

### 3. D8 in record text: the site's own host is the only live host, every other dotted name is defanged

**Record text (R11)** is every record body, every `_index.md`, and every front-matter string except artifact fields and `params.sources[].url`. Source titles and publishers are record text. In record text, a live hostname, a live dotted IPv4, a `www.` prefix and an email address on a live host fail, unless the folded host equals the site's own host (`interviewscam.com`, taken from `SITE_ORIGIN`). There is no other exemption: no allowlist, and no exemption for declared artifacts.

Every dotted name in record text is written defanged: vendor, tool and brand names (`Dr[.]Web`, `Next[.]js`, `Booking[.]com`), the publisher and title fields of sources, and file names. File names stay a defanged artifact type (`Setup[.]zip`). Moderator guidance: prefer an undotted form where it reads naturally ("Doctor Web").

**Artifact fields:** every artifact type is `x-defang: host`, `handles[].value` and `packages[].name` included (`socket[.]io`). The mode `url-only` leaves `DEFANG_MODES`, so a schema that still uses it fails closed.

**R12, IP literal forms:** a host part that is a bare integer, hex, octal or short numeric form (`3232235777`, `0xc0a80001`, `127.1`) fails everywhere a host is read: `host` artifact values, URLs in record text, and `params.sources[].url`. The fix is to write the dotted IPv4, defanged.

**R15, source hosts:** `params.sources[].url` stays a live link with its existing `^https://` pattern. Its host must not equal, be a subdomain of, or be a parent of any `artifacts.domains` value of any report. Only `artifacts.domains` counts, because URL, email and repository hosts are often shared platforms that also carry sources.

**Why:** the goal is D8. No live attacker domain, IP or email host anywhere in a record, including text that is not a link, and no exemption through which a live attacker host can reach the site.

- The carried M1 QA item names five gaps: a bare hostname in prose, an email address on an undeclared host, a live hostname in a non-URL front-matter string, a decimal-integer IP, and any of these in `_index.md`. R11 and R12 close all five.
- Legitimate dotted names occur in real prose (`Dr.Web`, `abuse.ch`, `Next.js`), so a fail-closed rule needs a defanged spelling from day one or an exemption.
- A package can be named like a live domain (`socket.io`), so a declared package name proves nothing about the domain of the same name.
- `LIVE_HOST` also matches file names, and `.zip`, `.app`, `.sh` and `.py` are real TLDs, so an exemption by file extension would be unsafe.
- A source cited to support a record must not point at a host the record declares as an artifact, and R15 makes the one deliberately live link in a record safe against that. The rule is deliberately strict: it applies to every declared `artifacts.domains` value, including a victim domain declared in the "name abused" state, so there is no exception that an attacker-written submission could ask for.

**Weak points:**

- Legitimate names look odd when defanged (`Dr[.]Web`, `Booking[.]com`). The undotted form is preferred where it reads naturally.
- `[.]` does not tell attacker from victim, because a compromised victim domain is defanged too. Only the D6 state chip carries ownership, and Methodology says so (PR 4).
- A package name or handle with a dot is shown, copied and published in the feed defanged. A reader refangs it before use.
- R15 compares only `artifacts.domains`. An attacker host that appears only inside a URL, email or repository artifact is not compared, so the moderator declares every attacker-owned host in `domains`.
- R15 also blocks a victim's own advisory. If a "name abused" record declares the victim's domain (`shop.victim[.]example`), the victim's page on that host (`https://victim.example/…`) is equal to or a parent of a declared domain, so R15 rejects it as a source. It then backs neither R7 nor R9, which both need a source. The record uses a third-party source instead, and without one the claim that advisory would support is not made. A defanged, non-link mention in the body is allowed by the SPEC §5 body rule and R11, which reject only live forms, but it is not a source.
- IPv6 literals in record text are not detected. The schema accepts IPv4 artifacts only, so an IPv6 artifact cannot be declared. This is an accepted weak point.

**Rejected:**

- An exact-token allowlist (`prose_allowlist` in `schema/record-policy.json`), which was the recommendation before STOP 1. It lost for four reasons:
  1. The risks are asymmetric. A wrong entry puts a live attacker host on the site, while the cost of no list is that some names look odd.
  2. An allowlist is a second path to green CI for whoever fixes a red check, agents included, and submission text can be attacker-written.
  3. `[.]` does not separate attacker from victim even with a list, because a compromised victim domain is defanged anyway. Only the state chip carries that.
  4. A listed legitimate domain can change owner.
- A `url-only` exemption for declared handles and packages: an attacker could register a package and the same-named domain and pass it live.
- A suffix allowlist of legitimate platforms: an attacker subdomain on such a platform, for example on `github.io`, would pass.
- The IANA TLD list: a data file to keep current, and `.py`, `.sh` and `.zip` still collide.
- The status quo: the five gaps stay open.

### 4. URLs, titles and a locked set of top-level keys

The only top-level front-matter keys are `date` (the publication date) and `params`. `additionalProperties: false` therefore locks out `title`, `url`, `slug`, `aliases`, `draft`, `build`, `outputs`, `layout`, `type`, `cascade`, `publishDate` and `expiryDate`. Titles come from a template, never from front matter, in the fixed formats of SPEC §5.

Slugs follow R4:

- A report slug equals `slugify(name)` or `slugify(name)-N` with N ≥ 2. `slugify` means NFKD ASCII folding, lowercase, `[.]` and every non-alphanumeric run as `-`, trimmed.
- A persona report's slug is `persona-N` with N ≥ 1 (part 5).
- A campaign slug follows the report rule.
- No slug may appear in `retired_slugs` in `schema/record-policy.json`. A name that slugifies to nothing fails.

**Why:** the goal is SPEC §5, that URLs and titles stay neutral, and that nothing in a record changes how its page is addressed or whether it is built.

- Each locked key could change a URL (`url`, `slug`, `aliases`, `type`, `layout`), hide or time-shift a page (`draft`, `build`, `publishDate`, `expiryDate`, `outputs`) or retitle it (`title`). A record with a future `date` is silently not built (verified), which is why PR 3's render rule 1 turns a missing page into a red check.
- A record without `title` renders `<title>· interviewscam.com` (verified), so the title must come from a template block.
- A slug derived from the name makes the URL checkable: the check recomputes it. A free slug could carry a verdict word.
- `retired_slugs` keeps a removed slug from being reused, so a cached link never points at another record.

**Weak point:** the policy file is a second place to edit when a record is removed (the moderator adds the slug in the removal PR).

**Rejected:** a `slug` or `title` key in front matter (the check could not tell a neutral one from a verdict, and a missing title builds an empty one); a section per name type (it changes the §5 URL).

*Amended in M3 PR 6 (operator, #23 STOP 2 item 2; head form subject to the operator's wording approval at PR 6's STOP 2): the `<title>` of a visible persona's own page puts the D10 label first.* It reads "Name used by the campaign, possibly a stolen identity: <name> · interviewscam.com" (`persona.label_first` and `title.persona_head` in `data/labels.toml`, `PERSONA_LABEL_FIRST` and `PERSONA_HEAD_TITLE` in `sitecheck.py`). The label keeps D10's wording word for word and is only capitalised as the start of a sentence, so D10 does not change. The h1, the lists and JSON-LD keep the label after the name. The page's meta description is its `params.summary` and carries neither the name nor the label (operator, plan amendment STOP 1, 2026-11-06). Render rule 2 pins all three: the `<title>` in the head form, the h1 in the labelled title, and the one `<meta name="description">` equal to the summary. Rule 4 leaves exactly that `<title>`, and only in that form, out of its scan for that persona's names; everywhere else, including the h1, JSON-LD and any other page's title, the head form is a bare name.

**Why:** a search result shows the `<title>` cut at about 60 characters (Numbers). With the label after the name, the label ends at character len(name) + 55, so for every name longer than 5 characters the result shows the name with a cut label, which is the bare name D10 forbids. Label first, the label ends at character 53 for every name. Neither the SPEC nor this ADR fixed the label's position; "right after" stood only in `CLAUDE.md`, a `data/labels.toml` comment and the `render` messages. The description carries no name, so a snippet built from it cannot show the name without the label either. Before this change `render` pinned no description at all: R5 keeps the name out of the summary in the source, but rule 4 would have passed a description that carried the name with the label after it.

**Weak point:** the head form reads as a statement before the reader knows whose name it is, and a result list shows several persona pages with the same first 53 characters. The name still follows on the same line.

**Rejected:**

- The label after the name, as before: cut in a search result for every name longer than 5 characters (above).
- The label first plus the report suffix, "…: <name>, a name used in fake job interviews · interviewscam.com" (127 characters for the fixture name): the label is still whole at character 53, but the title is long for no gain, because the label already says how the name was used. It stays the alternative for the operator's wording approval.
- A shorter label in the title only (for example "possibly a stolen identity"): that changes the D10 wording, which needs a D10 edit and an ADR of its own.
- The label first in the meta description too: the summary is the description of every record page, and a name in it would put the name into the one text R5 keeps name-free.
