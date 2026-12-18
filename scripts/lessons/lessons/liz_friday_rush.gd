# liz_friday_rush.gd — lesson #8: Liz's first meeting, as a customer at the
# Friday rush. Copies the Brad template ([[lesson-brad-yeast-harvest]]).
# Schedule: [[story-act1-opening]] (Day 5). Teacher: [[npc-teacher-assignments]]
# (hiring, staff, planner → her week-2 lesson; this one only plants it).
#
# When: a Friday (Day 5+) while the taproom is OPEN, after Ron's first shift.
# She watches you brew-check, pour and bus tables alone, then asks the obvious.
# Her thread: she knew the OG better than she lets on ("the one who knows").
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "liz_friday_rush",
		"npc": "Taproom Liz",
		"first_meeting": true,          # replaces her FirstMeetings scene
		"trigger": "day",
		"after": "ron_first_taproom_shift",
		"min_day": 5,
		"friday": true,
		"taproom_open": true,
		"teaches": "Why one person can't run a brewery alone; plants hiring + staff",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"Busy night. Don't mind me, I'll wait. I'm good at waiting.",
				"Liz. Crystal Oasis. I've got a taproom across town. Bigger than this. Not better. Bigger."]},
			# 2 — she watches you work (count task, graded)
			{"type": "say", "lines": [
				"Go on, you've got people waiting. I'll watch. Professional curiosity."]},
			{"type": "task",
				"objective": "Keep the Friday rush moving: serve 4 guests.",
				"event": "customer_served", "count": 4,
				"start_bark": "Go. I'm timing you. Kidding. Mostly.",
				"hints": {
					"customer_walked_out": "That table just left. You can't be everywhere. That's sort of my point."}},
			{"type": "graded", "grader": "shift", "cases": {
				"great": ["Huh. You're fast. That's not a compliment, exactly. That's a warning."],
				"ok": ["Not bad. But you were running. Nobody can run every night."],
				"rough": ["You're drowning. Not your fault. That's a three-person job you're doing alone."],
				"default": ["Well. You survived."]}},
			# 3 — her diagnosis of the OG
			{"type": "say", "lines": [
				"He did this too, you know. Brewer, bartender, cellar guy, delivery guy. All him. All the time.",
				"One person can't be all four. Something always slides. For him it was everything that wasn't the beer."]},
			# 4 — personality (warm either way; option b seeds her secret)
			{"type": "ask", "id": "first_word", "trait": "Warm, but keeps something back",
				"lines": ["So what's the plan? You can't do this alone forever."],
				"choices": [
					{"id": "a", "text": "I'll build a real operation. People. Systems.", "delta": 6.0,
						"reply": ["Good. Say that again on Tuesday and I'll believe you."]},
					{"id": "b", "text": "How'd you know him so well?", "delta": 3.0,
						"flag": "liz_knows_thread",
						"reply": ["…Small town. Everybody knew him.", "Anyway. Your tables."]},
					{"id": "c", "text": "I'll manage. I'm used to it.", "delta": 1.0,
						"reply": ["That's what he said. Word for word, actually."]},
				]},
			# 5
			{"type": "quiz", "xp": {"management": 2.0},
				"lines": ["Quick one. It's Saturday, your biggest night, and the tank needs a transfer at the same time. What gives?"],
				"choices": [
					{"id": "a", "text": "Someone else does one of them.", "correct": true,
						"reply": ["Right. Which means you need a someone. That's the whole lesson. The rest is details."]},
					{"id": "b", "text": "I do the tank, then the bar.",
						"reply": ["And the bar walks out while you're in the cellar. You need a someone."]},
					{"id": "c", "text": "I close the taproom.",
						"reply": ["On your biggest night? That's how he did it. You need a someone."]},
				]},
			# 6 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Ask me something. I'm off the clock."],
				"topics": [
					{"text": "Who should I hire first?",
						"reply": ["Depends what you hate doing most. That's a Tuesday conversation."]},
					{"text": "What's Crystal Oasis like?",
						"reply": ["Money. Nice glasses. Everyone smiles, nobody calls back. Great for business, lousy for friends."]},
					{"text": "Why are you really here?",
						"reply": ["Can't a brewer just get a beer?", "…I wanted to see who took his place. That's all."]},
					{"text": "Is the beer any good?",
						"reply": ["It's young. So are you. Give it a few weeks."]},
				],
				"bonus": {"delta": 3.0, "trait": "Notices everything",
					"reply": ["You're curious. I like that. He never asked anybody anything."]},
				"skip": {"delta": 0.0,
					"reply": ["Right, you're busy. Obviously."]}},
			# 7 — the hook
			{"type": "say", "lines": [
				"I'll come by Tuesday morning. I'll show you how to hire people who won't rob you, and how to plan a week so you're not doing this.",
				"Bring coffee. I don't do mornings without it."]},
			# 8 — rewards
			{"type": "reward",
				"xp": {"management": 3.0, "draft_service": 2.0},
				"flags": ["liz_hiring_invite"]},
			# Reminder text on Tuesday (Day 9 if met on Day 5)
			{"type": "schedule", "days": 4, "id": "liz_tuesday_text",
				"lines": ["Tuesday. Hiring talk. You bringing coffee or am I?"]},
		],
	}
