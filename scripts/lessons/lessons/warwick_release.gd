# warwick_release.gd — lesson #17: Warwick's first meeting, filming the collab
# release. Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (week 2, Sat D13). Teacher: [[npc-teacher-assignments]].
# First-meeting read: [[brewer-first-meetings]] (DEFERENCE-leaning).
#
# When: 3 days after Ron kegs the collab (Saturday), while the taproom is
# open. Teaches social media basics: the Marketing tab, posting by borough,
# post what's on tap (promises get checked). Reacts to the early/late hop
# camp the player picked with Brad (flag brad_yeast_harvest:hop_camp).
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "warwick_release",
		"npc": "Hipster Warwick",
		"first_meeting": true,
		"trigger": "day",
		"after": "ron_bright_tank",
		"days_after": 3,
		"taproom_open": true,
		"teaches": "Social media basics: posting, boroughs, post what's on tap",
		"steps": [
			# 1 — arrival, already filming
			{"type": "say", "lines": [
				"Don't look at the camera. Act natural. Pour something. Slower. Okay, that's content.",
				"Warwick. The Heights. You've probably seen my stuff. You haven't? Wow. Okay. That's fine. That's honestly refreshing."]},
			# 2 — his diagnosis of the OG
			{"type": "say", "lines": [
				"I used to post about this place. He'd make something incredible, I'd post it, people would drive out here…",
				"…and it'd be gone. Or not ready. Or he'd be in the cave. He only ever had amazing beer that wasn't on tap."]},
			# 3 — first-meeting read (deference wins with Warwick)
			{"type": "ask", "id": "first_word", "trait": "Cares how it looks, and how it is",
				"lines": ["Anyway. You get what I'm saying?"],
				"choices": [
					{"id": "a", "text": "Hype has to be backed by product. Agreed.", "delta": 6.0,
						"reply": ["YES. Thank you. Somebody gets it. Can I quote you? I'm going to quote you."]},
					{"id": "b", "text": "You'd have posted it either way.", "delta": -3.0,
						"reply": ["…Okay, ouch. Fair, but ouch."]},
				]},
			# 4 — social basics
			{"type": "say", "lines": [
				"So. Social. Computer, Marketing. You pick a post and pick who sees it. Each part of town is different.",
				"The Heights wants new and weird. Crystal Oasis wants fancy. Clonewood wants a lager and a game on. Post the wrong thing to the wrong crowd and nobody cares.",
				"And post what's ON TAP. If you post about a beer, people come for that beer. If it's not there, they remember. Every time."]},
			{"type": "quiz", "xp": {"business": 2.0},
				"lines": ["What do you post about?"],
				"choices": [
					{"id": "a", "text": "What's on tap right now.", "correct": true,
						"reply": ["Right now. Tonight, that's the collab. Easy."]},
					{"id": "b", "text": "The amazing beer I'm brewing next month.",
						"reply": ["That's literally what he did. What's on tap RIGHT NOW."]},
					{"id": "c", "text": "Whatever gets the most likes.",
						"reply": ["Likes don't drink. People do. Post what's on tap."]},
				]},
			# 5 — post the release
			{"type": "task",
				"objective": "On the computer, open Social Media and post about the collab release.",
				"event": "social_posted",
				"start_bark": "Go post. I'll get b-roll of your tap handles.",
				"done_bark": "Posted! Okay, now we wait for the algorithm to love us."},
			# 6 — the hop camp you picked with Brad
			{"type": "say", "if": "pick:brad_yeast_harvest:hop_camp=late", "lines": [
				"Wait. Brad told me you're a 'fermentation first' person. Hops AFTER the harvest? In this economy?",
				"I'm kidding. Mostly. Hazy people like me hop early. Make me one and I'll post it."]},
			{"type": "say", "if": "pick:brad_yeast_harvest:hop_camp=early", "lines": [
				"Brad says you're trying hops early. A biotrans person! My people!",
				"When that batch is ready, I want the first pour. On camera."]},
			{"type": "say", "if": "pick:brad_yeast_harvest:hop_camp=undecided", "lines": [
				"Brad says you're undecided on early hops. Undecided is fine. Undecided is a brand. Let me know when you pick."]},
			# 7 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Okay, you can ask me stuff. I'm an open book. An open feed."],
				"topics": [
					{"text": "How often should I post?",
						"reply": ["Not so much people mute you. Not so little they forget you. Watch who's responding."]},
					{"text": "What do you brew?",
						"reply": ["Hazy. Pastry stouts. Things you can see from across the room. Looks matter. So does taste. Both."]},
					{"text": "What's The Heights like?",
						"reply": ["Fast. A beer can be huge on Tuesday and over by Friday. Great for buzz, terrible for loyalty."]},
					{"text": "Are you going to post me?",
						"reply": ["Already did. You looked stressed. People love stressed. It's relatable."]},
				],
				"bonus": {"delta": 3.0, "trait": "Loves an audience",
					"reply": ["Look at you, engaging. That's literally the whole job."]},
				"skip": {"delta": 0.0, "reply": ["Busy. Got it. That's also content."]}},
			# 8 — rewards
			{"type": "reward",
				"xp": {"business": 4.0},
				"notebook": ["social_media_basics"],
				"flags": ["warwick_met", "collab_released"]},
			{"type": "say", "lines": [
				"Okay. Great night. Tag me. Not in a needy way. Just tag me."]},
		],
	}
