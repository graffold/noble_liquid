# staff_smoke.gd — headless smoke test for the staff system.
#   godot --headless -s scripts/tests/staff_smoke.gd
#
# Exercises the three formulas end to end: chemistry → cohesion → fulfilment,
# plus the lens gates. Parse checks don't cover any of this.
extends SceneTree


# _initialize(), not _init() — autoloads are added to root AFTER construction —
# and then await a frame, because absolute get_node() paths (which every
# autoload lookup uses) only resolve once the tree is active.
func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var roster = root.get_node_or_null("StaffRoster")
	var lens   = root.get_node_or_null("StaffLens")
	var learn  = root.get_node_or_null("LearningSystem")
	if roster == null or lens == null or learn == null:
		push_error("autoloads missing")
		quit(1)
		return

	print("=== 1. Day-one visibility (Management 0) ===")
	var casual = roster.generate_candidate(Employee.Archetype.GRINDER)
	casual.employee_name = "Hal Crowe"
	roster.hire(casual)
	_show_gates(lens, casual.id)

	print("\n=== 2. Chemistry: two headstrong workers ===")
	var climber = roster.generate_candidate(Employee.Archetype.CLIMBER)
	climber.employee_name = "Ruthie Vann"
	var tech = roster.generate_candidate(Employee.Archetype.TECHNICIAN)
	tech.employee_name = "Marta Oyelaran"
	tech.ego = 70.0   # force the ego collision case
	roster.hire(climber)
	roster.hire(tech)
	var t = roster.create_team(Team.Kind.CELLAR, "Cellar")
	roster.assign_to_team(climber.id, t.id)
	roster.assign_to_team(tech.id, t.id)
	roster.promote_lead(t.id, tech.id)

	print("  Climber ego %.0f / Technician ego %.0f" % [climber.ego, tech.ego])
	print("  lead fit (Technician on Cellar): %.2f" % roster._lead_fit(tech, t))

	print("\n=== 3. Thirty days ===")
	# Fund payroll — unpaid staff lose 20 fulfilment/day, which would swamp
	# everything else being measured here.
	var econ = root.get_node_or_null("EconomyManager")
	if econ:
		econ.money = 500000.0
	# StaffRoster reads the calendar from TimeManager; tick_day() alone does
	# not advance it, so notice countdowns would never mature.
	var tm = root.get_node_or_null("TimeManager")
	for i in 30:
		if tm:
			tm.day = (i % 28) + 1
			tm.month = 1 + int(i / 28)
		roster.tick_day()
	var rel = roster.relationship(climber.id, tech.id)
	print("  chemistry        %+.1f  (discovered: %s)" % [rel.value, rel.discovered])
	print("  cohesion         %.1f  %s" % [t.cohesion, Team.cohesion_label(t.cohesion_state())])
	print("  Climber          %.1f  %s" % [climber.fulfillment, Employee.stage_label(climber.stage())])
	print("  Technician       %.1f  %s" % [tech.fulfillment, Employee.stage_label(tech.stage())])
	print("  Casual (grinder) %.1f  %s   ← low ambition should stay content" %
		[casual.fulfillment, Employee.stage_label(casual.stage())])

	var parts = roster.fulfil_parts_for(climber)
	print("  Climber parts: growth %.2f  util %.2f  variety %.2f  chem %.2f" %
		[parts["growth"], parts["utilization"], parts["variety"], parts["chemistry"]])
	print("  Climber wants: %s" % roster.primary_want(climber)["text"])

	print("\n=== 4. Distortion at Management 0 vs 80 ===")
	learn.discover("first_mood_event")
	learn.discover("learned:growth")
	print("  mgmt   0 → mood '%s' (truth '%s')" %
		[lens.read("mood_word", climber.id).value, lens.read("mood_word", climber.id).truth])
	print("  mgmt   0 → preview available: %s" % lens.can_preview())
	learn.raise_ceiling("management", "mentor")
	learn.grant("management", 80.0)
	print("  mgmt  80 → mood '%s' (truth '%s')" %
		[lens.read("mood_word", climber.id).value, lens.read("mood_word", climber.id).truth])
	print("  mgmt  80 → preview available: %s" % lens.can_preview())
	print("  mgmt  80 → max staff %d, lead slots %d" %
		[roster.max_staff(), roster.max_lead_slots()])
	_show_gates(lens, casual.id)

	print("\n=== 5. Preview ===")
	for line in lens.preview_promotion(t.id, climber.id):
		print("  %s %s" % ["✓" if line["good"] else "✖", line["text"]])

	print("\n=== 6. Does distortion actually fire? ===")
	# The seed is (subject, field, day), so sampling one day proves nothing.
	# Walk 60 days at each skill level and count misreadings.
	for mgmt in [0.0, 45.0, 80.0]:
		learn._skills["player"]["management"] = mgmt
		var wrong := 0
		var optimistic := 0
		for d in 60:
			if tm:
				tm.day = (d % 28) + 1
				tm.month = 1 + int(d / 28)
			var rd = lens.read("mood_word", climber.id)
			if rd.visible and not rd.accurate:
				wrong += 1
				# MOOD_BANDS is ordered worst→best, so a later index reads better.
				if lens.MOOD_BANDS.find(str(rd.value)) > lens.MOOD_BANDS.find(str(rd.truth)):
					optimistic += 1
		print("  mgmt %2d → %2d/60 misread, %d of them optimistic" %
			[int(mgmt), wrong, optimistic])

	print("\n=== 7. Departure, cascade and alumni ===")
	learn._skills["player"]["management"] = 80.0
	var before_casual: float = casual.fulfillment
	var before_tech: float = tech.fulfillment
	roster.author_relationship(climber.id, tech.id, 60.0, "old friends")
	roster.author_relationship(climber.id, casual.id, 40.0, "drinking buddies")
	roster.depart(climber.id, "growth")
	print("  roster now %d  alumni %d" % [roster.all_employees().size(), roster.alumni.size()])
	var al: Dictionary = roster.alumni[0]
	print("  alumnus '%s' reason '%s' founds_brewery %s" %
		[al["employee_name"], al["reason"], al["founds_brewery"]])
	print("  cascade → Technician %.1f → %.1f   Casual %.1f → %.1f" %
		[before_tech, tech.fulfillment, before_casual, casual.fulfillment])
	print("  management XP banked from the loss: %.1f" % learn.skill("management"))
	print("  growth diagnosis now unlocked: %s" % learn.knows("learned:growth"))

	print("\n=== 8. Save round-trip ===")
	var snap = roster.get_save_data()
	roster.load_save_data(snap)
	print("  employees %d  teams %d  relationships %d  alumni %d" %
		[roster.all_employees().size(), roster.all_teams().size(),
		 roster.relationships.size(), roster.alumni.size()])

	print("\nOK")
	quit(0)


func _show_gates(lens, eid: String) -> void:
	var fields := ["name", "wage", "assignment", "mood_word", "fulfil_growth",
		"archetype", "personality", "skill_current", "talent_cap", "wants_line"]
	var visible := []
	for f in fields:
		var ctx := {}
		if f == "personality": ctx = {"axis": "drive"}
		if f in ["skill_current", "talent_cap"]: ctx = {"skill": "fermentation"}
		if lens.read(f, eid, ctx).visible:
			visible.append(f)
	print("  visible: %s" % ", ".join(visible))
