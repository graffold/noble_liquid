# fest_hosts_test.gd — headless self-test for FEST hosts + malt/hop influence.
# Run: godot --headless --path <project> --script scripts/tests/fest_hosts_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	root.get_node("BreweryOpenings").open_all()   # the full 19-brewery field (they open over time in a real game)
	var fh = root.get_node("FestHosts")
	var inv = root.get_node("IngredientInventory")
	var em = root.get_node("EconomyManager")
	var rel = root.get_node("BrewerRelations")
	var ft = root.get_node("FlagshipTracker")
	var tm = root.get_node("TimeManager")
	tm.year = 1
	tm.month = 2
	tm.day = 1
	fh.reset()
	ft.host_year = {}
	em.money = 1000.0

	print("— seeded hosts (last year's winners) —")
	_check(fh.host_of("Irish FEST") == "Multiple of Sins", "Irish FEST at Ron's Multiple of Sins")
	_check(fh.host_of("Lager FEST") == "Some Last Name Brewing", "Lager FEST at Gus's")
	var all_ok := true
	var hosts_seen := {}
	for f in CupsFestsDatabase.all_fests():
		var h: String = fh.host_of(f.event_name)
		hosts_seen[h] = true
		if not (fh.field_for(f.event_name) as Dictionary).has(h):
			all_ok = false
			print("    seeded host not in field: ", f.event_name, " ", h)
		if fh.brewer_of(h) == "":
			all_ok = false
			print("    no brewer for brewery: ", h)
	_check(all_ok, "every fest's host enters it and maps to a brewer")
	_check(hosts_seen.size() == 10, "all 10 breweries host at least one fest (%d)" % hosts_seen.size())
	_check(fh.forecast("Irish FEST")[0]["brewery"] == "Multiple of Sins", "Ron is the Irish FEST favourite")
	_check(fh.next_fest(2, 1)["name"] == "Sweetheart Sour FEST", "next fest from Feb 1 = Sweetheart Sour")

	print("— the full field: 19 breweries, water, placings —")
	_check(NpcBreweryCatalog.all().size() == 19, "19 NPC breweries in the catalog")
	var names_ok := true
	var council_n := 0
	var seen_names := {}
	for e in NpcBreweryCatalog.all():
		if seen_names.has(e["name"]) or seen_names.has(e["id"]):
			names_ok = false
		seen_names[e["name"]] = true
		seen_names[e["id"]] = true
		if bool(e["council"]):
			council_n += 1
			if NpcDirectory.get_by_brewery(str(e["name"])) == null:
				names_ok = false
				print("    council brewery not in NpcDirectory: ", e["name"])
		for fv in e["fv"]:
			if not NpcTankProp.has_art("fermentor", NpcTankProp.fermentor_key(str(fv[0]), int(fv[1]))):
				names_ok = false
				print("    no fermentor art for ", e["name"], " ", fv)
	_check(names_ok and council_n == 10, "unique names/ids, 10 council breweries match NpcDirectory, all FV art exists")
	_check((fh.field_for("Big FEST") as Dictionary).size() == 19, "every brewery enters every fest (19 + you)")
	var nb: Dictionary = NpcBreweryCatalog.by_name("Neon Bee Brewing")
	var hz := NpcBreweryCatalog.fest_rating(nb, "Hazy FEST", ["New England IPA"])
	var lg := NpcBreweryCatalog.fest_rating(nb, "Lager FEST", ["Czech Pale Lager"])
	print("    Neon Bee hazy %.1f (water %+.0f) vs pils %.1f (water %+.0f)" % [hz["score"], hz["water_adj"], lg["score"], lg["water_adj"]])
	_check(float(hz["water_adj"]) > 0.0 and float(lg["water_adj"]) <= 0.0 and float(hz["score"]) - float(lg["score"]) >= 8.0,
		"Haze Hollow water: Neon Bee's hazy beats its pils by 8+")
	var seeds_ok := true
	for f in CupsFestsDatabase.all_fests():
		var fc: Array = fh.forecast(f.event_name)
		var rank := 0
		for k in fc.size():
			if fc[k]["brewery"] == fh.SEED_HOSTS[f.event_name]:
				rank = k + 1
		if rank < 1 or rank > 2:
			seeds_ok = false
			print("    %s: last year's winner ranked #%d" % [f.event_name, rank])
	_check(seeds_ok, "every fest's reigning winner is the favourite or runner-up")
	var plain := ["mostly_water", "somebody_elses", "tap_and_copy"]
	var salt_ok := true
	for f in CupsFestsDatabase.all_fests():
		var fld: Dictionary = fh.field_for(f.event_name)
		var fav: Dictionary = fh.forecast(f.event_name)[0]
		if float(fav["salt_adj"]) + float(fav["sour_adj"]) < 3.0 or float(fav["est"]) < 88.0 or float(fav["est"]) > 96.0:
			salt_ok = false
			print("    %s favourite %s: %.1f, salts %s" % [f.event_name, fav["brewery"], fav["est"], fld[fav["brewery"]]["salts"]])
		for id in plain:
			var pr0: Dictionary = fld[NpcBreweryCatalog.by_id(id)["name"]]
			if not (pr0["salts"] as Dictionary).is_empty() or float(pr0["score"]) > 84.0:
				salt_ok = false
				print("    %s at %s: %.1f, salts %s" % [id, f.event_name, pr0["score"], pr0["salts"]])
	_check(salt_ok, "every favourite has its salts (or its sourness) right, plain-water breweries stay under 84")
	var pn: Array = []
	var pr: Dictionary = fh.resolve_fest("Hazy FEST", 70.0, "New England IPA", 9, pn)
	for n in pn: print("    ", n)
	var pl: int = int(fh.last_result["Hazy FEST"]["place"])
	_check(not bool(pr["player_won"]) and pl > 5 and pl <= 20 and int(fh.last_result["Hazy FEST"]["field_n"]) == 20,
		"a 70 places %s of 20" % fh.ordinal(pl))
	var placed_line := false
	for n in pn:
		if str(n).find("You placed") >= 0:
			placed_line = true
	_check(placed_line, "the notes tell you your place")
	_check(fh.ordinal(1) == "1st" and fh.ordinal(2) == "2nd" and fh.ordinal(13) == "13th" and fh.ordinal(22) == "22nd", "ordinals")
	fh.reset()

	print("— selling 5★ malt + hops to Liz flips the Irish FEST favourite —")
	inv.farm_malt_bands = { "two_row_lbs": { "5": 800.0, "1": 500.0 } }
	inv.farm_malt_lbs = { "two_row_lbs": 1300.0 }
	inv.home_hops = { "citra_oz": { "pellet|5": 400.0 } }
	var liz0: float = rel.get_standing("Taproom Liz")
	var m0: float = em.money
	var r1: Dictionary = fh.sell_malt("Science Beyond Its Limit Brewery", "two_row_lbs", 5, 400.0)
	_check(bool(r1["ok"]) and is_equal_approx(float(r1["sold"]), 400.0), "sold 400 lb of 5★ malt")
	_check(is_equal_approx(em.money - m0, 800.0), "paid $2/lb for 5★ malt ($%.0f)" % (em.money - m0))
	_check(is_equal_approx(inv.farm_malt_band_lbs("two_row_lbs", 5), 400.0), "malt left the inventory")
	var r2: Dictionary = fh.sell_hops("Science Beyond Its Limit Brewery", "citra_oz", "pellet", 5, 160.0)
	_check(bool(r2["ok"]), "sold 10 lb of 5★ Citra")
	_check(float(r2["paid"]) > 300.0, "hops paid hyped × 5★ ($%.0f)" % float(r2["paid"]))
	_check(is_equal_approx(rel.get_standing("Taproom Liz") - liz0, 3.0), "Liz +3 for 5★ stock, once a day")
	var b: float = fh.boost_for("Science Beyond Its Limit Brewery", "Irish FEST")
	_check(b > 2.5 and b < 2.75, "Irish boost ≈ +2.6 (%.2f)" % b)
	_check(fh.forecast("Irish FEST")[0]["brewery"] == "Science Beyond Its Limit Brewery", "Liz is now the favourite")
	var cap: Dictionary = fh.sell_malt("Science Beyond Its Limit Brewery", "two_row_lbs", 5, 5000.0)
	_check(is_equal_approx(float(cap["sold"]), 400.0), "only sells what you have (400 lb left)")

	print("— 1★ sacks undercut Ron —")
	var ron0: float = rel.get_standing("Taproom Ron")
	fh.sell_malt("Multiple of Sins", "two_row_lbs", 1, 400.0)
	var rb: float = fh.boost_for("Multiple of Sins", "Irish FEST")
	_check(rb < -3.5, "1★ malt drags Ron's Irish beer (%.2f)" % rb)
	_check(is_equal_approx(rel.get_standing("Taproom Ron") - ron0, -3.0), "Ron notices the junk (-3)")

	print("— Irish FEST resolves without the player —")
	var notes: Array = []
	var res: Dictionary = fh.resolve_fest("Irish FEST", -1.0, "", 1, notes)
	for n in notes: print("    ", n)
	_check(not bool(res["player_won"]), "player didn't enter → NPC wins")
	_check(fh.host_of("Irish FEST") == res["winner"], "winner hosts next year (%s)" % res["winner"])
	_check(res["winner"] == "Science Beyond Its Limit Brewery", "the brewery you backed won")
	_check(is_equal_approx(float(fh.holding("Science Beyond Its Limit Brewery")["malt_lbs"]), 400.0), "fest batch used 400 lb of their stock")
	_check(is_equal_approx(fh._noise("Irish FEST", 1, "Multiple of Sins"), fh._noise("Irish FEST", 1, "Multiple of Sins")), "luck is seeded per fest/year/brewery (no save-scum re-roll)")
	_check(not is_equal_approx(fh._noise("Irish FEST", 1, "Multiple of Sins"), fh._noise("Irish FEST", 2, "Multiple of Sins")), "…but differs year to year")

	print("— player takes fests: social fallout —")
	var gus0: float = rel.get_standing("Gus 'Keller' Marlow")
	var lres: Dictionary = fh.resolve_fest("Lager FEST", 99.0, "American Light Lager", 1, [])
	_check(bool(lres["player_won"]) and fh.player_hosts("Lager FEST"), "player wins Lager FEST and hosts it")
	_check(is_equal_approx(rel.get_standing("Gus 'Keller' Marlow") - gus0, -8.0), "Gus -8 for losing his fest")
	var les0: float = rel.get_standing("Leslie")
	fh.resolve_fest("Kölsch FEST", 99.0, "Kölsch", 1, [])
	_check(rel.get_standing("Leslie") - les0 <= -44.0, "Leslie swings hard (-45) over her Kölsch FEST")
	var lose: Dictionary = fh.resolve_fest("Lager FEST", 70.0, "American Light Lager", 2, [])
	_check(not bool(lose["player_won"]) and not fh.player_hosts("Lager FEST"), "a 70 can't defend — the fest moves back to an NPC")

	print("— FlagshipTracker fest day goes through FestHosts —")
	tm.month = 4
	tm.day = 20
	var fnotes: Array = []
	ft._check_fests_today(fnotes)
	for n in fnotes: print("    ", n)
	var saw := false
	for n in fnotes:
		if str(n).find("Pale FEST at Neon Bee Brewing") >= 0:
			saw = true
	_check(saw, "Pale FEST runs at Neon Bee's place")
	_check(fh.last_result.has("Pale FEST"), "result recorded")

	print("— save / load —")
	_check(is_equal_approx(float(fh.holding("Science Beyond Its Limit Brewery")["malt_lbs"]), 0.0), "Liz's leftover went into her Pale FEST beer (stock feeds the NEXT fest)")
	inv.home_hops = { "saaz_oz": { "whole|4": 64.0 } }
	fh.sell_hops("Some Last Name Brewing", "saaz_oz", "whole", 4, 64.0)
	var data: Dictionary = fh.get_save_data()
	var irish_host: String = fh.host_of("Irish FEST")
	var liz_malt: float = float(fh.holding("Some Last Name Brewing")["hop_oz"])
	fh.reset()
	fh.load_save_data(data)
	_check(fh.host_of("Irish FEST") == irish_host, "hosts survive a save (%s)" % irish_host)
	_check(fh.player_hosts("Kölsch FEST"), "player-held fest survives a save")
	_check(is_equal_approx(float(fh.holding("Some Last Name Brewing")["hop_oz"]), liz_malt) and liz_malt > 0.0, "supply survives a save (Gus holds %.0f oz)" % liz_malt)
	_check(fh.last_result.has("Pale FEST"), "results survive a save")

	print("— old save: a fest the player already won stays theirs —")
	fh.reset()
	ft.host_year = { "OktoFEST": 2 }
	tm.year = 1
	_check(fh.player_hosts("OktoFEST"), "host_year → player hosts OktoFEST")
	_check(fh.host_of("Czech FEST") == "Science Beyond Its Limit Brewery", "others seeded normally")

	print("\nRESULT: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
