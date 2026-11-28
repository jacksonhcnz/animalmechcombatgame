class_name StatsStore
extends RefCounted
## Player stats, kept by whoever runs the match, next to weapon XP (see XpStore): a dedicated
## server keeps everyone's in data/stats.json; a game hosting or playing offline practice keeps its
## own in user://stats.json. Pilots are filed under the hash of their key, like their XP, and only
## people are counted (not computer pilots).
##
## {"players": {hash: {"name", "kills", "deaths", "shots", "hits",
##   "games": {"1v1": 4, "2v2": 1, "ffa": 2}, "wins": {"1v1": 3}, "updated": unix}}}
##
## Kills and deaths count in the timed part of a match. A shot is one trigger pull of a ranged
## weapon, and a hit is a shot that hurt an enemy (Mech.shot_counted). A game counts for everyone
## still there when the match ends; its format is the team sizes then ("2v2", or "2v1" if someone
## left), or "ffa" for a free-for-all.

## The formats the stats page has columns for; anything else is shown under "Other".
const FORMATS: Array[String] = ["1v1", "2v2", "3v3"]
## Players need this many games before they are ranked by a ratio (K/D, accuracy, win rate)...
const MIN_GAMES := 3
## ...and this many shots before they are ranked by accuracy.
const MIN_SHOTS := 20
## How many players the stats page lists at most (the most played first).
const PAGE_LIMIT := 500

var path: String = ""
var _data: Dictionary = {}

static var _shared: StatsStore


## The store next to the weapon XP in use (so a test or --data-dir moving the XP moves this too).
static func shared() -> StatsStore:
	if _shared == null or _shared.path.get_base_dir() != XpStore.shared().path.get_base_dir():
		_shared = StatsStore.new(XpStore.shared().path.get_base_dir().path_join("stats.json"))
	return _shared


## Uses another file from now on (tests, or --data-dir).
static func use_path(file: String) -> void:
	_shared = StatsStore.new(file)


func _init(file: String) -> void:
	path = file
	_data = {"players": {}}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and parsed.get("players") is Dictionary:
			_data["players"] = parsed["players"]


func save() -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save player stats to %s" % path)
		return false
	file.store_string(JSON.stringify(_data))
	file.close()
	return true


func _record(key_hash: String, pilot_name: String) -> Dictionary:
	var record: Variant = _data["players"].get(key_hash)
	if not record is Dictionary:
		record = {}
	for counter in ["kills", "deaths", "shots", "hits"]:
		record[counter] = int(record.get(counter, 0))
	for table in ["games", "wins"]:
		if not record.get(table) is Dictionary:
			record[table] = {}
	if pilot_name != "":
		record["name"] = pilot_name
	elif not record.has("name"):
		record["name"] = "Pilot"
	record["updated"] = int(Time.get_unix_time_from_system())
	_data["players"][key_hash] = record
	return record


## Adds to one of a pilot's counters ("kills", "deaths", "shots" or "hits").
func add(key_hash: String, counter: String, pilot_name: String = "", amount: int = 1) -> void:
	if key_hash == "":
		return
	var record := _record(key_hash, pilot_name)
	record[counter] = int(record.get(counter, 0)) + amount


## Counts a finished game in `format` ("1v1"...), and a win if `won`.
func add_game(key_hash: String, format: String, won: bool, pilot_name: String = "") -> void:
	if key_hash == "":
		return
	var record := _record(key_hash, pilot_name)
	record["games"][format] = int(record["games"].get(format, 0)) + 1
	if won:
		record["wins"][format] = int(record["wins"].get(format, 0)) + 1


## A pilot's stats (a copy), or {} if they have none.
func player(key_hash: String) -> Dictionary:
	var record: Variant = _data["players"].get(key_hash)
	return (record as Dictionary).duplicate(true) if record is Dictionary else {}


func player_count() -> int:
	return _data["players"].size()


## Adds the stats of a pilot's old keys to their current one ("Make new key").
func migrate(key_hash: String, old_hashes: Array) -> bool:
	var moved := false
	for old in old_hashes:
		var old_hash := str(old)
		if old_hash == key_hash or not _data["players"].has(old_hash):
			continue
		var old_record: Dictionary = _data["players"][old_hash]
		var record := _record(key_hash, "")
		if str(record.get("name", "Pilot")) == "Pilot":
			record["name"] = old_record.get("name", "Pilot")
		for counter in ["kills", "deaths", "shots", "hits"]:
			record[counter] = int(record[counter]) + int(old_record.get(counter, 0))
		for table in ["games", "wins"]:
			var theirs: Variant = old_record.get(table, {})
			if theirs is Dictionary:
				for format in theirs:
					record[table][format] = int(record[table].get(format, 0)) + int(theirs[format])
		_data["players"].erase(old_hash)
		moved = true
	return moved


## The stats page's list: each player's stats with a short id (the start of their key's hash, so
## a pilot can find their own row, which gives nothing of the key away), the most played first.
func page() -> Array:
	var rows := []
	for key_hash in _data["players"]:
		var record: Dictionary = _data["players"][key_hash]
		var row := record.duplicate(true)
		row.erase("updated")
		row["id"] = str(key_hash).left(12)
		row["updated"] = int(record.get("updated", 0))
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return total_games(a) > total_games(b))
	return rows.slice(0, PAGE_LIMIT)


# ------------------------------------------------------------------ working out the columns
# Static, so the stats screen can use them on a page fetched from a server.

static func total_games(row: Dictionary) -> int:
	var count := 0
	var games: Variant = row.get("games", {})
	if games is Dictionary:
		for format in games:
			count += int(games[format])
	return count


static func total_wins(row: Dictionary) -> int:
	var count := 0
	var wins: Variant = row.get("wins", {})
	if wins is Dictionary:
		for format in wins:
			count += int(wins[format])
	return count


## Games in one of FORMATS, or "other" for every other format together.
static func games_in(row: Dictionary, format: String) -> int:
	var games: Variant = row.get("games", {})
	if not games is Dictionary:
		return 0
	if format != "other":
		return int(games.get(format, 0))
	var count := 0
	for key in games:
		if not FORMATS.has(str(key)):
			count += int(games[key])
	return count


## Kills per death (kills alone while there are no deaths).
static func kd(row: Dictionary) -> float:
	return float(row.get("kills", 0)) / maxf(1.0, float(row.get("deaths", 0)))


## Hits per shot, 0 to 1.
static func accuracy(row: Dictionary) -> float:
	var shots := int(row.get("shots", 0))
	return float(row.get("hits", 0)) / float(shots) if shots > 0 else 0.0


static func win_rate(row: Dictionary) -> float:
	var games := total_games(row)
	return float(total_wins(row)) / float(games) if games > 0 else 0.0


## The value a column sorts by.
static func value(row: Dictionary, column: String) -> float:
	match column:
		"kd":
			return kd(row)
		"accuracy":
			return accuracy(row)
		"win_rate":
			return win_rate(row)
		"kills", "deaths", "shots", "hits":
			return float(row.get(column, 0))
		"wins":
			return float(total_wins(row))
		"games":
			return float(total_games(row))
		"1v1", "2v2", "3v3", "other":
			return float(games_in(row, column))
	return 0.0


## Whether a player has played enough to be ranked by a column (ratios need MIN_GAMES games, and
## accuracy MIN_SHOTS shots, so one lucky game doesn't top the table).
## (A server's page says which minimums it uses; `games` and `shots` take those.)
static func qualifies(row: Dictionary, column: String, games: int = MIN_GAMES, shots: int = MIN_SHOTS) -> bool:
	match column:
		"kd", "win_rate":
			return total_games(row) >= games
		"accuracy":
			return total_games(row) >= games and int(row.get("shots", 0)) >= shots
	return true


## Ranks rows by a column, best first: [[rank or 0 for unranked, row], ...]. Players who don't yet
## qualify are listed after everyone ranked, unranked. Ties share a rank.
static func ranked(rows: Array, column: String, games: int = MIN_GAMES, shots: int = MIN_SHOTS) -> Array:
	var ranked_rows := rows.filter(func(row: Dictionary) -> bool: return qualifies(row, column, games, shots))
	var others := rows.filter(func(row: Dictionary) -> bool: return not qualifies(row, column, games, shots))
	var better := func(a: Dictionary, b: Dictionary) -> bool:
		var va := value(a, column)
		var vb := value(b, column)
		if not is_equal_approx(va, vb):
			return va > vb
		if total_games(a) != total_games(b):
			return total_games(a) > total_games(b)
		return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
	ranked_rows.sort_custom(better)
	others.sort_custom(better)
	var result := []
	var rank := 0
	var last := NAN
	for i in ranked_rows.size():
		var v := value(ranked_rows[i], column)
		if i == 0 or not is_equal_approx(v, last):
			rank = i + 1
		last = v
		result.append([rank, ranked_rows[i]])
	for row in others:
		result.append([0, row])
	return result
