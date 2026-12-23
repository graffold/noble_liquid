# style_tips_test.gd — brewing advice fits the beer it's about.
# Every style has a tip; only hop-forward styles talk whirlpool / dry hops; Ron
# talks stout (not IPA) at the Irish FEST; his brew-day hints follow the recipe.
# Run: godot --headless --path . --script res://scripts/tests/style_tips_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TIPS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _run() -> void:
	await process_frame
	var LS = load("res://scripts/progression/learning_system.gd")
	var names: Array = BeerStyleDatabase.all_styles().map(func(s): return str(s.style_name))
	for n in names:
		_check(StyleTips.TIPS.has(n), "%s has a tip" % n)
	for n in StyleTips.TIPS:
		var tip: String = str(StyleTips.TIPS[n][0]).to_lower()
		_check(names.has(n), "%s is a real style" % n)
		_check(LS.SKILLS.has(StyleTips.TIPS[n][1]), "%s trains a real skill" % n)
		if StyleSimilarity.family_of(n) != "hoppy":
			_check(not tip.contains("whirlpool") and not tip.contains("dry hop"), "%s: no whirlpool / dry hop advice" % n)
			_check((StyleCloneDatabase.dry_hops_for(n) as Array).is_empty() or n in ["ESB", "American Barleywine"],
					"%s: the starter recipe has no dry hops" % n)

	# ── Ron at the Irish FEST ────────────────────────────────────────────────
	root.get_node("BreweryOpenings").open_all()
	var tm = root.get_node("TimeManager")
	var fd = root.get_node("FestDay")
	var fh = root.get_node("FestHosts")
	fh.reset()
	fd.reset()
	for f in CupsFestsDatabase.all_fests():
		if f.event_name == "Irish FEST":
			tm.year = 2
			tm.month = f.month
			tm.day = f.day
	_check(fd.start_visit() and NpcBreweryCatalog.brewer_of(fd.host) == "Taproom Ron", "Ron hosts the Irish FEST")
	_check(fd.tip_style() == "Dry Irish Stout", "his tip is about the Dry Irish Stout (%s)" % fd.tip_style())
	var said: String = str(fd.ask("technical").text)
	print("        Ron: ", said)
	_check(said.contains("malt and water") and not said.to_lower().contains("dry hop") and not said.to_lower().contains("whirlpool"),
			"Ron talks malt and water, not whirlpool or dry hops")

	# ── brew-day hints + the tutorial's recipe check ─────────────────────────
	var lr = root.get_node("LessonRunner")
	_check(lr._grade("recipe", {"recipe": {"style": "Czech Pale Lager", "dry_hops": []}}) == "not_hoppy", "a Czech Pale Lager isn't told it needs a dry hop")
	_check(lr._grade("recipe", {"recipe": {"style": "American Pale Ale", "dry_hops": []}}) == "no_dry_hop", "a pale ale still is")
	_check(not lr._is_hoppy({"style": "Dry Irish Stout"}) and lr._is_hoppy({"style": "American IPA"}), "whirlpool hint: stout and IPA differ")

	print("[TIPS] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
