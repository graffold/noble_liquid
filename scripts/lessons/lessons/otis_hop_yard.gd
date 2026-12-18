# otis_hop_yard.gd — lesson #6: Otis's first meeting = farming the OG's hop yard.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (Day 3). Teacher: [[npc-teacher-assignments]].
#
# When: Day 3 or later, after Ron's Day 1 tutorial. He comes to you (he's been
# looking at your trellis) and walks you out to the hop yard.
#
# Teaches: hops come back every year, watering (hops drink ~1.5× barley, rain
# waters for you), the 5-day forecast, ripeness (best pick ≈ 2 days after
# ripe), Quick-Grow vs waiting. His personality: rewards a straight answer
# (candor), labels his own opinions, reads the season.
# Code facts: hold Q near plots to water; Quick-Grow = $30/cell, −25% grow time;
# HopHarvestSOP default target = 2 days ripe.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "otis_hop_yard",
		"npc": "Farmer Otis",
		"first_meeting": true,          # replaces his FirstMeetings scene
		"trigger": "day",
		"after": "ron_brewing_tutorial",
		"min_day": 3,
		"teaches": "Hop yard care, watering, the forecast, ripeness + pick timing, Quick-Grow",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"You the one running his place now? Otis. I farm next door.",
				"I've been out looking at your trellis. Somebody should."]},
			# 2 — his diagnosis of the OG
			{"type": "say", "lines": [
				"He made good beer. Wrong beer, wrong time. A big barrel stout in July. A crisp little lager in November.",
				"Never once looked out the window. A farm teaches you that. You don't tell the season what to do."]},
			# 3 — personality: he respects a straight answer
			{"type": "ask", "id": "first_word", "trait": "Respects a straight answer",
				"lines": ["So. What kind of brewer are you going to be?"],
				"choices": [
					{"id": "a", "text": "One who reads the season. Watch me.", "delta": 6.0,
						"reply": ["Hm. Big talk. I'll watch."]},
					{"id": "b", "text": "I was hoping you'd show me the ropes.", "delta": -2.0,
						"reply": ["Ropes. Hm. I'll show you some dirt. Ropes are your problem."]},
					{"id": "c", "text": "Honestly? I don't know yet.", "delta": 3.0,
						"reply": ["Good. Honest. Most people lie about that."]},
				]},
			# 4 — out to the yard
			{"type": "say", "lines": ["Come on. Out back."]},
			{"type": "task",
				"objective": "Head outside to the hop yard.",
				"poll": "at_hop_yard",
				"start_bark": "Trellis. Out back. I'll wait."},
			# 5 — hops + water
			{"type": "say", "lines": [
				"Hops come back every year. You don't replant. You keep them alive, and they pay you.",
				"They're thirsty, though. A hop plant drinks half again what barley does. Skip a day and it's fine. Skip a few and the cones come in small.",
				"Rain waters for you. A hot, dry day dries them out twice as fast."]},
			# 6
			{"type": "quiz", "xp": {"hop_growing": 2.0},
				"lines": ["Which one needs more water? Hops or barley?"],
				"choices": [
					{"id": "a", "text": "Hops.", "correct": true,
						"reply": ["Half again as much. Don't forget it."]},
					{"id": "b", "text": "Barley.",
						"reply": ["Barley's a weed with manners. Hops drink half again as much."]},
					{"id": "c", "text": "Same.",
						"reply": ["No. Hops drink half again what barley does."]},
				]},
			# 7 — the forecast
			{"type": "say", "lines": [
				"Your computer's got a five-day forecast. Read it every morning, same as you read your tank.",
				"Rain coming, you plan around it. Heat coming, you water early."]},
			{"type": "quiz", "xp": {"water_management": 2.0},
				"lines": ["Sunny today. Forecast says rain tomorrow. Do you water today?"],
				"choices": [
					{"id": "a", "text": "Yes. Today's still dry.", "correct": true,
						"reply": ["Right. Tomorrow's rain doesn't help today's plant."]},
					{"id": "b", "text": "No, the rain will cover it.",
						"reply": ["Tomorrow's rain is tomorrow. Today's plant is thirsty today. Water it."]},
				]},
			# 8 — water (skipped if nothing's growing, or it's raining)
			{"type": "say", "if": "raining_today", "lines": [
				"Raining today. Sky's doing your job. Enjoy it, it won't last."]},
			{"type": "say", "if": "!has_growing_hops", "lines": [
				"Nothing in the ground growing yet. Then this is for when there is. Hold the hose on them every dry day."]},
			{"type": "task", "if": "has_growing_hops",
				"objective": "Water the hop yard: stand by the plants and hold Q.",
				"poll": "hops_watered",
				"start_bark": "Hose. Hold it on them. Don't drown them, don't tickle them.",
				"done_bark": "There. They'll thank you in cones."},
			# 9 — ripeness
			{"type": "say", "lines": [
				"Ripeness. A cone turns ready, and it keeps going after. Pick it the day it turns and it's green and grassy.",
				"Give it about two days and it's at its best. Leave it a week and it's going over. Papery, cheesy. You can smell it."]},
			# 10
			{"type": "quiz", "xp": {"hop_growing": 3.0},
				"lines": ["Your cones turned ripe this morning. When do you pick for the best beer?"],
				"choices": [
					{"id": "a", "text": "Today, while they're fresh.",
						"reply": ["Fresh isn't ready. Give them about two days."]},
					{"id": "b", "text": "About two days from now.", "correct": true,
						"reply": ["Two days. You were listening."]},
					{"id": "c", "text": "Next week, let them really ripen.",
						"reply": ["By next week they've gone over. Two days."]},
				]},
			# 11 — Quick-Grow vs wait (taste/strategy, his opinion labeled)
			{"type": "say", "lines": [
				"Now. There's a feed called Quick-Grow. Thirty dollars a plant, and it comes in about a quarter faster.",
				"Your yard's due in about a week. With Quick-Grow, these come ready around the time your yeast does. You'd have wet hops the day you need them.",
				"Me? I'd let them come in on their own. But I'm not the one with a tank waiting."]},
			{"type": "ask", "id": "quick_grow", "trait": "Patient as the seasons",
				"lines": ["So. Pay to hurry them, or wait?"],
				"choices": [
					{"id": "quick", "text": "Quick-Grow. I want them for the tank.", "delta": 2.0,
						"flag": "otis_quick_grow",
						"reply": ["Your money. Put it on before they get much bigger, or it's wasted."]},
					{"id": "wait", "text": "I'll wait. Let them come in.", "delta": 3.0,
						"reply": ["Hm. Then your beer waits too. That's fine. Good beer waits."]},
					{"id": "buy", "text": "Could I just buy some of yours?", "delta": 1.0,
						"reply": ["Maybe. If I've got extra. Don't make it a habit."]},
				]},
			{"type": "task", "optional": true, "if": "flag:otis_quick_grow",
				"objective": "Put Quick-Grow on your growing hop plants (click a plant).",
				"poll": "quick_grow_applied",
				"done_bark": "That'll hurry them. Still water them."},
			# 12 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Anything else? I've got cows."],
				"topics": [
					{"text": "How old are these plants?",
						"reply": ["Older than the brewery. Treat them right and they'll outlive you too."]},
					{"text": "What did he grow?",
						"reply": ["Whatever he felt like that week. That was the problem."]},
					{"text": "What about barley?",
						"reply": ["Different lesson. Barley wants plowed ground and patience. Get your hops right first."]},
					{"text": "Do you drink beer?",
						"reply": ["Lager. In summer. In winter, something dark. Same as anybody with sense."]},
				],
				"bonus": {"delta": 3.0, "trait": "Says more than he lets on",
					"reply": ["Hm. You ask a lot. That's not a bad thing."]},
				"skip": {"delta": 0.0,
					"reply": ["Good. Neither do I."]}},
			# 13 — leaving
			{"type": "say", "lines": [
				"I'll come by. Not often. If they look bad, I'll tell you. If they look good, I won't say anything. That's how you'll know."]},
			# 14 — rewards
			{"type": "reward",
				"xp": {"hop_growing": 4.0, "water_management": 2.0},
				"notebook": ["hop_yard_care"],
				"flags": ["otis_farming_done"]},
		],
	}
