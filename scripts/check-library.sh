#!/usr/bin/env bash
# Checks a built GitLink library without a Wolfram kernel: it must export the library functions and nothing else,
# depend only on system libraries (and MathLink), and run on the oldest systems GitLink supports.
#
# Usage: scripts/check-library.sh <SystemID> [library]
#
# The library defaults to the one in GitLink/LibraryResources/<SystemID>. (scripts/test-check-library.sh passes others.)
#
# Under pipefail, a command that stops reading its input early (grep -q, head, awk with exit) would make the command
# before it fail with SIGPIPE, and so the whole pipeline fail even when it matched. So pipes here end in commands
# that read all their input, such as grep >/dev/null.

set -euo pipefail

systemID="$1"
libraryArgument="${2:-}"
repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
directory="${repoRoot}/GitLink/LibraryResources/${systemID}"

# The newest glibc symbol version the Linux library may need (that of manylinux2014, i.e. CentOS 7), so that it loads on
# every system Wolfram 12.1-15 runs on.
maxGlibc=2.17
# The macOS versions the libraries must support (keep in sync with scripts/build-deps.sh).
macOSMinimum_MacOSX_ARM64=11.0
macOSMinimum_MacOSX_x86_64=10.13

fail() {
  echo "FAILED: $*" >&2
  exit 1
}

# Every function GitLink.wl loads must be exported.
expectedExports="$(grep -ohE 'glFunctionLoad\[(True|False), *"[A-Za-z]+"' "${repoRoot}/GitLink/Kernel/GitLink.wl" |
  sed -E 's/.*"([A-Za-z]+)"/\1/' | sort -u)"
expectedExports="$(printf '%s\nWolframLibrary_getVersion\nWolframLibrary_initialize\nWolframLibrary_uninitialize\n' \
  "${expectedExports}" | sort -u)"

checkExports() {
  local exports="$1"
  local missing
  missing="$(comm -23 <(echo "${expectedExports}") <(echo "${exports}" | sort -u))"
  [[ -z "${missing}" ]] || fail "functions not exported: ${missing//$'\n'/ }"
  local unexpected
  unexpected="$(echo "${exports}" | grep -vE '^(Git[A-Za-z]*|ToGitObject|WolframLibrary_[A-Za-z]+)$' || true)"
  [[ -z "${unexpected}" ]] || fail "unexpected exported symbols: $(echo "${unexpected}" | sed -n '1,20p' | tr '\n' ' ')"
  echo "Exports $(echo "${exports}" | wc -l | tr -d ' ') functions."
}

case "${systemID}" in
MacOSX-ARM64 | MacOSX-x86-64)
  library="${libraryArgument:-${directory}/gitLink.dylib}"
  [[ -f "${library}" ]] || fail "${library} not found"
  if [[ "${systemID}" == MacOSX-ARM64 ]]; then arch=arm64; minimum="${macOSMinimum_MacOSX_ARM64}"; else
    arch=x86_64
    minimum="${macOSMinimum_MacOSX_x86_64}"
  fi
  file "${library}"
  [[ "$(lipo -archs "${library}")" == "${arch}" ]] || fail "architectures are $(lipo -archs "${library}"), not ${arch}"
  minos="$(otool -l "${library}" | awk '/LC_BUILD_VERSION/ {b = 1} b && $1 == "minos" && m == "" {m = $2} END {print m}')"
  [[ -n "${minos}" ]] ||
    minos="$(otool -l "${library}" | awk '/LC_VERSION_MIN_MACOSX/ {b = 1} b && $1 == "version" && m == "" {m = $2} END {print m}')"
  echo "Minimum macOS: ${minos}"
  [[ "${minos}" == "${minimum}" ]] || fail "minimum macOS is ${minos}, not ${minimum}"
  # Code built for macOS 10.15 or later probes the stack with ___chkstk_darwin, which older systems don't have, so a
  # dependency built for a newer macOS would keep the library from loading there.
  if [[ "${systemID}" == MacOSX-x86-64 ]] &&
    nm -m -u "${library}" | grep -v '(weak' | grep '___chkstk_darwin' >/dev/null; then
    fail "imports ___chkstk_darwin, which macOS ${minimum} doesn't have"
  fi
  otool -L "${library}"
  unexpectedDependencies="$(otool -L "${library}" | tail -n +2 | awk '{print $1}' |
    grep -vE '^(/usr/lib/|/System/Library/Frameworks/|@rpath/mathlink\.framework/|@rpath/gitLink\.dylib$)' || true)"
  [[ -z "${unexpectedDependencies}" ]] || fail "unexpected dependencies: ${unexpectedDependencies}"
  checkExports "$(nm -gU "${library}" | awk '{print $3}' | sed 's/^_//')"
  ;;
Linux-x86-64)
  library="${libraryArgument:-${directory}/gitLink.so}"
  [[ -f "${library}" ]] || fail "${library} not found"
  file "${library}"
  readelf -d "${library}" | grep -E 'NEEDED|SONAME|RPATH|RUNPATH' || true
  # (Checked before the dependencies, as this is the clearer message when libstdc++ is one of them.)
  if objdump -T "${library}" | grep -E 'GLIBCXX|CXXABI' >/dev/null; then fail "depends on the shared C++ runtime"; fi
  unexpectedDependencies="$(readelf -d "${library}" | sed -nE 's/.*Shared library: \[(.*)\]/\1/p' |
    grep -vE '^(libc|libm|libdl|libpthread|librt|ld-linux-x86-64)\.so\.[0-9]+$' || true)"
  [[ -z "${unexpectedDependencies}" ]] || fail "unexpected dependencies: ${unexpectedDependencies//$'\n'/ }"
  newestGlibc="$(objdump -T "${library}" | grep -oE 'GLIBC_[0-9.]+' | sed 's/GLIBC_//' | sort -V | tail -n 1)"
  echo "Newest glibc symbol version: ${newestGlibc}"
  [[ "$(printf '%s\n%s\n' "${newestGlibc}" "${maxGlibc}" | sort -V | tail -n 1)" == "${maxGlibc}" ]] ||
    fail "needs glibc ${newestGlibc}, newer than ${maxGlibc}"
  # Undefined symbols must either come from versioned system libraries or be MathLink functions, which the kernel
  # provides when it loads the library.
  unresolved="$(nm -D --undefined-only "${library}" | awk '$1 == "U" && $2 !~ /@/ && $2 !~ /^ML/ {print $2}')"
  [[ -z "${unresolved}" ]] || fail "undefined symbols that nothing provides: ${unresolved//$'\n'/ }"
  echo "MathLink functions resolved by the kernel: $(nm -D --undefined-only "${library}" | awk '$2 ~ /^ML/' | wc -l)"
  checkExports "$(nm -D --defined-only "${library}" | awk '$2 == "T" {print $3}')"
  ;;
Windows-x86-64)
  library="${libraryArgument:-${directory}/gitLink.dll}"
  [[ -f "${library}" ]] || fail "${library} not found"
  dependencies="$(dumpbin //DEPENDENTS "${library}" | grep -iE '^\s+\S+\.dll$' | tr -d ' \r')"
  echo "Dependencies:"
  echo "${dependencies}"
  unexpectedDependencies="$(echo "${dependencies}" |
    grep -viE '^(ml64i[0-9]+\.dll|kernel32|user32|advapi32|ole32|rpcrt4|crypt32|winhttp|secur32|ws2_32|bcrypt|shlwapi|gdi32)(\.dll)?$' ||
    true)"
  [[ -z "${unexpectedDependencies}" ]] || fail "unexpected dependencies (the C runtime must be static): ${unexpectedDependencies//$'\n'/ }"
  checkExports "$(dumpbin //EXPORTS "${library}" | awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9A-F]+$/ && $3 ~ /^[0-9A-F]+$/ && NF >= 4 {print $4}' | tr -d '\r')"
  ;;
*)
  fail "unsupported SystemID ${systemID}"
  ;;
esac

echo "${systemID} library OK."
