#!/usr/bin/env bash
# Builds the Linux dedicated server: build/AnimalMechCombat-server-<version>.x86_64, and a package
# to copy to a server, build/AnimalMechCombat-server-<version>-linux-x86_64.tar.gz, holding it with
# server/ (run script, settings, systemd service, README) and the game to play in a web browser
# (the "Web" export, in play/, which the server serves on its web port). Then checks the build
# really serves (tests/dedicated_server_test.gd against it).
# Needs the Godot export templates for your Godot version, including the Linux and Web
# (web_nothreads_*) ones.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
mkdir -p build
touch build/.gdignore  # so Godot never imports what is built here
VERSION="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
VERSION="${VERSION:-0.0.0}"
echo "Building the Linux server, version $VERSION"
BINARY="build/AnimalMechCombat-server-$VERSION.x86_64"
"$GODOT" --headless --path . --export-release "Linux Server" "$BINARY"
chmod +x "$BINARY"

echo "Building the game for web browsers"
rm -rf build/web
mkdir -p build/web
"$GODOT" --headless --path . --export-release "Web" build/web/index.html
# Compressed copies, which the server sends to browsers that take them (most of the download).
gzip -kf9 build/web/index.wasm build/web/index.pck build/web/index.js build/web/index.html

PACKAGE="AnimalMechCombat-server-$VERSION"
STAGE="$(mktemp -d)"
mkdir "$STAGE/$PACKAGE"
cp "$BINARY" server/run_server.sh server/server.cfg server/animalmech-server.service server/README.md "$STAGE/$PACKAGE/"
cp -r build/web "$STAGE/$PACKAGE/play"
chmod +x "$STAGE/$PACKAGE/run_server.sh" "$STAGE/$PACKAGE/$(basename "$BINARY")"
tar -czf "build/$PACKAGE-linux-x86_64.tar.gz" -C "$STAGE" "$PACKAGE"
rm -rf "$STAGE"
echo "Built $BINARY and build/$PACKAGE-linux-x86_64.tar.gz"

echo "Checking the build serves..."
SERVER_BINARY="$(pwd)/$BINARY" "$GODOT" --headless --path . --script tests/dedicated_server_test.gd
