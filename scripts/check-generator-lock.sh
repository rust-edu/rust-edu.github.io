#!/bin/sh
# Check Cargo's generated lockfile for either the working or the pinned workspace.
set -euf
lock=$1
if [ ! -f "$lock" ]; then
    echo "$lock:1:1: error: there is no $lock" >&2
    exit 1
fi

# The crates of this repository: the only names that a lockfile may list. A crate copied into
# generator/crates/ has no source line, so the names are checked too. Add a new crate here on
# purpose, in the pull request that adds it. Both the working and the pinned lockfile are checked
# against this list, so keep a removed crate here until generator.rev names a release without it.
allowed='edu-markdown edu-site edu-template edu-yaml'

sources=$({ grep -n '^[[:space:]]*source[[:space:]]*=' "$lock" || :; } | cut -d: -f1)
if [ -n "$sources" ]; then
    for line in $sources; do
        echo "$lock:$line:1: error: Cargo.lock lists a crate from a registry or git; the generator uses the Rust standard library only" >&2
    done
    exit 1
fi

names=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$lock" | LC_ALL=C sort)
packages=$(grep -c '^\[\[package\]\]$' "$lock") || :
status=0
for name in $names; do
    case " $allowed " in
        *" $name "*) ;;
        *)
            line=$(grep -nFx "name = \"$name\"" "$lock" | head -n 1 | cut -d: -f1)
            echo "$lock:${line:-1}:1: error: Cargo.lock lists \`$name\`, which is not a generator crate: $allowed" >&2
            status=1
            ;;
    esac
done
[ "$status" -eq 0 ] || exit 1
if [ -n "$(printf '%s\n' "$names" | uniq -d)" ] || [ "$packages" != "$(printf '%s\n' "$names" | grep -c .)" ]; then
    echo "$lock:1:1: error: expected each generator package once, with its name" >&2
    exit 1
fi
case " $(printf '%s ' $names)" in
    *" edu-site "*) ;;
    *)
        echo "$lock:1:1: error: Cargo.lock does not list edu-site, which provides edu" >&2
        exit 1
        ;;
esac
echo "$lock:" $names
