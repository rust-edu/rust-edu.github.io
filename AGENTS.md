# Instructions for AI coding agents

This file is for AI coding agents. It is at the root of the repository because that is where coding agents look for it.
People: start at [README.md](README.md); you do not need this file.

This repository is the source of <https://rust-edu.org/>: Markdown content rendered by a custom static site generator
written in Rust using only the standard library.

- **Self-contained agent docs:** This file (plus [docs/ai/new-post.md](docs/ai/new-post.md) when drafting a news post)
  gives agents the repository map, commands and exact parser/code rules in machine-oriented form so you do not need to
  read the human tutorials first.
- **Shared instructions.** Codex reads this file directly. `.claude/CLAUDE.md` and `.gemini/settings.json` point
  their tools here too. Put repository-wide agent instructions in this file. Rules for everyone belong in the human
  docs ([README.md](README.md), [docs/editing.md](docs/editing.md),
  [generator guide](generator/docs/generator.md)) first. If this file and the human docs or code ever disagree,
  the human docs and code win.
- **Design history is not instructions:** The [design index](docs/design/README.md) lists the historical plans and research notes. Do not execute any
  plan unless explicitly asked, and treat the code and current docs as right wherever a historical note disagrees.

## Repository layout

- `content/`: Markdown pages (`_index.md` for `/` and section indexes, `<slug>.md` for pages) and co-located static
  assets (PDFs, LaTeX).
- `layouts/`: HTML templates (`layout.html` outer wrapper + `home.html`, `page.html`, `section.html`, `news.html`,
  `404.html`). `layout.html` holds the theme toggle's two inline scripts, the site's only JS.
- `static/`: `style.css` (plain CSS with light/dark token blocks), images (`static/images/`), `favicon.svg`, `CNAME`.
- `site.yaml`: `base_url`, `title`, `description`, and `menu`, `hero` and `footer` link lists.
- `urls.yaml`: `keep` (preserved public paths checked by `edu check`) and `redirects` (`from` / `to` pairs).
- `generator.rev`: the full commit, already on `main`, of the generator release that every website check, build and
  preview uses, native or in Docker, including the Pages deploy.
- [`generator/`](generator/README.md): Cargo workspace with four `std`-only crates under `generator/crates/`:
  `yaml` (`edu-yaml`), `markdown` (`edu-markdown`), `template` (`edu-template`) and `site` (`edu-site`, binary
  `edu` with `check`, `build`, `serve`). Its README, `AGENTS.md`, `SECURITY.md`, `Makefile`, `scripts/` and
  `.github/` serve the standalone repository [rust-edu/edu](https://github.com/rust-edu/edu) that a release is
  exported to; GitHub ignores that `.github/` here.
- `generator/docs/`: The generator guide, design plans and supporting research.
- `docs/`: Human guides (`new-post.md`, `editing.md`), `docs/ai/` (AI policy and
  [docs/ai/new-post.md](docs/ai/new-post.md)), and `docs/design/` (historical plans and research notes).
- `public/`, `site/`, `preview/`, `.cache/`: Build outputs and the extracted generator pin, ignored by git. **Never
  edit them.**

## Commands and workflow

- `make check` from the repository root runs the guards, pin resolver and CI routing tests, pinned website checks
  and candidate generator checks. **Must pass before a change is done.**
- `make guards` validates the format of `generator.rev` and, as far as the clone's history shows, that its commit is
  on `origin/main` or `upstream/main` (in a shallow clone it prints a note and passes; `make guard-merged`, which
  `make ci-site` and the Pages deploy run with full history, fails there). It also verifies that `generator/Cargo.lock`
  lists exactly our four crates with no external `source`, `Dockerfile` has `FROM check AS live`, and `Dockerfile`
  and `rust-toolchain.toml` pin the same Rust version.
- CI routes each PR by its changed files (`scripts/classify-changes.sh`, both sides of renames, deleted paths
  included). Website inputs, `generator.rev` and docs run `make ci-site` (guards, `make guard-merged`, pin tests,
  then the pinned website check in Docker with a reproducibility diff of two builds) and `make preview` (the draft
  artifact). `generator/` runs `make ci-generator` (guards, pin resolver and export tests, then in Docker the same website
  check with the working-tree generator, `fmt`, `clippy` and tests). Shared tooling and unknown paths run both.
  The required `generator` job passes only if every needed check passed. `make ci` runs everything, including
  `make test-ci-routing`. Give any new top-level path a group in `scripts/classify-changes.sh`.
- `make check-site`, `make build` and `make serve`, and in Docker `make preview`, `make site` and `make serve-docker`,
  use the generator selected by `generator.rev`. Git fetches it from `origin` only if the commit is missing locally.
  `make resolve-generator` prints its extracted workspace path.
- `make serve`, `make serve-candidate` and `make serve-docker` include drafts at `http://127.0.0.1:1111` until
  stopped. Start them in the background.
- `make export-generator TAG=generator-vX.Y.Z DEST=…` exports a tagged release into a new one-commit repository, and
  `make verify-generator-release URL=… TAG=vX.Y.Z` installs and uses it as a new user would
  ([README](README.md#export-a-release-to-rust-eduedu)). Maintainers run them; never push to `rust-edu/edu` or create
  tags unless asked. `make test-generator-release` runs both on the working tree; it builds the workspace three
  times, so `make check` leaves it out. Run it after changing `scripts/verify-generator-release.sh`.
- **Fix causes, never weaken checks:** `edu check` and `make guards` report `file:line:col: error: …` with hints. Fix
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
- **Allowed frontmatter keys** (any other key fails `edu check`):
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

## Generator (`generator/`)

- From the website root, use `make check-generator` to check the working-tree workspace and website together,
  and `make serve-candidate` to preview generator edits. The `edu` CLI reads the site in its working directory.
- **Standard library only.** Do not add any external or extra workspace crate (`generator/Cargo.lock` lists only `edu-markdown`,
  `edu-site`, `edu-template`, `edu-yaml`).
- **No `unsafe`** (`unsafe_code = "forbid"`).
- **No panics on input.** Return `Result` errors; never call `unwrap`, `expect` or `panic!` outside tests.
- **Strict parsers.** Reject anything outside the supported YAML, Markdown or template subset with `file:line:col` and
  a hint; never skip or guess at unknown syntax.
- **Enums over strings.** Model closed sets as enums and match every variant exhaustively. Do not match on marker
  strings or re-scan already parsed bytes, and give error kinds dedicated enum variants rather than `&'static str`
  tags. Use `_` wildcard arms only when matching open input text being parsed.
- **Stable Markdown output.** Update `generator/crates/markdown/tests/golden/` only when rendered HTML is intentionally changed.
- **Tests with each change**, in the crate's `tests/` folder and `generator/crates/site/tests/sites/` fixture sites.
- **Standalone-ready.** [`generator/AGENTS.md`](generator/AGENTS.md) repeats these rules for the standalone
  repository; change both together. Relative and `/…` links in `generator/` Markdown must name a file or folder inside
  `generator/`, in the same case; link to website files with `https://` addresses. A release also sets the install
  commands of `generator/README.md` to its version. `make test-generator-export` checks both.

## Build and deploy

- Pages publishes on website and build changes to `main`. Generator-only and documentation-only pushes skip deployment.
  Manual runs use the Pages base URL. Exercise the push filters with `make test-ci-routing`.

- Keep `FROM check AS live` in `Dockerfile`.
- Update `rust-toolchain.toml` and the `FROM rust:<version>-...` tag + digest in `Dockerfile` together.
- Add new checks as targets in `Makefile`, not inline in `.github/workflows/ci.yml`, so they run locally too.
- Add any new top-level file or folder needed by the Docker build to both `.dockerignore` and `Dockerfile`. Never
  add `generator/` there: Docker gets the generator only as the `generator` build context that the Makefile passes.
- Keep GitHub Actions pinned by commit SHA and Docker images pinned by digest.
