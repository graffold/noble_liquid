# salt_talk_test.gd — what NPC brewers say about salts (user 12-28): no numbers if they don't
# like you, the full range from Neutral, a smaller one from a Friend, one number when you're
# Close, and the plain-water breweries don't bother. Answers land in the notebook.
# Run: godot --headless --path . --script res://scripts/tests/salt_talk_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TALK] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _has_digit(s: String) -> bool:
	return range(10).any(func(d): return s.contains(str(d)))

func _run() -> void:
	await process_frame
	var ST = load("res://scripts/brewtown/salt_talk.gd")
	var BR = load("res://scripts/progression/brewer_relations.gd")
	var rel = root.get_node("BrewerRelations")
	var nb = root.get_node("BrewersNotebook")
	nb.salt_tips = {}

	# ── every brewery, every beer they know, every tier ──────────────────────
	var plain: Array = []
	var sours := 0
	for b in NpcBreweryCatalog.all():
		var styles: Array = ST.styles_for(b)
		if not ST.uses_salts(b):
			plain.append(b["id"])
			_check(styles.is_empty() and not _has_digit(ST.line(b, "American IPA", BR.Tier.CLOSE)), "%s: %s" % [b["id"], ST.line(b, "", BR.Tier.NEUTRAL)])
			continue
		var ok: bool = styles.size() >= 1 and ST.VOICE.has(b["id"])
		for s in styles:
			var r := BrewSalts.range_for(s)
			var perfect := BrewSalts.perfect_ppm(s, NpcBreweryCatalog.style_srm(s))
			if ST.talks_ph(s):      # a sour: the same talk, about pH
				r = {"lo": SourBeer.SOUR_LOW, "hi": SourBeer.SOUR_HIGH}
				perfect = SourFinish.perfect_ph(s, float(NpcBreweryCatalog.sour_facts(b, s).get("final_plato", -1.0)))
				sours += 1
			elif ST.talks_barrel(s):      # a barrel stout: about its days in the barrel
				r = {"lo": float(SourFinish.MONTHS_BEST[0]), "hi": float(SourFinish.MONTHS_BEST[1])}
				perfect = clampf(NpcBreweryCatalog.sour_facts(b, s)["oak_days"], r["lo"], r["hi"])      # any day in that range is right
			var full: Dictionary = ST.numbers(b, s, BR.Tier.NEUTRAL)
			var friend: Dictionary = ST.numbers(b, s, BR.Tier.FRIEND)
			var close: Dictionary = ST.numbers(b, s, BR.Tier.CLOSE)
			var good: bool = ST.numbers(b, s, BR.Tier.COLD).is_empty() and not _has_digit(ST.line(b, s, BR.Tier.COLD))
			good = good and full == ST.numbers(b, s, BR.Tier.WARM) and is_equal_approx(full["lo"], r["lo"]) and is_equal_approx(full["hi"], r["hi"])
			good = good and friend["hi"] - friend["lo"] < (full["hi"] - full["lo"]) * 0.6 and friend["lo"] >= full["lo"] and friend["hi"] <= full["hi"]
			good = good and close["lo"] == close["hi"] and close["lo"] >= friend["lo"] and close["lo"] <= friend["hi"]
			if b["council"]:      # the only ones who can be a friend: their range has the answer in it
				good = good and friend["lo"] <= perfect + BrewSalts.PERFECT_PPM and perfect - BrewSalts.PERFECT_PPM <= friend["hi"]
			if not good:
				ok = false
				print("[TALK]      %s, %s: %s %s %s, perfect %.0f" % [b["id"], s, full, friend, close, perfect])
		_check(ok, "%s: %s" % [b["id"], ", ".join(styles)])
	_check(ST.styles_for(NpcBreweryCatalog.by_id("multiple_of_sins"))[0] == "Dry Irish Stout", "ask Ron about his stout first")
	_check(sours >= 6, "the sour breweries talk pH (%d beers): %s" % [sours, ST.line(NpcBreweryCatalog.by_id("single_cell_sharks"), "Gose", BR.Tier.CLOSE)])
	_check(plain == ["mostly_water", "somebody_elses", "tap_and_copy"], "only those three don't use salts")

	# ── standing decides, and only the council has one ───────────────────────
	var gus: Dictionary = NpcBreweryCatalog.by_id("some_last_name")
	var beer: String = ST.styles_for(gus)[0]
	for t in [[-50.0, false], [0.0, true], [20.0, true], [50.0, true], [90.0, true]]:
		rel.rapport[gus["brewer"]] = t[0]
		var said: String = ST.ask(gus, beer)
		_check(_has_digit(said) == t[1], "standing %d: %s" % [t[0], said])
	var kept: Dictionary = nb.salt_tips[beer][gus["brewer"]]
	_check(kept["lo"] == kept["hi"], "the notebook keeps the most exact thing he said")
	rel.rapport[gus["brewer"]] = 0.0
	ST.ask(gus, beer)
	_check(nb.salt_tips[beer][gus["brewer"]] == kept, "and a vaguer answer later doesn't wipe it")
	var ingrid: Dictionary = NpcBreweryCatalog.by_id("dock_dunkel")
	rel.rapport[ingrid["brewer"]] = 100.0
	_check(ST.tier_of(ingrid) == BR.Tier.NEUTRAL, "off the council: always the full range")
	nb.load_save_data(JSON.parse_string(JSON.stringify(nb.get_save_data())))
	var page: String = nb.entries["brewing_salts"].body
	_check(page.count("WHAT BREWERS TOLD YOU") == 1 and page.contains("• %s: " % gus["brewer"]) and page.contains("at SRM"), "saved, loaded, and on the Brewing Salts page")

	# ── on a brewer's page ───────────────────────────────────────────────────
	for name in ["Some Last Name Brewing", "Tap & Copy Brewhouse"]:
		var scr = load("res://scenes/brewers_screen.tscn").instantiate()
		root.add_child(scr)
		scr.open_brewery(name)
		await process_frame
		await process_frame
		var btn: Array = scr.find_children("*", "Button", true, false).filter(func(x): return x.text == (beer if name.begins_with("Some") else "Do you use salts?"))
		_check(btn.size() == 1, "%s: a button to ask" % name)
		btn[0].pressed.emit()
		var want: String = ST.line(NpcBreweryCatalog.by_name(name), beer, BR.Tier.NEUTRAL)
		_check(scr.find_children("*", "Label", true, false).any(func(l): return l.text == want), want)
		scr.queue_free()
		await process_frame

	print("[TALK] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
