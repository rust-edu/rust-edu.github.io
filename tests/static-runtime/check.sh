#!/bin/sh
# Exercise both sites with the same static executable used by the scratch server.
set -eu
workspace=$1
runtime=$2
serve=$3
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-static.XXXXXXXX")
server=
cleanup() {
    if [ -n "$server" ]; then docker rm -f "$server" >/dev/null 2>&1 || :; fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir "$work/website"
cp -R content layouts static site.yaml urls.yaml "$work/website/"
for site in "$workspace/crates/site/tests/sites/valid" "$work/website"; do
    echo "Testing check, build and serve with $site"
    docker run --rm --network none --mount "type=bind,src=$site,dst=/input,readonly" \
        "$runtime" sh -ec '
            mkdir /tmp/site && cd /tmp/site
            cp -R /input/. .
            edu check >&2
            edu build --drafts >&2
            cat public/index.html
        ' > "$work/built"
    test -s "$work/built"
    server=$(docker run --detach --read-only --network none \
        --mount "type=bind,src=$site,dst=/site,readonly" "$serve")
    # Only the client supplies wget. Both containers share the offline loopback interface.
    docker run --rm --network "container:$server" "$runtime" sh -ec '
        for attempt in 1 2 3 4 5; do
            if wget -q -T 2 -O /tmp/home http://127.0.0.1:1111/; then cat /tmp/home; exit 0; fi
            sleep 1
        done
        exit 1
    ' > "$work/served"
    cmp "$work/built" "$work/served"
    docker rm -f "$server" >/dev/null
    server=
done
