extends SceneTree
## Renders key moments of the desk to /tmp (needs a display; on Linux use xvfb-run).
##   xvfb-run godot --path . --rendering-driver opengl3 -s tests/screenshot.gd

var main
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png("/tmp/" + name + ".png")


func _press_overlay() -> void:
	for c in main.get_children():
		if c is ColorRect and c.color.a < 0.9 and not c.is_queued_for_deletion():
			var btns: Array = c.find_children("*", "Button", true, false)
			if not btns.is_empty():
				btns[0].pressed.emit()
				return


func _process(_delta: float) -> bool:
	frames += 1
	match frames:
		4, 5, 6: _press_overlay()
		8:
			var b = main.board
			main._show_letter(0)
			var spots := {"long_gallery": [Vector2i(1, 0), 0], "fan_hall": [Vector2i(2, 0), 0], "watch_post": [Vector2i(2, 1), 0],
					"stair_foot": [Vector2i(1, 0), -1], "pipe_gallery": [Vector2i(1, 1), -1]}
			for id in spots:
				b.rename(b.add_chamber(spots[id][0], spots[id][1]), id)
			for e in [["breach", "long_gallery"], ["long_gallery", "fan_hall"], ["fan_hall", "watch_post"],
					["long_gallery", "stair_foot"], ["stair_foot", "pipe_gallery"]]:
				b.connect_chambers(e[0], e[1])
			var g: String = b.add_chamber(Vector2i(0, 1), -1)
			b.set_chamber_prop(g, "water", true)
			b.connect_chambers("pipe_gallery", g)
			b._select("passage", 0)
		12: _shot("r1_reckonings")
		13:
			main._on_publish()
		75: _shot("r2_playback")
		76: main.board.anim_speed = 30.0
	if frames > 80 and not main.board.is_animating() and frames < 400:
		if not FileAccess.file_exists("/tmp/r3_results.png") or frames == 81:
			_shot("r3_results")
			_press_overlay()
			frames = 400
	if frames == 405:
		_shot("r4_after")
		return true
	return false
