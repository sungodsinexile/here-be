extends RefCounted
## Each correspondent's consistent way of being wrong.
## report() turns a true fact into what that person writes down, or null if they leave it out.
## The "value" field is the number as written; "unit" says what it is measured in.
## Letter templates (data/phrasebooks.json) turn these into prose.

const ORIEL_PACE_M := 0.6        # her real stride; the Commons standard pace is 0.75 m
const WICK_M := 100.0            # one wick of lamp oil walks about 100 m on the flat
const FAN_BREATH_M := 30.0       # the Stranger's unit: distance walked in one turn of the long fan


static func report(fact: Dictionary, who: String):
	var r := fact.duplicate()
	r["by"] = who
	if fact["t"] != "walked":
		return _report_other(r, who)
	var length: float = fact["length"]
	match who:
		"oriel":
			r["value"] = roundi(length / ORIEL_PACE_M)
			r["unit"] = "paces"
		"tamsin":
			var factor := 1.0 if fact["kind"] == "corridor" else 2.0   # slow on stairs, so she thinks they are long
			r["value"] = snappedf(length * factor / WICK_M, 0.25)
			r["unit"] = "wicks"
		"pim":
			r["value"] = null
			r["unit"] = "vague"
			r["vague"] = "not far" if length < 50 else ("a long way" if length < 90 else "forever")
		"dace":
			if _is_secret(fact):
				return null   # he never mentions the stair that leads to where he hides
			r["value"] = snappedf(length, 5.0)
			r["unit"] = "meters"
		"stranger":
			r["value"] = roundi(length / FAN_BREATH_M)
			r["unit"] = "fan_breaths"
		_:
			r["value"] = length
			r["unit"] = "meters"
	return r


static func _report_other(r: Dictionary, who: String):
	if who == "pim" and r["t"] == "arrived":
		r["size_word"] = "huge"   # every big room is huge to Pim
	return r


static func _is_secret(fact: Dictionary) -> bool:
	var pair := [fact["a"], fact["b"]]
	return "watch_post" in pair and "lamp_shrine" in pair
