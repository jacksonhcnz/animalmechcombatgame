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
MAP=crater_town
RULESET=standard_match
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

# The admin password goes in the environment, not on the command line where anyone on the
# machine could read it.
export AMC_ADMIN_PASSWORD="$ADMIN_PASSWORD"
exec "$binary" --server-name="$SERVER_NAME" --port="$PORT" --max-players="$MAX_PLAYERS" \
  --map="$MAP" --ruleset="$RULESET" --web-port="$WEB_PORT" --web-bind="$WEB_BIND" \
  --browser-port="${BROWSER_PORT:-0}" --weapon-upgrades="$WEAPON_UPGRADES" \
  --data-dir="${DATA_DIR:-$here/data}" "$@"
