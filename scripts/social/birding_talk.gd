# birding_talk.gd — the hype brewers live on Lauter. Once "gone birding" is going round
# (SocialFeed.birding_buzz), one of them (TALK) asks you about it IN PERSON when you talk to
# them. Tell them the truth or shrug it off; you never admit it online.
#
# Whether they keep it depends on who they are and how you stand with them (KEEPS_AT). The
# right one becomes a closer friend. The wrong one posts it a day or two later
# (SocialFeed._birding_blabs → Trails.word_got_out). One brewer asks a day, and if you
# shrug it off they may ask again later. Remembered in SocialFeed.bird_talk.
class_name BirdingTalk

const TRUST_GAIN := 12.0
const DODGE_COST := 3.0        # a friend can tell when you're dodging
const ASK_AGAIN_DAYS := 14
const TELL := "It's a fridge the OG left. Bird stickers and all."
const SHRUG := "Birding? I've got tanks to clean."

## Your standing with them has to be at least this for the secret to stay put: Sloane likes
## things exclusive, Warwick has to like you, Jace has to be a friend, Thuban a close one.
const KEEPS_AT := {"Sloane Archer": 0.0, "Hipster Warwick": 15.0, "Jace Kim": 45.0, "Hipster Thuban": 80.0}

## ask / kept (told, and they keep it) / loud (told, and they don't).
const TALK := {
	"Hipster Thuban": {"ask": ["OK, \"gone birding\" is the best thing on Lauter and I am LOSING it. Who's behind it? What's the brand?", "Tell me. I could have it trending by tonight."],
		"kept": "And I can't post it. This is the hardest thing you've ever asked me to do. ...Fine. For you.", "loud": "No WAY. A secret fridge?! I won't post it. I mean, I'll barely post it."},
	"Hipster Warwick": {"ask": ["So. \"Gone birding\". That's real hype, and nobody's claiming it. That kills me.", "If it's you, I'd want the first photo. If you say no photo, I can do no photo. Probably."],
		"kept": "And you never posted it yourself. Respect. Camera's away. This one's off the record.", "loud": "A hidden fridge. The light out there must be unreal. One photo. Tiny one."},
	"Jace Kim": {"ask": ["Bro. \"Gone birding\". I've got fifty thousand followers asking ME what it means, and I don't know. Me!", "Just say it's you. I'll tag you and everything."],
		"kept": "That's so good it hurts. And I'm telling nobody, because you asked. Look at me, growing.", "loud": "YOOO. OK. OK. I'm calm. I am not already typing."},
	"Sloane Archer": {"ask": ["\"Gone birding.\" No address, no names, no price list. Whoever did that understands exclusivity.", "I collect quiet things. Is it yours?"],
		"kept": "No sign, no list, no line. Darling, it's perfect. Telling people would ruin it.", "loud": "Hm. A better secret than my lounge has. I'm afraid I can't have that."},
}


static func _feed(n: Node) -> Node:
	return n.get_node_or_null("/root/SocialFeed")


static func wants_to_ask(n: Node, who: String) -> bool:
	var sf = _feed(n)
	var rel = n.get_node_or_null("/root/BrewerRelations")
	if sf == null or rel == null or not TALK.has(who) or not sf.birding_buzz():
		return false
	if FirstMeetings.has(who) and not rel.has_met(who):
		return false   # hello comes first
	var today: int = sf._today()
	for other in sf.bird_talk:
		var t: Dictionary = sf.bird_talk[other]
		if int(t.day) == today:
			return false   # one a day
		if str(other) == who and (bool(t.told) or today - int(t.day) < ASK_AGAIN_DAYS):
			return false
	return true


static func will_keep(n: Node, who: String) -> bool:
	return float(n.get_node("/root/BrewerRelations").get_rapport(who)) >= float(KEEPS_AT[who])


## The whole chat: they ask, you pick, they answer.
static func run(n: Node, who: String, shown: String, variant: String = "") -> void:
	var pd = n.get_node("/root/PortraitDialogue")
	var slug := PortraitLibrary.slugify(shown)
	var tree := n.get_tree()
	pd.say_with_choices(slug, TALK[who].ask, shown, [{"id": "tell", "text": TELL}, {"id": "shrug", "text": SHRUG}], variant)
	var id = await pd.choice_made
	var line := answer(n, who, str(id) == "tell")
	await tree.process_frame   # the choice box closes first
	pd.say(slug, line, shown, variant)
	await pd.finished


## What your pick does. Returns what they say back.
static func answer(n: Node, who: String, tell: bool) -> String:
	var sf = _feed(n)
	var rel = n.get_node("/root/BrewerRelations")
	var keeps := will_keep(n, who)
	var said: Dictionary = TALK[who]
	var t := {"day": sf._today(), "told": tell}
	sf.bird_talk[who] = t
	if not tell:
		if rel.is_friend(who):
			rel.adjust_standing(who, -DODGE_COST)
			return "Mm-hm. Tanks. If you say so."
		return "Ha. All right then. Keep your birds."
	if keeps:
		rel.adjust_standing(who, TRUST_GAIN)
		return str(said.kept)
	t["blab_day"] = int(t.day) + randi_range(1, 2)
	t["spot"] = sf.birding_spot()
	return str(said.loud)
