# cave_decor_catalog.gd — taproom catalog for cave stone & copper decorations.
extends CanvasLayer
class_name CaveDecorCatalog

signal closed

var _list: VBoxContainer
var _status: Label


static func open(host: Node) -> CaveDecorCatalog:
	var cat := CaveDecorCatalog.new()
	host.add_child(cat)
	return cat


func _ready() -> void:
	layer = 97
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.94)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 48
	root.offset_right = -48
	root.offset_top = 28
	root.offset_bottom = -28
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var title := Label.new()
	title.text = "Cave Stone & Copper Taproom Decor"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	var sub := Label.new()
	sub.text = "Craft from cave slate, marble, quartz, and copper. Each piece adds taproom beauty and prestige."
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 13)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var close := Button.new()
	close.text = "Done"
	close.custom_minimum_size = Vector2(0, 40)
	close.pressed.connect(_close)
	root.add_child(close)
	_refresh()


func _refresh() -> void:
	for child in _list.get_children():
		child.queue_free()
	_status.text = "Beauty %.0f  ·  Prestige %.0f" % [
		CaveTaproomDecor.taproom_beauty_score(), CaveTaproomDecor.taproom_prestige_score()]
	for spec in CaveTaproomDecor.CATALOG:
		_list.add_child(_card(spec))


func _card(spec: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	row.add_child(_preview(spec))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_lbl := Label.new()
	name_lbl.text = String(spec.get("name", ""))
	name_lbl.add_theme_font_size_override("font_size", 16)
	info.add_child(name_lbl)
	var blurb := Label.new()
	blurb.text = String(spec.get("blurb", ""))
	blurb.add_theme_font_size_override("font_size", 12)
	blurb.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
	info.add_child(blurb)
	var cost := Label.new()
	cost.text = "Cost: %s   ·   Beauty +%.0f   ·   Prestige +%.0f" % [
		_cost_text(spec.get("cost", {})), float(spec.get("beauty", 0.0)), float(spec.get("prestige", 0.0))]
	cost.add_theme_font_size_override("font_size", 12)
	info.add_child(cost)

	var item_id := String(spec.get("id", ""))
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(140, 40)
	if CaveTaproomDecor.is_placed(item_id):
		btn.text = "Take down"
		btn.pressed.connect(func():
			CaveTaproomDecor.take_down(item_id)
			_refresh())
	else:
		btn.text = "Craft & place"
		btn.disabled = not CaveTaproomDecor.can_craft(item_id)
		btn.pressed.connect(func():
			var why := CaveTaproomDecor.craft_and_place(item_id)
			_status.text = why if why != "" else "Placed %s." % String(spec.get("name", ""))
			_refresh())
	row.add_child(btn)
	return panel


## A look at the piece itself: a crop of its Blender render (assets/taproom/cave_decor/),
## or its colour swatch if the art is missing.
const PREVIEW := {
	"cave_rock_mosaic": ["mosaic_floor", Rect2(2, 0, 240, 89)],
	"raw_quartz_copper_accents": ["tower_copper", Rect2()],
}

func _preview(spec: Dictionary) -> Control:
	var item_id := String(spec.get("id", ""))
	var key := "top_%s_front" % item_id
	var region := Rect2(4, 0, 240, 45)
	if PREVIEW.has(item_id):
		key = String(PREVIEW[item_id][0])
		region = PREVIEW[item_id][1]
	var path := "res://assets/taproom/cave_decor/%s.png" % key
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		var shown: Texture2D = tex
		if region.size != Vector2.ZERO:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = region
			shown = at
		var tr := TextureRect.new()
		tr.texture = shown
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(168, 60)
		return tr
	var swatch := ColorRect.new()
	var colors: Array = spec.get("colors", [])
	swatch.color = colors[0] if colors.size() > 0 else Color(0.5, 0.4, 0.3)
	swatch.custom_minimum_size = Vector2(56, 56)
	return swatch


func _cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for mat in cost.keys():
		parts.append("%d %s" % [int(cost[mat]), String(mat).replace("_", " ")])
	return ", ".join(parts)


func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
