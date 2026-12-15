extends Control
## The desk: the brief, the people and their letters on the left; the map on the right.
## Built entirely in code so the scene file stays trivial.

const Campaign = preload("res://scripts/game/campaign.gd")
const MapBoard = preload("res://scripts/ui/map_board.gd")

const HAZARDS := [["", "none"], ["dead_air", "dead air"], ["machinery", "moving machines"],
		["flooded", "deep water"], ["drop", "sheer drop"]]
const KINDS := ["corridor", "stair", "shaft"]
const LEVEL_NAMES := {0: "Breach level", -1: "First under", -2: "Second under"}
const PAPER := Color(0.93, 0.89, 0.80)
const INK := Color(0.16, 0.13, 0.10)
const SHORT := {"oriel": "Oriel", "tamsin": "Tamsin", "pim": "Pim", "dace": "D.", "stranger": "Keeper"}
const ROLES := {"oriel": "apprentice surveyor", "tamsin": "lamplighter", "pim": "a boy who followed",
		"dace": "deserter from the Watch", "stranger": "keeps a door below"}
const FACE := {"oriel": Color(0.35, 0.45, 0.60), "tamsin": Color(0.70, 0.50, 0.25), "pim": Color(0.45, 0.62, 0.35),
		"dace": Color(0.40, 0.38, 0.36), "stranger": Color(0.55, 0.35, 0.55)}

const INTRO_PAGES := [
	["Here Be", "You hold an old office. The Cartographer of the Commons has redrawn the same map for longer than anyone remembers, because the Commons has never changed. The gardens are lit, food appears, and the walls hold.\n\nThe map has never needed a second edition."],
	["The wall", "Last night a section of the eastern wall fell. Behind it are passages no one has ever seen, cold air, and a low sound coming up from somewhere below.\n\nThree people went through before the Watch could stop them. Their letters came back through the old message tubes, and they are on your desk this morning."],
	["How this works", "[b]Read[/b] the letters. Each traveler describes the places they found and how far apart they are, in their own way of measuring.\n\n[b]Draw[/b] the map from what they tell you.\n\n[b]Publish[/b] it. The Council sends an expedition that follows your map and packs for the distances it shows. Then you'll watch them go, and their letters will tell you where your map was wrong.\n\nPeople will walk your mistakes. Draw truly."],
]

## Tutorial steps for edition 1. Each waits until the player has done it.
const STEPS := {
	1: "Start with the letters. Click [b]Oriel Vance[/b] in the list on the left and read what she found.",
	2: "Oriel walked from the Breach to the [b]Long Gallery[/b]. Put it on the map: click an empty square to the right of the Breach.",
	3: "That circle is a place, but which one? Pick [b]Long Gallery[/b] in the dropdown under the map. You can only name places someone has written about.",
	4: "Now draw the passage between them. Click [b]the Breach[/b], then hold [b]Shift[/b] and click [b]Long Gallery[/b].",
	5: "Three people walked this passage, and they measured it three ways. Under the map, [b]Measured by[/b] shows whose figure the map uses.\n\nNobody measures exactly alike. Click [b]Reckonings[/b] above the map to see how each person's units are turned into meters.",
	6: "The Reckonings start at the Commons standards, which are right for some people and wrong for others.\n\nOriel counted [b]133 paces[/b]. D. says [b]80 meters[/b]. If D. is right, what is one of Oriel's paces worth? Change it, and every passage Oriel measured updates at once.",
	7: "That's the whole game: decide whom to trust and how each of them measures.\n\nNow draw everything else in the three letters. Stairs go down a level, so switch levels with the buttons above the map. Nobody has found water yet. With no route to the goal, travelers follow your map to its most promising edge and explore. Press [b]Publish edition[/b] when you're ready.",
	8: "When a letter says a passage is drawn too long or too short, don't just fix that passage. Ask whose measurement it was, and correct their reckoning. Their other passages were probably off too.",
}
const EDITION_NOTES := {
	3: "Pim never gives numbers. His words [b]\"not far\"[/b], [b]\"a long way\"[/b] and [b]\"forever\"[/b] are now in the Reckonings. Compare a passage Pim walked with one someone else measured to work out what he means. He is always right about what connects to what.",
	4: "The keeper of the door measures in [b]breaths of the long fan[/b]. No one in the Commons uses that unit. Has anyone described the fan, and how fast it turns?",
}

var campaign: Campaign
var board: MapBoard

var edition_label: Label
var brief_text: RichTextLabel
var people_box: HBoxContainer
var letter_list: ItemList
var letter_head: Label
var letter_view: RichTextLabel
var props: HBoxContainer
var readout: RichTextLabel
var publish_btn: Button
var reck_btn: Button
var reck_panel: PanelContainer
var reck_rows: VBoxContainer
var level_btns: Dictionary = {}
var note_panel: PanelContainer
var note_text: RichTextLabel
var note_close: Button

var _read: Dictionary = {}
var _new: Dictionary = {}
var _open := -1
var tut_step := 0
var _playback: Array = []
var _pending_results: Dictionary = {}


func _ready() -> void:
	campaign = Campaign.new()
	if not campaign.setup():
		push_error("Could not load game data")
		return
	_build()
	_refresh_all()
	_show_intro(0)


# ---------- layout ----------

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.22, 0.17, 0.13)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	margin.add_child(cols)

	# left: brief, people, letters
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 470
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	edition_label = Label.new()
	edition_label.add_theme_font_size_override("font_size", 22)
	edition_label.add_theme_color_override("font_color", PAPER)
	left.add_child(edition_label)
	brief_text = _paper_text(left, 60)
	people_box = HBoxContainer.new()
	people_box.add_theme_constant_override("separation", 6)
	left.add_child(people_box)
	letter_list = ItemList.new()
	letter_list.custom_minimum_size.y = 140
	letter_list.item_selected.connect(func(row): _show_letter(letter_list.get_item_metadata(row)))
	left.add_child(letter_list)
	letter_head = Label.new()
	letter_head.add_theme_color_override("font_color", PAPER)
	left.add_child(letter_head)
	letter_view = _paper_text(left, 0)

	# right: map
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	var top := HBoxContainer.new()
	right.add_child(top)
	var group := ButtonGroup.new()
	for lvl in [0, -1, -2]:
		var b := Button.new()
		b.text = LEVEL_NAMES[lvl]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = lvl == 0
		b.pressed.connect(func(): board.set_level(lvl))
		top.add_child(b)
		level_btns[lvl] = b
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	top.add_child(gap)
	reck_btn = Button.new()
	reck_btn.text = "Reckonings"
	reck_btn.toggle_mode = true
	reck_btn.toggled.connect(_on_reckonings)
	top.add_child(reck_btn)
	var help := Label.new()
	help.text = "   click: place or select   shift-click: connect   drag: move   right-drag: pan   del: remove"
	help.add_theme_color_override("font_color", Color(PAPER, 0.7))
	help.add_theme_font_size_override("font_size", 12)
	top.add_child(help)

	board = MapBoard.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.map_changed.connect(_on_map_changed)
	board.selection_changed.connect(_on_selection)
	board.passage_created.connect(_on_passage_created)
	board.animation_finished.connect(_play_next)
	right.add_child(board)

	_build_reckonings()
	_build_note()

	props = HBoxContainer.new()
	props.custom_minimum_size.y = 36
	props.clip_contents = true
	props.add_theme_constant_override("separation", 10)
	right.add_child(props)
	var bottom := HBoxContainer.new()
	right.add_child(bottom)
	readout = RichTextLabel.new()
	readout.bbcode_enabled = true
	readout.fit_content = true
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.add_theme_color_override("default_color", PAPER)
	bottom.add_child(readout)
	publish_btn = Button.new()
	publish_btn.text = "Publish edition"
	publish_btn.custom_minimum_size = Vector2(180, 44)
	publish_btn.pressed.connect(_on_publish)
	bottom.add_child(publish_btn)


func _paper_style(color: Color = PAPER) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_content_margin_all(12)
	return sb


func _paper_text(parent: Control, min_h: int) -> RichTextLabel:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _paper_style())
	parent.add_child(panel)
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.custom_minimum_size.y = min_h
	t.add_theme_color_override("default_color", INK)
	panel.add_child(t)
	if min_h == 0:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		t.fit_content = true
	return t


func _build_reckonings() -> void:
	reck_panel = PanelContainer.new()
	var sb := _paper_style(Color(0.97, 0.94, 0.86))
	sb.shadow_size = 6
	sb.shadow_color = Color(0, 0, 0, 0.3)
	reck_panel.add_theme_stylebox_override("panel", sb)
	reck_panel.position = Vector2(16, 16)
	reck_panel.custom_minimum_size.x = 470
	reck_panel.visible = false
	board.add_child(reck_panel)
	reck_rows = VBoxContainer.new()
	reck_rows.add_theme_constant_override("separation", 6)
	reck_panel.add_child(reck_rows)


func _build_note() -> void:
	note_panel = PanelContainer.new()
	var sb := _paper_style(Color(0.98, 0.95, 0.70))
	sb.shadow_size = 4
	sb.shadow_color = Color(0, 0, 0, 0.25)
	note_panel.add_theme_stylebox_override("panel", sb)
	note_panel.custom_minimum_size.x = 400
	note_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	note_panel.position = Vector2(-420, 16)
	note_panel.visible = false
	board.add_child(note_panel)
	var col := VBoxContainer.new()
	note_panel.add_child(col)
	note_text = RichTextLabel.new()
	note_text.bbcode_enabled = true
	note_text.fit_content = true
	note_text.add_theme_color_override("default_color", Color(0.20, 0.16, 0.10))
	col.add_child(note_text)
	note_close = Button.new()
	note_close.text = "Got it"
	note_close.size_flags_horizontal = Control.SIZE_SHRINK_END
	note_close.pressed.connect(func(): note_panel.visible = false)
	col.add_child(note_close)


# ---------- refresh ----------

func _refresh_all() -> void:
	var ed := campaign.current_edition()
	if campaign.finished:
		edition_label.text = "The last edition is published"
		brief_text.text = "Every letter is in. The map shows the Undercroft as it truly is. Passages you drew are green, with your length beside the true one."
	else:
		edition_label.text = ed["name"]
		var exp := campaign.current_expedition()
		brief_text.text = "[b]Goal:[/b] %s     [b]Stores:[/b] %d m of travel\n\n%s" % [ed.get("goal_text", ""),
				int(exp.get("stores", 450)), ed.get("brief", "")]
	_refresh_letters()
	_refresh_people()
	_refresh_names()
	_refresh_reckonings()
	_on_map_changed()
	_on_selection(board.sel_kind, board.sel_key)


func _refresh_letters() -> void:
	letter_list.clear()
	var order: Array = range(campaign.letters.size())
	order.sort_custom(func(a, b):
		var ea: int = campaign.letters[a]["edition"]
		var eb: int = campaign.letters[b]["edition"]
		return ea > eb if ea != eb else a < b)
	for i in order:
		var l: Dictionary = campaign.letters[i]
		var tag := "Prologue" if l["edition"] == 0 else ("Edition %d" % l["edition"])
		if l["status"] == "finale":
			tag = "Last"
		var label := "%s   %s" % [tag, l["sender"]]
		if _new.has(i):
			label = "NEW   " + label
		elif not _read.has(i):
			label += "   (unread)"
		letter_list.add_item(label)
		letter_list.set_item_metadata(letter_list.item_count - 1, i)
		if i == _open:
			letter_list.select(letter_list.item_count - 1)


func _refresh_people() -> void:
	for c in people_box.get_children():
		c.queue_free()
	for who in campaign.correspondents_heard():
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _paper_style(Color(PAPER, 0.92)))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.tooltip_text = "%s, %s" % [campaign.DISPLAY_NAMES[who], ROLES[who]]
		var row := HBoxContainer.new()
		card.add_child(row)
		var face := ColorRect.new()
		face.color = FACE[who]
		face.custom_minimum_size = Vector2(6, 34)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(face)
		var txt := Label.new()
		var seen: Dictionary = campaign.last_seen.get(who, {})
		var where := campaign.display_name(seen.get("at", "breach"))
		var state := ""
		match seen.get("status", ""):
			"injured":
				state = "hurt, "
			"refused":
				state = "home, "
			"turned_back", "reached_goal", "explored", "stuck":
				state = "back from "
			_:
				state = "at "
		txt.text = "%s\n%s%s" % [SHORT[who], state, where]
		txt.add_theme_color_override("font_color", INK)
		txt.add_theme_font_size_override("font_size", 11)
		txt.clip_text = true
		txt.custom_minimum_size.x = 60
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(txt)
		card.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed:
				_open_latest_from(who))
		people_box.add_child(card)


func _open_latest_from(who: String) -> void:
	for i in range(campaign.letters.size() - 1, -1, -1):
		if campaign.letters[i]["who"] == who:
			_show_letter(i)
			return


func _refresh_names() -> void:
	var n := {}
	for k in board.chambers:
		n[k] = campaign.display_name(k) if not k.begins_with("?") else "?"
	board.names = n
	board.source_names = SHORT
	board.queue_redraw()


func _refresh_reckonings() -> void:
	for c in reck_rows.get_children():
		c.queue_free()
	var head := RichTextLabel.new()
	head.bbcode_enabled = true
	head.fit_content = true
	head.add_theme_color_override("default_color", INK)
	head.text = "[b]Reckonings[/b]: how you turn each person's measurements into meters. [i]Commons standards: a pace is 0.75 m, a lamplighter's wick about 100 m of walking.[/i]"
	reck_rows.add_child(head)
	for who in campaign.correspondents_heard():
		for row_def in campaign.LEDGER_LABELS.get(who, []):
			var row := HBoxContainer.new()
			var l := Label.new()
			l.text = row_def[1]
			l.add_theme_color_override("font_color", INK)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var spin := SpinBox.new()
			spin.min_value = row_def[3]
			spin.max_value = row_def[4]
			spin.step = row_def[5]
			spin.suffix = row_def[2]
			spin.value = campaign.ledger[who][row_def[0]]
			spin.custom_minimum_size.x = 110
			var key: String = row_def[0]
			spin.value_changed.connect(func(v):
				campaign.ledger[who][key] = v
				_apply_ledger()
				if who == "oriel":
					_tut_check("oriel_changed"))
			row.add_child(spin)
			reck_rows.add_child(row)


## Recomputes every passage that uses someone's measurement.
func _apply_ledger() -> void:
	for p in board.passages:
		if p.get("source", "") == "":
			continue
		for cl in campaign.claims_for(p["a"], p["b"]):
			if cl["who"] == p["source"]:
				p["length"] = snappedf(campaign.claim_meters(cl), 1.0)
	board.queue_redraw()
	_on_map_changed()
	if board.sel_kind == "passage":
		_on_selection("passage", board.sel_key)


func _on_reckonings(on: bool) -> void:
	reck_panel.visible = on
	if on:
		_refresh_reckonings()
		_tut_check("reckonings_opened")


# ---------- letters ----------

func _show_letter(i: int) -> void:
	if _open != -1 and _open != i:
		_new.erase(_open)   # NEW stays on the letter you're reading until you move on
	_open = i
	_read[i] = true
	var l: Dictionary = campaign.letters[i]
	var tag := "Prologue" if l["edition"] == 0 else ("Edition %d" % l["edition"])
	letter_head.text = ("NEW   " if _new.has(i) else "") + "%s   from %s" % [tag, l["sender"]]
	letter_view.text = l["text"]
	letter_view.scroll_to_line(0)
	_refresh_letters()
	_tut_check("letter_read")


# ---------- map ----------

func _on_passage_created(i: int) -> void:
	var p: Dictionary = board.passages[i]
	var cls := campaign.claims_for(p["a"], p["b"])
	if cls.is_empty():
		return
	var pick: Dictionary = cls[0]
	p["source"] = pick["who"]
	p["kind"] = pick["kind"]
	p["length"] = snappedf(campaign.claim_meters(pick), 1.0)


func _on_map_changed() -> void:
	_refresh_names()
	_tut_check("map")
	if campaign.finished:
		var s := campaign.score(campaign.last_map)
		readout.text = ("You drew [b]%d[/b] of %d passages truly, with [b]%d[/b] that do not exist. Your lengths were off by %d percent on average. "
				+ "Expeditions that reached their goal: %d. Came home hurt: %d.") % [s["right"], s["total"], s["phantom"],
				int(s["mean_error"] * 100), s["reached"], s["hurt"]]
		return
	var pv := campaign.preview(board.get_player_map())
	if pv.is_empty():
		readout.text = ""
		return
	var goal_name: String = campaign.current_edition().get("goal_text", "reach the goal")
	var txt := "The Council can spare stores for [b]%d m[/b]. " % int(pv["stores"])
	if pv["route"].is_empty():
		txt += "Your map shows no way to [b]%s[/b] yet. Travelers will take all the stores, follow your map to its most promising edge, and explore from there." % goal_name
	else:
		txt += "On your map, the way to [b]%s[/b] is %d m. Travelers would pack for %d m." % [goal_name, int(pv["cost"]), int(pv["pack"])]
		if pv["pack"] > pv["stores"]:
			txt += " [color=#e8a080]The Council will refuse this.[/color]"
	readout.text = txt
	board.highlight_route = pv["route"]
	board.queue_redraw()


# ---------- publishing and playback ----------

func _on_publish() -> void:
	if campaign.finished or board.is_animating():
		return
	var before := campaign.letters.size()
	var out_before := campaign.outcomes.size()
	var ed_name: String = campaign.current_edition()["name"]
	campaign.publish(board.get_player_map())
	for i in range(before, campaign.letters.size()):
		_new[i] = true
	var outs := campaign.outcomes.slice(out_before)
	_pending_results = {"name": ed_name, "outs": outs, "n": campaign.letters.size() - before, "first": before}
	publish_btn.disabled = true
	props.visible = false
	reck_btn.button_pressed = false
	note_panel.visible = false
	board.highlight_route = []
	_playback = outs.filter(func(o): return o["start"] == "breach")
	_play_next()


func _play_next() -> void:
	if _playback.is_empty():
		_after_playback()
		return
	var o: Dictionary = _playback.pop_front()
	var who: String = campaign.DISPLAY_NAMES.get(o["who"], o["who"])
	var title := ("%s sets out alone" % who) if o["forced"] else ("The expedition with %s sets out" % who)
	board.play(title, _steps_for(o))


## Builds playback steps from what happened. Places not on the player's map appear as "?".
func _steps_for(o: Dictionary) -> Array:
	var steps: Array = []
	var cur: String = o["start"]
	var last_pos := board.cell_center(board.chambers.get(cur, {"pos": Vector2i(0, 0)})["pos"])
	var last_level: int = campaign.world.chambers[cur]["level"]
	steps.append({"pos": last_pos, "level": last_level, "caption": "Leaving " + campaign.display_name(cur), "mark": ""})
	var unknown_n := 0
	for f in o["facts"]:
		match f["t"]:
			"walked":
				var to: String = f["b"]
				var lvl: int = campaign.world.chambers[to]["level"]
				var pos: Vector2
				var mark := ""
				var cap := campaign.display_name(to) if campaign.names_heard.has(to) else "somewhere new"
				if board.chambers.has(to):
					pos = board.cell_center(board.chambers[to]["pos"])
					lvl = board.chambers[to]["level"]
				else:
					unknown_n += 1
					pos = last_pos + Vector2(board.CELL * 1.2, board.CELL * 0.4 * (1 if unknown_n % 2 else -1))
					mark = "unknown"
					cap = "Off the edge of your map: " + cap
				steps.append({"pos": pos, "level": lvl, "caption": cap, "mark": mark})
				last_pos = pos
				last_level = lvl
				cur = to
			"hazard":
				var hz: String = {"dead_air": "dead air", "machinery": "moving machines", "flooded": "deep water", "drop": "a sheer drop"}.get(f["kind"], f["kind"])
				var cap2 := ("Passing the %s carefully, as your map warned." % hz) if f["prepared"] else ("Danger! %s, and your map didn't warn them." % hz.capitalize())
				steps.append({"pos": last_pos, "level": last_level, "caption": cap2, "mark": "" if f["prepared"] else "danger"})
			"no_passage":
				steps.append({"pos": last_pos, "level": last_level, "caption": "Your map shows a way on from here. There isn't one.", "mark": "blocked"})
			"turned_back":
				steps.append({"pos": last_pos, "level": last_level, "caption": "Stores running low. They turn for home.", "mark": "blocked"})
			"reached_goal":
				steps.append({"pos": last_pos, "level": last_level, "caption": "They made it!", "mark": "goal"})
			"refused":
				steps.append({"pos": last_pos, "level": last_level, "caption": "The Council refused to send them. Your map made the way too long for the stores.", "mark": "blocked"})
			"dead_end":
				steps.append({"pos": last_pos, "level": last_level, "caption": "No way on. They come home.", "mark": "blocked"})
	return steps


func _after_playback() -> void:
	board.set_level(0)
	level_btns[0].button_pressed = true
	if campaign.finished:
		board.reveal_world = campaign.world
		publish_btn.text = "Complete"
	else:
		publish_btn.disabled = false
		props.visible = true
	var r := _pending_results
	_refresh_all()
	_show_results(r["name"], r["outs"], r["n"], r["first"])


# ---------- property panel ----------

func _on_selection(kind: String, key) -> void:
	if props == null:
		return
	for c in props.get_children():
		c.queue_free()
	if kind == "chamber":
		_chamber_props(key)
	elif kind == "passage":
		_passage_props(key)
	else:
		_hint("Select a chamber or passage to edit it.")


func _hint(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(PAPER, 0.7))
	props.add_child(l)


func _chamber_props(key: String) -> void:
	var c: Dictionary = board.chambers[key]
	if key == "breach":
		_hint("The Breach. Everything starts here.")
		return
	var pick := _compact(OptionButton.new(), 220)
	pick.add_item("? unknown place")
	pick.set_item_metadata(0, "")
	var used := {}
	for k in board.chambers:
		used[k] = true
	for kc in campaign.known_chambers():
		if kc["id"] == "breach" or (used.has(kc["id"]) and kc["id"] != key):
			continue
		pick.add_item(kc["name"])
		pick.set_item_metadata(pick.item_count - 1, kc["id"])
		if kc["id"] == key:
			pick.select(pick.item_count - 1)
	pick.item_selected.connect(func(i):
		var new_key := board.rename(key, pick.get_item_metadata(i))
		_reclaim_passages(new_key)
		_on_selection("chamber", new_key))
	props.add_child(pick)
	var water := CheckBox.new()
	water.text = "Water"
	water.button_pressed = c["water"]
	water.add_theme_color_override("font_color", PAPER)
	water.toggled.connect(func(on): board.set_chamber_prop(board.sel_key, "water", on))
	props.add_child(water)
	props.add_child(_hazard_picker(c["hazard"], func(h): board.set_chamber_prop(board.sel_key, "hazard", h)))


## After naming a chamber, passages drawn to it may now have measurements in the letters.
func _reclaim_passages(key: String) -> void:
	for i in board.passages.size():
		var p: Dictionary = board.passages[i]
		if (p["a"] == key or p["b"] == key) and p.get("source", "") == "":
			_on_passage_created(i)
	board.queue_redraw()
	_on_map_changed()


func _passage_props(i: int) -> void:
	var p: Dictionary = board.passages[i]
	var nm := Label.new()
	nm.text = "%s to %s" % [board.names.get(p["a"], "?"), board.names.get(p["b"], "?")]
	nm.add_theme_color_override("font_color", PAPER)
	nm.clip_text = true
	nm.custom_minimum_size.x = 150
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	props.add_child(nm)
	var kind := _compact(OptionButton.new(), 100)
	for k in KINDS:
		kind.add_item(k)
	kind.select(KINDS.find(p["kind"]))
	kind.item_selected.connect(func(j):
		board.set_passage_prop(i, "kind", KINDS[j])
		_apply_ledger())
	props.add_child(kind)

	_label("Measured by")
	var src := _compact(OptionButton.new(), 200)
	var cls := campaign.claims_for(p["a"], p["b"])
	for cl in cls:
		src.add_item(cl["text"])
		src.set_item_metadata(src.item_count - 1, cl["who"])
		if cl["who"] == p.get("source", ""):
			src.select(src.item_count - 1)
	src.add_item("my own figure")
	src.set_item_metadata(src.item_count - 1, "")
	if p.get("source", "") == "":
		src.select(src.item_count - 1)
	src.item_selected.connect(func(j):
		board.set_passage_prop(i, "source", src.get_item_metadata(j))
		_apply_ledger()
		_tut_check("map"))
	props.add_child(src)

	var len_box := SpinBox.new()
	len_box.min_value = 0
	len_box.max_value = 2000
	len_box.suffix = "m"
	len_box.custom_minimum_size.x = 90
	len_box.value = p["length"]
	len_box.editable = p.get("source", "") == ""
	len_box.tooltip_text = "Set by the Reckonings while a measurement is chosen. Choose \"my own figure\" to type a length."
	len_box.value_changed.connect(func(v): board.set_passage_prop(i, "length", v))
	props.add_child(len_box)
	props.add_child(_hazard_picker(p["hazard"], func(h): board.set_passage_prop(i, "hazard", h)))
	var del := Button.new()
	del.text = "Remove"
	del.pressed.connect(board.delete_selection)
	props.add_child(del)


func _hazard_picker(current: String, on_pick: Callable) -> OptionButton:
	var o := _compact(OptionButton.new(), 170)
	for j in HAZARDS.size():
		o.add_item("Hazard: " + HAZARDS[j][1])
		if HAZARDS[j][0] == current:
			o.select(j)
	o.item_selected.connect(func(j): on_pick.call(HAZARDS[j][0]))
	return o


func _compact(o: OptionButton, w: int) -> OptionButton:
	o.fit_to_longest_item = false
	o.clip_text = true
	o.custom_minimum_size.x = w
	return o


func _label(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", PAPER)
	props.add_child(l)


# ---------- overlays ----------

func _overlay(title: String, body: String, button: String, on_done: Callable) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	var sb := _paper_style()
	sb.set_content_margin_all(36)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(660, 0)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)
	var h := Label.new()
	h.text = title
	h.add_theme_font_size_override("font_size", 30)
	h.add_theme_color_override("font_color", INK)
	col.add_child(h)
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.fit_content = true
	t.text = body
	t.add_theme_font_size_override("normal_font_size", 18)
	t.add_theme_font_size_override("bold_font_size", 18)
	t.add_theme_color_override("default_color", INK)
	col.add_child(t)
	var b := Button.new()
	b.text = button
	b.custom_minimum_size = Vector2(200, 44)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.pressed.connect(func():
		dim.queue_free()
		on_done.call())
	col.add_child(b)


func _show_intro(page: int) -> void:
	if page >= INTRO_PAGES.size():
		tut_step = 1
		_note(STEPS[1], false)
		return
	var last := page == INTRO_PAGES.size() - 1
	_overlay(INTRO_PAGES[page][0], INTRO_PAGES[page][1], "To the desk" if last else "Continue",
			_show_intro.bind(page + 1))


const OUTCOME_WORDS := {
	"reached_goal": "reached the goal",
	"turned_back": "turned back when their stores ran low",
	"injured": "met a danger your map didn't show, and came home hurt",
	"refused": "never left. The Council refused, because your map made the way longer than the stores allow",
	"explored": "explored past the edge of your map and came home",
	"stuck": "found no way on and came home",
}


func _show_results(ed_name: String, outs: Array, n_letters: int, first_letter: int) -> void:
	var lines: Array = []
	for o in outs:
		var who: String = campaign.DISPLAY_NAMES.get(o["who"], o["who"])
		if o["forced"]:
			lines.append("Word came from [b]%s[/b] as well." % who)
		else:
			lines.append("The expedition with [b]%s[/b] %s." % [who, OUTCOME_WORDS.get(o["status"], o["status"])])
	var body := "Some days later the tubes began to rattle.\n\n%s\n\n[b]%d new letter%s[/b] on your desk, marked NEW." % [
			"\n".join(lines), n_letters, "" if n_letters == 1 else "s"]
	_overlay(ed_name + " is published", body, "Read the letters", func():
		if first_letter < campaign.letters.size():
			_show_letter(first_letter)
		_edition_note())


func _edition_note() -> void:
	if tut_step == 7:
		tut_step = 8
		_note(STEPS[8], true)
	elif EDITION_NOTES.has(campaign.index) and not campaign.finished:
		_note(EDITION_NOTES[campaign.index], true)


# ---------- how-to-play notes ----------

func _note(text: String, closable: bool) -> void:
	note_text.text = "[b]How to play[/b]\n\n" + text
	note_close.visible = closable
	note_panel.visible = true


func _tut_check(_event: String = "") -> void:
	if tut_step <= 0 or tut_step >= 7 or board == null:
		return
	var before := tut_step
	match tut_step:
		1:
			if not _read.is_empty():
				tut_step = 2
		2:
			if board.chambers.size() > 1:
				tut_step = 3
		3:
			if board.chambers.has("long_gallery"):
				tut_step = 4
		4:
			if _tut_passage() != null:
				tut_step = 5
		5:
			if _event == "reckonings_opened":
				tut_step = 6
		6:
			if _event == "oriel_changed":
				tut_step = 7
	if tut_step != before:
		_note(STEPS[tut_step], false)
		_tut_check()


func _tut_passage():
	for p in board.passages:
		if (p["a"] == "breach" and p["b"] == "long_gallery") or (p["a"] == "long_gallery" and p["b"] == "breach"):
			return p
	return null
