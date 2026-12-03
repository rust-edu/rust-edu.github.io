#!/bin/sh
# Check that Cargo's lockfile lists exactly the crates of this workspace, each once, and none from a
# registry or Git: the generator uses the Rust standard library only.
#
#   sh scripts/check-lock.sh Cargo.lock
set -euf
if [ "$#" -ne 1 ]; then
    echo 'usage: sh scripts/check-lock.sh LOCKFILE' >&2
    exit 1
fi
lock=$1
if [ ! -f "$lock" ]; then
    echo "$lock:1:1: error: there is no $lock" >&2
    exit 1
fi

# A crate copied into crates/ has no source line, so the names are checked too. A pull request that
# adds or removes a crate changes this list.
crates='edu-markdown edu-site edu-template edu-yaml'

status=0
sources=$({ grep -n '^[[:space:]]*source[[:space:]]*=' "$lock" || :; } | cut -d: -f1)
for line in $sources; do
    echo "$lock:$line:1: error: Cargo.lock lists a crate from a registry or Git; the generator uses the Rust standard library only" >&2
    status=1
done

names=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$lock" | LC_ALL=C sort)
for name in $names; do
    case " $crates " in
        *" $name "*) ;;
        *)
            line=$(grep -nFx "name = \"$name\"" "$lock" | head -n 1 | cut -d: -f1)
            echo "$lock:${line:-1}:1: error: Cargo.lock lists \`$name\`, which is not a crate of this workspace: $crates" >&2
            status=1
            ;;
    esac
done
for crate in $crates; do
    case " $(printf '%s ' $names)" in
        *" $crate "*) ;;
        *)
            echo "$lock:1:1: error: Cargo.lock does not list \`$crate\`; a pull request that removes a crate also removes it from scripts/check-lock.sh" >&2
            status=1
            ;;
    esac
done
packages=$(grep -c '^\[\[package\]\]$' "$lock") || :
if [ -n "$(printf '%s\n' "$names" | uniq -d)" ] || [ "$packages" != "$(printf '%s\n' "$names" | grep -c .)" ]; then
    echo "$lock:1:1: error: expected each crate once, with its name" >&2
    status=1
fi
[ "$status" -eq 0 ] || exit 1
echo "$lock:" $names
