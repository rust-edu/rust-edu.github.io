#!/bin/sh
# This script runs only in the disposable benchmark workflow.
set -eu
export BUILDKIT_PROGRESS=plain
measure() {
    metric=$1
    shift
    /usr/bin/time -f "MEASURE $ARCH $SAMPLE $metric %e" "$@"
}

case $1 in
prepare)
    make test-static-runtime
    if ! command -v skopeo >/dev/null; then
        sudo apt-get update -qq
        sudo apt-get install --no-install-recommends -y skopeo
    fi
    for image in runtime serve; do
        layout="$RUNNER_TEMP/$image"
        mkdir "$layout"
        skopeo copy --format v2s2 --dest-compress "docker-daemon:edu-static-$image:local" "dir:$layout"
        compressed=$(jq '[.layers[].size] | add' "$layout/manifest.json")
        local_size=$(docker image inspect --format '{{.Size}}' "edu-static-$image:local")
        echo "SIZE $ARCH $image compressed=$compressed local=$local_size"
    done
    docker run --rm --network none edu-static-runtime:local wc -c /usr/local/bin/edu
    python3 tests/static-runtime/trial-registry.py pack "$RUNNER_TEMP/runtime" "$RUNNER_TEMP/transfer"
    ;;
source)
    workspace=$(sh scripts/resolve-generator.sh)
    image=$(sed -n 's/^FROM \(rust:[^ ]*\) AS toolchain$/\1/p' Dockerfile)
    test -n "$image"
    if docker image inspect "$image" >/dev/null 2>&1; then echo 'source image is already present' >&2; exit 1; fi
    measure source_pull docker pull "$image"
    measure source_live docker build --build-context "generator=$workspace" --target live --output type=cacheonly .
    ;;
prebuilt)
    ref_file="$RUNNER_TEMP/image-ref"
    python3 tests/static-runtime/trial-registry.py serve "$ARCH" "$ref_file" &
    registry=$!
    trap 'kill "$registry" 2>/dev/null || :' EXIT
    for _ in $(seq 1 120); do
        test ! -s "$ref_file" || break
        kill -0 "$registry"
        sleep 1
    done
    image=$(cat "$ref_file")
    if docker image inspect "$image" >/dev/null 2>&1; then echo 'trial image is already present' >&2; exit 1; fi
    measure prebuilt_pull docker pull "$image"
    measure prebuilt_live make check-static-website STATIC_RUNTIME="$image"
    ;;
*) exit 2 ;;
esac
