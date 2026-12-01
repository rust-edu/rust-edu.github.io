#!/bin/sh
# Run from the repository root. Print the pinned workspace path, or only check the pin with --check.
set -eu

fail() {
    printf 'generator.rev:1:1: error: %s\n' "$*" >&2
    exit 1
}

[ -f generator.rev ] || fail 'missing generator.rev; record the full generator release commit'
# Compare the original bytes: shell variables lose trailing newlines and cannot hold NUL.
rev=$(LC_ALL=C tr -cd '0-9a-f' < generator.rev) || fail 'cannot read generator.rev'
if [ "${#rev}" -ne 40 ] || ! {
    printf '%s\n' "$rev" | cmp -s - generator.rev || printf '%s' "$rev" | cmp -s - generator.rev
}; then
    fail 'expected one full 40-character lowercase hexadecimal Git commit'
fi

# A pinned release must already be on main. Forks that copy only main can fetch it from there,
# and a squash or rebase merge drops commits that only a pull request's branch contains. A clone
# of a fork names this repository `upstream` (README.md, Branch workflow), and its fork's main
# may lag behind, so upstream/main counts too.
main=refs/remotes/origin/main
bases="$main refs/remotes/upstream/main"
is_shallow() {
    [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ]
}
# With "strict", fail when the history at hand cannot show that the release is on main. Otherwise
# check only what the history can show, so that previews also work in a shallow clone.
check_merged() {
    found=
    for base in $bases; do
        git rev-parse -q --verify "$base^{commit}" >/dev/null 2>&1 || continue
        # A shallow clone cuts parents but adds none, so a match is reliable even there.
        git merge-base --is-ancestor "$rev" "$base" 2>/dev/null && return 0
        found="${found:+$found or }${base#refs/remotes/}"
    done
    if [ -n "$found" ] && [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = false ]; then
        fail "$rev is not on $found; pin a generator release that is merged into main" \
            "(if it was merged recently, run git fetch, or sync your fork's main)"
    fi
    [ "${1-}" = strict ] || return 0
    if ! git rev-parse --git-dir >/dev/null 2>&1; then
        fail "cannot check that $rev is on main outside a Git clone"
    elif is_shallow; then
        fail "cannot check that $rev is on main in a shallow clone; run git fetch --unshallow origin"
    else
        fail "cannot check that $rev is on main without origin/main; run git fetch origin main"
    fi
}

if [ "$#" -eq 1 ] && [ "$1" = --check ]; then
    check_merged strict
    exit 0
fi
[ "$#" -eq 0 ] || fail 'usage: sh scripts/resolve-generator.sh [--check]'

check_workspace() {
    for manifest in Cargo.toml crates/site/Cargo.toml crates/markdown/Cargo.toml crates/yaml/Cargo.toml crates/template/Cargo.toml; do
        [ -f "$1/$manifest" ] || fail "$rev is missing generator/$manifest"
    done
    sh scripts/check-generator-lock.sh "$1/Cargo.lock" >/dev/null || fail "$rev has an invalid generator/Cargo.lock"
}

# The checksum of each file in a workspace, without Cargo's target/ and without this list itself.
checksums() {
    (cd "$1" && find . \( -path ./target -o -path ./.cksum \) -prune -o -type f -exec cksum {} + | LC_ALL=C sort)
}
# A cached workspace is reused only while each file recorded at extraction is unchanged and present.
# Files added since, such as an editor's settings, do not count.
unchanged() {
    [ -s "$1/.cksum" ] && [ -z "$(checksums "$1" | LC_ALL=C comm -23 "$1/.cksum" -)" ]
}

cache="$(pwd -P)/.cache/generator"
workspace="$cache/$rev"
if [ -d "$workspace" ] && unchanged "$workspace"; then
    check_merged
    check_workspace "$workspace"
else
    git rev-parse --git-dir >/dev/null 2>&1 \
        || fail "cannot read $rev without Git history; clone the repository with git (a ZIP download has none)"
    if [ -d "$workspace" ]; then
        why='differs from generator/ at that commit'
        [ -s "$workspace/.cksum" ] || why='has no list of checksums yet'
        printf 'note: .cache/generator/%s %s; extracting it again\n' "$rev" "$why" >&2
    fi
    if ! git cat-file -e "$rev" 2>/dev/null \
        || { [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] && ! git cat-file -e "$rev^{tree}" 2>/dev/null; }
    then
        if is_shallow; then
            # Fetch only the pinned commit, which a shallow clone records as one more boundary.
            fetch="--depth=1 origin $rev"
            lock=shallow.lock
        else
            # A full clone stays full. A missing release means origin/main is out of date, and
            # updating it brings the release together with the history that check_merged reads.
            fetch="origin +refs/heads/main:$main"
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
    fi
    [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] || fail "$rev must name a commit"
    check_merged
    [ "$(git cat-file -t "$rev:generator" 2>/dev/null)" = tree ] || fail "$rev has no generator/ workspace"

    mkdir -p "$cache" || fail "cannot create cache at $cache"
    stage=$(mktemp -d "$cache/.extract.XXXXXXXX") || fail "cannot stage the workspace in $cache"
    trap 'rm -rf "$stage"' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$stage/$rev" || fail "cannot stage generator/ at $rev"
    git archive --format=tar "$rev:generator" > "$stage/tree.tar" || fail "cannot archive generator/ at $rev"
    tar -xf "$stage/tree.tar" -C "$stage/$rev" || fail "cannot extract generator/ at $rev"
    check_workspace "$stage/$rev"
    checksums "$stage/$rev" > "$stage/$rev/.cksum" || fail "cannot record the files of generator/ at $rev"

    # A stale copy moves into the stage, which the trap removes. Moving into the parent then installs
    # the entire directory in one rename. A concurrent run may already have installed a complete,
    # nonempty directory under the same name.
    [ ! -d "$workspace" ] || mv "$workspace" "$stage/stale" 2>/dev/null || :
    if ! mv "$stage/$rev" "$cache/" 2>/dev/null; then
        [ -d "$workspace" ] || fail "cannot install the workspace at $workspace"
        check_workspace "$workspace"
    fi
fi
printf '%s\n' "$workspace"
