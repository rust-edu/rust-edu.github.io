# edu-site

`edu` checks, builds and serves Markdown sites. The `edu-site` package provides the CLI and a Rust
library. Three smaller libraries handle Markdown, YAML and HTML templates. All four use the Rust
standard library and share a version in [Cargo.toml](Cargo.toml).

This workspace is developed in [rust-edu/edu](https://github.com/rust-edu/edu). It began in the
repository of [rust-edu.org](https://github.com/rust-edu/rust-edu.github.io), where its earlier history
stays, and that website builds with a release of it.

## Install and build a site

With Rust 1.99 or later, install version 0.1.1 from the tagged Git repository. The Cargo package is
`edu-site` and the installed command is `edu`.

```sh
cargo install --git https://github.com/rust-edu/edu --tag v0.1.1 --locked edu-site
edu --version
```

The version command prints `edu 0.1.1`. Cargo installs it in its bin directory, usually `~/.cargo/bin`.
To install from a local checkout instead, run this in the checkout.

```sh
cargo install --path crates/site --locked --offline
```

Run `edu` in the site directory containing `site.yaml`, `content/` and `layouts/`. To try the
[example fixture](crates/site/tests/sites/valid) after installing from Git, get a copy of the release:

```sh
git clone --depth 1 --branch v0.1.1 https://github.com/rust-edu/edu
cd edu
```

From the checkout, copy the fixture to a new directory and build it there.

```sh
example_dir=$(mktemp -d)
cp -R crates/site/tests/sites/valid/. "$example_dir/"
cd "$example_dir"
edu check
edu build
edu serve --drafts
```

`edu build` writes `public/` under the current directory. The preview serves drafts at
<http://127.0.0.1:1111/> until you press Ctrl-C. To build under a path, run
`edu build --base-url https://example.org/project`. The [generator guide](docs/generator.md)
describes the supported input and output.

## Use a crate from another Rust project

### Use the release tag

To render Markdown in another Rust application, add `edu-markdown` to the application's `Cargo.toml`
at the same tag.

```toml
[dependencies]
edu-markdown = { git = "https://github.com/rust-edu/edu", tag = "v0.1.1" }
```

Try it in `src/main.rs`. Running `cargo run` prints `<p>Hello, <strong>Rust</strong>!</p>`.

```rust
fn main() -> Result<(), edu_markdown::Error> {
    let html = edu_markdown::to_html("Hello, **Rust**!")?;
    print!("{html}");
    Ok(())
}
```

The same Git URL and tag work for `edu-site`, `edu-template`, and `edu-yaml`.

### Use a local checkout

For a Cargo project next to a checkout named `edu`, add this dependency to its `Cargo.toml`. Adjust
the relative path if the checkout lives elsewhere.

```toml
[dependencies]
edu-site = { path = "../edu/crates/site" }
```

The CLI uses its working directory as the site root. A Rust caller passes the site root and an
output writer to `edu_site::run`. For example, this function checks a site supplied by the caller.

```rust
use std::io::Write;
use std::path::Path;

use edu_site::{Command, Error};

pub fn check_site(root: &Path, out: &mut impl Write) -> Result<(), Error> {
    edu_site::run(&Command::Check, root, out)
}
```

The other packages work as path dependencies in the same way.

| Package | Source | Entry points |
|---|---|---|
| `edu-markdown` | [crates/markdown](crates/markdown) | `to_html` renders the supported Markdown subset. |
| `edu-yaml` | [crates/yaml](crates/yaml) | `parse` reads YAML and `parse_front_matter` reads a page header. |
| `edu-template` | [crates/template](crates/template) | `Template::parse` and `Template::render` render a layout from a `Value` tree. |

## Run the checks

Run `make check` in the checkout before a change is done. It runs the same checks as CI, offline:

```sh
sh scripts/check-lock.sh Cargo.lock
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked --offline -- -D warnings
cargo test --workspace --locked --offline
```

The lockfile check fails when `Cargo.lock` lists a crate from a registry or Git, or any crate but these four.
`rust-toolchain.toml` selects the Rust version, and rustup installs it on first use.
The [generator guide](docs/generator.md) lists the rules for a change, and [AGENTS.md](AGENTS.md) repeats them
for AI coding agents. To report a vulnerability, see the [security policy](SECURITY.md).

While rust-edu.github.io keeps this workspace as its `generator/` folder, run `make check` from the root
of that repository for a change made there instead: it also checks the website and the export of the
workspace to rust-edu/edu with the change.

rust-edu.org pins one release of this workspace and moves the pin in a pull request of its own; its README
describes [how its builds select the generator](https://github.com/rust-edu/rust-edu.github.io#how-builds-select-the-generator).
