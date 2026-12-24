# ADR-0005: Search: Consequences

A file of [ADR-0005](0005-search.md), which lists all of them.

## Consequences

- PRs 2 to 4 are safety-net PRs (`tools/`), PR 2 and PR 3 also content PRs (`data/labels.toml`, `content/a-z.md`, a new `assets/**/*.js`), so they get `sdlc-reviewer` with QA and the operator's D7 wording approval at their STOP 2.
- The search depends on the feed: a field change that the matching rules read edits `search.js`, `search_expect` and this ADR's part 3 in the same PR, and a breaking feed change (a new `version`) needs a search change before it merges, or case (8) turns red.
- `/a-z/` is a load-bearing page: `search.js`, render rules 15 and 16 and case (8) read it by name, as they read the ids `q`, `search-results`, `search-answer`, `search-partial` and `search-none` and the classes `index-list`, `no-report` and `search-out` (`docs/agents/load-bearing-names.md` lists them).
- Once the registry approaches the scaling point, CI blocks content PRs until a split index lands (decision 2).
- A Lighthouse re-pin re-reads `SEARCH_VIEWPORT` and the throttling profile from its reports and re-checks the lantern conversion of `SEARCH_FETCH_BUDGET` in its `@paulirish/trace_engine` version.
- PR 4 updated the Numbers above with the measured values: gzip bytes per record, the viewport and throttling from the pinned report, the measured height of the partial section.
- `check.sh` gains no step and no final line; its reflow `NOT RUN` line names the search's hidden state (PR 3), the hit test and paint check and case (8) (PR 4).
- #32 (the CSP `http-equiv` trim and render's `urljoin`) starts after PR 4 merges, rebased on `main`: it rewrites `site_path`, the one reader rules 15 and 16 call, so its closed form is derived from trees that already hold `/a-z/`, the new form action and the Home link. This milestone does NOT address #32. The closed form landed in Replikanti/interviewscam#50 ([ADR-0004](0004-record-model.md) part 9).
