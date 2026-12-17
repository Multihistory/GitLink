#!/usr/bin/env bash
# Builds the static libraries GitLink links against: OpenSSL, libssh2 and libgit2.
#
# Usage: scripts/build-deps.sh [SystemID]
#
# SystemID is one of MacOSX-ARM64, MacOSX-x86-64, Linux-x86-64 or Windows-x86-64, and defaults to the current system.
# On macOS, either Mac SystemID can be built on either kind of Mac. On Windows, run this from Git Bash after setting
# up the MSVC environment (vcvars64.bat), with Strawberry Perl installed.
#
# The libraries are installed to build/deps/<SystemID>. The sources are downloaded to build/downloads, and their
# SHA-256 hashes are checked. On macOS, they're built with the headers of the SDK and of each other only, not those of
# Homebrew, and scripts/check-headers.sh checks that they were (this needs CMake 3.23 or later).

set -euo pipefail

# Dependency versions. To update one, change its version and hash.
OPENSSL_VERSION=3.5.10 # The latest LTS release.
OPENSSL_SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
LIBSSH2_VERSION=1.11.1
LIBSSH2_SHA256=d9ec76cbe34db98eec3539fe2c899d26b0c837cb3eb466a56b0f109cabf658f7
LIBGIT2_VERSION=1.9.8
LIBGIT2_SHA256=392a850a06ae1810364c0bbdf0c7c25c969a0b9191455a44c256b8c65d4fa4ff

# The oldest macOS versions the libraries support. (10.13 is the oldest deployment target that current Xcode supports;
# see HowToBuild.md.)
MACOS_X86_64_DEPLOYMENT_TARGET=10.13
MACOS_ARM64_DEPLOYMENT_TARGET=11.0

repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

defaultSystemID() {
  case "$(uname -s)" in
  Darwin)
    if [[ "$(uname -m)" == arm64 ]]; then echo MacOSX-ARM64; else echo MacOSX-x86-64; fi
    ;;
  Linux) echo Linux-x86-64 ;;
  MINGW* | MSYS* | CYGWIN*) echo Windows-x86-64 ;;
  *)
    echo "Unsupported system $(uname -s)." >&2
    exit 1
    ;;
  esac
}

systemID="${1:-$(defaultSystemID)}"
jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"

downloads="${repoRoot}/build/downloads"
sources="${repoRoot}/build/deps-src/${systemID}"
prefix="${repoRoot}/build/deps/${systemID}"

cmakeArgs=(
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX="${prefix}"
  -DCMAKE_PREFIX_PATH="${prefix}"
  -DCMAKE_INSTALL_LIBDIR=lib
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  -DBUILD_SHARED_LIBS=OFF
)

case "${systemID}" in
MacOSX-ARM64)
  opensslTarget=darwin64-arm64-cc
  export MACOSX_DEPLOYMENT_TARGET="${MACOS_ARM64_DEPLOYMENT_TARGET}"
  archFlags=(-mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET}") # The OpenSSL target sets the architecture.
  cmakeArgs+=(-DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET}")
  libgit2HTTPS=SecureTransport
  ;;
MacOSX-x86-64)
  opensslTarget=darwin64-x86_64-cc
  export MACOSX_DEPLOYMENT_TARGET="${MACOS_X86_64_DEPLOYMENT_TARGET}"
  archFlags=(-mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET}")
  cmakeArgs+=(-DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET}")
  libgit2HTTPS=SecureTransport
  ;;
Linux-x86-64)
  opensslTarget=linux-x86_64
  archFlags=(-fPIC)
  libgit2HTTPS=OpenSSL
  ;;
Windows-x86-64)
  opensslTarget=VC-WIN64A
  archFlags=()
  # Link the static C runtime (/MT), as the GitLink library does.
  cmakeArgs+=(-G "NMake Makefiles" -DCMAKE_POLICY_DEFAULT_CMP0091=NEW -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded)
  libgit2HTTPS=WinHTTP
  ;;
*)
  echo "Unsupported SystemID ${systemID}." >&2
  exit 1
  ;;
esac

if [[ "${systemID}" == MacOSX-* ]]; then
  # Build with only the macOS SDK and what is built here, not with Homebrew's headers or libraries (in /usr/local on
  # Intel Macs: on GitHub's Intel runners, libgit2 was compiled with Homebrew's libssh2.h). So ignore the search paths
  # and flags of the environment, have pkg-config and CMake look only here, and put the headers built here first: as
  # -I, they come before the -I/usr/local/include that Apple clang adds after the others, and before the -isystem
  # directories CMake adds. (CMAKE_C_FLAGS adds to the -arch and -mmacosx-version-min flags of CMAKE_OSX_ARCHITECTURES
  # and CMAKE_OSX_DEPLOYMENT_TARGET.) checkHeaders then checks which headers the compiler used, in the dependency files
  # that CMake's Makefile generator keeps.
  unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH CFLAGS CXXFLAGS CPPFLAGS LDFLAGS \
    PKG_CONFIG_PATH
  export PKG_CONFIG_LIBDIR="${prefix}/lib/pkgconfig"
  # The shell gets CMAKE_C_FLAGS as they are, so the directory is quoted: its path may contain spaces. (Not single
  # quotes, but OpenSSL can't be built in such a path anyway.)
  cmakeArgs+=(-G "Unix Makefiles" -DCMAKE_IGNORE_PREFIX_PATH="/usr/local;/opt/homebrew"
    -DCMAKE_C_FLAGS="-I'${prefix}/include'")
fi

# checkHeaders <build directory>...: on macOS, checks that nothing was compiled with Homebrew's headers.
checkHeaders() {
  if [[ "${systemID}" == MacOSX-* ]]; then "${repoRoot}/scripts/check-headers.sh" "$@"; fi
}

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d ' ' -f 1; else shasum -a 256 "$1" | cut -d ' ' -f 1; fi
}

# fetch <url> <file name> <sha256>: downloads a source archive if needed, and checks its hash.
fetch() {
  local url="$1" file="${downloads}/$2" expected="$3"
  mkdir -p "${downloads}"
  if [[ ! -f "${file}" ]] || [[ "$(sha256 "${file}")" != "${expected}" ]]; then
    echo "Downloading ${url}..."
    # (The curl of manylinux2014 is too old for --retry-connrefused. grep reads all of the help: with grep -q, curl
    # could die with SIGPIPE, which pipefail would take for no match.)
    local retry=(--retry 5)
    if curl --help all 2>/dev/null | grep -- --retry-connrefused >/dev/null; then retry+=(--retry-connrefused); fi
    curl -fsSL "${retry[@]}" -o "${file}.part" "${url}"
    mv "${file}.part" "${file}"
  fi
  local actual
  actual="$(sha256 "${file}")"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "SHA-256 of ${file} is ${actual}, expected ${expected}." >&2
    exit 1
  fi
}

# unpack <file name> <directory> [tar options]: unpacks a source archive into a fresh directory.
unpack() {
  rm -rf "${sources:?}/$2"
  mkdir -p "${sources}/$2"
  tar -xzf "${downloads}/$1" -C "${sources}/$2" --strip-components 1 "${@:3}"
}

# checkLicense <copy> <command>...: checks that ThirdPartyLicenses/<copy>, which pack-paclet.sh puts into the paclet,
# is what the command prints for the unpacked sources (a license file, or the notices in their source files), so
# that it's updated with them.
checkLicense() {
  local copy="${repoRoot}/ThirdPartyLicenses/$1"
  shift
  if [[ ! -f "${copy}" ]] || ! cmp -s <("$@" | tr -d '\r') <(tr -d '\r' <"${copy}"); then
    echo "${copy#"${repoRoot}/"} doesn't match the sources: update it with the output of $*, as the paclet must" \
      "include it." >&2
    exit 1
  fi
}

# ThirdPartyLicenses/README.md, which the paclet includes, names the versions.
for dependency in "libgit2 ${LIBGIT2_VERSION}" "libssh2 ${LIBSSH2_VERSION}" "OpenSSL ${OPENSSL_VERSION}"; do
  if ! grep -qF "**${dependency}**" "${repoRoot}/ThirdPartyLicenses/README.md"; then
    echo "ThirdPartyLicenses/README.md doesn't name ${dependency}: update it." >&2
    exit 1
  fi
done

rm -rf "${prefix:?}"
mkdir -p "${prefix}" "${sources}"

echo "=== OpenSSL ${OPENSSL_VERSION} for ${systemID}"
fetch "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz" \
  "openssl-${OPENSSL_VERSION}.tar.gz" "${OPENSSL_SHA256}"
unpack "openssl-${OPENSSL_VERSION}.tar.gz" openssl
checkLicense OpenSSL.txt cat "${sources}/openssl/LICENSE.txt"
(
  cd "${sources}/openssl"
  # no-autoload-config: GitLink's OpenSSL never reads an openssl.cnf, which could load other code (and whose
  # location, OPENSSLDIR, is a fixed path on the user's machine).
  opensslOptions=(no-shared no-module no-engine no-dso no-legacy no-autoload-config no-tests no-docs no-ui-console
    --libdir=lib)
  if [[ "${systemID}" == Windows-x86-64 ]]; then
    # OpenSSL needs a native Windows Perl (not the MSYS one from Git Bash), and no-asm avoids needing NASM.
    perl="${STRAWBERRY_PERL:-/c/Strawberry/perl/bin/perl.exe}"
    "${perl}" Configure "${opensslTarget}" "${opensslOptions[@]}" no-asm \
      --prefix="$(cygpath -w "${prefix}")" # OPENSSLDIR keeps its default, %CommonProgramFiles%\SSL.
    nmake build_libs
    nmake install_dev
  else
    # On Linux, look for the system certificates where most distributions keep them. GitLink also looks in other
    # places at run time (see src/interface/gitLink.cpp). (macOS uses the system's TLS, not OpenSSL's certificates.)
    ./Configure "${opensslTarget}" "${opensslOptions[@]}" "${archFlags[@]}" \
      --prefix="${prefix}" --openssldir=/etc/ssl
    make -j"${jobs}" build_libs
    make install_dev
  fi
)

echo "=== libssh2 ${LIBSSH2_VERSION} for ${systemID}"
fetch "https://github.com/libssh2/libssh2/releases/download/libssh2-${LIBSSH2_VERSION}/libssh2-${LIBSSH2_VERSION}.tar.gz" \
  "libssh2-${LIBSSH2_VERSION}.tar.gz" "${LIBSSH2_SHA256}"
unpack "libssh2-${LIBSSH2_VERSION}.tar.gz" libssh2
checkLicense libssh2.txt cat "${sources}/libssh2/COPYING"
checkLicense libssh2-notices.txt "${repoRoot}/scripts/collect-notices.sh" "${sources}/libssh2" src
cmake -S "${sources}/libssh2" -B "${sources}/libssh2/build" "${cmakeArgs[@]}" \
  -DBUILD_STATIC_LIBS=ON \
  -DCRYPTO_BACKEND=OpenSSL \
  -DOPENSSL_ROOT_DIR="${prefix}" \
  -DOPENSSL_USE_STATIC_LIBS=TRUE \
  -DOPENSSL_MSVC_STATIC_RT=TRUE \
  -DENABLE_ZLIB_COMPRESSION=OFF \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_TESTING=OFF
cmake --build "${sources}/libssh2/build" --parallel "${jobs}"
checkHeaders "${sources}/libssh2/build"
cmake --install "${sources}/libssh2/build"

echo "=== libgit2 ${LIBGIT2_VERSION} for ${systemID}"
fetch "https://github.com/libgit2/libgit2/archive/refs/tags/v${LIBGIT2_VERSION}.tar.gz" \
  "libgit2-${LIBGIT2_VERSION}.tar.gz" "${LIBGIT2_SHA256}"
# Skip the tests, which have symbolic links that Git Bash can't create on Windows.
unpack "libgit2-${LIBGIT2_VERSION}.tar.gz" libgit2 --exclude '*/tests'
checkLicense libgit2.txt cat "${sources}/libgit2/COPYING"
checkLicense libgit2-xdiff-notices.txt "${repoRoot}/scripts/collect-notices.sh" "${sources}/libgit2" deps/xdiff
# Fix a libgit2 bug: fetching over the local transport fails with "object is not a committish" when the fetching
# repository has a ref to a tree or blob (or a tag of one) that the remote also has, because the check compares the
# error code to an error class. (ThirdPartyLicenses/README.md lists the changes made to libgit2.)
sed -i.orig 's/if (error == GIT_ENOTFOUND || error == GIT_ERROR_INVALID) {/if (error == GIT_ENOTFOUND || error == GIT_EPEEL || error == GIT_EINVALIDSPEC) {/' \
  "${sources}/libgit2/src/libgit2/transports/local.c"
if ! grep -q 'error == GIT_EPEEL || error == GIT_EINVALIDSPEC' "${sources}/libgit2/src/libgit2/transports/local.c"; then
  echo "Could not patch libgit2's transports/local.c." >&2
  exit 1
fi
rm -f "${sources}/libgit2/src/libgit2/transports/local.c.orig"
if [[ "${systemID}" == Windows-x86-64 ]]; then
  # With MSVC, libgit2 declares its API __declspec(dllexport) even in a static build, which would make gitLink.dll
  # export all of libgit2. (The other platforms hide them with the linker.)
  sed -i.orig 's/__declspec(dllexport) type __cdecl/type __cdecl/' "${sources}/libgit2/include/git2/common.h"
  if grep -q 'dllexport' "${sources}/libgit2/include/git2/common.h"; then
    echo "Could not remove __declspec(dllexport) from libgit2's common.h." >&2
    exit 1
  fi
  rm -f "${sources}/libgit2/include/git2/common.h.orig"
fi
if [[ "${systemID}" == MacOSX-* ]]; then
  # libgit2 gives some targets its own headers and those of its bundled dependencies as SYSTEM (-isystem) directories,
  # which come after the -I/usr/local/include that Apple clang adds, so Homebrew's git2 and pcre2 headers would replace
  # them (as they did for xdiff on GitHub's Intel runners). Make them ordinary -I directories.
  find "${sources}/libgit2" -name CMakeLists.txt -exec \
    sed -i.orig -E 's/target_include_directories\(([A-Za-z0-9_]+) SYSTEM /target_include_directories(\1 /' {} +
  find "${sources}/libgit2" -name 'CMakeLists.txt.orig' -delete
  if grep -rqE 'target_include_directories\([A-Za-z0-9_]+ SYSTEM' --include=CMakeLists.txt "${sources}/libgit2"; then
    echo "Could not remove SYSTEM from libgit2's include directories." >&2
    exit 1
  fi
fi
libgit2Args=(
  -DBUILD_TESTS=OFF
  -DBUILD_CLI=OFF
  -DBUILD_EXAMPLES=OFF
  -DBUILD_FUZZERS=OFF
  -DUSE_SSH=libssh2
  -DUSE_HTTPS="${libgit2HTTPS}"
  -DUSE_SHA1=CollisionDetection
  -DUSE_BUNDLED_ZLIB=ON
  -DREGEX_BACKEND=builtin
  -DUSE_HTTP_PARSER=builtin
  -DUSE_GSSAPI=OFF
  -DOPENSSL_ROOT_DIR="${prefix}"
  -DOPENSSL_USE_STATIC_LIBS=TRUE
)
if [[ "${systemID}" == Windows-x86-64 ]]; then
  libgit2Args+=(-DSTATIC_CRT=ON)
else
  libgit2Args+=(-DUSE_NTLMCLIENT=OFF)
fi
PKG_CONFIG_PATH="${prefix}/lib/pkgconfig" cmake -S "${sources}/libgit2" -B "${sources}/libgit2/build" \
  "${cmakeArgs[@]}" "${libgit2Args[@]}"
cmake --build "${sources}/libgit2/build" --parallel "${jobs}"
checkHeaders "${sources}/libgit2/build"
# In particular, libgit2's SSH transport must have been compiled with the libssh2 built here. (The dependency files
# write a space in a path as "\ ".)
if [[ "${systemID}" == MacOSX-* ]] && ! grep -rF --include='*.d' \
  "$(printf '%s' "${prefix}/include/libssh2.h" | sed 's/ /\\ /g')" "${sources}/libgit2/build" >/dev/null; then
  echo "libgit2 wasn't compiled with ${prefix}/include/libssh2.h." >&2
  exit 1
fi
cmake --install "${sources}/libgit2/build"

cat >"${prefix}/versions.txt" <<EOF
OpenSSL ${OPENSSL_VERSION}
libssh2 ${LIBSSH2_VERSION}
libgit2 ${LIBGIT2_VERSION} (HTTPS: ${libgit2HTTPS})
EOF
echo "=== Installed to ${prefix}:"
cat "${prefix}/versions.txt"
