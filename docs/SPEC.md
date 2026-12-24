# interviewscam.com specification

Status: draft for approval. Owner: Martin Holý (Replikanti). Created 2026-11-04.

This document is the source of truth for the MVP. Anything not written here is not agreed. A change goes through a PR that edits this file or one of the files it lists. When a decision in §4 changes, the PR also adds an ADR in `docs/adr/`.

This document is split into files that an agent loads whole ([ADR-0012](adr/0012-document-files.md)). In the order of this list they read as one document, and all of them together are the SPEC. A citation names a part, a section or a row, never a file: find it here.

- [Sections 5 to 8](SPEC.sections-05-08.md)
  - 5. Content model
  - 6. Pages in the MVP
  - 7. Design
  - 8. Quality bar for the MVP
- [Sections 9 to 12](SPEC.sections-09-12.md)
  - 9. Security and operations
  - 10. Out of scope for the MVP
  - 11. Milestones
  - 12. Sources

## 1. Problem

Fake job interviews have become a standard way to infect developers. A "recruiter" offers a role, often in web3. Shortly before the call they send a link to an unknown meeting platform, or they send a take-home coding test. The meeting app or the test repository installs an info-stealer that takes browser sessions, saved passwords, wallet extensions, SSH keys and Telegram sessions.

Known campaign families (sources in §12):

- **Contagious Interview** (DPRK-linked). Coding tests, GitHub repositories and npm packages that carry BeaverTail and InvisibleFerret. The payloads are JavaScript and Python, so Linux is affected too.
- **The Meeten family.** A fake meeting app renamed again and again (Meeten, Meetio, Meetone, Clusee, Cuesee), GrassCall, and Relay (SlowMist, July 2026). Windows and macOS installers.
- **JobStealer** (Dr.Web, May 2026). Fake meeting sites MeetLab, Juseo, Meetix and Carolla, some using the Webex name. The Linux download button is inactive or serves the Windows build.

The trigger for this project: in early November 2026 the operator was invited to an interview with a "web3 company Saifuro". The meeting link arrived 15 minutes before the call and pointed to an unknown platform that only worked on Windows and macOS. On 2026-11-04 a web search for "Saifuro" returned nothing relevant.

The gap: a candidate has minutes between getting the link and the call. Security vendors publish thorough reports, but later, for SOC teams, and named after malware families instead of the names a candidate sees. Campaigns rename faster than reports appear. Nobody maintains one public page per name (company, app, domain, recruiter persona) mapped to the campaign family behind it.

## 2. Goal and users

**Goal:** a candidate who types a name, an app or a domain into the site search, or into a search engine, gets the answer in one step on a phone. Is this a known fake interview, which campaign family uses it, what does it do, what should I do now.

**Users:**

- Primary: developers and other candidates who received an invitation. They decide within minutes, often on mobile.
- Secondary: security researchers and tools that want the data in machine-readable form. Search engines and AI agents read the same pages and the JSON feed.
- Later: companies whose names are abused in these campaigns (alerts). Not in the MVP.

## 3. Positioning (checked 2026-11-04)

| Who | What it does | Difference |
|---|---|---|
| RecruScam (recruscam.fr) | Community registry and checker, French, launched 2026, 21 verified reports | Same idea, French only, general recruitment fraud |
| PhishFort | Web3 brand protection. A static list of 6 fake agencies (02/2026) and a takedown form | Lead generation for their service, not a database |
| GhostCheck | Chrome extension that flags companies on job boards, 2 users | Extension, no public pages |
| JobVerify | Open-source MCP server that checks a company, link or email against registries and blocklists | No community reports, AI agent channel only |
| BBB Scam Tracker | Large public US scam registry, includes job scams | Generic, not about developer malware |
| Chainabuse (TRM Labs) | Crypto scam reports in 16 categories | No job or interview category |
| Vendor reports, abuse.ch | Free IOCs for SOC teams | Not searchable by the names candidates see |
| Doppel, PhishFort | Paid takedowns of brand impersonation | B2B, possible data customers later |

Our niche is one public page per name, mapped to its campaign family, in English, built for the minutes before a call.

## 4. Decisions

Each decision states why and which alternatives lost.

**D1. The operator is named.** The site names Martin Holý (Replikanti) as operator, with a contact address.
Why: a site that warns about scams has to be accountable itself, and an anonymous scam registry looks like a scam. Rejected: brand only (weaker trust, and a company identity is needed anyway once the site earns money), anonymous (no accountability, incompatible with paid operation and with the DSA contact duty). When the site starts earning money, the identification required by § 435 of the Czech Civil Code (name, registered office, ID number) is added.

**D2. English only.**
Why: the campaigns are global and people search in English. One language halves the content upkeep. Rejected for the MVP: English and Czech, because every record would exist twice. Czech can be added later.

**D3. Static site, generator without npm.** A single-binary static site generator: Hugo, standard edition, chosen in [ADR-0001](adr/0001-static-site-generator.md). GitHub's own JavaScript actions (`actions/*`), pinned to commit SHAs, are not npm tooling in this sense ([ADR-0002](adr/0002-check-toolchain.md) part 6).
Why: the groups this site writes about attack developers through npm packages, so the build chain must not depend on npm. Tooling that only exists on npm (Lighthouse, for example) may run only in CI jobs whose `GITHUB_TOKEN` has no permissions (`permissions: {}`), that see only the built site and the check scripts (never the repository source), and that do not produce the deploy artifact, never on a developer machine. Every job still carries the Actions runtime token (artifact and cache services), so no workflow restores a cache and the deploy path never reads anything that job can write ([ADR-0003](adr/0003-browser-checks.md) part 2).
Rejected: Astro, Next.js and other npm-based stacks.

**D4. GitHub Pages from the private records repo `Replikanti/interviewscam`, built from the public code repo `Replikanti/interviewscam-site` at a pinned commit, deployed by GitHub Actions** ([ADR-0007](adr/0007-repo-split.md) parts 1 and 5).
Why: static hosting with HTTPS and a CDN at no extra cost. A private records repo keeps drafts, intake and the history of records out of public view, so a removed report really disappears from the site (caches aside). Publishing Pages from a private org repo needs GitHub Team, which the org has since 2026-11-04. Deploying via Actions keeps the custom domain in the repo settings, so a build cannot drop a `CNAME` file and unlink the domain. The machinery (templates, checks, SPEC, ADRs) is public, where standard runners cost no Actions minutes; the private repo checks out the public repo at a pinned commit with a green `check` and needs no deploy token, because the public repo is readable by anyone (ADR-0007 part 1, from 2026-11-16; before that both lived in the private repo).
Limits from the GitHub docs: published site at most 1 GB, soft bandwidth limit 100 GB per month, deployment timeout 10 minutes. GitHub does not allow Pages for a site primarily directed at commercial transactions or SaaS, so a paid B2B part would be hosted elsewhere.
Rejected: one public repo for everything (unverified drafts and removed reports would stay in public git history and in forks); one private repo for everything (its CI used 2,706 of the org's 3,000 included minutes in the first ten days of November 2026, and paid minutes are ruled out; ADR-0007 Context); public CI that reads the records with a token, or records as a submodule (records in public run logs, or a private-repo token in public CI); a self-hosted runner (CI on the operator's machine, against D3); Cloudflare Pages (another provider and account). ADR-0007 part 1 lists the rest.

**D5. Report intake data is private.** Reports and correction requests reach the operator's mailbox through two channels ([ADR-0006](adr/0006-intake-form.md)):
- A form on Report a scam and on Corrections that posts to the site's own intake endpoint, `https://intake.interviewscam.com/submit`, a Cloudflare Worker that stores no submission and mails each accepted submission to the operator's one verified address. No anti-spam widget: a hidden honeypot field, an `Origin` check, per-client limits, a daily cap and one WAF rule (ADR-0006 part 3). A reply address is required, and every submission is acknowledged. A request whose outcome depends on who asks (a person's own name, being the named company, a data protection request) and a form report's count wait for the requester's answer; a notice whose substance can be checked against the record's evidence and sources is reviewed on its merits either way (D7, ADR-0006 part 8, approved by the operator on 2026-11-11).
- Email to `report@interviewscam.com`, routed to the operator by Cloudflare Email Routing, with the address shown as plain text next to the form (no `mailto:`, §7).
Nothing opens an issue automatically: the operator files intake issues by hand in the private repo after triage, with defanged artifacts and an evidence summary only.
The intake data (the mailbox, the private repo's issues, drafts and removals) stays private; the intake code (`worker/intake.js`, `tools/intake.py`, `tests/worker/`, ADR-0006) is public, because it holds no submission, address, account ID or token ([ADR-0007](adr/0007-repo-split.md) part 3).
Why: an issue in a public repo is public the moment it is filed, under the reporter's GitHub account, and search engines can index it before anyone reviews it. That breaks moderation before publication and exposes the reporter to the people they reported. The mailbox is already where raw evidence and reporter identity stay (D7), so the form adds a channel into it and no second store of personal data. A `mailto:` link hands off to whatever mail app the system registered, often one the visitor never uses, so the form is the convenient path and the address stays for the visitor who prefers mail (ADR-0006 part 13).
Rejected: public GitHub issues or PRs as intake; a Worker that opens issues in the private repo (it needs a repo-write token stored at Cloudflare, and it would have to defang arbitrary reporter text, D8); Turnstile or any other widget, and third-party form services (D9); a Worker that stores submissions in KV or R2 (a second store of personal data). ADR-0006 part 1 lists the rest.

**D6. Records are about artifacts, wording is neutral.** A record describes the artifacts a campaign used (domain, app name, file hash, handle, repository, package), not a verdict about a company. Every report name, whatever its type, has one of two states.
- *Name abused*: a real company, person or product whose name the scammers used. The page says the name was used without their involvement.
- *Front*: no real existence found (no registry entry, no history, no footprint). The page lists what was checked.
Why: these campaigns routinely use the names of real companies and real executives. PhishFort lists an impersonated firm, and JobStealer uses the Webex name, which is a meeting app and not a company. Registry compromises such as `chalk`/`debug` and Nx (2025) shipped malware under legitimate package names, so a package page without a state reads as if its owner were the attacker. A page that calls a real company a scam defames the victim. The reputation of a legal person is protected by the Czech Civil Code, and names of people fall under the GDPR. Rejected: one page per company titled as a scam, and a state only for company and person names, which leaves product and package names unprotected ([ADR-0004](adr/0004-record-model.md) part 1).

**D7. Moderation before publication, with evidence.** Nothing is published without evidence (screenshots with personal data redacted, message headers, URLs, hashes) and a moderator review. Reporters stay anonymous to the public, not to the moderator. Every page links to a correction and removal request. Labels state facts ("reported 3 times, evidence reviewed on 2026-11-10"), not an editorial verdict.
Why: open anonymous reporting invites fake reports against competitors. The DSA hosting exemption covers third-party content only for a provider that offers a notice channel and acts on notices. A label like "verified scam" turns third-party content into the operator's own claim.

**D8. Nothing live on the site.** Attacker URLs and domains are always defanged (`hxxps://example[.]com`), and a CI check enforces it. In record text every dotted name is written defanged (hostnames, IP addresses, file names, and vendor, tool and brand names such as `Dr[.]Web`), and the only live host in record text is the site's own. Package names and handles are stored defanged like every other artifact. Source URLs stay live links, and their host may not overlap any domain a record declares as an artifact ([ADR-0004](adr/0004-record-model.md) part 3). No malware binaries live in the repo or on the site, only hashes with links to MalwareBazaar or VirusTotal.
Why: accidental clicks, link previews in chat apps, the risk of the site itself being listed as a source of malicious links, and GitHub's policy against delivering malicious executables. Plain text on the site is not a link, but chat apps, mail clients and crawlers turn a live name into one once it is copied or crawled. There is no allowlist of safe names; [ADR-0004](adr/0004-record-model.md) part 3 gives the reasons.

**D9. No third-party requests.** No external scripts, trackers, analytics, cookies, ads or web fonts. Search data comes from Google Search Console, which needs no script on the site.
Why: trust and privacy for a security audience, no cookie banner, and nothing on the site that a third party can change. GitHub logs visitor IP addresses for security purposes, and the privacy page says so.
The intake endpoint of D5 is not a third party: it is a subdomain of the site's own domain run by the same operator, who is the only member of the Cloudflare account with rights over Workers (checked at the cutover; if another member holds such rights, the cutover stops until they are removed, because the endpoint would otherwise be code a third party can change), no page fetches anything from it, and a form submission is a navigation the visitor starts, like a link, not a request the page makes, so "none in the built site" (§8) holds unchanged ([ADR-0006](adr/0006-intake-form.md) part 9).

**D10. Persona names only with a label.** A recruiter persona's name is published only when the evidence shows it in the scam contact, and only as "name used by the campaign, possibly a stolen identity". The real person can ask for removal.
Why: recruiter identities are often stolen from real people, yet candidates search for exactly these names.

**D11. The records and the feed are licensed under CC BY 4.0** ([ADR-0010](adr/0010-data-licence.md)). The published reports and campaign families, on their pages and in `/feed.json`, and the feed itself are licensed under Creative Commons Attribution 4.0 International; the licensor is the operator (D1). Not covered: the site's code and checks, the copy of the static pages, the name and logo, and the cited sources (only their citation data is part of a record). The licence grants no rights in personal data. `/data-feed/` states the terms and asks re-users to keep a name with its state and label, to keep hidden names hidden and to refresh their copy at least every 24 hours; the feed names the licence in a `license` field. It takes effect when the site launches (M6).
Why: the warnings should reach candidates through the commercial channels that reach them at scale (job boards, platforms, security vendors), and the attribution link keeps every copy one click from the current record, which is how a correction, a removal or a hidden name reaches a downstream reader. CC BY 4.0 also licenses the EU database right. A licence cannot recall a copy already made, so the current feed plus the refresh request is the removal mechanism.
Rejected: CC0 (no link back to corrections and removals), CC BY-NC (blocks the commercial channels), ODbL and CC BY-SA (share-alike deters re-users that merge feeds), terms of our own (legal drafting and review for every re-user, no SPDX id), no licence (re-users get the facts only).
