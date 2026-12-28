# seltzer.gd — hard seltzer: bubbly sugar wine, given a flavor cold side.
#
# BREW DAY   no malt, no mash, no hops. Water + dextrose (corn sugar) go straight in the boil
#            kettle for a 10 minute boil. Turbo yeast goes in at knockout: it brings its own
#            nutrient, so it can live on sugar alone. Any other yeast starves without some added.
# FLAVOR     goes in after the yeast is done, three ways:
#              real fruit       color, calories and flavor (FermentorTank.add_fruit)
#              bought flavoring clear, no calories (FlavorSupplyState's three companies)
#              your own         a blend you named, or an extract you steeped yourself
# THE HUNT   the last points of the score are how close the flavor is to its sweet spot
#            (a beer gets those from its brewing salts). Punchy flavors (mint, lime, coconut)
#            need less, soft ones (melon, peach) more, and a stronger seltzer needs more.
#            Bought flavoring only earns a share of those points, and a drink this simple scores SIMPLE
#            points under a beer made as well, so the best there is lands a little over 90.
# CALORIES   only seltzers count them: alcohol + whatever sugar is left, per 12 oz.
#
# All pure maths and tuning numbers — the menus, tanks and scoring call into here.
class_name Seltzer

const STYLE := "Hard Seltzer"
const ABV_MIN := 4.0
const ABV_MAX := 8.0
const YEAST := "Turbo"                # clean, and the only one that lives on sugar alone
const ATTENUATION := 0.98             # yeast eats nearly all of a sugar wash
const BOIL_MIN := 10.0                # only to sanitize it
const PH := 3.3                       # with no malt to steady it, the pH falls a long way
const SUGAR_VAR := "dextrose_lbs"     # IngredientInventory
const NUTRIENT_VAR := "yeast_nutrient_oz"
const ALCOHOL_VAR := "extract_alcohol_oz"
const NUTRIENT_OZ_PER_BBL := 1.0      # ~250 ppm, for any yeast but Turbo
const DEXTROSE_EXTRACT := 0.92        # the rest of the bag's weight is water

## Works on a recipe, a brew-log batch, or the beer in a tank or keg.
static func is_seltzer(d: Dictionary) -> bool:
	return str(d.get("target_style", d.get("style", ""))) == STYLE

# ── The recipe ───────────────────────────────────────────────────────────────

## °Plato the sugar wash needs for this strength.
static func og_for(abv: float) -> float:
	return abv / (ATTENUATION * 0.516)

## Pounds of dextrose for `bbl` barrels (a barrel of water weighs 258.5 lb).
static func sugar_lbs(abv: float, bbl: float) -> float:
	var og := og_for(abv)
	return roundf(258.5 * (1.0 + og / 259.0) * og / 100.0 / DEXTROSE_EXTRACT * bbl)

static func recipe(beer_name: String, abv: float, bbl: int, label_color: String) -> Dictionary:
	var st = BeerStyleDatabase.get_style(STYLE)
	return {
		"mode": "seltzer", "name": beer_name, "style": STYLE, "brewhouse_size": bbl, "water_bbl": float(bbl),
		"sugar_lbs": sugar_lbs(abv, bbl),
		"grain_total_lbs": 0.0, "specialty_malts": [], "hop_additions": [], "dry_hops": [], "target_ibu": 0,
		"yeast": YEAST, "attenuation": ATTENUATION, "body_score": 0.05,
		# nothing is mashed: these are the numbers that cost a brew no points
		"mash_time_min": 60, "mash_temp_f": MashCalculator.ideal_mash_temp_for_style(st.sweetness_min, st.sweetness_max),
		"whirlpool_yield_percent": 0.99, "hop_weigh_accuracy": 1.0,
		"est_srm": "1.0", "est_abv": "%.2f %%" % abv, "est_volume": "%.1f BBL" % bbl,
		"label_color": label_color,
	}

## Yeast nutrient this brew needs, by the yeast picked for it (else the recipe's).
static func nutrient_oz(r: Dictionary) -> float:
	var yeast := str(r.get("yeast_name", ""))
	if yeast == "":
		yeast = str(r.get("yeast", YEAST))
	return 0.0 if yeast == YEAST else NUTRIENT_OZ_PER_BBL * float(r.get("water_bbl", 0.0))

## "" if the sugar and nutrient for this brew are in stock, else what's missing.
static func missing(r: Dictionary, inv: Node) -> String:
	if inv == null:
		return ""
	var out: Array = []
	for need in [[SUGAR_VAR, float(r.get("sugar_lbs", 0.0)), "lb of dextrose"], [NUTRIENT_VAR, nutrient_oz(r), "oz of yeast nutrient"]]:
		var want: float = need[1]
		var have: float = float(inv.get(need[0]))
		if have + 0.001 < want:
			out.append("%.0f %s (you have %.0f)" % [want, need[2], floorf(have)])
	return "" if out.is_empty() else "Needs %s. Buy it at the computer: Equipment, Brewing Additives." % " and ".join(out)

static func use_up(r: Dictionary, inv: Node) -> void:
	if inv:
		inv.consume(SUGAR_VAR, float(r.get("sugar_lbs", 0.0)))
		inv.consume(NUTRIENT_VAR, nutrient_oz(r))

# ── Calories ─────────────────────────────────────────────────────────────────

## Calories in 12 oz: the alcohol, plus the sugar that's left (plain sugar ferments right out, so
## unlike beer there's nothing else in there). `juice` = lb of fruit juice per lb of seltzer: the
## 12 oz is counted before the fruit thins it, so fruit always adds its sugar on top.
static func calories(og: float, fg: float, juice: float = 0.0) -> int:
	var abw := 0.79 * (og - fg) * 0.516
	return roundi((6.9 * abw + 4.0 * fg) * (1.0 + juice) * 3.55)

## `fruit`: the batch's fruit totals, when they aren't in `d` yet (the Add Fruit preview).
static func calories_of(d: Dictionary, og: float = -1.0, fg: float = -1.0, fruit: Dictionary = {}) -> int:
	var f := d if fruit.is_empty() else fruit
	var lbs := float(f.get("fruit_lbs", 0.0))
	var juice := float(f.get("fruit_rate", 0.0)) * float(f.get("fruit_juice_lbs", 0.0)) / lbs / 258.5 if lbs > 0.0 else 0.0
	return calories(og if og >= 0.0 else float(d.get("og_plato", 0.0)),
		fg if fg >= 0.0 else float(d.get("final_plato", d.get("fg_plato", 0.0))), juice)

# ── Color ────────────────────────────────────────────────────────────────────
const CLEAR := Color(0.88, 0.94, 0.96)
const COLOR_RATE := 5.0               # lb of fruit per bbl that gets most of the color in
## Fruit whose juice isn't the color of its skin.
const JUICE := {
	"apple": Color(0.93, 0.80, 0.42), "crabapple": Color(0.95, 0.62, 0.42), "pear": Color(0.93, 0.88, 0.60),
	"banana": Color(0.95, 0.90, 0.66), "pawpaw": Color(0.95, 0.80, 0.40), "passion_fruit": Color(0.98, 0.72, 0.18),
	"guava": Color(0.96, 0.52, 0.50), "fig": Color(0.72, 0.36, 0.36), "blueberry": Color(0.50, 0.16, 0.48),
	"blackberry": Color(0.52, 0.06, 0.28), "black_raspberry": Color(0.60, 0.06, 0.32), "elderberry": Color(0.42, 0.05, 0.26),
	"mulberry": Color(0.52, 0.07, 0.30), "serviceberry": Color(0.62, 0.16, 0.40),
}

## What's in the glass: clear as water, unless real fruit went in. Flavorings don't color it.
static func color_of(d: Dictionary) -> Color:
	var mix := Color(0, 0, 0)
	var lbs := 0.0
	for a in d.get("fruit_additions", []):
		var w := float(a.get("lbs", 0.0))
		var key := str(a.get("fruit", ""))
		mix += (JUICE.get(key, FruitDB.def(key).get("color", CLEAR)) as Color) * w
		lbs += w
	if lbs <= 0.0:
		return CLEAR
	mix = mix / lbs
	mix.a = 1.0
	return CLEAR.lerp(mix, 0.9 * (1.0 - exp(-float(d.get("fruit_rate", 0.0)) / COLOR_RATE)))

static func color_text(d: Dictionary) -> String:
	var names: Array = []
	for a in d.get("fruit_additions", []):
		var n := str(a.get("fruit", "")).replace("_", " ")
		if not n in names:
			names.append(n)
	return "Clear" if names.is_empty() else "From real %s" % " + ".join(names)

# ── Flavor ───────────────────────────────────────────────────────────────────
# Real rates run from ½-1 fl oz a barrel (concentrated beverage extracts, 0.01-0.02%) to about 8
# (blends at 0.2%). These are concentrates, so they sit near the low end.
const FULL_OZ := 1.5                  # fl oz of 3★ flavoring per bbl for full flavor
const STRENGTH := {1: 0.6, 2: 0.75, 3: 1.0, 4: 1.15, 5: 1.25}      # cheap flavoring is weaker
const REAL_FRUIT_QUALITY := 77.0      # MaltQuality scale: as good as 4★ flavoring
const BASE_ABV := 5.0
const ABV_STEP := 0.06                # each 1% of alcohol hides this much more flavor
## Notes that jump out of the glass (below 0) or hide in it (above 0).
const PUNCH := {
	"mint": -0.28, "spicy": -0.22, "coconut": -0.18, "creamy": -0.16, "lime": -0.12, "lemon": -0.10, "banana": -0.10,
	"citrus": -0.06, "pineapple": -0.05, "green_apple": 0.05, "berry": 0.08, "floral": -0.15, "white_grape": 0.10,
	"strawberry": 0.12, "stonefruit": 0.15, "melon": 0.20,
}
const SIMPLE := 4.0                   # points off every seltzer: no malt or hops to show off
const BONUS := 4.5
const CLOSE := 0.05                   # within 5% of the sweet spot is spot on
const FAR := 0.30                     # 30% off earns nothing…
const TOO_MUCH := 5.0                 # …and past that it costs up to this
const NO_FLAVOR := 2.0                # what bubbly water with no flavor at all loses
## How much of BONUS a flavoring can earn, by star: only a great one can make a great seltzer.
const FINISH := {1: 0.05, 2: 0.10, 3: 0.20, 4: 0.25, 5: 1.0}
## What a recipe's flavorings and fruit are saved under (SourBeer.carry takes it tank to tank).
const DOSES := "flavor_doses"

static func strength(star: float) -> float:
	var lo := clampi(floori(star), 1, 5)
	return lerpf(STRENGTH[lo], STRENGTH[mini(lo + 1, 5)], clampf(star - lo, 0.0, 1.0))

## Flavor from one addition, 1.0 = full. `oz_bbl` = fl oz per barrel.
static func dose_level(oz_bbl: float, star: float) -> float:
	return oz_bbl / FULL_OZ * strength(star)

static func fruit_level(d: Dictionary) -> float:
	var total := float(d.get("fruit_lbs", 0.0))
	if total <= 0.0:
		return 0.0
	var kept := 0.0
	for a in d.get("fruit_additions", []):
		kept += float(a.get("lbs", 0.0)) * (SourBeer.FRUIT_AROMA_FERMENTING if a.get("fermented", false) else 1.0)
	return float(d.get("fruit_rate", 0.0)) / SourBeer.FRUIT_FULL_RATE * kept / total

## All the flavor in there, 1.0 = full.
static func level(d: Dictionary) -> float:
	var out := fruit_level(d)
	for f in d.get(DOSES, []):
		out += dose_level(float(f["oz_bbl"]), float(f["star"]))
	return out

## The sweet spot for what's in there.
static func aim(d: Dictionary) -> float:
	var notes: Dictionary = d.get("flavor_profile", {})
	var total := 0.0
	var shift := 0.0
	for n in notes:
		total += float(notes[n])
		shift += float(notes[n]) * float(PUNCH.get(str(n), 0.0))
	var abv: float = float(d.get("actual_abv", d.get("target_abv", BASE_ABV)))
	return 1.0 + (abv - BASE_ABV) * ABV_STEP + (shift / total if total > 0.0 else 0.0)

## 0–100 on the MaltQuality scale: stands in for a beer's malt and hops in the score.
static func quality(d: Dictionary) -> float:
	var total := fruit_level(d)
	var sum := total * REAL_FRUIT_QUALITY
	for f in d.get(DOSES, []):
		var l := dose_level(float(f["oz_bbl"]), float(f["star"]))
		total += l
		sum += l * star_quality(float(f["star"]))
	return sum / total if total > 0.0 else MaltQuality.PURCHASED

## The share of BONUS the flavor in there can earn. Real fruit counts as 4★.
static func finish(d: Dictionary) -> float:
	var total := fruit_level(d)
	var sum := total * float(FINISH[4])
	for f in d.get(DOSES, []):
		var star := float(f["star"])
		var lo := clampi(floori(star), 1, 5)
		var l := dose_level(float(f["oz_bbl"]), star)
		total += l
		sum += l * lerpf(FINISH[lo], FINISH[mini(lo + 1, 5)], clampf(star - lo, 0.0, 1.0))
	return sum / total if total > 0.0 else 0.0

static func star_quality(star: float) -> float:
	var lo := clampi(floori(star), 1, 5)
	return lerpf(MaltQuality.quality_for_star(lo), MaltQuality.quality_for_star(mini(lo + 1, 5)), clampf(star - lo, 0.0, 1.0))

## How the flavor turned out, in the same shape as BrewSalts.check():
## { salt: "flavor", say: none / low / high / right, pts, dose, close: 0-1, finish: 0-1 }.
static func check(d: Dictionary) -> Dictionary:
	var out := {"salt": "flavor", "say": "none", "pts": -NO_FLAVOR, "dose": dose_text(d), "close": 0.0, "finish": finish(d)}
	var l := level(d)
	if l < 0.05:
		return out
	var off := l / aim(d) - 1.0
	out["say"] = "right" if absf(off) <= CLOSE else ("low" if off < 0.0 else "high")
	if absf(off) <= FAR:
		out["close"] = pow(1.0 - maxf(absf(off) - CLOSE, 0.0) / (FAR - CLOSE), 2.0)
		out["pts"] = snappedf(BONUS * float(out["close"]) * float(out["finish"]), 0.1)
	elif off > 0.0:
		out["pts"] = snappedf(-minf(TOO_MUCH, (off - FAR) * 8.0), 0.1)
	else:
		out["pts"] = snappedf(-NO_FLAVOR * (-off - FAR) / (1.0 - FAR), 0.1)
	return out

static func is_flavor_check(c: Dictionary) -> bool:
	return str(c.get("salt", "")) == "flavor"

static func clue(c: Dictionary) -> String:
	if str(c["say"]) == "none":
		return "It tastes like bubbly water. It needs a flavor."
	if str(c["say"]) == "right":
		return "The flavor is spot on." if float(c.get("finish", 1.0)) > 0.9 else "The amount is spot on. A better flavoring would take it further."
	var close := float(c.get("close", 0.0))
	return "%s, %s." % ["So close" if close >= 0.6 else ("Nearly there" if close >= 0.15 else "Not there yet"),
		"it could use more flavor" if c["say"] == "low" else "it's a bit much, like candy"]

## A rough word for the tasting glass before it's carbonated. The exact spot is the player's to find.
static func taste_word(d: Dictionary) -> String:
	var at := level(d) / aim(d)
	if at < 0.35:
		return "Barely there"
	if at < 0.7:
		return "Light"
	return "Good and flavorful" if at <= 1.35 else "Way too strong"

## "1.40 oz + 6.0 lb of fruit a barrel"
static func dose_text(d: Dictionary) -> String:
	var oz := 0.0
	for f in d.get(DOSES, []):
		oz += float(f["oz_bbl"])
	var parts: Array = []
	if oz > 0.0:
		parts.append("%.2f oz" % oz)
	if float(d.get("fruit_rate", 0.0)) > 0.0:
		parts.append("%.1f lb of fruit" % float(d["fruit_rate"]))
	return "no flavor" if parts.is_empty() else " + ".join(parts) + " a barrel"

static func flavor_names(d: Dictionary) -> String:
	var names: Array = []
	for f in d.get(DOSES, []):
		if not str(f["name"]) in names:
			names.append(str(f["name"]))
	return "None yet" if names.is_empty() else ", ".join(names)

## The batch with this flavoring stirred in (a copy: the popup previews with it, the tank keeps it).
static func with_dose(d: Dictionary, item: Dictionary, oz: float, bbl: float) -> Dictionary:
	var out := d.duplicate(true)
	var oz_bbl := oz / maxf(bbl, 0.1)
	var l := dose_level(oz_bbl, float(item["star"]))
	var notes := {}
	for n in item["notes"]:
		notes[n] = float(item["notes"][n]) * l
	out["flavor_profile"] = FlavorProfile.merged(d.get("flavor_profile", {}), [notes])
	out[DOSES] = (d.get(DOSES, []) as Array).duplicate(true) + [{"key": item["key"], "name": item["name"], "star": item["star"], "oz_bbl": oz_bbl}]
	return out

## Lines for a seltzer's page in the brew log.
static func log_lines(batch: Dictionary) -> Array:
	var out: Array = ["Flavor: %s (%s)" % [flavor_names(batch), dose_text(batch)] if not (batch.get(DOSES, []) as Array).is_empty()
		else "Flavor: %s" % dose_text(batch)]
	var t: Dictionary = batch.get("first_taste", {})
	if not t.is_empty():
		out.append("First taste: %.1f. %s" % [float(t["score"]), clue(t)])
	return out

## Rows for the computer's Brewing Additives list.
const SUPPLIES := [
	{"var": SUGAR_VAR, "unit": "lb", "amount": 50.0, "price": 45.0, "label": "Dextrose (corn sugar) — 50 lb bag",
		"blurb": "What hard seltzer is made from. The yeast eats nearly all of it. About 29 lb a barrel makes 5% ABV."},
	{"var": "turbo_packets", "unit": "packets", "amount": 1, "price": 18.0, "label": "Turbo Yeast — 1 packet",
		"blurb": "Lives on plain sugar, no nutrient needed. No esters at all, so it's clean in strong beers too. Pitch it at knockout."},
	{"var": NUTRIENT_VAR, "unit": "oz", "amount": 16.0, "price": 14.0, "label": "Yeast Nutrient — 1 lb jar (16 oz)",
		"blurb": "Sugar water has nothing in it for most yeast to live on. A seltzer needs 1 oz a barrel, unless you pitch Turbo."},
	{"var": ALCOHOL_VAR, "unit": "oz", "amount": 128.0, "price": 48.0, "label": "Food-Grade Alcohol — 1 gal jug (128 oz)",
		"blurb": "For steeping your own flavor extracts from real fruit (the Flavors tab)."},
]
