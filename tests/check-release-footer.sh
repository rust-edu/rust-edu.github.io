#!/bin/sh
# Build a copy of the site as a release, and check that every page shows that release in its
# footer, with its links, and that a build that is no release shows none.
#
#   sh tests/check-release-footer.sh EDU_CMS...
set -eu
root=$(pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-release-footer.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cp -R content layouts static site.yaml urls.yaml "$work/"
cd "$work"
commit=0123456789abcdef0123456789abcdef01234567
repository=https://github.com/rust-edu/rust-edu.github.io

"$@" build > /dev/null
find public -name '*.html' -exec grep -l 'class="release' {} + > plain || :
if [ -s plain ]; then
    echo 'release footer: a build that is no release shows a release in:' >&2
    cat plain >&2
    exit 1
fi

sh "$root/scripts/release-settings.sh" 1.2.3 "$commit" 2026-12-31 "$repository" >> site.yaml
"$@" build > /dev/null
pages=0
for page in $(find public -name '*.html' | sort); do
    grep -q 'http-equiv="refresh"' "$page" && continue
    pages=$((pages + 1))
    for text in 'class="release"' ">v1.2.3<" ">0123456<" 'datetime="2026-12-31"' \
        "href=\"$repository/releases/tag/v1.2.3\"" "href=\"$repository/commit/$commit\""; do
        if ! grep -qF "$text" "$page"; then
            echo "release footer: $page lacks $text" >&2
            exit 1
        fi
    done
done
[ "$pages" -gt 0 ] || { echo 'release footer: the build has no pages' >&2; exit 1; }
echo "release footer: v1.2.3 in all $pages pages, and in none without a release"
