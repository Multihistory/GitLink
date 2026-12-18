# GitLink for Wolfram Language

GitLink is a package for integrating [git](https://git-scm.com/) functionality into the [Wolfram Language](https://www.wolfram.com/language/). GitLink supports version 12.1 and later of the Wolfram Language, including [Mathematica](https://www.wolfram.com/mathematica/), Wolfram and the [Wolfram Engine](https://www.wolfram.com/engine/), on macOS (11 or later on Apple silicon, 10.13 or later on Intel), Linux (x86-64, with glibc 2.17 or later, as on any Linux that Wolfram supports) and Windows (x86-64).

> [!NOTE]
> This is a fork of [WolframResearch/GitLink](https://github.com/WolframResearch/GitLink), which has had no GitHub release since 2018. It's maintained by [Multihistory](https://github.com/Multihistory), which isn't affiliated with Wolfram Research: Wolfram Research doesn't maintain or endorse this fork or its releases. It builds against current versions of libgit2, libssh2 and OpenSSL, linked statically, so it doesn't depend on the libraries of the Wolfram installation. [CI](.github/workflows/ci.yml) builds and releases it for all the platforms above, and tests it on Linux in Wolfram Engine 15.0, 12.3.0 and 12.1.1. It stays compatible with the original GitLink.

### Installing the GitLink release

The GitLink release comes in the form of a `.paclet` file, which contains the entire package and its documentation. To install the latest release, run the following command in the Wolfram Language:

    PacletInstall["https://github.com/Multihistory/GitLink/releases/latest/download/GitLink.paclet"]

Each release on the [releases page](https://github.com/Multihistory/GitLink/releases) also has its own `GitLink-<version>.paclet` file, which `PacletInstall` takes as a URL or a downloaded file.

This will permanently install the GitLink paclet. The Wolfram Language will always use the latest installed version of GitLink. Installed versions can be enumerated using the command:

    PacletFind["GitLink"]

And all versions can be uninstalled using the command:

    PacletUninstall["GitLink"]

### Using GitLink

The paclet includes GitLink's documentation: reference pages for most GitLink functions, and guide pages that list them, starting with the Git Interfaces guide. Search the Documentation Center for a function's name, or evaluate `?GitOpen` (or `?` with another GitLink function) after loading GitLink to see how to use it, with a link to its page. Wolfram 12 (and perhaps 13 and 14, which haven't been tried) can't read the paclet's search index, which is made with a newer version, so its first search makes its own, and shows a dialog while it does (see [CHANGELOG.md](CHANGELOG.md)).

To start, load the GitLink package, and try opening a repository and enumerating the tip of its master branch.

    Needs["GitLink`"]
    r = GitOpen["/full/path/to/a/git/repo"]
    c = ToGitObject[r, "master"]
    GitProperties[c]

Congratulations! You're well on your way to reading and manipulating git repos with GitLink.

### Where did this come from?

GitLink was created at Wolfram Research by [John Fultz](https://github.com/jfultz), with significant help from Lou D'Andria, Alex Newman, and other Wolfram Research staff. John Fultz began building GitLink for his own use, and later worked with Lou and Alex to create and deploy tools that are used widely within Wolfram Research. Their repository, [WolframResearch/GitLink](https://github.com/WolframResearch/GitLink), is the original GitLink.

This fork is maintained by [Multihistory](https://github.com/Multihistory), independently of Wolfram Research. Please report problems with it here (see [CONTRIBUTING.md](CONTRIBUTING.md)), not to Wolfram Research.

GitLink is implemented on top of the excellent [libgit2 project](https://libgit2.org/). However, rather than expose a simple set of libgit2 bindings, its authors chose to expose a high level interface to git which plays to the strengths of the Wolfram Language.

### ...and where's it going?

This fork keeps GitLink working with current versions of the Wolfram Language and of the libraries it's built on, fixes its bugs, and stays compatible with the original GitLink. It doesn't speak for Wolfram Research or for any plans Wolfram Research has for GitLink.

Major areas of git which GitLink doesn't implement yet include diff, blame, rebase, submodule, and config functionality.

### More...

See the following files for more information:

* [CHANGELOG.md](CHANGELOG.md) - Changes in each release, and what to do about them when upgrading
* [COPYING.md](COPYING.md) - GitLink license
* [ThirdPartyLicenses](ThirdPartyLicenses) - Licenses of libgit2, libssh2 and OpenSSL, which are built into the GitLink library
* [CONTRIBUTING.md](CONTRIBUTING.md) - Guidelines for contributing to GitLink
* [SECURITY.md](SECURITY.md) - How to report a security bug
* [HowToBuild.md](HowToBuild.md) - Instructions for building, testing and releasing GitLink
