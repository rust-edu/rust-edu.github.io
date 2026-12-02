# Reporting a security issue

This policy covers the `edu` CLI, its preview server and the four crates of this repository. We maintain them
from `main` and release them as `v*` tags. If you found an issue in an older release, include its tag or commit
so we can determine whether the current release is affected. For rust-edu.org itself and the workflow that
deploys it, see the [website's security policy](https://github.com/rust-edu/rust-edu.github.io/blob/main/SECURITY.md).

## How to reach us

Open the repository's [Security tab](https://github.com/rust-edu/edu/security).
If **Report a vulnerability** is available, use the form to contact the maintainers privately.
Otherwise, email [contact@rust-edu.org](mailto:contact@rust-edu.org) with the subject
“Security contact request” and ask for a private channel before sending technical details.
Keep vulnerability details out of public issues, pull requests, and chat.

In the private report, include the release or commit, the affected command or crate, what you observed,
and who could be affected. Remove credentials and personal information from examples and logs.

## How maintainers handle reports

1. Assign one maintainer to acknowledge the report, coordinate the fix, and give the reporter a
   date for the next update. Aim to acknowledge new reports within three business days.
2. Determine whether the issue affects people who build or preview a site with `edu`, programs that use
   the crates, or rust-edu.org.
3. Coordinate sensitive fixes in a draft repository security advisory and a private fork. Add a
   regression test for the affected behavior and run `make check` before merging the fix. Then tag a release
   with the fix. The fix reaches rust-edu.org once a pull request there pins that release.
4. Verify the fixed release. Notify the reporter and coordinate disclosure. When users need to act,
   publish the affected versions, the fix, and any available workaround. Ask the reporter before
   crediting them by name.
