# spirit_blend.gd — how a blend of spirits comes out (the Marrying Vat, user 12-28).
#
# A blend is a list of parts, one per barrel or jar lot poured in:
#   { style, star, quarts, proof, oak (0-1), aged, days (-1 = nobody knows), size_gal (0 = jars) }
# Every quart counts the same, so the stars start at the average of the parts. A good blend then
# earns up to one star more than that: young with old, small barrels with big, balanced oak.
# A musty or harsh barrel already lost its star (CaveAging.aged_star), so it pulls the average down.
class_name SpiritBlend

const AGES := 0.4             # young and old barrels together
const SIZES := 0.25           # small and big barrels together
const OAK := 0.35             # neither thin nor woody
const AGES_APART := 30        # days between the youngest and the oldest barrel
const OAK_LOW := 0.4
const OAK_HIGH := 0.75
const MIN_SHARE := 0.1        # a splash doesn't count toward a bonus
const MARRY_DAYS := 7         # bottled sooner, the blend is rough
const ROUGH_STARS := 1

## Vodka and gin are made to be clear, so they stay out of the oak.
static func allowed(style: String) -> bool:
	return style.begins_with("aged_") or CaveAging.ageable(style)

static func _base(style: String) -> String:
	return style.trim_prefix("aged_")

static func _family(style: String) -> String:
	if style in Moonshine.CAVE_WATER_STYLES or style == "blended_whiskey":
		return "blended_whiskey"
	if style in Moonshine.BRANDY_FOR.values() or style == "blended_fruit":
		return "blended_fruit"
	return "house_blend"

## What it may be called. The youngest part counts: one jar that never saw a barrel and none of it is
## barrel-aged.
static func style_of(parts: Array) -> String:
	var style := _base(str(parts[0].style))
	var aged := true
	for p in parts:
		var s := _base(str(p.style))
		if s != style:
			style = _family(s) if _family(s) == _family(style) else "house_blend"
		aged = aged and bool(p.aged)
	return ("aged_" if aged else "") + style

## { quarts, style, star, points, average, proof, oak, youngest, bonuses: [{ label, pts, got }] },
## {} when there's nothing in it.
static func taste(parts: Array) -> Dictionary:
	var quarts := 0
	for p in parts:
		quarts += int(p.quarts)
	if quarts <= 0:
		return {}
	var stars := 0.0
	var proof := 0.0
	var oak := 0.0
	var by_age := {}
	var by_size := {}
	for p in parts:
		var share := float(p.quarts) / float(quarts)
		stars += float(p.star) * share
		proof += float(p.proof) * share
		oak += float(p.oak) * share
		if int(p.size_gal) > 0:
			by_age[int(p.days)] = float(by_age.get(int(p.days), 0.0)) + share
			by_size[int(p.size_gal)] = float(by_size.get(int(p.size_gal), 0.0)) + share
	var ages: Array = by_age.keys().filter(func(k): return by_age[k] >= MIN_SHARE - 0.001)
	var sizes: Array = by_size.keys().filter(func(k): return by_size[k] >= MIN_SHARE - 0.001)
	var bonuses := [
		{"label": "Young and old barrels together", "pts": AGES, "got": ages.size() > 1 and int(ages.max()) - int(ages.min()) >= AGES_APART},
		{"label": "Small and big barrels together", "pts": SIZES, "got": sizes.size() > 1},
		{"label": "Balanced oak (%d to %d%%)" % [roundi(OAK_LOW * 100.0), roundi(OAK_HIGH * 100.0)], "pts": OAK, "got": oak >= OAK_LOW and oak <= OAK_HIGH},
	]
	var points := stars
	for b in bonuses:
		if b.got:
			points += float(b.pts)
	return {"quarts": quarts, "style": style_of(parts), "star": clampi(int(floor(points + 0.001)), 1, 5), "points": minf(points, 5.0),
			"average": stars, "proof": proof, "oak": oak, "youngest": int(by_age.keys().min()) if not by_age.is_empty() else -1, "bonuses": bonuses}
