# Plan 0007 — Images for news posts

**Status** — Proposed. The discussion in #41 established where images belong and which formats to keep.
The review on #42 put image preparation in the normal generator build and suggested resizing only when needed.
[Issue discussion](https://github.com/rust-edu/rust-edu.github.io/issues/41#issuecomment-7228835604) ·
[PR review](https://github.com/rust-edu/rust-edu.github.io/pull/42#pullrequestreview-6141155847) ·
[Reply on sizing](https://github.com/rust-edu/rust-edu.github.io/pull/42#issuecomment-7334806146)

An author puts a photo or diagram beside the Markdown and links to it where it belongs in the story. `edu build`
prepares the published copy at that address. A live build publishes the images when it publishes the post.

## Decisions from review

- Each post owns its image folder. A draft's folder appears in previews and goes live with the post. Shared artwork
  belongs in `static/`.
- The generator uses the Rust `image` crate to prepare post JPEGs and PNGs. It keeps the author's format and
  aspect ratio. The proposed maximum width is 960 px, the width of today's post photos.
- A later post reuses an image by linking to its existing address. Each image is published in one format.
  AVIF and browser-selectable variants can wait.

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
the folder out, a preview includes it, and a live link into it is reported. A published page's folder appears in
both builds.

The change reaches the website through a generator release and a pin update, as described in
[Upgrade or roll back the generator](../../README.md#upgrade-or-roll-back-the-generator). Until the pin update lands,
authors add images to a post folder only when they can be public.

## Prepare post images in `edu build`

Commit each source image beside its post. For example, `edu build` reads
`content/news/robotics-workshop/soldering-lab.jpg` and writes the web copy to
`public/news/robotics-workshop/soldering-lab.jpg`. The file in `content/` stays intact. Use the same image handling
in a draft preview and in `edu serve`, so authors see what readers will get. Recognize `.jpg`, `.jpeg` and `.png` in
any case in a post's matching folder. If a file fails to decode as a still image in the indicated format, report
its source path before replacing the build output. Other assets follow the existing copy rules.

Apply the camera's EXIF orientation before measuring width. If the image is wider than 960 px, scale it down
proportionally. A 2400 × 1600 JPEG becomes a 960 × 640 JPEG. Images already 960 px wide or narrower keep their
dimensions, including a 320 px diagram and a narrow portrait. Preserve the whole frame and PNG transparency.

Remove location and camera metadata from the published copy. Authors should also remove private metadata before
committing a source to the public repository. Check whether the encoder can carry over an ICC color profile so
wide-gamut phone photos keep their colors. When the orientation, dimensions, metadata and byte size already meet
these rules, copy the file directly to avoid an unnecessary encode.

Keep the existing target of 90,000 bytes. For a JPEG that needs encoding, use the highest quality within a bounded
range that fits. If it exceeds the target at the quality floor, fail the build with the source path and measured
size. Choose the floor with sample photos. Compress PNGs losslessly and report the size above the target. A warning
is proposed for PNGs so authors can judge whether a detailed diagram warrants the download.

## Display images at their natural size

The current `main img` rule stretches post images to the width of the column. Use `width: auto` and
`max-width: 100%` for post images, keeping `height: auto`. The 320 px diagram then displays at 320 px when there
is room, and both the diagram and the photo shrink to fit a narrower phone screen. Enlarging the file adds pixels
without making labels clearer. Try an actual post that looks too small before choosing a minimum display width.
[Current stylesheet](../../static/style.css)

## Generator dependencies

Use `image` in the existing `edu-site` crate with default features disabled and only `jpeg` and `png` enabled.
This requires a specific exception to the generator's standard-library-only rule. Document the exception and
update the lockfile guard to allow the dependencies required by those codecs while continuing to reject unrelated
crates. The guard also checks the pinned release, so test it with both the current std-only lockfile and the new one.
[Crate documentation](https://docs.rs/image/0.25.10/image/) · [Lockfile guard](../../scripts/check-generator-lock.sh)

Make the locked dependency sources available to clean native and Docker builds before their offline Cargo steps.
Exercise the candidate and the pinned generator paths, including a rollback to the older release. Compare the image
bytes across two builds as part of the existing reproducibility check.
[Makefile](../../Makefile) · [Dockerfile](../../Dockerfile)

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
| 1. Draft images | Exclude a draft page's folder from the live build. | Check live output, preview output and links into the folder with a fixture site. |
| 2. Generator image handling | Process post JPEGs and PNGs during the build and preview. Add the dependency exception, lockfile guard tests and offline build support. | Test a wide and a rotated JPEG, an image exactly 960 px wide, a narrow portrait, a small transparent PNG, an uppercase extension and an invalid image. Check metadata, byte budgets, source preservation and repeatable output. |
| 3. Pin the release | After both generator changes land, tag a release and update `generator.rev` in a website PR. | Build a post at the site root and under a project prefix. Check its images in the article, Atom and RSS, and check the existing campus-tour URLs. |
| 4. Post styles and author guides | Set post images to their natural display size. Update [the author guide](../new-post.md), [editing guide](../editing.md), [AI post guide](../ai/new-post.md) and [agent instructions](../../AGENTS.md) for the folder layout, sizing, formats, byte budget, alt text, reuse and drafts. | Open the same post on a wide screen and a narrow one. Check that a small diagram keeps its natural width when it fits and that a larger photo fits the column. |

Use sample photos and diagrams to settle the JPEG quality floor and whether a PNG over the byte target should warn
or fail.
