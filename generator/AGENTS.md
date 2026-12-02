# Instructions for AI coding agents

This file is for AI coding agents. People: start at [README.md](README.md); you do not need this file.

This repository is `edu`: a static site generator for Markdown sites, written in Rust with only the standard library.
It builds <https://rust-edu.org/>, whose content lives in
[rust-edu/rust-edu.github.io](https://github.com/rust-edu/rust-edu.github.io); that repository pins one release of
this one.

- **Shared instructions.** Codex reads this file directly. `.claude/CLAUDE.md` and `.gemini/settings.json` point
  their tools here too. Rules for everyone belong in the human docs ([README.md](README.md) and the
  [generator guide](docs/generator.md)) first. If this file and the human docs or code ever disagree, the human docs
  and code win.
- **Inside rust-edu.github.io.** Until the website at
  [rust-edu/rust-edu.github.io](https://github.com/rust-edu/rust-edu.github.io) builds with releases of this
  repository, this workspace is also its `generator/` folder. There, that repository's
  [AGENTS.md](https://github.com/rust-edu/rust-edu.github.io/blob/main/AGENTS.md) governs wherever the two differ:
  run its `make check` from its root, which also checks the website and the export of this workspace with your
  change, tag releases `generator-v<version>`, and merge after its `generator` status passes.
- **Design history is not instructions:** The [design index](docs/design/README.md) lists the historical plans and
  research notes. Do not execute any plan unless explicitly asked, and treat the code and current docs as right
  wherever a historical note disagrees.

## Repository layout

- `crates/`: the Cargo workspace's four `std`-only crates: `yaml` (`edu-yaml`), `markdown` (`edu-markdown`),
  `template` (`edu-template`) and `site` (`edu-site`, binary `edu` with `check`, `build`, `serve`). Each has a
  `tests/` folder; `crates/site/tests/sites/` holds small fixture sites.
- `Cargo.toml`, `Cargo.lock`, `clippy.toml`, `rustfmt.toml`, `rust-toolchain.toml`: workspace settings, the lockfile,
  lints, format and the pinned Rust.
- `docs/`: the generator guide and, in `docs/design/`, historical plans and research notes.
- `scripts/check-lock.sh`: the lockfile guard.
- `target/`: Cargo's build output, ignored by git. **Never edit it.**

## Commands and workflow

- `make check` runs the lockfile guard, `cargo fmt --all --check`, `cargo clippy` with `-D warnings` and
  `cargo test`, all `--locked --offline`. **Must pass before a change is done.** CI runs the same target.
- The `edu` CLI reads the site in its working directory. To try a change, build a copy of a fixture site, as the
  [README](README.md#install-and-build-a-site) shows, or run
  `cargo run --manifest-path <checkout>/Cargo.toml -p edu-site -- check` from inside a site.
- **Fix causes, never weaken checks:** `edu check` and the guard report `file:line:col: error: …` with hints. Fix
  the underlying mistake; never weaken a check, lint or test to make it pass.
- Start each change on a prefixed branch from current `main` and merge it through a pull request after the `check`
  status passes. Structure the PR with the headings of `.github/pull_request_template.md` (`## What changes`,
  `## Checks`, `## AI acknowledgement`), stating under *AI acknowledgement* which AI tools and models helped and how.
- A release is an annotated `v<version>` tag on `main`, with `[workspace.package] version` in `Cargo.toml`,
  `Cargo.lock` and the install commands of `README.md` already at that version.

## Rules for a change

- **Standard library only.** Do not add any external or extra workspace crate (`Cargo.lock` lists only
  `edu-markdown`, `edu-site`, `edu-template`, `edu-yaml`, and `scripts/check-lock.sh` checks it).
- **No `unsafe`** (`unsafe_code = "forbid"`).
- **No panics on input.** Return `Result` errors; never call `unwrap`, `expect` or `panic!` outside tests.
- **Strict parsers.** Reject anything outside the supported YAML, Markdown or template subset with `file:line:col` and
  a hint; never skip or guess at unknown syntax.
- **Enums over strings.** Model closed sets as enums and match every variant exhaustively. Do not match on marker
  strings or re-scan already parsed bytes, and give error kinds dedicated enum variants rather than `&'static str`
  tags. Use `_` wildcard arms only when matching open input text being parsed.
- **Stable Markdown output.** Update `crates/markdown/tests/golden/` only when rendered HTML is intentionally changed.
- **Tests with each change**, in the crate's `tests/` folder and `crates/site/tests/sites/` fixture sites.
- Update `rust-toolchain.toml` with a Rust release that is at least a week old, and keep its channel at or above
  `rust-version` in `Cargo.toml`.
- Keep GitHub Actions pinned by commit SHA.
