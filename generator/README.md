# edu-site

`edu` checks, builds and serves Markdown sites. The `edu-site` package provides the CLI and a Rust
library. Three smaller libraries handle Markdown, YAML and HTML templates. All four use the Rust
standard library and share a version in [Cargo.toml](Cargo.toml).

## Install and build a site

### Download the Linux CLI or container

The GitHub Release for each generator tag includes static Linux binaries for x86-64 (`amd64`) and ARM64
(`arm64`). To download and verify the x86-64 binary in an empty directory, run the following on Linux.
Set `arch=arm64` for ARM64. [Release downloads](https://github.com/rust-edu/rust-edu.github.io/releases/tag/generator-v0.1.1)

```sh
version=0.1.1
arch=amd64
base=https://github.com/rust-edu/rust-edu.github.io/releases/download/generator-v$version
archive=edu-$version-linux-$arch.tar.gz
curl -fLO "$base/$archive"
curl -fLO "$base/SHA256SUMS"
sha256sum --check --ignore-missing SHA256SUMS
tar -xzf "$archive"
sha256sum --check edu.sha256
./edu --version
```

Docker selects the appropriate Linux image on x86-64 and ARM64, including Apple Silicon. The release
provides the full image reference by digest, which works with an empty Docker login configuration.

```sh
curl -fLo image-digest.txt "$base/image-digest.txt"
docker pull "$(cat image-digest.txt)"
docker run --rm "$(cat image-digest.txt)" edu --version
```

### Install with Cargo

With Rust 1.99 or later, install version 0.1.1 from the tagged Git repository. The Cargo package is
`edu-site` and the installed command is `edu`.

```sh
cargo install --git https://github.com/rust-edu/rust-edu.github.io --tag generator-v0.1.1 --locked edu-site
edu --version
```

The version command prints `edu 0.1.1`. Cargo installs it in its bin directory, usually `~/.cargo/bin`.
To install from a local checkout instead, run this in `generator/`.

```sh
cargo install --path crates/site --locked --offline
```

Run `edu` in the site directory containing `site.yaml`, `content/` and `layouts/`. To try the
[example fixture](crates/site/tests/sites/valid) after installing from Git, get a copy of the release:

```sh
git clone --depth 1 --branch generator-v0.1.1 https://github.com/rust-edu/rust-edu.github.io
cd rust-edu.github.io/generator
```

From `generator/`, copy the fixture to a new directory and build it there.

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
edu-markdown = { git = "https://github.com/rust-edu/rust-edu.github.io", tag = "generator-v0.1.1" }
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

To test generator edits against rust-edu.org, run `make check-generator` from the website repository root.
Use `make serve-candidate` there for an interactive preview. The website's checks, previews and deploy use the
release commit in `generator.rev`; see [How builds select the generator](../README.md#how-builds-select-the-generator).
