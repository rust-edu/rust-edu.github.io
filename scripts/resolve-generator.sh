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
check_ancestry() {
    if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = false ] \
        && [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ]
    then
        git merge-base --is-ancestor "$rev" HEAD 2>/dev/null \
            || fail "$rev is not an ancestor of HEAD; pin a merged generator release"
    fi
}

if [ "$#" -eq 1 ] && [ "$1" = --check ]; then
    check_ancestry
    exit 0
fi
[ "$#" -eq 0 ] || fail 'usage: sh scripts/resolve-generator.sh [--check]'

check_workspace() {
    for manifest in Cargo.toml crates/site/Cargo.toml crates/markdown/Cargo.toml crates/yaml/Cargo.toml crates/template/Cargo.toml; do
        [ -f "$1/$manifest" ] || fail "$rev is missing generator/$manifest"
    done
    sh scripts/check-generator-lock.sh "$1/Cargo.lock" >/dev/null || fail "$rev has an invalid generator/Cargo.lock"
}

cache="$(pwd -P)/.cache/generator"
workspace="$cache/$rev"
if [ -d "$workspace" ]; then
    check_ancestry
    check_workspace "$workspace"
else
    if ! git cat-file -e "$rev" 2>/dev/null \
        || { [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] && ! git cat-file -e "$rev^{tree}" 2>/dev/null; }
    then
        # Git refuses simultaneous writers to a shallow clone. A peer resolving the same
        # pin can finish that fetch for us; limit the wait in case the lock is stale.
        if ! fetch_log=$(git fetch --no-tags --no-write-fetch-head --depth=1 origin "$rev" 2>&1); then
            shallow_lock=$(git rev-parse --git-path shallow.lock)
            waited=0
            while [ -f "$shallow_lock" ] && [ "$waited" -lt 60 ]; do
                sleep 1
                waited=$((waited + 1))
            done
            if ! git cat-file -e "$rev" 2>/dev/null; then
                printf '%s\n' "$fetch_log" >&2
                fail "cannot fetch $rev from origin; check the release commit"
            fi
        fi
    fi
    [ "$(git cat-file -t "$rev" 2>/dev/null)" = commit ] || fail "$rev must name a commit"
    check_ancestry
    [ "$(git cat-file -t "$rev:generator" 2>/dev/null)" = tree ] || fail "$rev has no generator/ workspace"

    mkdir -p "$cache" || fail "cannot create cache at $cache"
    stage=$(mktemp -d "$cache/.extract.XXXXXXXX") || fail "cannot stage the workspace in $cache"
    trap 'rm -rf "$stage"' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$stage/$rev" || fail "cannot stage generator/ at $rev"
    git archive --format=tar "$rev:generator" > "$stage/tree.tar" || fail "cannot archive generator/ at $rev"
    tar -xf "$stage/tree.tar" -C "$stage/$rev" || fail "cannot extract generator/ at $rev"
    check_workspace "$stage/$rev"

    # Moving into the parent installs the entire directory in one rename. A concurrent run
    # may already have installed a complete, nonempty directory under the same name.
    if ! mv "$stage/$rev" "$cache/" 2>/dev/null; then
        [ -d "$workspace" ] || fail "cannot install the workspace at $workspace"
        check_workspace "$workspace"
    fi
fi
printf '%s\n' "$workspace"
