---
name: map-builder
description: Designs and builds maps for Animal Mech Combat. Use when asked for map concepts or ideas (from themes, places or inspirations), to sketch top-down designs, to flag, pick or reject concepts, or to build a chosen concept into a playable map, as block maps (the map editor's format) or organic terrain maps.
---

# Map builder

Maps are data files, so map work runs alongside engine work without touching it. There are two
stages:

1. **Concepts:** several quick top-down designs from an idea or inspiration. Jackson picks one,
   flags some for later and rejects the rest.
2. **Build:** a picked concept becomes a real map in `data/maps`, checked by the game's own code
   and by a bot match.

All commands run from the repo root. Set `GODOT` to the Godot 4.7 binary first (`~/godot/godot`
in a cloud session; on Jackson's PC, the path to the Godot .exe, from Git Bash).

## Ground rules (so engine work can carry on in parallel)

- Work on a branch of your own, `map/<id>` (or in a git worktree). Never commit map work
  straight to main; Jackson merges it.
- Touch only `map_concepts/`, `data/maps/<id>.json` and, when asked, the `"maps"` list in
  `data/career.json`. Never edit `scripts/`, `tests/`, `scenes/` or the tools. If a tool is
  wrong or missing something, stop and say what is needed instead.
- New maps need no test changes: the tests work out the map list for themselves.
- A version bump, changelog entry, build and release happen on main, not on a map branch.

## The two kinds of map

**Block maps** (`"format": "blocks"`, what the map editor makes): a grid of 8 m cells (`i`
across x, `k` along z) with 4 m layers stacked up to 40. Each block is
`[kind, i, layer, k, turn]`, placed by the corner of its footprint and turned in quarter turns.
These suit built places: arenas, yards, bases, towns of blocks, with ramps and decks for height.
Sizes: 32, 48, 64, 80 or 228 cells square or round (256 m to 1,824 m; 228 is Crater Town's size).
A round map gets a glass dome.

**Terrain maps** (`"terrain": true`): organic ground in metres, made from features, as in
Crater Town, Mesa Basin and Cliff Falls. These suit natural places: canyons, craters, rivers,
mesas, cliffs, dunes, towns in the wild.

**Compass (both kinds):** north is −z (low k, the top of every sketch), and south is +z. East
is +x. "Facing north" in the game faces −z.

### The mechs a map must suit

| Mech | Height | What it needs |
|---|---|---|
| Lion | 4.8 m | Headroom 5.3 m. A gate's 6.2 m opening lets it through. |
| Velociraptor | 7.2 m | Headroom 7.5 m. It can't pass under a gate or a layer-1 deck. |
| Pterodactyl | flyer | Air to fly in. Square block maps cap height at 120 m; round ones at the dome less 15 m. |

Walkers climb only on ramps and terrain slopes (no steeper than 0.7 rise per run). They can't
step up a ledge, or up a ramp's side. A lion walks about 14 m/s.

### Block catalogue (data/blocks.json)

| Kind | Footprint (cells x, layers, cells z) | Solid from–to | Use |
|---|---|---|---|
| `half_wall` | 1, 1, 1 | 0–3.4 m | Cover a lion can shoot over |
| `wall` | 1, 2, 1 | 0–8 m | Full cover, blocks sight |
| `barrier` | 1, 1, 1 | 0–1.9 m | Low cover |
| `crate` | 1, 1, 1 | 0–3.6 m | Cover, clutter |
| `pillbox` | 2, 2, 2 | 0–6.4 m | Strong point |
| `gate` | 3, 2, 1 | posts and an 8 m beam; 6.2 m opening | Doorway (lion only) |
| `cube` | 1, 1, 1 | 0–4 m | Solid block, walkable top |
| `tall_block` | 1, 2, 1 | 0–8 m | Solid block, walkable top |
| `ramp` | 1, 1, 2 | wedge 0–4 m | Climbs one layer over two cells |
| `deck` | 1, 1, 1 | plate 3.2–4 m in its layer | Floor in the air; open under it |
| `support` | 1, 1, 1 | 0–4 m post | Holds up decks |
| `railing` | 1, 1, 1 | 0–1.6 m | Edge of a deck |
| `pillar` | 1, 3, 1 | 0–12 m | Tall cover |
| `container` | 2, 1, 1 | 0–3.8 m | Yard cover, coloured |
| `tower` | 2, 4, 2 | 0–14.8 m | Watchtower |
| `tank` | 2, 2, 2 | 0–7.8 m | Industrial cover |
| `light_pylon` | 1, 3, 1 | 0–11.6 m | Decor, thin |
| `stripe`, `team_floor` | 1, 1, 1 | flat | Floor markings |
| `spawn_north`, `spawn_south` | 3, 1, 3 | flat pad | Team spawns; must be on the floor (layer 0) |

How height works:
- A ramp climbs toward its local −z: turn 0 climbs north, 1 west, 2 south and 3 east.
- A ramp's high end must meet something walkable exactly one layer up: a `cube` or `tall_block`
  top, a deck, or the next ramp. Its low end needs open floor. Ramps can sit side by side to
  make a wider ramp.
- A deck at layer L is a floor at (L+1) x 4 m. A lion fits under a deck at layer 1 or higher.
  A raptor needs layer 2 or higher.
- Blocks may not overlap, and must stay inside the map (inside the circle on a round map).

### Terrain features (see scripts/world/terrain.gd; worked examples in data/maps)

Required: `id`, `name`, `"terrain": true`, `cell` (6 to 8), `size` [width, length] in metres,
and `spawns`. Spawns are `{"north": {"facing": "south", "points": [[x, z], ...]}, "south": {...}}`,
or numbered zones with `"facing": "centre"` (Crater Town has four). Give six to eight points
per zone, 30–40 m apart.

| Feature | Fields | Example map |
|---|---|---|
| `ground` | roll (m), wavelength (m), seed | all |
| `edge` | width, height: a wall round the map | Mesa Basin |
| `mesas` | x, z, rx, rz, height, cliff, ledge, ramps [{dir, length, width}]; a ramp's length must be at least height / 0.7 | Mesa Basin |
| `washes` | points [[x, z]...], width, depth: dry channels | Mesa Basin |
| `crater` | x, z, inner, top [from, to], outer, height | Crater Town |
| `dunes` | inner, outer, height, wavelength, seed | Crater Town |
| `town` | radius, layout, gap, size, pack, lane_width, lanes, square, height, seed | Crater Town |
| `roads` | points, width | Crater Town |
| `tunnels` | from, to, width, clearance: under high ground | Crater Town |
| `trenches` | points, width, depth, shoulder, end_depth | Crater Town |
| `hollows` | at [x, z], radius, floor_radius, depth | Crater Town |
| `slopes` | from, to, width, from_height, to_height: straight ramps | Crater Town |
| `cliff` | z, height, run, wiggle, wavelength, seed, high ("north" or "south"): a cliff right across | Cliff Falls |
| `switchbacks` | x, legs, length, width, spacing, start: zig-zags up the cliff | Cliff Falls |
| `rivers` | points, width, depth | Cliff Falls |
| `waterfall` | x, width, reach | Cliff Falls |
| `boundary` | radius, warn, trees: a round battle area | Cliff Falls |
| `boulders` | count, seed, size [min, max], max_height | all |
| `colors` | ground colours | Crater Town |
| `beyond` | "flat": land carries on past the edge | Cliff Falls |

Terrain isn't mirrored for you. Make it fair by hand: mirror features through the middle
(x, z → −x, −z) or across it (z → −z).

## What makes a good 3v3 map

- **Spawn to spawn:** about 20–40 s on foot for a block map, up to about 100 s on big terrain.
  `map_check` reports it.
- **Spawns:** they must not see each other. Put cover or high ground between them.
- **Routes:** at least three ways across (centre and two flanks), so a team can be outplayed but
  not walled in.
- **Mixed cover:** low cover (`half_wall`, `barrier`, `crate`) to fight over, tall cover
  (`wall`, `tall_block`, `pillar`) to break sight, and open ground that is risky to cross.
- **Height with a cost:** high ground is strong, so it needs ramps the other team can reach too.
  Keep a raptor route (7.5 m headroom) everywhere a lion can go, unless the map is meant to be
  lion-only.
- **Flyers:** give the Pterodactyl open sky and perches, and give walkers somewhere to hide from it.
- **Fairness:** mirrored or rotationally symmetric, unless the concept says otherwise.

## Stage 1: concepts

When asked for N concepts from ideas or inspirations:

1. For each idea, choose a style (blocks for built places, terrain for natural ones, or what
   Jackson asked), a size and a short id (lowercase, underscores).
2. Make it:
   `tools/concepts.py new <id> --style blocks|terrain --title "..." --pitch "one or two sentences: the layout and how it plays" --inspiration "..."`
3. Write the design:
   - **Blocks:** edit `map_concepts/<id>/build.py` using `tools/mapkit.py`. It mirrors by default.
     Use `spawn`, `platform`, `deck`, `ramp`, `stairs`, `wall_line`, `scatter` and `place`, and
     `m.ascii()` to look at it as text.
   - **Terrain:** edit `map_concepts/<id>/map.json`, starting from the features above and the
     built-in maps.

   Concepts are sketches: the layout and the big shapes, not every crate.
4. Draw it: `tools/concepts.py sketch <id>`. Fix anything it reports. Look at `sketch.png`
   yourself and adjust until it reads as the idea.
5. When all N are drawn, run `tools/concepts.py board`. This writes `map_concepts/board.html` and
   `BOARD.md`.
6. Show Jackson the sketches (send the PNGs if the session can send files, otherwise give the
   paths). Give one line per concept: the pitch, how it plays, and its walk time if you checked
   it.
7. Ask which to pick, which to flag for later and which to reject, then record each choice:
   `tools/concepts.py pick|flag|reject <id> --note "..."`. A flag note says why it's worth
   coming back to.
8. Rebuild the board and commit `map_concepts/` on the branch.

Flagged concepts stay on the board. `tools/concepts.py list --status flagged` finds them later.

## Stage 2: build a picked concept

1. Branch `map/<id>`. Run `tools/concepts.py promote <id>`, which copies it to
   `data/maps/<id>.json`. Use `--as <map_id>` for a different id.
2. Develop it fully: detail, cover, decor and a fair layout. For blocks, keep editing the
   concept's `build.py`, then copy its `map.json` to `data/maps/<id>.json` again, or load it with
   `MapKit.load("<id>")`.
3. Check it with `tools/map_check.sh <id> --write --bots 90 --shots /tmp/<id>`:
   - Every FAIL must go.
   - Each WARN gets fixed or explained to Jackson.
   - Look at the four shots (from above, an overview, and from each spawn).
4. Repeat steps 2–3 until clean. Then run the map tests:
   `$GODOT --headless --path . --script tests/round_test.gd` and `tests/host_test.gd`.
5. Ask Jackson whether it joins the story-mode season rotation (`"maps"` in
   `data/career.json`, kept in alphabetical order).
6. Commit on the branch with a message saying what the map is. Tell Jackson the branch is ready
   to merge, with the shots and the check results.

## Done means

- `map_check` has no FAIL, and both a lion and a raptor can walk between the spawns.
- No bot sat stuck for 15 s in a 90 s match.
- The spawns can't see each other.
- Jackson has seen the sketch or the shots.
- Only map files changed on the branch.
