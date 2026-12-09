#!/bin/sh
# Exercise scripts/check-edu-cms-pin.sh offline: Dockerfiles that pin edu-cms well and badly, and
# releases in a local folder in place of GitHub's.
set -eu
script=$(pwd)/scripts/check-edu-cms-pin.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-cms-pin.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
digest=sha256:$(printf 'a%.0s' $(seq 64))
other=sha256:$(printf 'b%.0s' $(seq 64))
pin="FROM ghcr.io/rust-edu/edu-cms:0.2.0@$digest AS edu-cms"
mkdir -p releases/v0.2.0 releases/v1.0.0-rc.1+build.5
echo "ghcr.io/rust-edu/edu-cms@$digest" > releases/v0.2.0/image-digest.txt
echo "ghcr.io/rust-edu/edu-cms@$digest" > releases/v1.0.0-rc.1+build.5/image-digest.txt
export EDU_CMS_RELEASES="file://$work/releases"
failures=0

# expect pass|fail ERROR_PREFIX [--release]: run the script on ./Dockerfile.
expect() {
    outcome=$1
    error=$2
    shift 2
    if sh "$script" "$@" > out 2> err; then result=pass; else result=fail; fi
    if [ "$result" != "$outcome" ] || { [ -n "$error" ] && ! grep -q "^$error" err; }; then
        echo "FAIL: $case: expected $outcome${error:+ with $error}, got $result" >&2
        sed 's/^/  /' out err >&2
        failures=$((failures + 1))
    fi
}

case='a release pin'
printf '# The generator.\n%s\nFROM edu-cms AS check\n' "$pin" > Dockerfile
expect pass ''
expect pass '' --release

case='a pre-release with build metadata, whose tag spells + as _'
echo "FROM ghcr.io/rust-edu/edu-cms:1.0.0-rc.1_build.5@$digest AS edu-cms" > Dockerfile
expect pass '' --release

case='a digest that the release did not publish'
echo "FROM ghcr.io/rust-edu/edu-cms:0.2.0@$other AS edu-cms" > Dockerfile
expect pass ''
expect fail 'Dockerfile:1:1: error: release v0.2.0' --release

case='a version without a release'
echo "FROM ghcr.io/rust-edu/edu-cms:0.3.0@$digest AS edu-cms" > Dockerfile
expect fail 'Dockerfile:1:1: error: cannot fetch' --release

case='no pin'
printf 'FROM scratch AS site\n' > Dockerfile
expect fail 'Dockerfile:1:1: error: no FROM line'

case='a tag without a digest'
printf '# The generator.\nFROM ghcr.io/rust-edu/edu-cms:0.2.0 AS edu-cms\n' > Dockerfile
expect fail 'Dockerfile:2:1: error: expected'

case='a digest without a tag'
echo "FROM ghcr.io/rust-edu/edu-cms@$digest AS edu-cms" > Dockerfile
expect fail 'Dockerfile:1:1: error: expected'

case='an uppercase digest'
echo "FROM ghcr.io/rust-edu/edu-cms:0.2.0@sha256:$(printf 'A%.0s' $(seq 64)) AS edu-cms" > Dockerfile
expect fail 'Dockerfile:1:1: error: expected'

case='another stage name'
echo "FROM ghcr.io/rust-edu/edu-cms:0.2.0@$digest AS edu" > Dockerfile
expect fail 'Dockerfile:1:1: error: expected'

case='two pins'
printf '%s\n%s\n' "$pin" "$pin" > Dockerfile
expect fail 'Dockerfile:2:1: error: a second FROM line'

case='no Dockerfile'
rm Dockerfile
expect fail 'Dockerfile: error: no such file'

if [ "$failures" -ne 0 ]; then
    echo "$failures case(s) of the edu-cms pin check failed" >&2
    exit 1
fi
echo 'The edu-cms pin check passes its cases.'
