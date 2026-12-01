# Plan 0007 — Images for news posts

**Status** — Revised after [review in issue #41](https://github.com/rust-edu/rust-edu.github.io/issues/41#issuecomment-7228835604).
The first version proposed a WebP command built on ImageMagick, 16:9 crops chosen by the author and an AVIF
comparison. The review replaced all three, and this version records the result.

An author should be able to find a post's images beside its text, place each one where it belongs in the story and
prepare a camera original or screenshot for the web with one command. Nothing should become public before its post
does.

## Decisions from review

- **Post-local folders:** accepted. Artwork shared across the site stays in `static/`.
- **Drafts:** a draft post's images stay out of the live site until the post is public. This needs a small
  generator change.
- **Shape and format:** scale to preserve the original aspect ratio and never ask the author to crop. Publish in the
  author's original format, because PNG is sometimes the right choice.
- **Tool:** a self-contained Rust command built on the `image` crate rather than ImageMagick.
- **AVIF:** not needed now. The comparison is dropped.
- **Several formats per image:** deferred. Each image is published in one format.
- **Reuse:** a later post links to an earlier post's image at its existing address. No copies and no symbolic links.

## Keep images beside the post

For new posts, use the same slug for the Markdown file and its image folder. For a post with a photo and a diagram
the repository would contain these files.

```text
content/news/robotics-workshop.md
content/news/robotics-workshop/soldering-lab.jpg
content/news/robotics-workshop/wiring-diagram.png
```

Place each image at the point where the reader should see it.

```markdown
![Two students solder a sensor onto their robot](/news/robotics-workshop/soldering-lab.jpg)
```

The order of the references in Markdown controls reading order. Descriptive filenames can stay the same when the
author rearranges the story. The folder holds assets only. Adding an `_index.md` there would claim the same public
URL as the post. Artwork reused across the site, such as a logo, belongs in `static/`.

This layout works with the current generator. In a disposable post on revision `0d635ed`, `edu check` accepted the
link, the build copied the image byte for byte, and a build under a Pages project prefix added that prefix to the
image URL. Atom and RSS used the absolute image URL.

Apply the convention to new images first. The campus-tour post already publishes four WebPs under `/images/`, and
`urls.yaml` preserves four earlier PNG addresses. Keep all eight files at their existing addresses. A future move
would need an explicit plan for callers of each old file URL, since the current redirect rules accept page paths.
[Campus-tour post](../../content/news/campus-tour.md) and [preserved URLs](../../urls.yaml).

## Keep a draft's images out of the live site

A draft section already leaves its whole folder out of the live build, including its images. A draft page leaves out
only its own `.md` file, so in the disposable post above the build copied `content/news/<slug>/` to the live site
while the post itself was hidden. The difference is in `left_out` in
[`check.rs`](../../generator/crates/site/src/check.rs).

Change the generator so that a draft page `<slug>.md` also leaves out the folder `<slug>/` beside it. The rest
follows from rules the generator already has.

- A live page that links into the folder fails `edu check` with the existing "`…` goes to a draft" error, as a link
  to a file in a draft section does today.
- `make serve`, `make serve-docker` and `make preview` include drafts, so authors and reviewers still see the images.
- When the author sets `draft: false`, the images are published with the post.

Test it in the `site` crate with a fixture site that has a draft page and a folder beside it. The live build leaves
the folder out, a preview includes it, and a live link into it is reported. A non-draft page's folder is still
copied.

The change reaches the website through a generator release and a pin update, as described in
[Upgrade or roll back the generator](../../README.md#upgrade-or-roll-back-the-generator). Until the pin update lands,
authors add images to a post folder only when they can be public.

## Prepare an image

The command takes one local original and the slug of an existing post. This example shows the proposed interface.

```sh
cargo run --release --manifest-path tools/post-image/Cargo.toml -- \
  --post robotics-workshop --input "/photos/Soldering lab.JPG" --name soldering-lab
```

- Accept JPEG and PNG originals (`.jpg`, `.jpeg` and `.png` in any case). Check that the file decodes as a still
  image, that `content/news/<post>.md` exists and that the output name is a valid slug.
- Keep the original format. Write a JPEG to `content/news/<post>/<name>.jpg` and a PNG to
  `content/news/<post>/<name>.png`. PNG suits screenshots, diagrams and transparent images. JPEG suits photos.
- Apply the camera's EXIF orientation, then scale the image down to fit a bounding box, keeping its aspect ratio.
  Never crop and never enlarge: an original smaller than the box keeps its size. The proposed box is 960 pixels wide,
  the width of today's photos, and 960 pixels high, so a portrait photo does not fill several screens. Settle the
  height on sample photos.
- Remove EXIF and other metadata, including location and camera details. Check whether the encoder can carry over
  the ICC color profile, since a phone photo in a wide-gamut color space looks washed out without it.
- Re-encode a JPEG at the highest quality, within a bounded range, that fits the size limit of 90,000 bytes. If the
  image still exceeds the limit at the agreed quality floor, report the measured size and stop. Establish the floor
  with sample photos before releasing the command.
- Compress a PNG losslessly at the encoder's best setting. A PNG has no quality setting to trade, so the command
  reports its size and warns above the limit, suggesting JPEG when the image is a photo.
- Leave the original intact. Encode to a temporary file and move it into place only after all checks pass. An
  identical result can succeed on a rerun. If a different image would take an existing name, report the conflict
  and leave the existing file intact. Print the final path, byte count and a Markdown reference for the author to
  fill in with meaningful alt text.

Commit the prepared image with the Markdown. Contributors editing text and the site build use the committed files
and never need the command.

## Why the `image` crate

- **Self-contained.** The `image` crate decodes and encodes JPEG and PNG in Rust, so authors need only Cargo and the
  toolchain that `rust-toolchain.toml` already pins. There is no system ImageMagick to install, version-check or
  configure on each platform. Enable only its `jpeg` and `png` features to keep the dependency tree small.
  [image on docs.rs](https://docs.rs/image/0.25.10/image/).
- **Outside the generator.** The command lives in its own Cargo workspace under `tools/post-image/`, with its own
  `Cargo.lock`. The generator stays on the standard library, the guard on `generator/Cargo.lock` is unchanged, and
  the Docker build never sees `tools/`, because `.dockerignore` admits only what the site build needs.
- **Checked like the rest.** A Makefile target runs `cargo fmt --check`, `clippy` and the tests with `--locked`, and
  `make ci` runs it. Tests cover a rotated JPEG, an uppercase extension, a transparent PNG, a portrait photo, an
  original smaller than the box, a bad input, a JPEG over the limit at the quality floor, a PNG over the limit,
  metadata removal, filename collisions and a safe rerun.
- **No WebP encoder needed.** The `image` crate writes only lossless WebP, which was a problem for the first version.
  Keeping the original format removes it. [image 0.25.10 WebP encoder](https://docs.rs/image/0.25.10/image/codecs/webp/struct.WebPEncoder.html#limitations).

## Formats not adopted now

**AVIF.** Not needed now. The generator already accepts `.avif`, but the local preview serves it as
`application/octet-stream`. A future adoption PR would add `image/avif` to the preview and a test for it.

**Several formats per image.** Browsers choose among formats with `<picture>` and one `<source type="…">` per format.
GitHub Pages cannot pick a format from the request's `Accept` header. The Markdown subset has no HTML, so the
generator would have to emit `<picture>` whenever it finds files with the same name and different extensions beside
an image. Rendering would then depend on the set of files, and the golden tests and feeds would change with it.
Every current browser reads JPEG, PNG and WebP, so a second format pays off only when it is smaller, as AVIF is.
Revisit both together.

## Reuse an image

Links are absolute, so a later post shows an earlier post's image at its existing address, without a copy.

```markdown
![Students demonstrate their finished robot](/news/robotics-workshop/student-demo.jpg)
```

The generator refuses symbolic links on purpose, because a link could bring a file from outside the site into it.
Git also checks symbolic links out as plain files on Windows unless they are enabled. Linking by address needs
neither, and `edu check` still guards it. With the draft change, it reports a live post that reuses an image from a
post that is still a draft. If the earlier post or image is deleted, it reports the broken link in the post that
reuses it.

## Small PRs

| PR | Scope | How to verify |
|---|---|---|
| 1. Draft images | Leave a draft page's folder out of the live build, with tests in the `site` crate and a fixture site. Then tag a release and update `generator.rev` in a separate PR. | Live build without the folder, preview with it, a live link into it reported, a non-draft page's folder still copied. |
| 2. Image command | Add `tools/post-image/`, its Makefile target in `make ci`, and its usage. | The tests listed above. Run the site checks without the command installed. |
| 3. Authoring guides | Replace the 16:9 WebP rule in [new-post.md](../new-post.md), [editing.md](../editing.md), [the AI post guide](../ai/new-post.md) and `AGENTS.md` with the folder layout, original formats, the size limit, alt text, reuse by address and draft behavior. Land it with or after the pin update of PR 1 and after PR 2. | Build a two-image fixture at the site root and under a project prefix. Check article and feed order, image URLs and draft behavior. Check that the campus-tour links still resolve. |

Left to settle on sample images: the height of the bounding box, the JPEG quality floor, and whether a PNG over the
limit should warn, as proposed, or fail.
