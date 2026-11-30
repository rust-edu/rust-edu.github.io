# edu-site

`edu` checks, builds and serves Markdown sites. The `edu-site` package provides the CLI and a Rust
library. Three smaller libraries handle Markdown, YAML and HTML templates. All four use the Rust
standard library and share a version in [Cargo.toml](Cargo.toml).

## Install and build a site

From this workspace directory (`generator/` in a checkout of `rust-edu.github.io`), install the CLI
with Rust 1.99 or later. Cargo puts `edu` in its installation bin directory, usually `~/.cargo/bin`.

```sh
cargo install --path crates/site --locked --offline
```

Run `edu` in the site directory containing `site.yaml`, `content/` and `layouts/`. To try it with
a working site, copy the [example fixture](crates/site/tests/sites/valid) to a new directory.
These commands start in the generator workspace and finish in that copy.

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

For a Cargo project next to a checkout named `rust-edu.github.io`, add this dependency to its
`Cargo.toml`. Adjust the relative path if the checkout lives elsewhere.

```toml
[dependencies]
edu-site = { path = "../rust-edu.github.io/generator/crates/site" }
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

## Run the generator tests

Run the following commands from `generator/`. The repository root supplies the shared `rust-toolchain.toml`.
For a standalone copy, place that file above the workspace or select the same toolchain with rustup.

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked --offline -- -D warnings
cargo test --workspace --locked --offline
```

To check the generator together with rust-edu.org, run `make check` from the website repository root.
