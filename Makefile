# One command for each job; README.md lists them.
# `make` alone runs `check`, since `serve` runs until it is stopped.
.PHONY: check check-site check-generator test-generator-pin test-compose-pin test-ci-routing guards guard-lock guard-rev guard-merged guard-live guard-rust
.PHONY: resolve-generator build serve serve-candidate serve-docker ci ci-site ci-generator preview site

.PHONY: guard-rust-cooldown test-rust-cooldown
.PHONY: test-generator-export test-generator-release export-generator verify-generator-release

MANIFEST := generator/Cargo.toml
# Use absolute paths because the feed check runs edu from a temporary site. Each workspace builds
# into its own target/, even when CARGO_TARGET_DIR names a shared one, so that the pinned and the
# working edu never replace each other's binary.
CARGO_RUN = cargo run --locked --offline -p edu-site --manifest-path
CANDIDATE_TARGET = --target-dir "$(CURDIR)/generator/target"
CANDIDATE_EDU = $(CARGO_RUN) "$(CURDIR)/$(MANIFEST)" $(CANDIDATE_TARGET) --
RESOLVE_PIN = workspace=$$(sh scripts/resolve-generator.sh)
PINNED_EDU = $(CARGO_RUN) "$$workspace/Cargo.toml" --target-dir "$$workspace/target" --
# BASE_URL counts only when it is given on the command line, as in `make build BASE_URL=…`, so a
# shell variable of that common name cannot change the links of a build.
BASE_URL_GIVEN = $(filter command line,$(origin BASE_URL))
# Docker builds take the generator workspace as a build context; see the Dockerfile.
PINNED_CONTEXT = --build-context generator="$$workspace"
CANDIDATE_CONTEXT = --build-context generator=generator

check: guards check-site check-generator test-generator-pin test-generator-export test-ci-routing test-rust-cooldown ## Check both the pinned website and working generator

check-site: ## Check the website and its fork feed URLs with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) check && sh tests/check-feed-ids.sh $(PINNED_EDU)

check-generator: guard-lock ## Check the working generator in isolation and against the website
	cargo fmt --manifest-path $(MANIFEST) --all --check
	cargo clippy --manifest-path $(MANIFEST) $(CANDIDATE_TARGET) --workspace --all-targets --locked --offline -- -D warnings
	cargo test --manifest-path $(MANIFEST) $(CANDIDATE_TARGET) --workspace --locked --offline
	$(CANDIDATE_EDU) check
	sh tests/check-feed-ids.sh $(CANDIDATE_EDU)

test-generator-pin: ## Exercise pin resolution in temporary local Git repositories
	sh tests/check-generator-pin.sh

test-generator-export: ## Exercise the export of a generator release, made from the working generator/, in temporary Git repositories
	sh tests/check-generator-export.sh

# Not part of `make check`, but of `ci-generator`, which runs it instead of test-generator-export: it
# builds the workspace three times, with the Rust of rust-toolchain.toml and with the default Rust.
test-generator-release: ## Also install and use that export as a new user would, from a file:// URL
	sh tests/check-generator-export.sh --release

# A release goes to its own repository, rust-edu/edu, as README.md (Export a release) describes. The
# two targets take their arguments from the command line, as in
# `make export-generator TAG=generator-v0.1.1 DEST=../edu`.
export-generator: ## Export the release TAG of generator/ into a new Git repository at DEST
	sh scripts/export-generator.sh "$(TAG)" "$(DEST)"

verify-generator-release: ## Install and use the release TAG from the Git URL as a new user would
	sh scripts/verify-generator-release.sh "$(URL)" "$(TAG)"

test-compose-pin: ## Verify that a cached preview image still requires the pin to start
	sh tests/check-compose-pin.sh

test-ci-routing: ## Exercise PR check routing, the required status and Pages push filters
	sh tests/check-ci-routing.sh
	ruby tests/check-pages-trigger.rb

test-rust-cooldown: ## Exercise the cooldown without contacting either registry
	ruby tests/check-rust-cooldown.rb

guard-rust-cooldown: ## Check the age of Rust pins changed since the PR base (locally, origin/main)
	ruby scripts/check-rust-cooldown.rb

guards: guard-lock guard-rev guard-live guard-rust ## Check the working lockfile, the pin, the live stage and the toolchain

guard-lock:
	@sh scripts/check-generator-lock.sh generator/Cargo.lock

# The pin's format, and that its release is on main as far as the history of this clone shows. A
# shallow clone cannot show it, so a check there notes that and passes; guard-merged fails.
guard-rev:
	@sh scripts/resolve-generator.sh --check

# That the pin's release is on main, which needs the full history that CI checks out.
guard-merged:
	@sh scripts/resolve-generator.sh --check-merged

resolve-generator: ## Print the absolute path to the pinned workspace for this checkout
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

# CI runs `ci-site`, `ci-generator` or both, as scripts/classify-changes.sh decides from the changed
# files; `ci` runs everything. The images of the checks are not kept: no command uses them, and
# their layers stay in the cache.
ci: test-ci-routing ci-site ci-generator ## Run every check of CI: the routing tests, then the site and generator checks in Docker

ci-site: guards guard-merged resolve-generator test-generator-pin test-compose-pin ## CI's site check: the guards and pin tests, then the website with the pinned generator in Docker
	$(RESOLVE_PIN) && docker build --target check $(PINNED_CONTEXT) --output type=cacheonly .

ci-generator: guards test-generator-pin test-generator-release ## CI's generator check: the guards, the pin, export and release tests, then the working generator's format, lints and tests after the website check, in Docker
	docker build --target generator-check $(CANDIDATE_CONTEXT) --output type=cacheonly .

preview: ## Build the site with its drafts into preview/ with the pinned generator, as CI does for each pull request
	$(RESOLVE_PIN) && docker build --target preview $(PINNED_CONTEXT) -o preview .

site: ## Build the live site into site/ with the pinned generator, as deploy.yml does for GitHub Pages
	$(RESOLVE_PIN) && docker build --target site $(PINNED_CONTEXT) \
	  $(if $(BASE_URL_GIVEN),$${BASE_URL:+--build-arg BASE_URL="$$BASE_URL"}) -o site .

build: ## Build the live site into public/ with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) build $(if $(BASE_URL_GIVEN),$${BASE_URL:+--base-url "$$BASE_URL"})

serve: ## Preview the website with its pinned generator and drafts
	@$(RESOLVE_PIN) && $(PINNED_EDU) serve --drafts

serve-candidate: guard-lock ## Preview the website using the working generator and drafts
	$(CANDIDATE_EDU) serve --drafts

serve-docker: ## Preview the website and drafts in Docker Compose with the pinned generator
	@$(RESOLVE_PIN) && GENERATOR_CONTEXT="$$workspace" docker compose up --build
