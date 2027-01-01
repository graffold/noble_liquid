# line_lesson.gd — teaching someone to build a bottling / canning line of their own (OwnLine).
#
# The first line: PLANS are simple layouts that work. OwnLineBuilder outlines one, with a gold ring
# on the next click, and LineGuide says what's left to do before it runs. The player can click anywhere else.
# After that GOALS are small steps to a better line, ticked off by watching the real one (watch(),
# kept in own["lesson"]), and PARTS says what every part is good and bad at. LineLessonMenu shows both.
# Nothing is ever locked behind a goal. Names and prices come from the tables the line itself uses.
class_name LineLesson

const FIRST_CASES := 12
const QUICKER := 1.5                # the "quicker" goal: this much over how the line started

## Every one is clicks from the middle of the filler: where the unload table goes, then the corners
## of each belt. The first belt is finished by clicking the filler, the others by a machine.
const PLANS := [
	{"unload": [-336, 0], "belts": [[], [[216, 0]], [[336, 0]]]},
	{"unload": [-264, -96], "belts": [[[-168, -96]], [[144, 0], [144, 96], [240, 96]], [[360, 96]]]},
	{"unload": [-264, 96], "belts": [[[-168, 96]], [[144, 0], [144, -96], [240, -96]], [[360, -96]]]},
	{"unload": [-264, -96], "belts": [[[-168, -96]], [[144, 0], [144, 168], [72, 168]], [[-48, 168]]]},
]

## What the builder says at each step, for someone who has never done this.
const BUILD := {
	"filler": "Step 1 of 5: the filler. Everything else goes around it, so it needs room on both sides. Click the gold ring, or anywhere you like.",
	"unload": "Step 2 of 5: the unload table, where empties come off the pallet. It stands higher than the filler. Further away makes a gentler slope, but also more walking.",
	"join": "Step 3 of 5: the belt to the filler. A long one keeps spare empties ready, a short one saves room. Click each corner, then click the filler.",
	"labeler": "Step 4 of 5: the belt to the labeler. A whole row leaves the filler at once but gets labels one at a time, so give them room to queue. Click each corner, then press Q.",
	"packer": "Step 5 of 5: the last belt. It can be short, because packing is usually quick enough. Click where it ends, then press Q for the packing table.",
}

# ── The first line ────────────────────────────────────────────────

## Tips are on until the first cases come off. The player can turn them on and off.
static func tips_on(tree: SceneTree) -> bool:
	return bool(tree.root.get_node("LessonRunner").flags.get("line_tips", true))

static func set_tips(tree: SceneTree, on: bool) -> void:
	tree.root.get_node("LessonRunner").flags["line_tips"] = on

## The whole line `plan` makes, as OwnLineBuilder would have it.
static func layout(plan: Dictionary, half: float) -> Dictionary:
	var at: Array = [float(plan["unload"][0]), float(plan["unload"][1])]
	var out := {"unload": at + [0], "belts": []}
	for i in 3:
		var pts: Array = [at]
		for p: Array in plan["belts"][i]:
			pts.append([float(p[0]), float(p[1])])
		if i == 0:
			pts.append([-half, 0.0])
			at = [half, 0.0]
		else:
			var end := OwnLineArt.spot(pts[-1])
			var dir := (end - OwnLineArt.spot(pts[-2])).normalized()
			var m := end + dir * OwnLineArt.HALF
			out["labeler" if i == 1 else "packer"] = [m.x, m.y, OwnLineArt.turn_to(dir)]
			at = [m.x + dir.x * OwnLineArt.HALF, m.y + dir.y * OwnLineArt.HALF]
		out["belts"].append(LineSim.new_belt(pts, LineSim.WIDE if i < 2 else 1))
	return out

## Is what's been laid so far the start of `plan`?
static func follows(draft: Dictionary, plan: Dictionary) -> bool:
	if int(draft.get("face", 0)) != 0:
		return false
	if not draft.has("unload"):
		return true
	if OwnLineArt.spot(draft["unload"]) != OwnLineArt.spot(plan["unload"]) or OwnLineArt.way(draft["unload"]) != Vector2.RIGHT:
		return false
	for i in draft["belts"].size():
		var laid: Array = draft["belts"][i]["pts"].slice(1)
		var want: Array = plan["belts"][i]
		var joined: bool = i < draft["belts"].size() - 1 or draft.has("packer")
		if joined and i == 0:
			laid = laid.slice(0, want.size())        # past these it joins the filler by itself
		if laid.size() > want.size() or (joined and laid.size() != want.size()):
			return false
		for k in laid.size():
			if OwnLineArt.spot(laid[k]) != OwnLineArt.spot(want[k]):
				return false
	return true

## The next click `plan` wants, from the middle of the filler (INF = a machine goes here now).
static func next_click(draft: Dictionary, plan: Dictionary) -> Vector2:
	if not draft.has("unload"):
		return OwnLineArt.spot(plan["unload"]) if draft.has("placed") else Vector2.ZERO
	var i: int = draft["belts"].size() - 1
	var k: int = draft["belts"][i]["pts"].size() - 1
	if k < plan["belts"][i].size():
		return OwnLineArt.spot(plan["belts"][i][k])
	return Vector2.ZERO if i == 0 else Vector2.INF

## What has to be there before a finished line runs: [what, done, how].
static func to_start(line: PackagingLine) -> Array:
	var run := line._run
	var src: Node = run.bbt if run.bbt != null and is_instance_valid(run.bbt) else line._find_hose_bbt()
	var empties := "bottles" if run.sim.is_bottle else "cans"
	var out: Array = [
		["Pick a tank of beer", run.is_running or (src != null and src.pkg_ready()), "Press E on the line and choose Change BBT Source. Only a bright tank with finished beer can be picked."],
		["Bring empty %s" % empties, line._input_pallet != null and not line._input_pallet.is_empty(), "Take the forklift to the pallet of empty %s and set it down on the blue place by the unload table. Whoever unloads fetches the next ones." % empties],
		["Bring a bare pallet", line._output_pallet != null, "Set an empty wooden pallet on the green place past the packing table. Finished cases go on it."]]
	if run.get_status().get("needs_cip", false):
		out.append(["Clean the line", false, "Press E on the line and choose Run CIP."])
	out.append(["Start it", run.is_running, "Press E on the line and choose Start Line."])
	out.append(["Pack %d cases" % FIRST_CASES, int(line.own["live"]["cases"]) >= FIRST_CASES, "Watch where %s pile up. The machine just after the pile is the slow one. So far: %d." % [empties, int(line.own["live"]["cases"])]])
	return out

# ── Making it better, a step at a time ────────────────────────────

## go = where in the set-up screen it's done: a part (OwnLineMenu.PARTS or "crew"), "ways" (ways
## down), "inside" (the filler in 3D) or "layout" (laying belts). ways = [which PARTS, entry].
const GOALS := [
	{"id": "run", "name": "Get it running", "go": "filler",
		"why": "A first line doesn't have to be good. It only has to get cases onto a pallet. Everything after this is making it better.",
		"first": "Give it beer, a pallet of empties and a bare pallet, then start it. Leave every setting as it is.",
		"ways": [["room", 0], ["room", 3], ["people", 0]]},
	{"id": "flow", "name": "Stop the jams", "go": "belt0",
		"why": "When one falls over or gets stuck, everything behind it waits until someone clears it.",
		"first": "Set the railings on the first two belts to 12° or less. Steeper than that and they wedge between the rails.",
		"ways": [["room", 1], ["room", 2], ["room", 5], ["room", 0], ["down", 0]]},
	{"id": "straight", "name": "Line them up", "go": "inside",
		"why": "Every one has to stand right under its head. A miss spills beer or leaves air in, and it's thrown away at the end.",
		"first": "Look inside the filler. Turn the head spacing down to the width of one and the railings to the middle, until every ring is green.",
		"ways": [["lining", 0], ["lining", 1], ["gates", 2], ["gates", 4], ["eyes", 1], ["eyes", 2], ["lining", 2]]},
	{"id": "hands", "name": "Help where it's needed", "go": "crew",
		"why": "Hand work only gets done while someone stands there. One person with two busy jobs holds up the whole line.",
		"first": "Open People. The filler and the labeler start out with the same person. Add a fourth person and give them the labeler.",
		"ways": [["people", 2], ["people", 0], ["people", 1], ["people", 3], ["labeler", 1], ["people", 4], ["supplies", 2]]},
	{"id": "foam", "name": "Keep the air out", "go": "inside",
		"why": "Beer foams up when the tube leaves it. A cap that comes down on foam shuts no air in. One crowner can't reach a whole row in time.",
		"first": "Give the crowners a stronger motor, then put on more of them. Weak presses make caps that leak. If full ones queue right back to the filler, quicken the labeler, because foam drops while they wait. Last, look inside and set the wait, so the caps meet the foam at the top.",
		"ways": [["heads", 2], ["motors", 1], ["motors", 2], ["heads", 3], ["heads", 4]]},
	{"id": "quicker", "name": "Half as quick again", "go": "filler",
		"why": "Only the slowest part sets the pace. Money spent anywhere else changes nothing. Fix the slowest, and something else becomes the slowest.",
		"first": "Look for the part with gold words under it. That's the slowest. Make that one quicker, let it run, and look again.",
		"ways": [["heads", 1], ["heads", 0], ["unload", 1], ["labeler", 1], ["labeler", 5], ["packer", 1], ["packer", 2], ["room", 3]]},
	{"id": "lean", "name": "Run it with two people", "go": "crew",
		"why": "People cost money every hour it runs. Fewer can do it if they walk less, or if the machines need them less. It still has to go as quick as when you started.",
		"first": "Fit machines that work by themselves where someone stands all day, then take a person off and share out their jobs.",
		"ways": [["people", 3], ["labeler", 1], ["unload", 1], ["packer", 2], ["packer", 3], ["people", 6], ["supplies", 1]]},
]

static func goal(id: String) -> Dictionary:
	for g: Dictionary in GOALS:
		if g["id"] == id:
			return g
	return {}

static func state(own: Dictionary) -> Dictionary:
	if not own.has("lesson"):
		own["lesson"] = {"done": {}, "start": 0.0}
	return own["lesson"]

static func is_done(own: Dictionary, id: String) -> bool:
	return bool(state(own)["done"].get(id, false))

## The first goal that isn't done ("" = they all are).
static func next_goal(own: Dictionary) -> String:
	for g: Dictionary in GOALS:
		if not is_done(own, g["id"]):
			return g["id"]
	return ""

## Look at the line while it runs: the goals it has just met. Any order will do, except that the
## line has to have run once.
static func watch(s: LineSim) -> Array:
	var met: Array = []
	var st := state(s.own)
	for g: Dictionary in GOALS:
		if not is_done(s.own, g["id"]) and (g["id"] == "run" or is_done(s.own, "run")) and _met(s, g["id"]):
			st["done"][g["id"]] = true
			met.append(g["id"])
	if float(st["start"]) <= 0.0 and is_done(s.own, "run") and float(s.live["ran"]) >= 45.0:
		st["start"] = maxf(float(s.live["rate"]), 0.5)
	return met

static func _met(s: LineSim, id: String) -> bool:
	if id == "run":
		return int(s.live["cases"]) >= FIRST_CASES
	if float(s.live["ran"]) < 40.0 or bool(s.live["dry"]) or bool(s.live["no_empties"]) or float(s.live["rate"]) <= 0.0:
		return false                 # too soon to say
	var start := float(state(s.own)["start"])
	match id:
		"flow":
			return int(s.live["falls"]) + int(s.live["jams"]) == 0
		"straight":
			return s.align_hint() == "" and _lost(s) < 0.05
		"hands":
			return s.short_of_hands() == "" and LineSim.MACHINES.all(func(m: String) -> bool: return not s.who_can(m).is_empty())
		"foam":
			return _air(s) < 0.08
		"quicker":
			return start > 0.0 and float(s.live["rate"]) >= start * QUICKER
		"lean":
			return start > 0.0 and s.people() <= 2 and float(s.live["helper"]) <= 0.0 and float(s.live["rate"]) >= start
	return false

static func _lost(s: LineSim) -> float:
	return float(s.live.get("waste", 0.0)) + float(s.live.get("air", 0.0))

static func _air(s: LineSim) -> float:
	return maxf(float(s.live.get("cap_air", 0.0)), float(s.live.get("wait_air", 0.0)))

## How the player's own line is doing at this goal right now.
static func now(s: LineSim, id: String) -> String:
	if id == "run":
		return "%d of %d cases packed." % [mini(int(s.live["cases"]), FIRST_CASES), FIRST_CASES]
	var start := float(state(s.own)["start"])
	match id:
		"flow":
			return "%d fell over and %d got stuck since you last changed something." % [int(s.live["falls"]), int(s.live["jams"])]
		"straight":
			var why := s.align_hint()
			return why if why != "" else "About %d%% are lost or keep air in because they stood wrong." % roundi(_lost(s) * 100.0)
		"hands":
			var m := s.short_of_hands()
			return "The %s waits for someone %d%% of the time." % [LineSim.JOB_NAMES[m], roundi(s.share(m, LineSim.NO_HANDS) * 100.0)] if m != "" else "No machine waits long for a person."
		"foam":
			return "About %d%% keep air in when they're closed, and %d%% lose their CO2 waiting for beer." % [roundi(float(s.live.get("cap_air", 0.0)) * 100.0), roundi(float(s.live.get("wait_air", 0.0)) * 100.0)]
		"quicker":
			var slow := str(s.drop()["name"]) if s.drop_is_slowest() else str(LineSim.NAMES[s.slowest()])
			return "Slowest part: %s. Now %.0f a minute, and the goal is %s." % [slow.to_lower(), s.per_minute(float(s.live["rate"])), "%.0f" % ceilf(s.per_minute(start * QUICKER)) if start > 0.0 else "set once it has run a little"]
		"lean":
			return "%d people, %.0f a minute.%s" % [s.people(), s.per_minute(float(s.live["rate"])), " It has to keep up %.0f." % s.per_minute(start) if start > 0.0 else ""]
	return ""

# ── What's good and bad about every part ──────────────────────────

## from = the table in the game these belong to, in the same order; the rest have a name and price here.
const PARTS := {
	"room": {"name": "Belts and room", "go": "belt0", "about": "The machines don't work in step. Room between them lets one carry on while the other catches up.", "list": [
		{"name": "A longer belt", "price": "$%d a step" % LineSim.STEP_PX, "go": "layout", "good": "Room for a bigger queue, and a gentler slope down from the pallet.", "bad": "Takes up floor, and people have further to walk."},
		{"name": "Railings at 12° or less", "price": "free", "good": "They slide into single file without ever wedging.", "bad": "Closing in slowly uses up belt, so there's a little less room to queue."},
		{"name": "A slower belt", "price": "free", "good": "They roll into the queue gently, so none fall over.", "bad": "Too slow and the next machine stands waiting."},
		{"name": "Round table", "price": LineSim.TABLE_PRICE, "go": "layout", "good": "Holds 40 more in a small space. Good just after the filler.", "bad": "It doesn't make anything quicker. It only hides a slow machine for a while."},
		{"name": "Big round table", "price": LineSim.BIG_PRICE, "go": "layout", "good": "Holds 100. Whoever unloads can get far ahead and then go and do something else.", "bad": "Takes a lot of floor, and costs more than some machines."},
		{"name": "Queue sensor", "price": LineSim.EYE_PRICE, "good": "Slows the belt just before the queue, so you can run it fast and still be gentle.", "bad": "One belt each. A slower belt does nearly the same for free."}]},
	"down": {"name": "Ways down", "go": "ways", "from": "down", "about": "The top of the pallet is higher than the filler. This is how they get down.", "list": [
		{"good": "Free, and fine on a long belt.", "bad": "On a short belt it's too steep and they tip over."},
		{"good": "Cheap, quick, and takes hardly any room.", "bad": "They land hard. About 8 in 100 bottles tip over. Cans do much better."},
		{"good": "Cheap and short. Steady on a slow belt.", "bad": "On a fast belt they topple off the steps."},
		{"good": "Rinses them on the way, so purging takes less time.", "bad": "Only for cans. About 3 in 10 bottles tip over."},
		{"good": "Never tips one over.", "bad": "Slow. It holds back a quick line."},
		{"good": "Gentle with cans and glass, and very short.", "bad": "Single file, so a big filler can outrun it."},
		{"good": "Cans hold on down a very steep belt, so it can be short.", "bad": "Hardly helps with glass, and it isn't cheap."},
		{"good": "Gentle, and keeps 24 spares ready for the filler.", "bad": "Costs more than a better labeler would on most first lines."},
		{"good": "Gentle, and rinses them too, so purging takes less time.", "bad": "Single file, and a lot of money for one step."},
		{"good": "The quickest. Gentle, and holds 36 spares.", "bad": "The dearest. A small filler never needs it."}]},
	"heads": {"name": "Filler heads", "go": "filler", "about": "The filler purges, fills and closes a row at a time. The slowest of the three sets its pace.", "list": [
		{"name": "More purge heads", "price": LineSim.HEADS["purge"]["price"], "good": "The cheapest head. Clears the air out of more at once.", "bad": "More than you have fill heads is no use: purged ones stand waiting and the air gets back in."},
		{"name": "More fill heads", "price": LineSim.HEADS["fill"]["price"], "good": "Filling takes the longest, so this is often what makes the line quicker.", "bad": "Bigger rows need more empties waiting, more room after, and more crowners to close them in time."},
		{"name": "More crowners", "price": LineSim.HEADS["cap"]["price"], "good": "As many as fill heads closes the whole row at once, right on the foam.", "bad": "Dear, and each one needs power. Without a stronger motor the caps leak."},
		{"name": "Wait for the foam", "price": "free", "go": "inside", "good": "The first ones get closed just as the foam reaches the top.", "bad": "The filler waits that long every row, and it doesn't help the last ones in a long row."},
		{"name": "Foam jet", "price": HeadAlign.JET_PRICE, "go": "inside", "good": "Makes it foam again right at the cap, so a few crowners can be enough.", "bad": "No help if full ones stand open for more than about five seconds."}]},
	"lining": {"name": "Lining up", "go": "inside", "about": "How close each one stands to the middle of its head, and whether it has stopped wobbling.", "list": [
		{"name": "Right spacing, railings in the middle", "price": "free", "good": "Fixes most misses by itself.", "bad": "You have to look inside to see it. A small mistake adds up along a long row."},
		{"name": "Stand still longer", "price": "free", "good": "They stop wobbling before the heads come down.", "bad": "Every row takes that much longer."},
		{"name": "Bells on the heads", "price": HeadAlign.GUIDES_PRICE, "good": "Nudge each mouth into line, so small mistakes don't matter.", "bad": "Can't save one that's far off. Get the spacing right first."}]},
	"gates": {"name": "Gates", "go": "inside", "from": "gates", "about": "What lets a row in under the heads and holds it there.", "list": [
		{"good": "Nothing to set, and nothing to buy.", "bad": "They're never quite still, and often one too many gets in."},
		{"good": "Free, and good enough to start with.", "bad": "Now and then lets one too many in, and someone has to put the row right."},
		{"good": "Counts them in, so a wrong number is rare.", "bad": "Doesn't hold them any steadier than the timer does."},
		{"good": "Held at both ends. Never miscounts, and they wobble less.", "bad": "More than twice the price of one counter."},
		{"good": "Counts by turning, and a pocket holds each one nearly still.", "bad": "The dearest gate. Too much for a small, slow filler."}]},
	"eyes": {"name": "Sensors", "go": "inside", "from": "eyes", "about": "They make the heads wait until something is really there.", "list": [
		{"good": "Free, and never holds anything up.", "bad": "The heads come down even when a place is empty."},
		{"good": "Cheap. If the last one is in place, the rest usually are too.", "bad": "Can't see one of the others wobble."},
		{"good": "Nothing starts until every single one stands still.", "bad": "Three times the price, and the row waits for the slowest to settle."}]},
	"motors": {"name": "Motors", "go": "inside", "from": "motors", "about": "What moves the heads up and down. Pressing caps on is the heavy work.", "list": [
		{"good": "Comes with the filler. Fine for purging, filling, or one crowner.", "bad": "Too weak for two crowners: caps leak, and it wears out fast."},
		{"good": "Presses up to five crowners and lasts longer.", "bad": "Still too weak to close a row of six at once."},
		{"good": "Presses twelve at once, and can move every other head too.", "bad": "A lot of money if you only have a few crowners."},
		{"name": "Two rows on one motor", "price": "free", "good": "One less to buy, wear out and mend.", "bad": "They only go down together, so each waits for the other."}]},
	"fillers": {"name": "Kinds of filler", "go": "filler", "about": "Both do the same three jobs.", "list": [
		{"name": "In rows", "price": "comes with it", "good": "Start small and add one head at a time.", "bad": "Stops and starts, and every row has to be lined up."},
		{"name": "Ring", "price": RingFiller.PRICE, "good": "Never stops, and is always lined up. Goes up to 48 valves.", "bad": "Very dear, and it needs a steady line around it or the foam drops."}]},
	"unload": {"name": "Unloading", "go": "unload", "from": "unload", "about": "Getting empties off the pallet and onto the belt.", "list": [
		{"good": "Free, and quick enough for the first filler.", "bad": "Keeps one person there nearly all the time."},
		{"good": "Does the lifting, so its person can walk off and help.", "bad": "Someone still has to clear the boards every 48."},
		{"good": "Twelve at a time with hardly any help.", "bad": "Needs a first belt three wide, and is far quicker than a small filler."},
		{"good": "A cheap way to make the same person much quicker.", "bad": "Still someone's hands on it the whole time."}]},
	"labeler": {"name": "Labelers", "go": "labeler", "from": "labeler", "about": "Most do one at a time, just after the filler hands over a whole row.", "list": [
		{"good": "Free, and works from the first day.", "bad": "Someone has to feed every one through, and a roll is only 1,000 labels."},
		{"good": "The cheapest that runs by itself. Frees a person.", "bad": "Stops for a new roll every 1,500, unless you buy a spare roller."},
		{"good": "Quick, and 5,000 labels before it stops.", "bad": "That stop is a long one, and cans make it nearly half as quick."},
		{"good": "Fast on bottles and on cans.", "bad": "Dear, and it stops for a new roll every 2,500."},
		{"good": "Quick on cans, with 3,500 on a roll.", "bad": "Slower on bottles."},
		{"good": "The fastest. Takes a whole row of six at once.", "bad": "Wasted money unless the labeler is your slowest part."},
		{"good": "Never stops for labels, so nobody has to look after it.", "bad": "The dearest, and no quicker than cold glue."}]},
	"packer": {"name": "Packing", "go": "packer", "from": "packer", "about": "Six packs, then cases, then onto the pallet.", "list": [
		{"good": "Free, and keeps up with the first filler.", "bad": "Keeps one person busy all the time."},
		{"good": "Much quicker than by hand, for not much money.", "bad": "Someone has to pull it every time."},
		{"good": "Packs by itself. Someone only tops up the cardboard.", "bad": "Dear, and no quicker than your slowest part lets it be."},
		{"good": "Packing without hands, from cheap parts you choose yourself.", "bad": "You have to work out how. A table that's wrong jams."}]},
	"supplies": {"name": "Supplies", "go": "crew", "about": "Empties, crowns or lids, and labels all run out. Whoever has that job fetches more, and nobody does their work while they're gone.", "list": [
		{"name": "Top up crowns or lids early", "price": "free", "go": "filler", "good": "They can be poured in at any time, so the filler never has to stop for them.", "bad": "When the box beside it is empty too, someone has to walk to the storage."},
		{"name": "Spare roller", "price": LineStock.ROLLER_PRICE, "go": "labeler", "good": "The next roll is loaded while this one runs, and swapped in about a second.", "bad": "A roll still has to run out first, and someone still has to load it."},
		{"name": "Your own staff", "price": "their usual pay", "good": "They see it running low, work quicker and fetch more in good time.", "bad": "They can't do their other work meanwhile. A hired hand only notices when it's nearly gone."},
		{"name": "Forklift driver", "price": "$%d an hour" % LineSim.DRIVER_PAY, "good": "Brings empties and takes full pallets away much quicker, and nobody leaves the line.", "bad": "Does nothing else. On a small line they mostly sit and wait."}]},
	"people": {"name": "People", "go": "crew", "about": "A hired hand costs $20 an hour while the line runs. Your own staff can do it too.", "list": [
		{"name": "Share the jobs out again", "price": "free", "good": "Two quiet jobs fit one person, if they're close together.", "bad": "Two busy ones don't, and time spent walking is lost."},
		{"name": "Helps nearby", "price": "free", "good": "They step in by themselves when their own work is quiet.", "bad": "Only inside their ring, and busy work has a small ring."},
		{"name": "Add a person", "price": "$%d an hour" % LineSim.HAND_PAY, "good": "The quickest fix there is, and nothing to buy.", "bad": "You pay for it every hour. Four is the most that fit."},
		{"name": "Bend the line into a U", "price": "$%d a step" % LineSim.STEP_PX, "go": "layout", "good": "Both ends stand close together, so one person can unload and pack.", "bad": "You have to lay the line again, and it needs a deep piece of floor."},
		{"name": "Shift lead", "price": "$%d an hour" % LineSim.LEAD_PAY, "good": "Goes wherever it's needed most, moves pallets and takes samples to the lab.", "bad": "Costs more than a hired hand, and is wasted on a line that runs well."},
		{"name": "Ten minutes of help", "price": "$%d" % LineSim.HELPER_PAY, "good": "Gets a stuck line going again, cheaply.", "bad": "Only ten minutes. What caused it is still there."},
		{"name": "Stacking arm", "price": LineSim.STACKER_PRICE, "go": "packer", "good": "Lifts cases onto the pallet, so nobody has to.", "bad": "Saves only a little time for each case, so get it late."}]},
}

## One entry of PARTS with its name, price and where it's set: {name, price, good, bad, go}.
static func part(topic: String, i: int) -> Dictionary:
	var t: Dictionary = PARTS[topic]
	var out: Dictionary = t["list"][i].duplicate()
	var from := table(topic)
	if i < from.size():
		out["name"] = from[i]["name"]
		out["price"] = from[i]["price"]
	if not out["price"] is String:
		out["price"] = "$%d" % out["price"] if int(out["price"]) > 0 else "free"
	out["go"] = out.get("go", t["go"])
	return out

## The game's own list of these, in the order PARTS has them.
static func table(topic: String) -> Array:
	match PARTS[topic].get("from", ""):
		"down":
			return LineSim.DROPS.values()
		"gates":
			return HeadAlign.GATES
		"eyes":
			return HeadAlign.EYES
		"motors":
			return HeadDrive.KINDS
		"":
			return []
	return LineSim.LEVELS[topic]

## Is this what the line has now?
static func fitted(s: LineSim, topic: String, i: int) -> bool:
	match topic:
		"down":
			return LineSim.DROPS.keys()[i] == s.drop_key()
		"unload", "labeler", "packer":
			return s.level(topic) == i
		"supplies":
			return (i == 1 and LineStock.roller(s)) or (i == 3 and s.driver() >= 0)
		"fillers":
			return RingFiller.is_on(s.own) == (i == 1)
		"gates":
			return not RingFiller.is_on(s.own) and int(s.align().get("gate", -1)) == i
		"eyes":
			return not RingFiller.is_on(s.own) and int(s.align().get("eyes", -1)) == i
	return false
