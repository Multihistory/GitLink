# Contributing to GitLink

Thank you for taking the time to contribute to this fork of GitLink. It's maintained by [Multihistory](https://github.com/Multihistory), which isn't affiliated with Wolfram Research. Wolfram Research created GitLink but takes no part in this fork, so please send issues, pull requests and security reports about it here, not to Wolfram Research.

## Licensing of Contributions

By contributing to this repository, you agree and affirm that:

> You license your contribution under the [Creative Commons Attribution-NonCommercial 4.0 International License](https://creativecommons.org/licenses/by-nc/4.0/), the license of GitLink as a whole (see [COPYING.md](COPYING.md)); and

> You have read and agreed to the [Developer Certificate of Origin](https://developercertificate.org/), version 1.1 or later.

## Bug reports

### Security Bugs

Please **don't** file a public issue about a security bug. Report it privately, as [SECURITY.md](SECURITY.md) describes.

### General Bugs

Please use the repository's [issues page](https://github.com/Multihistory/GitLink/issues) to submit general bug issues, and please don't duplicate issues.

Please do send a complete and well-written report.  Note:  **the
thoroughness of your report will positively correlate to our willingness
and ability to address it**.

When reporting issues, always include:

* Your version of *Mathematica*<sup>&reg;</sup> or the Wolfram Language<sup>&trade;</sup> (`$Version`).
* Your operating system (and `$SystemID`).
* Your version of GitLink (`PacletObject["GitLink"]["Version"]`). If it's a GitLink paclet that Wolfram Research released (2019.11.26.01 or earlier), please check whether the latest release of this fork still has the problem.
* If you built GitLink yourself, the commit you built it from, and the version of libgit2 you are using (`$GitLibraryInformation["VersionString"]`).

## Pull requests

[HowToBuild.md](HowToBuild.md) describes how to build and test GitLink. CI builds GitLink, tests it (only on Linux) and builds its documentation for every pull request. The tests and the documentation need Wolfram Engine activation keys, which pull requests from forks don't get. In those, CI doesn't start them, and GitHub shows their checks as "Expected" until a maintainer has reviewed the changes and started them (see [Testing pull requests from forks](HowToBuild.md#testing-pull-requests-from-forks)). (If it's your first pull request here, GitHub doesn't start anything until a maintainer allows it.) A pull request can be merged only after they pass, so please run the tests yourself first, and if you change the pages in `GitLink/Documentation`, please also run `scripts/build-docs.wls`, which checks them for placeholders and broken links (see [Building the documentation](HowToBuild.md#building-the-documentation)).
