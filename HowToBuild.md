## How to build GitLink

GitLink has two parts: the Wolfram Language package in [GitLink](GitLink), and a shared library loaded with LibraryLink
that wraps [libgit2](https://libgit2.org). This document covers how to build, test and pack the library.

[CI](.github/workflows/ci.yml) builds the library for all the supported platforms (MacOSX-ARM64, MacOSX-x86-64,
Linux-x86-64 and Windows-x86-64), tests it, packs the paclet, and publishes a release for each `v*` tag.

#### Prerequisites

* A Wolfram Language installation (Mathematica, Wolfram, or the free
  [Wolfram Engine](https://www.wolfram.com/engine/)), for the LibraryLink and MathLink headers. CMake finds it in the
  usual places, or pass `-DWOLFRAM_INSTALLATION=<installation>` (such as `/Applications/Wolfram.app/Contents`).
  To build without one, `scripts/get-wolfram-sdk.sh <SystemID> <directory>` extracts the needed files from the Wolfram
  Engine download, and then pass that directory as `WOLFRAM_INSTALLATION`.
* CMake 3.16 or later (3.23 or later to build the dependencies on macOS), and a C++17 compiler: Xcode on macOS, GCC
  on Linux, or Visual Studio on Windows.
* Perl and `curl` to build the dependencies (on Windows, Strawberry Perl, and Git Bash).

#### Building

Build the dependencies ([OpenSSL](https://www.openssl.org), [libssh2](https://libssh2.org) and libgit2, all linked
statically, at the versions pinned in the script):

    scripts/build-deps.sh

This installs them in `build/deps/<SystemID>`. On a Mac, pass `MacOSX-x86-64` or `MacOSX-ARM64` to build for the other
architecture. The Mac libraries are built with the headers of the SDK and of each other only, never those of Homebrew,
which needn't match (`scripts/check-headers.sh` checks this, and CI also runs it on GitLink's own build). On Windows,
run it from Git Bash in a Visual Studio x64 developer environment.

Then build the library:

    cmake -S . -B build/<SystemID>
    cmake --build build/<SystemID>

(add `-DCMAKE_OSX_ARCHITECTURES=x86_64` or `arm64` on a Mac, and `-G "NMake Makefiles"` on Windows). This puts the
library in `GitLink/LibraryResources/<SystemID>`. `scripts/check-library.sh <SystemID>` checks its exports and
dependencies.

The Linux library in releases is built in the `quay.io/pypa/manylinux2014_x86_64` container, so that it works with
glibc 2.17 and later (every system Wolfram 12.1-15 runs on). A library built on a newer distribution only works on
systems at least as new.

The Mac libraries are built for macOS 11 on Apple silicon (its first version) and macOS 10.13 on Intel. 10.13 is the
oldest deployment target that current Xcode supports, not the oldest macOS Wolfram supports: Wolfram 12.1 and 12.2 also
run on macOS 10.12, where GitLink is no longer supported or tested. `scripts/check-library.sh` checks these minimums,
and that the Intel library doesn't import `___chkstk_darwin`, which code built for macOS 10.15 or later uses and older
systems don't have.

#### Running and testing

Load GitLink from the repository with:

    PacletDirectoryLoad["<repository>/GitLink"];
    Needs["GitLink`"]

The source version of the paclet (`2100.0`) is newer than any release, so this one is used even if a release is
installed. `$GitLibraryInformation` shows which library was loaded and the libgit2 version and features.

To run the tests:

    wolframscript -file scripts/test.wls

or `wolframscript -file scripts/test.wls AddReset Commit` for some of them. To test a packed paclet instead, pass
the `.paclet` file. This installs it into the paclet repository of `$UserBaseDirectory`, where it replaces any release
of the same version and stays after the tests. CI runs it in a throwaway container. To keep it out of your own
repository, give the kernel scratch directories in the `WOLFRAM_USERBASE` and `WOLFRAM_BASE` environment variables
(`MATHEMATICA_USERBASE` and `MATHEMATICA_BASE` in Wolfram 12, which ignores the others), and the password file of your
license, which it then can't find (the kernel's `-userbase` option doesn't change where paclets are installed). On
macOS, for example:

    userbase=$(mktemp -d); base=$(mktemp -d)
    WOLFRAM_USERBASE=$userbase WOLFRAM_BASE=$base MATHEMATICA_USERBASE=$userbase MATHEMATICA_BASE=$base \
      /Applications/Wolfram.app/Contents/MacOS/WolframKernel -pwfile ~/Library/Wolfram/Licensing/mathpass \
      -script scripts/test.wls GitLink-x.paclet

The code that expands 8.3 short names in the paths given to GitAdd and GitReset on Windows
([src/classes/WindowsPaths.cpp](src/classes/WindowsPaths.cpp)) is only tested with a mock by the kernel tests, so it
has a test program of its own, which CI runs on Windows: configure with `-DGITLINK_BUILD_TESTS=ON`, then build and run
the `windowsPathsTest` target. (On other systems, it only checks that paths are left alone.)

#### Packing

`scripts/pack-paclet.sh <version>` packs `GitLink` with the libraries in `GitLink/LibraryResources` into
`build/paclet/GitLink-<version>.paclet`. Releases use dates as versions (`2026.12.17`), so that they are newer than the
paclets Wolfram Research released.

#### Updating the dependencies

Change the versions and SHA-256 hashes at the top of [scripts/build-deps.sh](scripts/build-deps.sh), and update
[ThirdPartyLicenses](ThirdPartyLicenses), which the paclet includes: the versions, URLs and libgit2 changes in its
README.md, the license files, and the notices that `scripts/collect-notices.sh` collects from the sources.
`build-deps.sh` stops if they don't match the sources. CI caches the built dependencies by the hash of those files,
so it rebuilds them.
