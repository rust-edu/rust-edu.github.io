# One command for each job; README.md lists them.
# `make` alone runs `check`, since `serve` runs until it is stopped.
.PHONY: check check-site check-generator test-generator-pin guards guard-lock guard-rev guard-live guard-rust
.PHONY: resolve-generator build serve serve-candidate ci preview

MANIFEST := generator/Cargo.toml
# Use absolute manifests because the feed check runs edu from a temporary site.
CARGO_RUN = cargo run --locked --offline -p edu-site --manifest-path
CANDIDATE_EDU = $(CARGO_RUN) "$(CURDIR)/$(MANIFEST)" --
RESOLVE_PIN = workspace=$$(sh scripts/resolve-generator.sh)
PINNED_EDU = $(CARGO_RUN) "$$workspace/Cargo.toml" --

check: guards check-site check-generator test-generator-pin ## Check both the pinned website and working generator

check-site: ## Check the website and its fork feed URLs with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) check && sh tests/check-feed-ids.sh $(PINNED_EDU)

check-generator: guard-lock ## Check the working generator in isolation and against the website
	cargo fmt --manifest-path $(MANIFEST) --all --check
	cargo clippy --manifest-path $(MANIFEST) --workspace --all-targets --locked --offline -- -D warnings
	cargo test --manifest-path $(MANIFEST) --workspace --locked --offline
	$(CANDIDATE_EDU) check
	sh tests/check-feed-ids.sh $(CANDIDATE_EDU)

test-generator-pin: ## Exercise pin resolution in temporary local Git repositories
	sh tests/check-generator-pin.sh

guards: guard-lock guard-rev guard-live guard-rust ## Check the working lockfile, pin format, live stage and toolchain

guard-lock:
	@sh scripts/check-generator-lock.sh generator/Cargo.lock

guard-rev:
	@sh scripts/resolve-generator.sh --check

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

# The image of the check stage is not kept: no command uses it, and its layers stay in the cache.
ci: guards resolve-generator test-generator-pin ## Verify the selected workspace, then run the Docker checks
	docker build --target check --output type=cacheonly .

preview: ## Build the site with its drafts into preview/, as CI does for each pull request
	docker build --target preview -o preview .

build: ## Build the live site into public/ with the pinned generator
	@$(RESOLVE_PIN) && $(PINNED_EDU) build $${BASE_URL:+--base-url "$$BASE_URL"}

serve: ## Preview the website with its pinned generator and drafts
	@$(RESOLVE_PIN) && $(PINNED_EDU) serve --drafts

serve-candidate: guard-lock ## Preview the website using the working generator and drafts
	$(CANDIDATE_EDU) serve --drafts
