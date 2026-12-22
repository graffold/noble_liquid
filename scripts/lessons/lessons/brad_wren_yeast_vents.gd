# brad_wren_yeast_vents.gd — lesson #23 (moved up): the OG's yeast vents.
# Design: Cave_Yeast_Pipework_Design.md §1 (user 12-21). Copies the Brad
# template ([[lesson-brad-yeast-harvest]]).
#
# When: the moment the player stands in a Wild Yeast Cavern they've found, any
# day (user 12-22: "have the tutorial work anytime the player gets to the wild
# yeast caverns" — it used to wait for Brad + Theo's cave trip and the next
# morning). Brad comes down the stairs with Wren (trigger "cavern": started by
# CaveDigController, never by a brewery visit). Brad tells the story: he was the
# OG's wild-yeast buddy and got him hooked on the cave air. Wren helped the OG
# DESIGN the vents and explains how each vessel drinks the air. She's a GUEST
# ("guests"), not a first meeting — that's at her own brewery later (#28) —
# so she asks no personality question here; her quiz still moves her standing.
# The player lays the first line with the cavern prompt (CaveDigController
# show_yeast_vent_prompt, unlocked by the "yeast_vents_unlocked" flag) and
# switches the vents on at a manifold. Then they go to the Sour Warehouse
# (user 12-21): Wren explains the coolship and its flavor, why coolships are
# normally a cold-night job, and how the cave air keeps the warehouse cool
# enough to run one in summer. She asks WHEN to brew a coolship collab
# (tomorrow / in a week / wait for a cold night), which sets up
# wren_coolship_collab.gd.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "brad_wren_yeast_vents",
		"npc": "Brad",
		"co_teachers": ["Wren"],
		"guests": ["Wren"],
		"trigger": "cavern",
		"if": "cs:has_discovered_cavern",
		"teaches": "The OG's yeast vents: piping cavern air to the Sour Warehouse, blending with percent valves, how coolship/foeder/barrel/packaging pick it up, what a coolship is, and how the cave air lets it run in summer",
		"steps": [
			# 1 — Brad arrives, with company
			{"type": "say", "lines": [
				"There you are! You found one. You FOUND one! I saw it go green on the cave map and ran down the stairs.",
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
				"Okay! Lay his pipe. You're standing in the cavern, so it'll offer to run the pipe back for you, through the tunnels you've already dug. One pipe a square. Corners are free.",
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
				"Now show me his coolship. I've only ever seen it on a napkin."]},
			# 8 — the coolship (user 12-21: show it, explain it, plan a collab)
			{"type": "task",
				"objective": "Take Brad and Wren to the coolship in the Sour Warehouse.",
				"poll": "scene:sour_warehouse",
				"start_bark": "Lead the way. Sour Warehouse."},
			{"type": "say", "npc": "Wren", "lines": [
				"There it is. A coolship. Basically a giant baking pan for beer.",
				"Shallow and wide on purpose. Hot wort goes in at the end of brew day, and you leave it open all night.",
				"Two things happen. It cools down by itself, no chiller. And while it cools, wild yeast and bacteria drift down out of the air and land in it.",
				"Next day you rack it into a foeder and let them get to work. Months. Sometimes years."]},
			{"type": "say", "lines": [
				"And that's the flavor. Whatever's floating in the air ends up in your beer.",
				"Most coolship brewers get whatever lives in their rafters. You get the cave. Your cavern's notes land right in the pan."]},
			{"type": "say", "npc": "Wren", "lines": [
				"The first night gives it most of what it'll ever get from the air. Then the foeder slowly turns it tart and funky. Fruity, a bit earthy, a little barnyard if you're lucky.",
				"Two ways to ruin it. Leave it in the pan three nights or more and it starts turning to vinegar. Or brew it on a warm night."]},
			# 9 — the summer trick
			{"type": "say", "npc": "Wren", "lines": [
				"That's the old rule. Coolships only run when the nights are cold. Fall to spring, basically.",
				"In summer the pan won't cool overnight, and the vinegar bugs love the heat."]},
			{"type": "say", "lines": [
				"So every coolship brewer takes summer off. Very relaxing. Very sad."]},
			{"type": "say", "npc": "Wren", "lines": [
				"Except. This is the part he was proudest of. Cave air is cold all year. Mid-fifties up by the entrance, and colder the deeper you go.",
				"Blow that into a sealed room and the warehouse stays cool at night, even in August. Not January cold. Cold enough.",
				"Air from your shallow caverns takes the edge off a hot night. Air from deep down beats a heat wave outright.",
				"Pipe a few at once and the air comes out somewhere in between, depending on how far each valve is open.",
				"So the hottest nights might still run a little warm. A small hit, not a ruined batch. Check the coolship before you brew. It tells you how cold tonight will be over the pan."]},
			{"type": "quiz", "npc": "Wren", "xp": {"wild_fermentation": 2.0},
				"lines": ["So why can THIS coolship run in summer?"],
				"choices": [
					{"id": "a", "text": "The cave air keeps the warehouse cool at night.", "correct": true, "delta": 1.0,
						"reply": ["Exactly. The vents aren't just flavor. They're air conditioning."]},
					{"id": "b", "text": "Wild yeast works better in the heat.",
						"reply": ["The vinegar bugs do, that's the problem. It's the cave air. It keeps the room cool at night."]},
					{"id": "c", "text": "It has a chiller built in.",
						"reply": ["No chiller. That's the whole point of a coolship. It's the cave air keeping the room cool at night."]},
				]},
			# 10 — the collab: when?
			{"type": "ask", "npc": "Wren", "id": "coolship_collab_when",
				"lines": ["I want to brew on it. With you. A collab.", "When do we do it?"],
				"choices": [
					{"id": "soon", "text": "Tomorrow. Let's prove the cave air works, whatever the weather.",
						"action": "plan_coolship_collab", "when": "soon", "delta": 3.0,
						"reply": ["Ha. Good. I'll bring the grain. Have the vents on, and be ready to brew by evening."]},
					{"id": "week", "text": "Give the vents a week, so the room's full of cave air.",
						"action": "plan_coolship_collab", "when": "week", "delta": 3.0,
						"reply": ["Patient. I like it. A week, then. The room will smell like the cave by then."]},
					{"id": "cold", "text": "Let's wait for a properly cold night. The old way.",
						"action": "plan_coolship_collab", "when": "cold", "delta": 2.0,
						"reply": ["Traditional. Could be a long wait if summer's coming.", "I'll watch the weather and come when it turns cold."]},
				]},
			{"type": "say", "lines": [
				"Look at you two. Planning beer. I'm going to go cry in the truck."]},
			# 11 — rewards
			{"type": "reward",
				"xp": {"wild_fermentation": 5.0},
				"unlock": ["wild_fermentation"],
				"notebook": ["cave_yeast_vents"],
				"flags": ["yeast_vents_unlocked", "brad_wren_vents_done"]},
		],
	}
