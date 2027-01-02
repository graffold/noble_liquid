# fixture_mover.gd — Autoload ("FixtureMover").
#
# Lets the player MOVE certain otherwise-fixed brewery fixtures (Grain Scale,
# Hop Scale, Malt Staging, Brewer's Desk, Parts Sink). Each fixture's E-key
# interaction opens a small Use / Move / Close menu; "Move" hands the fixture's
# root node to VesselMoveManager (ghost-drag placement). Moved positions are
# remembered and re-applied after save/load.
extends Node

## Root node names of the movable fixtures (resolved by walking up from the
## interaction Area2D that calls open_menu).
const FIXTURE_NAMES := ["GrainScale", "HopScale", "HopStagingArea", "MaltStagingArea", "BrewersDesk", "PartsSink", "OutsideTransferPanel", "WoodworkingBench", "MetalShop", "GlassStation", "CipPump", "GlassStorage", "Dishwasher", "WaterStation", "HeatExchanger", "FoldingTable", "ReleaseStation"]

## Fixtures that must end up flush against an exterior wall when moved (they
## punch through to another building — see VesselMoveManager wall_only).
const WALL_ONLY_FIXTURES := ["OutsideTransferPanel", "WaterStation"]

## fixture node name -> [x, y]. Persisted.
var _positions: Dictionary = {}
## fixture node name -> facing ("south"/"west"/"north"/"east") for RotatableFixtures. Persisted.
var _facings: Dictionary = {}
## Player-added taproom taps: [{x, y, facing, name}]. Spawned by TapLayout.ensure. Persisted.
var added_taps: Array = []
## Back-wall tap row x the added_taps were saved against (12-11: row moved
## one bay south so the player fits past it to the OPEN/CLOSED sign).
var back_tap_row_x: float = 1475.0
## Brewery bottling / canning lines: "scene.tscn:NodeName" -> {tier, x, y, valve_side}.
## Written by PackagingLine on upgrade / move / valve flip. Persisted.
var packaging_lines: Dictionary = {}
## Owned auto forklifts (AGVs): one [dock_x, dock_y] per robot. Persisted.
var agvs: Array = []
## Brewery gear set out on the floor (CellarGear): [item, x, y, flipped] each. Persisted.
var gear: Array = []
## Boxes of crowns, lids and labels for the packaging lines (SupplyRack). Persisted.
var supplies: Dictionary = {}
## Hard pipe from the cleaning pathways to the vessels (CipLines): [end, end, price, line] each. Persisted.
var cip_loops: Array = []
## The valves where they meet the vessels (CipLines): "t3 out" → {auto, open}. Persisted.
var cip_valves: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and vmm.has_signal("vessel_moved"):
		vmm.vessel_moved.connect(_on_vessel_moved)

## Open the Use / Move / Close menu for a fixture. `interaction_node` is the
## fixture's interaction Area2D; `use_action` is its normal action (weigh, open
## computer, …) called when the player picks "Use".
func open_menu(interaction_node: Node, title: String, use_action: Callable) -> void:
	var root := _resolve_root(interaction_node)
	if root == null:
		if use_action.is_valid():
			use_action.call()
		return
	if not root.is_in_group("movable_fixtures"):
		root.add_to_group("movable_fixtures")

	var layer := CanvasLayer.new()
	layer.name = "FixtureMenu"
	layer.layer = 95
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5
	panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -130; panel.offset_top = -95
	panel.offset_right = 130; panel.offset_bottom = 95
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_lbl)

	var use_btn := Button.new()
	use_btn.text = "Use"
	use_btn.custom_minimum_size = Vector2(0, 40)
	use_btn.pressed.connect(func():
		_close(layer)
		if use_action.is_valid():
			use_action.call())
	vbox.add_child(use_btn)

	var move_btn := Button.new()
	move_btn.text = "Move"
	move_btn.custom_minimum_size = Vector2(0, 40)
	move_btn.tooltip_text = ("Pick it up and place it flush against a wall"
		if str(root.name) in WALL_ONLY_FIXTURES
		else "Pick the fixture up and place it somewhere new")
	move_btn.pressed.connect(func():
		_close(layer)
		# Some fixtures can't move right now (e.g. the CIP pump while hooked to a tank).
		if root.has_method("move_block_reason"):
			var why: String = String(root.move_block_reason())
			if why != "":
				var gm = get_node_or_null("/root/GameManager")
				if gm and gm.has_method("show_toast"):
					gm.show_toast(why, 3.0)
				return
		var vmm = get_node_or_null("/root/VesselMoveManager")
		if vmm and vmm.has_method("start_move"):
			# Fixtures may be placed anywhere in the room (not just the left
			# brewery floor), so pass the full-room bounds — the crafting benches
			# live on the right side and were otherwise un-droppable there.
			var bounds: Rect2 = vmm.ROOM_BOUNDS if "ROOM_BOUNDS" in vmm else Rect2()
			vmm.start_move(root, bounds, str(root.name) in WALL_ONLY_FIXTURES))
	vbox.add_child(move_btn)

	# Pumps (the CIP cart): replace the seal / gaskets (PumpState).
	if root.has_method("open_pump_service"):
		var svc_btn := Button.new()
		svc_btn.text = "Service pump"
		svc_btn.custom_minimum_size = Vector2(0, 40)
		svc_btn.pressed.connect(func():
			_close(layer)
			root.open_pump_service())
		vbox.add_child(svc_btn)
		panel.offset_top -= 25
		panel.offset_bottom += 25

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)
	use_btn.grab_focus()

func _close(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	layer.queue_free()

## Walk up from the interaction node to the fixture root (a named Node2D).
func _resolve_root(node: Node) -> Node2D:
	var n := node
	while n != null:
		if str(n.name) in FIXTURE_NAMES and n is Node2D:
			return n
		n = n.get_parent()
	return null

func _on_vessel_moved(node: Node2D) -> void:
	if node and node.is_in_group("movable_fixtures"):
		var p: Vector2 = _save_pos(node)
		_positions[str(node.name)] = [p.x, p.y]
		if node.has_method("apply_facing"):
			node.apply_facing()   # re-pick the use side (front may now face a wall)
		if node.has_method("set_facing"):
			_facings[str(node.name)] = str(node.get("facing"))

## Re-apply saved fixture positions (call after the brewery scene loads).
func apply_layout() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	for fname in _positions:
		var n = scene.find_child(str(fname), true, false)
		if n and n is Node2D:
			var p: Array = _positions[fname]
			if p.size() >= 2:
				var v := Vector2(float(p[0]), float(p[1]))
				if _in_room(n):
					n.position = v          # taproom fixture: room-local
				else:
					n.global_position = v
	for fname in _facings:
		var r = scene.find_child(str(fname), true, false)
		if r and r.has_method("set_facing"):
			r.set_facing(str(_facings[fname]))

## Re-apply one fixture's saved spot (for fixtures that come and go).
func apply_saved_spot(n: Node2D) -> void:
	var p: Array = _positions.get(str(n.name), [])
	if p.size() >= 2:
		var v := Vector2(float(p[0]), float(p[1]))
		if _in_room(n):
			n.position = v
		else:
			n.global_position = v
	if _facings.has(str(n.name)) and n.has_method("set_facing"):
		n.set_facing(str(_facings[str(n.name)]))

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "taproom_layout_v": TAPROOM_LAYOUT_V, "positions": _positions.duplicate(true), "facings": _facings.duplicate(true), "added_taps": added_taps.duplicate(true), "back_tap_row_x": back_tap_row_x, "packaging_lines": packaging_lines.duplicate(true), "agvs": agvs.duplicate(true), "gear": gear.duplicate(true), "supplies": supplies.duplicate(true), "cip_loops": cip_loops.duplicate(true), "cip_valves": cip_valves.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	_positions = data.get("positions", {})
	_facings = data.get("facings", {})
	added_taps = data.get("added_taps", [])
	back_tap_row_x = float(data.get("back_tap_row_x", 1425.0))   # pre-12-11 saves: old row
	packaging_lines = data.get("packaging_lines", {})
	agvs = data.get("agvs", [])
	gear = data.get("gear", [])
	supplies = data.get("supplies", {})
	cip_loops = data.get("cip_loops", [])
	cip_valves = data.get("cip_valves", {})
	if int(data.get("taproom_layout_v", 1)) < TAPROOM_LAYOUT_V:
		for nm in ["GlassStorage", "Dishwasher"]:
			_positions.erase(nm)
			_facings.erase(nm)

## Taproom fixtures (glass storage, glass sink) live under the TURNED World/Taproom
## (TaproomView): their spots are saved ROOM-LOCAL — which is also what every save
## before the turn held, since the room frame is the old world frame.
func _in_room(n: Node) -> bool:
	var p := n.get_parent()
	return p != null and str(p.name) == "Taproom" and p.get_parent() != null and str(p.get_parent().name) == "World"

func _save_pos(n: Node2D) -> Vector2:
	return n.position if _in_room(n) else n.global_position

## v2 (12-03): taps moved to the east wall — the glass storage + glass sink start
## over at their new defaults (north wall / north end of the bar lane).
const TAPROOM_LAYOUT_V := 2
