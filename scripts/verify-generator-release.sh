#!/bin/sh
# Check a generator release as a new user would get it: from its Git URL and tag, in an empty
# directory outside any checkout, with an empty Cargo home and the user's default Rust.
#
#   sh scripts/verify-generator-release.sh https://github.com/rust-edu/edu v0.1.1
#   sh scripts/verify-generator-release.sh "file://$PWD/../edu" v0.1.1     an export before its push
#
# The URL is that of a repository laid out as rust-edu/edu is, with the workspace at its root, and the
# tag a release tag of it such as v0.1.1; a generator-v* tag of rust-edu.github.io is not.
#
# It runs the release's own `make check`, installs `edu` with `cargo install --git … --locked`,
# checks and builds the release's fixture site with it, and builds and runs a separate Cargo project
# that depends on `edu-markdown` and `edu-site` at the tag. It needs the network only to reach the
# URL and, if rustup lacks it, the Rust of the release's rust-toolchain.toml.
set -eu

fail() {
    printf 'verify-generator-release: error: %s\n' "$*" >&2
    exit 1
}
step() { printf '\n== %s\n' "$*"; }

[ "$#" -eq 2 ] && [ -n "$1" ] || fail 'usage: sh scripts/verify-generator-release.sh URL TAG'
url=$1
tag=$2
printf '%s\n' "$tag" | grep -Eqx 'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' \
    || fail "$tag is not a release tag of rust-edu/edu such as v0.1.1"
version=${tag#v}

work=$(mktemp -d "${TMPDIR:-/tmp}/edu-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
# A Cargo home of its own, so that nothing cached or configured on this computer helps, and no
# target directory, rustflags or Git directory from the caller's environment.
export CARGO_HOME="$work/cargo-home"
unset CARGO_TARGET_DIR CARGO_BUILD_TARGET_DIR RUSTFLAGS RUSTDOCFLAGS CARGO_ENCODED_RUSTFLAGS
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || :
cd "$work"

step "Clone $tag of $url"
git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" "$url" release
commit=$(git -C release rev-parse HEAD)
echo "$tag is commit $commit"

step 'Run the checks of the release'
make -C release check

step "Install edu with Cargo ($(rustc --version))"
cargo install -q --git "$url" --tag "$tag" --locked --root "$work/root" edu-site
edu="$work/root/bin/edu"
reported=$("$edu" --version)
echo "$reported"
[ "$reported" = "edu $version" ] || fail "edu reports \"$reported\", not \"edu $version\""

step 'Check and build the fixture site with the installed edu'
cp -R release/crates/site/tests/sites/valid site
(cd site && "$edu" check && "$edu" build)
[ -f site/public/index.html ] || fail 'edu build wrote no public/index.html'

step 'Build and run a Cargo project that depends on the libraries at the tag'
cargo new -q --vcs none --name consumer consumer
cat >> consumer/Cargo.toml << EOF
edu-markdown = { git = "$url", tag = "$tag" }
edu-site = { git = "$url", tag = "$tag" }
EOF
cat > consumer/src/main.rs << 'EOF'
use std::io::Write;
use std::path::Path;

use edu_site::{Command, Error};

pub fn check_site(root: &Path, out: &mut impl Write) -> Result<(), Error> {
    edu_site::run(&Command::Check, root, out)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let html = edu_markdown::to_html("Hello, **Rust**!")?;
    print!("{html}");
    let site = std::env::args_os().nth(1).ok_or("usage: consumer SITE")?;
    check_site(Path::new(&site), &mut std::io::stderr())?;
    Ok(())
}
EOF
output=$(cargo run -q --manifest-path consumer/Cargo.toml -- "$work/site")
echo "$output"
[ "$output" = '<p>Hello, <strong>Rust</strong>!</p>' ] || fail 'the consumer printed something else'
# Cargo records the URL in a normal form of its own, without `..` for one, so the source of each
# crate is checked by its tag and commit: git+URL?tag=TAG#COMMIT.
for crate in edu-markdown edu-site; do
    awk -v name="$crate" -v suffix="?tag=$tag#$commit" '
        $0 == "name = \"" name "\"" { found = 1; next }
        found && /^source = / {
            seen = 1; found = 0
            source = $0; sub(/^source = "/, "", source); sub(/"$/, "", source)
            ok = source ~ /^git\+/ && substr(source, length(source) - length(suffix) + 1) == suffix
        }
        END { exit !(seen && ok) }
    ' consumer/Cargo.lock || fail "consumer/Cargo.lock does not record $crate at $tag ($commit)"
done
echo "consumer/Cargo.lock records $tag as $commit"
cargo run -q --manifest-path consumer/Cargo.toml --locked --offline -- "$work/site" > /dev/null \
    || fail 'a locked, offline second run of the consumer failed'

step "$tag of $url passed"
