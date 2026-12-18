# first_meetings.gd — the scripted FIRST conversation with each rival brewer.
#
# Design: [[brewer-first-meetings]]. Each first meeting is the brewer's eulogy for
# the previous owner (their diagnosis of what killed the place) + a pros/cons pitch
# of their borough, then a 2-option choice that nudges your standing. The "right"
# read differs per brewer — candor wins some, deference wins others — so there is
# no universal nice answer. Two are sticky forks (Otis, Thuban); Leslie hides a
# tell only a sharp palate (>=70) sees through.
#
# Fires from NPCCharacter.interact() the first time you talk to a brewer.
class_name FirstMeetings

const SEE_THROUGH_PALATE := 70.0

const SCENES := {
	"Taproom Ron": {
		"lines": [
			"We were supposed to brew today — he'd been flaking for weeks, always down in that cave. Best beer I ever tasted. He just never cared about the parts that keep a place open.",
			"Vista Point's a quiet corner — real cachet, good margins, folks who'll pay for craft. A little lonely, a little slow. But it's got soul.",
		],
		"choices": [
			{"id": "a", "text": "Teach me what he wouldn't learn.", "delta": 6.0, "sticky": false},
			{"id": "b", "text": "I'm not him. I'll run it right.", "delta": 6.0, "sticky": false},
		],
	},
	"Farmer Otis": {
		"lines": [
			"Heard the old place changed hands. Barrel stout in July, crisp lager in November — he never read the season, or the room.",
			"Out here the land does half the work. Just don't expect the fair crowd to pay Heights prices — and half the year the Fairgrounds is a ghost town.",
		],
		"choices": [
			{"id": "a", "text": "I read the season. Watch me.", "delta": 30.0, "sticky": true},
			{"id": "b", "text": "I was hoping you'd show me the ropes.", "delta": -20.0, "sticky": true},
		],
	},
	"Taproom Liz": {
		"lines": [
			"One person can't be the brewer, the bartender, AND the cellarman. I begged him to hire help — half the time the taproom just never opened.",
			"Crystal Oasis pays top dollar and opens doors. Cold crowd, though. They'll smile at your booth and never call back.",
		],
		"choices": [
			{"id": "a", "text": "I'll build a real operation.", "delta": 12.0, "sticky": false},
			{"id": "b", "text": "How did you know him so well?", "delta": 4.0, "sticky": false},
		],
	},
	"Hipster Thuban": {
		"lines": [
			"New owner! Love it. Here's the play: cool label, skip the boring steps, people eat it up. Trust me.",
			"The Heights runs on buzz — I could have you famous by Friday.",
		],
		"choices": [
			{"id": "a", "text": "Vibe with the hustle.", "delta": 30.0, "sticky": true},
			{"id": "b", "text": "Call out the shortcuts.", "delta": -30.0, "sticky": true},
		],
	},
	"Hipster Warwick": {
		"lines": [
			"New owner, first look — hold that. The old guy? Only ever posted about beer that wasn't even on tap. You can't build hype on beer you can't pour.",
			"Come up to The Heights, I'll get you on twenty-five taps. Just know the crowd forgets you by Monday.",
		],
		"choices": [
			{"id": "a", "text": "Hype has to be backed by product — agreed.", "delta": 10.0, "sticky": false},
			{"id": "b", "text": "You'd have posted it anyway.", "delta": -8.0, "sticky": false},
		],
	},
	"Gus 'Keller' Marlow": {
		"lines": [
			"Housewarming — it's a lager, mine always is. The OG had genius beers, but nothing you'd come back for every week. No house beer that just pays the rent.",
			"Yours could be anything, mind — a hazy, a porter, whatever's you. Point is you gotta HAVE one. Clonewood stays loyal if you give 'em something steady. Conservative crowd, though.",
		],
		"choices": [
			{"id": "a", "text": "How'd you land on yours?", "delta": 12.0, "sticky": false},
			{"id": "b", "text": "Feels limiting to lean on one beer.", "delta": -6.0, "sticky": false},
		],
	},
	"Wren": {
		"lines": [
			"His bottle releases were genuinely special. Then he'd follow them with something plain and kill his own momentum. Every time.",
			"Vista Point rewards the patient — small crowd, high cachet. You build a following on your best and keep feeding it.",
		],
		"choices": [
			{"id": "a", "text": "To-style or nothing. I get it.", "delta": 10.0, "sticky": false},
			{"id": "b", "text": "People just want something new, though.", "delta": -6.0, "sticky": false},
		],
	},
	"Brad": {
		"lines": [
			"That cave strain? Incredible. I told him — own sour warehouse so it can't cross into your clean beer. He did it… eventually. Too late for a few batches.",
			"Maple Meadows is home base — warm, seasonal, and the Fairgrounds contest is your way onto a Brew Town seat. That yeast, though? Worth saving.",
		],
		"choices": [
			{"id": "a", "text": "Want to go down there with me sometime?", "delta": 12.0, "sticky": false},
			{"id": "b", "text": "Sounds like a contamination nightmare.", "delta": -6.0, "sticky": false},
		],
	},
	"Dashiell 'Dash' Okonkwo": {
		"lines": [
			"Eat first. …The OG priced like it was charity, ran events at a loss. Big heart, empty register.",
			"Come sell in Crystal Oasis when you're ready — top dollar, the right rooms. Fair warning: they'll smile and never call.",
		],
		"choices": [
			{"id": "a", "text": "I need to learn the money side.", "delta": 12.0, "sticky": false},
			{"id": "b", "text": "The beer should come first, though.", "delta": 4.0, "sticky": false},
		],
	},
	# Leslie is special-cased in choices_for() — her second option depends on palate.
	"Leslie": {
		"lines": [
			"Oh, the new owner! He was so talented, bless him — always running dry, though, and different every time. You can't build regulars on that.",
			"But you — you'll be wonderful. Clonewood's the most loyal crowd in town. Conservative, mind: lager or nothing with them.",
		],
		"choices": [],   # built dynamically
	},
}


static func canonical(name: String) -> String:
	return NpcAppearances.canonical(name)


static func has(name: String) -> bool:
	return SCENES.has(canonical(name))


static func lines_for(name: String) -> Array:
	var s: Dictionary = SCENES.get(canonical(name), {})
	return s.get("lines", [])


## Branch options for this brewer. Leslie's second option reveals her tell only
## when the player's palate is sharp enough to catch it.
static func choices_for(name: String) -> Array:
	var canon := canonical(name)
	if canon == "Leslie":
		var b: Dictionary
		if _palate() >= SEE_THROUGH_PALATE:
			b = {"id": "b", "text": "…Your warmth feels a little practiced.", "delta": 0.0, "sticky": false, "see_through": true}
		else:
			b = {"id": "b", "text": "I appreciate the welcome.", "delta": 6.0, "sticky": false}
		return [
			{"id": "a", "text": "That means a lot — thank you.", "delta": 6.0, "sticky": false},
			b,
		]
	var s: Dictionary = SCENES.get(canon, {})
	return s.get("choices", [])


## Apply the chosen branch to BrewerRelations (marks the brewer met either way).
static func apply(name: String, choice_id: String) -> void:
	var canon := canonical(name)
	var rel = _rel()
	if rel == null:
		return
	for c in choices_for(canon):
		if str(c.get("id", "")) == choice_id:
			rel.apply_first_meeting(canon, float(c.get("delta", 0.0)), bool(c.get("sticky", false)))
			return
	# Cancelled / unknown: still mark met so it doesn't loop, with no standing shift.
	rel.apply_first_meeting(canon, 0.0, false)


static func _rel():
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("/root/BrewerRelations")
	return null


static func _palate() -> float:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var ls = (ml as SceneTree).root.get_node_or_null("/root/LearningSystem")
		if ls and ls.has_method("skill"):
			return float(ls.skill("palate"))
	return 0.0
