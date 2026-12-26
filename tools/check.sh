#!/usr/bin/env bash
# Loads the project headlessly, parses every script, then runs the tests.
# Fails if Godot reports any error or any test fails.
# Usage: GODOT=/path/to/godot tools/check.sh
set -euo pipefail
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
log="$(mktemp)"

"$GODOT" --headless --path . --import 2>&1 | tee "$log"

while IFS= read -r script; do
	"$GODOT" --headless --path . --check-only --script "$script" 2>&1 | tee -a "$log"
done < <(find . -name '*.gd' -not -path './.godot/*' -not -path './.claude/*' | sort)

if grep -E "ERROR|Parse Error" "$log" >/dev/null; then
	echo "Godot reported errors." >&2
	exit 1
fi
echo "Project loaded with no errors."

for test_script in tests/run_tests.gd tests/smoke_test.gd tests/animation_test.gd tests/cockpit_test.gd tests/jump_test.gd tests/sound_test.gd tests/minimap_test.gd tests/practice_test.gd tests/mesa_basin_test.gd tests/route_test.gd tests/crater_town_test.gd tests/cliff_falls_test.gd tests/map_editor_test.gd tests/choice_test.gd tests/paint_test.gd tests/range_loadout_test.gd tests/flight_test.gd tests/landing_test.gd tests/bot_flight_test.gd tests/fall_test.gd tests/anti_air_test.gd tests/free_look_test.gd tests/spawn_test.gd tests/dedicated_server_test.gd tests/points_test.gd tests/projectile_test.gd tests/sniper_test.gd tests/targeting_test.gd tests/guided_rockets_test.gd tests/countermeasures_test.gd tests/close_combat_test.gd tests/vr_test.gd tests/hotas_test.gd tests/stats_test.gd tests/host_test.gd tests/movement_feel_test.gd tests/career_test.gd tests/guns_test.gd tests/loot_test.gd tests/career_pilots_test.gd tests/pilot_mind_test.gd tests/voice_wheel_test.gd tests/save_dir_test.gd tests/account_test.gd tests/ghost_test.gd tests/banshee_test.gd tests/vtol_test.gd tests/aim_test.gd tests/hud_test.gd tests/settings_test.gd tests/round_test.gd tests/multiplayer_test.gd tests/visual_test.gd tests/decor_test.gd; do
	echo "Running $test_script"
	"$GODOT" --headless --path . --script "$test_script" 2>&1 | tee -a "$log"
	if [ "${PIPESTATUS[0]}" -ne 0 ]; then
		echo "$test_script failed." >&2
		exit 1
	fi
done
echo "All checks passed."
