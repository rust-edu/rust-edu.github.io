#!/bin/sh
# Exercise the routing of ci.yml: which checks each kind of change runs, in a fixture repository
# with real Git objects, and the required status that gathers their results.
set -eu
# Work in the fixture repository below even when a Git hook runs this test: a hook sets GIT_DIR
# and similar variables for its own repository, where `git commit` would then land.
# shellcheck disable=SC2046 # Git prints one variable name per word.
unset $(git rev-parse --local-env-vars)
repo=$(pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-routing.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
# Each commit and merge of the fixture has this author, also where the account has no name, as on
# GitHub's runners.
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.org
export GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.org

fail() { echo "ci routing test: $*" >&2; exit 1; }
commit() { git add -A && git commit -qm "$1"; }
# A branch from the base commit, for the next case.
start() { git checkout -q -B "$1" "$base"; }
# The checks that the classifier picks, with its arguments, against those that the case expects.
expect() {
    name=$1
    want=$2
    shift 2
    got=$(sh "$repo/scripts/classify-changes.sh" "$@" 2> "$work/log" | tr '\n' ' ')
    [ "$got" = "$want" ] || { cat "$work/log" >&2; fail "$name: expected '$want', got '$got'"; }
}
site='site=true generator=false '
generator='site=false generator=true '
both='site=true generator=true '

git init -q -b main "$work/site"
cd "$work/site"
mkdir -p content/news docs/design generator/crates/site generator/docs
for file in content/news/post.md content/news/photo.png docs/editing.md generator/crates/site/lib.rs \
    generator/docs/guide.md Makefile site.yaml; do
    printf 'base\n' > "$file"
done
printf '%040d\n' 0 > generator.rev
commit 'Base'
base=$(git rev-parse HEAD)

start content
printf 'edit\n' >> content/news/post.md
commit 'Edit a post'
expect 'a content change' "$site" "$base" HEAD

start generator
printf 'edit\n' >> generator/crates/site/lib.rs
commit 'Edit the generator'
expect 'a generator change' "$generator" "$base" HEAD

start mixed
printf 'edit\n' >> content/news/post.md
printf 'edit\n' >> generator/crates/site/lib.rs
commit 'Edit a post and the generator'
expect 'a mixed change' "$both" "$base" HEAD

start rename-in-content
git mv content/news/photo.png content/news/campus.png
commit 'Rename a photo'
expect 'a rename inside the content' "$site" "$base" HEAD

# Rename detection would list only the new path and skip the site check, which the old one needs.
start rename-across
git mv docs/editing.md generator/docs/editing.md
commit 'Move a guide into the generator'
expect 'a rename from the docs into generator/' "$both" "$base" HEAD

start delete-content
git rm -q content/news/photo.png
commit 'Delete a photo'
expect 'a deleted page asset' "$site" "$base" HEAD

start delete-generator
git rm -q generator/crates/site/lib.rs
commit 'Delete a generator file'
expect 'a deleted generator file' "$generator" "$base" HEAD

start docs
printf 'edit\n' >> docs/editing.md
commit 'Edit a guide'
expect 'a docs change' "$site" "$base" HEAD

start pin
printf '%040d\n' 1 > generator.rev
commit 'Update the pin'
expect 'a pin update' "$site" "$base" HEAD

start shared
printf 'edit\n' >> Makefile
commit 'Edit the Makefile'
expect 'a shared tooling change' "$both" "$base" HEAD

start unknown
printf 'new\n' > notes.txt
commit 'Add a top-level file'
expect 'an unrecognized path' "$both" "$base" HEAD

start not-ascii
printf 'new\n' > 'docs/design/Plan-0099—Example.md'
commit 'Add a design note'
expect 'a path that is not ASCII' "$site" "$base" HEAD

start quoted
printf 'new\n' > 'content/news/a"b.md'
commit 'Add a page with a quote in its name'
expect 'a path that Git quotes' "$both" "$base" HEAD

start empty
expect 'a branch with no changes' "$both" "$base" HEAD
expect 'a base that Git cannot find' "$both" no-such-commit HEAD
expect 'HEAD that is not a merge, as CI sees it' "$both"

# As in CI: the merge of a content change into a main that has since changed the generator. Only
# the change of the pull request counts, also in the clone of depth 2 that the changes job uses.
git checkout -q main
printf 'edit\n' >> generator/crates/site/lib.rs
commit 'Edit the generator on main'
git checkout -q --detach main
git merge -q --no-ff -m 'Merge the pull request' content
git branch -q merge
expect 'the merge of a content change, as CI sees it' "$site"
expect 'a branch, against the main it left' "$site" main content
git clone -q --depth 2 --branch merge "file://$work/site" "$work/shallow"
cd "$work/shallow"
expect 'the merge of a content change, in a clone of depth 2' "$site"

# The required status.
pass() { sh "$repo/scripts/require-checks.sh" "$@" > "$work/log" 2>&1 || { cat "$work/log" >&2; fail "rejected $*"; }; }
reject() {
    diagnostic=$1
    shift
    if sh "$repo/scripts/require-checks.sh" "$@" > "$work/log" 2>&1; then
        fail "accepted $*"
    fi
    grep -Fq "$diagnostic" "$work/log" || { cat "$work/log" >&2; fail "missing '$diagnostic' for $*"; }
}
pass success true success false skipped
pass success false skipped true success
pass success true success true success
reject 'the site check ended in failure' success true failure false skipped
reject 'the candidate check ended in failure' success true success true failure
reject 'the candidate check ended in cancelled' success false skipped true cancelled
reject 'the site check ended in skipped' success true skipped false skipped
reject 'the changes job ended in failure' failure '' skipped '' skipped
reject 'the changes job ended in cancelled' cancelled '' skipped '' skipped
reject 'asked for no check' success false skipped false skipped
reject 'but the changes job asked for nothing' success '' skipped true success
reject 'usage' success true success
echo 'ci routing test: all cases passed'
