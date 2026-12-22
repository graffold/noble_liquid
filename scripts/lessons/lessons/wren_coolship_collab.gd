# wren_coolship_collab.gd — the coolship collab with Wren (user 12-21).
# Set up at the end of brad_wren_yeast_vents.gd, where Wren asks WHEN to brew
# it: "soon" (the next day), "week" (once the vents have filled the room) or
# "cold" (wait for a cold night outside, the old way: could be months in
# summer). Wren also explains that pumping cold cave air in swings the room,
# which pulls oak in every foeder and barrel (CaveAirline.room_climate_between).
# The "coolship_collab_due" condition (LessonRunner) holds it until
# then.
#
# Brew day: brew a batch, knock it out to the Sour Warehouse, take it into the
# coolship, leave it one night (the cave air keeps the room cool, even in
# summer), then rack it to a foeder. The coolship batch is tagged
# "collab_with": "Wren". Wren is still a guest here: her real first meeting is
# at Vista Point (#28).
extends RefCounted

const WHEN := "pick:brad_wren_yeast_vents:coolship_collab_when="

static func data() -> Dictionary:
	return {
		"id": "wren_coolship_collab",
		"npc": "Wren",
		"guests": ["Wren"],
		"trigger": "day",
		"after": "brad_wren_yeast_vents",
		"if": "coolship_collab_due",
		"min_hour": 7,
		"teaches": "Using the coolship: brew, knock out to the Sour Warehouse, one night in the open pan, rack to a foeder — in any season, thanks to the cave air",
		"steps": [
			# 1 — Wren arrives (what she says depends on when you picked)
			{"type": "say", "if": WHEN + "soon", "lines": [
				"Told you I'd come. Whatever the weather's doing, let's see if his cave air holds up."]},
			{"type": "say", "if": WHEN + "week", "lines": [
				"A week of cave air. I could smell the warehouse from the road. Good sign."]},
			{"type": "say", "if": WHEN + "cold", "lines": [
				"Feel that? A proper cold night tonight. Let's do it the old way."]},
			{"type": "say", "lines": [
				"Collab day. You, me, and his coolship.",
				"Coolship beers like a simple wort. Pale malt, lots of wheat, old hops so it isn't bitter.",
				"For our first one, though? Any pale beer works. The air does the heavy lifting."]},
			# 2 — brew it and send it to the warehouse
			{"type": "task",
				"objective": "Brew a batch and send it to the Sour Warehouse from the Outside Transfer Panel.",
				"poll": "sour_wort_waiting",
				"start_bark": "Brew day! Knock it out to the warehouse, not a fermentor.",
				"hints": {
					"brew_started": "Mash in. Keep it pale.",
					"boil_started": "Nice long boil. Then straight out to the warehouse, hot.",
				},
				"done_bark": "It's on its way. Meet me at the coolship."},
			# 3 — into the coolship
			{"type": "task",
				"objective": "In the Sour Warehouse, take the wort into the coolship (Receive Batch).",
				"event": "coolship_filled",
				"start_bark": "Sour Warehouse. Coolship. Receive Batch."},
			{"type": "action", "name": "tag_coolship_collab", "with": "Wren"},
			{"type": "say", "lines": [
				"Look at it steam. Now we leave it. Pan open, doors shut, vents on.",
				"Check the coolship's note for tonight. If the cave air is doing its job, it says cold even when it's sticky outside.",
				"Tomorrow we rack it into a foeder. Not three nights. Never three nights."]},
			{"type": "say", "if": WHEN + "soon", "lines": [
				"If it's a real scorcher tonight, the pan might need a second night. That's fine. Two is fine. Three is vinegar."]},
			# 4 — one night, then the foeder
			{"type": "task",
				"objective": "Let the wort sit in the coolship overnight, then rack it into a foeder.",
				"event": "coolship_racked",
				"start_bark": "Go to bed. Come back tomorrow. Hose the coolship to a foeder.",
				"done_bark": "In it goes."},
			# 5 — what it'll taste like
			{"type": "say", "lines": [
				"Smell that? That's your cavern in there.",
				"It'll taste sweet for a while. Then the wild yeast and bacteria take over.",
				"A few months and it's tart and funky. A year and it's something special. Taste it as it goes. The foeder will tell you when."]},
			{"type": "say", "lines": [
				"One more thing. Wood breathes. Every time the room warms up, beer soaks into the staves. Every time it cools, it gets pushed back out.",
				"So every time you pump cold cave air in, every foeder and barrel in here pulls a little more oak. Next coolship brew? That's a swing for everything already aging. Plus whatever wild yeast you're blowing that day.",
				"Which means you'll never make the exact same beer twice. I love that. Some people hate it. Those people should brew lager."]},
			{"type": "ask", "id": "next_time",
				"lines": ["Your cave, my nagging. That's a real collab.", "Same time next year?"],
				"choices": [
					{"id": "a", "text": "Definitely. Maybe in the middle of summer, just to show off.", "delta": 3.0,
						"reply": ["Ha. Nobody else can do that. Deal."]},
					{"id": "b", "text": "Only if you bring the grain again.", "delta": 3.0,
						"reply": ["Fine. You bring the cave."]},
					{"id": "c", "text": "Let's see how this one turns out first.", "delta": 2.0,
						"reply": ["Fair. Wild beer makes everyone patient eventually."]},
				]},
			{"type": "say", "lines": [
				"Come up to Vista Point when it's ready. Bring a bottle. I'll show you my coolship."]},
			# 6 — rewards
			{"type": "reward",
				"xp": {"wild_fermentation": 4.0},
				"flags": ["wren_coolship_collab_done"]},
		],
	}
