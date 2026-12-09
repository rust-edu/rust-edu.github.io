#!/bin/sh
# Check the Cargo.lock of the generator release that generator.rev pins, before any build reads it:
# it lists only the crates named below, each once, and none from a registry or Git, since the
# generator uses the Rust standard library only. The resolver runs it on each extracted release:
#
#   sh scripts/check-generator-lock.sh LOCKFILE
set -euf
if [ "$#" -ne 1 ]; then
    echo 'usage: sh scripts/check-generator-lock.sh LOCKFILE' >&2
    exit 1
fi
lock=$1
if [ ! -f "$lock" ]; then
    echo "$lock:1:1: error: there is no $lock" >&2
    exit 1
fi

# The crates of rust-edu-cms. A pin to a release that adds a crate adds it here, in the same pull
# request, so that a reviewer of the pin sees it; a release that removes one may leave it here.
crates='edu-markdown edu-site edu-template edu-yaml'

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
    case " $crates " in
        *" $name "*) ;;
        *)
            line=$(grep -nFx "name = \"$name\"" "$lock" | head -n 1 | cut -d: -f1)
            echo "$lock:${line:-1}:1: error: Cargo.lock lists \`$name\`, which is not a generator crate: $crates; a pin to a release that adds a crate adds it to scripts/check-generator-lock.sh" >&2
            status=1
            ;;
    esac
done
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
