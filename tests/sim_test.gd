extends SceneTree
## Headless solvability check. Run with:
##   godot --headless --path . -s tests/sim_test.gd
## Plays the jam's editions twice. The NAIVE player takes every number at face value.
## The CAREFUL player has learned each correspondent's distortion. A good design means
## the careful player mostly succeeds and the naive player runs into consequences that
## send back useful letters, not dead ends.

const World = preload("res://scripts/sim/world.gd")
const Sim = preload("res://scripts/sim/simulation.gd")
const Corr = preload("res://scripts/sim/correspondents.gd")

var world: World

var EDITIONS: Array = []


func _init() -> void:
	world = World.new()
	if not world.load_json("res://data/world.json"):
		quit(1)
		return
	var ef := FileAccess.open("res://data/editions.json", FileAccess.READ)
	for ed in JSON.parse_string(ef.get_as_text())["editions"]:
		EDITIONS.append({"name": ed["name"], "exps": ed["expeditions"]})
	print("World: %d chambers, %d passages" % [world.chambers.size(), world.passages.size()])
	_check_world()
	for style in ["naive", "careful"]:
		_play(style)
	quit(0)


func _check_world() -> void:
	# Every chamber must be reachable from the breach.
	var seen := {"breach": true}
	var stack := ["breach"]
	while not stack.is_empty():
		var u: String = stack.pop_back()
		for p in world.passages_from(u):
			var v := World.other_end(p, u)
			if not seen.has(v):
				seen[v] = true
				stack.append(v)
	var missing := []
	for id in world.chambers:
		if not seen.has(id):
			missing.append(id)
	print("Connectivity: %s" % ("all chambers reachable" if missing.is_empty() else "UNREACHABLE " + str(missing)))


func _play(style: String) -> void:
	print("\n========== %s player ==========" % style.to_upper())
	var letters: Array = []   # every reported fact received so far
	# Story beat: in edition 3 Pim's authored letter reveals the secret stair (Dace walked him up it).
	# The careful player is assumed to act on it; the naive player ignores it.
	for ed in EDITIONS:
		var pmap := _deduce(letters, style)
		var line := "%s | map: %d chambers, %d passages" % [ed["name"], pmap["chambers"].size(), pmap["passages"].size()]
		print(line)
		for exp in ed["exps"]:
			var out := Sim.resolve(world, pmap, exp)
			var reported := 0
			for f in out["facts"]:
				var r = Corr.report(f, exp["correspondent"])
				if r != null:
					letters.append(r)
					reported += 1
			print("   %-15s %-13s end=%-15s map says %4dm, packed %4d, used %4d | %s" % [exp["id"], out["status"],
					out["end"], int(out.get("planned", 0)), int(out.get("budget", 0)), int(out["used"]), " > ".join(out["path"])])
	var final_map := _deduce(letters, style)
	print("Final map error: %s" % _map_error(final_map))


## Build a player map from letters. Naive and careful players differ only in unit conversion.
func _deduce(letters: Array, style: String) -> Dictionary:
	var chs := {"breach": {"level": 0, "pos": [0, 0], "water": false, "hazard": "", "exits": 1}}
	var pas := {}
	for f in letters:
		match f["t"]:
			"arrived":
				if not chs.has(f["c"]):
					chs[f["c"]] = {"level": f["level"], "pos": [0, 0], "water": f["water"], "hazard": "", "exits": f["exits"]}
				chs[f["c"]]["exits"] = f["exits"]
			"hazard":
				if f.has("c") and chs.has(f["c"]):
					chs[f["c"]]["hazard"] = f["kind"]
				elif f.has("a"):
					var k := World.edge_key(f["a"], f["b"])
					if not pas.has(k):
						pas[k] = {"a": f["a"], "b": f["b"], "kind": "shaft", "length": 30.0, "hazard": ""}
					pas[k]["hazard"] = f["kind"]
			"walked":
				var k := World.edge_key(f["a"], f["b"])
				var est := _estimate(f, style)
				if pas.has(k):
					pas[k]["length"] = (pas[k]["length"] + est) / 2.0
					pas[k]["kind"] = f["kind"]
				else:
					pas[k] = {"a": f["a"], "b": f["b"], "kind": f["kind"], "length": est, "hazard": ""}
	return {"chambers": chs, "passages": pas.values()}


func _estimate(f: Dictionary, style: String) -> float:
	var v = f.get("value")
	match f.get("unit", "meters"):
		"paces":
			return v * (0.6 if style == "careful" else 0.75)
		"wicks":
			var m: float = v * 100.0
			if style == "careful" and f["kind"] != "corridor":
				m /= 2.0
			return m
		"fan_breaths":
			return v * 30.0 if style == "careful" else v * 3.0   # naive reads "breath" literally
		"vague":
			if style == "careful":
				return {"not far": 35.0, "a long way": 70.0, "forever": 110.0}.get(f.get("vague", ""), 60.0)
			return 60.0
	return float(v)


func _map_error(pmap: Dictionary) -> String:
	var errs := []
	var total := 0.0
	var n := 0
	for pp in pmap["passages"]:
		var p = world.get_passage(pp["a"], pp["b"])
		if p == null:
			errs.append("phantom %s-%s" % [pp["a"], pp["b"]])
			continue
		total += absf(pp["length"] - p["length"]) / p["length"]
		n += 1
	return "%d passages drawn, mean length error %d%%, %s" % [n, int(100.0 * total / max(n, 1)), str(errs)]
