# Credits

Third-party assets used in this project. Every entry must record the author, source, licence and any changes made. Assets with an unclear licence, or NonCommercial / NoDerivatives terms, are not used.

| Asset | Author | Source | Licence | Changes |
| --- | --- | --- | --- | --- |
| Ground, rock, sand and concrete textures (`assets/textures/`: leafy_grass, coast_sand_01, rock_face_03, concrete_wall_003) | Poly Haven | https://polyhaven.com/textures | CC0 1.0 | The 1k colour and normal maps, unchanged. The game tints them with each map's colours |
| Sound effects (`assets/audio/*.ogg`) | Project owner (first seven MIDI scores) and Claude (MIDI scores in `assets/audio/source`) | Rendered from the owner's MIDI files with FluidSynth and the TimGM6mb General MIDI soundfont (Tim Brechbill, GPL-2.0-or-later) | CC BY-SA 4.0 for the scores; the soundfont samples are GPL-2.0-or-later (check this is acceptable before release, or re-render with a CC0 soundfont) | Cut into single clips, faded and converted to Ogg Vorbis |
| Lion, Velociraptor and Pterodactyl mech shapes and colours (the `visual` pieces and `palette` in `data/mechs/lion.json`, `data/mechs/velociraptor.json` and `data/mechs/pterodactyl.json`) | Claude (AI-generated, made at the project owner's request) | Made for this project | Same as the rest of `data/` | Replaced the earlier hand-made shapes. Hitboxes, joints, weapon mounts and stats are unchanged. The small detail pieces marked `"detail": true` (bolts, vents, seams, lights, hydraulic lines, joint hubs, collars, wing ribs) are placed by `tools/mech_detail.gd`. |
| Map scenery shapes (grass, flowers, stones, bushes, rubble, pines, clouds, building windows and rooftop kit, kerbs, street lamps, reeds, cliff outcrops and far mountain ranges in `scripts/world/decor.gd`), the detail parts on the map editor's blocks (`tools/block_detail.py`) and the faceted boulders (`Terrain._boulder`) | Claude (AI-generated, made at the project owner's request) | Made for this project | Same as the rest of the code | Drawn only, in flat colours. |

## Tools

- [Godot Engine](https://godotengine.org/) is MIT licensed. Copyright Juan Linietsky, Ariel Manzur and Godot Engine contributors.
