# flavor_dose.gd — stirring flavoring into a tank of hard seltzer (fermenter after the yeast
# is done, or bright tank before the bubbles go in). Same picker as fruit and lactic acid.
class_name FlavorDose

const STEP_OZ_BBL := 0.1
const START_OZ_BBL := 0.5

## `bd` is the tank's batch_data; `done` runs after it's in.
static func open(host: Node, tank_name: String, bd: Dictionary, bbl: float, done: Callable) -> void:
	var fs = host.get_node_or_null("/root/FlavorSupplyState")
	var bl = host.get_node_or_null("/root/BrewLog")
	if fs == null or bbl <= 0.0:
		return
	var lots: Array = fs.lots()
	if lots.is_empty():
		return
	var step: float = STEP_OZ_BBL * bbl
	var oz_of := func(i: int, n: int) -> float: return minf(n * step, float(lots[i]["oz"]))
	var choices: Array = lots.map(func(l):
		var most := ceili(float(l["oz"]) / step - 0.001)
		return {"label": "%s %s\n%.0f oz on hand" % [l["name"], FlavorSupplyState.stars_text(float(l["star"])), float(l["oz"])],
			"max": most, "start": mini(most, roundi(START_OZ_BBL / STEP_OZ_BBL))})
	var blurb := "Start low, taste, then add more. You can't take it back out.\nMost seltzers land between 1 and 2.5 oz a barrel. In there now: %s." % Seltzer.dose_text(bd)
	if bl:
		var past: Array = bl.tasted_brews(str(bd.get("recipe_name", bd.get("beer_name", "")))).filter(func(b): return Seltzer.is_flavor_check(b["first_taste"]))
		if not past.is_empty():
			blurb += "\nLast time: %s. %s" % [past[0]["first_taste"]["dose"], Seltzer.clue(past[0]["first_taste"])]
	BrewAddPopup.open(host, "Add Flavoring — %s" % tank_name, blurb, choices,
		func(i: int, n: int) -> String: return "%.1f oz" % oz_of.call(i, n),
		func(i: int, n: int) -> String:
			var after := Seltzer.with_dose(bd, lots[i], oz_of.call(i, n), bbl)
			return "%.2f oz a barrel. In the tasting glass: %s\nNo color, no calories." % [oz_of.call(i, n) / bbl, Seltzer.taste_word(after)],
		func(i: int, n: int) -> void:
			var oz: float = oz_of.call(i, n)
			if not fs.take(str(lots[i]["key"]), float(lots[i]["star"]), oz):
				return
			var after := Seltzer.with_dose(bd, lots[i], oz, bbl)
			for k in ["flavor_profile", Seltzer.DOSES]:
				bd[k] = after[k]
			if bl:      # a bright tank has its own copy of the batch: keep the log's in step
				var logged: Dictionary = bl.get_batch(int(bd.get("brew_id", -1)))
				if not logged.is_empty():
					logged[Seltzer.DOSES] = bd[Seltzer.DOSES]
					logged["flavor_profile"] = bd["flavor_profile"]
					bl.update_batch(logged)
			done.call())
