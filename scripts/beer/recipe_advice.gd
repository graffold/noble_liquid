# recipe_advice.gd — turns what judges and drinkers say into recipe changes.
#
# Every note about a beer carries a FIX id, and change_for() turns that into one real
# change to the recipe:
#   more:<spoke> / less:<spoke>   a FlavorRadar spoke (bitter, roast, malt, sweet, …)
#   stronger / weaker             the ABV
#   darker / paler                the colour
#   saltmore:<salt> / saltless:<salt>, fresh:old / fresh:young
#   sour:<part>:<low|high>        what a sour's last points need (SourFinish)
#   salt:<salt>                   a brewing salt (picked when the brew starts)
#   flaw:<diacetyl|acetaldehyde|dms>, ingredients, simplify   brewing advice, not a recipe change
#   none                          leave it alone
#
# A note can be wrong for the beer: someone may want hop aroma in a stout. fits() checks
# it against the STYLE'S own flavour (built from its StyleCloneDatabase recipe).
class_name RecipeAdvice
extends RefCounted

const SUPPORTED := 1.2          # a style "has" a flavour when its own recipe reads at least this (0–10)
const KNOWN_FOR := {"fruity": 3.9, "spice": 2.0}      # more than the hint of fruit any ale yeast leaves (a stout has that)
## Clean, malt-first beers whose plain recipe has no malt the flavour code tastes.
const MALT_FIRST := ["Dry Irish Stout", "Helles Lager", "Pilsner (German)", "Czech Pale Lager", "Kölsch"]
const IBU_STEP := 15.0          # % of the style's bitterness range
const ABV_STEP := 25.0          # % of the style's ABV range (easy recipes)
const GRAIN_STEP := 0.06        # share of the grain (advanced recipes)
const ROAST_STEP := 2.0         # % of the grain bill
const MALT_STEP := 3.0
const COLOUR_STEP := 1.0
const MASH_STEP_F := 2.0
const DRY_HOP_STEP := 1.25
const DEFAULT_MALT := "Aromatic Malt"

const TIPS := {
	"sour:sour:low": "Sour it a little more: 0.1 lower on the pH.",
	"sour:sour:high": "Sour it a little less: 0.1 higher on the pH.",
	"sour:fruit:low": "It's too dry for the fruit. Lactose in the boil kettle makes it finish sweeter.",
	"sour:fruit:high": "It's too sweet for the fruit. Use less lactose, or add the fruit while the yeast is still working.",
	"sour:age:low": "Leave the next one in the barrel longer. The best age is 480 to 728 days.",
	"sour:age:high": "Bottle the next one sooner, or blend in some younger beer.",
	"sour:wood:low": "Leave it in the barrel longer, or move the rack higher up or nearer the door.",
	"sour:wood:high": "Take it out of the barrel sooner, or blend in beer from a foeder.",
	"sour:spot:low": "Try a rack that's higher up or against a sunny wall.",
	"sour:spot:high": "Try a rack that's lower down or nearer the cave air.",
	"sour:blend:low": "Blend it in the Blending Tank: young beer with old, from different barrels.",
	"sour:months:low": "Leave the next one in the barrel longer. The best time is %d to %d days." % SourFinish.MONTHS_BEST,
	"sour:months:high": "Take the next one out of the barrel sooner. The best time is %d to %d days." % SourFinish.MONTHS_BEST,
	"sour:oak:low": "Rack it nearer a cave opening or a brewery wall, where the air moves more, or leave it longer.",
	"sour:oak:high": "Rack it where the air is steadier (deeper in the cave, mid-floor in the brewery), or mix it with a barrel that has less wood.",
	"sour:cellar:low": "That spot is damp. Try a drier part of the cave, and wipe the barrel heads.",
	"sour:cellar:high": "That spot is too dry. Get it away from the draft, the door or the sunny wall.",
	"flaw:diacetyl": "Butter taste: give it a longer warm rest before you cool the tank.",
	"flaw:acetaldehyde": "Green apple taste: it's young. Leave it on the yeast a few more days.",
	"flaw:dms": "Cooked corn taste: boil it hard with the lid open, then cool it quickly.",
	"ingredients": "The recipe is fine. Use 4 or 5 star malt and hops, and serve it fresh.",
	"simplify": "Too many flavours at once. Take out one malt or one hop that doesn't belong.",
	"none": "Leave this alone. They like it.",
}

static var _refs: Dictionary = {}

# ── Reading a recipe ─────────────────────────────────────────────────────────

## A saved recipe (easy or advanced) as a BeerRecipe the flavour code can read.
static func build(r: Dictionary) -> BeerRecipe:
	var out := BeerRecipe.new()
	out.brewhouse_size_bbl = int(r.get("brewhouse_size", 5))
	out.mash_temp_f = mash_temp(r)
	var total := maxf(float(r.get("grain_total_lbs", 0.0)), 100.0)
	var spec := 0.0
	for s in r.get("specialty_malts", []):
		var pct := float(s.get("pct", 0.0))
		spec += pct
		_grain(out, grain_name(s), total * pct / 100.0)
	_grain(out, str(r.get("base_malt", "")), total * maxf(100.0 - spec, 0.0) / 100.0)
	for add in r.get("hop_additions", []):
		for h in add.get("rows", []):
			_hop(out, str(h.get("hop", "")), str(h.get("weight", "0")).to_float() * 16.0, _step(int(add.get("boil_min", 60))))
	for d in r.get("dry_hops", []):
		_hop(out, str(d.get("hop", "")), float(d.get("lbs", 0.0)) * 16.0, BeerRecipe.HopAddition.HopStep.DRY_HOP)
	var y = YeastDatabase.get_yeast_by_display(str(r.get("yeast", "")))
	if y != null:
		out.yeast.yeast_name = y.display_name
		out.yeast.pitch_temp_f = y.pitch_temp_f
		out.yeast.attenuation = y.attenuation
	return out

static func _grain(out: BeerRecipe, malt: String, lbs: float) -> void:
	if malt == "" or lbs <= 0.0:
		return
	var g := BeerRecipe.GrainAddition.new()
	g.grain_name = malt
	g.weight_lbs = lbs
	out.grain_bill.append(g)

static func _hop(out: BeerRecipe, hop: String, oz: float, step: int) -> void:
	if hop == "" or oz <= 0.0:
		return
	var h := BeerRecipe.HopAddition.new()
	h.hop_variety = hop
	h.weight_oz = oz
	h.step = step
	out.hop_schedule.append(h)

static func _step(boil_min: int) -> int:
	var S := BeerRecipe.HopAddition.HopStep
	if boil_min <= 0:
		return S.WHIRLPOOL
	return S.BOIL_60 if boil_min >= 60 else (S.BOIL_30 if boil_min >= 30 else (S.BOIL_15 if boil_min >= 15 else (S.BOIL_10 if boil_min >= 10 else S.BOIL_5)))

## Advanced recipes save malts as "[Roasted] Roasted Barley"; this is just the malt.
static func grain_name(s: Dictionary) -> String:
	var n := str(s.get("name", ""))
	return n.get_slice("] ", 1) if n.begins_with("[") else n

## The mash temperature a recipe is brewed at: its own, or the usual one for its style.
static func mash_temp(r: Dictionary) -> float:
	if r.has("mash_temp_f"):
		return float(r["mash_temp_f"])
	var st = BeerStyleDatabase.get_style(str(r.get("style", "")))
	return MashCalculator.ideal_mash_temp_for_style(st.sweetness_min, st.sweetness_max) if st else 152.0

## What a recipe tastes like: { spoke: 0–10 }.
static func spokes_of(r: Dictionary) -> Dictionary:
	var b := build(r)
	return FlavorRadar.from_profile(FlavorResolver.resolve(b), float(r.get("target_ibu", 0.0)), b.get_body_score()).spokes

## The plain version of a style (what Easy Mode fills in), as a recipe.
static func style_recipe(style: String) -> Dictionary:
	var st = BeerStyleDatabase.get_style(style)
	if st == null:
		return {}
	var dry: Array = StyleCloneDatabase.dry_hops_for(style)
	var ys: Array = YeastDatabase.get_yeasts_for_family(st.yeast)
	return {"style": style, "mode": "easy", "brewhouse_size": 5, "grain_total_lbs": 300.0,
		"base_malt": StyleCloneDatabase.base_malt_for(style),
		"specialty_malts": StyleCloneDatabase.specialties_for(style).duplicate(true),
		"hop_additions": [], "ibu_pct": 50.0, "target_ibu": int((st.ibu_min + st.ibu_max) / 2.0),
		"dry_hops": dry.map(func(h): return {"hop": h, "lbs": StyleCloneDatabase.dry_hop_lb_per_bbl_for(style) * 5.0 / dry.size()}),
		"yeast": ys[0].display_name if not ys.is_empty() else ""}

## What a style should taste like: { spoke: 0–10 }, {} for a style we don't know.
static func style_spokes(style: String) -> Dictionary:
	if not _refs.has(style):
		var r := style_recipe(style)
		_refs[style] = {} if r.is_empty() else spokes_of(r)
	return _refs[style]

static func style_has(style: String, spoke: String) -> bool:
	if spoke == "hop_aroma":        # a few noble hops in the boil don't make a hoppy beer
		return not StyleCloneDatabase.dry_hops_for(style).is_empty()
	if spoke == "malt" and style in MALT_FIRST:
		return true
	return float(style_spokes(style).get(spoke, 0.0)) >= float(KNOWN_FOR.get(spoke, SUPPORTED))

## Is this note good advice for this recipe's style?
static func fits(r: Dictionary, fix: String) -> bool:
	var style := str(r.get("style", ""))
	if fix.begins_with("more:"):
		return style_has(style, fix.trim_prefix("more:"))
	if fix.begins_with("less:"):
		var spoke := fix.trim_prefix("less:")
		return not style_has(style, spoke) or float(spokes_of(r).get(spoke, 0.0)) > float(style_spokes(style).get(spoke, 0.0)) * 0.85
	return true

# ── Changing a recipe ────────────────────────────────────────────────────────

## One note as a recipe change: { can, text, recipe }. `recipe` is a changed COPY; can = false
## means there is nothing to press, and text says what to do instead.
static func change_for(recipe: Dictionary, fix: String) -> Dictionary:
	var r := recipe.duplicate(true)
	if TIPS.has(fix):
		return _tip(r, TIPS[fix])
	if fix.begins_with("salt:"):
		var salt := fix.trim_prefix("salt:")
		return _tip(r, "Add %s when you start the brew. You can buy it on your computer." % BrewSalts.salt_name(salt))
	if fix.begins_with("saltmore:") or fix.begins_with("saltless:"):
		return _tip(r, "Use a little %s %s next brew." % ["more" if fix.begins_with("saltmore:") else "less", BrewSalts.salt_name(fix.get_slice(":", 1)).get_slice(" (", 0).to_lower()])
	if fix.begins_with("fresh:"):
		return _tip(r, PeakFreshness.line(str(r.get("style", ""))) + " Time your brew for the FEST.")
	var style := str(r.get("style", ""))
	if not fits(recipe, fix):
		return _tip(r, "That's their own taste. It isn't what %s is about." % style)
	match fix:
		"stronger": return _strength(r, 1.0)
		"weaker": return _strength(r, -1.0)
		"darker": return _colour(r, 1.0)
		"paler": return _colour(r, -1.0)
	var up := fix.begins_with("more:")
	var dir := 1.0 if up else -1.0
	match fix.get_slice(":", 1):
		"bitter": return _bitter(r, dir)
		"roast": return _malt(r, dir, _roasts(r), ROAST_STEP, _first_roast(style))
		"malt": return _malt(r, dir, _malty(r), MALT_STEP, _first_malty(style))
		"sweet", "body": return _mash(r, dir)
		"hop_aroma": return _dry_hops(r, up)
		"fruity", "spice":
			if fix.ends_with("fruity") and style_has(style, "hop_aroma"):
				return _dry_hops(r, up)
			return _tip(r, "That comes from the yeast. Try a yeast with %s character." % ("more" if up else "less"))
		"tart": return _malt(r, dir, _named(r, ["Acidulated Malt"]), COLOUR_STEP, "Acidulated Malt")
	return _tip(r, TIPS["none"])

static func _tip(r: Dictionary, text: String) -> Dictionary:
	return {"can": false, "text": text, "recipe": r}

static func _did(r: Dictionary, text: String) -> Dictionary:
	return {"can": true, "text": text, "recipe": r}

static func _bitter(r: Dictionary, dir: float) -> Dictionary:
	var st = BeerStyleDatabase.get_style(str(r.get("style", "")))
	var was := float(r.get("ibu_pct", 50.0))
	var step := maxf(IBU_STEP, 200.0 / maxf(float(st.ibu_max - st.ibu_min), 1.0)) if st else 0.0      # 2 IBU at least
	var now := clampf(roundf(was + dir * step), 0.0, 100.0)
	if st == null or is_equal_approx(was, now):
		return _tip(r, "It's already as %s as this style gets." % ("bitter" if dir > 0.0 else "gentle"))
	var a := lerpf(st.ibu_min, st.ibu_max, was / 100.0)
	var b := lerpf(st.ibu_min, st.ibu_max, now / 100.0)
	r["ibu_pct"] = now
	r["target_ibu"] = int(b)
	return _did(r, "Bitterness %d to %d IBU" % [int(a), int(b)])

static func _strength(r: Dictionary, dir: float) -> Dictionary:
	if str(r.get("mode", "easy")) == "advanced":
		var lbs := float(r.get("grain_total_lbs", 0.0))
		var top := float(BrewhouseSpec.for_size(int(r.get("brewhouse_size", 5))).grain_max_lbs)
		var to := minf(snappedf(lbs * (1.0 + dir * GRAIN_STEP), 5.0), top)
		if is_equal_approx(to, lbs):
			return _tip(r, "Your mash tun is full. Use a little less water instead.")
		r["grain_total_lbs"] = to
		return _did(r, "Grain %d to %d lb" % [int(lbs), int(to)])
	var st = BeerStyleDatabase.get_style(str(r.get("style", "")))
	var was := float(r.get("abv_pct", 50.0))
	var now := clampf(was + dir * ABV_STEP, 0.0, 100.0)
	if st == null or is_equal_approx(was, now):
		return _tip(r, "It's already as %s as this style gets." % ("strong" if dir > 0.0 else "light"))
	r["abv_pct"] = now
	return _did(r, "ABV %.1f%% to %.1f%%" % [lerpf(st.abv_min, st.abv_max, was / 100.0), lerpf(st.abv_min, st.abv_max, now / 100.0)])

static func _mash(r: Dictionary, dir: float) -> Dictionary:
	var was := roundf(mash_temp(r))
	var now := clampf(was + dir * MASH_STEP_F, MashCalculator.MIN_MASH_TEMP_F, MashCalculator.MAX_MASH_TEMP_F)
	if is_equal_approx(was, now):
		return _tip(r, "The mash is already as %s as it can go." % ("warm" if dir > 0.0 else "cool"))
	r["mash_temp_f"] = now
	return _did(r, "Mash %d to %d°F (%s)" % [int(was), int(now), "sweeter, fuller" if dir > 0.0 else "drier, lighter"])

## Turn one malt up or down. `have` = the specialty rows it could be; `add` = the malt to add when there are none.
static func _malt(r: Dictionary, dir: float, have: Array, step: float, add: String) -> Dictionary:
	if have.is_empty():
		if dir < 0.0 or add == "":
			return _tip(r, "There's no malt to change for that.")
		var list: Array = r.get("specialty_malts", [])
		list.append({"name": add, "pct": step})
		r["specialty_malts"] = list
		_rebase(r)
		return _did(r, "Add %d%% %s" % [int(step), add])
	have.sort_custom(func(a, b): return float(a["pct"]) > float(b["pct"]))
	var s: Dictionary = have[0]
	var was := float(s["pct"])
	var now := clampf(was + dir * step, 0.0, 40.0)
	if is_equal_approx(was, now):
		return _tip(r, "There's already as much %s as the mash can take." % grain_name(s))
	s["pct"] = now
	if now < 1.0:
		(r["specialty_malts"] as Array).erase(s)
	_rebase(r)
	return _did(r, "%s %d%% to %d%%" % [grain_name(s), int(was), int(now)] if now >= 1.0 else "Take out the %s" % grain_name(s))

## The base malt fills whatever the others leave.
static func _rebase(r: Dictionary) -> void:
	var sum := 0.0
	for s in r.get("specialty_malts", []):
		sum += float(s.get("pct", 0.0))
	r["base_malt_pct"] = maxf(100.0 - sum, 0.0)

static func _colour(r: Dictionary, dir: float) -> Dictionary:
	var rows: Array = (r.get("specialty_malts", []) as Array).filter(func(s): return _lovibond(grain_name(s)) >= 20.0)
	rows.sort_custom(func(a, b): return _lovibond(grain_name(a)) > _lovibond(grain_name(b)))
	return _malt(r, dir, rows.slice(0, 1), COLOUR_STEP, "C-60")

static func _dry_hops(r: Dictionary, up: bool) -> Dictionary:
	var style := str(r.get("style", ""))
	var dry: Array = r.get("dry_hops", [])
	if not up and dry.is_empty():
		return _tip(r, "There are no dry hops to take out.")
	if not up and not style_has(style, "hop_aroma"):
		r["dry_hops"] = []
		return _did(r, "Take out the dry hops")
	if dry.is_empty():
		r["dry_hops"] = style_recipe(style)["dry_hops"]
		return _did(r, "Dry hop with %s" % " and ".join((r["dry_hops"] as Array).map(func(d): return str(d["hop"]))))
	var was := 0.0
	var now := 0.0
	for d in dry:
		var a := float(d["lbs"])
		var b := maxf(snappedf(a * DRY_HOP_STEP, 0.25), a + 0.25) if up else maxf(minf(snappedf(a / DRY_HOP_STEP, 0.25), a - 0.25), 0.0)
		was += a
		now += minf(b, 40.0)
		d["lbs"] = minf(b, 40.0)
	return _did(r, "Dry hops %.2f to %.2f lb" % [was, now])

# ── Which malts do what ──────────────────────────────────────────────────────

static func _grain_info(malt: String):
	for g in GrainDatabase.base_malts() + GrainDatabase.all_additions():
		if g.display_name == malt:
			return g
	return null

static func _lovibond(malt: String) -> float:
	var g = _grain_info(malt)
	return float(g.lovibond) if g else 0.0

static func _is_roast(malt: String) -> bool:
	var g = _grain_info(malt)
	return g != null and int(g.category) == GrainDatabase.Category.ROASTED

static func _is_malty(malt: String) -> bool:
	return not _is_roast(malt) and FlavorAssignments.malt_notes(malt).any(func(n): return FlavorRadar.BUCKET.get(n["note"], "") == "malt")

static func _roasts(r: Dictionary) -> Array:
	return (r.get("specialty_malts", []) as Array).filter(func(s): return _is_roast(grain_name(s)))

static func _malty(r: Dictionary) -> Array:
	return (r.get("specialty_malts", []) as Array).filter(func(s): return _is_malty(grain_name(s)))

static func _named(r: Dictionary, malts: Array) -> Array:
	return (r.get("specialty_malts", []) as Array).filter(func(s): return grain_name(s) in malts)

static func _first_roast(style: String) -> String:
	for s in StyleCloneDatabase.specialties_for(style):
		if _is_roast(str(s["name"])):
			return str(s["name"])
	return ""

static func _first_malty(style: String) -> String:
	for s in StyleCloneDatabase.specialties_for(style):
		if _is_malty(str(s["name"])):
			return str(s["name"])
	return DEFAULT_MALT

# ── Everything people said about one beer ────────────────────────────────────

## Notes with the same fix become one line, the most-asked-for first (praise keeps its own words):
## [{ fix, who: [names], text (what the first of them said), fits, can, change }].
static func review(recipe: Dictionary, notes: Array) -> Array:
	var by := {}
	var out: Array = []
	for n in notes:
		var fix := str(n.get("fix", "none"))
		var key := fix if fix != "none" else fix + str(n.get("text", ""))
		if not by.has(key):
			var c := change_for(recipe, fix)
			by[key] = {"fix": fix, "who": [], "text": str(n.get("text", "")), "fits": fits(recipe, fix),
				"can": bool(c["can"]), "change": str(c["text"])}
			out.append(by[key])
		var who := "%s (%s)" % [str(n.get("who", "")), str(n.get("role", ""))]
		if not who in by[key]["who"]:
			by[key]["who"].append(who)
	out.sort_custom(func(a, b):
		if a["can"] != b["can"]:
			return a["can"]
		return (a["who"] as Array).size() > (b["who"] as Array).size())
	return out

## "Night Boat" → "Night Boat v2" → "Night Boat v3" (skips names already used).
static func next_name(beer: String, taken: Array) -> String:
	var base := beer
	var n := 2
	var at := beer.rfind(" v")
	if at > 0 and beer.substr(at + 2).is_valid_int():
		base = beer.left(at)
		n = beer.substr(at + 2).to_int() + 1
	while "%s v%d" % [base, n] in taken:
		n += 1
	return "%s v%d" % [base, n]
