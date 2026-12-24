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


func _says(n: Node, text: String) -> bool:
	return n.find_children("*", "Label", true, false).any(func(l): return not l.is_queued_for_deletion() and l.text.find(text) >= 0)
