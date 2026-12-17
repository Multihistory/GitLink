#!/usr/bin/env bash
# Extracts the LibraryLink and MathLink headers and libraries GitLink is built with from the official Wolfram Engine
# download, for building without a Wolfram installation (as in CI). These files can't be committed to this repository.
#
# Usage: scripts/get-wolfram-sdk.sh <SystemID> <destination> [Wolfram Engine version]
#
# The destination gets the same layout as a Wolfram installation (SystemFiles/IncludeFiles/C and
# SystemFiles/Links/MathLink/DeveloperKit/<SystemID>/CompilerAdditions), so pass it to CMake as WOLFRAM_INSTALLATION.
#
# Linux needs Docker: the files are taken from the image WOLFRAM_SDK_IMAGE, by default
# wolframresearch/wolframengine:<version>. (CI pins it by digest, as wolframresearch/wolframengine:<version>@sha256:...
# The image must be tagged with the version, and have that version.) macOS downloads the .dmg.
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
  image="${WOLFRAM_SDK_IMAGE:-wolframresearch/wolframengine:${version}}"
  # An image given apart from the version must still be that version's, so that the two can't drift apart.
  if [[ -n "${WOLFRAM_SDK_IMAGE:-}" && "${image}" != *":${version}" && "${image}" != *":${version}@sha256:"* ]]; then
    echo "WOLFRAM_SDK_IMAGE (${image}) is not tagged with Wolfram Engine ${version}." >&2
    exit 1
  fi
  docker pull --quiet "${image}"
  installation="$(docker run --rm --entrypoint /bin/sh "${image}" -c \
    'ls -d /usr/local/Wolfram/*/*/SystemFiles/IncludeFiles/C | head -n 1 | sed "s|/SystemFiles/IncludeFiles/C\$||"')"
  if [[ -z "${installation}" ]]; then
    echo "Could not find a Wolfram installation in ${image}." >&2
    exit 1
  fi
  echo "Wolfram installation in ${image}: ${installation}"
  # Docker ignores the tag of an image given by digest, so check the version the image has too: the name of the
  # installation's directory, as in /usr/local/Wolfram/WolframEngine/15.0.
  installedVersion="$(basename "${installation}")"
  if [[ -n "${WOLFRAM_SDK_IMAGE:-}" && "${version}" != "${installedVersion}" &&
    "${version}" != "${installedVersion}".* ]]; then
    echo "WOLFRAM_SDK_IMAGE (${image}) has Wolfram Engine ${installedVersion}, not ${version}." >&2
    exit 1
  fi
  container="$(docker create "${image}")"
  mkdir -p "${work}/installation/SystemFiles/IncludeFiles" "$(dirname "${work}/installation/${compilerAdditions}")"
  docker cp "${container}:${installation}/${includeFiles}" "${work}/installation/SystemFiles/IncludeFiles/"
  docker cp "${container}:${installation}/${compilerAdditions}" "$(dirname "${work}/installation/${compilerAdditions}")/"
  docker rm "${container}" >/dev/null
  copySDK "${work}/installation"
  ;;
MacOSX-ARM64 | MacOSX-x86-64)
  download Mac "${work}/WolframEngine.dmg"
  # (hdiutil verifies the image's checksums before mounting it.)
  hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "${work}/mount" "${work}/WolframEngine.dmg" >/dev/null
  # The Engine keeps the installation in Wolfram Engine.app/Contents/Resources/Wolfram Player.app.
  includeDirectory="$(find "${work}/mount" -maxdepth 10 -type d -path "*/Contents/SystemFiles/IncludeFiles/C" \
    -print -quit)"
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
  # Git Bash has no unzip, but the GitHub runners have 7-Zip, and Windows has a bsdtar that reads zip files.
  if command -v unzip >/dev/null; then
    unzip -q "${work}/WolframEngine.zip" -d "${work}/installer"
  elif command -v 7z >/dev/null; then
    7z x -y -bd -o"${work}/installer" "${work}/WolframEngine.zip" >/dev/null
  else
    mkdir -p "${work}/installer"
    "$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")/System32/tar.exe" -xf "$(cygpath -w "${work}/WolframEngine.zip")" \
      -C "$(cygpath -w "${work}/installer")"
  fi
  # The installer may sit in a subdirectory of the archive.
  setup="$(find "${work}/installer" -maxdepth 3 -iname setup.exe -print -quit)"
  if [[ -z "${setup}" ]]; then
    echo "Could not find setup.exe in the Wolfram Engine archive:" >&2
    find "${work}/installer" -maxdepth 3 >&2
    exit 1
  fi
  rm "${work}/WolframEngine.zip"
  installation='C:\WolframEngineSDK'
  # The installer is an Inno Setup one. Keep Git Bash from rewriting its /OPTIONS as paths.
  MSYS2_ARG_CONV_EXCL='*' "${setup}" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- \
    "/DIR=${installation}" /LOG="$(cygpath -w "${work}/install.log")" || {
    cat "${work}/install.log" || true
    exit 1
  }
  includeDirectory="$(find "$(cygpath -u "${installation}")" -maxdepth 6 -type d -path "*/SystemFiles/IncludeFiles/C" \
    -print -quit)"
  if [[ -z "${includeDirectory}" ]]; then
    echo "Could not find SystemFiles/IncludeFiles/C in the installed Wolfram Engine. Installer log:" >&2
    tail -n 50 "${work}/install.log" >&2 || true
    exit 1
  fi
  copySDK "$(dirname "$(dirname "$(dirname "${includeDirectory}")")")"
  ;;
*)
  echo "Unsupported SystemID ${systemID}." >&2
  exit 1
  ;;
esac

echo "Wolfram Engine ${version} SDK for ${systemID} in ${destination}:"
# (sed rather than head, which would stop reading and could make find fail with SIGPIPE under pipefail.)
find "${destination}" -maxdepth 7 | sed -n -e "s|^${destination}/||" -e '1,60p'
