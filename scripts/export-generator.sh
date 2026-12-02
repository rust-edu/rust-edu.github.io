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

# The README's install commands name the release: each `v1.2.3`, `edu 1.2.3` and `version 1.2.3` in it.
stale=$(git cat-file blob "$commit:generator/README.md" | LC_ALL=C awk -v version="$version" '
{
    line = $0; done = 0
    while (match(line, /(v|edu |version )[0-9]+\.[0-9]+\.[0-9]+/)) {
        named = substr(line, RSTART, RLENGTH)
        number = named; sub(/^(v|edu |version )/, "", number)
        if (number != version)
            printf "generator/README.md:%d:%d: error: `%s` names another release than %s\n", NR, done + RSTART, named, version
        done += RSTART + RLENGTH - 1
        line = substr(line, RSTART + RLENGTH)
    }
}')
if [ -n "$stale" ]; then
    printf '%s\n' "$stale" >&2
    fail "generator/README.md of $tag names another release; update its install commands to $version before tagging"
fi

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

# The commit and the tag of the export depend only on the release and on who exports it: the name and
# email that Git gives here, and the date of the release commit. No other Git setting of this computer
# applies in the stage, such as signing, hooks, templates or line endings, which would change the
# files or the IDs from one export to the next.
author=$(git var GIT_AUTHOR_IDENT) && committer=$(git var GIT_COMMITTER_IDENT) \
    || fail 'Git does not know who makes the export; set user.name and user.email'
author_email=${author#*<}
author_email=${author_email%%>*}
committer_email=${committer#*<}
committer_email=${committer_email%%>*}
date=$(git log --no-show-signature -1 --format=%cI "$commit")
stage_git() {
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
        GIT_AUTHOR_NAME=${author%% <*} GIT_AUTHOR_EMAIL=$author_email GIT_AUTHOR_DATE=$date \
        GIT_COMMITTER_NAME=${committer%% <*} GIT_COMMITTER_EMAIL=$committer_email GIT_COMMITTER_DATE=$date \
        git -C "$stage" -c core.attributesFile=/dev/null "$@"
}

# The files exactly as committed: no line-ending conversion here or in the new repository. GitHub
# reads SHA-1 repositories only.
git -c core.autocrlf=false -c core.eol=lf -c core.attributesFile=/dev/null archive --format=tar -o "$work/release.tar" "$commit:generator"
mkdir "$stage"
stage_git init -q -b main --object-format=sha1 --template=
tar -xf "$work/release.tar" -C "$stage"
git cat-file blob "$commit:rust-toolchain.toml" > "$stage/rust-toolchain.toml"
sh scripts/check-generator-lock.sh --pinned "$stage/Cargo.lock" > /dev/null || fail "$tag has an invalid generator/Cargo.lock"

# Links of the Markdown files, outside code, other than http://, https://, mailto: and # links, must
# name a file or folder of the export as GitHub resolves them: by its exact name, which is case
# sensitive, once %XX escapes are decoded, and from the root of the repository for a leading /.
# Inline links and images, with or without a title, count, and so do reference definitions such as
# `[name]: path`. The paths come from the release, not from the disk, which may ignore case. The
# fixture sites of the tests hold pages whose links are the site's own, so they are left out.
git ls-tree -r -t -z --name-only "$commit:generator" | tr '\0' '\n' > "$work/paths"
echo rust-toolchain.toml >> "$work/paths"
git ls-tree -r -z --name-only "$commit:generator" | tr '\0' '\n' \
    | awk '/\.md$/ && !/^crates\/.*\/tests\//' > "$work/docs"
links_awk='
function blanks(n,  s) { s = ""; while (n-- > 0) s = s " "; return s }
function hex(s,  a, b) {
    if (length(s) != 2) return -1
    a = index("0123456789abcdef", tolower(substr(s, 1, 1))) - 1
    b = index("0123456789abcdef", tolower(substr(s, 2, 1))) - 1
    return (a < 0 || b < 0) ? -1 : a * 16 + b
}
# The bytes that a link names once its %XX escapes are decoded, as GitHub does.
function decode(s,  out, i, c, h) {
    out = ""
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "%" && (h = hex(substr(s, i + 1, 2))) > 0) { out = out sprintf("%c", h); i += 2 }
        else out = out c
    }
    return out
}
# The path in the export that target, a link of doc, names, or "//" when it leads out of the export.
function resolve(target,  path, n, part, i, k) {
    sub(/[?#].*/, "", target)
    path = decode(target)
    if (path ~ /^\/\//) return "//"
    if (path ~ /^\//) path = substr(path, 2)
    else { k = doc; sub(/[^\/]*$/, "", k); path = k path }
    n = split(path, part, "/"); k = 0
    for (i = 1; i <= n; i++) {
        if (part[i] == "" || part[i] == ".") continue
        if (part[i] == "..") { if (k == 0) return "//"; k--; continue }
        part[++k] = part[i]
    }
    path = ""
    for (i = 1; i <= k; i++) path = path (i > 1 ? "/" : "") part[i]
    return path
}
function check(col, target,  path) {
    if (target == "" || target ~ /^(https?:\/\/|mailto:|#)/) return
    path = resolve(target)
    # The path of the file in this repository, which a pull request annotates.
    if (path != "" && !(path in exists))
        printf "generator/%s:%d:%d: error: `%s` is not a file of the standalone repository; name one of its files exactly, or link elsewhere with an https:// address\n", doc, lineno, col, target
}
# The destination of a link at column col of s, after spaces: <...>, or the text up to a space or ).
# Sets dest, its column dest_col, and dest_end, the column where the destination ends.
function destination(s, col,  end) {
    while (substr(s, col, 1) == " ") col++
    if (substr(s, col, 1) == "<") {
        end = index(substr(s, col + 1), ">")
        dest_col = col + 1
        dest = end ? substr(s, col + 1, end - 1) : ""
        dest_end = end ? col + end : col
        return
    }
    match(substr(s, col), /^[^ )]*/)
    dest_col = col
    dest = substr(s, col, RLENGTH)
    dest_end = col + RLENGTH - 1
}
function scan(  raw, line, text, ticks, rest, end, done, marker, fence, next_line, lb, rb, label, status) {
    fence = ""; next_line = 0; lineno = 0
    while ((status = (getline raw < doc)) > 0) {
        lineno++
        # Fenced code, which only a fence of the same character, at least as long, closes.
        if (match(raw, /^ *(````*|~~~~*)/)) {
            marker = substr(raw, RSTART, RLENGTH); sub(/^ */, "", marker)
            rest = substr(raw, RSTART + RLENGTH)
            if (fence == "" && !(marker ~ /^`/ && index(rest, "`"))) { fence = marker; next_line = 0; continue }
            if (fence != "" && substr(marker, 1, 1) == substr(fence, 1, 1) && length(marker) >= length(fence) && rest ~ /^ *$/) {
                fence = ""
                continue
            }
        }
        if (fence != "") continue
        # Code spans, blanked so that the columns stay.
        line = raw; text = ""
        while (match(line, /`+/)) {
            ticks = RLENGTH
            rest = substr(line, RSTART + ticks)
            end = index(rest, substr(line, RSTART, ticks))
            if (end == 0) break
            text = text substr(line, 1, RSTART - 1) blanks(ticks + end - 1 + ticks)
            line = substr(rest, end + ticks)
        }
        line = text line
        # The destination of a reference definition whose line ends after its colon.
        if (next_line) {
            next_line = 0
            if (line ~ /[^ ]/) { destination(line, 1); check(dest_col, dest); continue }
        }
        # A reference definition, [name]: destination, but not a footnote, [^name]: text.
        if (match(line, /^ *\[/)) {
            lb = RLENGTH
            rb = index(line, "]:")
            label = substr(line, lb + 1, rb - lb - 1)
            if (rb > lb + 1 && !index(label, "]") && substr(label, 1, 1) != "^") {
                destination(line, rb + 2)
                if (dest == "" && substr(line, rb + 2) ~ /^ *$/) next_line = 1
                else check(dest_col, dest)
                continue
            }
        }
        # Inline links and images, [text](destination "title").
        done = 0
        while (match(line, /\]\(/)) {
            destination(line, RSTART + 2)
            check(done + dest_col, dest)
            done += dest_end
            line = substr(line, dest_end + 1)
        }
    }
    if (status < 0) printf "generator/%s:1:1: error: cannot read the file\n", doc
    close(doc)
}
NR == FNR { exists[$0] = 1; next }
{ doc = $0; scan() }'
(cd "$stage" && LC_ALL=C awk "$links_awk" "$work/paths" "$work/docs") > "$work/broken"
if [ -s "$work/broken" ]; then
    cat "$work/broken" >&2
    fail "$tag has links that would break in the standalone repository"
fi

cat > "$work/message" << EOF
Import edu $version from rust-edu.github.io

This commit is generator/ of $source_url
at $tag (commit $commit), with that commit's
rust-toolchain.toml beside it. The history of these files before this commit
stays in that repository:
$source_url/commits/$commit/generator
EOF
stage_git add --all --force
stage_git commit -q -F "$work/message"

# Each file of the export has the object ID that the release gave it, and no file is missing or extra.
git -c core.quotePath=false ls-tree -r "$commit:generator" > "$work/expected"
git -c core.quotePath=false ls-tree "$commit" rust-toolchain.toml >> "$work/expected"
stage_git -c core.quotePath=false ls-tree -r HEAD > "$work/exported"
LC_ALL=C sort -o "$work/expected" "$work/expected"
LC_ALL=C sort -o "$work/exported" "$work/exported"
diff "$work/expected" "$work/exported" >&2 || fail "the exported files differ from $tag"

printf 'edu %s\n\nExported from %s (%s) of %s.\n' "$version" "$tag" "$commit" "$source_url" > "$work/tag"
stage_git tag -a "v$version" -F "$work/tag"
exported=$(stage_git rev-parse HEAD)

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
