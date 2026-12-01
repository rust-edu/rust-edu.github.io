#!/bin/sh
# Build the pinned preview first, then exercise plain Compose with that image already cached.
set -eu
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-compose-XXXXXXXX")
project=$(basename "$work" | tr '[:upper:]' '[:lower:]')
compose() { docker compose -p "$project" -f compose.yaml "$@"; }
cleanup() {
    compose down --rmi local >/dev/null || :
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

GENERATOR_CONTEXT=$(sh scripts/resolve-generator.sh)
export GENERATOR_CONTEXT BUILDKIT_PROGRESS=plain
compose build site
GENERATOR_CONTEXT=
if compose up --no-start > "$work/up.log" 2>&1; then
    echo 'plain docker compose up reused a cached preview without the generator pin' >&2
    exit 1
fi
if ! grep -Fq 'for Compose, run make serve-docker' "$work/up.log"; then
    cat "$work/up.log" >&2
    exit 1
fi
