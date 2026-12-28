# brad_theo_cave.gd — lesson #15: the first cave trip, Brad + Theo.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (week 2, Thu D11). Teachers: [[npc-teacher-assignments]].
#
# When: 4 days after Brad's yeast harvest (Sunday → Thursday). Brad leads; Theo
# speaks the steps marked "npc": "Theo" (and earns his own standing). Brad
# teaches the WHY (wild yeast caverns, flavor notes, ore spots, keep wild
# away from clean beer); Theo teaches the HOW (beams, dig 15 min, beam 20 min,
# rubble 90 min, gas → blackout = lose the day, "be out by taproom time").
# Code facts: cave_dig_controller DIG_TIME_MIN/BEAM_TIME_MIN/RUBBLE_CLEAR_TIME_MIN;
# 25 starter beams in CraftingInventory; tier-1 cavern notes near the entrance.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "brad_theo_cave",
		"npc": "Brad",
		"co_teachers": ["Theo"],
		"trigger": "day",
		"after": "brad_yeast_harvest",
		"days_after": 4,
		"min_hour": 7,
		"teaches": "Cave safety, beams, digging, gas, wild yeast caverns, ore, keeping wild yeast out of the brewery",
		"steps": [
			# 1 — Brad arrives
			{"type": "say", "lines": [
				"Boots! Did you bring the boots you don't love? Today's the day. THE CAVE.",
				"I brought Theo. Theo keeps people from dying in holes. I'm mostly here for the yeast."]},
			# 2 — Theo
			{"type": "say", "npc": "Theo", "lines": [
				"Theo. I fix things, I find things, I know what everything costs used.",
				"And I've pulled more than one brewer out of that cave. Let's not make you the next one."]},
			{"type": "ask", "npc": "Theo", "id": "theo_first", "trait": "Safety first, jokes second",
				"lines": ["You ever been underground?"],
				"choices": [
					{"id": "a", "text": "Never. Tell me everything.", "delta": 5.0,
						"reply": ["Good answer. The ones who think they know are the ones I carry out."]},
					{"id": "b", "text": "How hard can it be?", "delta": -2.0,
						"reply": ["…Brad, you hear that? Write that down. For the report."]},
				]},
			# 3 — go down
			{"type": "task",
				"objective": "Head down into the cave.",
				"poll": "scene:cave",
				"start_bark": "Cave's out back past the hop yard. We'll meet you at the mouth."},
			# 4 — Theo: beams + time
			{"type": "say", "npc": "Theo", "lines": [
				"Rule one. Rock wants to fall. Every few cells you dig, put a beam over your head. Close to a beam, the ceiling holds. Far from one, it starts to go.",
				"You've got starter beams. When they run out, you'll need wood. That's somebody else's lesson.",
				"Time. A dig's about fifteen minutes. A beam, twenty. A collapse leaves rubble, and clearing it is an hour and a half. So beam it before it falls."]},
			{"type": "quiz", "npc": "Theo", "xp": {"mining": 2.0},
				"lines": ["You hear creaking down a tunnel with no beams. What do you do?"],
				"choices": [
					{"id": "a", "text": "Back out and beam it.", "correct": true,
						"reply": ["Yep. Twenty minutes now beats ninety later. Or worse."]},
					{"id": "b", "text": "Dig faster before it goes.",
						"reply": ["That's how you end up under it. Back out, beam it."]},
					{"id": "c", "text": "Ignore it, caves creak.",
						"reply": ["Caves creak right before they fall. Back out, beam it."]},
				]},
			# 5 — dig + beam
			{"type": "task",
				"objective": "Dig into the rock.",
				"poll": "more:cave_digs",
				"start_bark": "Pick a wall. Swing."},
			{"type": "task",
				"objective": "Place a beam to hold up the tunnel.",
				"poll": "more:cave_beams",
				"start_bark": "Now a beam. Over your head, not behind you.",
				"done_bark": "There. Now it holds."},
			# 6 — Theo: gas
			{"type": "say", "npc": "Theo", "lines": [
				"Rule two. Deeper down, there's gas pockets. You won't see them. You'll feel it, then you'll wake up at your brewery the next morning with a headache and a lost day.",
				"Stay shallow until you've got air kegs. Crack one and you've got about a minute of clean air."]},
			# 7 — Brad: caverns
			{"type": "say", "lines": [
				"Okay, my turn. My FAVORITE turn. Little caverns in the rock, sealed off for who knows how long. Each one has its own wild yeast.",
				"And they all taste different. Near the entrance it's bright stuff. Citrus, green apple, a little yogurt. Deeper gets weird. Barnyard. Leather. Deeper than that? I've heard blue cheese. I've heard mango. I want to taste ALL of it.",
				"How do you find one? Follow your nose! It gets stronger as you get close. Then look for pale fuzz on the rock. Where the fuzz is thickest, that's the way in."]},
			{"type": "task", "optional": true,
				"objective": "(Optional) Dig until you break into a wild yeast cavern.",
				"poll": "more:caverns",
				"done_bark": "A CAVERN! Smell that! That's a flavor nobody else in town has!"},
			# 8 — Brad: ore
			{"type": "say", "lines": [
				"You'll hit ore too. Copper and quartz near the top. Quartz is glass, eventually. Deeper there's iron, nickel, limestone. That's a lot of other lessons.",
				"Me, I just want the caverns."]},
			# 9 — Brad: the important part
			{"type": "say", "lines": [
				"Now the serious bit. I'm being serious. Look at my face.",
				"This yeast does NOT come into the brewhouse. Not on your boots, not on your hands, not in a bucket. That's what got him. Wild yeast in the clean tanks. Batch after batch, sour when it shouldn't be.",
				"There's a right way to bring it up. A sealed line, a separate building. That's a whole other day."]},
			{"type": "quiz", "xp": {"sanitation": 2.0},
				"lines": ["Why does the cave yeast stay out of the brewhouse?"],
				"choices": [
					{"id": "a", "text": "It infects the clean beer.", "correct": true,
						"reply": ["Yes. Wild yeast is greedy. It moves in and never leaves."]},
					{"id": "b", "text": "It's not good yeast.",
						"reply": ["Oh, it's GREAT yeast. In the right beer. In everything else it's an infection."]},
					{"id": "c", "text": "It would die up there.",
						"reply": ["I wish. It'd thrive. That's the problem. It moves into the clean tanks."]},
				]},
			# 10 — Theo: be out by taproom time
			{"type": "say", "npc": "Theo", "lines": [
				"Rule three, and this one's not about rocks. Be out by taproom time.",
				"He'd come down here in the morning and come up three days later. Doors locked, beer going flat, people standing outside. You're a brewer first. The cave can wait."]},
			# 10b — the OG's haulage way + his old lift (user 12-02): Theo gets it running
			{"type": "task", "npc": "Theo",
				"objective": "Follow the OG's haulage way north to his old lift (clear the cave-ins).",
				"poll": "cs:player_at_og_lift",
				"start_bark": "See the lanterns along the west wall? That's his haulage way. Two spots fell in years ago. Shovel them out and follow it north.",
				"done_bark": "There she is."},
			{"type": "say", "npc": "Theo", "lines": [
				"His lift. Goes up to the top floors. He kept his still up there, and his good barrels.",
				"You can climb the ladder beside it, sure. But you're not carrying anything heavy up a ladder. Give me a minute.",
				"…Seized brake. Somebody greased it with bacon fat, I'd bet money. There. She runs."]},
			{"type": "action", "name": "theo_fix_og_lift"},
			{"type": "say", "npc": "Theo", "lines": [
				"She'll carry you and what's in your hands. That's it for now.",
				"Two ideas. Put a cage on her with hoop rails and a barrel rides up standing. Then go to a steel deck with stronger brake springs and she'll take a loaded wheelbarrow.",
				"The parts are on the lift's board. Bring me the metal and do the work, I'll stop telling you how. Probably."]},
			# 11 — personality (Brad)
			{"type": "ask", "id": "cave_feel", "trait": "Treats the cave like a treasure map",
				"lines": ["So? What do you think? Isn't it amazing?"],
				"choices": [
					{"id": "a", "text": "It's amazing. I want to find them all.", "delta": 5.0,
						"reply": ["YES. Okay. We're going to be friends. I've decided."]},
					{"id": "b", "text": "It's a lot. I'll take it slow.", "delta": 2.0,
						"reply": ["Slow is good. Theo likes slow. Theo LOVES slow."]},
					{"id": "c", "text": "Honestly, it's a contamination nightmare.", "delta": -2.0,
						"reply": ["…It's a treasure, is what it is. A treasure with rules."]},
				]},
			# 12 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Questions? For me or for Theo, he pretends he doesn't like questions."],
				"topics": [
					{"text": "How deep does it go?",
						"reply": ["Nobody knows. He went deeper than anybody. He never drew a map. Of course."]},
					{"text": "Can I sell what I dig up?",
						"reply": ["Theo says probably, and that he knows a guy. Theo always knows a guy."]},
					{"text": "When can I brew with the wild yeast?",
						"reply": ["When you've got the line and the sour house. I'll walk you through it. Soon. Ish."]},
					{"text": "What happens if I collapse a tunnel?",
						"reply": ["Theo says, and I quote, 'ninety minutes of shoveling and a lot of thinking about your choices.'"]},
				],
				"bonus": {"delta": 3.0, "trait": "Shares everything he knows",
					"reply": ["See, Theo? Curious. I told you."]},
				"skip": {"delta": 0.0, "reply": ["Okay! More time for digging."]}},
			# 13 — rewards
			{"type": "reward",
				"xp": {"mining": 5.0, "sanitation": 1.0},
				"notebook": ["cave_basics"],
				"flags": ["brad_cave_trip_done", "theo_met"]},
			{"type": "say", "npc": "Theo", "lines": [
				"One more thing. You need soda ash for glass, charred wood, rubber for gaskets. That's all in the forest. Misty knows the forest. I'll tell her you're coming."]},
		],
	}
