# Rust-edu
[![Deploy](https://github.com/rust-edu/rust-edu.github.io/actions/workflows/deploy.yml/badge.svg)](https://github.com/rust-edu/rust-edu.github.io/actions/workflows/deploy.yml)
[![Zulip](https://img.shields.io/badge/chat-on%20Zulip-9146FF?logo=zulip&logoColor=white)](https://rust-edu.zulip.cs.pdx.edu/)


Rust Edu is an organization dedicated to supporting Rust education in the academic environment. This repository is
the source of its website, <https://rust-edu.org/>: the pages are Markdown files, and the site's own small static site
generator, written in Rust with only the standard library, builds them.

## 📚 Documentation

| To | Read |
|---|---|
| Write a news post, the site's blog | [docs/new-post.md](docs/new-post.md) |
| Change another page, or add a resource | [docs/editing.md](docs/editing.md) |
| Run, check, preview or deploy the site | this file |
| Understand or change the generator in `generator/` | [generator guide](generator/docs/generator.md) |
| Look up why the site is built this way | [docs/design/](docs/design/README.md): plans and research notes, a record and not a guide |

To report a suspected vulnerability in the site, generator, or deployment workflow, see the [security policy](SECURITY.md).

## 🚀 Setting Up on Local Machine
To contribute or run this website locally, follow the steps below.

To change only the content, see [docs/editing.md](docs/editing.md): every page is a Markdown file under `content/`.

### ✅ Requirements
- [Docker](https://docs.docker.com/get-started/get-docker/) with Compose, which runs the generator in the image that
  CI and the deploy use, plus Git and `make`
- or [Rust](https://www.rust-lang.org/tools/install), with the toolchain pinned in `rust-toolchain.toml`

## 📦 Installation Steps
Clone the repository:
```bash
git clone https://github.com/rust-edu/rust-edu.github.io.git
cd rust-edu.github.io
```

## 💻 Run Locally
Start a local server:
```bash
make serve-docker
```
Your site will be live at: http://127.0.0.1:1111, drafts too. Reload the page to see an edit or its diagnostic.
The command runs `docker compose up --build` with the generator release selected by [generator.rev](generator.rev),
the same release that builds the live site.

With Rust installed, `make serve` previews the same way without Docker. Use `make serve-candidate` to try a
change you made in `generator/`. Both native previews include drafts.

## 📁 Where Things Are
| Path | What it holds |
|---|---|
| `content/` | The pages, one Markdown file each, and the files they link to, such as PDFs |
| `layouts/` | The HTML layout of each kind of page; `layout.html` also holds the two short scripts of the theme button, the site's only JavaScript (without it, the site follows the system's theme) |
| `static/` | The images and `style.css`, the whole stylesheet: plain CSS with its colors in token blocks at the top, light and dark |
| `site.yaml` | The site's address, title and description, and the menu, next-step (`hero`) and footer links |
| `urls.yaml` | The addresses that other sites may link to (`keep`) and the addresses that redirect elsewhere (`redirects`) |
| [`generator/`](generator/README.md) | The Cargo workspace, its four crates and their tests, plus the generator guide and design history |
| [`generator.rev`](generator.rev) | The Git commit of the generator release that checks, previews and builds the website |
| `docs/` | The contributor guides above, [docs/design/](docs/design/README.md) (plans and research notes), and [docs/ai/](docs/ai/README.md) (AI policy and LLM specs) |
| `public/`, `site/`, `preview/` | Build output, ignored by git. Never edit it. |

## 🦀 The Generator
The four crates in `generator/` use the Rust standard library to check pages and links and build the site.
To install `edu` or use its library from another project, see the [generator README](generator/README.md).
The generator is moving to its own repository, [rust-edu/edu](https://github.com/rust-edu/edu)
([issue #17](https://github.com/rust-edu/rust-edu.github.io/issues/17)). Until `generator.rev` names a release of
that repository, the website builds with the releases tagged here, and generator changes are made in `generator/`.
The generator README's install commands already name rust-edu/edu, which has no release yet; until it has, install
a release tagged here, such as
`cargo install --git https://github.com/rust-edu/rust-edu.github.io --tag generator-v0.1.0 --locked edu-site`.

## 🔧 Checking and Deploying

### Check locally
Run these commands from the website repository root so `edu` reads this site's content and layouts.

| Command | What it does |
|---|---|
| `make check` | Runs the native site and generator checks, the guards, the pin resolver, generator export, CI routing and offline Rust cooldown tests. Run it before proposing a change. |
| `make check-site` | Checks pages, links and fork feed URLs with the pinned generator. |
| `make build` | Builds the site into `public/` with the pinned generator. For a site under a path, run `make build BASE_URL=https://example.org/project`; only a `BASE_URL` on the command line counts. |
| `make serve` | Previews the site and drafts with the pinned generator at <http://127.0.0.1:1111>. |
| `make check-generator` | Checks formatting, lints and tests the working-tree generator, then checks the website and fork feed URLs with it. |
| `make serve-candidate` | Previews the site and drafts with the working-tree generator. |
| `make guards` | Checks the pin, the working-tree lockfile, the live Docker stage and the shared Rust toolchain pin. |
| `make ci` | Runs every check of CI: the routing tests, `make ci-site` and `make ci-generator`. It needs Docker. |
| `make ci-site` | CI's site check: the guards, `make guard-merged` and the pin tests, then, in Docker, the site check with the pinned generator, which compares two builds. It needs Docker. |
| `make ci-generator` | CI's generator check: the guards, the pin resolver test and `make test-generator-release`, then, in Docker, the same site check with the working-tree generator, followed by its format, lints and tests. It needs Docker and Rust. |
| `make preview` | Builds the site with its drafts into `preview/` with the pinned generator, as CI does for the reviewers of a pull request. It needs Docker. |
| `make site` | Builds the live site into `site/` with the pinned generator, as the deploy does. It needs Docker. |
| `make serve-docker` | Previews the site and drafts in Docker Compose with the pinned generator at <http://127.0.0.1:1111>. |

An error of the page check names the file, line and column of the mistake, usually with a hint. Fix the cause; do not
weaken a check or a test to make it pass.

### How builds select the generator

The website and its generator share a repository. The pin lets maintainers choose when a generator change
starts affecting how posts render. `generator.rev` records the exact release commit that checks, previews and builds
the website: `make check-site`, `make build` and `make serve` natively, and `make preview`, `make site`,
`make serve-docker`, the website check of `make ci` and the deploy in Docker. For example, if you change the Markdown
parser in `generator/`, `make serve-candidate` previews that edit, while `make serve` and the live site keep the
pinned release. When maintainers want the website to use the new parser, they update the pin in a pull request so
reviewers can see exactly which release the website is adopting.

The file contains one full 40-character lowercase Git commit ID (`4ff0e5a…` for `generator-v0.1.0`), and that commit
must already be on `main`. Forks that copy only `main` fetch the release from there, and a squash or rebase merge
would leave out a commit that only a pull request's branch holds. `make guards` checks the pin against `origin/main`,
or `upstream/main` in a clone of a fork, as far as the history of the clone shows. In a shallow clone, or before the
clone has the release, it notes that it cannot tell. PR checks and Pages both use full history and require
`make guard-merged` to pass. In a shallow clone, including a single-branch checkout of a PR, run
`git fetch --unshallow origin refs/heads/main:refs/remotes/origin/main` to fetch the history and record `origin/main`.

`make resolve-generator` prints the absolute path of the pinned workspace. The resolver looks up the commit in local
Git history. If it is missing, a shallow clone fetches only that commit from `origin`, and a full clone updates
`origin/main`. It extracts the commit's `generator/` into `.cache/generator/<commit>/` and checks the pinned lockfile.
On each use it compares the cached files with the pinned Git tree. It restores changed or missing files, removes
unexpected additions outside `target/` and hidden paths, and repairs a cache restored from another release. Resolvers
for the same revision take turns verifying and installing it so a concurrent build keeps its Cargo artifacts. The
Makefile passes that folder to Docker as the `generator` build context, and the root `.dockerignore` leaves
`generator/` out, so the working tree never reaches a website build. Once the commit and the Rust toolchain or Docker
image are available locally, website builds work offline.

#### Upgrade or roll back the generator

1. Merge the generator change into `main`. The `make ci-generator` of its pull request also checks the website with
   it, so a change that tightens a check fixes the content that the check would reject in the same pull request.
2. Tag the merged commit as the next release, such as `generator-v0.2.0`, with `[workspace.package] version` in
   `generator/Cargo.toml`, `generator/Cargo.lock` and the install commands of `generator/README.md` already set to
   that version.
3. In a new pull request, write the full ID of that commit into `generator.rev`. Its checks and `site-preview` use
   the new release; compare that preview with the one of an earlier pull request.
4. To roll back, open a pull request that writes the commit of the previous release back into `generator.rev`.

A content change that needs a new generator feature waits for step 3: it lands with or after the pin update.

#### Export a release to rust-edu/edu

The standalone repository starts from one snapshot of a release, which `make export-generator` makes. This
repository keeps the history before it.

1. Merge and tag a release as in steps 1 and 2 above. Its `generator/` has to hold the files of a repository of its
   own: a README for that repository, `AGENTS.md`, `SECURITY.md`, a `Makefile`, `scripts/check-lock.sh` and the
   `.github/` folder with its CI.
2. Run `make export-generator TAG=generator-v0.1.1 DEST=../edu`. It writes a new Git repository with one commit,
   holding the release's `generator/` and its `rust-toolchain.toml`, tagged `v0.1.1`. The commit and the tag name the
   source tag and commit. The export refuses a tag that is not annotated or not on `main`, or whose manifests,
   lockfile or README install commands name another version, and a release whose Markdown links would lead out of
   the new repository or name its files in another case. It checks each exported file against the release.
3. Run `make verify-generator-release URL=file:///path/to/edu TAG=v0.1.1` with the `file://` address that the export
   prints. From an empty Cargo home and a clone of the tag, it runs the release's `make check`, installs `edu` with
   `cargo install --locked`, checks and builds the release's fixture site with it, and builds and runs a Cargo project
   that depends on `edu-markdown` and `edu-site` at the tag.
4. Soon after the release is merged, since the generator README's install commands name `rust-edu/edu`, push
   `main` and the tag to the empty `rust-edu/edu` repository, then run the same check with
   `URL=https://github.com/rust-edu/edu`. There, require the `check` status of its CI on `main`. Then remove the
   interim install command from the generator section above.

`make test-generator-export` exports a release made from the working tree in temporary repositories, so a change to
`generator/` that would break the standalone repository, such as a relative link out of it, fails `make check`.
`make test-generator-release` then runs step 3 on that export, from a `file://` URL. It builds the workspace three
times, with the Rust of `rust-toolchain.toml` and with the default Rust, so `make check` leaves it out and
`make ci-generator` runs it, on CI with the runner's Rust.

### Preview of a pull request
The checks of each pull request that runs the site check attach the site with its drafts as `site-preview`; its
links start at the top of a site, so serve the unpacked folder at the root of an address, as with
`python3 -m http.server -d site-preview 1111`, rather than opening its files. `make preview` writes the same site
into `preview/`.

### Deploy
`.github/workflows/deploy.yml` runs when a push to `main` changes a website input, the generator pin or build tooling.
Pushes confined to the working generator, contributor docs or the listed PR configuration files skip publication. The workflow checks and builds the site in Docker with the pinned
generator and publishes it with GitHub's own Pages actions, at the address that Pages gives the site, which the build
takes as `--base-url`. It needs *Settings → Pages → Source* set to *GitHub Actions*; a fork with that setting gets the
site at its own Pages address. *Actions → Deploy to GitHub Pages → Run workflow* runs it again by hand. Locally, `make site` writes the
same site, for rust-edu.org, into `site/`.

### Branch workflow

Start each change on a short-lived branch from the latest `main`. Use a prefix that describes the work and a short
name, such as `feat/news-search`, `bug/feed-order`, `chore/update-toolchain`, `docs/preview-guide`, or
`content/rust-week-2027` for a news post.

For a clone of this repository, start a post branch with:

```sh
git fetch origin main
git switch --no-track -c content/rust-week-2027 origin/main
```

If `origin` is your fork, fetch `main` from the upstream repository and branch from `upstream/main`. Push your
finished branch to your fork. You can also use GitHub's editor to create a branch from `main`.

Commit the change, run `make check` locally, then push the branch and open a pull request targeting `main`.
Use the [pull request template](.github/pull_request_template.md). If another change lands first, choose
**Update branch** on the PR or merge the latest upstream `main` into your branch and push it. Once the work is
complete and the required `generator` check passes on the up-to-date branch, merge the PR into `main`. Pages deploys when the merge changes the website or its build.

### Build safeguards

- `FROM check AS live` in the `Dockerfile` builds the live site on the stage that ran the checks, which is what
  stops a bad push from publishing. Keep it; the guards fail when it changes.
- `rust-toolchain.toml` and the `FROM` tag of the `Dockerfile` name the same Rust. Change them together; the guards
  fail when they differ.
- Each changed Rust pin must be at least seven days old before merging. The required PR check uses the Rust
  release's publication time and the Docker Hub push time for the exact image digest. Both periods are set in
  `.github/dependabot.yml`. Run `make guard-rust-cooldown` locally to compare with `origin/main`, or set
  `RUST_COOLDOWN_BASE` to the PR base commit. The check uses Ruby and only contacts a registry when its pin changes.
  If a pin is too recent, rerun the check after the UTC time it prints.
- `.gitattributes` keeps each text file's line endings LF in every checkout, even where Git would write CRLF, as Git for
  Windows does by default. The scripts, the guards and the builds read the files byte by byte.
- CI checks the Rust cooldown on every pull request, then runs the checks its changed files call for. `scripts/classify-changes.sh` sorts each
  path, counting both sides of a rename and the removed files: the website's inputs, `generator.rev` and the docs
  run `make ci-site` and `make preview`; `generator/` runs `make ci-generator`; the shared tooling (`Makefile`,
  `Dockerfile`, `.dockerignore`, `compose.yaml`, `rust-toolchain.toml`, `scripts/`, `tests/`, `.github/`) and any
  path it does not know run both. The required `generator` status passes only when each check it called for
  passed. `ci.yml` adds only what belongs to GitHub: when the checks run, what they may read, the errors shown on
  the lines of a pull request, and the preview as a download. Put a new check in the `Makefile`, so that it runs
  on a laptop too, and give a new top-level path a group in `scripts/classify-changes.sh`.
- `.dockerignore` is an allowlist and the `Dockerfile` copies paths by name, so a new top-level file or folder that
  the build needs has to be added to both. The generator is the exception: it reaches Docker only as the `generator`
  build context, which the Makefile sets to the release in `generator.rev` or, for `make ci-generator`, to
  `generator/`.
- The GitHub Actions are pinned by commit and the Docker image by digest. Keep them pinned: Dependabot proposes
  updates of the actions, and of the Docker image together with `rust-toolchain.toml`, so that a Rust release bumps
  both in one pull request.

## 🤖 AI Acknowledgement
Most of the generator in `generator/crates/`, its tests, the layouts, the stylesheet and the docs were written with Claude Code
(Anthropic), at the direction of Ken Esparta, who read each change in its pull request. [docs/ai/](docs/ai/README.md)
has the whole acknowledgement, with the models and what each tool did, explains what is asked of a contributor who uses
an AI tool, and lists the separate documentation written for LLMs.

See [Using Codex](docs/ai/README.md#using-codex) to start a session with this repository’s instructions.

## 📬 Get Involved
Interested in contributing or learning more?
* 🌐 Visit: [https://rust-edu.org/](https://rust-edu.org/)
* 📰 Follow the news in a feed reader: [Atom](https://rust-edu.org/atom.xml) or [RSS](https://rust-edu.org/rss.xml)
* 📧 Email: [contact@rust-edu.org](mailto:contact@rust-edu.org)
Let’s build the future of Rust education together!