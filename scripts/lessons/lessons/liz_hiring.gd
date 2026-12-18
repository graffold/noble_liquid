# liz_hiring.gd — lesson #13: Liz teaches hiring, staff and the weekly planner.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (week 2, Tue D9). Teacher: [[npc-teacher-assignments]].
#
# When: 4 days after her Friday-rush meeting (Tuesday), morning. She comes to
# you with coffee. Teaches: what to hire first, job postings → applicants →
# interviews → hire, the weekly planner. Each building's own teacher explains
# its automation tab later. Part 2: a text two days on, nudging the interviews.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "liz_hiring",
		"npc": "Taproom Liz",
		"trigger": "day",
		"after": "liz_friday_rush",
		"days_after": 4,
		"min_hour": 7,
		"teaches": "What to hire first, job postings, interviews, hiring, the weekly planner",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"Morning. I brought coffee, since you obviously didn't.",
				"Okay. Let's make you a boss."]},
			# 2 — personality
			{"type": "ask", "id": "coffee", "trait": "Runs on coffee and lists",
				"lines": ["(She's already got a notepad out. It has tabs.)"],
				"choices": [
					{"id": "a", "text": "You made a list for me?", "delta": 3.0,
						"reply": ["I make a list for everything. I have a list of my lists."]},
					{"id": "b", "text": "Thanks for the coffee.", "delta": 4.0,
						"reply": ["Don't thank me. Drink it. You're going to need it."]},
				]},
			# 3 — who first
			{"type": "say", "lines": [
				"Who do you hire first? Not who you like. Look at your week and find the thing that costs you the most.",
				"Friday you were pouring, bussing tables and thinking about your tank, all at once. That's a bartender. Or maybe you hate the cellar. Then it's a cellar hand.",
				"Hire for the hole in your week. Not for the fun part. You keep the fun part."]},
			# 4 — postings and interviews
			{"type": "say", "lines": [
				"Computer, Staff. Post a job. Pick what it is and where you post it.",
				"Applicants show up in a day or two. Then you interview them. Every question costs you time, and you only learn what you ask about.",
				"Ask about the thing that matters for the job. Ask a bartender how they handle a rush. Don't ask them about mash temps."]},
			# 5
			{"type": "quiz", "xp": {"management": 2.0},
				"lines": ["So after an interview, what do you actually know about somebody?"],
				"choices": [
					{"id": "a", "text": "Only what I asked about.", "correct": true,
						"reply": ["Right. Everything else is a surprise. Sometimes a good one."]},
					{"id": "b", "text": "Pretty much everything.",
						"reply": ["Ha. No. You know what you asked. The rest you find out on a Saturday night."]},
					{"id": "c", "text": "Nothing, interviews are useless.",
						"reply": ["Too cynical. You know what you asked about. So ask the right things."]},
				]},
			# 6 — post a job
			{"type": "task",
				"objective": "On the computer, open the Staff Board and post a job.",
				"event": "job_posted",
				"start_bark": "Go post one. I'll finish my coffee."},
			{"type": "say", "lines": [
				"Good. Now don't let the applicants sit. Good people get bored and walk."]},
			# 7 — the planner
			{"type": "say", "lines": [
				"Last thing. The Week Ahead. That's your planner. Every week, you decide what gets done which day. Brew days, taproom nights, who works what.",
				"Plan it Sunday night. Then when Saturday comes, you're not surprised by Saturday.",
				"Once you've got people, some buildings get their own work tab. The malt house, the pelletizer. Whoever taught you that building will show you its tab."]},
			{"type": "task", "optional": true,
				"objective": "Open The Week Ahead and plan the week.",
				"event": "plan_changed",
				"done_bark": "Look at you. A plan. He never had one of those."},
			# 8
			{"type": "quiz", "xp": {"management": 2.0},
				"lines": ["Your best bartender has been quiet and short with customers for a week. What do you do?"],
				"choices": [
					{"id": "a", "text": "Talk to them. Something's wrong.", "correct": true,
						"reply": ["Yes. Unhappy people don't announce it. They just leave one day."]},
					{"id": "b", "text": "Ignore it, they'll get over it.",
						"reply": ["They'll get over it by quitting. Talk to them."]},
					{"id": "c", "text": "Fire them.",
						"reply": ["Your BEST one? Talk to them first. Unhappy people leave, they don't announce it."]},
				]},
			# 9 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Questions. I have about ten minutes of coffee left."],
				"topics": [
					{"text": "How much should I pay?",
						"reply": ["Enough that they don't leave for my place. Pay matters. It's not the only thing that matters."]},
					{"text": "Can staff brew for me?",
						"reply": ["Eventually. Train them first. Nobody touches your recipe on day one."]},
					{"text": "Did he ever hire anybody?",
						"reply": ["Once. They lasted a week. He never told them what to do, then got mad when they didn't do it."]},
					{"text": "Why are you helping me?",
						"reply": ["Because a good brewery down the road is good for my taproom too.", "…And because somebody should have helped him."]},
				],
				"bonus": {"delta": 3.0, "trait": "Notices everything",
					"reply": ["Good questions. You'll be a decent boss. Annoying, but decent."]},
				"skip": {"delta": 0.0,
					"reply": ["No questions? Bold. Okay."]}},
			# 10 — the thread (only if you asked about him on Friday)
			{"type": "say", "if": "flag:liz_knows_thread", "lines": [
				"You asked me Friday how I knew him so well. …Ask me again some other time. Not today."]},
			# 11 — rewards
			{"type": "reward",
				"xp": {"management": 4.0, "business": 1.0},
				"notebook": ["hiring_staff"],
				"flags": ["liz_hiring_done"]},
			# Part 2 — text two days later: go interview + hire
			{"type": "schedule", "days": 2, "id": "liz_interview_text",
				"lines": ["Your applicants should be in. Interview them today before they wander off."],
				"task": {"objective": "Interview your applicants and hire someone.", "event": "staff_hired"},
				"grader": "default",
				"cases": {"default": ["Your first hire! Tell them what you expect. Out loud. He never did."]}},
		],
	}
