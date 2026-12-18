# enzyme_report.gd
# Turns a brew's additive dose flags into human-readable "what it did / how to
# check it" lines for Tank Reads and the brew log. Pure/static — give it any brew
# dict (a fermentor/BBT batch_data or an active recipe) that carries the
# <id>_dosed / <id>_strength flags EnzymeDatabase writes.
class_name EnzymeReport

## One entry per DOSED additive on this brew:
## { brand, color, strength (0-1), effect (String), check (String) }.
static func dosed_entries(brew: Dictionary) -> Array:
	var out: Array = []
	for e in EnzymeDatabase.all_enzymes():
		var id: String = e["id"]
		if not brew.get(EnzymeDatabase.dosed_key(id), false):
			continue
		var s: float = EnzymeDatabase.brew_strength(brew, id)
		out.append({
			"brand": e["brand"],
			"color": String(e.get("color", "cccccc")),
			"strength": s,
			"effect": _effect_text(e, s),
			"check": _check_hint(id),
		})
	return out

## True if this brew has at least one additive dosed.
static func has_any(brew: Dictionary) -> bool:
	for e in EnzymeDatabase.all_enzymes():
		if brew.get(EnzymeDatabase.dosed_key(e["id"]), false):
			return true
	return false

## The concrete effect the game applied, in plain English + the number.
static func _effect_text(e: Dictionary, s: float) -> String:
	var eff: Dictionary = e.get("effect", {})
	match String(e["id"]):
		"aldc":
			return "Diacetyl production suppressed ~%.0f%% — the wort can't climb buttery." % (s * 100.0)
		"lauter_fast":
			var mult: float = lerpf(1.0, float(eff.get("stuck_mash_mult", 1.0)), s)
			return "Grain-bed damage cut to ~%.0f%% of normal — far less likely to stick." % (mult * 100.0)
		"extra_extract":
			return "Attenuation +%.1f pts → drier, lower final gravity, a bit more ABV." % (float(eff.get("attenuation_bonus", 0.0)) * s * 100.0)
		"thin_it":
			return "Extract boost up to +%.1f%% ABV (scales up with corn/rice/flaked adjuncts)." % (float(eff.get("extract_bonus", 0.0)) * s * 100.0)
		"flock_hard":
			return "Cone quality +%.0f%% → tighter trub cone, more/cleaner yeast to harvest." % (float(eff.get("cone_quality_bonus", 0.0)) * s * 100.0)
		"filter_eazy":
			var fmult: float = lerpf(1.0, float(eff.get("filter_pressure_mult", 1.0)), s)
			return "Filter pressure rise cut to ~%.0f%% — filters faster/safer, better yield." % (fmult * 100.0)
		"chill_guard":
			return "Clears chill haze (up to +%.0f clarity pts of any haze penalty) − ~%.1f foam pts." % [float(eff.get("clarity_refund_pts", 0.0)) * s, float(eff.get("foam_cost_pts", 0.0)) * s]
		"fresh_lock":
			return "Fresh window +%.0f%% → the beer sheds freshness points more slowly." % (float(eff.get("shelf_extend", 0.0)) * s * 100.0)
	return "Dosed."

## Where the player can SEE the effect confirmed in-game.
static func _check_hint(id: String) -> String:
	match id:
		"aldc":
			return "Check: Tank Reads → Diacetyl should stay Clean; skip it and it climbs during cold phases."
		"lauter_fast":
			return "Check: the Lauter screen → fewer or no stuck-mash events, bed health holds."
		"extra_extract":
			return "Check: Tank Reads → final gravity (°P) finishes lower / ABV a touch higher than the recipe target."
		"thin_it":
			return "Check: Tank Reads → ABV ends higher, most noticeably on corn/rice adjunct beers."
		"flock_hard":
			return "Check: the Whirlpool results panel → higher Cone Quality % and Yield %."
		"filter_eazy":
			return "Check: during the filter run → the pressure gauge climbs more slowly, fewer blowouts."
		"chill_guard":
			return "Check: the finished Quality score → clarity penalty is refunded, with a small foam cost baked in."
		"fresh_lock":
			return "Check: the Quality score's Freshness holds up longer as days-since-packaged grows."
	return ""
