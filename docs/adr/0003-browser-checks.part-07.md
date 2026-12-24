# ADR-0003: Browser checks: Part 7

A file of [ADR-0003](0003-browser-checks.md), which lists all of them.

### 7. Node and Chrome come from the runner image, unpinned

The `lighthouse` job uses the Node.js and Google Chrome that ship with the `ubuntu-24.04` image, and the reflow step of `check.sh` (part 6) uses the same Chrome. They are not pinned, and `actions/setup-node` is not used.

**Why:** the goal is the smallest trusted surface. The image's Node 22.23.4 satisfies the Lighthouse engine floor (`>=22.19`), and the image is already the root of trust for the whole job. Chrome affects a score by a point or two, not by the 5 points between 100 and the threshold.

**Weak point:** a weekly image change can move scores slightly or change npm's resolver (part 1). Both fail loudly and are handled by a PR.

**Rejected:** `actions/setup-node`. The guard rejects it by name, and it adds a download of a Node build that the image already provides.
