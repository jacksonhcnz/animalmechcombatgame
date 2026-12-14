class_name Contracts
extends RefCounted
## Story mode's contract pieces that don't depend on a career's state: pilot ranks, the role a build
## reads as, how well a pilot fits a team, and what a team's services do. The data is in
## data/career.json ("pilot_ranks", "roles", "contracts", and each team's "profile").
##
## A team's profile: {"theme", "requires" ({} for any mech, {"mechs": [...]} for those mechs only,
## or {"gear": [...]} for a pilot carrying one of those gun types, weapons or equipment), "need" (a role id, or
## "any"), "base_cut", "services"}. The services a contract carries:
##   repair_share     the share of every repair the team pays (0 to 1)
##   parts_discount   off part upgrades: {"all": 0.15} or by track, {"armour": 0.3}
##   win_bonus        paid to you on top of your share of a win, as a share of the league's win prize
##   salvage          paid to you per kill, as a share of the league's win prize
##   insurance        the share of your bill for rebuilding or replacing a destroyed part it pays
##   teammates        your teammates' AI level ("hard"), if better than the league's
##   scouting         true: the opponent's guns and gear are shown before each match
##   tuning           free stat changes on your mech and your teammates' ({"speed_mult": 0.05})
##   fame             pilot rank points are multiplied by this
##   tactics          true: a tactics coach: orders for your teammates before a match, and they refuse half as often during it

const SERVICE_KEYS: Array[String] = ["repair_share", "parts_discount", "win_bonus", "salvage", "insurance", "teammates", "scouting", "tuning", "fame", "tactics"]


static func table() -> Dictionary:
	return Career.table()


## --- Pilot rank ---

static func ranks() -> Array:
	return table().get("pilot_ranks", {}).get("ranks", [])


## Where a points total puts a pilot: {"id", "name", "index", "points", "next" (the next rank's
## name, "" at the top), "next_points"}.
static func rank_for(points: int) -> Dictionary:
	var list := ranks()
	var index := 0
	for i in list.size():
		if points >= int(list[i]["points"]):
			index = i
	var next: Dictionary = list[index + 1] if index + 1 < list.size() else {}
	return {"id": str(list[index]["id"]), "name": str(list[index]["name"]), "index": index, "points": points,
		"next": str(next.get("name", "")), "next_points": int(next.get("points", 0))}


static func rank_points(event: String) -> int:
	return int(table().get("pilot_ranks", {}).get("points", {}).get(event, 0))


## --- Roles ---

static func roles() -> Array:
	return table().get("roles", {}).get("roles", [])


static func role_name(id: String) -> String:
	if id == "any":
		return "Any role"
	for entry: Dictionary in roles():
		if entry["id"] == id:
			return str(entry["name"])
	return id


static func role_job(id: String) -> String:
	for entry: Dictionary in roles():
		if entry["id"] == id:
			return str(entry.get("job", ""))
	return ""


## The role a mech and loadout read as: each piece of gear with a role tag counts one, the mech's
## own role counts `mech_weight`, and the most wins (the mech's role on a tie).
static func role_of(mech_id: String, loadout: Dictionary) -> String:
	var r: Dictionary = table().get("roles", {})
	var tags: Dictionary = r.get("tags", {})
	var own := str(tags.get("mech", {}).get(mech_id, "striker"))
	var score := {own: float(r.get("mech_weight", 1.5))}
	var pieces := [["weapon", "primary"], ["weapon", "secondary"], ["equipment", "equipment"], ["perk", "perk"]]
	for piece: Array in pieces:
		var id := str(loadout.get(piece[1], "none"))
		var role := str(tags.get(piece[0], {}).get(id, ""))
		# A gun's role goes by its type.
		if piece[0] == "weapon" and Guns.type_of(id) != "":
			role = str(tags.get("gun", {}).get(Guns.type_of(id), ""))
		if role != "":
			score[role] = float(score.get(role, 0.0)) + 1.0
	var best := own
	for role: String in score:
		if float(score[role]) > float(score[best]):
			best = role
	return best


## --- Fit ---

static func profile(team: Dictionary) -> Dictionary:
	return team.get("profile", {})


## Whether a mech and loadout meet a team's requirement.
static func meets(team: Dictionary, mech_id: String, loadout: Dictionary) -> bool:
	var requires: Dictionary = profile(team).get("requires", {})
	if requires.has("mechs") and not (requires["mechs"] as Array).has(mech_id):
		return false
	if requires.has("gear"):
		var carried := [loadout.get("primary", ""), loadout.get("secondary", ""), loadout.get("equipment", "")]
		var any := false
		for id in requires["gear"]:
			any = any or carried.has(id) or carried.any(func(c: String) -> bool: return Guns.type_of(c) == id)
		if not any:
			return false
	return true


## A team's requirement in words, e.g. "Velociraptors only".
static func requirement_text(team: Dictionary) -> String:
	var requires: Dictionary = profile(team).get("requires", {})
	if requires.has("mechs"):
		var names: Array[String] = []
		for id in requires["mechs"]:
			names.append(str(GameData.get_entry("mechs", str(id)).get("name", id)) + "s")
		if names.size() == 2 and not requires["mechs"].has("pterodactyl"):
			return "Ground mechs only"
		return " and ".join(names) + " only"
	if requires.has("gear"):
		var names: Array[String] = []
		for id in requires["gear"]:
			var entry := GameData.get_entry("weapons", str(id))
			if entry.is_empty():
				entry = GameData.get_entry("equipment", str(id))
			if not Guns.type(str(id)).is_empty():
				entry = Guns.type(str(id))
			names.append(str(entry.get("name", id)))
		return "Must carry a " + " or ".join(names)
	return "Any mech"


## How well a build fits a team: "perfect" (meets its requirement and plays the role it needs),
## "partial" (one of the two) or "none".
static func fit(team: Dictionary, mech_id: String, loadout: Dictionary) -> String:
	var need := str(profile(team).get("need", "any"))
	var role_ok := need == "any" or role_of(mech_id, loadout) == need
	var mech_ok := meets(team, mech_id, loadout)
	if role_ok and mech_ok:
		return "perfect"
	if role_ok or mech_ok:
		return "partial"
	return "none"


static func fit_name(fit_id: String) -> String:
	return {"perfect": "Perfect fit", "partial": "Partial fit", "none": "No fit"}.get(fit_id, fit_id)


## --- Services ---

## The share off a part upgrade track's price.
static func parts_discount(services: Dictionary, track_id: String) -> float:
	var discount: Dictionary = services.get("parts_discount", {})
	return clampf(maxf(float(discount.get("all", 0.0)), float(discount.get(track_id, 0.0))), 0.0, 0.9)


## A contract's services, one line each.
static func describe(services: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var share := float(services.get("repair_share", 0.0))
	if share >= 1.0:
		lines.append("Full repairs: the team pays for all of them")
	elif share > 0.0:
		lines.append("Repairs: the team pays %d%%" % roundi(share * 100.0))
	else:
		lines.append("No repairs: you pay for them all")
	var discount: Dictionary = services.get("parts_discount", {})
	for track_id: String in discount:
		if track_id == "all":
			lines.append("%d%% off part upgrades" % roundi(float(discount[track_id]) * 100.0))
		else:
			lines.append("%d%% off %s upgrades" % [roundi(float(discount[track_id]) * 100.0), str(PartUpgrades.track(track_id).get("name", track_id)).to_lower()])
	if float(services.get("win_bonus", 0.0)) > 0.0:
		lines.append("Win bonus: +%d%% of a win's prize, all yours" % roundi(float(services["win_bonus"]) * 100.0))
	if float(services.get("salvage", 0.0)) > 0.0:
		lines.append("Salvage rights: %d%% of a win's prize per kill" % roundi(float(services["salvage"]) * 100.0))
	if float(services.get("insurance", 0.0)) > 0.0:
		lines.append("Insurance: pays %d%% of your bill for destroyed parts" % roundi(float(services["insurance"]) * 100.0))
	if str(services.get("teammates", "")) != "":
		lines.append("Better teammates: %s-level pilots" % str(services["teammates"]).capitalize())
	if bool(services.get("scouting", false)):
		lines.append("Scouting reports: see each opponent's guns and gear")
	var tuning: Dictionary = services.get("tuning", {})
	if not tuning.is_empty():
		var bits: Array[String] = []
		var names := {"speed_mult": "speed", "energy_mult": "boost", "armor_mult": "armour", "turn_mult": "turning", "spread_mult": "spread", "recharge_mult": "recharge"}
		for key: String in tuning:
			bits.append("%s%d%% %s" % ["+" if float(tuning[key]) > 0 else "", roundi(float(tuning[key]) * 100.0), names.get(key, key)])
		lines.append("Mechanic tuning: %s for the whole team" % ", ".join(bits))
	if bool(services.get("tactics", false)):
		lines.append("Tactics coach: pre-match orders, half the refusals")
	if float(services.get("fame", 1.0)) > 1.0:
		lines.append("Media team: pilot rank grows %d%% faster" % roundi((float(services["fame"]) - 1.0) * 100.0))
	return lines


## --- Checks ---

static func validate() -> Array[String]:
	var p: Array[String] = []
	var t := table()
	var list := ranks()
	if list.is_empty() or int(list[0].get("points", -1)) != 0:
		p.append("career.json: pilot_ranks needs ranks, the first at 0 points")
	for i in range(1, list.size()):
		if int(list[i]["points"]) <= int(list[i - 1]["points"]):
			p.append("career.json: pilot_ranks must rise in points")
	var role_ids := ["any"]
	for entry: Dictionary in roles():
		role_ids.append(entry["id"])
	var tags: Dictionary = t.get("roles", {}).get("tags", {})
	var folders := {"mech": "mechs", "weapon": "weapons", "equipment": "equipment", "perk": "perks"}
	for kind: String in tags:
		for id: String in tags[kind]:
			if kind == "gun":
				if Guns.type(id).is_empty():
					p.append("career.json: roles.tags.gun has unknown gun type '%s'" % id)
			elif not folders.has(kind) or GameData.get_entry(folders[kind], id).is_empty():
				p.append("career.json: roles.tags.%s has unknown '%s'" % [kind, id])
			if not role_ids.has(str(tags[kind][id])):
				p.append("career.json: roles.tags.%s.%s has unknown role '%s'" % [kind, id, tags[kind][id]])
	var c: Dictionary = t.get("contracts", {})
	for key in ["fit_cut", "min_cut", "max_cut", "offers", "seasons", "reach", "trust", "renegotiate", "poaching", "clauses"]:
		if not c.has(key):
			p.append("career.json: contracts.%s is missing" % key)
	for kind: Dictionary in c.get("clauses", {}).get("kinds", []):
		if not ["top", "win_rate"].has(str(kind.get("kind", ""))):
			p.append("career.json: contracts.clauses has unknown kind '%s'" % kind.get("kind", ""))
	var teams: Array = [t.get("player_team", {}), t.get("independent_team", {})]
	for entry: Dictionary in t.get("leagues", []):
		teams.append_array(entry.get("teams", []))
	for level: Dictionary in c.get("independent", {}).get("hire", []):
		if not (GameData.ai_table()["levels"] as Dictionary).has(str(level.get("level", ""))):
			p.append("career.json: contracts.independent.hire has unknown level '%s'" % level.get("level", ""))
	for mech_id in c.get("independent", {}).get("mechs", []):
		if not (t.get("player_team", {}).get("teammates", []) as Array).any(func(m: Dictionary) -> bool: return m.get("mech", "") == mech_id):
			p.append("career.json: contracts.independent.mechs must be mechs the league teammates' loadouts suit ('%s')" % mech_id)
	teams.append({"id": "rookie_contract", "profile": {"services": t.get("rookie_contract", {}).get("services", {}), "base_cut": 0.4, "need": "any"}})
	for entry: Dictionary in teams:
		var id := str(entry.get("id", "?"))
		var prof: Dictionary = entry.get("profile", {})
		if prof.is_empty():
			p.append("career.json: team %s has no profile" % id)
			continue
		if not role_ids.has(str(prof.get("need", ""))):
			p.append("career.json: team %s needs unknown role '%s'" % [id, prof.get("need", "")])
		var cut := float(prof.get("base_cut", -1.0))
		if cut < 0.0 or cut > 0.9:
			p.append("career.json: team %s needs a base_cut from 0 to 0.9" % id)
		var requires: Dictionary = prof.get("requires", {})
		for mech_id in requires.get("mechs", []):
			if GameData.get_entry("mechs", str(mech_id)).is_empty():
				p.append("career.json: team %s requires unknown mech '%s'" % [id, mech_id])
		for gear_id in requires.get("gear", []):
			if Guns.type(str(gear_id)).is_empty() and GameData.get_entry("weapons", str(gear_id)).is_empty() and GameData.get_entry("equipment", str(gear_id)).is_empty():
				p.append("career.json: team %s requires unknown gear '%s'" % [id, gear_id])
		var services: Dictionary = prof.get("services", {})
		for key: String in services:
			if not SERVICE_KEYS.has(key):
				p.append("career.json: team %s has unknown service '%s'" % [id, key])
		for track_id: String in services.get("parts_discount", {}):
			if track_id != "all" and PartUpgrades.track(track_id).is_empty():
				p.append("career.json: team %s discounts unknown upgrade track '%s'" % [id, track_id])
		for key: String in services.get("tuning", {}):
			if not PartUpgrades.STATS.has(key):
				p.append("career.json: team %s tunes unknown stat '%s'" % [id, key])
		if services.has("teammates") and not (GameData.ai_table()["levels"] as Dictionary).has(str(services["teammates"])):
			p.append("career.json: team %s has unknown teammates level '%s'" % [id, services["teammates"]])
	return p
