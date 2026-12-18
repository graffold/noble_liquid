extends RefCounted
## customer_lines.gd — every customer gripe / review / overheard line, in several
## wordings, so players don't read the same sentence over and over.
##
##   CustLines.pick("gave_up")                       → "Can't finish this one."
##   CustLines.pick("walkway", ["a forklift"])       → "Nearly tripped over a forklift!"
##
## pick() never repeats one of the last two wordings it gave for that key (so a
## run of complaints reads like different people). Placeholders (%s / %d) are the
## same, in the same order, across every wording of one key.
## Used via preload (no class_name) — see customer_base.gd / taproom_reputation.gd.

const POOLS := {
	# ── In the moment (floats over the customer) ─────────────────────────────
	"walkway": [   # %s = "a forklift", "a tank"…
		"Had to squeeze past %s…",
		"Nearly tripped over %s!",
		"Who parks %s in a bar?",
		"Dodging %s just to get a drink…",
		"Why is %s in the walkway?",
		"Excuse me, %s…",
	],
	"line_cleaner": [
		"Ugh… tastes like cleaner!",
		"Is this… soap?!",
		"Chemical aftertaste — gross.",
		"Why does this taste like a pool?",
		"Blech — cleaning fluid!",
	],
	"line_carry": [
		"Tastes a bit like the last beer…",
		"Hm, there's another beer in here…",
		"Weird — tastes like a mix.",
		"Is this two beers at once?",
		"Funny aftertaste… lines need a flush?",
	],
	"line_dirty": [
		"Something's off… dirty lines?",
		"Tastes funky. Not the good funky.",
		"Hmm… sour in a bad way.",
		"When were these lines cleaned?",
		"Off-flavour… that's not right.",
	],
	"gave_up": [
		"Not for me…",
		"I'll pass on the rest.",
		"Can't finish this one.",
		"Nope. Done.",
		"Eh… not my thing.",
		"That's enough of that.",
	],
	"bring_over": [
		"Bring it over! 🍺",
		"Over here! 🍺",
		"I'm right here! 🍺",
		"Bring it to the table! 🍺",
		"Closer, please! 🍺",
	],
	"pour_first": [
		"Pour one first! 🍺",
		"Nothing's poured yet! 🍺",
		"Bar's empty — pour me one! 🍺",
		"Got a pint ready? 🍺",
	],

	# ── End-of-day: formal complaints (inside the quotes) ────────────────────
	"formal_stale": [
		"The beer was clearly past its prime — flat and stale. A keg that old should never be on tap.",
		"Tasted like it had been sitting in the keg for months. Rotate your stock!",
		"Stale, tired beer. Check the dates on your kegs.",
		"My pint had no life left in it. Old keg — I'd bet money on it.",
		"Serving beer that old is an insult to whoever brewed it.",
	],
	"formal_walkway": [   # %s = what was in the way
		"Had to weave around %s just to get to the bar. A taproom isn't a loading dock.",
		"There was %s in the middle of the floor. Somebody is going to get hurt.",
		"Is this a bar or a warehouse? I had to get around %s.",
		"I came for a beer, not an obstacle course around %s.",
		"Please move %s out of the seating area before you open.",
	],
	"formal_messy": [
		"Messy taproom — no clean tables to sit at. Dirty glasses left everywhere; we gave up and left.",
		"Every table had someone else's empties on it. We couldn't even sit down.",
		"Sticky tables, dirty glasses, nowhere to sit. We left without ordering.",
		"Bus your tables! We stood around waiting for a clean spot, then walked.",
		"Glasses piled on every surface. Looked like nobody had cleaned all day.",
	],
	"formal_mismatch": [   # %s = wanted, %s = served
		"I asked for %s and got handed a %s. Not even close.",
		"Ordered %s. Got a %s. Does anyone listen here?",
		"Wanted %s — was given a %s instead. Completely wrong beer.",
		"How do you hear '%s' and pour a %s?",
		"I said %s. What I got was a %s. Not the same thing at all.",
	],

	# ── End-of-day: BeerApp review notes ─────────────────────────────────────
	"note_tired": [
		"tastes tired — this keg's been sitting too long",
		"stale. Old keg, no doubt about it",
		"lost all its freshness — rotate those kegs",
		"flavour's faded, like it sat around for weeks",
	],
	"note_undercarb": [
		"went flat — barely any fizz to it, felt lifeless",
		"no carbonation to speak of, drank like still water",
		"lifeless — needed way more fizz",
		"under-carbonated, fell flat on the tongue",
	],
	"note_nohead": [
		"no head at all, poured careless",
		"zero head — looked like juice in a glass",
		"flat pour, no foam, no care",
		"where's the head? sloppy pour",
	],
	"note_foamy": [
		"way too much foam — felt short-changed",
		"half the glass was foam",
		"more head than beer, felt ripped off",
		"had to wait for the foam to settle just to drink it",
	],
	"note_glass": [
		"served in the wrong glassware — hurts the whole experience",
		"wrong glass for the style, the aroma got lost",
		"nice beer, wrong glass",
		"deserves a proper glass, not this one",
	],
	"note_mismatch": [
		"not the style I wanted, but drinkable",
		"not what I ordered, still fine",
		"wrong style, but I didn't hate it",
		"wanted something else — this was okay",
	],
	"note_great": [
		"spot on — fresh, clean pour, right glass",
		"perfect pint, would order again",
		"fresh, bright, poured like a pro",
		"exactly what I wanted, beautifully served",
	],
	"note_ok": [
		"solid pour, nothing to complain about",
		"good, honest pint",
		"no complaints — solid beer",
		"does the job, well poured",
	],

	# ── End-of-day: general reviews ──────────────────────────────────────────
	"rev_walkway": [   # %s = what was in the way
		"Had to squeeze past %s just to get a beer. Nobody wants to walk round heavy equipment.",
		"Nice beer, but there was %s right in the walkway.",
		"Weird vibe walking past %s to reach the bar.",
		"Felt like a back room — had to dodge %s.",
	],
	"rev_messy": [
		"Messy taproom — no clean tables to sit in.",
		"Couldn't find a clean table anywhere.",
		"Dirty glasses everywhere, nowhere to sit.",
		"Place badly needed a good bussing.",
	],
	"rev_messy_walked": [   # %d = how many walked out
		" %d of us walked in and right back out.",
		" %d of us turned around and left.",
		" Our group of %d didn't even stay.",
	],
	"rev_great": [
		"Great taproom — fresh beer, good pours, friendly vibe. I'll be back.",
		"Love this place. Fresh pints, poured right, great atmosphere.",
		"New favourite taproom. Everything was spot on.",
		"Beer was excellent and the service was quick. Highly recommend.",
		"Can't fault it — great beer, great pours. Coming back with friends.",
	],
	"rev_decent": [
		"Decent spot.",
		"Not bad at all.",
		"Pretty good overall.",
		"Solid place for a pint.",
	],
	"rev_bad": [   # %s = the main issue
		"Disappointing. %s Won't rush back.",
		"Expected better. %s",
		"Not great. %s Probably won't return.",
		"Meh. %s There are better taprooms in town.",
	],
	"rev_walkouts": [   # %d = how many walked out
		"Waited forever and never got served — walked out. %d of us did.",
		"Nobody came to take our order. %d of us gave up and left.",
		"Sat there for ages without a drink. %d of us walked.",
		"Service was so slow that %d of us left before getting a beer.",
	],
	# the "issue" sentence used inside reviews
	"issue_warm": ["The beer was warm / past its best.", "The beer tasted old and tired.", "Beer wasn't fresh."],
	"issue_foam": ["The pours were too foamy.", "Half my glass was foam.", "Way too much head on every pint."],
	"issue_flat": ["The pours had no head.", "Pints came out with no foam at all.", "No head on the beer — looked careless."],
	"issue_undercarb": ["The beer itself was flat — not enough carbonation.", "Barely any fizz in the beer.", "Beer was under-carbonated."],
	"issue_glass": ["Beer came in the wrong glassware.", "Wrong glass for the style.", "They don't seem to know their glassware."],
	"issue_style": ["They didn't have the styles I wanted.", "Couldn't get the style I came for.", "Tap list didn't have what I was after."],
	"issue_messy": ["Messy taproom — no clean tables to sit in.", "Dirty tables everywhere.", "Nowhere clean to sit."],
	"issue_wait": ["The wait was way too long.", "Took ages to get a drink.", "Slow, slow service."],
	"issue_service": ["Service was slow.", "Service could be better.", "Staff seemed overwhelmed."],

	# ── End-of-day: overheard by a bartender (vague / specific with advice) ──
	"tip_undercarb": [
		"someone said their beer tasted flat, not enough fizz",
		"a guest said the beer had no sparkle",
		"someone grumbled that the beer was flat",
	],
	"tip_undercarb_sp": [
		"a regular said the beer needs more carbonation time in the bright tank",
		"a regular reckons that batch needed longer carbonating in the bright tank",
		"someone who knows beer said it's under-carbed — give it more time in the BBT",
	],
	"tip_warm": [
		"someone said their beer was warm / had been sitting too long",
		"a guest said the beer tasted old",
		"someone said the beer wasn't fresh",
	],
	"tip_warm_sp": [
		"a regular grumbled the beer was warm — your kegs are getting old, rotate them",
		"a regular said the kegs are getting old — rotate the stock",
		"a regular noticed the beer's lost its freshness — pour the oldest kegs first",
	],
	"tip_foamy": [
		"a customer complained about too much foam",
		"someone said their pint was mostly foam",
		"a guest muttered about all the head on their beer",
	],
	"tip_foamy_sp": [
		"table by the taps said the pours were all foam — straighten the glass later in the pour",
		"a regular said the pints are too foamy — keep the glass tilted, straighten it late",
		"someone felt short-changed by the foam — hold the tilt longer before straightening",
	],
	"tip_flat": [
		"someone said a pour looked flat / lifeless",
		"a guest said their beer had no head",
		"someone said their pint looked lifeless",
	],
	"tip_flat_sp": [
		"a guest said the beer had no head — looked careless, build a finger of foam",
		"a regular said pours need a finger of head — finish with the glass upright",
		"someone said the pints look flat — straighten up at the end for a proper head",
	],
	"tip_glass": [
		"a guest muttered about the glassware",
		"someone didn't like the glass their beer came in",
		"a guest raised an eyebrow at the glass",
	],
	"tip_glass_sp": [
		"an enthusiast noted the beer was in the wrong glass — stock the right glassware at the taps",
		"a beer geek said that style deserves a different glass — stock the right ones",
		"an enthusiast said the glassware didn't suit the beer — check which glass each style wants",
	],
	"tip_mismatch": [
		"a few people didn't get the style they wanted",
		"some guests couldn't get what they came for",
		"people kept asking for styles you don't have",
	],
	"tip_mismatch_sp": [
		"several asked for styles you didn't have on tap — consider what's pouring",
		"guests kept asking for styles not on tap — check the most-requested list",
		"the crowd wanted styles you're not pouring — brew what they ask for",
	],
	"tip_loved": [
		"someone really loved their beer",
		"a table was very happy with their pints",
		"someone said it was the best beer they'd had all week",
	],
	"tip_loved_sp": [
		"a table raved about the beer — fresh, clean, exactly their style",
		"a regular said the beer was perfect — fresh and poured right",
		"a group couldn't stop talking about how good the beer was",
	],
	"tip_cool_glass": [
		"a guest complimented the glassware.",
		"someone loved the glass their beer came in.",
		"a guest asked where you got your glasses.",
	],
}

## Wordings each key handed out most recently (indices), so pick() can skip them.
static var _recent: Dictionary = {}

## One wording for `key`, never one of the last two used for that key (when the
## pool is big enough). `args` fills %s / %d — a single value or an Array.
static func pick(key: String, args = null) -> String:
	var pool: Array = POOLS.get(key, [])
	if pool.is_empty():
		push_warning("[CustomerLines] no lines for '%s'" % key)
		return ""
	var recent: Array = _recent.get(key, [])
	var choices: Array = []
	for i in pool.size():
		if not (i in recent):
			choices.append(i)
	if choices.is_empty():
		choices = range(pool.size())
	var idx: int = choices[randi() % choices.size()]
	recent.append(idx)
	while recent.size() > mini(2, pool.size() - 1):
		recent.pop_front()
	_recent[key] = recent
	var s: String = pool[idx]
	if args != null:
		s = s % args
	return s
