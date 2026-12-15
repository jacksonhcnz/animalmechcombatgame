#!/usr/bin/env bash
# Starts the Animal Mech Combat dedicated server with the settings in server.cfg (next to this
# script). Any options given here are passed on too and win over server.cfg, for example:
#   ./run_server.sh --port=7800
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"

SERVER_NAME="Animal Mech Combat server"
PORT=7777
BROWSER_PORT=""
MAX_PLAYERS=8
PASSWORD=""
MODE=teams
RULES=standard
MAPS=all
ROTATION=in_order
BEST_OF=5
ROUND_TIME=300
LIVES=one
TEAMS=auto
FRIENDLY_FIRE=off
GUNS=loot
BOTS=off
BOT_LEVEL=normal
LAN=on
IDLE_KICK=300
# (Older server.cfg files set MAP and RULESET instead: they still work.)
MAP=""
RULESET=""
WEB_PORT=7878
WEB_BIND="*"
ADMIN_PASSWORD=""
WEAPON_UPGRADES=on
DATA_DIR=""
if [ -f "$here/server.cfg" ]; then
  # shellcheck source=server.cfg
  . "$here/server.cfg"
fi

binary="$(ls "$here"/AnimalMechCombat-server-*.x86_64 2>/dev/null | sort -V | tail -n 1)"
if [ -z "$binary" ]; then
  echo "No AnimalMechCombat-server-*.x86_64 next to this script." >&2
  exit 1
fi

# An old server.cfg with MAP and RULESET (and none of the newer settings) runs as before.
match=(--mode="$MODE" --rules="$RULES" --maps="$MAPS" --rotation="$ROTATION" --best-of="$BEST_OF"
  --round-time="$ROUND_TIME" --lives="$LIVES" --teams="$TEAMS" --friendly-fire="$FRIENDLY_FIRE"
  --guns="$GUNS" --bots="$BOTS" --bot-level="$BOT_LEVEL" --lan="$LAN" --idle-kick="$IDLE_KICK")
if [ -n "$MAP" ]; then match+=(--map="$MAP"); fi
if [ -n "$RULESET" ]; then match+=(--ruleset="$RULESET"); fi
if [ -n "$RULESET" ] && ! grep -q '^MODE=' "$here/server.cfg" 2>/dev/null; then
  match=(--map="${MAP:-crater_town}" --ruleset="$RULESET")
fi

# The passwords go in the environment, not on the command line where anyone on the machine could
# read them.
export AMC_ADMIN_PASSWORD="$ADMIN_PASSWORD"
export AMC_GAME_PASSWORD="$PASSWORD"
exec "$binary" --server-name="$SERVER_NAME" --port="$PORT" --max-players="$MAX_PLAYERS" \
  "${match[@]}" --web-port="$WEB_PORT" --web-bind="$WEB_BIND" \
  --browser-port="${BROWSER_PORT:-0}" --weapon-upgrades="$WEAPON_UPGRADES" \
  --data-dir="${DATA_DIR:-$here/data}" "$@"
