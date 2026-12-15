extends RefCounted
## Turns one expedition's reported facts into a letter in the correspondent's voice.
## Facts must already have passed through correspondents.gd report().

const World = preload("res://scripts/sim/world.gd")

var world: World
var books: Dictionary = {}
var global_used: Dictionary = {}   # who -> {template: true}, so phrasing rotates across the whole game
var _global: Dictionary = {}


func _init(w: World) -> void:
	world = w
	var f := FileAccess.open("res://data/phrasebooks.json", FileAccess.READ)
	books = JSON.parse_string(f.get_as_text())


## facts: this expedition's reported facts. pmap: the map the travelers carried.
## seen: chamber ids anyone has already described in an earlier letter (updated here).
func compose(facts: Array, who: String, seed_text: String, pmap: Dictionary = {},
		seen: Dictionary = {}, postscript: String = "") -> String:
	var book: Dictionary = books[who]
	var firsts: Dictionary = books["first_sight"].get(who, {})
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_text)
	var used := {}
	if not global_used.has(who):
		global_used[who] = {}
	_global = global_used[who]
	var lines: Array = [_pick(book["opening"], rng, used)]
	var map_chs: Dictionary = pmap.get("chambers", {})
	var held_from := ""
	var held_to := ""

	for f in facts:
		var t: String = f["t"]
		# Legs that match the carried map are summarized, not repeated.
		if t == "walked":
			var pp = _map_passage(pmap, f["a"], f["b"])
			if pp != null:
				var drawn := int(pp.get("length", 0.0))
				if drawn == int(f["length"]):
					if held_from == "":
						held_from = f["a"]
					held_to = f["b"]
					continue
				_flush_held(lines, book, rng, used, who, held_from, held_to)
				held_from = ""
				lines.append(_fill(_pick_or(book["map_wrong"], "", rng, used), {
					"from": _name(f["a"], who), "to": _name(f["b"], who),
					"dist": days_words(int(f["days"]), who), "mapdays": days_words(drawn, who)}))
				continue
		if t == "arrived" and map_chs.has(f["c"]):
			continue
		_flush_held(lines, book, rng, used, who, held_from, held_to)
		held_from = ""

		match t:
			"walked":
				var kind: String = book["kind_words"][f["kind"]]
				lines.append(_fill(_pick_or(book["walked"], book.get("fallback_walked", ""), rng, used), {
					"from": _name(f["a"], who), "to": _name(f["b"], who),
					"dir": direction_words(f, who), "kind": kind, "kind_cap": _cap(kind)}))
			"arrived":
				var c: String = f["c"]
				if c == "breach":
					continue
				if not seen.has(c) and firsts.has(c):
					lines.append(firsts[c])
				seen[c] = true
				lines.append(_fill(_pick_or(book["arrived_new"], book.get("fallback_arrived", ""), rng, used),
						{"to": _name(c, who), "exits": str(f["exits"])}))
				if f["water"] and world.chambers[c]["hazard"] == null:
					lines.append(_pick(book["water"], rng, used))
			"hazard":
				var hz: String = books["hazard_words"][f["kind"]]
				var key := "hazard_prepared" if f["prepared"] else "hazard_unprepared"
				lines.append(_fill(_pick(book[key], rng, used), {"hazard": hz, "hazard_cap": _cap(hz)}))
			"no_passage":
				lines.append(_fill(_pick(book["no_passage"], rng, used), {"from": _name(f["a"], who), "to": _name(f["b"], who)}))
			"turned_back":
				lines.append(_fill(_pick(book["turned_back"], rng, used), {"from": _name(f["c"], who)}))
			"reached_goal":
				lines.append(_fill(_pick(book["reached_goal"], rng, used), {"to": _name(f["c"], who)}))
			"refused":
				lines.append(_pick(book["refused"], rng, used))
	_flush_held(lines, book, rng, used, who, held_from, held_to)

	if postscript != "":
		lines.append(postscript)
	lines.append("")
	lines.append(_pick(book["closing"], rng, used))
	lines.append(book["signature"])
	return _tidy("\n".join(lines))


func _flush_held(lines: Array, book: Dictionary, rng: RandomNumberGenerator, used: Dictionary,
		who: String, from_id: String, to_id: String) -> void:
	if from_id == "":
		return
	lines.append(_fill(_pick(book["known_route"], rng, used), {"from": _name(from_id, who), "to": _name(to_id, who)}))


static func _map_passage(pmap: Dictionary, a: String, b: String):
	for pp in pmap.get("passages", []):
		if (pp["a"] == a and pp["b"] == b) or (pp["a"] == b and pp["b"] == a):
			return pp
	return null


## A chamber's name as this correspondent writes it. Unnamed player chambers have no true name.
func chamber_name(id: String, who: String) -> String:
	if who == "stranger" and books["stranger"]["names"].has(id):
		return books["stranger"]["names"][id]
	if not world.chambers.has(id):
		return "the place you marked with a question"
	return world.chambers[id]["name"]


func _name(id: String, who: String) -> String:
	return chamber_name(id, who)


func days_words(n: int, who: String) -> String:
	if books[who].get("digits", false):
		return "%d day%s" % [n, "" if n == 1 else "s"]
	if n == 1:
		return "a day"
	return "%s days" % _number_word(n)


## The way from one place to the next, in this person's words: "down a stair, then a day east and a day north".
func direction_words(f: Dictionary, who: String) -> String:
	var book: Dictionary = books[who]
	var c: Dictionary = book.get("compass", {"east": "east", "west": "west", "north": "north", "south": "south"})
	var parts: Array = []
	var dx: int = f.get("dx", 0)
	var dy: int = f.get("dy", 0)
	var dl: int = f.get("dl", 0)
	if dx != 0:
		parts.append("%s %s" % [days_words(absi(dx), who), c["east"] if dx > 0 else c["west"]])
	if dy != 0:
		parts.append("%s %s" % [days_words(absi(dy), who), c["south"] if dy > 0 else c["north"]])
	var flat := " and ".join(parts)
	if dl == 0:
		return flat
	var updown := "down" if dl < 0 else "up"
	var climb := ""
	if who == "tamsin":
		climb = book["stair"].replace("{updown}", updown).replace("{n}", days_words(absi(dl) * 2, who))
	elif f.get("kind", "") == "shaft":
		climb = "%s a shaft" % updown
	else:
		climb = "%s a stair" % updown
	if flat == "":
		return "straight " + climb
	return climb + ", then " + flat


static func _wicks(w: float) -> String:
	var whole := int(floor(w))
	var frac := w - whole
	var frac_word := ""
	if is_equal_approx(frac, 0.25):
		frac_word = "a quarter"
	elif is_equal_approx(frac, 0.5):
		frac_word = "a half"
	elif is_equal_approx(frac, 0.75):
		frac_word = "three quarters"
	if whole == 0:
		if frac_word == "":
			return "hardly any oil at all"
		return ("half a wick" if frac_word == "a half" else frac_word + " of a wick")
	var whole_word := "a wick" if whole == 1 else "%s wicks" % _number_word(whole)
	return whole_word if frac_word == "" else "%s and %s" % [whole_word, frac_word]


static func _number_word(n: int) -> String:
	var words := ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
	return words[n] if n >= 0 and n < words.size() else str(n)


func _pick(options: Array, rng: RandomNumberGenerator, used: Dictionary = {}) -> String:
	return _pick_or(options, options[0] if not options.is_empty() else "", rng, used)


## Picks a template not yet used in this letter; once all are used, returns the fallback
## (or, with no fallback, repeats one).
func _pick_or(options: Array, fallback: String, rng: RandomNumberGenerator, used: Dictionary) -> String:
	var fresh: Array = []
	for o in options:
		if not used.has(o) and not _global.has(o):
			fresh.append(o)
	if fresh.is_empty():
		# everything has been said somewhere in the game; forget the oldest and allow repeats across letters
		for o in options:
			_global.erase(o)
			if not used.has(o):
				fresh.append(o)
	if fresh.is_empty():
		if fallback != "":
			return fallback
		fresh = options
	var choice: String = fresh[rng.randi_range(0, fresh.size() - 1)]
	used[choice] = true
	_global[choice] = true
	return choice


static func _cap(text: String) -> String:
	return text if text.is_empty() else text[0].to_upper() + text.substr(1)


## Small grammar fixes: lowercase "The" inside sentences, singular "1 ways".
static func _tidy(text: String) -> String:
	var re := RegEx.new()
	re.compile("(?<=[a-z,] )The ")
	text = re.sub(text, "the ", true)
	for pair in [[" 1 ways", " one way"], [" 1 exits", " one exit"], ["\n1 ways", "\nOne way"], [". one way", ". One way"]]:
		text = text.replace(pair[0], pair[1])
	return text


static func _fill(template: String, values: Dictionary) -> String:
	var out := template
	for k in values:
		out = out.replace("{" + k + "}", values[k])
	if out.length() > 0:
		out = out[0].to_upper() + out.substr(1)
	return out
