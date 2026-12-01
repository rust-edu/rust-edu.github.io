#!/bin/sh
# Check Cargo's generated lockfile: generator/Cargo.lock, or with --pinned the lockfile of the
# release in generator.rev.
set -euf
pinned=
if [ "${1-}" = --pinned ]; then
    pinned=1
    shift
fi
if [ "$#" -ne 1 ]; then
    echo 'usage: sh scripts/check-generator-lock.sh [--pinned] LOCKFILE' >&2
    exit 1
fi
lock=$1
if [ ! -f "$lock" ]; then
    echo "$lock:1:1: error: there is no $lock" >&2
    exit 1
fi

# The crates of this repository, which generator/Cargo.lock lists exactly. A crate copied into
# generator/crates/ has no source line, so the names are checked too. A pull request that adds a
# crate adds it here; the pinned release may lack it until generator.rev names a release with it.
crates='edu-markdown edu-site edu-template edu-yaml'
# Crates that a pull request removed, which only the pinned release may still list. A pull request
# that removes a crate moves its name here, and a later one deletes the name once generator.rev
# names a release without it.
retired=''

sources=$({ grep -n '^[[:space:]]*source[[:space:]]*=' "$lock" || :; } | cut -d: -f1)
if [ -n "$sources" ]; then
    for line in $sources; do
        echo "$lock:$line:1: error: Cargo.lock lists a crate from a registry or git; the generator uses the Rust standard library only" >&2
    done
    exit 1
fi

names=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$lock" | LC_ALL=C sort)
listed=" $(printf '%s ' $names)"
packages=$(grep -c '^\[\[package\]\]$' "$lock") || :
status=0
for name in $names; do
    case " $crates ${pinned:+$retired }" in
        *" $name "*) ;;
        *)
            line=$(grep -nFx "name = \"$name\"" "$lock" | head -n 1 | cut -d: -f1)
            echo "$lock:${line:-1}:1: error: Cargo.lock lists \`$name\`, which is not a generator crate: $crates" >&2
            status=1
            ;;
    esac
done
if [ -z "$pinned" ]; then
    for crate in $crates; do
        case $listed in
            *" $crate "*) ;;
            *)
                echo "$lock:1:1: error: Cargo.lock does not list \`$crate\`; a pull request that removes a crate moves it from crates to retired in scripts/check-generator-lock.sh" >&2
                status=1
                ;;
        esac
    done
fi
[ "$status" -eq 0 ] || exit 1
if [ -n "$(printf '%s\n' "$names" | uniq -d)" ] || [ "$packages" != "$(printf '%s\n' "$names" | grep -c .)" ]; then
    echo "$lock:1:1: error: expected each generator package once, with its name" >&2
    exit 1
fi
case $listed in
    *" edu-site "*) ;;
    *)
        echo "$lock:1:1: error: Cargo.lock does not list edu-site, which provides edu" >&2
        exit 1
        ;;
esac
echo "$lock:" $names
