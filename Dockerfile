# The generator's toolchain, the same on laptops and in CI. Every build takes the generator
# workspace as a build context named `generator`, which the Makefile passes:
#   the release in generator.rev, for the website:  --build-context generator="$(sh scripts/resolve-generator.sh)"
#   the working tree, for generator changes:        --build-context generator=generator
# `make ci` checks both, `make preview` and `make site` build the site, and `make serve-docker`
# previews it with Compose.
# The tag names the Rust version of rust-toolchain.toml (CI fails when they differ); the digest
# pins the image, since tags are re-pushed. Dependabot bumps the tag, the digest and
# rust-toolchain.toml in one pull request.
FROM rust:1.100.0-slim-trixie@sha256:e9d95b74296f7126a83ae3d041aeaba1ff4c478f13abc5cc034fcf7c131c3d4a AS toolchain
# The image installs Rust's minimal profile, which lacks the components of rust-toolchain.toml.
RUN rustup component add clippy rustfmt rust-analyzer
WORKDIR /src
COPY rust-toolchain.toml ./

# A build context named `generator` replaces this stage. Without one, the build stops here.
FROM toolchain AS generator
RUN echo 'Dockerfile: error: pass the generator workspace with --build-context generator=DIR, as the Makefile targets do; for Compose, run make serve-docker' >&2 \
    && exit 1

# `edu`, built from the workspace in the context. Its own .dockerignore keeps out target/.
FROM toolchain AS edu
WORKDIR /src/generator
COPY --from=generator Cargo.toml Cargo.lock clippy.toml rustfmt.toml ./
COPY --from=generator crates/ crates/
RUN --network=none cargo build -p edu-site --release --locked --offline \
    && install -m 0755 target/release/edu /usr/local/bin/edu

# Check every page, then build the site twice to see that both builds are the same. Editing a page
# reuses the generator build above.
FROM edu AS check
WORKDIR /src
COPY site.yaml urls.yaml ./
COPY layouts/ layouts/
COPY static/ static/
COPY content/ content/
RUN --network=none edu check
COPY tests/check-feed-ids.sh tests/check-feed-ids.sh
RUN --network=none sh tests/check-feed-ids.sh /usr/local/bin/edu
RUN --network=none edu build && mv public /tmp/first \
    && edu build && diff -r /tmp/first public

# The working tree's format, lints and tests, after the website check above. A pinned release does
# not run them: a lint of a newer Rust must not stop pages from publishing.
FROM check AS generator-check
WORKDIR /src/generator
RUN --network=none cargo fmt --all --check
RUN --network=none cargo clippy --workspace --all-targets --locked --offline -- -D warnings
RUN --network=none cargo test --workspace --locked --offline

# The live site, which deploy.yml publishes, at the address that GitHub Pages gives, or else at the
# base_url of site.yaml; `make site` writes it into site/.
FROM check AS live
ARG BASE_URL
RUN --network=none if [ -n "$BASE_URL" ]; then edu build --base-url "$BASE_URL"; \
    else edu build; fi
FROM scratch AS site
COPY --from=live /src/public /

# The site with its drafts, which CI attaches to each pull request; `make preview` writes it into
# preview/.
FROM check AS drafts
RUN --network=none edu build --drafts
FROM scratch AS preview
COPY --from=drafts /src/public /

# `edu serve` on the files of the site, which compose.yaml mounts at /site, read-only: the server
# builds the site in memory.
FROM edu AS serve
WORKDIR /site
EXPOSE 1111
CMD ["edu", "serve", "--drafts", "--bind", "0.0.0.0:1111"]
