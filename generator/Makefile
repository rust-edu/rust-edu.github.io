# The checks of CI, which run the same on a laptop: run `make check` before a change is done.
# Cargo runs offline and with the lockfile as it is: the workspace uses no crate from elsewhere.
.PHONY: check guard-lock fmt clippy test install

check: guard-lock fmt clippy test ## The lockfile, the format, the lints and the tests

guard-lock: ## Cargo.lock lists only the four crates of this workspace
	@sh scripts/check-lock.sh Cargo.lock

fmt:
	cargo fmt --all --check

clippy:
	cargo clippy --workspace --all-targets --locked --offline -- -D warnings

test:
	cargo test --workspace --locked --offline

install: ## Install edu from this checkout into Cargo's bin directory
	cargo install --path crates/site --locked --offline
