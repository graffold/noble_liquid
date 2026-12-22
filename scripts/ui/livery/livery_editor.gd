# livery_editor.gd
# The Livery Editor modal — a full-screen CanvasLayer where the player designs a
# brewery logo or a beer label directly on a curved can/bottle preview.
#
# Foundation feature set:
#   • pick container (12oz can / 16oz can / bottle) + finish
#   • color the body, can lid, and bottle crown
#   • drop "vinyl" shapes from a procedural starter palette and drag them on the
#     curved surface; tint them, scale, rotate, gradient, reorder, delete
#   • add text (remembers the last-used size, per the brief)
#   • Save → emits design_saved(dict); Cancel → emits canceled
#
# Built entirely in GDScript and driven through MenuStack push/pop, matching the
# existing modal convention (see brewery_naming_prompt.gd).
extends CanvasLayer

signal design_saved(design_dict: Dictionary)
signal canceled

enum Mode { LOGO, LABEL, CLOTH }

var mode: int = Mode.LABEL
var design: LiveryDesign
var beer: String = ""
var cloth: String = ""          # Mode.CLOTH: the FestLook piece (tent / flag / arch / stage)
var canvas: LiveryCanvas

# Last font size and family the player placed — the "same as last used" behavior.
var _last_font_size: int = 30
var _last_font: String = "sans"
var _font_keys: PackedStringArray = PackedStringArray(LiveryFontLibrary.keys())

# Copy/paste clipboard — holds a deep copy of one element.
var _clipboard: Dictionary = {}

# Selected-element panel widgets (rebuilt lazily; guarded against feedback).
var _sel_box: VBoxContainer
var _layers_box: VBoxContainer
var _logos_list_box: VBoxContainer
var _suppress_sync := false

var _lid_row: Control
var _crown_row: Control
var _wax_check: CheckBox     # 22oz bottle only
var _wax_row: Control
var _body_row: Control      # "Can Color" / "Label Color"
var _finish_row: Control    # cans only
var _glass_row: Control     # bottles only
var _srm_row: Control       # clear glass only
var _title_label: Label
var _shape_category: String = "All"
var _shape_query: String = ""
var _shape_grid_host: VBoxContainer
var _shape_cat_row: HFlowContainer

# ─── Public API (call before add_child) ──────────────────────────────────────
## `p_beer`: whose label this is — the awards that beer won can go on it.
func setup(p_mode: int, existing: Dictionary = {}, p_beer: String = "") -> void:
	mode = p_mode
	beer = p_beer
	design = LiveryDesign.from_dict(existing)

## Something for your FEST: a tent, banner, gate sign or stage curtain (FestLook.PIECES).
func setup_cloth(piece: String, existing: Dictionary) -> void:
	setup(Mode.CLOTH, existing)
	cloth = piece

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	if design == null:
		design = LiveryDesign.new()
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()

# ─── UI construction ─────────────────────────────────────────────────────────
func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.04, 0.98)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := HBoxContainer.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.add_theme_constant_override("separation", 12)
	root.offset_left = 16
	root.offset_top = 16
	root.offset_right = -16
	root.offset_bottom = -16
	add_child(root)

	# Create the canvas first (panels reference it) but place it in the center.
	canvas = LiveryCanvas.new()
	canvas.flat_mode = mode != Mode.LABEL
	if mode == Mode.CLOTH:
		canvas.flat_size = FestLook.PIECES[cloth]["size"]
	canvas.set_design(design)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.selection_changed.connect(_on_selection_changed)

	# ── LEFT column: layers + the selected element's controls + Save/Cancel ──
	var left_panel := _make_column(root, 300)

	_title_label = Label.new()
	_title_label.text = "Design Your Brewery Logo" if mode == Mode.LOGO else ("Design Your FEST: %s" % FestLook.PIECES[cloth]["title"] if mode == Mode.CLOTH else "Design Your Label")
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_panel.add_child(_title_label)

	_header(left_panel, "LAYERS")
	var hint := Label.new()
	hint.text = "Click a layer to edit it. Top of the list = front."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.56, 0.45))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_panel.add_child(hint)
	_layers_box = VBoxContainer.new()
	_layers_box.add_theme_constant_override("separation", 3)
	left_panel.add_child(_layers_box)

	_build_selected_section(left_panel)

	left_panel.add_child(HSeparator.new())
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	left_panel.add_child(actions)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(_on_cancel)
	actions.add_child(cancel)
	var save := Button.new()
	save.text = "Save"
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save.pressed.connect(_on_save)
	actions.add_child(save)

	# ── CENTER: preview ──
	if mode == Mode.CLOTH:                  # the real thing underneath, wearing the design
		var mid := VBoxContainer.new()
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		root.add_child(mid)
		mid.add_child(canvas)
		var pv := FestLookPreview.new()
		pv.piece = cloth
		pv.design = design
		mid.add_child(pv)
	else:
		root.add_child(canvas)

	# ── RIGHT column: container / colors + the "add things" palette ──
	var right_panel := _make_column(root, 320)
	var add_lbl := Label.new()
	add_lbl.text = "Add"
	add_lbl.add_theme_font_size_override("font_size", 20)
	right_panel.add_child(add_lbl)
	if mode == Mode.LOGO:
		_build_logo_section(right_panel)
	elif mode == Mode.CLOTH:
		_header(right_panel, "CLOTH")
		_palette_hint(right_panel)
		_color_row(right_panel, "Cloth Color", design.base_color, func(c):
			design.base_color = c
			canvas.queue_redraw())
	else:
		_build_container_section(right_panel)
		_build_color_section(right_panel)
		_build_award_section(right_panel)
	_build_shape_section(right_panel)
	_build_text_section(right_panel)
	_build_logos_section(right_panel)

	_refresh_container_dependent()
	_rebuild_layers()
	_rebuild_logos_list()

# Builds a scrollable side column and returns its inner VBox.
func _make_column(root: Control, min_w: float) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(min_w + 20.0, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 10)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(min_w, 0)
	scroll.add_child(panel)
	return panel

func _header(parent: Control, txt: String) -> void:
	parent.add_child(HSeparator.new())
	var h := Label.new()
	h.text = txt
	h.add_theme_font_size_override("font_size", 14)
	h.add_theme_color_override("font_color", Color(0.78, 0.72, 0.55))
	parent.add_child(h)

func _build_container_section(parent: Control) -> void:
	_header(parent, "CONTAINER")
	var row := GridContainer.new()
	row.columns = 2
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	parent.add_child(row)
	var defs := [
		[LiveryDesign.ContainerType.CAN_12, "12oz Can"],
		[LiveryDesign.ContainerType.CAN_16, "16oz Can"],
		[LiveryDesign.ContainerType.BOTTLE, "12oz Bottle"],
		[LiveryDesign.ContainerType.BOTTLE_22, "22oz Bomber"],
	]
	for d in defs:
		var ctype: int = d[0]
		var ctext: String = d[1]
		var b := Button.new()
		b.text = ctext
		b.toggle_mode = true
		b.button_pressed = design.container == ctype
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			design.container = ctype
			for c in row.get_children():
				if c is Button:
					c.button_pressed = c == b
			_refresh_container_dependent()
			canvas.queue_redraw()
		)
		row.add_child(b)

	# Can finish — each is a Blender-rendered layer tinted by the can colour.
	var finish_row := HBoxContainer.new()
	finish_row.add_theme_constant_override("separation", 6)
	parent.add_child(finish_row)
	_finish_row = finish_row
	var fl := Label.new()
	fl.text = "Finish"
	fl.custom_minimum_size = Vector2(60, 0)
	finish_row.add_child(fl)
	var finish := OptionButton.new()
	finish.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt: String in LiveryDesign.FINISH_NAMES:   # enum order
		finish.add_item(opt)
	finish.selected = design.finish
	finish.item_selected.connect(func(i):
		design.finish = i
		canvas.queue_redraw()
	)
	finish_row.add_child(finish)

	# Bottle glass — a fixed set of real see-through glass colours.
	var glass_box := VBoxContainer.new()
	parent.add_child(glass_box)
	_glass_row = glass_box
	var gl := Label.new()
	gl.text = "Glass"
	glass_box.add_child(gl)
	var grow := GridContainer.new()
	grow.columns = 3
	grow.add_theme_constant_override("h_separation", 4)
	grow.add_theme_constant_override("v_separation", 4)
	glass_box.add_child(grow)
	var swatches := [Color(0.45, 0.22, 0.06), Color(0.20, 0.45, 0.18), Color(0.16, 0.32, 0.70), Color(0.08, 0.08, 0.09), Color(0.55, 0.62, 0.62)]
	for gi in range(LiveryDesign.GLASS_NAMES.size()):
		var idx: int = gi
		var gb := Button.new()
		gb.text = str(LiveryDesign.GLASS_NAMES[gi])
		gb.toggle_mode = true
		gb.button_pressed = design.glass == idx
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gb.add_theme_font_size_override("font_size", 12)
		var sb := StyleBoxFlat.new()
		sb.bg_color = swatches[gi]
		sb.set_corner_radius_all(4)
		var sbp := sb.duplicate() as StyleBoxFlat
		sbp.border_color = Color(1.0, 0.85, 0.4)
		sbp.set_border_width_all(2)
		gb.add_theme_stylebox_override("normal", sb)
		gb.add_theme_stylebox_override("hover", sb)
		gb.add_theme_stylebox_override("pressed", sbp)
		gb.add_theme_stylebox_override("hover_pressed", sbp)
		gb.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
		gb.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
		gb.pressed.connect(func():
			design.glass = idx
			for c in grow.get_children():
				if c is Button:
					c.button_pressed = c == gb
			if _srm_row:
				_srm_row.visible = idx == LiveryDesign.GlassColor.CLEAR
			canvas.queue_redraw()
		)
		grow.add_child(gb)
	# Beer colour through CLEAR glass (seeded from the recipe's estimated SRM).
	_srm_row = _slider_row(glass_box, "Beer (SRM)", 2.0, 40.0, design.beer_srm, func(v: float):
		design.beer_srm = v
		canvas.queue_redraw()
	)
	_srm_row.visible = design.glass == LiveryDesign.GlassColor.CLEAR

func _build_color_section(parent: Control) -> void:
	_header(parent, "COLORS")
	_palette_hint(parent)
	_body_row = _color_row(parent, "Can Color", design.base_color, func(c):
		design.base_color = c
		canvas.queue_redraw()
	)
	_lid_row = _color_row(parent, "Can Lid", design.lid_color, func(c):
		design.lid_color = c
		canvas.queue_redraw()
	)
	_crown_row = _color_row(parent, "Bottle Crown", design.crown_color, func(c):
		design.crown_color = c
		canvas.queue_redraw()
	)
	# Big bottles can be dipped in wax instead (12oz ones just get the crown).
	_wax_check = CheckBox.new()
	_wax_check.text = "Dipped wax top"
	_wax_check.button_pressed = design.waxed
	_wax_check.toggled.connect(func(on: bool):
		design.waxed = on
		_refresh_container_dependent()
		canvas.queue_redraw()
	)
	parent.add_child(_wax_check)
	_wax_row = _color_row(parent, "Wax Color", design.wax_color, func(c):
		design.wax_color = c
		canvas.queue_redraw()
	)

# Logo mode: a flat square with an optional transparent background.
func _build_logo_section(parent: Control) -> void:
	_header(parent, "LOGO BACKGROUND")
	_palette_hint(parent)
	var transp := CheckBox.new()
	transp.text = "Transparent background"
	transp.button_pressed = design.transparent_bg
	parent.add_child(transp)
	var bg_row := _color_row(parent, "Background", design.base_color, func(c):
		design.base_color = c
		canvas.queue_redraw()
	)
	bg_row.visible = not design.transparent_bg
	transp.toggled.connect(func(on):
		design.transparent_bg = on
		bg_row.visible = not on
		canvas.queue_redraw()
	)
	# The brewery's BRAND color. It lives on GameManager (the business identity), not
	# on this design, and tints the epoxy brewery floor (and branded surfaces later).
	var gm = get_node_or_null("/root/GameManager")
	if gm != null:
		_header(parent, "BREWERY COLOR")
		var bh := Label.new()
		bh.text = "Your brand color — tints the epoxy floor inside the brewery."
		bh.add_theme_font_size_override("font_size", 10)
		bh.add_theme_color_override("font_color", Color(0.58, 0.54, 0.44))
		bh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		parent.add_child(bh)
		_color_row(parent, "Brewery Color", gm.brand_color, func(c):
			gm.brand_color = c
		)

# A small note explaining the shared saved-color palette + eyedropper.
func _palette_hint(parent: Control) -> void:
	var h := Label.new()
	h.text = "Open a color → use the eyedropper, or hit ＋ to save a brand color. Saved colors are shared with your beers."
	h.add_theme_font_size_override("font_size", 10)
	h.add_theme_color_override("font_color", Color(0.58, 0.54, 0.44))
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(h)

func _color_row(parent: Control, label: String, initial: Color, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(120, 0)
	row.add_child(l)
	# A colour swatch that opens a centred picker dialog (with Apply) — the built-in
	# ColorPickerButton popup gets clipped near the panel edge and needs a click-away.
	var swatch := Button.new()
	swatch.custom_minimum_size = Vector2(0, 30)
	swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var state := {"c": initial}
	_tint_swatch(swatch, initial)
	swatch.pressed.connect(func():
		_open_color_dialog(state["c"], func(c: Color):
			state["c"] = c
			_tint_swatch(swatch, c)
			on_change.call(c)
		)
	)
	row.add_child(swatch)
	return row

## Paints a swatch button with the given colour (+ its hex, in a readable tint).
func _tint_swatch(btn: Button, color: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(1)
	sb.border_color = Color(0, 0, 0, 0.5)
	for s: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(s, sb)
	btn.text = "#" + color.to_html(false).to_upper()
	# Readable text over light or dark swatches.
	var lum := color.r * 0.299 + color.g * 0.587 + color.b * 0.114
	btn.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1) if lum > 0.55 else Color(0.95, 0.95, 0.95))

## Centred modal colour picker (shared ColorDialog) with live preview + Apply / Cancel.
func _open_color_dialog(initial: Color, on_apply: Callable) -> void:
	var d := ColorDialog.open(self, initial)
	d.changed.connect(func(c: Color): on_apply.call(c))     # live preview
	d.applied.connect(func(c: Color): on_apply.call(c))
	d.cancelled.connect(func(): on_apply.call(initial))     # revert

## The trophies + medals THIS beer has won, in full colour.
func _build_award_section(parent: Control) -> void:
	if beer == "":
		return
	_header(parent, "AWARDS THIS BEER WON")
	var won := AwardArt.won(beer)
	var seen := {}
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for a in won:
		var id := str(a["art"])
		var tex := AwardArt.texture(id)
		if tex == null or seen.has(id):
			continue
		seen[id] = true
		var nm := AwardArt.display_name(str(a["event"]), str(a["medal"]))
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 84)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.icon = tex
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = "%s, Year %d" % [nm, int(a["year"])]
		b.pressed.connect(func(): _add_element(LiveryDesign.new_award(nm, id)))
		grid.add_child(b)
	var hint := Label.new()
	hint.text = "None yet. Win a CUP medal or a FEST and the prize shows up here." if seen.is_empty() \
			else "Click one to put it on the label. One-color versions are under Competition Unlocks."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.56, 0.45))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(hint)
	parent.add_child(grid)

func _build_shape_section(parent: Control) -> void:
	LiveryAwardStamps.reconcile()
	_header(parent, "VINYL SHAPES")
	var search := LineEdit.new()
	search.placeholder_text = "Search shapes…"
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(t: String):
		_shape_query = t
		_rebuild_shape_grid()
	)
	parent.add_child(search)

	_shape_cat_row = HFlowContainer.new()
	_shape_cat_row.add_theme_constant_override("h_separation", 4)
	_shape_cat_row.add_theme_constant_override("v_separation", 4)
	parent.add_child(_shape_cat_row)
	_rebuild_shape_categories()

	_shape_grid_host = VBoxContainer.new()
	_shape_grid_host.add_theme_constant_override("separation", 6)
	parent.add_child(_shape_grid_host)
	_rebuild_shape_grid()

func _rebuild_shape_categories() -> void:
	if _shape_cat_row == null:
		return
	for c in _shape_cat_row.get_children():
		c.queue_free()
	var names: Array = ["All"]
	for cat in LiveryShapeLibrary.categories():
		names.append(cat)
	for cat_name in names:
		var b := Button.new()
		b.text = str(cat_name)
		b.toggle_mode = true
		b.button_pressed = _shape_category == str(cat_name)
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(0, 28)
		b.add_theme_font_size_override("font_size", 11)
		var picked := str(cat_name)
		b.pressed.connect(func():
			_shape_category = picked
			_rebuild_shape_categories()
			_rebuild_shape_grid()
		)
		_shape_cat_row.add_child(b)

func _rebuild_shape_grid() -> void:
	if _shape_grid_host == null:
		return
	for c in _shape_grid_host.get_children():
		c.queue_free()
	var ids: Array = LiveryShapeLibrary.filtered_ids(_shape_category, _shape_query)
	if ids.is_empty():
		var empty := Label.new()
		empty.text = "No shapes match that search."
		empty.add_theme_font_size_override("font_size", 11)
		empty.add_theme_color_override("font_color", Color(0.6, 0.56, 0.45))
		_shape_grid_host.add_child(empty)
		return
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_shape_grid_host.add_child(grid)
	for raw_id in ids:
		var id := str(raw_id)
		var locked := LiveryAwardStamps.is_award_id(id) and not LiveryAwardStamps.is_unlocked(id)
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_ALL
		b.clip_contents = true
		var thumb := LiveryShapeThumb.new()
		thumb.setup(id, locked)
		thumb.set_anchors_preset(Control.PRESET_FULL_RECT)
		thumb.offset_left = 4
		thumb.offset_top = 4
		thumb.offset_right = -4
		thumb.offset_bottom = -4
		b.add_child(thumb)
		if locked:
			b.tooltip_text = LiveryAwardStamps.lock_reason(id)
			b.modulate = Color(0.75, 0.75, 0.75)
		else:
			b.tooltip_text = LiveryShapeLibrary.display_name(id)
		b.pressed.connect(func(): _add_shape(id))
		cell.add_child(b)
		var cap := Label.new()
		cap.text = ("🔒 " if locked else "") + LiveryShapeLibrary.display_name(id)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_theme_font_size_override("font_size", 10)
		cap.add_theme_color_override("font_color", Color(0.72, 0.68, 0.55) if not locked else Color(0.55, 0.50, 0.40))
		cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(cap)
		grid.add_child(cell)

func _build_text_section(parent: Control) -> void:
	_header(parent, "TEXT")
	var edit := LineEdit.new()
	edit.placeholder_text = "Type a word…"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(edit)

	# Font picker (remembers the last-used font, like the size does).
	var font_row := HBoxContainer.new()
	font_row.add_theme_constant_override("separation", 8)
	parent.add_child(font_row)
	var fl := Label.new()
	fl.text = "Font"
	fl.custom_minimum_size = Vector2(40, 0)
	font_row.add_child(fl)
	var font_opt := OptionButton.new()
	font_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(_font_keys.size()):
		font_opt.add_item(LiveryFontLibrary.display_name(_font_keys[i]))
		if _font_keys[i] == _last_font:
			font_opt.selected = i
	font_opt.item_selected.connect(func(i): _last_font = _font_keys[i])
	font_row.add_child(font_opt)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var sl := Label.new()
	sl.text = "Size"
	row.add_child(sl)
	var size_spin := SpinBox.new()
	size_spin.min_value = 8
	size_spin.max_value = 120
	size_spin.value = _last_font_size   # remembers last used
	size_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(size_spin)
	var add := Button.new()
	add.text = "Add Text"
	add.pressed.connect(func():
		var t := edit.text.strip_edges()
		if t == "":
			return
		_last_font_size = int(size_spin.value)
		var el := LiveryDesign.new_text(t, float(_last_font_size))
		el["font"] = _last_font
		_add_element(el)
		edit.text = ""
	)
	parent.add_child(add)
	edit.text_submitted.connect(func(_t): add.pressed.emit())

# Flatten the current layers into a reusable, saveable logo — and drop saved
# logos (including the brewery mark) onto the can/bottle as a single decal.
func _build_logos_section(parent: Control) -> void:
	_header(parent, "LOGOS")
	var hint := Label.new()
	hint.text = "Flatten all current layers into a reusable logo, or drop a saved one on as one image."
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.58, 0.54, 0.44))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(hint)

	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Logo name…"
	name_edit.text = _default_logo_name()
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(name_edit)
	var save_logo := Button.new()
	save_logo.text = "Flatten Layers → Save as Logo"
	save_logo.pressed.connect(func():
		var nm := name_edit.text.strip_edges()
		if nm == "":
			nm = _default_logo_name()
		if design.elements.is_empty():
			return
		LiveryLogoLibrary.add_logo(nm, design.to_dict())
		_rebuild_logos_list()
	)
	parent.add_child(save_logo)

	var saved_lbl := Label.new()
	saved_lbl.text = "Saved logos — click to place:"
	saved_lbl.add_theme_font_size_override("font_size", 11)
	saved_lbl.add_theme_color_override("font_color", Color(0.6, 0.56, 0.45))
	parent.add_child(saved_lbl)
	_logos_list_box = VBoxContainer.new()
	_logos_list_box.add_theme_constant_override("separation", 3)
	parent.add_child(_logos_list_box)

func _default_logo_name() -> String:
	var gm = get_node_or_null("/root/GameManager")
	if gm and str(gm.brewery_name) != "":
		return str(gm.brewery_name) + " Logo"
	return "My Logo"

# Rebuilds the clickable list of saved logos (brewery mark first, then library).
func _rebuild_logos_list() -> void:
	if _logos_list_box == null:
		return
	for c in _logos_list_box.get_children():
		c.queue_free()
	var entries: Array = []
	# The brewery logo is always offered first (if one was designed).
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		var bl: Dictionary = gm.brewery_logo
		if not bl.is_empty():
			entries.append({"name": "Brewery Logo", "design": bl})
	for e in LiveryLogoLibrary.get_logos():
		entries.append(e)
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "(no saved logos yet)"
		empty.add_theme_font_size_override("font_size", 11)
		empty.add_theme_color_override("font_color", Color(0.5, 0.47, 0.4))
		_logos_list_box.add_child(empty)
		return
	for entry: Dictionary in entries:
		var nm := str(entry.get("name", "Logo"))
		var dsn: Dictionary = entry.get("design", {})
		var b := Button.new()
		b.text = "▣  " + nm
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _add_element(LiveryDesign.new_logo(nm, dsn)))
		_logos_list_box.add_child(b)

func _build_selected_section(parent: Control) -> void:
	_sel_box = VBoxContainer.new()
	_sel_box.add_theme_constant_override("separation", 8)
	_sel_box.visible = false
	parent.add_child(_sel_box)

# ─── Element ops ─────────────────────────────────────────────────────────────
func _add_shape(id: String) -> void:
	if LiveryAwardStamps.is_award_id(id) and not LiveryAwardStamps.is_unlocked(id):
		return
	_add_element(LiveryDesign.new_shape(id))

func _add_element(el: Dictionary) -> void:
	design.elements.append(el)
	canvas.selected_index = design.elements.size() - 1
	canvas.queue_redraw()
	_rebuild_layers()
	_on_selection_changed(canvas.selected_index)

# ─── Layers list ─────────────────────────────────────────────────────────────
func _element_label(el: Dictionary) -> String:
	var t := str(el.get("type", "shape"))
	if t == "text":
		var txt := str(el.get("text", ""))
		return "✎  " + (txt if txt != "" else "(text)")
	if el.has("award"):
		return "🏆  " + str(el.get("logo_name", "Award"))
	if t == "logo":
		return "▣  " + str(el.get("logo_name", "Logo"))
	return "◆  " + LiveryShapeLibrary.display_name(str(el.get("shape", "shape")))

func _rebuild_layers() -> void:
	if _layers_box == null:
		return
	for c in _layers_box.get_children():
		c.queue_free()
	if design.elements.is_empty():
		var empty := Label.new()
		empty.text = "(nothing added yet)"
		empty.add_theme_font_size_override("font_size", 11)
		empty.add_theme_color_override("font_color", Color(0.5, 0.47, 0.4))
		_layers_box.add_child(empty)
		return
	# Front-most layer at the top of the list.
	for i in range(design.elements.size() - 1, -1, -1):
		var el: Dictionary = design.elements[i]
		var b := Button.new()
		b.text = _element_label(el)
		b.toggle_mode = true
		b.button_pressed = i == canvas.selected_index
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.set_meta("idx", i)
		b.pressed.connect(func():
			canvas.selected_index = i
			canvas.queue_redraw()
			_on_selection_changed(i)
		)
		_layers_box.add_child(b)

func _update_layer_highlight() -> void:
	if _layers_box == null:
		return
	for c in _layers_box.get_children():
		if c is Button and c.has_meta("idx"):
			c.button_pressed = int(c.get_meta("idx")) == canvas.selected_index

# ─── Copy / paste ────────────────────────────────────────────────────────────
func _copy_selected() -> void:
	var idx := canvas.selected_index
	if idx >= 0 and idx < design.elements.size():
		_clipboard = (design.elements[idx] as Dictionary).duplicate(true)

func _paste_clipboard() -> void:
	if _clipboard.is_empty():
		return
	var el: Dictionary = _clipboard.duplicate(true)
	# Nudge it so the copy is visibly offset from the original.
	el["u"] = clampf(float(el.get("u", 0.5)) + 0.05, 0.0, 1.0)
	el["v"] = clampf(float(el.get("v", 0.5)) + 0.05, 0.0, 1.0)
	_add_element(el)

# Ctrl+C / Ctrl+V, unless a text field is focused.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and event.ctrl_pressed):
		return
	var foc := get_viewport().gui_get_focus_owner()
	if foc is LineEdit or foc is TextEdit or foc is SpinBox:
		return
	if event.keycode == KEY_C:
		_copy_selected()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_V:
		_paste_clipboard()
		get_viewport().set_input_as_handled()

func _on_selection_changed(index: int) -> void:
	_update_layer_highlight()
	for c in _sel_box.get_children():
		c.queue_free()
	if index < 0 or index >= design.elements.size():
		_sel_box.visible = false
		return
	_sel_box.visible = true
	var el: Dictionary = design.elements[index]

	_header(_sel_box, "SELECTED")

	var etype := str(el.get("type", "shape"))
	if el.has("award"):
		pass      # a full-colour picture: nothing to tint
	elif etype == "logo":
		_build_logo_colors(el)
	else:
		_color_row(_sel_box, "Color", Color.from_string(str(el.get("color", "ffffffff")), Color.WHITE), func(c):
			el["color"] = c.to_html()
			canvas.queue_redraw()
		)

		# Gradient toggle + second color.
		var grad_chk := CheckBox.new()
		grad_chk.text = "Gradient"
		grad_chk.button_pressed = bool(el.get("gradient", false))
		_sel_box.add_child(grad_chk)
		var grad_row := _color_row(_sel_box, "Color 2", Color.from_string(str(el.get("color2", "000000ff")), Color.BLACK), func(c):
			el["color2"] = c.to_html()
			canvas.queue_redraw()
		)
		grad_row.visible = grad_chk.button_pressed
		grad_chk.toggled.connect(func(on):
			el["gradient"] = on
			grad_row.visible = on
			canvas.queue_redraw()
		)
		_finish_picker(_sel_box, "Finish", str(el.get("finish", "standard")), func(fin: String):
			el["finish"] = fin
			canvas.queue_redraw()
		)
	if etype == "text":
		_slider_row(_sel_box, "Font Size", 8, 120, float(el.get("font_size", 30)), func(v):
			el["font_size"] = v
			_last_font_size = int(v)
			canvas.queue_redraw()
		)
		# (user 12-13) WEIGHT: thicker letters on any font (synthetic bold), and a TEXT OUTLINE
		# in its own colour, drawn behind the letters.
		_slider_row(_sel_box, "Weight", 0.0, 2.0, float(el.get("bold", 0.0)), func(v):
			el["bold"] = v
			canvas.queue_redraw()
		)
		var tout_chk := CheckBox.new()
		tout_chk.text = "Outline the letters"
		tout_chk.button_pressed = bool(el.get("text_outline", false))
		_sel_box.add_child(tout_chk)
		var tout_col := _color_row(_sel_box, "Outline color", Color.from_string(str(el.get("text_outline_color", "000000ff")), Color.BLACK), func(c):
			el["text_outline_color"] = c.to_html()
			canvas.queue_redraw()
		)
		var tout_w := _slider_row(_sel_box, "Outline W", 1.0, 24.0, float(el.get("text_outline_width", 4.0)), func(v):
			el["text_outline_width"] = v
			canvas.queue_redraw()
		)
		tout_col.visible = tout_chk.button_pressed
		tout_w.visible = tout_chk.button_pressed
		tout_chk.toggled.connect(func(on):
			el["text_outline"] = on
			tout_col.visible = on
			tout_w.visible = on
			canvas.queue_redraw()
		)
		# Curve — bends the text into an arc so it can ring around a circle/badge.
		_slider_row(_sel_box, "Curve", -TAU, TAU, float(el.get("curve", 0.0)), func(v):
			el["curve"] = v
			canvas.queue_redraw()
		)
		# Font family picker for this text element.
		var frow := HBoxContainer.new()
		frow.add_theme_constant_override("separation", 8)
		_sel_box.add_child(frow)
		var flbl := Label.new()
		flbl.text = "Font"
		flbl.custom_minimum_size = Vector2(90, 0)
		frow.add_child(flbl)
		var fopt := OptionButton.new()
		fopt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cur_font := str(el.get("font", "sans"))
		for i in range(_font_keys.size()):
			fopt.add_item(LiveryFontLibrary.display_name(_font_keys[i]))
			if _font_keys[i] == cur_font:
				fopt.selected = i
		fopt.item_selected.connect(func(i):
			el["font"] = _font_keys[i]
			_last_font = _font_keys[i]
			canvas.queue_redraw()
		)
		frow.add_child(fopt)
	elif etype == "logo":
		# Height, plus an independent width stretch on top of the natural aspect.
		_slider_row(_sel_box, "Size", 0.05, 1.5, float(el.get("size", 0.6)), func(v):
			el["size"] = v
			canvas.queue_redraw()
		)
		_slider_row(_sel_box, "Stretch W", 0.3, 3.0, float(el.get("stretch_x", 1.0)), func(v):
			el["stretch_x"] = v
			canvas.queue_redraw()
		)
	else:
		# Shapes size width and height independently (square → rectangle). A lock
		# keeps them scaling together (uniform) while preserving the current ratio.
		var legacy := float(el.get("size", 0.28))
		var sx0 := float(el.get("size_x", legacy))
		var sy0 := float(el.get("size_y", legacy))
		var ratio := sy0 / sx0 if sx0 > 0.0001 else 1.0

		var lock_chk := CheckBox.new()
		lock_chk.text = "Lock W ⁄ H (scale together)"
		lock_chk.button_pressed = bool(el.get("size_locked", true))
		_sel_box.add_child(lock_chk)
		lock_chk.toggled.connect(func(on): el["size_locked"] = on)

		var w_slider := _make_slider(_sel_box, "Width", 0.05, 1.5, sx0)
		var h_slider := _make_slider(_sel_box, "Height", 0.05, 1.5, sy0)
		var syncing := [false]   # shared mutable guard (Array is by-ref)
		w_slider.value_changed.connect(func(v: float):
			el["size_x"] = v
			if lock_chk.button_pressed and not syncing[0]:
				syncing[0] = true
				var nh := clampf(v * ratio, 0.05, 1.5)
				h_slider.value = nh
				el["size_y"] = nh
				syncing[0] = false
			canvas.queue_redraw()
		)
		h_slider.value_changed.connect(func(v: float):
			el["size_y"] = v
			if lock_chk.button_pressed and not syncing[0]:
				syncing[0] = true
				var nw := clampf(v / ratio, 0.05, 1.5) if ratio > 0.0001 else v
				w_slider.value = nw
				el["size_x"] = nw
				syncing[0] = false
			canvas.queue_redraw()
		)

	_slider_row(_sel_box, "Rotation", -PI, PI, float(el.get("rotation", 0.0)), func(v):
		el["rotation"] = v
		canvas.queue_redraw()
	)
	_slider_row(_sel_box, "Skew X", -1.0, 1.0, float(el.get("skew_x", 0.0)), func(v):
		el["skew_x"] = v
		canvas.queue_redraw()
	)
	_slider_row(_sel_box, "Skew Y", -1.0, 1.0, float(el.get("skew_y", 0.0)), func(v):
		el["skew_y"] = v
		canvas.queue_redraw()
	)

	# Outline (stroke instead of fill) — shapes only.
	if str(el.get("type", "shape")) == "shape":
		var out_chk := CheckBox.new()
		out_chk.text = "Outline only"
		out_chk.button_pressed = bool(el.get("outline", false))
		_sel_box.add_child(out_chk)
		var ow_row := _slider_row(_sel_box, "Outline W", 1.0, 20.0, float(el.get("outline_width", 4.0)), func(v):
			el["outline_width"] = v
			canvas.queue_redraw()
		)
		ow_row.visible = out_chk.button_pressed
		out_chk.toggled.connect(func(on):
			el["outline"] = on
			ow_row.visible = on
			canvas.queue_redraw()
		)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	_sel_box.add_child(btns)
	var back := Button.new()
	back.text = "▼ Back"
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func(): _reorder(index, -1))
	btns.add_child(back)
	var fwd := Button.new()
	fwd.text = "▲ Front"
	fwd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fwd.pressed.connect(func(): _reorder(index, 1))
	btns.add_child(fwd)

	var btns2 := HBoxContainer.new()
	btns2.add_theme_constant_override("separation", 6)
	_sel_box.add_child(btns2)
	var copy := Button.new()
	copy.text = "Copy"
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.pressed.connect(func(): _copy_selected())
	btns2.add_child(copy)
	var paste := Button.new()
	paste.text = "Paste"
	paste.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paste.pressed.connect(func(): _paste_clipboard())
	btns2.add_child(paste)
	var del := Button.new()
	del.text = "Delete"
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del.pressed.connect(func():
		design.elements.remove_at(index)
		canvas.selected_index = -1
		canvas.queue_redraw()
		_rebuild_layers()
		_on_selection_changed(-1)
	)
	btns2.add_child(del)

# A "Finish" dropdown (LiveryDesign.VINYL_FINISHES) — calls on_pick(finish_id).
func _finish_picker(parent: Control, label: String, current: String, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(lbl)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.tooltip_text = "How this vinyl is printed: matte, gloss, satin, metallic foil, chrome or holographic."
	for i in LiveryDesign.VINYL_FINISHES.size():
		opt.add_item(LiveryDesign.VINYL_FINISH_NAMES[i])
		if LiveryDesign.VINYL_FINISHES[i] == current:
			opt.selected = i
	if current == "" or not LiveryDesign.VINYL_FINISHES.has(current):
		opt.selected = 0
	opt.item_selected.connect(func(i: int): on_pick.call(str(LiveryDesign.VINYL_FINISHES[i])))
	row.add_child(opt)

# A placed logo (e.g. the brewery logo): one colour row per colour in it, so each
# colour of a multi-colour logo can be changed on its own — only on THIS label (the
# logo element carries its own copy of the design). Plus one finish for its vinyls.
func _build_logo_colors(el: Dictionary) -> void:
	var dsn: Dictionary = el.get("design", {})
	var slots: Array = LiveryDesign.color_slots(dsn)
	var hint := Label.new()
	hint.text = "Logo colors — change each one (this label only):" if not slots.is_empty() else "This logo has no colors to change."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.56, 0.45))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_box.add_child(hint)
	for i in slots.size():
		var slot: Dictionary = slots[i]
		_color_row(_sel_box, "Color %d" % (i + 1), Color.from_string(str(slot["color"]), Color.WHITE), func(c):
			LiveryDesign.set_slot_color(slot, c.to_html(true))
			canvas.queue_redraw()
		)
	var cur := "standard"
	for e in dsn.get("elements", []):
		if e is Dictionary and e.has("finish"):
			cur = str(e["finish"])
			break
	_finish_picker(_sel_box, "Finish", cur, func(fin: String):
		LiveryDesign.set_all_finish(dsn, fin)
		canvas.queue_redraw()
	)
# Like _slider_row but returns the HSlider itself, for cases (locked W/H) that
# need to update one slider from another's callback.
func _make_slider(parent: Control, label: String, lo: float, hi: float, value: float) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 200.0
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	return s

func _slider_row(parent: Control, label: String, lo: float, hi: float, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 200.0
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(on_change)
	row.add_child(s)
	return row

func _reorder(index: int, dir: int) -> void:
	var ni := index + dir
	if ni < 0 or ni >= design.elements.size():
		return
	var tmp = design.elements[index]
	design.elements[index] = design.elements[ni]
	design.elements[ni] = tmp
	canvas.selected_index = ni
	canvas.queue_redraw()
	_rebuild_layers()
	_on_selection_changed(ni)

# Show/hide lid vs crown rows based on container type.
func _refresh_container_dependent() -> void:
	var is_bottle := design.container == LiveryDesign.ContainerType.BOTTLE or design.container == LiveryDesign.ContainerType.BOTTLE_22
	if _lid_row:
		_lid_row.visible = not is_bottle
	if _crown_row:
		_crown_row.visible = is_bottle and not design.has_wax()
	if _wax_check:
		_wax_check.visible = design.container == LiveryDesign.ContainerType.BOTTLE_22
		_wax_row.visible = design.has_wax()
	if _finish_row:
		_finish_row.visible = not is_bottle
	if _glass_row:
		_glass_row.visible = is_bottle
	if _body_row and _body_row.get_child_count() > 0:
		var bl := _body_row.get_child(0) as Label
		if bl:
			bl.text = "Label Color" if is_bottle else "Can Color"

# ─── Save / cancel ───────────────────────────────────────────────────────────
func _on_save() -> void:
	design_saved.emit(design.to_dict())
	_close()

func _on_cancel() -> void:
	canceled.emit()
	_close()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()
