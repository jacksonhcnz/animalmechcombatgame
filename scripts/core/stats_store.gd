class_name StatsStore
extends RefCounted
## Your player stats, kept on your own PC in user://stats.json. No server stores them.
##
## {"kills", "deaths", "shots", "hits", "games": {"1v1": 4, "2v2": 1, "ffa": 2}, "wins": {"1v1": 3}}
##
## The match server decides what happened and tells your game (NetSession sends the changes, or
## adds them straight here when this PC runs the match: offline practice and hosting):
## - kills of enemies and your deaths, while a match is on;
## - shots: one per trigger pull of a ranged weapon, and a hit when that shot hurts an enemy
##   (Mech.shot_counted), so pellets and blasts count once;
## - a game in its format ("1v1", "2v2", "3v3", "2v1" if teams were uneven, "ffa"), and a win, for
##   everyone still there when the match ends.
##
## Joining a server, your game sends your stats with it, and the server shows everyone's to everyone
## playing there (kept in memory while you're connected, never saved). They are your own count, so
## a modified game could send anything: they are for fun, not proof.

## The formats with their own columns; anything else is shown under "Other".
const FORMATS: Array[String] = ["1v1", "2v2", "3v3"]
const COUNTERS: Array[String] = ["kills", "deaths", "shots", "hits"]
## Pilots need this many games before they are ranked by a ratio (K/D, accuracy, win rate)...
const MIN_GAMES := 3
## ...and this many shots before they are ranked by accuracy.
const MIN_SHOTS := 20

static var path: String = SaveDir.file("stats.json")
static var _mine: Dictionary = {}
static var _loaded: bool = false


## Forgets what was read, so the next call reads the file again (tests, or a new path).
static func reset() -> void:
	_mine = {}
	_loaded = false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_mine = blank()
	if FileAccess.file_exists(path):
		_mine = clean_record(JSON.parse_string(FileAccess.get_file_as_string(path)))


static func blank() -> Dictionary:
	return {"kills": 0, "deaths": 0, "shots": 0, "hits": 0, "games": {}, "wins": {}}


## Your stats (a copy).
static func mine() -> Dictionary:
	_ensure()
	return _mine.duplicate(true)


static func add(counter: String, amount: int = 1) -> void:
	apply({counter: amount})


static func add_game(format: String, won: bool) -> void:
	apply({"games": {format: 1}, "wins": {format: 1} if won else {}})


## Adds a change from the match server ({"kills": 1, "shots": 12, "games": {"2v2": 1}, ...}).
static func apply(change: Variant) -> void:
	_ensure()
	merge(_mine, change)


## Adds a change to any stats record (made whole first if it isn't).
static func merge(into: Dictionary, change: Variant) -> void:
	var delta := clean(change)
	for counter in COUNTERS:
		into[counter] = int(into.get(counter, 0)) + int(delta[counter])
	for table in ["games", "wins"]:
		if not into.get(table) is Dictionary:
			into[table] = {}
		for format in delta[table]:
			into[table][format] = int(into[table].get(format, 0)) + int(delta[table][format])


## Whether a change has nothing in it.
static func is_empty_change(change: Dictionary) -> bool:
	var delta := clean(change)
	return COUNTERS.all(func(c: String) -> bool: return delta[c] == 0) and delta["games"].is_empty() and delta["wins"].is_empty()


static func save() -> bool:
	_ensure()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save your stats to %s" % path)
		return false
	file.store_string(JSON.stringify(_mine))
	file.close()
	return true


## Clears your stats.
static func wipe() -> void:
	_mine = blank()
	_loaded = true
	save()


## A stats record (or a change to one) with every field the right type and nothing else, from
## anything. Counts are whole and not below 0; at most 12 formats are kept.
static func clean(raw: Variant) -> Dictionary:
	var record := blank()
	if not raw is Dictionary:
		return record
	for counter in COUNTERS:
		var value: Variant = raw.get(counter, 0)
		record[counter] = maxi(0, int(value)) if (value is int or value is float) else 0
	for table in ["games", "wins"]:
		var counts: Variant = raw.get(table, {})
		if counts is Dictionary:
			for format in counts:
				var value: Variant = counts[format]
				if record[table].size() < 12 and (value is int or value is float) and int(value) > 0:
					record[table][str(format).left(8)] = int(value)
	return record


## A whole stats record that also makes sense: no more hits than shots, and no more wins in a
## format than games in it (for stats another pilot's game sent, or a file).
static func clean_record(raw: Variant) -> Dictionary:
	var record := clean(raw)
	record["hits"] = mini(int(record["hits"]), int(record["shots"]))
	for format in record["wins"].keys():
		var cap := int(record["games"].get(format, 0))
		if cap <= 0:
			record["wins"].erase(format)
		else:
			record["wins"][format] = mini(int(record["wins"][format]), cap)
	return record


# ------------------------------------------------------------------ working out the columns
# Static, for any record: yours, or a row of the pilots on a server ({"name", "id", stats...}).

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


## Games (or with `table` "wins", wins) in one of FORMATS, or "other" for every other format.
static func games_in(row: Dictionary, format: String, table: String = "games") -> int:
	var games: Variant = row.get(table, {})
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


## Whether a pilot has played enough to be ranked by a column (ratios need MIN_GAMES games, and
## accuracy MIN_SHOTS shots, so one lucky game doesn't top the table).
static func qualifies(row: Dictionary, column: String) -> bool:
	match column:
		"kd", "win_rate":
			return total_games(row) >= MIN_GAMES
		"accuracy":
			return total_games(row) >= MIN_GAMES and int(row.get("shots", 0)) >= MIN_SHOTS
	return true


## Ranks rows by a column, best first: [[rank, or 0 for not yet ranked, row], ...]. Pilots who
## don't qualify yet come after everyone ranked. Ties share a rank.
static func ranked(rows: Array, column: String) -> Array:
	var ranked_rows := rows.filter(func(row: Dictionary) -> bool: return qualifies(row, column))
	var others := rows.filter(func(row: Dictionary) -> bool: return not qualifies(row, column))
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
	var last := 0.0
	for i in ranked_rows.size():
		var v := value(ranked_rows[i], column)
		if i == 0 or not is_equal_approx(v, last):
			rank = i + 1
		last = v
		result.append([rank, ranked_rows[i]])
	for row in others:
		result.append([0, row])
	return result
