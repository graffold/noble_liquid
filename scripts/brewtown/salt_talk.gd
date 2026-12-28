# salt_talk.gd — what the valley's brewers tell you about brewing salts (user 12-28).
#
# How much they say depends on how they feel about you (BrewerRelations tiers):
#   • Cold or worse    — no numbers at all.
#   • Neutral / Warm   — the full safe range for the beer.
#   • Friend           — a smaller range, around what they brew with.
#   • Close            — "I had success at 125 ppm", with the color of their beer.
# For a barrel-aged stout they talk about its days in the barrel.
# Breweries off the council have no standing with you, so they give the full range.
# A quick sour gets its last points from the sourness, so there they talk pH instead (SourFinish).
# The three on plain town water (no salt_miss in NpcBreweryCatalog) don't bother with salts.
# The numbers are the ones they really brew with, so a brewer who is a bit off tells you a bit off.
# Asked on a brewer's page (BrewersScreen) and on the FEST tour (FestDay.ask); what you hear goes
# in the Brewer's Notebook.
class_name SaltTalk

const BR := preload("res://scripts/progression/brewer_relations.gd")
const FRIEND_HALF := 0.2      # a friend's range: this share of the safe range each side
const STYLES_SHOWN := 8
const PH := "ph"              # stands in for the salt when they talk about a sour…
const DAYS := "days"          # …or a stout in the barrel

const PLAIN := {
	"mostly_water": "\"Salts? At two million barrels a year? It comes out of the town pipe and it goes in the kettle. We don't bother.\"",
	"somebody_elses": "\"Nobody's label asks for salts, so nobody pays for salts. Town water, straight in.\"",
	"tap_and_copy": "\"Head office doesn't list salts, so I don't add salts. Forty locations, same tap water.\"",
}
const COLD := ["\"My salts are my business.\"", "\"Why would I tell you that?\"", "\"Buy a bag and find out, same as I did.\""]
## How each brewer starts the answer.
const VOICE := {
	"local_twist": "It's on the whiteboard, same dose every batch.",
	"science_beyond": "I measure the water, then I dose. Every single time.",
	"neon_bee": "People think it's the hops. It's the water, man.",
	"dock_dunkel": "A small spoon, never a shovel.",
	"shift_change": "I'm no chemist, but this works for me.",
	"multiple_of_sins": "Took me years to stop guessing at this one.",
	"single_cell_sharks": "Nobody posts about salts. Everybody should.",
	"moon_lit_path": "You season a sauce, so season your water.",
	"lonely_cloud": "My well does half of it. I do the rest.",
	"dangerous_irresponsible": "Quietly, and not much. You can't take it back out.",
	"some_last_name": "Town water gives you a blank page. Salts are the pencil.",
	"velvet_rope": "This isn't on the tour, but all right.",
	"quiet_hours": "The abbeys had their wells. We have a small scale.",
	"barn_again": "I eyeball it some, I'll be honest.",
	"odd_chirping": "I wrote it down somewhere. Oh, here, on the egg carton.",
	"small_batch_big_talk": "I go heavy. Everyone says I go too heavy.",
}

static func uses_salts(b: Dictionary) -> bool:
	return b.has("salt_miss")

## The beers they can talk about: their house beer, the FESTs they care about, then their best.
static func styles_for(b: Dictionary) -> Array:
	if not uses_salts(b):
		return []
	var pride := {str(b.get("house_beer", "")): 99.0}
	for f in CupsFestsDatabase.all_fests():
		for s in f.styles:
			pride[s] = maxf(float(pride.get(s, 0.0)), float((b.get("sig", {}) as Dictionary).get(f.event_name, 0.0)))
	var rows: Array = []
	for st in BeerStyleDatabase.all_styles():
		var n: String = st.style_name
		var knack := float((b.get("aff", {}) as Dictionary).get(StyleSimilarity.family_of(n), 0.0))
		if knack >= 3.0 and (talks_ph(n) or talks_barrel(n) or not NpcBreweryCatalog.salts_for(b, n).is_empty()):
			rows.append([n, float(pride.get(n, 0.0)) * 100.0 + float(NpcBreweryCatalog.beer_rating(b, "", n)["score"])])
	rows.sort_custom(func(x, y): return x[1] > y[1] if x[1] != y[1] else x[0] < y[0])
	return rows.slice(0, STYLES_SHOWN).map(func(r): return r[0])

## How they feel about you: a BrewerRelations tier. No standing (off the council) = Neutral.
static func tier_of(b: Dictionary) -> int:
	var rel = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("BrewerRelations")
	if rel == null or not bool(b.get("council", false)):
		return BR.Tier.NEUTRAL
	return rel.get_tier(str(b["brewer"]))

## A quick sour: they talk about its pH, not salts.
static func talks_ph(style: String) -> bool:
	return SourBeer.is_sour_style(style) and style != "Barrel-Aged Sour"

static func talks_barrel(style: String) -> bool:
	return style == SourFinish.BARREL_STOUT

## What they'd say about one style: { salt, lo, hi, srm }, ppm in the finished beer (or its pH). lo == hi for
## a close friend's own number; {} when they won't say, or don't use salts.
static func numbers(b: Dictionary, style: String, tier: int) -> Dictionary:
	var r := BrewSalts.range_for(style)
	var dose := NpcBreweryCatalog.salts_for(b, style)
	var sour := talks_ph(style)
	var barrel := talks_barrel(style)
	if tier < BR.Tier.NEUTRAL or not uses_salts(b) or (not sour and not barrel and (r.is_empty() or dose.is_empty())):
		return {}
	if sour:
		r = {"salt": PH, "lo": SourBeer.SOUR_LOW, "hi": SourBeer.SOUR_HIGH}
	elif barrel:
		r = {"salt": DAYS, "lo": float(SourFinish.MONTHS_BEST[0]), "hi": float(SourFinish.MONTHS_BEST[1])}
	var lo: float = r["lo"]
	var hi: float = r["hi"]
	var mine := 0.0
	if sour:
		mine = NpcBreweryCatalog.sour_facts(b, style)["beer_ph"]
	elif barrel:
		mine = NpcBreweryCatalog.sour_facts(b, style)["oak_days"]
	else:
		mine = float(dose[r["salt"]]) + BrewSalts.water_ppm(r["salt"], str(b.get("water", "city")))
	if tier >= BR.Tier.CLOSE:
		lo = mine
		hi = mine
	elif tier >= BR.Tier.FRIEND:
		var half := (hi - lo) * FRIEND_HALF
		lo = maxf(lo, mine - half)
		hi = minf(hi, mine + half)
	var step := 0.05 if sour else float(BrewSalts.STEP_PPM)
	return {"salt": r["salt"], "lo": snappedf(lo, step), "hi": snappedf(hi, step), "srm": NpcBreweryCatalog.style_srm(style)}

## Their answer, in quotes.
static func line(b: Dictionary, style: String, tier: int) -> String:
	if not uses_salts(b):
		return str(PLAIN.get(str(b.get("id", "")), "\"We don't bother with salts.\""))
	if tier < BR.Tier.NEUTRAL:
		return COLD[hash(str(b.get("id", ""))) % COLD.size()]
	var n := numbers(b, style, tier)
	if n.is_empty():
		return "\"For %s? My water already has enough in it.\"" % style
	if n["salt"] == PH:
		var ph := "For %s, sour it to somewhere between pH %.1f and %.1f." % [style, n["lo"], n["hi"]]
		if n["lo"] == n["hi"]:
			ph = "I had success at pH %.2f in my %s. The sweeter yours is, the more sour it can be." % [n["lo"], style]
		elif tier >= BR.Tier.FRIEND:
			ph = "For %s I stay between pH %.2f and %.2f. The sweeter it is, the lower I go." % [style, n["lo"], n["hi"]]
		return "\"%s\"" % ph
	if n["salt"] == DAYS:
		var barrel := "For %s, leave it in the barrel %d to %d days, out of the damp and the draft." % [style, n["lo"], n["hi"]]
		if n["lo"] == n["hi"]:
			barrel = "I had success at %d days in the barrel with my %s. The stronger yours is, the more wood it can take." % [n["lo"], style]
		elif tier >= BR.Tier.FRIEND:
			barrel = "For %s I leave it in the barrel %d to %d days, out of the damp and the draft." % [style, n["lo"], n["hi"]]
		return "\"%s\"" % barrel
	var salt := BrewSalts.short_name(n["salt"]).to_lower()
	var said := "For %s, keep the %s between %d and %d ppm, counting what's in your water." % [style, salt, n["lo"], n["hi"]]
	if n["lo"] == n["hi"]:
		said = "I had success at %d ppm of %s in my %s, counting what's in the water. Mine's SRM %d, so move it if yours is a different color." % [n["lo"], salt, style, roundi(n["srm"])]
	elif tier >= BR.Tier.FRIEND:
		said = "For %s I stay between %d and %d ppm of %s, counting what's in the water." % [style, n["lo"], n["hi"], salt]
	return "\"%s %s\"" % [str(VOICE.get(str(b.get("id", "")), "")), said]

## Ask them: returns the answer, and writes any numbers in the Brewer's Notebook.
static func ask(b: Dictionary, style: String) -> String:
	var tier := tier_of(b)
	var n := numbers(b, style, tier)
	var nb = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("BrewersNotebook")
	if nb and not n.is_empty():
		nb.note_salt_tip(style, str(b["brewer"]), n)
	return line(b, style, tier)
