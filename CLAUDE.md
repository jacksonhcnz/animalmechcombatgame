# Animal Mech Combat: notes for Claude

Jackson's open-source Godot 4.7.2 game: animal-shaped mechs (Lion, Velociraptor, Pterodactyl)
fighting 3v3, with practice against bots, online play (listen, LAN, dedicated servers), a map
editor, and a single-player story mode. Repo: github.com/jacksonhcnz/animalmechcombatgame. Read
README.md and CONTRIBUTING.md for the project's rules (no AI-made art except listed placeholders;
flat colours; open-licensed assets credited in CREDITS.md).

## How Jackson likes to work

- He asks in short messages and expects the change made, tested and shipped, not a plan. Ask only
  when a design choice is genuinely his (a new mode, a map concept, a balance direction), and
  then give two to four concrete options with a recommendation.
- Report back briefly in plain English: what changed for the player, anything he must check,
  the release tag. No step-by-step recap.
- Player-facing text (changelog, menus, messages) is plain, friendly English; no jargon.
- Design decisions and ideas for story mode live in `docs/story_mode_design.md` (a copy of the
  "Story Mode — Ideas" Claude Doc in the claude.ai project). Check it before story-mode work and
  keep its Decisions section current.

## Running things

Set `GODOT` to the Godot binary. On Jackson's PC that is the console build:
`D:/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe` (set in
`.claude/settings.local.json`); in a cloud session, `~/godot/godot`. Use Git Bash on Windows.

- Whole suite (parse every script, then every test; about 20 minutes): `tools/check.sh`.
  Run it in the background and poll; don't let a call time out.
- One test: `$GODOT --headless --path . --script tests/<name>_test.gd`.
- After adding a script with a new `class_name`, run `$GODOT --headless --path . --import` first.
- Rendered runs (screenshots) in a cloud session need `xvfb-run`; add
  `--rendering-driver opengl3 --audio-driver Dummy`.
- Performance probe: `tools/soak_probe.gd -- <minutes> <map> [bot mech | lion/pterodactyl]`.
- Never `pkill -f godot` (it can kill the editor or other work).
- Known flaky checks: practice_test's AI movement and targeting_test's grenade lead fail now and
  then on their own. Re-run before chasing them.

## Shipping a change (every change that touches the game)

1. Bump the version in `project.godot` and `export_presets.cfg` (patch for fixes, minor for
   features), e.g. `sed -i 's/0\.42\.2/0.42.3/g' project.godot export_presets.cfg`.
2. Add a CHANGELOG.md entry at the top, written for players, ending with
   "Online play needs X.Y.Z on both sides." (online play requires the exact same version).
   Copy CHANGELOG.md to `build/PATCH_NOTES.md`.
3. Run the full suite; everything must pass (bar a known flake that passes on re-run).
4. Build: `tools/build_windows.sh && tools/build_linux_server.sh`, then `rm -rf build/data`.
5. Commit with a clear message (sign off: `git commit -s`), push to main.
6. Tell Jackson the tag `vX.Y.Z` and to use that CHANGELOG section as the GitHub release notes.

Tools-only or docs-only changes (no game change) skip the version bump and build.

## GDScript gotchas met in this project

- Warnings are errors. A ternary assigned with `:=` infers Variant and fails: give the type
  (`var x: float = a if c else b`).
- Typed arrays can't take `.filter()` results; build them with a loop.
- A `static func` that reads cached data must call the class's `_ensure()` first.
- Autowrap labels inside expanding containers can loop the layout: give them a minimum width.
- Don't free a UI node from inside its own signal (e.g. a ColorPicker's `popup_closed`): defer it.
- A script that fails to parse makes screenshot scripts hang rather than error.
- Game data JSON is read through `GameData.read_json`, which caches `res://` files read-only:
  `duplicate()` before changing one.

## Where things are

- `scripts/core`: data and saves (GameData, Career, Contracts, PartUpgrades, SpecialAmmo,
  PaintScheme, LoadoutStore, HostSettings, Sfx...).
- `scripts/mech`: Mech, AiPilot (bots; on editor maps they route with LevelNav), Projectile,
  DamageModel, Guidance, PlayerController.
- `scripts/net`: NetSession (matches, offline and online), NetProtocol.
- `scripts/ui`: menus, HUD (F3 shows a frame-time breakdown), career hub, map editor, paint panel.
- `scripts/world`: Canyon (map loading and grids), Terrain (organic maps), BlockMap (editor
  maps), LevelNav (level-aware routes on block maps), Arena, MatchScene.
- `data/`: mechs, weapons, maps, career.json (leagues, teams, map rotation), blocks.json.
- `tests/`: one script per area; `tools/check.sh` lists them.
- Story mode saves one career per pilot: `user://career.json`, `career_2.json`...; the main menu
  picks the pilot.

## Maps

Use the map-builder skill (`.claude/skills/map-builder/SKILL.md`) or the map-builder agent for any
map work: concepts with top-down sketches, picking and flagging them, and building a picked one.
Concepts live in `map_concepts/` (see `board.html`); shipped maps in `data/maps/`. Map work goes
on a `map/<id>` branch, ideally in a worktree, so it never clashes with engine work. Tests count
the maps themselves, so a new map needs no test edits.

## Still to do (as of 0.42.2)

- Story mode, next to build: team orders on number keys (follow me, flank, attack my target,
  hold or defend) with radio voice lines and teammates answering in their own voices; then
  teammate callouts. Later: speaking orders into the mic.
- Story mode, decided but not built: hangar bays, second-hand and new mechs and owning several;
  a cup announcer; home arenas; editor-map weather; pilot origins; pilots meeting as rivals;
  career timeline; hall of fame; New Game+ team ownership for Championship winners.
- Bots: Jackson saw them sometimes not firing; he was to send footage. The Ion Cannon part is fixed.
- The Dome: a raptor can't cross it (a 6.2 m gate on the 8 m level), and 4 edge ramps lead
  nowhere (`tools/map_check.sh dome`).
