#!/usr/bin/env bash
# Checks that nothing in the given CMake build directories was compiled with headers from Homebrew (in /usr/local on
# Intel Macs, /opt/homebrew on Apple silicon) rather than from the macOS SDK and the dependencies built for GitLink.
# Homebrew's headers need not match the libraries GitLink links: on GitHub's Intel runners, libgit2 was once compiled
# with Homebrew's libssh2.h while linking the libssh2 of scripts/build-deps.sh.
#
# Usage: scripts/check-headers.sh <build directory>...
#
# It reads the dependency files the compiler writes next to each object file (CMakeFiles/<target>.dir/**/*.o.d),
# which CMake 3.20 or later keeps with the Makefile generators, and fails if there are none.

set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "Usage: scripts/check-headers.sh <build directory>..." >&2
  exit 1
fi

depfiles="$(find "$@" -type f -path '*/CMakeFiles/*' -name '*.d' | wc -l | tr -d ' ')"
if [[ "${depfiles}" -eq 0 ]]; then
  echo "FAILED: no compiler dependency files in $*, so the headers used can't be checked." >&2
  exit 1
fi

# Each dependency is a path at the start of a line or after whitespace, but not after an escaped space ("\ "), which
# is part of a path.
homebrew='(^|(^|[^\\])[[:space:]]+)(/usr/local|/opt/homebrew)/'
status=0
files="$(grep -rlE --include='*.d' "${homebrew}" "$@")" || status=$?
if [[ ${status} -eq 0 ]]; then
  echo "FAILED: these were compiled with headers from Homebrew:" >&2
  echo "${files}" >&2
  echo "The headers:" >&2
  grep -rhoE --include='*.d' "${homebrew}(\\\\[[:space:]]|[^[:space:]])+" "$@" | sed -E 's/^.?[[:space:]]+//' |
    sort -u >&2
  exit 1
elif [[ ${status} -ne 1 ]]; then
  echo "FAILED: could not read the dependency files in $*." >&2
  exit 1
fi
echo "No headers from Homebrew in the ${depfiles} files compiled in $*."
