# theo_mythical_still.gd — Theo and the mythical still (user 11-25).
# Teacher: Theo ([[npc-teacher-assignments]] — moonshining). Design: [[moonshine-still]].
#
# When: the moment the player digs into the cave's limestone spring
# (CaveState.discover_spring → MoonshineState.maybe_start_theo). Never a
# come-to-you visitor ("trigger": "manual"); restarts on the next cave / forest
# visit if a save interrupted it (steps skip what's already done).
# Theo hears the pick, sees the old pipe, remembers the story of a still nobody
# ever found; you follow the pipe out the cave's back exit into a rock-ringed
# valley and find the old still, broken. He explains the valley (the cave is the
# only way in; the brush in the west gap could be cleared, but then anyone can
# find it) and the fix. Fixing it starts the how-to lesson (theo_still_howto).
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "theo_mythical_still",
		"npc": "Theo",
		"trigger": "manual",
		"teaches": "The cave spring, the old pipe, the hidden still valley, keeping it secret",
		"steps": [
			# 1 — Theo heard the pick
			{"type": "say", "if": "!ms:still_found", "lines": [
				"Heard your pick ringing from the mouth of the cave and figured I'd make sure you weren't under a pile of rock.",
				"…Is that WATER? Clear as glass. Smell that, chalky. That's limestone water.",
				"And look at this. Iron pipe. Old. Somebody laid this on purpose, a long time ago."]},
			{"type": "say", "if": "!ms:still_found", "lines": [
				"You ever hear the story? Out past the farm trail there's supposed to be a still. Copper, a good one. Folks swear they've smelled the smoke. Nobody's ever found it.",
				"A still needs water. Good water. Nobody knows about.",
				"Follow the pipe. I'll be right behind you."]},
			{"type": "ask", "id": "theo_still_feel", "trait": "Knows every old story in the county",
				"if": "!ms:still_found",
				"lines": ["Well? You in?"],
				"choices": [
					{"id": "a", "text": "Lead the way. I want to see it.", "delta": 4.0,
						"reply": ["Ha. Good. Mind your head on the way up."]},
					{"id": "b", "text": "Isn't that… illegal?", "delta": 1.0,
						"reply": ["Looking's not illegal. Let's look."]},
				]},
			# 2 — follow the pipe
			{"type": "task", "if": "!ms:still_found",
				"objective": "Follow the old pipe to wherever it goes.",
				"poll": "ms:still_found",
				"start_bark": "It runs back toward the front face, then straight up. Follow the rust.",
				"hints": {}},
			# 3 — the valley
			{"type": "say", "lines": [
				"Well, I'll be. There she is.",
				"Rocks all round. High ones. The only way in here is the hole we just climbed out of. Nobody's walking up on this by accident.",
				"That's why nobody ever found it. You'd have to dig your way in from the cave and follow that pipe like we did."]},
			{"type": "say", "lines": [
				"There's one gap, west side. Choked solid with old brush and brambles.",
				"You could clear it. Easy walk in from the forest, easy hauling. Easy for every hiker, every kid with a dog, and the ranger too.",
				"Leave it and the cave's your front door. Slower. But nobody follows you home."]},
			{"type": "quiz", "xp": {"mining": 1.0},
				"lines": ["So why leave that brush where it is?"],
				"choices": [
					{"id": "a", "text": "No path, nobody finds the still.", "correct": true,
						"reply": ["That's it. Every path leads somewhere, and people walk paths."]},
					{"id": "b", "text": "It's too much work to clear.",
						"reply": ["Half a day with a saw. It's not the work. It's who walks in after."]},
					{"id": "c", "text": "The trees are protected.",
						"reply": ["Ha. Nobody's checking. It's about who'd follow the path to your still."]},
				]},
			# 4 — the still
			{"type": "say", "if": "!ms:still_fixed", "lines": [
				"Now. She's a mess. Pot's dented, seals rotted out, worm's fallen right off.",
				"Copper's still good though. I can get you the patches and seals, new worm stand. Call it nine hundred, and an afternoon of work.",
				"Get her fixed and I'll show you how to run her. Properly. Nobody blows themselves up on my watch."]},
			{"type": "task", "optional": true, "if": "!ms:still_fixed",
				"objective": "(Optional) Fix the still ($900).",
				"poll": "ms:still_fixed",
				"done_bark": "There she is. Shining. Now let's learn you to run her."},
			{"type": "say", "lines": [
				"One more thing. This stays between us. You don't post about it, you don't bring friends.",
				"See you when she's fixed."]},
			{"type": "reward", "flags": ["theo_still_revealed"]},
		],
	}
