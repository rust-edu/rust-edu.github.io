#!/bin/sh
# Check the line of the Dockerfile that pins the generator, edu-cms, to the image of a release of
# rust-edu/rust-edu-cms, by tag and digest:
#
#   FROM ghcr.io/rust-edu/edu-cms:<version>@sha256:<64 lowercase hex digits> AS edu-cms
#
#   sh scripts/check-edu-cms-pin.sh [--release] [DOCKERFILE]
#
# Offline, it checks that DOCKERFILE (by default Dockerfile) has exactly one such line. With
# --release, it also fetches the image-digest.txt of that version's GitHub Release, and fails unless
# the release published that digest: rust-edu-cms publishes an image only for a tag on its main
# whose checks passed. EDU_CMS_RELEASES replaces the address of the release downloads, for tests.
set -eu
release=
if [ "${1-}" = --release ]; then
    release=1
    shift
fi
file=${1-Dockerfile}
image=ghcr.io/rust-edu/edu-cms
releases=${EDU_CMS_RELEASES:-https://github.com/rust-edu/rust-edu-cms/releases/download}
form="FROM $image:<version>@sha256:<digest> AS edu-cms"

fail() {
    echo "$file:$1:1: error: $2" >&2
    exit 1
}

[ -f "$file" ] || { echo "$file: error: no such file" >&2; exit 1; }
pins=$(grep -n "^FROM $image[:@ ]" "$file" || :)
[ -n "$pins" ] || fail 1 "no FROM line names $image; pin a release of rust-edu-cms as \`$form\`"
second=$(printf '%s\n' "$pins" | sed -n '2s/:.*//p')
[ -z "$second" ] || fail "$second" "a second FROM line names $image; keep one pin"
line=${pins%%:*}
from=${pins#*:}
if ! printf '%s\n' "$from" |
    grep -Eqx "FROM ghcr\.io/rust-edu/edu-cms:[0-9]+\.[0-9]+\.[0-9]+([-_][0-9A-Za-z._-]+)?@sha256:[0-9a-f]{64} AS edu-cms"; then
    fail "$line" "expected \`$form\`, with the version of a release and the digest of its image"
fi
reference=${from#FROM }
reference=${reference% AS edu-cms}
tag=${reference#"$image":}
tag=${tag%@*}
digest=${reference#*@}
# The image tag spells the `+` of a version as `_`, which a tag cannot hold.
version=$(printf '%s' "$tag" | tr _ +)

if [ -z "$release" ]; then
    echo "$file: edu-cms $version, $image@$digest"
    exit 0
fi
url="$releases/v$version/image-digest.txt"
published=$(curl --disable --fail --silent --show-error --location --retry 3 "$url") ||
    fail "$line" "cannot fetch $url; is v$version a release of rust-edu-cms?"
[ "$published" = "$image@$digest" ] ||
    fail "$line" "release v$version of rust-edu-cms published $published, not this digest"
echo "$file: edu-cms $version, $image@$digest, as release v$version published it"
