extends RefCounted
class_name SocialLines
## Everything people say on the feed (SocialFeed). Lines use {tokens}:
##   {beer} {style} {abv} {ibu} {lo} {hi} {brewery} {you} {tag} {glass} {ideal} {fam}
##   {role} {days} {day} {event} {stars} {name}
## Nitpickers are NITPICKY, never cruel (user 12-17: "keep it nitpicky").

static func fill(line: String, t: Dictionary) -> String:
	var s := line
	for k in t:
		s = s.replace("{%s}" % k, str(t[k]))
	return s

static func pick(rng: RandomNumberGenerator, list: Array) -> String:
	return str(list[rng.randi() % list.size()]) if not list.is_empty() else ""


# ── The secret taprooms ─────────────────────────────────────
## What people write so others know they know. Never says beer or where: the "feeder"
## is the fridge, so the posts also tell you when it needs filling or cleaning up.
const CODE_WORD := "gone birding"
const BIRD_FULL := ["Gone birding. Spotted a {beer} in the wild.", "Gone birding after work. The feeder's full. That's all I'll say.",
	"Two hours, no phone signal, one very good bird. Gone birding again tomorrow.", "Gone birding. If you know, you know.",
	"My boss asked where I was. Gone birding. I don't own binoculars."]
const BIRD_EMPTY := ["Gone birding. Feeder was empty. Sad little walk home.", "Gone birding, but somebody forgot to fill the feeder.",
	"Gone birding. No birds. The feeder needs a friend."]
const BIRD_MESS := ["Gone birding. Folks, please pick up your crumbs under the feeder.", "Gone birding. Lovely spot, messy feeder. Let's keep it nice so it stays ours."]
const BIRD_COMMENT := ["Which trail? Never mind. I know.", "I don't own binoculars either.", "See you out there.", "Shhh. You'll scare the birds.",
	"Heard the seed is really good this week."]
## Someone outside the circle asks you about it in a message. HOW they ask is the clue: the
## quiet ones can keep a secret, the loud ones can't, and some don't give much away.
const BIRD_ASK_SAFE := ["I think I get the \"gone birding\" thing. Just between us: is it you? I won't say a word.",
	"No pressure, but is \"gone birding\" what I think it is? I'd keep it to myself.",
	"A friend winked at me and said \"gone birding\". I haven't told anyone. Is it yours?"]
const BIRD_ASK_UNSURE := ["What's with everyone saying \"gone birding\" on here?", "Is \"gone birding\" a you thing? Half my feed is birds.",
	"Since when does this town like birds so much? \"Gone birding\"?"]
const BIRD_ASK_LOUD := ["OK what is \"gone birding\"?? Tell me and I'll post it, my followers will LOVE it.",
	"My cousin's a park ranger and he hasn't seen any birders out there. So what's \"gone birding\"?",
	"Everyone at work wants to know what \"gone birding\" means. I told them I'd find out by lunch!"]
const BIRD_TELL := "OK, between us: look for a fridge with bird stickers, hidden just off the {trail}. Leave something in the jar and take your empties home."
const BIRD_SHRUG := "Birding? Sounds relaxing. I've got tanks to clean."
const BIRD_TOLD_BACK := ["That's the best thing I've heard all year. My lips are sealed.", "I knew it! Not a word, I promise. See you out there.",
	"You trusted me with that. Thank you. I'm buying binoculars."]
const BIRD_TOLD_LOUD := ["No WAY. This is huge.", "Ha! Amazing. I mean, I'll TRY to keep it quiet.", "Wait till they hear this."]
const BIRD_SHRUG_BACK := ["Ha. Okay, keep your birds.", "Hm. Okay then.", "Fine, be mysterious."]
const BIRD_BLAB := ["Solved it! \"Gone birding\" is a secret beer fridge off the {trail}. You're welcome, everybody!",
	"So \"gone birding\" isn't birds. It's BEER. In the woods, off the {trail}. Who's coming?"]


# ── Names ─────────────────────────────────────────────────────────────────────
const FIRST := ["Avery", "Jordan", "Sam", "Riley", "Casey", "Morgan", "Jamie", "Taylor", "Drew", "Quinn",
	"Reese", "Rowan", "Parker", "Hayden", "Emerson", "Logan", "Skyler", "Dakota", "Marlo", "Tess",
	"Gus", "Nadia", "Omar", "Priya", "Lena", "Marcus", "Hank", "Ines", "Wes", "June",
	"Theo", "Rosa", "Felix", "Mabel", "Otis", "Vera", "Desmond", "Lucia", "Kip", "Bea",
	"Dante", "Greta", "Ezra", "Pilar", "Jonah", "Mina", "Abe", "Celia", "Rory", "Nell",
	"Tobias", "Yara", "Clint", "Ada", "Moe", "Sadie", "Raj", "Wren", "Boone", "Ivy"]
const LAST := ["Kowalski", "Brennan", "Okafor", "Lindqvist", "Marsh", "Delgado", "Huang", "Fitzgerald",
	"Novak", "Abernathy", "Castillo", "Pemberton", "Yoon", "Halvorsen", "Mbeki", "Duarte", "Sato",
	"Rourke", "Fenwick", "Ibarra", "Lachance", "Whitlock", "Strand", "Barros", "Quill", "Tanaka",
	"Moreau", "Gallagher", "Petrov", "Hale", "Ashby", "Nakamura", "Ruiz", "Calloway", "Voss"]
## handle pieces, by what the person is like
const HANDLE_BITS := {
	"fan": ["sips", "beers", "pints", "cheers", "weekend", "foam", "porch"],
	"local": ["local", "regular", "barstool", "neighbor", "tuesday"],
	"tourist": ["roams", "travels", "roadtrip", "passport", "wanders"],
	"snob": ["palate", "the_critic", "tastes", "notes", "bjcp", "refined"],
	"whale": ["cellar", "vault", "whale", "hunts", "rare", "trades"],
	"collector": ["cans", "labels", "shelf", "bottles", "collects"],
	"troll": ["style_police", "actually", "bjcp_cop", "fact_checks", "per_spec", "um_ackshually"],
	"industry": ["brews", "pours", "cellarlife", "brewlife", "mash", "keg_life"],
}
const BIO := {
	"fan": ["Here for good beer and better company.", "Weekends are for patios.", "Will drive for a good pint.",
		"Dog parent. Pale ale person.", "I rate beers. Badly. Enthusiastically."],
	"local": ["Same stool, every Thursday.", "If you can walk there, it's my local.", "Neighborhood taprooms > everything.",
		"Trivia captain. Lager loyalist."],
	"tourist": ["Visiting every brewery in the valley. Taking notes.", "Road trips, flights, flights.",
		"New town, new taproom.", "Counting breweries, not calories."],
	"snob": ["Certified judge. Opinions free of charge.", "Mouthfeel matters.", "I can taste the water profile.",
		"Notes on aroma, appearance, flavor, finish. Mostly finish."],
	"whale": ["Cellar's full. Trunk's full. Heart's full.", "Bottle release lines are my cardio.", "Will trade.",
		"If it's barrel-aged and limited, I'm already in line."],
	"collector": ["Every can, every label.", "My shelf has a waiting list.", "Label art > everything.",
		"Empties rinsed, displayed, admired."],
	"troll": ["Somebody has to read the style guide.", "Just asking questions.", "Not a hater. A stickler.",
		"Numbers don't lie. Labels do."],
	"industry": ["Wet boots, dry humor.", "Cleaning is 90% of brewing.", "Behind the bar, behind the tanks.",
		"Will talk yeast at parties."],
	"seeker": ["Between gigs. Open to good breweries.", "Looking for my next brewhouse.", "Experienced, available, caffeinated."],
}

# ── Brewery posts ─────────────────────────────────────────────────────────────
const BREW_RELEASE := [
	"🍺 NEW ON TAP: {beer} — {a_style}, {abv}% ABV. Come get the first pours.",
	"It's here. {beer} ({style}, {abv}%) is pouring in the taproom right now.",
	"Fresh batch alert: {beer}. {style}. {abv}%. You know what to do.",
	"Tapping {beer} today — our take on {a_style}. {abv}% and {ibu} IBU.",
]
const BREW_NEXT := [
	"On deck 👀 {beer}, {a_style}, goes in the tank this week. Ready in about {days} days.",
	"Brew day! Today it's {beer} — {style}. Pouring in roughly {days} days.",
	"Something new in the fermenter: {beer} ({style}). Mark your calendar for ~{days} days out.",
]
const BREW_TAPLIST := ["This week on tap: {list}. Come thirsty.", "Tap list update — {list}.", "Pouring now: {list}."]
const BREW_EVENT := {
	"hype": ["Can drop Saturday 9am. Limit 4 per person. Line starts when it starts.", "Collab announcement coming Friday… 👀",
		"Merch restock + new hazy this weekend."],
	"neighborhood": ["Trivia night Thursday — teams of 4, bragging rights only.", "Live music on the patio Saturday.",
		"Dogs welcome on the patio this weekend 🐶"],
	"farm": ["Harvest's in. The fields smell incredible right now.", "Coolship night was a success. See you in a year.",
		"Bottle release next weekend — the barrels are ready."],
	"big": ["Our seasonal is now on shelves everywhere.", "Find us at your local store — new 12-pack in stores now.",
		"Brewery tours every Saturday at noon."],
}
const BREW_HIRING := ["We're hiring a {role}. Love clean floors and early mornings? DM us.",
	"Now hiring: {role}. Experience a plus, good attitude a must."]

# ── Person posts ──────────────────────────────────────────────────────────────
const CHECKIN := [
	"{beer} at {brewery} — {stars}★. {note}", "Tonight's pick: {beer} ({style}) at {brewery}. {note}",
	"{brewery}'s {beer}. {note} {stars}★", "Finally tried {beer} from {brewery}. {note}",
]
const CHECKIN_NOTE_GOOD := ["Really nicely done.", "Exactly what I wanted.", "Would order again.", "Clean, bright, easy.",
	"New favorite?", "This one's dangerous.", "Perfect patio beer."]
const CHECKIN_NOTE_MID := ["Solid, not life changing.", "Fine. Fine is fine.", "Good, not great.", "Did the job."]
const CHECKIN_NOTE_BAD := ["Not for me.", "A bit tired tonight.", "Expected more.", "Missed the mark."]
const VISIT_TAG := [
	"Had the {beer} at {you} last night — {praise}. {tag} you need to try this.",
	"Okay {tag}, I found your next spot. {you}'s {beer} is {praise}.",
	"{you} is the real deal. The {beer} was {praise}. {tag} get over there.",
]
const PRAISE := ["so good", "spot on", "unreal", "exactly right", "the best thing I drank all week"]
const SNOB_VERDICT_GOOD := ["Went to {you} on a tip. The {beer}: clean, on-style, well made. Recommended.",
	"{you}'s {beer} holds up. Good attenuation, nice finish. I'll be back."]
const SNOB_VERDICT_BAD := ["Went to {you} on a tip. The {beer} wasn't there yet. Promising, not ready.",
	"Tried {you}'s {beer}. Overhyped. Needs work on the finish."]
const NEW_LOCAL := ["Think {you} might be my new local. Third time this month 😅", "Regular status at {you}: achieved."]
const INDUSTRY_LIFE := ["12-hour brew day. Smells like mash. Worth it.", "Cleaned every keg in the building today.",
	"Nothing like a perfect pour after a long shift.", "Dry-hop day. My hands smell incredible.",
	"Packaging run done. Ears ringing, cans shining."]
const SEEKER := ["{days} years on the brew deck. Looking for my next spot — DMs open.",
	"Looking for work: cellar, packaging, brewing. Reliable and actually like cleaning.",
	"Good bartender seeking good taproom. Let's talk."]
const FAN_GENERIC := ["Nothing beats a {fam} on a day like this.", "Taproom hopping this weekend — who's in?",
	"Ranked every brewery I've been to this year. Don't @ me.", "Patio season. Need I say more?"]

# ── Comments ──────────────────────────────────────────────────────────────────
const FAN_COMMENT := ["Need this.", "Looks amazing 😍", "Saving this for Friday.", "Is this on tap tonight?",
	"That color though.", "Every time I see your posts I get thirsty.", "Love this place.", "Heading over after work!",
	"Cheers 🍻", "This looks so good."]
const FAN_COMMENT_STYLE := ["Finally {a_style}! 🙌", "{style} season is the best season.", "Love a good {style}.",
	"You had me at {style}."]
const SNOB_COMMENT := ["What hops are in this?", "Curious about the water profile on this one.",
	"Nice clarity in that pour.", "I'll be the judge of that. Literally."]
const WHALE_COMMENT := ["Any bottles of this?", "Will this be packaged? Asking for my cellar.", "Trade you for one?"]

## Nitpicks, by check. A RIGHT one only fires when the data really is off; a WRONG one is a
## nitpicker misreading (the beer is fine) — that's when a catty reply wins.
const NIT := {
	"abv_high": ["{A_style} at {abv}%? Style guide says {lo}–{hi}%. That's an IPA in a costume.",
		"{abv}% isn't {a_style}. Just saying. ({lo}–{hi}%)", "Respectfully, {abv}% is way out of range for {a_style}."],
	"abv_low": ["{abv}% for {a_style}? That's barely trying. Should be {lo}–{hi}%.",
		"A {abv}% {style} is just sparkling water with ambition. {lo}–{hi}%, folks."],
	"ibu_high": ["{ibu} IBU in {a_style}? Pick a lane. ({lo}–{hi})", "That's a lot of bitterness for {a_style}. {ibu} IBU?"],
	"ibu_low": ["{ibu} IBU in {a_style}? Where are the hops?", "{A_style} with {ibu} IBU. Bold choice. ({lo}–{hi})"],
	"srm_dark": ["That's way too dark for {a_style}. Looks like an amber.", "Color's off — {style} shouldn't look like that."],
	"srm_light": ["That's way too pale for {a_style}.", "Since when is {a_style} that light?"],
	"glass": ["{A_style} in a {glass}? The {ideal} is right there.", "Wrong glass for {a_style}, but sure."],
	"stale": ["Pretty sure that keg's been on a while. Tasted tired last night.", "Rotate your taps, folks."],
	"promise": ["You said {beer} would be on yesterday. It wasn't.", "Still waiting on that {beer} you promised…"],
	"wrong_abv": ["Pretty sure {a_style} isn't supposed to be {abv}%.", "{abv}%? That can't be in style for {a_style}."],
	"wrong_srm": ["Is it just me or is this color wrong for {a_style}?"],
}
const NIT_ROUND2 := ["Wow. Defensive much?", "Numbers don't care about your feelings.", "Still out of style. Still right.",
	"Ok, but am I wrong though?"]
const NIT_BACKS_OFF := ["Fair enough, appreciate the explanation.", "Ok, that makes sense. Might stop by.",
	"Respect for actually answering."]
const NIT_THREAD_LOSS := ["…ok I misread the label. Carry on.", "Fine. I stand corrected."]

## Your replies to a nitpick — {key: [catty, mid, polite]} (user 12-17 example lines).
const REPLY := {
	"abv": [
		"The easiest way to find a troll is to post a beer that doesn't technically fit the style.",
		"One man's {style} is another man's IPA. We just care about the quality.",
		"This beer is {colorword} in color, less aggressively hopped and much lower ABV than our IPAs — we wanted our customers to understand how and why it's different from our flagship. Come experience it and see for yourself."],
	"abv_high": [
		"The easiest way to find a troll is to post a beer that doesn't technically fit the style.",
		"One man's {style} is another man's IPA. We just care about the quality.",
		"Fair catch — we let this one run a little bigger than the guidelines on purpose. It's still {colorword}, still less aggressively hopped than our IPAs, just with more body. Come try it next to our flagship and taste the difference."],
	"ibu": [
		"Bitterness is a feature. Like your comments.",
		"Style guides are a map, not a cage. Tastes great either way.",
		"Fair question! We pushed the hops on this {style} on purpose — come try it side by side with a classic one and tell us what you think."],
	"srm": [
		"Color looks great on our end. Maybe clean your screen?",
		"It's beer-colored. We'll take it.",
		"Good eye — we used a touch more specialty malt for a deeper color. Come see it in person, it pours beautifully."],
	"glass": [
		"It tastes the same in any glass. Promise.",
		"We like this glass. Glass police, stand down.",
		"Great catch — we serve it in the {ideal} at the taproom. This was just the photo."],
	"stale": [
		"Our kegs are fresher than this take.",
		"Thanks for the note, we'll look into it.",
		"Thank you for telling us — we're checking that line today and your next pint is on us."],
	"promise": [
		"Good things come to those who wait.",
		"It's coming. Patience.",
		"You're right, and we're sorry — it needed a few more days. It'll be worth it, and the first one's on us."],
	"wrong": [
		"Read the label again, chief. It's dead in style.",
		"Pretty sure it's in style, but thanks for keeping us on our toes.",
		"Happy to clear it up — it's right inside the style guidelines. Come try it and see!"],
}
const REPLY_TONES := ["catty", "mid", "polite"]

## Your comment on someone else's post (friendly builds friendships; catty builds rivalries).
const YOU_COMMENT := {
	"friendly": ["Looks great — cheers! 🍻", "Can't wait to try this.", "Congrats on the release!", "Love to see it."],
	"catty": ["Bold choice.", "Cute.", "Interesting… take.", "Ours is better, but sure."],
}
## Breweries answering a comment on their own posts.
const BREW_REPLY_FRIENDLY := ["Thanks friend! Come by soon 🍻", "Appreciate you!", "Cheers! 🙌"]
const BREW_REPLY_CATTY := ["We'll let the beer do the talking.", "Ok 🙂", "Noted."]

# ── Messages (only named accounts) ────────────────────────────────────────────
const DM_THANKS_BACK := ["Haha thanks! Love your place.", "Of course! Big fan.", "Aw thanks, see you soon!"]
const DM_INVITE_YES := ["Ooh, I'm in. Maybe this week?", "Say less. I'll swing by.", "Free beer is my love language. See you soon!"]
const DM_INVITE_MAYBE := ["Maybe! Busy week though.", "I'll try to make it.", "Thanks — we'll see!"]
const DM_SNOB_YES := ["A {fam}? Fine. I'll come judge it.", "You've got my attention. Expect me."]
const DM_POACH_YES := ["Honestly… I've been thinking about it. Let's talk. Send me the details.",
	"You know what, yes. I'm ready for a change.", "Didn't expect this. I'm interested — I'll come by."]
const DM_POACH_NO := ["Appreciate it, but I'm happy at {brewery}.", "Ha, nice try. {brewery} treats me right.",
	"Not right now. Maybe someday."]
const DM_POACH_TOLD := ["Uh, my boss saw this. Awkward.", "Not cool to slide into my DMs like this."]
const DM_SEEKER_YES := ["Yes! When can I come in?", "That would be amazing — thank you!"]
