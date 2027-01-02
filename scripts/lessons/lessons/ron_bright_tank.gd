# ron_bright_tank.gd — lesson #14: Ron comes back to keg the collab.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (week 2, Wed D10: the collab is READY).
#
# When: Day 10+, after Ron's first shift, the first time a fermentor reads
# READY. Teaches: bright tank (clear + carbonate), carbonation by style,
# kegs vs cases, filling a keg, batch 2's biotrans dry hop with Sunday's
# leftover wet hops (good until ~Day 14), the Brewers tab + collabs.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "ron_bright_tank",
		"npc": "Taproom Ron",
		"trigger": "tank_ready",
		"after": "ron_first_taproom_shift",
		"min_day": 10,
		"teaches": "Bright tank, carbonation, kegs vs cases, kegging, biotrans dry hop, the Brewers tab + collabs",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"Collab's ready. I could smell it from the road. Okay, I couldn't. But I knew.",
				"Today it goes from beer in a tank to beer people can buy."]},
			# 2
			{"type": "quiz", "xp": {"kegging": 2.0},
				"lines": ["First. Why don't we keg straight out of the fermentor?"],
				"choices": [
					{"id": "a", "text": "It needs to clear and get its fizz first.", "correct": true,
						"reply": ["Right. The bright tank. Beer goes in cloudy and flat, comes out clear and carbonated."]},
					{"id": "b", "text": "We could, it's just slower.",
						"reply": ["You'd be kegging cloudy, flat beer. The bright tank clears it and carbonates it."]},
					{"id": "c", "text": "The fermentor's too big.",
						"reply": ["Size isn't it. The beer's flat and cloudy in there. The bright tank fixes both."]},
				]},
			# 3 — transfer
			{"type": "say", "lines": [
				"Hose from the bottom of the fermentor to the bright tank. Open it up, move the beer over.",
				"Clean bright tank. I'm not going to say it twice. I'm going to say it a hundred times, but not twice today."]},
			{"type": "task", "if": "!bbt_has_beer",
				"objective": "Transfer the collab from the fermentor into a bright tank.",
				"poll": "bbt_has_beer",
				"start_bark": "Hose it over. Take your time, don't splash it.",
				"done_bark": "In. Look how clear it's getting already."},
			# 4 — carbonation
			{"type": "say", "lines": [
				"Fizz. Every style has a range. A pale sits in the middle. A stout wants less, soft and creamy. A Belgian wants a lot, almost like champagne.",
				"Force Carbonate on the bright tank. It pushes CO2 in. Too little and it's flat. Too much and it's all foam at the tap."]},
			{"type": "quiz", "xp": {"packaging_do": 2.0},
				"lines": ["Which one wants the most fizz?"],
				"choices": [
					{"id": "a", "text": "A stout.",
						"reply": ["Stouts like it soft. The Belgian wants the most."]},
					{"id": "b", "text": "A Belgian.", "correct": true,
						"reply": ["Yep. Lively. Stouts are the other end."]},
					{"id": "c", "text": "They're all the same.",
						"reply": ["Nope. Stouts low, pales middle, Belgians high."]},
				]},
			{"type": "task",
				"objective": "Force carbonate the bright tank.",
				"event": "carbonation_done",
				"start_bark": "Force carbonate. Then we wait a couple minutes. Good time to sweep."},
			{"type": "graded", "grader": "carb", "cases": {
				"on_target": ["Right in the range. That's a pale."],
				"low": ["A little flat. It'll pour, but it won't sparkle. Watch it next time."],
				"high": ["Bit lively. Pour it slow or it's all head."],
				"default": ["Carbonated. Good."]}},
			# 5 — kegs vs cases
			{"type": "say", "lines": [
				"Kegs or cases. Kegs go on your taps and to bars. Cases go to shops and out your door in people's hands.",
				"Kegs come back and you fill them again. Cases are gone. You need both, eventually.",
				"Me? I keg everything I can. I like a beer that comes back. But that's me."]},
			{"type": "ask", "id": "kegs_or_cases", "trait": "Old-fashioned about kegs",
				"lines": ["What do you want more of from this batch?"],
				"choices": [
					{"id": "kegs", "text": "Kegs. Taps first.", "delta": 3.0,
						"reply": ["A taproom person. Good."]},
					{"id": "cases", "text": "Cases. I want it in shops.", "delta": 2.0,
						"reply": ["Bigger reach. Smart. Don't forget your own taps."]},
					{"id": "both", "text": "Half and half.", "delta": 2.0,
						"reply": ["Hedging. Can't argue."]},
				]},
			# 5b — cases need a line, and OG never got round to mending them
			{"type": "say", "if": "lines_broken", "lines": [
				"Cases, though. That bottler hasn't run in months. The canning line either. He finally ordered the parts, and then he was gone.",
				"They're still in the crates, right where he left them. Switch a line on, see where it stops, put the right part in. You'll work it out.",
				"Kegs don't need any of that. Just saying."]},
			# 6 — fill a keg
			{"type": "task",
				"objective": "Fill a keg from the bright tank.",
				"event": "keg_filled",
				"start_bark": "Clean keg, on the bright tank, fill it.",
				"done_bark": "That's part two of the collab. In a keg. With your name on it."},
			# 7 — batch 2 biotrans (optional)
			{"type": "say", "if": "has_beer_in_tank", "lines": [
				"Your second batch. If you brewed it Monday, today's the hungry day for that yeast. The biotrans window.",
				"You've still got wet hops from Sunday. They're good for about a week. If you want to try hops early, today's the day. Your call."]},
			{"type": "task", "optional": true, "if": "has_beer_in_tank",
				"objective": "(Optional) Dry hop batch 2 during its biotrans window.",
				"poll": "biotrans_dry_hop",
				"done_bark": "Early hops. Brad's going to have opinions."},
			# 8 — Brewers tab + collabs
			{"type": "say", "lines": [
				"One more. Computer, Brewers. Everybody you've met is in there, and roughly what they think of you.",
				"People who like you teach you more. People who REALLY like you will brew with you. That's a collab, like this one."]},
			{"type": "quiz", "xp": {"business": 2.0},
				"lines": ["So how do you get someone to brew a collab with you?"],
				"choices": [
					{"id": "a", "text": "Get to know them until they like me.", "correct": true,
						"reply": ["Yep. Same as anything. Show up, listen, don't be a jerk."]},
					{"id": "b", "text": "Pay them.",
						"reply": ["Ha. Some, maybe. Most of us just want to like you."]},
					{"id": "c", "text": "Ask everybody on day one.",
						"reply": ["They'll say no. They have to like you first."]},
				]},
			# 9 — your questions
			{"type": "questions", "min": 2,
				"lines": ["We've got a few minutes while it settles. Ask me anything."],
				"topics": [
					{"text": "When do we release it?",
						"reply": ["Saturday. Biggest night. Tell people. Make noise."]},
					{"text": "How long do kegs stay good?",
						"reply": ["Cold, a good while. Hoppy beer fades first. Pour the pales young."]},
					{"text": "Did he ever keg with you?",
						"reply": ["Every collab we did. He'd show up late, with the best beer in the room. Every time."]},
					{"text": "What's the Brew Town summit?",
						"reply": ["Later. When you've got a few beers you're proud of. Then I'll drag you there."]},
				],
				"bonus": {"delta": 3.0, "trait": "Loves talking shop",
					"reply": ["You keep asking good questions. Keep doing that."]},
				"skip": {"delta": 0.0, "reply": ["Fair enough."]}},
			# 10 — rewards
			{"type": "reward",
				"xp": {"kegging": 5.0, "packaging_do": 2.0},
				"notebook": ["bright_tank_kegging"],
				"flags": ["ron_kegging_done", "collab_kegged"]},
			{"type": "schedule", "days": 3, "id": "ron_release_text",
				"lines": ["Release night. Collab on tap. I'll be the one at the end of the bar pretending not to watch."]},
		],
	}
