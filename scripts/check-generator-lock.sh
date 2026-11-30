#!/bin/sh
# Check Cargo's generated lockfile for either the working or the pinned workspace.
set -eu
lock=$1
if [ ! -f "$lock" ]; then
    echo "$lock:1:1: error: there is no $lock" >&2
    exit 1
fi

expected='edu-markdown edu-site edu-template edu-yaml'
sources=$({ grep -n '^[[:space:]]*source[[:space:]]*=' "$lock" || :; } | cut -d: -f1)
if [ -n "$sources" ]; then
    for line in $sources; do
        echo "$lock:$line:1: error: Cargo.lock lists a crate from a registry or git; the generator uses the Rust standard library only" >&2
    done
    exit 1
fi

names=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$lock" | LC_ALL=C sort | paste -sd ' ' -)
packages=$(grep -c '^\[\[package\]\]$' "$lock") || :
if [ "$names" != "$expected" ] || [ "$packages" != 4 ]; then
    echo "$lock:1:1: error: expected exactly these generator packages: $expected" >&2
    exit 1
fi
echo "$lock: $names"
