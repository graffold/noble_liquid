# brewery_naming_prompt.gd
# A one-time modal shown at the start of a brand-new game so the player can name
# their brewery (default "Liquid Bliss") and, optionally, give the farm its own
# name. Writes the result to GameManager and frees itself.
#
# Instanced by main_scene.gd when GameManager.is_new_game is true.
extends CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.96)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.custom_minimum_size = Vector2(440, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Name Your Brewery"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "What's your brewery called?  (Next: design your logo)"
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	var brewery_row := HBoxContainer.new()
	brewery_row.add_theme_constant_override("separation", 8)
	vbox.add_child(brewery_row)

	var brewery_edit := LineEdit.new()
	brewery_edit.text = "Liquid Bliss"
	brewery_edit.placeholder_text = "Liquid Bliss"
	brewery_edit.custom_minimum_size = Vector2(0, 40)
	brewery_edit.select_all_on_focus = true
	brewery_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brewery_row.add_child(brewery_edit)

	# controller / on-screen keyboard opener
	var brewery_kb := Button.new()
	brewery_kb.text = "⌨"
	brewery_kb.tooltip_text = "On-screen keyboard (controller)"
	brewery_kb.custom_minimum_size = Vector2(52, 40)
	brewery_kb.focus_mode = Control.FOCUS_ALL
	brewery_kb.pressed.connect(func(): _open_osk(brewery_edit, "Name Your Brewery"))
	brewery_row.add_child(brewery_kb)

	# Optional separate farm name
	var farm_check := CheckBox.new()
	farm_check.text = "Give the farm a different name"
	vbox.add_child(farm_check)

	var farm_row := HBoxContainer.new()
	farm_row.add_theme_constant_override("separation", 8)
	farm_row.visible = false
	vbox.add_child(farm_row)

	var farm_edit := LineEdit.new()
	farm_edit.placeholder_text = "Farm name"
	farm_edit.custom_minimum_size = Vector2(0, 40)
	farm_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	farm_row.add_child(farm_edit)

	var farm_kb := Button.new()
	farm_kb.text = "⌨"
	farm_kb.custom_minimum_size = Vector2(52, 40)
	farm_kb.focus_mode = Control.FOCUS_ALL
	farm_kb.pressed.connect(func(): _open_osk(farm_edit, "Name Your Farm"))
	farm_row.add_child(farm_kb)

	farm_check.toggled.connect(func(on: bool):
		farm_row.visible = on
		if on:
			farm_edit.call_deferred("grab_focus")
	)

	# Brewery / epoxy floor color — the brand color that tints the epoxy brewery
	# floor. Also editable later in the Livery (logo) editor.
	var gm0 = get_node_or_null("/root/GameManager")
	var color_row := HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 10)
	vbox.add_child(color_row)
	var color_lbl := Label.new()
	color_lbl.text = "Epoxy floor color"
	color_lbl.custom_minimum_size = Vector2(150, 0)
	color_row.add_child(color_lbl)
	var color_btn := ColorSwatchButton.new()   # centred dialog with Apply, pad-friendly
	color_btn.dialog_title = "Epoxy Floor Colour"
	color_btn.custom_minimum_size = Vector2(0, 36)
	color_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_btn.color = gm0.brand_color if gm0 else Color(0.20, 0.34, 0.34)
	color_btn.color_changed.connect(func(c: Color):
		var g = get_node_or_null("/root/GameManager")
		if g:
			g.brand_color = c
	)
	color_row.add_child(color_btn)

	var confirm := Button.new()
	confirm.text = "Next: Create Logo →"
	confirm.custom_minimum_size = Vector2(0, 44)
	vbox.add_child(confirm)

	var _finish := func():
		var gm = get_node_or_null("/root/GameManager")
		var name_val := "Liquid Bliss"
		if gm:
			var bn := brewery_edit.text.strip_edges()
			name_val = bn if bn != "" else "Liquid Bliss"
			gm.brewery_name = name_val
			gm.brand_color = color_btn.color
			if farm_check.button_pressed:
				gm.farm_name = farm_edit.text.strip_edges()
			else:
				gm.farm_name = ""
		# Testing shortcut: naming the brewery "Test KO" (optionally "Test KO 50bbl",
		# etc.) skips the logo editor and drops straight into a ready-to-knock-out
		# pale ale for exercising the whirlpool/knockout flow. See TestSetup.
		if not TestSetup.maybe_apply(get_tree(), name_val):
			# Normal flow: hide this prompt but keep the node alive as the chain
			# orchestrator — loading screen → Livery Editor (logo) → Character Creator (brewer) → done.
			# The chain pops MenuStack and frees us at the very end (_end_chain).
			_hide_prompt_ui()
			NLLogoLoading.show_for(self, name_val, _open_logo_editor)
			return
		# Test-KO shortcut (no editor chain): close immediately.
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
		queue_free()

	confirm.pressed.connect(_finish)
	# Enter in either field confirms.
	brewery_edit.text_submitted.connect(func(_t): _finish.call())
	farm_edit.text_submitted.connect(func(_t): _finish.call())

	brewery_edit.call_deferred("grab_focus")

# Opens the reusable on-screen keyboard so a controller can type into `field`.
func _open_osk(field: LineEdit, title: String) -> void:
	var vk = VirtualKeyboard.open(self, field.text, title)
	vk.confirmed.connect(func(t: String):
		field.text = t if t != "" else field.text)


# Opens the Livery Editor in logo mode and stores the result on GameManager.
# On Save or Cancel it chains into the Character Creator (see _open_character_creator).
func _open_logo_editor() -> void:
	var editor_script: Script = load("res://scripts/ui/livery/livery_editor.gd")
	if editor_script == null:
		# No editor available — skip straight to the brewer creator.
		_open_character_creator()
		return
	var editor: CanvasLayer = CanvasLayer.new()
	editor.set_script(editor_script)
	var gm = get_node_or_null("/root/GameManager")
	editor.setup(0, gm.brewery_logo if gm else {})   # 0 = Mode.LOGO
	editor.design_saved.connect(func(d: Dictionary):
		if gm:
			gm.brewery_logo = d
		_open_style_picker()
	)
	# Cancel keeps the existing/default logo but still moves the new game forward.
	editor.canceled.connect(_open_style_picker)
	# Parent to the live scene so it persists after this prompt is hidden.
	var host := get_tree().current_scene
	if host:
		host.add_child(editor)
	else:
		_open_character_creator()

# After the logo: pick the taproom style (bar, stools, tables) — changeable later
# from the computer's Taproom tab. Then on to the Character Creator.
func _open_style_picker() -> void:
	var host := get_tree().current_scene
	if host == null:
		_open_character_creator()
		return
	var p := TaproomStylePicker.open(host, true)
	p.closed.connect(_open_character_creator)

# Opens the brewer Character Creator as a full-screen overlay on the live scene.
# When the player confirms, CharacterCreator calls back into _end_chain.
func _open_character_creator() -> void:
	var scene: PackedScene = load("res://scenes/character_creator.tscn")
	if scene == null:
		_end_chain()
		return
	var overlay := CanvasLayer.new()
	overlay.layer = 95
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var creator := scene.instantiate()
	# Statics on the CharacterCreator class drive its overlay behavior.
	CharacterCreator.as_overlay = true
	CharacterCreator.back_scene = ""
	CharacterCreator.overlay_host = overlay
	CharacterCreator.on_done = Callable(self, "_end_chain")
	overlay.add_child(creator)
	var host := get_tree().current_scene
	if host:
		host.add_child(overlay)
	else:
		_end_chain()

# Final link in the new-game chain: pop the modal stack and free the orchestrator.
func _end_chain() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	queue_free()

# Hide the naming UI without freeing the node — it stays alive to run the chain.
func _hide_prompt_ui() -> void:
	for c in get_children():
		if c is CanvasItem:
			c.visible = false
