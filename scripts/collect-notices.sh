#!/usr/bin/env bash
# Prints the copyright notices and licenses in the source files of a dependency, which its license file doesn't
# have in full: the first comment of each file that mentions a copyright, as it appears there, with the files that
# have it. ThirdPartyLicenses has the output for the files built into the GitLink library, and build-deps.sh checks
# that it's up to date.
#
# Usage: scripts/collect-notices.sh <source directory> <subdirectory>...

set -euo pipefail

root="$1"
shift
cd "${root}"
files=()
for directory in "$@"; do
  while IFS= read -r file; do
    files+=("${file}")
  done < <(find "${directory}" -maxdepth 1 -type f \( -name '*.c' -o -name '*.h' \) | LC_ALL=C sort)
done

echo "Copyright notices and licenses in the source files of $(basename "${root}") ($*), as they appear there."
LC_ALL=C awk '
  # The first /* ... */ comment of each file that mentions a copyright.
  FNR == 1 { inComment = 0; done = 0; text = "" }
  done { next }
  !inComment && /\/\*/ { inComment = 1; text = "" }
  inComment {
    text = text $0 "\n"
    if (/\*\//) {
      inComment = 0
      if (tolower(text) ~ /copyright/) {
        done = 1
        if (!(text in filesOf)) { order[++count] = text; filesOf[text] = FILENAME }
        else filesOf[text] = filesOf[text] ", " FILENAME
      }
    }
  }
  END {
    for (i = 1; i <= count; i++) printf "\n==== %s\n\n%s", filesOf[order[i]], order[i]
  }
' "${files[@]}"
