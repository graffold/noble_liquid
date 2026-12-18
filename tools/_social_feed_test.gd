# tools/_social_feed_test.gd — user 12-17: the living social feed (SocialFeed).
# Rival posts + brewing next, 100 named accounts, crowd check-ins, nitpickers on real
# numbers, catty/mid/polite replies, likes→rapport (capped), DMs + poaching → Hiring,
# warmth → visits → regulars, save round-trip, and the Feed screen (screenshots).
# Loads Hoppy Moon (slot index 3) READ-ONLY.
# Windowed:  godot --path . res://tools/_social_feed_test.tscn -- <out_dir>
extends Node

const SLOT := 3
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _fake_serves(n: int, sat: float) -> Array:
	var out: Array = []
	for i in n:
		out.append({"served": "Pale Never Fails", "sat": sat, "keg_days": 3.0, "pour": "good", "glass": 1.0, "pour_age": 10.0})
	return out

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1600, 900)
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var sf = get_node("/root/SocialFeed")
	var sm = get_node("/root/SocialMediaState")
	var tm = get_node("/root/TimeManager")
	print("brewery: ", gm.get("brewery_name"), " day ", tm.total_day_count())

	# ── Cast + rivals ──
	sf.ensure_ready()
	var kinds := {}
	for p: Dictionary in sf.people:
		kinds[p["kind"]] = int(kinds.get(p["kind"], 0)) + 1
	_check("100 named accounts", sf.people.size() == 100, str(kinds))
	_check("nitpickers 12", int(kinds.get("troll", 0)) == 12)
	var workers := 0
	for p: Dictionary in sf.people:
		if str(p.get("works_at", "")) != "":
			workers += 1
	_check("workers on social", workers >= 5, str(workers))
	_check("every rival has a pipeline", sf.breweries.size() == NpcBreweryCatalog.all().size(), str(sf.breweries.size()))
	_check("feed backfilled", sf.feed.size() > 20, str(sf.feed.size()))

	# ── A week of nights ──
	var by_kind := {}
	var start_seq: int = sf.seq
	for d in 7:
		sf._tonight = {"serves": _fake_serves(12, 78.0), "walkouts": 2, "walkway": 3, "walkway_what": "forklift", "messy": 0}
		sf.process_day({})
		tm.day += 1 if tm.get("day") != null else 0
	for p: Dictionary in sf.feed:
		if int(p.get("pid", 0)) > start_seq:
			var k := "%s/%s" % [p["author_kind"], p["kind"]]
			by_kind[k] = int(by_kind.get(k, 0)) + 1
	print("week of posts: ", by_kind)
	var brew_posts := 0
	for k in by_kind:
		if str(k).begins_with("brewery/"):
			brew_posts += int(by_kind[k])
	var expect := 0.0
	for b: Dictionary in NpcBreweryCatalog.all():
		if NpcBreweryCatalog.is_open(b):
			expect += float(SocialFeed.PER_WEEK.get(SocialFeed.btype(b), 3.0))
	_check("rival posts match each brewery's cadence", brew_posts >= expect * 0.6 and brew_posts <= expect * 1.6,
		"%d posts vs ~%.0f expected from the open breweries" % [brew_posts, expect])
	_check("brewing-next posts", int(by_kind.get("brewery/next", 0)) > 0)
	_check("crowd check-ins from the taproom", int(by_kind.get("crowd/crowd", 0)) > 5)
	var forklift := false
	for p: Dictionary in sf.feed:
		if str(p.get("author_kind", "")) == "crowd" and "forklift" in str(p.get("text", "")):
			forklift = true
	_check("crowd mentions the forklift", forklift)
	var nb: Dictionary = sf.brewery_info("neon_bee")
	_check("see what Neon Bee brews next", not (nb["next"] as Dictionary).is_empty(), str(nb["next"].get("name", "")) + " / " + str(nb["next"].get("style", "")))

	# ── Your post with an out-of-spec ABV → nitpicker ──
	var lib = get_node("/root/RecipeLibrary")
	lib.recipes.append({"name": "Moon Juice", "style": "American Pale Ale", "abv": 7.4, "ibu": 45, "srm": 5})
	var ph := PostPhoto.new_photo({"name": "Moon Juice", "style": "American Pale Ale", "srm": 5.0, "glass_id": "ipa_glass"}, "river", 12)
	var pid_post: String = str(sm.available_posts()[0]["id"])
	var got_nit := false
	var mine: Dictionary = {}
	for attempt in 6:
		sm.make_post(pid_post, "the_heights", 0.8, 0, "", -1.0, [], -1, ph)
		sf._tonight = {"serves": _fake_serves(10, 75.0)}
		sf.process_day({})
		mine = sf._latest_your_post()
		for c: Dictionary in mine.get("comments", []):
			if str(c.get("tone", "")) == "nit":
				got_nit = true
		if got_nit:
			break
	_check("your post mirrored with real numbers", float(mine.get("beer", {}).get("abv", 0)) == 7.4, str(mine.get("beer", {})))
	_check("nitpicker calls out the ABV", got_nit)
	var nit: Dictionary = {}
	for c: Dictionary in mine.get("comments", []):
		if str(c.get("tone", "")) == "nit" and str(c.get("replied", "")) == "":
			nit = c
	if not nit.is_empty():
		print("  nit: ", nit["name"], ": ", nit["text"], "  (right=", nit["right"], ")")
		var opts: Array = sf.reply_options(mine, nit)
		for o in opts:
			print("    ", o["tone"], ": ", o["text"])
		_check("3 reply tones", opts.size() == 3)
		var cred0: float = float(sm.cred.get("the_heights", 0))
		var t0: float = float(tm.get("minute")) if tm.get("minute") != null else 0.0
		var r: Dictionary = sf.reply(int(mine["pid"]), int(nit["cid"]), "polite")
		_check("polite reply raises cred", float(sm.cred.get("the_heights", 0)) > cred0, "%s  %.1f→%.1f" % [r["text"], cred0, float(sm.cred.get("the_heights", 0))])
		_check("can't answer twice", not bool(sf.reply(int(mine["pid"]), int(nit["cid"]), "catty")["ok"]))

	# ── Likes on rivals → rapport, capped per day ──
	var br = get_node("/root/BrewerRelations")
	var bpost: Dictionary = {}
	var brewer := ""
	for i in range(sf.feed.size() - 1, -1, -1):
		var p: Dictionary = sf.feed[i]
		if str(p["author_kind"]) == "brewery":
			bpost = p
			brewer = str(NpcBreweryCatalog.by_id(str(p["author_id"])).get("brewer", ""))
			break
	var rp0: float = br.get_rapport(brewer)
	sf.like(int(bpost["pid"]))
	_check("like → rapport", br.get_rapport(brewer) > rp0, "%s %.1f→%.1f" % [brewer, rp0, br.get_rapport(brewer)])
	for i in 6:
		sf.comment(int(bpost["pid"]), "friendly")
	var rp1: float = br.get_rapport(brewer)
	_check("reply-guy daily cap", rp1 - rp0 <= SocialFeed.RAPPORT_DAILY_CAP + 0.01, "%.1f gained" % (rp1 - rp0))
	sf.comment(int(bpost["pid"]), "catty")
	_check("catty comment → rivalry", br.get_rapport(brewer) < rp1, "%.1f→%.1f" % [rp1, br.get_rapport(brewer)])

	# ── Messages + poaching ──
	var hs = get_node("/root/HiringState")
	var w: Dictionary = {}
	for p: Dictionary in sf.people:
		if str(p.get("works_at", "")) != "":
			w = p
			break
	w["warmth"] = 100.0
	var shop: String = str(w["works_at"])
	var on0: int = hs.on_file.size()
	var poached := false
	for tries in 40:
		(w["dm_cool"] as Dictionary).clear()
		var r2: Dictionary = sf.message(str(w["id"]), "poach")
		if str(w.get("works_at", "")) == "":
			poached = true
			print("  poach: ", r2["text"])
			break
		w["warmth"] = 100.0
	_check("poach a rival's worker", poached)
	_check("they land on your Hiring list", hs.on_file.size() == on0 + 1, "%d→%d  %s" % [on0, hs.on_file.size(),
		hs.on_file.back().person.employee_name if hs.on_file.size() > on0 else ""])
	_check("DM thread kept", sf.thread(str(w["id"])).size() >= 2)
	var crowd_dm: Dictionary = sf.message("nobody", "thanks")
	_check("can't DM a random/private account", not bool(crowd_dm["ok"]))

	# ── Warmth → visits → regular ──
	var fan: Dictionary = {}
	for p: Dictionary in sf.people:
		if str(p["kind"]) == "local":
			fan = p
			break
	fan["warmth"] = 85.0
	fan["last_visit"] = -99
	var became := false
	for d in 30:
		var today: int = sf._today()
		sf._tonight = {"serves": _fake_serves(10, 82.0)}
		sf.process_day({})
		if tm.get("day") != null:
			tm.day += 1
		if bool(fan.get("regular", false)):
			became = true
			break
		# keep the clock moving for visit days in case day can't be advanced
		for v: Dictionary in sf.pending_visits:
			if int(v["day"]) > today:
				v["day"] = today + 1 if tm.get("day") != null else today
	_check("warm local visits and becomes a regular", became, "visits %d good %d" % [int(fan["visits"]), int(fan["good_visits"])])
	_check("regulars lift the crowd", sf.regular_bonus() > 0.0, str(sf.regular_bonus()))

	# ── Save round-trip ──
	var data: Dictionary = JSON.parse_string(JSON.stringify(sf.get_save_data()))
	var n_feed: int = sf.feed.size()
	sf.reset()
	sf.load_save_data(data)
	_check("save round-trip", sf.feed.size() == n_feed and sf.people.size() == 100 and sf.person(str(fan["id"])).get("regular", false))

	# a fresh, unanswered nitpick so the screen shows the three reply buttons
	var mp2: Dictionary = sf._latest_your_post()
	var tr: Dictionary = sf._people_of(["troll"])[0]
	sf._add_comment(mp2, {"who_kind": "person", "who": str(tr["id"]), "name": str(tr["name"]),
		"text": "Respectfully, 7.4% is way out of range for an American Pale Ale.", "tone": "nit", "nit": "abv_high",
		"reply_key": "abv_high", "right": true, "replied": "", "ignored": false})
	# ── Screen ──
	var scr: CanvasLayer = load("res://scripts/ui/social_feed_screen.gd").new()
	get_tree().root.add_child(scr)
	await _frames(10)
	await _shot("feed_all.png")
	scr._set_mode("you")
	var mp: Dictionary = sf._latest_your_post()
	scr._open({"kind": "post", "id": int(mp["pid"])})
	await _frames(20)
	await _shot("feed_your_post.png")
	# a nit still open (if any) to show the 3 replies
	var open: Array = sf.open_nits()
	if not open.is_empty():
		scr._open({"kind": "post", "id": int(open[0]["post"]["pid"])})
		await _frames(20)
		await _shot("feed_nit_replies.png")
	scr._set_mode("breweries")
	scr._open({"kind": "brewery", "id": "neon_bee"})
	await _frames(10)
	await _shot("feed_brewery.png")
	scr._set_mode("messages")
	scr._open({"kind": "person", "id": str(w["id"])})
	await _frames(10)
	await _shot("feed_dm.png")
	var bp: Dictionary = {}
	for i in range(sf.feed.size() - 1, -1, -1):
		if str(sf.feed[i]["author_kind"]) == "brewery" and bool(sf.feed[i].get("photo", false)):
			bp = sf.feed[i]
			break
	scr._set_mode("all")
	scr._open({"kind": "post", "id": int(bp["pid"])})
	await _frames(25)
	await _shot("feed_rival_post.png")
	print("DONE fails=%d" % _fails)
	get_tree().quit()
