#!/usr/bin/env bash
# Builds the Windows game (build/AnimalMechCombat-<version>.exe) and, if NSIS is installed,
# the installer (build/AnimalMechCombat-<version>-Setup.exe). The version comes from
# application/config/version in project.godot.
# Needs the Godot export templates for your Godot version (Editor > Manage Export Templates).
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
mkdir -p build
touch build/.gdignore  # so Godot never imports what is built here
VERSION="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
VERSION="${VERSION:-0.0.0}"
echo "Building version $VERSION"
EXE="build/AnimalMechCombat-$VERSION.exe"
"$GODOT" --headless --path . --export-release "Windows Desktop" "$EXE"
if command -v makensis >/dev/null 2>&1; then
  (cd tools && makensis -V2 "-DAPP_VERSION=$VERSION" installer.nsi)
else
  echo "NSIS (makensis) not found: built the game exe only."
fi
