# spirit_blend.gd — how a blend of spirits comes out (the Blending Vat, user 12-28).
#
# A blend is a list of parts, one per barrel or jar lot poured in:
#   { style, star, quarts, proof, oak (0-1), aged, days (-1 = nobody knows), size_gal (0 = jars),
#     flavor (SpiritFlavor) }
# Every quart counts the same, so the stars start at the average of the parts. A good blend then
# earns up to one star more than that: young with old, more flavors than any one barrel has, balanced oak.
# A musty or harsh barrel already lost its star (CaveAging.aged_star), so it pulls the average down.
class_name SpiritBlend

const AGES := 0.4             # young and old barrels together
const FLAVORS := 0.25         # more flavors than any one part has
const OAK := 0.35             # neither thin nor woody
const AGES_APART := 30        # days between the youngest and the oldest barrel
const OAK_LOW := 0.4
const OAK_HIGH := 0.75
const MIN_SHARE := 0.1        # a splash doesn't count toward a bonus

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

## { quarts, style, star, points, average, proof, oak, youngest, flavor, bonuses: [{ label, pts, got }] },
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
	var most_notes := 0
	for p in parts:
		var share := float(p.quarts) / float(quarts)
		stars += float(p.star) * share
		proof += float(p.proof) * share
		oak += float(p.oak) * share
		most_notes = maxi(most_notes, SpiritFlavor.notes_in(p.flavor))
		if int(p.size_gal) > 0:
			by_age[int(p.days)] = float(by_age.get(int(p.days), 0.0)) + share
	var ages: Array = by_age.keys().filter(func(k): return by_age[k] >= MIN_SHARE - 0.001)
	var flavor := SpiritFlavor.mix(parts)
	var notes := SpiritFlavor.notes_in(flavor)
	var bonuses := [
		{"label": "Young and old barrels together", "pts": AGES, "got": ages.size() > 1 and int(ages.max()) - int(ages.min()) >= AGES_APART},
		{"label": "More flavors (%d) than any one barrel (%d)" % [notes, most_notes], "pts": FLAVORS, "got": notes > most_notes},
		{"label": "Balanced oak (%d to %d%%)" % [roundi(OAK_LOW * 100.0), roundi(OAK_HIGH * 100.0)], "pts": OAK, "got": oak >= OAK_LOW and oak <= OAK_HIGH},
	]
	var points := stars
	for b in bonuses:
		if b.got:
			points += float(b.pts)
	return {"quarts": quarts, "style": style_of(parts), "star": clampi(int(floor(points + 0.001)), 1, 5), "points": minf(points, 5.0),
			"average": stars, "proof": proof, "oak": oak, "youngest": int(by_age.keys().min()) if not by_age.is_empty() else -1, "bonuses": bonuses, "flavor": flavor}

# ── Percentages ──────────────────────────────────────────────────────────────
# `shares` = { source id: percent }, always 100 together.

## Give one source `pct`. The others make room, keeping their balance with each other.
static func set_share(shares: Dictionary, id: String, pct: float) -> Dictionary:
	var rest := 0.0
	for k in shares:
		if k != id:
			rest += float(shares[k])
	if rest <= 0.0:
		return {id: 100.0} if pct > 0.0 else {}
	var out := {}
	for k in shares:
		if k != id and pct < 100.0:
			out[k] = float(shares[k]) * (100.0 - pct) / rest
	if pct > 0.0:
		out[id] = pct
	return out

## The most quarts that can be made at these shares before a source or the vat runs out.
static func max_batch(shares: Dictionary, have: Dictionary, room: int) -> int:
	var most := float(room)
	for k in shares:
		most = minf(most, float(have.get(k, 0)) * 100.0 / float(shares[k]))
	return int(floor(most + 0.001)) if not shares.is_empty() else 0

## Whole quarts from each source for a batch: { id: quarts }, adding up to `batch`.
static func split(shares: Dictionary, batch: int) -> Dictionary:
	var out := {}
	var left := batch
	for k in shares:
		out[k] = int(floor(batch * float(shares[k]) / 100.0 + 0.001))
		left -= out[k]
	var order: Array = shares.keys()
	order.sort_custom(func(a, b): return batch * float(shares[a]) / 100.0 - out[a] > batch * float(shares[b]) / 100.0 - out[b])
	for i in left:
		out[order[i % order.size()]] += 1
	return out
