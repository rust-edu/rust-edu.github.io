#!/bin/sh
# Exercise the resolver with real Git objects and a filesystem-only origin, from a shallow and a
# full clone.
set -eu
# Work in the fixture repositories below even when a Git hook runs this test: a hook sets GIT_DIR
# and similar variables for its own repository, where `git commit` would then land.
unset $(git rev-parse --local-env-vars)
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
# The guard of `make check` passes, with a note when the history cannot show that the release is
# on main.
notes() {
    diagnostic=$1
    resolve --check 2> "$work/note" || { cat "$work/note" >&2; fail "the guard rejected the pin: $diagnostic"; }
    grep -Fq "$diagnostic" "$work/note" || { cat "$work/note" >&2; fail "missing the note $diagnostic"; }
}

git init -q -b main "$work/origin"
cd "$work/origin"
mkdir scripts
cp "$repo/scripts/resolve-generator.sh" "$repo/scripts/check-generator-lock.sh" scripts/
cp "$repo/rust-toolchain.toml" "$repo/.gitattributes" .
git add scripts rust-toolchain.toml .gitattributes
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
git add generator/Cargo.lock
git rm -q generator/clippy.toml
commit "Workspace without the clippy.toml that the Docker build copies"
no_clippy=$(git rev-parse HEAD)

git show "$release:generator/clippy.toml" > generator/clippy.toml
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
# Git for Windows writes text files with CRLF line endings by default. .gitattributes keeps the
# files that the scripts read as LF, and the resolver extracts the release as committed.
git clone -q --no-tags -c core.autocrlf=true "file://$(pwd -P)" "$work/full checkout"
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
git gc -q --prune=now
printf 'uncommitted edit\n' > generator/marker
[ "$(resolve)" = "$workspace" ] || fail "warm resolution changed the workspace path"
[ "$(cat "$workspace/marker")" = release ] || fail "working-tree changes reached the pinned copy"
mv "$workspace" "$work/first-extraction"
[ "$(resolve)" = "$workspace" ] || fail "local Git objects could not recreate the workspace offline"
cmp "$workspace/marker" "$work/first-extraction/marker"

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
# The format passes, but a shallow clone cannot show that the release is on main: the guard of
# `make check` notes that, and the guard of CI fails.
printf '%s' "$release" > generator.rev
notes 'in a shallow clone'
reject 'in a shallow clone' --check-merged
# A single-branch clone of a topic does not track origin/main. Follow the diagnostic verbatim.
(
    git clone -q --no-tags --depth=1 --branch unmerged-candidate "$origin" "$work/topic checkout"
    cd "$work/topic checkout"
    printf '%s\n' "$release" > generator.rev
    refspec=refs/heads/main:refs/remotes/origin/main
    reject "run git fetch --unshallow origin $refspec" --check-merged
    git fetch -q --unshallow origin "$refspec"
    resolve --check-merged
)
# The resolver reads this clone even when GIT_DIR names another repository, as in a Git hook.
(export GIT_DIR="$work/origin/.git"; reject 'in a shallow clone' --check-merged)
printf '%s\n' ffffffffffffffffffffffffffffffffffffffff > generator.rev
reject "$pin_error"
printf '%s\n' "$before_workspace" > generator.rev
reject "$pin_error"
printf '%s\n' "$bad_lock" > generator.rev
reject 'Cargo.lock'
printf '%s\n' "$no_clippy" > generator.rev
reject 'is missing generator/clippy.toml'

# A full clone shows whether the release is on origin/main, where single-branch forks fetch it.
cd "$work/full checkout"
[ "$(git rev-parse --is-shallow-repository)" = false ] || fail "fixture clone is shallow"
resolve --check-merged
resolve --check 2> "$work/note"
[ ! -s "$work/note" ] || { cat "$work/note" >&2; fail "the guard noted a release that is on main"; }
[ "$(cat "$(resolve)/marker")" = release ] || fail "full clone selected the wrong workspace"
# The root .gitattributes is outside generator/, and a release has none of its own. A personal
# attributes file, read from ~/.config/git/attributes by default, may ask for CRLF line endings,
# but the resolver still extracts every file of the release byte for byte.
mkdir -p "$work/xdg/git"
printf '* text eol=crlf\n' > "$work/xdg/git/attributes"
rm -rf "$(resolve)"
workspace=$(XDG_CONFIG_HOME="$work/xdg" resolve) || fail "a personal attributes file broke the pinned workspace"
git -c core.quotePath=false ls-tree -r --name-only "$release:generator" > "$work/release-files"
while IFS= read -r file; do
    git cat-file blob "$release:generator/$file" | cmp -s - "$workspace/$file" \
        || fail "a personal attributes file changed generator/$file in the pinned workspace"
done < "$work/release-files"

# A pull request's own commit is an ancestor of HEAD, but a squash or rebase merge leaves it out
# of main. Neither it nor an unmerged side branch may be pinned.
git checkout -qb own-release
printf 'own-branch\n' > generator/marker
git add generator/marker
commit "Generator change pinned by its own pull request"
git rev-parse HEAD > generator.rev
reject 'is not on origin/main' --check
reject 'is not on origin/main' --check-merged
reject 'is not on origin/main'
printf '%s\n' "$unmerged" > generator.rev
reject 'is not on origin/main' --check
reject 'is not on origin/main' --check-merged
reject 'is not on origin/main'

# A release merged after this clone was made. The guard of `make check` runs before the website
# check fetches it, and a release that this clone lacks is not one that is off main.
cd "$work/origin"
printf 'second\n' > generator/marker
git add generator/marker
commit "Second generator release"
second=$(git rev-parse HEAD)
cd "$work/full checkout"
git checkout -q main
history=$(git rev-list --count HEAD)
printf '%s\n' "$second" > generator.rev
notes 'before this clone has it'
# Resolving it updates origin/main rather than making the clone shallow, so its history stays
# whole and later merges still work.
workspace=$(resolve)
[ "$(cat "$workspace/marker")" = second ] || fail "full clone selected the wrong second release"
# A restored directory and all its metadata may be internally consistent and belong to a
# different release. The pinned Git tree is the authority for the marker in this directory.
mv "$workspace" "$work/second-extraction"
cp -R "$work/first-extraction" "$workspace"
[ "$(cat "$workspace/marker")" = release ] || fail "fixture did not restore the earlier release"
[ "$(resolve)" = "$workspace" ] && [ "$(cat "$workspace/marker")" = second ] \
    || fail "a restored cache overrode the selected release"
[ "$(git rev-parse --is-shallow-repository)" = false ] || fail "fetching the release made the full clone shallow"
[ "$(git rev-list --count "$second")" -eq $((history + 1)) ] || fail "the second release lost its history"
git merge -q --ff-only origin/main
resolve --check-merged
# The guard of CI fetches a release that this clone lacks, as the website check would.
cd "$work/origin"
printf 'third\n' > generator/marker
git add generator/marker
commit "Third generator release"
third=$(git rev-parse HEAD)
cd "$work/full checkout"
printf '%s\n' "$third" > generator.rev
resolve --check-merged
[ "$(git rev-parse --is-shallow-repository)" = false ] || fail "the guard made the full clone shallow"

# A clone of a fork branches from upstream/main, which may hold a release that the fork's own
# main lacks.
git remote add upstream "$(git remote get-url origin)"
git fetch -q --no-tags upstream main
git update-ref refs/remotes/origin/main "$release"
resolve --check-merged
printf '%s\n' "$unmerged" > generator.rev
reject 'is not on origin/main or upstream/main' --check-merged
printf '%s\n' "$second" > generator.rev

# Without origin/main the check cannot run, while a preview still can.
git remote remove upstream
git update-ref -d refs/remotes/origin/main
reject 'run git fetch origin refs/heads/main:refs/remotes/origin/main' --check-merged
notes 'without origin/main'
[ "$(resolve)" = "$workspace" ] || fail "a preview required origin/main"

# generator/Cargo.lock lists exactly the crates of the guard. A pull request that adds a crate
# lists it there before generator.rev names a release with it, so the pinned lockfile may lack it.
# The fixture crate has a name that the generator will never use.
lock_check=scripts/check-generator-lock.sh
added=edu-pin-test-fixture
sh "$lock_check" generator/Cargo.lock > /dev/null
{ cat generator/Cargo.lock; printf '\n[[package]]\nname = "%s"\nversion = "0.1.0"\n' "$added"; } > "$work/added.lock"
added_line=$(grep -n "^name = \"$added\"\$" "$work/added.lock" | cut -d: -f1)
if sh "$lock_check" "$work/added.lock" 2> "$work/error"; then fail "accepted an unlisted crate"; fi
grep -Fq "added.lock:$added_line:1: error: Cargo.lock lists \`$added\`" "$work/error" \
    || { cat "$work/error" >&2; fail "missing the line of the unlisted crate"; }
sed "s/^crates='/crates='$added /" "$lock_check" > "$work/lock-check" && mv "$work/lock-check" "$lock_check"
sh "$lock_check" "$work/added.lock" > /dev/null
if sh "$lock_check" generator/Cargo.lock 2> "$work/error"; then fail "accepted a lockfile without a listed crate"; fi
grep -Fq "Cargo.lock does not list \`$added\`" "$work/error" || { cat "$work/error" >&2; fail "missing the unlisted crate"; }
[ "$(resolve)" = "$workspace" ] || fail "a listed crate that the release lacks rejected the pin"
# A pull request that removes a crate moves it to retired, which only the pinned lockfile may list.
sed -e "s/ edu-yaml'\$/'/" -e "s/^retired='/retired='edu-yaml /" "$lock_check" > "$work/lock-check" \
    && mv "$work/lock-check" "$lock_check"
if sh "$lock_check" generator/Cargo.lock 2> "$work/error"; then fail "accepted a retired crate"; fi
grep -Fq "Cargo.lock lists \`edu-yaml\`" "$work/error" || { cat "$work/error" >&2; fail "missing the retired crate"; }
[ "$(resolve)" = "$workspace" ] || fail "a retired crate that the release still has rejected the pin"

# A copy without Git history, such as a ZIP download, gets a diagnostic instead of Git's error.
mkdir "$work/zip"
cp -R scripts "$work/zip/"
printf '%s\n' "$release" > "$work/zip/generator.rev"
cd "$work/zip"
export GIT_CEILING_DIRECTORIES="$work"
reject 'without Git history'
reject 'outside a Git clone' --check-merged
notes 'outside a Git clone'
