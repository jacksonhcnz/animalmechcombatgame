class_name Vr
extends RefCounted
## Virtual reality (PC VR through OpenXR: SteamVR headsets, or a Quest over Link, Air Link or
## Virtual Desktop).
##
## VR is started from the command line, not switched on in a running game: the game is launched with
## `--xr-mode on --rendering-driver vulkan` (the "(VR)" shortcut, or Options > VR > Restart in VR,
## which does it for you). Without those flags OpenXR never starts, so playing on a monitor is
## exactly as before. Once the headset is running, VrRig (made the first time Settings.apply_all()
## runs, and kept on the tree root from then on) does the rest. See vr_rig.gd.
##
## Options > VR: controls ("motion": the controllers act as a gamepad; "usual": keyboard, mouse,
## gamepad or HOTAS, with the headset only for looking; "levers": grab a throttle and a joystick in
## the cockpit), aiming ("head": the guns follow your gaze; "hand": they follow the right controller)
## and the comfort vignette.

## The command-line flags that start the game in VR.
const VR_ARGS: Array[String] = ["--xr-mode", "on", "--rendering-driver", "vulkan"]
const FLAT_ARGS: Array[String] = ["--xr-mode", "off"]

static var rig: VrRig


## Whether a headset is in use (or a simulated one, in tests).
static func active() -> bool:
	return rig != null and is_instance_valid(rig)


## Whether this mech is being flown from inside the headset: the VR view sits in its cockpit.
static func in_cockpit(mech: Mech) -> bool:
	return active() and mech != null and is_instance_valid(mech) and rig.mech == mech


## Starts VR if OpenXR is running (the game was launched with the VR flags). Safe to call often.
static func ensure(tree: SceneTree) -> void:
	if active() or tree == null or DisplayServer.get_name() == "headless":
		return
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		_make(tree, false)
	elif asked_for_vr():
		_report_failure()


## A rig without a headset, for tests: everything but the headset itself.
static func start_simulated(tree: SceneTree) -> VrRig:
	if active():
		return rig
	return _make(tree, true)


static func stop() -> void:
	if active():
		rig.shut_down()
		rig.queue_free()
	rig = null


static func _make(tree: SceneTree, simulated: bool) -> VrRig:
	rig = VrRig.new()
	rig.name = "VrRig"
	rig.simulated = simulated
	tree.root.add_child.call_deferred(rig)
	return rig


## Whether the game was started with the VR flags.
static func asked_for_vr() -> bool:
	var args := OS.get_cmdline_args()
	var at := args.find("--xr-mode")
	return at >= 0 and at + 1 < args.size() and args[at + 1] == "on"


static var _reported: bool = false


static func _report_failure() -> void:
	if _reported:
		return
	_reported = true
	OS.alert("VR could not start. Check that SteamVR (or the Oculus app) is running and the headset is connected, then start the game in VR again.\n\nThe game will carry on on the monitor.", "Animal Mech Combat: VR")


## Restarts the game in VR (or back on the monitor).
static func restart(into_vr: bool) -> void:
	var args := PackedStringArray(VR_ARGS if into_vr else FLAT_ARGS)
	OS.set_restart_on_exit(true, args)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.quit()
