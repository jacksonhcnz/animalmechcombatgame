class_name PlayerKey
extends RefCounted
## The pilot's secret key: who they are to a server, for their online inventory. It is made the first time the
## game needs it and kept in user://player_key.json. A server never stores the key itself, only a
## hash of it (see LockerStore), so its files do not give anyone's key away.
##
## Players see it as a recovery code, "AMC-7F3K-QX92-M4TD-8BWE-R1PZ": 19 random characters and a
## check character, so a mistyped code is caught. Restoring the code on another device (or in the
## browser) brings the same inventory there.
##
## "Make new key" keeps the old key in a list; the next time the game joins a server it tells the
## server both, the server moves the inventory to the new key, and the old code stops working there.

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const DATA_LENGTH := 19
const PREFIX := "AMC"
const KEEP_OLD := 8

static var path: String = SaveDir.file("player_key.json")
static var _key: String = ""
static var _old: Array[String] = []
static var _backed_up: bool = false
static var _loaded: bool = false


## Forgets what was read, so the next call reads the file again (used by tests).
static func reset() -> void:
	_key = ""
	_old = []
	_backed_up = false
	_loaded = false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			var stored := normalize(str(parsed.get("key", "")))
			if stored != "":
				_key = stored
			for old in parsed.get("old_keys", []):
				var cleaned := normalize(str(old))
				if cleaned != "" and cleaned != _key:
					_old.append(cleaned)
			_backed_up = bool(parsed.get("backed_up", false))
	if _key == "":
		_key = generate()
		_save()


static func _save() -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"key": _key, "old_keys": _old, "backed_up": _backed_up}, "\t"))


## The key (its 19 characters, no dashes).
static func key() -> String:
	_ensure()
	return _key


## Keys this device used before "Make new key", for the server to move their inventory over.
static func old_keys() -> Array[String]:
	_ensure()
	return _old.duplicate()


## The recovery code to show and back up.
static func code() -> String:
	return format(key())


## The hash a server files the key's inventory under.
static func hash_of(raw_key: String) -> String:
	return ("amc-player-key:" + raw_key).sha256_text()


static func my_hash() -> String:
	return hash_of(key())


## Whether the player has copied or saved the code since it was made.
static func backed_up() -> bool:
	_ensure()
	return _backed_up


static func mark_backed_up() -> void:
	_ensure()
	_backed_up = true
	_save()


## A fresh random key.
static func generate() -> String:
	var bytes := Crypto.new().generate_random_bytes(DATA_LENGTH)
	var out := ""
	for b in bytes:
		out += ALPHABET[b & 31]
	return out


static func _check_char(data: String) -> String:
	var total := 0
	for i in data.length():
		total += (ALPHABET.find(data[i]) + 1) * (i + 1)
	return ALPHABET[total % 32]


## "AMC-XXXX-XXXX-XXXX-XXXX-XXXX" for a key.
static func format(raw_key: String) -> String:
	var full := raw_key + _check_char(raw_key)
	var groups: Array[String] = [PREFIX]
	for i in range(0, full.length(), 4):
		groups.append(full.substr(i, 4))
	return "-".join(groups)


## The key inside a typed or pasted recovery code, or "" if it is not a valid code. Spaces, dashes,
## lower case and the easily mixed-up letters O, I and L are all accepted.
static func parse(text: String) -> String:
	var cleaned := text.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if cleaned.begins_with(PREFIX) and cleaned.length() == PREFIX.length() + DATA_LENGTH + 1:
		cleaned = cleaned.substr(PREFIX.length())
	cleaned = cleaned.replace("O", "0").replace("I", "1").replace("L", "1")
	if cleaned.length() != DATA_LENGTH + 1:
		return ""
	for c in cleaned:
		if ALPHABET.find(c) < 0:
			return ""
	var data := cleaned.substr(0, DATA_LENGTH)
	return data if _check_char(data) == cleaned.substr(DATA_LENGTH) else ""


## A stored key (19 characters) cleaned, or "" if it is not one.
static func normalize(raw_key: String) -> String:
	var cleaned := raw_key.strip_edges().to_upper()
	if cleaned.length() != DATA_LENGTH:
		return ""
	for c in cleaned:
		if ALPHABET.find(c) < 0:
			return ""
	return cleaned


## Uses the key in a recovery code from now on (its inventory replaces this device's). Returns false for
## a code that is not valid.
static func restore(text: String) -> bool:
	var restored := parse(text)
	if restored == "":
		return false
	_ensure()
	if restored == _key:
		return true
	_key = restored
	_old.erase(restored)
	_backed_up = true
	_save()
	return true


## Makes a new key for a code that may have got out. The old key is remembered so servers move its
## inventory to the new one the next time the game joins them.
static func make_new() -> String:
	_ensure()
	_old.push_front(_key)
	while _old.size() > KEEP_OLD:
		_old.pop_back()
	_key = generate()
	_backed_up = false
	_save()
	return code()


## What a key file says: the code and how to use it.
static func file_text() -> String:
	return "Animal Mech Combat - recovery code\n\n%s\n\nKeep this safe: anyone with this code can use your online inventory.\nTo use it on another computer or in a browser: Options > Account > Restore.\n" % code()


## The code inside a key file's text (or any text with a code in it), or "".
static func find_code(text: String) -> String:
	var regex := RegEx.create_from_string("AMC[- ]?[0-9A-Za-z]{4}[- ]?[0-9A-Za-z]{4}[- ]?[0-9A-Za-z]{4}[- ]?[0-9A-Za-z]{4}[- ]?[0-9A-Za-z]{4}")
	var found := regex.search(text.to_upper())
	return found.get_string() if found != null and parse(found.get_string()) != "" else ""
