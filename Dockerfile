# The generator's toolchain, the same on laptops and in CI. Check the generator and every page,
# and build the site twice to see that both builds are the same, with:
#   docker build --target check .
# Preview the site, drafts too, at http://127.0.0.1:1111 with `docker compose up`.
# The tag names the Rust version of rust-toolchain.toml (CI fails when they differ); the digest
# pins the image, since tags are re-pushed. Dependabot bumps the tag, the digest and
# rust-toolchain.toml in one pull request.
FROM rust:1.100.0-slim-trixie@sha256:e9d95b74296f7126a83ae3d041aeaba1ff4c478f13abc5cc034fcf7c131c3d4a AS toolchain
# The image installs Rust's minimal profile, which lacks the components of rust-toolchain.toml.
RUN rustup component add clippy rustfmt rust-analyzer
WORKDIR /src

FROM toolchain AS generator
COPY rust-toolchain.toml ./
WORKDIR /src/generator
COPY generator/Cargo.toml generator/Cargo.lock generator/clippy.toml generator/rustfmt.toml ./
COPY generator/crates/ crates/
RUN --network=none cargo build --workspace --release --locked --offline \
    && install -m 0755 target/release/edu /usr/local/bin/edu

FROM generator AS check
RUN --network=none cargo fmt --all --check
RUN --network=none cargo clippy --workspace --all-targets --locked --offline -- -D warnings
RUN --network=none cargo test --workspace --locked --offline
# Editing a page reuses the generator build and fixture tests above.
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

# The live site, which deploy.yml publishes, at the address that GitHub Pages gives, or else at the
# base_url of site.yaml:
#   docker build --target site --build-arg BASE_URL=https://example.github.io/rust-edu -o site .
FROM check AS live
ARG BASE_URL
RUN --network=none if [ -n "$BASE_URL" ]; then edu build --base-url "$BASE_URL"; \
    else edu build; fi
FROM scratch AS site
COPY --from=live /src/public /

# The site with its drafts, which CI attaches to each pull request:
#   docker build --target preview -o preview .
FROM check AS drafts
RUN --network=none edu build --drafts
FROM scratch AS preview
COPY --from=drafts /src/public /

# `edu serve` on the files of the site, which compose.yaml mounts at /site, read-only: the server
# builds the site in memory.
FROM generator AS serve
WORKDIR /site
EXPOSE 1111
CMD ["edu", "serve", "--drafts", "--bind", "0.0.0.0:1111"]
