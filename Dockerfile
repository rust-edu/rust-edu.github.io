# The generator, edu-cms, from the image that rust-edu/rust-edu-cms publishes with each release:
# a small Linux image for amd64 and arm64, so Docker runs it on Linux and on macOS alike. Its
# entrypoint is edu-cms and its working directory /site. The tag names the release, and the digest
# pins the image, since tags are re-pushed. Every check, preview and build of the site, and the
# deploy, use this line: `make guards` checks its form, `make guard-release` that the digest is the
# one that the release published, and Dependabot proposes each new release, tag and digest together.
FROM ghcr.io/rust-edu/edu-cms:0.2.0@sha256:73808171f7912227cdc4fd69967c91076a431edd63824cc31925c683478b7556 AS edu-cms

# Check every page, then build the site twice to see that both builds are the same. Editing a page
# reuses the image above.
FROM edu-cms AS check
COPY site.yaml urls.yaml ./
COPY layouts/ layouts/
COPY static/ static/
COPY content/ content/
RUN --network=none edu-cms check
COPY tests/check-feed-ids.sh tests/check-feed-ids.sh
RUN --network=none sh tests/check-feed-ids.sh edu-cms
RUN --network=none edu-cms build && mv public /tmp/first \
    && edu-cms build && diff -r /tmp/first public

# The live site, which deploy.yml publishes, at the address that GitHub Pages gives, or else at the
# base_url of site.yaml; `make site` writes it into site/.
FROM check AS live
ARG BASE_URL
RUN --network=none if [ -n "$BASE_URL" ]; then edu-cms build --base-url "$BASE_URL"; \
    else edu-cms build; fi
FROM scratch AS site
COPY --from=live /site/public /

# The site with its drafts, which CI attaches to each pull request; `make preview` writes it into
# preview/.
FROM check AS drafts
RUN --network=none edu-cms build --drafts
FROM scratch AS preview
COPY --from=drafts /site/public /

# `edu-cms serve` on the files of the site, which compose.yaml mounts at /site, read-only: the
# server builds the site in memory.
FROM edu-cms AS serve
EXPOSE 1111
CMD ["serve", "--drafts", "--bind", "0.0.0.0:1111"]
