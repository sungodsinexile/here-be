extends RefCounted
## Game state for one playthrough, independent of the UI so it can be tested headless.
## The prologue resolves on setup; then the player prepares editions 1..N and publishes each.

const World = preload("res://scripts/sim/world.gd")
const Sim = preload("res://scripts/sim/simulation.gd")
const Corr = preload("res://scripts/sim/correspondents.gd")
const Letters = preload("res://scripts/sim/letters.gd")

const DISPLAY_NAMES := {"oriel": "Oriel Vance", "tamsin": "Tamsin", "pim": "Pim", "dace": "D.",
		"stranger": "The one who keeps the door", "hearthward": "The Cartographer of Hearthward"}

var world: World
var writer: Letters
var editions: Array = []
var reference_card: Dictionary = {}
var finale_text := ""

var index := 0                  # the edition being prepared
var letters: Array = []         # {edition, who, sender, exp_id, text, status}
var outcomes: Array = []        # {edition, exp_id, who, status, end, path}
var names_heard: Dictionary = {}  # chamber id -> Array of names as written in letters
var seen: Dictionary = {}       # chambers already described once
var finished := false
var last_map: Dictionary = {}
var exits_heard: Dictionary = {"breach": 1}   # chamber id -> ways out, as reported in letters
var claims: Dictionary = {}      # edge key -> {who: {"value", "unit", "vague", "kind"}}
var last_seen: Dictionary = {}   # who -> {"at": chamber id, "status": String, "edition": int}

## How the player converts each person's unit into meters. Starts at the Commons standard,
## which is right for some people and wrong for others. Finding out which is the game.
var ledger := {
	"oriel": {"m_per_unit": 0.75},
	"tamsin": {"m_per_unit": 100.0, "stair_scale": 1.0},
	"dace": {"m_per_unit": 1.0},
	"stranger": {"m_per_unit": 3.0},
	"pim": {"not far": 50.0, "a long way": 100.0, "forever": 200.0},
}
const LEDGER_LABELS := {
	"oriel": [["m_per_unit", "One of Oriel's paces is worth", "m", 0.3, 1.2, 0.01]],
	"tamsin": [["m_per_unit", "One of Tamsin's wicks walks", "m", 20.0, 200.0, 1.0],
			["stair_scale", "On stairs and shafts, count her wicks at", "x", 0.25, 2.0, 0.05]],
	"dace": [["m_per_unit", "One of D.'s meters is worth", "m", 0.5, 1.5, 0.01]],
	"stranger": [["m_per_unit", "One breath of the long fan is", "m", 1.0, 60.0, 0.5]],
	"pim": [["not far", "When Pim says \"not far\", he means", "m", 5.0, 300.0, 5.0],
			["a long way", "When Pim says \"a long way\", he means", "m", 5.0, 300.0, 5.0],
			["forever", "When Pim says \"forever\", he means", "m", 5.0, 400.0, 5.0]],
}


func setup() -> bool:
	world = World.new()
	if not world.load_json("res://data/world.json"):
		return false
	writer = Letters.new(world)
	var data = JSON.parse_string(FileAccess.open("res://data/editions.json", FileAccess.READ).get_as_text())
	editions = data["editions"]
	reference_card = data.get("reference_card", {})
	var ff := FileAccess.open("res://data/" + data.get("finale_letter", "letters/finale.md"), FileAccess.READ)
	if ff != null:
		finale_text = ff.get_as_text().strip_edges()
	names_heard["breach"] = ["The Breach"]
	_run(0, starting_map())
	index = 1
	return true


static func starting_map() -> Dictionary:
	return {"chambers": {"breach": {"level": 0, "pos": [0, 0], "water": false, "hazard": "", "exits": 1}},
			"passages": []}


func current_edition() -> Dictionary:
	return editions[min(index, editions.size() - 1)]


## The planned (non-scripted) expedition of the current edition, which the map is judged by.
func current_expedition() -> Dictionary:
	for exp in current_edition()["expeditions"]:
		if not exp.has("forced_path"):
			return exp
	return {}


## The player never types how many ways out a chamber has; the letters say, and travelers know.
func with_exits(pmap: Dictionary) -> Dictionary:
	var m := pmap.duplicate(true)
	for id in m["chambers"]:
		m["chambers"][id]["exits"] = exits_heard.get(id, 0)
	return m


func publish(pmap: Dictionary) -> void:
	if finished:
		return
	pmap = with_exits(pmap)
	last_map = pmap
	_run(index, pmap)
	index += 1
	if index >= editions.size():
		finished = true
		if finale_text != "":
			letters.append({"edition": index, "who": "hearthward", "sender": DISPLAY_NAMES["hearthward"],
					"exp_id": "finale", "text": finale_text, "status": "finale"})


func _run(i: int, pmap: Dictionary) -> void:
	for exp in editions[i]["expeditions"]:
		var who: String = exp["correspondent"]
		var out := Sim.resolve(world, pmap, exp)
		var reported: Array = []
		for f in out["facts"]:
			var r = Corr.report(f, who)
			if r == null:
				continue
			reported.append(r)
			if r["t"] == "arrived":
				_hear(r["c"], who)
				exits_heard[r["c"]] = r["exits"]
			elif r["t"] == "walked":
				var key := World.edge_key(r["a"], r["b"])
				if not claims.has(key):
					claims[key] = {}
				claims[key][who] = {"value": r["value"], "unit": r["unit"], "vague": r.get("vague", ""), "kind": r["kind"]}
		# Story postscripts on planned expeditions only make sense if the travelers got there.
		var ps: String = exp.get("postscript", "")
		if not exp.has("forced_path") and out["status"] != "reached_goal":
			ps = exp.get("postscript_failed", "")
		var text := writer.compose(reported, who, exp["id"], pmap, seen, ps)
		letters.append({"edition": i, "who": who, "sender": DISPLAY_NAMES.get(who, who), "exp_id": exp["id"],
				"text": text, "status": out["status"]})
		outcomes.append({"edition": i, "exp_id": exp["id"], "who": who, "status": out["status"],
				"end": out["end"], "path": out["path"], "facts": out["facts"], "forced": exp.has("forced_path"),
				"start": exp.get("start", "breach")})
		last_seen[who] = {"at": out["end"], "status": out["status"], "edition": i}


func _hear(id: String, who: String) -> void:
	var n := writer.chamber_name(id, who)
	if not names_heard.has(id):
		names_heard[id] = []
	if not n in names_heard[id]:
		names_heard[id].append(n)


## Every chamber named in a letter so far, for the editor's name picker.
func known_chambers() -> Array:
	var out: Array = []
	for id in names_heard:
		out.append({"id": id, "name": display_name(id)})
	out.sort_custom(func(a, b): return a["name"] < b["name"])
	return out


func display_name(id: String) -> String:
	if not names_heard.has(id):
		return "?"
	var ns: Array = names_heard[id]
	if ns.size() == 1:
		return ns[0]
	return "%s (%s)" % [ns[0], ", ".join(ns.slice(1))]


## What the current expedition would plan on this map: {"cost", "pack", "stores", "route"}.
func preview(pmap: Dictionary) -> Dictionary:
	var exp := current_expedition()
	if exp.is_empty():
		return {}
	pmap = with_exits(pmap)
	var route := Sim.plan_route(world, pmap, "breach", exp.get("goal", {"type": "explore"}))
	var stores: float = exp.get("stores", Sim.DEFAULT_STORES)
	if route.is_empty():
		return {"route": [], "cost": 0.0, "pack": 0.0, "stores": stores}
	var cost := Sim.planned_cost(world, pmap, route)
	return {"route": route, "cost": cost, "pack": cost * Sim.SUPPLY_MARGIN + Sim.SUPPLY_EXTRA, "stores": stores}


## Compares a player map against the truth, for the ending.
func score(pmap: Dictionary) -> Dictionary:
	var right := 0
	var phantom := 0
	var err := 0.0
	for pp in pmap.get("passages", []):
		var p = world.get_passage(pp["a"], pp["b"])
		if p == null:
			phantom += 1
			continue
		right += 1
		err += absf(float(pp["length"]) - float(p["length"])) / float(p["length"])
	var reached := 0
	var hurt := 0
	for o in outcomes:
		if o["status"] == "reached_goal":
			reached += 1
		elif o["status"] == "injured":
			hurt += 1
	return {"right": right, "phantom": phantom, "total": world.passages.size(),
			"mean_error": err / max(right, 1), "reached": reached, "hurt": hurt}


# ---------- claims and the ledger ----------

## Everyone who has measured the passage between a and b: [{who, value, unit, vague, kind, text}].
func claims_for(a: String, b: String) -> Array:
	var out: Array = []
	var c: Dictionary = claims.get(World.edge_key(a, b), {})
	for who in c:
		var cl: Dictionary = c[who].duplicate()
		cl["who"] = who
		cl["text"] = "%s: %s" % [DISPLAY_NAMES.get(who, who), claim_words(cl)]
		out.append(cl)
	return out


static func claim_words(cl: Dictionary) -> String:
	match cl["unit"]:
		"paces":
			return "%d paces" % cl["value"]
		"wicks":
			return Letters._wicks(float(cl["value"]))
		"meters":
			return "%d meters" % cl["value"]
		"fan_breaths":
			return "%d breaths" % cl["value"]
		"vague":
			return "\"%s\"" % cl["vague"]
	return str(cl["value"])


## A claim converted to meters by the player's current ledger.
func claim_meters(cl: Dictionary) -> float:
	var who: String = cl["who"]
	var l: Dictionary = ledger.get(who, {})
	if cl["unit"] == "vague":
		return float(l.get(cl["vague"], 60.0))
	var m: float = float(cl["value"]) * float(l.get("m_per_unit", 1.0))
	if who == "tamsin" and cl["kind"] != "corridor":
		m *= float(l.get("stair_scale", 1.0))
	return m


## Which people the player has heard from, in order of first letter.
func correspondents_heard() -> Array:
	var out: Array = []
	for l in letters:
		if ledger.has(l["who"]) and not l["who"] in out:
			out.append(l["who"])
	return out
