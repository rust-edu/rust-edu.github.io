#!/usr/bin/env bash
# Run on a clean Linux host of the requested architecture, using only public URLs.
set -euo pipefail
tag=$1
image=$2
digest=$3
arch=$4
version=${tag#generator-v}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir docker-config
export DOCKER_CONFIG="$work/docker-config"
base="https://github.com/$GITHUB_REPOSITORY/releases/download/$tag"
archive="edu-$version-linux-$arch.tar.gz"
for asset in "$archive" SHA256SUMS image-digest.txt; do
    curl --disable --fail --silent --show-error --location --retry 3 "$base/$asset" --output "$asset"
done
sha256sum --check --ignore-missing SHA256SUMS
tar -xzf "$archive" edu edu.sha256
sha256sum --check edu.sha256
test "$(./edu --version)" = "edu $version"

test "$(cat image-digest.txt)" = "$image@$digest"
docker pull --platform "linux/$arch" "$image@$digest"
docker buildx imagetools inspect "$image:${version//+/_}" --format '{{json .Manifest}}' |
    jq -e --arg digest "$digest" '.digest == $digest and ([.manifests[].platform | .os + "/" + .architecture] | sort == ["linux/amd64","linux/arm64"])' >/dev/null
docker run --rm --network none "$image@$digest" cat /usr/local/bin/edu > image-edu
cmp edu image-edu
echo "Verified $tag for linux/$arch and anonymously pulled $image@$digest"
