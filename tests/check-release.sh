#!/bin/sh
# Exercise scripts/release-version.sh and scripts/release-settings.sh offline, against a Git
# repository of tags made for the test.
set -eu
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
failures=0

# expect pass|fail ERROR_PREFIX SCRIPT ARGS...: run a release script in the test repository.
expect() {
    outcome=$1
    error=$2
    script=$3
    shift 3
    if (cd "$work/repo" && sh "$root/scripts/$script" "$@") > "$work/out" 2> "$work/err"; then
        result=pass
    else
        result=fail
    fi
    if [ "$result" != "$outcome" ] || { [ -n "$error" ] && ! grep -q "^$error" "$work/err"; }; then
        echo "FAIL: $script $*: expected $outcome${error:+ with $error}, got $result" >&2
        sed 's/^/  /' "$work/out" "$work/err" >&2
        failures=$((failures + 1))
    fi
}

git init -q "$work/repo"
git -C "$work/repo" -c user.name=test -c user.email=test@example.org commit -q --allow-empty -m test

# The first release: from 1.0.0 on.
expect pass '' release-version.sh 1.0.0
[ "$(cat "$work/out")" = v1.0.0 ] || { echo 'FAIL: release-version.sh 1.0.0 printed no v1.0.0' >&2; failures=$((failures + 1)); }
expect pass '' release-version.sh 2.3.4
expect fail 'release: error: the releases of the site start at 1.0.0' release-version.sh 0.9.0
for bad in '' 1.0 1.0.0.0 v1.0.0 01.0.0 1.00.0 1.0.0-rc.1 '1.0.0 '; do
    expect fail 'release: error:' release-version.sh "$bad"
done

# Later releases: above every v tag, compared number by number, whatever else is tagged.
for tag in v1.0.0 v1.2.0 v1.10.3 generator-v9.9.9 v0.1.0-old; do
    git -C "$work/repo" tag "$tag"
done
expect pass '' release-version.sh 1.10.4
expect pass '' release-version.sh 1.11.0
expect pass '' release-version.sh 2.0.0
expect fail 'release: error: 1.10.3 is not above' release-version.sh 1.10.3
expect fail 'release: error: 1.9.9 is not above' release-version.sh 1.9.9
expect fail 'release: error: 1.2.0 is not above' release-version.sh 1.2.0

commit=0123456789abcdef0123456789abcdef01234567
repository=https://github.com/rust-edu/rust-edu.github.io
expect pass '' release-settings.sh 1.2.3 "$commit" 2026-12-31 "$repository"
cat > "$work/expected" <<EOF

# The release that this build is: scripts/release-settings.sh wrote it for the release workflow.
release:
  version: 1.2.3
  tag: v1.2.3
  commit: $commit
  short: 0123456
  date: 2026-12-31
  url: $repository/releases/tag/v1.2.3
  commit_url: $repository/commit/$commit
EOF
diff -u "$work/expected" "$work/out" >&2 || failures=$((failures + 1))
expect fail 'release: error: `1.2` is not a version' release-settings.sh 1.2 "$commit" 2026-12-31 "$repository"
expect fail 'release: error: `0123456` is not a full commit' release-settings.sh 1.2.3 0123456 2026-12-31 "$repository"
expect fail 'release: error:' release-settings.sh 1.2.3 "$(printf '%s' "$commit" | tr a-f A-F)" 2026-12-31 "$repository"
expect fail 'release: error: `2026-13-01` is not a day' release-settings.sh 1.2.3 "$commit" 2026-13-01 "$repository"
expect fail 'release: error:' release-settings.sh 1.2.3 "$commit" 2026-12-31 http://github.com/rust-edu/site
expect fail 'release: error:' release-settings.sh 1.2.3 "$commit" 2026-12-31 "$repository/"
expect fail 'release: error:' release-settings.sh 1.2.3 "$commit" 2026-12-31 "$repository: x"
expect fail 'usage:' release-settings.sh 1.2.3 "$commit" 2026-12-31

if [ "$failures" -ne 0 ]; then
    echo "$failures case(s) of the release scripts failed" >&2
    exit 1
fi
echo 'The release scripts pass their cases.'
