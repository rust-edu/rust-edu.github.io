#!/bin/sh
# Exercise scripts/export-generator.sh in temporary Git repositories, with a release made from the
# working tree's generator/: what it exports, and the releases and destinations that it refuses.
# The export of the working tree has to pass, so a link in generator/ that would break in the
# standalone repository fails here, at its file and line.
set -eu
# Work in the fixture repositories below even when a Git hook runs this test.
unset $(git rev-parse --local-env-vars)
repo=$(pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-export-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
export GIT_AUTHOR_NAME=Maintainer GIT_AUTHOR_EMAIL=maintainer@example.org
export GIT_COMMITTER_NAME=Maintainer GIT_COMMITTER_EMAIL=maintainer@example.org

fail() { echo "generator export test: $*" >&2; exit 1; }
commit() { git add -A && git commit -qm "$1"; }
reject() {
    diagnostic=$1
    shift
    if sh scripts/export-generator.sh "$@" > "$work/output" 2> "$work/error"; then
        fail "expected rejection for $diagnostic"
    fi
    grep -Fq -- "$diagnostic" "$work/error" || { cat "$work/error" >&2; fail "missing $diagnostic"; }
}
# Set the workspace version in the manifest and, unless told otherwise, in the lockfile: the one
# quoted `version` of each, as the lockfile's own format version has no quotes.
set_version() {
    sed -i.bak "s/^version = \"[^\"]*\"$/version = \"$1\"/" generator/Cargo.toml
    [ "${2-}" = manifest-only ] || sed -i.bak "s/^version = \"[^\"]*\"$/version = \"$1\"/" generator/Cargo.lock
    rm -f generator/*.bak
    current=$1
}
# A commit of main, tagged as a release, as a maintainer would make it.
release() {
    commit "$1"
    git tag -a "generator-v$current" -m "Release $current"
    git update-ref refs/remotes/origin/main HEAD
}

version=$(sed -n 's/^version = "\(.*\)"$/\1/p' generator/Cargo.toml | head -n 1)
current=$version

git init -q -b main "$work/site"
cd "$work/site"
mkdir scripts
cp "$repo/scripts/export-generator.sh" "$repo/scripts/check-generator-lock.sh" scripts/
cp "$repo/rust-toolchain.toml" "$repo/.gitattributes" .
# generator/ as it is in the working tree, with the files that are not committed yet.
(cd "$repo" && git -c core.quotePath=false ls-files --cached --others --exclude-standard generator | while IFS= read -r file; do
    if [ -f "$file" ]; then printf '%s\n' "$file"; fi
done | tar -cf - -T -) | tar -xf -
release 'Generator release'
released=$(git rev-parse HEAD)

# The export of the release.
sh scripts/export-generator.sh "generator-v$version" "$work/edu" > "$work/output" 2> "$work/error" \
    || { cat "$work/error" >&2; fail "the export of the working tree's generator/ failed"; }
cd "$work/edu"
[ "$(git rev-list --count HEAD)" = 1 ] || fail 'the export has more than one commit'
[ "$(git symbolic-ref HEAD)" = refs/heads/main ] || fail 'the export is not on main'
[ "$(git cat-file -t "v$version")" = tag ] || fail "the export has no annotated tag v$version"
[ "$(git rev-parse "v$version^{commit}")" = "$(git rev-parse HEAD)" ] || fail "v$version does not name the export"
git log -1 --format=%B | grep -Fq "generator-v$version (commit $released)" || fail 'the commit does not name the release'
git cat-file tag "v$version" | grep -Fq "generator-v$version ($released)" || fail 'the tag does not name the release'
[ -z "$(git status --porcelain --ignored)" ] || fail 'the export left files outside its commit'
cmp -s rust-toolchain.toml "$repo/rust-toolchain.toml" || fail 'the export lacks the release rust-toolchain.toml'
git -c core.quotePath=false ls-files > "$work/exported"
(cd "$work/site" && { git -c core.quotePath=false ls-files generator | sed 's|^generator/||'; echo rust-toolchain.toml; }) | LC_ALL=C sort > "$work/expected"
LC_ALL=C sort "$work/exported" | cmp -s - "$work/expected" || fail 'the export holds other files than the release'
sh scripts/check-lock.sh Cargo.lock > /dev/null || fail "the export's own lockfile guard fails"
grep -Fq "push origin main v$version" "$work/output" || fail 'the export does not print how to publish it'

# .gitattributes keeps LF line endings even when Git is configured to check out CRLF.
git -c core.autocrlf=true clone -q "file://$work/edu" "$work/crlf"
sh "$work/crlf/scripts/check-lock.sh" "$work/crlf/Cargo.lock" > /dev/null \
    || fail 'the exported lockfile guard failed in a core.autocrlf=true checkout'
cmp -s "$work/crlf/crates/markdown/tests/golden/home.html" "$work/edu/crates/markdown/tests/golden/home.html" \
    || fail '.gitattributes did not keep LF line endings in golden HTML'

# The same release, exported again by the same person, gives the same commit and tag, even when
# this clone leaves non-ASCII paths unquoted and the user's Git config asks to sign commits and tags.
cd "$work/site"
git config core.quotePath false
cat > "$work/gitconfig" << 'EOF'
[commit]
	gpgsign = true
[tag]
	gpgSign = true
[gpg]
	program = false
EOF
GIT_CONFIG_GLOBAL="$work/gitconfig" sh scripts/export-generator.sh "generator-v$version" "$work/edu-again" > /dev/null
[ "$(git -C "$work/edu-again" rev-parse HEAD "v$version")" = "$(git -C "$work/edu" rev-parse HEAD "v$version")" ] \
    || fail 'a second export of the release differs'

# A shallow clone cannot show that the release is on main.
git clone -q --depth 1 "file://$work/site" "$work/shallow"
(cd "$work/shallow" && reject 'this clone is shallow' "generator-v$version" "$work/from-shallow")

reject 'is not an empty directory' "generator-v$version" "$work/edu"
: > "$work/file"
reject 'is not an empty directory' "generator-v$version" "$work/file"
reject 'is not a release tag' "v$version" "$work/x"
reject 'is not a release tag' generator-v1.02.0 "$work/x"
reject 'usage' "generator-v$version"
reject 'there is no tag generator-v9.9.9' generator-v9.9.9 "$work/x"
git tag generator-v9.9.8
reject 'is a lightweight tag' generator-v9.9.8 "$work/x"
git tag -a generator-v9.9.7 -m 'Release with another version'
reject 'has version '"$version"' in [workspace.package], not 9.9.7' generator-v9.9.7 "$work/x"

set_version 0.0.1 manifest-only
release 'Manifest without its lockfile'
reject 'update it with cargo before tagging' generator-v0.0.1 "$work/x"
set_version 0.0.1

git rm -q generator/SECURITY.md
set_version 0.0.2
release 'Release without the security policy'
reject 'lacks generator/SECURITY.md' generator-v0.0.2 "$work/x"
git checkout -q "$released" -- generator/SECURITY.md

git rm -q generator/.gitattributes
set_version 0.0.5
release 'Release without .gitattributes'
reject 'lacks generator/.gitattributes' generator-v0.0.5 "$work/x"
git checkout -q "$released" -- generator/.gitattributes

# A link out of generator/, relative or from /, breaks in the standalone repository; one in code,
# or to a file of the export, does not.
lines=$(wc -l < generator/docs/generator.md)
cat >> generator/docs/generator.md << 'EOF'
See the [website](../../README.md#check-locally), the [editing guide](/docs/editing.md),
[another](//example.org/x), the [README](../README.md), the [root README](/README.md#run-the-checks)
and `[code](../../x.md)` or `[/docs/editing.md](/docs/editing.md)`.

```text
[a fence](../../y.md)
[another](/docs/editing.md)
```
EOF
set_version 0.0.3
release 'Release with a link out of the workspace'
reject "generator/docs/generator.md:$((lines + 1)):19: error: \`../../README.md#check-locally\` is not a file of the standalone repository" \
    generator-v0.0.3 "$work/x"
grep -Fq -- "generator/docs/generator.md:$((lines + 1)):71: error: \`/docs/editing.md\` is not a file of the standalone repository" "$work/error" \
    || { cat "$work/error" >&2; fail 'missing /docs/editing.md rejection'; }
grep -Fq -- "generator/docs/generator.md:$((lines + 2)):11: error: \`//example.org/x\` is not a file of the standalone repository" "$work/error" \
    || { cat "$work/error" >&2; fail 'missing //example.org/x rejection'; }
[ "$(grep -c ': error: `' "$work/error")" = 3 ] || { cat "$work/error" >&2; fail 'expected exactly three broken links'; }
[ ! -e "$work/x" ] || fail 'a refused export left files behind'
git checkout -q "$released" -- generator/docs/generator.md

# A release that only a side branch has.
git checkout -qb side
set_version 0.0.4
commit 'Unmerged release'
git tag -a generator-v0.0.4 -m 'Release 0.0.4'
reject 'is not on origin/main or upstream/main' generator-v0.0.4 "$work/y"
git update-ref refs/remotes/upstream/main HEAD
sh scripts/export-generator.sh generator-v0.0.4 "$work/from-upstream" > /dev/null \
    || fail 'a release on upstream/main was refused'

echo 'generator export test: all cases passed'
