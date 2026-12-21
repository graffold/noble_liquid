# brad_wren_yeast_vents.gd — lesson #23 (moved up): the OG's yeast vents.
# Design: Cave_Yeast_Pipework_Design.md §1 (user 12-21). Copies the Brad
# template ([[lesson-brad-yeast-harvest]]).
#
# When: the first Wild Yeast Cavern has been found (after Brad + Theo's cave
# trip). Brad comes by the brewery with Wren. Brad tells the story: he was the
# OG's wild-yeast buddy and got him hooked on the cave air. Wren helped the OG
# DESIGN the vents and explains how each vessel drinks the air. She's a GUEST
# ("guests"), not a first meeting — that's at her own brewery later (#28) —
# so she asks no personality question here; her quiz still moves her standing.
# The player lays the first line with the cavern prompt (CaveDigController
# show_yeast_vent_prompt, unlocked by the "yeast_vents_unlocked" flag) and
# switches the vents on at a manifold.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "brad_wren_yeast_vents",
		"npc": "Brad",
		"co_teachers": ["Wren"],
		"guests": ["Wren"],
		"trigger": "day",
		"after": "brad_theo_cave",
		"if": "cs:has_discovered_cavern",
		"min_hour": 7,
		"teaches": "The OG's yeast vents: piping cavern air to the Sour Warehouse, blending with percent valves, how coolship/foeder/barrel/packaging pick it up",
		"steps": [
			# 1 — Brad arrives, with company
			{"type": "say", "lines": [
				"You found one. You FOUND one! Theo told me. I haven't slept.",
				"Okay. I brought someone. Don't be weird. I mean, be a little weird, she likes that."]},
			{"type": "say", "npc": "Wren", "lines": [
				"Wren. I brew wild beer up at Vista Point.",
				"I'm not here to visit. I'm here because I want to see if his vents still work."]},
			# 2 — Brad: the story
			{"type": "say", "lines": [
				"So. The OG and me. We used to swap cultures. Jars of goo in the mail, basically. Best friendship of my life.",
				"I'm the one who told him the cave air was alive. Big mistake. He got obsessed.",
				"He wanted the cave to breathe into the Sour Warehouse. His yeast vents. The manifold at the cave mouth? His. The intake in the warehouse? His. All he was missing was the pipe in between."]},
			{"type": "say", "npc": "Wren", "lines": [
				"I drew the plans with him. Three summers of napkins.",
				"He got both ends built and ran out of time. So the pipe's yours."]},
			# 3 — Wren: who drinks the air
			{"type": "say", "npc": "Wren", "lines": [
				"Here's what the air does once it's in the warehouse.",
				"The coolship drinks the most. Hot wort, wide open, one night. That night does most of the work.",
				"Foeders breathe it slowly, over a whole season. Barrels take a little. And on packaging day, whatever's blowing gives it one last light touch before it's sealed."]},
			{"type": "quiz", "npc": "Wren", "xp": {"wild_fermentation": 2.0},
				"lines": ["Which vessel picks up the most cave air?"],
				"choices": [
					{"id": "a", "text": "The coolship.", "correct": true, "delta": 2.0,
						"reply": ["Right. Wide open, hot wort, one night. It's the whole point of a coolship."]},
					{"id": "b", "text": "The foeder.",
						"reply": ["The foeder's slow and steady. The coolship drinks the most. One night, wide open."]},
					{"id": "c", "text": "The barrels.",
						"reply": ["Barrels sip. The coolship gulps. One night, wide open."]},
				]},
			# 4 — Brad: taste
			{"type": "ask", "id": "vents_flavor", "trait": "Chases flavor first, plans later",
				"lines": ["If you could only pipe ONE cavern, which flavor would you chase?"],
				"choices": [
					{"id": "a", "text": "Whatever's brightest. Citrus, green apple.", "delta": 3.0,
						"reply": ["A crowd-pleaser! Bright and juicy. People will LINE UP."]},
					{"id": "b", "text": "The funkiest one I can find.", "delta": 4.0,
						"reply": ["Leather. Barnyard. YES. Wren's smiling. That's rare. Write it down."]},
					{"id": "c", "text": "I'd want to taste them all first.", "delta": 3.0,
						"reply": ["Taste first, choose later. Very Wren of you. She's pretending not to be pleased."]},
				]},
			# 5 — Wren: blending
			{"type": "say", "npc": "Wren", "lines": [
				"You don't have to choose, though. That was his whole idea.",
				"Every cavern you pipe blows at once. Each one gets a valve, and the valve turns from zero to a hundred percent.",
				"Want a quarter White Grape and three quarters Citrus? Turn the valves. He wanted to play the cave like a mixing desk."]},
			# 6 — Brad: the serious bit
			{"type": "say", "lines": [
				"Serious face again. The vents go to the Sour Warehouse. ONLY the Sour Warehouse.",
				"Sealed line, separate building, separate gear. Never the clean brewhouse. Not one hose. That's what got him."]},
			# 7 — the line
			{"type": "say", "lines": [
				"Okay! Go lay his pipe. Walk into your cavern and it'll offer to run the pipe back for you, through the tunnels you've already dug. One pipe a square. Corners are free.",
				"Take the shortest way, or walk it yourself and the pipe follows your footsteps. Click any pipe after to swap in a T, a cross or a valve."]},
			{"type": "reward", "flags": ["yeast_vents_unlocked"]},
			{"type": "task",
				"objective": "Walk into your Wild Yeast Cavern and lay the yeast-vent pipe back to the cave entrance.",
				"poll": "cs:any_cavern_on_vents",
				"start_bark": "Into the cavern. It'll ask you. Say yes!",
				"hints": {"yeast_cavern_piped": "That's it! Now the manifold."},
				"done_bark": "He'd have cried. I'm crying. It's the cave air."},
			{"type": "task",
				"objective": "Turn on the yeast vents at a manifold (cave mouth or Sour Warehouse).",
				"poll": "vents_on",
				"start_bark": "Last thing: either manifold. One battery runs it three days."},
			{"type": "say", "npc": "Wren", "lines": [
				"…It still works. He'd be insufferable about it.",
				"Come up to Vista Point sometime. I'll show you my coolship. Bring a beer from this air."]},
			# 8 — rewards
			{"type": "reward",
				"xp": {"wild_fermentation": 5.0},
				"unlock": ["wild_fermentation"],
				"notebook": ["cave_yeast_vents"],
				"flags": ["yeast_vents_unlocked", "brad_wren_vents_done"]},
		],
	}
