#!/bin/sh
# Exercise the resolver with real Git objects: a fixture of the generator's repository, reached as
# a file:// URL through GENERATOR_REPO, and a copy of the website's scripts that pins its commits.
set -eu
# Work in the fixture repositories below even when a Git hook runs this test: a hook sets GIT_DIR
# and similar variables for its own repository, where `git commit` would then land.
unset $(git rev-parse --local-env-vars)
repo=$(pwd -P)
# The fixture's workspace files come from the release that this website pins, fetched or cached
# before the test limits Git to file:// URLs.
source=$(sh scripts/resolve-generator.sh)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-pin.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file

fail() { echo "generator pin test: $*" >&2; exit 1; }
commit() { git -c user.name=Fixture -c user.email=fixture@example.org commit -qm "$1"; }
resolve() { sh scripts/resolve-generator.sh "$@"; }
pin() { printf '%s\n' "$1" > generator.rev; }
reject() {
    diagnostic=$1
    shift
    if resolve "$@" > "$work/output" 2> "$work/error"; then
        fail "expected rejection for $diagnostic"
    fi
    grep -Fq "$diagnostic" "$work/error" || { cat "$work/error" >&2; fail "missing $diagnostic"; }
}
# The guard of `make check` passes, with a note when the cache cannot show that the commit is on
# main.
notes() {
    diagnostic=$1
    resolve --check 2> "$work/note" || { cat "$work/note" >&2; fail "the guard rejected the pin: $diagnostic"; }
    grep -Fq "$diagnostic" "$work/note" || { cat "$work/note" >&2; fail "missing the note $diagnostic"; }
}
quiet() {
    resolve --check 2> "$work/note" || { cat "$work/note" >&2; fail "the guard rejected a pin on main"; }
    [ ! -s "$work/note" ] || { cat "$work/note" >&2; fail "the guard noted a pin that the cache shows on main"; }
}

# The generator's repository: a commit without the workspace, a release, and commits that the
# resolver refuses.
git init -q -b main "$work/cms"
cd "$work/cms"
printf 'readme\n' > README.md
git add README.md
commit "Before the workspace"
before_workspace=$(git rev-parse HEAD)

cp "$source/Cargo.toml" "$source/Cargo.lock" "$source/clippy.toml" "$source/rustfmt.toml" .
cp -R "$source/crates" .
printf 'release\n' > marker
git add -A
commit "Generator release"
release=$(git rev-parse HEAD)

printf 'source = "registry+https://example.org/"\n' >> Cargo.lock
git add Cargo.lock
commit "Workspace with an external dependency"
bad_lock=$(git rev-parse HEAD)

git show "$release:Cargo.lock" > Cargo.lock
git rm -q clippy.toml
git add Cargo.lock
commit "Workspace without the clippy.toml that the Docker build copies"
no_clippy=$(git rev-parse HEAD)

git show "$release:clippy.toml" > clippy.toml
printf 'candidate\n' > marker
git add -A
commit "Main advances past the release"

# A generator change that a pull request proposed but main never received.
git checkout -qb unmerged-candidate "$release"
printf 'side-branch\n' > marker
git add marker
commit "Unmerged generator candidate"
unmerged=$(git rev-parse HEAD)
git checkout -q main
export GENERATOR_REPO="file://$work/cms"

# The website: its scripts and a pin, in a folder whose name has a space.
mkdir -p "$work/site checkout/scripts"
cp "$repo/scripts/resolve-generator.sh" "$repo/scripts/check-generator-lock.sh" "$work/site checkout/scripts/"
cd "$work/site checkout"
git init -q -b main
pin "$release"
notes 'before the cache has it'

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
[ -z "$(git -c core.quotePath=false for-each-ref)" ] || fail "the resolver wrote refs into the website's clone"
quiet
resolve --check-merged

# Once fetched, the commit works offline, even after a Git GC of the cache.
export GENERATOR_REPO="file://$work/unavailable"
git --git-dir=.cache/generator/.repo gc -q --prune=now
[ "$(resolve)" = "$workspace" ] || fail "warm resolution changed the workspace path"
mv "$workspace" "$work/first-extraction"
[ "$(resolve)" = "$workspace" ] || fail "the cache could not recreate the workspace offline"
cmp "$workspace/marker" "$work/first-extraction/marker"
quiet
reject 'cannot fetch main of' --check-merged

# An edited, damaged or extended cache is extracted again, offline, rather than used or blamed on
# the commit.
printf 'edited in the cache\n' > "$workspace/marker"
[ "$(resolve 2> "$work/note")" = "$workspace" ] || fail "an edited cache moved the workspace"
[ "$(cat "$workspace/marker")" = release ] || fail "an edit in the cache reached the pinned workspace"
grep -Fq 'extracting it again' "$work/note" || { cat "$work/note" >&2; fail "missing the note about the cache"; }
rm "$workspace/crates/site/Cargo.toml"
[ "$(resolve 2>/dev/null)" = "$workspace" ] || fail "a damaged cache was blamed on the commit"
[ -f "$workspace/crates/site/Cargo.toml" ] || fail "a damaged cache was not repaired"
printf 'fn main() {}\n' > "$workspace/crates/site/build.rs"
[ "$(resolve 2>/dev/null)" = "$workspace" ] || fail "an added file moved the workspace"
[ ! -e "$workspace/crates/site/build.rs" ] || fail "a file added to the cache reached the pinned workspace"
# Cargo's target/ and hidden files, such as an editor's settings, keep the cache.
mkdir "$workspace/target" "$workspace/.idea"
: > "$workspace/target/kept"
: > "$workspace/.idea/kept"
: > "$workspace/crates/site/.DS_Store"
resolve > /dev/null 2> "$work/note"
[ -f "$workspace/target/kept" ] && [ -f "$workspace/.idea/kept" ] && [ -f "$workspace/crates/site/.DS_Store" ] \
    || fail "an unchanged cache was extracted again"
[ ! -s "$work/note" ] || { cat "$work/note" >&2; fail "an unchanged cache printed a note"; }

# Let a peer finish resolution and start using target/ just before the outer resolver creates
# its stage. The outer resolver must inspect the current workspace when it gets the install lock.
mkdir "$work/bin"
cat > "$work/bin/mktemp" <<'EOF'
#!/bin/sh
set -eu
export PATH="$ORIGINAL_PATH"
installed=$(sh scripts/resolve-generator.sh)
mkdir "$installed/target"
: > "$installed/target/in-use"
exec mktemp "$@"
EOF
chmod +x "$work/bin/mktemp"
rm -rf "$workspace"
(
    export ORIGINAL_PATH="$PATH" PATH="$work/bin:$PATH"
    [ "$(resolve)" = "$workspace" ]
) || fail "a run that finished second rejected the copy of the first"
[ -f "$workspace/target/in-use" ] || fail "a run replaced the copy that another run had installed"

# The resolver reads its own cache even when GIT_DIR names another repository, as in a Git hook.
(export GIT_DIR="$work/cms/.git"; [ "$(resolve)" = "$workspace" ]) || fail "GIT_DIR of a hook moved the cache"

export GENERATOR_REPO="file://$work/cms"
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
quiet

# Commits that are not releases on main.
pin ffffffffffffffffffffffffffffffffffffffff
notes 'before the cache has it'
reject 'cannot fetch ffffffffffffffffffffffffffffffffffffffff from'
reject 'cannot fetch ffffffffffffffffffffffffffffffffffffffff from' --check-merged
pin "$unmerged"
reject 'is not on main of'
reject 'is not on main of' --check-merged
reject 'is not on main of' --check
pin "$before_workspace"
reject 'is missing Cargo.toml'
pin "$bad_lock"
reject 'invalid Cargo.lock'
pin "$no_clippy"
reject 'is missing clippy.toml'

# Commits merged after the cache last fetched main. The cache holds the candidate from its
# rejection above, so the offline guard still sees it off main, and says how to look again;
# resolving it fetches main again.
cd "$work/cms"
git -c user.name=Fixture -c user.email=fixture@example.org merge -q --no-edit -X theirs unmerged-candidate > /dev/null
printf 'second\n' > marker
git add marker
commit "Second generator release"
second=$(git rev-parse HEAD)
cd "$work/site checkout"
pin "$unmerged"
reject 'make guard-merged' --check
[ "$(cat "$(resolve)/marker")" = side-branch ] || fail "a candidate merged later selected the wrong workspace"
quiet
# That fetch brought the second release too.
pin "$second"
quiet
workspace=$(resolve)
[ "$(cat "$workspace/marker")" = second ] || fail "the second release selected the wrong workspace"
# A restored directory, internally consistent, may belong to another release. The pinned Git tree
# is the authority for the marker in this directory.
pin "$second"
rm -rf "$workspace"
cp -R "$work/first-extraction" "$workspace"
[ "$(resolve 2>/dev/null)" = "$workspace" ] && [ "$(cat "$workspace/marker")" = second ] \
    || fail "a restored cache overrode the selected release"

# A personal attributes file, read from ~/.config/git/attributes by default, may ask for CRLF line
# endings, but the resolver still extracts every file of the release byte for byte.
mkdir -p "$work/xdg/git"
printf '* text eol=crlf\n' > "$work/xdg/git/attributes"
rm -rf "$workspace"
workspace=$(XDG_CONFIG_HOME="$work/xdg" resolve) || fail "a personal attributes file broke the pinned workspace"
git -C "$work/cms" -c core.quotePath=false ls-tree -r --name-only "$second" > "$work/release-files"
while IFS= read -r file; do
    git -C "$work/cms" cat-file blob "$second:$file" | cmp -s - "$workspace/$file" \
        || fail "a personal attributes file changed $file in the pinned workspace"
done < "$work/release-files"

# The lockfile guard names the line of a crate that the list lacks; a pin to a release that adds
# a crate adds it to the list.
lock_check=scripts/check-generator-lock.sh
added=edu-pin-test-fixture
sh "$lock_check" "$workspace/Cargo.lock" > /dev/null
{ cat "$workspace/Cargo.lock"; printf '\n[[package]]\nname = "%s"\nversion = "0.1.0"\n' "$added"; } > "$work/added.lock"
added_line=$(grep -n "^name = \"$added\"\$" "$work/added.lock" | cut -d: -f1)
if sh "$lock_check" "$work/added.lock" 2> "$work/error"; then fail "accepted an unlisted crate"; fi
grep -Fq "added.lock:$added_line:1: error: Cargo.lock lists \`$added\`" "$work/error" \
    || { cat "$work/error" >&2; fail "missing the line of the unlisted crate"; }
sed "s/^crates='/crates='$added /" "$lock_check" > "$work/lock-check" && mv "$work/lock-check" "$lock_check"
sh "$lock_check" "$work/added.lock" > /dev/null
[ "$(resolve)" = "$workspace" ] || fail "a listed crate that the release lacks rejected the pin"
{ cat "$workspace/Cargo.lock"; printf '\n[[package]]\nname = "edu-site"\nversion = "0.1.0"\n'; } > "$work/twice.lock"
if sh "$lock_check" "$work/twice.lock" 2> "$work/error"; then fail "accepted a crate listed twice"; fi

# A copy of the website without Git history, such as a ZIP download, builds too: the generator
# comes from its own repository.
mkdir "$work/zip"
cp -R scripts "$work/zip/"
printf '%s\n' "$release" > "$work/zip/generator.rev"
cd "$work/zip"
export GIT_CEILING_DIRECTORIES="$work"
[ "$(cat "$(resolve)/marker")" = release ] || fail "a copy without Git history selected the wrong workspace"
resolve --check-merged
echo 'The generator pin resolves, offline once fetched, and rejects every commit that is not a release on main.'
