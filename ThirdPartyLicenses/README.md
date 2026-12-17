# Third-party licenses

The GitLink library (`gitLink.dylib`, `gitLink.so` or `gitLink.dll` in the paclet's `LibraryResources`) has these libraries linked into it:

- **libgit2 1.9.8**, from https://github.com/libgit2/libgit2/archive/refs/tags/v1.9.8.tar.gz. Its license is in [libgit2.txt](libgit2.txt): GPL 2 with a linking exception, followed by the licenses of the code it bundles. The notices of its xdiff code, which libgit2.txt doesn't list, are in [libgit2-xdiff-notices.txt](libgit2-xdiff-notices.txt).
- **libssh2 1.11.1**, from https://github.com/libssh2/libssh2/releases/download/libssh2-1.11.1/libssh2-1.11.1.tar.gz. Its license is in [libssh2.txt](libssh2.txt) (BSD 3-clause). The notices in its source files, some of them under other licenses, are in [libssh2-notices.txt](libssh2-notices.txt).
- **OpenSSL 3.5.10**, from https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz. Its license is in [OpenSSL.txt](OpenSSL.txt) (Apache 2.0).

GitLink's build doesn't change libssh2 or OpenSSL. It changes libgit2's sources as follows:

- `src/libgit2/transports/local.c`: a fetch from a local repository skips the fetching repository's refs to trees and blobs, rather than failing with "object is not a committish".
- On Windows, `include/git2/common.h`: libgit2's functions aren't declared `__declspec(dllexport)`, so that `gitLink.dll` doesn't export them.
- On macOS, the `CMakeLists.txt` files: the include directories that libgit2 gives as `SYSTEM` are ordinary ones, so that other installed headers can't replace libgit2's own.

[scripts/build-deps.sh](https://github.com/Multihistory/GitLink/blob/master/scripts/build-deps.sh) downloads these sources, checks their SHA-256 hashes, makes these changes and builds the libraries. The source of GitLink, with that script, is at https://github.com/Multihistory/GitLink, where each release has a tag (`v<version>`).
