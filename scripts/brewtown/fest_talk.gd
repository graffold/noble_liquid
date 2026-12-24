# fest_talk.gd — what festival guests think and say (FEST DAY).
#
# A guest is plain data: { id, name, likes (a FlavorRadar spoke), rank (Taster.Rank),
# picky (−0.5…0.6) }. Opinions about YOUR beer come from the beer itself: its judged
# quality, its flavour profile, and how its IBU / colour / ABV sit in the style's range.
# So what the crowd tells you is worth listening to.
class_name FestTalk
extends RefCounted

const NAMES := ["Sam", "Alex", "Robin", "Jo", "Casey", "Riley", "Morgan", "Quinn", "Taylor", "Jamie", "Avery", "Drew",
	"Frankie", "Charlie", "Kit", "Noor", "Remy", "Sasha", "Toni", "Lee", "Mika", "Ash", "Bobbie", "Dana", "Ellis", "Finley",
	"Harper", "Indy", "Jules", "Kai", "Lou", "Marlow", "Nico", "Pat", "Reese", "Shay", "Terry", "Val", "Wynn", "Yuri"]
const WANT := {"bitter": "a proper bitter bite", "hop_aroma": "big hop aroma", "fruity": "something fruity", "spice": "a bit of spice",
	"tart": "a tart edge", "roast": "dark roasty flavour", "malt": "rich malt", "sweet": "a touch of sweetness", "body": "a full, creamy body"}

const ORDER := ["One %s, please!", "Can I try the %s?", "A %s for me!", "I'll have the %s.", "%s, thanks!", "Is that the %s? Yes please!"]
const LOVE := ["Oh wow, that's good!", "Best one yet!", "Okay, THAT'S a beer.", "I need another of these.", "Mmm. Yes.", "Now we're talking!"]
const LIKE := ["Yeah, that's nice.", "Good, clean beer.", "I'd drink that again.", "Pretty tasty!", "Easy drinking, this."]
const MEH := ["It's… fine.", "Hmm. Not sure.", "Had better today.", "It's okay.", "Bit forgettable."]
const NOPE := ["Oof. Not for me.", "Nope.", "Who brewed this?", "I'll… find a plant pot."]
const BANTER := ["Have you had a pretzel yet?", "Who's playing next?", "My feet hurt. Worth it.", "Is the line always this long?",
	"I come every single year.", "Which one was your favourite?", "Save me a spot at the table!", "The judges look so serious.", "Cheers!", "Meet you by the stage!",
	"I only came for the band. Honest.", "One more and then home.", "Smell those hops!", "I should start homebrewing."]
const BANTER_COLD := ["So warm in here!", "I'm staying by the heater.", "Perfect beer for a cold day.", "Did you see the snow out there?"]
const ABOUT_OTHERS := ["Try %s's, trust me.", "%s has the best tent today.", "The line at %s is worth it.", "I keep going back to %s."]
const ABOUT_YOU := ["Have you tried the %s?", "That %s is great!", "Who makes that %s?", "Get the %s before it's gone!"]
const STAGE := ["Woooo!", "Turn it up!", "I love this song!", "Encore!", "♪ la la laaa ♪"]
const CHEER := ["Woooo!", "Cheers to the winners!", "What a day!", "🎉", "Well deserved!", "Hooray!"]
const CHEER_YOU := ["You did it!", "I KNEW it!", "That's the one I voted for!", "🎉 🎉 🎉", "Congratulations!", "Drinks on you!"]
const JUDGE := ["Hmm.", "Nice clarity.", "Pass me the next one.", "*scribbles*", "Aroma first…", "Interesting finish."]

static func pick(pool: Array) -> String:
	return str(pool[randi() % pool.size()])

static func new_guest(id: int, rng: RandomNumberGenerator) -> Dictionary:
	var roll := rng.randf()
	return {"id": id, "name": NAMES[id % NAMES.size()], "likes": FlavorRadar.SPOKE_ORDER[rng.randi() % FlavorRadar.SPOKE_ORDER.size()],
		"rank": Taster.Rank.CASUAL if roll < 0.5 else (Taster.Rank.ENTHUSIAST if roll < 0.85 else Taster.Rank.RECOGNIZED),
		"picky": rng.randf_range(-0.5, 0.6), "seed": rng.randi() & 0xffffff}

## Out of 10. `beer` = { quality, brand, profile? }.
static func rate(guest: Dictionary, beer: Dictionary) -> float:
	var s := float(beer.get("quality", 60.0)) / 10.0 - float(guest["picky"])
	var prof: Dictionary = beer.get("profile", {})
	if prof.is_empty():        # no flavour data: a small personal swing, the same every time you ask
		s += (hash("%d|%s" % [int(guest["seed"]), str(beer.get("brand", ""))]) & 0xff) / 255.0 * 1.4 - 0.7
	else:
		var got := _spoke(beer, str(guest["likes"]))
		s += 0.7 if got >= 5.0 else (-0.5 if got < 1.5 else 0.1)
	return clampf(s, 0.5, 10.0)

static func _spoke(beer: Dictionary, spoke: String) -> float:
	return FlavorRadar.from_profile(FlavorProfile.from_dict(beer.get("profile", {})), float(beer.get("ibu", -1.0)), float(beer.get("body", -1.0))).spoke(spoke)

static func mood(score: float) -> String:
	return "love" if score >= 8.5 else ("like" if score >= 7.0 else ("meh" if score >= 5.0 else "nope"))

static func reaction(score: float) -> String:
	return pick({"love": LOVE, "like": LIKE, "meh": MEH, "nope": NOPE}[mood(score)])

## "What do you think of it?" — how much they like it + what they can actually taste.
static func opinion(guest: Dictionary, beer: Dictionary) -> String:
	var s := rate(guest, beer)
	var head: String = {"love": "I love it. Best thing in my glass all day!", "like": "I like it a lot, actually.",
		"meh": "It's all right. I'd finish it.", "nope": "Do you want the honest answer? It's not for me."}[mood(s)]
	var taste := ""
	var prof: Dictionary = beer.get("profile", {})
	if not prof.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = int(guest["seed"])
		var read = Taster.random_npc(int(guest["rank"]), rng).read(FlavorProfile.from_dict(prof),
			{"ibu": float(beer.get("ibu", -1.0)), "seed_key": str(beer.get("brand", ""))})
		var words: Array = read.notes.map(func(n): return str(n.text).to_lower().trim_suffix("?").trim_suffix("."))
		if not words.is_empty():
			taste = " I'm getting %s." % " and ".join(words.slice(0, 2))
	return "\"%s%s I'd give it %.0f out of 10.\"" % [head, taste, s]

## "What would you change?" — the most useful true thing this person could say.
static func advice(guest: Dictionary, beer: Dictionary) -> String:
	return str(advice_note(guest, beer)["text"])

## The same, with the recipe change it means: { text, fix } (see RecipeAdvice).
static func advice_note(guest: Dictionary, beer: Dictionary) -> Dictionary:
	var st = BeerStyleDatabase.get_style(str(beer.get("style", "")))
	var nm := str(beer.get("style", "beer"))
	if st:
		var ibu := float(beer.get("ibu", 0.0))
		var srm := float(beer.get("srm", 0.0))
		var abv := float(beer.get("abv", 0.0))
		if ibu > 0.0 and ibu > st.ibu_max + 2.0:
			return _tell("It's more bitter than a %s should be. Ease off the hops a bit." % nm, "less:bitter")
		if ibu > 0.0 and ibu < st.ibu_min - 2.0:
			return _tell("It needs more bite. A %s should be more bitter than this." % nm, "more:bitter")
		if abv > 0.0 and abv > st.abv_max + 0.3:
			return _tell("Strong stuff! Too strong for a %s, if you ask me." % nm, "weaker")
		if abv > 0.0 and abv < st.abv_min - 0.3:
			return _tell("Feels a little light. I'd expect a stronger %s." % nm, "stronger")
		if srm > 0.0 and srm > st.srm_max + 2.0:
			return _tell("It's darker than I expect a %s to be." % nm, "paler")
		if srm > 0.0 and srm < st.srm_min - 2.0:
			return _tell("It looks pale for a %s." % nm, "darker")
	var likes := str(guest["likes"])
	if not (beer.get("profile", {}) as Dictionary).is_empty() and _spoke(beer, likes) < 2.5:
		return _tell("It fits the style. But me, I always want %s." % WANT[likes], "more:" + likes)
	if float(beer.get("quality", 0.0)) < 75.0:
		return _tell("The idea's good. It just tastes a bit muddled. Brew it again, cleaner.", "ingredients")
	return _tell("Honestly? Don't touch a thing.", "none")

static func _tell(text: String, fix: String) -> Dictionary:
	return {"text": "\"%s\"" % text, "fix": fix}

## "What's the best beer here today?" rows = the field, best first.
static func favourite(guest: Dictionary, rows: Array, mine: Dictionary) -> String:
	var best := ""
	var bs := -1.0
	for r in rows.slice(0, 6):
		var s := rate(guest, {"brand": r["brewery"], "quality": float(r["est"])})
		if s > bs:
			bs = s
			best = str(r["brewery"])
	if not mine.is_empty() and rate(guest, mine) > bs:
		return "\"Yours, and I'm not just being polite!\""
	return "\"%s. Go and try it, it's the one to beat.\"" % best
