#!/usr/bin/env bash
# Builds the Linux dedicated server: build/AnimalMechCombat-server-<version>.x86_64, and a package
# to copy to a server, build/AnimalMechCombat-server-<version>-linux-x86_64.tar.gz, holding it with
# server/ (run script, settings, systemd service, README). Then checks the build really serves
# (tests/dedicated_server_test.gd against it).
# Needs the Godot export templates for your Godot version, including the Linux ones.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
mkdir -p build
VERSION="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)"
VERSION="${VERSION:-0.0.0}"
echo "Building the Linux server, version $VERSION"
BINARY="build/AnimalMechCombat-server-$VERSION.x86_64"
"$GODOT" --headless --path . --export-release "Linux Server" "$BINARY"
chmod +x "$BINARY"

PACKAGE="AnimalMechCombat-server-$VERSION"
STAGE="$(mktemp -d)"
mkdir "$STAGE/$PACKAGE"
cp "$BINARY" server/run_server.sh server/server.cfg server/animalmech-server.service server/README.md "$STAGE/$PACKAGE/"
chmod +x "$STAGE/$PACKAGE/run_server.sh" "$STAGE/$PACKAGE/$(basename "$BINARY")"
tar -czf "build/$PACKAGE-linux-x86_64.tar.gz" -C "$STAGE" "$PACKAGE"
rm -rf "$STAGE"
echo "Built $BINARY and build/$PACKAGE-linux-x86_64.tar.gz"

echo "Checking the build serves..."
SERVER_BINARY="$(pwd)/$BINARY" "$GODOT" --headless --path . --script tests/dedicated_server_test.gd
