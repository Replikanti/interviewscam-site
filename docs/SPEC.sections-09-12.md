# interviewscam.com specification: Sections 9 to 12

A file of [the SPEC](SPEC.md), which lists all of them.

## 9. Security and operations

- The domain is verified for GitHub Pages in the Replikanti org settings (TXT record `_github-pages-challenge-Replikanti`, kept permanently). Order: verify the domain, set the custom domain in the repo, then create the DNS records. No wildcard DNS records.
- DNS at Cloudflare, moved from Namecheap by the form milestone ([ADR-0006](adr/0006-intake-form.md) part 12); Namecheap stays the registrar. When milestone 6 creates them: A records `185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`, AAAA records `2606:50c0:8000::153` to `2606:50c0:8003::153`, `www` as a CNAME to `replikanti.github.io`, all DNS-only (not proxied), so GitHub issues the HTTPS certificate and Cloudflare sees no page view. HTTPS enforced. The TXT record `_github-pages-challenge-Replikanti` stays permanently, and there is no wildcard record. `intake.interviewscam.com` is a Workers Custom Domain of the intake Worker (D5). As built on 2026-11-14 the zone also holds Email Routing's three MX records, its SPF record `v=spf1 include:_spf.mx.cloudflare.net ~all`, its DKIM key under the selector `cf2024-1` and the DMARC record with `p=reject`; the registrar's parking records and default MX records were deleted, and there is no wildcard record.
- The DNS and mail cutover ran on 2026-11-14 ([ADR-0006](adr/0006-intake-form.md) part 12 and its amendment of 2026-11-15): the inventory found no `report@` forwarding at Namecheap, so the address had never received mail and no forwarder had to be kept, and no DS record, so DNSSEC was off and stays off; the zone went into the Cloudflare account, the nameservers switched at 12:22 UTC, and Email Routing then took the address. The first mail to it, an outside test mail, arrived on 2026-11-15 through Cloudflare's routing, with SPF, DKIM, DMARC and ARC passing.
- Branch protection on `main`, identical in the public code repo and the private records repo: PR required, CI required, no force-push. The agreed profile:
  - The required status check is the CI job `check`, pinned to the GitHub Actions app, with the branch required to be up to date before merge. Pinning to the app stops a commit status posted by any other token from satisfying the check. The up-to-date rule stops a PR that was green on an old base from breaking `main`.
  - A PR is required with 0 approvals. The org has one seat, and an author cannot approve their own PR, so 1 or more approvals would block every merge.
  - The rules apply to administrators too (`enforce_admins`), because the only member is an admin and without it the rules would bind nobody.
  - Linear history, with squash-only merges and automatic deletion of merged branches.
  - Conversations must be resolved before merge, which makes review and QA findings blocking.
  - No force-push and no branch deletion.
- Emergency removal: if the private records repo's `check` is red for a cause outside the PR (for example a deleted Nu Html Checker image digest, a registry outage, or a pin-rule failure caused by a GitHub API outage, [ADR-0007](adr/0007-repo-split.md) part 5) and an urgent D7 removal is pending, only the operator personally, never an agent session, may lift `enforce_admins` through the API for that one removal PR. This is allowed only when the run log shows every `check.sh` step green except the one with the outside cause. For a pin-rule failure it is allowed only when the removal PR changes no file under `.github/`, so every `ref:` still names the last merged pin, which passed the pin rule when it merged: the bypass never merges a pin the rule has not checked. The PR body records the reason and the failing run URL, and `enforce_admins` is restored immediately after the merge. The bypass covers the merge only. The deploy builds its artifact with the same `check.sh`, in records mode (`check.sh --records`, ADR-0007 part 5), so milestone 6 defines the operator-only deploy path for an emergency removal before Pages goes on ([ADR-0002](adr/0002-check-toolchain.md)).
- Private Actions minutes: the org's private repos share 3,000 included minutes a month, and paid minutes are ruled out. Until the closing read the org's Actions budget is $15 with usage stopped at that amount, so an overrun first bills up to $15 of paid minutes. At the closing read of Replikanti/interviewscam#38 ([ADR-0007](adr/0007-repo-split.md) part 6) the operator sets the org's Actions budget to $0 with usage stopped at the limit; from then on an overrun stops every private run, a removal included, until the month turns. Every private workflow change states its billed minutes per run and per month, the private jobs carry the timeouts derived in [ADR-0007](adr/0007-repo-split.md) Numbers, and pin bumps are batched to at most one a day (ADR-0007 parts 5 and 6).
- Accounts: 2FA is required on GitHub, Namecheap and Cloudflare; a passkey or hardware key is recommended. Domain lock and WHOIS privacy on the domain. The Cloudflare account is dedicated to interviewscam, with the operator as its only member, so no one else holds rights over Workers (D9) (operator decision, 2026-11-14, replacing the shared account of ADR-0006's STOP 1 amendment; it held no API token at the cutover). The intake runs on Workers Free: a flood from many sources can use up the account's daily quotas until 00:00 UTC, which the operator accepted on 2026-11-11 (ADR-0006 part 3); the plain-text address stays the reporters' fallback.
- Email: `report@interviewscam.com` is routed to the operator's mailbox by Cloudflare Email Routing. The intake Worker mails accepted form submissions to the same mailbox through a binding that can send only to that one verified address. The account has no Email Sending domain, so Email preview, which would keep a copy of sent messages, does not apply (ADR-0006 part 11 and its amendment of 2026-11-15).
- The intake Worker is deployed only by the operator, from their own machine, with `tools/intake.py deploy`, never from CI. Its source `worker/intake.js` is pinned by SHA-256 in `tools/sitecheck.py`, the tool refuses to deploy anything else, and `tools/intake.py verify` compares the deployed script with the pin, and its bindings (the mail destination included), tail consumers, Logpush and observability settings and its custom domain with the expected ones, after every deploy and after any change to the account's members or tokens. The deploy token is made in the dashboard for one session, valid for the session and at most 24 h, with its start and end times set in the dashboard, limited to the operator's address, and deleted after it; no token that can create tokens is ever made. No Cloudflare token, account ID or destination address is in the repo (ADR-0006 part 10).

## 10. Out of scope for the MVP

Accounts and logins, an API beyond the JSON feed, MCP server, browser extension, alerts for impersonated companies, Czech version.

## 11. Milestones

1. **Bootstrap**: generator ADR (Hugo or Zola), repo skeleton, CI (build, HTML validation, link check, schema and defang checks, third-party request check), deploy workflow that does not publish yet, branch protection.
2. **Design**: mockup choice, design tokens, base layout, the static pages from §6, and the Lighthouse CI job.
3. **Data**: schema, report and campaign pages, JSON feed, structured data, state chips, artifact code boxes and the Copy button.
4. **Search**: static index and the no-JavaScript fallback.
5. **Seed content**: the three campaign families from §1 with sources, and the Saifuro report. The operator supplies the Saifuro artifacts (meeting domain, messages).
6. **Launch**, mostly manual: the records repo's deploy workflow and a new decision on the cadence of its records-mode Lighthouse, because from then every merge deploys (ADR-0007 part 6), domain verification, the Pages DNS records, HTTPS, Search Console, and the link on the org profile.

Added 2026-11-11, between milestones 5 and 6: **Report and correction form** (Replikanti/interviewscam#13, [ADR-0006](adr/0006-intake-form.md); **Depends on:** Replikanti/interviewscam#3): the intake Worker and its deploy tool, the forms on Report a scam and Corrections with their result pages, the move of DNS and mail to Cloudflare, and the privacy page update. It sets up the mail routing of the address in place of the Namecheap mail forwarding that milestone 6 listed; the cutover found that no such forwarding had ever been set up.

Added 2026-11-16: **Repo split** (Replikanti/interviewscam#38, [ADR-0007](adr/0007-repo-split.md)): the code moved to the public `Replikanti/interviewscam-site` with a fresh history, the records stay in the private `Replikanti/interviewscam`, which builds the site from the public code at a pinned commit, and the public checks gain a public-tree guard, workflow hardening and a records mode.

## 12. Sources

- SlowMist via KuCoin, Relay fake AI meeting app (2026-07-29): https://www.kucoin.com/blog/relay-malware-fake-ai-interview-crypto-theft
- Dr.Web, JobStealer (2026-05-07): https://news.drweb.com/show/?i=15253
- Meeten family coverage: https://cointelegraph.com/news/crypto-stealing-scammers-target-web3-workers-fake-meeting-apps
- PhishFort, fake recruitment agencies (2026-02-05): https://phishfort.com/list-of-fake-recruitment-agencies-web3-scams/
- RecruScam: https://recruscam.fr and https://www.producthunt.com/products/recruscam
- Chainabuse scam categories: https://docs.trmlabs.com/guides/chainabuse/scam-categories.md
- Google Search Central, retired structured data (2025-06-12): https://developers.google.com/search/blog/2025/06/simplifying-search-results
- GitHub Pages limits: https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits
- GitHub Pages domain verification: https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/verifying-your-custom-domain-for-github-pages
