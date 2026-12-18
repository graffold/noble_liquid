# enzyme_stage_panel.gd
# Reusable modal panel for dosing the enzymes belonging to ONE brewing stage
# (mash, whirlpool, fermentor). Lists each stage enzyme with its called-for/dosed
# status and a Dose button that flashes when the recipe asked for it. Dosing runs
# the shared pour minigame (via EnzymeDosing) and writes the dose flags onto the
# supplied brew dictionary (the active recipe, or an FV's batch_data).
extends CanvasLayer
class_name EnzymeStagePanel

signal closed

var _stage: String = ""
var _batch_bbl: float = 5.0
var _brew: Dictionary = {}

var _rows_box: VBoxContainer
var _flash_time: float = 0.0
var _flash_buttons: Array = []

## Configure before adding to the tree. `brew` is the dict that receives the dose
## flags (must be the SAME dict the effect code reads — active_recipe or batch_data).
func open(stage: String, batch_bbl: float, brew: Dictionary) -> void:
	_stage = stage
	_batch_bbl = maxf(batch_bbl, 0.1)
	_brew = brew

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 0.94)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 360)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -280; panel.offset_right = 280
	panel.offset_top = -180; panel.offset_bottom = 180
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Brewing Additives — %s" % _stage.capitalize()
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.7, 0.9, 0.55))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var note := Label.new()
	note.text = "Pour any enzyme this stage calls for. ★ = your recipe asked for it."
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.7, 0.7, 0.55))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(note)

	vbox.add_child(HSeparator.new())

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 8)
	_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_rows_box)
	_refresh_rows()

	var close_btn := Button.new()
	close_btn.text = "Done"
	close_btn.custom_minimum_size = Vector2(0, 38)
	close_btn.pressed.connect(_close)
	vbox.add_child(close_btn)

func _refresh_rows() -> void:
	if _rows_box == null:
		return
	for c in _rows_box.get_children():
		c.queue_free()
	_flash_buttons.clear()

	var enzymes: Array = EnzymeDatabase.for_stage(_stage)
	if enzymes.is_empty():
		var none := Label.new()
		none.text = "No enzymes are dosed at this stage."
		none.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
		_rows_box.add_child(none)
		return

	for e in enzymes:
		var enzyme_id: String = e["id"]
		var called: bool = bool(_brew.get(EnzymeDatabase.recipe_key(enzyme_id), false))
		var dosed: bool = bool(_brew.get(EnzymeDatabase.dosed_key(enzyme_id), false))
		var stock: float = EnzymeDosing.stock_oz(self, enzyme_id)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_rows_box.add_child(row)

		var info := Label.new()
		info.text = "%s%s — %s" % ["★ " if called else "", e["brand"], e["real_name"]]
		info.add_theme_font_size_override("font_size", 13)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_color_override("font_color", Color.html(String(e.get("color", "cccccc"))))
		row.add_child(info)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(150, 32)
		if dosed:
			var strength: float = EnzymeDatabase.brew_strength(_brew, enzyme_id)
			btn.text = "Added (%.0f%%)" % (strength * 100.0)
			btn.disabled = true
		elif stock <= 0.0:
			btn.text = "None in stock"
			btn.disabled = true
			btn.tooltip_text = "Order %s from the office computer (Buy Equipment → Brewing Additives)." % e["brand"]
		else:
			var rec: float = float(e.get("dose_per_bbl", 5.0)) * _batch_bbl
			var verb: String = "Add" if String(e.get("form", "liquid")) == "tablet" else "Dose"
			btn.text = "%s (%.0f %s)" % [verb, rec, e.get("unit", "oz")]
			btn.tooltip_text = String(e.get("blurb", ""))
			btn.pressed.connect(func(): _dose(enzyme_id))
			if called:
				_flash_buttons.append(btn)
		row.add_child(btn)

func _dose(enzyme_id: String) -> void:
	var e := EnzymeDatabase.get_by_id(enzyme_id)
	if e.is_empty():
		return
	if String(e.get("form", "liquid")) == "tablet":
		_dose_tablet(enzyme_id, e)
	else:
		_dose_liquid(enzyme_id, e)

## Liquid enzyme: run the careful pour mini-game; accuracy → strength.
func _dose_liquid(enzyme_id: String, e: Dictionary) -> void:
	var pour = EnzymeDosing.launch(self, enzyme_id, _batch_bbl, String(e.get("blurb", "")),
		func(acc: float, _oz: float):
			_brew[EnzymeDatabase.dosed_key(enzyme_id)] = true
			_brew[EnzymeDatabase.strength_key(enzyme_id)] = acc
			_refresh_rows()
	)
	if pour == null:
		_refresh_rows()

## Kettle fining (tablet/powder): no pour — just drop in the recommended count.
## Strength is how much of the recommended dose you actually had on hand.
func _dose_tablet(enzyme_id: String, e: Dictionary) -> void:
	var ii = get_node_or_null("/root/IngredientInventory")
	if ii == null:
		return
	var rec: float = maxf(1.0, roundf(float(e.get("dose_per_bbl", 2.0)) * _batch_bbl))
	var have: float = float(ii.get(e["inv_var"]))
	var used: float = minf(rec, have)
	if used <= 0.0:
		return
	ii.set(e["inv_var"], have - used)
	if ii.has_signal("inventory_changed"):
		ii.inventory_changed.emit()
	_brew[EnzymeDatabase.dosed_key(enzyme_id)] = true
	_brew[EnzymeDatabase.strength_key(enzyme_id)] = clampf(used / rec, 0.0, 1.0)
	_refresh_rows()

func _process(delta: float) -> void:
	if _flash_buttons.is_empty():
		return
	_flash_time += delta
	var pulse: float = 0.5 + 0.5 * sin(_flash_time * 6.0)
	var col: Color = Color(1, 1, 1).lerp(Color(0.5, 1.0, 0.4), pulse)
	for b in _flash_buttons:
		if is_instance_valid(b):
			b.modulate = col

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	closed.emit()
	queue_free()
