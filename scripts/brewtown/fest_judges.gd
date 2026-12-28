# fest_judges.gd — the three judges at a FEST, and the crowd's own vote.
#
# Each judge looks for something different, so each says something different:
#   book    knows the style guide: bitterness, strength, colour, the right flavours
#   nose    is there for the flavour, and has favourites (FestDay.judge_palate)
#   craft   checks how it was brewed: off-flavours, water and salts, ingredients
# Their three scores average out to the official one (what the medals use). Drinkers score
# the beer on their own (FestTalk.rate), so the two can disagree.
#
# `beer` = FestDay.beer_info(): { brand, style, quality (drinkers'), ibu, srm, abv, body,
# profile, water, salts, flaws, age }. Every note carries a RecipeAdvice fix.
class_name FestJudges
extends RefCounted

const NAMES := ["Agnes Pilsworth", "Bram Holloway", "Cleo Marsh", "Dov Barlow", "Etta Quill", "Fitz Oakley",
	"Greta Stein", "Hank Foster", "Iris Wells", "Joaquin Reed", "Kemi Stone", "Lars Winter"]
const TRAIT := {"book": "knows the style guide by heart", "nose": "is here for the flavor", "craft": "checks how it was brewed"}
const SPREAD := 5.0             # most points a judge is above or below the official score
const OFF_STYLE := 1.5          # radar points away from the style before a judge says so
const FLAW_AT := 0.18           # what a certified judge picks up (Taster.FAULT_THRESHOLD)
const CROWD_N := 40             # drinkers who vote
const FLAVOR := {"bitter": "bitterness", "hop_aroma": "hop aroma", "fruity": "fruit", "spice": "spice", "tart": "tartness",
	"roast": "roast", "malt": "malt", "sweet": "sweetness", "body": "body"}

static func _rng(key: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	return rng

## This year's three judges: [{ name, kind, trait }].
static func panel(fest: String, year: int) -> Array:
	var rng := _rng("%s|%d|judges" % [fest, year])
	var pool: Array = NAMES.duplicate()
	var out: Array = []
	for kind in ["book", "nose", "craft"]:
		var i := rng.randi_range(0, pool.size() - 1)
		out.append({"name": pool[i], "kind": kind, "trait": TRAIT[kind]})
		pool.remove_at(i)
	return out

## What they make of a beer: [{ who, role, trait, score, text, fix }]. `official` = the score the medals use.
static func judge(beer: Dictionary, official: float, fest: String, year: int, palate: Dictionary) -> Array:
	var rng := _rng("%s|%d|%s|scores" % [fest, year, str(beer.get("brand", ""))])
	var taste := spokes(beer)
	var out: Array = []
	var leans: Array = []
	for j in panel(fest, year):
		var used: Array = out.map(func(o): return o["fix"])
		var v: Dictionary = {}
		match str(j["kind"]):
			"book": v = _book(beer, taste)
			"nose": v = _nose(beer, taste, palate, used)
			_: v = _craft(beer, official)
		leans.append(float(v["lean"]) + rng.randf_range(-1.0, 1.0))
		out.append({"who": j["name"], "role": "judge", "trait": j["trait"], "score": 0.0, "text": v["text"], "fix": v["fix"]})
	# Spread them round the official score, so the three always average out to it.
	var mid: float = (leans[0] + leans[1] + leans[2]) / 3.0
	var most := 0.001
	for l in leans:
		most = maxf(most, absf(l - mid))
	var room := minf(SPREAD, minf(official, 100.0 - official))
	var k := minf(1.0, maxf(room, 0.0) / most)
	for i in 3:
		out[i]["score"] = snappedf(official + (leans[i] - mid) * k, 0.1)
	return out

## The beer's flavour as radar spokes, {} when nobody wrote its flavour down.
static func spokes(beer: Dictionary) -> Dictionary:
	var prof: Dictionary = beer.get("profile", {})
	if prof.is_empty():
		return {}
	return FlavorRadar.from_profile(FlavorProfile.from_dict(prof), float(beer.get("ibu", -1.0)), float(beer.get("body", -1.0))).spokes

static func _say(text: String, fix: String, lean: float) -> Dictionary:
	return {"text": "\"%s\"" % text, "fix": fix, "lean": lean}

## Which number is furthest outside the style: a fix, or "".
static func out_of_style(beer: Dictionary) -> String:
	var st = BeerStyleDatabase.get_style(str(beer.get("style", "")))
	if st == null:
		return ""
	var worst := 0.0
	var fix := ""
	for row in [["ibu", st.ibu_min, st.ibu_max, 2.0, "more:bitter", "less:bitter"],
			["abv", st.abv_min, st.abv_max, 0.3, "stronger", "weaker"],
			["srm", st.srm_min, st.srm_max, 2.0, "darker", "paler"]]:
		var v := float(beer.get(row[0], 0.0))
		if v <= 0.0:
			continue
		var over := maxf(v - float(row[2]), float(row[1]) - v) / float(row[3])       # 1 = just worth saying
		if over > 1.0 and over > worst:
			worst = over
			fix = row[4] if v < float(row[1]) else row[5]
	return fix

static func _book(beer: Dictionary, taste: Dictionary) -> Dictionary:
	var style := str(beer.get("style", "beer"))
	match out_of_style(beer):
		"more:bitter": return _say("Not bitter enough for %s." % style, "more:bitter", -3.0)
		"less:bitter": return _say("Too bitter for %s." % style, "less:bitter", -3.0)
		"stronger": return _say("It drinks light. %s should be stronger." % style, "stronger", -3.0)
		"weaker": return _say("Too strong for %s." % style, "weaker", -3.0)
		"darker": return _say("Too pale for %s." % style, "darker", -2.5)
		"paler": return _say("Too dark for %s." % style, "paler", -2.5)
	var ref := RecipeAdvice.style_spokes(style)
	if not taste.is_empty() and not ref.is_empty():
		var worst := ""
		for s in FlavorRadar.SPOKE_ORDER:
			if absf(float(taste[s]) - float(ref[s])) > maxf(OFF_STYLE, absf(float(taste.get(worst, 0.0)) - float(ref.get(worst, 0.0)))):
				if float(taste[s]) > float(ref[s]) or RecipeAdvice.style_has(style, s):
					worst = s
		if worst != "":
			if float(taste[worst]) > float(ref[worst]):
				return _say("The guide doesn't ask for that much %s in %s." % [FLAVOR[worst], style], "less:" + worst, -2.0)
			return _say("%s should have more %s than this." % [style, FLAVOR[worst]], "more:" + worst, -2.0)
	return _say("Right out of the style guide. That's %s." % style, "none", 2.0)

static func _nose(beer: Dictionary, taste: Dictionary, palate: Dictionary, used: Array) -> Dictionary:
	var style := str(beer.get("style", "beer"))
	if taste.is_empty():
		if float(beer.get("quality", 0.0)) >= 75.0:
			return _say("Lovely smell. I went back for another sip.", "none", 1.5)
		return _say("I couldn't pick out one clear flavor.", "simplify", -1.5)
	var hate := str(palate.get("hates", ""))
	var ref := RecipeAdvice.style_spokes(style)
	if hate != "" and not "less:" + hate in used and float(taste.get(hate, 0.0)) > float(ref.get(hate, 0.0)) + 0.8:
		return _say("The %s gets in the way for me." % FLAVOR[hate], "less:" + hate, -2.0)
	var appeal = FlavorAppealCalculator.evaluate(FlavorProfile.from_dict(beer["profile"]))
	if appeal.note_count >= 3 and appeal.coherence < 0.35:
		return _say("There's a lot going on, and it doesn't all get along.", "simplify", -2.0)
	for want in palate.get("likes", []):        # only things this kind of beer really has
		if RecipeAdvice.style_has(style, want) and float(taste.get(want, 0.0)) < 6.0 \
				and not "more:" + str(want) in used and not "less:" + str(want) in used:
			return _say("Nice, but I kept looking for more %s." % FLAVOR[want], "more:" + str(want), -0.5)
	var key: String = appeal.dominant_note
	return _say("I get %s straight away. Lovely." % Taster.note_word(key).to_lower() if key != "" else "Clean and easy to drink.", "none", 2.0)

static func _craft(beer: Dictionary, official: float) -> Dictionary:
	var flaws: Dictionary = beer.get("flaws", {})
	var worst := ""
	for f in Taster.FAULTS:
		if float(flaws.get(f, 0.0)) >= maxf(FLAW_AT, float(flaws.get(worst, 0.0))):
			worst = f
	if worst != "":
		return _say("I'm tasting %s. That's %s." % [str(Taster.FAULTS[worst]["plain"]).to_lower(), Taster.FAULTS[worst]["cause"]], "flaw:" + worst, -3.0)
	var style := str(beer.get("style", ""))
	var water := str(beer.get("water", ""))
	var c := BrewSalts.check(beer.get("salts", {}), style, water, float(beer.get("srm", 0.0)), float(beer.get("water_ppm", -1.0)))
	if c["say"] == "wrong":
		return _say("There's a salt in here that doesn't suit %s." % style, "salt:" + str(c["salt"]), -2.0)
	if beer.get("age", "") == "old":
		return _say("It's past its best. This was a better beer a few weeks ago.", "fresh:old", -1.5)
	if beer.get("age", "") == "young":
		return _say("Good beer, opened too soon. Give the next one time.", "fresh:young", -1.0)
	var sour := str(beer.get("sour", ""))
	if sour != "":
		return _say("Well brewed, but %s." % SourFinish.taste({"key": sour.get_slice(":", 0), "say": sour.get_slice(":", 1)}), "sour:" + sour, -0.5)
	if water != "" and c["salt"] != "" and float(c["added"]) <= 0.0:
		return _say("Cleanly brewed, but the water isn't doing much. A little %s would%s" % [BrewSalts.salt_name(c["salt"]).get_slice(" (", 0).to_lower(), " help. It lifts the mash pH." if c["salt"] == "baking_soda" else " help."], "salt:" + str(c["salt"]), -1.0)
	if c["say"] in ["low", "high"]:
		return _say("Well brewed. %s" % BrewSalts.clue(c), ("saltmore:" if c["say"] == "low" else "saltless:") + str(c["salt"]), -0.5)
	if official < 80.0:
		return _say("No faults. Better malt and hops would lift it.", "ingredients", -0.5)
	return _say("Spotless. I can't find anything wrong with how it was brewed.", "none", 2.0)

# ── The crowd ────────────────────────────────────────────────────────────────

## The drinkers who vote (the same ones all day, and after a reload).
static func _voters(fest: String, year: int) -> Array:
	var rng := _rng("%s|%d|voters" % [fest, year])
	var out: Array = []
	for i in CROWD_N:
		out.append(FestTalk.new_guest(i, rng))
	return out

## The drinkers' score for your beer, out of 100 like the judges'.
static func crowd_score(beer: Dictionary, fest: String, year: int) -> float:
	var sum := 0.0
	for g in _voters(fest, year):
		sum += FestTalk.rate(g, beer)
	return snappedf(sum / CROWD_N * 10.0, 0.1)

## The drinkers' score for a rival (their judges' score, moved a little either way).
static func rival_crowd(brewery: String, judged: float, fest: String, year: int) -> float:
	return snappedf(clampf(judged - 1.0 + _rng("%s|%d|%s|crowd" % [fest, year, brewery]).randfn(0.0, 4.0), 5.0, 100.0), 0.1)

## Two drinkers who said something different: [{ who, role, score, text, fix }].
static func crowd_notes(beer: Dictionary, fest: String, year: int, n := 2) -> Array:
	var out: Array = []
	for g in _voters(fest, year):
		var a := FestTalk.advice_note(g, beer)
		if out.any(func(o): return o["fix"] == a["fix"]):
			continue
		out.append({"who": g["name"], "role": "drinker", "score": snappedf(FestTalk.rate(g, beer) * 10.0, 1.0), "text": a["text"], "fix": a["fix"]})
		if out.size() == n:
			break
	return out
