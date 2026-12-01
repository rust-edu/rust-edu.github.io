#!/bin/sh
# Exercise the resolver with real Git objects and a filesystem-only origin, from a shallow and a
# full clone.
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

git init -q -b main "$work/origin"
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

# A generator change that a pull request proposed but main never received.
git checkout -qb unmerged-candidate "$release"
printf 'side-branch\n' > generator/marker
git add generator/marker
commit "Unmerged generator candidate"
unmerged=$(git rev-parse HEAD)
git checkout -q main
git clone -q --no-tags --depth=1 "file://$(pwd -P)" "$work/site checkout"
git clone -q --no-tags "file://$(pwd -P)" "$work/full checkout"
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

# An edited or damaged cache is extracted again, offline, rather than used or blamed on the commit.
printf 'edited in the cache\n' > "$workspace/marker"
[ "$(resolve 2> "$work/note")" = "$workspace" ] || fail "an edited cache moved the workspace"
[ "$(cat "$workspace/marker")" = release ] || fail "an edit in the cache reached the pinned workspace"
grep -Fq 'extracting it again' "$work/note" || { cat "$work/note" >&2; fail "missing the note about the cache"; }
rm "$workspace/crates/site/Cargo.toml"
[ "$(resolve 2>/dev/null)" = "$workspace" ] || fail "a damaged cache was blamed on the commit"
[ -f "$workspace/crates/site/Cargo.toml" ] || fail "a damaged cache was not repaired"
# Files added since extraction, such as Cargo's target/ or an editor's settings, keep the cache.
mkdir "$workspace/target" "$workspace/.idea"
: > "$workspace/target/kept"
: > "$workspace/.idea/kept"
resolve > /dev/null 2> "$work/note"
[ -f "$workspace/target/kept" ] && [ -f "$workspace/.idea/kept" ] || fail "an unchanged cache was extracted again"
[ ! -s "$work/note" ] || { cat "$work/note" >&2; fail "an unchanged cache printed a note"; }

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
# The format passes; a shallow clone cannot show that the release is on main.
printf '%s' "$release" > generator.rev
reject 'in a shallow clone' --check
printf '%s\n' ffffffffffffffffffffffffffffffffffffffff > generator.rev
reject "$pin_error"
printf '%s\n' "$before_workspace" > generator.rev
reject "$pin_error"
printf '%s\n' "$bad_lock" > generator.rev
reject 'Cargo.lock'

# A full clone shows whether the release is on origin/main, where single-branch forks fetch it.
cd "$work/full checkout"
[ "$(git rev-parse --is-shallow-repository)" = false ] || fail "fixture clone is shallow"
resolve --check
[ "$(cat "$(resolve)/marker")" = release ] || fail "full clone selected the wrong workspace"

# A pull request's own commit is an ancestor of HEAD, but a squash or rebase merge leaves it out
# of main. Neither it nor an unmerged side branch may be pinned.
git checkout -qb own-release
printf 'own-branch\n' > generator/marker
git add generator/marker
commit "Generator change pinned by its own pull request"
git rev-parse HEAD > generator.rev
reject 'is not on origin/main' --check
reject 'is not on origin/main'
printf '%s\n' "$unmerged" > generator.rev
reject 'is not on origin/main' --check
reject 'is not on origin/main'

# A release merged after this clone was made. Resolving it updates origin/main rather than
# making the clone shallow, so its history stays whole and later merges still work.
cd "$work/origin"
printf 'second\n' > generator/marker
git add generator/marker
commit "Second generator release"
second=$(git rev-parse HEAD)
cd "$work/full checkout"
git checkout -q main
history=$(git rev-list --count HEAD)
printf '%s\n' "$second" > generator.rev
workspace=$(resolve)
[ "$(cat "$workspace/marker")" = second ] || fail "full clone selected the wrong second release"
[ "$(git rev-parse --is-shallow-repository)" = false ] || fail "fetching the release made the full clone shallow"
[ "$(git rev-list --count "$second")" -eq $((history + 1)) ] || fail "the second release lost its history"
git merge -q --ff-only origin/main
resolve --check

# A clone of a fork branches from upstream/main, which may hold a release that the fork's own
# main lacks.
git remote add upstream "$(git remote get-url origin)"
git fetch -q --no-tags upstream main
git update-ref refs/remotes/origin/main "$release"
resolve --check
printf '%s\n' "$unmerged" > generator.rev
reject 'is not on origin/main or upstream/main' --check
printf '%s\n' "$second" > generator.rev

# Without origin/main the check cannot run, while a preview still can.
git remote remove upstream
git update-ref -d refs/remotes/origin/main
reject 'without origin/main' --check
[ "$(resolve)" = "$workspace" ] || fail "a preview required origin/main"

# A pull request that adds a crate lists it before generator.rev moves to a release with it, so
# the pinned lockfile may name fewer crates than the list.
lock_check=scripts/check-generator-lock.sh
{ cat generator/Cargo.lock; printf '\n[[package]]\nname = "edu-minify"\nversion = "0.1.0"\n'; } > "$work/five.lock"
minify_line=$(grep -n '^name = "edu-minify"$' "$work/five.lock" | cut -d: -f1)
if sh "$lock_check" "$work/five.lock" 2> "$work/error"; then fail "accepted an unlisted crate"; fi
grep -Fq "five.lock:$minify_line:1: error: Cargo.lock lists \`edu-minify\`" "$work/error" \
    || { cat "$work/error" >&2; fail "missing the line of the unlisted crate"; }
sed "s/^allowed='/allowed='edu-minify /" "$lock_check" > "$work/lock-check" && mv "$work/lock-check" "$lock_check"
sh "$lock_check" "$work/five.lock" > /dev/null
[ "$(resolve)" = "$workspace" ] || fail "a listed crate that the release lacks rejected the pin"

# A copy without Git history, such as a ZIP download, gets a diagnostic instead of Git's error.
mkdir "$work/zip"
cp -R scripts "$work/zip/"
printf '%s\n' "$release" > "$work/zip/generator.rev"
cd "$work/zip"
export GIT_CEILING_DIRECTORIES="$work"
reject 'without Git history'
reject 'outside a Git clone' --check
