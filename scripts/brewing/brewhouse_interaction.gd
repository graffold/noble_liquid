# brewhouse_interaction.gd
# Attach this to an Area2D placed over the brewhouse in the main scene.
# When the player clicks on the brewhouse (or presses E while inside it),
# we open the brewhouse menu.
#
# During an active brew, this Area2D disables itself (input_pickable = false)
# so clicks pass through to the individual vessel Area2Ds instead.
extends Area2D

@export var brewhouse_size_bbl: int = 5
@export var mill_type: String = "2-roller"

var _player_inside: bool = false
var menu_scene: PackedScene = preload("res://scenes/brewhouse_menu.tscn")

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _process(_delta: float) -> void:
	# Continuously toggle input_pickable based on brew state.
	# When a brew is active OR grain-out is pending, we turn OFF this
	# Area2D's click detection so vessel Area2Ds can receive clicks instead.
	var should_block = _is_brewing() or _is_grain_out_pending()
	if input_pickable == should_block:
		input_pickable = not should_block

	# Keep "Brewhouse" in the E-key picker while the player is inside — mid-brew
	# it now jumps to the vessel that has the beer (see interact_from_manager).
	if _player_inside:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("is_registered") and not vim.is_registered(self):
			vim.register(self, self, "Brewhouse")

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# If a hose drag is active, DON'T open the menu — the action button handles it
		var active_drag = _find_active_hose_drag()
		if active_drag != null:
			return  # Let the Attach/Drop button handle connections
		_open_menu()

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Brewhouse")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

# E-key now handled by VesselInteractionManager

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _find_active_hose_drag() != null:
		return
	if _is_brewing() or _is_grain_out_pending():
		# During a brew "Brewhouse" takes you to whichever vessel has the beer
		# in it (empty mash tun → the boil kettle / whirlpool, etc.).
		_open_active_vessel()
		return
	_open_menu()


## Open the menu of the brewhouse vessel that holds the brew right now. Wort /
## mash beats grain beats spent grain, so an emptied (or spent-grain) mash tun
## never wins over the kettle that has the beer.
func _open_active_vessel() -> bool:
	var best: Vessel = Vessel.active_brew_vessel(get_tree())
	if best == null:
		return false
	var vi = best.get_node_or_null("VesselInteraction")
	if vi and vi.has_method("_open_vessel_menu"):
		vi._open_vessel_menu()
		return true
	return false

func _open_menu() -> void:
	if GameManager.block_brewing_if_taproom():
		return   # brewhouse locked while the taproom is open
	for menu_name in ["BrewhouseMenu", "VesselMenu", "LauterFlowPanel", "FermentorMenu", "BrightTankMenu", "CipPopup", "BbtCipPopup", "TankReadsPopup", "PackagingLineMenu", "DEFilterMenu", "CentrifugeMenu", "CrossFlowMenu"]:
		if get_tree().current_scene.find_child(menu_name, true, false) != null:
			return
	# Point the shared manager at this brewhouse's size + vessels (the primary site).
	# The primary brewhouse's OWN manager (each rig brews independently).
	var _primary_site = null
	for _s in get_tree().get_nodes_in_group("brewhouse_site"):
		if _s.get("is_primary"):
			_primary_site = _s
			break
	var _mgr = _primary_site.manager() if _primary_site and _primary_site.has_method("manager") else null
	if _mgr != null and not _mgr.is_brewing:
		_mgr.size_bbl = brewhouse_size_bbl
		_mgr.vessel_count = BrewhouseLayout.count_for_size(brewhouse_size_bbl)
		_mgr.active_site = _primary_site
	var menu = menu_scene.instantiate()
	menu.brew_manager = _mgr
	menu.brewhouse_size_bbl = brewhouse_size_bbl
	menu.mill_type = mill_type
	menu.is_brewing = _mgr.is_brewing if _mgr else false
	get_tree().current_scene.add_child(menu)

func _is_brewing() -> bool:
	var bm_nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	if bm_nodes.is_empty():
		return false
	var bm = bm_nodes[0] as BrewhouseManager
	return bm != null and bm.is_brewing

func _is_grain_out_pending() -> bool:
	var bm_nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	if bm_nodes.is_empty():
		return false
	var bm = bm_nodes[0] as BrewhouseManager
	return bm != null and bm.grain_out_pending

# ─── Hose Drag Detection ──────────────────────────────────────────────

## Find any active HoseDrag in the scene.
func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

## Find the output vessel (boil kettle) that has an outlet valve.
func _find_output_valve_vessel() -> Vessel:
	var vessels = get_tree().get_nodes_in_group("vessels")
	for v in vessels:
		if v is Vessel and v.has_output_valve:
			return v
	return null

## Connect an active hose drag to the brewhouse's outlet valve.
func _connect_hose_to_outlet(hose_drag: HoseDrag) -> void:
	var vessel = _find_output_valve_vessel()
	if vessel == null:
		print("[BrewhouseInteraction] No outlet vessel found — can't connect hose")
		return
	var valve = vessel.get_node_or_null("OutputValve") as TankValve
	if valve == null:
		print("[BrewhouseInteraction] No output valve on vessel — can't connect hose")
		return
	if valve.port_connected:
		print("[BrewhouseInteraction] Outlet valve already connected")
		return
	hose_drag.complete_drag(valve, vessel)
	print("[BrewhouseInteraction] Hose connected to brewhouse outlet")
