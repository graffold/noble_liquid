# grain_scale_interaction.gd
# Attach to an Area2D placed over the Grain Scale on the brewery floor.
# When the player clicks or presses E, they can pick a recipe and start
# the Weigh Grain mini-game directly from the scale.
extends Area2D

var _player_inside: bool = false

const _OVERLAY_NAMES: Array = [
	"MaltStagingPanel", "HopStagingPanel",
	"ScaleRecipePicker", "HopScaleRecipePicker",
	"WeighGrainMinigame", "WeighHopsMinigame",
]

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Grain Scale")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_panel_open():
			return
		_open_weigh()

# E-key handled by VesselInteractionManager

## Called by VesselInteractionManager when this wins the E-key contest.
func interact_from_manager() -> void:
	if _any_panel_open():
		return
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Grain Scale", Callable(self, "_open_weigh"))
	else:
		_open_weigh()

func _any_panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	for n in _OVERLAY_NAMES:
		if get_tree().current_scene.find_child(n, true, false) != null:
			return true
	return false

func _open_weigh() -> void:
	if _any_panel_open():
		return

	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		_show_toast("No recipes saved yet — create one at the brewhouse first!")
		return

	_show_recipe_picker(lib.recipes)

func _show_recipe_picker(recipes: Array) -> void:
	var overlay := CanvasLayer.new()
	overlay.name = "ScaleRecipePicker"
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var picker := PanelContainer.new()
	picker.custom_minimum_size = Vector2(480, 380)
	picker.anchor_left   = 0.5
	picker.anchor_top    = 0.5
	picker.anchor_right  = 0.5
	picker.anchor_bottom = 0.5
	picker.offset_left   = -240
	picker.offset_top    = -190
	picker.offset_right  = 240
	picker.offset_bottom = 190
	overlay.add_child(picker)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	picker.add_child(vbox)

	var title := Label.new()
	title.text = "GRAIN SCALE — Pick a Recipe"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for r in recipes:
		list.add_item("%s — %s | %.1f lbs grain" % [
			r.get("name", "Unnamed"),
			r.get("style", "?"),
			float(r.get("grain_total_lbs", 0.0)),
		])
	vbox.add_child(list)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var go_btn := Button.new()
	go_btn.text = "Start Weighing"
	go_btn.custom_minimum_size = Vector2(160, 44)
	btn_row.add_child(go_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	cancel_btn.pressed.connect(func(): overlay.queue_free())
	var launch := func():
		var sel = list.get_selected_items()
		if sel.is_empty(): return
		var recipe_data = recipes[sel[0]]
		overlay.queue_free()
		_launch_with_recipe(recipe_data)
	go_btn.pressed.connect(launch)
	list.item_activated.connect(func(_i: int): launch.call())   # A / double-click on a recipe

	_make_pad_menu(overlay, picker, list, go_btn)
	get_tree().current_scene.add_child(overlay)
	# Pad: with nothing selected, Start Weighing silently did nothing — preselect
	# the first recipe and land focus on Start Weighing.
	if list.item_count > 0:
		list.select(0)
	go_btn.call_deferred("grab_focus")

## Controller-only: as a MenuStack menu the D-pad / stick drive the picker (not the
## brewery camera / player) and B = Cancel; down off the list's last recipe reaches
## the buttons (the ItemList keeps the D-pad otherwise); the panel grows from its centre
## so the button row stays inside it.
static func _make_pad_menu(overlay: CanvasLayer, picker: Control, list: ItemList, go_btn: Button) -> void:
	picker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	picker.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.ready.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.push())
	overlay.tree_exiting.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.pop())
	list.gui_input.connect(func(e: InputEvent):
		var sel := list.get_selected_items()
		if e.is_action_pressed("ui_down") and (sel.is_empty() or sel[0] >= list.item_count - 1):
			go_btn.grab_focus()
			list.accept_event())
	go_btn.ready.connect(func(): go_btn.focus_neighbor_top = go_btn.get_path_to(list))

func _launch_with_recipe(recipe_data: Dictionary) -> void:
	var grain_bill: Array = _build_grain_bill_from_recipe(recipe_data)
	var fi = get_node_or_null("/root/FloorInventory")
	var has_silo = fi != null and fi.placed("malt_silo") > 0

	var minigame := WeighGrainMinigame.new()
	minigame.name = "WeighGrainMinigame"
	get_tree().current_scene.add_child(minigame)
	minigame.start(grain_bill, has_silo, recipe_data.get("name", ""))

	minigame.all_grain_weighed.connect(func(avg_accuracy: float):
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("set_last_grain_accuracy"):
			gm.set_last_grain_accuracy(avg_accuracy)
	)

static func _build_grain_bill_from_recipe(r: Dictionary) -> Array:
	var entries: Array = []
	var total_lbs: float = float(r.get("grain_total_lbs", 0.0))
	if total_lbs <= 0.0:
		return entries
	var base_name: String = r.get("base_malt", "American 2-Row")
	var base_pct: float = float(r.get("base_malt_pct", 100.0)) / 100.0
	var base_lbs: float = total_lbs * base_pct
	if base_lbs > 0.0:
		var inv_var = _lookup_inventory_var(base_name)
		entries.append({"grain_name": base_name, "weight_lbs": base_lbs, "is_base": true, "inventory_var": inv_var})
	var specialties: Array = r.get("specialty_malts", [])
	for s in specialties:
		var spec_name = s.get("name", "Unknown Specialty")
		var spec_pct = float(s.get("pct", 0.0)) / 100.0
		if spec_pct > 0.0:
			var inv_var = _lookup_inventory_var(spec_name)
			entries.append({"grain_name": spec_name, "weight_lbs": total_lbs * spec_pct, "is_base": false, "inventory_var": inv_var})
	return entries

## Look up the inventory_var from GrainDatabase using the display name.
static func _lookup_inventory_var(display_name: String) -> String:
	var grain = GrainDatabase.get_grain_by_display(display_name)
	if grain != null and grain.inventory_var != "":
		return grain.inventory_var
	return ""

func _show_toast(msg: String) -> void:
	var overlay := CanvasLayer.new()
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var toast := Label.new()
	toast.text = msg
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
	toast.anchor_left = 0.5
	toast.anchor_top  = 0.4
	toast.offset_left = -200
	toast.offset_right = 200
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay.add_child(toast)
	get_tree().current_scene.add_child(overlay)
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(overlay): overlay.queue_free()
