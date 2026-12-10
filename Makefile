# One command for each job; README.md lists them.
# `make` alone runs `check`, since `serve` runs until it is stopped.
.PHONY: check check-site build serve guards guard-pin guard-release guard-live
.PHONY: ci ci-site ci-ui preview site test-pin test-release
.PHONY: test-ui screenshots serve-ui

# The generator, edu-cms, runs from the image of a rust-edu-cms release that the Dockerfile pins,
# the one that builds the live site: Docker runs it on Linux and on macOS alike. To run another
# edu-cms instead, such as a release binary or a build of a rust-edu-cms checkout, name it:
#   make check-site EDU_CMS=../rust-edu-cms/target/debug/edu-cms
EDU_CMS ?=
# The feed check runs edu-cms from a copy of the site, so a relative path becomes absolute.
EDU_CMS_RUN = $(if $(findstring /,$(EDU_CMS)),$(abspath $(EDU_CMS)),$(EDU_CMS))
# The pinned image, read from the Dockerfile, whose line `make guards` checks.
EDU_CMS_IMAGE = $(shell sed -n 's/^FROM \(ghcr\.io\/rust-edu\/edu-cms:[^ ]*\) AS edu-cms$$/\1/p' Dockerfile)
# edu-cms in that image, on this folder, which it sees as /site, writing files as you, offline.
DOCKER_EDU_CMS = docker run --rm --network none --user "$$(id -u):$$(id -g)" -v "$(CURDIR):/site" $(EDU_CMS_IMAGE)
# BASE_URL counts only when it is given on the command line, as in `make build BASE_URL=…`, so a
# shell variable of that common name cannot change the links of a build.
BASE_URL_GIVEN = $(filter command line,$(origin BASE_URL))
# The same for the settings of a release, which only the release workflow gives to `make site`:
# RELEASE_VERSION, RELEASE_COMMIT, RELEASE_DATE and RELEASE_REPOSITORY.
RELEASE_ARGS = $(foreach name,RELEASE_VERSION RELEASE_COMMIT RELEASE_DATE RELEASE_REPOSITORY,\
  $(if $(filter command line,$(origin $(name))),--build-arg $(name)="$$$(name)"))

check: guards check-site test-pin test-release test-ui ## Check the pin, the website with the pinned edu-cms, the scripts, and the pages in a browser

check-site: ## Check the website, its fork feed URLs, a release's footer and, in Docker, two builds that must be the same
ifeq ($(EDU_CMS),)
	docker build --target check --output type=cacheonly .
else
	$(EDU_CMS_RUN) check
	sh tests/check-feed-ids.sh $(EDU_CMS_RUN)
	sh tests/check-release-footer.sh $(EDU_CMS_RUN)
endif

build: ## Build the live site into public/ with the pinned edu-cms
	$(if $(EDU_CMS),$(EDU_CMS_RUN),$(DOCKER_EDU_CMS)) build \
	  $(if $(BASE_URL_GIVEN),$${BASE_URL:+--base-url "$$BASE_URL"})

serve: ## Preview the website and its drafts at http://127.0.0.1:1111 with the pinned edu-cms
ifeq ($(EDU_CMS),)
	docker compose up --build
else
	$(EDU_CMS_RUN) serve --drafts
endif

guards: guard-pin guard-live ## Check the pin of edu-cms and the live stage, offline

guard-pin:
	@sh scripts/check-edu-cms-pin.sh

# The image is the one that its release of rust-edu-cms published; this fetches the release.
guard-release:
	@sh scripts/check-edu-cms-pin.sh --release

# The live site is built on the checks. The line must be exactly this one.
guard-live:
	@if ! grep -qx 'FROM check AS live' Dockerfile; then \
	  line=$$(grep -n ' AS live' Dockerfile | head -n 1 | cut -d: -f1); \
	  echo "Dockerfile:$${line:-1}:1: error: the live stage is not FROM check; that stage is what stops a bad push to main from publishing (see README.md)" >&2; \
	  exit 1; \
	fi

test-pin: ## Exercise the pin check against fixtures, offline
	sh tests/check-edu-cms-pin.sh

test-release: ## Exercise the release scripts against a Git repository of test tags, offline
	sh tests/check-release.sh

# CI runs `ci`. The images of the checks are not kept: no command uses them, and their layers stay
# in the cache.
ci: ci-site ci-ui ## Run every check of CI

ci-site: guards guard-release test-pin test-release ## CI's site check: the guards, the release of the pin, the scripts, then the website in Docker
	docker build --target check --output type=cacheonly .

# A Linux runner lacks some of the system libraries of Chromium: `--with-deps` installs them, with sudo
# and apt, and does nothing on macOS. The checks run headless, so CI needs only Chromium's headless
# shell, not the full browser that `playwright show-trace` and `--headed` open; the stamp then marks
# the install as done, so that `test-ui` does not fetch the full browser too.
ci-ui: ## CI's browser check: Chromium's headless shell and its system libraries, then `make test-ui` (needs uv and Docker)
	cd tests/ui && uv sync --locked && uv run --locked playwright install --with-deps --only-shell chromium
	touch tests/ui/.venv/.installed
	$(MAKE) test-ui

preview: ## Build the site with its drafts into preview/, as CI does for each pull request
	docker build --target preview -o preview .

site: ## Build the live site into site/, as the release workflow does for GitHub Pages
	docker build --target site \
	  $(if $(BASE_URL_GIVEN),$${BASE_URL:+--build-arg BASE_URL="$$BASE_URL"}) $(RELEASE_ARGS) -o site .

# The checks of tests/ui in Chromium, with Playwright for Python, part of `check`, and of CI through
# `ci-ui`. They need uv. They start a preview of their own, `serve-ui`, at UI_PORT, and stop it when
# they are done, so a `make serve` at 1111 goes on as it is; a server that already answers at UI_PORT
# is used as is. The first run, and the first after the lock file changes, installs the packages of
# uv.lock and Playwright's Chromium.
UI_PORT ?= 1112

tests/ui/.venv/.installed: tests/ui/pyproject.toml tests/ui/uv.lock
	cd tests/ui && uv sync --locked && uv run --locked playwright install chromium
	touch $@

test-ui: tests/ui/.venv/.installed ## Check contrast at rest and under the pointer, the theme button and the layout in Chromium with Playwright (needs uv)
	cd tests/ui && UI_PORT=$(UI_PORT) uv run --locked pytest

# The label names the folder, as in `make screenshots SHOTS_LABEL=before`; it is `current` by default.
screenshots: tests/ui/.venv/.installed ## Save screenshots of the key pages into tests/ui/screenshots/SHOTS_LABEL/ (needs uv)
	cd tests/ui && UI_PORT=$(UI_PORT) uv run --locked pytest -m screenshots

# The preview that the checks of tests/ui start: the site and its drafts at UI_PORT, from the pinned
# image, or from EDU_CMS when it is given. `docker run --init` passes the checks' stop to edu-cms,
# and `--rm` takes the container away.
serve-ui:
ifeq ($(EDU_CMS),)
	docker run --rm --init -p 127.0.0.1:$(UI_PORT):1111 -v "$(CURDIR):/site:ro" $(EDU_CMS_IMAGE) \
	  serve --drafts --bind 0.0.0.0:1111
else
	$(EDU_CMS_RUN) serve --drafts --bind 127.0.0.1:$(UI_PORT)
endif
