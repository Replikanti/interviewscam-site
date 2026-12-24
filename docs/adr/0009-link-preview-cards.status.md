# ADR-0009: Link preview metadata and cards: Status and Context

A file of [ADR-0009](0009-link-preview-cards.md), which lists all of them.

*Amended 2026-12-24 (Replikanti/interviewscam#100, decided by the planner under the operator's standing rule for this project):* split into files of at most 32,768 bytes ([ADR-0012](0012-document-files.md)). No decision and no number changes.

## Context

- **A pasted link shows no card today.** Candidates share a report link in chat apps and on social networks, where the link shows only as a bare URL, because no page carries Open Graph or Twitter card metadata. The page's own `<title>` and meta description already state the record's name and summary, but card scrapers read their own keys first.
- **Card scrapers read the head only, with their own keys.** Open Graph names its keys with `<meta property>` (`og:title`, `og:description`, `og:url`, `og:type`, `og:site_name`); Twitter cards name theirs with `<meta name>` (`twitter:card`, `twitter:title`, `twitter:description`). A card travels without the page it came from, so its text carries the D6 state, the D7 label and the D10 label on its own, and an app that shows only the text (no image) still shows all three.
- **`property` is an RDFa attribute, which ADR-0004 part 8 banned outright.** Render rule 8 refused every `property`, and its comment stated that the base layout had no Open Graph `<meta property>`, so no exception existed.
- **No check read `<meta content>` as a link.** lychee 0.24.2 does not extract URLs from `<meta content>` (`lychee-lib/src/extract/html/html5gum.rs`, `extract_urls_from_elem_attr`), so a broken or foreign `og:url` would pass the link check.
- **The pinned Nu Html Checker accepts the tags.** `html_check` runs the image's `vnu` CLI without `--schema`, which then validates against `html5-all.rnc` ("HTML + SVG + MathML + RDFa", validator/validator `resources/presets.txt`); `schema/html5/rdfa.rnc` defines `meta.property.elem` in the head, and `schema/html5/meta.rnc` takes any non-empty `name`. `tests/fixtures/html/pass-preview-meta/`, committed alone first, proved it on the pinned image in CI before any template printed a tag.
