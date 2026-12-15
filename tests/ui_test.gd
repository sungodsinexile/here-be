extends SceneTree
## Drives the real desk scene through a whole game with scripted edits.
##   godot --headless --path . -s tests/ui_test.gd

var main
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 2:
		_play()
		return true
	return false


func _play() -> void:
	var b = main.board
	var c = main.campaign
	print("Start: %d letters, known: %s" % [c.letters.size(), c.known_chambers().map(func(k): return k["name"])])
	# Draw the prologue truthfully: build chambers and passages as a careful player would.
	var spots := {"long_gallery": [Vector2i(2, 0), 0], "fan_hall": [Vector2i(4, 0), 0], "watch_post": [Vector2i(4, 2), 0],
			"stair_foot": [Vector2i(2, 1), -1], "pipe_gallery": [Vector2i(2, 3), -1], "lamp_shrine": [Vector2i(6, 2), -1]}
	for id in spots:
		var k: String = b.add_chamber(spots[id][0], spots[id][1])
		b.rename(k, id)
	for e in [["breach", "long_gallery", 80], ["long_gallery", "fan_hall", 60], ["fan_hall", "watch_post", 50],
			["long_gallery", "stair_foot", 40], ["stair_foot", "pipe_gallery", 90]]:
		var i: int = b.connect_chambers(e[0], e[1])
		b.set_passage_prop(i, "length", float(e[2]))
	b.set_chamber_prop("stair_foot", "exits", 3)
	b.set_chamber_prop("pipe_gallery", "exits", 2)
	b.set_chamber_prop("long_gallery", "exits", 4)
	print("Readout before E1: ", main.readout.text)
	main._on_publish()
	print("After E1: %d letters, edition now: %s" % [c.letters.size(), c.current_edition()["name"]])
	print(c.letters[-1]["text"])
	# Publish the rest without edits, to check the flow reaches the end without errors.
	for n in 4:
		main._on_publish()
	print("Finished: %s, letters: %d, last sender: %s" % [c.finished, c.letters.size(), c.letters[-1]["sender"]])
	print("Ending readout: ", main.readout.text)
	quit(0)
