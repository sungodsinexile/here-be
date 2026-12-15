extends RefCounted
## The true world, loaded from data/world.json. Read-only during play.

var chambers: Dictionary = {}      # id -> chamber Dictionary
var passages: Array = []           # Array of passage Dictionaries
var kinds: Dictionary = {}         # kind name -> {"time_factor": float, ...}
var _adj: Dictionary = {}          # id -> Array of passage Dictionaries


func load_json(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("World: cannot open %s" % path)
		return false
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("World: %s is not a JSON object" % path)
		return false
	kinds = data["passage_kinds"]
	for c in data["chambers"]:
		chambers[c["id"]] = c
		_adj[c["id"]] = []
	for p in data["passages"]:
		if not chambers.has(p["a"]) or not chambers.has(p["b"]):
			push_error("World: passage %s-%s names an unknown chamber" % [p["a"], p["b"]])
			return false
		p["length"] = float(days_between(chambers[p["a"]], chambers[p["b"]]))
		passages.append(p)
		_adj[p["a"]].append(p)
		_adj[p["b"]].append(p)
	return true


func passages_from(id: String) -> Array:
	return _adj.get(id, [])


func get_passage(a: String, b: String):
	for p in passages_from(a):
		if other_end(p, a) == b:
			return p
	return null


## One square is a day; each level changed adds a day.
static func days_between(ca: Dictionary, cb: Dictionary) -> int:
	var dx: int = absi(int(ca["pos"][0]) - int(cb["pos"][0]))
	var dy: int = absi(int(ca["pos"][1]) - int(cb["pos"][1]))
	return dx + dy + absi(int(ca["level"]) - int(cb["level"]))


static func other_end(p: Dictionary, id: String) -> String:
	return p["b"] if p["a"] == id else p["a"]


static func edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func travel_cost(p: Dictionary) -> float:
	return float(p["length"]) * float(kinds[p["kind"]]["time_factor"])
