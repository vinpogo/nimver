#!/usr/bin/env bash
# Puts the nimver release binary for this runner on PATH. Without
# NIMVER_VERSION, the version is the one the action was checked out at, so
# pinning the action pins nimver too.
set -euo pipefail

actionRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

version="${NIMVER_VERSION:-}"
if [ -z "$version" ]; then
  version="$(sed -n 's/^version *= *"\(.*\)"$/\1/p' "$actionRoot/nimver.nimble")"
fi
version="${version#v}"
if [ -z "$version" ]; then
  echo "::error::Could not tell which nimver version to install. Set the version input."
  exit 1
fi

case "$RUNNER_OS/$RUNNER_ARCH" in
  Linux/X64) asset=nimver-linux-amd64 ;;
  Linux/ARM64) asset=nimver-linux-arm64 ;;
  macOS/ARM64) asset=nimver-macos-arm64 ;;
  macOS/X64) asset=nimver-macos-amd64 ;;
  Windows/X64) asset=nimver-windows-amd64.exe ;;
  *)
    echo "::error::nimver has no release binary for $RUNNER_OS on $RUNNER_ARCH."
    exit 1
    ;;
esac

binary=nimver
if [ "$RUNNER_OS" = Windows ]; then
  binary=nimver.exe
fi

directory="$RUNNER_TEMP/nimver-$version"
mkdir -p "$directory"
url="https://github.com/vinpogo/nimver/releases/download/v$version/$asset"
curl --fail --silent --show-error --location --retry 3 --output "$directory/$binary" "$url" || {
  echo "::error::Could not download nimver $version from $url. Is $version a released version?"
  exit 1
}
chmod +x "$directory/$binary"

echo "$directory" >> "$GITHUB_PATH"
echo "version=$version" >> "$GITHUB_OUTPUT"
echo "Installed nimver $version ($asset)"
