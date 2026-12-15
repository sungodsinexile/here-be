extends Control
## The player's map. Chambers sit on a snapped grid, one layer per level; passages join them.
##
## Mouse:
##   click empty square        place a new chamber (unnamed until you pick a name)
##   click a chamber           select it; drag to move
##   shift-click a chamber     connect it to the selected chamber (works across adjacent levels)
##   click a passage           select it
##   right-drag                pan
## Keys: Delete or Backspace removes the selection.

signal map_changed
signal selection_changed(kind: String, key)   # kind is "chamber", "passage" or ""
signal passage_created(index: int)
signal animation_finished

const CELL := 130.0
const R := 20.0
const LEVELS := [0, -1, -2]

const INK := Color(0.16, 0.13, 0.10)
const FAINT := Color(0.16, 0.13, 0.10, 0.22)
const GRID := Color(0.16, 0.13, 0.10, 0.07)
const PAPER := Color(0.93, 0.89, 0.80)
const SELECT := Color(0.70, 0.25, 0.12)
const WATER := Color(0.20, 0.40, 0.65)
const HAZARD := Color(0.75, 0.15, 0.10)
const GOOD := Color(0.20, 0.50, 0.25)

var level := 0
var chambers: Dictionary = {}   # key -> {"level": int, "pos": Vector2i, "water": bool, "hazard": String, "exits": int}
var passages: Array = []        # {"a", "b", "kind", "length", "hazard", "source"}; source is whose measurement, "" for the player's own
var sel_kind := ""
var sel_key = null              # chamber key (String) or passage index (int)
var offset := Vector2(150, 150)
var names: Dictionary = {}      # key -> label to draw
var reveal_world = null         # set to the true World to draw the ending comparison
var highlight_route: Array = []
var source_names: Dictionary = {}   # who -> short name shown on passage labels

# expedition playback
const STEP_TIME := 0.75
var anim_steps: Array = []      # [{"pos": Vector2, "level": int, "caption": String, "mark": String}]
var anim_i := -1
var anim_t := 0.0
var anim_speed := 1.0
var anim_title := ""
var anim_caption := ""
var anim_trail: Array = []      # [{"pos", "level"}]
var anim_marks: Array = []      # [{"pos", "level", "mark"}]
var anim_rations := 0           # days of food the party set out with
var anim_used := 0

var _dragging := false
var _panning := false
var _next_unknown := 1


func _ready() -> void:
	set_process(false)
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	reset()


func reset() -> void:
	chambers = {"breach": {"level": 0, "pos": Vector2i(0, 0), "water": false, "hazard": "", "exits": 1}}
	passages = []
	_select("", null)
	queue_redraw()


func set_level(l: int) -> void:
	level = l
	queue_redraw()


# ---------- data out ----------

func get_player_map() -> Dictionary:
	var chs := {}
	for k in chambers:
		var c: Dictionary = chambers[k]
		chs[k] = {"level": c["level"], "pos": [c["pos"].x, c["pos"].y], "water": c["water"],
				"hazard": c["hazard"], "exits": c["exits"]}
	var pas := []
	for p in passages:
		var q: Dictionary = p.duplicate()
		q["length"] = float(passage_days(p))
		pas.append(q)
	return {"chambers": chs, "passages": pas}


## One square is a day; each level changed adds a day. Where you draw a place is its distance.
func passage_days(p: Dictionary) -> int:
	var ca: Dictionary = chambers[p["a"]]
	var cb: Dictionary = chambers[p["b"]]
	return absi(ca["pos"].x - cb["pos"].x) + absi(ca["pos"].y - cb["pos"].y) + absi(ca["level"] - cb["level"])


# ---------- editing ----------

func add_chamber(cell: Vector2i, lvl: int) -> String:
	var key := "?%d" % _next_unknown
	_next_unknown += 1
	chambers[key] = {"level": lvl, "pos": cell, "water": false, "hazard": "", "exits": 0}
	_changed()
	return key


## Gives a chamber its true identity (a world id) or back to unknown ("").
func rename(key: String, new_id: String) -> String:
	if key == "breach" or not chambers.has(key):
		return key
	if new_id == "":
		new_id = "?%d" % _next_unknown
		_next_unknown += 1
	if new_id == key:
		return key
	if chambers.has(new_id):
		return key   # that place is already on the map
	chambers[new_id] = chambers[key]
	chambers.erase(key)
	for p in passages:
		if p["a"] == key:
			p["a"] = new_id
		if p["b"] == key:
			p["b"] = new_id
	if sel_kind == "chamber" and sel_key == key:
		sel_key = new_id
	_changed()
	return new_id


func connect_chambers(a: String, b: String) -> int:
	if a == b:
		return -1
	for i in passages.size():
		var p: Dictionary = passages[i]
		if (p["a"] == a and p["b"] == b) or (p["a"] == b and p["b"] == a):
			return i
	var kind := "corridor" if chambers[a]["level"] == chambers[b]["level"] else "stair"
	passages.append({"a": a, "b": b, "kind": kind, "hazard": ""})
	passage_created.emit(passages.size() - 1)
	_changed()
	return passages.size() - 1


func delete_selection() -> void:
	if sel_kind == "chamber" and sel_key != "breach":
		chambers.erase(sel_key)
		passages = passages.filter(func(p): return p["a"] != sel_key and p["b"] != sel_key)
	elif sel_kind == "passage":
		passages.remove_at(sel_key)
	else:
		return
	_select("", null)
	_changed()


func set_chamber_prop(key: String, prop: String, value) -> void:
	if chambers.has(key):
		chambers[key][prop] = value
		_changed()


func set_passage_prop(i: int, prop: String, value) -> void:
	if i >= 0 and i < passages.size():
		passages[i][prop] = value
		_changed()


func _changed() -> void:
	queue_redraw()
	map_changed.emit()


func _select(kind: String, key) -> void:
	sel_kind = kind
	sel_key = key
	queue_redraw()
	selection_changed.emit(kind, key)


# ---------- geometry ----------

func cell_center(cell: Vector2i) -> Vector2:
	return offset + Vector2(cell) * CELL


func cell_at(p: Vector2) -> Vector2i:
	var v := (p - offset) / CELL
	return Vector2i(roundi(v.x), roundi(v.y))


func _visible(lvl: int) -> bool:
	return absi(lvl - level) <= 1


func _chamber_at(p: Vector2) -> String:
	var best := ""
	var best_d := R + 6.0
	for k in chambers:
		var c: Dictionary = chambers[k]
		if not _visible(c["level"]):
			continue
		var d := p.distance_to(_draw_pos(c))
		# prefer chambers on the current level when they overlap a ghost
		if c["level"] != level:
			d += 4.0
		if d < best_d:
			best_d = d
			best = k
	return best


func _draw_pos(c: Dictionary) -> Vector2:
	# Ghosts of adjacent levels are drawn slightly offset so they never hide a chamber.
	var shift := Vector2.ZERO
	if c["level"] > level:
		shift = Vector2(-10, -10)
	elif c["level"] < level:
		shift = Vector2(10, 10)
	return cell_center(c["pos"]) + shift


func _passage_at(p: Vector2) -> int:
	for i in passages.size():
		var pa: Dictionary = passages[i]
		var ca: Dictionary = chambers[pa["a"]]
		var cb: Dictionary = chambers[pa["b"]]
		if ca["level"] != level and cb["level"] != level:
			continue
		var q := Geometry2D.get_closest_point_to_segment(p, _draw_pos(ca), _draw_pos(cb))
		if q.distance_to(p) < 8.0:
			return i
	return -1


# ---------- input ----------

func _gui_input(event: InputEvent) -> void:
	if reveal_world != null:
		return
	if is_animating():
		if event is InputEventMouseButton and event.pressed:
			anim_speed = 4.0   # click to hurry the travelers along
			accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			_dragging = false
			return
		grab_focus()
		var hit := _chamber_at(mb.position)
		if mb.shift_pressed and sel_kind == "chamber" and hit != "" and hit != sel_key:
			if absi(chambers[hit]["level"] - chambers[sel_key]["level"]) <= 1:
				_select("passage", connect_chambers(sel_key, hit))
			accept_event()
			return
		if hit != "":
			_select("chamber", hit)
			_dragging = chambers[hit]["level"] == level
		else:
			var pi := _passage_at(mb.position)
			if pi >= 0:
				_select("passage", pi)
			else:
				var cell := cell_at(mb.position)
				if _occupied(cell, level) == "":
					_select("chamber", add_chamber(cell, level))
				else:
					_select("", null)
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			offset += mm.relative
			queue_redraw()
		elif _dragging and sel_kind == "chamber":
			var cell := cell_at(mm.position)
			if cell != chambers[sel_key]["pos"] and _occupied(cell, level) == "":
				chambers[sel_key]["pos"] = cell
				_changed()
	elif event is InputEventKey and event.pressed:
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			delete_selection()
			accept_event()


func _occupied(cell: Vector2i, lvl: int) -> String:
	for k in chambers:
		if chambers[k]["level"] == lvl and chambers[k]["pos"] == cell:
			return k
	return ""


# ---------- drawing ----------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	var font := get_theme_default_font()
	# grid
	var start := Vector2(fposmod(offset.x, CELL), fposmod(offset.y, CELL))
	var x := start.x
	while x < size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), GRID)
		x += CELL
	var y := start.y
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), GRID)
		y += CELL

	if reveal_world != null:
		_draw_reveal(font)
		return
	if is_animating():
		_draw_map(font)
		_draw_animation(font)
		return
	_draw_map(font)


func _draw_map(font: Font) -> void:
	# passages
	for i in passages.size():
		var p: Dictionary = passages[i]
		var ca: Dictionary = chambers[p["a"]]
		var cb: Dictionary = chambers[p["b"]]
		if not (_visible(ca["level"]) and _visible(cb["level"])):
			continue
		var on_level: bool = ca["level"] == level or cb["level"] == level
		var col := INK if on_level else FAINT
		if sel_kind == "passage" and sel_key == i:
			col = SELECT
		elif p["hazard"] != "":
			col = Color(HAZARD, col.a)
		if _on_route(p["a"], p["b"]):
			draw_line(_draw_pos(ca), _draw_pos(cb), Color(GOOD, 0.35), 9.0)
		var a := _draw_pos(ca)
		var b := _draw_pos(cb)
		match p["kind"]:
			"corridor":
				draw_line(a, b, col, 2.5)
			"stair":
				draw_dashed_line(a, b, col, 2.5, 8.0)
			"shaft":
				draw_dashed_line(a, b, col, 2.5, 3.0)
		if on_level:
			var mid := (a + b) / 2.0
			var d := passage_days(p)
			var label := "%d day%s" % [d, "" if d == 1 else "s"]
			draw_string(font, mid + Vector2(6, -6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)

	# chambers: ghosts first, then this level on top
	for pass_n in 2:
		for k in chambers:
			var c: Dictionary = chambers[k]
			var here: bool = c["level"] == level
			if not _visible(c["level"]) or here != (pass_n == 1):
				continue
			var pos := _draw_pos(c)
			var col := INK if here else FAINT
			var fill := PAPER
			if c["water"]:
				fill = Color(WATER, 0.35 if here else 0.12)
			draw_circle(pos, R if here else R * 0.7, fill)
			draw_arc(pos, R if here else R * 0.7, 0, TAU, 32, col, 2.0)
			if c["hazard"] != "":
				draw_arc(pos, R + 5, 0, TAU, 32, Color(HAZARD, 0.9 if here else 0.25), 2.0)
			if sel_kind == "chamber" and sel_key == k:
				draw_arc(pos, R + 9, 0, TAU, 32, SELECT, 2.5)
			var name_str: String = names.get(k, "?") if not k.begins_with("?") else "?"
			if here:
				draw_string(font, pos + Vector2(-60, R + 16), name_str, HORIZONTAL_ALIGNMENT_CENTER, 120, 13, col)
			elif c["level"] > level:
				draw_string(font, pos + Vector2(-60, -R - 6), "above: " + name_str, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, col)
			else:
				draw_string(font, pos + Vector2(-60, R + 14), "below: " + name_str, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, col)


# ---------- expedition playback ----------

func is_animating() -> bool:
	return anim_i >= 0


func play(title: String, steps: Array, rations: int = 0) -> void:
	anim_rations = rations
	anim_used = 0
	anim_steps = steps
	anim_title = title
	anim_i = 0
	anim_t = 0.0
	anim_speed = 1.0
	anim_trail = [steps[0]]
	anim_marks = []
	anim_caption = steps[0]["caption"]
	set_level(steps[0]["level"])
	set_process(true)


func _process(delta: float) -> void:
	if anim_i < 0:
		return
	anim_t += delta * anim_speed / STEP_TIME
	if anim_t < 1.0:
		queue_redraw()
		return
	anim_t = 0.0
	anim_i += 1
	if anim_i >= anim_steps.size() + 1:   # one beat of rest on the last step
		anim_i = -1
		anim_steps = []
		set_process(false)
		queue_redraw()
		animation_finished.emit()
		return
	if anim_i < anim_steps.size():
		var st: Dictionary = anim_steps[anim_i]
		anim_trail.append(st)
		anim_used += int(st.get("days", 0))
		if st["caption"] != "":
			anim_caption = st["caption"]
		if st["mark"] != "":
			anim_marks.append(st)
		if st["level"] != level:
			set_level(st["level"])
	queue_redraw()


func _lantern_pos() -> Vector2:
	if anim_i < 0 or anim_steps.is_empty():
		return Vector2.ZERO
	var a: Dictionary = anim_steps[min(anim_i, anim_steps.size() - 1)]
	if anim_i + 1 >= anim_steps.size():
		return a["pos"]
	var b: Dictionary = anim_steps[anim_i + 1]
	if b["level"] != a["level"]:
		return a["pos"]
	return a["pos"].lerp(b["pos"], ease(anim_t, -1.6))


func _draw_animation(font: Font) -> void:
	for i in range(1, anim_trail.size()):
		var x: Dictionary = anim_trail[i - 1]
		var y: Dictionary = anim_trail[i]
		if x["level"] == level and y["level"] == level:
			draw_dashed_line(x["pos"], y["pos"], Color(0.85, 0.55, 0.10, 0.8), 3.0, 6.0)
	for m in anim_marks:
		if m["level"] != level:
			continue
		match m["mark"]:
			"unknown":
				draw_arc(m["pos"], R, 0, TAU, 24, Color(INK, 0.5), 1.5)
				draw_string(font, m["pos"] + Vector2(-5, 6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(INK, 0.6))
			"danger":
				draw_circle(m["pos"], R + 10, Color(HAZARD, 0.25))
			"goal":
				draw_circle(m["pos"], R + 10, Color(GOOD, 0.3))
			"blocked":
				draw_line(m["pos"] + Vector2(-12, -12), m["pos"] + Vector2(12, 12), HAZARD, 3.0)
				draw_line(m["pos"] + Vector2(-12, 12), m["pos"] + Vector2(12, -12), HAZARD, 3.0)
	if anim_i >= 0:
		var lp := _lantern_pos()
		var cur: Dictionary = anim_steps[min(anim_i, anim_steps.size() - 1)]
		if cur["level"] == level:
			# the party: three travelers walking together
			for k in 3:
				var off := Vector2(-9 + k * 9, (k % 2) * -5)
				draw_circle(lp + off, 6, Color(0.85, 0.35, 0.15))
				draw_arc(lp + off, 6, 0, TAU, 12, INK, 1.5)
		# caption box with rations left
		var box := Rect2(Vector2(16, size.y - 86), Vector2(620, 70))
		draw_rect(box, Color(0.16, 0.13, 0.10, 0.9))
		draw_string(font, box.position + Vector2(14, 24), anim_title, HORIZONTAL_ALIGNMENT_LEFT, 600, 15, PAPER)
		draw_string(font, box.position + Vector2(14, 46), anim_caption, HORIZONTAL_ALIGNMENT_LEFT, 600, 15, Color(1.0, 0.8, 0.4))
		if anim_rations > 0:
			draw_string(font, box.position + Vector2(14, 64), "Rations:", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PAPER)
			for k in anim_rations:
				var full := k < anim_rations - anim_used
				var r := Rect2(box.position + Vector2(76 + k * 16, 54), Vector2(12, 12))
				draw_rect(r, Color(0.85, 0.65, 0.25) if full else Color(PAPER, 0.15))
		draw_string(font, Vector2(size.x - 190, size.y - 12), "click to hurry them along", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(INK, 0.5))


func _on_route(a: String, b: String) -> bool:
	for i in range(1, highlight_route.size()):
		var x: String = highlight_route[i - 1]
		var y: String = highlight_route[i]
		if (x == a and y == b) or (x == b and y == a):
			return true
	return false


## Ending view: the true world on this level, with the player's passages marked right or missing.
func _draw_reveal(font: Font) -> void:
	var w = reveal_world
	var mine := {}
	for p in passages:
		mine[w.edge_key(p["a"], p["b"])] = p
	for p in w.passages:
		var ca: Dictionary = w.chambers[p["a"]]
		var cb: Dictionary = w.chambers[p["b"]]
		if ca["level"] != level and cb["level"] != level:
			continue
		var a := cell_center(Vector2i(ca["pos"][0], ca["pos"][1]))
		var b := cell_center(Vector2i(cb["pos"][0], cb["pos"][1]))
		var have: bool = mine.has(w.edge_key(p["a"], p["b"]))
		var col := GOOD if have else Color(INK, 0.35)
		if p["kind"] == "corridor":
			draw_line(a, b, col, 3.0)
		else:
			draw_dashed_line(a, b, col, 3.0, 6.0)
		var txt := "%d d" % int(p["length"])
		if have:
			var yours := passage_days(mine[w.edge_key(p["a"], p["b"])])
			if yours != int(p["length"]):
				txt += "  (you drew %d)" % yours
		draw_string(font, (a + b) / 2.0 + Vector2(6, -6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	for id in w.chambers:
		var c: Dictionary = w.chambers[id]
		if c["level"] != level:
			continue
		var pos := cell_center(Vector2i(c["pos"][0], c["pos"][1]))
		var on_map: bool = chambers.has(id)
		draw_circle(pos, R, Color(WATER, 0.35) if c["water"] else PAPER)
		draw_arc(pos, R, 0, TAU, 32, INK if on_map else Color(INK, 0.35), 2.0)
		draw_string(font, pos + Vector2(-70, R + 16), c["name"], HORIZONTAL_ALIGNMENT_CENTER, 140, 13,
				INK if on_map else Color(INK, 0.45))
