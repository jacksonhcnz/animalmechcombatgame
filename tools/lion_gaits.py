#!/usr/bin/env python3
"""Writes the lion's gaits (walk, trot, gallop) into data/mechs/lion.json.

The legs are placed by inverse kinematics (the game plants each foot and bends the leg to reach it),
so the gaits give the footfall timing, how long each foot stays down, how high it lifts and how the
paw folds. The shoulder blades, spine, tail and head are keyframed curves, [time, degrees or
metres]. The numbers come from slow-motion footage of lions and tigers and the gait studies of big
cats:

- Walk: a four-beat lateral sequence (left hind, left fore, right hind, right fore), each foot on
  the ground about 60% of the stride, so three feet carry the weight most of the time. The head
  hangs low and steady, the shoulder blades roll up over the back as each front leg takes the
  weight, and the tail swings behind the hips.
- Trot: diagonal pairs (left hind with right fore), each foot down about 40% of the stride, with
  a short float between pairs.
- Gallop: the rotary gallop of cats: right hind, left hind, a float with the body stretched out,
  left fore, right fore, then a float with the body bunched up. The spine flexes and extends with
  it, the paws fold right up under the wrists, and the head stays level while the body pitches.

Run it after changing a curve: python3 tools/lion_gaits.py
"""
import json
import pathlib

PATH = pathlib.Path(__file__).resolve().parent.parent / "data" / "mechs" / "lion.json"

GAITS = [
    {"name": "walk", "speed": 0.4, "stride_length": 3.4, "body": {
        "bob": [[0.0, 0.0], [0.14, -0.07], [0.3, 0.025], [0.5, 0.0], [0.64, -0.07], [0.8, 0.025]],
        "pitch": [[0.0, 0.6], [0.25, -0.6], [0.5, 0.6], [0.75, -0.6]],
        "roll": [[0.1, 2.0], [0.6, -2.0]],
        "yaw": [[0.2, 2.5], [0.7, -2.5]],
        "drop": 0.2},
     "legs": {"duty": 0.62, "lift_front": 0.55, "lift_hind": 0.5, "reach_front": -0.3,
              "touchdown": {"rl": 0.0, "fl": 0.22, "rr": 0.5, "fr": 0.72},
              "curl_front": [[0.0, 0], [0.25, -55], [0.6, -40], [0.9, -5]],
              "curl_hind": [[0.0, 0], [0.3, -40], [0.7, -20], [0.95, 0]]}},
    {"name": "trot", "speed": 0.9, "blend": 0.2, "stride_length": 6.8, "body": {
        "bob": [[0.0, -0.04], [0.2, -0.14], [0.42, 0.1], [0.5, -0.04], [0.7, -0.14], [0.92, 0.1]],
        "pitch": [[0.1, 0.8], [0.35, -0.8], [0.6, 0.8], [0.85, -0.8]],
        "roll": [[0.1, 1.2], [0.6, -1.2]],
        "yaw": [[0.2, 1.5], [0.7, -1.5]],
        "drop": 0.22},
     "legs": {"duty": 0.42, "lift_front": 0.85, "lift_hind": 0.7, "reach_front": -0.3,
              "touchdown": {"rl": 0.0, "fr": 0.03, "rr": 0.5, "fl": 0.53},
              "curl_front": [[0.0, -5], [0.25, -75], [0.6, -55], [0.9, -5]],
              "curl_hind": [[0.0, 0], [0.3, -50], [0.7, -25], [0.95, 0]]}},
    {"name": "gallop", "speed": 1.35, "blend": 0.15, "stride_length": 10.5, "body": {
        "bob": [[0.0, -0.12], [0.18, -0.06], [0.33, 0.25], [0.45, -0.12], [0.62, -0.2], [0.8, 0.05], [0.9, 0.28]],
        "pitch": [[0.05, -2.0], [0.25, 5.0], [0.4, 3.0], [0.6, -5.0], [0.8, -3.0], [0.93, 0.0]],
        "roll": [[0.2, 1.5], [0.7, -1.5]],
        "yaw": [[0.2, 1.0], [0.7, -1.0]],
        "drop": 0.35},
     "legs": {"duty": 0.27, "duty_front": 0.23, "lift_front": 1.3, "lift_hind": 1.0, "reach_front": -0.15, "reach_hind": -0.4,
              "touchdown": {"rr": 0.0, "rl": 0.1, "fl": 0.42, "fr": 0.52},
              "curl_front": [[0.0, -10], [0.2, -85], [0.55, -65], [0.88, -5]],
              "curl_hind": [[0.0, -5], [0.3, -55], [0.7, -30], [0.95, 0]]}},
]

# The shoulder blades, by gait: they rock and ride up over the back as the leg below takes the
# weight (time 0 is that leg's footfall).
BLADE = {
    "walk": {"blade": [[0.0, -4], [0.31, 0], [0.62, 6], [0.8, 2], [0.95, -5]],
             "blade_lift": [[0.0, 0.0], [0.3, 0.05], [0.52, 0.08], [0.68, 0.03], [0.85, 0.0]]},
    "trot": {"blade": [[0.0, -6], [0.21, 0], [0.42, 8], [0.6, 3], [0.85, -6]],
             "blade_lift": [[0.0, 0.0], [0.2, 0.07], [0.36, 0.1], [0.5, 0.03], [0.75, 0.0]]},
    "gallop": {"blade": [[0.0, -10], [0.13, 0], [0.27, 12], [0.45, 6], [0.7, -6], [0.9, -12]],
               "blade_lift": [[0.0, 0.02], [0.13, 0.12], [0.27, 0.15], [0.45, 0.03], [0.8, 0.0]]},
}

# The spine (the hindquarters turning against the chest), the tail and the head, by gait. These
# run on the stride's own clock (phase 0).
BODY_PARTS = {
    "hips": {
        "walk": [{"axis": "y", "keys": [[0.15, -4], [0.65, 4]]}, {"axis": "x", "keys": [[0.0, 0], [0.25, 1], [0.5, 0], [0.75, 1]]}],
        "trot": [{"axis": "y", "keys": [[0.2, -3], [0.7, 3]]}, {"axis": "x", "keys": [[0.0, 0], [0.25, 1.5], [0.5, 0], [0.75, 1.5]]}],
        "gallop": [{"axis": "x", "keys": [[0.0, -6], [0.2, 2], [0.39, 9], [0.6, 0], [0.86, -12]]}, {"axis": "y", "keys": [[0.2, 2], [0.7, -2]]}],
    },
    "tail": {
        "walk": [{"axis": "y", "keys": [[0.3, 9], [0.8, -9]]}, {"axis": "x", "keys": [[0.0, -6], [0.25, -4], [0.5, -6], [0.75, -4]]}],
        "trot": [{"axis": "y", "keys": [[0.3, 7], [0.8, -7]]}, {"axis": "x", "keys": [[0.0, 2], [0.25, 6], [0.5, 2], [0.75, 6]]}],
        "gallop": [{"axis": "x", "keys": [[0.0, 8], [0.39, 18], [0.6, 10], [0.86, 0]]}, {"axis": "y", "keys": [[0.2, 4], [0.7, -4]]}],
    },
    "tail_tip": {
        "walk": [{"axis": "y", "keys": [[0.45, 14], [0.95, -14]]}, {"axis": "x", "keys": [[0.0, 12], [0.5, 16]]}],
        "trot": [{"axis": "y", "keys": [[0.45, 12], [0.95, -12]]}, {"axis": "x", "keys": [[0.0, 10], [0.5, 14]]}],
        "gallop": [{"axis": "x", "keys": [[0.1, 4], [0.5, 20], [0.95, 2]]}, {"axis": "y", "keys": [[0.35, 8], [0.85, -8]]}],
    },
    "head": {
        "walk": [{"axis": "x", "keys": [[0.0, -6.5], [0.25, -4.5], [0.5, -6.5], [0.75, -4.5]]},
                 {"axis": "py", "keys": [[0.0, 0.0], [0.14, 0.04], [0.3, -0.01], [0.5, 0.0], [0.64, 0.04], [0.8, -0.01]]}],
        "trot": [{"axis": "x", "keys": [[0.0, -4], [0.2, -2], [0.45, -5.5], [0.5, -4], [0.7, -2], [0.95, -5.5]]},
                 {"axis": "py", "keys": [[0.0, 0.02], [0.2, 0.07], [0.42, -0.05], [0.5, 0.02], [0.7, 0.07], [0.92, -0.05]]}],
        "gallop": [{"axis": "x", "keys": [[0.0, -8], [0.3, -10], [0.6, -6], [0.9, -8]]},
                   {"axis": "py", "keys": [[0.0, 0.09], [0.2, 0.03], [0.39, -0.2], [0.55, 0.03], [0.7, 0.12], [0.9, -0.18]]}],
    },
}


def flip_x(channels):
    """Hindquarters and tail reach backwards (+z), where turning about x the positive way moves
    them down: the curves above are written as "up is positive", so they are turned round here."""
    out = []
    for c in channels:
        c = dict(c)
        if c["axis"] == "x":
            c["keys"] = [[t, -v] for t, v in c["keys"]]
        out.append(c)
    return out


def main():
    mech = json.loads(PATH.read_text())
    animation = mech["animation"]
    for key in ["stride_length", "bob_m", "stalk_drop_m", "sway_yaw_deg", "sway_roll_deg", "sway_pitch_deg"]:
        animation.pop(key, None)
    animation["gaits"] = GAITS
    parts = {p["id"]: p for p in mech["parts"]}
    for side in ["fl", "fr", "rl", "rr"]:
        front = side.startswith("f")
        upper, lower, end = (f"leg_{side}", f"forearm_{side}", f"paw_{side}") if front else (f"leg_{side}", f"shin_{side}", f"foot_{side}")
        for part_id in [upper, lower, end]:
            parts[part_id]["anim"].pop("walk", None)
            parts[part_id]["anim"].pop("gait", None)
        # The foot is placed on the ground and the leg reaches for it (inverse kinematics).
        parts[upper]["anim"]["ik"] = {"lower": lower, "end": end, "leg": side}
        if front:
            blade = parts[f"scapula_{side}"]["anim"]
            blade.pop("walk", None)
            gait = {}
            for g in GAITS:
                name = g["name"]
                phase = g["legs"]["touchdown"][side]
                gait[name] = [{"axis": "x", "phase": phase, "keys": BLADE[name]["blade"]},
                              {"axis": "py", "phase": phase, "keys": BLADE[name]["blade_lift"]}]
            blade["gait"] = gait
    for part_id, gait in BODY_PARTS.items():
        anim = parts[part_id].setdefault("anim", {})
        anim.pop("walk", None)
        anim["gait"] = {name: (flip_x(ch) if part_id != "head" else ch) for name, ch in gait.items()}
    # The head stays level while the body pitches, as a big cat's does.
    parts["head"]["anim"]["stabilize"] = 0.8
    PATH.write_text(json.dumps(mech, indent="\t"))


if __name__ == "__main__":
    main()
