# Contributing

Thanks for helping. Please read these rules first.

## Licences

- Code you contribute is licensed under the [GNU AGPL-3.0](LICENSE).
- Art and audio you contribute under `assets/` are licensed under [CC BY-SA 4.0](assets/LICENSE).

## Art and audio

By submitting art or audio you confirm you have the right to contribute it under the licences above.

## Art style

- A realistic look: the shapes are simple, and the materials and light make them read as real. Maps and mechs are coloured by their own palettes, and photo textures and shader detail give those colours grain (ground, rock, sand, concrete, painted metal). See `scripts/world/surface.gd`.
- Photo textures go in `assets/textures/`, at 1k, and must be open-licensed (CC0 from Poly Haven so far) and listed in CREDITS.md.

## Third-party assets

Only use assets under open licences compatible with this project. Read and understand the licence first. Add an entry to [CREDITS.md](CREDITS.md) in the same change. If the licence is unclear, ask before using the asset.

## Sign-off (Developer Certificate of Origin)

Sign off every commit to certify the [DCO](DCO.md):

```
git commit -s -m "Describe your change"
```

This adds a `Signed-off-by:` line with your name and email. There is no contributor licence agreement, and contributions stay under the licences above.

## Balance changes

Gameplay numbers live in data files. Balance changes are proposed as edits to those files and ship with game updates.
