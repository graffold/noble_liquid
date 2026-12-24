# taproom_furniture_manager.gd
#
# SCALE REFERENCE (player = 28×56px = 6ft tall → 1ft ≈ 9.33px):
#   4-top table   = 3ft × 3ft  = 28×28px   (Visual offset ±14, collision 28×28)
#   High-top      = 2ft × 2ft  = 19×19px   (Visual offset ±9,  collision 19×19)
#   Booth (2-seat)= 4ft × 3ft  = 37×28px   (Visual offset ±18/±14)
#   Booth (4-seat)= 6ft × 3ft  = 56×28px   (Visual offset ±28/±14)
#   Bar seat      = 1.5ft dia  = 14×14px   (Visual offset ±7)
#
# Use these sizes when building furniture .tscn files under
# res://scenes/taproom/furniture/
# Handles buying, placing, moving, and removing taproom furniture.
# Uses the same interaction pattern as brewery equipment placement.
#
# HOW TO SET UP IN GODOT:
#   1. Add a Node2D child to the TaproomScene root. Name it "TaproomFurnitureManager".
#   2. Attach this script to it.
#   3. Create simple Sprite2D / StaticBody2D scenes for each furniture type and
#      assign them to the @export arrays below in the Inspector.
#   4. Add a CanvasLayer > Control node for the shop UI. Name it "ShopPanel".
#      Inside it: a VBoxContainer with buttons for each furniture item,
#      plus a "Pick Up / Move" toggle button.
#   5. Open the shop by pressing the shop key (Tab by default) or via a
#      "Furniture" button in the taproom HUD.
#
# PLACEMENT FLOW (same feel as brewery equipment):
#   1. Player opens shop (Tab) and clicks a furniture item.
#   2. A ghost preview follows the mouse cursor.
#   3. Left-click places it. Right-click or Esc cancels.
#   4. Placed items can be picked back up by clicking them while in MOVE mode.
#   5. Buying deducts cost from EconomyManager; picking up a placed item is free.

extends Node

# ── Furniture catalogue ──────────────────────────────────────────────────────
# Each entry: { id, display_name, cost, seats, scene_path }
const FURNITURE_CATALOGUE: Array = [
	{
		"id":           "table_4top",
		"display_name": "4-Top Table",
		"cost":         120.0,
		"seats":        4,
		"scene_path":   "res://scenes/taproom/furniture/table_4top.tscn",
	},
	{
		"id":           "chair_dining",
		"display_name": "Dining Chair",
		"cost":         30.0,
		"seats":        1,
		"scene_path":   "res://scenes/taproom/furniture/chair_dining.tscn",
	},
	{
		"id":           "table_hightop",
		"display_name": "High-Top Table",
		"cost":         95.0,
		"seats":        4,
		"scene_path":   "res://scenes/taproom/furniture/table_hightop.tscn",
	},
	{
		"id":           "bar_stool",
		"display_name": "Bar Stool",
		"cost":         45.0,
		"seats":        1,
		"scene_path":   "res://scenes/taproom/furniture/bar_stool.tscn",
	},
	{
		"id":           "booth_2",
		"display_name": "Booth (2-seat)",
		"cost":         200.0,
		"seats":        4,
		"scene_path":   "res://scenes/taproom/furniture/booth_2.tscn",
	},
	{
		"id":           "booth_4",
		"display_name": "Booth (4-seat)",
		"cost":         320.0,
		"seats":        6,
		"scene_path":   "res://scenes/taproom/furniture/booth_4.tscn",
	},
	{
		"id":           "bar_counter_seat",
		"display_name": "Bar Counter Seat",
		"cost":         55.0,
		"seats":        1,
		"scene_path":   "res://scenes/taproom/furniture/bar_counter_seat.tscn",
	},
]

# ── State ────────────────────────────────────────────────────────────────────
## All furniture nodes currently placed in the scene.
var placed_items: Array = []

## The item being dragged for placement (ghost node).
var _ghost: Node2D = null
## Catalogue entry for the item being placed.
var _pending_entry: Dictionary = {}
## True when the player is in MOVE mode (picking up an already-placed item).
var _move_mode: bool = false
## The placed item being moved.
var _moving_node: Node2D = null

# ── UI references (set up in taproom.tscn) ───────────────────────────────────
@onready var shop_panel: Control = get_node_or_null("../UI/ShopPanel")

# ─── Ready ───────────────────────────────────────────────────────────────────
func _ready() -> void:
	set_process_input(true)

# ─── Input ───────────────────────────────────────────────────────────────────
func _input(event: InputEvent) -> void:
	# Toggle shop with Tab / pad Back
	var pad_back: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK
	if (event.is_action_pressed("ui_focus_next") or pad_back) and _ghost == null:
		_toggle_shop()
		return

	# Ghost placement (pad: right stick moves it, A places, B cancels)
	if _ghost != null:
		if event is InputEventJoypadButton and event.pressed:
			if event.button_index == JOY_BUTTON_A:
				_confirm_placement(); get_viewport().set_input_as_handled()
			elif event.button_index == JOY_BUTTON_B:
				_cancel_placement(); get_viewport().set_input_as_handled()
		elif event is InputEventMouseMotion:
			_ghost.global_position = get_viewport().get_mouse_position()

		elif event is InputEventMouseButton and event.pressed and not MenuStack.pointer_over_ui():
			if event.button_index == MOUSE_BUTTON_LEFT:
				_confirm_placement()
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				_cancel_placement()

	# Move mode — pick up a placed item on click
	elif _move_mode and event is InputEventMouseButton and event.pressed and not MenuStack.pointer_over_ui():
		if event.button_index == MOUSE_BUTTON_LEFT:
			_try_pick_up_at(get_viewport().get_mouse_position())

# ─── Shop ────────────────────────────────────────────────────────────────────
func _toggle_shop() -> void:
	if shop_panel == null:
		push_warning("[TaproomFurnitureManager] ShopPanel node not found.")
		return
	shop_panel.visible = !shop_panel.visible

## Called by a shop button press.  entry_id is the "id" string from FURNITURE_CATALOGUE.
func on_shop_item_selected(entry_id: String) -> void:
	var entry = _get_catalogue_entry(entry_id)
	if entry.is_empty():
		return

	# Check player has enough money
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.money < entry["cost"]:
		print("[TaproomFurnitureManager] Not enough money for %s ($%.0f)" % [entry["display_name"], entry["cost"]])
		# TODO: show "Not enough money" flash in UI
		return

	_begin_placement(entry)
	if shop_panel:
		shop_panel.visible = false

# ─── Placement ───────────────────────────────────────────────────────────────
func _begin_placement(entry: Dictionary) -> void:
	_cancel_placement()  # clear any previous ghost
	_pending_entry = entry
	var scene: PackedScene = load(entry["scene_path"])
	if scene == null:
		push_warning("[TaproomFurnitureManager] Scene not found: %s" % entry["scene_path"])
		return
	_ghost = scene.instantiate()
	_ghost.modulate = Color(1, 1, 1, 0.5)   # semi-transparent ghost
	_ghost.global_position = get_viewport().get_mouse_position()
	add_child(_ghost)

func _confirm_placement() -> void:
	if _ghost == null:
		return
	var entry = _pending_entry

	# Charge the player
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money"):
		em.spend_money(entry["cost"])
	elif em:
		em.money -= entry["cost"]

	# Spawn the real item
	var placed_pos_desc: String = "?"
	var scene: PackedScene = load(entry["scene_path"])
	if scene:
		var item: Node2D = scene.instantiate()
		item.global_position = _ghost.global_position
		item.set_meta("furniture_id", entry["id"])
		item.set_meta("furniture_cost", entry["cost"])
		add_child(item)
		placed_items.append(item)
		placed_pos_desc = str(item.global_position)
		# Update FloorInventory seat count
		FloorInventory.place_one(entry["id"])

	_cancel_placement()
	SaveSystem.save_game()
	print("[TaproomFurnitureManager] Placed %s at %s" % [entry["display_name"], placed_pos_desc])

func _cancel_placement() -> void:
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	_pending_entry = {}

# ─── Move mode ───────────────────────────────────────────────────────────────
func toggle_move_mode() -> void:
	_move_mode = !_move_mode
	print("[TaproomFurnitureManager] Move mode: %s" % str(_move_mode))

func _try_pick_up_at(pos: Vector2) -> void:
	# Find the topmost placed item close to the click
	for item in placed_items:
		if item is Node2D and item.global_position.distance_to(pos) < 48.0:
			_moving_node = item
			placed_items.erase(item)
			# Remove from FloorInventory (goes back to storage)
			var fid = item.get_meta("furniture_id", "")
			if fid != "":
				FloorInventory.remove_one(fid)
			# Re-use ghost placement but with the existing scene
			_ghost = item
			_ghost.modulate = Color(1, 1, 1, 0.5)
			_pending_entry = _get_catalogue_entry(fid)
			# Override cost to 0 so re-placing doesn't charge again
			_pending_entry["cost"] = 0.0
			_move_mode = false
			return

# ─── Save / Load placed furniture ────────────────────────────────────────────

## Returns an array of dicts describing every placed furniture item.
## Called by SaveSystem when saving.
func get_placed_furniture_data() -> Array:
	var out: Array = []
	for item in placed_items:
		if not is_instance_valid(item):
			continue
		out.append({
			"furniture_id": item.get_meta("furniture_id", ""),
			"pos_x":        item.global_position.x,
			"pos_y":        item.global_position.y,
		})
	return out

## Spawns furniture from saved data.  Called by taproom_scene.gd on _ready.
func load_placed_furniture() -> void:
	var ss = get_node_or_null("/root/SaveSystem")
	if ss == null:
		return
	var data: Array = ss.get_pending_taproom_furniture()
	for entry_data in data:
		var fid    = entry_data.get("furniture_id", "")
		var pos    = Vector2(entry_data.get("pos_x", 0.0), entry_data.get("pos_y", 0.0))
		var entry  = _get_catalogue_entry(fid)
		if entry.is_empty():
			continue
		var scene: PackedScene = load(entry["scene_path"])
		if scene == null:
			continue
		var item: Node2D = scene.instantiate()
		item.global_position = pos
		item.set_meta("furniture_id", fid)
		item.set_meta("furniture_cost", entry["cost"])
		add_child(item)
		placed_items.append(item)
	print("[TaproomFurnitureManager] Loaded %d furniture items from save." % placed_items.size())

# ─── Helpers ─────────────────────────────────────────────────────────────────
func _get_catalogue_entry(id: String) -> Dictionary:
	for entry in FURNITURE_CATALOGUE:
		if entry["id"] == id:
			return entry
	return {}
