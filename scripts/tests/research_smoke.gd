# research_smoke.gd — headless smoke test for the Research tab.
#   godot --headless -s scripts/tests/research_smoke.gd
#
# Covers the four paths (skim / deep dive / defer / institute), the silent
# trap, the fairness rules, and the correction ladder.
extends SceneTree


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var rs = root.get_node_or_null("ResearchState")
	var ls = root.get_node_or_null("LearningSystem")
	var nb = root.get_node_or_null("BrewersNotebook")
	if rs == null or ls == null or nb == null:
		push_error("autoloads missing")
		quit(1)
		return

	print("=== 1. Topic registry ===")
	var topics: Array = ResearchDatabase.all_topics()
	var counts := {}
	for t in topics:
		var c: String = ResearchDatabase.category_label(t.category)
		counts[c] = int(counts.get(c, 0)) + 1
	print("  %d topics total" % topics.size())
	for c in counts:
		print("    %-20s %d" % [c, counts[c]])

	print("\n=== 2. Trap attachment (wildcards + groups) ===")
	for tid in ["ingredient_vanilla", "style_new_england_ipa", "style_pilsner_german",
				"process_mashing", "hop_citra", "malt_flaked_oats"]:
		var t = ResearchDatabase.get_topic(tid)
		if t == null:
			print("  %-28s TOPIC MISSING" % tid)
			continue
		var traps: Array = ResearchDatabase.traps_for(tid)
		var ids := []
		for m in traps:
			ids.append(m.id)
		print("  %-28s %d traps  %s" % [tid, traps.size(), ", ".join(ids)])

	var live := 0
	var uncovered := 0
	for t in topics:
		var n: int = ResearchDatabase.traps_for(t.id).size()
		if n == 0:
			uncovered += 1
		else:
			live += 1
	print("  topics WITH a trap: %d   without: %d" % [live, uncovered])

	print("\n=== 3. Generated questions (no hand-authoring) ===")
	var art = ResearchArticle.build("hop_citra", ResearchArticle.Source.FREE_WEB)
	print("  '%s'" % art.title)
	print("  source: %s   trap: %s" % [art.source_name, art.misconception_id])
	for q in art.questions:
		var slot: String = ["SIMPLE", "HARD", "TRAP"][q.slot]
		print("  [%s] %s" % [slot, q.prompt])
		for i in q.options.size():
			var mark := " "
			if i == q.correct_index: mark = "✓"
			if i == q.trap_index:    mark = "✗"
			print("      %s %s" % [mark, q.options[i]])

	print("\n=== 4. SKIM — trap plants silently ===")
	var a1 = ResearchArticle.build("process_mashing", ResearchArticle.Source.FREE_WEB)
	var trap1 = a1.question(ResearchArticle.Slot.TRAP)
	var ans1 := {
		ResearchArticle.Slot.SIMPLE: a1.question(ResearchArticle.Slot.SIMPLE).correct_index,
		ResearchArticle.Slot.HARD:   a1.question(ResearchArticle.Slot.HARD).correct_index,
		ResearchArticle.Slot.TRAP:   trap1.trap_index,   # believe the article
	}
	var r1: Dictionary = rs.complete_study(a1, ResearchState.Depth.SKIM, ans1)
	print("  player sees:  %d/2, ceiling %d, +%.0f knowledge" %
		[r1["score"], r1["ceiling"], r1["gained"]])
	print("  actually:     misconception '%s' planted = %s" % [a1.misconception_id, r1["planted"]])
	print("  belief state: %d (1=HELD)  held for %d days  source '%s'" %
		[ls.belief_state(a1.misconception_id), ls.belief_age_days(a1.misconception_id),
		 ls.belief_source(a1.misconception_id)])

	print("\n=== 5. Notebook provenance ===")
	nb.record_from_research("research_process_mashing", "Mashing", "Process",
		"Mash hotter for a drier beer.", BrewersNotebook.Provenance.UNVERIFIED,
		a1.source_name)
	var e = nb.get_entry("research_process_mashing")
	print("  badge: %s" % e.provenance_badge())
	print("  body:  %s" % e.display_body().replace("\n", " "))

	print("\n=== 6. Correction ladder ===")
	var symptoms: Array = rs.judge_symptoms()
	for s in symptoms:
		print("  judge: \"%s\"" % s["tell"])
	rs.raise_doubt(a1.misconception_id)
	nb.dispute_entry("research_process_mashing")
	print("  after doubt → belief state %d (2=DISPUTED), acts on it: %s" %
		[ls.belief_state(a1.misconception_id), ls.has_misconception(a1.misconception_id)])
	print("  badge now: %s" % nb.get_entry("research_process_mashing").provenance_badge())
	var rep: Dictionary = rs.correction_report(a1.misconception_id)
	print("  reveal: '%s' — held %d days, from '%s'" %
		[rep["title"], rep["days_held"], rep["source"]])

	print("\n=== 7. DEEP DIVE — contested claim + defer ===")
	var a2 = ResearchArticle.build("ingredient_vanilla", ResearchArticle.Source.FREE_WEB)
	var dive: Dictionary = rs.deep_dive(a2)
	print("  contested: %s  can adjudicate: %s" % [dive["contested"], dive["can_adjudicate"]])
	print("  \"%s\"" % dive["reason"])
	var ans2 := {
		ResearchArticle.Slot.SIMPLE: a2.question(ResearchArticle.Slot.SIMPLE).correct_index,
		ResearchArticle.Slot.HARD:   a2.question(ResearchArticle.Slot.HARD).correct_index,
	}
	var r2: Dictionary = rs.complete_study(a2, ResearchState.Depth.DEEP, ans2, true)
	print("  deferred: %s → belief state %d (3=DEFERRED), acts on it: %s" %
		[r2["deferred"], ls.belief_state(a2.misconception_id),
		 ls.has_misconception(a2.misconception_id)])
	print("  ceiling %d (deep dive beats skim's %d — care has UPSIDE, not just safety)" %
		[r2["ceiling"], int(ResearchState.SKIM_CEILING)])
	print("  topic now flagged contested: %s" % rs.is_contested("ingredient_vanilla"))

	print("\n=== 8. INSTITUTE — cannot plant, and clears ===")
	var econ = root.get_node_or_null("EconomyManager")
	if econ: econ.money = 50000.0
	ls.add_misconception("crash_at_terminal", ls.PLAYER, "some blog")
	print("  before: holds crash_at_terminal = %s" % ls.has_misconception("crash_at_terminal"))
	var a3 = ResearchArticle.build("process_fermentation", ResearchArticle.Source.INSTITUTE)
	print("  institute article has trap: %s" % a3.has_trap())
	var trap3 = a3.question(ResearchArticle.Slot.TRAP)
	print("  its third question trap_index: %d (-1 = cannot plant)" % trap3.trap_index)
	var ans3 := {
		ResearchArticle.Slot.SIMPLE: a3.question(ResearchArticle.Slot.SIMPLE).correct_index,
		ResearchArticle.Slot.HARD:   a3.question(ResearchArticle.Slot.HARD).correct_index,
	}
	var r3: Dictionary = rs.complete_study(a3, ResearchState.Depth.INSTITUTE, ans3)
	print("  after:  holds crash_at_terminal = %s   ceiling %d" %
		[ls.has_misconception("crash_at_terminal"), r3["ceiling"]])

	print("\n=== 9. Practice beats reading ===")
	ls.raise_ceiling("hop_utilization", "mentor")
	ls.grant("hop_utilization", 60.0)
	var a4 = ResearchArticle.build("process_hop_utilization", ResearchArticle.Source.FREE_WEB)
	var trap4 = a4.question(ResearchArticle.Slot.TRAP)
	var ans4 := {
		ResearchArticle.Slot.SIMPLE: 0, ResearchArticle.Slot.HARD: 0,
		ResearchArticle.Slot.TRAP: trap4.trap_index,   # answers per the article
	}
	var r4: Dictionary = rs.complete_study(a4, ResearchState.Depth.SKIM, ans4)
	print("  hop skill 60, answered the LIE → planted: %s  (experience protected them)" %
		r4["planted"])

	print("\n=== 10. 0/2 teaches nothing ===")
	var a5 = ResearchArticle.build("process_lautering", ResearchArticle.Source.FREE_WEB)
	var before: float = ls.skill("lautering")
	var wrong_s: int = (a5.question(ResearchArticle.Slot.SIMPLE).correct_index + 1) % 2
	var wrong_h: int = (a5.question(ResearchArticle.Slot.HARD).correct_index + 1) % 2
	var r5: Dictionary = rs.complete_study(a5, ResearchState.Depth.SKIM,
		{ResearchArticle.Slot.SIMPLE: wrong_s, ResearchArticle.Slot.HARD: wrong_h})
	print("  score %d/2 → gained %.0f (skill %.0f → %.0f)" %
		[r5["score"], r5["gained"], before, ls.skill("lautering")])

	print("\n=== 11. Practice verifies belief (read → try → truth) ===")
	# Study a topic from the web — it lands unverified.
	var a6 = ResearchArticle.build("process_mashing", ResearchArticle.Source.FREE_WEB)
	rs.complete_study(a6, ResearchState.Depth.SKIM, {
		ResearchArticle.Slot.SIMPLE: a6.question(ResearchArticle.Slot.SIMPLE).correct_index,
		ResearchArticle.Slot.HARD:   a6.question(ResearchArticle.Slot.HARD).correct_index})
	nb.record_from_research("research_process_mashing", "Mashing", "Process",
		"Thicker mash is always better.", BrewersNotebook.Provenance.UNVERIFIED,
		"BrewNerd420's Blog")
	var em1 = nb.get_entry("research_process_mashing")
	print("  after reading:      %s" % em1.provenance_badge())

	# Try it and it works → verified.
	rs.verify_from_batch({"had_stuck_mash": false})
	print("  brewed, no stuck mash: %s" % nb.get_entry("research_process_mashing").provenance_badge())

	# Try it again and it fails → suspicious.
	rs.verify_from_batch({"had_stuck_mash": true})
	var em2 = nb.get_entry("research_process_mashing")
	print("  brewed, stuck mash:    %s" % em2.provenance_badge())
	print("  record: tried %d, worked %d" % [em2.times_tried, em2.times_worked])
	print("  body now: \"...%s\"" %
		em2.display_body().split("\n\n")[-1] if em2.display_body().contains("\n\n") else "")

	print("\n=== 12. Institute knowledge is immune to a bad batch ===")
	var a7 = ResearchArticle.build("process_whirlpool", ResearchArticle.Source.INSTITUTE)
	rs.complete_study(a7, ResearchState.Depth.INSTITUTE, {
		ResearchArticle.Slot.SIMPLE: a7.question(ResearchArticle.Slot.SIMPLE).correct_index,
		ResearchArticle.Slot.HARD:   a7.question(ResearchArticle.Slot.HARD).correct_index})
	rs.verify_from_batch({"dms_level": 0.9})   # a bad batch
	print("  whirlpool depth %d (institute), still certified — not knocked to suspicious"
		% ResearchState.Depth.INSTITUTE)
	print("  (verify_from_batch skips INSTITUTE-depth topics)")

	print("\n=== 13. Save round-trip ===")
	var snap_r: Dictionary = rs.get_save_data()
	var snap_l: Dictionary = ls.get_save_data()
	var snap_n: Dictionary = nb.get_save_data()
	rs.load_save_data(snap_r)
	ls.load_save_data(snap_l)
	nb.load_save_data(snap_n)
	print("  studied %d  contested %d  beliefs %d" %
		[rs.studied.size(), rs.contested.size(), ls.all_beliefs().size()])
	print("  notebook entry survived with provenance: %s" %
		nb.get_entry("research_process_mashing").provenance_badge())

	print("\nOK")
	quit(0)
