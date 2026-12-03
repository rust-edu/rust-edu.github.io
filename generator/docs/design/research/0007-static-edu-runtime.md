# Static Linux builds and cold website checks

On 2026-12-03, the same tagged `edu` worked as a static binary on native AMD64 and ARM64 Linux.
With a prebuilt check image, the median time to pull the image and finish the website's `live` target
was 3.79 s on AMD64 and 3.82 s on ARM64. The current source build took 16.01 s and 14.06 s respectively
in the same trial. [Issue #44](https://github.com/rust-edu/rust-edu.github.io/issues/44) · [GitHub Actions run](https://github.com/rust-edu/rust-edu.github.io/actions/runs/47160031596)

## What ran

The prototype used the website's `generator.rev`, which selected `generator-v0.1.1` at `ec706ed`.
Rust 1.100.1 built the four crates offline for `x86_64-unknown-linux-musl` and
`aarch64-unknown-linux-musl` with static CRT linking and stripped symbols. On each native runner,
`readelf` reported the expected machine and found neither an ELF interpreter nor a needed shared
library. [Prototype Dockerfile](../../../../tests/static-runtime/Dockerfile)

| Bytes | AMD64 | ARM64 |
|---|---:|---:|
| Stripped `edu` executable | 983,856 | 921,896 |
| `scratch` serve image, compressed layers | 489,403 | 455,440 |
| BusyBox check image, compressed layers | 1,403,537 | 1,402,206 |
| BusyBox check image, Docker-reported local size | 2,492,386 | 2,551,605 |
| Production Rust toolchain image, compressed | 329,308,755 | 289,321,233 |

The prototype image sizes sum the compressed layer descriptors, excluding the manifest and config.
The toolchain sizes come from Docker Hub for the manifest digest pinned in the production Dockerfile.
[AMD64 build log](https://github.com/rust-edu/rust-edu.github.io/actions/runs/47160031596/job/144444631336) ·
[ARM64 build log](https://github.com/rust-edu/rust-edu.github.io/actions/runs/47160031596/job/144444632086) ·
[Official Rust image metadata](https://hub.docker.com/v2/namespaces/library/repositories/rust/tags/1.100.1-slim-trixie)

### Check and live

The official `busybox:1.37.0-musl` layer supplied `sh`, `mktemp`, `cp`, `rm`, `sed`, `head`, `grep`,
`mv` and `diff`. The prototype supplies that image as the named build context `edu` to the existing
Dockerfile. Its `FROM check AS live` path checks pages and links, verifies canonical feed IDs and fork
links, compares two builds with `diff -r`, and builds the live site. All four steps use `--network=none`.
The feed script copies `rust-toolchain.toml`, so the runtime supplies it at `/src/rust-toolchain.toml`.
On ARM64, BusyBox `diff -r` also returned status 1 for two different binary files in nested directories.
[Website Dockerfile](../../../../Dockerfile) · [Feed check](../../../../tests/check-feed-ids.sh)

### Serve

The serve image contains just the executable on `scratch`. On each architecture, the smoke test ran
`edu check` and `edu build --drafts` on both the generator's `valid` fixture and the website.
It then ran `edu serve --drafts` with a read-only filesystem and site mount. A client sharing the
server's offline loopback interface fetched each home page and compared it byte-for-byte with the
built file. On Apple Silicon, all six output trees also matched the pinned native generator across
the fixture and website in live, draft and fork-prefix builds. [Smoke test](../../../../tests/static-runtime/check.sh)

## Cold runner measurements

Each row uses three fresh GitHub-hosted VMs. The AMD64 jobs used `ubuntu-24.04` and the ARM64 jobs
used `ubuntu-24.04-arm`. Each job timed a cold `docker pull` and the production `live` target.
The source jobs installed toolchain components and compiled `edu` inside that target.
Each total is the sum for one runner. The last column is the median of those paired totals.

| Platform | Build | Median pull | Median check and live build | Totals for the three runners | Median total |
|---|---|---:|---:|---|---:|
| AMD64 | Source | 5.61 s | 10.40 s | 16.01, 14.56, 17.21 s | 16.01 s |
| AMD64 | Prebuilt | 1.80 s | 1.63 s | 5.81, 3.79, 3.33 s | 3.79 s |
| ARM64 | Source | 8.86 s | 5.20 s | 14.54, 13.52, 14.06 s | 14.06 s |
| ARM64 | Prebuilt | 2.67 s | 1.56 s | 3.82, 3.61, 4.51 s | 3.82 s |

The source pull used Docker Hub. For the prebuilt pull, a loopback registry loaded the manifest and
config before timing. It fetched the two compressed layers from GitHub Actions storage on Docker's requests.
The timer included remote layer transfer and unpacking. Checkout, preparing the images on separate
runners, and starting the trial registry preceded timing. All six prebuilt jobs fetched the layers and
ran the website checks. These timings measure the trial transport. A registry-specific measurement
can be made once #45 publishes the image to GHCR. The earlier estimate of about 30 s used a different
run and toolchain. [Disposable workflow](https://github.com/rust-edu/rust-edu.github.io/blob/940374f7f99320c3ca4a7dee8917483fa5bd4a06/.github/workflows/issue-44-trial.yml) ·
[Timing commands](https://github.com/rust-edu/rust-edu.github.io/blob/940374f7f99320c3ca4a7dee8917483fa5bd4a06/tests/static-runtime/trial.sh) ·
[Earlier measurements](0005-renderer-ci-caching-review.md) · [Release distribution issue](https://github.com/rust-edu/rust-edu.github.io/issues/45)

## Reproduce the functional checks

From the website root, `make test-static-runtime` builds and tests on Docker's default platform.
To select an architecture explicitly, use `DOCKER_DEFAULT_PLATFORM=linux/amd64 make test-static-runtime`
or `DOCKER_DEFAULT_PLATFORM=linux/arm64 make test-static-runtime`. The other architecture needs Docker
emulation when tested on a single machine. The timed trials used native hardware for each.
