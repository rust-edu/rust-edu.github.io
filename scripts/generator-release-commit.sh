#!/bin/sh
# Print the commit of an existing generator tag after checking its name and main ancestry.
set -eu
tag=$1
expected=${2-}
version=${tag#generator-v}
case "$tag" in generator-v[0-9]*) ;; *) echo "expected a generator-v version tag: $tag" >&2; exit 1 ;; esac
case "$version" in *[!a-zA-Z0-9.+-]*) echo "invalid generator version: $version" >&2; exit 1 ;; esac
commit=$(git rev-parse --verify "refs/tags/$tag^{commit}")
if ! git merge-base --is-ancestor "$commit" refs/remotes/origin/main; then
    echo "$tag must point to a commit on origin/main (fetch its full history)" >&2
    exit 1
fi
if [ -n "$expected" ] && [ "$commit" != "$(git rev-parse --verify "$expected^{commit}")" ]; then
    echo "$tag has moved since the release was requested" >&2
    exit 1
fi
printf '%s\n' "$commit"
