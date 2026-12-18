# hiring_smoke.gd — headless smoke test for postings, interviews and the bank.
#   godot --headless -s scripts/tests/hiring_smoke.gd
extends SceneTree


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var hs = root.get_node_or_null("HiringState")
	var ls = root.get_node_or_null("LearningSystem")
	var roster = root.get_node_or_null("StaffRoster")
	var lens = root.get_node_or_null("StaffLens")
	var tm = root.get_node_or_null("TimeManager")
	var econ = root.get_node_or_null("EconomyManager")
	if hs == null or ls == null or roster == null or lens == null:
		push_error("autoloads missing")
		quit(1)
		return
	if econ: econ.money = 100000.0

	print("=== 1. Titles narrow the roll, they don't improve it ===")
	for title_id in ["brewery_help", "cellar_tech"]:
		var title = JobBoardDatabase.get_title(title_id)
		var cellar_peaks := 0
		var total_talent := 0.0
		for i in 40:
			var arch: int = -1
			if not title.archetypes.is_empty():
				arch = int(title.archetypes[i % title.archetypes.size()])
			var p: Employee = roster.generate_candidate(arch, 1000 + i, title.tracks)
			if p.best_track() == "cellar":
				cellar_peaks += 1
			total_talent += p.best_talent()
		print("  %-14s %2d/40 peak in cellar   avg best talent %.0f" %
			[title_id, cellar_peaks, total_talent / 40.0])

	print("\n=== 2. Post a job, wait out the lead time ===")
	var res: Dictionary = hs.post_job("cellar_tech", "trade_board")
	print("  posted: %s  ready on day %d (today %d)" %
		[res["ok"], res["ready_day"], tm.total_day_count()])
	var pid: String = res["posting_id"]
	hs.tick_day()
	print("  applicants before lead time: %d" % hs.get_posting(pid).applicants.size())
	for d in 3:
		tm.day += 1
		hs.tick_day()
	var post = hs.get_posting(pid)
	print("  applicants after: %d" % post.applicants.size())

	print("\n=== 3. Level gating by Management ===")
	for m in [0.0, 30.0, 60.0]:
		ls._skills["player"] = ls._skills.get("player", {})
		ls._skills["player"]["management"] = m
		print("  mgmt %2d → max question level %d" %
			[int(m), InterviewDatabase.max_level_for(m)])

	print("\n=== 4. Interview: L1 whiffs, L2 reads, L3 double-reads ===")
	ls._skills["player"]["management"] = 60.0
	hs.schedule_interview(pid, tm.total_day_count(), tm.hour, HiringState.LENGTH_LONG)
	var c: Candidate = post.applicants[0]
	print("  candidate: %s (%s)" % [c.person.employee_name,
		Employee.archetype_label(c.person.archetype)])
	print("  TRUTH → pace %.0f  direction %.0f  ambition %.0f  ethic %.0f" %
		[c.person.drive, c.person.ego, c.person.ambition, c.person.reliability])

	var whiffs := 0
	for probe in [InterviewDatabase.Probe.PACE, InterviewDatabase.Probe.DIRECTION]:
		var r: Dictionary = hs.ask(pid, 0, probe, 1)
		if bool(r.get("whiffed", false)):
			whiffs += 1
			print("  [L1 %s] whiffed — learned nothing" % InterviewDatabase.probe_label(probe))
		else:
			for rd in (r["reads"] as Array):
				print("  [L1 %s] %s" % [InterviewDatabase.probe_label(probe), rd["text"]])

	var r2: Dictionary = hs.ask(pid, 0, InterviewDatabase.Probe.AMBITION, 2)
	for rd in (r2["reads"] as Array):
		print("  [L2 Ambition] %s" % rd["text"])
	var r3: Dictionary = hs.ask(pid, 0, InterviewDatabase.Probe.TEAM, 3)
	print("  [L3 Team] returned %d reads (target + adjacent)" % (r3["reads"] as Array).size())
	for rd in (r3["reads"] as Array):
		print("      %s" % rd["text"])

	print("\n=== 5. They oversell experience; the L3 test catches it ===")
	var track: String = c.headline_track()
	print("  real %s talent: %.0f   claimed: %.0f   inflation: +%.0f" %
		[track, c.person.talent[track], c.claimed_talent[track], c.inflation_on(track)])
	var rc: Dictionary = hs.ask(pid, 0, InterviewDatabase.Probe.EXPERIENCE, 2)
	print("  [L2 Experience] %s" % (rc["reads"] as Array)[0]["text"])
	var rr: Dictionary = hs.ask(pid, 0, InterviewDatabase.Probe.EXPERIENCE, 3)
	print("  [L3 Experience] %s" % (rr["reads"] as Array)[0]["text"])
	print("  recorded as verified: %s" % (rr["reads"] as Array)[0]["verified"])

	print("\n=== 6. Slots run out ===")
	print("  used %d of %d" % [c.slots_used, post.interview_slots])
	var over := 0
	for i in 8:
		var rx: Dictionary = hs.ask(pid, 0, InterviewDatabase.Probe.METHOD, 2)
		if not bool(rx.get("ok", false)):
			over += 1
	print("  further asks refused: %d  (\"%s\")" % [over, "out of time / already covered"])

	print("\n=== 7. Hire — the interview survives ===")
	ls._skills["player"]["management"] = 0.0   # blind manager
	var hired: Dictionary = hs.hire(pid, 0)
	var eid: String = hired["employee_id"]
	print("  hired %s" % eid)
	print("  mgmt 0, personality normally gated at 55:")
	for axis in ["ambition", "sociability", "drive"]:
		var rd = lens.read("personality", eid, {"axis": axis})
		var known: bool = hs.knows_from_interview(eid, axis)
		print("    %-12s visible: %-5s  from interview: %s  %s" %
			[axis, rd.visible, known, rd.text if rd.visible else ""])

	print("\n=== 8. Recruiter pre-verifies claims ===")
	var r4: Dictionary = hs.post_job("brewer", "recruiter")
	var pid2: String = r4["posting_id"]
	for d in 8:
		tm.day = (tm.day % 28) + 1
		if tm.day == 1: tm.month += 1
		hs.tick_day()
	var post2 = hs.get_posting(pid2)
	if post2.applicants.is_empty():
		print("  no applicants yet")
	else:
		var c2: Candidate = post2.applicants[0]
		var t2: String = c2.headline_track()
		print("  %s — inflation on %s: %.0f (0 = pre-checked)" %
			[c2.person.employee_name, t2, c2.inflation_on(t2)])
		print("  talent already known without asking: %s" % c2.has_read("talent_" + t2))

	print("\n=== 9. On file for 6 months ===")
	if not post2.applicants.is_empty():
		hs.keep_on_file(pid2, 0)
	print("  on file: %d" % hs.on_file.size())
	if hs.on_file.size() > 0:
		var f: Candidate = hs.on_file[0]
		print("  %s — %d days left" % [f.person.employee_name,
			f.days_left_on_file(tm.total_day_count())])
		# Jump past expiry.
		tm.year += 2
		hs.tick_day()
		print("  after 2 years → on file: %d (expired out)" % hs.on_file.size())

	print("\n=== 10. Brew-day collision ===")
	# Patience spread — the people worth hiring are the ones who won't wait.
	print("  patience by archetype:")
	for arch in [Employee.Archetype.GRINDER, Employee.Archetype.TECHNICIAN,
			Employee.Archetype.OLD_HAND, Employee.Archetype.CLIMBER,
			Employee.Archetype.PRODIGY]:
		var pr: Employee = roster.generate_candidate(arch, 500 + arch)
		var cc := Candidate.create(pr, "", "", 0)
		print("    %-16s rel %2.0f ego %2.0f amb %2.0f → waits %.2fh" %
			[Employee.archetype_label(arch), pr.reliability, pr.ego,
			 pr.ambition, cc.patience_hours()])

	print("  hour forecast on a planned brew day:")
	for h in [7, 9, 11, 13, 15, 17]:
		var f: Dictionary = PlayerAvailability.forecast_for_hour(h)
		print("    %02d:00  %-24s (%s)" % [h,
			PlayerAvailability.state_label(int(f["state"])), f["what"]])

	# Simulate: candidates arrive while the player is locked in a mash-in.
	var r5: Dictionary = hs.post_job("brewery_help", "notice_board")
	var pid3: String = r5["posting_id"]
	tm.day += 2
	hs.tick_day()
	var post3 = hs.get_posting(pid3)
	print("  applicants: %d" % post3.applicants.size())
	hs.schedule_interview(pid3, tm.total_day_count(), 8, HiringState.LENGTH_SHORT)

	# PlayerAvailability resolves the brewhouse through current_scene, which a
	# -s harness doesn't have. Stand one up so the collision path is real.
	ls._skills["player"]["management"] = 60.0
	var scene := Node.new()
	scene.name = "TestScene"
	root.add_child(scene)
	current_scene = scene
	var fake := Node.new()
	fake.name = "BrewhouseManager"
	fake.set_script(load("res://scripts/brewing/brewhouse_manager.gd"))
	scene.add_child(fake)
	fake.is_brewing = true
	fake.current_step = 1          # MASH_IN — locked
	print("  blocked while mashing in: \"%s\"" % hs.interview_blocked(pid3))
	var refused: Dictionary = hs.ask(pid3, 0, InterviewDatabase.Probe.PACE, 2)
	print("  ask refused: %s — \"%s\"" %
		[not bool(refused.get("ok", true)), refused.get("reason", "")])

	# Let hours pass while the player's hands are full.
	var before_n: int = post3.applicants.size()
	var names_before := []
	for c3 in post3.applicants:
		names_before.append("%s(%.1fh)" % [(c3 as Candidate).person.employee_name,
			(c3 as Candidate).patience_hours()])
	print("  waiting: %s" % ", ".join(names_before))
	for h in 3:
		tm.hour += 1
		hs._on_hour_changed(tm.hour)
	print("  after 3 hours locked: %d of %d still there" %
		[post3.applicants.size(), before_n])

	# Now free the player and confirm the interview runs, distracted or not.
	fake.current_step = 5          # BOIL — tethered
	print("  during the boil → blocked: \"%s\"  attention penalty x%.1f" %
		[hs.interview_blocked(pid3), hs.attention_penalty()])
	if post3.applicants.size() > 0:
		var rb: Dictionary = hs.ask(pid3, 0, InterviewDatabase.Probe.AMBITION, 2)
		if bool(rb.get("ok", false)):
			print("  [L2 Ambition through the boil] %s  distracted=%s" %
				[(rb["reads"] as Array)[0]["text"], rb.get("distracted", false)])

	print("\n=== 11. Save round-trip ===")
	var snap: Dictionary = hs.get_save_data()
	hs.load_save_data(snap)
	print("  postings %d  on_file %d  interview records %d" %
		[hs.postings.size(), hs.on_file.size(), hs._interview_records.size()])

	print("\nOK")
	quit(0)
