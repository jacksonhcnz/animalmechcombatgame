class_name ChatLog
extends RefCounted
## What everyone said over the radio in a match, both teams', with when and the kills and rounds in
## between. Saved as a text file in user://chat_logs when the match ends (or you leave it), the last
## KEEP of them. A temporary tool for checking that the computer pilots talk to each other; the
## Chat logs screen (ChatLogView) reads them.

const KEEP := 30

static var dir: String = SaveDir.file("chat_logs")

## The match being played here now, for the Chat logs screen (null between matches).
static var live: ChatLog

var title: String = ""
## Each line: {"round", "time" (seconds into the round), "team" (0 for a note), "name", "text"}.
var lines: Array[Dictionary] = []
var teams: Array = ["Blue", "Red"]


func _init(match_title: String = "", team_names: Array = []) -> void:
	title = match_title
	if team_names.size() == 2:
		teams = team_names


func add(team: int, who: String, text: String, round_number: int, time: float) -> void:
	lines.append({"round": round_number, "time": time, "team": team, "name": who, "text": text})


func note(text: String, round_number: int, time: float) -> void:
	add(0, "", text, round_number, time)


## Whether anybody has said anything (notes alone aren't worth a file).
func has_talk() -> bool:
	return lines.any(func(l: Dictionary) -> bool: return int(l["team"]) > 0)


## The log as text. `only_team` hides what the other team says (0: show everything).
func text(only_team: int = 0) -> String:
	var out := PackedStringArray([title, ""])
	var at_round := -1
	for line in lines:
		if int(line["round"]) != at_round:
			at_round = int(line["round"])
			out.append("--- Round %d ---" % at_round)
		var team := int(line["team"])
		if only_team > 0 and team > 0 and team != only_team:
			continue
		var stamp := "[%d:%02d]" % [int(line["time"]) / 60, int(line["time"]) % 60]
		out.append("%s  * %s" % [stamp, line["text"]] if team <= 0 else "%s  %s / %s: %s" % [stamp, teams[team - 1] if team <= teams.size() else "Team %d" % team, line["name"], line["text"]])
	return "\n".join(out) + "\n"


## Writes the log to its own file and drops the oldest ones. Returns the path, "" if there was
## nothing to write.
func save() -> String:
	if not has_talk():
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var path := dir.path_join(stamp + ".txt")
	var n := 2
	while FileAccess.file_exists(path):
		path = dir.path_join("%s_%d.txt" % [stamp, n])
		n += 1
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(text())
	file.close()
	var all := saved()
	for old in all.slice(KEEP):
		DirAccess.remove_absolute(dir.path_join(old))
	return path


## The saved logs' file names, newest first.
static func saved() -> Array[String]:
	var names: Array[String] = []
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".txt"):
				names.append(file)
	names.sort()
	names.reverse()
	return names


static func read(file: String) -> String:
	return FileAccess.get_file_as_string(dir.path_join(file.get_file()))
