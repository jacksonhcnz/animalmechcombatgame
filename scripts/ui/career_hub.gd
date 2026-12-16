class_name CareerHub
extends Control
## Story mode's home screen, the team garage (see Career). With no career yet: pick a Mk I starter
## mech, then read and sign the rookie contract. With one: your credits, record, league place and
## contract, the next match with what it pays, the league table, your mech's loadout (from the gear
## you own) and your teammates. The shop sells guns, equipment and perks league by league; Repairs
## fixes the mech and Part upgrades improves it.

var _body: VBoxContainer
var _title: Label
var _subtitle: Label
var _title_side: Label
## Leaves story mode. Hidden on the loadout, shop, repairs, upgrades and paint screens, which go back to the garage.
var _main_menu: Button
var _picked: String = ""
var _loadout_open: bool = false
var _shop_open: bool = false
var _repairs_open: bool = false
var _upgrades_open: bool = false
var _paint_open: bool = false
## A line about the last thing tried in the shop or garage (bought, sold...).
var _notice: String = ""
var _contract_notice: String = ""


func _ready() -> void:
	Settings.apply_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var page := UiKit.page(self)
	_main_menu = UiKit.primary_button("Main menu", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	_main_menu.custom_minimum_size = Vector2(140, UiKit.CONTROL_HEIGHT)
	UiKit.header(page, [_main_menu])
	var title_row := UiKit.page_title(page, "Operations / Story mode", "")
	_title = title_row.find_child("PageTitle", true, false)
	_subtitle = title_row.find_child("PageSubtitle", true, false)
	# The team garage puts its league line beside the team name, not under it.
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 18)
	line.name = "TitleLine"
	var titles := _title.get_parent()
	titles.add_child(line)
	titles.move_child(line, _title.get_index())
	titles.remove_child(_title)
	line.add_child(_title)
	_title_side = UiKit.label("", UiKit.SUBHEADING_SIZE, UiKit.DIM)
	_title_side.name = "TitleSide"
	_title_side.size_flags_vertical = Control.SIZE_SHRINK_END
	line.add_child(_title_side)
	_body = UiKit.vbox(page, 16)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	render()


func render() -> void:
	_main_menu.visible = not Career.has_career() or not (_loadout_open or _shop_open or _repairs_open or _upgrades_open or _paint_open)
	for child in _body.get_children():
		child.queue_free()
	if not Career.has_career():
		if _picked == "":
			_render_starters()
		else:
			_render_contract()
	elif _loadout_open:
		_render_loadout()
	elif _shop_open:
		_render_shop()
	elif _repairs_open:
		_render_repairs()
	elif _upgrades_open:
		_render_upgrades()
	elif _paint_open:
		_render_paint()
	elif Career.awaiting_offers():
		_render_offers()
	else:
		_render_hub()


## --- New career ---

func _render_starters() -> void:
	_set_title("Start your career")
	_subtitle.text = "Pick your starter mech. It's a stripped-down Mk I: better guns and upgrades are earned in matches."
	var cards := UiKit.hbox(_body, 16)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var starters: Dictionary = Career.table()["starters"]
	for mech_id: String in starters:
		var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 20)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cards.add_child(panel)
		var box := UiKit.vbox(panel, 10)
		box.add_child(UiKit.mono("Starter / Mk I"))
		box.add_child(UiKit.heading(_mech_name(mech_id), UiKit.PANEL_TITLE_SIZE))
		var role := UiKit.label(str(starters[mech_id].get("role", "")), UiKit.BODY_SIZE, UiKit.DIM)
		role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(role)
		UiKit.rule(box)
		box.add_child(UiKit.mono("Comes with", UiKit.DIM, UiKit.CAPTION_SIZE))
		for line in _loadout_lines(mech_id, Loadout.complete(starters[mech_id].get("loadout", {}), mech_id)):
			box.add_child(UiKit.label(line, UiKit.BODY_SIZE))
		UiKit.spacer(box)
		var choose := UiKit.primary_button("Choose %s" % _mech_name(mech_id), func() -> void:
			_picked = mech_id
			render())
		choose.name = "Choose_%s" % mech_id
		box.add_child(choose)


func _render_contract() -> void:
	var t := Career.table()
	var team: Dictionary = t["player_team"]
	var rookie: Dictionary = t["rookie_contract"]
	var league: Dictionary = t["leagues"][0]
	var cut := float(rookie["team_cut"])
	_set_title("Rookie contract")
	_subtitle.text = "%s wants you as their third pilot, flying the %s." % [team["name"], _mech_name(_picked)]
	var row := UiKit.hbox(_body, 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var terms := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 22)
	terms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(terms)
	var box := UiKit.vbox(terms, 10)
	box.add_child(UiKit.mono("Contract terms"))
	box.add_child(UiKit.heading(str(team["name"]), UiKit.PANEL_TITLE_SIZE))
	var pitch := UiKit.label(str(team.get("pitch", "")), UiKit.BODY_SIZE, UiKit.DIM)
	pitch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(pitch)
	UiKit.rule(box)
	var grid := _grid(box, 2)
	_pair(grid, "Length", "%d seasons of %d matches" % [int(rookie["seasons"]), int(t["season_matches"])])
	_pair(grid, "Team cut", "%d%% of every prize" % roundi(cut * 100.0))
	_pair(grid, "Signing bonus", _cr(int(rookie.get("signing_bonus", 0))))
	_pair(grid, "Services", "\n".join(Contracts.describe(rookie.get("services", {}))))
	_pair(grid, "League", str(league["name"]))
	_pair(grid, "A win pays", "%s, you keep %s" % [_cr(int(league["prize_win"])), _cr(int(league["prize_win"]) - roundi(int(league["prize_win"]) * cut))])
	_pair(grid, "A loss pays", "%s, you keep %s" % [_cr(int(league["prize_loss"])), _cr(int(league["prize_loss"]) - roundi(int(league["prize_loss"]) * cut))])
	UiKit.spacer(box)
	var buttons := UiKit.hbox(box, 10)
	var sign := UiKit.primary_button("Sign contract", func() -> void:
		Career.start(LaunchConfig.player_name, _picked)
		_picked = ""
		render())
	sign.name = "SignContract"
	buttons.add_child(sign)
	buttons.add_child(UiKit.outline_button("Pick another mech", func() -> void:
		_picked = ""
		render()))
	_teammates_panel(row, team.get("teammates", []))


## --- The hub ---

func _render_hub() -> void:
	var data := Career.current()
	var team := Career.my_team()
	var league := Career.league()
	var season := Career.season()
	var played := (season["played"] as Array).size()
	var total := (season["schedule"] as Array).size()
	_set_title(str(team.get("name", "Your team")))
	var stage := "Match %d of %d" % [played + 1, total]
	if Career.season_over():
		stage = "Season complete"
	elif Career.regular_over():
		stage = {"semi": "Playoff semi-final", "final": "Playoff final"}.get(str(Career.next_fixture().get("playoff", "")), "Playoffs")
	_title_side.text = "%s  /  Season %d  /  %s" % [league["name"], int(season["number"]), stage]
	_subtitle.text = ""
	_subtitle.visible = false

	var mine: Dictionary = season["standings"].get(Career.my_team_id(), {"w": 0, "l": 0})
	var contract: Dictionary = data["contract"]
	var stats := UiKit.hbox(_body, 10)
	_stat(stats, "Credits", _cr(int(data["credits"])), "Earned %s, team took %s" % [_cr(int(data["earned"])), _cr(int(data["paid_to_team"]))])
	_stat(stats, "Season record", "%d - %d" % [int(mine["w"]), int(mine["l"])], "Wins - losses")
	if played == 0:
		_stat(stats, "League place", "-", "Season not started; %d teams" % (season["standings"] as Dictionary).size())
	else:
		_stat(stats, "League place", _ordinal(Career.position()), "of %d teams" % (season["standings"] as Dictionary).size())
	var contract_season := int(contract["seasons"]) - int(contract["seasons_left"]) + 1
	_stat(stats, "Contract", "Season %d of %d" % [mini(contract_season, int(contract["seasons"])), int(contract["seasons"])], "Team cut %d%%" % roundi(float(contract["team_cut"]) * 100.0))
	var rank := Career.rank()
	_stat(stats, "Pilot rank", str(rank["name"]), "%d points%s" % [int(rank["points"]), ", %s at %d" % [rank["next"], int(rank["next_points"])] if str(rank["next"]) != "" else ""])

	var row := UiKit.hbox(_body, 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loadout_panel(row, data)
	var middle := UiKit.vbox(row, 16)
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not (data.get("last", {}) as Dictionary).is_empty():
		_last_result(middle, data["last"])
	elif played == 0 and not Career.moved().is_empty():
		_moved_banner(middle)
	elif played == 0 and _season_news() != "":
		_news_banner(middle)
	elif played == 0 and not Career.joined().is_empty():
		_new_faces(middle)
	if not Career.poach().is_empty():
		_poach_panel(middle)
	if not Career.event().is_empty() and not Career.season_over():
		_event_panel(middle)
	if Career.season_over():
		_season_summary(middle)
	else:
		_next_match(middle, Career.next_fixture())
	_teammates_panel(middle, Career.teammates(), true)
	_league_table(row)


func _last_result(parent: Control, last: Dictionary) -> void:
	var won := bool(last.get("won", false))
	var panel := UiKit.panel(UiKit.LIME_SOFT if won else UiKit.INNER, UiKit.LIME if won else UiKit.BORDER, 16)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	var outcome := "Forfeit" if bool(last.get("forfeit", false)) else ("Victory" if won else "Defeat")
	var rounds: Array = last.get("rounds", [0, 0])
	var stage: String = {"semi": "Playoff semi-final / ", "final": "Playoff final / "}.get(str(last.get("playoff", "")), "Last match / ")
	box.add_child(UiKit.mono("%s%s" % [stage, outcome], UiKit.LIME if won else UiKit.DIM))
	box.add_child(UiKit.heading("%s %d - %d vs %s" % [outcome, int(rounds[0]), int(rounds[1]), Career.team(str(last["opponent"])).get("name", last["opponent"])], UiKit.CARD_TITLE_SIZE))
	var extras: Array[String] = []
	if int(last.get("win_bonus", 0)) > 0:
		extras.append("%s win bonus" % _cr(int(last["win_bonus"])))
	if int(last.get("salvage", 0)) > 0:
		extras.append("%s salvage" % _cr(int(last["salvage"])))
	if int(last.get("rival_bonus", 0)) > 0:
		extras.append("a %s rival bonus" % _cr(int(last["rival_bonus"])))
	if int(last.get("sponsor_bonus", 0)) > 0:
		extras.append("%s from your sponsor" % _cr(int(last["sponsor_bonus"])))
	if int(last.get("challenge_bonus", 0)) > 0:
		extras.append("a %s challenge bonus" % _cr(int(last["challenge_bonus"])))
	if int(last.get("goal_bonus", 0)) > 0:
		extras.append("a %s bonus for your season goal" % _cr(int(last["goal_bonus"])))
	if int(last.get("hire_fee", 0)) > 0:
		extras.append("less %s for your hired pilots" % _cr(int(last["hire_fee"])))
	var line := "Prize %s, team cut %s, you earned %s%s.   Your kills %d, deaths %d.   +%d rank points." % [_cr(int(last["prize"])), _cr(int(last["team_cut"])), _cr(int(last["paid"])), " (with %s)" % " and ".join(extras) if not extras.is_empty() else "", int(last.get("kills", 0)), int(last.get("deaths", 0)), int(last.get("rank_points", 0))]
	if int(last.get("title_bonus", 0)) > 0:
		line = "League title! The prize includes a %s title bonus. " % _cr(int(last["title_bonus"])) + line
	if bool(last.get("challenge_failed", false)):
		line += "   The sponsor's challenge failed."
	if bool(last.get("sponsor_missed", false)):
		line += "   Your sponsor's gun stayed at home: the team isn't pleased."
	match str(last.get("image", "")):
		"broken":
			line += "   You lost to the team your image clause names: the team isn't pleased."
		"kept":
			line += "   You beat the team your image clause names."
	var text := UiKit.label(line, UiKit.SMALL_SIZE, UiKit.DIM)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)
	var loot := UiKit.vbox(box, 2)
	loot.name = "Loot"
	for g: Variant in last.get("loot", []):
		if Guns.valid(g):
			var found := UiKit.label("Found: %s  (%s)" % [Guns.gun_name(g), Guns.summary(g)], UiKit.SMALL_SIZE, Guns.rarity_color(g))
			found.tooltip_text = "\n".join(Guns.details(g))
			found.mouse_filter = Control.MOUSE_FILTER_STOP
			loot.add_child(found)
	if int(last.get("loot_sold", 0)) > 0:
		loot.add_child(UiKit.label("Your inventory was full, so what didn't fit was sold for %s." % _cr(int(last["loot_sold"])), UiKit.SMALL_SIZE, UiKit.DIM))


## At the start of a season with a new team: where you came from.
func _moved_banner(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.LIME_SOFT, UiKit.LIME, 16)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono("New team", UiKit.LIME))
	var mates: Array[String] = []
	for mate: Dictionary in Career.teammates():
		mates.append(str(mate["name"]))
	var line := "You've left %s and signed with %s in the %s. Your new teammates are %s." % [Career.team(str(Career.moved()["from"])).get("name", "?"), Career.my_team().get("name", "?"), Career.league()["name"], " and ".join(mates)]
	if Career.is_independent():
		line = "You've left %s and gone independent in the %s. Every prize is yours now; pick the pilots you hire for each match on the next-match card." % [Career.team(str(Career.moved()["from"])).get("name", "?"), Career.league()["name"]]
	var text := UiKit.label(line, UiKit.BODY_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)


## Between seasons: what the last one did to your contract (trust, the clause).
func _season_news() -> String:
	var done: Array = Career.current().get("seasons_done", [])
	if done.is_empty():
		return ""
	var last: Dictionary = done[-1]
	var bits: Array[String] = []
	var clause: Dictionary = Career.current()["contract"].get("clause", {})
	match str(last.get("clause", "")):
		"met":
			bits.append("You met your clause (%s)." % Career.clause_text(clause).to_lower())
		"penalty":
			bits.append("You missed your clause (%s): the team's cut goes up to %d%%." % [Career.clause_text(clause).to_lower(), roundi(float(Career.current()["contract"]["team_cut"]) * 100.0)])
	for item: Dictionary in Career.crew_news():
		match str(item.get("kind", "")):
			"grew":
				bits.append("%s has grown as a pilot." % item["name"])
			"retired":
				bits.append("%s has retired; %s takes the seat." % [item["name"], item["new"]])
			"left":
				bits.append("%s has left for %s; %s takes the seat." % [item["name"], Career.team(str(item["team"])).get("name", "another team"), item["new"]])
	var change := int(last.get("trust", 0))
	if change != 0:
		bits.append("%s's trust in you %s by %d (now %s)." % [Career.my_team()["name"], "rose" if change > 0 else "fell", absi(change), Career.trust_name(Career.trust()).to_lower()])
	return " ".join(bits)


func _news_banner(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.INNER, UiKit.BORDER, 16)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono("Between seasons", UiKit.DIM))
	var text := UiKit.label(_season_news(), UiKit.BODY_SIZE)
	text.name = "SeasonNews"
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)


## Something that came up since the last match, with its choices.
func _event_panel(parent: Control) -> void:
	var e := Career.event()
	var answered := bool(e.get("answered", false))
	var panel := UiKit.panel(UiKit.INNER if answered else UiKit.LIME_SOFT, UiKit.BORDER if answered else UiKit.LIME, 14)
	panel.name = "EventPanel"
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 6)
	var titles := {"injury": "Injury", "challenge": "Sponsor challenge", "owner": "The owner", "black_market": "Black market", "weather": "Weather", "press": "Press day"}
	box.add_child(UiKit.mono("This week / %s" % titles.get(str(e["kind"]), "News"), UiKit.DIM if answered else UiKit.LIME))
	var text := ""
	match str(e["kind"]):
		"injury":
			text = "%s is hurt and out for %s. %s stands in." % [e["name"], _count(int(e["matches"]), "match", "matches"), e["stand_in"]]
		"challenge":
			text = "%s has a challenge for you: win the next match without a part destroyed, for %s." % [e["sponsor"], _cr(int(e["bonus"]))]
		"owner":
			text = "The owner is short of money this week and asks you to help out: let the team take a bigger share of the next prize, or do without team repairs until the next match."
		"black_market":
			text = "A dealer offers you a %s, from a league above, for %s. It can't be sold on, and the team won't like it." % [Guns.summary(e["gun"]), _cr(int(e["price"]))]
		"weather":
			text = "%s on %s for the next match." % ["Night falls" if e["weather"] == "night" else "Thick fog rolls in", GameData.get_entry("maps", str(e["map"])).get("name", e["map"])]
		"press":
			text = "Press day: the reporters want a word. Humble pleases the team; confident gets your name around; quiet changes nothing."
	if answered and str(e.get("said", "")) != "":
		text = str(e["said"])
	var line := UiKit.label(text, UiKit.SMALL_SIZE)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(line)
	if answered:
		return
	var buttons := UiKit.hbox(box, 8)
	var choices := Career.event_choices()
	if choices.is_empty():
		choices = [{"id": "ok", "text": "OK"}]
	for choice: Dictionary in choices:
		var pick := UiKit.outline_button(str(choice["text"]), func() -> void:
			var said := Career.answer_event(str(choice["id"]))
			if said.begins_with("You need"):
				_contract_notice = said
			render())
		pick.name = "Event_%s" % choice["id"]
		buttons.add_child(pick)


## A higher team trying to buy out your contract before the season starts.
func _poach_panel(parent: Control) -> void:
	var offer := Career.poach()
	var them := Career.team(str(offer["team"]))
	var panel := UiKit.panel(UiKit.LIME_SOFT, UiKit.LIME, 16)
	panel.name = "PoachOffer"
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 6)
	box.add_child(UiKit.mono("Offer / %s wants you" % Career.league_name(str(offer["league"])), UiKit.LIME))
	var line := "%s (%s, %s) will buy out your contract: %s at a %d%% cut, %s signing bonus%s. Their services: %s. The buyout to %s is %s, and they'll be your rivals. Taking it lapses once you play a match." % [
		them.get("name", "?"), Contracts.profile(them).get("theme", ""), Contracts.fit_name(str(offer["fit"])).to_lower(),
		_count(int(offer["seasons"]), "season", "seasons"), roundi(float(offer["team_cut"]) * 100.0), _cr(int(offer["signing_bonus"])),
		", with a clause: %s" % Career.clause_text(offer["clause"]).to_lower() if not (offer.get("clause", {}) as Dictionary).is_empty() else "",
		"; ".join(Contracts.describe(offer["services"])).to_lower(), Career.my_team()["name"], _cr(int(offer["buyout"]))]
	var text := UiKit.label(line, UiKit.SMALL_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)
	var buttons := UiKit.hbox(box, 8)
	var accept := UiKit.primary_button("Join %s (pay %s)" % [them.get("name", "?"), _cr(int(offer["buyout"]))], func() -> void:
		var problem := Career.accept_poach()
		_contract_notice = problem
		render())
	accept.name = "AcceptPoach"
	buttons.add_child(accept)
	var decline := UiKit.outline_button("Turn it down", func() -> void:
		Career.decline_poach()
		_contract_notice = "You turned %s down. %s noticed." % [them.get("name", "?"), Career.my_team()["name"]]
		render())
	decline.name = "DeclinePoach"
	buttons.add_child(decline)
	if _contract_notice != "" and not Career.poach().is_empty():
		var notice := UiKit.label(_contract_notice, UiKit.SMALL_SIZE, UiKit.LIME)
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(notice)


## At the start of a season: the teams that came up or down into your league.
func _new_faces(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.INNER, UiKit.BORDER, 16)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono("New in the %s this season" % Career.league()["name"], UiKit.DIM))
	var names: Array[String] = []
	for entry: Dictionary in Career.joined():
		var came := "up from" if Career.league_index(str(entry["from"])) < Career.league_index() else "down from"
		names.append("%s (%s the %s)" % [Career.team(str(entry["team"])).get("name", entry["team"]), came, Career.league_name(str(entry["from"]))])
	var text := UiKit.label(", ".join(names) + ".", UiKit.BODY_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(text)


func _next_match(parent: Control, fixture: Dictionary) -> void:
	var them := Career.team(str(fixture["opponent"]))
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 20)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 10)
	var stage := str(fixture.get("playoff", ""))
	box.add_child(UiKit.mono({"semi": "Playoff semi-final / 3v3, best of 5", "final": "Playoff final / for the league title"}.get(stage, "Next match / 3v3, best of 5")))
	box.add_child(UiKit.heading("vs %s" % them.get("name", "?"), UiKit.PANEL_TITLE_SIZE))
	var goal := Career.season_goal()
	if not goal.is_empty() and stage == "":
		var goal_line := UiKit.mono("Season goal: %s%s" % [Career.goal_text(goal), "  (done)" if bool(goal.get("done", false)) else ""], UiKit.LIME if bool(goal.get("done", false)) else UiKit.TEXT, UiKit.CAPTION_SIZE)
		goal_line.name = "GoalLine"
		goal_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(goal_line)
	var former := Career.former_on(str(fixture["opponent"]))
	if not former.is_empty():
		var old := UiKit.mono("%s, your old teammate, flies for them now" % former["name"], UiKit.LIME)
		old.name = "FormerTag"
		box.add_child(old)
	if Career.is_rival(str(fixture["opponent"])):
		var rival := UiKit.mono("Rivals: you left them for another team", UiKit.LIME)
		rival.name = "RivalTag"
		box.add_child(rival)
	var lineup: Array[String] = []
	var pilots := Career.pilots_of(str(fixture["opponent"]))
	var mechs: Array = them.get("mechs", [])
	for i in mechs.size():
		lineup.append("%s (%s)" % [pilots[i] if i < pilots.size() else "?", _mech_name(str(mechs[i]))])
	var who := UiKit.label(", ".join(lineup), UiKit.BODY_SIZE, UiKit.DIM)
	who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(who)
	UiKit.rule(box)
	var grid := _grid(box, 2)
	if bool(Career.service("scouting", false)):
		var kit: Array[String] = []
		var their: Dictionary = them.get("loadout", {})
		for slot in Loadout.SLOTS:
			if str(their.get(slot, "none")) != "none":
				kit.append(_item_name(slot, str(their[slot])))
		_pair(grid, "Scouting", ", ".join(kit) if not kit.is_empty() else "Starter guns only")
	_pair(grid, "Map", str(GameData.get_entry("maps", str(fixture["map"])).get("name", fixture["map"])))
	var win := Career.payout(true, false, stage)
	var loss := Career.payout(false, false, stage)
	_pair(grid, "A win pays", "%s, you keep %s" % [_cr(int(win["prize"])), _cr(int(win["paid"]))])
	_pair(grid, "A loss pays", "%s, you keep %s" % [_cr(int(loss["prize"])), _cr(int(loss["paid"]))])
	if Career.is_rival(str(fixture["opponent"])):
		_pair(grid, "Rival bonus", "%s more if you beat them" % _cr(roundi(int(Career.league()["prize_win"]) * float(Career.table()["contracts"].get("rival_bonus", 0.0)))))
	if int(win.get("title_bonus", 0)) > 0:
		_pair(grid, "Title bonus", "%s, in the win's prize" % _cr(int(win["title_bonus"])))
	elif stage != "":
		_pair(grid, "Playoffs", "Prizes are doubled")
	_pair(grid, "Leaving early", "Forfeit: a loss with no prize")
	var w := Career.week()
	var notes: Array[String] = []
	if str(w.get("weather", "")) != "":
		notes.append("night" if w["weather"] == "night" else "fog")
	if w.has("challenge"):
		notes.append("%s if you win without a part destroyed" % _cr(int(w["challenge"])))
	if w.has("cut_up"):
		notes.append("the team takes %d%% more of the prize" % roundi(float(w["cut_up"]) * 100.0))
	if bool(w.get("no_team_repairs", false)):
		notes.append("no team repairs")
	if not notes.is_empty():
		_pair(grid, "This week", ", ".join(notes).capitalize() if notes.size() == 1 else ", ".join(notes))
	if Career.is_independent():
		grid.add_child(UiKit.mono("Hired pilots", UiKit.DIM, UiKit.CAPTION_SIZE))
		var hire := OptionButton.new()
		hire.name = "HireLevel"
		for entry: Dictionary in Career.hire_options():
			hire.add_item("%s pilots: %s each" % [str(entry["level"]).capitalize(), _cr(int(entry["fee"]))])
			hire.set_item_metadata(hire.item_count - 1, entry["level"])
			if entry["level"] == Career.hire_level():
				hire.select(hire.item_count - 1)
		UiKit.style_input(hire)
		hire.item_selected.connect(func(i: int) -> void:
			Career.set_hire_level(str(hire.get_item_metadata(i)))
			render())
		grid.add_child(hire)
	_pair(grid, "Your mech", "Condition %d%%: damage carries into the match" % roundi(Career.overall_condition() * 100.0) if Career.overall_condition() < 1.0 else "Like new")
	UiKit.spacer(box)
	if not Career.can_play():
		var warning := UiKit.label("Your mech has destroyed parts: rebuild or replace them in Repairs before you can play.", UiKit.BODY_SIZE, UiKit.LIME)
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(warning)
	var play := UiKit.primary_button("Play match", _play.bind(fixture))
	play.name = "PlayMatch"
	play.disabled = not Career.can_play()
	box.add_child(play)


func _season_summary(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 20)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 10)
	var season := Career.season()
	var earned := 0
	for result: Dictionary in season["played"]:
		earned += int(result.get("paid", 0))
	var mine: Dictionary = season["standings"].get(Career.my_team_id(), {"w": 0, "l": 0})
	var outcome := Career.season_outcome()
	var index := Career.league_index()
	var next_league: Dictionary = Career.leagues()[index + (1 if outcome == "up" else (-1 if outcome == "down" else 0))]
	box.add_child(UiKit.mono("Season %d complete" % int(season["number"]), UiKit.LIME if outcome == "up" else UiKit.DIM))
	var headline := "Finished %s" % _ordinal(Career.position())
	match outcome:
		"up":
			headline += ": promoted!"
		"down":
			headline += ": relegated"
	box.add_child(UiKit.heading(headline, UiKit.PANEL_TITLE_SIZE))
	box.add_child(UiKit.label("%s, %s. You earned %s this season." % [_count(int(mine["w"]), "win", "wins"), _count(int(mine["l"]), "loss", "losses"), _cr(earned)], UiKit.BODY_SIZE, UiKit.DIM))
	var champion := str(Career.team(str(Career.playoffs().get("champion", ""))).get("name", "?"))
	var playoff_line: String = {
		"champion": "Playoffs: you won the %s title!" % Career.league()["name"],
		"final": "Playoffs: you reached the final, and %s took the title." % champion,
		"semi": "Playoffs: out in the semi-final. %s won the title." % champion,
		"none": "Playoffs: you missed the top %d. %s won the title." % [int(Career.table()["playoffs"]["teams"]), champion],
	}.get(Career.playoff_finish(), "")
	if playoff_line != "":
		var line := UiKit.label(playoff_line, UiKit.BODY_SIZE, UiKit.LIME if Career.playoff_finish() == "champion" else UiKit.TEXT)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(line)
	var what: String = {
		"up": "Next season you're in the %s: tougher teams, bigger prizes (%s a win), better teammates and new gear in the shop." % [next_league["name"], _cr(int(next_league["prize_win"]))],
		"down": "Next season you drop to the %s: easier teams, smaller prizes (%s a win). Finish in the top %d to come back up." % [next_league["name"], _cr(int(next_league["prize_win"])), int(Career.table()["promotion"])],
		"stay": "Next season you stay in the %s." % next_league["name"],
	}[outcome]
	var note := UiKit.label(what, UiKit.SMALL_SIZE, UiKit.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	var goal := Career.season_goal()
	if str(goal.get("kind", "")) == "promotion":
		var goal_note := UiKit.label("Season goal: %s." % ("promoted, for a %s bonus" % _cr(int(goal["reward"])) if outcome == "up" else "missed: no promotion this time"), UiKit.BODY_SIZE, UiKit.LIME if outcome == "up" else UiKit.DIM)
		goal_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(goal_note)
	var left := int(Career.current()["contract"]["seasons_left"]) - 1
	UiKit.spacer(box)
	if left > 0:
		var next := UiKit.primary_button("Start season %d in the %s" % [int(season["number"]) + 1, next_league["name"]], func() -> void:
			Career.finish_season()
			render())
		next.name = "NextSeason"
		box.add_child(next)
	else:
		box.add_child(UiKit.label("This was the last season of your contract: teams are making offers.", UiKit.BODY_SIZE))
		var offers := UiKit.primary_button("See contract offers", func() -> void:
			Career.finish_season()
			render())
		offers.name = "SeeOffers"
		box.add_child(offers)


func _league_table(parent: Control) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	panel.custom_minimum_size = Vector2(330, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 8)
	box.add_child(UiKit.mono("%s table" % Career.league()["name"], UiKit.DIM, UiKit.CAPTION_SIZE))
	var grid := _grid(box, 5)
	grid.add_theme_constant_override("h_separation", 16)
	for heading in ["#", "Team", "W", "L", ""]:
		grid.add_child(UiKit.mono(heading, UiKit.DIM, UiKit.CAPTION_SIZE))
	var rows := Career.standings()
	for i in rows.size():
		var color := UiKit.LIME if rows[i]["mine"] else UiKit.TEXT
		grid.add_child(UiKit.label(str(i + 1), UiKit.BODY_SIZE, color))
		var name := UiKit.label(str(rows[i]["name"]), UiKit.BODY_SIZE, color)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name)
		grid.add_child(UiKit.label(str(rows[i]["w"]), UiKit.BODY_SIZE, color))
		grid.add_child(UiKit.label(str(rows[i]["l"]), UiKit.BODY_SIZE, color))
		# The places that go up or down a league at the end of the season.
		var zone := Career.outcome_for(i + 1)
		grid.add_child(UiKit.mono({"up": "Up", "down": "Down", "stay": ""}[zone], UiKit.LIME if zone == "up" else UiKit.DIM, UiKit.CAPTION_SIZE))
	var t := Career.table()
	var key := UiKit.label("Top %d go up a league, bottom %d go down." % [int(t["promotion"]), int(t["relegation"])], UiKit.SMALL_SIZE, UiKit.DIM)
	key.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(key)
	# Your contract's services, and how your build fits the team.
	UiKit.rule(box)
	box.add_child(UiKit.mono("Your contract", UiKit.DIM, UiKit.CAPTION_SIZE))
	var team := Career.my_team()
	var need := str(Contracts.profile(team).get("need", "any"))
	var fit := UiKit.label("Your build reads as %s." % Contracts.role_name(Career.role()) if Career.is_independent() else "%s needs %s; your build reads as %s (%s)." % [team.get("name", "Your team"), "any role" if need == "any" else Contracts.role_name(need), Contracts.role_name(Career.role()), Contracts.fit_name(Career.fit_with(Career.my_team_id())).to_lower()], UiKit.SMALL_SIZE, UiKit.DIM)
	fit.name = "FitLine"
	fit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(fit)
	var trust := Career.trust()
	var trust_line := UiKit.label("Team trust: %s (%d of 100)" % [Career.trust_name(trust), trust], UiKit.SMALL_SIZE, UiKit.LIME if trust >= 75 else (UiKit.TEXT if trust >= 50 else UiKit.DIM))
	trust_line.name = "TrustLine"
	box.add_child(trust_line)
	var clause: Dictionary = Career.current()["contract"].get("clause", {})
	if not clause.is_empty():
		var clause_line := UiKit.label("Clause: %s every season" % Career.clause_text(clause).to_lower(), UiKit.SMALL_SIZE, UiKit.LIME)
		clause_line.name = "ClauseLine"
		clause_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(clause_line)
	var extra: Dictionary = Career.current()["contract"].get("extra", {})
	if not extra.is_empty():
		var extra_line := UiKit.label(Career.extra_text(extra), UiKit.SMALL_SIZE, UiKit.LIME)
		extra_line.name = "ExtraLine"
		extra_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(extra_line)
	var perks: Array[String] = []
	for perk: Dictionary in Career.loyalty_perks():
		perks.append(Career.loyalty_text(perk))
	if not perks.is_empty():
		var loyal_line := UiKit.label("Loyalty (re-signed %d): %s" % [Career.loyalty(), ", ".join(perks)], UiKit.SMALL_SIZE, UiKit.LIME)
		loyal_line.name = "LoyaltyLine"
		loyal_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(loyal_line)
	if Career.is_independent():
		var own := UiKit.label("Independent: no cut, no services. Two hired pilots cost %s a match." % _cr(Career.hire_fee()), UiKit.SMALL_SIZE)
		own.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(own)
	for line in Contracts.describe(Career.services()) if not Career.is_independent() else []:
		var item := UiKit.label(line, UiKit.SMALL_SIZE)
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(item)
	UiKit.rule(box)
	box.add_child(UiKit.mono("Career goals", UiKit.DIM, UiKit.CAPTION_SIZE))
	for goal: Dictionary in Career.career_goals():
		var goal_line := UiKit.label(("Done: " if goal["done"] else "") + str(goal["text"]), UiKit.SMALL_SIZE, UiKit.LIME if goal["done"] else UiKit.DIM)
		box.add_child(goal_line)
	if Career.can_ask():
		var ask := UiKit.outline_button("Ask for a lower cut", func() -> void:
			_contract_notice = Career.ask_for_lower_cut()
			render())
		ask.name = "AskCut"
		box.add_child(ask)
	if _contract_notice != "" and Career.poach().is_empty():
		var notice := UiKit.label(_contract_notice, UiKit.SMALL_SIZE, UiKit.LIME)
		notice.name = "ContractNotice"
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(notice)


## Your mech, down the left of the hub: how it looks, what it carries, and the ways into its loadout, the shop, repairs, upgrades and paint.
func _loadout_panel(parent: Control, data: Dictionary) -> void:
	var mech_id := str(data["mech"])
	var mech := GameData.get_entry("mechs", mech_id)
	var loadout: Dictionary = data["loadout"]
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	panel.name = "MechPanel"
	panel.custom_minimum_size = Vector2(300, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 6)
	box.add_child(UiKit.mono("Your mech", UiKit.DIM, UiKit.CAPTION_SIZE))
	box.add_child(UiKit.heading(("\"%s\"  " % Career.mech_name() if Career.mech_name() != "" else "") + "%s Mk I" % _mech_name(mech_id), UiKit.CARD_TITLE_SIZE))
	var preview := MechPreview.new()
	preview.name = "HubMech"
	preview.distance = 1.45  # the panel is narrow: room for a flyer's wings
	preview.custom_minimum_size = Vector2(0, 120)
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(preview)
	preview.show_mech(mech_id, loadout, LoadoutStore.paint(mech_id), Career.mech_upgrades())
	var grid := _grid(box, 2)
	grid.add_theme_constant_override("h_separation", 12)
	for slot in Loadout.SLOTS:
		grid.add_child(UiKit.mono(slot.capitalize(), UiKit.DIM, UiKit.CAPTION_SIZE))
		var g := Career.gun_in(slot) if slot in ["primary", "secondary"] else {}
		var fitted := UiKit.label(Guns.gun_name(g) if not g.is_empty() else _item_name(slot, str(loadout[slot])), UiKit.BODY_SIZE, Guns.rarity_color(g) if not g.is_empty() else UiKit.TEXT)
		fitted.name = "Fitted_" + slot
		grid.add_child(fitted)
	var melee := _loadout_lines(mech_id, loadout)
	for line in melee:
		if line.begins_with("Built in"):
			box.add_child(UiKit.label(line, UiKit.SMALL_SIZE, UiKit.DIM))
	var role := UiKit.label("Role: %s" % Contracts.role_name(Career.role()), UiKit.SMALL_SIZE, UiKit.DIM)
	role.name = "RoleLine"
	box.add_child(role)
	var tuned: Array[String] = []
	for info: Dictionary in Career.upgrade_tracks():
		if int(info["level"]) > 0:
			tuned.append("%s %d" % [info["name"], info["level"]])
	var upgrade_line := UiKit.label("Upgrades: " + (", ".join(tuned) if not tuned.is_empty() else "stock parts"), UiKit.SMALL_SIZE, UiKit.DIM)
	upgrade_line.name = "UpgradeLine"
	upgrade_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(upgrade_line)
	var broken := Career.destroyed_parts().size()
	var condition := UiKit.label("Condition %d%%%s" % [roundi(Career.overall_condition() * 100.0), "  /  %d part%s destroyed" % [broken, "" if broken == 1 else "s"] if broken > 0 else ""], UiKit.SMALL_SIZE, UiKit.LIME if broken > 0 else UiKit.DIM)
	condition.name = "Condition"
	box.add_child(condition)
	if _notice != "":
		var notice := UiKit.label(_notice, UiKit.SMALL_SIZE, UiKit.LIME)
		notice.name = "Notice"
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(notice)
	var change := UiKit.primary_button("Change loadout", func() -> void:
		_loadout_open = true
		_notice = ""
		render())
	change.name = "OpenLoadout"
	box.add_child(change)
	var shop := UiKit.outline_button("Open shop", func() -> void:
		_shop_open = true
		_notice = ""
		render())
	shop.name = "OpenShop"
	var buttons := UiKit.hbox(box, 8)
	shop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(shop)
	var repairs := (UiKit.primary_button if Career.overall_condition() < 1.0 else UiKit.outline_button).call("Repairs", func() -> void:
		_repairs_open = true
		_notice = ""
		render()) as Button
	repairs.name = "OpenRepairs"
	repairs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(repairs)
	var upgrades := UiKit.outline_button("Part upgrades", func() -> void:
		_upgrades_open = true
		_notice = ""
		render())
	upgrades.name = "OpenUpgrades"
	upgrades.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var more := UiKit.hbox(box, 8)
	more.add_child(upgrades)
	var paint := UiKit.outline_button("Paint", func() -> void:
		_paint_open = true
		_notice = ""
		render())
	paint.name = "OpenPaint"
	paint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	more.add_child(paint)


## --- Loadout ---

func _render_loadout() -> void:
	_set_title("Loadout")
	_subtitle.text = "Drag cards onto your %s. Double-click one to fit it straight away." % _mech_name(str(Career.current()["mech"]))
	var page := StoryLoadout.new()
	page.name = "StoryLoadout"
	page.closed.connect(func() -> void:
		_loadout_open = false
		render())
	_body.add_child(page)


## --- Repairs ---

func _render_repairs() -> void:
	var data := Career.current()
	var share := float(Career.service("repair_share", 0.0))
	_set_title("Repairs")
	_subtitle.text = "Condition %d%%.  Repairs put a part back to 100%%; the worse the damage, the steeper the bill. Your team pays %d%%. Credits: %s." % [roundi(Career.overall_condition() * 100.0), roundi(share * 100.0), _cr(int(data["credits"]))]
	var top := UiKit.hbox(_body, 12)
	var back := UiKit.outline_button("Back to the garage", func() -> void:
		_repairs_open = false
		_notice = ""
		render())
	back.name = "CloseRepairs"
	top.add_child(back)
	var all_cost := Career.repair_all_cost()
	if all_cost > 0 or not Career.destroyed_parts().is_empty():
		var everything := UiKit.primary_button("Repair everything: you pay %s" % _cr(all_cost), func() -> void:
			var count := Career.repair_all()
			_notice = "Repaired %s." % _count(count, "part", "parts") if Career.overall_condition() >= 1.0 else "Repaired %s; not enough credits for the rest." % _count(count, "part", "parts")
			render())
		everything.name = "RepairAll"
		top.add_child(everything)
	var notice := UiKit.label(_notice, UiKit.BODY_SIZE, UiKit.LIME)
	notice.name = "Notice"
	notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(notice)
	if int(data["credits"]) < 0:
		_body.add_child(UiKit.label("You owe the team %s for repairs: it comes out of your next prizes, and the shop is closed until then." % _cr(-int(data["credits"])), UiKit.BODY_SIZE, UiKit.LIME))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_body.add_child(scroll)
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
	var grid := _grid(panel, 6)
	grid.add_theme_constant_override("v_separation", 10)
	for heading in ["Part", "Condition", "Bill", "Team pays", "You pay", ""]:
		grid.add_child(UiKit.mono(heading, UiKit.DIM, UiKit.CAPTION_SIZE))
	for part: Dictionary in Career.parts():
		var id := str(part["id"])
		var ratio := Career.condition_of(id)
		var cost := Career.repair_cost(id)
		var name := UiKit.label(str(part["name"]) + ("  (vital)" if part["fatal"] else ""), UiKit.BODY_SIZE, UiKit.TEXT if ratio < 1.0 else UiKit.DIM)
		name.custom_minimum_size = Vector2(230, 0)
		grid.add_child(name)
		var state := "Destroyed" if ratio <= 0.0 else ("Like new" if ratio >= 1.0 else "%d%%" % roundi(ratio * 100.0))
		grid.add_child(UiKit.label(state, UiKit.BODY_SIZE, UiKit.LIME if ratio <= 0.0 else (UiKit.DIM if ratio >= 1.0 else UiKit.TEXT)))
		for amount in ([cost["full"], cost["team"], cost["you"]] if ratio < 1.0 else [0, 0, 0]):
			grid.add_child(UiKit.label(_cr(int(amount)) if ratio < 1.0 else "-", UiKit.BODY_SIZE, UiKit.TEXT if ratio < 1.0 else UiKit.DIM))
		var actions := UiKit.hbox(grid, 8)
		if ratio < 1.0:
			var fix := UiKit.primary_button(("Rebuild for %s" if ratio <= 0.0 else "Repair for %s") % _cr(int(cost["you"])), _repair.bind(id, str(part["name"])))
			fix.name = "Repair_" + id
			fix.disabled = ratio > 0.0 and int(data["credits"]) < int(cost["you"])
			actions.add_child(fix)
		if ratio <= 0.0:
			var swap := UiKit.outline_button("Replace for %s" % _cr(int(cost["replace"])), _replace.bind(id, str(part["name"])))
			swap.name = "Replace_" + id
			actions.add_child(swap)


func _repair(part_id: String, part_name: String) -> void:
	var problem := Career.repair(part_id)
	_notice = problem if problem != "" else "%s repaired to 100%%." % part_name
	render()


func _replace(part_id: String, part_name: String) -> void:
	var problem := Career.replace(part_id)
	_notice = problem if problem != "" else "%s replaced with a new one." % part_name
	render()


## --- Paint ---

func _render_paint() -> void:
	var data := Career.current()
	var mech_id := str(data["mech"])
	_set_title("Paint")
	_subtitle.text = "Your %s's colours: body, trim and detail. They're the same in story mode and online, and the other teams wear their own colours." % _mech_name(mech_id)
	var back := UiKit.outline_button("Back to the garage", func() -> void:
		_paint_open = false
		render())
	back.name = "ClosePaint"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_body.add_child(back)
	var row := UiKit.hbox(_body, 20)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stage := UiKit.panel(UiKit.INNER, UiKit.BORDER, 8)
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(stage)
	var preview := MechPreview.new()
	preview.name = "MechPreview"
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_child(preview)
	preview.show_mech(mech_id, data["loadout"], LoadoutStore.paint(mech_id), Career.mech_upgrades())
	var side := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 18)
	side.custom_minimum_size = Vector2(500, 0)
	row.add_child(side)
	var panel := PaintPanel.new(mech_id)
	panel.name = "PaintPanel"
	panel.changed.connect(func(scheme: String) -> void: preview.show_mech(mech_id, Career.current()["loadout"], scheme, Career.mech_upgrades()))
	side.add_child(panel)


## --- Contract offers ---

func _render_offers() -> void:
	var data := Career.current()
	var rank := Career.rank()
	_set_title("Contract offers")
	var opening := "%s has released you after you missed your clause." % Career.my_team().get("name", "Your team") if bool(data.get("released", false)) else "Your contract with %s is up." % Career.my_team().get("name", "your team")
	_subtitle.text = opening + " You're %s %s pilot flying a %s: pick your next team." % ["an" if str(rank["name"]).left(1) in "AEIOU" else "a", rank["name"], Contracts.role_name(Career.role())]
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_body.add_child(scroll)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	scroll.add_child(cards)
	var offers := Career.offers()
	for i in offers.size():
		if bool(offers[i].get("independent", false)):
			_independent_strip(i, offers[i])
		else:
			_offer_card(cards, i, offers[i])
	# The strip goes above the cards.
	var strip := _body.find_child("IndependentStrip", false, false)
	if strip != null:
		_body.move_child(strip, 0)


## Going independent: a strip above the offers rather than one more card.
func _independent_strip(index: int, offer: Dictionary) -> void:
	var panel := UiKit.panel(UiKit.INNER, UiKit.LIME if bool(offer["loyal"]) else UiKit.BORDER, 14)
	panel.name = "IndependentStrip"
	_body.add_child(panel)
	var row := UiKit.hbox(panel, 16)
	var text := UiKit.label(("Stay independent for another season" if bool(offer["loyal"]) else "Or go independent") + ": no team cut, so every prize is yours, but no services (you pay all your repairs) and you hire two pilots for each match (from %s a match)." % _cr(int(Career.hire_options()[0]["fee"]) * 2), UiKit.BODY_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var go := (UiKit.primary_button if bool(offer["loyal"]) else UiKit.outline_button).call("Stay independent" if bool(offer["loyal"]) else "Go independent", func() -> void:
		Career.sign(index)
		render()) as Button
	go.name = "Sign_%d" % index
	go.custom_minimum_size = Vector2(220, 0)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(go)


func _offer_card(parent: Control, index: int, offer: Dictionary) -> void:
	var team := Career.team(str(offer["team"]))
	var prof := Contracts.profile(team)
	var league: Dictionary = Career.leagues()[Career.league_index(str(offer["league"]))]
	var width := 250
	var panel := UiKit.panel(UiKit.LIME_SOFT if bool(offer["loyal"]) else UiKit.PANEL, UiKit.LIME if offer["fit"] == "perfect" else UiKit.BORDER, 16)
	panel.custom_minimum_size = Vector2(width + 32, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono(("Re-sign  /  " if bool(offer["loyal"]) else "") + str(league["name"]), UiKit.LIME if Career.league_index(str(offer["league"])) > Career.league_index() else UiKit.DIM, UiKit.CAPTION_SIZE))
	var name := UiKit.heading(str(team.get("name", offer["team"])), UiKit.CARD_TITLE_SIZE)
	name.custom_minimum_size = Vector2(width, 0)
	box.add_child(name)
	var about := UiKit.label("%s.  %s, needs %s." % [prof.get("theme", ""), Contracts.requirement_text(team), "any role" if str(prof.get("need", "any")) == "any" else Contracts.role_name(str(prof["need"]))], UiKit.SMALL_SIZE, UiKit.DIM)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(width, 0)
	box.add_child(about)
	box.add_child(UiKit.label(Contracts.fit_name(str(offer["fit"])), UiKit.BODY_SIZE, UiKit.LIME if offer["fit"] == "perfect" else (UiKit.TEXT if offer["fit"] == "partial" else UiKit.DIM)))
	UiKit.rule(box)
	var cut := float(offer["team_cut"])
	var win := int(league["prize_win"])
	for pair in [
		["Length", _count(int(offer["seasons"]), "season", "seasons")],
		["Team cut", "%d%%: a win pays %s, you keep %s" % [roundi(cut * 100.0), _cr(win), _cr(win - roundi(win * cut))]],
		["Signing bonus", _cr(int(offer["signing_bonus"]))],
		["Clause", Career.clause_text(offer.get("clause", {})) if not (offer.get("clause", {}) as Dictionary).is_empty() else "None"],
	]:
		if (bool(offer.get("independent", false)) and pair[0] != "Length") or pair[1] == "None":
			continue
		var line := UiKit.label("%s: %s" % pair, UiKit.SMALL_SIZE)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(width, 0)
		box.add_child(line)
	var extras: Array[String] = []
	if not (offer.get("extra", {}) as Dictionary).is_empty():
		extras.append(Career.extra_text(offer["extra"]))
	if bool(offer.get("loyal", false)) and not bool(offer.get("independent", false)):
		var perk := Career.next_loyalty_perk(str(offer["team"]))
		if not perk.is_empty():
			extras.append("Loyalty: re-signing unlocks %s" % Career.loyalty_text(perk))
	if bool(offer.get("independent", false)):
		extras.append("No team cut: every prize is yours. No services: you pay all your repairs, and hire two pilots for each match.")
	for text in extras:
		var line := UiKit.label(text, UiKit.SMALL_SIZE, UiKit.LIME)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(width, 0)
		box.add_child(line)
	UiKit.rule(box)
	box.add_child(UiKit.mono("Services", UiKit.DIM, UiKit.CAPTION_SIZE))
	if (offer["services"] as Dictionary).is_empty():
		box.add_child(UiKit.label("None", UiKit.SMALL_SIZE, UiKit.DIM))
	for text in Contracts.describe(offer["services"]) if not (offer["services"] as Dictionary).is_empty() else []:
		var line := UiKit.label(text, UiKit.SMALL_SIZE)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(width, 0)
		box.add_child(line)
	UiKit.rule(box)
	box.add_child(UiKit.mono("Teammates", UiKit.DIM, UiKit.CAPTION_SIZE))
	if bool(offer.get("independent", false)):
		box.add_child(UiKit.label("Hired for each match", UiKit.SMALL_SIZE, UiKit.DIM))
	for mate: Dictionary in Career.teammates_of(str(offer["team"])) if not bool(offer.get("independent", false)) else []:
		box.add_child(UiKit.label("%s  /  %s" % [mate["name"], _mech_name(str(mate["mech"]))], UiKit.SMALL_SIZE))
	UiKit.spacer(box)
	var label := "Re-sign" if bool(offer["loyal"]) else "Sign with " + str(team.get("name", ""))
	if bool(offer.get("independent", false)):
		label = "Stay independent" if bool(offer["loyal"]) else "Go independent"
	var sign := UiKit.primary_button(label, func() -> void:
		_notice = ""
		Career.sign(index)
		render())
	sign.name = "Sign_%d" % index
	sign.clip_text = true
	sign.custom_minimum_size = Vector2(width, 0)
	box.add_child(sign)


## --- Part upgrades ---

func _render_upgrades() -> void:
	var data := Career.current()
	_set_title("Part upgrades")
	_subtitle.text = "Credits: %s.  Upgrades stay on your %s for good; higher levels unlock as your team climbs the leagues." % [_cr(int(data["credits"])), _mech_name(str(data["mech"]))]
	var top := UiKit.hbox(_body, 12)
	var back := UiKit.outline_button("Back to the garage", func() -> void:
		_upgrades_open = false
		_notice = ""
		render())
	back.name = "CloseUpgrades"
	top.add_child(back)
	var notice := UiKit.label(_notice, UiKit.BODY_SIZE, UiKit.LIME)
	notice.name = "Notice"
	notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(notice)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_body.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	for info: Dictionary in Career.upgrade_tracks():
		var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 16)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_child(panel)
		var row := UiKit.hbox(panel, 20)
		var about := UiKit.vbox(row, 4)
		about.custom_minimum_size = Vector2(380, 0)
		about.add_child(UiKit.label(str(info["name"]), UiKit.SUBHEADING_SIZE))
		var line := UiKit.label(str(info["description"]), UiKit.SMALL_SIZE, UiKit.DIM)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(380, 0)
		about.add_child(line)
		var level_box := UiKit.vbox(row, 4)
		level_box.custom_minimum_size = Vector2(130, 0)
		level_box.add_child(UiKit.mono("Level %d of %d" % [info["level"], info["max"]], UiKit.DIM, UiKit.CAPTION_SIZE))
		var pips := UiKit.hbox(level_box, 6)
		for i in int(info["max"]):
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(20, 10)
			pip.color = UiKit.LIME if i < int(info["level"]) else UiKit.DIM.darkened(0.55)
			pips.add_child(pip)
		var effect := UiKit.vbox(row, 4)
		effect.custom_minimum_size = Vector2(240, 0)
		effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		effect.add_child(UiKit.label("Now: " + str(info["now"]), UiKit.BODY_SIZE))
		if str(info["next"]) != "":
			effect.add_child(UiKit.label("Next: " + str(info["next"]), UiKit.BODY_SIZE, UiKit.DIM))
		var action: Button
		if int(info["level"]) >= int(info["max"]):
			action = UiKit.outline_button("Fully upgraded", func() -> void: pass)
			action.disabled = true
		elif not info["unlocked"]:
			action = UiKit.outline_button("Unlocks in %s" % info["league_name"], func() -> void: pass)
			action.disabled = true
		else:
			var off := " (%d%% off)" % roundi(float(info["discount"]) * 100.0) if float(info["discount"]) > 0.0 else ""
			action = UiKit.primary_button("Upgrade for %s%s" % [_cr(int(info["price"])), off], _buy_upgrade.bind(str(info["id"]), str(info["name"])))
			action.disabled = int(data["credits"]) < int(info["price"])
		action.name = "Upgrade_" + str(info["id"])
		action.custom_minimum_size = Vector2(230, 0)
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(action)


func _buy_upgrade(track_id: String, track_name: String) -> void:
	var problem := Career.buy_upgrade(track_id)
	_notice = problem if problem != "" else "%s upgraded to level %d." % [track_name, Career.upgrade_level(track_id)]
	render()


## --- The shop ---

func _render_shop() -> void:
	var data := Career.current()
	_set_title("Shop")
	_subtitle.text = "Credits: %s.  New gear unlocks league by league; gear sells back for %d%%, market and found guns for %d%%." % [_cr(int(data["credits"])), roundi(float(Career.table()["shop"]["sell_back"]) * 100.0), roundi(float(Guns.table()["price"]["sell_back"]) * 100.0)]
	var top := UiKit.hbox(_body, 12)
	var back := UiKit.outline_button("Back to the garage", func() -> void:
		_shop_open = false
		_notice = ""
		render())
	back.name = "CloseShop"
	top.add_child(back)
	var notice := UiKit.label(_notice, UiKit.BODY_SIZE, UiKit.LIME)
	notice.name = "Notice"
	notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(notice)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Always shown: a scroll bar that came and went would change the width the wrapped text has,
	# and with it the height, and so whether the bar is needed.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_body.add_child(scroll)
	var list := UiKit.vbox(scroll, 14)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var market := Career.gun_stock()
	list.add_child(UiKit.mono("Market  /  new guns, equipment and perks after every match", UiKit.LIME, UiKit.CAPTION_SIZE))
	var market_grid := _card_grid(list)
	for g: Dictionary in market:
		_gun_card(market_grid, g, false, int(data["credits"]))
	var mine := Career.guns()
	list.add_child(UiKit.mono("Your inventory  /  %d of %d" % [mine.size(), int(Guns.table()["locker"])], UiKit.LIME, UiKit.CAPTION_SIZE))
	if mine.is_empty():
		list.add_child(UiKit.label("Empty. You find guns, equipment and perks after every match you finish, more when you win.", UiKit.SMALL_SIZE, UiKit.DIM))
	else:
		var locker := _card_grid(list)
		for g: Dictionary in mine:
			_gun_card(locker, g, true, int(data["credits"]))
	var by_league := {}
	for item: Dictionary in Career.shop_items():
		if not by_league.has(item["league"]):
			by_league[item["league"]] = []
		by_league[item["league"]].append(item)
	for league_id: String in by_league:
		var items: Array = by_league[league_id]
		var open := bool(items[0]["unlocked"])
		list.add_child(UiKit.mono("%s  /  %s" % [Career.league_name(league_id), "for sale" if open else "unlocks when your team reaches it"], UiKit.LIME if open else UiKit.DIM, UiKit.CAPTION_SIZE))
		var grid := _card_grid(list)
		for item: Dictionary in items:
			_shop_card(grid, item, int(data["credits"]))


func _card_grid(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	parent.add_child(grid)
	return grid


## A generated gun, for sale or in your locker: its rarity's colour, exact stats and parts.
func _gun_card(parent: Control, g: Dictionary, owned: bool, credits: int) -> void:
	var uid := str(g["uid"])
	var colour := Guns.rarity_color(g)
	var panel := UiKit.panel(UiKit.PANEL, colour.darkened(0.35), 14)
	panel.custom_minimum_size = Vector2(266, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono("Lv %d %s %s" % [int(g["level"]), Guns.rarity(str(g["rarity"]))["name"], Guns.type(str(g["type"]))["name"]], colour, UiKit.CAPTION_SIZE))
	var title := UiKit.heading(Guns.gun_name(g), UiKit.CARD_TITLE_SIZE, colour)
	title.name = "GunName"
	box.add_child(title)
	box.add_child(UiKit.label(str(Guns.maker(str(g["maker"]))["name"]), UiKit.SMALL_SIZE, UiKit.TEXT))
	for line in Guns.details(g) + [Guns.parts_text(g)]:
		var text := UiKit.label(line, UiKit.SMALL_SIZE, UiKit.DIM)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(text)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(fill)
	var button: Button
	if owned and Career.gun_equipped(uid):
		button = UiKit.outline_button("On your mech", func() -> void: pass)
		button.disabled = true
	elif owned:
		button = UiKit.outline_button("Sell for %s" % _cr(Guns.sell_price(g)), func() -> void:
			var problem := Career.sell_gun(uid)
			_notice = problem if problem != "" else "Sold the %s for %s." % [Guns.gun_name(g), _cr(Guns.sell_price(g))]
			render())
		button.name = "SellGun_" + uid
	elif credits < Guns.price(g):
		button = UiKit.outline_button("%s  /  need %s more" % [_cr(Guns.price(g)), _cr(Guns.price(g) - credits)], func() -> void: pass)
		button.disabled = true
	else:
		button = UiKit.primary_button("Buy for %s" % _cr(Guns.price(g)), func() -> void:
			var problem := Career.buy_gun(uid)
			_notice = problem if problem != "" else "Bought the %s. Fit it on the loadout page." % Guns.gun_name(g)
			render())
		button.name = "BuyGun_" + uid
	box.add_child(button)


func _shop_card(parent: Control, item: Dictionary, credits: int) -> void:
	var open := bool(item["unlocked"])
	var panel := UiKit.panel(UiKit.PANEL if open else UiKit.INNER, UiKit.LIME if item["equipped"] else UiKit.BORDER, 14)
	# Four cards a row fit the page with room for the scroll bar (UiKit.page is 1136 wide inside).
	panel.custom_minimum_size = Vector2(266, 0)
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 4)
	box.add_child(UiKit.mono(str(item["kind"]).capitalize(), UiKit.DIM, UiKit.CAPTION_SIZE))
	box.add_child(UiKit.heading(str(item["name"]), UiKit.CARD_TITLE_SIZE, UiKit.TEXT if open else UiKit.DIM))
	var about := UiKit.label(_first_sentence(str(item["description"])), UiKit.SMALL_SIZE, UiKit.DIM)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(0, 34)
	box.add_child(about)
	var button: Button
	var key := "%s_%s" % [item["kind"], item["id"]]
	if item["equipped"]:
		button = UiKit.outline_button("On your mech", func() -> void: pass)
		button.disabled = true
	elif item["owned"]:
		button = UiKit.outline_button("Sell for %s" % _cr(int(item["sell_price"])), _sell.bind(item))
		button.name = "Sell_" + key
	elif not open:
		button = UiKit.outline_button("%s  /  locked" % _cr(int(item["price"])), func() -> void: pass)
		button.disabled = true
	elif not item["usable"]:
		button = UiKit.outline_button("Not for the %s" % _mech_name(str(Career.current()["mech"])), func() -> void: pass)
		button.disabled = true
	elif credits < int(item["price"]):
		button = UiKit.outline_button("%s  /  need %s more" % [_cr(int(item["price"])), _cr(int(item["price"]) - credits)], func() -> void: pass)
		button.name = "Buy_" + key
		button.disabled = true
	else:
		button = UiKit.primary_button("Buy for %s" % _cr(int(item["price"])), _buy.bind(item))
		button.name = "Buy_" + key
	box.add_child(button)


func _buy(item: Dictionary) -> void:
	var problem := Career.buy(str(item["kind"]), str(item["id"]))
	_notice = problem if problem != "" else "Bought the %s. Fit it on the loadout page." % item["name"]
	render()


func _sell(item: Dictionary) -> void:
	var problem := Career.sell(str(item["kind"]), str(item["id"]))
	_notice = problem if problem != "" else "Sold the %s for %s." % [item["name"], _cr(int(item["sell_price"]))]
	render()


static func _first_sentence(text: String) -> String:
	var end := text.find(". ")
	return text if end < 0 else text.left(end + 1)


func _teammates_panel(parent: Control, mates: Array, wide: bool = false) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 16 if wide else 18)
	panel.name = "TeammatesPanel"
	panel.custom_minimum_size = Vector2(300, 0)
	if not wide:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var outer := UiKit.vbox(panel, 6)
	var head := UiKit.hbox(outer, 12)
	var label := UiKit.mono("Teammates", UiKit.DIM, UiKit.CAPTION_SIZE)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(label)
	if Career.has_career() and wide:
		var all := UiKit.link_button("All pilots", UiKit.LIME, func() -> void: PilotsView.open(self))
		all.name = "AllPilots"
		head.add_child(all)
		for line in CareerPilots.headlines(1):
			var news := UiKit.label(line, UiKit.SMALL_SIZE, UiKit.TEXT)
			news.name = "PilotNews"
			news.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			outer.add_child(news)
	var columns: BoxContainer = UiKit.hbox(outer, 20) if wide else outer
	for i in mates.size():
		var mate: Dictionary = mates[i]
		var box: BoxContainer = UiKit.vbox(columns, 4) if wide else outer
		if wide:
			box.custom_minimum_size = Vector2(300, 0)
		box.add_child(UiKit.label("%s  /  %s" % [mate["name"], _mech_name(str(mate["mech"]))], UiKit.BODY_SIZE))
		var about := str(mate.get("about", ""))
		if mate.has("chemistry") and Career.has_career():
			about = "%s, %s, rated %d and %s, chemistry %d" % [about, CareerPilots.style_name(str(mate["name"])).to_lower(), CareerPilots.rating(str(mate["name"])), CareerPilots.form_word(float(CareerPilots.record(str(mate["name"]))["form"])), int(mate["chemistry"])]
		if about != "":
			var about_label := UiKit.label(about, UiKit.SMALL_SIZE, UiKit.DIM)
			about_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			if wide:
				about_label.custom_minimum_size = Vector2(300, 0)
			box.add_child(about_label)
		if mate.has("chemistry") and Career.has_career():
			var said := Career.mate_line(mate)
			if said != "":
				var quote := UiKit.label("\u201c%s\u201d" % said, UiKit.SMALL_SIZE, UiKit.TEXT)
				quote.name = "MateLine_%d" % i
				quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				if wide:
					quote.custom_minimum_size = Vector2(300, 0)
				box.add_child(quote)
			if Career.has_tactics() and not Career.season_over():
				var pick := OptionButton.new()
				pick.name = "Order_%d" % i
				for order in Career.ORDERS:
					pick.add_item("Order: %s" % {"attack": "attack", "defend": "defend the start", "support": "support me", "follow": "follow me"}[order])
					pick.set_item_metadata(pick.item_count - 1, order)
					if order == Career.order_for(str(mate["name"])):
						pick.select(pick.item_count - 1)
				UiKit.style_input(pick)
				var mate_name := str(mate["name"])
				pick.item_selected.connect(func(index: int) -> void: Career.set_order(mate_name, str(pick.get_item_metadata(index))))
				box.add_child(pick)


func _play(fixture: Dictionary) -> void:
	var data := Career.current()
	var t := Career.table()
	var career := fixture.duplicate()
	career["roster"] = Career.match_roster(fixture)
	career["condition"] = (Career.current().get("condition", {}) as Dictionary).duplicate()
	career["upgrades"] = Career.mech_upgrades()
	career["weather"] = str(Career.week().get("weather", ""))
	career["team_names"] = [str(Career.my_team()["name"]), str(Career.team(str(fixture["opponent"]))["name"])]
	career["title"] = "%s, season %d, match %d" % [Career.league()["name"], int(Career.season()["number"]), int(fixture["index"]) + 1]
	LaunchConfig.mode = LaunchConfig.PRACTICE
	LaunchConfig.host = {}
	LaunchConfig.ruleset_id = str(t["ruleset"])
	LaunchConfig.team_size = 3
	LaunchConfig.bot_level = ""
	LaunchConfig.map = str(fixture["map"])
	LaunchConfig.mech_id = str(data["mech"])
	LaunchConfig.loadout = data["loadout"]
	LaunchConfig.player_name = str(data["pilot"])
	LaunchConfig.career = career
	get_tree().change_scene_to_file("res://scenes/match.tscn")


## --- Helpers ---

## The page's title, and nothing beside it (the team garage adds its league line after).
func _set_title(text: String) -> void:
	_title.text = text.to_upper()
	# Wide enough for the whole name, so what's beside it sits just after.
	_title.custom_minimum_size.x = UiKit.heading_font().get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TITLE_SIZE).x + 8.0
	_title_side.text = ""
	_subtitle.visible = true


func _stat(parent: Control, caption: String, value: String, note: String) -> void:
	var panel := UiKit.panel(UiKit.PANEL, UiKit.BORDER, 14)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := UiKit.vbox(panel, 2)
	box.add_child(UiKit.mono(caption, UiKit.DIM, UiKit.CAPTION_SIZE))
	box.add_child(UiKit.heading(value, UiKit.CARD_TITLE_SIZE))
	box.add_child(UiKit.label(note, UiKit.SMALL_SIZE, UiKit.DIM))


func _grid(parent: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	return grid


func _pair(grid: GridContainer, caption: String, value: String) -> void:
	grid.add_child(UiKit.mono(caption, UiKit.DIM, UiKit.CAPTION_SIZE))
	grid.add_child(UiKit.label(value, UiKit.BODY_SIZE))


func _loadout_lines(mech_id: String, loadout: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	lines.append("Guns: %s and %s" % [_item_name("primary", loadout["primary"]), _item_name("secondary", loadout["secondary"])])
	var melee := ""
	for mount: Dictionary in GameData.get_entry("mechs", mech_id).get("mounts", []):
		var weapon := GameData.get_entry("weapons", str(mount["weapon"]))
		if str(weapon.get("slot", "")) not in ["primary", "secondary"]:
			melee = str(weapon.get("name", mount["weapon"]))
	if melee != "":
		lines.append("Built in: %s" % melee)
	lines.append("Equipment: %s   Perk: %s" % [_item_name("equipment", loadout["equipment"]), _item_name("perk", loadout["perk"])])
	return lines


func _item_name(slot: String, id: String) -> String:
	return str(Loadout.item(slot, id).get("name", id.capitalize()))


func _mech_name(id: String) -> String:
	return str(GameData.get_entry("mechs", id).get("name", id.capitalize()))


static func _cr(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if amount < 0 else "") + digits + out + " CR"


static func _count(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]


static func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]
