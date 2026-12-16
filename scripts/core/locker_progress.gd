class_name LockerProgress
extends RefCounted
## The pilot's inventory: one, kept on this PC (LockerStore, under the pilot's key), and taken to
## every server they join (LoadoutStore.choice_for sends the guns on the mech and its upgrades).


static func _key() -> String:
	return PlayerKey.my_hash()


## Everything in it: {"guns", "scrap", "shop", "mechs", "upgrades"}.
static func state() -> Dictionary:
	return LockerStore.shared().state(_key())


## Does something in the inventory (LockerStore.act) and saves it. Returns {"ok", "text"}.
static func act(action: String, uid: String, extra: String = "") -> Dictionary:
	var store := LockerStore.shared()
	var result := store.act(_key(), action, uid, extra)
	if result["ok"] and not store.save():
		result["text"] = str(result["text"]) + " (but it couldn't be saved)"
	return result


## Puts away loot a server sent. Returns what was kept, melted and gained (LockerStore.grant).
static func take(found: Dictionary) -> Dictionary:
	var store := LockerStore.shared()
	var result := store.grant(_key(), found)
	store.save()
	return result


const FILE_KIND := "animal-mech-inventory"
## A cheat: name a mech this and the bank pays out.
const ROB_THE_BANK := "robabank"
const ROB_THE_BANK_SCRAP := 1000000


## The inventory as a file to keep: guns, scrap, mechs, upgrades, and the mechs' loadouts, names and
## paint.
static func export_text() -> String:
	var inventory := state()
	inventory.erase("shop")
	return JSON.stringify({"kind": FILE_KIND, "version": 1, "saved": Time.get_date_string_from_system(), "inventory": inventory, "loadouts": LoadoutStore.export_all()}, "\t")


## Puts back an inventory saved with export_text, in place of the one here. Returns what went wrong,
## or "".
static func import_text(text: String) -> String:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary or str(parsed.get("kind", "")) != FILE_KIND or not parsed.get("inventory") is Dictionary:
		return "That isn't an inventory file."
	var store := LockerStore.shared()
	store.replace(_key(), parsed["inventory"])
	if not store.save():
		return "Couldn't save the inventory on this PC."
	if parsed.get("loadouts") is Dictionary:
		LoadoutStore.import_all(parsed["loadouts"])
	return ""


## The robabank cheat: true (and 1,000,000 scrap more) when the name typed is "robabank".
static func rob_the_bank(typed: String) -> bool:
	if typed.strip_edges().to_lower() != ROB_THE_BANK:
		return false
	var store := LockerStore.shared()
	var entry := store._player(_key())
	entry["scrap"] = int(entry["scrap"]) + ROB_THE_BANK_SCRAP
	store.save()
	return true


## A hangar mech's upgrade levels ({track: level}).
static func upgrade_levels(hangar_key: String) -> Dictionary:
	var upgrades: Variant = state().get("upgrades", {})
	return ((upgrades as Dictionary).get(hangar_key, {}) as Dictionary).duplicate() if upgrades is Dictionary else {}


## How many extra mechs of a kind the pilot has bought.
static func extra_mechs(kind: String) -> int:
	var mechs: Variant = state().get("mechs", {})
	return int(mechs.get(kind, 0)) if mechs is Dictionary else 0


static func gun(uid: String) -> Dictionary:
	if uid != "":
		for g: Dictionary in state()["guns"]:
			if str(g["uid"]) == uid:
				return g
	return {}


## The inventory guns a loadout carries: {slot: record}.
static func fitted(loadout: Dictionary) -> Dictionary:
	var out := {}
	var uids: Dictionary = loadout["guns"] if loadout.get("guns") is Dictionary else {}
	for slot: Variant in uids:
		var g := gun(str(uids[slot]))
		if not g.is_empty() and Guns.fits_slot(g, str(slot), loadout):
			out[str(slot)] = g
	return out


## What the gun in a loadout's slot is called: the locker gun's name, or the standard gun's.
static func gun_label(loadout: Dictionary, slot: String) -> String:
	var g: Dictionary = fitted(loadout).get(slot, {})
	if not g.is_empty():
		return Guns.gun_name(g)
	return str(Loadout.item(slot, str(loadout[slot])).get("name", str(loadout[slot]).capitalize()))


## Puts a locker gun in a slot of the loadout a mech is using, and saves it. Returns what stopped it,
## or "".
static func fit(mech_id: String, g: Dictionary, slot: String) -> String:
	var choice := LoadoutStore.active_loadout(mech_id).duplicate(true)
	if Gear.is_gear(g):
		slot = str(g["type"])
		if not Loadout.options(slot, mech_id).has(str(g["base"])):
			return "Your %s can't use that." % UiKit.mech_name(mech_id)
		choice[slot] = str(g["base"])
		var gear_uids: Dictionary = choice.get("guns", {})
		gear_uids[slot] = str(g["uid"])
		choice["guns"] = gear_uids
		if not Loadout.fits(GameData.get_entry("mechs", mech_id), Loadout.complete(choice, mech_id)):
			return "Too heavy: your %s can't carry that with the rest of its loadout." % UiKit.mech_name(mech_id)
		LoadoutStore.save_slot(mech_id, 0, "Loadout", choice)
		LoadoutStore.take_from_others(LoadoutStore.resolve(mech_id))
		return ""
	var other := "secondary" if slot == "primary" else "primary"
	if Loadout.is_two_slot(str(choice[other])):
		choice[other] = Loadout.DEFAULT[other]
	choice[slot] = Guns.online_carrier(g)
	var uids: Dictionary = choice.get("guns", {})
	if str(uids.get(other, "")) == str(g["uid"]):
		uids.erase(other)  # there's only one of it
	uids[slot] = str(g["uid"])
	choice["guns"] = uids
	var mech_def := GameData.get_entry("mechs", mech_id)
	if not Loadout.fits(mech_def, Loadout.complete(choice, mech_id)):
		return "Too heavy: your %s can't carry that with the rest of its loadout." % UiKit.mech_name(mech_id)
	LoadoutStore.save_slot(mech_id, 0, "Loadout", choice)
	LoadoutStore.take_from_others(LoadoutStore.resolve(mech_id))
	return ""


## Whether there's a gun in the inventory (for the "back up your key" reminder).
static func any_gun() -> bool:
	return not (state()["guns"] as Array).is_empty()
