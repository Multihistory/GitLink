#!/usr/bin/env bash
# Packs GitLink into a .paclet file, without needing a Wolfram kernel.
#
# Usage: scripts/pack-paclet.sh <version> [output directory] [--require-all-platforms]
#
# The paclet gets the Kernel, Documentation and LibraryResources directories of GitLink/, GitLink/PacletInfo.m
# with the given version, and the licenses: COPYING.md and ThirdPartyLicenses. With --require-all-platforms, it fails
# unless LibraryResources has the libraries of all the supported platforms. Like CreatePacletArchive, it puts everything
# in a GitLink-<version> directory in the archive.

set -euo pipefail

version="$1"
output="${2:-build/paclet}"
requireAll="${3:-}"

supportedSystemIDs=(MacOSX-ARM64 MacOSX-x86-64 Linux-x86-64 Windows-x86-64)

if [[ ! "${version}" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  echo "The paclet version must be numbers separated by dots, not ${version}." >&2
  exit 1
fi

repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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
cp -R "${repoRoot}/GitLink/Kernel" "${repoRoot}/GitLink/Documentation" "${repoRoot}/GitLink/LibraryResources" \
  "${paclet}/"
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
