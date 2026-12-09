#!/bin/sh
# Print the settings of a release, for the end of site.yaml, where the layouts read them as
# `site.release` and show them in the footer of every page:
#
#   sh scripts/release-settings.sh VERSION COMMIT DATE REPOSITORY >> site.yaml
#
# VERSION is the release's MAJOR.MINOR.PATCH, COMMIT the full commit it builds, DATE its day as
# YYYY-MM-DD, and REPOSITORY the address of the repository on GitHub, whose release and commit
# pages the footer links to. Only release builds pass them, so other builds show no release.
set -eu
if [ "$#" -ne 4 ]; then
    echo 'usage: sh scripts/release-settings.sh VERSION COMMIT DATE REPOSITORY' >&2
    exit 1
fi
version=$1
commit=$2
date=$3
repository=$4

# matches TEXT PATTERN WHAT: fail unless all of TEXT matches the extended regular expression.
matches() {
    printf '%s\n' "$1" | grep -Eqx "$2" ||
        { echo "release: error: \`$1\` is not $3" >&2; exit 1; }
}
number='(0|[1-9][0-9]*)'
matches "$version" "$number\.$number\.$number" 'a version such as 1.2.0'
matches "$commit" '[0-9a-f]{40}' 'a full commit ID of 40 lowercase hexadecimal digits'
matches "$date" '[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])' 'a day such as 2026-12-31'
matches "$repository" 'https://[A-Za-z0-9.-]+(/[A-Za-z0-9._-]+)+' 'the https:// address of a repository'

cat <<EOF

# The release that this build is: scripts/release-settings.sh wrote it for the release workflow.
release:
  version: $version
  tag: v$version
  commit: $commit
  short: $(printf '%.7s' "$commit")
  date: $date
  url: $repository/releases/tag/v$version
  commit_url: $repository/commit/$commit
EOF
