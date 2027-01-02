# vessel_interaction.gd
# Makes a Vessel node clickable. Shows a popup menu with actions
# appropriate to the vessel's current state and the brew step.
#
# Attach to the same StaticBody2D that has vessel.gd.
# Creates an Area2D for proximity detection (larger than the physics body
# so body_entered fires while the player stands next to the vessel).
extends Node
class_name VesselInteraction

var _vessel: Vessel = null
var _area: Area2D = null
var _player_inside: bool = false

func _ready() -> void:
	# IMPORTANT: keep processing even if the tree is paused (e.g. by MenuStack)
	process_mode = Node.PROCESS_MODE_ALWAYS

	_vessel = get_parent() as Vessel
	if _vessel == null:
		push_warning("[VesselInteraction] Parent is not a Vessel node")
		return

	# Create an Area2D for proximity / interact detection.
	# Make it LARGER than the vessel's physics collision so the player
	# can trigger body_entered while standing next to (not inside) the vessel.
	_area = _vessel.get_node_or_null("InteractArea")
	if _area == null:
		_area = Area2D.new()
		_area.name = "InteractArea"
		_area.input_pickable = true
		_area.collision_layer = 0
		_area.collision_mask = 1  # detect player
		var parent_col = _vessel.get_node_or_null("Col")
		if parent_col and parent_col is CollisionShape2D and parent_col.shape is RectangleShape2D:
			var new_col = CollisionShape2D.new()
			var bigger_shape = RectangleShape2D.new()
			# 40px larger on each side so the player triggers body_entered
			bigger_shape.size = parent_col.shape.size + Vector2(80, 80)
			new_col.shape = bigger_shape
			_area.add_child(new_col)
		elif parent_col and parent_col is CollisionShape2D:
			var new_col = CollisionShape2D.new()
			new_col.shape = parent_col.shape.duplicate()
			_area.add_child(new_col)
		_vessel.call_deferred("add_child", _area)

	_area.input_event.connect(_on_area_input_event)
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)

	print("[VesselInteraction] Ready on '%s'" % _vessel.vessel_key)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and _vessel:
			vim.register(self, _vessel, _vessel.vessel_key.capitalize())

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

# ─── Area2D click (works when no overlapping Area2D steals the event) ────
func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		# During a hose drag, DON'T consume area clicks — let them pass through
		# to ConnectableParts on the floor.
		if _find_active_hose_drag() != null:
			return
		print("[VesselInteraction] Area2D click on '%s'" % _vessel.vessel_key)
		_open_vessel_menu()

# ─── Primary input handler (fires BEFORE Area2D / Controls) ─────────────
# This is the main way clicks and E-key reach vessels during a brew.
func _input(event: InputEvent) -> void:
	if _vessel == null:
		return

	# Handle clicks via _input() (fires before Area2D) when the brewhouse Area2D
	# would otherwise steal the click. This covers: active brew, spent grain cleanup,
	# and when the vessel has a hose attached (so player can detach after knockout).
	var bm := _get_brewhouse_manager()
	var needs_attention = false
	if bm != null and (bm.is_brewing or _vessel.contents_type == Vessel.ContentsType.SPENT_GRAIN):
		needs_attention = true
	elif _vessel.has_output_valve and _vessel_has_hose_attached():
		needs_attention = true
	if not needs_attention:
		return

	# Don't intercept input when a UI overlay is open
	if _any_menu_open():
		return

	# ── Mouse click on vessel ──
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not MenuStack.pointer_over_ui() and _is_click_on_vessel(event.position):
			# During a hose drag, don't consume clicks — the Attach/Drop button handles it
			if _find_active_hose_drag() != null:
				return
			print("[VesselInteraction] _input() click hit '%s'" % _vessel.vessel_key)
			_open_vessel_menu()
			get_viewport().set_input_as_handled()
			return

	# ── E key when near vessel ──
	# NOTE: E-key is now handled centrally by VesselInteractionManager

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _vessel == null:
		return
	if _any_menu_open():
		return
	print("[VesselInteraction] interact_from_manager() on '%s'" % _vessel.vessel_key)
	_open_vessel_menu()

# ─── Proximity Detection ────────────────────────────────────────────────

## Check if the player is close enough to this vessel to interact via E key.
func _is_player_near() -> bool:
	if _vessel == null:
		return false
	# Use body_entered tracking if available
	if _player_inside:
		return true
	# Fallback: find player by node name and check distance
	var player = get_tree().current_scene.find_child("Player", true, false)
	if player == null or not (player is Node2D):
		return false
	var dist = _vessel.global_position.distance_to((player as Node2D).global_position)
	return dist < 160.0  # interaction range in pixels

## Check if a viewport click position lands on this vessel's Visual rect.
func _is_click_on_vessel(viewport_pos: Vector2) -> bool:
	if _vessel == null:
		return false
	var visual = _vessel.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	# Convert viewport position to world position using the canvas transform
	var world_pos: Vector2 = _vessel.get_canvas_transform().affine_inverse() * viewport_pos
	# Visual is a child of the vessel, so its world rect is vessel position + visual offset
	var rect := Rect2(
		_vessel.global_position + visual.position,
		visual.size
	)
	return rect.has_point(world_pos)

## Returns true if any full-screen menu/overlay is currently open.
## Ignores nodes that are queued for deletion (e.g. VesselMenu after
## _close_menu calls queue_free — it's still in the tree but dying).
func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for menu_name in ["VesselMenu", "BrewhouseMenu", "LauterFlowPanel", "ComputerMenu", "GlassStorageMenu", "RecipeCreation", "GrainOutMinigame", "WhirlpoolMinigame", "KnockoutMinigame", "FermentorMenu", "BrightTankMenu", "CipPopup", "BbtCipPopup", "TankReadsPopup", "HoseValvePicker", "BbtHoseValvePicker", "DEFilterValvePicker", "BadConnectionWarning", "PackagingLineMenu", "DEFilterMenu", "CentrifugeMenu", "CrossFlowMenu", "PartsConnectionMenu", "PartsBuilder3D", "ValveChoicePopup"]:
		var node = scene.find_child(menu_name, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false

# ─── Vessel Menu ─────────────────────────────────────────────────────────

func _open_vessel_menu() -> void:
	# Don't open if a menu/panel is already up
	if _any_menu_open():
		print("[VesselInteraction] Menu blocked — another menu is open")
		return

	# Special case: clicking the mash tun when empty and no brew in progress
	# opens the Brewhouse Menu directly (same menu as clicking the brewhouse).
	if _vessel.vessel_key == "mash_tun" and _vessel.is_empty():
		var bm := _get_brewhouse_manager()
		if bm == null or not bm.is_brewing:
			_open_brewhouse_menu(bm)
			return

	# Mid-brew, an EMPTY brewhouse vessel (e.g. the mash tun after lautering)
	# sends you to the vessel that has the beer in it instead of doing nothing.
	if _vessel.is_empty():
		var bm2 := _get_brewhouse_manager()
		if bm2 != null and (bm2.is_brewing or bm2.grain_out_pending):
			var target: Vessel = Vessel.active_brew_vessel(get_tree())
			if target != null and target != _vessel:
				var tvi = target.get_node_or_null("VesselInteraction")
				if tvi and tvi.has_method("_open_vessel_menu"):
					tvi._open_vessel_menu()
					return

	var menu = _build_menu()
	if menu == null:
		print("[VesselInteraction] No actions for '%s' — menu not shown" % _vessel.vessel_key)
		return
	print("[VesselInteraction] Opening vessel menu for '%s'" % _vessel.vessel_key)
	get_tree().current_scene.add_child(menu)

func _build_menu() -> CanvasLayer:
	var bm := _get_brewhouse_manager()
	var actions := _get_available_actions(bm)

	if actions.is_empty():
		return null

	var layer := CanvasLayer.new()
	layer.name = "VesselMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _vessel.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# Dim background — the floor stays visible, and a click outside closes.
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_menu(layer))
	layer.add_child(bg)

	# Panel capped to the viewport. Buttons scroll instead of running off the bottom.
	var vp_y: float = _vessel.get_viewport_rect().size.y
	var half_h: float = clampf(vp_y * 0.36, 150.0, 280.0)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -180
	panel.offset_top = -half_h
	panel.offset_right = 180
	panel.offset_bottom = half_h
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	# Title
	var vessel_name := _vessel.get_node_or_null("Label")
	var title_text: String = vessel_name.text if vessel_name else _vessel.vessel_key.to_upper()
	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Status
	var status := Label.new()
	var status_txt = _vessel.status_text()
	status.text = status_txt if status_txt != "" else "Empty"
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	# (12-11) user: mid-brew, the NEXT step goes on top and flashes so it's
	# obvious what to press (Heat to Boil → Boil → Whirlpool → Knock Out…).
	var next_idx: int = _next_step_action_index(bm, actions)
	if next_idx > 0:
		var na: Dictionary = actions[next_idx]
		actions.remove_at(next_idx)
		actions.insert(0, na)
		next_idx = 0
	var where: String = _next_step_hint(bm)
	if where != "" and next_idx < 0:
		var hint := Label.new()
		hint.text = where
		hint.add_theme_font_size_override("font_size", 15)
		hint.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(hint)
		_flash(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(scroll)
	var buttons := VBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_theme_constant_override("separation", 8)
	scroll.add_child(buttons)

	# Action buttons
	for ai in actions.size():
		var action: Dictionary = actions[ai]
		var btn := Button.new()
		btn.text = action["label"]
		btn.custom_minimum_size = Vector2(0, 40)
		btn.disabled = not action.get("enabled", true)
		if ai == next_idx:
			btn.text = "▶ NEXT: " + str(action["label"])
			btn.custom_minimum_size = Vector2(0, 48)
			btn.add_theme_font_size_override("font_size", 18)
			btn.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
			btn.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.55))
			btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.55))
			_flash(btn)
		if action.has("tooltip"):
			btn.tooltip_text = action["tooltip"]
		if action.has("callback"):
			var callback: Callable = action["callback"]
			btn.pressed.connect(func():
				_close_menu(layer)
				callback.call()
			)
		else:
			# No callback — just close the menu if somehow pressed
			btn.pressed.connect(func(): _close_menu(layer))
		buttons.add_child(btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	return layer

## Action labels that ARE the brew's next step, by BrewStep (first enabled match wins).
const NEXT_STEP_LABELS := {
	BrewhouseManager.BrewStep.LAUTER: ["Uncover the Mash", "Start Lautering", "Adjust Lauter Flow"],
	BrewhouseManager.BrewStep.HEAT_TO_BOIL: ["Heat to Boil", "Transfer to Boil Kettle"],
	BrewhouseManager.BrewStep.BOIL: ["Add Hops", "Boil 60 min"],
	BrewhouseManager.BrewStep.WHIRLPOOL: ["Start Whirlpool", "Whirlpool (In-Kettle)"],
	BrewhouseManager.BrewStep.KNOCKOUT: ["Knock Out"],
}
const STEP_VESSEL := {
	BrewhouseManager.BrewStep.LAUTER: "Mash Tun",
	BrewhouseManager.BrewStep.HEAT_TO_BOIL: "Boil Kettle",
	BrewhouseManager.BrewStep.BOIL: "Boil Kettle",
	BrewhouseManager.BrewStep.WHIRLPOOL: "Whirlpool",
	BrewhouseManager.BrewStep.KNOCKOUT: "Boil Kettle / Whirlpool",
}

func _next_step_action_index(bm: BrewhouseManager, actions: Array) -> int:
	if bm == null:
		return -1
	var labels: Array = []
	if bm.is_brewing:
		labels = NEXT_STEP_LABELS.get(bm.current_step, [])
	if labels.is_empty() and _vessel.contents_type == Vessel.ContentsType.SPENT_GRAIN:
		labels = ["Grain Out", "Auto Grain-Out"]   # brew's done — clear the tun
	for i in actions.size():
		if not bool(actions[i].get("enabled", true)):
			continue
		var lbl: String = str(actions[i].get("label", ""))
		for l in labels:
			if lbl.begins_with(str(l)):
				return i
	return -1

## "Next step: Heat to Boil — at the Boil Kettle" when that step isn't on THIS vessel.
func _next_step_hint(bm: BrewhouseManager) -> String:
	if bm == null or not bm.is_brewing:
		return ""
	var step: int = bm.current_step
	if step == BrewhouseManager.BrewStep.MASH_REST:
		return "Mash is resting — next: Start Lautering at the Mash Tun"
	if bm.is_souring():
		return bm.can_start_lauter()
	if not NEXT_STEP_LABELS.has(step):
		return ""
	if step == BrewhouseManager.BrewStep.BOIL and bm.boil_active and _boil_hops_all_in(bm):
		return "Boiling — next: Whirlpool when the boil finishes"
	var step_name: String = str(BrewhouseManager.STEP_LABELS[step]) if step < BrewhouseManager.STEP_LABELS.size() else ""
	return "▶ Next step: %s — at the %s" % [step_name, str(STEP_VESSEL.get(step, "brewhouse"))]

## Gentle pulse so the next step catches the eye (runs while the menu is open/paused).
func _flash(c: CanvasItem) -> void:
	var tw: Tween = null
	if c.is_inside_tree():
		tw = c.create_tween()
	if tw == null:
		c.ready.connect(func(): _flash(c), CONNECT_ONE_SHOT)
		return
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_loops()
	# a slow, soft breath (user 12-13: calm and cozy, not a fast flash)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(c, "modulate", Color(1.2, 1.12, 0.85, 1.0), 2.0)
	tw.tween_property(c, "modulate", Color(1, 1, 1, 1), 2.0)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _vessel.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

## Walk up from this vessel to its BrewhouseSite container (for whole-brewhouse moves).
func _find_brewhouse_site() -> Node2D:
	var n: Node = _vessel.get_parent()
	while n != null:
		if n.is_in_group("brewhouse_site") and n is Node2D:
			return n as Node2D
		n = n.get_parent()
	return null

## Build the list of actions available for this vessel right now.
func _get_available_actions(bm: BrewhouseManager) -> Array:
	var actions: Array = []

	# "Attach Hose to Valve" — available if a hose drag is in progress
	var active_drag = _find_active_hose_drag()
	if active_drag != null and _vessel.has_output_valve:
		actions.append({
			"label": "Attach Hose to Outlet",
			"enabled": true,
			"tooltip": "Connect the hose you're dragging to this vessel's outlet valve",
			"callback": func():
				_connect_hose_drag_to_vessel(active_drag)
		})

	match _vessel.vessel_key:
		"mash_tun":
			actions.append_array(_mash_tun_actions(bm))
		"boil_kettle":
			actions.append_array(_boil_kettle_actions(bm))
		"whirlpool":
			actions.append_array(_whirlpool_actions(bm))
		"holding_vessel":
			actions.append_array(_holding_vessel_actions(bm))

	# Move the WHOLE brewhouse — like "Move Tank" on an FV. Empty + not brewing.
	var _site := _find_brewhouse_site()
	var _vmm := _vessel.get_node_or_null("/root/VesselMoveManager")
	var _move_why := BrewhouseCommerce.move_block_reason(_site) if _site != null else "No brewhouse selected."
	var _can_move := _site != null and _vmm != null and _move_why == ""
	actions.append({
		"label": "Move Brewhouse",
		"enabled": _can_move,
		"tooltip": "Pick up and reposition this whole brewhouse" if _can_move else _move_why,
		"callback": func():
			if _site and _vmm:
				var why := BrewhouseCommerce.move_block_reason(_site)
				if why != "":
					var gm = _vessel.get_node_or_null("/root/GameManager")
					if gm and gm.has_method("show_toast"):
						gm.show_toast(why, 3.0)
					return
				var _b = _vmm.brewery_bounds() if _vmm.has_method("brewery_bounds") else Rect2()
				_vmm.start_move(_site, _b)
	})

	# Sell this brewhouse once another is owned. Always keep ≥ 1.
	var _tree := _vessel.get_tree()
	var _sell_why := BrewhouseCommerce.sell_block_reason(_tree, _site) if _site != null else "No brewhouse selected."
	var _can_sell := _site != null and _sell_why == ""
	var _sell_price := int(BrewhouseCommerce.sell_value(_site)) if _site != null else 0
	actions.append({
		"label": "Sell Brewhouse ($%d)" % _sell_price,
		"enabled": _can_sell,
		"tooltip": "Sell this brewhouse and keep at least one" if _can_sell else _sell_why,
		"callback": func():
			if _site == null:
				return
			var why := BrewhouseCommerce.sell(_site)
			if why != "":
				var gm2 = get_node_or_null("/root/GameManager")
				if gm2 and gm2.has_method("show_toast"):
					gm2.show_toast(why, 3.0)
	})

	# Mill upgrades — buy a bigger mill for THIS brewhouse (mash tun only; wet mill
	# is gated to 50 BBL+ inside upgrade_catalog). Higher efficiency = less grain.
	if _vessel.vessel_key == "mash_tun" and _site != null:
		var _em = _vessel.get_node_or_null("/root/EconomyManager")
		var _bbl := int(_site.get("size_bbl"))
		var _cur := String(_site.get("mill_type"))
		if _cur == "":
			_cur = BrewhouseSpec.for_size(_bbl).base_mill_type
		for _up in Mill.upgrade_catalog(_cur, _bbl):
			var _u = _up
			var _price := float(_u["price"])
			var _afford: bool = _em != null and _em.can_afford(_price)
			actions.append({
				"label": "Install %s (%d%% eff) — $%dk" % [_u["label"], int(float(_u["efficiency"]) * 100.0), int(_price / 1000.0)],
				"enabled": _afford and not (bm != null and bm.is_brewing),
				"tooltip": "Upgrade this brewhouse's mill for higher grain efficiency" if _afford else "Not enough money",
				"callback": func():
					if _em and _em.can_afford(_price):
						_em.spend_money(_price)
						_site.set_mill(String(_u["mill_type"]))
			})

	# Universal: clean/empty vessel — spent grain removal
	if _vessel.contents_type == Vessel.ContentsType.SPENT_GRAIN:
		# For small brewhouses (5, 15 BBL): launch the grain-out minigame
		# For larger brewhouses (50+ BBL): automated auger/CIP (instant for now)
		var brewhouse_size = bm.size_bbl if bm else 5
		if brewhouse_size <= 5:
			# 5 BBL nano rig has NO mechanical rakes — it's a pure manual rake-out
			# (no rake arm, nothing to get stuck on). Different minigame.
			actions.append({
				"label": "Grain Out (Rake by Hand)",
				"enabled": true,
				"tooltip": "No power rakes on the 5 BBL — open the man way and rake the spent grain out by hand",
				"callback": func():
					_launch_manual_grain_out_minigame(bm)
			})
		elif brewhouse_size <= 15:
			actions.append({
				"label": "Grain Out (Open Man Way)",
				"enabled": true,
				"tooltip": "Open the mash side man way and rake spent grain into a container",
				"callback": func():
					_launch_grain_out_minigame(bm)
			})
		elif bm != null and bm.grain_out_auto_active:
			actions.append({
				"label": "Power rakes clearing grain… (%d%%)" % int(bm.grain_out_progress() * 100.0),
				"enabled": false,
				"tooltip": "The power rakes are augering the spent grain out — set it and forget it.",
				"callback": func(): pass
			})
		else:
			# Big brewhouses: set-and-forget — the power rakes auto-clear the grain
			# over a short time in the background, no raking by the player.
			actions.append({
				"label": "Auto Grain-Out (Power Rakes)",
				"enabled": true,
				"tooltip": "Start the power rakes — they clear the spent grain automatically. No raking; walk away.",
				"callback": func():
					if bm:
						bm.start_auto_grain_out(_vessel.vessel_key)
			})

	# Other vessels on the rig (boil kettle, whirlpool…): offer the mash tun's
	# grain-out too, so the player doesn't have to stand exactly at the tun.
	elif _vessel.vessel_key != "mash_tun":
		var tun_vi := _sibling_mash_tun_interaction()
		if tun_vi != null:
			actions.append({
				"label": "Grain Out the Mash Tun",
				"enabled": true,
				"tooltip": "The mash tun still holds spent grain — clear it out",
				"callback": func():
					tun_vi.call_deferred("start_grain_out")
			})

	# Paint the whole brewhouse (user 12-14) — every rendered rig
	var psite := _find_brewhouse_site()
	if psite != null and psite.has_method("set_paint") and _vessel.get("_rig") != null:
		actions.append({
			"label": "Paint Brewhouse",
			"enabled": true,
			"tooltip": "Colour + finish for the vessels' bodies, tops & seams, and pipes & manways",
			"callback": func():
				TankPaintPopup.open(psite)
		})
	print("[VesselInteraction] '%s' actions: %d items" % [_vessel.vessel_key, actions.size()])
	return actions

## The VesselInteraction of THIS rig's mash tun, if it holds spent grain.
func _sibling_mash_tun_interaction() -> VesselInteraction:
	var parent := _vessel.get_parent()
	if parent == null:
		return null
	for v in parent.get_children():
		if v is Vessel and v.vessel_key == "mash_tun" and v.contents_type == Vessel.ContentsType.SPENT_GRAIN:
			for c in v.get_children():
				if c is VesselInteraction:
					return c
	return null

func _mash_tun_actions(bm: BrewhouseManager) -> Array:
	var actions: Array = []

	if bm == null:
		return actions

	# If empty and no brew in progress — handled by _open_vessel_menu() which
	# opens the Brewhouse Menu directly. Nothing to add here.
	if _vessel.is_empty() and not bm.is_brewing:
		return actions

	# If mash is resting — show status
	if bm.is_brewing and bm.current_step == BrewhouseManager.BrewStep.MASH_REST:
		actions.append({
			"label": "Mash Rest in Progress...",
			"enabled": false,
			"tooltip": "Enzymes are converting starch. Wait for rest to complete."
		})

	# Lauter running in background — always show "Adjust Flow" button
	if bm.is_brewing and bm.get_active_lauter() != null:
		var lauter = bm.get_active_lauter()
		var bm_ref = bm
		actions.append({
			"label": "Adjust Lauter Flow (%d%%)" % int(lauter.wort_collected),
			"enabled": true,
			"tooltip": "Open flow control panel",
			"callback": func():
				_open_lauter_flow_panel(bm_ref)
		})

	# A covered, souring mash: take the cover off whenever you like the pH
	elif bm.is_brewing and bm.is_souring():
		var ready: bool = bm.sour_ph() <= SourBeer.SOUR_HIGH
		actions.append({
			"label": ("Uncover the Mash (pH %.1f)" if ready else "Uncover Early (only pH %.1f)") % bm.sour_ph(),
			"enabled": true,
			"tooltip": "Souring for %.0f h. A good sour is pH %.1f to %.1f, about a day. Past two days it turns to vinegar." % [
				bm.sour_hours(), SourBeer.SOUR_LOW, SourBeer.SOUR_HIGH],
			"callback": func(): bm.uncover_mash()
		})

	# Show "Start Lautering" when mash tun has beer and lauter hasn't started yet
	elif bm.is_brewing and not _vessel.is_empty():
		if bm.current_step == BrewhouseManager.BrewStep.LAUTER:
			var prereq = bm.check_prereq(BrewhouseManager.BrewStep.LAUTER)
			var bm_ref = bm
			actions.append({
				"label": "Start Lautering",
				"enabled": prereq == "",
				"tooltip": prereq if prereq != "" else "Separate wort from grain",
				"callback": func():
					if bm_ref.start_lauter():
						# Immediately open the flow panel so the player can
						# watch and adjust while lautering runs
						_open_lauter_flow_panel(bm_ref)
			})
			if bm.can_cover_mash():
				actions.append({
					"label": "Cover the Mash and Let It Sour (1 day)",
					"enabled": true,
					"tooltip": "Kettle sour: bacteria on the grain sour the mash while you sleep. Free and rounder than lactic acid, but ties up the brewhouse for a day.",
					"callback": func(): bm.cover_mash()
				})
		elif bm.current_step < BrewhouseManager.BrewStep.LAUTER:
			var reason = "Mash rest must finish first" if bm.current_step == BrewhouseManager.BrewStep.MASH_REST else "Complete mash-in first"
			actions.append({
				"label": "Start Lautering",
				"enabled": false,
				"tooltip": reason,
			})

	return actions

## Kicks off the real boil timer for target_minutes. Hops aren't added yet —
## that's the separate "Add Hops" click below, once boiling has begun.
func _do_start_boil(bm: BrewhouseManager, target_minutes: float) -> void:
	bm.start_boil(target_minutes)
	print("[VesselInteraction] Boil started: %.0f min target" % target_minutes)

## Every boil hop addition is in the kettle.
func _boil_hops_all_in(bm: BrewhouseManager) -> bool:
	return bm.get_boil_additions().all(func(a): return bool(a.get("added", false)))

## Adds one hop addition (index into get_boil_additions()); a toast says why if it can't.
func _do_add_hops(bm: BrewhouseManager, index: int) -> void:
	var why: String = bm.try_add_boil_hops(index)
	var gm = get_node_or_null("/root/GameManager")
	if why != "" and gm and gm.has_method("show_toast"):
		gm.show_toast(why, 3.0)

func _boil_kettle_actions(bm: BrewhouseManager) -> Array:
	var actions: Array = []

	# "Attach Hose to Outlet" — always available when the vessel has an output valve
	if _vessel.has_output_valve:
		var has_hose = _vessel_has_hose_attached()
		if not has_hose:
			actions.append({
				"label": "Attach Hose to Outlet",
				"enabled": true,
				"tooltip": "Connect a hose to the boil kettle outlet valve",
				"callback": func():
					_on_attach_hose_to_outlet()
			})
		actions.append({
			"label": "Detach Hose",
			"enabled": has_hose,
			"tooltip": "Disconnect the hose from this vessel" if has_hose else "No hose attached",
			"callback": func():
				_detach_hose_from_vessel()
		})

		# "Build Parts" — build a parts pathway from this vessel's valve
		actions.append({
			"label": "Build Parts",
			"enabled": true,
			"tooltip": "Build a pathway from this vessel using T-fittings, elbows, sight glasses, and more",
			"callback": func():
				_open_parts_menu()
		})

	if bm == null or not bm.is_brewing:
		return actions

	# If wort is in the kettle and we're at HEAT_TO_BOIL or BOIL
	if bm.current_step == BrewhouseManager.BrewStep.HEAT_TO_BOIL:
		actions.append({
			"label": "Heat to Boil",
			"enabled": true,
			"tooltip": "Bring the wort to a rolling boil",
			"callback": func():
				_vessel.set_contents(_vessel.contents, Vessel.ContentsType.BOILING_WORT)
				bm.complete_step()  # advance to BOIL
		})

	if bm.current_step == BrewhouseManager.BrewStep.BOIL:
		if bm.boil_active:
			# One button per hop addition. Each is due with its own minutes left in the
			# boil; late is a small (not crushing) loss of bitterness.
			var additions: Array = bm.get_boil_additions()
			for i in additions.size():
				if bool(additions[i].get("added", false)):
					continue
				var due: bool = bm.is_boil_addition_due(additions[i])
				actions.append({
					"label": ("Add Hops: %s" % additions[i]["label"]) if due else "%s: due in %d min" % [
						additions[i]["label"], ceili(bm.get_boil_remaining_min() - float(additions[i]["boil_min"]))],
					"enabled": due,
					"tooltip": "Add these hops now — the longer you wait, the less bitter (and slightly lower True to Brand) it comes out.",
					"callback": func(): _do_add_hops(bm, i)
				})
			actions.append({
				"label": "Boiling... %d%%%s" % [int(bm.get_boil_progress() * 100.0), "" if _boil_hops_all_in(bm) else " (hops still to go)"],
				"enabled": false,
				"tooltip": "The wort is at a rolling boil — this takes real time.",
				"callback": func(): pass
			})
		elif Seltzer.is_seltzer(bm.active_recipe):
			actions.append({
				"label": "Boil %d min (Seltzer)" % int(Seltzer.BOIL_MIN),
				"enabled": true,
				"tooltip": "Just long enough to sanitize the sugar water. No hops, no long boil: that would only darken it.",
				"callback": func(): _do_start_boil(bm, Seltzer.BOIL_MIN)
			})
		else:
			var prereq = bm.check_prereq(BrewhouseManager.BrewStep.BOIL)
			actions.append({
				"label": "Boil 60 min (Standard)",
				"enabled": prereq == "",
				"tooltip": prereq if prereq != "" else "A normal, standard boil.",
				"callback": func(): _do_start_boil(bm, 60.0)
			})
			actions.append({
				"label": "Boil 75 min (Extended)",
				"enabled": prereq == "",
				"tooltip": prereq if prereq != "" else "Extra time in the kettle: a bit darker, a bit more bitter, a bit higher gravity.",
				"callback": func(): _do_start_boil(bm, 75.0)
			})
			actions.append({
				"label": "Boil 90 min (Long)",
				"enabled": prereq == "",
				"tooltip": prereq if prereq != "" else "A long boil: noticeably darker, more bitter, and higher gravity.",
				"callback": func(): _do_start_boil(bm, 90.0)
			})

	actions.append_array(_sour_kettle_actions(bm))

	# At 5 BBL there's no separate whirlpool — it's done in the boil kettle
	var loadout = _vessel.get_node_or_null("/root/BrewhouseLoadout")
	var has_whirlpool_vessel = loadout and loadout.vessels.get("whirlpool", false) if loadout else false

	if not has_whirlpool_vessel and bm.current_step == BrewhouseManager.BrewStep.WHIRLPOOL:
		var bm_whirl_ref = bm
		var vessel_whirl_ref = _vessel
		actions.append({
			"label": "Whirlpool (In-Kettle)",
			"enabled": true,
			"tooltip": "Spin the wort to settle trub and form a tight cone",
			"callback": func():
				_launch_whirlpool_minigame(bm_whirl_ref, vessel_whirl_ref)
		})
	if not has_whirlpool_vessel:
		actions.append_array(_honey_whirlpool_actions(bm))

	if bm.current_step == BrewhouseManager.BrewStep.KNOCKOUT:
		var prereq = bm.check_prereq(BrewhouseManager.BrewStep.KNOCKOUT)
		# Show which FMT the beer will go to based on hose connection
		var ko_label = "Knock Out to Fermentor"
		var ko_tooltip = prereq if prereq != "" else "Cool wort and transfer to fermentor"
		var connected_fmt = bm.get_hose_connected_fermentor()
		if connected_fmt and prereq == "":
			ko_label = "Knock Out to FMT #%d" % connected_fmt.tank_id
			ko_tooltip = "Cool wort and transfer to Fermentor #%d via hose" % connected_fmt.tank_id
		var bm_ref = bm
		var vessel_ref = _vessel
		actions.append({
			"label": ko_label,
			"enabled": prereq == "",
			"tooltip": ko_tooltip,
			"callback": func():
				_launch_knockout_minigame(bm_ref, vessel_ref)
		})

	return actions

func _whirlpool_actions(bm: BrewhouseManager) -> Array:
	var actions: Array = []

	if bm == null or not bm.is_brewing:
		return actions

	if bm.current_step == BrewhouseManager.BrewStep.WHIRLPOOL:
		var prereq = bm.check_prereq(BrewhouseManager.BrewStep.WHIRLPOOL)
		actions.append({
			"label": "Start Whirlpool",
			"enabled": prereq == "",
			"tooltip": prereq if prereq != "" else "Spin the wort to settle trub",
			"callback": func():
				# TODO: Launch whirlpool minigame
				# For now, auto-advance
				bm.complete_step()  # advance to KNOCKOUT
		})
	actions.append_array(_honey_whirlpool_actions(bm))

	return actions

# ── Whirlpool honey (user 12-03) ─────────────────────────────────────────────
# Like a whirlpool hop: honey stirred into the hot wort before KO. It rides on
# the brew (active_recipe.honey_whirlpool_lbs) and the fermentor applies it at
# KO — OG / ABV up, honey note at whirlpool strength (some aroma cooks off).
func _honey_whirlpool_actions(bm: BrewhouseManager) -> Array:
	if bm == null or not bm.is_brewing:
		return []
	if bm.current_step != BrewhouseManager.BrewStep.WHIRLPOOL and bm.current_step != BrewhouseManager.BrewStep.KNOCKOUT:
		return []
	var ci = _vessel.get_node_or_null("/root/CraftingInventory")
	var have: int = ci.get_count(FermentorTank.HONEY_ITEM) if ci else 0
	var added: float = float(bm.active_recipe.get("honey_whirlpool_lbs", 0.0))
	if have <= 0 and added <= 0.0:
		return []
	var label := "Add Honey to Whirlpool (%d lb on hand)" % have
	if added > 0.0:
		label += " — %.0f lb in" % added
	return [{
		"label": label,
		"enabled": have > 0,
		"tooltip": "No honey in storage — wild bee trees in the forest." if have <= 0 else
			"Stir wild honey (82 °Bx) into the hot wort, like a whirlpool hop: more OG and ABV, a honey note. Some aroma cooks off — fermenter honey keeps more.",
		"callback": func(): _open_whirlpool_honey(bm)
	}]

## Wort OG / FG (°P) the brew is heading for, honey already in included.
static func _whirlpool_wort(recipe: Dictionary) -> Dictionary:
	var abv: float
	if recipe.has("abv"):
		abv = float(recipe.get("abv", 0.0))
	else:
		abv = str(recipe.get("est_abv", "0")).replace("%", "").strip_edges().to_float()
	var att: float = float(recipe.get("attenuation", 0.75))
	if att <= 0.0:
		att = 0.75
	var og: float = abv / (att * 0.516)
	var fg: float = og * (1.0 - att)
	var bbl: float = float(recipe.get("bbl", 5.0))
	var w: float = float(recipe.get("honey_whirlpool_lbs", 0.0))
	if w > 0.0:
		var b: Dictionary = FermentorTank.honey_blend(bbl, og, fg, w)
		og = float(b.og)
		fg = float(b.fg)
	return {"og": og, "fg": fg, "bbl": bbl}

func _open_whirlpool_honey(bm: BrewhouseManager) -> void:
	HoneyAddPopup.open(self, "Add Honey — Whirlpool",
		"Wild honey: %.0f °Bx, ~%d%% fermentable. Stirred in hot, it loses some aroma (like a whirlpool hop)." % [FruitDB.brix("honey"), int(FermentorTank.HONEY_FERMENTABLE * 100.0)],
		func(lbs: int) -> String:
			var w: Dictionary = _whirlpool_wort(bm.active_recipe)
			var b: Dictionary = FermentorTank.honey_blend(float(w.bbl), float(w.og), float(w.fg), float(lbs))
			return "Wort %.1f → %.1f °P (+%.2f)   ·   ABV ≈ %.1f%% → %.1f%%
Honey note +%.2f" % [
				float(w.og), float(b.og), float(b.d_plato), (float(w.og) - float(w.fg)) * 0.516, float(b.abv),
				float(FermentorTank.honey_notes(float(b.share), "whirlpool").honey)],
		func(lbs: int) -> void:
			bm.active_recipe["honey_whirlpool_lbs"] = float(bm.active_recipe.get("honey_whirlpool_lbs", 0.0)) + float(lbs)
			print("[VesselInteraction] Whirlpool honey: +%d lb (%.0f lb in)" % [lbs, float(bm.active_recipe.honey_whirlpool_lbs)]))

# ── Lactic acid + lactose in the boil kettle (SourBeer) ──────────────────────
func _sour_kettle_actions(bm: BrewhouseManager) -> Array:
	if _vessel.is_empty() or Seltzer.is_seltzer(bm.active_recipe) or not (bm.current_step in [BrewhouseManager.BrewStep.HEAT_TO_BOIL,
			BrewhouseManager.BrewStep.BOIL, BrewhouseManager.BrewStep.WHIRLPOOL]):
		return []
	var ii = _vessel.get_node_or_null("/root/IngredientInventory")
	if ii == null:
		return []
	var r: Dictionary = bm.active_recipe
	var w: Dictionary = _kettle_wort(bm)
	var ph: float = float(r.get("beer_ph", SourBeer.WORT_PH))
	var acid: float = float(ii.get(SourBeer.LACTIC_VAR))
	var lactose: float = float(ii.get(SourBeer.LACTOSE_VAR))
	var need: float = SourBeer.acid_oz(float(w.bbl), float(w.og), ph, SourBeer.TARGET_PH)
	var out: Array = []
	if ph - 0.1 >= SourBeer.MIN_PH:
		out.append({
			"label": "Add Lactic Acid (wort is pH %.1f)" % ph,
			"enabled": _lactic_steps(w, ph, acid) > 0,
			"tooltip": ("Sour it right now. This wort needs about %.0f oz to reach pH %.1f; you have %.0f oz." % [need, SourBeer.TARGET_PH, acid]
				if need > 0.0 else "Already at a good sour pH.") + ("\nBuy it at the computer: Equipment, Brewing Additives." if acid < need else ""),
			"callback": func(): _open_lactic(bm)
		})
	var in_already: float = float(r.get("lactose_added_lbs", 0.0))
	out.append({
		"label": "Add Lactose (%.0f lb on hand)%s" % [lactose, (" — %.0f lb in" % in_already) if in_already > 0.0 else ""],
		"enabled": lactose >= 1.0,
		"tooltip": "Sugar the yeast can't eat: a sweeter finish. Heading for a final gravity of %.1f °P.%s" % [
			float(w.fg), "" if lactose >= 1.0 else "\nBuy it at the computer: Equipment, Brewing Additives."],
		"callback": func(): _open_lactose(bm)
	})
	return out

## Batch size and the OG / FG this wort is heading for, honey and lactose included.
func _kettle_wort(bm: BrewhouseManager) -> Dictionary:
	var r: Dictionary = bm.active_recipe.duplicate()
	r["bbl"] = SourBeer.recipe_bbl(r, float(bm.size_bbl))
	var w: Dictionary = _whirlpool_wort(r)
	var g: Dictionary = SourBeer.lactose_blend(float(w.bbl), float(w.og), float(w.fg), float(r.get("lactose_added_lbs", 0.0)))
	return {"bbl": w.bbl, "og": g.og, "fg": g.fg, "abv": g.abv}

## How many 0.1 pH steps down the acid on hand will reach.
static func _lactic_steps(w: Dictionary, ph: float, acid: float) -> int:
	var n := 0
	while ph - 0.1 * (n + 1) >= SourBeer.MIN_PH - 0.001 and SourBeer.acid_oz(float(w.bbl), float(w.og), ph, ph - 0.1 * (n + 1)) <= acid:
		n += 1
	return n

func _open_lactic(bm: BrewhouseManager) -> void:
	var ii = _vessel.get_node_or_null("/root/IngredientInventory")
	var w: Dictionary = _kettle_wort(bm)
	var ph: float = float(bm.active_recipe.get("beer_ph", SourBeer.WORT_PH))
	var acid: float = float(ii.get(SourBeer.LACTIC_VAR))
	var most := _lactic_steps(w, ph, acid)
	var oz_for := func(n: int) -> float: return SourBeer.acid_oz(float(w.bbl), float(w.og), ph, ph - 0.1 * n)
	BrewAddPopup.open(self, "Add Lactic Acid", "Pick the pH you want. %.1f BBL of %.1f °P wort, now at pH %.1f.\nA good sour is pH %.1f to %.1f. You have %.0f oz." % [
			float(w.bbl), float(w.og), ph, SourBeer.SOUR_LOW, SourBeer.SOUR_HIGH, acid],
		[{"label": "", "max": most, "start": mini(most, maxi(roundi((ph - SourBeer.TARGET_PH) / 0.1), 1))}],
		func(_i: int, n: int) -> String: return "pH %.1f" % (ph - 0.1 * n),
		func(_i: int, n: int) -> String:
			var to: float = ph - 0.1 * n
			var say := "Hardly sour yet"
			if to < SourBeer.SOUR_LOW - 0.001: say = "Harsh, too sour"
			elif to <= SourBeer.SOUR_HIGH + 0.001: say = "Properly sour"
			elif to <= 4.0: say = "A little tart"
			return "Pour in %.0f oz of lactic acid\n%s" % [oz_for.call(n), say],
		func(_i: int, n: int) -> void:
			var oz: float = oz_for.call(n)
			if ii.consume(SourBeer.LACTIC_VAR, oz):
				SourBeer.apply_lactic(bm.active_recipe, float(w.og), ph - 0.1 * n, oz),
		"Less acid", "More acid")   # a plain + would send the pH number down

func _open_lactose(bm: BrewhouseManager) -> void:
	var ii = _vessel.get_node_or_null("/root/IngredientInventory")
	var w: Dictionary = _kettle_wort(bm)
	var have: float = floorf(float(ii.get(SourBeer.LACTOSE_VAR)))
	var lbs_of := func(n: int) -> float: return minf(n * 5.0, have)
	BrewAddPopup.open(self, "Add Lactose",
		"Milk sugar the yeast can't eat, so the beer finishes sweeter. Fruited beers taste best at the right final gravity: strawberries 13 °P, peaches 15, lemons 9. Very sweet fruit aims for half its sugar: cherries 10, mangoes 11.\n%.0f lb on hand." % have,
		[{"label": "", "max": ceili(have / 5.0), "start": mini(2, ceili(have / 5.0))}],
		func(_i: int, n: int) -> String: return "%.0f lb" % lbs_of.call(n),
		func(_i: int, n: int) -> String:
			var g: Dictionary = SourBeer.lactose_blend(float(w.bbl), float(w.og), float(w.fg), lbs_of.call(n))
			return "Final gravity %.1f → %.1f °P   ·   ABV about %.1f%%" % [float(w.fg), float(g.fg), float(g.abv)],
		func(_i: int, n: int) -> void:
			var lbs: float = lbs_of.call(n)
			if ii.consume(SourBeer.LACTOSE_VAR, lbs):
				bm.active_recipe["lactose_added_lbs"] = float(bm.active_recipe.get("lactose_added_lbs", 0.0)) + lbs)

func _holding_vessel_actions(bm: BrewhouseManager) -> Array:
	# For larger brewhouses (50+ BBL), wort goes here before the boil kettle.
	# Offer to transfer to boil kettle when ready.
	var actions: Array = []

	if bm == null or not bm.is_brewing:
		return actions

	if not _vessel.is_empty() and bm.current_step == BrewhouseManager.BrewStep.HEAT_TO_BOIL:
		actions.append({
			"label": "Transfer to Boil Kettle",
			"enabled": true,
			"tooltip": "Pump wort from holding vessel to boil kettle",
			"callback": func():
				# Move wort to boil kettle
				var boil_vessel = _find_vessel("boil_kettle")
				if boil_vessel:
					boil_vessel.set_contents(_vessel.contents, Vessel.ContentsType.WORT)
				_vessel.clear_contents()
				if bm:
					bm.set_vessel_contents("boil_kettle", bm.active_recipe.get("name", ""))
					bm.clear_vessel("holding_vessel")
		})

	return actions

## Open the Brewhouse Menu so the player can select a recipe and start brewing.
## Mirrors what brewhouse_interaction.gd does when the brewhouse Area2D is clicked.
func _open_brewhouse_menu(bm: BrewhouseManager) -> void:
	# Don't open if a menu is already up
	if _any_menu_open():
		return
	var menu_script = load("res://scenes/brewhouse_menu.tscn")
	if menu_script == null:
		push_warning("[VesselInteraction] Could not load brewhouse_menu.tscn")
		return
	var menu = menu_script.instantiate()
	# Size comes from THIS brewhouse (the vessel's own site) so a 50 BBL rig brews
	# 50 BBL, and the shared manager is pointed at this brewhouse for the process.
	var _site = _find_brewhouse_site()
	var _sz := int(_site.get("size_bbl")) if _site else 5
	menu.brewhouse_size_bbl = _sz
	# Mill comes from THIS brewhouse (each site owns its mill), so grain scales
	# with the mill actually installed here — not the global loadout.
	if _site and _site.has_method("effective_mill_type"):
		menu.mill_type = _site.effective_mill_type()
	else:
		var loadout = get_node_or_null("/root/BrewhouseLoadout")
		if loadout:
			menu.mill_type = loadout.mill_type
	# Each rig owns its manager (concurrent brews) — bind the menu to THIS one.
	menu.brew_manager = bm
	if bm and not bm.is_brewing:
		bm.size_bbl = _sz
		bm.vessel_count = BrewhouseLayout.count_for_size(_sz)
		bm.active_site = _site         # this rig's manager targets its own vessels
	menu.is_brewing = bm.is_brewing if bm else false
	get_tree().current_scene.add_child(menu)
	print("[VesselInteraction] Opened Brewhouse Menu from mash tun click")

func _get_brewhouse_manager() -> BrewhouseManager:
	# THIS vessel's own brewhouse manager (concurrent brews) — else first manager.
	var site := _find_brewhouse_site()
	if site != null and site.has_method("manager"):
		var m = site.manager()
		if m != null:
			return m as BrewhouseManager
	var nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	if nodes.is_empty():
		return null
	return nodes[0] as BrewhouseManager

func _find_vessel(vessel_key: String) -> Vessel:
	var vessels = get_tree().get_nodes_in_group("vessels")
	for v in vessels:
		if v is Vessel and v.vessel_key == vessel_key:
			return v
	return null

## Public entry: start the right grain-out for this rig's size (hand rake on
## 5 BBL, man-way rake arm up to 15, power rakes above). Used by the Brewhouse
## Menu so the player can grain out from anywhere on the rig, not just the tun.
func start_grain_out() -> void:
	if _vessel == null or _vessel.contents_type != Vessel.ContentsType.SPENT_GRAIN:
		return
	var bm := _get_brewhouse_manager()
	var brewhouse_size: int = bm.size_bbl if bm else 5
	if brewhouse_size <= 5:
		_launch_manual_grain_out_minigame(bm)
	elif brewhouse_size <= 15:
		_launch_grain_out_minigame(bm)
	elif bm != null and not bm.grain_out_auto_active:
		bm.start_auto_grain_out(_vessel.vessel_key)

## Launch the grain-out minigame for removing spent grain from the mash tun.
## Called from the VesselMenu button callback (menu is queue_free'd but still
## in the tree). _any_menu_open() now skips nodes queued for deletion, so
## we can launch directly without call_deferred.
func _launch_grain_out_minigame(bm: BrewhouseManager) -> void:
	print("[VesselInteraction] _launch_grain_out_minigame called")

	# Safety: don't open if a real (non-dying) menu is open
	if _any_menu_open():
		print("[VesselInteraction] BLOCKED — another menu is still open")
		return
	# Don't open a second grain-out panel
	var existing = get_tree().current_scene.find_child("GrainOutMinigame", true, false)
	if existing != null and not existing.is_queued_for_deletion():
		print("[VesselInteraction] BLOCKED — GrainOutMinigame already exists")
		return

	# Determine container type based on what the player has placed.
	var container_key = _detect_grain_container()

	# Read spent grain weight from the vessel itself (stored by BrewhouseManager
	# when lautering finished, so it survives _finish_brew resetting its data).
	# Fallback to 150 lbs (typical 5 BBL brew) if not set.
	var spent_grain_lbs: float = _vessel.spent_grain_lbs if _vessel.spent_grain_lbs > 0.0 else 150.0
	var bbl_size: int = bm.size_bbl if bm else 5
	var days_waiting: int = bm.grain_out_days_waiting if bm else 0

	print("[VesselInteraction] Launching GrainOutMinigame: %.1f lbs, container=%s, bbl=%d, days_waiting=%d" % [
		spent_grain_lbs, container_key, bbl_size, days_waiting])

	var minigame = GrainOutMinigame.new()
	minigame.name = "GrainOutMinigame"
	get_tree().current_scene.add_child(minigame)
	minigame.start(spent_grain_lbs, container_key, bbl_size, days_waiting)

	# When done, clear the mash tun and reset grain-out tracking
	var vessel_ref = _vessel
	var bm_ref = bm
	minigame.grain_out_complete.connect(func(result: Dictionary):
		vessel_ref.clear_contents()
		if bm_ref:
			bm_ref.clear_vessel(vessel_ref.vessel_key)
			bm_ref.on_grain_out_done(result)
			bm_ref.prereq_status_changed.emit()
		# Grain that overflowed the container becomes a big SOLID floor mess at the
		# mash tun — slow to sweep up, and it can foul nearby fermenting beer.
		var spilled: float = float(result.get("grain_spilled_lbs", 0.0))
		if spilled > 1.0:
			var mm = vessel_ref.get_node_or_null("/root/MessManager")
			if mm and mm.has_method("spawn"):
				var sz: float = clampf(spilled / 25.0, 0.6, 2.5)
				mm.spawn(vessel_ref.global_position + Vector2(0, 44),
					Mess.Kind.SOLID, 0.85, sz, "spilled grain", true)
		print("[VesselInteraction] Grain out complete. Stuck: %d, Containers: %d, Spilled: %.1f lbs" % [
			result.get("stuck_count", 0), result.get("containers_used", 0), spilled])
	)

## Launch the MANUAL grain-out minigame — 5 BBL nano rig only.
## Same wiring as the mechanical version, but the 5 BBL has no power rakes, so
## it's a pure hand-rake job (stamina/pacing, no rake arm, nothing to jam).
func _launch_manual_grain_out_minigame(bm: BrewhouseManager) -> void:
	print("[VesselInteraction] _launch_manual_grain_out_minigame called")

	if _any_menu_open():
		print("[VesselInteraction] BLOCKED — another menu is still open")
		return
	var existing_m = get_tree().current_scene.find_child("ManualGrainOutMinigame", true, false)
	if existing_m != null and not existing_m.is_queued_for_deletion():
		print("[VesselInteraction] BLOCKED — ManualGrainOutMinigame already exists")
		return

	var container_key = _detect_grain_container()
	var spent_grain_lbs: float = _vessel.spent_grain_lbs if _vessel.spent_grain_lbs > 0.0 else 150.0
	var bbl_size: int = bm.size_bbl if bm else 5
	var days_waiting: int = bm.grain_out_days_waiting if bm else 0

	print("[VesselInteraction] Launching ManualGrainOutMinigame: %.1f lbs, container=%s, bbl=%d, days_waiting=%d" % [
		spent_grain_lbs, container_key, bbl_size, days_waiting])

	var minigame = ManualGrainOutMinigame.new()
	minigame.name = "ManualGrainOutMinigame"
	get_tree().current_scene.add_child(minigame)
	# picks up where a closed grain-out left off (not a full tun again)
	minigame.start(spent_grain_lbs, container_key, bbl_size, days_waiting, _vessel.spent_grain_removed_lbs)

	var vessel_ref = _vessel
	var bm_ref = bm
	minigame.grain_out_paused.connect(func(removed: float, spilled: float):
		vessel_ref.spent_grain_removed_lbs = removed
		var total: float = maxf(spent_grain_lbs, 1.0)
		vessel_ref.set_fill_percent(clampf((total - removed) / total * 100.0, 0.0, 100.0))
		_spill_mess(vessel_ref, spilled)
		print("[VesselInteraction] Grain out paused: %.1f / %.1f lbs out" % [removed, total])
	)
	minigame.grain_out_complete.connect(func(result: Dictionary):
		vessel_ref.clear_contents()
		if bm_ref:
			bm_ref.clear_vessel(vessel_ref.vessel_key)
			bm_ref.on_grain_out_done(result)
			bm_ref.prereq_status_changed.emit()
		var spilled: float = float(result.get("grain_spilled_lbs", 0.0))
		_spill_mess(vessel_ref, spilled)
		print("[VesselInteraction] Manual grain out complete. Containers: %d, Spilled: %.1f lbs" % [
			result.get("containers_used", 0), spilled])
	)

## Grain that overflowed a full container lands on the floor as a solid mess.
func _spill_mess(vessel_ref: Node2D, spilled: float) -> void:
	if spilled <= 1.0:
		return
	var mm = vessel_ref.get_node_or_null("/root/MessManager")
	if mm and mm.has_method("spawn"):
		var sz: float = clampf(spilled / 25.0, 0.6, 2.5)
		mm.spawn(vessel_ref.global_position + Vector2(0, 44),
			Mess.Kind.SOLID, 0.85, sz, "spilled grain", true)

## Detect what spent-grain container the player has available near the brewhouse.
## Checks for placed floor items in order of preference (largest first).
func _detect_grain_container() -> String:
	# Check InventoryManager or placed floor items for containers.
	# For now, check if the inventory autoload tracks placed items.
	var inv = get_tree().root.get_node_or_null("InventoryManager")
	if inv:
		# Check for hopper first (best), then tote, then drums
		if inv.get("hopper_self_dump") != null and inv.get("hopper_self_dump") > 0:
			return "hopper_self_dump"
		if inv.get("tote_275gal") != null and inv.get("tote_275gal") > 0:
			return "tote_275gal"
	# Default: 55 gallon drums (starter equipment)
	return "drum_55gal"

## Launch the whirlpool minigame for spinning wort and forming the trub cone.
func _launch_whirlpool_minigame(bm: BrewhouseManager, vessel: Vessel) -> void:
	if _any_menu_open():
		return

	var existing = get_tree().current_scene.find_child("WhirlpoolMinigame", true, false)
	if existing != null and not existing.is_queued_for_deletion():
		return

	var recipe = bm.active_recipe
	var wort_srm: float = FermentorTank.recipe_srm(recipe)   # (12-11) real colour — a porter is dark
	var config: Dictionary = {
		"wort_srm": wort_srm,
		"recipe_name": recipe.get("name", "Unknown"),
		"bbl": recipe.get("bbl", float(bm.size_bbl)),
	}

	var minigame = WhirlpoolMinigame.new()
	minigame.name = "WhirlpoolMinigame"
	minigame._bm = bm                  # bind to THIS rig's manager (concurrent brews)
	get_tree().root.add_child(minigame)
	minigame.start(config)

	var bm_ref = bm
	var vessel_ref = vessel
	minigame.whirlpool_complete.connect(func(result: Dictionary):
		# Update vessel contents and advance to KNOCKOUT step
		vessel_ref.set_contents(vessel_ref.contents, Vessel.ContentsType.WHIRLPOOL_WORT)
		bm_ref.complete_step()

		if result.get("rest_in_background", false):
			# Rest is running in background via BrewhouseManager —
			# final whirlpool data will be set when KO starts (finalize_whirlpool_rest)
			print("[VesselInteraction] Whirlpool spin done, rest running in background (%.0f min target)" % result.get("rest_minutes", 25.0))
		else:
			# Legacy path — rest already completed in minigame
			bm_ref.active_recipe["whirlpool_cone_quality"] = result.get("cone_quality", 0.5)
			bm_ref.active_recipe["whirlpool_yield_percent"] = result.get("yield_percent", 0.95)
			bm_ref.active_recipe["whirlpool_total_minutes"] = result.get("total_whirlpool_minutes", 40.0)
			bm_ref.active_recipe["whirlpool_start_hour"] = result.get("whirlpool_start_hour", 0)
			bm_ref.active_recipe["whirlpool_wort_srm"] = result.get("wort_srm", 8.0)
			print("[VesselInteraction] Whirlpool complete! Cone: %.0f%%, Yield: %.1f%%, Time: %.0f min" % [
				result.get("cone_quality", 0.0) * 100.0,
				result.get("yield_percent", 0.95) * 100.0,
				result.get("total_whirlpool_minutes", 0.0)])
	)

	minigame.whirlpool_cancelled.connect(func():
		print("[VesselInteraction] Whirlpool cancelled")
	)


## Sour route: hot KO from the brewery to the coolship in the Sour Warehouse.
## The player stays in the brewery and runs the kettle pump; the minigame shows
## the wort crossing the yard and filling the steaming pan in the other building.
func _launch_coolship_fill(bm: BrewhouseManager, vessel: Vessel) -> void:
	var existing = get_tree().root.get_node_or_null("CoolshipFillMinigame")
	if existing != null and not existing.is_queued_for_deletion():
		return
	var recipe: Dictionary = bm.active_recipe
	var wm = get_node_or_null("/root/WeatherManager")
	var air_f: float = float(wm.current_air_temp_f()) if wm and wm.has_method("current_air_temp_f") else 55.0
	var config := {
		"recipe_name": recipe.get("name", "Sour wort"),
		"wort_srm": FermentorTank.recipe_srm(recipe),
		"bbl": recipe.get("bbl", float(bm.size_bbl)),
		"air_temp_f": air_f,
	}
	var mg := CoolshipFillMinigame.new()
	mg.name = "CoolshipFillMinigame"
	get_tree().root.add_child(mg)
	mg.start(config)
	var bm_ref := bm
	var vessel_ref := vessel
	mg.fill_complete.connect(func(result: Dictionary):
		var pan_f: float = float(result.get("pan_temp_f", KnockoutMinigame.WORT_IN_TEMP_F))
		bm_ref.active_recipe["knockout_temp_f"] = pan_f
		bm_ref.active_recipe["coolship_fill_temp_f"] = pan_f
		bm_ref.active_recipe["ko_hot_to_coolship"] = true
		bm_ref.active_recipe["ko_yeast_pitched"] = false
		var lost: float = float(result.get("lost_gal", 0.0))
		bm_ref.active_recipe["ko_lost_gal"] = lost   # _finish_brew takes it off the batch
		if lost > 0.05 and GameManager:
			GameManager.show_toast("%.1f gal of hot wort splashed over the coolship rim." % lost, 4.0)
		vessel_ref.clear_contents()
		bm_ref.clear_vessel("boil_kettle")
		bm_ref.complete_step()   # → _finish_brew() routes the hot batch to SourTransfer
		print("[VesselInteraction] Sour route — coolship filled at %.0f °F, lost %.1f gal." % [pan_f, lost])
	)
	mg.fill_cancelled.connect(func():
		print("[VesselInteraction] Coolship fill cancelled — still at knockout.")
	)


## Launch the knockout minigame for cooling wort through the heat exchanger.
func _launch_knockout_minigame(bm: BrewhouseManager, vessel: Vessel) -> void:
	print("[VesselInteraction] _launch_knockout_minigame called")

	if PanelKnockout.started(bm):
		get_node("/root/GameManager").show_toast("A control panel has started this knockout. Finish it there.", 4.0)
		return

	# Finalize the whirlpool rest timer — stops the background clock
	if bm.whirlpool_rest_active:
		var wp_result = bm.finalize_whirlpool_rest()
		print("[VesselInteraction] Whirlpool rest finalized at KO start: cone %.0f%%, rested_enough=%s" % [
			wp_result.get("cone_quality", 0.0) * 100.0, str(wp_result.get("rested_enough", false))])
	# Stop the HUD whirlpool flash
	var hud = get_tree().current_scene.find_child("BrewDayHud", true, false)
	if hud and hud.has_method("stop_whirlpool_flash"):
		hud.stop_whirlpool_flash()

	# Safety: don't open if a real (non-dying) menu is open
	if _any_menu_open():
		print("[VesselInteraction] BLOCKED — another menu is still open")
		return

	# Already knocking out in the brewery → just bring up the HX close-up.
	var running = get_tree().root.get_node_or_null("KnockoutMinigame")
	if running != null and not running.is_queued_for_deletion():
		if running.has_method("toggle_closeup") and not running.is_closeup_open():
			running.toggle_closeup()
		return

	# Don't open a second knockout minigame
	var existing = get_tree().current_scene.find_child("KnockoutMinigame", true, false)
	if existing != null and not existing.is_queued_for_deletion():
		print("[VesselInteraction] BLOCKED — KnockoutMinigame already exists")
		return

	# ── Sour route: NO chilling here ─────────────────────────────────────────
	# If the boil kettle is hosed to the Outside Transfer Panel, this knockout is
	# bound for the Sour Warehouse coolship. Traditional sour wort is run off HOT
	# and cooled overnight in the open coolship — the player never chills it. No
	# heat exchanger: the player runs the kettle pump from the brewery and watches
	# the hot wort cross the yard and fill the coolship in the Sour Warehouse
	# (CoolshipFillMinigame, 12-14).
	if bm.has_method("_is_transfer_panel_connected") and bm._is_transfer_panel_connected():
		_launch_coolship_fill(bm, vessel)
		return

	# Get recipe data for the knockout config
	var recipe = bm.active_recipe
	var yeast_name: String = recipe.get("yeast_name", "Pacific Hoppy")
	var style_name: String = recipe.get("style", "")
	var recipe_name: String = recipe.get("name", "")
	var wort_srm: float = FermentorTank.recipe_srm(recipe)   # (12-11) real colour — a porter is dark
	var boil_bbl: float = recipe.get("bbl", float(bm.size_bbl))
	var yeast_source_type: String = recipe.get("yeast_source_type", "packet")

	print("[VesselInteraction] Launching KnockoutMinigame: yeast=%s, style=%s" % [
		yeast_name, style_name])

	# Analyze the full KO pathway from the boil kettle (BFS graph walk)
	var pathway_info: Dictionary = _analyze_ko_pathway(vessel)

	# Find yeast keg if pitching from keg
	var yeast_keg: YeastKeg = null
	if yeast_source_type == "keg":
		yeast_keg = _find_connected_yeast_keg(bm)

	# Determine if we have a proper pathway with parts
	var has_pathway: bool = pathway_info["all_parts"].size() > 0

	var config := {
		"yeast_name": yeast_name,
		"style_name": style_name,
		"recipe_name": recipe_name,
		"boil_volume_bbl": boil_bbl,
		"wort_srm": wort_srm,
		"hose_path_points": pathway_info["hose_path_points"],
		"has_t_drain": pathway_info["has_drain"],
		"yeast_source_type": yeast_source_type,
		"yeast_keg": yeast_keg,
		"packet_pitched": (yeast_source_type == "packet"),
		# Pathway data for VisualValveManager
		"pathway_mode": has_pathway,
		"pathway_parts": pathway_info["all_parts"],
		"pathway_valve_parts": pathway_info["valve_parts"],
		"vessel_valve_node": pathway_info["vessel_valve"],
		"drain_part": pathway_info["drain_part"],
		"has_sight_glass": pathway_info["has_sight_glass"],
		# Diacetyl-Gone (ALDC): recipe flag + batch size for the 5 oz/bbl dose
		"calls_for_aldc": recipe.get("use_aldc", false),
		"batch_bbl": boil_bbl,
		# In-world KO: find the fermentor(s) from the hose + parts on the FVs
		"bk_vessel": vessel,
	}

	var minigame = KnockoutMinigame.new()
	minigame.name = "KnockoutMinigame"
	minigame.world_mode = true   # KO runs live in the brewery — no pause, no full-screen panel
	get_tree().root.add_child(minigame)
	minigame.start(config)

	# When done, clear the boil kettle and finish the brew
	var bm_ref = bm
	var vessel_ref = vessel
	minigame.knockout_complete.connect(func(result: Dictionary): knockout_done(bm_ref, vessel_ref, pathway_info, result))

	minigame.knockout_cancelled.connect(func():
		print("[VesselInteraction] Knockout cancelled by player")
	)

## The wort is out of the kettle, by hand (KnockoutMinigame) or by a control panel
## (PanelKnockout, "by_panel" in the result): book how it went and finish the brew.
func knockout_done(bm_ref: BrewhouseManager, vessel_ref: Vessel, pathway_info: Dictionary, result: Dictionary) -> void:
	var yeast_name: String = bm_ref.active_recipe.get("yeast_name", "Pacific Hoppy")
	var by_panel: bool = result.get("by_panel", false)
	var actual_ko_temp: float = result.get("actual_ko_temp", 68.0)
	var dilution_ratio: float = result.get("dilution_ratio", 1.0)

	# Store KO data in the recipe for quality scoring
	bm_ref.active_recipe["knockout_temp_f"] = actual_ko_temp
	bm_ref.active_recipe["ko_dilution_ratio"] = dilution_ratio
	bm_ref.active_recipe["ko_water_to_fv_gal"] = result.get("water_to_fv_gal", 0.0)
	bm_ref.active_recipe["ko_yeast_pitched"] = result.get("yeast_pitched", true)
	bm_ref.active_recipe["ko_pitch_temp"] = result.get("pitch_temp_actual", actual_ko_temp)

	# In-world KO: the beer goes into the tank the open path actually filled,
	# and wort sent to the drain / a second FV is lost.
	var ko_fv = result.get("target_fv", null)
	if ko_fv != null and is_instance_valid(ko_fv):
		bm_ref.ko_target_override = ko_fv
	var lost_gal: float = float(result.get("lost_gal", 0.0))
	bm_ref.active_recipe["ko_lost_gal"] = lost_gal
	lost_gal -= float(result.get("fed_gal", 0.0))      # out of the batch, but into a yeast prop tank
	if lost_gal > 0.05:
		var gm_lost = get_node_or_null("/root/GameManager")
		if gm_lost and gm_lost.has_method("show_toast"):
			gm_lost.show_toast("Lost %.1f gal of wort — it went down the drain or into a second fermentor." % lost_gal, 4.5)

	# ── Diacetyl-Gone (ALDC): carry the dose into fermentation + brew log ──
	bm_ref.active_recipe["aldc_dosed"] = result.get("aldc_dosed", false)
	bm_ref.active_recipe["aldc_accuracy"] = result.get("aldc_accuracy", 0.0)
	bm_ref.active_recipe["aldc_oz"] = result.get("aldc_oz", 0.0)

	# Store the target for quality scoring
	var yeast = YeastDatabase.get_yeast_by_display(yeast_name)
	if yeast:
		bm_ref.active_recipe["target_ko_temp_f"] = yeast.pitch_temp_f
	else:
		bm_ref.active_recipe["target_ko_temp_f"] = actual_ko_temp

	# ── DMS Calculation ──
	# Total time = whirlpool (spin+rest) + waiting time + KO (~60 min)
	var wp_minutes: float = bm_ref.active_recipe.get("whirlpool_total_minutes", 40.0)
	var wp_start_hour: int = bm_ref.active_recipe.get("whirlpool_start_hour", 0)
	var tm_dms = bm_ref.get_node_or_null("/root/TimeManager")
	var wait_minutes: float = 0.0
	if tm_dms and wp_start_hour > 0:
		var current_hour: int = tm_dms.total_day_count() * 24 + tm_dms.hour
		var elapsed_hours: float = float(current_hour - wp_start_hour)
		# Total real elapsed = elapsed_hours * 60. Subtract whirlpool time already counted.
		wait_minutes = maxf(elapsed_hours * 60.0 - wp_minutes, 0.0)
	var ko_minutes: float = 60.0  # standard KO duration
	var total_dms_minutes: float = wp_minutes + wait_minutes + ko_minutes
	var wort_srm_dms: float = bm_ref.active_recipe.get("whirlpool_wort_srm", 8.0)
	var dms_level: float = WhirlpoolMinigame.calculate_dms(total_dms_minutes, wort_srm_dms)
	bm_ref.active_recipe["dms_level"] = dms_level
	bm_ref.active_recipe["total_whirlpool_ko_minutes"] = total_dms_minutes
	if dms_level > 0.0:
		print("[VesselInteraction] DMS risk! Total time: %.0f min, SRM: %.1f → DMS level: %.3f" % [
			total_dms_minutes, wort_srm_dms, dms_level])

	# Apply water dilution to gravity and IBU
	if dilution_ratio < 1.0:
		var og = bm_ref.active_recipe.get("og", 1.050)
		if og is float and og > 1.0:
			bm_ref.active_recipe["og"] = 1.0 + (og - 1.0) * dilution_ratio
		var ibu = bm_ref.active_recipe.get("ibu", 0.0)
		if ibu is float:
			bm_ref.active_recipe["ibu"] = ibu * dilution_ratio

	# Finish the brew — deferred behind the wort-reserve prompt so any wort
	# the player sets aside is subtracted from this batch's volume first.
	var _finish_ko := func():
		# ── Dead-leg loss: wort lost filling header pipe that doesn't lead to
		# the destination FV. Closing the header valve past the target avoids it.
		# The tank the open path ACTUALLY filled (in-world KO) — on a header
		# with several tanks the first reachable one can be the wrong tank.
		var _target_fv = bm_ref.ko_target_override
		if _target_fv == null or not is_instance_valid(_target_fv):
			_target_fv = bm_ref.get_hose_connected_fermentor()
		var _dead_leg_gal: float = PipeNetworkSolver.transfer_dead_leg_gal(
			pathway_info["all_parts"], pathway_info["source_parts"], _target_fv)
		bm_ref.active_recipe["ko_dead_leg_gal"] = _dead_leg_gal
		bm_ref.active_recipe["dirty_pipe"] = HardPipe.beer_through(pathway_info["source_parts"],
			PipeMeters.fluid("wort", float(bm_ref.active_recipe.get("knockout_temp_f", 68.0))), 0.0 if by_panel else float(bm_ref.active_recipe.get("bbl", 0.0)) * 31.0)   # a panel's went past the meters already
		if _dead_leg_gal > 0.05:
			print("[VesselInteraction] Dead-leg loss: %.2f gal" % _dead_leg_gal)
			var gm_dl = get_node_or_null("/root/GameManager")
			if gm_dl and gm_dl.has_method("show_toast"):
				gm_dl.show_toast("Lost %.1f gal to the header dead-leg — close the header valve past your tank next time to save it." % _dead_leg_gal, 4.5)

		vessel_ref.clear_contents()
		bm_ref.clear_vessel("boil_kettle")
		bm_ref.complete_step()  # triggers _finish_brew()
		# Some wort/water hits the floor during the transfer — a watery, very
		# infectable mess UNDER the fermentor that just received the wort.
		var mm_ko = vessel_ref.get_node_or_null("/root/MessManager")
		if mm_ko and mm_ko.has_method("spawn"):
			var water_gal: float = float(result.get("water_to_fv_gal", 0.0))
			var ko_sz: float = clampf(0.8 + water_gal * 0.05, 0.7, 1.8)
			var ko_node: Node2D = vessel_ref
			if bm_ref.get("last_knockout_fermentor") != null and is_instance_valid(bm_ref.last_knockout_fermentor):
				ko_node = bm_ref.last_knockout_fermentor
			mm_ko.spawn(ko_node.global_position + Vector2(randf_range(-22, 22), 44),
				Mess.Kind.LIQUID, 0.1, ko_sz, "wort/water spill", true)
		print("[VesselInteraction] Knockout complete! Actual KO temp: %.1f°F  Overall: %.0f%%  Dilution: %.2f" % [
			actual_ko_temp, result.get("overall", 0.0) * 100.0, dilution_ratio])
	var _avail_gal: float = float(bm_ref.active_recipe.get("bbl", float(bm_ref.size_bbl))) * 31.0
	if by_panel:
		_finish_ko.call()                  # nobody is standing there to ask
	else:
		_show_wort_reserve_prompt(bm_ref, _avail_gal, _finish_ko)

## After knockout, offer to divert some wort into the yeast lab's reserve. Calls
## `on_done` once the player answers (Reserve or Skip), storing their choice in
## bm_ref.active_recipe["wort_reserved_gal"] for _finish_brew to subtract. If the
## yeast lab isn't present or there's no room, finishes immediately.
func _show_wort_reserve_prompt(bm_ref, avail_gal: float, on_done: Callable) -> void:
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null or avail_gal < 6.0:
		on_done.call()
		return
	var cap: float = maxf(0.0, minf(avail_gal * 0.4, avail_gal - 3.0))
	if cap < 1.0:
		on_done.call()
		return

	var overlay := CanvasLayer.new()
	overlay.name = "WortReservePrompt"
	overlay.layer = 130
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.06, 0.9)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.custom_minimum_size = Vector2(430, 0)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "RESERVE WORT FOR YEAST?"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.6, 0.85, 0.85))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var info := Label.new()
	info.text = "Set aside clean wort to grow yeast in the lab — it comes out of this\nbatch's volume. Propagation tanks need it; flask work doesn't."
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.75, 0.78, 0.78))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(info)

	var have := Label.new()
	have.text = "In reserve now: %d gal   ·   room to add up to %d gal" % [int(yp.wort_reserve_gal), int(cap)]
	have.add_theme_font_size_override("font_size", 11)
	have.add_theme_color_override("font_color", Color(0.6, 0.62, 0.6))
	have.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(have)

	# Amount: −5 −1 [ 12 gal ] +1 +5 — plain buttons, so a controller can do it
	# (D-pad to pick, A to press). The old SpinBox needed a mouse / keyboard.
	var amount := {"gal": 0.0}
	var amt_row := HBoxContainer.new()
	amt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	amt_row.add_theme_constant_override("separation", 8)
	vb.add_child(amt_row)
	var amt_label := Label.new()
	amt_label.custom_minimum_size = Vector2(110, 0)
	amt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	amt_label.add_theme_font_size_override("font_size", 22)
	var refresh := func():
		amt_label.text = "%d gal" % int(amount["gal"])
	var step_btns: Array = []
	for d in [-5, -1, 0, 1, 5]:
		if d == 0:
			amt_row.add_child(amt_label)
			continue
		var b := Button.new()
		b.text = ("%+d" % d)
		b.custom_minimum_size = Vector2(52, 40)
		var dd: int = d
		b.pressed.connect(func():
			amount["gal"] = clampf(float(amount["gal"]) + dd, 0.0, floorf(cap))
			refresh.call())
		amt_row.add_child(b)
		step_btns.append(b)
	refresh.call()

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)

	var skip := Button.new()
	skip.text = "Skip"
	skip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skip.custom_minimum_size = Vector2(0, 40)
	row.add_child(skip)

	var confirm := Button.new()
	confirm.text = "Reserve"
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.custom_minimum_size = Vector2(0, 40)
	row.add_child(confirm)

	var finish := func(gal: float):
		bm_ref.active_recipe["wort_reserved_gal"] = gal
		overlay.queue_free()
		on_done.call()

	skip.pressed.connect(func(): finish.call(0.0))
	confirm.pressed.connect(func(): finish.call(float(amount["gal"])))

	get_tree().root.add_child(overlay)
	# Controller: start on "+1" so A adds right away; D-pad moves between the
	# step buttons and down to Skip / Reserve.
	for b in step_btns:
		b.focus_neighbor_bottom = b.get_path_to(confirm)
	skip.focus_neighbor_top = skip.get_path_to(step_btns[2])
	confirm.focus_neighbor_top = confirm.get_path_to(step_btns[2])
	(step_btns[2] as Button).grab_focus.call_deferred()

## Analyze the full KO pathway from the boil kettle.
## Returns a Dictionary with all parts, valve parts, drain info, sight glass,
## hose path points, and vessel valve — same pattern as fermentor_interaction's
## _analyze_harvest_pathway() so the KO minigame can use VisualValveManager.
func _analyze_ko_pathway(bk_vessel: Vessel) -> Dictionary:
	var result: Dictionary = {
		"has_drain": false,
		"has_sight_glass": false,
		"all_parts": [],
		"valve_parts": [],
		"drain_part": null,
		"fermentor_part": null,   # The FV end (for does_flow_reach)
		"vessel_valve": null,     # TankValve (OutputValve) on the BK
		"source_parts": [],       # parts directly fed by the kettle (dead-leg source seeds)
		"hose_path_points": PackedVector2Array(),
		"hose_length_ft": 0.0,
	}

	if bk_vessel == null:
		return result

	# Get the vessel's output valve
	var vessel_valve = bk_vessel.get_node_or_null("OutputValve")
	if vessel_valve is TankValve:
		result["vessel_valve"] = vessel_valve

	# ── Find starting parts connected to the boil kettle ──
	var starting_parts: Array = []

	# Method A: HoseSystem ports
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(bk_vessel)
		for port_info in tank_ports:
			if not port_info.is_occupied:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if other_owner is ConnectablePart and other_owner not in starting_parts:
					starting_parts.append(other_owner)

	# Method B: Ground hoses — also grab path_points for hose length
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose) or not (hose is HoseGround):
			continue
		var src = hose.get("source_owner")
		var tgt = hose.get("target_owner")
		var connects_bk: bool = (src == bk_vessel or tgt == bk_vessel)
		if not connects_bk:
			# Fallback: check vessel_key
			if src is Vessel and (src as Vessel).vessel_key == "boil_kettle":
				connects_bk = true
			elif tgt is Vessel and (tgt as Vessel).vessel_key == "boil_kettle":
				connects_bk = true
		if connects_bk:
			# Grab hose path points (longest hose wins if multiple)
			var hp: PackedVector2Array = hose.path_points if hose.path_points.size() > 0 else PackedVector2Array()
			if hp.size() > result["hose_path_points"].size():
				result["hose_path_points"] = hp
			# Find the non-BK end as a starting part
			var other_end = tgt if src == bk_vessel else src
			if other_end is ConnectablePart and other_end not in starting_parts:
				starting_parts.append(other_end)

	# Method C: Scan connectable_parts for port references to the BK
	var all_scene_parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in all_scene_parts:
		if not is_instance_valid(part) or not (part is ConnectablePart):
			continue
		if part in starting_parts:
			continue
		for port_data in part.ports:
			var connected = port_data.get("connected_to_part")
			if connected == bk_vessel:
				starting_parts.append(part)
				break
			var port_owner = port_data.get("owner_node")
			if port_owner == bk_vessel:
				starting_parts.append(part)
				break
		if not (part in starting_parts):
			if part.has_meta("attached_to") and part.get_meta("attached_to") == bk_vessel:
				starting_parts.append(part)
			elif part.get_parent() == bk_vessel:
				starting_parts.append(part)

	# Method D: Proximity fallback — find parts near the BK's output valve
	if starting_parts.is_empty():
		print("[VesselInteraction] _analyze_ko_pathway: Methods A-C found nothing, trying proximity (Method D)")
		var valve_positions: Array = []
		for child in bk_vessel.get_children():
			if child is TankValve:
				valve_positions.append((child as Node2D).global_position)
		valve_positions.append(bk_vessel.global_position + Vector2(0, 44))

		var proximity_dist: float = 60.0
		for part in all_scene_parts:
			if not is_instance_valid(part) or not (part is ConnectablePart):
				continue
			if part in starting_parts:
				continue
			var part_pos: Vector2 = (part as Node2D).global_position
			for vpos in valve_positions:
				if part_pos.distance_to(vpos) < proximity_dist:
					starting_parts.append(part)
					part.set_meta("attached_to", bk_vessel)
					print("[VesselInteraction] Method D: found %s (key=%s) near valve" % [part.name, part.part_key])
					break

	if starting_parts.is_empty():
		print("[VesselInteraction] _analyze_ko_pathway: no starting parts found for boil kettle")
		return result
	result["source_parts"] = starting_parts.duplicate()

	# ── BFS through connected parts ──
	var visited: Dictionary = {}
	var queue: Array = []
	for sp in starting_parts:
		queue.append(sp)
		visited[sp.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()
		result["all_parts"].append(current)
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue
			if visited.has(connected.get_instance_id()):
				continue
			visited[connected.get_instance_id()] = true
			queue.append(connected)

	# ── Classify parts ──
	for part in result["all_parts"]:
		if not is_instance_valid(part) or not (part is ConnectablePart):
			continue
		var pdef = PartsDatabase.get_part_by_key(part.part_key)
		if pdef == null:
			continue

		# Valves and toggleable parts
		if pdef.can_open_close or pdef.is_drain:
			result["valve_parts"].append(part)

		# Drains
		if pdef.is_drain:
			result["has_drain"] = true
			result["drain_part"] = part

		# Sight glasses
		if pdef.part_type == PartsDatabase.PartType.SIGHT_GLASS:
			result["has_sight_glass"] = true

	# ── Calculate hose length from path points ──
	var hose_pts: PackedVector2Array = result["hose_path_points"]
	if hose_pts.size() >= 2:
		var total_px: float = 0.0
		for i in range(hose_pts.size() - 1):
			total_px += hose_pts[i].distance_to(hose_pts[i + 1])
		result["hose_length_ft"] = total_px / 12.0  # PIXELS_PER_FOOT = 12

	print("[VesselInteraction] KO pathway: drain=%s, sight_glass=%s, %d parts, %d valves, hose=%.1fft" % [
		result["has_drain"], result["has_sight_glass"],
		result["all_parts"].size(), result["valve_parts"].size(), result["hose_length_ft"]])
	return result

# ─── Hose Helpers ─────────────────────────────────────────────────────────

func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

func _vessel_has_hose_attached() -> bool:
	if _vessel == null or not _vessel.has_output_valve:
		return false
	var valve = _vessel.get_node_or_null("OutputValve")
	if valve is TankValve:
		return valve.port_connected
	return false

func _connect_hose_drag_to_vessel(hose_drag: HoseDrag) -> void:
	if _vessel == null or not _vessel.has_output_valve:
		return
	var valve = _vessel.get_node_or_null("OutputValve")
	if valve is TankValve:
		hose_drag.complete_drag(valve, _vessel)
		print("[VesselInteraction] Hose attached to '%s' outlet" % _vessel.vessel_key)

func _on_attach_hose_to_outlet() -> void:
	# Start a new hose drag from this vessel's outlet valve
	if _vessel == null or not _vessel.has_output_valve:
		return
	var valve = _vessel.get_node_or_null("OutputValve")
	if valve == null:
		return
	var hose := HoseDrag.new()
	hose.source_valve = valve
	hose.source_owner = _vessel
	get_tree().current_scene.add_child(hose)
	hose.start_drag(valve, _vessel)
	print("[VesselInteraction] Started hose drag from '%s' outlet" % _vessel.vessel_key)

func _detach_hose_from_vessel() -> void:
	if _vessel == null or not _vessel.has_output_valve:
		return
	var valve = _vessel.get_node_or_null("OutputValve")
	if valve is TankValve:
		valve.detach_hose()

	# Find and remove the HoseGround node(s) connected to this vessel.
	# Without this, the hose visual stays on the main screen even though
	# the valve thinks it's disconnected.
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose) or not (hose is HoseGround):
			continue
		if hose.source_owner == _vessel or hose.target_owner == _vessel:
			hose.disconnect_hose()
			print("[VesselInteraction] Removed ground hose connected to '%s'" % _vessel.vessel_key)
			break  # typically only one hose per vessel outlet

	print("[VesselInteraction] Hose detached from '%s'" % _vessel.vessel_key)

# ─── Lauter Flow Panel ───────────────────────────────────────────────────

func _open_lauter_flow_panel(bm: BrewhouseManager) -> void:
	# Don't open a second panel if one is already showing
	var existing = get_tree().current_scene.find_child("LauterFlowPanel", true, false)
	if existing != null:
		return

	var lauter = bm.get_active_lauter()
	if lauter == null:
		print("[VesselInteraction] No active lauter to show panel for")
		return

	var panel_script = load("res://scripts/brewing/lauter_flow_panel.gd")
	var panel = CanvasLayer.new()
	panel.set_script(panel_script)
	get_tree().current_scene.add_child(panel)
	panel.bind_to_lauter(lauter)

# ─── Parts Menu ───────────────────────────────────────────────────────────

func _open_parts_menu() -> void:
	if _vessel == null or not _vessel.has_output_valve:
		return
	var valve = _vessel.get_node_or_null("OutputValve")
	if valve == null:
		return

	var builder = PartsConnectionMenu.new()
	builder.name = "PartsConnectionMenu"
	builder.source_vessel = _vessel
	builder.source_vessel_label = _vessel.vessel_key.capitalize()
	get_tree().current_scene.add_child(builder)
	print("[VesselInteraction] Opened parts menu for '%s'" % _vessel.vessel_key)

# ─── Yeast Keg Lookup ────────────────────────────────────────────────────

func _find_connected_yeast_keg(bm: BrewhouseManager) -> YeastKeg:
	# Look for a YeastKeg that has a hose connected leading to a fermentor
	var kegs = get_tree().get_nodes_in_group("yeast_kegs")
	for keg in kegs:
		if keg is YeastKeg and keg.state == YeastKeg.KegState.FULL:
			return keg
	return null
