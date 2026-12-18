# ron_first_taproom_shift.gd — lesson #4: Ron runs your first taproom shift.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Schedule:
# [[story-act1-opening]] (Day 2 = deliveries, then the taproom that evening).
#
# When: Day 2 from 5 pm, after Ron's Day 1 tutorial ("I'll be at your taproom
# at 5"). He spawns at the brewery; the lesson runs while you open and serve.
#
# Teaches: reading the tank (recap of the morning text), opening/closing,
# table service vs order-at-bar, pouring (head, glass), reading customers
# (style match, patience), ratings + tips. Sends the Day 3 biotrans text
# (lesson #5) and sets up Otis.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "ron_first_taproom_shift",
		"npc": "Taproom Ron",
		"trigger": "day",
		"after": "ron_brewing_tutorial",
		"min_day": 2,
		"min_hour": 17,
		"teaches": "Tank reads, opening the taproom, service styles, pouring, reading customers, ratings + tips",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"Five o'clock. Told you I'd come.",
				"He used to open whenever he felt like it. Some nights that was never. People stopped coming. Tonight, we open on time."]},
			# 2 — recap of this morning's text
			{"type": "quiz", "xp": {"fermentation": 2.0},
				"lines": ["First. You checked the tank this morning? Say the gravity went from 12 down to 7 since yesterday. What's that tell you?"],
				"choices": [
					{"id": "a", "text": "The yeast is eating the sugar.", "correct": true,
						"reply": ["Right. Sugar turns into alcohol, the gravity drops. When it stops dropping, the yeast is done."]},
					{"id": "b", "text": "Something's wrong with it.",
						"reply": ["Nope, that's exactly what you want. Yeast eats sugar, gravity drops. Worry when it STOPS dropping too early."]},
					{"id": "c", "text": "The tank's leaking.",
						"reply": ["Ha. No. Less sugar, not less beer. The yeast is eating it. That's the job."]},
				]},
			# 3 — personality
			{"type": "ask", "id": "why_taproom", "trait": "A bartender before he was a brewer",
				"lines": ["Can I tell you a secret? I like this part more than the brewing. What about you?"],
				"choices": [
					{"id": "a", "text": "Honestly, I'd rather be in the cellar.", "delta": 2.0,
						"reply": ["That's fine. So was he. But somebody's got to pour, and right now that's you."]},
					{"id": "b", "text": "I like watching people drink what I made.", "delta": 4.0,
						"reply": ["Yeah. That's the whole thing, isn't it. I tended bar ten years before I brewed a drop."]},
					{"id": "c", "text": "I like the money part.", "delta": 1.0,
						"reply": ["Ha. Fair. It's the only part of this place that ever made any."]},
				]},
			# 4 — opening
			{"type": "say", "lines": [
				"The sign by the door. Flip it to open. Once the doors are open, the brewhouse is off limits. You can't brew and pour at the same time. Nobody can.",
				"Inside there's a second sign by the bar. Table service: they sit, you walk to them. Order at the bar: they come to you."]},
			# 5
			{"type": "quiz", "xp": {"draft_service": 2.0},
				"lines": ["Saturday night, place is packed, you're alone. Which sign?"],
				"choices": [
					{"id": "a", "text": "Order at the bar.", "correct": true,
						"reply": ["Yep. Let them come to you. You can't walk table to table with a full house."]},
					{"id": "b", "text": "Table service.",
						"reply": ["On a slow Tuesday, sure. Packed? You'll be running laps while people walk out. Order at the bar."]},
				]},
			# 6 — open up
			{"type": "task", "if": "!taproom_open",
				"objective": "Flip the taproom sign by the door to OPEN.",
				"event": "taproom_opened",
				"start_bark": "Sign's by the door. Go on."},
			{"type": "say", "lines": [
				"First thing. That stout on tap three's been sitting there since spring. Nobody's drinking it and nobody should. Swap it for the collab."]},
			{"type": "task", "optional": true,
				"objective": "Tap a keg of the collab beer.",
				"event": "keg_tapped",
				"done_bark": "Fresh beer on the wall. Better."},
			# 7 — pouring
			{"type": "say", "lines": [
				"Pouring. Glass tilted, pour down the side. Straighten it at the end so you get a head. About a finger of foam.",
				"All foam and they feel cheated. No foam and it looks flat and dead. Over the top and you're pouring money on the floor.",
				"And use the right glass. A shaker pint works for most things. A fancy beer in the wrong glass, some people notice."]},
			# 8 — pour one
			{"type": "task",
				"objective": "Pour a pint at the taps.",
				"event": "pint_poured",
				"start_bark": "Pour one. I'll watch."},
			# 9 — graded from the pour minigame
			{"type": "graded", "grader": "pour", "cases": {
				"perfect": ["Look at that head. He never poured one that nice."],
				"foamy": ["That's a lot of foam. Tilt it more, straighten later."],
				"lively": ["Bit of a big head, but that's a good pint. Straighten a hair later next time."],
				"flat": ["No head at all. Straighten the glass sooner at the end."],
				"overpour": ["Over the top. That's beer you paid for, on the floor."],
				"underpour": ["Short pour. People notice. Fill it up."],
				"default": ["There's your first pint."]}},
			# 10 — reading customers
			{"type": "say", "lines": [
				"Reading people. Every one of them wants a style. A porter person, a pale person. When you go to serve them, you'll see how close each beer you've poured is to what they want.",
				"Give them what they asked for and they're happy. Give them something close and they're fine. Give them something way off and they remember.",
				"And don't make them wait. Leave a table too long and they walk out. Happy people tip. Everybody rates you, and tomorrow you'll hear about it."]},
			# 11
			{"type": "quiz", "xp": {"draft_service": 2.0},
				"lines": ["Someone wants a stout. You've only got the collab and a blonde on. What do you do?"],
				"choices": [
					{"id": "a", "text": "Give them the closest thing I've got.", "correct": true,
						"reply": ["Right. Darker, roastier, closer. Some won't mind. And now you know to brew a dark one."]},
					{"id": "b", "text": "Make them wait till I find one.",
						"reply": ["They'll wait right out the door. Closest thing you've got, then go brew a dark one."]},
					{"id": "c", "text": "Doesn't matter, beer is beer.",
						"reply": ["Tell that to a stout drinker. Closest thing you've got. It matters more than you think."]},
				]},
			# 12 — work the room (count task, graded from guest satisfaction)
			{"type": "task",
				"objective": "Serve 3 guests.",
				"event": "customer_served", "count": 3,
				"start_bark": "Go on. I'll stay out of your way. Mostly.",
				"hints": {
					"customer_walked_out": "Somebody just walked. Too slow. Get to the tables faster, or flip the sign to order at the bar.",
					"pour_dumped": "Dumped one? It happens. Don't let it happen twice."}},
			{"type": "graded", "grader": "shift", "cases": {
				"great": ["They loved it. You saw the tips. That's the best that room's felt in a year."],
				"ok": ["Not bad. Nobody's writing home, but nobody's complaining either. Closer styles, faster service."],
				"rough": ["Rough one. Wrong beers, long waits. Everybody's first night is rough. Mine was worse."],
				"default": ["That's a shift."]}},
			# 13 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Slow minute. Anything you want to ask?"],
				"topics": [
					{"text": "When's the busiest night?",
						"reply": ["Saturday. Always Saturday. Friday's close. Have beer on the wall and kegs in the back."]},
					{"text": "Why do ratings matter?",
						"reply": ["People talk. Good nights bring friends. Bad nights, they tell their friends too. Read your reviews in the morning."]},
					{"text": "Did he ever work the bar?",
						"reply": ["Sometimes. He'd pour you one, then disappear to the cave halfway through your order. Put a 'back in 20 minutes' sign up once. For three days."]},
					{"text": "What do I do when a keg runs dry?",
						"reply": ["Swap it. Keep full kegs in the cold room so you're not running across the building mid-rush."]},
				],
				"bonus": {"delta": 3.0, "trait": "Loves talking shop",
					"reply": ["You ask good questions. Bartenders always do."]},
				"skip": {"delta": 0.0,
					"reply": ["Busy? Good. That's how it should be."]}},
			# 14 — personality: does he stay?
			{"type": "ask", "id": "stay", "trait": "Lonely, and won't say it",
				"lines": ["I should get back to my place. My regulars will think I died. …Unless you want me to stay till close."],
				"choices": [
					{"id": "a", "text": "Stay. I'd like the company.", "delta": 4.0,
						"reply": ["…Yeah. Okay. One more, then I'm gone."]},
					{"id": "b", "text": "Go. I've got this.", "delta": 2.0,
						"reply": ["Good. That's the right answer, honestly."]},
				]},
			# 15 — closing + tomorrow
			{"type": "say", "lines": [
				"When the last one leaves, flip the sign back. Then you can brew again. Count the drawer, clean the glasses, go to bed.",
				"I'll text you in the morning. Your tank's getting to an interesting point. And Otis will probably wander over. Be nice. Or don't, he'll respect that more."]},
			{"type": "task", "optional": true,
				"objective": "Close the taproom when the night's done.",
				"event": "taproom_closed",
				"done_bark": "Closed up. Good first night."},
			# 16 — rewards
			{"type": "reward",
				"xp": {"draft_service": 5.0, "fermentation": 1.0},
				"notebook": ["taproom_service"],
				"flags": ["ron_taproom_done"]},
			# Lesson #5 — Day 3 morning text: biotransformation (taught, not done)
			{"type": "schedule", "days": 1, "id": "ron_biotrans_text",
				"lines": ["Morning. Your tank's at the point where the yeast is hungriest. Some brewers throw hops in RIGHT now. Biotransformation. Juicier hops, but it beats up the yeast.",
					"Not this batch. We're saving that yeast. Next batch, try it if you want. Read the notebook."],
				"notebook": ["biotrans_dry_hop"],
				"flags": ["biotrans_taught"]},
		],
	}
