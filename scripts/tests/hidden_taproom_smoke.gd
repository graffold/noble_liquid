# hidden_taproom_smoke.gd — the secret taproom clearings (HiddenTaproomSpots): big
# enough for a crowd, with logs + stumps to sit on.
# Checks: each has logs and stumps with real art, inside the clearing; the clearing +
# its ring keep off the trails and the water; no forest tree or wild plant grows on the
# seats; the player can walk in from outside to the middle (fridge set up or not);
# walking in finds it once, with the "perfect spot" menu. Then the whole loop: the OG's
# fridge, a trash can, cans + bottles, guests drinking while you're away, the counts,
# the rounds, carrying the empties home, and all of it surviving a save.
# Run:  Godot --headless --path . -s res://scripts/tests/hidden_taproom_smoke.gd
extends SceneTree

const STEP := 12.0

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TAPSPOT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

## Flood out from the middle in steps the player's body fits through, until it's clear
## of the ring. True if there's a way.
func _way_in(player: CharacterBody2D, c: Vector2, out_r: float) -> bool:
	var seen := {Vector2i.ZERO: true}
	var todo: Array = [Vector2i.ZERO]
	while not todo.is_empty():
		var k: Vector2i = todo.pop_front()
		var at := c + Vector2(k) * STEP
		if at.distance_to(c) > out_r:
			return true
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = k + d
			if not seen.has(n) and not player.test_move(Transform2D(0.0, at), Vector2(d) * STEP):
				seen[n] = true
				todo.append(n)
	return false

func _run() -> void:
	for i in 3:
		await process_frame
	paused = false
	var S = load("res://scripts/forest/hidden_taproom_spots.gd")
	var ts = root.get_node("/root/TrailState")
	ts.reset()
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 5:
		await physics_frame
	var world := forest.get_node("World")
	var player := world.get_node("Player") as CharacterBody2D
	for id in S.SPOTS:
		var m: Dictionary = S.SPOTS[id]
		var c: Vector2 = m.pos
		var node = world.get_node_or_null("HiddenTaproom_%s" % id)
		_check(node != null, "%s: in the forest" % id)
		if node == null:
			continue
		var logs := 0
		var stumps := 0
		var good := true
		for s in m.seats:
			var key := str(s[0])
			logs += int(key.begins_with("log_"))
			stumps += int(key.begins_with("stump_"))
			var dir := "ground" if key.begins_with("log_") else "trees"
			good = good and ResourceLoader.exists("res://assets/forest/%s/%s.png" % [dir, key]) and (s[1] as Vector2).length() < float(m.clear_r)
		_check(logs >= 2 and stumps >= 1, "%s: %d logs + %d stumps to sit on" % [id, logs, stumps])
		_check(good, "%s: every seat has art and sits inside the clearing" % id)
		var gap := INF
		for t in Trails.TRAILS:
			gap = minf(gap, Trails.dist_to_polyline(c, Trails.TRAILS[t].path))
		_check(gap > float(m.conceal_r) + 40.0, "%s: the ring stays off the trail (%d px)" % [id, int(gap)])
		_check(not ForestGround.water_near(c, float(m.conceal_r)), "%s: not in the water" % id)
		var over := ""
		var life := world.get_node("ForestLife")
		for n in world.get_children() + life.get_children():
			if (n is TreeNode or n is RubberTreeNode or n is ForageNode or n is ForestPlantPatch) and not n.is_queued_for_deletion() \
					and (n as Node2D).position.distance_to(c) < float(m.clear_r):
				over = str(n.name)
		_check(over == "", "%s: nothing grows on the seats %s" % [id, over])
		_check(_way_in(player, c, float(m.conceal_r)), "%s: you can walk in to the middle" % id)
		_check(not node.discovered, "%s: hidden until you find it" % id)
		player.global_position = c
		for i in 4:
			await physics_frame
		_check(node.discovered and ts.is_found(id), "%s: walking in finds it" % id)
		_check(is_instance_valid(node.stop._menu) and node.stop._title() == "A perfect spot for a beer", "%s: ...and tells you what it could be" % id)
		node.stop._close()
		for i in 2:
			await process_frame
		paused = false
		ts.stops[id] = ts._new_stop(id)
		ts.stops[id]["trash_cans"] = 1
		ts.changed.emit()
		player.global_position = c + Vector2(0, 900)
		for i in 3:
			await physics_frame
		_check(_way_in(player, c, float(m.conceal_r)), "%s: still a way in with the fridge there" % id)
		ts.stops.erase(id)
		ts.changed.emit()
	var willow = world.get_node("HiddenTaproom_farm_willow").stop
	root.get_node("/root/EconomyManager").money = 5000.0
	player.global_position = willow.global_position
	await physics_frame
	willow.open_menu()
	willow._set_up(ts)
	_check(willow._stickers and _says(willow._menu, "Bird stickers, huh?"), "you notice the bird stickers when you set down the OG's fridge")
	willow._close()
	_check(not willow._stickers, "...once")
	paused = false
	for i in 3:
		await physics_frame
	_check(ts.stops.has("farm_willow") and not player.test_move(player.global_transform, Vector2(0, 12)), "set up from the menu: the fridge doesn't trap you")
	_check(root.get_node("/root/ForestMapState").taproom_markers().size() == S.SPOTS.size(), "found ones are on your map")
	forest.queue_free()
	current_scene = null
	await process_frame
	await _loop(ts)
	ts.reset()
	print("[TAPSPOT] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(mini(fail, 1))

## Set one up and leave: everything below happens with no forest loaded.
func _loop(ts) -> void:
	var id := "farm_willow"
	var econ = root.get_node("/root/EconomyManager")
	root.get_node("/root/WeatherManager").condition = 1
	econ.money = 5000.0
	ts.reset()
	ts.mark_found(id)
	_check(not ts.mark_found(id), "you only find it once")
	_check(not ts.is_connected_trail("farm") and ts.setup_block_reason(id) == "", "no path needed: it would give the place away")
	_make_fridges(ts, econ)
	var m0: float = econ.money
	_check(ts.setup_offgrid(id) == "" and is_equal_approx(econ.money, m0 - Trails.OG_FRIDGE_PRICE), "fixed up the OG's fridge, no logs needed")
	_check(bool(ts.stop(id).og), "the OG's fridge has its bird stickers")
	_check(is_equal_approx(ts.fridge_price("nat_pine_screen"), Trails.FRIDGE_PRICE), "he only had the one")
	_check(ts.add_trash_can(id) == "", "trash can set out")
	_fridge_colours()
	_check(ts.pack("Hazy", 1, 80.0, "bottle") == "" and ts.pack("Hazy", 1, 80.0) != "", "a case of bottles fills your arms")
	var r: Dictionary = ts.do_rounds("farm_creek")
	ts.stops["farm_creek"] = ts._new_stop("farm_creek")
	r = ts.do_rounds("farm_creek")
	_check(int(r.stocked) == 0 and ts.carried_cans() == 24, "no bottles in a bare trail fridge")
	ts.stops.erase("farm_creek")
	ts.do_rounds(id)
	ts.pack("Hazy", 2, 80.0)
	ts.do_rounds(id)
	_check(ts.fridge_cans(id) == 72 and ts.stop(id).fridge.size() == 2, "cans + bottles stocked (72)")
	var worn: int = ts.wear.size()
	var drank := 0
	for i in 3:
		ts._on_day_changed()
		drank += int(ts.stop(id).last_served)
	_check(ts.wear.size() <= worn, "guests leave no track to follow")
	var s: Dictionary = ts.stop(id)
	_check(drank > 0 and ts.fridge_cans(id) == 72 - drank, "3 days away: %d people drank, %d beers left" % [drank, ts.fridge_cans(id)])
	_check(int(s.since.days) == 3 and int(s.since.drank) == drank and s.log.size() == 3 and int(s.served_total) == drank, "the counts add up")
	# a real save: through JSON, into a fresh game
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	ts.reset()
	_check(not ts.is_found(id) and ts.fridge_cans(id) == 0, "a new game hasn't found it")
	ts.load_save_data(saved)
	_check(ts.is_found(id) and ts.og_fridge_used and ts.fridge_cans(id) == 72 - drank and int(ts.stop(id).since.drank) == drank, "found, fridge and counts survive a save")
	var empties: int = int(ts.stop(id).trash) + int(ts.stop(id).litter)
	r = ts.do_rounds(id)
	_check(empties > 0 and ts.bagged == empties and int(ts.stop(id).trash) == 0 and float(r.cash) > 0.0, "rounds: $%d from the jar, %d empties bagged" % [int(r.cash), empties])
	_check(int(r.drank) == drank and int(r.fans) > 0 and int(r.fans) <= drank and int(r.days) == 3, "...and tells you: %d of %d want to see the brewery" % [int(r.fans), drank])
	_check(int(ts.stop(id).since.drank) == 0, "the since-last-visit count starts over")
	ts.bagged = Trails.TRASH_CARRY - 5
	ts.stops[id]["trash"] = 12
	r = ts.do_rounds(id)
	_check(ts.bagged == Trails.TRASH_CARRY and int(r.left) == 7 and int(ts.stop(id).trash) == 7, "full bags: the rest stays in the trash can")
	var m1: float = econ.money
	_check(ts.recycle_empties() > 0.0 and ts.bagged == 0 and econ.money > m1, "the brewery recycles them")
	ts.stops[id]["fridge"] = {}
	ts._on_day_changed()
	_check(int(ts.stop(id).since.missed) > 0, "an empty fridge lets people down")
	await _pay_and_word(ts, id)
	await _gone_legal(ts, econ, id)
	var old: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	old.stops[id].erase("og")
	ts.load_save_data(old)
	_check(bool(ts.stop(id).get("og", false)), "a save from before the stickers gets them")
	# an older save: a stop with none of the new counts
	ts.stops["farm_creek"] = {"spot": "farm_creek", "fridge": {"Old": {"cans": 40.0, "q": 70.0}}, "cash": 0.0, "trash_cans": 0, "trash": 0,
			"litter": 0, "ranger_known": false, "warm": false, "served_total": 5, "last_served": 0, "last_missed": 0}
	ts.simulate_spot_day("farm_creek", RandomNumberGenerator.new())
	_check(int(ts.stop("farm_creek").served_total) > 5, "old saves' fridges keep working")

## Metal shop: raw materials → solar panel + battery + coil → fridge → a taproom, no cash.
func _make_fridges(ts, econ) -> void:
	var inv = root.get_node("/root/CraftingInventory")
	var shop = root.get_node("/root/MetalShopState")
	var had: Dictionary = inv.counts.duplicate()
	econ.money = 0.0
	for k in ["small_solar_panel", "portable_battery", "cooling_coil", "solar_fridge"]:
		inv.remove(k, inv.get_count(k))
	var raw := {"silicon": 1, "glass_batch": 2, "copper": 4, "zinc_ore": 1, "clay": 1, "pipe": 1, "steel_sheet": 2, "insulation": 2}
	for k in raw:
		inv.remove(k, inv.get_count(k))
		inv.add(k, raw[k])
	for job in [["small_solar_panel", 1], ["portable_battery", 1], ["cooling_coil", 1]]:
		_craft(shop, job[0], job[1])
	_check(ts.setup_offgrid("nat_fern_nook").find("$120") >= 0, "the OG's fridge needs $120 of TLC")
	_check(ts.setup_offgrid("nat_fern_nook", true).find("1 Solar Fridge") >= 0, "or a whole fridge of your own")
	_craft(shop, "solar_fridge", 1)
	_check(inv.get_count("steel_sheet") == 0 and ts.setup_offgrid("nat_fern_nook", true) == "" and not ts.og_fridge_used and not bool(ts.stop("nat_fern_nook").og) and inv.get_count("solar_fridge") == 0,
			"built one in the metal shop and carried it in")
	_check(is_zero_approx(econ.money), "no cash needed")
	inv.counts = had
	econ.money = 5000.0
	ts.reset()
	ts.mark_found("farm_willow")

func _craft(shop, item: String, qty: int) -> void:
	shop.batch = {}
	var err: String = shop.start_batch(item, qty)
	shop.batch["day_started"] = int(shop.batch.get("day_started", 0)) - 2
	_check(err == "" and shop.collect() != "", "metal shop makes %d %s %s" % [qty, item, err])

## ~$5 a can, curious guests who turn up at the brewery, and the code word on the feed.
func _pay_and_word(ts, id: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	ts.grey_streak = 0
	ts.stops[id] = ts._new_stop(id)
	ts.stops[id]["trash_cans"] = 4
	for i in 60:
		ts.stops[id]["fridge"] = {"Hazy": {"cans": 96, "q": 75.0}}
		ts.stops[id]["trash"] = 0
		ts.simulate_spot_day(id, rng)
	var s: Dictionary = ts.stop(id)
	var each: float = float(s.cash) / float(s.served_total)
	_check(each > 4.6 and each < 5.4, "guests leave about $5 a can ($%.2f)" % each)
	_check(int(s.fans_total) > int(s.served_total) / 3 and ts.curious > 0, "good beer gets them curious")
	ts._on_day_changed()
	_check(ts.curious_tonight == Trails.CURIOUS_MAX, "some of them come by the brewery")
	ts.stops[id]["fridge"] = {"Hazy": {"cans": 96, "q": 20.0}}
	ts.stops[id]["since"] = {}
	ts.simulate_spot_day(id, rng)
	_check(int(ts.stop(id).since.fans) == 0, "bad beer doesn't")
	var feed = root.get_node("/root/SocialFeed")
	feed.reset()
	feed.ensure_ready()
	var before: int = feed.feed.size()
	ts.stops[id]["litter"] = 0
	ts.stops[id]["last_missed"] = 0
	_check(feed._birding_posts(5).size() == 1 and feed.feed.size() == before + 1 and str(feed.feed[-1].text) in SocialLines.BIRD_FULL.map(func(l): return l.replace("{beer}", "Hazy")),
			"the first guest posts in code: %s" % feed.feed[-1].text)
	ts.stops[id]["last_missed"] = 5
	for i in 20:
		feed._birding_posts(6)
	_check(str(feed.feed[-1].text) in SocialLines.BIRD_EMPTY, "an empty fridge: %s" % feed.feed[-1].text)
	var said: Array = feed.feed.slice(before)
	var repeats := 0
	for i in range(1, said.size()):
		if said[i].text == said[i - 1].text or said[i].author_id == said[i - 1].author_id:
			repeats += 1
	_check(said.size() > 5 and repeats == 0, "no one repeats the last post (%d posts)" % said.size())
	_check(feed._people_with("birder").size() <= 12, "a small circle knows (%d)" % feed._people_with("birder").size())
	for l in SocialLines.BIRD_EMPTY + SocialLines.BIRD_MESS:
		_check(l.to_lower().find(SocialLines.CODE_WORD) >= 0, "has the code word")
	await _secret_asked(ts, feed, id)
	feed.reset()

## A hype brewer asks about "gone birding" in person: tell a friend, tell the wrong one, or shrug.
func _secret_asked(ts, feed, id: String) -> void:
	var BT = load("res://scripts/social/birding_talk.gd")
	var rel = root.get_node("/root/BrewerRelations")
	var sloane := "Sloane Archer"
	var warwick := "Hipster Warwick"
	var thuban := "Hipster Thuban"
	var voices: Dictionary = feed.bird_voices.duplicate()
	feed.bird_voices = {"p1": 5, "p2": 5}
	var few: bool = feed.birding_buzz()
	feed.bird_voices = {"p1": 1, "p2": 1, "p3": 1, "p4": 1}
	_check(not few and not feed.birding_buzz(), "a couple of loud people, or a few posts, isn't buzz")
	feed.bird_voices = {"p1": 2, "p2": 1, "p3": 1, "p4": 1}
	ts.stops[id]["last_served"] = 5
	var news: Array = []
	for i in 30:
		news.append_array(feed._birding_posts(feed._today()))
	_check(feed.birding_buzz() and news.size() == 1, "6 posts from 4 people is: %s" % str(news))
	_check(voices.size() >= 4, "posts are counted by who wrote them (%d people)" % voices.size())
	feed.bird_talk.clear()
	_check(not BT.wants_to_ask(rel, warwick), "a brewer you haven't met says hello first")
	for b in BT.TALK:
		rel._met[b] = true
	_check(feed.birding_buzz() and BT.TALK.keys().all(func(b): return BT.wants_to_ask(rel, b)), "the hype brewers have seen the buzz")
	_check(not BT.wants_to_ask(rel, "Taproom Ron") and not BT.wants_to_ask(rel, "Farmer Otis"), "...the others aren't on Lauter all day")
	_check(feed.dm_options(feed.people[0].id).all(func(o): return not str(o.id).begins_with("bird")), "you never talk about it online")
	for who in BT.TALK:
		_check(NpcBreweryCatalog.all().any(func(b): return b.brewer == who) and BT.KEEPS_AT.has(who) and BT.TALK[who].kept != "" and BT.TALK[who].loud != "", "%s has lines" % who)
	var before: float = rel.get_rapport(sloane)
	var line: String = BT.answer(rel, sloane, true)
	_check(rel.get_rapport(sloane) > before and not feed.bird_talk[sloane].has("blab_day"), "Sloane keeps it: %s" % line)
	_check(not BT.wants_to_ask(rel, warwick), "one brewer a day")
	feed.bird_talk[sloane].day = -50
	_check(not BT.wants_to_ask(rel, sloane) and BT.wants_to_ask(rel, warwick), "she knows now, someone else can ask")
	before = rel.get_rapport(warwick)
	BT.answer(rel, warwick, false)
	_check(rel.get_rapport(warwick) == before and not feed.bird_talk[warwick].has("blab_day"), "shrugging it off is safe")
	feed.bird_talk[warwick].day = feed._today() - 14
	_check(BT.wants_to_ask(rel, warwick), "...and he may ask again later")
	# the wrong one, tidy spot
	ts.stops[id]["fridge"] = {"Hazy": {"cans": 40, "q": 75.0}}
	ts.stops[id]["litter"] = 0
	ts.stops[id]["ranger_known"] = false
	line = BT.answer(rel, thuban, true)
	var today: int = feed._today()
	_check(feed.bird_talk[thuban].has("blab_day") and feed._birding_blabs(today).is_empty(), "Thuban can't: %s" % line)
	feed.load_save_data(JSON.parse_string(JSON.stringify(feed.get_save_data())))
	var out: Array = feed._birding_blabs(today + 2)
	_check(out.size() == 1 and ts.fridge_cans(id) == 40 - Trails.BLAB_CROWD and int(ts.stop(id).litter) == Trails.BLAB_CROWD and ts.stop(id).ranger_known,
			"...then (even after a save): %s" % out[0].text)
	_check(feed.feed[-1].author_kind == "brewery" and feed.brewery_info(feed.feed[-1].author_id).brewer == thuban, "his brewery posted it: %s" % feed.feed[-1].text)
	_check(feed._birding_blabs(today + 3).is_empty(), "only once")
	# a messy spot loses its fridge
	BT.answer(rel, "Jace Kim", true)
	out = feed._birding_blabs(today + 2)
	_check(not ts.stops.has(id) and out.size() == 1, "messy spot: %s" % out[0].text)
	_check(not feed.birding_buzz(), "no taproom, no questions")
	# the real thing: walk up to a brewer, press E, pick, hear them out (a waiting lesson goes first)
	ts.stops[id] = ts._new_stop(id)
	feed.bird_talk.clear()
	var gated: Array = root.get_node("/root/LessonRunner").gated_visitors()
	print("[TAPSPOT] lessons waiting: ", gated)
	var who := sloane
	_check(not gated.has(who), "Sloane has no lesson waiting")
	rel._met[who] = true
	rel.rapport[who] = 20.0
	var pd = root.get_node("/root/PortraitDialogue")
	var world := Node2D.new()
	root.add_child(world)
	var npc = load("res://scenes/npcs/npc_brewer.tscn").instantiate()
	npc.npc_name = who
	world.add_child(npc)
	await process_frame
	npc.interact(null)
	await process_frame
	_check(pd.is_open() and str(pd._lines[0]).to_lower().find("gone birding") >= 0 and pd._choices.size() == 2, "she asks you face to face")
	pd._index = pd._lines.size() - 1
	pd._pick(0)
	for i in 3:
		await process_frame
	_check(pd.is_open() and pd._lines[0] == BT.TALK[who].kept, "...and answers")
	pd._close()
	await process_frame
	_check(feed.bird_talk[who].told and not npc._talking, "...then gets on with the day")
	world.queue_free()
	paused = false


## The ranger's permit, building it up, kegs, and somebody to run it.
func _gone_legal(ts, econ, id: String) -> void:
	var L = load("res://scripts/forest/legal_taproom.gd")
	var feed = root.get_node("/root/SocialFeed")
	var sr = root.get_node("/root/StaffRoster")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	ts.grey_streak = 0
	ts.news = []
	econ.money = 5000.0
	ts.stops = {id: ts._new_stop(id), "nat_pine_screen": ts._new_stop("nat_pine_screen"), "farm_creek": ts._new_stop("farm_creek")}
	var s: Dictionary = ts.stops[id]
	var hazy := func(): s["fridge"] = {"Hazy": {"cans": 96, "q": 75.0}}
	_check(L.get_permit(ts, "farm_creek") != "" and L.get_permit(ts, id) != "", "no permit for a bare trail fridge, or a spot he hasn't seen run right")
	hazy.call()
	ts.simulate_spot_day(id, rng)
	_check(int(s.litter) > Trails.LITTER_OK and int(s.clean_days) == 0, "no trash can, no clean days")
	s["litter"] = 0
	ts.add_trash_can(id)
	var days := 0
	while L.permit_block_reason(ts, id) != "" and days < 60:
		hazy.call()
		s["trash"] = 0
		ts.simulate_spot_day(id, rng)
		days += 1
	_check(days >= L.PERMIT_CLEAN_DAYS and days < 20, "run it right and he's convinced (%d days, %d fans)" % [days, int(s.fans_total)])
	var secret: int = int(s.last_served)
	s["clean_days"] = 0
	_check(L.get_permit(ts, id) != "", "...not if you let it slip")
	s["clean_days"] = 7
	econ.money = 100.0
	_check(L.get_permit(ts, id).find("$500") >= 0, "it costs $500")
	econ.money = 5000.0
	_check(L.get_permit(ts, id) == "" and is_equal_approx(econ.money, 4500.0) and L.is_legal(ts, id) and not L.is_legal(ts, "nat_pine_screen"), "this one's legal, the other stays secret")
	# no secret left
	_check(feed.birding_spot() == "nat_pine_screen", "\"gone birding\" is about the other one now")
	hazy.call()
	_check(ts.word_got_out(id).taken == 0, "nothing left to blab")
	# building it up
	_check(L.build(ts, id, "taps").find("solar") >= 0 and L.build(ts, id, "lights").find("solar") >= 0, "taps and lights need the power")
	var crowd: float = L.crowd(ts, id)
	for up in L.UPGRADES:
		_check(L.build(ts, id, up) == "" and L.build(ts, id, up) != "", "built: %s, once" % up)
	_check(is_equal_approx(econ.money, 4500.0 - 2350.0) and L.crowd(ts, id) > crowd, "$2350 for the lot, and it draws a bigger crowd")
	# the same again from your own materials, no cash
	var inv = root.get_node("/root/CraftingInventory")
	var had: Dictionary = inv.counts.duplicate()
	var known: Array = CraftingDatabase.all_items().map(func(i): return i.inventory_var)
	var cash: float = econ.money
	econ.money = 0.0
	s["up"] = {}
	for up in L.UPGRADES:
		var parts: Dictionary = L.UPGRADES[up].parts
		_check(parts.keys().all(func(k): return k in known), "%s: made of real materials" % up)
		for k in parts:
			inv.remove(k, inv.get_count(k))
			inv.add(k, int(parts[k]))
		inv.remove(parts.keys()[0], 1)
		_check(L.build(ts, id, up, true) != "" and inv.get_count(parts.keys()[0]) == int(parts[parts.keys()[0]]) - 1, "...one short: nothing used up")
		inv.add(parts.keys()[0], 1)
		_check(L.build(ts, id, up, true) == "" and parts.keys().all(func(k): return inv.get_count(k) == 0), "...built from your inventory")
	_check(is_zero_approx(econ.money), "no cash needed")
	inv.counts = had
	econ.money = cash
	hazy.call()
	ts.simulate_spot_day(id, rng)
	_check(int(s.last_served) > secret * 2, "from about %d guests a day to %d" % [secret, int(s.last_served)])
	ts.grey_streak = 5
	ts.simulate_spot_day(id, rng)
	_check(not bool(s.warm), "grey days don't warm the fridge any more")
	ts.grey_streak = 0
	# a keg from the brewery floor
	var keg = load("res://scripts/brewing/beer_keg.gd").new()
	root.add_child(keg)
	keg.add_to_group("beer_kegs")
	keg.fill_with_beer({"recipe_name": "Porch Pils"}, 999.0, "", 80.0, 0.0, true)
	_check(int(keg.state) == L.KEG_FULL and int(keg.KegState.FULL) == L.KEG_FULL and keg in L.kegs_ready(self), "a full keg is ready to go")
	var pints: int = int(keg.pints_in_keg)
	_check(L.send_keg(ts, id, keg) == "" and int(keg.state) != L.KEG_FULL and not keg.is_clean and L.pints_left(ts, id) == 0, "sent it out: the empty stays home, dirty")
	_check(L.send_keg(ts, id, keg) != "", "...and can't go twice")
	keg.queue_free()
	hazy.call()
	ts.simulate_spot_day(id, rng)
	_check(L.pints_left(ts, id) == pints and s.coming.is_empty(), "on tap the next day, but nobody to pour")
	# somebody to run it
	for old in sr.employees.keys():
		sr.employees.erase(old)
	var e: Employee = sr.generate_candidate(-1, 5)
	e.role = Employee.Role.BARTENDER
	sr.employees[e.id] = e
	_check(e in sr.bartenders() and L.free_staff(ts).size() == 1, "%s is free" % e.employee_name)
	L.get_permit(ts, "nat_pine_screen")
	_check(L.post_worker(ts, id, e.id) == "" and L.worker(ts, id) == e and L.free_staff(ts).is_empty() and not e in sr.bartenders(), "posted here, so not behind the brewery bar")
	ts.do_rounds(id)
	s["trash"] = 9
	hazy.call()
	var m0: float = econ.money
	ts.simulate_spot_day(id, rng)
	var poured: int = pints - L.pints_left(ts, id)
	_check(poured > 0 and int(s.beers["Porch Pils"]) == poured and int(s.last_served) == poured + 96 - ts.fridge_cans(id), "%d pints poured, %d from the fridge" % [poured, 96 - ts.fridge_cans(id)])
	_check(econ.money > m0 and is_zero_approx(float(s.cash)) and int(s.trash) == 0 and int(s.litter) == 0, "the place is tidy and $%d came home" % int(econ.money - m0))
	# a real save, mid-keg
	ts.load_save_data(JSON.parse_string(JSON.stringify(ts.get_save_data())))
	s = ts.stops[id]
	_check(L.is_legal(ts, id) and L.has(ts, id, "lights") and L.worker(ts, id) == e and L.pints_left(ts, id) == pints - poured, "it all survives a save")
	var r: Dictionary = ts.do_rounds(id)
	_check(float(r.banked) > 0.0 and int(r.drank) > poured, "the rounds tell you what came home: $%d" % int(r.banked))
	s["fridge"] = {}
	for i in 12:
		ts.simulate_spot_day(id, rng)
	_check(L.pints_left(ts, id) == 0 and ts.news.any(func(n): return str(n).find("taps") >= 0), "the taps run dry in the end, and you hear about it")
	# a team at the brewery takes them back
	e.team_id = "x"
	_check(L.worker(ts, id) == null and not L.is_posted(ts, e.id), "joining a team ends the post")
	e.team_id = ""
	L.post_worker(ts, id, "")
	s["litter"] = 9
	m0 = econ.money
	ts.ranger_arrives(id)
	_check(ts.stops.has(id) and is_equal_approx(econ.money, m0 - L.MESS_FINE), "a mess is a fine, not a lost fridge")
	s["last_served"] = 25
	ts.wear = {}
	ts._wear_day()
	_check(not ts.wear.is_empty(), "guests beat a track to a legal one")
	await _legal_place(ts, sr, e, id)
	sr.employees.erase(e.id)
	ts.stops = {id: ts._new_stop(id)}


## The clearing itself, in all four spots, with everything built.
func _legal_place(ts, sr, e: Employee, id: String) -> void:
	var L = load("res://scripts/forest/legal_taproom.gd")
	var econ = root.get_node("/root/EconomyManager")
	var node_y := func(q: String) -> float: return HiddenTaproomSpots.SPOTS[q].pos.y
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	paused = false
	for i in 4:
		await physics_frame
	var world := forest.get_node("World")
	var player := world.get_node("Player") as CharacterBody2D
	for spot in HiddenTaproomSpots.SPOTS:
		ts.stops[spot] = ts._new_stop(spot)
		ts.stops[spot].merge({"permit": true, "up": {}, "kegs": [], "coming": [], "worker": "", "trash_cans": 4}, true)
		for up in L.UPGRADES:
			ts.stops[spot].up[up] = true
	L.post_worker(ts, id, e.id)
	ts.changed.emit()
	for spot in HiddenTaproomSpots.SPOTS:
		var node = world.get_node("HiddenTaproom_%s" % spot)
		player.global_position = Vector2(HiddenTaproomSpots.SPOTS[spot].pos) + Vector2(0, 900)
		for i in 3:
			await physics_frame
		_check(node.get_node("Decor").get_child_count() == (5 if spot == id else 4) and node.get_node("DecorBack").get_child_count() == 3, "%s: everything's standing" % spot)
		# from the guests' side of the bar out to the trees
		_check(_way_in(player, Vector2(HiddenTaproomSpots.SPOTS[spot].pos) + load("res://scripts/forest/legal_taproom_decor.gd").GUEST_SIDE, 240.0), "%s: you can walk in to the bar" % spot)
	var st = world.get_node("HiddenTaproom_%s" % id).stop
	player.global_position = st.global_position + Vector2(0, 30)   # by the fridge
	ts.stops[id].up.erase("taps")
	econ.money = 5000.0
	st._build(ts, "taps", false)
	for i in 3:
		await physics_frame
	_check(st.overlaps_body(player), "...and use the fridge from there")
	_check(player.global_position.y > node_y.call(id) and _way_in(player, player.global_position, 240.0), "building the bar doesn't box you in behind it")
	st.open_menu()
	ts.stops[id].up = {}   # the longest the building page gets
	for page in ["", "build", "staff"]:
		st._go(page)
		await process_frame
		await process_frame
		var panel: Control = st._menu.get_child(1)
		_check(panel.get_global_rect().size.y <= 720.0 and panel.get_global_rect().position.y >= 0.0 and panel.get_global_rect().end.y <= 720.0, "menu page '%s' fits the screen (%d px)" % [page, int(panel.size.y)])
	st._close()
	forest.queue_free()
	current_scene = null
	await process_frame


func _says(n: Node, text: String) -> bool:
	return n.find_children("*", "Label", true, false).any(func(l): return not l.is_queued_for_deletion() and l.text.find(text) >= 0)

## The cans in the fridge wear the beer's own colours, and every beer in there shows.
func _fridge_colours() -> void:
	var P = load("res://scripts/forest/taproom_props.gd")
	var rl = root.get_node("/root/RecipeLibrary")
	rl.add_recipe({"name": "Colour Test", "label_color": "#112233", "livery": {"base_color": "ff2e7d32", "lid_color": "ffd4a72c", "crown_color": "ff1f4fa0", "glass": 1}})
	var want: Dictionary = LiveryDesign.from_dict(rl.find_by_name("Colour Test").livery).to_dict()
	var c: Dictionary = P.beer_colors("Colour Test", {"cans": 5})
	_check(c.body.to_html() == want.base_color and c.lid.to_html() == want.lid_color, "a can has the label editor's can + lid colours")
	c = P.beer_colors("Colour Test (bottles)", {"cans": 5, "pkg": "bottle"})
	_check(c.lid.to_html() == want.crown_color and c.glass == P.GLASS[1], "a bottle has its cap + glass colours")
	rl.find_by_name("Colour Test").erase("livery")
	_check(P.beer_colors("Colour Test", {}).body == Color("#112233"), "no label designed: the brand colour")
	rl.remove_recipe(rl.recipes.size() - 1)
	_check(P.beer_colors("Colour Test", {"color": "#445566"}).body == Color("#445566"), "recipe gone: the colour it was packed in")
	var places: Array = P.beer_places({"A": {"cans": 95}, "B": {"cans": 1}}, 96, 18)
	_check(places.size() == 18 and places.count("B") == 1, "full fridge: the last B still shows")
	_check(P.beer_places({"A": {"cans": 24}}, 96, 18).size() == 5 and P.beer_places({}, 96, 18).is_empty(), "a quarter full looks it; empty is empty")
