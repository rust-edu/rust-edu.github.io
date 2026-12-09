#!/bin/sh
# Run from the repository root. generator.rev pins a commit of the generator's repository,
# rust-edu/rust-edu-cms, that is on its main. Print the path of that commit's workspace, or only
# check the pin:
#
#   sh scripts/resolve-generator.sh                 the workspace, in .cache/generator/<commit>/
#   sh scripts/resolve-generator.sh --check         the pin's format, and as far as the cache shows,
#                                                   that the commit is on main; offline
#   sh scripts/resolve-generator.sh --check-merged  fetches main and fails unless the commit is on it
#
# The commits come from the generator's repository, fetched once into .cache/generator/.repo, a
# repository of its own: this clone's history and refs stay as they are, and later runs work
# offline. GENERATOR_REPO names another repository to fetch from, such as a fork of rust-edu-cms
# or a local clone of it.
set -eu

repo=${GENERATOR_REPO:-https://github.com/rust-edu/rust-edu-cms.git}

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

# Use the repositories named below, even when a Git hook, or a script of another repository, has
# set GIT_DIR or a similar variable for its own repository.
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || :

[ -f generator.rev ] || fail 'missing generator.rev; record the full commit of a generator release'
# Compare the original bytes: shell variables lose trailing newlines and cannot hold NUL.
rev=$(LC_ALL=C tr -cd '0-9a-f' < generator.rev) || fail 'cannot read generator.rev'
if [ "${#rev}" -ne 40 ] || ! {
    printf '%s\n' "$rev" | cmp -s - generator.rev || printf '%s' "$rev" | cmp -s - generator.rev
}; then
    fail 'expected one full 40-character lowercase hexadecimal Git commit'
fi

cache="$(pwd -P)/.cache/generator"
store=$cache/.repo
main=refs/remotes/origin/main
# The locks that this resolver holds, which it removes when it stops, however it stops.
repo_lock=
rev_lock=
stage=
cleanup() {
    if [ -n "$repo_lock" ]; then rmdir "$repo_lock" 2>/dev/null || :; fi
    if [ -n "$rev_lock" ]; then rmdir "$rev_lock" 2>/dev/null || :; fi
    if [ -n "$stage" ]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

store_git() {
    git --git-dir="$store" -c core.hooksPath=/dev/null "$@"
}
have_commit() {
    [ -d "$store" ] && [ "$(store_git cat-file -t "$rev" 2>/dev/null)" = commit ] \
        && store_git cat-file -e "$rev^{tree}" 2>/dev/null
}
# 0 when the cache shows the commit on main, 1 when it shows that it is not, 2 when it cannot tell.
on_main() {
    have_commit || return 2
    store_git rev-parse -q --verify "$main^{commit}" > /dev/null 2>&1 || return 2
    status=0
    store_git merge-base --is-ancestor "$rev" "$main" 2>/dev/null || status=$?
    case $status in
        0 | 1) return "$status" ;;
        *) return 2 ;;
    esac
}
not_on_main() {
    fail "$rev is not on main of $repo${1-}; pin a generator release that is merged into its main"
}

# One resolver at a time writes to the cache's repository, or installs a commit's workspace. A lock
# is a directory, which mkdir creates or refuses atomically; limit the wait in case it is stale.
take_lock() {
    waited=0
    until mkdir "$1" 2>/dev/null; do
        [ "$waited" -lt 120 ] || fail "timed out waiting for $1; if all resolvers have stopped, remove the empty lock directory"
        sleep 1
        waited=$((waited + 1))
    done
}

# Bring main of the generator's repository into the cache, and the pinned commit if main lacks it:
# a commit of a pull request, which on_main then rejects. GitHub serves SHA-1 repositories only, so
# the cache is one too, whatever init.defaultObjectFormat says.
fetch() {
    mkdir -p "$cache" || fail "cannot create the cache at $cache"
    take_lock "$cache/.repo.lock"
    repo_lock=$cache/.repo.lock
    if [ "$(store_git rev-parse --is-bare-repository 2>/dev/null)" != true ]; then
        rm -rf "$store"
        git -c init.defaultBranch=main init -q --bare --object-format=sha1 "$store" \
            || fail "cannot create a repository at $store"
    fi
    if ! log=$(store_git fetch --no-tags --no-write-fetch-head "$repo" "+refs/heads/main:$main" 2>&1); then
        printf '%s\n' "$log" >&2
        fail "cannot fetch main of $repo; check the network, or set GENERATOR_REPO to a clone of rust-edu-cms"
    fi
    if ! have_commit; then
        # Keep the commit reachable, so that a Git GC of the cache does not remove it.
        store_git fetch -q --no-tags --no-write-fetch-head "$repo" "+$rev:refs/edu/generator/$rev" 2>/dev/null || :
    fi
    rmdir "$repo_lock"
    repo_lock=
}

case $mode in
    check)
        status=0
        on_main || status=$?
        case $status in
            0) ;;
            1) not_on_main ' as the cache last fetched it (make guard-merged fetches it again)' ;;
            *) note "cannot check that $rev is on main of $repo before the cache has it; CI does, with make guard-merged" ;;
        esac
        exit 0
        ;;
    merged)
        fetch
        have_commit || fail "cannot fetch $rev from $repo; pin a generator release that is merged into its main"
        status=0
        on_main || status=$?
        case $status in
            0) exit 0 ;;
            1) not_on_main ;;
            *) fail "cannot check that $rev is on main of $repo" ;;
        esac
        ;;
esac

have_commit || fetch
have_commit || fail "cannot fetch $rev from $repo; pin a generator release that is merged into its main"
status=0
on_main || status=$?
if [ "$status" -eq 1 ]; then
    # The cache's main may be older than the merge of the commit: look again.
    fetch
    status=0
    on_main || status=$?
    [ "$status" -ne 1 ] || not_on_main
fi

# The files that the builds read beside crates/: Cargo builds the workspace, and the Docker build
# copies the two settings files too.
check_workspace() {
    for file in Cargo.toml Cargo.lock crates/site/Cargo.toml clippy.toml rustfmt.toml; do
        [ -f "$1/$file" ] || fail "$rev is missing $file"
    done
    sh scripts/check-generator-lock.sh "$1/Cargo.lock" >/dev/null || fail "$rev has an invalid Cargo.lock"
}

workspace="$cache/$rev"
mkdir -p "$cache" || fail "cannot create the cache at $cache"
stage=$(mktemp -d "$cache/.extract.XXXXXXXX") || fail "cannot stage the workspace in $cache"

# A fresh index holds the object IDs of the commit, even if a different commit's entire cache was
# restored here. The commit is extracted as committed: Git reads no personal or system attributes
# file, which could ask for CRLF or another encoding.
cache_git() {
    GIT_INDEX_FILE="$stage/index" GIT_ATTR_NOSYSTEM=1 git --git-dir="$store" -c core.hooksPath=/dev/null \
        -c core.sparseCheckout=false -c core.fsmonitor=false -c core.splitIndex=false \
        -c core.autocrlf=false -c core.eol=lf -c core.attributesFile=/dev/null "$@"
}
cache_git --work-tree="$stage" read-tree "$rev^{tree}" || fail "cannot read the tree of $rev"
unchanged() {
    [ -d "$workspace" ] && [ ! -L "$workspace" ] || return 1
    cache_git --work-tree="$workspace" update-index --really-refresh >/dev/null || return 1
    extra=$(cache_git --work-tree="$workspace" ls-files --others --exclude=/target/ --exclude='.*') || return 1
    [ -z "$extra" ]
}

# Only the lock holder inspects or replaces this commit's directory. A resolver that arrives after
# another build has started sees the installed tree and keeps the build's target/ in place.
take_lock "$cache/$rev.lock"
rev_lock=$cache/$rev.lock
if unchanged; then
    check_workspace "$workspace"
else
    mkdir "$stage/workspace"
    cache_git --work-tree="$stage/workspace" checkout-index --all || fail "cannot extract $rev"
    check_workspace "$stage/workspace"
    if [ -e "$workspace" ] || [ -L "$workspace" ]; then
        note ".cache/generator/$rev differs from that commit; extracting it again"
        mv "$workspace" "$stage/stale" || fail "cannot move the stale workspace at $workspace"
    fi
    mv "$stage/workspace" "$workspace" || fail "cannot install the workspace at $workspace"
fi
printf '%s\n' "$workspace"
