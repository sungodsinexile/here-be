extends RefCounted
## Each correspondent's one consistent way of being wrong about space.
## report() turns a true fact into what that person writes down, or null if they leave it out.
## Walked facts carry "days" (as the person reckons them) and "dx", "dy", "dl" (as they describe the way).
##   Oriel     reliable. The anchor.
##   Tamsin    counts every stair as two days, because she climbs slowly.
##   Pim       mixes up east and west. Always right about what connects to what.
##   Dace      accurate, but never mentions the stair between the Watch Post and the Lamp Shrine.
##   Stranger  accurate, but names directions after landmarks.


static func report(fact: Dictionary, who: String):
	var r := fact.duplicate()
	r["by"] = who
	if fact["t"] != "walked":
		if who == "pim" and r["t"] == "arrived":
			r["size_word"] = "huge"
		return r
	var days: int = int(fact["length"])
	match who:
		"tamsin":
			days += absi(int(fact["dl"]))
		"pim":
			r["dx"] = -int(fact["dx"])
		"dace":
			if _is_secret(fact):
				return null
	r["days"] = days
	return r


static func _is_secret(fact: Dictionary) -> bool:
	var pair := [fact["a"], fact["b"]]
	return "watch_post" in pair and "lamp_shrine" in pair
