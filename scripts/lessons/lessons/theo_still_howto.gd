# theo_still_howto.gd — Theo shows how to run the still (user 11-25).
# Teacher: Theo. Design: [[moonshine-still]]. Follows theo_mythical_still.
#
# When: right after the player fixes the still (MoonshineState.fix_still →
# maybe_start_theo). "trigger": "manual". Steps skip what's already done.
# Teaches: the still's water is the cave spring (hook up the old pipe), then
# down to the spring to FIX THE OG'S HAND PUMP and pump a tankful (user 11-26) — a
# battery pump at the spring (solar can't charge underground), the mash (cook,
# convert with off-books malt, cool), the style rules (corn → bourbon / corn
# whiskey, limestone water = bourbon-country water), ferment overnight, then
# fire it (charred wood, smoke by day vs night) and make the cuts (heads /
# hearts / tails). Theo brings a starter kit (pipe, corn, malt, charred wood).
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "theo_still_howto",
		"npc": "Theo",
		"trigger": "manual",
		"after": "theo_mythical_still",
		"teaches": "Running the still: cave water, the pump, mashing, the cuts",
		"steps": [
			{"type": "say", "lines": [
				"Look at her. Like new. Well. Like old, but working.",
				"Brought you a starter kit. Some pipe, a sack of corn and a little malt that never saw a ledger, and a charred log for the fire."]},
			{"type": "action", "name": "theo_still_kit"},
			# water
			{"type": "say", "if": "!ms:cave_water_piped", "lines": [
				"First thing. Water. Moonshine's mostly water, and the worm needs cold water running round it to turn steam back into spirit.",
				"That old pipe ends right there. Couple feet of new pipe and it's hooked to the pot."]},
			{"type": "task", "if": "!ms:cave_water_piped",
				"objective": "Hook up the old cave pipe at the still.",
				"poll": "ms:cave_water_piped",
				"start_bark": "Open the still. Hook up the pipe."},
			# pump (user 11-26): down to the spring, fix the OG's hand pump, work it
			{"type": "say", "if": "!ms:hand_pump_fixed", "lines": [
				"Pipe's no good if nothing pushes the water uphill.",
				"The OG had an old pitcher pump down at the spring. I'd bet the leathers are rotted out. I brought a couple of new gaskets.",
				"Come on. Down the back way, follow the old pipe to the water."]},
			{"type": "task", "if": "!ms:hand_pump_fixed",
				"objective": "Go down the back exit to the spring and fix the OG's hand pump.",
				"poll": "ms:hand_pump_fixed",
				"start_bark": "Follow the pipe down. It ends at the spring.",
				"done_bark": "Hear that? Water. Now work the handle."},
			{"type": "say", "if": "!ms:has_still_water", "lines": [
				"Every stroke sends a little up the pipe to the tank at the still. Takes a while. One tankful for a mash, another to run it.",
				"Your arms'll tell you when you've had enough."]},
			{"type": "task", "if": "!ms:has_still_water",
				"objective": "Hand-pump a tankful of water up to the still.",
				"poll": "ms:has_still_water",
				"start_bark": "Pump, pump, pump.",
				"done_bark": "That's a mash's worth. Back up to the still."},
			{"type": "say", "lines": [
				"Later you'll want a battery pump down there. Does the work for you, so you don't lose an hour every time.",
				"Out on the trails you'd use solar. Down there? No sun. A panel in a cave is a very expensive rock."]},
			{"type": "quiz", "if": "!ms:cave_pump", "xp": {"water_management": 1.0},
				"lines": ["Why not a solar pump at the cave spring?"],
				"choices": [
					{"id": "a", "text": "No sun underground to charge it.", "correct": true,
						"reply": ["Right. Battery pump, and swap the battery when it's flat."]},
					{"id": "b", "text": "Solar pumps are too weak.",
						"reply": ["Plenty strong. Just no sun down there to charge one."]},
				]},
			# the mash
			{"type": "say", "lines": [
				"Now the mash. Grain's starch, and yeast can't eat starch. So you cook it, about one ninety. Then let it cool to about one fifty and the malt turns the starch to sugar. Then cool it right down to eighty for the yeast.",
				"Malt you keep off the books. Never the brewery's two-row. That's a paper trail.",
				"What you put in decides what comes out. Half corn or more, that's bourbon. Mostly corn, corn whiskey. Rye, wheat, barley, same idea. Fruit makes brandy."]},
			{"type": "say", "lines": [
				"And that water. Limestone. Folks in bourbon country swear by it. Your whiskeys'll come out a notch better on it. Nobody else in this county has it."]},
			{"type": "quiz", "xp": {"fermentation": 1.0},
				"lines": ["What does the malt do in the mash?"],
				"choices": [
					{"id": "a", "text": "Turns the starch into sugar.", "correct": true,
						"reply": ["Yep. No malt, no sugar. No sugar, no shine."]},
					{"id": "b", "text": "Adds color.",
						"reply": ["A little, sure. Mostly it turns the corn's starch into sugar the yeast can eat."]},
					{"id": "c", "text": "Keeps it from burning.",
						"reply": ["That's stirring. The malt turns the starch into sugar."]},
				]},
			{"type": "task", "if": "!ms:has_wash",
				"objective": "Mash in at the still (Theo's corn).",
				"poll": "ms:has_wash",
				"start_bark": "Put the corn in. Watch your temperatures.",
				"done_bark": "Good. Now it sits overnight and the yeast does the work."},
			# running it
			{"type": "say", "lines": [
				"Tomorrow, fire her up. One charred log. Smoke shows a lot more by day than at night, so think about when.",
				"Let folks get too suspicious and an agent comes looking. A few cold days and they forget. Barrels in the cave, he'll never find.",
				"Then the cuts. First off the still is the heads. Sharp, nasty, gives you a headache. Middle's the hearts, that's what you keep. End's the tails, oily, wet cardboard.",
				"Keep more and you get more jars, but worse ones. Keep just the hearts and it's the good stuff.",
				"Trying something new? Do a test run. A tenth of the grain, one jar, hardly any smoke. Your notebook marks where the hearts are, for the big batch."]},
			{"type": "quiz", "xp": {"fermentation": 1.0},
				"lines": ["Which part do you keep?"],
				"choices": [
					{"id": "a", "text": "The hearts, the middle.", "correct": true,
						"reply": ["The hearts. Some'll stretch a little into the edges for more jars. Your call."]},
					{"id": "b", "text": "The heads, it's the strongest.",
						"reply": ["Strongest and nastiest. Toss the heads. Keep the hearts."]},
					{"id": "c", "text": "All of it, more jars.",
						"reply": ["More jars, and every one of them bad. Keep the hearts."]},
				]},
			{"type": "schedule", "days": 1, "id": "theo_still_run_text",
				"lines": ["Your wash should be ready. The worm needs cooling water, so pump another tankful at the spring first (or let a battery pump do it). Then fire her up, mind the smoke, and keep the hearts."],
				"task": {"event": "still_run", "objective": "Run the still and make your cuts."},
				"cases": {"default": ["First jars! Taste one. …Slowly."]}},
			{"type": "reward", "flags": ["theo_still_taught"]},
		],
	}
