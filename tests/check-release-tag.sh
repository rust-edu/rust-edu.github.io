#!/bin/sh
set -eu
for var in $(git rev-parse --local-env-vars); do unset "$var"; done
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
script="$(pwd)/scripts/generator-release-commit.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q -b main
git config user.name Fixture
git config user.email fixture@example.org
git commit -qm first --allow-empty
first=$(git rev-parse HEAD)
git tag -a generator-v0.1.0 -m first
git commit -qm second --allow-empty
git tag generator-v0.2.0
git update-ref refs/remotes/origin/main HEAD
test "$(sh "$script" generator-v0.1.0 "$first")" = "$first"
test "$(sh "$script" generator-v0.2.0)" = "$(git rev-parse HEAD)"
git switch -qc work
git commit -qm unmerged --allow-empty
git tag generator-v0.3.0
reject() {
    if sh "$script" "$@" >/dev/null 2>&1; then echo "unexpectedly accepted $*" >&2; exit 1; fi
}
reject generator-v0.3.0
reject generator-v0.2.0 "$first"
reject generator-v9.9.9
reject main
reject 'generator-v0.1.0^'
echo 'Release tags resolve to the expected commit on main.'
