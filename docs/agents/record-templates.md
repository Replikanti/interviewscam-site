# Record templates, feed, labels and class hooks

Read this before you change a template under `layouts/`, `data/labels.toml`, `/feed.json` or its
schema, or the markup a record page emits. The rules that read the result are in the
`docs/agents/render-*.md` files, the copy-source check is in `docs/agents/literals.md`. After a
change of a record template, copy the real-build render fixtures again
(`docs/agents/local-check.md`, the `render` fixture directories).

## Records (SPEC §5, [ADR-0004](../adr/0004-record-model.md))

**Templates.** `layouts/reports/page.html` and `layouts/campaigns/page.html` are the record pages,
`layouts/reports/section.html` and `layouts/campaigns/section.html` the indexes `/reports/` and
`/campaigns/` (sorted by the name as it renders, then by slug, so a hidden name leaves no trace in
the order), and `layouts/home.html` adds the five latest reports by `date` and every campaign family
(both sections absent while there are no records).

Its search form submits `get` to `/a-z/`, and a visible link to `/a-z/` (`a_z.browse_link`) sits in
the search card ([ADR-0005](../adr/0005-search.md) part 2). After the form,
`#search-results.search-out[hidden]` holds the three hidden result sections that
`assets/js/search.js` reveals (ADR-0005 part 4; `#search-answer` with an empty `ul.index-list` and
the What to do now panel of `what-to-do.html` with an `h3`, `#search-partial` with an empty
`ul.index-list`, the `/a-z/` link and the no-report block, `#search-none` with the no-report block;
each a `section.card.search-out[hidden]` whose `h2` has `tabindex="-1"`, headings
`search.*_heading`); render rule 16 pins it.

The A to Z page `/a-z/` is `content/a-z.md` with the front-matter switch `a_z = true`, which
`layouts/page.html` reads next to `channel` and `checklist`: `a-z.html` lists every report and
campaign family in one `ul.index-list`, sorted by the name as it renders, then the section, then the
slug, one `index-item.html` entry each (the list-item contract of `record-item.html` on the first
line, then the type, the visible aliases through `record-name.html` and, for a report, its campaign
family named without its source in `index-campaign`; classes `index-meta`, `index-type`,
`index-aliases`, `index-campaign`), then `no-report.html` (the conditional `no_report.browse_text`
and links to Before your call and Report a scam) in its own card. Render rule 15 pins the result.

`no-report.html` takes `(dict "search" true|false)`: `false` (A to Z) prints
`no_report.browse_text`, `true` (the Home result sections) `no_report.text`. `what-to-do.html` is
the warning panel of the report pages and the search answer, called with `(dict "head" "h2")` or
`"h3"`; its id stays `what-to-do`, because no page holds two panels.

Their parts are partials under `layouts/_partials/`:

- `record-name.html`, `record-title.html`, `state.html` (chip, type line and state sentence, What
  was checked),
- `label.html` (one string of `data/labels.toml`), `label-list.html` (a list of tables:
  `artifact_group` and the checklist lists),
- `record-label.html` (D7), `campaign-line.html`, `attribution.html`, `source-ref.html`,
  `sources.html`,
- `artifacts.html` (code boxes; the two lookup URL forms come from `lookups.html`, which the feed
  reads too),
- `box-label.html` (the D10 label after a box of a visible persona whose value is not pure printable
  ASCII, the labelled variant of render rule 4),
- `report-label.html` (the D7 label as text, for `record-label.html` and the feed),
- `record-item.html` and `record-list.html` (the list-item contract: one record link, its chip, its
  date),
- `breadcrumb.html` (the visible nav and the `BreadcrumbList`)
- and `jsonld.html` (`WebPage` plus `BreadcrumbList` on record pages, `BreadcrumbList` alone on
  section pages; `jsonify | safeJS`; a report's `WebPage` carries `datePublished` and
  `lastReviewed`, a campaign's only `datePublished`, and none carries `dateModified`, because no
  field may claim a review or change the record does not state).

`baseof.html` gives them the blocks `description` (record pages: `params.summary`) and `head` (the
JSON-LD).

## The feed

**The feed.** `layouts/home.feed.json` builds `/feed.json`, the second output of the home page
(`[outputs]` and `[outputFormats.feed]` in `hugo.toml`, pinned by the guard), as one dict printed by
one `jsonify` action: `version`, `home_page_url`, `documentation_url`, `updated`, `license` (the
data licence, [ADR-0010](../adr/0010-data-licence.md): `id`, `name`, `url` and `terms_url`, from the
table `feed_license` of `data/labels.toml`, each pinned a second time as a `const` of the schema),
`reports` and `campaigns`, the fields of `schema/feed.schema.json`, documented one per `<dt>` on
`/data-feed/` (`content/data-feed.md`, linked from the footer).

Dates are `YYYY-MM-DD` strings, as the records store them (`.Date` formatted with the pinned
layout). A hidden persona's entry has `name` `null`, `aliases` `[]` and `name_label` `null`.

Versioning ([ADR-0004](../adr/0004-record-model.md) part 7): `version` is an integer, 1 today, and
goes up only on a breaking change (a field removed, renamed or retyped, or its meaning changed); an
addition keeps it and gets a dated line in the page's change list.

A field change edits the template, the schema, the field list on `/data-feed/` and
`feed_report_entry` or `feed_campaign_entry` in `sitecheck.py` together (render rules 11 to 13 fail
on any one alone), and a new dict key goes on `LITERALS_FILE_DICT_KEYS` for `layouts/home.feed.json`
with its `allowlists.tsv` line.

Until launch the change list keeps its one line, "2026-11-07: version 1": every feed format change
before M6 folds into version 1 and adds no line, and the launch PR (#7) replaces that date with the
publication date (operator decision, #30 STOP 2, 2026-11-07).

## The record-name partial

**The record-name partial rule.** `layouts/_partials/record-name.html` is the only place a record
name or alias renders, in HTML (the persona label in a `persona-label` span) or as plain text
(titles and JSON-LD; the description of a record page is its summary, never a name). With
`"first" true` (plain text only) it returns the label-first form "Name used by the campaign,
possibly a stolen identity: <name>" (`persona.label_first`), which only the `<title>` of a visible
persona's own page uses, through `record-title.html` with `"head" true` (`title.persona_head`); the
h1, the lists and JSON-LD keep the label after the name.

It adds the D10 label to every persona name and alias, and for a persona with
`params.hide_name = true` it returns "Name hidden on request" without reading `params.name`. Never
print `.Params.name` or `.Params.aliases` anywhere else.

## Labels

**Labels: one copy file, the record wording in two places on purpose.** Every fixed public string of
the templates lives in `data/labels.toml` ([ADR-0004](../adr/0004-record-model.md) part 13, enforced
by `sitecheck literals`): the site chrome (`site.description`, the default meta description that was
`params.description`; the skip link, header and footer), the 404 and Home copy, the A to Z page's
campaign type and Home link and the no-report block (`a_z`, `no_report`, M4 PR 2), the headings of
the search result sections (`search`, M4 PR 3), the how-to-send block and its subject lines, the
breadcrumb, the record page parts, the checklist (`checklist`, formerly `data/checklist.toml`) and
every record string (D6 chips and sentences, the D10 label and its label-first form, the hidden-name
placeholder and notice, the titles, the D7 label, the campaign line, the attribution wording, the
name types, artifact headings, platforms, registries, lookups, delivery and systems).

Templates read one string through `layouts/_partials/label.html` with a dotted key
(`partial "label.html" "state.front.chip"`), which fails the build with `errorf` naming the key when
it is missing or empty, so a schema enum value without its label never renders an empty string, and
a list of tables through `layouts/_partials/label-list.html` (`partial "label-list.html" (dict "key"
"artifact_group" "fields" (slice "key" "heading"))`), which fails the build when the list is missing
or empty, an entry is not a table or lacks a required string. No other template reads the file.

Every string is printed through Hugo's HTML escaping, so it is plain text. A PR that changes
`data/labels.toml` is a content PR (the operator's D7 wording review). The only other copy sources
are content and the `hugo.toml` identity facts `title`, `params.operator` and `params.contact` (D1).

The D6, D7 and D10 wording, the titles (the persona head form included), the A to Z entry wording
(`INDEX_CAMPAIGN_LINE`, `INDEX_ALIASES_LINE`, `NAME_TYPES`, `HIDDEN_NAME`) the no-report block
(`NO_REPORT_BROWSE_TEXT`, `NO_REPORT_TEXT`, the two link texts of `NO_REPORT_LINKS`) the search
result sections (`SEARCH_SECTIONS`, `WHAT_TO_DO_*`, `A_Z_LINK_TEXT`) and from M5b PR 3 every string
of the intake forms and of `/not-sent/` (`[intake]` in `data/labels.toml`; `INTAKE_*_TEXTS` and
`INTAKE_REQUIRED`, `INTAKE_DEFANG`, `INTAKE_FILES_AGAIN`, `INTAKE_ADDRESS_INTRO`) are pinned a
second time as constants in `tools/sitecheck.py`, independently, so a copy change needs both and
shows up in a safety-net diff (ADR-0004 Consequences).

## Class hooks and layout

- **Class hooks.** The templates emit exactly the markup `render` reads: `state-chip` (alone on its
  element, neutral blue), `state-sentence`, `state-basis`, `record-label`, `persona-label`,
  `campaign-line`, `attribution`, `artifact` (the whole text of a `<code>`, the value as stored) and
  `record-date`. Close every `li`, `p`, `dt` and `dd` explicitly.
- **Layout.** Names, hashes, defanged URLs and every free-text field (summary, evidence, What was
  checked, what a campaign steals, sources, attribution) wrap anywhere (`overflow-wrap: anywhere`);
  code boxes never scroll or clip (ADR-0003 part 6). The fixture records carry unbroken tokens of 64
  or more characters in each of these fields, so the CI reflow of the fixture build proves it. The
  warning panel ("What to do now") is the only orange besides the CTA; its links take `warn_text`,
  because primary on `warn_bg` is not a listed pair.
