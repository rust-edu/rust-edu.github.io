# Rust-edu
[![Release](https://img.shields.io/github/v/release/rust-edu/rust-edu.github.io?label=release&color=f74c00)](https://github.com/rust-edu/rust-edu.github.io/releases/latest)
[![Zulip](https://img.shields.io/badge/chat-on%20Zulip-9146FF?logo=zulip&logoColor=white)](https://rust-edu.zulip.cs.pdx.edu/)


Rust Edu is an organization dedicated to supporting Rust education in the academic environment. This repository is
the source of its website, <https://rust-edu.org/>: the pages are Markdown files, and the site's own small static site
generator, `edu-cms`, builds them. The generator lives in its own repository,
[rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms); this one holds the pages, the news posts, their
layouts and styles, and pins the release of the generator that builds them, as a Docker image.

## 📚 Documentation

| To | Read |
|---|---|
| Write a news post, the site's blog | [docs/new-post.md](docs/new-post.md) |
| Change another page, or add a resource | [docs/editing.md](docs/editing.md) |
| Run, check, preview or release the site | this file |
| Understand or change the generator | [generator guide](https://github.com/rust-edu/rust-edu-cms/blob/main/docs/generator.md), in rust-edu-cms |
| Look up why the site is built this way | [docs/design/](docs/design/README.md): plans and research notes, a record and not a guide |

To report a suspected vulnerability in the site or its release workflow, see the [security policy](SECURITY.md).

## 🚀 Setting Up on Local Machine
To contribute or run this website locally, follow the steps below.

To change only the content, see [docs/editing.md](docs/editing.md): every page is a Markdown file under `content/`.

### ✅ Requirements
- [Docker](https://docs.docker.com/get-started/get-docker/) with Compose: Docker Desktop on macOS, or Docker Engine
  on Linux. It runs the generator from the image that CI and the releases use, so there is nothing else to install.
- Git and `make`

## 📦 Installation Steps
Clone the repository:
```bash
git clone https://github.com/rust-edu/rust-edu.github.io.git
cd rust-edu.github.io
```

## 💻 Run Locally
Start a local server:
```bash
make serve
```
Your site will be live at: http://127.0.0.1:1111, drafts too. Reload the page to see an edit or its diagnostic.
The command runs `docker compose up --build` with the generator image that the [Dockerfile](Dockerfile) pins, the
same release that builds the live site. Ctrl-C stops it.

### Run edu-cms directly
As with Zola, the generator is one command run in the site's folder: `edu-cms check` checks every page and link,
`edu-cms build` writes the site into `public/`, and `edu-cms serve --drafts` previews it. The Make targets above
wrap it. To run the pinned image yourself, the same on Linux and macOS:

```bash
image=$(sed -n 's/^FROM \(ghcr\.io\/rust-edu\/edu-cms:[^ ]*\) AS edu-cms$/\1/p' Dockerfile)
docker run --rm -v "$PWD:/site:ro" "$image" check
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/site" "$image" build
docker run --rm -it --init -p 127.0.0.1:1111:1111 -v "$PWD:/site:ro" "$image" serve --drafts --bind 0.0.0.0:1111
```

The image's working directory is `/site`, where the commands mount this folder. `--user` makes `public/` yours on
Linux. To run `edu-cms` without Docker, install it as the
[generator README](https://github.com/rust-edu/rust-edu-cms/blob/main/README.md#install-and-build-a-site)
describes, a static binary on Linux or a build from source on macOS, and give it to the Make targets:
`make check-site EDU_CMS=edu-cms`, `make build EDU_CMS=edu-cms` or `make serve EDU_CMS=edu-cms`.

## 📁 Where Things Are
| Path | What it holds |
|---|---|
| `content/` | The pages, one Markdown file each, and the files they link to, such as PDFs |
| `layouts/` | The HTML layout of each kind of page; `layout.html` also holds the two short scripts of the theme button, and `404.html` the one of its back button: the site's only JavaScript (without it, the site follows the system's theme, and the 404 page offers the way home) |
| `static/` | The images and `style.css`, the whole stylesheet: plain CSS with its colors in token blocks at the top, light and dark |
| `site.yaml` | The site's address, title and description, and the menu, next-step (`hero`) and footer links |
| `urls.yaml` | The addresses that other sites may link to (`keep`) and the addresses that redirect elsewhere (`redirects`) |
| [`Dockerfile`](Dockerfile), `compose.yaml` | The pin of the generator, the `edu-cms` image of a [rust-edu-cms](https://github.com/rust-edu/rust-edu-cms) release, and the Docker builds and preview that use it |
| `docs/` | The contributor guides above, [docs/design/](docs/design/README.md) (plans and research notes), and [docs/ai/](docs/ai/README.md) (AI policy and LLM specs) |
| `public/`, `site/`, `preview/` | Build output, ignored by git. Never edit them. |

## 🧰 The Generator
The generator, `edu-cms`, checks pages and links and builds the site. Its code, tests, guide, design notes and
release workflow live in [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms), moved there with their
history on 2026-12-09. Each release publishes the image `ghcr.io/rust-edu/edu-cms` for Linux on x86-64 and ARM64,
which Docker also runs on macOS, and static Linux binaries. To install `edu-cms`, use its library from another
project or change it, see the [generator README](https://github.com/rust-edu/rust-edu-cms/blob/main/README.md).

## 🔧 Checking and Releasing

### Check locally
Run these commands from the website repository root so `edu-cms` reads this site's content and layouts. They run
the pinned generator in Docker.

| Command | What it does |
|---|---|
| `make check` | Runs the guards, the site check, the tests of the pin check and the release scripts, and `make test-ui`. Run it before proposing a change. It needs Docker and [uv](https://docs.astral.sh/uv/). |
| `make check-site` | Checks pages, links, fork feed URLs and the footer of a release, and builds the site twice to see that both builds are the same. |
| `make build` | Builds the site into `public/`. For a site under a path, run `make build BASE_URL=https://example.org/project`; only a `BASE_URL` on the command line counts. |
| `make serve` | Previews the site and drafts at <http://127.0.0.1:1111> with Docker Compose. |
| `make test-ui` | Checks the pages in Chromium with [Playwright](tests/ui/README.md) for Python: text contrast in both themes, at rest, under the pointer and with more contrast asked, the theme button, the ways back, and the layout at 320 px and at 200% text. It starts its own preview at port 1112 and stops it after. |
| `make screenshots` | Saves screenshots of the key pages into `tests/ui/screenshots/SHOTS_LABEL/`, as in `make screenshots SHOTS_LABEL=before`, to compare a change of style by eye. |
| `make guards` | Checks the form of the generator pin and the live Docker stage, offline. |
| `make guard-release` | Checks that the pinned image is the one that its release of rust-edu-cms published. It fetches the release. |
| `make ci` | Runs every check of CI, `make ci-site` and `make ci-ui`. |
| `make ci-site` | CI's site check: the guards, `make guard-release` and the tests of the scripts, then the site check. |
| `make ci-ui` | CI's browser check: installs Chromium's headless shell with the system libraries it needs on Linux, then runs `make test-ui`. |
| `make preview` | Builds the site with its drafts into `preview/`, as CI does for the reviewers of a pull request. |
| `make site` | Builds the live site into `site/`, as a release does. A release adds `RELEASE_VERSION`, `RELEASE_COMMIT`, `RELEASE_DATE` and `RELEASE_REPOSITORY`, which put it in the footer. |

`make check-site`, `make build`, `make serve` and `make test-ui` take `EDU_CMS=PATH` to run another `edu-cms` without Docker: an
installed release, or a build of a rust-edu-cms checkout with changes of your own, as in
`make serve EDU_CMS=../rust-edu-cms/target/debug/edu-cms`. Without Docker, `make check-site` skips the comparison of
two builds.

An error of the page check names the file, line and column of the mistake, usually with a hint. Fix the cause; do not
weaken a check or a test to make it pass.

### How builds select the generator

The generator lives in [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms). The pin lets maintainers
choose when a generator change starts affecting how posts render. The first `FROM` line of the
[Dockerfile](Dockerfile) names the image of one release, by tag and digest:

```dockerfile
FROM ghcr.io/rust-edu/edu-cms:0.2.0@sha256:73808171… AS edu-cms
```

Every check, preview and build uses it: the Make targets, Compose, CI and the releases. The tag says which release it
is; the digest fixes the image itself, since a tag can be pushed again. The image holds a static Linux `edu-cms` for
x86-64 and ARM64, and Docker picks the one for the computer, including a Mac with Docker Desktop. Once the image is
pulled, builds work offline. `make guards` checks the form of the line. CI and the releases also run
`make guard-release`, which fetches `image-digest.txt` from that release of rust-edu-cms and fails unless it names
the same image: rust-edu-cms publishes an image only for a tag on its `main` whose checks passed, including a check
of this website with that image.

For example, if you change the Markdown parser in a checkout of rust-edu-cms, `make serve EDU_CMS=…` with its build
of `edu-cms` previews that edit, while `make serve` and the live site keep the pinned release. When maintainers want
the website to use the new parser, they update the pin in a pull request so reviewers can see exactly which release
the website is adopting.

#### Upgrade or roll back the generator

1. Merge the generator change into `main` of rust-edu-cms. Its CI also checks this website's `main` with the change,
   so a change that tightens a check needs the content that the check would reject fixed here first.
2. Release it there, as its [README](https://github.com/rust-edu/rust-edu-cms/blob/main/README.md#release) describes:
   a `v*` tag, such as `v0.3.0`, publishes the image and the CLI archives.
3. Within a week, Dependabot opens a pull request here that updates the tag and digest of the `FROM` line. To adopt
   the release sooner, open that pull request yourself: the tag is the version, and the release's `image-digest.txt`
   gives the digest. Its
   checks and `site-preview` use the new release; compare that preview with the one of an earlier pull request.
4. To roll back, open a pull request that writes the line of the previous release back into the `Dockerfile`.

A content change that needs a new generator feature waits for step 3: it lands with or after the pin update.

### Preview of a pull request
The checks of each pull request that runs the site check attach the site with its drafts as `site-preview`; its
links start at the top of a site, so serve the unpacked folder at the root of an address, as with
`python3 -m http.server -d site-preview 1111`, rather than opening its files. `make preview` writes the same site
into `preview/`.

### Release and deploy
Only a release changes rust-edu.org: merging into `main` publishes nothing by itself. Releases are numbered
MAJOR.MINOR.PATCH from 1.0.0: raise PATCH for fixes and posts, MINOR for new pages or features, and MAJOR for a
redesign or a change of addresses.

1. Open *Actions → Release → Run workflow*, keep `main`, and enter the next version, such as `1.1.0`. It must be
   above every earlier release.
2. `.github/workflows/release.yml` checks the version and the generator pin, then checks and builds the head of
   `main` in Docker with the release's version in the footer of every page.
3. It publishes that site with GitHub's own Pages actions, at the address that Pages gives the site, which the build
   takes as `--base-url`, and then creates the GitHub Release `v1.1.0` at that commit, with notes of the pull
   requests since the last release and the site as `rust-edu.org-1.1.0.tar.gz` with its `SHA256SUMS`. The footer
   links to that release.

A run that fails creates no tag; run it again with the same version once the cause is fixed. To roll back, release
a new version from a `main` with the change reverted. The workflow needs *Settings → Pages → Source* set to
*GitHub Actions*, and the `github-pages` environment takes deployments from `main` only; a fork with that setting
gets the site at its own Pages address. Locally, `make site` writes the same site, without the footer's release,
into `site/`.

### Branch workflow

Start each change on a short-lived branch from the latest `main`. Use a prefix that describes the work and a short
name, such as `feat/news-search`, `bug/feed-order`, `chore/update-edu-cms`, `docs/preview-guide`, or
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
complete and the required `generator` check passes on the up-to-date branch, merge the PR into `main`. The change goes live with the next [release](#release-and-deploy).

### Build safeguards

- `FROM check AS live` in the `Dockerfile` builds the live site on the stage that ran the checks, which is what
  stops a release of a broken site. Keep it; the guards fail when it changes.
- The generator reaches the site only as the `edu-cms` image of a rust-edu-cms release, pinned by tag and digest.
  `make guards` checks the form of that line and `make guard-release` that the release published the image. Change
  the pin in a pull request of its own.
- `.gitattributes` keeps each text file's line endings LF in every checkout, even where Git would write CRLF, as Git for
  Windows does by default. The scripts, the guards and the builds read the files byte by byte.
- CI runs `make ci-site`, `make preview` and, in a job of its own, `make ci-ui` on every pull request. The required
  `generator` status, named when the generator still lived here, passes only when both checks passed. Each merge
  into `main` runs the checks again, without the preview; that run deploys nothing and fills the caches of the
  browser check, which every pull request then restores. `ci.yml` adds only what belongs to GitHub: when the checks
  run, what they may read, the errors shown on the lines of a pull request, the caches of the browser check, and the
  preview as a download. Put a new check in the `Makefile`, so that it runs on a laptop too.
- `.dockerignore` is an allowlist and the `Dockerfile` copies paths by name, so a new top-level file or folder that
  the build needs has to be added to both. The generator is the exception: it comes from the pinned image.
- The GitHub Actions are pinned by commit, the `edu-cms` image by digest, and Playwright and pytest, in `tests/ui/`,
  by exact version in `pyproject.toml` and `uv.lock`. Keep them pinned: each week, Dependabot proposes updates of the actions in one pull request,
  a new release of `edu-cms` in another, and a new Playwright in a third.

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