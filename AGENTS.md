# Instructions for AI coding agents

This file is for AI coding agents. It is at the root of the repository because that is where coding agents look for it.
People: start at [README.md](README.md); you do not need this file.

This repository is the source of <https://rust-edu.org/>: Markdown content rendered by a custom static site generator
written in Rust using only the standard library. The generator, `edu`, lives in its own repository,
[rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms), with its own `AGENTS.md`; this one pins a commit of
it in `generator.rev`. Make generator changes there, not here.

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
- `layouts/`: HTML templates (`layout.html` outer wrapper + `home.html`, `page.html`, `section.html`, `news.html`,
  `404.html`). `layout.html` holds the theme toggle's two inline scripts, the site's only JS.
- `static/`: `style.css` (plain CSS with light/dark token blocks), images (`static/images/`), `favicon.svg`, `CNAME`.
- `site.yaml`: `base_url`, `title`, `description`, and `menu`, `hero` and `footer` link lists.
- `urls.yaml`: `keep` (preserved public paths checked by `edu check`) and `redirects` (`from` / `to` pairs).
- `generator.rev`: the full commit, already on `main` of rust-edu-cms, of the generator release that every website
  check, build and preview uses, native or in Docker, including the Pages deploy.
- `Dockerfile`, `compose.yaml`, `rust-toolchain.toml`: the Docker build of the site and its preview, which compile the
  pinned generator, and the Rust they use.
- `scripts/`: the pin resolver, its lockfile guard and the Rust cooldown; `tests/`: their tests, the feed ID check and
  the Pages trigger test.
- `docs/`: Human guides (`new-post.md`, `editing.md`), `docs/ai/` (AI policy and
  [docs/ai/new-post.md](docs/ai/new-post.md)), and `docs/design/` (historical plans and research notes).
- `public/`, `site/`, `preview/`, `.cache/`: Build outputs and the fetched generator pin, ignored by git. **Never
  edit them.**

## Commands and workflow

- `make check` from the repository root runs the guards, the pinned website check and the tests of the pin
  resolver, the Pages trigger and the Rust cooldown. **Must pass before a change is done.**
- `make guards` validates the format of `generator.rev` and, as far as the cache shows, that its commit is on `main`
  of rust-edu-cms (before the first fetch it prints a note and passes; `make guard-merged`, which `make ci-site` and
  the Pages deploy run, fetches that `main` and fails unless the commit is on it). It also verifies that `Dockerfile`
  has `FROM check AS live`, and that `Dockerfile` and `rust-toolchain.toml` pin the same Rust version. The resolver
  checks that the pinned `Cargo.lock` lists only the crates of `scripts/check-generator-lock.sh`, none from elsewhere.
- CI runs on every PR: the Rust cooldown, the Pages trigger test, `make ci-site` (guards, `make guard-merged`, pin
  tests, then the pinned website check in Docker with a reproducibility diff of two builds) and `make preview` (the
  draft artifact). The required `generator` job passes only if that check passed. `make ci` runs it all locally.
- `make check-site`, `make build` and `make serve`, and in Docker `make preview`, `make site` and `make serve-docker`,
  use the generator selected by `generator.rev`. The resolver fetches it from rust-edu-cms into `.cache/generator/`
  the first time (`GENERATOR_REPO` overrides the URL), then works offline. `make resolve-generator` prints its
  extracted workspace path. `make check-candidate CANDIDATE=DIR` and `make serve-candidate CANDIDATE=DIR` use a
  checkout of rust-edu-cms instead.
- `make serve`, `make serve-candidate` and `make serve-docker` include drafts at `http://127.0.0.1:1111` until
  stopped. Start them in the background.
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

## Generator (rust-edu-cms)

- The generator's code, tests, docs and releases live in
  [rust-edu/rust-edu-cms](https://github.com/rust-edu/rust-edu-cms), whose `AGENTS.md` holds its rules (standard
  library only, no `unsafe`, no panics on input, strict parsers, enums over strings, golden tests). Do not add Rust
  code to this repository.
- To adopt a release, change `generator.rev` to the full commit of its `v*` tag, which must be on `main` of
  rust-edu-cms, in a pull request of its own, and compare its `site-preview`. A release that adds a crate also adds
  it to `crates` in `scripts/check-generator-lock.sh`. Content that needs a new generator feature lands with or after
  that pin.
- To try an unreleased generator change against this site, run `make check-candidate CANDIDATE=DIR` or
  `make serve-candidate CANDIDATE=DIR` with a checkout of rust-edu-cms. The `edu` CLI reads the site in its working
  directory.

## Build and deploy

- Pages publishes on website and build changes to `main`, including a change of `generator.rev`. Documentation-only
  pushes skip deployment. Manual runs use the Pages base URL. Exercise the push filters with `make test-pages-trigger`.

- Keep `FROM check AS live` in `Dockerfile`.
- Update `rust-toolchain.toml` and the `FROM rust:<version>-...` tag + digest in `Dockerfile` together.
- Add new checks as targets in `Makefile`, not inline in `.github/workflows/ci.yml`, so they run locally too.
- Add any new top-level file or folder needed by the Docker build to both `.dockerignore` and `Dockerfile`. Docker
  gets the generator only as the `generator` build context that the Makefile passes.
- Keep GitHub Actions pinned by commit SHA and Docker images pinned by digest.
