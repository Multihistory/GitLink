## How to build GitLink

GitLink has two parts: the Wolfram Language package in [GitLink](GitLink), and a shared library loaded with LibraryLink
that wraps [libgit2](https://libgit2.org). This document covers how to build, test and pack the library, and how to
build the documentation.

[CI](.github/workflows/ci.yml) builds the library for all the supported platforms (MacOSX-ARM64, MacOSX-x86-64,
Linux-x86-64 and Windows-x86-64) and the documentation, checks the library, packs the paclet, tests the paclet on
Linux in Wolfram Engine 15.0, 12.3.0 and 12.1.1 (the last release of 12.1, the oldest version GitLink supports), and
publishes a release for each `v*` tag.

#### Prerequisites

* A Wolfram Language installation (Mathematica, Wolfram, or the free
  [Wolfram Engine](https://www.wolfram.com/engine/)), for the LibraryLink and MathLink headers. CMake finds it in the
  usual places, or pass `-DWOLFRAM_INSTALLATION=<installation>` (such as `/Applications/Wolfram.app/Contents`).
  To build without one, `scripts/get-wolfram-sdk.sh <SystemID> <directory>` extracts the needed files from the Wolfram
  Engine download, and then pass that directory as `WOLFRAM_INSTALLATION`. On macOS and Windows, it first checks the
  download against the SHA-256 that the script pins for the Wolfram Engine version (15.0 by default), and its code
  signature (see [Updating the Wolfram Engine](#updating-the-wolfram-engine)).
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

`test.wls` also fails a test file that can't be read to the end, such as one with a syntax error, which Wolfram 12's
`TestReport` doesn't count as a failure. Before it runs the tests, it checks that it does so in the kernel it runs in.

`tests/ResetRepo.wl` compares GitResetRepo with `git reset` where git 2.24 or later is installed (some comparisons need
2.32 or later), and skips the comparisons otherwise. With `GITLINK_TEST_REQUIRE_GIT=1` in the environment, a missing or
older git fails a test instead. CI installs git for the tests in Wolfram 15.0, and sets this, so that the comparisons
can't stop running unnoticed.

The code that expands 8.3 short names in the paths given to GitAdd and GitReset on Windows
([src/classes/WindowsPaths.cpp](src/classes/WindowsPaths.cpp)) is only tested with a mock by the kernel tests, so it
has a test program of its own, which CI runs on Windows: configure with `-DGITLINK_BUILD_TESTS=ON`, then build and run
the `windowsPathsTest` target. (On other systems, it only checks that paths are left alone.)

#### Building the documentation

The reference pages and guides in `GitLink/Documentation` are authoring notebooks. To build them into the pages that
the Documentation Center shows, with a search index, run:

    wolframscript -file scripts/build-docs.wls

This writes them to `build/documentation/Documentation` (give another directory as an argument to write to
`<directory>/Documentation`). It runs `PacletDocumentationBuild`, which starts a front end, but doesn't need GitLink's
library. It's tested with Wolfram 15.0, which CI builds with. It gives the label at the top left of each page a plain
color instead of the `LightDarkSwitched` one that Wolfram 15.0 gives it, which versions before 14.2 can't show. The
script fails if a page fails to build, or if a built page has a placeholder ("XXXX") or a link to a page that doesn't
exist. Pages marked as future (none are now) aren't built, and links to them only give a warning. The build
takes a minute or a few, but a front end that can't start can make it hang, so CI runs it under `timeout`.

To run it in a sandboxed kernel, as for the tests above, also copy the password file to
`$userbase/Licensing/mathpass`, because the front end doesn't get the kernel's `-pwfile`.

Edit the pages in the kernel, with `Get` and `Export[file, notebook, "NB"]`, or in a front end that has their
style sheets. Wolfram 15 doesn't have `FunctionPageStyles.nb` and `GuidePageStyles.nb`, so a page that its front
end saves can lose its cell groups.

#### Testing pull requests from forks

`master` requires the tests and the documentation build to pass, but they need the Wolfram Engine activation keys, which
GitHub doesn't give to pull requests from forks. There, CI builds GitLink and packs the paclet, but doesn't start these
jobs. GitHub shows their checks as "Expected", and the pull request can't be merged until a maintainer has CI run them.
(For somebody's first pull request here, GitHub starts nothing at all until a maintainer clicks "Approve workflows to
run" in it. That run doesn't get the keys either, so the steps are the same.)

1. If the pull request's branch is behind `master`, update it first. `master` requires that, and the update makes a new
   commit, which needs a run of its own. (CI also doesn't start for commits whose ci.yml is from before `pr/` branches.)
2. Review the changes, including those to the tests, the scripts and `.github`. The run gives the keys to the pull
   request's code, which could leak them, and a changed workflow could make a check pass without running the tests.
3. Fetch the latest commit of the pull request (#123 here), and compare its hash to that of the commit you reviewed:

   ```sh
   git fetch origin pull/123/head
   git rev-parse FETCH_HEAD
   ```

4. Push it to a branch of this repository whose name starts with `pr/`:

   ```sh
   git push --force origin FETCH_HEAD:refs/heads/pr/123
   ```

CI then runs with the keys, and since it's the same commit, its results appear in the pull request. Runs started with
"Run workflow" don't count, as GitHub ignores them for required checks. The builds and the packing run both there and in
the pull request itself, and have to pass in both. If a job fails for a reason that isn't the pull request's, re-run it
in the run where it failed, since a new run wouldn't make up for the failed one. A new commit in the pull request needs
all of the steps again. Delete the `pr/` branch afterwards.

#### Packing

`scripts/pack-paclet.sh <version>` packs `GitLink` with the libraries in `GitLink/LibraryResources` into
`build/paclet/GitLink-<version>.paclet`. Releases use dates as versions (`2026.12.17`), so that they are newer than the
paclets Wolfram Research released.

The paclet gets the unbuilt pages of `GitLink/Documentation` unless you pass the built documentation with
`--documentation build/documentation/Documentation`, as CI does. Releases need the built documentation.

#### Updating the dependencies

Change the versions and SHA-256 hashes at the top of [scripts/build-deps.sh](scripts/build-deps.sh), and update
[ThirdPartyLicenses](ThirdPartyLicenses), which the paclet includes: the versions, URLs and libgit2 changes in its
README.md, the license files, and the notices that `scripts/collect-notices.sh` collects from the sources.
`build-deps.sh` stops if they don't match the sources. CI caches the built dependencies by the hash of those files,
so it rebuilds them.

#### Updating the Wolfram Engine

CI takes the LibraryLink and MathLink headers and libraries from Wolfram Engine `WOLFRAM_SDK_VERSION` (set in
[ci.yml](.github/workflows/ci.yml)): on Linux from the Docker image `WOLFRAM_SDK_IMAGE`, which is pinned by digest, and
on macOS and Windows from the Wolfram Engine downloads, which `scripts/get-wolfram-sdk.sh` checks against the SHA-256 it
pins for each version and platform. It stops if a download doesn't match, or if no SHA-256 is pinned for the version.
Wolfram doesn't publish SHA-256 hashes of these files, so to add a version:

1. Download the two files from the URL that `get-wolfram-sdk.sh` uses, and compute their SHA-256:

       url='https://account.wolfram.com/dl/WolframEngine?downloadManager=false&includesDocumentation=false'
       curl -fL -o WolframEngine.dmg "${url}&version=<version>&platform=Mac"
       curl -fL -o WolframEngine.zip "${url}&version=<version>&platform=Windows"
       shasum -a 256 WolframEngine.dmg WolframEngine.zip

2. Check them. The .dmg's SHA-256 should be the one in Homebrew's
   [wolfram-engine cask](https://github.com/Homebrew/homebrew-cask/blob/main/Casks/w/wolfram-engine.rb) for that
   version (whose history has the older versions), which downloads the same file from another URL. Mount the .dmg
   (`hdiutil attach -readonly -nobrowse -mountpoint <directory> WolframEngine.dmg`) and check that the app the files
   come from is signed by Wolfram Research:

       codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "D2Y8ST33G6"' \
         "<directory>/Wolfram Engine.app/Contents/Resources/Wolfram Player.app"

   Nobody else publishes the SHA-256 of the .zip (winget's is of a different file), so check on Windows that the
   `setup.exe` in it is signed by Wolfram Research: in PowerShell, `Get-AuthenticodeSignature setup.exe` should show
   the status `Valid`, and `(Get-AuthenticodeSignature setup.exe).SignerCertificate.Subject` should name Wolfram
   Research, Inc. (`get-wolfram-sdk.sh` checks these signatures too, but they're no substitute for the SHA-256: they
   don't pin which build you get, and the setup-*.bin files that hold most of the Windows installation aren't signed.)
3. Add the two hashes to `pinnedSHA256` in `scripts/get-wolfram-sdk.sh`, and in ci.yml, set `WOLFRAM_SDK_VERSION` to
   the version and `WOLFRAM_SDK_IMAGE` to its image (`wolframresearch/wolframengine:<version>@sha256:<digest>`). CI's
   cache of the SDK is keyed by the script, the version and (on Linux) the image, so CI then gets the new SDK.

If a pinned SHA-256 stops matching, Wolfram has replaced the file (or someone has tampered with it): check the new file
in the same way before you change the hash. To build locally with a version that has no SHA-256 in the script, give the
SHA-256 of the download you checked in `WOLFRAM_SDK_SHA256`, as in
`WOLFRAM_SDK_SHA256=<SHA-256> scripts/get-wolfram-sdk.sh MacOSX-ARM64 build/wolfram-sdk/MacOSX-ARM64 14.3`. It can't
replace a SHA-256 that the script pins.
