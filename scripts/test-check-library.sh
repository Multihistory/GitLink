#!/usr/bin/env bash
# Checks that scripts/check-library.sh still rejects the libraries its checks are for, so that a check that can never
# fire doesn't go unnoticed. Needs a C compiler, but no Wolfram kernel.
#
# Usage: scripts/test-check-library.sh <SystemID>
#
# MacOSX-x86-64: a library that imports ___chkstk_darwin. Linux-x86-64: the system's libstdc++, which has GLIBCXX
# symbols. In both, the offending symbol is followed by hundreds of kilobytes of others, so that a check that stops
# reading at the first match (which under pipefail fails the pipeline with SIGPIPE, see check-library.sh) is caught.

set -euo pipefail

systemID="$1"
repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/test-check-library.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

# expect <ok | failure message> <library>: checks that check-library.sh accepts the library, or rejects it with the
# message.
expect() {
  local expected="$1" library="$2" output status=0
  output="$("${repoRoot}/scripts/check-library.sh" "${systemID}" "${library}" 2>&1)" || status=$?
  if [[ "${expected}" == ok ]]; then
    if [[ ${status} -ne 0 ]]; then
      echo "${output}"
      echo "FAILED: check-library.sh rejects ${library}, which it should accept." >&2
      exit 1
    fi
    echo "check-library.sh accepts ${library}."
  else
    if [[ ${status} -eq 0 ]] || ! grep -F "FAILED: ${expected}" <<<"${output}" >/dev/null; then
      echo "${output}"
      echo "FAILED: check-library.sh doesn't reject ${library} with \"${expected}\"." >&2
      exit 1
    fi
    echo "check-library.sh rejects ${library}: ${expected}"
  fi
}

case "${systemID}" in
MacOSX-x86-64)
  # A stand-in for the library that check-library.sh accepts: it exports the functions GitLink.wl loads, and imports
  # thousands of functions (looked up when it's loaded, and never called) whose names sort after ___chkstk_darwin.
  {
    grep -ohE 'glFunctionLoad\[(True|False), *"[A-Za-z]+"' "${repoRoot}/GitLink/Kernel/GitLink.wl" |
      sed -E 's/.*"([A-Za-z]+)"/\1/' | sort -u
    printf '%s\n' WolframLibrary_getVersion WolframLibrary_initialize WolframLibrary_uninitialize
  } | sed -E 's/.*/int &(void) { return 0; }/' >"${work}/exports.c"
  {
    for ((i = 0; i < 3000; i++)); do printf 'int selfTestImport%04d(void);\n' "${i}"; done
    printf '__attribute__((visibility("hidden"))) int selfTestImports(void) {\n  return 0'
    for ((i = 0; i < 3000; i++)); do printf ' + selfTestImport%04d()' "${i}"; done
    printf ';\n}\n'
  } >"${work}/imports.c"
  # A function with a large stack frame: built for macOS 10.15 or later, it probes the stack with ___chkstk_darwin.
  cat >"${work}/stack.c" <<'EOF'
#include <string.h>
__attribute__((visibility("hidden"))) int selfTestStack(int n) {
  volatile char buffer[1 << 16];
  memset((char *)buffer, n, sizeof buffer);
  return buffer[n & 0xffff];
}
EOF
  # buildLibrary <macOS version for stack.c> <library>
  buildLibrary() {
    mkdir -p "$(dirname "$2")"
    cc -arch x86_64 -mmacosx-version-min="$1" -O2 -c "${work}/stack.c" -o "${work}/stack.o"
    # (-w: the linker warns that stack.o is for a newer macOS, which is the point.)
    cc -arch x86_64 -mmacosx-version-min=10.13 -dynamiclib -install_name @rpath/gitLink.dylib -Wl,-w \
      -Wl,-undefined,dynamic_lookup "${work}/exports.c" "${work}/imports.c" "${work}/stack.o" -o "$2"
  }
  buildLibrary 10.13 "${work}/good/gitLink.dylib"
  expect ok "${work}/good/gitLink.dylib"
  buildLibrary 10.15 "${work}/chkstk/gitLink.dylib"
  expect "imports ___chkstk_darwin" "${work}/chkstk/gitLink.dylib"
  ;;
Linux-x86-64)
  expect "depends on the shared C++ runtime" "$(g++ -print-file-name=libstdc++.so.6)"
  ;;
*)
  echo "Nothing to test for ${systemID}."
  ;;
esac
