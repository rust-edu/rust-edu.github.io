# Rust-edu
[![Deploy](https://github.com/rust-edu/rust-edu.github.io/actions/workflows/deploy.yml/badge.svg)](https://github.com/rust-edu/rust-edu.github.io/actions/workflows/deploy.yml)
[![Zulip](https://img.shields.io/badge/chat-on%20Zulip-9146FF?logo=zulip&logoColor=white)](https://rust-edu.zulip.cs.pdx.edu/)


Rust Edu is an organization dedicated to supporting Rust education in the academic environment. This repository is
the source of its website, <https://rust-edu.org/>: the pages are Markdown files, and the site's own small static site
generator, written in Rust with only the standard library, builds them. The generator, `edu`, lives in its own
repository, [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms); this one holds the pages, the news
posts, their layouts and styles, and pins the release of the generator that builds them.

## 📚 Documentation

| To | Read |
|---|---|
| Write a news post, the site's blog | [docs/new-post.md](docs/new-post.md) |
| Change another page, or add a resource | [docs/editing.md](docs/editing.md) |
| Run, check, preview or deploy the site | this file |
| Understand or change the generator | [generator guide](https://github.com/rust-edu/rust-edu-cms/blob/main/docs/generator.md), in rust-edu-cms |
| Look up why the site is built this way | [docs/design/](docs/design/README.md): plans and research notes, a record and not a guide |

To report a suspected vulnerability in the site or its deployment workflow, see the [security policy](SECURITY.md).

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

With Rust installed, `make serve` previews the same way without Docker. To try a change of your own to the
generator, run `make serve-candidate CANDIDATE=../rust-edu-cms` with a checkout of rust-edu-cms beside this one. Both
native previews include drafts.

## 📁 Where Things Are
| Path | What it holds |
|---|---|
| `content/` | The pages, one Markdown file each, and the files they link to, such as PDFs |
| `layouts/` | The HTML layout of each kind of page; `layout.html` also holds the two short scripts of the theme button, the site's only JavaScript (without it, the site follows the system's theme) |
| `static/` | The images and `style.css`, the whole stylesheet: plain CSS with its colors in token blocks at the top, light and dark |
| `site.yaml` | The site's address, title and description, and the menu, next-step (`hero`) and footer links |
| `urls.yaml` | The addresses that other sites may link to (`keep`) and the addresses that redirect elsewhere (`redirects`) |
| [`generator.rev`](generator.rev) | The commit of [rust-edu-cms](https://github.com/rust-edu/rust-edu-cms) whose generator checks, previews and builds the website |
| `Dockerfile`, `compose.yaml`, `rust-toolchain.toml` | The Docker build of the site and its preview, and the Rust that compiles the pinned generator |
| `docs/` | The contributor guides above, [docs/design/](docs/design/README.md) (plans and research notes), and [docs/ai/](docs/ai/README.md) (AI policy and LLM specs) |
| `public/`, `site/`, `preview/`, `.cache/` | Build output and the fetched generator, ignored by git. Never edit them. |

## 🦀 The Generator
The generator's four crates use the Rust standard library to check pages and links and build the site. They live in
[rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms), with their tests, the generator guide, the design
notes of the generator and the release workflow, all moved there with their history on 2026-12-09. To install `edu`,
use its library from another project or change it, see the
[generator README](https://github.com/rust-edu/rust-edu-cms/blob/main/README.md).

## 🔧 Checking and Deploying

### Check locally
Run these commands from the website repository root so `edu` reads this site's content and layouts.

| Command | What it does |
|---|---|
| `make check` | Runs the guards, the native site check with the pinned generator, and the tests of the pin resolver, the Pages trigger and the offline Rust cooldown. Run it before proposing a change. |
| `make check-site` | Checks pages, links and fork feed URLs with the pinned generator. |
| `make build` | Builds the site into `public/` with the pinned generator. For a site under a path, run `make build BASE_URL=https://example.org/project`; only a `BASE_URL` on the command line counts. |
| `make serve` | Previews the site and drafts with the pinned generator at <http://127.0.0.1:1111>. |
| `make check-candidate CANDIDATE=DIR` | Checks pages, links and fork feed URLs with the generator in `DIR`, a checkout of rust-edu-cms with changes of your own. |
| `make serve-candidate CANDIDATE=DIR` | Previews the site and drafts with the generator in `DIR`. |
| `make guards` | Checks the pin, the live Docker stage and the Rust toolchain pin. |
| `make ci` | Runs every check of CI: the Pages trigger test and `make ci-site`. It needs Docker. |
| `make ci-site` | CI's site check: the guards, `make guard-merged` and the pin tests, then, in Docker, the site check with the pinned generator, which compares two builds. It needs Docker. |
| `make preview` | Builds the site with its drafts into `preview/` with the pinned generator, as CI does for the reviewers of a pull request. It needs Docker. |
| `make site` | Builds the live site into `site/` with the pinned generator, as the deploy does. It needs Docker. |
| `make serve-docker` | Previews the site and drafts in Docker Compose with the pinned generator at <http://127.0.0.1:1111>. |

An error of the page check names the file, line and column of the mistake, usually with a hint. Fix the cause; do not
weaken a check or a test to make it pass.

### How builds select the generator

The generator lives in [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms). The pin lets maintainers
choose when a generator change starts affecting how posts render. `generator.rev` records the exact commit of
rust-edu-cms that checks, previews and builds the website: `make check-site`, `make build` and `make serve` natively,
and `make preview`, `make site`, `make serve-docker`, the website check of `make ci` and the deploy in Docker. For
example, if you change the Markdown parser in a checkout of rust-edu-cms, `make serve-candidate CANDIDATE=…` previews
that edit, while `make serve` and the live site keep the pinned release. When maintainers want the website to use the
new parser, they update the pin in a pull request so reviewers can see exactly which release the website is adopting.

The file contains one full 40-character lowercase Git commit ID (`7727af9…` for `v0.1.1`), and that commit must
already be on `main` of rust-edu-cms, so that a squash or rebase merge there cannot leave out the pinned commit.
`make guards` checks the pin's format and, as far as the cache shows, that the commit is on that `main`; before the
first fetch it notes that it cannot tell, offline. PR checks and Pages run `make guard-merged`, which fetches `main` of
rust-edu-cms and fails unless the commit is on it.

`make resolve-generator` prints the absolute path of the pinned workspace. The resolver fetches `main` of
rust-edu-cms, and the pinned commit if `main` lacks it, into `.cache/generator/.repo`, a repository of its own: this
clone's history and refs stay as they are, and a copy of this repository without Git history works too. It extracts
the commit into `.cache/generator/<commit>/` and checks its lockfile: only the four crates of the generator, none from
a registry or Git. On each use it compares the cached files with the pinned Git tree. It restores changed or missing
files, removes unexpected additions outside `target/` and hidden paths, and repairs a cache restored from another
release. Resolvers for the same revision take turns verifying and installing it so a concurrent build keeps its Cargo
artifacts. The Makefile passes that folder to Docker as the `generator` build context. Once the commit and the Rust
toolchain or Docker image are available locally, website builds work offline. `GENERATOR_REPO` names another
repository to fetch from, such as a fork of rust-edu-cms or a local clone.

#### Upgrade or roll back the generator

1. Merge the generator change into `main` of rust-edu-cms. Its CI also checks this website's `main` with the change,
   so a change that tightens a check needs the content that the check would reject fixed here first.
2. Release it there, as its [README](https://github.com/rust-edu/rust-edu-cms/blob/main/README.md#release) describes:
   a `v*` tag, such as `v0.2.0`, publishes the CLI archives and the container image.
3. In a pull request here, write the full ID of the tagged commit into `generator.rev`. Its checks and
   `site-preview` use the new release; compare that preview with the one of an earlier pull request. A release that
   adds a crate also adds it to `scripts/check-generator-lock.sh`.
4. To roll back, open a pull request that writes the commit of the previous release back into `generator.rev`.

A content change that needs a new generator feature waits for step 3: it lands with or after the pin update.

### Preview of a pull request
The checks of each pull request that runs the site check attach the site with its drafts as `site-preview`; its
links start at the top of a site, so serve the unpacked folder at the root of an address, as with
`python3 -m http.server -d site-preview 1111`, rather than opening its files. `make preview` writes the same site
into `preview/`.

### Deploy
`.github/workflows/deploy.yml` runs when a push to `main` changes a website input, the generator pin or build tooling.
Pushes confined to contributor docs or the listed PR configuration files skip publication. The workflow checks and builds the site in Docker with the pinned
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
  Windows does by default. The scripts, the guards and the builds read the files byte by byte. The pinned generator
  is outside its reach, so `scripts/resolve-generator.sh` extracts it as committed, ignoring personal and system
  attribute files.
- CI checks the Rust cooldown and the Pages trigger on every pull request, then runs `make ci-site` and
  `make preview`. The required `generator` status, named when the generator still lived here, passes only when that
  check passed. `ci.yml` adds only what belongs to GitHub: when the checks run, what they may read, the errors shown
  on the lines of a pull request, and the preview as a download. Put a new check in the `Makefile`, so that it runs on
  a laptop too.
- `.dockerignore` is an allowlist and the `Dockerfile` copies paths by name, so a new top-level file or folder that
  the build needs has to be added to both. The generator is the exception: it reaches Docker only as the `generator`
  build context, which the Makefile sets to the release in `generator.rev`.
- The GitHub Actions are pinned by commit and the Docker image by digest. Keep them pinned: Dependabot proposes
  updates of the actions, and of the Docker image together with `rust-toolchain.toml`, so that a Rust release bumps
  both in one pull request.

## 🤖 AI Acknowledgement
Most of the generator, now in rust-edu-cms, its tests, the layouts, the stylesheet and the docs were written with Claude Code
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