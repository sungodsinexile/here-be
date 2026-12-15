extends Control
## The desk: Council brief and letters on the left, the map on the right, publish at the bottom.
## Built entirely in code so the scene file stays trivial.

const Campaign = preload("res://scripts/game/campaign.gd")
const MapBoard = preload("res://scripts/ui/map_board.gd")

const HAZARDS := [["", "none"], ["dead_air", "dead air"], ["machinery", "moving machines"],
		["flooded", "deep water"], ["drop", "sheer drop"]]
const KINDS := ["corridor", "stair", "shaft"]
const LEVEL_NAMES := {0: "Breach level", -1: "First under", -2: "Second under"}

var campaign: Campaign
var board: MapBoard

var edition_label: Label
var brief_text: RichTextLabel
var reference_text: RichTextLabel
var letter_list: ItemList
var letter_view: RichTextLabel
var props: HBoxContainer
var readout: RichTextLabel
var publish_btn: Button
var level_btns: Dictionary = {}
var _read: Dictionary = {}      # letter index -> true once opened


func _ready() -> void:
	campaign = Campaign.new()
	if not campaign.setup():
		push_error("Could not load game data")
		return
	_build()
	_refresh_all()
	if letter_list.item_count > 0:
		letter_list.select(0)
		_show_letter(0)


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

	# left column: brief and letters
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 460
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)

	edition_label = Label.new()
	edition_label.add_theme_font_size_override("font_size", 22)
	edition_label.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80))
	left.add_child(edition_label)

	brief_text = _paper_text(left, 110)
	var ref_btn := Button.new()
	ref_btn.text = "Reckonings of the Commons"
	ref_btn.toggle_mode = true
	left.add_child(ref_btn)
	reference_text = _paper_text(left, 100)
	reference_text.get_parent().visible = false
	ref_btn.toggled.connect(func(on): reference_text.get_parent().visible = on)
	var lines: Array = campaign.reference_card.get("lines", [])
	reference_text.text = "\n".join(lines)

	var lt := Label.new()
	lt.text = "Letters"
	lt.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80))
	left.add_child(lt)
	letter_list = ItemList.new()
	letter_list.custom_minimum_size.y = 170
	letter_list.item_selected.connect(_show_letter)
	left.add_child(letter_list)
	letter_view = _paper_text(left, 0)
	letter_view.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# right column: map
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
		b.pressed.connect(_on_level.bind(lvl))
		top.add_child(b)
		level_btns[lvl] = b
	var help := Label.new()
	help.text = "  click: place or select   shift-click: connect   drag: move   right-drag: pan   del: remove"
	help.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80, 0.7))
	help.add_theme_font_size_override("font_size", 12)
	top.add_child(help)

	board = MapBoard.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.map_changed.connect(_on_map_changed)
	board.selection_changed.connect(_on_selection)
	right.add_child(board)

	props = HBoxContainer.new()
	props.custom_minimum_size.y = 36
	props.add_theme_constant_override("separation", 10)
	right.add_child(props)

	var bottom := HBoxContainer.new()
	right.add_child(bottom)
	readout = RichTextLabel.new()
	readout.bbcode_enabled = true
	readout.fit_content = true
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.add_theme_color_override("default_color", Color(0.93, 0.89, 0.80))
	bottom.add_child(readout)
	publish_btn = Button.new()
	publish_btn.text = "Publish edition"
	publish_btn.custom_minimum_size = Vector2(180, 44)
	publish_btn.pressed.connect(_on_publish)
	bottom.add_child(publish_btn)


func _paper_text(parent: Control, min_h: int) -> RichTextLabel:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.93, 0.89, 0.80)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(panel)
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.custom_minimum_size.y = min_h
	t.add_theme_color_override("default_color", Color(0.16, 0.13, 0.10))
	panel.add_child(t)
	if min_h == 0:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		t.fit_content = true
	return t


# ---------- refresh ----------

func _refresh_all() -> void:
	var ed := campaign.current_edition()
	if campaign.finished:
		edition_label.text = "The last edition is published"
		brief_text.text = "Every letter is in. The map below shows the Undercroft as it truly is, with the passages you drew in green."
	else:
		edition_label.text = ed["name"]
		brief_text.text = ed.get("brief", "")
	_refresh_letters()
	_refresh_names()
	_on_map_changed()
	_on_selection(board.sel_kind, board.sel_key)


func _refresh_letters() -> void:
	letter_list.clear()
	for i in campaign.letters.size():
		var l: Dictionary = campaign.letters[i]
		var tag := "Prologue" if l["edition"] == 0 else ("Edition %d" % l["edition"])
		if l["status"] == "finale":
			tag = "Last"
		var label := "%s   %s" % [tag, l["sender"]]
		if not _read.has(i):
			label += "   (unread)"
		letter_list.add_item(label)


func _refresh_names() -> void:
	var n := {}
	for k in board.chambers:
		n[k] = campaign.display_name(k) if not k.begins_with("?") else "?"
	board.names = n
	board.queue_redraw()


func _show_letter(i: int) -> void:
	var l: Dictionary = campaign.letters[i]
	letter_view.text = l["text"]
	if not _read.has(i):
		_read[i] = true
		letter_list.set_item_text(i, letter_list.get_item_text(i).replace("   (unread)", ""))


func _on_level(lvl: int) -> void:
	board.set_level(lvl)


func _on_map_changed() -> void:
	_refresh_names()
	if campaign.finished:
		var s := campaign.score(campaign.last_map)
		readout.text = ("You drew [b]%d[/b] of %d passages truly, with [b]%d[/b] that do not exist. Your lengths were off by %d percent on average. "
				+ "Expeditions that reached their goal: %d. Came home hurt: %d.") % [s["right"], s["total"], s["phantom"],
				int(s["mean_error"] * 100), s["reached"], s["hurt"]]
		return
	var exp := campaign.current_expedition()
	var pv := campaign.preview(board.get_player_map())
	if pv.is_empty():
		readout.text = ""
		return
	var goal: Dictionary = exp.get("goal", {})
	var goal_name := "water" if goal.get("type") == "water" else campaign.display_name(goal.get("target", ""))
	var txt := "The Council can spare stores for [b]%d m[/b]. " % int(pv["stores"])
	if pv["route"].is_empty():
		txt += "Your map shows no route to [b]%s[/b]. Travelers will follow it to its most promising edge and explore from there." % goal_name
	else:
		txt += "Your map makes the way to [b]%s[/b] %d m. Travelers would pack for %d m." % [goal_name, int(pv["cost"]), int(pv["pack"])]
		if pv["pack"] > pv["stores"]:
			txt += " [color=#e8a080]The Council will refuse this.[/color]"
	readout.text = txt
	board.highlight_route = pv["route"]
	board.queue_redraw()


func _on_publish() -> void:
	if campaign.finished:
		return
	var before := campaign.letters.size()
	campaign.publish(board.get_player_map())
	if campaign.finished:
		board.reveal_world = campaign.world
		board.highlight_route = []
		publish_btn.disabled = true
		publish_btn.text = "Complete"
		props.visible = false
	_refresh_all()
	if campaign.letters.size() > before:
		letter_list.select(before)
		_show_letter(before)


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
	l.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80, 0.7))
	props.add_child(l)


func _chamber_props(key: String) -> void:
	var c: Dictionary = board.chambers[key]
	if key == "breach":
		_hint("The Breach. Everything starts here.")
		return
	var pick := OptionButton.new()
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
		_on_selection("chamber", new_key))
	props.add_child(pick)

	var water := CheckBox.new()
	water.text = "Water"
	water.button_pressed = c["water"]
	water.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80))
	water.toggled.connect(func(on): board.set_chamber_prop(board.sel_key, "water", on))
	props.add_child(water)

	props.add_child(_hazard_picker(c["hazard"], func(h): board.set_chamber_prop(board.sel_key, "hazard", h)))

	_label("Ways out")
	var exits := SpinBox.new()
	exits.min_value = 0
	exits.max_value = 9
	exits.value = c["exits"]
	exits.value_changed.connect(func(v): board.set_chamber_prop(board.sel_key, "exits", int(v)))
	props.add_child(exits)


func _passage_props(i: int) -> void:
	var p: Dictionary = board.passages[i]
	_label("%s to %s" % [board.names.get(p["a"], "?"), board.names.get(p["b"], "?")])
	var kind := OptionButton.new()
	for k in KINDS:
		kind.add_item(k)
	kind.select(KINDS.find(p["kind"]))
	kind.item_selected.connect(func(j): board.set_passage_prop(i, "kind", KINDS[j]))
	props.add_child(kind)
	_label("Length (m)")
	var len_box := SpinBox.new()
	len_box.min_value = 0
	len_box.max_value = 2000
	len_box.step = 1
	len_box.value = p["length"]
	len_box.value_changed.connect(func(v): board.set_passage_prop(i, "length", v))
	props.add_child(len_box)
	props.add_child(_hazard_picker(p["hazard"], func(h): board.set_passage_prop(i, "hazard", h)))
	var del := Button.new()
	del.text = "Remove"
	del.pressed.connect(board.delete_selection)
	props.add_child(del)


func _hazard_picker(current: String, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	for j in HAZARDS.size():
		o.add_item("Hazard: " + HAZARDS[j][1])
		if HAZARDS[j][0] == current:
			o.select(j)
	o.item_selected.connect(func(j): on_pick.call(HAZARDS[j][0]))
	return o


func _label(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80))
	props.add_child(l)
