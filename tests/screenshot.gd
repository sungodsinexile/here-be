extends SceneTree
## Renders the desk to PNGs (needs a display; use xvfb-run). Not part of the game.
##   xvfb-run godot --path . --rendering-driver opengl3 -s tests/screenshot.gd

var main
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png("/tmp/" + name + ".png")


func _click_overlay() -> void:
	# press the button on the topmost overlay
	for c in main.get_children():
		if c is ColorRect and c.color.a < 0.9:
			var btns: Array = c.find_children("*", "Button", true, false)
			if not btns.is_empty():
				btns[0].pressed.emit()
				return


func _process(_delta: float) -> bool:
	frames += 1
	match frames:
		4: _shot("s1_intro")
		5: _click_overlay()
		6: _click_overlay()
		7: _click_overlay()
		10: _shot("s2_tutorial")
		11:
			main._show_letter(0)
			var b = main.board
			var k: String = b.add_chamber(Vector2i(2, 0), 0)
			b.rename(k, "long_gallery")
			b.connect_chambers("breach", "long_gallery")
		14: _shot("s3_tutorial_step5")
		15: main._on_publish()
		19: _shot("s4_results")
		20: _click_overlay()
		23:
			_shot("s5_after")
			return true
	return false
