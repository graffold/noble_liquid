# travel_forklift.gd — the brewery forklift while it's out of the brewery
# (outside / in the cave; spawned by CaveFreight). Same driving as forklift.gd,
# but the pallet on the forks stays ON when you climb out (it's parked with the
# forklift), and E only works on the cave's Freight Lift — there's nowhere else
# to set a pallet down out here.
extends "res://scripts/logistics/forklift.gd"

func dismount() -> void:
	var keep = carried_pallet
	carried_pallet = null          # so the base dismount doesn't drop it on the ground
	super.dismount()
	carried_pallet = keep
	_remember_spot()

func interact_fork() -> void:
	var cf = get_node_or_null("/root/CaveFreight")
	if cf and cf.forklift_at_lift:
		cf.open_freight_menu()
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		if carried_pallet:
			gm.show_toast("Set this pallet down on the cave's Freight Lift — or drive it back into the brewery.", 2.5)
		else:
			gm.show_toast("Pallets come up on the Freight Lift in the cave.", 2.0)

## Remember where it's parked (CaveFreight respawns it here next visit).
func _remember_spot() -> void:
	var cf = get_node_or_null("/root/CaveFreight")
	if cf and cf.get("_forklift") == self:
		cf.forklift_pos = global_position
		cf.forklift_rot = rotation

func _exit_tree() -> void:
	_remember_spot()
