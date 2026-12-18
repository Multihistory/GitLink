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
# The macOS and Windows downloads must have the SHA-256 pinned below for the version (for a version that has none, give
# the SHA-256 to expect in WOLFRAM_SDK_SHA256), and Wolfram Research's code signature.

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

# pinnedSHA256 <version>/<platform>: the SHA-256 of the Wolfram Engine download (see download()) for the version and
# platform (Mac or Windows), so that a changed or tampered download stops the build instead of silently changing what
# GitLink is built with. Wolfram doesn't publish SHA-256 hashes of these files: these are of the files downloaded when
# the version was added here, whose code signatures were checked, and the macOS one is also the hash that Homebrew's
# wolfram-engine cask pins (it gets the same .dmg from another URL). No one else publishes the hash of the Windows .zip
# (winget's is of a different file). HowToBuild.md says how to add a version.
pinnedSHA256() {
  case "$1" in
  # files.wolframcdn.com/WolframEngine/15.0.0.0/WolframEngine_15_MAC.dmg (3147158727 bytes)
  15.0/Mac) echo ca3f0252b0df22d87d139dee1371a2a53be9784106b5974787dd024ef6ef959b ;;
  # files.wolframcdn.com/WolframEngine/15.0.0.0/WolframEngine_15_WIN.zip (2322945531 bytes)
  15.0/Windows) echo d3a303d371ee4a99c3447c49016ea54d7c9494fa4b4135fcd988377ecd72833e ;;
  esac
}

# download <platform> <file>: downloads the Wolfram Engine for the platform (Mac or Windows), and checks its SHA-256.
download() {
  local platform="$1" output="$2" pinned given expected actual
  pinned="$(pinnedSHA256 "${version}/${platform}")"
  given="$(printf '%s' "${WOLFRAM_SDK_SHA256:-}" | tr 'A-F' 'a-f')"
  if [[ -n "${given}" && ! "${given}" =~ ^[0-9a-f]{64}$ ]]; then
    echo "WOLFRAM_SDK_SHA256 (${WOLFRAM_SDK_SHA256}) is not a SHA-256 (64 hexadecimal digits)." >&2
    exit 1
  fi
  # The pinned hash can't be overridden.
  if [[ -n "${pinned}" && -n "${given}" && "${given}" != "${pinned}" ]]; then
    echo "WOLFRAM_SDK_SHA256 (${given}) is not the SHA-256 that $0 pins for the Wolfram Engine ${version}" \
      "download for ${platform} (${pinned})." >&2
    exit 1
  fi
  expected="${pinned:-${given}}"
  if [[ -z "${expected}" ]]; then
    echo "No SHA-256 is pinned for the Wolfram Engine ${version} download for ${platform}, so it can't be checked." >&2
    echo "Add one to pinnedSHA256 in $0 as HowToBuild.md describes, or, for a local build, give the SHA-256 of a" \
      "download you have checked in WOLFRAM_SDK_SHA256." >&2
    exit 1
  fi
  curl -fL --retry 5 --retry-connrefused -o "${output}" \
    "https://account.wolfram.com/dl/WolframEngine?version=${version}&platform=${platform}&downloadManager=false&includesDocumentation=false"
  # (Linux and Git Bash have sha256sum, macOS has shasum.)
  if command -v sha256sum >/dev/null; then
    actual="$(sha256sum <"${output}")"
  else
    actual="$(shasum -a 256 <"${output}")"
  fi
  actual="${actual%% *}"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "The Wolfram Engine ${version} download for ${platform} has SHA-256 ${actual}, not ${expected}." >&2
    echo "It was changed or damaged. If Wolfram has replaced the file, check the new one and update its SHA-256 as" \
      "HowToBuild.md describes." >&2
    exit 1
  fi
  echo "The Wolfram Engine ${version} download for ${platform} has the expected SHA-256 (${expected})."
}

work="$(mktemp -d)"
cleanup() {
  if [[ -d "${work}/mount" ]]; then hdiutil detach -force "${work}/mount" >/dev/null 2>&1 || true; fi
  rm -rf "${work}"
}
trap cleanup EXIT

case "${systemID}" in
Linux-x86-64)
  if [[ -n "${WOLFRAM_SDK_SHA256:-}" ]]; then
    echo "WOLFRAM_SDK_SHA256 is only for the macOS and Windows downloads: pin a Linux image by digest in" \
      "WOLFRAM_SDK_IMAGE." >&2
    exit 1
  fi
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
  # The files are sealed in the code signature of the app they're in, which must be Wolfram Research's (Apple team
  # D2Y8ST33G6). (Checking every file it seals can take a few minutes.)
  app="$(dirname "${installation}")"
  requirement='anchor apple generic and certificate leaf[subject.OU] = "D2Y8ST33G6"'
  if ! codesign --verify --strict -R "=${requirement}" "${app}"; then
    echo "${app} isn't signed by Wolfram Research (Apple team D2Y8ST33G6), or was changed after it was signed." >&2
    exit 1
  fi
  echo "${app##*/} has Wolfram Research's valid code signature."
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
  # Don't run the installer unless it has Wolfram Research's valid Authenticode signature. (The setup-*.bin files it
  # installs from aren't signed: the download's SHA-256 covers them.)
  cat >"${work}/check-signature.ps1" <<'EOF'
param([string] $Path)
$ErrorActionPreference = 'Stop'
$signature = Get-AuthenticodeSignature -LiteralPath $Path
$signer = $signature.SignerCertificate
Write-Output "Authenticode signature of setup.exe: $($signature.Status) ($($signature.StatusMessage))"
Write-Output "Signer: $($signer.Subject)"
if ($signature.Status -ne 'Valid' -or $null -eq $signer) { exit 1 }
$name = $signer.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
if ($name -ne 'Wolfram Research, Inc') { exit 1 }
EOF
  powershell="$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")/System32/WindowsPowerShell/v1.0/powershell.exe"
  "${powershell}" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(cygpath -w "${work}/check-signature.ps1")" "$(cygpath -w "${setup}")" || {
    echo "${setup} isn't signed by Wolfram Research, Inc, or its signature isn't valid." >&2
    exit 1
  }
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
