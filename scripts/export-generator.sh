#!/bin/sh
# Export a generator release of this repository into a new Git repository of its own, as one commit
# and one tag. Run from the repository root:
#
#   sh scripts/export-generator.sh generator-v0.1.1 ../edu
#
# The new repository holds generator/ at the commit of the tag, with that commit's
# rust-toolchain.toml beside it; its commit and tag (v0.1.1) name the tag and the commit they come
# from, whose history stays here. The script checks the copy blob by blob against the release, and
# that the links of its Markdown files stay inside it. It pushes nothing: it prints the commands that
# publish the export and check it as a user would get it (scripts/verify-generator-release.sh).
set -eu

source_url=https://github.com/rust-edu/rust-edu.github.io
dest_url=https://github.com/rust-edu/edu

fail() {
    printf 'export-generator: error: %s\n' "$*" >&2
    exit 1
}

# Use the repository of the working directory, even when a Git hook has set GIT_DIR for its own.
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || :

[ "$#" -eq 2 ] && [ -n "$2" ] || fail 'usage: sh scripts/export-generator.sh generator-vX.Y.Z DESTINATION'
tag=$1
dest=$2
printf '%s\n' "$tag" | grep -Eqx 'generator-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' \
    || fail "$tag is not a release tag such as generator-v0.1.1"
version=${tag#generator-v}

# The release: an annotated tag, whose message and tagger say who made the release, on a commit
# that main has. A commit only a pull request's branch had would not be the reviewed one.
git rev-parse --verify --quiet "refs/tags/$tag" > /dev/null || fail "there is no tag $tag; run git fetch --tags origin"
[ "$(git cat-file -t "refs/tags/$tag")" = tag ] || fail "$tag is a lightweight tag; a release is an annotated tag"
commit=$(git rev-parse "refs/tags/$tag^{commit}")
[ "$(git rev-parse --is-shallow-repository)" = false ] \
    || fail 'this clone is shallow, so it cannot show that the release is on main; run git fetch --unshallow origin'
on_main=
for base in refs/remotes/origin/main refs/remotes/upstream/main; do
    git rev-parse --verify --quiet "$base^{commit}" > /dev/null || continue
    if git merge-base --is-ancestor "$commit" "$base"; then on_main=$base; fi
done
[ -n "$on_main" ] || fail "$tag ($commit) is not on origin/main or upstream/main; run git fetch origin main, or tag a commit of main"

# Cargo reads the version from the manifests and, with --locked, from the lockfile, so all of them
# have to name the version of the tag.
[ "$(git cat-file -t "$commit:generator" 2>/dev/null)" = tree ] || fail "$tag has no generator/ workspace"
manifest_version=$(git cat-file blob "$commit:generator/Cargo.toml" \
    | awk '/^\[/ { in_package = ($0 == "[workspace.package]") } in_package && /^version = "/ { gsub(/^version = "|"$/, ""); print; exit }')
[ "$manifest_version" = "$version" ] \
    || fail "generator/Cargo.toml of $tag has version ${manifest_version:-?} in [workspace.package], not $version"
lock_versions=$(git cat-file blob "$commit:generator/Cargo.lock" | sed -n 's/^version = "\(.*\)"$/\1/p' | sort -u)
[ "$lock_versions" = "$version" ] \
    || fail "generator/Cargo.lock of $tag lists versions $(printf '%s ' $lock_versions)rather than only $version; update it with cargo before tagging"

# The files that make generator/ a repository of its own: a release from before them would export a
# workspace whose README and CI still expect this repository around it.
for file in .dockerignore .gitattributes .github/workflows/ci.yml .gitignore AGENTS.md LICENSE \
    Makefile README.md SECURITY.md Cargo.toml Cargo.lock clippy.toml rustfmt.toml \
    crates/site/Cargo.toml scripts/check-lock.sh; do
    git cat-file -e "$commit:generator/$file" 2> /dev/null \
        || fail "$tag lacks generator/$file, which the standalone repository needs; export a later release"
done
git cat-file -e "$commit:rust-toolchain.toml" 2> /dev/null || fail "$tag lacks rust-toolchain.toml"

if [ -e "$dest" ] || [ -L "$dest" ]; then
    [ -d "$dest" ] && [ ! -L "$dest" ] && [ -z "$(ls -A "$dest")" ] \
        || fail "$dest exists and is not an empty directory; the export starts a new repository"
fi
[ -d "$(dirname "$dest")" ] || fail "there is no directory $(dirname "$dest") for $dest"
# The export is made in a stage and moved to the destination once it has passed every check, so a
# refused export leaves nothing behind.
work=$(mktemp -d "${TMPDIR:-/tmp}/edu-export.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
stage=$work/edu

# The files exactly as committed: no line-ending conversion here or in the new repository. GitHub
# reads SHA-1 repositories only.
git -c core.autocrlf=false -c core.eol=lf archive --format=tar -o "$work/release.tar" "$commit:generator"
git init -q -b main --object-format=sha1 --template= "$stage"
tar -xf "$work/release.tar" -C "$stage"
git cat-file blob "$commit:rust-toolchain.toml" > "$stage/rust-toolchain.toml"
sh scripts/check-generator-lock.sh --pinned "$stage/Cargo.lock" > /dev/null || fail "$tag has an invalid generator/Cargo.lock"

# Links of the Markdown files, outside code, other than http://, https://, mailto: and # links, must
# name a file or folder of the export; GitHub resolves a leading / from the root of the repository.
# The fixture sites of the tests hold pages whose links are the site's own, so they are left out.
links_awk='
function blanks(n,  s) { s = ""; while (n-- > 0) s = s " "; return s }
/^ *(```|~~~)/ { fence = !fence; next }
fence { next }
{
    line = $0; text = ""
    while (match(line, /`+/)) {
        ticks = RLENGTH
        rest = substr(line, RSTART + ticks)
        end = index(rest, substr(line, RSTART, ticks))
        if (end == 0) break
        text = text substr(line, 1, RSTART - 1) blanks(ticks + end - 1 + ticks)
        line = substr(rest, end + ticks)
    }
    line = text line; done = 0
    while (match(line, /\]\([^) ]+\)/)) {
        target = substr(line, RSTART + 2, RLENGTH - 3)
        if (target !~ /^(https?:\/\/|mailto:|#)/) print FNR ":" (done + RSTART + 2) ":" target
        done += RSTART + RLENGTH - 1
        line = substr(line, RSTART + RLENGTH)
    }
}'
find "$stage" -name '*.md' ! -path "$stage/.git/*" ! -path "$stage/crates/*/tests/*" | LC_ALL=C sort > "$work/docs"
broken=0
while IFS= read -r doc; do
    awk "$links_awk" "$doc" > "$work/links"
    while IFS=: read -r line col target; do
        clean=${target%%#*}
        case $clean in
            //* | '') path= ;;
            /*) path=$stage$clean ;;
            *) path=$(dirname "$doc")/$clean ;;
        esac
        if [ -d "$path" ]; then
            real=$(cd "$path" && pwd -P)
        elif [ -e "$path" ]; then
            real=$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")
        else
            real=
        fi
        case "$real/" in
            "$stage"/*) ;;
            *)
                # The path of the file in this repository, which a pull request annotates.
                printf 'generator/%s:%s:%s: error: `%s` is not a file of the standalone repository; link elsewhere with an https:// address\n' \
                    "${doc#"$stage"/}" "$line" "$col" "$target" >&2
                broken=1
                ;;
        esac
    done < "$work/links"
done < "$work/docs"
[ "$broken" -eq 0 ] || fail "$tag has links that would break in the standalone repository"

date=$(git log --no-show-signature -1 --format=%cI "$commit")
cat > "$work/message" << EOF
Import edu $version from rust-edu.github.io

This commit is generator/ of $source_url
at $tag (commit $commit), with that commit's
rust-toolchain.toml beside it. The history of these files before this commit
stays in that repository:
$source_url/commits/$commit/generator
EOF
# The date of the release commit, and no signature, so that an export of the same release by the
# same person gives the same commit and tag.
git -C "$stage" -c core.autocrlf=false -c core.safecrlf=false add --all --force
GIT_AUTHOR_DATE=$date GIT_COMMITTER_DATE=$date \
    git -C "$stage" -c commit.gpgsign=false commit -q -F "$work/message"

# Each file of the export has the object ID that the release gave it, and no file is missing or extra.
git -c core.quotePath=false ls-tree -r "$commit:generator" > "$work/expected"
git -c core.quotePath=false ls-tree "$commit" rust-toolchain.toml >> "$work/expected"
git -C "$stage" -c core.quotePath=false ls-tree -r HEAD > "$work/exported"
LC_ALL=C sort -o "$work/expected" "$work/expected"
LC_ALL=C sort -o "$work/exported" "$work/exported"
diff "$work/expected" "$work/exported" >&2 || fail "the exported files differ from $tag"

printf 'edu %s\n\nExported from %s (%s) of %s.\n' "$version" "$tag" "$commit" "$source_url" > "$work/tag"
GIT_COMMITTER_DATE=$date git -C "$stage" -c tag.gpgSign=false tag -a "v$version" -F "$work/tag"
exported=$(git -C "$stage" rev-parse HEAD)

if [ -d "$dest" ]; then rmdir "$dest" || fail "cannot replace the empty directory $dest"; fi
mv "$stage" "$dest" || fail "cannot move the export to $dest"
dest=$(cd "$dest" && pwd -P)
cat << EOF
Exported $tag ($commit) to $dest
as v$version (commit $exported).

To publish it to an empty $dest_url and check the release as a user would get it:
  git -C "$dest" remote add origin $dest_url.git
  git -C "$dest" push origin main v$version
  sh scripts/verify-generator-release.sh $dest_url v$version
To check it before pushing, give that script file://$dest instead.
EOF
