# ron_brewing_tutorial.gd — Ron's first meeting = the Day 1 brewing tutorial.
# Copies the Brad template ([[lesson-brad-yeast-harvest]]). Story beats:
# [[day1-ron-collab]], [[story-act1-opening]], [[brewery-acquisition]].
#
# When: Day 1, the moment the game starts (Ron is first through the door).
# Ron had a collab brew day booked with the OG for today — part 2 of a
# two-part collab. Part 1 was brewed at Ron's place before the game began; he
# brings that finished beer (it stocks the starter kegs). You were the OG's
# apprentice, so this is a refresher: "you're on your own now".
#
# Teaches: what a collab is, recipe creation (style, grain, hops, yeast, dry
# hop), the brew day, how learning works (practice / research / school / ask),
# the notebook + skill trees. Ends at the OG's hop yard: names Otis, points you
# at Dash for a car, sets up tomorrow (tank → Dash → taproom).
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "ron_brewing_tutorial",
		"npc": "Taproom Ron",
		"first_meeting": true,          # replaces his FirstMeetings scene
		"trigger": "new_game",
		"prepare": "prep_ron_day_one",
		"teaches": "Collabs, recipe creation, the brew day, how learning works, notebook + skill trees, the hop yard",
		"steps": [
			# 1 — arrival: he doesn't know the OG is gone
			{"type": "say", "lines": [
				"Door was open. Door's always open. Hey. Where's the boss? We were supposed to brew today.",
				"Part two of the collab. I drove the beer over and everything. He's been flaking for weeks, always down in that cave. I figured he'd surface for this one."]},
			# 2 — personality: weary, but shows up anyway
			{"type": "ask", "id": "arrival", "trait": "Weary, but won't quit",
				"lines": ["(He looks past you, at the empty office, at the cold brewhouse.)"],
				"choices": [
					{"id": "a", "text": "He's gone. It's just me now.", "delta": 4.0,
						"reply": ["…Figures. Just like him.", "Well. The grain's staged, the yeast's in the fridge, and I already drove out here. So we're brewing."]},
					{"id": "b", "text": "I was hoping you'd know where he went.", "delta": 2.0,
						"reply": ["Me? He stopped telling me things months ago.", "Doesn't matter right now. The grain's staged and I already drove out here. We're brewing."]},
				]},
			# 3 — what a collab is
			{"type": "say", "lines": [
				"Ron. Vista Point. You've seen me around, you were always the one sweeping up when I came by.",
				"Here's the deal. A collab's two beers, one at each brewery. Part one we brewed at my place last month. It's done. Kegs and cases, in my truck.",
				"Part two we brew here. Today. Same as he'd have done, except you're doing it."]},
			# 4 — taste: pick the part-1 style (it becomes the starter stock)
			{"type": "ask", "id": "starter_style", "trait": "Remembers every beer, forgets every date",
				"lines": ["You were at my place for part one. He sent you instead of coming himself. Remind me what we ended up brewing? It's been a week."],
				"choices": [
					{"id": "pale_ale", "text": "The pale ale.", "delta": 2.0,
						"action": "set_starter_style", "style": "pale_ale",
						"reply": ["Right, the pale. Bright, a little bitter. Everybody orders one."]},
					{"id": "blonde", "text": "The blonde.", "delta": 2.0,
						"action": "set_starter_style", "style": "blonde",
						"reply": ["Right, the blonde. Easy drinking. Your 'I don't like beer' crowd will drink it."]},
					{"id": "porter", "text": "The porter.", "delta": 2.0,
						"action": "set_starter_style", "style": "porter",
						"reply": ["Right, the porter. Dark, roasty, smooth. My kind of beer."]},
				]},
			{"type": "say", "lines": [
				"I'll stack the kegs in your cold storage. That's what you'll pour this week and what you'll sell around town.",
				"The beer we brew today won't be ready for a week and a half. That's the whole point of bringing beer that's already done."]},
			# 5 — part 2 is always a hoppy pale (his rule, labeled as his opinion)
			{"type": "say", "lines": [
				"Part two's a hoppy pale. It always is. That's my rule.",
				"Me? I think hops are honest. A big dark beer can hide a mistake. A pale can't. If you can brew a good pale, you can brew."]},
			# 6 — recipe basics
			{"type": "say", "if": "!already_brewed", "lines": [
				"So. The recipe. Computer, Recipe Creation. Pick the style first. Everything else hangs off the style.",
				"Grain is the body and the sugar. More grain, more sugar, more alcohol.",
				"Hops at the start of the boil make it bitter. Hops at the end, and in the whirlpool, make it taste like hops. Hops after it ferments, the dry hop, make it smell like hops.",
				"Yeast is Pacific Hoppy. It's in the fridge, he staged it. Clean American ale yeast, nice and boring.",
				"And plan a dry hop in the recipe, even if we don't add it for a week. The tank needs to know it's coming."]},
			# 7
			{"type": "quiz", "xp": {"hop_utilization": 2.0},
				"lines": ["Quick check. Which hops make it bitter?"],
				"choices": [
					{"id": "a", "text": "The ones at the start of the boil.", "correct": true,
						"reply": ["Yep. Long boil, lots of bitterness. You were paying attention all those years."]},
					{"id": "b", "text": "The dry hop.",
						"reply": ["Dry hop's all smell, barely any bitter. Bitterness is the start of the boil."]},
					{"id": "c", "text": "The whirlpool hops.",
						"reply": ["Whirlpool's mostly flavor. Bitterness is the start of the boil. The longer they boil, the more bitter."]},
				]},
			# 8 — build the recipe
			{"type": "task", "if": "!already_brewed",
				"objective": "On the computer, open Recipe Creation. Make a hoppy pale ale with Pacific Hoppy yeast and a planned dry hop, then save it.",
				"event": "recipe_saved",
				"start_bark": "Take your time. I'll be over here judging his glassware."},
			# 9 — graded from the saved recipe
			{"type": "graded", "if": "!already_brewed", "grader": "recipe", "cases": {
				"good": ["That's a pale. Good. I'd drink that."],
				"not_hoppy": ["That's not a pale. It's a fine beer, but part two's a pale. Go with it anyway, I'll live. Next one's yours to pick."],
				"no_dry_hop": ["No dry hop? We'll need one. Edit it later, or just add it when the time comes. I'll remind you."],
				"default": ["Saved. Good."]}},
			# 10 — the brew day
			{"type": "say", "if": "!already_brewed", "lines": [
				"Now we brew. Mash, then lauter, then the boil, then the whirlpool, then knock it out into a fermentor and pitch the yeast.",
				"You've watched him do it a hundred times. Now you do it. I'll talk."]},
			# 11 — brew it, with Ron chiming in at each step
			{"type": "task", "if": "!already_brewed",
				"objective": "Brew your pale ale at the brewhouse and knock it out into a fermentor.",
				"event": "brew_knocked_out",
				"start_bark": "Brewhouse. Load the recipe. Go.",
				"hints": {
					"brew_started": "Mash in. Grain and hot water, stir it like you mean it. That's where the sugar comes from.",
					"mash_stuck": "Stuck mash. Happens to everybody. Rake it, give it time. Don't panic.",
					"lauter_started": "Lauter. Run the sweet stuff off the grain. Slow is smooth.",
					"boil_started": "Boil. Bittering hops go in now. Watch it doesn't boil over.",
					"whirlpool_started": "Whirlpool. Late hops in. Smell that? That's the beer.",
					"whirlpool_not_hoppy": "Whirlpool. No late hops in this one, it isn't that kind of beer. Just spin it and let the junk settle in the middle."}},
			{"type": "say", "if": "!already_brewed", "lines": [
				"That's it. That's part two, in the tank. Now it's the yeast's job, not ours."]},
			{"type": "say", "if": "already_brewed", "lines": [
				"Wait. You already brewed? Without me? Huh. Okay. Then you don't need me for the brewhouse.",
				"Let's talk about the rest of it."]},
			# 12 — personality: beer as art
			{"type": "ask", "id": "beer_for", "trait": "Artist at heart",
				"lines": ["Let me ask you something. When somebody drinks your beer, what do you want them to taste?"],
				"choices": [
					{"id": "a", "text": "Something they've never had before.", "delta": 3.0,
						"reply": ["Ha. That's what he'd have said. Just don't forget to pay the electric."]},
					{"id": "b", "text": "Something they'll want every week.", "delta": 3.0,
						"reply": ["That's a living. He never figured that part out."]},
					{"id": "c", "text": "Whatever sells.", "delta": 0.0,
						"reply": ["…Honest. That's not nothing. Just leave a little room to love it, okay?"]},
				]},
			# 13 — how learning works
			{"type": "say", "lines": [
				"Here's the part he never taught anybody. How you get better.",
				"Brewing gets you better. But only so far. After a while you stop improving, no matter how many batches you do.",
				"So you look it up. Computer, Research. A quick skim is free and fast, but the internet's full of nonsense. Dig deeper and you'll catch it. Or pay for a class at the Institute. It costs money and a whole day, but it's right.",
				"Or you ask somebody who knows. Like me. But people only teach you the good stuff once they like you. So be nice to the brewers in this town."]},
			# 14
			{"type": "quiz",
				"lines": ["Say you skim an article online that swears by some trick. What do you do?"],
				"choices": [
					{"id": "a", "text": "Try it, and see if it actually works.", "correct": true,
						"reply": ["Yep. Trust, then check. Your own beer's the only proof."]},
					{"id": "b", "text": "It's online, so it's true.",
						"reply": ["Oh, you sweet summer child. Half of it's wrong. Try it and see."]},
					{"id": "c", "text": "Never read anything online.",
						"reply": ["Too far the other way. Plenty of it's good. Just try it and see."]},
				]},
			# 15
			{"type": "quiz",
				"lines": ["Last one. You've brewed pales every day for a month and you stopped getting better. Why?"],
				"choices": [
					{"id": "a", "text": "Doing it only takes you so far. I need to study it or find a teacher.", "correct": true,
						"reply": ["That's it. Everybody hits that wall. The ones who get past it go learn something."]},
					{"id": "b", "text": "I need to brew more.",
						"reply": ["You could brew a thousand and stay stuck. Doing only gets you so far. Then you study, or you find a teacher."]},
					{"id": "c", "text": "The equipment's bad.",
						"reply": ["The equipment's fine. He made great beer on it. You hit the wall where doing stops teaching. Study, or find a teacher."]},
				]},
			# 16 — notebook + skill trees
			{"type": "say", "lines": [
				"Everything you learn goes in the notebook. Go back and read it. I do.",
				"And the skill trees on the computer show where you stand. Check them when you feel stuck."]},
			# 17 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Anything you want to ask me before we go out back?"],
				"topics": [
					{"text": "What was he like, really?",
						"reply": ["Best beer I ever tasted. And he didn't care about anything else. The bills, the hours, the taproom. Just the beer."]},
					{"text": "What's Vista Point like?",
						"reply": ["Quiet. People there pay for good beer. It's a little lonely. Some nights it's just me and the regulars. I like it fine."]},
					{"text": "What's down in the cave?",
						"reply": ["Honestly? I don't know. He'd go down for days. Came back talking about yeast like it was a person.", "Brad, down the road, he'd know. Don't get him started unless you've got an afternoon."]},
					{"text": "Why are you helping me?",
						"reply": ["Because somebody should. And because I'd like that beer in my truck to go somewhere besides the drain."]},
				],
				"bonus": {"delta": 3.0, "trait": "Glad of the company",
					"reply": ["Ha. Nobody's asked me that much in a while. Thanks."]},
				"skip": {"delta": -1.0, "trait": "Glad of the company",
					"reply": ["Fair enough. Talk later."]}},
			# 18 — out to the hop yard
			{"type": "say", "lines": [
				"Come on. One more thing. Out back."]},
			{"type": "task",
				"objective": "Head outside to the old hop yard.",
				"poll": "at_hop_yard",
				"start_bark": "Out back. I'll meet you at the trellis."},
			{"type": "say", "lines": [
				"His hop yard. Hops come back every year, you don't replant them. These have been here longer than the brewery has.",
				"Otis farms next door. He grew half the hops in this town. He'll wander over sooner or later to tell you you're doing it wrong. Let him. He's usually right."]},
			# 19 — Dash + tomorrow
			{"type": "say", "lines": [
				"Now. That beer in my truck won't sell itself, and you can't deliver it on foot.",
				"Dash, over in Crystal Oasis, has more cars than parking spots. Go see him tomorrow. Tell him I sent you.",
				"Tomorrow, check the tank first thing. Then Dash. Then I'll come by in the evening and help you open the taproom. Can't sell beer with the doors shut. He learned that the hard way."]},
			# 20 — rewards
			{"type": "reward",
				"xp": {"hop_utilization": 3.0, "fermentation": 2.0},
				"notebook": ["recipe_basics", "learning_paths"],
				"flags": ["ron_day1_done", "dash_car_intro", "otis_named"]},
			# Part 2 — Day 2 morning text: the tank-reads basics (lesson #2)
			{"type": "schedule", "days": 1, "id": "ron_day2_text",
				"lines": ["Morning. Tank first. Tank Reads, every day. Gravity going DOWN means the yeast is eating. Temp should hold steady.",
					"Then go see Dash in Crystal Oasis. I'll be at your taproom at 5."],
				"notebook": ["tank_reads"],
				"task": {"objective": "Check the collab tank: open Tank Reads on the fermentor.", "event": "tank_read_taken"},
				"grader": "tank_read",
				"cases": {
					"fermenting": ["Gravity dropping? Good. That's the yeast working. Same time tomorrow."],
					"d_rest": ["Already warming up for the rest? Fast yeast. Leave it be."],
					"default": ["Good. Get in the habit. The tank tells you everything if you check it."]}},
		],
	}
