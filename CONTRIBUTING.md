# Contributing to GitLink

Thank you for taking the time to contribute to this fork of GitLink. It's maintained by [Multihistory](https://github.com/Multihistory), which isn't affiliated with Wolfram Research. Wolfram Research created GitLink but takes no part in this fork, so please send issues, pull requests and security reports about it here, not to Wolfram Research.

## Licensing of Contributions

By contributing to this repository, you agree and affirm that:

> The maintainers of this fork may release your contribution under the terms of the [MIT license](https://opensource.org/license/mit); and

> You have read and agreed to the [Developer Certificate of Origin](https://developercertificate.org/), version 1.1 or later.

GitLink as a whole, which your contribution becomes part of, is under the license in [COPYING.md](COPYING.md), not the MIT license.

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

[HowToBuild.md](HowToBuild.md) describes how to build and test GitLink. CI builds GitLink for every pull request. It runs the tests only on Linux, and not for pull requests from forks, which don't get the Wolfram Engine activation keys, so please run them yourself too.
