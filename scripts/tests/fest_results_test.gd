# fest_results_test.gd — how your beer did at a FEST and what to do about it: three judges with
# three different notes, the drinkers' own score, the full table, the next FEST's beers on the
# calendar and recipe pages, and notes that turn into recipe changes (user 12-23).
# Run: godot --headless --path <project> --script scripts/tests/fest_results_test.gd
# Without --headless it also saves user://fest_results_*.png
extends SceneTree

var _fails := 0
var _boxes: Array = []

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _box() -> VBoxContainer:
	var b := VBoxContainer.new()
	root.add_child(b)
	_boxes.append(b)
	return b

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _frames(4)
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://fest_results_%s.png" % name)

func _run() -> void:
	var A = load("res://scripts/beer/recipe_advice.gd")
	var J = load("res://scripts/brewtown/fest_judges.gd")
	var NFS = load("res://scripts/ui/next_fest_strip.gd")
	var FH = load("res://scripts/brewtown/fest_hosts.gd")
	root.get_node("BreweryOpenings").open_all()
	var tm = root.get_node("TimeManager")
	var fh = root.get_node("FestHosts")
	var fd = root.get_node("FestDay")
	var ft = root.get_node("FlagshipTracker")
	var rl = root.get_node("RecipeLibrary")
	fh.reset()
	fd.reset()

	print("— advice fits the beer —")
	var stout: Dictionary = A.style_recipe("Dry Irish Stout")
	stout["name"] = "Black Harbor"
	_check(not A.fits(stout, "more:hop_aroma"), "nobody gets told to dry hop a stout")
	_check(not A.change_for(stout, "more:hop_aroma")["can"], "…so there's no button for it")
	_check(A.fits(stout, "more:roast"), "more roast does fit a stout")
	_check(not A.style_has("Dry Irish Stout", "fruity") and not A.style_has("Dry Irish Stout", "spice"), "or to make it fruity")
	var hopped: Dictionary = stout.duplicate(true)
	hopped["dry_hops"] = [{"hop": "Citra", "lbs": 4.0}]
	_check((A.change_for(hopped, "less:hop_aroma")["recipe"]["dry_hops"] as Array).is_empty(), "a dry-hopped stout: take the dry hops out")
	for style in ["Dry Irish Stout", "American IPA", "American Amber Ale", "Helles Lager", "New England IPA"]:
		var base: Dictionary = A.style_recipe(style)
		var was: Dictionary = A.spokes_of(base)
		for spoke in ["bitter", "roast", "malt", "sweet", "body", "hop_aroma"]:
			for way in ["more:", "less:"]:
				var c: Dictionary = A.change_for(base, way + spoke)
				if not c["can"]:
					continue
				var d: float = float(A.spokes_of(c["recipe"])[spoke]) - float(was[spoke])
				var full: bool = way == "more:" and float(was[spoke]) >= 9.9
				_check(d > 0.0 or full if way == "more:" else d < 0.0 or float(was[spoke]) >= 9.9, "%s %s%s: %s (%+.2f)" % [style, way, spoke, c["text"], d])
	var said := [{"who": "A", "role": "judge", "text": "Lovely.", "fix": "none"}, {"who": "B", "role": "judge", "text": "Spotless.", "fix": "none"},
		{"who": "C", "role": "drinker", "text": "Roastier!", "fix": "more:roast"}, {"who": "D", "role": "judge", "text": "More roast.", "fix": "more:roast"}]
	var rows: Array = A.review(stout, said)
	_check(rows.size() == 3 and rows[0]["can"] and (rows[0]["who"] as Array).size() == 2, "same advice twice is one line, two kinds of praise stay two")
	_check(A.next_name("Black Harbor", []) == "Black Harbor v2" and A.next_name("Black Harbor v2", ["Black Harbor v3"]) == "Black Harbor v4", "new versions get the next number")
	_check(stout["specialty_malts"] == A.style_recipe("Dry Irish Stout")["specialty_malts"], "the old recipe isn't touched")

	print("— every style, every year: three different notes —")
	var same := 0
	var wrong_mean := 0
	var silly := 0
	var fixes := {}
	for st in BeerStyleDatabase.all_styles():
		var rec: Dictionary = A.style_recipe(st.style_name)
		var b: BeerRecipe = A.build(rec)
		var beer := {"brand": "T", "style": st.style_name, "quality": 82.0, "ibu": float(rec["target_ibu"]), "srm": (st.srm_min + st.srm_max) / 2.0,
			"abv": (st.abv_min + st.abv_max) / 2.0, "body": b.get_body_score(), "profile": FlavorResolver.resolve(b).to_dict(), "water": "city", "salts": {}, "flaws": {}}
		for y in 6:
			var js: Array = J.judge(beer, 84.0, "Test FEST", y, fd.judge_palate("Test FEST", y))
			var texts := {}
			var sum := 0.0
			for j in js:
				texts[j["text"]] = true
				sum += float(j["score"])
				fixes[j["fix"]] = true
				if not A.fits(rec, j["fix"]):
					silly += 1
			same += int(texts.size() != 3)
			wrong_mean += int(absf(sum / 3.0 - 84.0) > 0.15)
	_check(same == 0, "no two judges say the same thing (%d)" % same)
	_check(wrong_mean == 0, "their scores average the official one (%d off)" % wrong_mean)
	_check(silly == 0, "no judge asks for something the style isn't about (%d)" % silly)
	print("  fixes seen: ", fixes.keys())
	var bad := {"brand": "T", "style": "Dry Irish Stout", "quality": 60.0, "ibu": 80.0, "srm": 30.0, "abv": 4.3, "profile": {}, "flaws": {"diacetyl": 0.6}}
	var verdict: Array = J.judge(bad, 60.0, "Test FEST", 1, {"likes": ["roast", "malt"], "hates": "tart"})
	_check(verdict[0]["fix"] == "less:bitter" and verdict[2]["fix"] == "flaw:diacetyl", "too bitter and buttery: both get noticed")
	for edge in [0.0, 100.0]:
		_check(J.judge(bad, edge, "Test FEST", 1, {}).all(func(j): return absf(float(j["score"]) - edge) < 0.01), "a score of %d stays in range" % int(edge))

	print("— the result —")
	tm.year = 2
	tm.month = 3
	tm.day = 10
	var nx: Dictionary = fh.upcoming()
	_check(nx["name"] == "Irish FEST" and int(nx["days_until"]) == 10 and "Dry Irish Stout" in nx["styles"], "next FEST: %s in %d days, %s" % [nx["name"], nx["days_until"], nx["styles"]])
	var strip = NFS.add_to(_box())
	var lines: Array = strip.get_children().map(func(l): return l.text)
	_check(lines.any(func(t): return t.contains("Any amber style")) and not lines.any(func(t): return t.contains("Czech")) and lines.any(func(t): return t.contains("Irish Red Ale")), "ambers are one line: %s" % [lines])
	var chosen: Array = []
	strip = NFS.add_to(_box(), func(st): chosen.append(st))
	var amber: MenuButton = strip.find_children("*", "MenuButton", true, false)[0]
	amber.get_popup().index_pressed.emit(0)
	_check(chosen == ["Irish Amber Lager"], "the amber button lets you choose which one")
	_check(CupsFestsDatabase.style_labels("Lager FEST", ["Czech Amber Lager"]) == ["Czech Amber Lager"], "other FESTs still name it")
	tm.day = 20
	_check(int(fh.upcoming()["days_until"]) == 0, "on the day it's today's")
	stout["mode"] = "easy"
	stout["base_malt_pct"] = 77.0
	stout["flavor_profile"] = FlavorResolver.resolve(A.build(stout)).to_dict()
	stout["flavor_body"] = A.build(stout).get_body_score()
	rl.recipes = [stout]
	ft.entry_cache = [{"brand": "Black Harbor", "style": "Dry Irish Stout", "quality": 72.0, "crowd": 81.0, "water": "city", "salts": {}}]
	_check(fd.start_visit(), "at the fest")
	fd.finish_tour()
	_check(is_equal_approx(fd.my_entry()["quality"], 81.0), "drinkers taste their own score, not the judges'")
	var guest: Dictionary = FestTalk.new_guest(3, RandomNumberGenerator.new())
	fd.ask_guest(guest, "change")
	var c: Dictionary = fd.run_ceremony()
	var res: Dictionary = fd.result_for("Irish FEST", 2)
	_check(not res.is_empty() and int(res["place"]) == int(c["place"]) and (res["rows"] as Array).size() == int(c["field_n"]), "the full table: you're %d of %d" % [res["place"], (res["rows"] as Array).size()])
	_check(res["rows"][int(res["place"]) - 1]["name"] == "You", "you're on the right line of it")
	_check(absf(float(res["crowd"]) - float(res["score"])) > 0.5, "drinkers %.1f, judges %.1f" % [res["crowd"], res["score"]])
	_check((res["judges"] as Array).size() == 3 and (res["drinkers"] as Array).size() == 2, "3 judges and 2 drinkers left notes")
	_check((c["notes"] as Array).any(func(n): return str(n).contains("Judge ")), "the night report has them too")
	_check(fd.notes_on("Black Harbor").size() >= 5, "notes kept for the recipe page (%d)" % fd.notes_on("Black Harbor").size())
	_check(fh.upcoming()["name"] != "Irish FEST", "once it's judged, the next one is %s" % fh.upcoming()["name"])
	var data = JSON.parse_string(JSON.stringify(fd.get_save_data()))
	fd.load_save_data(data)
	_check(fd.notes_on("Black Harbor").size() >= 5 and not fd.result_for("Irish FEST", 2).is_empty(), "saved and loaded")

	fd.start_visit()
	var told: String = fd.ask("style")["text"]
	_check(told.contains("Any amber style") and not told.contains("Czech"), "the host says it the same way")
	for b in _boxes:
		b.queue_free()

	print("— the screens —")
	fd.start_visit()
	fd.finish_tour()
	fd.run_ceremony()
	var ui = load("res://scripts/brewtown/fest_day_ui.gd").new()
	root.add_child(ui)
	for m in ["ceremony", "verdict", "scores"]:
		ui.open_mode(m)
		await _frames(3)
		var scroll: ScrollContainer = ui._body.get_parent()
		_check(ui._body.size.y <= scroll.size.y + 1.0, "%s fits without scrolling (%d of %d)" % [m, ui._body.size.y, scroll.size.y])
		await _shot(m)
	var show_off = AwardWinScreen.show_fest(ui, "Irish FEST")
	_check(show_off != null, "the medal is shown off although %s won it" % fh.last_result["Irish FEST"]["winner"])
	await create_timer(2.6).timeout
	await _shot("medal")
	print("  ", show_off._hint.text)
	ui.queue_free()
	var lost = AwardWinScreen.show_cup(root, {"cup": "Brew Town USA", "medals": [{"brand": "Black Harbor", "score": 61.0, "medal": ""}]})
	_check(lost != null and AwardWinScreen.show_cup(root, {"cup": "Brew Town USA", "medals": [{"brand": "X", "score": 91.0, "medal": "Gold"}]}) == null, "a CUP trophy too, only when you got none")
	await create_timer(2.6).timeout
	await _shot("cup")
	lost.queue_free()

	print("— the recipe page —")
	for mode in ["easy", "advanced"]:
		var r: Dictionary = stout.duplicate(true)
		r["mode"] = mode
		if mode == "advanced":
			r["grain_total_lbs"] = 250.0
		rl.recipes = [r]
		fd.beer_notes["Black Harbor"].append({"who": "Tess", "role": "judge", "score": 80, "text": "\"More roast!\"", "fix": "more:roast", "fest": "Irish FEST", "year": 2})
		var page = load("res://scenes/recipe_creation.tscn").instantiate()
		page.load_recipe(r)
		var holder := Node2D.new()
		root.add_child(holder)
		current_scene = holder
		root.add_child(page)
		await _frames(8)
		_check(page.scroll.scroll_vertical == 0, "%s: opens at the top, on the notes" % mode)
		_check(page._notes_box.get_child_count() > 2, "%s: notes are listed" % mode)
		await _shot("recipe_" + mode)
		var before: Dictionary = page._easy_recipe() if mode == "easy" else page._adv_recipe()
		page._try_change("more:roast")
		await _frames(2)
		var after: Dictionary = page._easy_recipe() if mode == "easy" else page._adv_recipe()
		var pct := func(rec: Dictionary) -> float: return float((rec["specialty_malts"] as Array).filter(func(s): return A.grain_name(s) == "Roasted Barley")[0]["pct"])
		_check(pct.call(after) == pct.call(before) + 2.0, "%s: roast %.0f%% to %.0f%%" % [mode, pct.call(before), pct.call(after)])
		_check(after["name"] == "Black Harbor v2" and after["based_on"] == "Black Harbor", "%s: it's a new version" % mode)
		page._try_change("less:body")
		page._try_change("stronger")
		await _frames(2)
		var third: Dictionary = page._easy_recipe() if mode == "easy" else page._adv_recipe()
		_check(third.has("mash_temp_f") and pct.call(third) == pct.call(after), "%s: a second change keeps the first" % mode)
		_check(float(str(third["est_abv"])) > float(str(after["est_abv"])), "%s: stronger (%s to %s)" % [mode, after["est_abv"], third["est_abv"]])
		await _shot("recipe_%s_after" % mode)
		page._pick_style("American Amber Ale")
		_check((page._easy_recipe() if mode == "easy" else page._adv_recipe())["style"] == "American Amber Ale", "%s: a FEST style button picks the style" % mode)
		page._on_close_pressed()
		holder.queue_free()
		await _frames(2)

	print("\n%s" % ("ALL PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)
