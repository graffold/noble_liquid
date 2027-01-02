# supply_rack_menu.gd — buy boxes of crowns, lids and labels for the supply rack (SupplyRack).
#   SupplyRackMenu.open(tree)
class_name SupplyRackMenu
extends CanvasLayer

const RED_TEXT := Color("ff9a8a")          # red that can be read on the blue panel

var _msg: Label
var _room: Label
var _cards := {}                           # kind → {count, frame, order, auto}
var _t := 0.0

static func open(tree: SceneTree) -> SupplyRackMenu:
	var scene := tree.current_scene
	if scene == null or scene.get_node_or_null("SupplyRackMenu") != null:
		return null
	var m := SupplyRackMenu.new()
	m.name = "SupplyRackMenu"
	scene.add_child(m)
	return m

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -420; panel.offset_right = 420
	panel.offset_top = -240; panel.offset_bottom = 240
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	_label(v, "Supply rack", 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_room = _label(v, "", 14, NLStyle.CHALK_SOFT)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	for k: String in SupplyRack.KINDS:
		_card(h, k)
	_msg = _label(v, "", 14, RED_TEXT)
	_msg.custom_minimum_size.y = 20
	_button(v, "Close", _close)
	_refresh()
	(_cards["crowns"]["order"] as Button).grab_focus.call_deferred()

func _card(to: Control, k: String) -> void:
	var kind: Dictionary = SupplyRack.KINDS[k]
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	to.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	frame.add_child(v)
	var pic := TextureRect.new()
	pic.texture = SupplyRack.pic(kind["pic"])
	pic.custom_minimum_size.y = 120
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	v.add_child(pic)
	_label(v, kind["name"], 18, NLStyle.GOLD)
	_label(v, kind["what"], 13, NLStyle.CHALK_SOFT).custom_minimum_size.y = 36
	var count := _label(v, "", 16)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	var order := _button(v, "Order a box  $%d" % kind["price"], func() -> void: _msg.text = SupplyRack.order(k))
	var auto := _button(v, "", func() -> void: SupplyRack.toggle_auto(k))
	auto.tooltip_text = "Buys the next box by itself as soon as there's only one left"
	_cards[k] = {"count": count, "order": order, "auto": auto}

func _refresh() -> void:
	_room.text = "Boxes arrive straight away. Room for %d more. Auto-order buys the next one when there's one box left." % SupplyRack.room()
	for k: String in _cards:
		count_on(_cards[k]["count"], k)
		_cards[k]["auto"].text = auto_text(k)

## How many boxes there are, in red when that's not many.
static func count_on(l: Label, k: String) -> void:
	var n := SupplyRack.boxes(k)
	l.text = "None on the rack" if n == 0 else "%d box%s on the rack" % [n, "" if n == 1 else "es"]
	l.add_theme_color_override("font_color", RED_TEXT if SupplyRack.is_low(k) else NLStyle.MINT)

static func auto_text(k: String) -> String:
	return "Auto-order: %s" % ("on" if SupplyRack.is_auto(k) else "off")

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 34
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func() -> void:
		_msg.text = ""
		action.call()
		if not is_queued_for_deletion():
			_refresh())
	to.add_child(b)
	return b

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.3
		_refresh()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	get_node("/root/MenuStack").pop()
	queue_free()
