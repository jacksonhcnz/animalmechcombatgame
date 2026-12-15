extends SceneTree
## Checks story mode's generated guns: rolling, naming, building, maker traits and elements in a
## real firing mech, loot, the gun market and fitting them. Run with:
##   godot --headless --path . --script tests/guns_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(200.0).timeout.connect(func() -> void:
		printerr("FAIL: guns test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _record(type_id: String, maker_id: String, element_id: String = "", barrel: String = "standard") -> Dictionary:
	return {"uid": "t", "type": type_id, "maker": maker_id, "rarity": "common", "level": 1, "element": element_id, "fixed": "",
		"parts": {"body": "standard", "barrel": barrel, "grip": "rubber", "sight": "iron", "stock": "frame", "accessory": ""}}


func _run() -> void:
	await process_frame
	_rolls()
	_names()
	_triggers()
	_last_magazine()
	await _combat()
	_career()
	await _screens()
	print("guns_test: %d checks, %d failed" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _rolls() -> void:
	_check(Guns.validate(["scrap", "regional", "pro", "championship"]).is_empty(), "the gun data checks out: %s" % [Guns.validate(["scrap"])])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seen := {}
	var bad := 0
	var dps := {}
	for league_id in ["scrap", "regional", "pro", "championship"]:
		for i in 1500:
			var g := Guns.roll(league_id, rng)
			var by := Guns.maker(g["maker"])
			seen[g["rarity"]] = true
			seen[g["type"]] = true
			seen[g["maker"]] = true
			seen[g["element"]] = true
			var def := Guns.build(g)
			var fine: bool = Guns.valid(g) and Guns.valid(JSON.parse_string(JSON.stringify(g))) and Guns.makes(by, g["type"]) and Guns.gun_name(g) != "" \
				and float(def["damage"]) > 0.0 and float(def["fire_interval"]) > 0.0 and int(def["magazine"]) >= 1 and int(def["ammo"]) >= int(def["magazine"]) \
				and not (by["id"] == "oxbow" and g["element"] != "") and not (by["id"] == "prisma" and g["element"] == "") and not (by["id"] == "badger" and g["element"] != "explosive") \
				and def.has("projectile") == (g["type"] != "laser") and Guns.price(g) > Guns.sell_price(g) and (g["rarity"] != "legendary" or g["fixed"] != "")
			if not fine:
				bad += 1
			if not dps.has(g["type"]):
				dps[g["type"]] = []
			dps[g["type"]].append(Guns.damage_per_second(def))
	_check(bad == 0, "6,000 rolled guns are all sound (%d aren't)" % bad)
	_check(seen.size() == 5 + 8 + 7 + 6, "every rarity, type, maker and element turns up (%d)" % seen.size())
	for id in dps:
		(dps[id] as Array).sort()
		var n: int = dps[id].size()
		print("  %-9s damage/s  low %.0f  middle %.0f  high %.0f" % [id, dps[id][n / 20], dps[id][n / 2], dps[id][n * 19 / 20]])
	_check(Guns.roll_rarity("scrap", rng, "epic") in ["epic", "legendary"], "a floor holds")
	var expected := {"pistol": 7, "smg": 4, "rifle": 5, "shotgun": 4, "sniper": 5, "launcher": 4, "homing": 3, "laser": 3}
	for id in expected:
		_check(Guns.makers_of(id).size() == expected[id], "%d makers build a %s (%d)" % [expected[id], id, Guns.makers_of(id).size()])


func _names() -> void:
	var g := _record("smg", "magpie")
	_check(Guns.gun_name(g) == "Field Racket", "with a plain grip the barrel gives the prefix (%s)" % Guns.gun_name(g))
	g["parts"]["grip"] = "quick"
	_check(Guns.gun_name(g) == "Nimble Racket", "then the grip")
	g["parts"]["accessory"] = "weights"
	_check(Guns.gun_name(g) == "Brutal Racket", "and the accessory comes first")
	_check(Guns.gun_name(_record("pistol", "prisma", "cryo", "long")) == "Far Glacier", "an element maker's title comes from the element")
	_check(Guns.gun_name(_record("laser", "meridian", "", "railgun")) == "Piercing Axis Railgun", "a laser's comes from its maker and barrel")
	g["fixed"] = "lunch_bell"
	_check(Guns.gun_name(g) == "Lunch Bell", "a fixed-name gun keeps its name")
	g = _record("rifle", "kestrel")
	var low := float(Guns.build(g)["damage"])
	g["level"] = 20
	g["rarity"] = "epic"
	_check(float(Guns.build(g)["damage"]) > low * 1.25, "level and rarity raise damage")
	_check(GameData.get_entry("weapons", "autocannon")["damage"] == 9.0, "its frame is untouched")


## How many shots a weapon fires in `seconds`, with the button held or tapped.
func _shots(weapon: WeaponState, seconds: float, tapped: bool) -> int:
	var rules := Ruleset.load_id("standard")
	var count := 0
	for i in int(seconds * 60.0):
		weapon.tick(1.0 / 60.0)
		if weapon.trigger(not tapped or i % 2 == 0) and weapon.ready_to_fire():
			weapon.consume(rules)
			count += 1
	return count


## A reload near the end of the ammo loads only what is left, so the clip never shows shots the gun
## can't fire.
func _last_magazine() -> void:
	var rules := Ruleset.load_id("standard")
	var w := WeaponState.new("gun_l", {"id": "test", "magazine": 10, "ammo": 13, "fire_interval": 0.1, "reload_time": 1.0, "range": 100.0})
	for i in 10:
		w.consume(rules)
		w.tick(0.2)
	_check(w.reloading(), "an empty magazine reloads")
	w.tick(1.5)
	_check(w.loaded == 3 and w.ammo == 3, "with 3 shots left, it loads 3, not a full 10 (%d of %d)" % [w.loaded, w.ammo])
	for i in 3:
		_check(w.has_ammo(rules) and w.ready_to_fire(), "and each of them fires")
		w.consume(rules)
		w.tick(0.2)
	_check(w.loaded == 0 and w.ammo == 0 and not w.has_ammo(rules), "then it's empty, and says so")
	var free := Ruleset.load_id("arcade")
	var endless := WeaponState.new("gun_l", {"id": "test", "magazine": 10, "ammo": 0, "fire_interval": 0.1, "reload_time": 1.0, "range": 100.0})
	for i in 10:
		endless.consume(free)
	endless.tick(1.5)
	_check(endless.loaded == 10, "without ammo limits a reload still fills the magazine")


func _triggers() -> void:
	var revolver := _record("pistol", "oxbow")
	var held := _shots(WeaponState.new("a", Guns.build(revolver)), 1.5, false)
	var tapped := _shots(WeaponState.new("a", Guns.build(revolver)), 1.5, true)
	_check(tapped > held + 1, "a semi-automatic fires faster tapped (%d) than held (%d)" % [tapped, held])
	var rules := Ruleset.load_id("standard")
	var burst := WeaponState.new("a", Guns.build(_record("rifle", "kestrel")))
	var count := 0
	for i in 30:
		burst.tick(1.0 / 60.0)
		if burst.trigger(i == 0) and burst.ready_to_fire():
			burst.consume(rules)
			count += 1
	_check(count == 3, "one tap of a burst gun fires three (%d)" % count)
	var steady := WeaponState.new("a", Guns.build(_record("smg", "meridian")))
	var loose := steady.spread_deg()
	_shots(steady, 1.5, false)
	var tight := steady.spread_deg()
	for i in 120:
		steady.tick(1.0 / 60.0)
	_check(tight < loose * 0.5 and steady.spread_deg() > tight * 2.0, "a steady gun tightens as it fires and loosens after")


## Fires a gun from one mech at another 25 m ahead for a while; returns what the target went through.
func _duel(record: Dictionary, seconds: float, fire: bool = true) -> Dictionary:
	var world := Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = Mech.LAYER_WORLD
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(400, 2, 400)
	shape.shape = slab
	floor_body.add_child(shape)
	floor_body.position.y = -1.0
	world.add_child(floor_body)
	var rules := Ruleset.load_id("practice")
	var loadout := {"primary": Guns.carrier_of(record), "secondary": "hornet_launcher", "equipment": "none", "perk": "none"}
	var shooter := Mech.create("lion", rules, loadout, "", {"guns": {"primary": record}})
	var target := Mech.create("lion", Ruleset.from_dict({"durability_mult": 50.0}))
	shooter.team = 1
	target.team = 2
	world.add_child(shooter)
	world.add_child(target)
	shooter.global_position = Vector3(0, shooter.spawn_height(), 25)
	target.global_position = Vector3(0, target.spawn_height(), 0)
	var out := {"hits": 0, "burned": false, "acid": false, "emp": false, "slow": false, "models": {}, "beams": 0, "name": ""}
	target.hit_taken.connect(func(_r: Dictionary) -> void: out["hits"] += 1)
	shooter.projectile_launched.connect(func(info: Dictionary) -> void: out["models"][info["model"]] = true)
	shooter.beam_fired.connect(func(_a: Variant, _b: Variant, _c: Variant, _d: Variant, _e: Variant) -> void: out["beams"] += 1)
	for weapon in shooter.weapons:
		if weapon.slot() == "primary":
			out["name"] = weapon.def["name"]
	for i in int(seconds * 60.0):
		await physics_frame
		var at: Vector3 = (target.global_position + Vector3.UP * 3.0 - shooter.aim_origin()).normalized()
		var local := shooter.global_basis.inverse() * at
		shooter.aim_yaw = atan2(-local.x, -local.z)
		shooter.aim_pitch = asin(clampf(local.y, -1.0, 1.0))
		if i > 40:
			shooter.controls.fire_primary = fire
		for part_id in target.burns:
			out["acid" if target.burns[part_id]["acid"] else "burned"] = true
		out["emp"] = out["emp"] or target.emp_left > 0.0
		out["slow"] = out["slow"] or target.damage.speed_mult() < 0.7
	world.queue_free()
	await physics_frame
	return out


func _combat() -> void:
	var r := await _duel(_record("smg", "prisma", "fire"), 3.0)
	_check(r["name"] == "Field Brazier", "the mech carries the generated gun (%s)" % r["name"])
	_check(r["hits"] > 0 and r["burned"], "fire rounds hit and burn %s" % [r])
	r = await _duel(_record("smg", "prisma", "corrosive"), 3.0)
	_check(r["acid"], "corrosive rounds eat at it")
	r = await _duel(_record("smg", "prisma", "shock"), 3.0)
	_check(r["emp"], "shock rounds drain it")
	r = await _duel(_record("smg", "prisma", "cryo"), 3.0)
	_check(r["slow"], "cryo rounds slow it")
	for barrel in ["blaster", "railgun", "beam", "splitter"]:
		r = await _duel(_record("laser", "prisma", "cryo", barrel), 3.0)
		_check(r["beams"] > 0 and r["hits"] > 0 and r["slow"] and r["models"].is_empty(), "a %s laser hits with beams and its element %s" % [barrel, r])
	r = await _duel(_record("rifle", "badger", "explosive"), 3.0)
	_check(r["models"].has("rocket") and r["hits"] > 0, "gyrojet rounds fly as rockets and hit %s" % [r])


func _career() -> void:
	Career.path = "user://guns_test_career.json"
	Career.reset()
	Career.start("Tester", "lion", 1234)
	_check(Career.guns().size() == 2 and Career.gun_choice().size() == 2 and Career.guns().all(func(g: Dictionary) -> bool: return Guns.valid(g) and g["rarity"] == "common"), "a new career starts with two common guns, fitted")
	_check(Career.gun_stock().size() == 6, "the market has six")
	var before := str(Career.gun_stock())
	var last := Career.record_result(true, [4, 1], 3, 1)
	_check((last["loot"] as Array).size() == 2 and Career.guns().size() == 4, "a win finds two guns")
	_check(str(Career.gun_stock()) != before, "and the market restocks")
	last = Career.record_result(false, [1, 4], 0, 3)
	_check((last["loot"] as Array).size() == 1 and Career.guns().size() == 5, "a loss finds one")
	last = Career.record_result(false, [], 0, 0, true)
	_check((last["loot"] as Array).is_empty(), "and a forfeit none")
	var data := Career.current()
	var wanted: Dictionary = Career.gun_stock()[0]
	data["credits"] = 0
	_check(Career.buy_gun(wanted["uid"]) != "" and Career.guns().size() == 5, "no credits, no gun")
	data["credits"] = Guns.price(wanted) + 5
	_check(Career.buy_gun(wanted["uid"]) == "" and data["credits"] == 5 and Career.gun(wanted["uid"]) == wanted, "you get the very gun you saw, at its price")
	_check(Career.gun_stock().size() == 5 and Career.buy_gun(wanted["uid"]) != "", "and it's gone from the market")

	# Fitting one.
	var rng := RandomNumberGenerator.new()
	var rifle := Guns.roll("scrap", rng, "", ["sniper"])
	(data["guns"] as Array).append(rifle)
	var old_uid := str(Career.gun_in("primary")["uid"])
	_check(Career.fit_gun(rifle["uid"], "primary") == "", "a gun you found goes on your mech")
	_check(data["loadout"]["primary"] == "meridian_sniper" and Career.mech_upgrades()["guns"]["primary"]["uid"] == rifle["uid"], "and goes into the match")
	_check(Career.fit_gun(rifle["uid"], "secondary") != "", "one gun can't be in both slots")
	_check(Career.sell_gun(rifle["uid"]) != "", "or be sold off the mech")
	var perk: Dictionary = (data["loadout"] as Dictionary).duplicate()
	_check(Career.set_loadout(perk) == "" and Career.gun_in("primary")["uid"] == rifle["uid"], "changing something else keeps it")
	Career.save()
	Career.reset()
	_check(Career.gun_in("primary").get("uid", "") == rifle["uid"], "it's still fitted after loading the save")
	data = Career.current()
	_check(Career.fit_gun(old_uid, "primary") == "" and Career.gun_in("primary")["uid"] == old_uid, "back to the first gun")
	var credits := int(data["credits"])
	_check(Career.sell_gun(rifle["uid"]) == "" and int(data["credits"]) == credits + Guns.sell_price(rifle), "and it sells")
	while Career.guns().size() < 30:
		(data["guns"] as Array).append(Guns.roll("scrap", rng))
	last = Career.record_result(true, [4, 0], 1, 0)
	_check(Career.guns().size() == 30 and int(last["loot_sold"]) > 0, "a full locker sells what doesn't fit")
	data["league"] = "championship"
	var roster := Career.match_roster(Career.next_fixture())
	var armed := roster.filter(func(e: Dictionary) -> bool: return (e["upgrades"] as Dictionary).has("guns"))
	_check(not armed.is_empty() and str(roster) == str(Career.match_roster(Career.next_fixture())), "computer pilots bring guns in the top league (%d of %d), the same each time" % [armed.size(), roster.size()])
	data["league"] = "scrap"


func _screens() -> void:
	var hub := CareerHub.new()
	root.add_child(hub)
	await process_frame
	_check(hub.find_child("Loot", true, false) != null, "the last result lists what you found")
	await _drag_and_drop(hub)
	hub._shop_open = true
	hub.render()
	await process_frame
	Career.current()["credits"] = 10000000
	hub.render()
	await process_frame
	var cards := hub.find_children("SellGun_*", "Button", true, false)
	_check(cards.size() == 28, "the shop lists the locker (%d to sell)" % cards.size())
	var title := hub.find_children("GunName*", "Label", true, false)
	_check(not title.is_empty() and (title[0] as Label).size.y > 10.0, "each card shows the gun's name")
	_check(hub.find_children("BuyGun_*", "Button", true, false).size() >= 5, "and the market")
	Career.retire()
	hub.queue_free()
	await process_frame


## Presses the mouse at one control, moves it to another and lets go.
func _drag(from: Control, to: Control) -> void:
	var start := from.get_global_transform_with_canvas() * (from.size * 0.5)
	var end := to.get_global_transform_with_canvas() * (to.size * 0.5)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.pressed = true
	press.position = start
	press.global_position = start
	root.push_input(press, true)
	var last := start
	for i in 9:
		var move := InputEventMouseMotion.new()
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		move.position = start.lerp(end, (i + 1) / 9.0)
		move.global_position = move.position
		move.relative = move.position - last
		last = move.position
		root.push_input(move, true)
		await process_frame
	_check(root.gui_is_dragging(), "the card is in hand (%s, %s of %s)" % [from.name, start, root.get_visible_rect().size])
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = end
	release.global_position = end
	root.push_input(release, true)
	for i in 3:
		await process_frame


## The first card in the carousel that passes, scrolled into view.
func _card(page: StoryLoadout, test: Callable) -> Control:
	for card in page._row.get_children():
		if card is StoryLoadout.Card and test.call(card.item):
			page._scroll.ensure_control_visible(card)
			await process_frame
			await process_frame
			return card
	return null


func _drag_and_drop(hub: CareerHub) -> void:
	hub.size = root.get_visible_rect().size
	var data := Career.current()
	data["owned"]["perk"].append("hardened")
	hub._loadout_open = true
	hub.render()
	for i in 4:
		await process_frame
	var page := hub.find_child("StoryLoadout", true, false) as StoryLoadout
	var second := str(data["loadout"]["secondary"])
	# A light one, so it can be carried whatever else is on.
	var card: Control = await _card(page, func(e: Dictionary) -> bool: return not (e["gun"] as Dictionary).is_empty() and e["id"] == "meridian_smg")
	_check(card != null, "the carousel has your generated guns")
	var uid := str(card.item["gun"]["uid"])
	await _drag(card, page._slots["primary"])
	_check(Career.gun_in("primary").get("uid", "") == uid, "dragging a gun onto the primary slot fits it: %s" % page.notice)
	_check(page.inventory().filter(func(e: Dictionary) -> bool: return e["gun"].get("uid", "") == uid).is_empty(), "and takes its card out of the carousel")
	await _drag(page._slots["primary"], page._slots["secondary"])
	_check(Career.gun_in("secondary").get("uid", "") == uid and Career.current()["loadout"]["primary"] == second, "dragging one gun slot onto the other swaps them: %s" % page.notice)
	var is_perk := func(e: Dictionary) -> bool: return e["kind"] == "perk" and e["id"] == "hardened"
	var before := str(Career.current()["loadout"])
	await _drag(await _card(page, is_perk), page._slots["equipment"])
	_check(str(Career.current()["loadout"]) == before, "a perk doesn't go in the equipment slot")
	await _drag(await _card(page, is_perk), page._slots["perk"])
	_check(Career.current()["loadout"]["perk"] == "hardened", "but does in the perk slot: %s" % page.notice)
	await _drag(page._slots["perk"], page._count)
	_check(Career.current()["loadout"]["perk"] == "none", "and dragging it back down takes it off: %s" % page.notice)
	await _drag(page._slots["secondary"], page._count)
	_check(Career.gun_in("secondary").get("uid", "") == uid and "can't be empty" in page.notice, "a gun slot can't be emptied")
	hub._loadout_open = false
