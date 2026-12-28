# beer_keg_interaction.gd
# Makes a BeerKeg clickable + E-key interactable.
# Shows context menus: pick up / put down, clean, view info.
# Attach as a child Node of a BeerKeg StaticBody2D.
extends Node
class_name BeerKegInteraction

var _keg = null              # BeerKeg parent
var _valve: TankValve = null  # Valve on top for hose connections
var _player_inside: bool = false
var _area: Area2D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_keg = get_parent()
	if _keg == null or not (_keg is BeerKeg):
		push_warning("[BeerKegInteraction] Parent is not a BeerKeg")
		_keg = null
		return

	_spawn_valve()
	_create_proximity_area()
	print("[BeerKegInteraction] Ready on Beer Keg #%d (%s)" % [_keg.keg_id, _keg.get_size_label()])

# ─── Valve ─────────────────────────────────────────────────────────────

func _spawn_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "KegValve"
	_valve.valve_id = "keg_input"
	_valve.valve_size = 12.0
	# Valve near the top of the keg
	_valve.valve_offset = Vector2(0, -15)
	# Keep the click target, but don't paint the "+" box over the toon keg art
	# (the keg's own interact area opens the same menu on click).
	_valve.draw_marker = false
	_keg.add_child.call_deferred(_valve)
	_valve.valve_clicked.connect(_on_valve_clicked)

func _on_valve_clicked(_valve_ref) -> void:
	if not _any_menu_open():
		_open_keg_menu()

# ─── Proximity Detection ──────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "BeerKegInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(100, 100)
	col.shape = shape
	_area.add_child(col)
	_keg.add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			if _keg and _keg.get("is_on_tap") == true:
				return   # keg is on a tap — let the tap handle [E], don't register
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, _keg, _keg_label())
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)

# ─── Input Handling ────────────────────────────────────────────────────

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _any_menu_open():
			_open_keg_menu()

func _input(event: InputEvent) -> void:
	if _keg == null:
		return
	# PERFORMANCE: only a left-click can open the keg menu. Bail on every other
	# event (mouse MOTION, key presses, etc.) BEFORE the expensive _any_menu_open()
	# scan. Previously every keg ran ~25 recursive whole-scene-tree searches on
	# every input event — a pallet of kegs made moving the mouse/walking lag hard.
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return
	if _is_click_on_keg(event.position):
		_open_keg_menu()
		get_viewport().set_input_as_handled()

	# E-key handled by VesselInteractionManager

## Called by VesselInteractionManager when this vessel wins the E-key contest.
## E-key = direct pickup (no popup).  Click still opens the full menu.
func interact_from_manager() -> void:
	if _keg == null:
		return
	if _keg.get("is_on_tap") == true:
		return   # on a tap — the tap owns [E] now
	if _any_menu_open():
		return

	print("[BeerKegInteraction] interact_from_manager() on Beer Keg #%d" % _keg.keg_id)

	var player := _find_player()

	# Put down if player is carrying this keg
	if _keg.is_being_carried:
		_keg.putdown()
		return

	# Player is carrying a DIFFERENT keg → their intent is to set it down, not to
	# open my menu. (Happens with full kegs: the player is slowed and still standing
	# among the source-pallet kegs, so this keg wins the E contest instead of the
	# carried one.) Put the carried keg down.
	if player and player.is_carrying_keg and is_instance_valid(player.carried_keg) \
			and player.carried_keg.has_method("putdown"):
		player.carried_keg.putdown()
		return

	# Pick up directly — no menu popup needed
	if player and not player.is_carrying_keg and not player.is_dragging_hose:
		_keg.pickup(player)
		return

	# Fallback: open the menu (e.g. player is already carrying something)
	_open_keg_menu()

## Called by BeerKeg.set_on_tap(). When the keg goes on a tap, immediately
## unregister from the VesselInteractionManager so [E] pours instead of
## picking the keg back up.
func notify_on_tap(on_tap: bool) -> void:
	if on_tap:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _is_click_on_keg(viewport_pos: Vector2) -> bool:
	if _keg == null:
		return false
	var visual = _keg.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = _keg.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(
		_keg.global_position + visual.position,
		visual.size
	)
	return rect.has_point(world_pos)

# ─── Keg Menu ─────────────────────────────────────────────────────────

func _open_keg_menu() -> void:
	if _any_menu_open():
		return

	var actions := _get_available_actions()
	if actions.is_empty():
		return

	var popup_layer := CanvasLayer.new()
	popup_layer.name = "BeerKegMenu"
	popup_layer.layer = 90
	popup_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _keg.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	popup_layer.add_child(bg)

	var panel := PanelContainer.new()
	var panel_w: float = 400.0
	var panel_h: float = 480.0 if (_keg.state == BeerKeg.KegState.FULL) else 280.0
	panel.custom_minimum_size = Vector2(panel_w, panel_h)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -panel_w / 2.0
	panel.offset_top = -panel_h / 2.0
	panel.offset_right = panel_w / 2.0
	panel.offset_bottom = panel_h / 2.0
	popup_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Beer Keg #%d — %s" % [_keg.keg_id, _keg.get_size_label()]
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var status := Label.new()
	status.text = _keg.get_status_text()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	# Show beer details if keg is full
	if _keg.state == BeerKeg.KegState.FULL and not _keg.batch_data.is_empty():
		vbox.add_child(HSeparator.new())
		var bd = _keg.batch_data
		_add_info_row(vbox, "Recipe", bd.get("recipe_name", "Unknown"))
		_add_info_row(vbox, "Style", bd.get("target_style", "Unknown"))
		if _keg.fill_date != "":
			_add_info_row(vbox, "Filled", _keg.fill_date)
		_add_info_row(vbox, "ABV", "%.1f%%" % bd.get("actual_abv", 0.0))
		_add_info_row(vbox, "IBU", "%.0f" % bd.get("actual_ibu", 0.0))
		if Seltzer.is_seltzer(bd):
			_add_info_row(vbox, "Color", Seltzer.color_text(bd))
			_add_info_row(vbox, "Flavor", "%s (%s)" % [Seltzer.flavor_names(bd), Seltzer.dose_text(bd)])
			_add_info_row(vbox, "Calories", "%d per 12 oz" % Seltzer.calories_of(bd))
		else:
			_add_info_row(vbox, "SRM", "%.1f" % bd.get("actual_srm", 0.0))
		if bd.has("finish_max"):
			_add_info_row(vbox, "Freshness", PeakFreshness.status(str(bd.get("target_style", "")), float(bd.get("cellar_days", 0)) + _keg.days_in_keg))
		_add_info_row(vbox, "Volume", "%.0f pints" % _keg.pints_in_keg)
		_add_info_row(vbox, "Capacity", "%.1f gal (%s)" % [_keg.get_capacity_gallons(), _keg.get_size_label()])

		# Clarity / filtering info
		var turb_desc: String = bd.get("turbidity_description", "")
		if turb_desc != "":
			_add_info_row(vbox, "Clarity", turb_desc)
		var filter_name: String = bd.get("filter_name", "")
		if filter_name != "" and filter_name != "None":
			_add_info_row(vbox, "Filter", filter_name)

		# Carbonation — the batch's actual CO2 level vs. its style's range.
		if bd.has("carb_level") and bd.has("carb_range_min"):
			var c_lvl: float = float(bd.get("carb_level", 0.0))
			var c_min: float = float(bd.get("carb_range_min", 0.0))
			var c_max: float = float(bd.get("carb_range_max", 0.0))
			var c_color: Color
			if c_lvl < c_min:
				c_color = Color(0.95, 0.6, 0.15)    # orange — flat
			elif c_lvl > c_max:
				c_color = Color(0.9, 0.85, 0.2)     # yellow — a bit hot
			else:
				c_color = Color(0.3, 0.9, 0.3)      # green — in range
			_add_info_row_colored(vbox, "Carbonation",
				"%.2f vol (target %.1f–%.1f)" % [c_lvl, c_min, c_max], c_color)

		vbox.add_child(HSeparator.new())

		# Scores section
		if _keg.quality_score > 0.0:
			var q_color: Color
			if _keg.quality_score >= 85.0:
				q_color = Color(0.3, 0.9, 0.3)   # green
			elif _keg.quality_score >= 70.0:
				q_color = Color(0.9, 0.85, 0.2)   # yellow
			elif _keg.quality_score >= 50.0:
				q_color = Color(0.95, 0.6, 0.15)  # orange
			else:
				q_color = Color(0.95, 0.25, 0.2)  # red
			_add_info_row_colored(vbox, "Quality", "%.0f / 100" % _keg.quality_score, q_color)
		if _keg.true_to_brand > 0.0:
			var ttb_color: Color
			if _keg.true_to_brand >= 85.0:
				ttb_color = Color(0.3, 0.9, 0.3)
			elif _keg.true_to_brand >= 70.0:
				ttb_color = Color(0.9, 0.85, 0.2)
			elif _keg.true_to_brand >= 50.0:
				ttb_color = Color(0.95, 0.6, 0.15)
			else:
				ttb_color = Color(0.95, 0.25, 0.2)
			_add_info_row_colored(vbox, "True to Brand", "%.0f / 100" % _keg.true_to_brand, ttb_color)

		# Cooler status
		if _keg.in_cooler:
			_add_info_row_colored(vbox, "Storage", "In Cooler", Color(0.3, 0.8, 0.9))
		elif _keg.nights_warm > 0:
			_add_info_row_colored(vbox, "Storage", "%d night%s warm!" % [_keg.nights_warm, "s" if _keg.nights_warm != 1 else ""], Color(0.95, 0.25, 0.2))
		else:
			_add_info_row(vbox, "Storage", "Not in cooler")
		vbox.add_child(HSeparator.new())

	# Action buttons
	for action in actions:
		var btn := Button.new()
		btn.text = action["label"]
		btn.custom_minimum_size = Vector2(0, 38)
		btn.disabled = not action.get("enabled", true)
		if action.has("tooltip"):
			btn.tooltip_text = action["tooltip"]
		if action.has("callback"):
			var callback: Callable = action["callback"]
			btn.pressed.connect(func():
				_close_menu(popup_layer)
				callback.call()
			)
		else:
			btn.pressed.connect(func(): _close_menu(popup_layer))
		vbox.add_child(btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(popup_layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(popup_layer)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _keg.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _get_available_actions() -> Array:
	var actions: Array = []

	# Pick Up / Put Down
	var player = _find_player()
	if _keg.is_being_carried:
		actions.append({
			"label": "Put Down",
			"enabled": true,
			"tooltip": "Set the keg down here",
			"callback": func():
				_keg.putdown()
		})
	elif player and not player.is_carrying_keg and not player.is_dragging_hose:
		actions.append({
			"label": "Pick Up",
			"enabled": true,
			"tooltip": "Carry this keg (full = slow movement)",
			"callback": func():
				_keg.pickup(player)
		})

	match _keg.state:
		BeerKeg.KegState.EMPTY:
			actions.append({
				"label": "Clean Keg",
				"enabled": not _keg.is_clean and not _keg.is_being_carried,
				"tooltip": "Rinse and sanitize the keg" if not _keg.is_clean else "Keg is already clean",
				"callback": func():
					_keg.clean()
					print("[BeerKegInteraction] Keg #%d cleaned" % _keg.keg_id)
			})
		BeerKeg.KegState.FULL:
			actions.append({
				"label": "Discard Beer",
				"enabled": true,
				"tooltip": "Dump the beer — keg needs cleaning after",
				"callback": func():
					_keg.empty_keg()
					print("[BeerKegInteraction] Beer discarded from Keg #%d" % _keg.keg_id)
			})

	return actions

# ─── Helpers ──────────────────────────────────────────────────────────

## The [E] prompt / interaction label for this keg: the beer name when full so
## the player can tell full kegs apart on a pallet, or "Empty" when there's no
## beer. Falls back to the keg id if state is odd.
func _keg_label() -> String:
	if _keg == null:
		return "Beer Keg"
	if _keg.state == BeerKeg.KegState.FULL:
		var nm := ""
		var bd = _keg.batch_data
		if bd is Dictionary:
			nm = str(bd.get("recipe_name", ""))
		return "Keg — %s" % (nm if nm != "" else "Beer")
	return "Keg — Empty"

func _find_player() -> CharacterBody2D:
	var players = get_tree().get_nodes_in_group("player")
	for p in players:
		if p is CharacterBody2D:
			return p as CharacterBody2D
	return null

func _add_info_row(parent: VBoxContainer, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(110, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 13)
	val.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

func _add_info_row_colored(parent: VBoxContainer, label_text: String, value_text: String, value_color: Color) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(110, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", value_color)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for mn in ["FermentorMenu", "BrightTankMenu", "CipPopup", "BbtCipPopup",
			   "TankReadsPopup", "VesselMenu", "BrewhouseMenu", "LauterFlowPanel",
			   "ComputerMenu", "GlassStorageMenu", "RecipeCreation",
			   "GrainOutMinigame", "PackagingLineMenu", "DEFilterMenu",
			   "CentrifugeMenu", "CrossFlowMenu",
			   "HoseValvePicker", "BbtHoseValvePicker", "BadConnectionWarning",
			   "YeastHarvestPopup", "YeastInfoPopup", "YeastPitchPopup",
			   "YeastKegMenu", "BeerKegMenu", "WasteOutMinigame",
			   "PartsConnectionMenu", "PartsBuilder3D", "ValveChoicePopup",
			   "PartsEditPopup", "ValveManagerPopup"]:
		var node = scene.find_child(mn, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false
