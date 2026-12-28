# bright_tank_interaction.gd
# Makes a BrightTank clickable + E-key interactable.
# Spawns a visible valve square on the front of the tank footprint.
# Attach as a child Node of a BrightTank StaticBody2D.
extends Node
class_name BrightTankInteraction

var _tank = null             # BrightTank parent (untyped to avoid parse-order issues)
var _valve = null             # TankValve (front valve square)
var _player_inside: bool = false
var _area: Area2D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_tank = get_parent()
	if _tank == null or not _tank.has_method("tap"):
		push_warning("[BrightTankInteraction] Parent is not a BrightTank — has_method check failed")
		_tank = null
		return

	_spawn_front_valve()
	_create_proximity_area()
	print("[BrightTankInteraction] Ready on BT #%d" % _tank.tank_id)

# ─── Live Label (updates every frame to show tank status) ────────────────

var _label_update_timer: float = 0.0
const LABEL_UPDATE_INTERVAL: float = 0.5

func _process(delta: float) -> void:
	if _tank == null:
		return
	_label_update_timer += delta
	if _label_update_timer < LABEL_UPDATE_INTERVAL:
		return
	_label_update_timer = 0.0
	_update_tank_label()
	_auto_keg_flow()

## Couplers on this tank's pathway that hold a clean empty keg fill it on their
## own once the beer is carbonated — no menu click (user 12-17: "kegs in the keg
## zone with keg couplers hooked up but not filling"). Covers lone kegs snapped
## to a coupler AND the keg zone's coupled pallet batch (those kegs sit on the
## couplers too). Flat beer still waits for Force Carbonate.
func _auto_keg_flow() -> void:
	if not _tank.has_method("is_ready_to_package") or not _tank.is_ready_to_package():
		return
	if _tank.has_method("cip_is_running") and _tank.cip_is_running():
		return
	for keg in _find_all_keg_targets():
		if not is_instance_valid(keg) or not (keg is BeerKeg):
			continue
		# Pallet kegs belong to the keg zone. Filling them here as well starts a
		# second batch and fights the coupler hand-off.
		if bool(keg.get_meta("on_pallet", false)):
			continue
		if (keg as BeerKeg).can_receive():
			_do_keg_out(keg as BeerKeg)
		if _tank.pints_remaining <= 0.0:
			break

func _update_tank_label() -> void:
	var lbl = _tank.get_node_or_null("Label") as Label
	if lbl == null:
		return
	var name_str: String = _tank.get_display_name() if _tank.has_method("get_display_name") else "BT %d" % _tank.tank_id
	# A background CIP shows its remaining time no matter the underlying state.
	if _tank.has_method("cip_is_running") and _tank.cip_is_running():
		var what: String = "Caustic" if _tank.cip_phase == "caustic_running" else "Sani"
		lbl.text = "%s\nCIP: %s %dm" % [name_str, what, _tank.cip_minutes_left()]
		_update_fill_bar(0.0)
		return
	if str(_tank.get("cip_phase")) == "caustic_done":
		lbl.text = "%s\nCIP: rinse & sani" % name_str
		_update_fill_bar(0.0)
		return
	var fill_frac: float = 0.0
	match _tank.state:
		0:  # EMPTY
			lbl.text = "%s\n%s" % [name_str, "Clean" if _tank.is_clean else "Dirty"]
		1:  # CONDITIONING
			fill_frac = _tank.pints_remaining / maxf(_tank.pints_total, 1.0)
			var recipe: String = _tank.batch_data.get("recipe_name", "Beer")
			var carb_tag: String = ""
			var bbl_now: float = _tank.beer_fill_fraction() * _tank.capacity_bbl
			if _tank.has_method("is_filling_from_filter") and _tank.is_filling_from_filter():
				carb_tag = "\nFilling — %.1f BBL" % bbl_now
			elif _tank.has_method("is_draining_to_kegs") and _tank.is_draining_to_kegs():
				carb_tag = "\nKegging — %.1f BBL left" % bbl_now
			elif _tank.carb_active:
				carb_tag = "\nCarbonating %d%%" % int(round(_tank.get_carb_progress() * 100.0))
			elif not _tank.is_carbonated:
				carb_tag = "\nFlat"
			else:
				carb_tag = "\nReady to package"
			lbl.text = "%s\n%s%s" % [name_str, recipe, carb_tag]
			var zone_line := _keg_zone_line()
			if zone_line != "":
				lbl.text += "\n" + zone_line
		2:  # SERVING (legacy saves) — same as carbonated conditioning beer
			fill_frac = _tank.pints_remaining / maxf(_tank.pints_total, 1.0)
			var recipe: String = _tank.batch_data.get("recipe_name", "Beer")
			var tag: String = "Ready to package"
			if _tank.has_method("is_draining_to_kegs") and _tank.is_draining_to_kegs():
				tag = "Kegging — %.1f BBL left" % (_tank.beer_fill_fraction() * _tank.capacity_bbl)
			lbl.text = "%s\n%s\n%s" % [name_str, recipe, tag]
		3:  # KICKED
			if _tank.has_method("is_draining_to_kegs") and _tank.is_draining_to_kegs():
				lbl.text = "%s\nKegging — last %.1f BBL" % [name_str, _tank.beer_fill_fraction() * _tank.capacity_bbl]
			else:
				lbl.text = "%s\nKicked" % name_str
		_:
			lbl.text = name_str
	_update_fill_bar(fill_frac)

## Visual fill bar inside the BBT — beer color fills from bottom up.
func _update_fill_bar(fill_fraction: float) -> void:
	var visual = _tank.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return
	var pct_lbl = _tank.get_node_or_null("FillPctLabel") as Label
	# A rendered BBT is solid steel: the beer shows THROUGH it when you walk behind.
	if _tank.has_method("uses_art") and _tank.uses_art():
		fill_fraction = 0.0
	if fill_fraction <= 0.0:
		var cyl0 = _tank.get_node_or_null("FillCylinder")
		if cyl0: cyl0.visible = false
		if pct_lbl: pct_lbl.visible = false
		return
	# Beer drawn as a cylinder in its real colour (12-13; was a flat golden box).
	var vis_h: float = visual.size.y
	var vis_w: float = visual.size.x
	var bd: Dictionary = _tank.batch_data
	var srm: float = float(bd.get("actual_srm", bd.get("srm", 6.0)))
	if srm <= 0.0:
		srm = 6.0
	BeerFillCylinder.on(_tank).set_fill(Rect2(visual.position, visual.size), fill_fraction,
			KoPathwayOverlay.liquid_color(bd, srm))
	if pct_lbl == null:
		pct_lbl = Label.new()
		pct_lbl.name = "FillPctLabel"
		pct_lbl.add_theme_font_size_override("font_size", 10)
		pct_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pct_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		pct_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pct_lbl.z_index = 1
		_tank.add_child(pct_lbl)
	pct_lbl.visible = true
	pct_lbl.text = "%d%%" % int(fill_fraction * 100.0)
	pct_lbl.position = Vector2(visual.position.x, visual.position.y + vis_h - 14)
	pct_lbl.size = Vector2(vis_w, 14)

func _spawn_front_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "bottom_cone"
	_valve.valve_size = 14.0
	_valve.base_z = 0          # a tank standing in front covers it
	# BBT Visual goes from (-30,-40) to (30,40). Valve sits at bottom edge.
	_valve.valve_offset = Vector2(0, 40)
	_tank.add_child.call_deferred(_valve)
	if _tank.has_method("_seat_front_valve"):
		_tank._seat_front_valve.call_deferred()      # onto the render's outlet valve
	_valve.valve_clicked.connect(_on_valve_clicked)

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "BrightTankInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(120, 160)
	col.shape = shape
	_area.add_child(col)
	_tank.add_child.call_deferred(_area)
	TankFloor.fit_reach.call_deferred(_tank, _area)      # once the tank has its real footprint
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, _tank, _tank.get_display_name())
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)

# ─── Input Handling (3 ways to interact) ─────────────────────────────────

func _on_valve_clicked(_valve_ref) -> void:
	if _any_menu_open():
		return
	# During a hose drag, DON'T open valve picker — the Attach/Drop button handles it
	if _find_active_hose_drag() != null:
		return
	print("[BrightTankInteraction] Valve clicked on BT #%d" % _tank.tank_id)
	_open_tank_menu()

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		# During a hose drag, DON'T consume area clicks — let them pass through
		# to ConnectableParts on the floor.
		if _find_active_hose_drag() != null:
			return
		if TankFloor.nearest_on_floor(get_tree(), _tank.get_global_mouse_position()) != _tank:
			return      # aisle floor between two tanks: the nearer one answers
		print("[BrightTankInteraction] Area click on BT #%d" % _tank.tank_id)
		_open_tank_menu()

func _input(event: InputEvent) -> void:
	if _tank == null:
		return
	# PERFORMANCE: skip the expensive menu scan on non-click events (mouse motion etc.)
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_click_on_tank(event.position):
			# During a hose drag, don't consume clicks — the Attach/Drop button handles it
			if _find_active_hose_drag() != null:
				return
			print("[BrightTankInteraction] _input() click on BT #%d" % _tank.tank_id)
			_open_tank_menu()
			get_viewport().set_input_as_handled()
			return

	# ── E key when player is near ──
	# NOTE: E-key is now handled centrally by VesselInteractionManager
	# to avoid wrong-tank selection when tanks are side by side.

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _tank == null:
		return
	if _any_menu_open():
		return
	if _find_active_hose_drag() == null and _try_open_valve_manager_shortcut():
		return
	print("[BrightTankInteraction] interact_from_manager() on BT #%d" % _tank.tank_id)
	_open_tank_menu()

func _is_click_on_tank(viewport_pos: Vector2) -> bool:
	if _tank == null:
		return false
	var visual = _tank.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = _tank.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(
		_tank.global_position + visual.position,
		visual.size
	)
	# Tanks in rows overlap on screen: the click belongs to the one in front.
	return rect.has_point(world_pos) and TankFloor.front_most_at(get_tree(), world_pos) == _tank

# ─── Tank Menu ──────────────────────────────────────────────────────────

func _open_tank_menu() -> void:
	if GameManager.block_brewing_if_taproom():
		return   # brewing equipment locked while the taproom is open
	if _any_menu_open():
		return

	var actions := _get_available_actions()
	if actions.is_empty():
		return

	var layer := CanvasLayer.new()
	layer.name = "BrightTankMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_menu(layer))
	layer.add_child(bg)

	get_tree().current_scene.add_child(layer)
	var chrome: Dictionary = TankMenuLayout.build(layer, _tank.get_display_name(), _get_status_text(), 360.0)
	var vbox: VBoxContainer = chrome["body"]
	var close_btn: Button = chrome["close_btn"]

	for action in actions:
		# Progress ("Carbonating 40%", "Keg zone: …") belongs on the status
		# line. A grey button you can't press is how those rows got lost.
		if not action.get("enabled", true) and not action.has("callback"):
			continue
		var btn := Button.new()
		btn.text = action["label"]
		btn.custom_minimum_size = Vector2(0, 38)
		btn.disabled = not action.get("enabled", true)
		if action.has("tooltip"):
			btn.tooltip_text = action["tooltip"]
		if action.has("callback"):
			var callback: Callable = action["callback"]
			btn.pressed.connect(func():
				_close_menu(layer)
				callback.call()
			)
		else:
			btn.pressed.connect(func(): _close_menu(layer))
		vbox.add_child(btn)

	close_btn.pressed.connect(func(): _close_menu(layer))

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _open_rename_popup() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RenamePopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 160)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -170; panel.offset_right = 170
	panel.offset_top = -80; panel.offset_bottom = 80
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Rename Bright Tank"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var line_edit := LineEdit.new()
	line_edit.placeholder_text = "BBT %d" % _tank.tank_id
	line_edit.text = _tank.custom_name
	line_edit.max_length = 24
	line_edit.custom_minimum_size = Vector2(0, 36)
	vbox.add_child(line_edit)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm"
	confirm_btn.custom_minimum_size = Vector2(100, 34)
	confirm_btn.pressed.connect(func():
		var new_name = line_edit.text.strip_edges()
		_tank.custom_name = new_name
		var lbl = _tank.get_node_or_null("Label")
		if lbl:
			lbl.text = _tank.get_display_name()
		_close_menu(layer)
	)
	btn_row.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 34)
	cancel_btn.pressed.connect(func(): _close_menu(layer))
	btn_row.add_child(cancel_btn)

	get_tree().current_scene.add_child(layer)
	line_edit.grab_focus()

func _get_status_text() -> String:
	var base := "Unknown"
	match _tank.state:
		0:  # EMPTY
			base = "Empty"
		1:  # CONDITIONING
			var carb_pct: int = int(round(_tank.get_carb_progress() * 100.0))
			if _tank.carb_active:
				base = "Carbonating (%d%%) — Day %d" % [carb_pct, _tank.days_since_packaged]
			elif not _tank.is_carbonated:
				base = "Conditioning — Day %d (flat, needs carbonation)" % _tank.days_since_packaged
			else:
				base = "Conditioning — Day %d (carbonated, ready to package)" % _tank.days_since_packaged
		2:  # SERVING
			base = "Serving — %.0f / %.0f pints" % [_tank.pints_remaining, _tank.pints_total]
		3:  # KICKED
			base = "Kicked (Empty)"
	var zone := _keg_zone_line()
	if zone != "":
		base += "\n" + zone
	return base

## One line for the docked pallet. Empty when nothing is in the zone.
func _keg_zone_line() -> String:
	var linked_zone: Node = _find_linked_kegging_zone()
	if linked_zone == null or not linked_zone.has_method("get_status_summary"):
		return ""
	var ks: Dictionary = linked_zone.get_status_summary()
	if not ks.get("has_pallet", false):
		return ""
	var total: int = int(ks.get("total", 0))
	var filled: int = int(ks.get("filled", 0))
	var couplers: int = int(ks.get("coupler_count", 0))
	if couplers == 0:
		return "Keg zone: %d empty kegs — add keg couplers on this tank" % maxi(total - filled, 0)
	if total > 0 and filled >= total:
		return "Keg zone: pallet full (%d / %d) — forklift it to the cold room" % [filled, total]
	if not _tank.is_ready_to_package():
		return "Keg zone: %d / %d full — waits for carbonated beer" % [filled, total]
	return "Keg zone: kegging %d / %d full — couplers move on their own" % [filled, total]

func _get_available_actions() -> Array:
	var actions: Array = []
	var tank_state: int = _tank.state

	# "Attach Hose to Valve" — available in ANY state if a drag is in progress
	var active_drag = _find_active_hose_drag()
	if active_drag != null:
		actions.append({
			"label": "Attach Hose to Valve",
			"enabled": true,
			"tooltip": "Connect the hose you're dragging to a valve on this bright tank",
			"callback": func():
				_open_bbt_hose_valve_picker(active_drag)
		})

	# "Detach Hose" — available in ANY state, greyed out if no hose attached
	var has_hose = _bbt_has_hose_attached()
	actions.append({
		"label": "Detach Hose",
		"enabled": has_hose,
		"tooltip": "Disconnect the hose from this bright tank" if has_hose else "No hose attached",
		"callback": func():
			_detach_hose_from_bbt()
	})

	# Two plumbing entries (user, 2026-11-05): the simple one-tank builder for
	# everyday parts, and the whole-brewery view only when linking tanks.
	actions.append({
		"label": "Build Parts (This Tank)",
		"enabled": true,
		"tooltip": "Add valves, sight glasses, pipes, fittings and keg couplers to this tank",
		"callback": func():
			_open_parts_menu()
	})
	actions.append({
		"label": "Connect Tanks (Plumbing)",
		"enabled": true,
		"tooltip": "Pick tanks on the brewery floor and the game joins them on one header (T per tank)",
		"callback": func():
			PlumbingMode.open(get_tree(), _tank)
	})

	# "Remove All Parts" — available when parts are connected to this BBT
	var connected_parts = _find_all_parts_on_bbt()
	if connected_parts.size() > 0:
		actions.append({
			"label": "Remove All Parts (%d)" % connected_parts.size(),
			"enabled": true,
			"tooltip": "Disconnect and remove all parts attached to this bright tank",
			"callback": func():
				_remove_all_parts_from_bbt(connected_parts)
		})
		# "Manage Valves" — toggle butterfly valves / drains on parts pathway
		var valve_parts: Array = []
		for p in connected_parts:
			if is_instance_valid(p) and p is ConnectablePart:
				var pdef = PartsDatabase.get_part_by_key(p.part_key)
				if pdef and (pdef.can_open_close or pdef.is_drain):
					valve_parts.append(p)
		if valve_parts.size() > 0:
			actions.append({
				"label": "Manage Valves (%d)" % valve_parts.size(),
				"enabled": true,
				"tooltip": "Open or close butterfly valves and drains on the parts pathway",
				"callback": func():
					_open_valve_manager(valve_parts)
			})

	if tank_state == 0 or tank_state == 3:  # EMPTY or KICKED
		actions.append({
			"label": "Clean (CIP)",
			"enabled": true,
			"tooltip": "Open CIP view to connect hoses and clean",
			"callback": func():
				_open_cip_popup()
		})
		var cellar = get_node_or_null("/root/CaveCellarState")
		if tank_state == 0 and cellar:
			for g in BeerBarrels.aged_groups(cellar):
				actions.append({
					"label": "Pour in barrels of %s (%d, %.1f BBL)" % [g.name, g.picks.size(), g.gal / 31.0],
					"enabled": _tank.can_take_filter_run({}),
					"tooltip": "Barrel-aged beer. As many whole barrels as fit go in together",
					"callback": func():
						var n := BeerBarrels.pour_into(cellar, _tank, g.picks)
						GameManager.show_toast("%d of %d barrels poured in. Carbonate it when you're ready." % [n, g.picks.size()] if n > 0 \
							else "This tank is too small for a barrel.", 4.0)
				})
		var _vmm = get_node_or_null("/root/VesselMoveManager")
		var _cip_busy: bool = str(_tank.get("cip_phase")) not in ["idle", ""]
		var _can_move = tank_state in [0, 3] and _vmm != null and not _cip_busy  # EMPTY or KICKED, not hooked up
		actions.append({
			"label": "Move Tank",
			"enabled": _can_move,
			"tooltip": "Reposition this bright tank" if _can_move else \
				("Cannot move — the CIP pump is hooked up" if _cip_busy else "Cannot move — tank has beer in it"),
			"callback": func():
				if _vmm:
					_vmm.start_move(_tank)
		})
	elif tank_state in [1, 2]:  # CONDITIONING or SERVING
		actions.append({
			"label": "Tank Reads",
			"enabled": true,
			"tooltip": "Check beer info, volume, and quality",
			"callback": func():
				_open_tank_reads_popup()
		})

		# ── BusinessSensory / BusinessLab: hidden off-flavors ──
		# Opening Tank Reads auto-tastes the batch (BusinessSensory) and shows
		# words only (Clean/Trace/Noticeable/Strong). A Lab Test It gets you
		# the exact numbers instead (see _run_off_flavor_check()).
		if not _off_flavors_known_at(_tank, 2):
			actions.append({
				"label": "🧪 Lab Test It ($%.0f, %d min)" % [_lab_test_cost(), int(_lab_minutes_cost())],
				"enabled": true,
				"tooltip": "Send a sample to the lab — get the exact numbers (see Tank Reads).",
				"callback": func():
					_do_lab_test_it()
			})

		# ── Add Enzymes (bright-tank stage: Fresh-Lock) ──
		actions.append({
			"label": "Add Enzymes",
			"enabled": true,
			"tooltip": "Dose bright-tank / pre-packaging enzymes (e.g. Fresh-Lock) into this tank.",
			"callback": func():
				_open_enzyme_panel()
		})

		if tank_state == 1 and not _tank.carb_active and not _tank.is_carbonated and Seltzer.is_seltzer(_tank.batch_data):
			var _fs = get_node_or_null("/root/FlavorSupplyState")
			var _none: bool = _fs == null or _fs.lots().is_empty()
			actions.append({
				"label": "Add Flavoring",
				"enabled": not _none,
				"tooltip": "No flavoring on the shelf. Buy some at the computer (Order tab), or make your own (Flavors)." if _none
					else "Last chance before the bubbles go in. Stir it in a little at a time.",
				"callback": func():
					FlavorDose.open(self, "BT #%d" % _tank.tank_id, _tank.batch_data, _tank.pints_remaining / BrightTank.PINTS_PER_BBL, func(): pass)
			})
		if tank_state == 1 and not _tank.carb_active and not _tank.is_carbonated:
			actions.append({
				"label": "Force Carbonate",
				"enabled": true,
				"tooltip": "Push CO2 into the tank until the beer reaches its target carbonation — " +
					"takes a while, and uses CO2",
				"callback": func():
					_do_start_carbonation()
			})

		# ── Kegging — via keg couplers on parts pathway ──
		_append_keg_out_actions(actions)

		# ── Bottle / Can — via hose to a PackagingLine ──
		var connected_pkg = _find_connected_packaging_line()
		if connected_pkg != null:
			var pkg_name: String = connected_pkg.get("line_name") if connected_pkg.get("line_name") else "Line"
			var has_beer: bool = _tank.is_ready_to_package()
			var pkg_why: String = "No beer remaining"
			if _tank.pints_remaining > 0.0 and not _tank.is_carbonated:
				pkg_why = "Beer is still flat — force carbonate it first"
			actions.append({
				"label": "Start %s" % pkg_name,
				"enabled": has_beer,
				"tooltip": "Run the %s — beer flows from BBT to packages" % pkg_name if has_beer else pkg_why,
				"callback": func():
					_start_packaging_run(connected_pkg)
			})
		else:
			# No hose to a packaging line — offer to start dragging one
			actions.append({
				"label": "Bottle / Can",
				"enabled": true,
				"tooltip": "Drag a hose to the Bottler or Can Line to start packaging",
				"callback": func():
					_start_hose_drag_from_bbt()
			})

	# Keg-zone progress lives on the status line (_keg_zone_line), not as a button.

	# ── Rotate Front ──────────────────────────────────────────────────────
	# The keg loading zone is welded to the tank's front. Rotating the front 90°
	# swings the whole zone (and any docked pallet) to the next side. Always
	# available — it only re-faces the zone, it doesn't disturb the beer.
	actions.append({
		"label": "Rotate Front 90°",
		"enabled": true,
		"tooltip": "Turn the tank's front — and its keg loading zone — clockwise to the next side",
		"callback": func():
			if _tank.has_method("rotate_front_cw"):
				_tank.rotate_front_cw()
	})

	# Rename — always available
	actions.append({
		"label": "Rename",
		"enabled": true,
		"tooltip": "Give this bright tank a custom name",
		"callback": func():
			_open_rename_popup()
	})
	# Paint — any rendered BBT (user 12-14, like the FVs)
	if _tank.has_method("uses_art") and _tank.uses_art():
		actions.append({
			"label": "Paint Tank",
			"enabled": true,
			"tooltip": "Colour + finish for the body, the dome & seams, and the pipes & manway",
			"callback": func():
				TankPaintPopup.open(_tank)
		})

	return actions

# ─── CIP Popup ─────────────────────────────────────────────────────────

## Open the bright-tank-stage enzyme panel (Fresh-Lock). Writes dose flags onto the
## tank's batch_data, which rides into the packaged beer's quality score.
func _open_enzyme_panel() -> void:
	if not (_tank.batch_data is Dictionary):
		return
	var bbl: float = _tank.pints_remaining / 248.0   # 1 US bbl = 248 pints
	if bbl <= 0.1:
		bbl = _tank.capacity_bbl
	var panel := EnzymeStagePanel.new()
	panel.name = "EnzymeStagePanel"
	panel.open(EnzymeDatabase.STAGE_BRIGHT, maxf(bbl, 0.1), _tank.batch_data)
	_tank.get_tree().current_scene.add_child(panel)

## Kick off force-carbonation on this bright tank; surfaces the reason via a
## toast if it can't start (e.g. beer isn't ready yet).
func _do_start_carbonation() -> void:
	var err: String = _tank.start_carbonation()
	if err != "":
		_show_bt_toast(err)

func _show_bt_toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.0)
	else:
		print("[BrightTankInteraction] %s" % msg)

## The same guided CIP as the FVs (fill → caustic → rinse → sani, in game time,
## pump cart hooked up, spray head animating inside). apply_cip() on the tank
## empties + resets it when the sani finishes.
func _open_cip_popup() -> void:
	var popup = CipPopup.new()
	popup.name = "CipPopup"
	get_tree().current_scene.add_child(popup)
	popup.open_for_tank(_tank)
	popup.cip_complete.connect(func():
		_update_tank_label()
		print("[BrightTankInteraction] CIP complete — BT #%d band=%s" % [_tank.tank_id, _tank.get("last_cip_band")])
	)

## E-key shortcut: if the player is near connected parts that have valves,
## open the valve manager directly instead of the full tank menu.
## Returns true if the shortcut was triggered, false if not.
func _try_open_valve_manager_shortcut() -> bool:
	if _any_menu_open():
		return false
	if _find_active_hose_drag() != null:
		return false

	# Find the player
	var player = get_tree().current_scene.find_child("Player", true, false)
	if player == null or not (player is Node2D):
		return false

	var player_pos: Vector2 = (player as Node2D).global_position

	# If the player is within ~1.5 player widths of the tank center,
	# always open the regular tank menu instead of the valve shortcut.
	var dist_to_tank: float = player_pos.distance_to(_tank.global_position)
	if dist_to_tank < 70.0:
		return false

	var connected_parts = _find_all_parts_on_bbt()
	if connected_parts.is_empty():
		return false

	# Check if the player is within range of any connected part
	var near_part: bool = false
	for p in connected_parts:
		if is_instance_valid(p) and (p is Node2D):
			var dist = player_pos.distance_to((p as Node2D).global_position)
			if dist < 100.0:
				near_part = true
				break

	if not near_part:
		return false

	# Gather valve parts (same logic as the menu builder)
	var valve_parts: Array = []
	for p in connected_parts:
		if is_instance_valid(p) and p is ConnectablePart:
			var pdef = PartsDatabase.get_part_by_key(p.part_key)
			if pdef and (pdef.can_open_close or pdef.is_drain):
				valve_parts.append(p)

	if valve_parts.is_empty():
		return false

	print("[BrightTankInteraction] E-key shortcut: opening valve manager on BT #%d" % _tank.tank_id)
	_open_valve_manager(valve_parts)
	return true

## Valve Manager — visual pipeline diagram to open/close butterfly valves on the parts pathway.
func _open_valve_manager(valve_parts: Array) -> void:
	# Gather all parts on BT for the full visual pipeline
	var all_parts: Array = _find_all_parts_on_bbt()

	var layer := CanvasLayer.new()
	layer.name = "ValveManagerPopup"
	layer.layer = 93
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(580, 360)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -290
	panel.offset_top = -180
	panel.offset_right = 290
	panel.offset_bottom = 180
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Valve Control — BT #%d" % _tank.tank_id
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a valve to toggle it open or closed."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	vbox.add_child(HSeparator.new())

	# Visual pipeline diagram — scrollable both directions for branches
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(scroll)

	var vis := VisualValveManager.new()
	vis.setup(all_parts, valve_parts, "BT", _valve)
	scroll.add_child(vis)

	vbox.add_child(HSeparator.new())

	# Open All / Close All / Done buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var open_all_btn := Button.new()
	open_all_btn.text = "Open All"
	open_all_btn.custom_minimum_size = Vector2(0, 34)
	open_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_all_btn.pressed.connect(func():
		vis.open_all()
		print("[ValveManager] Opened all valves on BT #%d" % _tank.tank_id)
	)
	btn_row.add_child(open_all_btn)

	var close_all_btn := Button.new()
	close_all_btn.text = "Close All"
	close_all_btn.custom_minimum_size = Vector2(0, 34)
	close_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_all_btn.pressed.connect(func():
		vis.close_all()
		print("[ValveManager] Closed all valves on BT #%d" % _tank.tank_id)
	)
	btn_row.add_child(close_all_btn)

	var done_btn := Button.new()
	done_btn.text = "Done"
	done_btn.custom_minimum_size = Vector2(0, 34)
	done_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		layer.queue_free()
	)
	btn_row.add_child(done_btn)

	get_tree().current_scene.add_child(layer)

func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

func _open_bbt_hose_valve_picker(hose_drag: HoseDrag) -> void:
	var picker = BbtHoseValvePicker.new()
	picker.name = "BbtHoseValvePicker"
	get_tree().current_scene.add_child(picker)
	picker.open_for_tank(_tank, hose_drag)

func _bbt_has_hose_attached() -> bool:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank or hose.target_owner == _tank:
			return true
	if _valve and _valve.port_connected:
		return true
	return false

func _open_parts_menu() -> void:
	# Check if parts already exist on this BBT — if so, open edit popup
	var existing_parts = _find_all_parts_on_bbt()
	if existing_parts.size() > 0:
		_open_parts_edit_popup(existing_parts)
		return

	var builder = PartsBuilder3D.new()
	builder.name = "PartsBuilder3D"
	builder.source_vessel = _tank
	builder.source_vessel_label = "%s" % _tank.get_display_name()
	get_tree().current_scene.add_child(builder)
	print("[BrightTankInteraction] Opened 3D Parts Builder from BT #%d" % _tank.tank_id)

## Show an edit popup for existing parts on this BBT.
func _open_parts_edit_popup(parts: Array) -> void:
	var layer := CanvasLayer.new()
	layer.name = "PartsEditPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# Dim background — click to close
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_parts_edit(layer)
	)
	layer.add_child(bg)

	# Main panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 300)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -150
	panel.offset_right = 210
	panel.offset_bottom = 150
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Parts on %s" % _tank.get_display_name()
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Scrollable list of parts
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 140)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var parts_list := VBoxContainer.new()
	parts_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts_list.add_theme_constant_override("separation", 4)
	scroll.add_child(parts_list)

	for i in range(parts.size()):
		var part: ConnectablePart = parts[i]
		if not is_instance_valid(part):
			continue
		var part_def = PartsDatabase.get_part_by_key(part.part_key)
		var part_name = part_def.display_name if part_def else part.part_key

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		parts_list.add_child(row)

		var lbl := Label.new()
		lbl.text = "%d. %s" % [i + 1, part_name]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		row.add_child(lbl)

		var remove_btn := Button.new()
		remove_btn.text = "Remove"
		remove_btn.custom_minimum_size = Vector2(70, 28)
		remove_btn.add_theme_font_size_override("font_size", 11)
		var captured_part = part
		remove_btn.pressed.connect(func():
			_remove_single_part(captured_part)
			_close_parts_edit(layer)
		)
		row.add_child(remove_btn)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Action buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var add_btn := Button.new()
	add_btn.text = "Add More Parts"
	add_btn.custom_minimum_size = Vector2(130, 36)
	var captured_parts = parts.duplicate()
	add_btn.pressed.connect(func():
		_close_parts_edit(layer)
		var builder = PartsBuilder3D.new()
		builder.name = "PartsBuilder3D"
		builder.source_vessel = _tank
		builder.source_vessel_label = "%s" % _tank.get_display_name()
		builder.existing_parts = captured_parts
		get_tree().current_scene.add_child(builder)
	)
	btn_row.add_child(add_btn)

	var remove_all_btn := Button.new()
	remove_all_btn.text = "Remove All (%d)" % parts.size()
	remove_all_btn.custom_minimum_size = Vector2(130, 36)
	remove_all_btn.pressed.connect(func():
		_close_parts_edit(layer)
		_remove_all_parts_from_bbt(parts)
	)
	btn_row.add_child(remove_all_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(80, 36)
	close_btn.pressed.connect(func(): _close_parts_edit(layer))
	btn_row.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _close_parts_edit(layer: CanvasLayer) -> void:
	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

## Remove a single ConnectablePart and clean up its connections.
func _remove_single_part(part: ConnectablePart) -> void:
	if not is_instance_valid(part):
		return

	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == part or hose.target_owner == part:
			hose.disconnect_hose()

	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if port_info.is_occupied:
				var other_id = port_info.connected_to
				if hs.ports.has(other_id) and hs.ports[other_id].owner_node == part:
					hs.disconnect_port(port_info.port_id)
		var part_ports = hs.get_ports_for_owner(part)
		for pp in part_ports:
			hs.unregister_port(pp.port_id)

	for port_data in part.ports:
		var neighbor = port_data.get("connected_to_part")
		if neighbor != null and is_instance_valid(neighbor) and neighbor is ConnectablePart:
			for np in neighbor.ports:
				if np.get("connected_to_part") == part:
					np["connected_to_part"] = null

	# Send part to dirty inventory (needs cleaning at Parts Sink)
	var pi = get_node_or_null("/root/PartsInventory")
	if pi:
		pi.return_from_floor(part.part_key)

	print("[BrightTankInteraction] Removed part '%s' from BT #%d → dirty inventory" % [part.part_key, _tank.tank_id])
	part.queue_free()

## Find all ConnectableParts connected to this BBT (via HoseSystem + BFS).
func _find_all_parts_on_bbt() -> Array:
	var result: Array = []
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return result
	var hs = hs_nodes[0]

	var starting_parts: Array = []
	var tank_ports = hs.get_ports_for_owner(_tank)
	for port_info in tank_ports:
		if not port_info.is_occupied:
			continue
		var other_port_id = port_info.connected_to
		if hs.ports.has(other_port_id):
			var other_owner = hs.ports[other_port_id].owner_node
			if other_owner is ConnectablePart and other_owner not in starting_parts:
				starting_parts.append(other_owner)

	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank and hose.target_owner is ConnectablePart:
			if hose.target_owner not in starting_parts:
				starting_parts.append(hose.target_owner)
		elif hose.target_owner == _tank and hose.source_owner is ConnectablePart:
			if hose.source_owner not in starting_parts:
				starting_parts.append(hose.source_owner)

	if starting_parts.is_empty():
		return result

	# BFS — follow direct port mates, HoseSystem links, AND ground hoses so inline
	# parts joined by any of those (e.g. a trailing sight glass) are all gathered.
	var visited: Dictionary = {}
	var queue: Array = []
	for sp in starting_parts:
		queue.append(sp)
		visited[sp.get_instance_id()] = true
	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()
		result.append(current)
		for port_data in current.ports:
			_bfs_enqueue_part(port_data.get("connected_to_part"), visited, queue)
		for pp in hs.get_ports_for_owner(current):
			if pp.is_occupied and hs.ports.has(pp.connected_to):
				_bfs_enqueue_part(hs.ports[pp.connected_to].owner_node, visited, queue)
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			if hose.source_owner == current:
				_bfs_enqueue_part(hose.target_owner, visited, queue)
			elif hose.target_owner == current:
				_bfs_enqueue_part(hose.source_owner, visited, queue)
	return result

## Enqueue a ConnectablePart for the parts-gathering BFS if not already visited.
func _bfs_enqueue_part(node, visited: Dictionary, queue: Array) -> void:
	if node == null or not is_instance_valid(node) or not (node is ConnectablePart):
		return
	if visited.has(node.get_instance_id()):
		return
	visited[node.get_instance_id()] = true
	queue.append(node)

## Couplers that can fill from this tank: the hose-graph pathway, plus any
## coupler (or the chain it's on) standing at this tank. The graph miss is
## why a coupler hooked up at the tank sat there and never filled.
func get_keg_couplers() -> Array:
	var couplers: Array = []
	var seen := {}
	var queue: Array = []
	for part in _find_all_parts_on_bbt():
		if is_instance_valid(part) and not seen.has(part.get_instance_id()):
			seen[part.get_instance_id()] = true
			queue.append(part)
	for part in get_tree().get_nodes_in_group("connectable_parts"):
		if part is Node2D and _part_is_at_this_tank(part) and not seen.has(part.get_instance_id()):
			seen[part.get_instance_id()] = true
			queue.append(part)
	var i := 0
	while i < queue.size():
		var current = queue[i]
		i += 1
		if current is KegCoupler:
			couplers.append(current)
		if current is ConnectablePart:
			for port_data in current.ports:
				var nxt = port_data.get("connected_to_part")
				if nxt != null and is_instance_valid(nxt) and nxt is ConnectablePart \
						and not seen.has(nxt.get_instance_id()):
					seen[nxt.get_instance_id()] = true
					queue.append(nxt)
	return couplers

## Nearer to this tank than to any other bright tank, and within arm's reach
## of it. Stops BBT2 from claiming a coupler standing on BBT1.
func _part_is_at_this_tank(part: Node2D) -> bool:
	if _tank == null:
		return false
	var here: float = _tank.global_position.distance_to(part.global_position)
	if here > 240.0:
		return false
	for other in get_tree().get_nodes_in_group("bright_tanks"):
		if other == _tank or not (other is Node2D):
			continue
		var there: float = (other as Node2D).global_position.distance_to(part.global_position)
		if there + 8.0 < here:
			return false
	return true


## Remove all parts connected to this BBT.
func _remove_all_parts_from_bbt(parts: Array) -> void:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner in parts or hose.target_owner in parts:
			hose.disconnect_hose()

	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if port_info.is_occupied:
				var other_port_id = port_info.connected_to
				if hs.ports.has(other_port_id) and hs.ports[other_port_id].owner_node in parts:
					hs.disconnect_port(port_info.port_id)
		for part in parts:
			if not is_instance_valid(part):
				continue
			var part_ports = hs.get_ports_for_owner(part)
			for pp in part_ports:
				hs.unregister_port(pp.port_id)

	# Send all parts to dirty inventory and remove from scene
	var pi = get_node_or_null("/root/PartsInventory")
	var count = 0
	for part in parts:
		if is_instance_valid(part):
			if pi:
				pi.return_from_floor(part.part_key)
			part.queue_free()
			count += 1
	print("[BrightTankInteraction] Removed %d parts from BT #%d → dirty inventory" % [count, _tank.tank_id])

func _detach_hose_from_bbt() -> void:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank or hose.target_owner == _tank:
			# Use disconnect_hose() — NOT queue_free(). disconnect_hose() frees
			# the valves on BOTH ends (port_connected = false) so they stop
			# showing green and can be reused. queue_free() alone left the other
			# end's valve (e.g. a DE filter outlet) stuck green forever.
			if hose.has_method("disconnect_hose"):
				hose.disconnect_hose()
			else:
				hose.queue_free()

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for mn in ["BrightTankMenu", "FermentorMenu", "CipPopup", "BbtCipPopup",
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

# ─── Missing functions (reconstructed) ──────────────────────────────────────

## Show a TankReadsPopup with the bright tank's full beer data.
func _open_tank_reads_popup() -> void:
	if _tank == null:
		return

	var layer := CanvasLayer.new()
	layer.name = "TankReadsPopup"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.anchor_left = 0.5
	scroll.anchor_top = 0.5
	scroll.anchor_right = 0.5
	scroll.anchor_bottom = 0.5
	scroll.offset_left = -220
	scroll.offset_top = -280
	scroll.offset_right = 220
	scroll.offset_bottom = 280
	layer.add_child(scroll)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 0)
	scroll.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var bd: Dictionary = _tank.batch_data
	var recipe: String = bd.get("recipe_name", "Unknown")
	var style: String  = bd.get("target_style", "")

	# ── Brand color swatch + title row ──
	var lc_str: String = bd.get("label_color", "")
	var brand_color: Color = Color(lc_str) if lc_str != "" else Color(0.83, 0.66, 0.20)

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 8)
	vbox.add_child(title_row)

	var swatch := ColorRect.new()
	swatch.color              = brand_color
	swatch.custom_minimum_size = Vector2(18, 18)
	title_row.add_child(swatch)

	var title := Label.new()
	title.text = "BT #%d — %s" % [_tank.tank_id, recipe]
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", brand_color.lightened(0.35))
	title_row.add_child(title)

	var swatch2 := ColorRect.new()
	swatch2.color              = brand_color
	swatch2.custom_minimum_size = Vector2(18, 18)
	title_row.add_child(swatch2)

	if style != "":
		var style_lbl := Label.new()
		style_lbl.text = style
		style_lbl.add_theme_font_size_override("font_size", 13)
		style_lbl.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
		style_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(style_lbl)

	vbox.add_child(HSeparator.new())

	# Volume (BBL + pints)
	var pct_full: float = (_tank.pints_remaining / maxf(_tank.pints_total, 1.0)) * 100.0
	var bbl_remaining: float = _tank.pints_remaining / 248.0
	var bbl_total: float = _tank.pints_total / 248.0
	_add_reads_row(vbox, "Volume", "%.1f / %.1f BBL (%d%%)" % [bbl_remaining, bbl_total, int(pct_full)])
	_add_reads_row(vbox, "", "%.0f / %.0f pints" % [_tank.pints_remaining, _tank.pints_total])

	# Beer lost to filtering
	var lost_bbl: float = bd.get("beer_lost_filtering_bbl", 0.0)
	if lost_bbl > 0.0:
		_add_reads_row(vbox, "Lost to Filter", "%.2f BBL" % lost_bbl)

	vbox.add_child(HSeparator.new())

	# Core stats
	_add_reads_row(vbox, "ABV", "%.1f%%" % bd.get("actual_abv", 0.0))
	_add_reads_row(vbox, "IBU", "%.0f" % bd.get("actual_ibu", 0.0))
	if Seltzer.is_seltzer(bd):
		_add_reads_row_colored(vbox, "Color", Seltzer.color_text(bd), Seltzer.color_of(bd))
		_add_reads_row(vbox, "Flavor added", "%s (%s)" % [Seltzer.flavor_names(bd), Seltzer.dose_text(bd)])
		_add_reads_row(vbox, "Calories", "%d per 12 oz" % Seltzer.calories_of(bd))
	else:
		_add_reads_row(vbox, "SRM", "%.1f" % bd.get("actual_srm", 0.0))

	# Gravity
	_add_reads_row(vbox, "OG", "%.1f°P" % bd.get("og_plato", 0.0))
	_add_reads_row(vbox, "FG", "%.1f°P" % bd.get("final_plato", bd.get("fg_plato", 0.0)))
	if bd.has("beer_ph"):
		_add_reads_row(vbox, "pH", "%.1f" % float(bd["beer_ph"]))
	var fruit_p: float = SourBeer.fruit_aim(bd)
	if fruit_p >= 0.0:
		var fg_now: float = float(bd.get("final_plato", 0.0))
		_add_reads_row_colored(vbox, "FG vs fruit (aim %.1f°P)" % fruit_p, SourBeer.match_text(fg_now, fruit_p), SourBeer.match_color(fg_now, fruit_p))

	vbox.add_child(HSeparator.new())

	# Carbonation
	if bd.has("carb_target"):
		var carb_lvl: float = bd.get("carb_level", 0.0)
		var carb_tgt: float = bd.get("carb_target", 0.0)
		var carb_color: Color = _score_color(100.0 - absf(carb_lvl - carb_tgt) * 40.0)
		_add_reads_row_colored(vbox, "Carbonation", "%.2f / %.2f vol" % [carb_lvl, carb_tgt], carb_color)
		var co2_used: float = bd.get("co2_lbs_used", 0.0)
		if co2_used > 0.0:
			_add_reads_row(vbox, "CO2 Used", "%.1f lb" % co2_used)
	elif _tank.state == 1:  # CONDITIONING, not carbonated yet
		_add_reads_row(vbox, "Carbonation", "Not started (flat)")

	vbox.add_child(HSeparator.new())

	# Off-flavors — BusinessSensory auto-tastes the batch every time Tank Reads
	# is opened, so a row shows a WORD (Clean/Trace/Noticeable/Strong) once
	# caught, or "???" until then. Lab Test It (BusinessLab) upgrades a row to
	# the exact number instead. DMS always shows a row, known or not, so its
	# mere presence doesn't tip off that something's there.
	_run_off_flavor_check(_tank, _sensory_catch_chance(), 1)
	if randf() < _sensory_bonus_chance():
		_bonus_check_another_tank(_sensory_catch_chance(), 1, true)

	var dia: float = bd.get("diacetyl_at_transfer", 0.0)
	var acet: float = bd.get("acetaldehyde_at_transfer", 0.0)
	var dms: float = bd.get("dms_level", 0.0)
	var flavors_known: Dictionary = bd.get("off_flavor_known", {})
	_add_off_flavor_row(vbox, "Diacetyl", dia, int(flavors_known.get("diacetyl", 0)))
	_add_off_flavor_row(vbox, "Acetaldehyde", acet, int(flavors_known.get("acetaldehyde", 0)))
	_add_off_flavor_row(vbox, "DMS", dms, int(flavors_known.get("dms", 0)))

	vbox.add_child(HSeparator.new())

	# Filtering info
	var filter_name: String = bd.get("filter_name", "")
	var turb_desc: String = bd.get("turbidity_description", "")
	if filter_name != "" and filter_name != "None":
		_add_reads_row(vbox, "Filter", filter_name)
	if turb_desc != "":
		_add_reads_row(vbox, "Clarity", turb_desc)
	var incoming_turb: float = bd.get("incoming_turbidity", -1.0)
	var post_turb: float = bd.get("post_filter_turbidity", -1.0)
	if incoming_turb >= 0.0:
		_add_reads_row(vbox, "Pre-Filter", "%.2f NTU" % incoming_turb)
	if post_turb >= 0.0:
		_add_reads_row(vbox, "Post-Filter", "%.2f NTU" % post_turb)

	vbox.add_child(HSeparator.new())

	# Quality scores
	if _tank.quality_result != null:
		var score_val: float = _tank.quality_result.total_score
		var score_color: Color = _score_color(score_val)
		_add_reads_row_colored(vbox, "Quality", "%.0f / 100" % score_val, score_color)
	if bd.has("flavor_adj"):
		var fa: float = float(bd.get("flavor_adj", 0.0))
		var ja: float = float(bd.get("judge_flavor_adj", 0.0))
		_add_reads_row_colored(vbox, "Flavor", "%+.1f  (judges %+.1f)" % [fa, ja],
			Color(0.4, 0.85, 0.4) if fa >= 0.0 else Color(0.85, 0.45, 0.35))
	if _tank.quality_result != null:
		for adj in [["Sour beer", _tank.quality_result.acid_adj], ["Fruit match", _tank.quality_result.fruit_adj]]:
			if absf(adj[1]) >= 0.05:
				_add_reads_row_colored(vbox, adj[0], "%+.1f" % adj[1], Color(0.4, 0.85, 0.4) if adj[1] > 0.0 else Color(0.85, 0.45, 0.35))
		if Seltzer.is_seltzer(bd):
			var fc := Seltzer.check(bd)
			_add_reads_row_colored(vbox, "Flavor dose", "%s  (%+.1f)" % [Seltzer.dose_text(bd), float(fc["pts"])],
				Color(0.4, 0.85, 0.4) if fc["pts"] > 0.0 else Color(0.85, 0.45, 0.35))
			_add_reads_row(vbox, "Taste", Seltzer.clue(fc))
	# Brewing water: right / wrong for the style (WaterState → beer score)
	var wstyle: String = str(bd.get("target_style", bd.get("style_name", "")))
	if wstyle != "":
		var wm: int = signi(int(Waters.quality_adj(str(bd.get("water", "city")), wstyle)))
		_add_reads_row_colored(vbox, "Water", Waters.result_line(str(bd.get("water", "city")), wstyle),
			Color(0.4, 0.85, 0.4) if wm > 0 else (Color(0.85, 0.45, 0.35) if wm < 0 else Color(0.75, 0.75, 0.7)))
		if bd.has("brand_brews"):
			_add_reads_row_colored(vbox, "Brand", BrandKnowledge.line(int(bd["brand_brews"])), Color(0.4, 0.85, 0.4) if int(bd["brand_brews"]) > 1 else Color(0.75, 0.75, 0.7))
		for s_line in SourFinish.lines(SourFinish.check(bd)):
			_add_reads_row(vbox, str(s_line).get_slice(": ", 0), str(s_line).get_slice(": ", 1))
		var salts := BrewSalts.doses(bd.get("salts", {}))
		if not salts.is_empty() and not SourFinish.applies(wstyle):
			var sw: String = str(bd.get("water", "city"))
			var own := float(bd.get("water_ppm", -1.0))
			var sa: float = BrewSalts.quality_adj(salts, wstyle, sw, float(bd.get("actual_srm", 0.0)), own)
			_add_reads_row_colored(vbox, "Salts", BrewSalts.result_line(salts, wstyle, sw, float(bd.get("actual_srm", 0.0)), own, bool(bd.get("water_read", false))),
				Color(0.4, 0.85, 0.4) if sa > 0.0 else (Color(0.85, 0.45, 0.35) if sa < 0.0 else Color(0.75, 0.75, 0.7)))
			var said := BrewSalts.clue(BrewSalts.check(salts, wstyle, sw, float(bd.get("actual_srm", 0.0)), own))
			if said != "":
				_add_reads_row(vbox, "Taste", said)
		_add_reads_row_colored(vbox, "Freshness", PeakFreshness.status(wstyle, float(_tank.days_since_packaged)),
			Color(0.4, 0.85, 0.4) if PeakFreshness.state(wstyle, float(_tank.days_since_packaged)) == "peak" else Color(0.9, 0.7, 0.35))
	var ttb: float = bd.get("true_to_brand", 0.0)
	if ttb > 0.0:
		_add_reads_row_colored(vbox, "True to Brand", "%.0f / 100" % ttb, _score_color(ttb))

	# Tank status
	var status_text: String = "Unknown"
	match _tank.state:
		1: status_text = "Conditioning"
		2: status_text = "Serving"
		3: status_text = "Kicked (empty)"
	_add_reads_row(vbox, "Status", status_text)

	# ── Additives used on this batch (what they did + how to verify) ──
	if EnzymeReport.has_any(bd):
		vbox.add_child(HSeparator.new())
		var add_hdr := Label.new()
		add_hdr.text = "── Additives ──"
		add_hdr.add_theme_font_size_override("font_size", 13)
		add_hdr.add_theme_color_override("font_color", Color(0.7, 0.9, 0.55))
		add_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(add_hdr)
		for entry in EnzymeReport.dosed_entries(bd):
			var nm := Label.new()
			nm.text = "%s — %.0f%% dose" % [entry["brand"], entry["strength"] * 100.0]
			nm.add_theme_font_size_override("font_size", 13)
			nm.add_theme_color_override("font_color", Color.html(entry["color"]))
			vbox.add_child(nm)
			var ef := Label.new()
			ef.text = "  " + entry["effect"]
			ef.add_theme_font_size_override("font_size", 11)
			ef.add_theme_color_override("font_color", Color(0.85, 0.85, 0.78))
			ef.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(ef)
			if entry["check"] != "":
				var ck := Label.new()
				ck.text = "  " + entry["check"]
				ck.add_theme_font_size_override("font_size", 10)
				ck.add_theme_color_override("font_color", Color(0.6, 0.7, 0.55))
				ck.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				vbox.add_child(ck)

	vbox.add_child(HSeparator.new())

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(120, 38)
	var layer_ref = layer
	close_btn.pressed.connect(func():
		if ms: ms.pop()
		layer_ref.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _add_reads_row(parent: VBoxContainer, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 13)
	val.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

func _add_reads_row_colored(parent: VBoxContainer, label_text: String, value_text: String, value_color: Color) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", value_color)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

## known_level: 0 = not caught yet, 1 = word only (tasted), 2 = exact number (lab).
func _add_off_flavor_row(
		parent: VBoxContainer, label_text: String, level: float, known_level: int) -> void:
	if known_level >= 2:
		_add_reads_row_colored(
				parent, label_text, _off_flavor_number_text(level), _off_flavor_color(level))
	elif known_level >= 1:
		_add_reads_row_colored(parent, label_text, _off_flavor_word(level), _off_flavor_color(level))
	else:
		var gray := Color(0.55, 0.55, 0.55)
		_add_reads_row_colored(parent, label_text, "???", gray)

## Word-only description — what tasting a batch gets you (no exact number).
func _off_flavor_word(level: float) -> String:
	if level < 0.05: return "Clean"
	elif level < 0.15: return "Trace"
	elif level < 0.35: return "Noticeable"
	else: return "Strong"

## Precise readout — what a Lab Test It gets you.
func _off_flavor_number_text(level: float) -> String:
	return "%s (%.2f)" % [_off_flavor_word(level), level]

func _off_flavor_color(level: float) -> Color:
	if level < 0.05: return Color(0.3, 0.9, 0.3)
	elif level < 0.15: return Color(0.9, 0.85, 0.2)
	elif level < 0.35: return Color(0.95, 0.6, 0.15)
	else: return Color(0.95, 0.25, 0.2)

func _score_color(score: float) -> Color:
	if score >= 85.0: return Color(0.3, 0.9, 0.3)
	elif score >= 70.0: return Color(0.9, 0.85, 0.2)
	elif score >= 50.0: return Color(0.95, 0.6, 0.15)
	else: return Color(0.95, 0.25, 0.2)

## Find a BeerKeg connected via parts pathway to this bright tank.
## Returns { "keg": BeerKeg } or null if none found.
## Find ALL BeerKegs attached to KegCouplers on this BBT's parts pathway.
## Returns an Array of BeerKeg nodes (may be empty).
## Find a PackagingLine (Bottler or Can Line) connected to this BBT via a ground hose.
func _find_connected_packaging_line():
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank:
			var tv = hose.get("target_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if endpoint is PackagingLine:
				return endpoint
		if hose.target_owner == _tank:
			var sv = hose.get("source_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if endpoint is PackagingLine:
				return endpoint
	return null

## Start a hose drag from this BBT (for connecting to a packaging line).
func _start_hose_drag_from_bbt() -> void:
	var valve = _tank.get_node_or_null("FrontValve") as TankValve
	if valve == null:
		valve = _valve
	if valve and valve.port_connected:
		# Valve already in use — try to create a temporary one
		var temp_valve = TankValve.new()
		temp_valve.name = "PackagingValve_%d" % randi()
		temp_valve.valve_id = "packaging_out"
		temp_valve.valve_size = 14.0
		temp_valve.valve_offset = Vector2(30, 0)
		_tank.add_child(temp_valve)
		valve = temp_valve
	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(valve, _tank)
	print("[BrightTankInteraction] Started hose drag from BT #%d for packaging" % _tank.tank_id)

## Start a packaging run on the connected Bottler / Can Line.
## This transfers beer from the BBT through the hose to the packaging line.
func _start_packaging_run(pkg_line) -> void:
	if _tank == null or pkg_line == null:
		return
	if _tank.pints_remaining <= 0.0:
		print("[BrightTankInteraction] No beer remaining to package")
		return
	# For now, packaging consumes all remaining beer and produces packaged output
	var pints_to_package: float = _tank.pints_remaining
	var recipe: String = _tank.batch_data.get("recipe_name", "Beer")
	var pkg_name: String = pkg_line.get("line_name") if pkg_line.get("line_name") else "Line"

	# Register the packaged beer in the inventory
	var pbi = get_node_or_null("/root/PackagedBeerInventory")
	if pbi and pbi.has_method("add_packaged_beer"):
		var pkg_data := {
			"recipe_name": recipe,
			"style": _tank.batch_data.get("target_style", ""),
			"abv": _tank.batch_data.get("actual_abv", 0.0),
			"ibu": _tank.batch_data.get("actual_ibu", 0.0),
			"srm": _tank.batch_data.get("actual_srm", 0.0),
			"pints": pints_to_package,
			"package_type": "bottles" if "ottl" in pkg_name.to_lower() else "cans",
			"quality_score": _tank.quality_result.total_score if _tank.quality_result != null else 0.0,
			"true_to_brand": _tank.batch_data.get("true_to_brand", 0.0),
			"batch_data": _tank.batch_data.duplicate(true),
		}
		var tm = _tank.get_node_or_null("/root/TimeManager")
		if tm:
			pkg_data["fill_date"] = tm.formatted_date()
		pbi.add_packaged_beer(pkg_data)

	# Drain the BBT
	_tank.pints_remaining = 0.0
	_tank.state = 3  # KICKED
	if _tank.has_signal("kicked"):
		_tank.kicked.emit(_tank)

	print("[BrightTankInteraction] Packaged %.0f pints of %s via %s" % [pints_to_package, recipe, pkg_name])

## Add "Keg Out" buttons for every connected keg to the actions array.
## If multiple kegs are on couplers, each gets its own button.
func _append_keg_out_actions(actions: Array) -> void:
	# Flat beer can't leave the tank. Force Carbonate is the button for that;
	# the status line already says the beer is flat.
	if not _tank.is_carbonated:
		return
	# A docked pallet is filled by the keg zone. Per-keg buttons here used to
	# replace that with a dead "kegging automatically" row.
	var linked_zone: Node = _find_linked_kegging_zone()
	if linked_zone != null and linked_zone.has_method("get_status_summary"):
		var ks: Dictionary = linked_zone.get_status_summary()
		if ks.get("has_pallet", false):
			return

	var all_kegs = _find_all_keg_targets()
	if all_kegs.is_empty():
		return
	for keg in all_kegs:
		if not is_instance_valid(keg):
			continue
		var beer_keg = keg as BeerKeg
		var keg_label: String = "%s Keg #%d" % [beer_keg.get_size_label(), beer_keg.keg_id]
		var can_fill: bool = beer_keg.can_receive() and _tank.pints_remaining > 0.0
		var tooltip_text: String = ""
		if can_fill:
			tooltip_text = "Fill %s (%.1f gal) — %.0f pints remaining" % [
				keg_label, beer_keg.get_capacity_gallons(), _tank.pints_remaining]
		elif not beer_keg.can_receive():
			tooltip_text = "%s is not ready (dirty or already full)" % keg_label
		else:
			tooltip_text = "No beer remaining in tank"
		var captured_keg = beer_keg
		actions.append({
			"label": "Keg Out \u2192 %s" % keg_label,
			"enabled": can_fill,
			"tooltip": tooltip_text,
			"callback": func():
				_do_keg_out(captured_keg)
		})

func _find_all_keg_targets() -> Array:
	var kegs: Array = []
	# Walk the parts chain via BFS from this BBT
	var all_parts = _find_all_parts_on_bbt()
	for part in all_parts:
		if not is_instance_valid(part):
			continue
		if part is KegCoupler:
			var coupler = part as KegCoupler
			if coupler.attached_keg != null and coupler.attached_keg is BeerKeg:
				kegs.append(coupler.attached_keg)
	return kegs

## Legacy single-keg finder (used by menu buttons).
func _find_keg_target() -> Variant:
	var kegs = _find_all_keg_targets()
	if kegs.is_empty():
		return null
	# Return the first fillable keg, or the first one if none are fillable
	for keg in kegs:
		if keg.can_receive():
			return { "keg": keg }
	return { "keg": kegs[0] }

## Fill a BeerKeg with beer from this BBT.
## Properly passes batch_data, quality score, true-to-brand, and fill date.
func _do_keg_out(beer_keg: BeerKeg) -> void:
	if _tank == null or beer_keg == null:
		return
	if not _tank.is_carbonated:
		return   # flat beer can't be kegged — see _append_keg_out_actions()
	if _tank.pints_remaining <= 0.0:
		return
	if not beer_keg.can_receive():
		return

	# Gather quality data to stamp on the keg
	var keg_quality: float = _tank.quality_result.total_score if _tank.quality_result != null else 0.0
	var keg_ttb: float = _tank.batch_data.get("true_to_brand", 0.0)
	var keg_date: String = ""
	var tm = _tank.get_node_or_null("/root/TimeManager")
	if tm:
		keg_date = tm.formatted_date()

	# Fill the keg — takes as many pints as the keg can hold (or whatever's left)
	var pints_filled = beer_keg.fill_with_beer(_tank.batch_data, _tank.pints_remaining,
		keg_date, keg_quality, keg_ttb, false, _tank)

	if pints_filled <= 0.0:
		return

	# Subtract from BBT
	_tank.pints_remaining -= pints_filled
	if _tank.pints_remaining <= 0.0:
		_tank.pints_remaining = 0.0
		_tank.state = 3  # KICKED
		if _tank.has_signal("kicked"):
			_tank.kicked.emit(_tank)

## Find the first active KegPalletStation (one with a loaded pallet and coupler batch).
func _find_active_keg_pallet_station():
	var stations := get_tree().get_nodes_in_group("keg_pallet_stations")
	for station in stations:
		if is_instance_valid(station) and station.has_method("has_active_batch"):
			if station.has_active_batch():
				return station
	return null

## Fill all kegs in a pallet batch simultaneously, draining from this BBT.
## Quality data (score, TTB, fill date) is stamped on every keg.
## PackagingKegs KEG SPEED: base minutes spent per coupler batch-fill (however
## many kegs are in it — they fill in parallel through the couplers). The
## skill cuts this down; see _keg_fill_speed_mult().
const KEG_FILL_MINUTES: float = 6.0

func _keg_fill_speed_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"PackagingKegs", "KEG SPEED", "percent", SkillTreeProgress.unlocked)
	return 1.0 - pct / 100.0

# ── BusinessSensory / BusinessLab: off-flavor checks ─────────────────────────
# Diacetyl (buttery) / Acetaldehyde (green apple) / DMS (cooked corn) are real
# values BeerQualityCalculator already scores every batch on. Every time Tank
# Reads is opened, BusinessSensory auto-tastes the batch for free and reveals
# a WORD (Clean/Trace/Noticeable/Strong) for whatever it catches. A Lab Test
# It (BusinessLab, costs cash + time) upgrades a row to the exact number
# instead. A Trace-level read (0.05–0.15) is subtle enough that only a
# lucky/skilled check catches it; Noticeable/Strong (>=0.15) is always caught.
# known_level per flavor: 0 = unknown ("???"), 1 = word (tasted),
# 2 = exact number (lab tested). Once a flavor is known at level 1, a later
# lab check on it always succeeds — you already know where to look, the lab
# just gets you the precise reading.
const OFF_FLAVOR_KEYS := {
	"diacetyl": "diacetyl_at_transfer",
	"acetaldehyde": "acetaldehyde_at_transfer",
	"dms": "dms_level",
}
const OFF_FLAVOR_TRACE_MAX: float = 0.15   # below this a check can still miss it

func _off_flavors_known_at(tank, min_level: int) -> bool:
	var known: Dictionary = tank.batch_data.get("off_flavor_known", {})
	for key in OFF_FLAVOR_KEYS:
		if int(known.get(key, 0)) < min_level:
			return false
	return true

## Runs one check against `tank`'s off-flavor reads, revealing whatever it
## manages to catch at (at least) `level_target`. Safe to call again later —
## a flavor already at or above level_target is left untouched, and a flavor
## already caught at level 1 always succeeds when checked again for level 2.
func _run_off_flavor_check(tank, catch_chance: float, level_target: int) -> void:
	if tank == null:
		return
	var known: Dictionary = tank.batch_data.get("off_flavor_known", {})
	for key in OFF_FLAVOR_KEYS:
		var current: int = int(known.get(key, 0))
		if current >= level_target:
			continue
		var caught: bool = current >= 1
		if not caught:
			var level: float = float(tank.batch_data.get(OFF_FLAVOR_KEYS[key], 0.0))
			caught = level < 0.05 or level >= OFF_FLAVOR_TRACE_MAX or randf() < catch_chance
		if caught:
			known[key] = level_target
	tank.batch_data["off_flavor_known"] = known

## BusinessSensory tuning — the automatic taste-check run on every Tank Reads.
func _sensory_catch_chance() -> float:
	return SkillTreeDatabase.max_effect(
			"BusinessSensory", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0

func _sensory_bonus_chance() -> float:
	return SkillTreeDatabase.max_effect(
			"BusinessSensory", "QUANTITY", "percent", SkillTreeProgress.unlocked) / 100.0

## BusinessLab tuning — a lab test costs a little cash + time (no beer used).
const LAB_BASE_COST: float = 20.0
const LAB_BASE_MINUTES: float = 10.0

func _lab_test_cost() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessLab", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	return LAB_BASE_COST * (1.0 - pct / 100.0)

func _lab_minutes_cost() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessLab", "SPEED", "percent", SkillTreeProgress.unlocked)
	return LAB_BASE_MINUTES * (1.0 - pct / 100.0)

func _lab_catch_chance() -> float:
	return SkillTreeDatabase.max_effect(
			"BusinessLab", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0

func _lab_bonus_chance() -> float:
	return SkillTreeDatabase.max_effect(
			"BusinessLab", "QUANTITY", "percent", SkillTreeProgress.unlocked) / 100.0

func _do_lab_test_it() -> void:
	if _tank == null:
		return
	var cost: float = _lab_test_cost()
	var em = _tank.get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and not em.spend_money(cost):
		_show_bt_toast("Not enough cash for a lab test ($%.0f)." % cost)
		return
	var tm = _tank.get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(_lab_minutes_cost())
	_run_off_flavor_check(_tank, _lab_catch_chance(), 2)
	_show_bt_toast("Lab tested BT #%d — check Tank Reads for the exact numbers." % _tank.tank_id)
	if randf() < _lab_bonus_chance():
		_bonus_check_another_tank(_lab_catch_chance(), 2)

## BusinessSensory/Lab QUANTITY: a lucky roll also checks one more ready
## batch elsewhere, for free — whichever ready tank isn't yet known at
## level_target. `silent` skips the toast (used by the automatic taste-check
## so opening Tank Reads doesn't spam a popup every time).
func _bonus_check_another_tank(
		catch_chance: float, level_target: int, silent: bool = false) -> void:
	for other in get_tree().get_nodes_in_group("bright_tanks"):
		if other == _tank or not is_instance_valid(other):
			continue
		if not (other.state == 1 or other.state == 2):   # CONDITIONING or SERVING
			continue
		if _off_flavors_known_at(other, level_target):
			continue
		_run_off_flavor_check(other, catch_chance, level_target)
		if not silent:
			_show_bt_toast("Bonus check — also read BT #%d while you were at it." % other.tank_id)
		return

func _do_keg_batch_fill(kegs: Array) -> void:
	if _tank == null or kegs.is_empty():
		return
	if not _tank.is_carbonated:
		return   # flat beer can't be kegged — see _append_keg_out_actions()
	var keg_quality: float = _tank.quality_result.total_score if _tank.quality_result != null else 0.0
	var keg_ttb: float     = _tank.batch_data.get("true_to_brand", 0.0)
	var keg_date: String   = ""
	var tm = _tank.get_node_or_null("/root/TimeManager")
	if tm:
		keg_date = tm.formatted_date()

	var total_pints_filled: float = 0.0
	var kegs_filled: int = 0

	for keg in kegs:
		if not is_instance_valid(keg):
			continue
		var beer_keg := keg as BeerKeg
		if not beer_keg.can_receive():
			continue
		if _tank.pints_remaining <= 0.0:
			break
		var pints_filled := beer_keg.fill_with_beer(
			_tank.batch_data, _tank.pints_remaining,
			keg_date, keg_quality, keg_ttb, false, _tank)
		if pints_filled > 0.0:
			_tank.pints_remaining -= pints_filled
			total_pints_filled    += pints_filled
			kegs_filled           += 1
			if _tank.pints_remaining <= 0.0:
				_tank.pints_remaining = 0.0
				_tank.state = 3  # KICKED
				if _tank.has_signal("kicked"):
					_tank.kicked.emit(_tank)
				break

	if kegs_filled > 0 and tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(KEG_FILL_MINUTES * _keg_fill_speed_mult())

	print("[BrightTankInteraction] Batch fill: %d keg(s), %.0f pints from BT #%d (%.0f remaining)" % [
		kegs_filled, total_pints_filled, _tank.tank_id, _tank.pints_remaining])

# ─── Kegging Zone helpers ───────────────────────────────────────────────────

## Find a KegPalletStation whose metadata "linked_bbt" matches this tank's name.
func _find_linked_kegging_zone():
	var stations := get_tree().get_nodes_in_group("keg_pallet_stations")
	for s in stations:
		if is_instance_valid(s) and s.has_meta("linked_bbt"):
			if s.get_meta("linked_bbt") == _tank.name:
				return s
	# Fallback: any station within 250px of this tank
	for s in stations:
		if is_instance_valid(s):
			if (_tank.global_position.distance_to((s as Node2D).global_position)) < 250.0:
				return s
	return null
