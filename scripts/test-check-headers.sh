#!/usr/bin/env bash
# Checks that scripts/check-headers.sh finds the Homebrew headers in made-up compiler dependency files, and only those:
# not paths that merely contain /usr/local, nor ones that follow an escaped space (as in a build in a directory whose
# name has spaces). Needs no compiler.
#
# Usage: scripts/test-check-headers.sh

set -euo pipefail

repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/test-check-headers.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

sdk=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk

# depfile <build directory> <dependency>...: writes a dependency file as clang does, one dependency per line.
depfile() {
  local directory="$1/CMakeFiles/test.dir/src"
  shift
  mkdir -p "${directory}"
  {
    printf 'CMakeFiles/test.dir/src/a.c.o: \\\n'
    printf '  %s \\\n' "$@"
    printf '  %s\n' "${sdk}/usr/include/stdio.h"
  } >"${directory}/a.c.o.d"
}

# expect <ok | Homebrew header> <build directory>: checks that check-headers.sh accepts the build directory, or rejects
# it and names the header.
expect() {
  local expected="$1" directory="$2" output status=0
  output="$("${repoRoot}/scripts/check-headers.sh" "${directory}" 2>&1)" || status=$?
  if [[ "${expected}" == ok ]]; then
    if [[ ${status} -ne 0 ]]; then
      echo "${output}"
      echo "FAILED: check-headers.sh rejects ${directory}, which it should accept." >&2
      exit 1
    fi
    echo "check-headers.sh accepts ${directory}."
  else
    if [[ ${status} -eq 0 ]] || ! grep -Fx -- "${expected}" <<<"${output}" >/dev/null; then
      echo "${output}"
      echo "FAILED: check-headers.sh doesn't reject ${directory} for ${expected}." >&2
      exit 1
    fi
    echo "check-headers.sh rejects ${directory}: ${expected}"
  fi
}

depfile "${work}/clean" "/Users/me/src/GitLink/build/deps/MacOSX-x86-64/include/libssh2.h" \
  "/Users/me/usr/local/include/a.h" '/Users/me/My\ Projects/GitLink/src/a.c' \
  '/Users/me/backup\ /usr/local/include/b.h' "${sdk}/usr/local/include/c.h"
expect ok "${work}/clean"

depfile "${work}/usr-local" /usr/local/include/libssh2.h
expect /usr/local/include/libssh2.h "${work}/usr-local"

depfile "${work}/opt-homebrew" '/Users/me/My\ Projects/a.h' '/opt/homebrew/Cellar/open\ ssl/include/openssl/ssl.h'
expect '/opt/homebrew/Cellar/open\ ssl/include/openssl/ssl.h' "${work}/opt-homebrew"

# On the first line, after the object file.
mkdir -p "${work}/first-line/CMakeFiles/test.dir"
printf 'CMakeFiles/test.dir/a.c.o: /usr/local/include/zlib.h\n' >"${work}/first-line/CMakeFiles/test.dir/a.c.o.d"
expect /usr/local/include/zlib.h "${work}/first-line"

mkdir -p "${work}/empty/CMakeFiles"
expect "FAILED: no compiler dependency files in ${work}/empty, so the headers used can't be checked." "${work}/empty"
