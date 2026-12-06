#!/usr/bin/env bash
# Films each mech's movement (tools/anim_preview.gd) and turns the frames into a GIF and a strip
# of stills per mech, for checking animation by eye.
#   tools/anim_preview.sh [OUT_DIR] [MECH...]     (needs xvfb-run and Python with Pillow)
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
godot="${GODOT:-godot}"
out="${1:-/tmp/anim}"
shift || true
mechs=("$@")
if [ ${#mechs[@]} -eq 0 ]; then mechs=(lion velociraptor pterodactyl); fi
for mech in "${mechs[@]}"; do
  xvfb-run -a -s "-screen 0 1920x1080x24" "$godot" --path "$here" --fixed-fps 60 --rendering-driver opengl3 \
    --resolution 960x540 --script tools/anim_preview.gd -- --mech="$mech" --out="$out/$mech" > "$out/$mech.log" 2>&1 || true
  python3 - "$out/$mech" "$out/$mech" <<'PY'
import sys, os, glob
from PIL import Image
folder, base = sys.argv[1], sys.argv[2]
files = sorted(glob.glob(os.path.join(folder, "*.png")))
if not files:
    sys.exit("no frames in " + folder)
def fix(im):
    # The headless renderer writes these too bright: undo the extra gamma.
    im = im.convert("RGB")
    lut = [min(255, int(255 * ((((v / 255) + 0.055) / 1.055) ** 2.4 if v / 255 > 0.04045 else (v / 255) / 12.92) ** 0.85)) for v in range(256)]
    return im.point(lut * 3)
frames = [fix(Image.open(f)).resize((480, 270)) for f in files]
frames[0].save(base + ".gif", save_all=True, append_images=frames[1:], duration=50, loop=0)
# A sheet per part of the run: eight stills, four across, from the full-size frames.
parts = {}
for f in files:
    parts.setdefault(os.path.basename(f).split("_", 1)[1][:-4], []).append(f)
for name, names in parts.items():
    pick = [names[int(i * (len(names) - 1) / 7)] for i in range(8)] if len(names) >= 8 else names
    sheet = Image.new("RGB", (400 * 4, 225 * 2))
    for i, f in enumerate(pick):
        sheet.paste(fix(Image.open(f)).resize((400, 225)), (400 * (i % 4), 225 * (i // 4)))
    sheet.save("%s_%s.png" % (base, name))
print(base + ".gif", len(frames), "frames; sheets", ", ".join(parts))
PY
done
