extends RefCounted
## Resolves one expedition. The traveler plans on the PLAYER's map and walks the TRUE world.
##
## Player map format (plain Dictionary so the editor can build it and save it as JSON):
##   {"chambers": {id: {"level": int, "pos": [x, y], "water": bool, "hazard": String}},
##    "passages": [{"a": id, "b": id, "kind": String, "length": float, "hazard": String}]}
##   hazard is "" when none is marked.
##
## Expedition format:
##   {"id": String, "correspondent": String, "start": "breach",
##    "goal": {"type": "chamber", "target": id} | {"type": "water"} | {"type": "explore"},
##    "prefer": "down" | "new"      (how to explore when the map runs out),
##    "stores": float               (what the Council can spare; a route the map says needs more is refused),
##    "budget": float               (optional, overrides the supplies rule),
##    "forced_path": [ids]          (optional, authored route used for scripted events)}
##
## Outcome: {"status": String, "end": id, "path": [ids], "used": float, "facts": [Dictionary]}
## Fact types: arrived, walked, hazard, no_passage, turned_back, dead_end, reached_goal.

const World = preload("res://scripts/sim/world.gd")

const STEP_LIMIT := 40
const SUPPLY_MARGIN := 1.0       # travelers pack the days the map shows
const SUPPLY_EXTRA := 1.0        # plus one spare day
const DEFAULT_STORES := 8.0    # the Council's stores for one expedition, stated in each edition's brief


static func resolve(world: World, pmap: Dictionary, exp: Dictionary) -> Dictionary:
	var facts: Array = []
	var cur: String = exp.get("start", "breach")
	var path: Array = [cur]
	var used := 0.0
	var visited_edges := {}
	var goal: Dictionary = exp.get("goal", {"type": "explore"})
	var prefer: String = exp.get("prefer", "new")

	var forced: bool = exp.has("forced_path")
	var guided: bool = exp.get("guided", false)   # scripted escorts get past hazards
	var plan: Array = []
	var to_frontier := false
	if forced:
		plan = exp["forced_path"].duplicate()
	else:
		plan = plan_route(world, pmap, cur, goal)
		if plan.is_empty():
			plan = plan_to_frontier(world, pmap, cur, prefer)
			to_frontier = true
	var budget: float
	if exp.has("budget"):
		budget = float(exp["budget"])
	else:
		var cost := planned_cost(world, pmap, plan)
		budget = cost * SUPPLY_MARGIN + SUPPLY_EXTRA
		var stores: float = exp.get("stores", DEFAULT_STORES)
		if to_frontier or plan.size() <= 1:
			budget = stores   # no route to the goal: explorers take everything the Council can spare
		elif budget > stores:
			return {"status": "refused", "end": cur, "path": [cur], "used": 0.0, "planned": cost,
					"facts": [{"t": "refused", "planned": cost, "stores": stores}]}
	var mode := "plan" if plan.size() > 1 else "explore"
	var plan_i := 1

	facts.append(_arrived(world, cur))
	var status := "explored"

	for _step in STEP_LIMIT:
		if _goal_met(world, cur, goal):
			facts.append({"t": "reached_goal", "c": cur})
			status = "reached_goal"
			break

		var p = null
		var nxt := ""
		if mode == "plan":
			if plan_i >= plan.size():
				if forced:
					status = "arrived"   # authored route is over
					break
				mode = "explore"   # the map ran out before the goal
			else:
				nxt = plan[plan_i]
				plan_i += 1
				p = world.get_passage(cur, nxt)
				if p == null:
					facts.append({"t": "no_passage", "a": cur, "b": nxt})
					mode = "explore"
		if mode == "explore":
			p = _choose_explore(world, cur, visited_edges, prefer, pmap)
			if p == null:
				facts.append({"t": "dead_end", "c": cur})
				status = "stuck"
				break
			nxt = World.other_end(p, cur)

		var step_cost: float = world.travel_cost(p)
		if used + step_cost > budget:
			facts.append({"t": "turned_back", "c": cur, "reason": "supplies"})
			status = "turned_back"
			break

		if p["hazard"] != null and not guided:
			var pp = _pmap_passage(pmap, cur, nxt)
			var prepared: bool = pp != null and pp.get("hazard", "") == p["hazard"]
			facts.append({"t": "hazard", "a": cur, "b": nxt, "kind": p["hazard"], "prepared": prepared})
			if not prepared:
				status = "injured"
				break

		used += step_cost
		visited_edges[World.edge_key(cur, nxt)] = true
		var ca: Dictionary = world.chambers[cur]
		var cb: Dictionary = world.chambers[nxt]
		facts.append({"t": "walked", "a": cur, "b": nxt, "kind": p["kind"], "length": float(p["length"]),
				"dx": int(cb["pos"][0]) - int(ca["pos"][0]), "dy": int(cb["pos"][1]) - int(ca["pos"][1]),
				"dl": int(cb["level"]) - int(ca["level"])})
		cur = nxt
		path.append(cur)
		facts.append(_arrived(world, cur))

		var ch: Dictionary = world.chambers[cur]
		if ch["hazard"] != null and not guided:
			var pc: Dictionary = pmap["chambers"].get(cur, {})
			var prepared_c: bool = pc.get("hazard", "") == ch["hazard"]
			facts.append({"t": "hazard", "c": cur, "kind": ch["hazard"], "prepared": prepared_c})
			if not prepared_c:
				status = "injured"
				break

	return {"status": status, "end": cur, "path": path, "used": used, "facts": facts,
			"planned": planned_cost(world, pmap, plan), "budget": budget}


## Cheapest route on the player's map, as an array of chamber ids starting at `from`.
## Empty when the goal is not on the map or not reachable on it.
static func plan_route(world: World, pmap: Dictionary, from: String, goal: Dictionary) -> Array:
	var chs: Dictionary = pmap.get("chambers", {})
	if not chs.has(from):
		return []
	var targets: Array = []
	match goal.get("type", "explore"):
		"chamber":
			if chs.has(goal["target"]):
				targets = [goal["target"]]
		"water":
			for id in chs:
				if chs[id].get("water", false):
					targets.append(id)
	if targets.is_empty():
		return []

	# Dijkstra over the drawn passages, using drawn lengths and kinds.
	var dist := {from: 0.0}
	var prev := {}
	var open := [from]
	var done := {}
	while not open.is_empty():
		var best_i := 0
		for i in open.size():
			if dist[open[i]] < dist[open[best_i]]:
				best_i = i
		var u: String = open[best_i]
		open.remove_at(best_i)
		if done.has(u):
			continue
		done[u] = true
		if u in targets:
			var route := [u]
			while prev.has(route[0]):
				route.push_front(prev[route[0]])
			return route
		for pp in pmap.get("passages", []):
			var v := ""
			if pp["a"] == u:
				v = pp["b"]
			elif pp["b"] == u:
				v = pp["a"]
			else:
				continue
			var tf: float = world.kinds.get(pp.get("kind", "corridor"), {"time_factor": 1.0})["time_factor"]
			var nd: float = dist[u] + float(pp.get("length", 0.0)) * tf
			if not dist.has(v) or nd < dist[v]:
				dist[v] = nd
				prev[v] = u
				open.append(v)
	return []


## When the goal is not on the map, travelers head for the best edge of the known world:
## a drawn chamber with more exits than drawn passages. "down" prefers the lowest one.
static func plan_to_frontier(world: World, pmap: Dictionary, from: String, prefer: String) -> Array:
	var chs: Dictionary = pmap.get("chambers", {})
	var best: Array = []
	var best_key := INF
	for id in chs:
		var drawn := 0
		for pp in pmap.get("passages", []):
			if pp["a"] == id or pp["b"] == id:
				drawn += 1
		if int(chs[id].get("exits", 0)) <= drawn:
			continue
		if chs[id].get("hazard", "") != "":
			continue
		var route := plan_route(world, pmap, from, {"type": "chamber", "target": id})
		if route.is_empty():
			continue
		var key := planned_cost(world, pmap, route)
		if prefer == "down":
			key += 1000.0 * float(chs[id].get("level", 0))
		if key < best_key:
			best_key = key
			best = route
	return best


static func planned_cost(world: World, pmap: Dictionary, route: Array) -> float:
	var total := 0.0
	for i in range(1, route.size()):
		var pp = _pmap_passage(pmap, route[i - 1], route[i])
		if pp == null:
			continue
		var tf: float = world.kinds.get(pp.get("kind", "corridor"), {"time_factor": 1.0})["time_factor"]
		total += float(pp.get("length", 0.0)) * tf
	return total


static func _pmap_passage(pmap: Dictionary, a: String, b: String):
	for pp in pmap.get("passages", []):
		if (pp["a"] == a and pp["b"] == b) or (pp["a"] == b and pp["b"] == a):
			return pp
	return null


static func _goal_met(world: World, cur: String, goal: Dictionary) -> bool:
	match goal.get("type", "explore"):
		"chamber":
			return cur == goal["target"]
		"water":
			var ch: Dictionary = world.chambers[cur]
			return ch["water"] and ch["hazard"] == null
	return false


static func _arrived(world: World, id: String) -> Dictionary:
	var ch: Dictionary = world.chambers[id]
	return {"t": "arrived", "c": id, "level": ch["level"], "water": ch["water"],
			"exits": world.passages_from(id).size()}


## When the map runs out, travelers explore: unwalked passages first, by preference.
static func _choose_explore(world: World, cur: String, visited_edges: Dictionary, prefer: String, pmap: Dictionary = {}):
	var drawn: Dictionary = pmap.get("chambers", {})
	var options: Array = []
	for p in world.passages_from(cur):
		var nb := World.other_end(p, cur)
		if visited_edges.has(World.edge_key(cur, nb)):
			continue
		if nb == "breach" or world.chambers[nb].has("jam_note"):
			continue   # nobody walks home while exploring; sealed doors stay shut
		options.append(p)
	if options.is_empty():
		return null
	options.sort_custom(func(x, y):
		# explorers want somewhere not already on the map
		var nx: bool = not drawn.has(World.other_end(x, cur))
		var ny: bool = not drawn.has(World.other_end(y, cur))
		if nx != ny:
			return nx
		var lx: int = world.chambers[World.other_end(x, cur)]["level"]
		var ly: int = world.chambers[World.other_end(y, cur)]["level"]
		if prefer == "down" and lx != ly:
			return lx < ly
		return float(x["length"]) < float(y["length"]))
	return options[0]
