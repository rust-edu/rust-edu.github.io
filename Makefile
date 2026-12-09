# One command for each job; README.md lists them.
# `make` alone runs `check`, since `serve` runs until it is stopped.
.PHONY: check check-site check-candidate test-generator-pin test-compose-pin test-pages-trigger guards guard-rev guard-merged guard-live guard-rust
.PHONY: resolve-generator build serve serve-candidate serve-docker ci ci-site preview site
.PHONY: guard-rust-cooldown test-rust-cooldown

# The generator lives in rust-edu/rust-edu-cms; generator.rev pins the commit of it that builds the
# site, which scripts/resolve-generator.sh fetches into .cache/generator/<commit>/. Use absolute
# paths because the feed check runs edu from a temporary site. Each workspace builds into its own
# target/, even when CARGO_TARGET_DIR names a shared one, so that two releases never replace each
# other's binary.
CARGO_RUN = cargo run --locked --offline -p edu-site --manifest-path
RESOLVE_PIN = workspace=$$(sh scripts/resolve-generator.sh)
PINNED_EDU = $(CARGO_RUN) "$$workspace/Cargo.toml" --target-dir "$$workspace/target" --
# A checkout of rust-edu-cms with changes of your own, for `make check-candidate CANDIDATE=../rust-edu-cms`.
CANDIDATE ?=
CANDIDATE_DIR = $(abspath $(CANDIDATE))
CANDIDATE_EDU = $(CARGO_RUN) "$(CANDIDATE_DIR)/Cargo.toml" --target-dir "$(CANDIDATE_DIR)/target" --
NEED_CANDIDATE = @test -n "$(CANDIDATE)" && test -f "$(CANDIDATE_DIR)/Cargo.toml" || { \
    echo 'error: give CANDIDATE=DIR, a checkout of https://github.com/rust-edu/rust-edu-cms, such as CANDIDATE=../rust-edu-cms' >&2; exit 1; }
# BASE_URL counts only when it is given on the command line, as in `make build BASE_URL=…`, so a
# shell variable of that common name cannot change the links of a build.
BASE_URL_GIVEN = $(filter command line,$(origin BASE_URL))
# Docker builds take the generator workspace as a build context; see the Dockerfile.
PINNED_CONTEXT = --build-context generator="$$workspace"

check: guards check-site test-generator-pin test-pages-trigger test-rust-cooldown ## Check the website with its pinned generator, and the scripts that select it

check-site: ## Check the website and its fork feed URLs with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) check && sh tests/check-feed-ids.sh $(PINNED_EDU)

check-candidate: ## Check the website and its fork feed URLs with the generator in CANDIDATE
	$(NEED_CANDIDATE)
	$(CANDIDATE_EDU) check
	sh tests/check-feed-ids.sh $(CANDIDATE_EDU)

test-generator-pin: ## Exercise pin resolution against a fixture generator repository
	sh tests/check-generator-pin.sh

test-compose-pin: ## Verify that a cached preview image still requires the pin to start
	sh tests/check-compose-pin.sh

test-pages-trigger: ## Exercise the paths whose pushes to main publish the site
	ruby tests/check-pages-trigger.rb

test-rust-cooldown: ## Exercise the cooldown without contacting either registry
	ruby tests/check-rust-cooldown.rb

guard-rust-cooldown: ## Check the age of Rust pins changed since the PR base (locally, origin/main)
	ruby scripts/check-rust-cooldown.rb

guards: guard-rev guard-live guard-rust ## Check the pin, the live stage and the toolchain

# The pin's format, and that its release is on main of rust-edu-cms as far as the cache shows,
# offline; guard-merged fetches that main.
guard-rev:
	@sh scripts/resolve-generator.sh --check

guard-merged:
	@sh scripts/resolve-generator.sh --check-merged

resolve-generator: ## Print the absolute path to the pinned workspace
	@sh scripts/resolve-generator.sh

# The live site is built on the checks. The line must be exactly this one.
guard-live:
	@if ! grep -qx 'FROM check AS live' Dockerfile; then \
	  line=$$(grep -n ' AS live' Dockerfile | head -n 1 | cut -d: -f1); \
	  echo "Dockerfile:$${line:-1}:1: error: the live stage is not FROM check; that stage is what stops a bad push to main from publishing (see README.md)" >&2; \
	  exit 1; \
	fi

# The Dockerfile and rust-toolchain.toml name the same Rust.
guard-rust:
	@image=$$(sed -n 's/^FROM rust:\([0-9.]*\)-.*/\1/p' Dockerfile); \
	channel=$$(sed -n 's/^channel = "\([0-9.]*\)"$$/\1/p' rust-toolchain.toml); \
	echo "Dockerfile: rust:$$image; rust-toolchain.toml: $$channel"; \
	if [ -z "$$image" ] || [ "$$image" != "$$channel" ]; then \
	  line=$$(grep -n '^FROM rust:' Dockerfile | head -n 1 | cut -d: -f1); \
	  echo "Dockerfile:$${line:-1}:1: error: the FROM tag names Rust $${image:-?} and rust-toolchain.toml names $${channel:-?}; bump both together" >&2; \
	  exit 1; \
	fi

# CI runs `ci-site`; `ci` adds the Pages trigger test. The images of the checks are not kept: no
# command uses them, and their layers stay in the cache.
ci: test-pages-trigger ci-site ## Run every check of CI: the Pages trigger test, then the site check in Docker

ci-site: guards guard-merged resolve-generator test-generator-pin test-compose-pin ## CI's site check: the guards and pin tests, then the website with the pinned generator in Docker
	$(RESOLVE_PIN) && docker build --target check $(PINNED_CONTEXT) --output type=cacheonly .

preview: ## Build the site with its drafts into preview/ with the pinned generator, as CI does for each pull request
	$(RESOLVE_PIN) && docker build --target preview $(PINNED_CONTEXT) -o preview .

site: ## Build the live site into site/ with the pinned generator, as deploy.yml does for GitHub Pages
	$(RESOLVE_PIN) && docker build --target site $(PINNED_CONTEXT) \
	  $(if $(BASE_URL_GIVEN),$${BASE_URL:+--build-arg BASE_URL="$$BASE_URL"}) -o site .

build: ## Build the live site into public/ with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) build $(if $(BASE_URL_GIVEN),$${BASE_URL:+--base-url "$$BASE_URL"})

serve: ## Preview the website with its pinned generator and drafts
	@$(RESOLVE_PIN) && $(PINNED_EDU) serve --drafts

serve-candidate: ## Preview the website and drafts with the generator in CANDIDATE
	$(NEED_CANDIDATE)
	$(CANDIDATE_EDU) serve --drafts

serve-docker: ## Preview the website and drafts in Docker Compose with the pinned generator
	@$(RESOLVE_PIN) && GENERATOR_CONTEXT="$$workspace" docker compose up --build
