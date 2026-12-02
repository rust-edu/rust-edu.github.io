# Plans and research notes

A record of how the generator was designed, while it lived in the repository of rust-edu.org: what was measured,
which options were weighed and what was decided. These notes are history, not a guide. Nobody needs them to use or
change the generator, and they are not instructions, for a person or for an AI coding agent.

Each note describes the repository on the day it was written, so the paths, line numbers and figures in it may no
longer match. Where a note disagrees with the code or with the [README](../../README.md) and the
[generator guide](../generator.md), the code and the guides are right. The website's own plans, and its
[index of all the notes](https://github.com/rust-edu/rust-edu.github.io/blob/main/docs/design/README.md), stay in
the website repository.

## Plans

A plan sets a goal and the steps to it. Its status is the one written at the top of the note.

| Plan | About |
|---|---|
| [0002 — Own Markdown Site Generator](Plan-0002—Own-Markdown-Site-Generator.md) | Replacing Zola with a generator on the Rust standard library, built in Docker and published by GitHub Pages |
| [0004 — Minifier Crate](Plan-0004—Minifier-Crate.md) | A fifth crate that publishes the stylesheet without its comments and indentation |

## Research

A research note collects the facts that a plan stands on.

| Note | About |
|---|---|
| [0001 — Current Site Inventory](research/0001-current-site-inventory.md) | What the site built by Zola held: its pages, templates, styles and Markdown |
| [0002 — Std-Only Generator Design](research/0002-std-only-generator-design.md) | Whether a generator on the standard library alone is feasible, and its shape |
| [0003 — Docker Builds and GitHub Pages Deploy](research/0003-docker-build-and-pages-deploy.md) | The pinned image, the stages of the build and the deploy with GitHub's Pages actions |
| [0004 — What to Keep from the August Plan](research/0004-prior-plan-salvage.md) | The decisions of an earlier plan that do not depend on Zola |
| [0005 — Renderer Architecture & CI/CD Compilation Review](research/0005-renderer-ci-caching-review.md) | A review of the generator, and of how its builds compile and cache on a laptop and in CI |
| [0006 — Atom and RSS Feeds of the News](research/0006-atom-and-rss-feeds.md) | The shape of the two news feeds, and the prototype that became them |
