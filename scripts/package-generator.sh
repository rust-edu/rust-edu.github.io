#!/bin/sh
# Save the image that passed the site checks and archive its exact executable.
set -eu
tag=$1
runtime=$2
out=$3
version=${tag#generator-v}
platform=$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$runtime")
case "$platform" in linux/amd64 | linux/arm64) arch=${platform#linux/} ;; *) echo "unsupported platform: $platform" >&2; exit 1 ;; esac
actual=$(docker run --rm --network none "$runtime" edu --version)
if [ "$actual" != "edu $version" ]; then
    echo "$tag contains '$actual', expected 'edu $version'" >&2
    exit 1
fi

mkdir -p "$out"
# Fixed ownership, modes and timestamps make repeat downloads comparable across runs.
docker run --rm --network none "$runtime" sh -ec '
    cd /tmp
    cp /usr/local/bin/edu edu
    sha256sum edu > edu.sha256
    chmod 755 edu && chmod 644 edu.sha256
    touch -t 200001010000 edu edu.sha256
    tar -cf - edu edu.sha256
' > "$out/edu-$version-linux-$arch.tar"
gzip -nf "$out/edu-$version-linux-$arch.tar"
docker image save -o "$out/runtime-$arch.tar" "$runtime"
