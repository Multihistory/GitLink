#!/usr/bin/env bash
# Extracts the LibraryLink and MathLink headers and libraries GitLink is built with from the official Wolfram Engine
# download, for building without a Wolfram installation (as in CI). These files can't be committed to this repository.
#
# Usage: scripts/get-wolfram-sdk.sh <SystemID> <destination> [Wolfram Engine version]
#
# The destination gets the same layout as a Wolfram installation (SystemFiles/IncludeFiles/C and
# SystemFiles/Links/MathLink/DeveloperKit/<SystemID>/CompilerAdditions), so pass it to CMake as WOLFRAM_INSTALLATION.
#
# Linux needs Docker (the files are taken from the wolframresearch/wolframengine image). macOS downloads the .dmg.
# Windows downloads and silently installs the Engine (in Git Bash, as administrator), then copies the files.

set -euo pipefail

systemID="$1"
destination="$2"
version="${3:-15.0}"

includeFiles=SystemFiles/IncludeFiles/C
compilerAdditions="SystemFiles/Links/MathLink/DeveloperKit/${systemID}/CompilerAdditions"

# copySDK <Wolfram installation>: copies the needed files to the destination.
copySDK() {
  local installation="$1"
  rm -rf "${destination:?}"
  mkdir -p "${destination}/${includeFiles}" "${destination}/${compilerAdditions}"
  cp -R "${installation}/${includeFiles}/." "${destination}/${includeFiles}/"
  cp -R "${installation}/${compilerAdditions}/." "${destination}/${compilerAdditions}/"
}

download() {
  local platform="$1" output="$2"
  curl -fL --retry 5 --retry-connrefused -o "${output}" \
    "https://account.wolfram.com/dl/WolframEngine?version=${version}&platform=${platform}&downloadManager=false&includesDocumentation=false"
}

work="$(mktemp -d)"
cleanup() {
  if [[ -d "${work}/mount" ]]; then hdiutil detach -force "${work}/mount" >/dev/null 2>&1 || true; fi
  rm -rf "${work}"
}
trap cleanup EXIT

case "${systemID}" in
Linux-x86-64)
  image="wolframresearch/wolframengine:${version}"
  docker pull --quiet "${image}"
  installation="$(docker run --rm --entrypoint /bin/sh "${image}" -c \
    'ls -d /usr/local/Wolfram/*/*/SystemFiles/IncludeFiles/C | head -n 1 | sed "s|/SystemFiles/IncludeFiles/C\$||"')"
  if [[ -z "${installation}" ]]; then
    echo "Could not find a Wolfram installation in ${image}." >&2
    exit 1
  fi
  echo "Wolfram installation in ${image}: ${installation}"
  container="$(docker create "${image}")"
  mkdir -p "${work}/installation/SystemFiles/IncludeFiles" "$(dirname "${work}/installation/${compilerAdditions}")"
  docker cp "${container}:${installation}/${includeFiles}" "${work}/installation/SystemFiles/IncludeFiles/"
  docker cp "${container}:${installation}/${compilerAdditions}" "$(dirname "${work}/installation/${compilerAdditions}")/"
  docker rm "${container}" >/dev/null
  copySDK "${work}/installation"
  ;;
MacOSX-ARM64 | MacOSX-x86-64)
  download Mac "${work}/WolframEngine.dmg"
  hdiutil attach -nobrowse -readonly -noverify -noautoopen -mountpoint "${work}/mount" "${work}/WolframEngine.dmg" \
    >/dev/null
  # The Engine keeps the installation in Wolfram Engine.app/Contents/Resources/Wolfram Player.app.
  includeDirectory="$(find "${work}/mount" -maxdepth 10 -type d -path "*/Contents/SystemFiles/IncludeFiles/C" |
    head -n 1)"
  if [[ -z "${includeDirectory}" ]]; then
    echo "Could not find SystemFiles/IncludeFiles/C in the disk image." >&2
    exit 1
  fi
  installation="$(dirname "$(dirname "$(dirname "${includeDirectory}")")")"
  echo "Wolfram installation in the disk image: ${installation}"
  copySDK "${installation}"
  hdiutil detach "${work}/mount" >/dev/null
  ;;
Windows-x86-64)
  download Windows "${work}/WolframEngine.zip"
  unzip -q "${work}/WolframEngine.zip" -d "${work}/installer"
  rm "${work}/WolframEngine.zip"
  installation='C:\WolframEngineSDK'
  # The installer is an Inno Setup one. Keep Git Bash from rewriting its /OPTIONS as paths.
  MSYS2_ARG_CONV_EXCL='*' "${work}/installer/setup.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- \
    "/DIR=${installation}" /LOG="$(cygpath -w "${work}/install.log")" || {
    cat "${work}/install.log" || true
    exit 1
  }
  copySDK "$(cygpath -u "${installation}")"
  ;;
*)
  echo "Unsupported SystemID ${systemID}." >&2
  exit 1
  ;;
esac

echo "Wolfram Engine ${version} SDK for ${systemID} in ${destination}:"
find "${destination}" -maxdepth 7 | sed "s|^${destination}/||" | head -n 60
