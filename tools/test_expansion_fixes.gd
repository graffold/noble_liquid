# Regression test for two expansion bugs found by the Capacity Bot (2026-11-24):
#  1. Expansion squares built with EPOXY floor must count as epoxy for tanks
#     (SiteGrid.is_epoxy_at + VesselMoveManager._footprint_on_epoxy).
#  2. The yard corner east AND south of the building must be claimable
#     (SiteGrid._interior_edge_adjacent seam tolerance).
#   Godot --headless --path . -s res://tools/test_expansion_fixes.gd
extends SceneTree

var _f := 0
var _fails := 0

func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_fails += 1

func _process(_dt: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var sg = root.get_node("SiteGrid")
	var vmm = root.get_node("VesselMoveManager")
	sg.room_squares["brewery"] = {}
	# ── 1: epoxy on expansion squares ──
	_check(sg.claim_square("brewery", Vector2i(2, 0), "wood", "epoxy"), "claim west square (2,0) with epoxy floor")
	_check(sg.claim_square("brewery", Vector2i(2, 1), "wood", "concrete"), "claim west square (2,1) with concrete floor")
	var ep: Rect2 = sg.interior_cell_rect("brewery", Vector2i(2, 0))
	var co: Rect2 = sg.interior_cell_rect("brewery", Vector2i(2, 1))
	_check(sg.is_epoxy_at("brewery", ep.get_center()), "is_epoxy_at true on the epoxy expansion square")
	_check(not sg.is_epoxy_at("brewery", co.get_center()), "is_epoxy_at false on the concrete expansion square")
	_check(vmm._footprint_on_epoxy(sg, ep.grow(-10.0)), "tank footprint on the epoxy expansion square passes")
	_check(not vmm._footprint_on_epoxy(sg, co.grow(-10.0)), "tank footprint on the concrete expansion square fails")
	sg.set_square_material("brewery", Vector2i(2, 1), "wood", "epoxy")
	_check(vmm._footprint_on_epoxy(sg, co.grow(-10.0)), "after epoxying the concrete square, tanks pass there")
	# ── 2: SE corner (east of the building AND south of it) ──
	sg.room_squares["brewery"] = {}
	var ok_col := true
	for cy in range(-8, 4):
		ok_col = sg.claim_square("brewery", Vector2i(23, cy), "wood", "epoxy") and ok_col
	_check(ok_col, "claim the east column (23, -8..3)")
	_check(sg.claim_square("brewery", Vector2i(22, 4), "wood", "epoxy"), "claim south square (22,4)")
	_check(sg.can_claim_square("brewery", Vector2i(23, 4)), "corner square (23,4) is claimable")
	_check(sg.claim_square("brewery", Vector2i(23, 4), "wood", "epoxy"), "claim corner square (23,4)")
	var wall_between := false
	for e in sg.expansion_perimeter("brewery"):
		if e.cell == Vector2i(23, 4) and (e.dir == Vector2i(0, -1) or e.dir == Vector2i(-1, 0)):
			wall_between = true
	_check(not wall_between, "no wall between the corner and its claimed neighbours")
	sg.room_squares["brewery"] = {}
	print("RESULT: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(_fails)
	return true
