#!/usr/bin/env bash
# Checks a block map in data/maps the way the game will use it (see tools/map_check.gd).
# Usage: GODOT=/path/to/godot tools/map_check.sh <map id> [--write] [--bots SECONDS] [--shots DIR]
# Exits 1 if any check fails.
set -uo pipefail
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
only='^(== |PASS  |WARN  |FAIL  |SHOT  |usage|SCRIPT ERROR)'
if [[ " $* " == *" --shots "* ]]; then
	# Pictures need a display: where there is none, start a virtual one.
	if [[ -z "${DISPLAY:-}" ]] && command -v xvfb-run >/dev/null; then
		xvfb-run -a -s "-screen 0 1600x1000x24" "$GODOT" --path . --audio-driver Dummy --rendering-driver opengl3 --resolution 1440x900 --script tools/map_check.gd -- "$@" 2>&1 | grep -E "$only"
	else
		"$GODOT" --path . --audio-driver Dummy --resolution 1440x900 --script tools/map_check.gd -- "$@" 2>&1 | grep -E "$only"
	fi
else
	"$GODOT" --headless --path . --script tools/map_check.gd -- "$@" 2>&1 | grep -E "$only"
fi
exit "${PIPESTATUS[0]}"
