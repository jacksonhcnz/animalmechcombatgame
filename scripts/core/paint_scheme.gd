class_name PaintScheme
extends RefCounted
## A mech's paint: three colours for its palette's tones, written "#body,#trim,#detail"
## (e.g. "#3fae6a,#f2f2ee,#2a6b45"). Body is the main colour of the plates ("primary" in the
## mech data), trim the accent pieces ("accent") and detail the shaded parts ("dark"). An empty
## colour keeps the mech's own. The old single colour ("#3fae6a") still works: it paints the
## body and a darker shade of it as detail. The body colour comes first, so a game from before
## schemes reads the first seven characters as a plain colour.

const TONES: Array[String] = ["primary", "accent", "dark"]
const NAMES := {"primary": "Body", "accent": "Trim", "dark": "Detail"}
const MAX_LENGTH := 23


## The colours in a scheme: {"primary": "#rrggbb" or "", "accent": ..., "dark": ...}.
static func parse(scheme: String) -> Dictionary:
	var colours := {"primary": "", "accent": "", "dark": ""}
	var bits := scheme.strip_edges().left(MAX_LENGTH).split(",")
	if bits.size() == 1:
		if _valid(bits[0]):
			colours["primary"] = _hex(bits[0])
			colours["dark"] = "#" + Color.html(bits[0]).darkened(0.35).to_html(false)
		return colours
	for i in mini(bits.size(), TONES.size()):
		if _valid(bits[i]):
			colours[TONES[i]] = _hex(bits[i])
	return colours


## A scheme from colours ({"primary", "accent", "dark"}, any left out or "" keeps the mech's own).
static func make(colours: Dictionary) -> String:
	var bits: Array[String] = []
	for tone in TONES:
		var hex := str(colours.get(tone, ""))
		bits.append(_hex(hex) if _valid(hex) else "")
	if bits == ["", "", ""]:
		return ""
	return ",".join(bits)


## A scheme as it should be stored and sent: tidied, or "" if it has no valid colour.
static func clean(scheme: String) -> String:
	return make(parse(scheme))


## A mech's data with the scheme painted on (changes `def` in place; pass a copy).
static func apply(def: Dictionary, scheme: String) -> void:
	var colours := parse(scheme)
	if not def.has("palette"):
		return
	for tone in TONES:
		if colours[tone] != "" and (def["palette"] as Dictionary).has(tone):
			def["palette"][tone] = colours[tone]


## The colours a mech shows with a scheme: its own palette with the scheme's colours on top.
static func shown(mech_id: String, scheme: String) -> Dictionary:
	var palette: Dictionary = GameData.get_entry("mechs", mech_id).get("palette", {})
	var colours := parse(scheme)
	var result := {}
	for tone in TONES:
		result[tone] = colours[tone] if colours[tone] != "" else str(palette.get(tone, "#808080"))
	return result


static func _valid(hex: String) -> bool:
	return hex.begins_with("#") and hex.length() == 7 and Color.html_is_valid(hex)


static func _hex(hex: String) -> String:
	return "#" + Color.html(hex).to_html(false)
