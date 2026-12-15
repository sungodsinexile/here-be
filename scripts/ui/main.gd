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
var _new: Dictionary = {}       # letter index -> true while still marked new
var clerk_panel: PanelContainer
var clerk_text: RichTextLabel
var tut_step := 0               # 0 means the tutorial is over

const INTRO_PAGES := [
	["Here Be", "You hold an old office. The Cartographer of the Commons has redrawn the same map for longer than anyone remembers, because the Commons has never changed. The gardens are lit, food appears, and the walls hold.\n\nThe map has never needed a second edition."],
	["The wall", "Last night a section of the eastern wall fell. Behind it are passages no one has ever seen, cold air, and a low sound coming up from somewhere below.\n\nThree people went through before the Watch could stop them. Their letters came back through the old message tubes, and they are on your desk this morning."],
	["Your work", "The Council will send expeditions wherever your map says to go, and pack for the distances it shows.\n\nThe travelers will write back. Some count carefully, some don't count at all, and one of them is hiding something.\n\nDraw truly. People will walk your mistakes."],
]

const CLERK := {
	1: "Start with the letters. Click [b]Oriel Vance[/b] in the list and read what she found.",
	2: "Oriel walked from the Breach to the [b]Long Gallery[/b]. Put it on the map. Click an empty square to the right of the Breach.",
	3: "That circle is a place, but which one? Choose [b]Long Gallery[/b] in the dropdown below the map.",
	4: "Now the passage between them. Click [b]the Breach[/b], then hold [b]Shift[/b] and click [b]Long Gallery[/b].",
	5: "How long is it? Oriel counted [b]133 paces[/b]. Tamsin burned [b]three quarters of a wick[/b]. D. says [b]80 meters[/b]. Open [b]Reckonings of the Commons[/b] to see how each unit converts.\n\nThey can't all be right. Type the length you believe, in meters, below the map.",
	6: "Good. Now read Tamsin's and D.'s letters and draw everything they describe. Stairs lead to the level below, so use the level buttons above the map.\n\nNobody has found water yet. If your map has no route to the goal, travelers follow it to its most promising edge and explore from there. Publish when you're ready.",
	7: "Letters came back. Read them. What they found goes on the map, and where your map was wrong, they will tell you.",
}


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
	letter_list.item_selected.connect(func(row): _show_letter(letter_list.get_item_metadata(row)))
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

	clerk_panel = PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.98, 0.95, 0.70)
	csb.set_content_margin_all(12)
	csb.shadow_size = 4
	csb.shadow_color = Color(0, 0, 0, 0.25)
	clerk_panel.add_theme_stylebox_override("panel", csb)
	clerk_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clerk_panel.custom_minimum_size.x = 380
	clerk_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	clerk_panel.position = Vector2(-400, 16)
	board.add_child(clerk_panel)
	clerk_text = RichTextLabel.new()
	clerk_text.bbcode_enabled = true
	clerk_text.fit_content = true
	clerk_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clerk_text.add_theme_color_override("default_color", Color(0.20, 0.16, 0.10))
	clerk_panel.add_child(clerk_text)
	clerk_panel.visible = false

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
		var exp := campaign.current_expedition()
		var goal: Dictionary = exp.get("goal", {})
		var goal_txt: String = ed.get("goal_text", "")
		brief_text.text = "[b]Goal:[/b] %s\n[b]Stores:[/b] %d m of travel\n\n%s" % [goal_txt,
				int(exp.get("stores", 450)), ed.get("brief", "")]
	_refresh_letters()
	_refresh_names()
	_on_map_changed()
	_on_selection(board.sel_kind, board.sel_key)


func _refresh_letters() -> void:
	letter_list.clear()
	# newest edition first; within an edition, in the order they arrived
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


func _refresh_names() -> void:
	var n := {}
	for k in board.chambers:
		n[k] = campaign.display_name(k) if not k.begins_with("?") else "?"
	board.names = n
	board.queue_redraw()


func _show_letter(i: int) -> void:
	var l: Dictionary = campaign.letters[i]
	letter_view.text = l["text"]
	letter_view.scroll_to_line(0)
	_read[i] = true
	_new.erase(i)
	for row in letter_list.item_count:
		if letter_list.get_item_metadata(row) == i:
			var tx := letter_list.get_item_text(row).replace("   (unread)", "").replace("NEW   ", "")
			letter_list.set_item_text(row, tx)
			letter_list.select(row)
	_tut_check()


func _on_level(lvl: int) -> void:
	board.set_level(lvl)


func _on_map_changed() -> void:
	_refresh_names()
	_tut_check()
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


func _on_publish() -> void:
	if campaign.finished:
		return
	var before := campaign.letters.size()
	var out_before := campaign.outcomes.size()
	var ed_name: String = campaign.current_edition()["name"]
	campaign.publish(board.get_player_map())
	for i in range(before, campaign.letters.size()):
		_new[i] = true
	_show_results(ed_name, campaign.outcomes.slice(out_before), campaign.letters.size() - before)
	if tut_step == 7:
		tut_step = 0
	elif tut_step > 0:
		tut_step = 7
	_tut_show()
	if campaign.finished:
		board.reveal_world = campaign.world
		board.highlight_route = []
		publish_btn.disabled = true
		publish_btn.text = "Complete"
		props.visible = false
	_refresh_all()
	if campaign.letters.size() > before:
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
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.93, 0.89, 0.80)
	sb.set_content_margin_all(36)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)
	var h := Label.new()
	h.text = title
	h.add_theme_font_size_override("font_size", 30)
	h.add_theme_color_override("font_color", Color(0.16, 0.13, 0.10))
	col.add_child(h)
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.fit_content = true
	t.text = body
	t.add_theme_font_size_override("normal_font_size", 18)
	t.add_theme_font_size_override("bold_font_size", 18)
	t.add_theme_color_override("default_color", Color(0.16, 0.13, 0.10))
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
		_tut_show()
		return
	var last := page == INTRO_PAGES.size() - 1
	_overlay(INTRO_PAGES[page][0], INTRO_PAGES[page][1], "To the desk" if last else "Continue",
			_show_intro.bind(page + 1))


const OUTCOME_WORDS := {
	"reached_goal": "reached the goal",
	"turned_back": "turned back when stores ran low",
	"injured": "met a danger your map didn't show, and came home hurt",
	"refused": "never left. The Council refused, because your map made the way longer than the stores allow",
	"explored": "explored past the edge of your map and came home",
	"stuck": "found no way on and came home",
	"arrived": "went their own way",
}


func _show_results(ed_name: String, outs: Array, n_letters: int) -> void:
	var lines: Array = []
	for o in outs:
		var who: String = campaign.DISPLAY_NAMES.get(o["who"], o["who"])
		var exp_forced := false
		for e in campaign.editions[o["edition"]]["expeditions"]:
			if e["id"] == o["exp_id"] and e.has("forced_path"):
				exp_forced = true
		if exp_forced:
			lines.append("Word came from [b]%s[/b], who %s." % [who, "wandered off on their own" if o["who"] == "pim" else "was not part of any expedition"])
		else:
			lines.append("The expedition with [b]%s[/b] %s." % [who, OUTCOME_WORDS.get(o["status"], o["status"])])
	var body := "Your map went out with the expedition. Some days later the tubes began to rattle.\n\n%s\n\n[b]%d new letter%s[/b] on your desk." % [
			"\n".join(lines), n_letters, "" if n_letters == 1 else "s"]
	_overlay(ed_name + " is published", body, "Read the letters", func(): pass)


# ---------- tutorial ----------

func _tut_show() -> void:
	if clerk_panel == null:
		return
	if tut_step <= 0 or not CLERK.has(tut_step):
		clerk_panel.visible = false
		return
	clerk_panel.visible = true
	clerk_text.text = "[i]A note from your clerk[/i]\n\n" + CLERK[tut_step]


func _tut_check() -> void:
	if tut_step <= 0 or board == null:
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
			var p = _tut_passage()
			if p != null and p["length"] != 50.0:
				tut_step = 6
	if tut_step != before:
		_tut_check()
		_tut_show()


func _tut_passage():
	for p in board.passages:
		if (p["a"] == "breach" and p["b"] == "long_gallery") or (p["a"] == "long_gallery" and p["b"] == "breach"):
			return p
	return null
