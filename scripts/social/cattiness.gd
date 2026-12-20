extends RefCounted
class_name Cattiness
## Persistent cattiness meter. Each catty comment / reply the player publishes
## bumps the count; generated wording escalates across four tiers.

const TIER_MILD := 0
const TIER_SNARKY := 1
const TIER_SPICY := 2
const TIER_UNHINGED := 3

## Count thresholds: 0–2 mild, 3–5 snarky, 6–9 spicy, 10+ unhinged.
const TIER_AT := [0, 3, 6, 10]

const TIER_NAMES := ["mild shade", "snarky", "spicy drama", "unhinged brewery beef"]

const COMMENT_TIERS := [
	["Bold choice.", "Cute.", "Interesting… take.", "Ours is better, but sure."],
	["That's certainly a beer.", "Adorable that you posted this.", "We'll pretend we didn't see the haze.", "Cute tap list. Ours still slaps."],
	["Imagine posting this unironically.", "The audacity. The foam. The nerve.", "We've seen better beer in a boot.", "This is why people drink well drinks."],
	["Delete the brewery. We'll wait.", "Your yeast filed a restraining order.", "This post is a cry for a real IPA.", "Congrats on inventing disappointment on tap."],
]

const REPLY_TIERS := {
	"abv": [
		"The easiest way to find a troll is to post a beer that doesn't technically fit the style.",
		"Keep clutching the style guide. We'll keep pouring.",
		"If the guidelines paid your rent, this comment would still be unemployed.",
		"Come say that over a pint — if you can find the taproom without a hall monitor.",
	],
	"abv_high": [
		"The easiest way to find a troll is to post a beer that doesn't technically fit the style.",
		"We let it run big on purpose. Cry into a session beer.",
		"Out of range? So is your personality, and we still let you comment.",
		"We'll brew what we want. You can keep measuring with a ruler.",
	],
	"ibu": [
		"Bitterness is a feature. Like your comments.",
		"If you wanted less bite, try the comments section at a soda fountain.",
		"Those IBUs are milder than this nitpick. Wild.",
		"We'll hop it again just so you have something new to cry about.",
	],
	"srm": [
		"Color looks great on our end. Maybe clean your screen?",
		"It's beer-colored. Your take is beige.",
		"If the pour offends you, wait till you taste a personality.",
		"We'll dye the next batch to match your envy.",
	],
	"glass": [
		"It tastes the same in any glass. Promise.",
		"Glass police, stand down. The beer is fine.",
		"We'll serve the next one in a boot if it keeps you typing.",
		"Bring your own snifter and your own brewery while you're at it.",
	],
	"stale": [
		"Our kegs are fresher than this take.",
		"Rotate your opinions. The keg is fine.",
		"If anything's stale here, it's this comment thread.",
		"Come taste it before you write fanfic about our cooler.",
	],
	"promise": [
		"Good things come to those who wait.",
		"It's coming. Your patience isn't.",
		"We'll drop it when it's ready — not when your notifications itch.",
		"Keep refreshing. The beer still won't care.",
	],
	"wrong": [
		"Read the label again, chief. It's dead in style.",
		"Wrong and loud. A classic pairing.",
		"You misread it. Again. We're starting a punch card.",
		"Imagine being this confident and this incorrect in public.",
	],
}

static func tier_for_count(count: int) -> int:
	var n: int = maxi(count, 0)
	var tier := TIER_MILD
	for i in TIER_AT.size():
		if n >= int(TIER_AT[i]):
			tier = i
	return mini(tier, TIER_UNHINGED)

static func tier_name(count: int) -> String:
	return str(TIER_NAMES[tier_for_count(count)])

static func comment_lines(count: int) -> Array:
	return COMMENT_TIERS[tier_for_count(count)]

static func reply_line(count: int, key: String) -> String:
	var pool: Array = REPLY_TIERS.get(key, REPLY_TIERS["wrong"])
	return str(pool[tier_for_count(count)])

static func pick_comment(rng: RandomNumberGenerator, count: int) -> String:
	var lines: Array = comment_lines(count)
	if lines.is_empty():
		return "Cute."
	return str(lines[rng.randi() % lines.size()])
