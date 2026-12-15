extends SceneTree
## Renders the desk to PNGs (needs a display; use xvfb-run). Not part of the game.
##   xvfb-run godot --path . --rendering-driver opengl3 -s tests/screenshot.gd

var main
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 3:
		var b = main.board
		var spots := {"long_gallery": [Vector2i(2, 0), 0], "fan_hall": [Vector2i(4, 0), 0], "watch_post": [Vector2i(4, 2), 0],
				"stair_foot": [Vector2i(2, 1), -1], "pipe_gallery": [Vector2i(2, 3), -1]}
		for id in spots:
			b.rename(b.add_chamber(spots[id][0], spots[id][1]), id)
		for e in [["breach", "long_gallery", 80], ["long_gallery", "fan_hall", 60], ["fan_hall", "watch_post", 50],
				["long_gallery", "stair_foot", 40], ["stair_foot", "pipe_gallery", 90]]:
			b.set_passage_prop(b.connect_chambers(e[0], e[1]), "length", float(e[2]))
		b.set_chamber_prop("pipe_gallery", "water", true)
		b._select("chamber", "fan_hall")
		main.letter_list.select(0)
		main._show_letter(0)
	if frames == 8:
		root.get_texture().get_image().save_png("/tmp/desk_level0.png")
		main.board.set_level(-1)
	if frames == 12:
		root.get_texture().get_image().save_png("/tmp/desk_level1.png")
		for n in 5:
			main._on_publish()
		main.board.set_level(-1)
	if frames == 16:
		root.get_texture().get_image().save_png("/tmp/desk_end.png")
		return true
	return false
