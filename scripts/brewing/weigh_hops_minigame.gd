# weigh_hops_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Hop-weighing mini-game for Liquid Bliss brew day.
#
# FLOW:
#   1. Player sees a clickable list of all hop additions (left side).
#   2. Click a hop to start weighing it on the scale.
#   3. Hold pour (button or E), adjust flow with W/S keys.
#   4. Release to stop — see accuracy grade + color-changing bucket.
#   5. Click "Confirm" to lock in and move to next hop.
#   6. Clicking a greyed-out hop asks "Throw out & reweigh?" confirmation.
#   7. Player can weigh in any order. "Done" button appears when all weighed.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name WeighHopsMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal hop_addition_complete(hop_name: String, accuracy: float)
signal all_hops_weighed(average_accuracy: float)

# ─── Constants ───────────────────────────────────────────────────────────────

const BAG_WEIGHT_LBS: float    = 11.0   # each hop bag is 11 lbs
const BUCKET_CAPACITY: float   = 11.0   # lbs max on the scale
const PERFECT_TOLERANCE: float = 0.05   # lbs (~0.8 oz)
const GOOD_TOLERANCE: float    = 0.2    # lbs (~3.2 oz)
const MAX_PENALTY_LBS: float   = 0.75   # lbs — beyond this = 0% accuracy

const POUR_SPEED_BASE: float  = 1.5     # lbs/sec default
const POUR_SPEED_MIN: float   = 0.3     # lbs/sec minimum
const POUR_SPEED_MAX: float   = 5.0     # lbs/sec maximum
const FLOW_CHANGE_RATE: float = 2.5     # how fast W/S adjusts per second
const AUTO_NEXT_DELAY: float = 1.0      # seconds the score shows before the next hop starts

## BrewBoil (brew-day hops) / CellarDryHop (dry hop) Speed skill tree:
## pouring fast normally risks overshooting the target — this doesn't raise
## the pour ceiling, it forgives some of that miss so a fast, skilled pour
## still grades "correct(ish)" instead of "way off," saving real time. A
## slow/normal-speed pour is completely unaffected either way.
func _speed_forgiveness_mult(pour_speed: float) -> float:
	var tree_key: String = "CellarDryHop" if _weigh_mode == WeighMode.DRY_HOP else "BrewBoil"
	var speed_pct: float = SkillTreeDatabase.max_effect(tree_key, "SPEED", "percent", SkillTreeProgress.unlocked)
	if speed_pct <= 0.0:
		return 1.0
	var fast_frac: float = clampf((pour_speed - POUR_SPEED_BASE) / (POUR_SPEED_MAX - POUR_SPEED_BASE), 0.0, 1.0)
	return 1.0 - (speed_pct / 100.0) * fast_frac

# ─── Mode ────────────────────────────────────────────────────────────────────

## Which subset of hops we're weighing.
enum WeighMode { BREW, DRY_HOP }

# ─── State ───────────────────────────────────────────────────────────────────

enum Phase { IDLE, BAGS, SCALE_POUR, DONE_WAIT }

var _phase: int = Phase.IDLE
var _weigh_mode: int = WeighMode.BREW

var _hop_queue: Array = []         # Array of { "hop": String, "oz": float, "timing": String }
var _status: Array = []            # Per-hop: { "weighed": bool, "accuracy": float }
var _recipe_name: String = ""      # name of the recipe being weighed

var _active_index: int = -1

var _current_hop_name: String = ""
var _current_target_lbs: float = 0.0
var _current_timing: String = ""
var _current_inventory_var: String = ""
var _current_lbs: float = 0.0
# Source the current hop is being weighed from + the whole-cone auto-math.
var _current_base_lbs: float = 0.0     # recipe amount (pellet basis, before penalty)
var _current_source: String = "purchased"   # "purchased" | "supplier" | "home" | "extract"
# Whole hop bill: oz-weighted hop grade + crop age, and whether any came off the
# farm. Rides into WeighedBatches → the brew → BeerQualityCalculator (hop_adj,
# hop_age_months).
var _hop_q_oz: float = 0.0
var _hop_age_oz: float = 0.0
var _hop_oz: float = 0.0
var _used_homegrown: bool = false
# DRY_HOP mode doesn't take hops from stock at the scale: it records each hop +
# the exact source picked into a lot, and the FV pulls them when they go in.
# [{ hop, var, kind, form, star, oz }]
var _dry_lines: Array = []
var _current_form: String = "pellet"         # "pellet" | "whole_cone" | "extract"
var _current_star: int = 0
var _source_dialog: CanvasLayer = null
# CO₂ extract used for bittering this session: sum of the PELLET-basis boil oz it
# replaced (near-massless in the kettle → removed from hop load at brew start).
var _extract_bitter_oz: float = 0.0

# Whole cone brews at lower utilization, so you need MORE for the same result.
# Hopping knowledge lowers this (Phase 2). 0.15 = 15% more.
const WHOLE_CONE_PENALTY: float = 0.15
var _pouring: bool = false
var _pour_button_held: bool = false
var _current_pour_speed: float = POUR_SPEED_BASE

# Bag-moving state (for hops > 11 lbs)
var _bags_needed: int = 0
var _bags_moved: int = 0
var _remaining_to_weigh: float = 0.0
var _weighed_so_far: float = 0.0
var _current_fill_scores: Array = []

# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _hop_list: ItemList
var _right_vbox: VBoxContainer

var scale_bar: ProgressBar
var target_label: Label
var weight_label: Label
var hop_name_label: Label
var timing_label: Label
var phase_label: Label
var instruction_label: Label
var bags_label: Label
var bucket_label: Label
var pour_button: Button
var confirm_button: Button
var dump_button: Button
var bag_move_button: Button
var accuracy_label: Label
var close_button: Button
var finish_button: Button
var target_marker: Label
## Red line drawn ON the scale bar at the target weight.
var _target_line: Control
var flow_label: Label
var panel: PanelContainer

# Tick marks below the scale bar
var _tick_container: Control
var _tick_labels: Array = []

# Bag tilt visual
var _bag_visual_container: Control
var _bag_rect: ColorRect
var _bag_degree_label: Label
var _bag_tilt_angle: float = 10.0

# Bucket visual
var _bucket_outer: ColorRect
var _bucket_inner: ColorRect
var _bucket_fill: ColorRect
var _bucket_fill_max_h: float = 38.0

var _confirm_overlay: CanvasLayer = null

# ─── READY ───────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()

func _build_ui() -> void:
	# Dimmed background
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	# Centered panel
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 500)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -350
	panel.offset_top    = -250
	panel.offset_right  = 350
	panel.offset_bottom = 250
	add_child(panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 8)
	panel.add_child(outer_vbox)

	# Title
	var title := Label.new()
	title.text = "HOP WEIGHING"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	# Split: hop list on left, weighing on right
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	outer_vbox.add_child(split)

	# ── Left: hop list ──
	var left_vbox := VBoxContainer.new()
	left_vbox.custom_minimum_size = Vector2(240, 0)
	split.add_child(left_vbox)

	var list_title := Label.new()
	list_title.text = "Hop Bill — click to weigh:"
	list_title.add_theme_font_size_override("font_size", 14)
	left_vbox.add_child(list_title)

	_hop_list = ItemList.new()
	_hop_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Mouse click picks a hop at once; D-pad / stick only moves the highlight
	# (stepping past a weighed hop used to pop Reweigh); A / Enter picks it.
	_hop_list.item_selected.connect(func(i: int):
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_on_hop_selected(i))
	_hop_list.item_activated.connect(_on_hop_selected)
	left_vbox.add_child(_hop_list)

	# ── Right: weighing area ──
	_right_vbox = VBoxContainer.new()
	_right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_vbox.add_theme_constant_override("separation", 8)
	split.add_child(_right_vbox)

	# Hop name
	hop_name_label = Label.new()
	hop_name_label.text = "Select a hop from the list"
	hop_name_label.add_theme_font_size_override("font_size", 18)
	hop_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(hop_name_label)

	# Timing label
	timing_label = Label.new()
	timing_label.text = ""
	timing_label.add_theme_font_size_override("font_size", 13)
	timing_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.5))
	timing_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(timing_label)

	# Phase
	phase_label = Label.new()
	phase_label.text = ""
	phase_label.add_theme_font_size_override("font_size", 14)
	phase_label.add_theme_color_override("font_color", Color(0.5, 0.85, 0.6))
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(phase_label)

	# Bags label (shows bag count during bag phase)
	bags_label = Label.new()
	bags_label.text = ""
	bags_label.add_theme_font_size_override("font_size", 15)
	bags_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(bags_label)

	# Bag move button
	bag_move_button = Button.new()
	bag_move_button.text = "Move Bag to Scale"
	bag_move_button.custom_minimum_size = Vector2(200, 44)
	bag_move_button.visible = false
	bag_move_button.pressed.connect(_on_bag_move_pressed)
	_right_vbox.add_child(bag_move_button)

	# Bucket label (multi-fill notice)
	bucket_label = Label.new()
	bucket_label.text = ""
	bucket_label.add_theme_font_size_override("font_size", 13)
	bucket_label.add_theme_color_override("font_color", Color(0.7, 0.8, 0.6))
	bucket_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bucket_label.visible = false
	_right_vbox.add_child(bucket_label)

	# Target
	target_label = Label.new()
	target_label.text = ""
	target_label.add_theme_font_size_override("font_size", 15)
	target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(target_label)

	# Scale bar
	scale_bar = ProgressBar.new()
	scale_bar.custom_minimum_size = Vector2(0, 32)
	scale_bar.max_value = 10.0
	scale_bar.value = 0.0
	scale_bar.visible = false
	scale_bar.show_percentage = false
	_right_vbox.add_child(scale_bar)
	_target_line = WeighGrainMinigame._make_target_line()
	scale_bar.add_child(_target_line)

	# Tick mark container (sits below the scale bar)
	# Ticks are created dynamically in _enter_scale_phase based on the target oz
	_tick_container = Control.new()
	_tick_container.custom_minimum_size = Vector2(0, 30)
	_tick_container.visible = false
	_right_vbox.add_child(_tick_container)

	# Target marker
	target_marker = Label.new()
	target_marker.text = ""
	target_marker.add_theme_font_size_override("font_size", 14)
	target_marker.add_theme_color_override("font_color", Color(0.9, 0.2, 0.15))
	target_marker.visible = false
	_right_vbox.add_child(target_marker)

	# Weight readout
	weight_label = Label.new()
	weight_label.text = "0.00 lbs"
	weight_label.add_theme_font_size_override("font_size", 24)
	weight_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	weight_label.visible = false
	_right_vbox.add_child(weight_label)

	# Instruction
	instruction_label = Label.new()
	instruction_label.text = ""
	instruction_label.add_theme_font_size_override("font_size", 14)
	instruction_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instruction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_right_vbox.add_child(instruction_label)

	# Accuracy
	accuracy_label = Label.new()
	accuracy_label.text = ""
	accuracy_label.add_theme_font_size_override("font_size", 16)
	accuracy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	accuracy_label.visible = false
	_right_vbox.add_child(accuracy_label)

	# ── Bag + Bucket tilt visual ──
	_bag_visual_container = Control.new()
	_bag_visual_container.custom_minimum_size = Vector2(0, 130)
	_bag_visual_container.visible = false
	_right_vbox.add_child(_bag_visual_container)

	# The bag rectangle — pivots from the bottom-LEFT (the pouring spout)
	_bag_rect = ColorRect.new()
	_bag_rect.color = Color(0.35, 0.50, 0.30)  # green hop bag
	_bag_rect.custom_minimum_size = Vector2(120, 36)
	_bag_rect.size = Vector2(120, 36)
	_bag_rect.position = Vector2(120, 30)
	_bag_rect.pivot_offset = Vector2(0, 36)  # pivot at bottom-left (spout)
	_bag_visual_container.add_child(_bag_rect)

	# Bucket — sits below the bag's spout (left side)
	_bucket_outer = ColorRect.new()
	_bucket_outer.color = Color(0.4, 0.4, 0.45)  # steel gray
	_bucket_outer.position = Vector2(95, 70)
	_bucket_outer.size = Vector2(56, 48)
	_bucket_outer.custom_minimum_size = Vector2(56, 48)
	_bag_visual_container.add_child(_bucket_outer)

	# Bucket inner (dark interior)
	_bucket_inner = ColorRect.new()
	_bucket_inner.color = Color(0.12, 0.11, 0.1)
	_bucket_inner.position = Vector2(99, 74)
	_bucket_inner.size = Vector2(48, 44)
	_bucket_inner.custom_minimum_size = Vector2(48, 44)
	_bag_visual_container.add_child(_bucket_inner)

	# Bucket fill — hops rising from the bottom of the bucket interior
	_bucket_fill = ColorRect.new()
	_bucket_fill.color = Color(0.45, 0.65, 0.25)  # green hop color
	_bucket_fill.position = Vector2(99, 118)  # starts at the bottom
	_bucket_fill.size = Vector2(48, 0)  # starts empty
	_bucket_fill.custom_minimum_size = Vector2(48, 0)
	_bag_visual_container.add_child(_bucket_fill)

	# Degree label — shows current tilt angle
	_bag_degree_label = Label.new()
	_bag_degree_label.text = "10°"
	_bag_degree_label.add_theme_font_size_override("font_size", 14)
	_bag_degree_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_bag_degree_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_degree_label.position = Vector2(120, 2)
	_bag_degree_label.custom_minimum_size = Vector2(120, 20)
	_bag_visual_container.add_child(_bag_degree_label)

	# Button row
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	_right_vbox.add_child(btn_row)

	pour_button = Button.new()
	pour_button.text = "Hold to Pour"
	pour_button.custom_minimum_size = Vector2(160, 48)
	pour_button.visible = false
	pour_button.button_down.connect(func(): _pour_button_held = true)
	pour_button.button_up.connect(func(): _pour_button_held = false)
	btn_row.add_child(pour_button)

	dump_button = Button.new()
	dump_button.text = "Dump into Kettle"
	dump_button.custom_minimum_size = Vector2(160, 48)
	dump_button.visible = false
	dump_button.pressed.connect(_on_dump_button_pressed)
	btn_row.add_child(dump_button)

	confirm_button = Button.new()
	confirm_button.text = "Confirm Weight"
	confirm_button.custom_minimum_size = Vector2(160, 48)
	confirm_button.visible = false
	confirm_button.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(confirm_button)

	# Flow rate indicator
	flow_label = Label.new()
	flow_label.text = ""
	flow_label.add_theme_font_size_override("font_size", 13)
	flow_label.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9))
	flow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flow_label.visible = false
	_right_vbox.add_child(flow_label)

	# ── Bottom row: Finish + Cancel ──
	var bottom_row := HBoxContainer.new()
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_row.add_theme_constant_override("separation", 12)
	outer_vbox.add_child(bottom_row)

	finish_button = Button.new()
	finish_button.text = "Finish — All Hops Weighed"
	finish_button.custom_minimum_size = Vector2(260, 44)
	finish_button.visible = false
	finish_button.pressed.connect(_finish_all)
	bottom_row.add_child(finish_button)

	close_button = Button.new()
	close_button.text = "Cancel"
	close_button.custom_minimum_size = Vector2(100, 36)
	close_button.pressed.connect(_on_close)
	bottom_row.add_child(close_button)

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

func start(hop_bill: Array, recipe_name: String = "", mode: int = WeighMode.BREW) -> void:
	_hop_queue = hop_bill.duplicate(true)
	_recipe_name = recipe_name
	_weigh_mode = mode
	_hop_q_oz = 0.0
	_hop_age_oz = 0.0
	_hop_oz = 0.0
	_used_homegrown = false
	_dry_lines.clear()
	_status.clear()
	_active_index = -1
	_extract_bitter_oz = 0.0

	# Update title based on mode
	var title_node = panel.get_child(0).get_child(0) if panel.get_child_count() > 0 else null
	if title_node and title_node is Label:
		if _weigh_mode == WeighMode.DRY_HOP:
			title_node.text = "DRY HOP WEIGHING"
		else:
			title_node.text = "HOP WEIGHING — Brew Day"

	if _hop_queue.is_empty():
		if _weigh_mode == WeighMode.DRY_HOP:
			instruction_label.text = "No dry hops in this recipe."
		else:
			instruction_label.text = "No boil hops to weigh — hop bill is empty."
		return

	# Look up inventory_var for each hop from HopDatabase
	for entry in _hop_queue:
		if entry.get("inventory_var", "") == "":
			var hop_name = str(entry.get("hop", ""))
			var db_hop = HopDatabase.get_hop_by_display(hop_name)
			if db_hop != null and db_hop.inventory_var != "":
				entry["inventory_var"] = db_hop.inventory_var

	for i in range(_hop_queue.size()):
		_status.append({"weighed": false, "accuracy": 0.0})
		var h = _hop_queue[i]
		var text = "%s — %.2f lbs  (%s)" % [h.get("hop", "?"), h.get("oz", 0.0) / 16.0, h.get("timing", "")]
		_hop_list.add_item(text)

	get_tree().paused = true
	_update_finish_button()
	if _weigh_mode == WeighMode.DRY_HOP:
		instruction_label.text = "Click a dry hop from the list to start weighing it."
	else:
		instruction_label.text = "Click a hop from the list to start weighing it."
	# Pad: the first hop is already highlighted — A starts it (no hunting for it)
	_hop_list.select(0)
	_hop_list.call_deferred("grab_focus")
	instruction_label.text = "Press A (or click) to weigh %s — the rest follow in order." % _hop_queue[0].get("hop", "?")

# ─── List Selection ──────────────────────────────────────────────────────────

func _on_hop_selected(index: int) -> void:
	if index < 0 or index >= _hop_queue.size():
		return

	# If currently weighing, or a source picker is open, ignore list clicks
	if _phase != Phase.IDLE or _source_dialog != null:
		return

	if _status[index]["weighed"]:
		_show_reweigh_confirm(index)
		return

	_start_weighing(index)

func _show_reweigh_confirm(index: int) -> void:
	if _confirm_overlay != null:
		return

	var h = _hop_queue[index]
	var prev_acc = _status[index]["accuracy"]

	_confirm_overlay = CanvasLayer.new()
	_confirm_overlay.layer = 2
	_confirm_overlay.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.0, 0.0, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm_overlay.add_child(bg)

	var cpanel := PanelContainer.new()
	cpanel.custom_minimum_size = Vector2(400, 180)
	cpanel.anchor_left   = 0.5
	cpanel.anchor_top    = 0.5
	cpanel.anchor_right  = 0.5
	cpanel.anchor_bottom = 0.5
	cpanel.offset_left   = -200
	cpanel.offset_top    = -90
	cpanel.offset_right  = 200
	cpanel.offset_bottom = 90
	_confirm_overlay.add_child(cpanel)

	var cvbox := VBoxContainer.new()
	cvbox.add_theme_constant_override("separation", 12)
	cpanel.add_child(cvbox)

	var waste_oz = float(h.get("oz", 0.0))
	var msg := Label.new()
	msg.text = "Reweigh %s?\n\nThis will WASTE %.2f lbs of hops already weighed!\nThat hop is gone from your inventory.\n(previous accuracy: %.0f%%)" % [h.get("hop", "?"), waste_oz / 16.0, prev_acc * 100.0]
	msg.add_theme_font_size_override("font_size", 15)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cvbox.add_child(msg)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	cvbox.add_child(btn_row)

	var yes_btn := Button.new()
	yes_btn.text = "Yes, Throw Out & Reweigh"
	yes_btn.custom_minimum_size = Vector2(220, 40)

	# Check if there's enough hops in inventory to reweigh
	var inv_var = str(h.get("inventory_var", ""))
	if inv_var != "":
		var inv = get_node_or_null("/root/IngredientInventory")
		if inv != null:
			var remaining = float(inv.get(inv_var)) if inv.get(inv_var) != null else 0.0
			if remaining < waste_oz:
				yes_btn.disabled = true
				msg.text += "\n\nNot enough hops in inventory to reweigh! (%.2f lbs left)" % (remaining / 16.0)

	yes_btn.pressed.connect(func():
		_confirm_overlay.queue_free()
		_confirm_overlay = null
		_status[index]["weighed"] = false
		_status[index]["accuracy"] = 0.0
		# Restore list item appearance
		var text = "%s — %.2f lbs  (%s)" % [_hop_queue[index].get("hop", "?"), _hop_queue[index].get("oz", 0.0) / 16.0, _hop_queue[index].get("timing", "")]
		_hop_list.set_item_text(index, text)
		_hop_list.set_item_custom_fg_color(index, Color(1.0, 1.0, 1.0))
		_update_finish_button()
		_start_weighing(index)
	)
	btn_row.add_child(yes_btn)

	var no_btn := Button.new()
	no_btn.text = "Cancel"
	no_btn.custom_minimum_size = Vector2(100, 40)
	no_btn.pressed.connect(func():
		_confirm_overlay.queue_free()
		_confirm_overlay = null
	)
	btn_row.add_child(no_btn)

	add_child(_confirm_overlay)

# ─── Start Weighing a Specific Hop ──────────────────────────────────────────

func _start_weighing(index: int) -> void:
	_active_index = index
	var entry = _hop_queue[index]
	_current_hop_name = str(entry.get("hop", "Unknown"))
	_current_base_lbs = float(entry.get("oz", 0.0)) / 16.0  # recipe amount (pellet basis)
	_current_timing = str(entry.get("timing", ""))
	_current_inventory_var = str(entry.get("inventory_var", ""))
	_current_lbs = 0.0
	_current_source = "purchased"
	_current_form = "pellet"
	_current_star = 0
	_pouring = false
	_pour_button_held = false
	_current_pour_speed = POUR_SPEED_BASE
	_current_fill_scores.clear()
	_weighed_so_far = 0.0

	hop_name_label.text = _current_hop_name
	timing_label.text = _current_timing if _current_timing != "" else ""
	accuracy_label.visible = false

	# Choose which hops (purchased pellets vs your own pellet/whole-cone grades).
	# Picking Whole Cone auto-bumps the target by the penalty — you aim for more.
	var sources := _gather_sources(_current_inventory_var)
	if sources.size() > 1:
		_show_source_list_dialog(sources)
	elif sources.size() == 1:
		_pick_source(sources[0])
	else:
		_begin_weigh_phases(_current_base_lbs)

## Set up bag + scale phases for a target (already penalty-adjusted for whole cone).
func _begin_weigh_phases(total_lbs: float) -> void:
	_bags_needed = int(floor(total_lbs / BAG_WEIGHT_LBS))
	_remaining_to_weigh = fmod(total_lbs, BAG_WEIGHT_LBS)
	_bags_moved = 0
	if _bags_needed > 0:
		_enter_bag_phase()
	elif _remaining_to_weigh > 0.0:
		_current_target_lbs = _remaining_to_weigh
		_enter_scale_phase()
	else:
		_complete_current_hop(1.0)

## Current whole-cone penalty — driven by HopKnowledge (drops as you learn), so
## the auto-math below always uses the live value. Falls back to the constant.
func _whole_cone_penalty() -> float:
	var hk = get_node_or_null("/root/HopKnowledge")
	if hk and hk.has_method("whole_cone_penalty"):
		return float(hk.whole_cone_penalty())
	return WHOLE_CONE_PENALTY

## The lbs you must weigh from a source. Whole cone needs the penalty extra; CO₂
## extract needs FAR less (its high AA delivers the same bittering at a fraction of
## the weight → target = base × base_AA/extract_AA).
func _target_for(form: String) -> float:
	if form == "whole_cone":
		return _current_base_lbs * (1.0 + _whole_cone_penalty())
	if form == "extract":
		var base_aa := _base_aa_for(_current_inventory_var)
		var ex_aa := _extract_aa_for(_current_inventory_var)
		if ex_aa > 0.0 and base_aa > 0.0:
			return _current_base_lbs * (base_aa / ex_aa)
		return _current_base_lbs
	return _current_base_lbs

func _base_aa_for(v: String) -> float:
	for h in HopDatabase.all_hops():
		if h.inventory_var == v:
			return float(h.alpha_acid_pct())
	return 0.0

func _extract_aa_for(v: String) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	return float(inv.hop_extract_aa(v)) if inv and inv.has_method("hop_extract_aa") else 0.0

## Extract is a BITTERING-only addition (no aroma), so only offer it on boil charges.
func _timing_is_bittering() -> bool:
	return "boil" in _current_timing.to_lower()

## Every source for this hop: purchased T90 + each home (form, star) grade.
func _gather_sources(v: String) -> Array:
	var out: Array = []
	if v == "":
		return out
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return out
	var gm = get_node_or_null("/root/GameManager")
	var farm_name: String = gm.get_farm_name() if gm else "Farm"
	var pv = inv.get(v)
	var poz: float = float(pv) if pv != null else 0.0
	if poz > 0.5:
		out.append({ "kind": "purchased", "form": "pellet", "star": 0, "oz": poz, "label": "Greenbine Hop Co. (Pellet · T90)" })
	# Bought hops off the 3★ standard: Back-Shelf 2★ (last year's) / Lupulin Reserve 4★.
	var hss = get_node_or_null("/root/HopSupplyState")
	var bb: Dictionary = inv.bought_hop_band(v) if inv.has_method("bought_hop_band") else {}
	for sk in bb.keys():
		var boz := float(bb[sk])
		if boz <= 0.5:
			continue
		var bstar := int(sk)
		out.append({ "kind": "supplier", "form": "pellet", "star": bstar, "oz": boz,
			"label": "%s (Pellet · T90) %s" % [hss.supplier_name(hss.supplier_for_star(bstar)) if hss else "Bought",
				MaltQuality.stars(MaltQuality.quality_for_star(bstar))] })
	var grades: Dictionary = inv.home_hops_grades(v)
	for gk in grades.keys():
		var oz := float(grades[gk])
		if oz <= 0.5:
			continue
		var form: String = IngredientInventory.grade_form(String(gk))
		var star: int = IngredientInventory.grade_star(String(gk))
		out.append({ "kind": "home", "form": form, "star": star, "oz": oz,
			"label": "%s %s %s" % [farm_name, PelletizerState.form_label(form), MaltQuality.stars(MaltQuality.quality_for_star(star))] })
	# CO₂ extract — bittering charges only (no aroma). High AA → far less weight →
	# near-zero kettle mass → better yield.
	if _timing_is_bittering() and inv.has_method("hop_extract_oz"):
		var ex_oz := float(inv.hop_extract_oz(v))
		if ex_oz > 0.01:
			out.append({ "kind": "extract", "form": "extract", "star": 0, "oz": ex_oz,
				"label": "CO₂ Extract (%.0f%% AA — bittering, cuts hop load)" % _extract_aa_for(v) })
	return out

func _show_source_list_dialog(sources: Array) -> void:
	if _source_dialog != null:
		return
	_source_dialog = CanvasLayer.new()
	_source_dialog.layer = 3
	_source_dialog.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.0, 0.0, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_source_dialog.add_child(bg)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_source_dialog.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.custom_minimum_size = Vector2(440, 0)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Weigh %s from…" % _current_hop_name
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var note := Label.new()
	note.text = "Recipe calls for %.2f lbs (pellet). Whole cone needs +%d%%; CO₂ extract needs far less (bittering only)." % [_current_base_lbs, int(round(_whole_cone_penalty() * 100.0))]
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color(0.8, 0.8, 0.65))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(note)
	vb.add_child(HSeparator.new())
	for src in sources:
		var s: Dictionary = src
		var need: float = _target_for(String(s["form"]))
		var btn := Button.new()
		btn.text = "%s  (%d oz on hand)  →  aim for %.2f lbs" % [s["label"], int(round(float(s["oz"]))), need]
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(func():
			_close_source_dialog()
			_pick_source(s)
		)
		vb.add_child(btn)
	add_child(_source_dialog)

func _close_source_dialog() -> void:
	if _source_dialog != null:
		_source_dialog.queue_free()
		_source_dialog = null

func _pick_source(src: Dictionary) -> void:
	_current_source = String(src.get("kind", "purchased"))
	_current_form = String(src.get("form", "pellet"))
	_current_star = int(src.get("star", 0))
	_begin_weigh_phases(_target_for(_current_form))

# ─── BAG PHASE ──────────────────────────────────────────────────────────────

func _enter_bag_phase() -> void:
	_phase = Phase.BAGS

	phase_label.text = "Move Hop Bags"
	instruction_label.text = "Click the button (or press E) to move an 11 lb bag to the kettle."
	_update_bags_display()

	bag_move_button.visible = true
	scale_bar.visible = false
	target_marker.visible = false
	weight_label.visible = false
	pour_button.visible = false
	dump_button.visible = false
	confirm_button.visible = false
	bucket_label.visible = false
	_bag_visual_container.visible = false
	target_label.text = ""

func _update_bags_display() -> void:
	bags_label.text = "Bags: %d / %d moved" % [_bags_moved, _bags_needed]
	if _remaining_to_weigh > 0.0:
		bags_label.text += "  (+ %.2f lbs to weigh after)" % _remaining_to_weigh

func _on_bag_move_pressed() -> void:
	if _phase != Phase.BAGS:
		return
	_move_one_bag()

func _move_one_bag() -> void:
	_bags_moved += 1
	# Consume 11 lbs (176 oz) from inventory for this bag
	_consume_from_inventory(BAG_WEIGHT_LBS * 16.0)
	_update_bags_display()

	if _bags_moved >= _bags_needed:
		bag_move_button.visible = false
		bags_label.text = "All %d bags moved!" % _bags_needed
		if _remaining_to_weigh > 0.0:
			_current_target_lbs = _remaining_to_weigh
			_enter_scale_phase()
		else:
			# No remainder — all bags moved, perfect accuracy for bag portion
			_complete_current_hop(1.0)

# ─── SCALE PHASE ─────────────────────────────────────────────────────────────

func _enter_scale_phase() -> void:
	_phase = Phase.SCALE_POUR
	_current_lbs = 0.0
	_pouring = false
	_pour_button_held = false
	_current_pour_speed = POUR_SPEED_BASE

	# CO₂ extract is a sticky resin — you SCOOP small dabs with a spoon, not pour.
	var is_extract: bool = _current_source == "extract"
	if is_extract:
		_current_pour_speed = 0.35   # slow, small dabs

	var still_need = _remaining_to_weigh - _weighed_so_far
	_current_target_lbs = min(still_need, BUCKET_CAPACITY)

	phase_label.text = "Scoop Extract" if is_extract else "Weigh Hops"
	instruction_label.text = "Hold 'Scoop' or E to scoop small dabs — W faster, S slower  (pad: hold A, either stick ▲▼ for speed)" if is_extract else "Hold 'Pour' or E to pour — W to speed up, S to slow down  (pad: hold A to pour, either stick ▲ faster / ▼ slower)"
	if pour_button:
		pour_button.text = "Hold to Scoop" if is_extract else "Hold to Pour"
	target_label.text = "Target: %.2f lbs" % _current_target_lbs

	if still_need > BUCKET_CAPACITY:
		bucket_label.text = "Will need multiple bucket fills"
		bucket_label.visible = true
	else:
		bucket_label.text = ""
		bucket_label.visible = false

	var bar_max = min(max(_current_target_lbs * 1.5, 0.5), BUCKET_CAPACITY)
	scale_bar.max_value = bar_max
	scale_bar.value = 0.0
	scale_bar.visible = true

	target_marker.text = "▼ %.2f lbs" % _current_target_lbs
	target_marker.visible = true

	weight_label.text = "0.00 lbs"
	weight_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	weight_label.visible = true

	bag_move_button.visible = false
	bags_label.text = ""
	pour_button.visible = true
	dump_button.visible = false
	confirm_button.visible = false
	accuracy_label.visible = false
	flow_label.visible = true
	_bag_visual_container.visible = true
	_rebuild_tick_labels()
	_update_flow_label()
	_update_bag_tilt()
	_update_tick_marks()

func _do_pour(delta: float) -> void:
	if _phase != Phase.SCALE_POUR:
		return
	_pouring = true
	_current_lbs += _current_pour_speed * delta
	scale_bar.value = _current_lbs
	_update_weight_display()
	_update_flow_label()

	# Cap at 150% of target (or bucket capacity) to prevent infinite overpour
	var cap = min(_current_target_lbs * 1.5, BUCKET_CAPACITY)
	if _current_lbs >= cap:
		_current_lbs = cap
		scale_bar.value = _current_lbs
		_stop_pour()

## Letting go of Pour only PAUSES the fill: the scale keeps what's on it and
## the target stays the same, so you can top it up. It's scored only when you
## press Confirm / Dump (button, Q, or pad X).
func _stop_pour() -> void:
	if not _pouring:
		return
	_pouring = false
	_pour_button_held = false
	if _current_lbs <= 0.0:
		return
	var more_buckets: bool = _more_buckets_after_this()
	dump_button.visible = more_buckets
	confirm_button.visible = not more_buckets
	var btn_name: String = "Dump into Kettle" if more_buckets else "Confirm Weight"
	instruction_label.text = "Paused at %.2f / %.2f lbs — hold Pour/E to add more, or '%s' (Q / pad X) when you're on target" % [_current_lbs, _current_target_lbs, btn_name]

## True when the total still to weigh is more than this bucket's target
## (i.e. another bucket follows this one).
func _more_buckets_after_this() -> bool:
	return (_remaining_to_weigh - _weighed_so_far) - _current_target_lbs > 0.1

## Q / pad X / the button on a paused fill.
func _finish_paused_fill() -> void:
	if _pouring or _current_lbs <= 0.0:
		return
	if _more_buckets_after_this():
		_phase = Phase.DONE_WAIT
		_on_dump_button_pressed()
	else:
		_do_confirm()

func _finish_weigh() -> void:
	_phase = Phase.DONE_WAIT

	var diff = abs(_current_lbs - _current_target_lbs)
	diff *= _speed_forgiveness_mult(_current_pour_speed)
	var accuracy = _calc_accuracy(diff)

	var grade: String
	var col: Color
	if accuracy >= 0.95:
		grade = "PERFECT!"
		col = Color(0.4, 1.0, 0.4)
	elif accuracy >= 0.7:
		grade = "Good!"
		col = Color(1.0, 0.9, 0.3)
	elif accuracy >= 0.4:
		grade = "Off target"
		col = Color(1.0, 0.6, 0.3)
	else:
		grade = "Way off!"
		col = Color(1.0, 0.4, 0.3)

	accuracy_label.visible = true
	accuracy_label.add_theme_color_override("font_color", col)
	accuracy_label.text = "%s  (%.2f lbs — target was %.2f lbs)" % [grade, _current_lbs, _current_target_lbs]

	# Check if there's more to weigh (multi-fill bucket scenario)
	var still_need_after = (_remaining_to_weigh - _weighed_so_far) - _current_lbs
	if still_need_after > 0.1:
		instruction_label.text = "Click 'Dump into Kettle' to continue filling"
		dump_button.visible = true
		confirm_button.visible = false
	else:
		instruction_label.text = "Click 'Confirm Weight' or press E to lock in"
		confirm_button.visible = true
		dump_button.visible = false
	pour_button.visible = false
	flow_label.visible = false

func _on_confirm_pressed() -> void:
	if _phase == Phase.DONE_WAIT:
		_do_confirm()
	elif _phase == Phase.SCALE_POUR:
		_finish_paused_fill()

func _on_dump_button_pressed() -> void:
	if _phase == Phase.SCALE_POUR:
		_finish_paused_fill()
		return
	if _phase != Phase.DONE_WAIT:
		return
	# Record this bucket fill's accuracy
	var diff = abs(_current_lbs - _current_target_lbs)
	diff *= _speed_forgiveness_mult(_current_pour_speed)
	var accuracy = _calc_accuracy(diff)
	_current_fill_scores.append(accuracy)

	# Consume the poured amount from inventory (inventory is in oz)
	_consume_from_inventory(_current_lbs * 16.0)
	_weighed_so_far += _current_lbs

	# Re-enter scale phase for the next bucket fill
	dump_button.visible = false
	accuracy_label.visible = false
	_enter_scale_phase()

func _do_confirm() -> void:
	var diff = abs(_current_lbs - _current_target_lbs)
	diff *= _speed_forgiveness_mult(_current_pour_speed)
	var accuracy = _calc_accuracy(diff)
	_current_fill_scores.append(accuracy)

	# Consume the poured amount from inventory (inventory is in oz)
	_consume_from_inventory(_current_lbs * 16.0)

	# Average accuracy across all fills (bags are perfect)
	var total_accuracy: float = accuracy
	if _current_fill_scores.size() > 1:
		var sum: float = 0.0
		for s in _current_fill_scores:
			sum += s
		total_accuracy = sum / float(_current_fill_scores.size())

	# If bags were moved, blend in perfect bag accuracy
	if _bags_needed > 0:
		var bag_weight: float = float(_bags_needed) * BAG_WEIGHT_LBS
		var pour_weight: float = _remaining_to_weigh
		var total_weight: float = bag_weight + pour_weight
		# Bags are assumed perfect (1.0), weighted average by lbs
		total_accuracy = (bag_weight * 1.0 + pour_weight * total_accuracy) / total_weight

	_record_weigh_habit()
	hop_addition_complete.emit(_current_hop_name, total_accuracy)
	_complete_current_hop(total_accuracy)

## Logs this hop's SCALE-portion weigh-out (target vs. what you actually
## poured, converted to oz) to BrewingHabits, so an auto-brew employee can
## learn your habits. Bag lbs are exact and skipped — only a hand-poured
## scale phase carries any habit signal.
func _record_weigh_habit() -> void:
	if _current_fill_scores.is_empty():
		return
	var hb = get_node_or_null("/root/BrewingHabits")
	if hb:
		var actual_total_lbs: float = _weighed_so_far + _current_lbs
		hb.record_hop(_current_inventory_var, _current_hop_name,
				_remaining_to_weigh * 16.0, actual_total_lbs * 16.0)

# ─── Complete a Single Hop ───────────────────────────────────────────────────

func _complete_current_hop(accuracy: float) -> void:
	_phase = Phase.IDLE

	# Bittered with CO₂ extract → this addition's PELLET weight leaves the kettle load.
	if _current_source == "extract" and _timing_is_bittering():
		_extract_bitter_oz += _current_base_lbs * 16.0

	if _active_index >= 0 and _active_index < _status.size():
		_status[_active_index]["weighed"] = true
		_status[_active_index]["accuracy"] = accuracy

		var h = _hop_queue[_active_index]
		var acc_pct = "%.0f%%" % (accuracy * 100.0)
		_hop_list.set_item_text(_active_index, "%s — %.2f lbs  (%s)  ✓ %s" % [h.get("hop", "?"), h.get("oz", 0.0) / 16.0, h.get("timing", ""), acc_pct])
		_hop_list.set_item_custom_fg_color(_active_index, Color(0.45, 0.45, 0.4))

	_active_index = -1

	# Deselect, then park the highlight on the next unweighed hop so a pad
	# player just presses A (selecting by code doesn't start it).
	_hop_list.deselect_all()

	# Reset right side
	_hide_weighing_ui()
	hop_name_label.text = "Select next hop from the list"
	timing_label.text = ""
	instruction_label.text = "Click another hop to weigh, or hit Finish when done."
	for i in range(_status.size()):
		if not _status[i]["weighed"]:
			_hop_list.select(i)
			_hop_list.ensure_current_is_visible()
			_hop_list.call_deferred("grab_focus")
			instruction_label.text = "✓ %.0f%% — next up: %s…" % [accuracy * 100.0, _hop_queue[i].get("hop", "?")]
			_auto_next(i)
			break
	_update_finish_button()

## The next hop in line starts by itself after a beat (time to read the score),
## unless the player already picked something else.
func _auto_next(i: int) -> void:
	await get_tree().create_timer(AUTO_NEXT_DELAY, true).timeout
	if is_instance_valid(self) and _phase == Phase.IDLE and _source_dialog == null \
			and _confirm_overlay == null and i < _status.size() and not _status[i]["weighed"]:
		_on_hop_selected(i)

func _hide_weighing_ui() -> void:
	scale_bar.visible = false
	_tick_container.visible = false
	_bag_visual_container.visible = false
	target_marker.visible = false
	weight_label.visible = false
	confirm_button.visible = false
	dump_button.visible = false
	bag_move_button.visible = false
	pour_button.visible = false
	flow_label.visible = false
	bucket_label.visible = false
	bags_label.text = ""
	target_label.text = ""
	phase_label.text = ""
	accuracy_label.visible = false

func _update_finish_button() -> void:
	var all_done = true
	for s in _status:
		if not s["weighed"]:
			all_done = false
			break
	finish_button.visible = all_done

# ─── Completion ──────────────────────────────────────────────────────────────

func _finish_all() -> void:
	_phase = Phase.IDLE
	var scores: Array = []
	for s in _status:
		scores.append(s["accuracy"])
	var avg = _average(scores)

	_hide_weighing_ui()
	hop_name_label.text = ""
	timing_label.text = ""
	phase_label.text = "ALL HOPS WEIGHED!"

	accuracy_label.visible = true
	if avg >= 0.95:
		accuracy_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
		accuracy_label.text = "Overall: PERFECT! (%.0f%%)" % (avg * 100.0)
	elif avg >= 0.7:
		accuracy_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		accuracy_label.text = "Overall: Good (%.0f%%)" % (avg * 100.0)
	else:
		accuracy_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		accuracy_label.text = "Overall: Needs work (%.0f%%)" % (avg * 100.0)

	instruction_label.text = "Hop weighing complete! Close to continue."
	close_button.text = "Done"
	finish_button.visible = false

	# Record the weighed-out batch in WeighedBatches
	if _recipe_name != "":
		var wb = get_node_or_null("/root/WeighedBatches")
		if wb:
			if _weigh_mode == WeighMode.DRY_HOP:
				var total := 0.0
				for l in _dry_lines:
					total += float(l["oz"])
				if total > 0.0:
					wb.add_dry_hop_lot(_recipe_name, { "lines": _dry_lines.duplicate(true),
						"accuracy": avg, "hop_quality": weighed_hop_quality(),
						"hop_age_months": weighed_hop_age(), "homegrown": _used_homegrown,
						"total_oz": total })
			else:
				wb.add_hop_batch(_recipe_name, avg, weighed_hop_quality(), weighed_hop_age(), _used_homegrown)
				# Remember how much bittering weight was replaced by extract (removed
				# from the batch's hop load at brew start → better yield).
				if wb.has_method("set_extract_bittering"):
					wb.set_extract_bittering(_recipe_name, _extract_bitter_oz)

	all_hops_weighed.emit(avg)

# ─── Frame Update ────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _phase == Phase.SCALE_POUR or _phase == Phase.DONE_WAIT:
		# Keep tick marks positioned correctly (needed until bar has layout)
		_update_tick_marks()

	if _phase == Phase.SCALE_POUR:
		# W/S to adjust flow speed
		if Input.is_key_pressed(KEY_W):
			_current_pour_speed = min(_current_pour_speed + FLOW_CHANGE_RATE * delta, POUR_SPEED_MAX)
			_update_flow_label()
		elif Input.is_key_pressed(KEY_S):
			_current_pour_speed = max(_current_pour_speed - FLOW_CHANGE_RATE * delta, POUR_SPEED_MIN)
			_update_flow_label()
		# Controller works like W/S: either stick UP = faster flow, DOWN = slower;
		# further = changes quicker. Hold A to pour at the set flow.
		var up: float = PadUI.pour_stick()
		if up != 0.0:
			_current_pour_speed = clampf(_current_pour_speed + up * FLOW_CHANGE_RATE * delta, POUR_SPEED_MIN, POUR_SPEED_MAX)
			_update_flow_label()
		# Update bag tilt visual every frame
		_update_bag_tilt()
		# Update bucket fill every frame
		_update_bucket_fill()

		var e_held = Input.is_action_pressed("interact")
		if e_held or _pour_button_held:
			_do_pour(delta)
		elif _pouring:
			_stop_pour()

# ─── Input ───────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	# During pouring, consume W/S so they don't navigate the hop list
	if _phase == Phase.SCALE_POUR and event is InputEventKey:
		if event.keycode == KEY_W or event.keycode == KEY_S:
			get_viewport().set_input_as_handled()
			return
	# Q / pad X locks in (or dumps) a paused fill
	if _phase == Phase.SCALE_POUR and event.is_action_pressed("alt_action") and not event.is_echo():
		_finish_paused_fill()
		get_viewport().set_input_as_handled()
		return
	# ...and the stick / A, so tilting doesn't move menu focus or press buttons
	if _phase == Phase.SCALE_POUR and (event is InputEventJoypadMotion \
			or (event is InputEventJoypadButton and event.is_action("interact"))):
		get_viewport().set_input_as_handled()
		return

	if not event.is_action("interact"):
		return
	if not event.is_pressed():
		return
	if event.is_echo():
		return

	match _phase:
		Phase.BAGS:
			_move_one_bag()
			get_viewport().set_input_as_handled()
		Phase.DONE_WAIT:
			# If dump button is showing, E dumps; otherwise E confirms
			if dump_button.visible:
				_on_dump_button_pressed()
			else:
				_do_confirm()
			get_viewport().set_input_as_handled()

# ─── Close ───────────────────────────────────────────────────────────────────

func _on_close() -> void:
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

# ─── Accuracy ────────────────────────────────────────────────────────────────

static func _calc_accuracy(diff: float) -> float:
	if diff <= PERFECT_TOLERANCE:
		return 1.0
	if diff <= GOOD_TOLERANCE:
		return lerp(1.0, 0.7, (diff - PERFECT_TOLERANCE) / (GOOD_TOLERANCE - PERFECT_TOLERANCE))
	if diff <= MAX_PENALTY_LBS:
		return lerp(0.7, 0.0, (diff - GOOD_TOLERANCE) / (MAX_PENALTY_LBS - GOOD_TOLERANCE))
	return 0.0

# ─── Visual Update Helpers ──────────────────────────────────────────────────

func _rebuild_tick_labels() -> void:
	# Clear old ticks
	for entry in _tick_labels:
		entry["label"].queue_free()
	_tick_labels.clear()

	var bar_max = scale_bar.max_value
	if bar_max <= 0.0:
		return

	# Build ticks at 0.5 lb increments up to bar_max
	var step := 0.5
	var val := step
	while val <= bar_max:
		var tick := Label.new()
		if fmod(val, 1.0) < 0.01 or fmod(val, 1.0) > 0.99:
			# Whole number — show as integer
			tick.text = "│\n%d" % int(round(val))
		else:
			tick.text = "│\n%.1f" % val
		tick.add_theme_font_size_override("font_size", 11)
		tick.add_theme_color_override("font_color", Color(0.6, 0.8, 0.65))
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tick.visible = false
		_tick_container.add_child(tick)
		_tick_labels.append({"label": tick, "value_f": val})
		val += step

func _update_tick_marks() -> void:
	if _tick_container == null or scale_bar == null:
		return
	_tick_container.visible = true

	var bar_width = scale_bar.size.x
	if bar_width <= 0.0:
		return  # will be updated next frame in _process

	var bar_max = scale_bar.max_value
	if bar_max <= 0.0:
		return

	WeighGrainMinigame._place_target_line(_target_line, _current_target_lbs / bar_max, bar_width, scale_bar.size.y)

	for entry in _tick_labels:
		var lbl: Label = entry["label"]
		var val: float = entry["value_f"]
		if val > bar_max:
			lbl.visible = false
			continue
		lbl.visible = true
		var frac = val / bar_max
		var x_pos = frac * bar_width
		# Center the label on the tick position
		lbl.position = Vector2(x_pos - 12, 0)
		lbl.custom_minimum_size = Vector2(24, 18)

func _update_bag_tilt() -> void:
	if _bag_visual_container == null or _bag_rect == null:
		return
	# Map pour speed (min..max) to tilt angle (5°..55°)
	var speed_frac = (_current_pour_speed - POUR_SPEED_MIN) / (POUR_SPEED_MAX - POUR_SPEED_MIN)
	_bag_tilt_angle = lerp(5.0, 55.0, speed_frac)
	# Negative rotation (CCW) around bottom-left pivot = right/back end tilts UP
	_bag_rect.rotation = deg_to_rad(-_bag_tilt_angle)
	# Update degree label
	_bag_degree_label.text = "Tilt: %.0f°" % _bag_tilt_angle
	# Color the label based on tilt: gentle=blue, medium=yellow, steep=red
	if speed_frac < 0.35:
		_bag_degree_label.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
	elif speed_frac < 0.65:
		_bag_degree_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	else:
		_bag_degree_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))

func _update_bucket_fill() -> void:
	if _bucket_fill == null:
		return
	# Fill fraction: how full the bucket is relative to target
	var fill_max = _current_target_lbs if _current_target_lbs > 0.0 else 1.0
	var fill_frac = clampf(_current_lbs / fill_max, 0.0, 1.5)
	var fill_h = fill_frac * _bucket_fill_max_h
	# Grow upward from the bottom of the bucket interior
	# Bucket inner bottom is at y=74+44=118, so fill goes from 118-fill_h to 118
	_bucket_fill.position.y = 118.0 - fill_h
	_bucket_fill.size.y = fill_h
	_bucket_fill.custom_minimum_size.y = fill_h
	# Color shifts: green → bright green near target → red if overfilled
	if _current_lbs > _current_target_lbs + GOOD_TOLERANCE:
		_bucket_fill.color = Color(0.9, 0.35, 0.2)  # overfilled — reddish
	elif _current_lbs > _current_target_lbs - PERFECT_TOLERANCE:
		_bucket_fill.color = Color(0.4, 0.9, 0.35)  # near target — bright green
	else:
		_bucket_fill.color = Color(0.45, 0.65, 0.25)  # normal — hop green

func _update_flow_label() -> void:
	if flow_label == null:
		return
	var pct = (_current_pour_speed - POUR_SPEED_MIN) / (POUR_SPEED_MAX - POUR_SPEED_MIN) * 100.0
	flow_label.text = "Flow: %.0f%%  (W ▲ / S ▼ · pad: either stick ▲▼, hold A to pour)" % pct
	# Color shifts from blue (slow) to yellow (medium) to red (fast)
	if pct < 50.0:
		flow_label.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
	elif pct < 80.0:
		flow_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	else:
		flow_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))

func _update_weight_display() -> void:
	weight_label.text = "%.2f lbs" % _current_lbs
	var diff = abs(_current_lbs - _current_target_lbs)
	if diff <= PERFECT_TOLERANCE:
		weight_label.add_theme_color_override("font_color", Color(0.3, 0.9, 0.3))
	elif diff <= GOOD_TOLERANCE:
		weight_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.3))
	elif _current_lbs > _current_target_lbs:
		weight_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))
	else:
		weight_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))

# ─── Helpers ─────────────────────────────────────────────────────────────────

static func _average(arr: Array) -> float:
	if arr.is_empty():
		return 1.0
	var s = 0.0
	for v in arr:
		s += v
	return s / arr.size()

# ─── Inventory Consumption ──────────────────────────────────────────────────

func _consume_from_inventory(amount_oz: float) -> void:
	if _current_inventory_var == "":
		return
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	if _weigh_mode == WeighMode.DRY_HOP:
		_record_dry_line(amount_oz)
		_note_hops(amount_oz)
		return
	if _current_source == "extract":
		inv.consume_hop_extract(_current_inventory_var, amount_oz)
	elif _current_source == "home":
		inv.consume_home_hops(_current_inventory_var, _current_form, _current_star, amount_oz)
	elif _current_source == "supplier":
		inv.consume_bought_hop_band(_current_inventory_var, _current_star, amount_oz)
	else:
		inv.consume(_current_inventory_var, amount_oz)
	_note_hops(amount_oz)

## DRY_HOP: add weighed oz to the lot line for this hop + source (merging repeats).
func _record_dry_line(oz: float) -> void:
	if oz <= 0.0:
		return
	for l in _dry_lines:
		var same_hop: bool = l["var"] == _current_inventory_var and l["kind"] == _current_source
		if same_hop and l["form"] == _current_form and int(l["star"]) == _current_star:
			l["oz"] = float(l["oz"]) + oz
			return
	_dry_lines.append({ "hop": _current_hop_name, "var": _current_inventory_var,
		"kind": _current_source, "form": _current_form, "star": _current_star, "oz": oz })

## Tally hops into the bill's oz-weighted grade + crop age, by the current source:
## Greenbine / extract = 3★ this year's crop; supplier sacks by their star; farm
## hops by their star and fresh.
func _note_hops(oz: float) -> void:
	if oz <= 0.0:
		return
	var q: float = MaltQuality.PURCHASED
	var age: int = 5
	var hss = get_node_or_null("/root/HopSupplyState")
	if hss:
		age = hss.crop_age_for_star(3)
	match _current_source:
		"supplier":
			q = MaltQuality.quality_for_star(_current_star)
			if hss:
				age = hss.crop_age_for_star(_current_star)
		"home":
			q = MaltQuality.quality_for_star(_current_star)
			age = HopSupplyState.HOME_CROP_AGE_MONTHS
			_used_homegrown = true
	_hop_q_oz += oz * q
	_hop_age_oz += oz * float(age)
	_hop_oz += oz

## Oz-weighted grade of everything weighed (bought 3★ if none).
func weighed_hop_quality() -> float:
	return _hop_q_oz / _hop_oz if _hop_oz > 0.0 else MaltQuality.PURCHASED

## Oz-weighted crop age in months (rounded).
func weighed_hop_age() -> int:
	return int(round(_hop_age_oz / _hop_oz)) if _hop_oz > 0.0 else 5

# ─── Hop bill builder (static, call from menus) ─────────────────────────────

static func build_hop_bill_from_recipe(r: Dictionary) -> Array:
	var entries: Array = []

	var additions: Array = r.get("hop_additions", [])
	for addition in additions:
		var boil_min = addition.get("boil_min", 0)
		var timing_str = "%d min boil" % int(boil_min) if int(boil_min) > 0 else "Flameout"
		var rows: Array = addition.get("rows", [])
		for row in rows:
			var hop_name = str(row.get("hop", "Unknown"))
			var weight_str = str(row.get("weight", "0"))
			var oz_val: float = 0.0
			# Parse weight — could be "0.56 lbs" (current) or legacy "9.0 oz"
			if "lbs" in weight_str or "lb" in weight_str:
				var val_str = weight_str.replace("lbs", "").replace("lb", "").strip_edges()
				oz_val = val_str.to_float() * 16.0
			elif "oz" in weight_str:
				oz_val = float(weight_str.replace(" oz", "").replace("oz", "").strip_edges())
			else:
				oz_val = weight_str.to_float()

			entries.append({
				"hop": hop_name,
				"oz": oz_val,
				"timing": timing_str,
			})

	return entries

static func build_dry_hop_bill(r: Dictionary) -> Array:
	var entries: Array = []

	# Recipes store dry hops as "dry_hops": [{ "hop": "Citra", "lbs": 1.0 }, ...]
	var dry_hops: Array = r.get("dry_hops", [])
	for d in dry_hops:
		var hop_name = str(d.get("hop", "Unknown"))
		var lbs_val: float = float(d.get("lbs", 0.0))
		var oz_val: float = lbs_val * 16.0   # convert lbs → oz for the scale
		if oz_val <= 0.0:
			continue
		entries.append({
			"hop": hop_name,
			"oz": oz_val,
			"timing": "Dry hop",
		})

	return entries

## Build a hop bill containing only BOIL / WHIRLPOOL hops (no dry hops).
## This is used when the player picks "Weigh Hops for Brew".
static func build_brew_hop_bill(r: Dictionary) -> Array:
	var full = build_hop_bill_from_recipe(r)
	var brew_only: Array = []
	for entry in full:
		var timing = str(entry.get("timing", "")).to_lower()
		if not timing.contains("dry"):
			brew_only.append(entry)
	return brew_only