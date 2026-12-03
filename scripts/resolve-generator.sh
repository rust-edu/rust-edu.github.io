#!/bin/sh
# Run from the repository root. Print the pinned workspace path, or only check the pin: --check
# checks it as far as the history of this clone shows, and --check-merged fails unless that
# history shows that the release is on main, so it needs the full history that CI checks out.
set -eu

fail() {
    printf 'generator.rev:1:1: error: %s\n' "$*" >&2
    exit 1
}
note() {
    printf 'note: %s\n' "$*" >&2
}

case "$#:${1-}" in
    0:) mode=resolve ;;
    1:--check) mode=check ;;
    1:--check-merged) mode=merged ;;
    *) fail 'usage: sh scripts/resolve-generator.sh [--check | --check-merged]' ;;
esac

# Use the repository of the working directory, even when a Git hook, or a script of another
# repository, has set GIT_DIR or a similar variable for its own repository.
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || :

[ -f generator.rev ] || fail 'missing generator.rev; record the full generator release commit'
# Compare the original bytes: shell variables lose trailing newlines and cannot hold NUL.
rev=$(LC_ALL=C tr -cd '0-9a-f' < generator.rev) || fail 'cannot read generator.rev'
if [ "${#rev}" -ne 40 ] || ! {
    printf '%s\n' "$rev" | cmp -s - generator.rev || printf '%s' "$rev" | cmp -s - generator.rev
}; then
    fail 'expected one full 40-character lowercase hexadecimal Git commit'
fi

in_git() {
    git rev-parse --git-dir >/dev/null 2>&1
}
is_shallow() {
    [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ]
}
have_commit() {
    git cat-file -e "$rev^{commit}" 2>/dev/null
}

# A pinned release must already be on main. Forks that copy only main can fetch it from there,
# and a squash or rebase merge drops commits that only a pull request's branch contains. A clone
# of a fork names this repository `upstream` (README.md, Branch workflow), and its fork's main
# may lag behind, so upstream/main counts too.
main=refs/remotes/origin/main
main_refspec=refs/heads/main:$main
bases="$main refs/remotes/upstream/main"
# Fail when the history at hand shows that the release is not on main. When it cannot show
# either, as in a shallow clone, fail too with "strict", note it with "note", and otherwise pass,
# so that previews work in a shallow clone.
check_merged() {
    found=
    if have_commit; then
        for base in $bases; do
            git rev-parse -q --verify "$base^{commit}" >/dev/null 2>&1 || continue
            # A shallow clone cuts parents but adds none, so a match is reliable even there.
            status=0
            git merge-base --is-ancestor "$rev" "$base" 2>/dev/null || status=$?
            [ "$status" -ne 0 ] || return 0
            # 1 means that the release is not an ancestor; other statuses are errors, which show nothing.
            [ "$status" -ne 1 ] || found="${found:+$found or }${base#refs/remotes/}"
        done
    fi
    if [ -n "$found" ] && [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = false ]; then
        fail "$rev is not on $found; pin a generator release that is merged into main" \
            "(if it was merged recently, run git fetch, or sync your fork's main)"
    fi
    hint=
    if ! in_git; then
        why='outside a Git clone'
    elif ! have_commit; then
        why='before this clone has it'
    elif is_shallow; then
        why='in a shallow clone'
        hint="run git fetch --unshallow origin $main_refspec"
    else
        why='without origin/main'
        hint="run git fetch origin $main_refspec"
    fi
    case ${1-} in
        strict) fail "cannot check that $rev is on main $why${hint:+; $hint}" ;;
        note) note "cannot check that $rev is on main $why; CI does, with make guard-merged" ;;
    esac
}

# Fetch the release when this clone lacks it.
fetch_release() {
    if git cat-file -e "$rev" 2>/dev/null \
        && { [ "$(git cat-file -t "$rev" 2>/dev/null)" != commit ] || git cat-file -e "$rev^{tree}" 2>/dev/null; }
    then
        return 0
    fi
    if is_shallow; then
        # Keep the fetched commit reachable so that offline cache validation also survives Git GC.
        fetch="--depth=1 origin $rev:refs/edu/generator/$rev"
        lock=shallow.lock
    else
        # A full clone stays full. A missing release means origin/main is out of date, and
        # updating it brings the release together with the history that check_merged reads.
        fetch="origin +$main_refspec"
        lock=$main.lock
    fi
    # Git refuses simultaneous writers to the shallow file or to a ref. A peer resolving the
    # same pin can finish that fetch for us; limit the wait in case the lock is stale.
    # $fetch is split into its words on purpose; none of them contains a space.
    if ! fetch_log=$(git fetch --no-tags --no-write-fetch-head $fetch 2>&1); then
        lock=$(git rev-parse --git-path "$lock")
        waited=0
        while [ -f "$lock" ] && [ "$waited" -lt 60 ]; do
            sleep 1
            waited=$((waited + 1))
        done
        if ! git cat-file -e "$rev" 2>/dev/null; then
            printf '%s\n' "$fetch_log" >&2
            fail "cannot fetch $rev from origin; pin a generator release that is merged into main"
        fi
    fi
}

case $mode in
    check)
        check_merged note
        exit 0
        ;;
    merged)
        if in_git; then
            fetch_release
            [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] || fail "$rev must name a commit"
        fi
        check_merged strict
        exit 0
        ;;
esac

# The files that the builds read beside crates/: Cargo builds the workspace, and the Docker build
# copies the two settings files too.
check_workspace() {
    for file in Cargo.toml Cargo.lock crates/site/Cargo.toml clippy.toml rustfmt.toml; do
        [ -f "$1/$file" ] || fail "$rev is missing generator/$file"
    done
    sh scripts/check-generator-lock.sh --pinned "$1/Cargo.lock" >/dev/null || fail "$rev has an invalid generator/Cargo.lock"
}

in_git || fail "cannot read $rev without Git history; clone the repository with git (a ZIP download has none)"
fetch_release
[ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] || fail "$rev must name a commit"
check_merged
[ "$(git cat-file -t "$rev:generator" 2>/dev/null)" = tree ] || fail "$rev has no generator/ workspace"

cache="$(pwd -P)/.cache/generator"
workspace="$cache/$rev"
lock_dir="$cache/$rev.lock"
mkdir -p "$cache" || fail "cannot create cache at $cache"
stage=$(mktemp -d "$cache/.extract.XXXXXXXX") || fail "cannot stage the workspace in $cache"
locked=
cleanup() {
    if [ -n "$locked" ]; then rmdir "$lock_dir"; fi
    rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# A fresh index contains the object IDs from the release, even if a different release's entire
# cache was restored here. The checkout's index, sparse patterns and file monitor stay separate.
# The root .gitattributes is outside generator/, so the release is extracted as committed: Git
# reads no personal or system attributes file, which could ask for CRLF or another encoding.
git_dir=$(git rev-parse --absolute-git-dir)
cache_git() {
    GIT_INDEX_FILE="$stage/index" GIT_ATTR_NOSYSTEM=1 git --git-dir="$git_dir" -c core.hooksPath=/dev/null \
        -c core.sparseCheckout=false -c core.fsmonitor=false -c core.splitIndex=false \
        -c core.autocrlf=false -c core.eol=lf -c core.attributesFile=/dev/null "$@"
}
cache_git --work-tree="$stage" read-tree "$rev:generator" || fail "cannot read generator/ at $rev"
unchanged() {
    [ -d "$workspace" ] && [ ! -L "$workspace" ] || return 1
    cache_git --work-tree="$workspace" update-index --really-refresh >/dev/null || return 1
    extra=$(cache_git --work-tree="$workspace" ls-files --others --exclude=/target/ --exclude='.*') || return 1
    [ -z "$extra" ]
}

# Only the lock holder inspects or replaces this revision's directory. A resolver that arrives
# after another build has started sees the installed tree and keeps the build's target/ in place.
waited=0
until mkdir "$lock_dir" 2>/dev/null; do
    [ "$waited" -lt 60 ] || fail "timed out waiting for $lock_dir; if all resolvers have stopped, remove the empty lock directory"
    sleep 1
    waited=$((waited + 1))
done
locked=1
if unchanged; then
    check_workspace "$workspace"
else
    mkdir "$stage/workspace"
    cache_git --work-tree="$stage/workspace" checkout-index --all || fail "cannot extract generator/ at $rev"
    check_workspace "$stage/workspace"
    if [ -e "$workspace" ] || [ -L "$workspace" ]; then
        note ".cache/generator/$rev differs from generator/ at that commit; extracting it again"
        mv "$workspace" "$stage/stale" || fail "cannot move the stale workspace at $workspace"
    fi
    mv "$stage/workspace" "$workspace" || fail "cannot install the workspace at $workspace"
fi
printf '%s\n' "$workspace"
