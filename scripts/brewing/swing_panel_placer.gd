# swing_panel_placer.gd
# Autoload singleton — register in Project → Project Settings → Autoload as "SwingPanelPlacer".
#
# Placement flow:
#   1. Player buys / crafts a Swing Panel from the shop.
#   2. They are now CARRYING End A.  A ghost outline follows the player.
#      Screen shows:  [Press E to place End A]  [Esc to cancel]
#   3. Player walks to the desired spot and presses E → End A snaps to player feet.
#   4. Player is now CARRYING End B (same item consumed immediately if in stock,
#      otherwise they must craft/buy a second one and it resumes).
#      Screen shows:  [Press E to place End B]  [Esc to cancel]
#   5. Player walks to the second spot and presses E → End B placed, pair_id
#      assigned to both ends, overhead pipe draws automatically.
#
#   Cancel:  Escape or right-click at any time — refunds consumed panels.
#
# ─────────────────────────────────────────────────────────────────────────────
extends Node

# ── State machine ─────────────────────────────────────────────────────────────
enum PlaceStep { IDLE, CARRY_A, CARRY_B }
var _step: PlaceStep = PlaceStep.IDLE

# ── Session data ───────────────────────────────────────────────────────────────
var _pathway_count: int      = 2
var _pending_pair_id: String = ""
var _end_a: SwingPanel       = null
var _from_shop: bool         = false   # true = bought as a pair; skip End B inv check

# ── Ghost (follows the player while carrying) ──────────────────────────────────
var _ghost: Node2D         = null
var _ghost_rect: ColorRect = null
var _ghost_lbl: Label      = null

# ── Live overhead pipe preview (shown while carrying End B) ───────────────────
var _pipe_preview: Node2D = null   # holds dash-segment Line2Ds as children

# ── HUD overlay ───────────────────────────────────────────────────────────────
var _hud: CanvasLayer = null

# ── Scene path ────────────────────────────────────────────────────────────────
const SWING_PANEL_SCENE := "res://scenes/brewing/swing_panel.tscn"

## Inventory var names keyed by pathway count
const INV_VAR := {
	2: "swing_panel_2way",
	4: "swing_panel_4way",
	8: "swing_panel_8way",
}

const FLOOR_BOUNDS := Rect2(30, 30, 950, 1150)
const MARGIN       := 10.0

# ─────────────────────────────────────────────────────────────────────────────
# Public API
# ─────────────────────────────────────────────────────────────────────────────

## Called from the computer shop when player buys a swing panel.
## Pass from_shop=true to skip the inventory check (money was already deducted).
func begin_placement(pathways: int, from_shop: bool = false) -> void:
	if _step != PlaceStep.IDLE:
		push_warning("[SwingPanelPlacer] Already placing — cancel first.")
		return
	if pathways not in INV_VAR:
		push_warning("[SwingPanelPlacer] Invalid pathway count: %d" % pathways)
		return

	if not from_shop:
		var inv  = get_node_or_null("/root/CraftingInventory")
		var vname: String = INV_VAR[pathways]
		if inv == null or inv.get_count(vname) < 1:
			_show_toast("You need a Swing Panel (%d-way) in your inventory." % pathways)
			return
		inv.remove(vname, 1)

	_pathway_count   = pathways
	_pending_pair_id = ""
	_from_shop       = from_shop
	_step            = PlaceStep.CARRY_A

	_create_ghost()
	_create_hud("End A")
	set_process(true)
	print("[SwingPanelPlacer] Carrying %d-way panel — place End A with [E]" % pathways)


## Cancel at any time — refunds items, removes any placed End A.
func cancel_placement() -> void:
	if _step == PlaceStep.IDLE:
		return

	var inv   = get_node_or_null("/root/CraftingInventory")
	var vname: String = INV_VAR.get(_pathway_count, "")

	if _end_a != null and is_instance_valid(_end_a):
		_end_a.queue_free()
		_end_a = null
		if inv and vname != "":
			inv.add(vname, 1)
	elif _step == PlaceStep.CARRY_A:
		if inv and vname != "":
			inv.add(vname, 1)

	_cleanup()
	print("[SwingPanelPlacer] Placement cancelled — items refunded.")


# ─────────────────────────────────────────────────────────────────────────────
# Process — ghost follows the player
# ─────────────────────────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	if _step == PlaceStep.IDLE:
		return
	var player := _get_player()
	if player == null:
		return
	_move_ghost(player.global_position)

	# While carrying End B, draw a live pipe preview from End A to the ghost
	if _step == PlaceStep.CARRY_B and _end_a != null and is_instance_valid(_end_a):
		_update_pipe_preview(player.global_position)


# ─────────────────────────────────────────────────────────────────────────────
# Input — E places, Escape / right-click cancels
# ─────────────────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if _step == PlaceStep.IDLE:
		return

	# E key → place at player's feet
	if event.is_action_pressed("interact"):
		var player := _get_player()
		if player == null:
			return
		var pos := player.global_position
		if _is_valid(pos):
			_confirm_step(pos)
			get_viewport().set_input_as_handled()
		else:
			_show_toast("Can't place here — too close to another object.")

	# Right-click or Escape → cancel
	elif (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_RIGHT) \
		or event.is_action_pressed("ui_cancel"):
		cancel_placement()
		get_viewport().set_input_as_handled()


# ─────────────────────────────────────────────────────────────────────────────
# Placement steps
# ─────────────────────────────────────────────────────────────────────────────

func _confirm_step(world_pos: Vector2) -> void:
	match _step:
		PlaceStep.CARRY_A:
			_place_end(world_pos, "End A")
			_pending_pair_id = "pair_%d_%d" % [randi() % 9999, Time.get_ticks_msec() % 9999]
			_end_a.pair_id    = _pending_pair_id
			_end_a.panel_name = "Swing Panel A"
			_end_a.call_deferred("_find_partner")

			# If bought from the shop the pair is included — no second inventory check.
			# If placed from crafting inventory, consume a second unit.
			if not _from_shop:
				var inv   = get_node_or_null("/root/CraftingInventory")
				var vname: String = INV_VAR.get(_pathway_count, "")
				if inv == null or inv.get_count(vname) < 1:
					_show_toast("End A placed!\nCraft another Swing Panel (%d-way) to place End B." % _pathway_count)
					_cleanup()
					return
				inv.remove(vname, 1)

			_step = PlaceStep.CARRY_B
			_update_hud("End B")
			print("[SwingPanelPlacer] End A placed at %s — now carry End B" % world_pos)

		PlaceStep.CARRY_B:
			_place_end(world_pos, "End B")
			# Find the node we just added and configure it
			var end_b: SwingPanel = get_tree().current_scene.get_node_or_null("SwingPanel_EndB_temp")
			if end_b:
				end_b.pair_id    = _pending_pair_id
				end_b.panel_name = "Swing Panel B"
				end_b.call_deferred("_find_partner")

			_show_toast("Swing Panel pair installed!\nOpen either panel to attach hoses.")
			_cleanup()
			print("[SwingPanelPlacer] End B placed at %s — pair complete." % world_pos)


func _place_end(world_pos: Vector2, label: String) -> void:
	var packed := load(SWING_PANEL_SCENE) as PackedScene
	if packed == null:
		push_error("[SwingPanelPlacer] Could not load %s" % SWING_PANEL_SCENE)
		return

	var sp := packed.instantiate() as SwingPanel
	sp.pathway_count   = _pathway_count
	sp.global_position = world_pos
	sp.name            = "SwingPanel_" + label.replace(" ", "") + "_temp"
	get_tree().current_scene.add_child(sp)

	if label == "End A":
		_end_a = sp

	print("[SwingPanelPlacer] Placed %s at %s" % [label, world_pos])


# ─────────────────────────────────────────────────────────────────────────────
# Live overhead pipe preview (CARRY_B only)
# ─────────────────────────────────────────────────────────────────────────────

## Redraws the dashed pipe preview from End A's top to the ghost's current position.
func _update_pipe_preview(ghost_world_pos: Vector2) -> void:
	# Create the container node once
	if _pipe_preview == null or not is_instance_valid(_pipe_preview):
		_pipe_preview      = Node2D.new()
		_pipe_preview.name = "PipePreview"
		_pipe_preview.z_index = 45
		get_tree().current_scene.add_child(_pipe_preview)

	# Clear previous dash segments
	for child in _pipe_preview.get_children():
		child.queue_free()

	# Approximate top-centre of each panel (frame height ≈ 37px, so half = 18.5)
	var HALF_H  := 18.5
	var a_top   := _end_a.global_position  + Vector2(0, -HALF_H)
	var b_top   := ghost_world_pos         + Vector2(0, -HALF_H)

	var total   := a_top.distance_to(b_top)
	if total < 1.0:
		return
	var dir     := (b_top - a_top).normalized()

	# ── Dashed pipe line ──────────────────────────────────────────────────────
	var dash_len := 12.0
	var gap_len  := 5.0
	var dist     := 0.0

	while dist < total:
		var seg_end := minf(dist + dash_len, total)
		var seg     := Line2D.new()
		seg.default_color = Color(0.42, 0.56, 0.50, 0.7)
		seg.width         = 3.5
		seg.add_point(a_top + dir * dist)
		seg.add_point(a_top + dir * seg_end)
		_pipe_preview.add_child(seg)
		dist += dash_len + gap_len

	# ── Hash marks to show elevation ──────────────────────────────────────────
	var hash_step := 38.0
	dist = hash_step
	while dist < total - hash_step:
		var mid  := a_top + dir * dist
		var perp := Vector2(-dir.y, dir.x)
		var tick := Line2D.new()
		tick.default_color = Color(0.30, 0.44, 0.38, 0.65)
		tick.width         = 1.2
		tick.add_point(mid + perp * 5.0 + dir * 4.0)
		tick.add_point(mid - perp * 5.0 - dir * 4.0)
		_pipe_preview.add_child(tick)
		dist += hash_step


func _destroy_pipe_preview() -> void:
	if _pipe_preview and is_instance_valid(_pipe_preview):
		_pipe_preview.queue_free()
	_pipe_preview = null


# ─────────────────────────────────────────────────────────────────────────────
# Ghost (player-following outline)
# ─────────────────────────────────────────────────────────────────────────────

func _create_ghost() -> void:
	_ghost = Node2D.new()
	_ghost.name    = "SwingPanelGhost"
	_ghost.z_index = 100

	var approx_w := _pathway_count * 10.0 + 10.0
	var approx_h := 37.0

	_ghost_rect               = ColorRect.new()
	_ghost_rect.size          = Vector2(approx_w, approx_h)
	_ghost_rect.position      = Vector2(-approx_w * 0.5, -approx_h * 0.5)
	_ghost_rect.color         = Color(0.3, 0.8, 0.3, 0.40)
	_ghost_rect.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_ghost.add_child(_ghost_rect)

	_ghost_lbl                    = Label.new()
	_ghost_lbl.text               = "End A"
	_ghost_lbl.add_theme_font_size_override("font_size", 10)
	_ghost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ghost_lbl.position           = Vector2(-approx_w * 0.5, approx_h * 0.5 + 2)
	_ghost_lbl.size               = Vector2(approx_w, 14)
	_ghost_lbl.mouse_filter       = Control.MOUSE_FILTER_IGNORE
	_ghost.add_child(_ghost_lbl)

	get_tree().current_scene.add_child(_ghost)


func _move_ghost(world_pos: Vector2) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.global_position = world_pos
	_ghost_rect.color = Color(0.3, 0.8, 0.3, 0.40) if _is_valid(world_pos) \
		else Color(0.8, 0.2, 0.2, 0.40)


# ─────────────────────────────────────────────────────────────────────────────
# HUD overlay
# ─────────────────────────────────────────────────────────────────────────────

func _create_hud(end_label: String) -> void:
	_hud       = CanvasLayer.new()
	_hud.name  = "SwingPanelPlaceHUD"
	_hud.layer = 85
	get_tree().root.add_child(_hud)

	# Outer container — anchored to bottom-centre
	var box := VBoxContainer.new()
	box.alignment            = BoxContainer.ALIGNMENT_CENTER
	box.anchor_left          = 0.5
	box.anchor_right         = 0.5
	box.anchor_top           = 1.0
	box.anchor_bottom        = 1.0
	box.offset_left          = -160
	box.offset_right         = 160
	box.offset_top           = -90
	box.offset_bottom        = -20
	box.add_theme_constant_override("separation", 6)
	_hud.add_child(box)

	# Carrying label
	var carrying := Label.new()
	carrying.name = "CarryingLabel"
	carrying.text = "Carrying: Swing Panel (%d-way) — %s" % [_pathway_count, end_label]
	carrying.add_theme_font_size_override("font_size", 13)
	carrying.add_theme_color_override("font_color", Color(1.0, 0.93, 0.7))
	carrying.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(carrying)

	# [E] button badge
	var e_row := HBoxContainer.new()
	e_row.alignment = BoxContainer.ALIGNMENT_CENTER
	e_row.add_theme_constant_override("separation", 8)

	var key_lbl := Label.new()
	key_lbl.text = "[E]"
	key_lbl.add_theme_font_size_override("font_size", 18)
	key_lbl.add_theme_color_override("font_color", Color(0.95, 0.85, 0.3))
	e_row.add_child(key_lbl)

	var action_lbl := Label.new()
	action_lbl.name = "ActionLabel"
	action_lbl.text = "Place %s" % end_label
	action_lbl.add_theme_font_size_override("font_size", 18)
	action_lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	e_row.add_child(action_lbl)
	box.add_child(e_row)

	# Cancel hint
	var cancel_lbl := Label.new()
	cancel_lbl.text = "Esc / Right-click to cancel"
	cancel_lbl.add_theme_font_size_override("font_size", 10)
	cancel_lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.45))
	cancel_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(cancel_lbl)


func _update_hud(end_label: String) -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	var box := _hud.get_child(0)
	if box == null:
		return
	var carrying := box.get_node_or_null("CarryingLabel") as Label
	if carrying:
		carrying.text = "Carrying: Swing Panel (%d-way) — %s" % [_pathway_count, end_label]
	# Update action label inside the HBoxContainer (child index 1 of box)
	if box.get_child_count() > 1:
		var e_row := box.get_child(1)
		var action := e_row.get_node_or_null("ActionLabel") as Label
		if action:
			action.text = "Place %s" % end_label
	if is_instance_valid(_ghost_lbl):
		_ghost_lbl.text = end_label


# ─────────────────────────────────────────────────────────────────────────────
# Validity
# ─────────────────────────────────────────────────────────────────────────────

func _is_valid(world_pos: Vector2) -> bool:
	var approx_w := _pathway_count * 10.0 + 10.0
	var approx_h := 37.0
	var hw := approx_w * 0.5 + MARGIN
	var hh := approx_h * 0.5 + MARGIN
	var rect := Rect2(world_pos.x - hw, world_pos.y - hh, hw * 2, hh * 2)

	if not FLOOR_BOUNDS.encloses(rect):
		return false

	var all_nodes: Array = []
	all_nodes.append_array(get_tree().get_nodes_in_group("fermentor_tanks"))
	all_nodes.append_array(get_tree().get_nodes_in_group("bright_tanks"))
	all_nodes.append_array(get_tree().get_nodes_in_group("packaging_lines"))
	all_nodes.append_array(get_tree().get_nodes_in_group("swing_panels"))

	for node in all_nodes:
		if not is_instance_valid(node):
			continue
		var vis := node.get_node_or_null("Visual") as ColorRect
		if vis == null:
			continue
		var other_hw := vis.size.x * 0.5
		var other_hh := vis.size.y * 0.5
		var other_rect := Rect2(
			node.global_position.x - other_hw,
			node.global_position.y - other_hh,
			other_hw * 2, other_hh * 2)
		if rect.intersects(other_rect):
			return false

	return true


# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────

func _get_player() -> CharacterBody2D:
	var pm := get_node_or_null("/root/PlayerMover")
	if pm:
		return pm.player as CharacterBody2D
	return null


func _cleanup() -> void:
	_step            = PlaceStep.IDLE
	_end_a           = null
	_pending_pair_id = ""
	set_process(false)
	if _ghost and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost      = null
	_ghost_rect = null
	_ghost_lbl  = null
	_destroy_pipe_preview()
	if _hud and is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null


func _show_toast(msg: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 95
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 60)
	panel.anchor_left  = 0.5;  panel.anchor_right  = 0.5
	panel.anchor_top   = 0.0;  panel.anchor_bottom = 0.0
	panel.offset_left  = -180; panel.offset_right  = 180
	panel.offset_top   = 20;   panel.offset_bottom = 100
	var lbl := Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	panel.add_child(lbl)
	layer.add_child(panel)
	get_tree().current_scene.add_child(layer)
	get_tree().create_timer(5.0).timeout.connect(func():
		if is_instance_valid(layer):
			layer.queue_free()
	)
