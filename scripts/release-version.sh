#!/bin/sh
# Check the version of a new release of the site against the releases before it, and print its tag:
#
#   sh scripts/release-version.sh VERSION
#
# A version is MAJOR.MINOR.PATCH, numbers without leading zeros, from 1.0.0 on, and above the
# version of every v tag of the repository: the release workflow runs this with all of them fetched.
set -eu
version=${1-}
number='(0|[1-9][0-9]*)'
if ! printf '%s\n' "$version" | grep -Eqx "$number\.$number\.$number"; then
    echo "release: error: \`$version\` is not a version such as 1.2.0: MAJOR.MINOR.PATCH, without leading zeros" >&2
    exit 1
fi
if [ "${version%%.*}" -lt 1 ]; then
    echo "release: error: the releases of the site start at 1.0.0, not $version" >&2
    exit 1
fi

# Whether version $1 is above version $2.
above() {
    old_ifs=$IFS
    IFS=.
    # shellcheck disable=SC2086 # Split on the dots.
    set -- $1 $2
    IFS=$old_ifs
    [ "$1" -gt "$4" ] || { [ "$1" -eq "$4" ] && { [ "$2" -gt "$5" ] || { [ "$2" -eq "$5" ] && [ "$3" -gt "$6" ]; }; }; }
}

for tag in $(git tag --list 'v[0-9]*'); do
    earlier=${tag#v}
    printf '%s\n' "$earlier" | grep -Eqx "$number\.$number\.$number" || continue
    if ! above "$version" "$earlier"; then
        echo "release: error: $version is not above the release $tag; choose a later version" >&2
        exit 1
    fi
done
printf 'v%s\n' "$version"
