# ADR-0009: Link preview metadata and cards: Consequences

A file of [ADR-0009](0009-link-preview-cards.md), which lists all of them.

## Consequences

- Every page but the 404 grows by eight head children; rule (m)'s exact head, the head fixtures of the self-test and every real-build fixture copy carry them.
- A wording change of a title, a description, a state chip or the three `preview` labels changes the cards; the labels are pinned a second time in `sitecheck.py`, so such a change is a safety-net diff too.
- A card an app has already fetched keeps its old text until the app reads the page again. A removal or a hidden name therefore does not reach copies held by those apps (SPEC §6).
- The second PR replaced `twitter:card` = `summary` with `summary_large_image` and added the image keys; the Nu Html Checker fixture held them from the first PR.
- Every page carries fifteen head children of the preview; the real-build fixture copies carry them and the card file. A wording change of the brand or the site description changes the card, its address and `PREVIEW_ALT_SITE`.
- A font upgrade is a re-pin: new files, `PREVIEW_ASSET_SHA256`, the regenerated `data/preview.toml` (`preview-metrics`), and the self-test's expected wraps; the guard fails until all of them agree.
- An app that cached the old card keeps it until it reads the page again (SPEC §6); a new card text, base image or font gets a new image address (part 4).
