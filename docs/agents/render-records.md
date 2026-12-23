# The `render` check: record pages, titles, labels, artifacts, JSON-LD

Read this before you change what a record page or a list of records shows: the title, the D6 state,
the D7 label, the campaign line, the artifacts and their lookups, the JSON-LD or a Copy button. This
file holds rules 1 to 3, 5 to 8 and 14; how pages are read and the links they may hold are in
`docs/agents/render-markup.md`, which also names the file of every other rule. The verdict phrases
that rule 5 looks for, and how it reads a page for them, are in R14 of
`docs/agents/record-rules.md`.

## Rules 1 and 2: the record set and the titles

(1) record set: every record has `/<section>/<slug>/index.html`, every entry of `public/reports/`
and `public/campaigns/` other than the section's `index.html` is the directory of a record, and a
record directory holds nothing but its `index.html`, at any depth (an `amp/index.html` or an
`index.json` is a finding; every HTML page under a record directory also gets that record's rules).

This proves that the built pages match the record set and turns a silently skipped future-dated
record into a finding, but it cannot tell a fixture record copied into `content/` from a real one,
because Hugo builds the page of a leaked record too.

That is the fixture-leak check: with `--fixtures <dir>`, which only the production step of
`check.sh` passes (`tests/fixtures`; the self-test's `wiring/render-fixture-leak` line fails when
`check_main` no longer runs `step_render` or when `step_render`, run against a stub `sitecheck`, no
longer passes the flag), no record may share its slug (`persona-N` slugs are numbered, not named, so
they do not count) or its `params.name` with a record under `<dir>/**/content/reports/` or
`content/campaigns/`. A render fixture can bring its own `fixtures/` directory for that check;

(2) titles: one `<title>` (an SVG `<title>` does not count) reading the fixed title plus
` · interviewscam.com`, and one `<h1>` reading the fixed title: "<name>, a name used in fake job
interviews", with the D10 label after a visible persona name, "A person's name used in fake job
interviews, hidden on request" for a hidden one, "<name>, a campaign family that uses fake job
interviews", and on the section pages "Names used in fake job interviews" and "Campaign families";

on a visible persona's own page (the record's own `index.html` with no `markup:` finding,
`own_record`) the `<title>` instead reads the label-first head form "Name used by the campaign,
possibly a stolen identity: <name> · interviewscam.com" (`PERSONA_LABEL_FIRST`,
`PERSONA_HEAD_TITLE`), and the one `<meta name="description">` reads exactly its `params.summary`,
with neither the name nor the label ([ADR-0004](../adr/0004-record-model.md) part 4);

## Rule 3 (D6): the state of every report

(3) D6: on every page, every link to a report page (`/reports/<slug>/`, a link to the page itself
aside) sits in a list item holding that one report link, whose visible text is the record's name as
it renders (`rendered_name`: the name, the name plus the D10 label for a visible persona, "Name
hidden on request" (`HIDDEN_NAME`) for a hidden one; M4 PR 2 fix round 1, so two items cannot swap
their names under their chips; from fix round 3 the whole item, outside an `/a-z/` entry, also reads
exactly name, chip, date, and from fix round 5 it holds exactly the element tree of
`record-item.html` for that record (`item_tree`, compared by `shape_problems` in count, order and
nesting, every attribute value raw and byte for byte: `<li>`, `<a href="/reports/<slug>/">` with a
`persona-label` span inside only for a visible persona, `<span class="state-chip">`,
`<time class="record-date" datetime="<date>">`), so a query, a fragment, another own-origin form of
the href, an empty extra link, a second copy of an element, or any other element or attribute is a
finding, because the text readers skip hidden content that a page can still show and an attribute
can carry text), exactly one `state-chip` reading "Name abused" or "Front" for that report's state
and one `record-date` reading the record's `date` (the list-item contract: name, chip, date; on
Home, `/reports/`, campaign pages and the related names of a report page alike);

a link to `/reports/<x>/` with no report record is a finding; on a report page exactly one chip
outside those list items (its own) reading its state, one `state-sentence` with the fixed sentence
of the state, and one `state-basis` list whose `li` texts equal `params.state_basis` in order; on
any other page no chip outside a report list item; every chip carries the class `state-chip` alone
(no warning or call-to-action colour) and one of the two texts;

## Rules 5 and 6 (D7): the label, the campaign and the sources

(5) D7: one `record-label` reading "Reported N times, evidence reviewed on <last_reviewed>" (N ≥ 2),
"Reported once, …" (N = 1), "Named in 1 cited source, reviewed on …" or "Named in K cited sources,
reviewed on …" (N = 0), and no R14 verdict phrase on a record or section page;

(6) one `campaign-line` reading "Campaign family that used this name: <campaign name>.
Source: <title> (<publisher>, <date>)", plus ", which lists <artifact>" with basis `artifact`, with
the campaign linked to `/campaigns/<slug>/` and the source title linked to its URL, or "Campaign
family: unattributed"; on a campaign page one `attribution` element per entry, in order, reading
"<statement>, as stated by <title> (<publisher>, <date>)" with the source linked, or one reading "No
attribution is stated by the cited sources."; every source of a record page listed as a link to its
URL with its title, outside those two elements;

## Rule 7: artifacts, lookups and links

(7) every declared artifact value of a report appears as stored as the whole text of an `artifact`
element, the linked lookups of each hash equal its `listed_on`
(`https://bazaar.abuse.ch/sample/<sha256>/`, `https://www.virustotal.com/gui/file/<sha256>`), on a
record page every external `<a>`/`<area>` link (`href` or `xlink:href`) is a source URL of the
record or a lookup URL of one of its hashes;

on every HTML, SVG and XML page no element carries `download`, no `href`, `src`, `action`,
`formaction`, `xlink:href` or `data` holds a `data:`, `blob:`, `javascript:`, `vbscript:` or `file:`
URL, a URL on `abuse.ch` or `virustotal.com` (or a subdomain), read as a browser reads it or wider
(`leaves_origin`, `url_host`; Replikanti/interviewscam#72), is exactly one of the two lookup page
forms, so no sample download or API path, and every navigation is in one of the closed link forms of
`docs/agents/render-markup.md` (`link_form_problems`; no absolute link to the site's own host, no
relative path, no query or percent sequence in an own path; `INTERNAL_FILES` is only `/feed.json`,
which `/data-feed/` links; `404.html` is served, never linked), so no link opens a file such as
`/files/setup[.]exe`;

## Rule 8: JSON-LD, microdata and RDFa

(8) on every HTML page every JSON-LD block parses with no key twice in one object, `@context` is
exactly `https://schema.org` (an inline context could alias `@type`), every object has a `@type` (or
`type`, which that context maps to `@type`) from `WebPage`, `WebSite`, `Organization`,
`BreadcrumbList`, `ListItem` (a block root may instead be a bare `@context`/`@graph` container), an
`Organization` is named `interviewscam.com`, the site-identity values are pinned (`publisher` is the
`Organization` object, every `Organization`, `isPartOf` and every `WebSite` is named
`interviewscam.com` at exactly `https://interviewscam.com/`, a `WebPage` `url` and `@id` are the
page's own URL, and every `url`, `item` and `@id` is a URL of this site), `name`, `description` and
the dates are strings, a `WebPage`'s dates are the record's own (on the record's own page,
`public/<section>/<slug>/index.html` whatever its markup, `datePublished` equals its `date` and on a
report page `lastReviewed` equals `params.last_reviewed`, string equality on `YYYY-MM-DD`, and a
`WebPage` with `datePublished` on any other page is a finding), `position` an integer and
`itemListElement` a list,

and each object carries only the keys `JSONLD_KEYS` allows for its type plus `@context`, `@id` and
the type key (`WebPage`: `url`, `name`, `description`, `datePublished`, `lastReviewed`, `isPartOf`,
`publisher`; no `dateModified`, because no record states when it was last changed, and
`lastReviewed` only on a report page, `/reports/<slug>/`, because only a report states a review
date; `WebSite` and `Organization`: `name`, `url`; `BreadcrumbList`: `itemListElement`; `ListItem`:
`position`, `name`, `item`), so no IRI or prefixed key, `additionalType`, `about` or `mentions` can
add an object about a record's subject;

no microdata or RDFa attribute (`itemscope`, `itemtype`, `itemprop`, `vocab`, `typeof`, `property`,
`resource`, `prefix`, `about`, `datatype`, `inlist`, or a `rel` token with a colon) appears in an
HTML, SVG or XML page with one closed exception ([ADR-0009](../adr/0009-link-preview-cards.md) part
2, `preview_property`): `property` on a `<meta>` that is a direct child of `<head>`, carries exactly
`property` and `content`, and names a key of `PREVIEW_PROPERTIES` (the Open Graph keys of site rule
(o), as written); `property` anywhere else, with another key, with another attribute, and every
other RDFa attribute stay findings; "ClaimReview" appears in no file of `public/` (case-insensitive,
in the R3 scan set);

## Rule 14: the Copy buttons

(14) the Copy buttons ([ADR-0004](../adr/0004-record-model.md) part 11, M3 PR 9), on every HTML
page: every `<button>` with the class `copy` has `type="button"` and the `hidden` attribute, empty
or `hidden` in ASCII case (`hidden="until-found"` lays the box out and find-in-page reveals it, fix
round 1), and its `data-copy-target` names exactly one element of the page whose text, held as text
only (no child element, entity-decoded, nothing dropped), is a declared artifact value of the page's
own record as stored or `params.contact`, which `render` reads from the `hugo.toml` of `--records`
when it has one (the production and fixture roots do; a render fixture brings one only where a
button copies the address), so the clipboard gets the defanged value or the address, never a live
form;
