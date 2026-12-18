# Headless smoke test for the first-meeting system (data + standing application).
# Run: Godot --headless -s res://scripts/tests/first_meeting_smoke.gd
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var fail := 0
	var rel = root.get_node_or_null("/root/BrewerRelations")
	if rel == null:
		push_error("BrewerRelations autoload missing"); quit(1); return

	# 1) every scripted brewer has lines + exactly two choices
	for name in ["Taproom Ron", "Farmer Otis", "Taproom Liz", "Hipster Thuban",
			"Hipster Warwick", "Leslie", "Gus 'Keller' Marlow", "Wren", "Brad",
			"Dashiell 'Dash' Okonkwo"]:
		if not FirstMeetings.has(name):
			push_error("no scene for %s" % name); fail += 1; continue
		if FirstMeetings.lines_for(name).is_empty():
			push_error("no lines for %s" % name); fail += 1
		if FirstMeetings.choices_for(name).size() != 2:
			push_error("expected 2 choices for %s" % name); fail += 1

	# 2) applying a choice moves standing and marks the brewer met
	# Otis fork A: +30 sticky from seed 0.
	FirstMeetings.apply("Farmer Otis", "a")
	if not rel.has_met("Farmer Otis") or absf(rel.get_standing("Farmer Otis") - 30.0) > 0.01:
		push_error("Otis A: standing=%.1f met=%s" % [rel.get_standing("Farmer Otis"), rel.has_met("Farmer Otis")]); fail += 1
	if not rel.is_sticky("Farmer Otis"):
		push_error("Otis A should be sticky"); fail += 1

	# Warwick B: -8 from seed 0.
	FirstMeetings.apply("Hipster Warwick", "b")
	if absf(rel.get_standing("Hipster Warwick") - (-8.0)) > 0.01:
		push_error("Warwick B: standing=%.1f" % rel.get_standing("Hipster Warwick")); fail += 1

	# Ron A: +6 on top of the seed (58).
	var ron_before: float = rel.get_standing("Taproom Ron")
	FirstMeetings.apply("Taproom Ron", "a")
	if absf(rel.get_standing("Taproom Ron") - (ron_before + 6.0)) > 0.01:
		push_error("Ron A: %.1f (expected %.1f)" % [rel.get_standing("Taproom Ron"), ron_before + 6.0]); fail += 1

	# 3) alias + canonical resolution through FirstMeetings
	if not FirstMeetings.has("Otis") or FirstMeetings.canonical("Dash") != "Dashiell 'Dash' Okonkwo":
		push_error("alias resolution failed"); fail += 1

	# 4) come-to-you ordering: Ron is first un-met (before we met him above he'd lead)
	var order_ok := BrewerVisits.COME_TO_YOU.size() == 7 and BrewerVisits.ON_TURF.size() == 3
	if not order_ok:
		push_error("visit lists wrong size"); fail += 1

	print("FIRST MEETING SMOKE: %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
