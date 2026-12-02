#!/bin/sh
# Which checks of ci.yml a pull request needs, from the paths that it adds, changes, removes or
# renames. Prints the outputs of the `changes` job, `site=true|false` and `generator=true|false`,
# and on stderr the group of each path:
#
#   sh scripts/classify-changes.sh                      the merge commit that CI checks out
#   sh scripts/classify-changes.sh origin/main [HEAD]   a branch, since it left main
#
# The site check runs for the website's inputs and its docs, the generator check for generator/,
# and both for the shared tooling. Both also run, so that no check is skipped by mistake, for a
# path that no rule names, a path that Git has to quote, a comparison that fails or is empty, and
# a HEAD that is not the merge of a pull request.
set -eu

site=false
generator=false
both() {
    site=true
    generator=true
}
note() { echo "classify-changes: $*" >&2; }

case $# in
    # GitHub checks out the merge of the pull request into main, whose first parent is main.
    0) if git rev-parse --verify --quiet 'HEAD^2' > /dev/null; then range='HEAD^1...HEAD'; else range=; fi ;;
    1) range="$1...HEAD" ;;
    2) range="$1...$2" ;;
    *)
        echo 'usage: sh scripts/classify-changes.sh [BASE [HEAD]]' >&2
        exit 2
        ;;
esac

# `--no-renames` lists both sides of a rename, as a removal and an addition, so a file that moves
# from one group into another runs the checks of both. Without `core.quotePath=false`, Git would
# quote each path that is not ASCII, such as the dash in the names of the design notes.
if [ -z "$range" ]; then
    note 'HEAD is not the merge commit of a pull request, so both checks run'
    both
elif ! paths=$(git -c core.quotePath=false diff --no-renames --name-only "$range" --); then
    note "Git cannot compare $range, so both checks run"
    both
elif [ -z "$paths" ]; then
    note "$range changes no file, so both checks run"
    both
else
    while IFS= read -r path; do
        case $path in
            content/* | layouts/* | static/* | site.yaml | urls.yaml | generator.rev) group=site ;;
            docs/* | README.md | AGENTS.md | SECURITY.md | LICENSE | .agents/* | .claude/* | .gemini/* | \
                .github/pull_request_template.md) group=docs ;;
            generator/*) group=generator ;;
            Makefile | Dockerfile | .dockerignore | compose.yaml | rust-toolchain.toml | scripts/* | tests/* | \
                .github/* | .gitattributes | .gitignore) group=shared ;;
            # A new top-level path, or one that Git quoted because of a `"`, `\` or control character.
            *) group=unknown ;;
        esac
        printf '%-9s %s\n' "$group" "$path" >&2
        case $group in
            site | docs) site=true ;;
            generator) generator=true ;;
            shared | unknown) both ;;
        esac
    done << EOF
$paths
EOF
fi

printf 'site=%s\ngenerator=%s\n' "$site" "$generator"
