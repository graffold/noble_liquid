# brad_yeast_harvest.gd — Brad's first meeting = the yeast-harvest lesson.
# THE TEMPLATE every NPC lesson copies. Script approved by the user 2026-10-19:
# [[lesson-brad-yeast-harvest]]; rules: [[yeast-harvest-pitching-rules]].
#
# When: the first time a fermentor's harvest reads "Optimal" (week one: Sunday,
# Day 7) — or if the player already harvested, he shows up anyway.
# The yeast here is a CLEAN lab strain, not the OG's cave wild yeast; Brad says
# so, and the wild yeast gets its own later lesson.
extends RefCounted

static func data() -> Dictionary:
	return {
		"id": "brad_yeast_harvest",
		"npc": "Brad",
		"first_meeting": true,          # replaces his FirstMeetings scene
		"trigger": "tank_harvest_ready",
		"prepare": "prep_harvest_state",
		"teaches": "Cone layers, the harvest line, waste-out, generations, cell counts, gravity, split pitching, early vs late hops",
		"steps": [
			# 1 — arrival
			{"type": "say", "lines": [
				"You're the new — you! Ron said you're pulling your first yeast today. I never miss a first harvest. Well. I missed one. It was my own wedding. Long story. Not a good one.",
				"Brad. Odd Chirping, down the road. Fermentation guy. Is this the tank? This is the tank."]},
			{"type": "say", "if": "already_harvested", "lines": [
				"Wait. You already pulled it? WITHOUT me? …Okay. Okay. I'm fine. Let's at least make sure you know what you did."]},
			# 2 — personality
			{"type": "ask", "id": "arrival", "trait": "Lives for fermentation",
				"lines": ["(He's already got his face pressed against the sight glass.)"],
				"choices": [
					{"id": "a", "text": "You came all this way to watch yeast?", "delta": 3.0,
						"reply": ["All this way is four minutes. And YES."]},
					{"id": "b", "text": "Glad you're here, I've never done this.", "delta": 5.0,
						"reply": ["Oh, perfect. A beginner. My favorite kind of brewer."]},
				]},
			# 3 — clean strain, not wild
			{"type": "say", "lines": [
				"So what's in here, Pacific Hoppy? Clean American ale strain. Nice and boring. Boring is GOOD. Boring is what you reuse.",
				"And don't get it twisted, this is NOT the old man's wild stuff. That lives out back in the cave, and it does not come in here. Different lesson. Different day. Different boots."]},
			# 4 — why wait
			{"type": "quiz", "xp": {"fermentation": 2.0},
				"lines": ["Quick one. Tank's been cooling two days. Why'd we wait instead of pulling it the second fermentation stopped?"],
				"choices": [
					{"id": "a", "text": "The yeast needs time to drop.", "correct": true,
						"reply": ["Yes! Cold yeast sinks to the cone. Pull too early, you get half a harvest."]},
					{"id": "b", "text": "So the beer tastes better.",
						"reply": ["Kinda, but no, this one's about the yeast. Cold yeast sinks to the cone. Pull too early, half a harvest."]},
					{"id": "c", "text": "Just habit?",
						"reply": ["There's always a reason! Cold yeast sinks to the cone. Pull too early, half a harvest."]},
				]},
			# 5 — the cone layers
			{"type": "say", "lines": [
				"Picture the cone like a layer cake. Bottom layer: dark, brown, chunky. Dead yeast, hop gunk, protein. That's trub. You do NOT want it. Dump it.",
				"Middle layer: creamy, off-white, like a milkshake. That's live, happy yeast. That's the harvest.",
				"Above that it thins out, watery, then it's just beer. Stop before that, or you're filling your keg with beer instead of yeast.",
				"And the dead stuff isn't just gross. Put it in your keg and it drags the whole batch down. Sick yeast, sick beer."]},
			# 6
			{"type": "quiz", "xp": {"fermentation": 2.0},
				"lines": ["So. Which layer do we keep?"],
				"choices": [
					{"id": "a", "text": "The dark bottom, that's the most yeast.",
						"reply": ["That's the MOST DEAD yeast. Dump it."]},
					{"id": "b", "text": "The creamy middle.", "correct": true,
						"reply": ["Milkshake layer! Yes!"]},
					{"id": "c", "text": "The thin stuff on top.",
						"reply": ["That's basically beer. You'd be harvesting beer."]},
				]},
			# 7 — the line
			{"type": "say", "lines": [
				"Okay, plumbing. Off the cone valve, a sight glass first, so you can SEE what's coming out. Then a T-fitting. It splits two ways.",
				"One side: butterfly valve, then the drain hose to the floor drain. That's the trub road.",
				"Other side: butterfly valve, then the keg coupler on a CLEAN yeast keg. That's the good-stuff road.",
				"Two valves, two roads. Never both open. Ever."]},
			# 8 (asked before you build, so it never pops over the minigame)
			{"type": "quiz", "xp": {"fermentation": 2.0},
				"lines": ["When it's built: valves closed. Which one do you open first?"],
				"choices": [
					{"id": "a", "text": "The drain.", "correct": true,
						"reply": ["Trub goes first, so the drain goes first. You're a natural."]},
					{"id": "b", "text": "The keg.",
						"reply": ["Keg first means trub first. Into your clean keg. No no no. Drain first."]},
				]},
			# 9 — build the line + harvest (live commentary during the waste-out)
			{"type": "task", "if": "!already_harvested",
				"objective": "Build the harvest line on the tank (sight glass → T → drain + keg coupler), then Harvest Yeast.",
				"event": "yeast_harvested",
				"start_bark": "Cone, sight glass, T, two valves. Drain road, keg road. Go.",
				"hints": {"harvest_simple_mode": "No drain? Then everything goes in the keg, trub and all. That's how you get sick yeast."},
				"commentary": {
					"trub": "Brown and chunky, that's dead. Let it go.",
					"transition": "Getting lighter… wait for it…",
					"good": "THERE! Cream! Close the drain, open the keg! Go go go!",
					"good_to_drain": "That's the good stuff going down the drain! Switch to the keg!",
					"tail": "Thinning out, that's turning into beer. Close it up!",
					"beer_to_keg": "That's BEER! You're watering down your yeast! Close it!",
					"both": "BOTH valves?! Pick one!"}},
			# 10 — graded from the minigame's own score
			{"type": "graded", "grader": "harvest", "cases": {
				"clean": ["Look at that. Clean as a whistle."],
				"trub": ["Little brown in there. It'll work, but it's weaker. Switch sooner next time."],
				"wasted": ["You dumped some good stuff! Switch the second it turns cream."],
				"beer": ["Got some beer in there. Thins out your yeast. Close the keg as soon as it goes watery."],
				"no_drain": ["All of it in one keg, gunk and all. It'll ferment, but that's a lot of junk."],
				"default": ["There it is. Your first harvest."]}},
			# 11 — generations + the 2-tank rule
			{"type": "say", "lines": [
				"That's generation two. Every harvest it goes up one.",
				"Early generations, the line between dead and good is sharp, easy to catch. After a bunch of runs the yeast gets tired. More dead stuff, a skinnier good layer, way harder to catch. Ten-ish runs and it's time for fresh yeast.",
				"Here's the rule. A perfect harvest from this tank pitches TWO more just like it. Treat your yeast badly and it's less. Treat it right and you'll squeeze out more."]},
			# 12 — why count
			{"type": "say", "lines": [
				"Now, how MUCH yeast did we get? Eyeballing a keg tells you nothing. Could be a lot of yeast. Could be a lot of beer. You count it.",
				"He had a microscope out in the lab? Of course he did."]},
			# 13 — count a sample
			{"type": "task", "if": "!counted",
				"objective": "Take a sample to the QA lab microscope and count your harvested yeast.",
				"event": "cell_count_taken",
				"start_bark": "Little sample. Don't crack the whole keg open. Every time you open it, you invite stuff in.",
				"done_bark": "Only the live ones count. Dead cells don't ferment."},
			# 14 — gravity
			{"type": "say", "lines": [
				"Here's what nobody tells you. Bigger beer, more yeast. A normal pale? This harvest does two of them. A big imperial stout, same tank? Maybe ONE. And lagers are hungry. About double."]},
			# 15
			{"type": "quiz", "xp": {"fermentation": 3.0},
				"lines": ["You've got enough for two normal pales. Now you want a huge 1.096 barleywine, same size tank. How many can you pitch?"],
				"choices": [
					{"id": "a", "text": "Two, same tank size.",
						"reply": ["Same tank, way more sugar. More sugar, more yeast. Just one."]},
					{"id": "b", "text": "Just one.", "correct": true,
						"reply": ["Big beer, big appetite. You get it."]},
					{"id": "c", "text": "Four, stronger beer needs less.",
						"reply": ["Other way around! Stronger beer needs MORE. Just one."]},
				]},
			# 16 — brew day
			{"type": "say", "lines": [
				"Tomorrow, your brew sheet tells you how much yeast that beer needs. You counted, so pitch just that and keep the rest.",
				"Too little and it's slow and stressed, with off-flavors. Too much and it races through and comes out flat, no character. Didn't count? Then it's the whole keg and pray."]},
			# 17 — the leftover half (gift → mixed-culture collab invite in ~2 weeks)
			{"type": "ask", "id": "leftover", "trait": "Can't say no to free yeast",
				"lines": ["So what're you doing with the other half?"],
				"choices": [
					{"id": "a", "text": "Brew again Tuesday.", "delta": 2.0,
						"reply": ["Look at you, planning."]},
					{"id": "b", "text": "Save it for later.", "delta": 0.0,
						"reply": ["Two days, remember. Then it starts dying."]},
					{"id": "c", "text": "You want it?", "delta": 6.0, "action": "gift_half_yeast",
						"reply": ["…For FREE? Are you serious? Oh, I've got IDEAS for this."]},
				]},
			# 18 — your questions
			{"type": "questions", "min": 2,
				"lines": ["Okay. Ask me anything. Seriously, anything."],
				"topics": [
					{"text": "How long is it good for?",
						"reply": ["In the keg? Two days, perfect. After that it dies off a little every day. So you brew tomorrow. Tomorrow! Write it on your hand."]},
					{"text": "Can I reuse it forever?",
						"reply": ["Ten-ish runs before it gets tired and weird. Watch the generation number."]},
					{"text": "What if I want a different beer?",
						"reply": ["Then you need a different strain. Hefe, lager, Belgian, that's the lab. Order early, it's not pizza."]},
					{"text": "What's in the cave?",
						"reply": ["Ohhh. Okay. So. No. Not today. If I start on the cave we'll be here till Tuesday."]},
				],
				"bonus": {"delta": 4.0, "trait": "Shares everything he knows",
					"reply": ["I love a curious brewer. Come find me any time."]},
				"skip": {"delta": -2.0, "trait": "Shares everything he knows",
					"reply": ["…cool, cool. Offer stands."]}},
			# 19
			{"type": "quiz", "xp": {"fermentation": 2.0},
				"lines": ["Pop quiz. You harvested today. You brew… when?"],
				"choices": [
					{"id": "a", "text": "Tomorrow.", "correct": true, "reply": ["THERE it is."]},
					{"id": "b", "text": "Next week's fine.", "reply": ["By next week it's half dead. Two days. TWO."]},
				]},
			# 20 — early vs late hops (opinion, labeled as one)
			{"type": "say", "lines": [
				"Notice nobody threw hops in on Wednesday? That was on purpose.",
				"Hops in early, while the yeast's still working, that's biotransformation. The yeast chews on the hop oils and turns them into something different. Juicier, fruitier. Uses fewer hops, too. Some brewers swear by it.",
				"But it beats the yeast up. Weaker yeast, harder to keep reusing. And the hops can kick fermentation back up a little, which can leave a buttery off-flavor if you're not careful.",
				"Me? I'm all about what's best for the fermentation. Harvest first, THEN hop. Yeast stays healthy, beer still gets its hops.",
				"But honestly? There's no right answer. It's taste. Try both. See what YOU like."]},
			# 21 — taste, no wrong answer; the game remembers the pick
			{"type": "ask", "id": "hop_camp", "trait": "Opinionated, but open-minded",
				"lines": ["So which camp are you?"],
				"choices": [
					{"id": "late", "text": "Fermentation first, like you.", "delta": 2.0,
						"reply": ["A yeast person! I knew it."]},
					{"id": "early", "text": "I want to try it early next batch.", "delta": 2.0,
						"reply": ["Do it! Then come tell me I'm wrong. I love being told I'm wrong."]},
					{"id": "undecided", "text": "Haven't decided yet.", "delta": 2.0,
						"reply": ["Good. Taste first, opinions later."]},
				]},
			# 22 — the dry hop (optional, doesn't hold up the lesson)
			{"type": "task", "optional": true, "if": "!already_harvested",
				"objective": "Pick your hops and dry hop the tank (post-harvest).",
				"poll": "post_harvest_dry_hop",
				"done_bark": "Wet hops, same day. Look at you."},
			# 23 — personality: forgetful
			{"type": "ask", "id": "phone", "trait": "Forgetful",
				"lines": ["Oh no. Oh no no. What day is it? Sunday? I had a delivery Friday."],
				"choices": [
					{"id": "a", "text": "Go, I've got this.", "delta": 4.0, "reply": ["You're a saint."]},
					{"id": "b", "text": "You forgot a whole delivery?", "delta": -2.0, "reply": ["Forgot a whole wedding once, remember?"]},
				]},
			# 24 — the hook
			{"type": "say", "lines": [
				"Hey, the cave thing. For real. Next free day, I'll take you down. Bring boots you don't love."]},
			# 25 — rewards
			{"type": "reward",
				"unlock": ["yeast_handling"],
				"grant": {"yeast_handling": 10.0},
				"xp": {"fermentation": 5.0},
				"notebook": ["yeast_harvest", "yeast_pitching"],
				"flags": ["brad_cave_invite"]},
			# Part 2 — Monday text + graded pitch
			{"type": "schedule", "days": 1, "id": "brad_brew_day_text",
				"lines": ["BREW DAY. Check the sheet. Pitch what it says, NOT the whole keg!!"],
				"task": {"objective": "Brew batch 2 and pitch your harvested yeast.", "event": "yeast_pitched"},
				"grader": "pitch",
				"cases": {
					"Optimal": ["Nailed it."],
					"Under": ["That's light. It'll be slow and a little stressed. Watch it for off-flavors."],
					"Over": ["That's a LOT of yeast. It'll race through and come out kinda flat."],
					"default": ["Pitched! Proud of you."]}},
		],
	}
