extends SceneTree
## Prints every generated letter for one playthrough, for reading the voices.
##   godot --headless --path . -s tests/letters_test.gd
## Uses a map the player would draw from perfect knowledge of everything reported so far.

const World = preload("res://scripts/sim/world.gd")
const Sim = preload("res://scripts/sim/simulation.gd")
const Corr = preload("res://scripts/sim/correspondents.gd")
const Letters = preload("res://scripts/sim/letters.gd")


func _init() -> void:
	var world := World.new()
	world.load_json("res://data/world.json")
	var writer := Letters.new(world)
	var eds = JSON.parse_string(FileAccess.open("res://data/editions.json", FileAccess.READ).get_as_text())["editions"]
	var known := {"breach": true}
	var known_edges := {}
	var seen := {}
	for ed in eds:
		var pmap := _truthful_map(world, known, known_edges)
		print("\n################ %s ################" % ed["name"])
		for exp in ed["expeditions"]:
			var out := Sim.resolve(world, pmap, exp)
			var reported: Array = []
			for f in out["facts"]:
				var r = Corr.report(f, exp["correspondent"])
				if r == null:
					continue
				reported.append(r)
				if r["t"] == "arrived":
					known[r["c"]] = true
				elif r["t"] == "walked":
					known_edges[World.edge_key(r["a"], r["b"])] = true
			var text := writer.compose(reported, exp["correspondent"], exp["id"], pmap, seen, exp.get("postscript", ""))
			print("\n--- %s (%s, %d words) ---" % [exp["id"], out["status"], text.split(" ", false).size()])
			print(text)
	quit(0)


func _truthful_map(world: World, known: Dictionary, known_edges: Dictionary) -> Dictionary:
	var chs := {}
	for id in known:
		var c: Dictionary = world.chambers[id]
		chs[id] = {"level": c["level"], "pos": c["pos"], "water": c["water"],
				"hazard": c["hazard"] if c["hazard"] != null else "", "exits": world.passages_from(id).size()}
	var pas := []
	for p in world.passages:
		if known_edges.has(World.edge_key(p["a"], p["b"])):
			pas.append({"a": p["a"], "b": p["b"], "kind": p["kind"], "length": p["length"],
					"hazard": p["hazard"] if p["hazard"] != null else ""})
	return {"chambers": chs, "passages": pas}
