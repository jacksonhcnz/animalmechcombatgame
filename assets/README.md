# assets

Art and audio. Everything in this folder is licensed under CC BY-SA 4.0 (see `LICENSE` here) unless `CREDITS.md` says otherwise. No AI-generated content.

## models

`models/cockpit.glb` is the cockpit pod every mech's pilot sits in, exported from `cockpit_model_vr1.blend` (Blender 2.82). The `.blend` itself is kept out of the project: Godot tries to import `.blend` files with Blender and fails without it. To change the cockpit, edit the `.blend`, then File > Export > glTF 2.0, choose glTF Binary (`.glb`), turn on Apply Modifiers (the hull and consoles are mirrored), leave out the camera, and save over `models/cockpit.glb`. The pilot faces Blender's -Y with their eyes at (0, -0.2, 1.6) (`CockpitInterior.EYE`, or a mech's `cockpit_frame.eye`). The two textures next to it are pulled out of the model by Godot when it imports it.
