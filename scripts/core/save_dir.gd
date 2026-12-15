class_name SaveDir
extends RefCounted
## Where the player's own files are kept: user://, the game's folder. A test or tool run with
## `--script` gets a folder of its own inside it instead, so it can never read, change or delete the
## real careers, loadouts, inventories or settings, whatever it does.

const CHILD := "AMC_SCRIPT_RUN"

static var _root: String = ""


static func root() -> String:
	if _root == "":
		_root = "user://"
		var args := OS.get_cmdline_args()
		# A game the script starts (a server to join, say) inherits the variable.
		if args.has("--script") or args.has("-s") or OS.get_environment(CHILD) == "1":
			_root = "user://script_runs/"
			OS.set_environment(CHILD, "1")
			DirAccess.make_dir_recursive_absolute(_root)
	return _root


## The full path of one of the player's files.
static func file(name: String) -> String:
	return root() + name
