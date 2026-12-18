# hop_scale_interaction.gd
# Attach to an Area2D placed over the Hop Scale inside Cold Storage.
# When the player clicks or presses E, they pick a recipe and start
# the Weigh Hops mini-game.
extends Area2D

var _player_inside: bool = false

const _OVERLAY_NAMES: Array = [
	"MaltStagingPanel", "HopStagingPanel",
	"ScaleRecipePicker", "HopScaleRecipePicker",
	"HopScaleModePicker",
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
			vim.register(self, self, "Hop Scale")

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

func interact_from_manager() -> void:
	if _any_panel_open():
		return
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Hop Scale", Callable(self, "_open_weigh"))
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
		_show_toast("No recipes saved yet — create one first!")
		return

	_show_mode_picker(lib.recipes)

## Show a quick choice overlay: "Weigh Hops for Brew" or "Weigh Dry Hops".
func _show_mode_picker(recipes: Array) -> void:
	var overlay := CanvasLayer.new()
	overlay.name = "HopScaleModePicker"
	overlay.layer = 90
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var cpanel := PanelContainer.new()
	cpanel.custom_minimum_size = Vector2(400, 260)
	cpanel.anchor_left   = 0.5
	cpanel.anchor_top    = 0.5
	cpanel.anchor_right  = 0.5
	cpanel.anchor_bottom = 0.5
	cpanel.offset_left   = -200
	cpanel.offset_top    = -130
	cpanel.offset_right  = 200
	cpanel.offset_bottom = 130
	overlay.add_child(cpanel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	cpanel.add_child(vbox)

	var title := Label.new()
	title.text = "HOP SCALE — What are you weighing?"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var recipes_ref = recipes  # capture for lambdas

	var brew_btn := Button.new()
	brew_btn.text = "Weigh Hops for Brew"
	brew_btn.custom_minimum_size = Vector2(0, 50)
	brew_btn.tooltip_text = "Weigh boil & whirlpool hops (used on brew day)"
	brew_btn.disabled = true  # enabled after 1 frame to prevent click-through
	brew_btn.pressed.connect(func():
		overlay.queue_free()
		call_deferred("_show_recipe_picker", recipes_ref, WeighHopsMinigame.WeighMode.BREW)
	)
	vbox.add_child(brew_btn)

	var dry_btn := Button.new()
	dry_btn.text = "Weigh Dry Hops"
	dry_btn.custom_minimum_size = Vector2(0, 50)
	dry_btn.tooltip_text = "Weigh dry hops (added during fermentation)"
	dry_btn.disabled = true  # enabled after 1 frame to prevent click-through
	dry_btn.pressed.connect(func():
		overlay.queue_free()
		call_deferred("_show_recipe_picker", recipes_ref, WeighHopsMinigame.WeighMode.DRY_HOP)
	)
	vbox.add_child(dry_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 40)
	cancel_btn.disabled = true  # enabled after 1 frame to prevent click-through
	cancel_btn.pressed.connect(func(): overlay.queue_free())
	vbox.add_child(cancel_btn)

	# A MenuStack menu like the recipe picker: without it the brewery kept running,
	# so A on "Weigh Hops for Brew" ALSO fired interact and opened whatever vessel
	# was in reach (e.g. after a mash-in) on top of this picker.
	_make_pad_menu(overlay, cpanel, null, brew_btn)
	get_tree().current_scene.add_child(overlay)
	print("[HopScaleInteraction] Mode picker opened — Brew or Dry Hop?")

	# Enable buttons after 2 frames so the click that opened this panel
	# can't accidentally trigger a button (common Godot UI issue)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(brew_btn):
		brew_btn.disabled = false
	if is_instance_valid(dry_btn):
		dry_btn.disabled = false
	if is_instance_valid(cancel_btn):
		cancel_btn.disabled = false
	if is_instance_valid(brew_btn):
		brew_btn.grab_focus()   # pad lands on the usual choice

func _show_recipe_picker(recipes: Array, mode: int = WeighHopsMinigame.WeighMode.BREW) -> void:
	var overlay := CanvasLayer.new()
	overlay.name = "HopScaleRecipePicker"
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var picker := PanelContainer.new()
	picker.custom_minimum_size = Vector2(500, 400)
	picker.anchor_left   = 0.5
	picker.anchor_top    = 0.5
	picker.anchor_right  = 0.5
	picker.anchor_bottom = 0.5
	picker.offset_left   = -250
	picker.offset_top    = -200
	picker.offset_right  = 250
	picker.offset_bottom = 200
	overlay.add_child(picker)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	picker.add_child(vbox)

	var title := Label.new()
	if mode == WeighHopsMinigame.WeighMode.DRY_HOP:
		title.text = "DRY HOP SCALE — Pick a Recipe"
	else:
		title.text = "HOP SCALE — Pick a Recipe (Brew Day)"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	vbox.add_child(split)

	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(220, 0)
	for r in recipes:
		list.add_item("%s — %s" % [r.get("name", "Unnamed"), r.get("style", "?")])
	split.add_child(list)

	var detail := Label.new()
	detail.text = "(select a recipe)"
	detail.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size = Vector2(220, 0)
	split.add_child(detail)

	list.item_selected.connect(func(index: int):
		if index < 0 or index >= recipes.size():
			return
		var r: Dictionary = recipes[index]
		# Build the hop bill filtered by mode
		var hop_bill: Array
		if mode == WeighHopsMinigame.WeighMode.DRY_HOP:
			hop_bill = WeighHopsMinigame.build_dry_hop_bill(r)
		else:
			hop_bill = WeighHopsMinigame.build_brew_hop_bill(r)
		if hop_bill.is_empty():
			detail.text = "No hops for this mode in this recipe."
			detail.add_theme_color_override("font_color", Color(0.7, 0.5, 0.4))
			return
		var lines: Array = []
		for h in hop_bill:
			lines.append("%s — %.2f oz  (%s)" % [h.get("hop", "?"), h.get("oz", 0.0), h.get("timing", "")])
		detail.text = "\n".join(lines)
		detail.add_theme_color_override("font_color", Color(0.8, 0.9, 0.8))
	)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var go_btn := Button.new()
	go_btn.text = "Start Weighing"
	go_btn.custom_minimum_size = Vector2(180, 44)
	btn_row.add_child(go_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 44)
	btn_row.add_child(cancel_btn)

	cancel_btn.pressed.connect(func(): overlay.queue_free())
	var launch := func():
		var sel = list.get_selected_items()
		if sel.is_empty():
			return
		var recipe_data = recipes[sel[0]]
		overlay.queue_free()
		_launch_hop_weigh_minigame(recipe_data, mode)
	go_btn.pressed.connect(launch)
	list.item_activated.connect(func(_i: int): launch.call())   # A / double-click on a recipe

	_make_pad_menu(overlay, picker, list, go_btn)
	get_tree().current_scene.add_child(overlay)
	# Pad: with nothing selected, Start Weighing silently did nothing — preselect
	# the first recipe (showing its hop bill) and land focus on Start Weighing.
	if list.item_count > 0:
		list.select(0)
		list.item_selected.emit(0)
	go_btn.call_deferred("grab_focus")

## Controller-only: as a MenuStack menu the D-pad / stick drive the picker (not the
## brewery camera / player) and B = Cancel; down off the list's last recipe reaches
## the buttons (the ItemList keeps the D-pad otherwise); the panel grows from its centre
## so the button row stays inside it.
static func _make_pad_menu(overlay: CanvasLayer, picker: Control, list: ItemList, go_btn: Button) -> void:   # list may be null
	picker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	picker.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.ready.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.push())
	overlay.tree_exiting.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.pop())
	if list == null:
		return
	list.gui_input.connect(func(e: InputEvent):
		var sel := list.get_selected_items()
		if e.is_action_pressed("ui_down") and (sel.is_empty() or sel[0] >= list.item_count - 1):
			go_btn.grab_focus()
			list.accept_event())
	go_btn.ready.connect(func(): go_btn.focus_neighbor_top = go_btn.get_path_to(list))


func _launch_hop_weigh_minigame(recipe_data: Dictionary, mode: int = WeighHopsMinigame.WeighMode.BREW) -> void:
	var hop_bill: Array
	if mode == WeighHopsMinigame.WeighMode.DRY_HOP:
		hop_bill = WeighHopsMinigame.build_dry_hop_bill(recipe_data)
	else:
		hop_bill = WeighHopsMinigame.build_brew_hop_bill(recipe_data)

	var minigame := WeighHopsMinigame.new()
	minigame.name = "WeighHopsMinigame"
	get_tree().current_scene.add_child(minigame)
	minigame.start(hop_bill, recipe_data.get("name", ""), mode)

	minigame.all_hops_weighed.connect(func(avg_accuracy: float):
		# Only set GameManager hop accuracy for brew hops (not dry hops)
		if mode == WeighHopsMinigame.WeighMode.BREW:
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("set_last_hop_accuracy"):
				gm.set_last_hop_accuracy(avg_accuracy)
	)

func _show_toast(msg: String) -> void:
	var toast := Label.new()
	toast.text = msg
	toast.add_theme_font_size_override("font_size", 16)
	toast.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.anchor_top = 0.1
	toast.offset_left = -200
	toast.offset_right = 200
	get_tree().current_scene.add_child(toast)
	var tw = create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(toast, "modulate:a", 0.0, 0.5)
	tw.tween_callback(toast.queue_free)