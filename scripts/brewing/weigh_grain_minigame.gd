# weigh_grain_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Full grain-weighing mini-game for Liquid Bliss brew day.
#
# FLOW:
#   1. Player sees a clickable list of all grains in the recipe (left side).
#   2. Click a grain to start weighing it (bags first, then scale pour).
#   3. When done, the grain is greyed out in the list.
#   4. Clicking a greyed-out grain asks "Throw out & reweigh?" confirmation.
#   5. Player can weigh in any order. "Done" button appears when all weighed.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name WeighGrainMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal grain_addition_complete(grain_name: String, accuracy: float)
signal all_grain_weighed(average_accuracy: float)
signal bag_moved(grain_name: String, bags_remaining: int)
signal bucket_dumped(grain_name: String, lbs_dumped: float)

# ─── Constants ───────────────────────────────────────────────────────────────

const BAG_WEIGHT_LBS: float   = 50.0
const BUCKET_CAPACITY: float  = 30.0
const POUR_SPEED_BASE: float  = 5.0
const POUR_SPEED_MIN: float   = 1.0
const POUR_SPEED_MAX: float   = 15.0
const FLOW_CHANGE_RATE: float = 6.0   # how fast W/S adjusts the flow per second
const PAD_TRICKLE_SPEED: float = 0.4  # lbs/sec at the lightest stick tilt
const AUTO_NEXT_DELAY: float = 1.0    # seconds the score shows before the next grain starts
const PERFECT_TOLERANCE: float = 0.25
const GOOD_TOLERANCE: float    = 1.0
const MAX_PENALTY_LBS: float   = 3.0

## BrewMilling Speed skill tree: pouring fast (near POUR_SPEED_MAX) normally
## risks overshooting the target — this doesn't raise the speed ceiling, it
## forgives some of that overshoot so a fast pour still grades "correct(ish)"
## instead of "way off." A slow/normal-speed pour is completely unaffected —
## you only save time (and need this forgiveness) by actually pouring fast.
## Returns a 0-1 multiplier to apply to the miss distance (1 = no forgiveness).
func _speed_forgiveness_mult(pour_speed: float) -> float:
	var speed_pct: float = SkillTreeDatabase.max_effect("BrewMilling", "SPEED", "percent", SkillTreeProgress.unlocked)
	if speed_pct <= 0.0:
		return 1.0
	var fast_frac: float = clampf((pour_speed - POUR_SPEED_BASE) / (POUR_SPEED_MAX - POUR_SPEED_BASE), 0.0, 1.0)
	return 1.0 - (speed_pct / 100.0) * fast_frac

# ─── State Machine ──────────────────────────────────────────────────────────

enum Phase { IDLE, BAGS, SCALE_POUR, DUMP_WAIT }

var _phase: int = Phase.IDLE

# ─── Session Data ────────────────────────────────────────────────────────────

var _grain_queue: Array = []       # Array of dicts: grain_name, weight_lbs, is_base
var _has_malt_silo: bool = false

# Per-grain status: _status[i] = { "weighed": bool, "accuracy": float }
var _status: Array = []
var _recipe_name: String = ""      # name of the recipe being weighed
var _brew_bbl: int = -1            # brewhouse size (BBL) this malt is weighed for

var _active_index: int = -1        # which grain is currently being weighed

var _current_grain_name: String = ""
var _current_total_lbs: float = 0.0
var _current_is_base: bool = true
var _current_inventory_var: String = ""

var _bags_needed: int = 0
var _bags_moved: int  = 0

var _scale_target_lbs: float  = 0.0
var _bucket_lbs: float        = 0.0
var _remaining_to_weigh: float = 0.0
var _weighed_so_far: float    = 0.0
var _current_silo_lbs: float  = 0.0   # lbs of the active grain pulled from silos (perfect accuracy)
var _current_source: String   = "regular"  # "regular" (purchased) | "farm_bag" | "supplier_bag" | "silo"
var _current_farm_star: int   = 0           # which farm-bag star band we're weighing
var _current_supplier_star: int = 0         # which bought (non-3★) sack grade we're weighing
var _current_source_q: float  = MaltQuality.PURCHASED   # grade of the source being weighed now
# Whole grain bill: lbs-weighted malt grade + whether any came off the farm. Rides
# into WeighedBatches → the brew → BeerQualityCalculator (malt_adj).
var _malt_q_lbs: float        = 0.0
var _malt_lbs: float          = 0.0
var _used_homegrown: bool     = false
var _current_silo_id: int     = -1          # which silo we're pulling from
var _silo_dialog: CanvasLayer = null
var _pouring: bool            = false
var _pour_button_held: bool   = false
var _current_pour_speed: float = POUR_SPEED_BASE

var _current_fill_scores: Array = []

# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _grain_list: ItemList
var _right_vbox: VBoxContainer

var scale_bar: ProgressBar
var target_label: Label
var weight_label: Label
var grain_name_label: Label
var bags_label: Label
var bucket_label: Label
var phase_label: Label
var instruction_label: Label
var dump_button: Button
var pour_button: Button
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
var _tick_labels: Array = []   # Array of Label nodes for 5,10,15,20,25

# Bag tilt visual
var _bag_visual_container: Control
var _bag_rect: ColorRect
var _bag_degree_label: Label
var _bag_tilt_angle: float = 10.0   # current visual tilt in degrees

# Bucket visual
var _bucket_outer: ColorRect       # bucket walls
var _bucket_inner: ColorRect       # bucket interior (dark)
var _bucket_fill: ColorRect        # grain fill level inside bucket
var _bucket_fill_max_h: float = 38.0  # max height the fill can reach

# Reweigh confirmation popup
var _confirm_overlay: CanvasLayer = null

# ─── READY ───────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()

func _build_ui() -> void:
	# Dimmed fullscreen background
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	# Centered panel — wider to fit list + scale side by side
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
	title.text = "GRAIN WEIGHING"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	# Split: grain list on left, weighing on right
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	outer_vbox.add_child(split)

	# ── Left: grain list ──
	var left_vbox := VBoxContainer.new()
	left_vbox.custom_minimum_size = Vector2(240, 0)
	split.add_child(left_vbox)

	var list_title := Label.new()
	list_title.text = "Grain Bill — click to weigh:"
	list_title.add_theme_font_size_override("font_size", 14)
	left_vbox.add_child(list_title)

	_grain_list = ItemList.new()
	_grain_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Mouse click picks a grain at once. D-pad / stick just MOVES the highlight
	# (ItemList also fires item_selected for that — stepping past a weighed grain
	# used to pop the Reweigh prompt); A / Enter on the highlight picks it.
	_grain_list.item_selected.connect(func(i: int):
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_on_grain_selected(i))
	_grain_list.item_activated.connect(_on_grain_selected)
	left_vbox.add_child(_grain_list)

	# ── Right: weighing area ──
	_right_vbox = VBoxContainer.new()
	_right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_vbox.add_theme_constant_override("separation", 8)
	split.add_child(_right_vbox)

	# Grain name
	grain_name_label = Label.new()
	grain_name_label.text = "Select a grain from the list"
	grain_name_label.add_theme_font_size_override("font_size", 18)
	grain_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(grain_name_label)

	# Phase
	phase_label = Label.new()
	phase_label.text = ""
	phase_label.add_theme_font_size_override("font_size", 14)
	phase_label.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(phase_label)

	# Bags label
	bags_label = Label.new()
	bags_label.text = ""
	bags_label.add_theme_font_size_override("font_size", 15)
	bags_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(bags_label)

	# Bag move button
	bag_move_button = Button.new()
	bag_move_button.text = "Move Bag to Mill"
	bag_move_button.custom_minimum_size = Vector2(200, 44)
	bag_move_button.visible = false
	bag_move_button.pressed.connect(_on_bag_move_pressed)
	_right_vbox.add_child(bag_move_button)

	# Target label
	target_label = Label.new()
	target_label.text = ""
	target_label.add_theme_font_size_override("font_size", 15)
	target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_right_vbox.add_child(target_label)

	# Scale bar
	scale_bar = ProgressBar.new()
	scale_bar.custom_minimum_size = Vector2(0, 32)
	scale_bar.max_value = 100.0
	scale_bar.value = 0.0
	scale_bar.visible = false
	scale_bar.show_percentage = false
	_right_vbox.add_child(scale_bar)
	_target_line = _make_target_line()
	scale_bar.add_child(_target_line)

	# Tick mark container (sits below the scale bar)
	_tick_container = Control.new()
	_tick_container.custom_minimum_size = Vector2(0, 30)
	_tick_container.visible = false
	_right_vbox.add_child(_tick_container)

	# Pre-create tick labels for 5, 10, 15, 20, 25, 30
	_tick_labels.clear()
	for val in [5, 10, 15, 20, 25, 30]:
		var tick := Label.new()
		tick.text = "│\n%d" % val
		tick.add_theme_font_size_override("font_size", 11)
		tick.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tick.visible = false
		_tick_container.add_child(tick)
		_tick_labels.append({"label": tick, "value": val})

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

	# Bucket label
	bucket_label = Label.new()
	bucket_label.text = ""
	bucket_label.add_theme_font_size_override("font_size", 13)
	bucket_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	bucket_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bucket_label.visible = false
	_right_vbox.add_child(bucket_label)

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
	# Back of bag (right side) tilts UP when player presses W
	_bag_rect = ColorRect.new()
	_bag_rect.color = Color(0.55, 0.40, 0.22)  # burlap brown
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
	_bucket_inner.color = Color(0.12, 0.11, 0.1)  # dark interior
	_bucket_inner.position = Vector2(99, 74)
	_bucket_inner.size = Vector2(48, 44)
	_bucket_inner.custom_minimum_size = Vector2(48, 44)
	_bag_visual_container.add_child(_bucket_inner)

	# Bucket fill — grain rising from the bottom of the bucket interior
	_bucket_fill = ColorRect.new()
	_bucket_fill.color = Color(0.72, 0.58, 0.3)  # golden grain color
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
	dump_button.text = "Dump into Mill"
	dump_button.custom_minimum_size = Vector2(160, 48)
	dump_button.visible = false
	dump_button.pressed.connect(_on_dump_button_pressed)
	btn_row.add_child(dump_button)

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
	finish_button.text = "Finish — All Grain Weighed"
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

func start(grain_bill: Array, has_silo: bool = false, recipe_name: String = "", brew_bbl: int = -1) -> void:
	_has_malt_silo = has_silo
	_recipe_name = recipe_name
	_malt_q_lbs = 0.0
	_malt_lbs = 0.0
	_used_homegrown = false
	_brew_bbl = brew_bbl
	_grain_queue.clear()
	_status.clear()
	_active_index = -1

	for addition in grain_bill:
		var entry: Dictionary = {}
		if addition is Dictionary:
			entry = addition.duplicate()
		else:
			continue
		if not entry.has("is_base"):
			entry["is_base"] = false
		# Always look up inventory_var from GrainDatabase by display name
		if entry.get("inventory_var", "") == "":
			var grain_name = str(entry.get("grain_name", ""))
			var db_grain = GrainDatabase.get_grain_by_display(grain_name)
			if db_grain != null and db_grain.inventory_var != "":
				entry["inventory_var"] = db_grain.inventory_var
				print("[WEIGH] Looked up inventory_var for '%s' → '%s'" % [grain_name, db_grain.inventory_var])
			else:
				print("[WEIGH] WARNING: Could not find inventory_var for '%s' in GrainDatabase!" % grain_name)
		_grain_queue.append(entry)

	if _grain_queue.is_empty():
		instruction_label.text = "No grain to weigh — grain bill is empty."
		return

	# Build status array and populate list
	for i in range(_grain_queue.size()):
		_status.append({"weighed": false, "accuracy": 0.0})
		var g = _grain_queue[i]
		var tag = "BASE" if g.get("is_base", false) else "SPEC"
		var text = "[%s] %s — %.1f lbs" % [tag, g.get("grain_name", "?"), g.get("weight_lbs", 0.0)]
		_grain_list.add_item(text)
		# When the player clicks a grain, they pick from a list of every source that
		# has it — purchased, each farm-bag grade, each silo (see _gather_sources).

	get_tree().paused = true
	_update_finish_button()
	instruction_label.text = "Click a grain from the list to start weighing it."
	# Pad: highlight the first grain and focus the list so A starts it.
	_grain_list.select(0)
	_grain_list.call_deferred("grab_focus")

# ─── List Selection ──────────────────────────────────────────────────────────

func _on_grain_selected(index: int) -> void:
	if index < 0 or index >= _grain_queue.size():
		return

	# Ignore list clicks while a popup is open or a grain is mid-weigh.
	if _phase != Phase.IDLE or _silo_dialog != null or _confirm_overlay != null:
		return

	if _status[index]["weighed"]:
		# Already weighed — ask if they want to reweigh
		_show_reweigh_confirm(index)
		return

	_start_weighing(index)

func _show_reweigh_confirm(index: int) -> void:
	if _confirm_overlay != null:
		return

	var g = _grain_queue[index]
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

	var waste_lbs = float(g.get("weight_lbs", 0.0))
	var msg := Label.new()
	msg.text = "Reweigh %s?\n\nThis will WASTE %.1f lbs of grain already poured!\nThat grain is gone from your inventory.\n(previous accuracy: %.0f%%)" % [g.get("grain_name", "?"), waste_lbs, prev_acc * 100.0]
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

	# Check if there's enough grain in inventory to reweigh
	var inv_var = str(g.get("inventory_var", ""))
	var _can_reweigh = true
	if inv_var != "":
		var inv = get_node_or_null("/root/IngredientInventory")
		if inv != null:
			var remaining = float(inv.get(inv_var)) if inv.get(inv_var) != null else 0.0
			remaining += inv.farm_malt(inv_var)   # farm-grown bags count too
			var sm_r = get_node_or_null("/root/SiloManager")
			if sm_r:
				remaining += sm_r.total_lbs_of(inv_var)   # and silo stock
			if remaining < waste_lbs:
				_can_reweigh = false
				yes_btn.disabled = true
				msg.text += "\n\nNot enough grain in inventory to reweigh! (%.1f lbs left)" % remaining

	yes_btn.pressed.connect(func():
		_confirm_overlay.queue_free()
		_confirm_overlay = null
		_status[index]["weighed"] = false
		_status[index]["accuracy"] = 0.0
		# Restore list item appearance
		var tag = "BASE" if _grain_queue[index].get("is_base", false) else "SPEC"
		var text = "[%s] %s — %.1f lbs" % [tag, _grain_queue[index].get("grain_name", "?"), _grain_queue[index].get("weight_lbs", 0.0)]
		_grain_list.set_item_text(index, text)
		_grain_list.set_item_custom_fg_color(index, Color(1.0, 1.0, 1.0))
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

# ─── Start Weighing a Specific Grain ────────────────────────────────────────

func _start_weighing(index: int) -> void:
	_active_index = index
	var entry = _grain_queue[index]
	_current_grain_name = str(entry.get("grain_name", "Unknown"))
	_current_total_lbs  = float(entry.get("weight_lbs", 0.0))
	_current_is_base    = bool(entry.get("is_base", false))
	_current_inventory_var = str(entry.get("inventory_var", ""))
	print("[WEIGH] Start weighing '%s' — inventory_var='%s', total=%.1f lbs" % [_current_grain_name, _current_inventory_var, _current_total_lbs])
	_current_fill_scores.clear()
	_weighed_so_far = 0.0
	_current_silo_lbs = 0.0
	_current_source = "regular"
	_current_farm_star = 0
	_current_supplier_star = 0
	_current_source_q = MaltQuality.PURCHASED
	_current_silo_id = -1

	grain_name_label.text = _current_grain_name
	accuracy_label.visible = false

	# Build a list of every distinct source for this grain — purchased, each farm-bag
	# grade, and each silo — so the player can pick exactly which (and what quality).
	var sources := _gather_sources(_current_inventory_var)
	if sources.size() > 1:
		_show_source_list_dialog(sources)
	elif sources.size() == 1:
		_pick_source(sources[0])
	else:
		_current_source = "regular"
		_begin_weigh_phases()

## All places this grain can come from: { kind, lbs, q, label, star?, silo_id? }.
func _gather_sources(v: String) -> Array:
	var out: Array = []
	if v == "":
		return out
	var inv = get_node_or_null("/root/IngredientInventory")
	var sm = get_node_or_null("/root/SiloManager")
	var gm = get_node_or_null("/root/GameManager")
	var farm_name: String = gm.get_farm_name() if gm else "Farm"

	if inv:
		var pv = inv.get(v)
		var pl: float = float(pv) if pv != null else 0.0
		if pl > 0.5:
			out.append({ "kind": "regular", "lbs": pl, "q": MaltQuality.PURCHASED, "label": "Riverbend Malting" })
		# Bought sacks off the 3★ standard (Clonewood 2★ / rough 1★, Copper Kiln 4★).
		var ms = get_node_or_null("/root/MaltSupplyState")
		var bb: Dictionary = inv.bought_malt_band(v) if inv.has_method("bought_malt_band") else {}
		for sk in bb.keys():
			var blbs := float(bb[sk])
			if blbs > 0.5:
				out.append({ "kind": "supplier_bag", "star": int(sk), "lbs": blbs,
					"q": MaltQuality.quality_for_star(int(sk)),
					"label": ms.supplier_name(ms.supplier_for_star(int(sk))) if ms else "Bought malt" })
		var fb: Dictionary = inv.farm_malt_bands.get(v, {})
		for sk in fb.keys():
			var lbs := float(fb[sk])
			if lbs > 0.5:
				out.append({ "kind": "farm_bag", "star": int(sk), "lbs": lbs,
					"q": MaltQuality.quality_for_star(int(sk)), "label": "%s bags" % farm_name })
	if sm:
		for silo in sm.silos_with_grain(v):
			var sid: int = int(silo["id"])
			out.append({ "kind": "silo", "silo_id": sid, "lbs": float(silo["lbs"]),
				"q": float(sm.avg_quality(sid)),
				"label": "%s (next %s)" % [sm.display_name_for(sid), MaltQuality.stars(float(sm.next_quality(sid)))] })

	out.sort_custom(func(a, b): return float(a["q"]) > float(b["q"]))   # best grade first
	return out

func _show_source_list_dialog(sources: Array) -> void:
	if _silo_dialog != null:
		return
	var dlg := _make_modal("Weigh %s from…" % _current_grain_name,
		"Recipe needs %.1f lbs — pick a source." % _current_total_lbs)
	var vb: VBoxContainer = dlg["vbox"]
	for src in sources:
		var s: Dictionary = src
		var btn := Button.new()
		btn.text = "%s  —  %s · %d lbs" % [s["label"], MaltQuality.stars(float(s["q"])), int(round(float(s["lbs"])))]
		btn.custom_minimum_size = Vector2(0, 42)
		btn.pressed.connect(func():
			_close_silo_dialog()
			_pick_source(s)
		)
		vb.add_child(btn)
	add_child(_silo_dialog)

func _pick_source(src: Dictionary) -> void:
	_current_source_q = float(src.get("q", MaltQuality.PURCHASED))
	match String(src.get("kind", "regular")):
		"farm_bag":
			_current_source = "farm_bag"
			_current_farm_star = int(src.get("star", 3))
			_begin_weigh_phases()
		"supplier_bag":
			_current_source = "supplier_bag"
			_current_supplier_star = int(src.get("star", 3))
			_begin_weigh_phases()
		"silo":
			_current_source = "silo"
			_current_silo_id = int(src.get("silo_id", -1))
			_do_silo_pull_from(_current_silo_id)
		_:
			_current_source = "regular"
			_begin_weigh_phases()

## Pull the grain from a chosen silo (FIFO, bottom-first; auto-falls-back to other
## silos of the same grain). Any shortfall is weighed from purchased bags.
func _do_silo_pull_from(silo_id: int) -> void:
	var sm = get_node_or_null("/root/SiloManager")
	if sm == null:
		_current_source = "regular"
		_begin_weigh_phases()
		return
	var need := _current_total_lbs
	var silo_q: float = float(sm.avg_quality(silo_id))
	var pulled: float = sm.pull_grain(_current_inventory_var, need, silo_id)
	_current_silo_lbs = pulled
	_note_malt(pulled, silo_q, true)
	if pulled >= need - 0.01:
		_complete_current_grain(1.0)
	else:
		_current_total_lbs = need - pulled     # weigh the rest from purchased bags
		_current_source = "regular"
		_current_source_q = MaltQuality.PURCHASED
		_begin_weigh_phases()

## Set up the bag + scale phases for whatever `_current_total_lbs` remains (after
## any silo pull). Completes immediately if nothing is left to weigh.
func _begin_weigh_phases() -> void:
	_bags_needed = int(floor(_current_total_lbs / BAG_WEIGHT_LBS))
	_remaining_to_weigh = fmod(_current_total_lbs, BAG_WEIGHT_LBS)
	_bags_moved = 0

	if _current_total_lbs <= 0.01:
		# Fully covered by silo (or nothing to weigh)
		_complete_current_grain(1.0)
	elif _bags_needed > 0:
		_enter_bag_phase()
	elif _remaining_to_weigh > 0.0:
		_enter_scale_phase()
	else:
		# Exact multiple of 50 lbs, no remainder
		_complete_current_grain(1.0)

# ─── Silo Pull ───────────────────────────────────────────────────────────────

# Builds a centered modal into _silo_dialog (dark bg + panel + title/subtitle) and
# returns { "vbox": VBoxContainer }. Caller adds buttons then add_child(_silo_dialog).
func _make_modal(title_text: String, subtitle_text: String = "") -> Dictionary:
	_silo_dialog = CanvasLayer.new()
	_silo_dialog.layer = 2
	_silo_dialog.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.0, 0.0, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_silo_dialog.add_child(bg)

	var cpanel := PanelContainer.new()
	cpanel.custom_minimum_size = Vector2(440, 0)
	cpanel.anchor_left = 0.5
	cpanel.anchor_top = 0.5
	cpanel.anchor_right = 0.5
	cpanel.anchor_bottom = 0.5
	cpanel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cpanel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_silo_dialog.add_child(cpanel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.custom_minimum_size = Vector2(400, 0)
	cpanel.add_child(vb)

	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	if subtitle_text != "":
		var info := Label.new()
		info.text = subtitle_text
		info.add_theme_font_size_override("font_size", 13)
		info.add_theme_color_override("font_color", Color(0.8, 0.78, 0.65))
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(info)

	vb.add_child(HSeparator.new())
	return { "vbox": vb }

func _close_silo_dialog() -> void:
	if _silo_dialog != null:
		_silo_dialog.queue_free()
		_silo_dialog = null

# ─── BAG PHASE ──────────────────────────────────────────────────────────────

func _enter_bag_phase() -> void:
	_phase = Phase.BAGS

	if _current_is_base:
		phase_label.text = "BASE MALT — Move Bags"
	else:
		phase_label.text = "SPECIALTY MALT — Move Bags"

	instruction_label.text = "Click the button (or press E) to move a 50 lb bag to the mill."
	_update_bags_display()

	bag_move_button.visible = true
	scale_bar.visible = false
	target_marker.visible = false
	weight_label.visible = false
	dump_button.visible = false
	pour_button.visible = false
	bucket_label.visible = false
	target_label.text = ""

func _update_bags_display() -> void:
	bags_label.text = "Bags: %d / %d moved" % [_bags_moved, _bags_needed]
	if _remaining_to_weigh > 0.0:
		bags_label.text += "  (+ %.1f lbs to weigh after)" % _remaining_to_weigh

func _on_bag_move_pressed() -> void:
	if _phase != Phase.BAGS:
		return
	_move_one_bag()

func _move_one_bag() -> void:
	_bags_moved += 1
	# Consume 50 lbs from inventory for this bag
	_consume_from_inventory(BAG_WEIGHT_LBS)
	bag_moved.emit(_current_grain_name, _bags_needed - _bags_moved)
	_update_bags_display()

	if _bags_moved >= _bags_needed:
		bag_move_button.visible = false
		bags_label.text = "All %d bags moved!" % _bags_needed
		if _remaining_to_weigh > 0.0:
			_enter_scale_phase()
		else:
			_complete_current_grain(1.0)

# ─── SCALE / POUR PHASE ─────────────────────────────────────────────────────

func _enter_scale_phase() -> void:
	_phase = Phase.SCALE_POUR
	_bucket_lbs = 0.0
	_pouring = false
	_pour_button_held = false
	_current_pour_speed = POUR_SPEED_BASE

	var still_need = _remaining_to_weigh - _weighed_so_far
	_scale_target_lbs = min(still_need, BUCKET_CAPACITY)

	if _current_is_base:
		phase_label.text = "BASE MALT — Weigh Remainder"
	else:
		phase_label.text = "SPECIALTY MALT — Weigh"

	instruction_label.text = "Hold 'Pour' or E to pour — W to speed up, S to slow down  (pad: hold A to pour, either stick ▲ faster / ▼ slower)"
	target_label.text = "Target: %.2f lbs  |  Bucket max: 30 lbs" % _scale_target_lbs

	if still_need > BUCKET_CAPACITY:
		bucket_label.text = "Will need multiple bucket fills"
	else:
		bucket_label.text = ""
	bucket_label.visible = still_need > BUCKET_CAPACITY

	var bar_max = max(_scale_target_lbs * 1.3, BUCKET_CAPACITY)
	scale_bar.max_value = bar_max
	scale_bar.value = 0.0
	scale_bar.visible = true

	target_marker.text = "▼ %.2f lbs" % _scale_target_lbs
	target_marker.visible = true

	weight_label.text = "0.00 lbs"
	weight_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	weight_label.visible = true

	pour_button.visible = true
	bag_move_button.visible = false
	dump_button.visible = false
	accuracy_label.visible = false
	bags_label.text = ""
	flow_label.visible = true
	_bag_visual_container.visible = true
	_update_flow_label()
	_update_bag_tilt()
	_update_tick_marks()

func _do_pour(delta: float) -> void:
	if _phase != Phase.SCALE_POUR:
		return
	_pouring = true
	_bucket_lbs += _current_pour_speed * delta
	scale_bar.value = _bucket_lbs
	_update_weight_display()
	_update_flow_label()

	if _bucket_lbs >= BUCKET_CAPACITY * 1.15:
		_bucket_lbs = BUCKET_CAPACITY * 1.15
		scale_bar.value = _bucket_lbs
		_stop_pour()

## Letting go of Pour only PAUSES the fill: the bucket keeps what's in it and
## the target stays the same, so you can top it up. The fill is scored only
## when you dump (button, Q, or pad X).
func _stop_pour() -> void:
	if not _pouring:
		return
	_pouring = false
	_pour_button_held = false
	if _bucket_lbs > 0.0:
		dump_button.visible = true
		instruction_label.text = "Paused at %.2f / %.2f lbs — hold Pour/E to add more, or 'Dump into Mill' (Q / pad X) when you're on target" % [_bucket_lbs, _scale_target_lbs]

func _finish_bucket_fill() -> void:
	_phase = Phase.DUMP_WAIT

	var diff = abs(_bucket_lbs - _scale_target_lbs)
	diff *= _speed_forgiveness_mult(_current_pour_speed)
	var fill_accuracy = _calc_accuracy(diff)
	_current_fill_scores.append(fill_accuracy)

	var grade: String
	var col: Color
	if fill_accuracy >= 0.95:
		grade = "PERFECT!"
		col = Color(0.4, 1.0, 0.4)
	elif fill_accuracy >= 0.7:
		grade = "Good!"
		col = Color(1.0, 0.9, 0.3)
	elif fill_accuracy >= 0.4:
		grade = "Off target"
		col = Color(1.0, 0.6, 0.3)
	else:
		grade = "Way off!"
		col = Color(1.0, 0.4, 0.3)

	accuracy_label.visible = true
	accuracy_label.add_theme_color_override("font_color", col)
	accuracy_label.text = "%s  (%.2f lbs — target was %.2f)" % [grade, _bucket_lbs, _scale_target_lbs]

	instruction_label.text = "Click 'Dump into Mill' or press E"
	dump_button.visible = true
	pour_button.visible = false
	flow_label.visible = false
	_bag_visual_container.visible = false

func _on_dump_button_pressed() -> void:
	if _phase == Phase.DUMP_WAIT:
		_do_dump()
	elif _phase == Phase.SCALE_POUR:
		_dump_paused_fill()

## Dump straight from a paused pour: score the bucket, tip it in, and keep the
## grade visible if another bucket follows.
func _dump_paused_fill() -> void:
	if _pouring or _bucket_lbs <= 0.0:
		return
	_finish_bucket_fill()
	var grade_text: String = accuracy_label.text
	var grade_col: Color = accuracy_label.get_theme_color("font_color")
	_do_dump()
	if _phase == Phase.SCALE_POUR:
		accuracy_label.text = "Last bucket: " + grade_text
		accuracy_label.add_theme_color_override("font_color", grade_col)
		accuracy_label.visible = true

func _do_dump() -> void:
	bucket_dumped.emit(_current_grain_name, _bucket_lbs)
	# Consume the poured amount from inventory
	_consume_from_inventory(_bucket_lbs)
	_weighed_so_far += _bucket_lbs
	_bucket_lbs = 0.0

	var still_need = _remaining_to_weigh - _weighed_so_far
	if still_need > 0.5:
		_enter_scale_phase()
	else:
		# Weight accuracy by pounds: bags + silo are perfect (1.0), scale pours use
		# their scores.
		var bag_lbs = _bags_needed * BAG_WEIGHT_LBS
		var scale_lbs = _remaining_to_weigh
		var scale_acc = _average(_current_fill_scores)
		var total_lbs = bag_lbs + scale_lbs + _current_silo_lbs
		var weighted_acc: float
		if total_lbs > 0.0:
			weighted_acc = (bag_lbs * 1.0 + _current_silo_lbs * 1.0 + scale_lbs * scale_acc) / total_lbs
		else:
			weighted_acc = 1.0
		_record_weigh_habit()
		_complete_current_grain(weighted_acc)

## Logs this grain's SCALE-portion weigh-out (target vs. what you actually
## poured) to BrewingHabits, so an auto-brew employee can learn your habits.
## Bag/silo lbs are exact and skipped — only a hand-poured scale phase (i.e.
## you actually used the scale at least once) carries any habit signal.
func _record_weigh_habit() -> void:
	if _current_fill_scores.is_empty():
		return
	var hb = get_node_or_null("/root/BrewingHabits")
	if hb:
		hb.record_grain(_current_inventory_var, _current_grain_name, _remaining_to_weigh, _weighed_so_far)

# ─── Complete a Single Grain ─────────────────────────────────────────────────

func _complete_current_grain(accuracy: float) -> void:
	_phase = Phase.IDLE

	if _active_index >= 0 and _active_index < _status.size():
		_status[_active_index]["weighed"] = true
		_status[_active_index]["accuracy"] = accuracy

		# Grey out in list
		var g = _grain_queue[_active_index]
		var tag = "BASE" if g.get("is_base", false) else "SPEC"
		var acc_pct = "%.0f%%" % (accuracy * 100.0)
		var silo_note = ""
		if _current_silo_lbs > 0.0:
			silo_note = "  [SILO %d lbs]" % int(round(_current_silo_lbs))
		_grain_list.set_item_text(_active_index, "[%s] %s — %.1f lbs  ✓ %s%s" % [tag, g.get("grain_name", "?"), g.get("weight_lbs", 0.0), acc_pct, silo_note])
		_grain_list.set_item_custom_fg_color(_active_index, Color(0.45, 0.45, 0.4))

	grain_addition_complete.emit(_current_grain_name, accuracy)
	_active_index = -1

	# Deselect, then park the highlight on the next unweighed grain so a pad
	# player just presses A (selecting by code doesn't start it).
	_grain_list.deselect_all()
	var next := -1
	for i in range(_status.size()):
		if not _status[i]["weighed"]:
			next = i
			break

	# Reset right side
	_hide_weighing_ui()
	grain_name_label.text = "Select next grain from the list"
	instruction_label.text = "Click another grain to weigh, or hit Finish when done."
	if next >= 0:
		_grain_list.select(next)
		_grain_list.ensure_current_is_visible()
		_grain_list.call_deferred("grab_focus")
		instruction_label.text = "✓ %.0f%% — next up: %s…" % [accuracy * 100.0, _grain_queue[next].get("grain_name", "?")]
		_auto_next(next)
	_update_finish_button()

## The next grain in line starts by itself after a beat (time to read the score),
## unless the player already picked something else.
func _auto_next(i: int) -> void:
	await get_tree().create_timer(AUTO_NEXT_DELAY, true).timeout
	if is_instance_valid(self) and _phase == Phase.IDLE and i < _status.size() and not _status[i]["weighed"]:
		_on_grain_selected(i)

func _hide_weighing_ui() -> void:
	scale_bar.visible = false
	_tick_container.visible = false
	_bag_visual_container.visible = false
	target_marker.visible = false
	weight_label.visible = false
	dump_button.visible = false
	pour_button.visible = false
	bag_move_button.visible = false
	bucket_label.visible = false
	flow_label.visible = false
	target_label.text = ""
	phase_label.text = ""
	bags_label.text = ""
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
	grain_name_label.text = ""
	phase_label.text = "ALL GRAIN WEIGHED!"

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

	instruction_label.text = "Grain weighing complete! Close to continue."
	close_button.text = "Done"
	finish_button.visible = false

	# Record the weighed-out batch in WeighedBatches
	if _recipe_name != "":
		var wb = get_node_or_null("/root/WeighedBatches")
		if wb:
			wb.add_malt_batch(_recipe_name, avg, _brew_bbl, weighed_malt_quality(), _used_homegrown)

	all_grain_weighed.emit(avg)

# ─── Frame Update ────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _phase == Phase.SCALE_POUR or _phase == Phase.DUMP_WAIT:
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
		# Controller works like W/S: either stick UP tips the bag more (faster
		# flow), DOWN tips it back (slower, down to a trickle); further = changes
		# quicker. Hold A to pour at the set flow.
		var up: float = PadUI.pour_stick()
		if up != 0.0:
			_current_pour_speed = clampf(_current_pour_speed + up * FLOW_CHANGE_RATE * delta, PAD_TRICKLE_SPEED, POUR_SPEED_MAX)
			_update_flow_label()
		# Update bag tilt visual every frame
		_update_bag_tilt()

		var e_held = Input.is_action_pressed("interact")
		if e_held or _pour_button_held:
			_do_pour(delta)
		elif _pouring:
			_stop_pour()

# ─── Input ───────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	# During pouring, consume W/S so they don't navigate the grain list
	if _phase == Phase.SCALE_POUR and event is InputEventKey:
		if event.keycode == KEY_W or event.keycode == KEY_S:
			get_viewport().set_input_as_handled()
			return
	# Q / pad X dumps a paused fill
	if _phase == Phase.SCALE_POUR and event.is_action_pressed("alt_action") and not event.is_echo():
		_dump_paused_fill()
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
		Phase.DUMP_WAIT:
			_do_dump()
			get_viewport().set_input_as_handled()

# ─── Close / Cancel ─────────────────────────────────────────────────────────

func _on_close() -> void:
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

# ─── Accuracy Calculation ────────────────────────────────────────────────────

static func _calc_accuracy(diff: float) -> float:
	if diff <= PERFECT_TOLERANCE:
		return 1.0
	if diff <= GOOD_TOLERANCE:
		return lerp(1.0, 0.7, (diff - PERFECT_TOLERANCE) / (GOOD_TOLERANCE - PERFECT_TOLERANCE))
	if diff <= MAX_PENALTY_LBS:
		return lerp(0.7, 0.0, (diff - GOOD_TOLERANCE) / (MAX_PENALTY_LBS - GOOD_TOLERANCE))
	return 0.0

# ─── Helpers ─────────────────────────────────────────────────────────────────

func _consume_from_inventory(amount_lbs: float) -> void:
	if _current_inventory_var == "":
		print("[WEIGH] WARNING: No inventory_var set for '%s' — cannot consume!" % _current_grain_name)
		return
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		print("[WEIGH] WARNING: IngredientInventory not found!")
		return
	# farm_bag → the chosen star band of home-grown bags; regular → purchased bags.
	# (Silo pulls already deducted SiloManager; their remainder weighs as "regular".)
	if _current_source == "farm_bag":
		inv.consume_farm_malt_band(_current_inventory_var, _current_farm_star, amount_lbs)
	elif _current_source == "supplier_bag":
		inv.consume_bought_malt_band(_current_inventory_var, _current_supplier_star, amount_lbs)
	else:
		inv.consume(_current_inventory_var, amount_lbs)
	_note_malt(amount_lbs, _current_source_q, _current_source == "farm_bag")
	print("[WEIGH] Consumed %.2f lbs of '%s' from %s" % [
		amount_lbs, _current_grain_name, _current_source])

## Tally malt into the grain bill's lbs-weighted grade.
func _note_malt(lbs: float, quality: float, homegrown: bool) -> void:
	if lbs <= 0.0:
		return
	_malt_q_lbs += lbs * quality
	_malt_lbs += lbs
	if homegrown:
		_used_homegrown = true

## Lbs-weighted grade of everything weighed for this recipe (bought 3★ if none).
func weighed_malt_quality() -> float:
	return _malt_q_lbs / _malt_lbs if _malt_lbs > 0.0 else MaltQuality.PURCHASED

## Target line: dark outline + bright red core, a bit taller than the bar so it
## reads against both the empty track and the fill.
static func _make_target_line() -> Control:
	var line := Control.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.visible = false
	var outline := ColorRect.new()
	outline.name = "Outline"
	outline.color = Color(0.05, 0.05, 0.05, 0.9)
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(outline)
	var core := ColorRect.new()
	core.name = "Core"
	core.color = Color(1.0, 0.2, 0.15)
	core.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(core)
	return line

static func _place_target_line(line: Control, frac: float, bar_w: float, bar_h: float) -> void:
	if line == null:
		return
	if frac <= 0.0 or bar_w <= 0.0:
		line.visible = false
		return
	frac = clampf(frac, 0.0, 1.0)
	var overhang := 4.0
	line.visible = true
	line.position = Vector2(frac * bar_w - 3.0, -overhang)
	line.size = Vector2(6.0, bar_h + overhang * 2.0)
	var outline: ColorRect = line.get_node("Outline")
	outline.position = Vector2.ZERO
	outline.size = line.size
	var core: ColorRect = line.get_node("Core")
	core.position = Vector2(1.5, 1.0)
	core.size = Vector2(3.0, line.size.y - 2.0)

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

	_place_target_line(_target_line, _scale_target_lbs / bar_max, bar_width, scale_bar.size.y)

	for entry in _tick_labels:
		var lbl: Label = entry["label"]
		var val: int = entry["value"]
		if float(val) > bar_max:
			lbl.visible = false
			continue
		lbl.visible = true
		var frac = float(val) / bar_max
		var x_pos = frac * bar_width
		# Center the label on the tick position
		lbl.position = Vector2(x_pos - 12, 0)
		lbl.custom_minimum_size = Vector2(24, 18)

func _update_bag_tilt() -> void:
	if _bag_visual_container == null or _bag_rect == null:
		return
	# Map pour speed (1..15) to tilt angle (5°..55°)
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

	# Update bucket fill level
	_update_bucket_fill()

func _update_bucket_fill() -> void:
	if _bucket_fill == null:
		return
	# Fill fraction: how full the bucket is relative to target (or capacity)
	var fill_max = _scale_target_lbs if _scale_target_lbs > 0.0 else BUCKET_CAPACITY
	var fill_frac = clampf(_bucket_lbs / fill_max, 0.0, 1.15)
	var fill_h = fill_frac * _bucket_fill_max_h
	# Grow upward from the bottom of the bucket interior
	# Bucket inner bottom is at y=74+44=118, so fill goes from 118-fill_h to 118
	_bucket_fill.position.y = 118.0 - fill_h
	_bucket_fill.size.y = fill_h
	_bucket_fill.custom_minimum_size.y = fill_h
	# Color shifts: golden → amber as it fills past target
	if _bucket_lbs > _scale_target_lbs + GOOD_TOLERANCE:
		_bucket_fill.color = Color(0.9, 0.35, 0.2)  # overfilled — reddish
	elif _bucket_lbs > _scale_target_lbs - PERFECT_TOLERANCE:
		_bucket_fill.color = Color(0.5, 0.85, 0.4)  # near target — green
	else:
		_bucket_fill.color = Color(0.72, 0.58, 0.3)  # normal — golden grain

func _update_flow_label() -> void:
	if flow_label == null:
		return
	var pct = maxf(0.0, (_current_pour_speed - POUR_SPEED_MIN) / (POUR_SPEED_MAX - POUR_SPEED_MIN) * 100.0)
	flow_label.text = "Flow: %.0f%%  (W ▲ / S ▼ · pad: either stick ▲▼, hold A to pour)" % pct
	# Color shifts from blue (slow) to yellow (medium) to red (fast)
	if pct < 50.0:
		flow_label.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
	elif pct < 80.0:
		flow_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	else:
		flow_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))

func _update_weight_display() -> void:
	weight_label.text = "%.2f lbs" % _bucket_lbs
	var diff = abs(_bucket_lbs - _scale_target_lbs)
	if diff <= PERFECT_TOLERANCE:
		weight_label.add_theme_color_override("font_color", Color(0.3, 0.9, 0.3))
	elif diff <= GOOD_TOLERANCE:
		weight_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.3))
	elif _bucket_lbs > _scale_target_lbs:
		weight_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))
	else:
		weight_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))

static func _average(arr: Array) -> float:
	if arr.is_empty():
		return 1.0
	var s = 0.0
	for v in arr:
		s += v
	return s / arr.size()
