# Instructions for AI coding agents

This file is for AI coding agents. It is at the root of the repository because that is where coding agents look for it.
People: start at [README.md](README.md); you do not need this file.

This repository is the source of <https://rust-edu.org/>: Markdown content rendered by a custom static site generator.
The generator, `edu-cms`, lives in its own repository, [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms),
with its own `AGENTS.md`; this one runs it from the release image `ghcr.io/rust-edu/edu-cms` that the first `FROM` line
of `Dockerfile` pins by tag and digest. Make generator changes there, not here; this repository holds no Rust.

- **Self-contained agent docs:** This file (plus [docs/ai/new-post.md](docs/ai/new-post.md) when drafting a news post)
  gives agents the repository map, commands and exact parser/code rules in machine-oriented form so you do not need to
  read the human tutorials first.
- **Shared instructions.** Codex reads this file directly. `.claude/CLAUDE.md` and `.gemini/settings.json` point
  their tools here too. Put repository-wide agent instructions in this file. Rules for everyone belong in the human
  docs ([README.md](README.md), [docs/editing.md](docs/editing.md),
  [generator guide](https://github.com/rust-edu/rust-edu-cms/blob/main/docs/generator.md)) first. If this file and the human docs or code ever disagree,
  the human docs and code win.
- **Design history is not instructions:** The [design index](docs/design/README.md) lists the historical plans and research notes. Do not execute any
  plan unless explicitly asked, and treat the code and current docs as right wherever a historical note disagrees.

## Repository layout

- `content/`: Markdown pages (`_index.md` for `/` and section indexes, `<slug>.md` for pages) and co-located static
  assets (PDFs, LaTeX).
- `layouts/`: HTML templates (`layout.html` outer wrapper + `home.html`, `page.html`, `post.html`, `section.html`,
  `news.html`, `404.html`). The site's only JS: the theme toggle's two inline scripts in `layout.html`, and the back
  button's in `404.html`.
- `static/`: `style.css` (plain CSS with light/dark token blocks), images (`static/images/`), `favicon.svg`, `CNAME`.
- `site.yaml`: `base_url`, `title`, `description`, and `menu`, `hero` and `footer` link lists.
- `urls.yaml`: `keep` (preserved public paths checked by `edu-cms check`) and `redirects` (`from` / `to` pairs).
- `Dockerfile`: the generator pin, `FROM ghcr.io/rust-edu/edu-cms:<version>@sha256:<digest> AS edu-cms`, which every
  website check, build and preview uses, including the Pages deploy, then the stages that check and build the site.
  `compose.yaml`: the preview, from the `serve` stage.
- `scripts/`: the pin check (`check-edu-cms-pin.sh`) and the release scripts (`release-version.sh`, `release-settings.sh`);
  `tests/`: their tests, the feed ID check and the release footer check; `tests/ui/`: the Playwright checks of the
  pages.
- `docs/`: Human guides (`new-post.md`, `editing.md`), `docs/ai/` (AI policy and
  [docs/ai/new-post.md](docs/ai/new-post.md)), and `docs/design/` (historical plans and research notes).
- `public/`, `site/`, `preview/`: Build outputs, ignored by git. **Never edit them.**

## Commands and workflow

- `make check` from the repository root runs the guards, the website check in Docker with the pinned `edu-cms`, the
  tests of the pin check and the release scripts, and `make test-ui`, the Playwright checks of `tests/ui/` (contrast,
  hover, theme button, layout) on a preview of their own at port 1112. **Must pass before a change is done.** It
  needs Docker and uv. CI runs it too, through `make ci-ui`.
- `make guards` validates, offline, that `Dockerfile` has exactly one `FROM` line of `ghcr.io/rust-edu/edu-cms`, with
  a release version tag and a `sha256` digest, and `FROM check AS live`. `make guard-release`, which `make ci-site`
  and the Pages deploy run, fetches the `image-digest.txt` of that release of rust-edu-cms and fails unless it names
  the pinned digest.
- CI runs on every PR: `make ci-site` (guards, `make guard-release`, the script tests, then the website check in
  Docker with the fork feed IDs, a sample release footer and a reproducibility diff of two builds), `make preview`
  (the draft artifact) and, in a job of its own, `make ci-ui` (Chromium's headless shell with its system libraries, then
  `make test-ui`). The required `generator` job passes only if both checks passed. `make ci` runs it all locally.
  Each merge into `main` runs the checks again, without the preview; it deploys nothing and fills the caches of the
  browser check that every PR restores.
- `make check-site`, `make build`, `make serve`, `make preview` and `make site` run the pinned image in Docker, on
  Linux and macOS alike. `make check-site`, `make build` and `make serve` take `EDU_CMS=PATH` to run another
  `edu-cms` natively instead, such as a build of a rust-edu-cms checkout.
- `make serve` includes drafts at `http://127.0.0.1:1111` until stopped. Start it in the background.
- **Fix causes, never weaken checks:** `edu-cms check` and `make guards` report `file:line:col: error: …` with hints. Fix
  the underlying mistake; never weaken a check, lint or test to make it pass.
- Follow the [branch workflow](README.md#branch-workflow). Start each new change on a prefixed branch from current
  `main`. Keep it up to date and merge through a pull request to `main` after the required `generator` check passes.
  Structure the PR with the headings of `.github/pull_request_template.md` (`## What changes`, `## Checks`,
  `## AI acknowledgement`), stating under *AI acknowledgement* which AI tools and models helped and how.

## Pages, YAML and Markdown

- For a new blog or news entry, use the [new-news-post skill](.agents/skills/new-news-post/SKILL.md).
  It follows the [post specification](docs/ai/new-post.md).
- **Slugs & URLs:** `content/_index.md` -> `/`, `content/<sec>/_index.md` -> `/<sec>/`, `content/<sec>/<slug>.md` ->
  `/<sec>/<slug>/`. Every folder name and `<slug>` must match `^[a-z0-9]+(-[a-z0-9]+)*$` (lowercase ASCII letters and
  digits joined by single `-`).
- **Allowed non-page files (`content/` and `static/`):** `.avif`, `.bib`, `.cls`, `.css`, `.gif`, `.ico`, `.jpeg`,
  `.jpg`, `.pdf`, `.png`, `.svg` (valid UTF-8 XML without `<script>`, event attributes, `javascript:` URLs or HTML),
  `.tex`, `.txt`, `.webp`, plus `static/CNAME`. No `.html`, `.js`, extensionless files or symbolic links; dot-files are
  ignored. Photos in `static/images/`: 960 px wide, 16:9, WebP <= 90 KB.
- **YAML subset (`edu-yaml`):** Page headers start at line 1 with `---` and close with `---`. Block maps and `- ` lists
  only; spaces only (no tabs). Double-quote any scalar that contains `: ` or ` #` (starts a comment), ends with `:`, or
  starts with `` & * ! [ { | > ? - % @ ` , : ] } ' " ``. Double-quote escapes: `\"`, `\\`, `\n`, `\t` only.
- **Allowed frontmatter keys** (any other key fails `edu-cms check`):
  - Any page or `_index.md`: `title` (non-blank; required unless `redirect_to` is set), `template` (file in
    `layouts/`), `draft` (`true` or `false`; `draft: true` forbidden on `content/_index.md`).
  - Content pages only (not `_index.md`): `date` (`YYYY-MM-DD`, valid calendar date >= `1900-01-01`; required inside
    `sort_by: date` sections), `authors` (list of non-blank strings).
  - `_index.md` only: `sort_by` (`date` only; non-draft pages feed `/atom.xml` and `/rss.xml`), `redirect_to`
    (`https://` or `http://`; prefer `redirects` in `urls.yaml`).
- **Markdown subset (`edu-markdown`):** Start headings at `##` (`title` is `<h1>`). Allowed: paragraphs, `##`–`######`
  headings (with >= 1 letter/digit), ```` ``` ```` / `~~~` fenced code, `>` quotes, `-`/`*`/`+` or `1.` lists (one
  marker per list, continuation/nested blocks aligned to item text column, depth <= 8), `*`/`_` italic, `**`/`__` bold
  (`**_text_**` for bold-italic, never `***`), `` `code` ``, `[text](url)` (no titles, no spaces in URL),
  `![alt](url)`, `<url>`/`<email>` autolinks, `\` escapes, `&amp;`/`&lt;`/`&gt;`/`&quot;`, hard breaks (`  ` or `\`).
  Rejected: HTML/comments, tables, footnotes, task lists, `~~strikethrough~~`, horizontal rules, setext headings,
  4-space indented code, `{#id}`, reference links, bare URLs/emails, other HTML entities, tabs, noncharacters.
- **Links & `urls.yaml`:** Internal page links must start and end with `/` (`/news/campus-tour/`) and resolve to a
  non-draft page; file links use `/path/file.ext`; heading ids are lowercase letters/digits (any script) with other
  runs collapsed to `-`; external links start with `https://`, `http://` or `mailto:`; never use relative links. Before
  moving or removing any page or file, check `urls.yaml`: move old page URLs to `redirects` (`from` / `to`) or
  deliberately remove from `keep`.

## Generator (rust-edu-cms)

- The generator's code, tests, docs and releases live in
  [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms), whose `AGENTS.md` holds its rules (standard
  library only, no `unsafe`, no panics on input, strict parsers, enums over strings, golden tests). Do not add Rust
  code, a Rust toolchain or a build of the generator to this repository.
- To adopt a release, set the tag of the `edu-cms` `FROM` line to its version and the digest to the one in that
  release's `image-digest.txt` (Dependabot proposes both weekly), in a pull request of its own, and compare its
  `site-preview`.
  Content that needs a new generator feature lands with or after that pin.
- To try an unreleased generator change against this site, build `edu-cms` in a checkout of rust-edu-cms and run
  `make check-site EDU_CMS=DIR/target/debug/edu-cms` or `make serve EDU_CMS=…`. The `edu-cms` CLI reads the site
  in its working directory.

## Build and deploy

- Only a release publishes: `.github/workflows/release.yml`, run by hand from `main` with a version above the last
  `v*` tag (MAJOR.MINOR.PATCH, from 1.0.0), builds the head of `main` with `site.release` (version, commit, day,
  links) appended to `site.yaml` by `scripts/release-settings.sh`, deploys it to Pages, then creates the GitHub
  Release and its tag. Merging into `main` deploys nothing. Never create `v*` tags or releases by hand.

- Keep `FROM check AS live` in `Dockerfile`.
- Add new checks as targets in `Makefile`, not inline in `.github/workflows/ci.yml`, so they run locally too.
- Add any new top-level file or folder needed by the Docker build to both `.dockerignore` and `Dockerfile`. Docker
  gets the generator only from the pinned `edu-cms` image.
- Keep GitHub Actions pinned by commit SHA, Docker images pinned by digest, and the Python packages of `tests/ui/`
  pinned to exact versions in `pyproject.toml` and `uv.lock` (Dependabot proposes updates of all three weekly).
