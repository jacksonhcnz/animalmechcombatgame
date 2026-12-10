# Map concepts

Quick top-down map designs, made with the map-builder skill (`.claude/skills/map-builder/SKILL.md`).
Each folder is one concept: `concept.json` (idea, status, notes), `map.json`, `build.py` for
block maps, and `sketch.png`.

- See every concept: open `board.html`, or read `BOARD.md` (rebuild both with `tools/concepts.py board`).
- Flagged for later: `tools/concepts.py list --status flagged`.
- Change a status: `tools/concepts.py pick|flag|reject <id> --note "..."`.

Nothing here ships until a concept is promoted into `data/maps`.
