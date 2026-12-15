extends SceneTree
## Drives the real desk scene through a whole game, including expedition playback.
##   godot --headless --path . -s tests/ui_test.gd

var main
var frames := 0
var phase := "intro"
var publishes := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _press_overlay() -> bool:
	for c in main.get_children():
		if c is ColorRect and c.color.a < 0.9 and not c.is_queued_for_deletion():
			var btns: Array = c.find_children("*", "Button", true, false)
			if not btns.is_empty():
				btns[0].pressed.emit()
				return true
	return false


func _process(_delta: float) -> bool:
	frames += 1
	if frames > 20000:
		print("TIMEOUT in phase ", phase)
		quit(1)
		return true
	match phase:
		"intro":
			if not _press_overlay():
				phase = "draw"
		"draw":
			_draw_prologue()
			phase = "publish"
		"publish":
			if main.campaign.finished:
				var c = main.campaign
				print("Finished after %d publishes, %d letters, last from %s" % [publishes, c.letters.size(), c.letters[-1]["sender"]])
				print("People: ", c.last_seen.keys())
				print("Ending: ", main.readout.text.left(120))
				quit(0)
				return true
			main._on_publish()
			publishes += 1
			phase = "wait"
		"wait":
			if not main.board.is_animating():
				if _press_overlay():
					phase = "publish"
			else:
				main.board.anim_speed = 50.0
	return false


func _draw_prologue() -> void:
	var b = main.board
	var c = main.campaign
	print("Tutorial step at start: ", main.tut_step)
	main._show_letter(0)
	var spots := {"long_gallery": [Vector2i(2, 0), 0], "fan_hall": [Vector2i(4, 0), 0], "watch_post": [Vector2i(4, 2), 0],
			"stair_foot": [Vector2i(2, 1), -1], "pipe_gallery": [Vector2i(2, 3), -1]}
	for id in spots:
		b.rename(b.add_chamber(spots[id][0], spots[id][1]), id)
	for e in [["breach", "long_gallery"], ["long_gallery", "fan_hall"], ["fan_hall", "watch_post"],
			["long_gallery", "stair_foot"], ["stair_foot", "pipe_gallery"]]:
		b.connect_chambers(e[0], e[1])
	var p = main._tut_passage()
	print("Breach-Long Gallery measured by %s: %d m; claims: %s" % [p["source"], p["length"],
			c.claims_for("breach", "long_gallery").map(func(x): return x["text"])])
	main._on_reckonings(true)
	c.ledger["oriel"]["m_per_unit"] = 0.6
	main._apply_ledger()
	main._tut_check("oriel_changed")
	print("After calibrating Oriel: %d m; tutorial step %d" % [p["length"], main.tut_step])
