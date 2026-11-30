#!/bin/sh
# Exercise the resolver with real Git objects and a shallow, filesystem-only origin.
set -eu
repo=$(pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-pin.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file

fail() { echo "generator pin test: $*" >&2; exit 1; }
commit() { git -c user.name=Fixture -c user.email=fixture@example.org commit -qm "$1"; }
resolve() { sh scripts/resolve-generator.sh "$@"; }
reject() {
    diagnostic=$1
    shift
    if resolve "$@" > "$work/output" 2> "$work/error"; then
        fail "expected rejection for $diagnostic"
    fi
    grep -Fq "$diagnostic" "$work/error" || { cat "$work/error" >&2; fail "missing $diagnostic"; }
}

git init -q "$work/origin"
cd "$work/origin"
mkdir scripts
cp "$repo/scripts/resolve-generator.sh" "$repo/scripts/check-generator-lock.sh" scripts/
cp "$repo/rust-toolchain.toml" .
git add scripts rust-toolchain.toml
commit "Before the generator workspace"
before_workspace=$(git rev-parse HEAD)

mkdir generator
cp "$repo/generator/Cargo.toml" "$repo/generator/Cargo.lock" "$repo/generator/clippy.toml" "$repo/generator/rustfmt.toml" generator/
cp -R "$repo/generator/crates" generator/
printf 'release\n' > generator/marker
git add generator
commit "Generator release"
release=$(git rev-parse HEAD)

printf 'source = "registry+https://example.org/"\n' >> generator/Cargo.lock
git add generator/Cargo.lock
commit "Workspace with an external dependency"
bad_lock=$(git rev-parse HEAD)

git show "$release:generator/Cargo.lock" > generator/Cargo.lock
printf 'candidate\n' > generator/marker
printf '%s\n' "$release" > generator.rev
git add generator generator.rev
commit "Website pins the release while the candidate advances"
git clone -q --no-tags --depth=1 "file://$(pwd -P)" "$work/site checkout"
cd "$work/site checkout"
if git cat-file -e "$release^{commit}" 2>/dev/null; then fail "fixture already contains the release"; fi

# A site check and a preview can request the first fetch at the same time.
resolve > "$work/first-path" &
first=$!
resolve > "$work/second-path" &
second=$!
wait "$first"
wait "$second"
cmp "$work/first-path" "$work/second-path"
workspace=$(cat "$work/first-path")
case "$workspace" in /*) ;; *) fail "expected an absolute workspace path";; esac
[ "$(cat "$workspace/marker")" = release ] || fail "cold fetch selected the wrong workspace"
[ ! -e "$workspace/generator.rev" ] || fail "cache contains the website"
origin=$(git remote get-url origin)
git remote set-url origin "$work/unavailable"
printf 'uncommitted edit\n' > generator/marker
[ "$(resolve)" = "$workspace" ] || fail "warm resolution changed the workspace path"
[ "$(cat "$workspace/marker")" = release ] || fail "working-tree changes reached the pinned copy"
mv "$workspace" "$work/first-extraction"
[ "$(resolve)" = "$workspace" ] || fail "local Git objects could not recreate the workspace offline"
cmp "$workspace/marker" "$work/first-extraction/marker"

git remote set-url origin "$origin"
pin_error='generator.rev:1:1: error:'
mv generator.rev "$work/original-pin"
reject "$pin_error" --check
for value in '' main --help abc123 AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "$release extra"; do
    printf '%s\n' "$value" > generator.rev
    reject "$pin_error" --check
done
printf '%s\n\n' "$release" > generator.rev
reject "$pin_error" --check
printf '%s\000\n' "$release" > generator.rev
reject "$pin_error" --check
printf '%s' "$release" > generator.rev
resolve --check
printf '%s\n' ffffffffffffffffffffffffffffffffffffffff > generator.rev
reject "$pin_error"
printf '%s\n' "$before_workspace" > generator.rev
reject "$pin_error"
printf '%s\n' "$bad_lock" > generator.rev
reject 'Cargo.lock'

# In a full history checkout, the pinned release must be an ancestor of HEAD so shallow
# single-branch forks can still fetch it from their own origin.
cd "$work/origin"
main_branch=$(git symbolic-ref --short HEAD)
git checkout -qb unmerged-candidate "$release"
printf 'side-branch\n' > generator/marker
git add generator/marker
commit "Unmerged generator candidate"
unmerged=$(git rev-parse HEAD)
git checkout -q "$main_branch"
printf '%s\n' "$unmerged" > generator.rev
reject 'is not an ancestor of HEAD' --check
reject 'is not an ancestor of HEAD'
