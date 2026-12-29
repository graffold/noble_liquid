# sour_finish.gd — the last 5 points of a sour beer (user 12-28).
#
# Other beers get them from the perfect salt dose (BrewSalts). Salts do nothing for a sour, so it
# earns them its own way, on the same ladder (BeerQualityCalculator: 94 without, 95+ dialled in):
#
#   QUICK SOURS   (soured in the mash or with lactic acid)
#     Sourness     every style has its own perfect pH, and a sweeter beer can carry more acid
#     Fruit        with fruit in it: the beer is as sweet as the fruit (SourBeer.fruit_match)
#   BARREL SOURS  (anything from the Sour Warehouse)
#     Age          best at about 1½ to 2 years; a blend counts the average of its beers
#     Wood         the darker the beer, the more wood it can take
#     Spot         how much air got in: a rack that's a little high and dry, not a hot corner
#     Blend        young with old, and more flavors than any one barrel has
#
#   BARREL STOUTS (a Barrel-Aged Stout, BeerBarrels: in the cave or on a brewery rack)
#     Time         best at 4 to 8 months in the barrel
#     Wood         the stronger the beer, the more wood it can take
#     Spot         neither damp nor in a dry draft
#     Last fill    a barrel that held a spirit wins back up to a point of what those three lost
#
# check() scores a beer and says what's off; a brewery that doesn't care about the last points
# can ignore all of it and still sell a good sour.
class_name SourFinish

const BONUS := 5.0

# ── Quick sours ──────────────────────────────────────────────────────────────
## The perfect pH of a dry one.
const PH_AIM := {"Berliner Weisse": 3.2, "American Sour (Kettle Sour)": 3.3, "Fruited Sour": 3.4, "Gose": 3.5}
const PH_AIM_OTHER := 3.4
const PH_DRY_FG := 3.0        # °P. Above this…
const PH_PER_PLATO := 0.02    # …each °P of sweetness wants this much more acid
const PH_PERFECT := 0.05      # this close is perfect (the kettle goes in steps of 0.1)
const PH_MISS := 0.1          # this much further off earns nothing
const FRUIT_SHARE := 0.4      # of the points, once there's fruit in it

# ── Barrel sours ─────────────────────────────────────────────────────────────
const PTS := {"age": 1.0, "wood": 1.5, "spot": 1.0, "blend": 1.5}
const AGE_BEST := [480.0, 728.0]      # sour age in days
const AGE_MISS := 150.0
const WOOD_PALE := 0.38               # the wood note at SRM 3…
const WOOD_DARK := 0.55               # …and at SRM 20
const WOOD_PERFECT := 0.04
const WOOD_MISS := 0.2
const AIR_BEST := 0.28                # oxygen over the beer's life (BarrelPallet.sour_o2)
const AIR_PERFECT := 0.03
const AIR_MISS := 0.12
const BLEND_FULL := 0.11              # SourBlendTank's bonus that counts as a perfect blend
const BLEND_LIFT := 50.0              # …and what blending adds below 94 (points per 1.0 of bonus)

# ── Barrel stouts ────────────────────────────────────────────────────────────
const BARREL_STOUT := "Barrel-Aged Stout"
const STOUT_PTS := {"months": 1.5, "oak": 2.0, "cellar": 1.5}
const MONTHS_BEST := [120, 240]       # days in the barrel
const MONTHS_MISS := 90.0
const OAK_MILD := 0.5                 # share of the oak it takes at 10% alcohol…
const OAK_BIG := 0.7                  # …and at 15%
const OAK_PERFECT := 0.04
const OAK_MISS := 0.25
const CELLAR_PERFECT := 0.1           # share of its time somewhere damp or dry
const CELLAR_MISS := 0.9
const SPIRIT_LIFT := 1.0              # never past BONUS: it helps, but it can't replace the rest

## What a drinker notices: [too little, too much].
const TASTE := {
	"sour": ["it could be more sour", "it's a bit too sour"],
	"fruit": ["it's too dry for the fruit", "it's too sweet for the fruit"],
	"age": ["it's still young", "it's getting too old"],
	"wood": ["it could take more wood", "there's too much wood"],
	"spot": ["it wants a higher, drier spot", "its spot was too hot and dry"],
	"blend": ["a mix of different barrels, young and old, would give it more depth", ""],
	"months": ["it's still young", "it was in the barrel too long"],
	"oak": ["it could take more wood", "there's too much wood"],
	"cellar": ["it tastes of the damp cave", "the barrel dried out and let in too much air"],
}
const NAMES := {"sour": "Sourness", "fruit": "Fruit and sweetness", "age": "Age", "wood": "Wood", "spot": "Barrel spot", "blend": "Blend", "months": "Time in the barrel", "oak": "Wood", "cellar": "Barrel spot", "spirit": "What the barrel held"}

## Does this beer get its last points here (and not from salts)?
static func applies(style: String, sour_age: float = -1.0) -> bool:
	return sour_age >= 0.0 or style == BARREL_STOUT or SourBeer.is_sour_style(style)

static func perfect_ph(style: String, fg: float) -> float:
	var sweet := maxf(fg - PH_DRY_FG, 0.0) * PH_PER_PLATO
	return clampf(float(PH_AIM.get(style, PH_AIM_OTHER)) - sweet, SourBeer.SOUR_LOW, SourBeer.SOUR_HIGH)

static func perfect_wood(srm: float) -> float:
	return lerpf(WOOD_PALE, WOOD_DARK, clampf((srm - 3.0) / 17.0, 0.0, 1.0))

## The share of a barrel's oak a stout this strong wants.
static func perfect_oak(abv: float) -> float:
	return lerpf(OAK_MILD, OAK_BIG, clampf((abv - 10.0) / 5.0, 0.0, 1.0))

## How the beer did: { pts, parts: [{ key, got (0-1), max, say }] }, say = "low" / "high" / "right".
## `d` = its batch_data. Beers of other styles get { pts: 0, parts: [] }.
static func check(d: Dictionary) -> Dictionary:
	var style := str(d.get("target_style", d.get("style", "")))
	var parts: Array = []
	if d.has("sour_age"):
		var srm := float(d.get("actual_srm", d.get("srm", 0.0)))
		var wood := float(d.get("sour_wood", (d.get("flavor_profile", {}) as Dictionary).get("wood", 0.0)))
		var middle: float = (AGE_BEST[0] + AGE_BEST[1]) / 2.0
		parts = [
			_part("age", float(d.get("sour_mean_age", d["sour_age"])) - middle, AGE_BEST[1] - middle, AGE_MISS, PTS["age"]),
			_part("wood", wood - perfect_wood(srm), WOOD_PERFECT, WOOD_MISS, PTS["wood"]),
			_part("spot", float(d.get("sour_o2", 0.0)) - AIR_BEST, AIR_PERFECT, AIR_MISS, PTS["spot"]),
			_part("blend", minf(float(d.get("blend_bonus", 0.0)) - BLEND_FULL, 0.0), 0.0, BLEND_FULL, PTS["blend"]),
		]
	elif style == BARREL_STOUT:
		if d.has("oak_days"):      # or it never saw a barrel
			var mid: float = (MONTHS_BEST[0] + MONTHS_BEST[1]) / 2.0
			parts = [
				_part("months", float(d["oak_days"]) - mid, MONTHS_BEST[1] - mid, MONTHS_MISS, STOUT_PTS["months"]),
				_part("oak", float(d.get("oak", 0.0)) - perfect_oak(float(d.get("actual_abv", 0.0))), OAK_PERFECT, OAK_MISS, STOUT_PTS["oak"]),
				_part("cellar", float(d.get("oak_air", 0.0)), CELLAR_PERFECT, CELLAR_MISS, STOUT_PTS["cellar"]),
			]
	elif style == "Barrel-Aged Sour":
		pass      # never saw a barrel
	elif SourBeer.is_sour_style(style):
		var fg := float(d.get("final_plato", -1.0))
		var aim := SourBeer.fruit_aim(d)
		var fruity := aim >= 0.0 or style == "Fruited Sour"
		var ph := float(d.get("beer_ph", -1.0))
		if ph >= 0.0:      # nobody measured the older ones
			parts.append(_part("sour", perfect_ph(style, fg) - ph, PH_PERFECT, PH_MISS, BONUS * (1.0 - FRUIT_SHARE if fruity else 1.0)))
		if aim >= 0.0:
			var fruit := _part("fruit", fg - aim, SourBeer.FRUIT_PERFECT_GAP, SourBeer.FRUIT_MAX_GAP - SourBeer.FRUIT_PERFECT_GAP, BONUS * FRUIT_SHARE)
			fruit["got"] *= clampf(float(d.get("fruit_rate", 0.0)) / SourBeer.FRUIT_FULL_RATE, 0.0, 1.0)
			parts.append(fruit)
	var pts := 0.0
	for p in parts:
		pts += float(p["got"]) * float(p["max"])
	if style == BARREL_STOUT and not parts.is_empty():
		var lift := minf(SPIRIT_LIFT * float(d.get("oak_spirit", 0.0)), BONUS - pts)
		if lift >= 0.05:
			parts.append({"key": "spirit", "got": lift / SPIRIT_LIFT, "max": SPIRIT_LIFT, "say": "right"})
			pts += lift
	return {"pts": snappedf(pts, 0.1), "parts": parts}

static func _part(key: String, off: float, perfect: float, miss: float, most: float) -> Dictionary:
	var over := absf(off) - perfect
	return {"key": key, "got": clampf(1.0 - over / miss, 0.0, 1.0), "max": most,
		"say": "right" if over <= 0.001 else ("low" if off < 0.0 else "high")}

## The part that cost the most points, {} when it's all right.
static func worst(c: Dictionary) -> Dictionary:
	var out := {}
	var most := 0.0
	for p in c["parts"]:
		var lost: float = (1.0 - float(p["got"])) * float(p["max"])
		if str(p["say"]) != "right" and lost > most:
			most = lost
			out = p
	return out

static func taste(p: Dictionary) -> String:
	return "" if p.is_empty() or str(p["say"]) == "right" else str(TASTE[p["key"]][0 if p["say"] == "low" else 1])

## What the taste says, in plain words: the thing that would help most ("" for other beers).
static func clue(c: Dictionary) -> String:
	if (c["parts"] as Array).is_empty():
		return ""
	var w := worst(c)
	if w.is_empty():
		return "Everything about it is spot on."
	return "%s, %s." % ["So close" if float(c["pts"]) >= 4.0 else ("Nearly there" if float(c["pts"]) >= 2.5 else "Not there yet"), taste(w)]

## A sample from one barrel, before any blending: "it's still young, it could take more wood".
static func barrel_taste(c: Dictionary) -> String:
	var off: Array = (c["parts"] as Array).filter(func(p): return p["key"] != "blend" and p["say"] != "right").map(func(p): return taste(p))
	return "spot on for this barrel" if off.is_empty() else ", ".join(off)

## One line per part: "Wood: there's too much wood  (+0.8 of 1.5)".
static func lines(c: Dictionary) -> Array:
	return (c["parts"] as Array).map(func(p): return "%s: %s  (+%.1f of %.1f)" % [NAMES[p["key"]],
		"spot on" if str(p["say"]) == "right" else taste(p), float(p["got"]) * float(p["max"]), float(p["max"])])

## For recipe screens, where other beers show their salt.
static func hint_for(style: String) -> String:
	if style == "Barrel-Aged Sour":
		return "Last points: the right age, wood, barrel spot and blend. Salts don't help a sour"
	if style == BARREL_STOUT:
		return "Last points: months in a barrel (cave or brewery rack), enough wood, and a spot that's neither damp nor drafty. A barrel that held a spirit helps. Salts don't"
	if not SourBeer.is_sour_style(style):
		return ""
	return "Last points: the right sourness, pH %.1f to %.1f (the sweeter the beer, the more sour it can be)%s. Salts don't help a sour" % [
		SourBeer.SOUR_LOW, SourBeer.SOUR_HIGH, ", and a beer as sweet as its fruit" if style == "Fruited Sour" else ""]

## How strong a sour is: its recipe's ABV, since no fermenter worked one out.
static func recipe_abv(d: Dictionary) -> float:
	return float(d["abv"]) if d.has("abv") else str(d.get("est_abv", "0")).replace("%", "").strip_edges().to_float()

## Beer from the Sour Warehouse never sat in a fermenter, which is where other beers get the
## facts their score needs. Fills in the ones that are missing from its recipe.
static func fill_facts(d: Dictionary) -> void:
	if not d.has("sour_age") or d.has("target_style"):
		return
	d["target_style"] = str(d.get("style", ""))
	d["actual_abv"] = recipe_abv(d)
	d["actual_ibu"] = float(d.get("ibu", d.get("target_ibu", 0.0)))
	if not d.has("actual_srm"):
		d["actual_srm"] = load("res://scripts/brewing/fermentor_tank.gd").recipe_srm(d)      # loaded here: tests compile this file before the autoloads
	# Brett eats what the brewer's yeast left behind, so it ends up dry.
	d["body_score"] = float(d.get("body_score", 0.5)) * float(d.get("residual_sugar", SourTimeline.sugar(float(d["sour_age"]))))
