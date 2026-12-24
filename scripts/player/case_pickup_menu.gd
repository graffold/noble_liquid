# case_pickup_menu.gd — E at a pallet of cases once you know a secret taproom: move a
# case around the brewery, take it to the trail, or put a trail case back. Before you've
# found one there's no menu, E just picks the case up (player_controller.do_case_action).
class_name CasePickupMenu
extends ForestMenuNode

var player: Node = null
var grab: Node = null    # the pallet to take a case off (null = only putting back)
var put: Dictionary = {} # TrailState.carried_list() entry that fits the pallet, or {}
var put_on: Node = null

func _ready() -> void:
	pass   # not a walk-up spot: no zone, the player opens it

func open_menu() -> void:
	super.open_menu()
	var panel: Control = _menu.get_child(1)   # a short menu: just as tall as its buttons
	panel.offset_top = 0
	panel.offset_bottom = 0

func _close() -> void:
	super._close()
	queue_free()

func _title() -> String:
	if grab == null:
		return "Put a case back?"
	var bd: Dictionary = grab.get_meta("packaged_beer_data") if grab.has_meta("packaged_beer_data") else {}
	return "Case of %s" % str(bd.get("recipe_name", "beer"))

func _subtitle() -> String:
	var ts = _ts()
	return "Carrying %d beers for the trail. On foot: 2 cases of cans, or 1 of bottles." % ts.carried_cans()

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	if grab != null:
		var pkg := str(player._case_package_type(str(grab.get("cargo_var"))))
		var full: bool = ts.carried_cans() > 0
		body.add_child(_btn("Move it", func(): _pick(player._try_grab_case), full))
		if pkg == "750ml bottle":
			body.add_child(_btn("Take it to the trail (cans and small bottles only)", func(): pass, true))
		else:
			var room: int = ts.carry_room_cases(pkg)
			body.add_child(_btn("Take it to the trail" if room > 0 else "Take it to the trail (your arms are full)",
					func(): _pick(player.take_case_to_trail.bind(grab)), room <= 0))
	if not put.is_empty():
		body.add_child(_btn("Put a case of %s back" % put.beer, func(): _pick(player.put_back_trail_case.bind(put, put_on))))

func _pick(act: Callable) -> void:
	_close()
	act.call()
