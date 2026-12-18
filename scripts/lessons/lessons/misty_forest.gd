# misty_forest.gd — lesson #16: Misty's first meeting = the forest.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (week 2, Fri D12). Teacher: [[npc-teacher-assignments]].
#
# When: the day after the cave trip (Theo tells her you're coming). She comes
# to the brewery and walks you to the forest. Teaches: chopping oak (timed
# swings; trees regrow, canopy thins if you overcut), tapping rubber, foraging,
# the charring pit (a log overnight → charred wood + soda ash, for glass), and
# the watershed (water runs downhill; low ground stays wet).
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "misty_forest",
		"npc": "Moss 'Misty' Rivers",
		"first_meeting": true,
		"trigger": "day",
		"after": "brad_theo_cave",
		"days_after": 1,
		"min_hour": 7,
		"teaches": "Chopping oak, tapping rubber, foraging, the charring pit (soda ash), the watershed",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"Theo said you'd need soda ash and you didn't know where it comes from. That's okay. Most people think it comes from a bag.",
				"I'm Misty. Moss, if you're my mother. Come on, the forest's better in the morning."]},
			# 2 — personality
			{"type": "ask", "id": "first_word", "trait": "Talks to trees, means it",
				"lines": ["(She stops to put her hand on your doorframe. It's old oak.)"],
				"choices": [
					{"id": "a", "text": "Are you… saying hi to it?", "delta": 3.0,
						"reply": ["Obviously. It was a tree for a hundred years before it was a door. Manners."]},
					{"id": "b", "text": "Nice wood.", "delta": 4.0,
						"reply": ["It WAS a nice tree. Thank you for noticing. Nobody notices."]},
					{"id": "c", "text": "Can we hurry? I've got a taproom.", "delta": -2.0,
						"reply": ["The forest doesn't hurry. But fine. I'll walk fast."]},
				]},
			# 3 — go to the forest
			{"type": "task",
				"objective": "Head to the forest.",
				"poll": "scene:forest",
				"start_bark": "Forest's past the creek. I'll be the one humming."},
			# 4 — chopping
			{"type": "say", "lines": [
				"Oak. Your beams, your planks, your barrels someday. Time the swing. A clean hit does more than three wild ones.",
				"Trees grow back, but slowly. Take a few and leave the rest. Clear the whole grove and the canopy thins out, and the forest gets sad. I can tell when it's sad."]},
			{"type": "task",
				"objective": "Chop an oak for wood.",
				"poll": "gained:oak_wood",
				"start_bark": "Feet apart. Watch the swing. Hit it when it's in the sweet spot.",
				"done_bark": "Good wood. Thank the tree."},
			{"type": "quiz", "xp": {"foresting": 2.0},
				"lines": ["Why not just cut the whole grove at once?"],
				"choices": [
					{"id": "a", "text": "It needs time to grow back.", "correct": true,
						"reply": ["Yes. Take a little, often. Then there's always more."]},
					{"id": "b", "text": "It'd take too long.",
						"reply": ["Time's not the problem. The forest is. It needs years to grow back. Take a little, often."]},
					{"id": "c", "text": "No reason, go for it.",
						"reply": ["…No. The canopy thins and it takes ages to come back. Take a little, often."]},
				]},
			# 5 — rubber
			{"type": "say", "lines": [
				"That one with the scars, that's a rubber tree. Tap it and it bleeds sap. Raw rubber. That's your gaskets later. Every seal in your brewery is a little bit of this tree."]},
			{"type": "task",
				"objective": "Tap a rubber tree.",
				"poll": "gained:rubber_raw",
				"done_bark": "See? It doesn't mind. It grows it back."},
			# 6 — foraging (optional)
			{"type": "say", "lines": [
				"And keep your eyes down. Wild herbs, things that grow on their own. Some of it ends up in beer. Some of it ends up in my tea."]},
			{"type": "task", "optional": true,
				"objective": "(Optional) Forage something growing wild.",
				"poll": "gained:wild_herbs",
				"done_bark": "Ooh, good find."},
			# 7 — charring pit
			{"type": "say", "lines": [
				"Now the soda ash. The charring pit. Put a log in, cover it, and leave it overnight. Slow burn, not a fire.",
				"In the morning you get charred wood, and the ash is soda ash. Theo wants it for glass. Sand, ash, and stone from the cave makes glass. Isn't that something?"]},
			{"type": "task",
				"objective": "Start a log in the charring pit.",
				"poll": "charring_started",
				"start_bark": "Log in the pit. Then leave it alone. That's the hard part.",
				"done_bark": "Now we wait. Come get it tomorrow."},
			{"type": "quiz", "xp": {"foraging": 2.0},
				"lines": ["What comes out of the charring pit tomorrow?"],
				"choices": [
					{"id": "a", "text": "Charred wood and soda ash.", "correct": true,
						"reply": ["Both. Nothing wasted."]},
					{"id": "b", "text": "Just ash.",
						"reply": ["The ash is the soda ash, and you get charred wood too. Nothing wasted."]},
					{"id": "c", "text": "Planks.",
						"reply": ["Planks are Silas's thing. The pit gives you charred wood and soda ash."]},
				]},
			# 8 — watershed
			{"type": "say", "lines": [
				"Last thing. Hear the creek? Every drop on this land runs downhill to it. That's your watershed.",
				"Low ground stays wetter. Otis knows. Plant thirsty things low and tough things high, and the land does half your watering for you."]},
			# 9 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Anything you want to know? The forest is listening. So am I."],
				"topics": [
					{"text": "Did he ever come out here?",
						"reply": ["Sometimes. Just to sit. He never took anything. I liked him for that."]},
					{"text": "What else grows here?",
						"reply": ["More than you'd think. Things change with the seasons. Come back in autumn."]},
					{"text": "Is the creek water good for brewing?",
						"reply": ["It's good for plants. For beer, ask somebody who measures things. I just drink it."]},
					{"text": "Why do you live out here?",
						"reply": ["Because it's quiet and nobody asks me to hurry. Well. Almost nobody."]},
				],
				"bonus": {"delta": 3.0, "trait": "Gentle, but notices everything",
					"reply": ["You ask like you actually want to know. That's rare."]},
				"skip": {"delta": 0.0, "reply": ["That's okay. The forest likes quiet too."]}},
			# 10 — rewards
			{"type": "reward",
				"xp": {"foresting": 4.0, "foraging": 3.0, "water_management": 1.0},
				"notebook": ["forest_basics"],
				"flags": ["misty_forest_done"]},
			{"type": "say", "lines": [
				"Come back tomorrow for your ash. And say hi to your doorframe. It'll know if you don't."]},
		],
	}
