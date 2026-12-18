#!/usr/bin/env bash
# Packs GitLink into a .paclet file, without needing a Wolfram kernel.
#
# Usage: scripts/pack-paclet.sh <version> [output directory] [--require-all-platforms] [--documentation <directory>]
#
# The paclet gets the Kernel, Documentation and LibraryResources directories of GitLink/, GitLink/PacletInfo.m
# with the given version, and the licenses: COPYING.md and ThirdPartyLicenses. With --require-all-platforms, it fails
# unless LibraryResources has the libraries of all the supported platforms. With --documentation, the paclet gets the
# given directory of built documentation, which scripts/build-docs.wls writes to build/documentation/Documentation,
# instead of the unbuilt pages of GitLink/Documentation. Like CreatePacletArchive, it puts everything in a
# GitLink-<version> directory in the archive.

set -euo pipefail

version=""
output=""
requireAll=""
documentation=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --require-all-platforms)
      requireAll="$1"
      shift
      ;;
    --documentation)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "--documentation needs a directory." >&2
        exit 1
      fi
      documentation="$2"
      shift 2
      ;;
    -*)
      echo "Unknown option $1." >&2
      exit 1
      ;;
    *)
      if [[ -z "${version}" ]]; then
        version="$1"
      elif [[ -z "${output}" ]]; then
        output="$1"
      else
        echo "Unexpected argument $1." >&2
        exit 1
      fi
      shift
      ;;
  esac
done
output="${output:-build/paclet}"

supportedSystemIDs=(MacOSX-ARM64 MacOSX-x86-64 Linux-x86-64 Windows-x86-64)

if [[ ! "${version}" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  echo "The paclet version must be numbers separated by dots, not ${version}." >&2
  exit 1
fi

repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

documentationSource="${repoRoot}/GitLink/Documentation"
if [[ -n "${documentation}" ]]; then
  # Built documentation has a search index, and its pages no longer use the authoring style sheets.
  if [[ ! -d "${documentation}" ]]; then
    echo "The documentation directory ${documentation} doesn't exist." >&2
    exit 1
  fi
  if [[ -z "$(find "${documentation}/English/SearchIndex" -type f -print -quit 2>/dev/null)" ]]; then
    echo "${documentation} isn't built documentation: it has no search index (English/SearchIndex)." >&2
    exit 1
  fi
  if grep -rlE --include='*.nb' '(Function|Guide)PageStyles\.nb' "${documentation}" >/dev/null; then
    echo "${documentation} has pages that aren't built." >&2
    exit 1
  fi
  documentationSource="$(cd "${documentation}" && pwd)"
  echo "Documentation: ${documentation} (built)"
else
  echo "Documentation: GitLink/Documentation (not built)"
fi

mkdir -p "${output}"
output="$(cd "${output}" && pwd)"

for systemID in "${supportedSystemIDs[@]}"; do
  library=""
  if [[ -d "${repoRoot}/GitLink/LibraryResources/${systemID}" ]]; then
    library="$(find "${repoRoot}/GitLink/LibraryResources/${systemID}" -name 'gitLink.*' -print -quit)"
  fi
  if [[ -n "${library}" ]]; then
    echo "${systemID}: ${library#"${repoRoot}/"}"
  elif [[ "${requireAll}" == --require-all-platforms ]]; then
    echo "The library for ${systemID} is missing." >&2
    exit 1
  else
    echo "${systemID}: missing (the paclet won't work there)"
  fi
done

staging="$(mktemp -d)"
trap 'rm -rf "${staging}"' EXIT
paclet="${staging}/GitLink-${version}"
mkdir -p "${paclet}"
cp -R "${repoRoot}/GitLink/Kernel" "${repoRoot}/GitLink/LibraryResources" "${paclet}/"
cp -R "${documentationSource}" "${paclet}/Documentation"
# The licenses of GitLink and of the libraries linked into its library, which must go with the library.
cp -R "${repoRoot}/COPYING.md" "${repoRoot}/ThirdPartyLicenses" "${paclet}/"
# Only replace the Version field, not MathematicaVersion.
sed -E "s/([[:space:],[])Version -> \"[^\"]*\"/\1Version -> \"${version}\"/" "${repoRoot}/GitLink/PacletInfo.m" \
  >"${paclet}/PacletInfo.m"
if ! grep -qE "[[:space:],[]Version -> \"${version}\"" "${paclet}/PacletInfo.m" ||
  ! grep -q 'MathematicaVersion -> "12.1+"' "${paclet}/PacletInfo.m"; then
  echo "Could not set the version in PacletInfo.m." >&2
  exit 1
fi
find "${paclet}" -name '.*' -exec rm -rf {} +

file="${output}/GitLink-${version}.paclet"
rm -f "${file}"
(cd "${staging}" && zip -q -r -X -9 "${file}" "GitLink-${version}")
echo "Packed ${file}"
