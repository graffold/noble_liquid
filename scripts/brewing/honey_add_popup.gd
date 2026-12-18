# honey_add_popup.gd — "Add Honey" picker shared by the whirlpool and the fermenter
# (user 12-03). Pick lb in 5s; the preview line says what it does to OG / ABV /
# flavor. Takes the honey from CraftingInventory and calls on_add(lbs).
class_name HoneyAddPopup
extends CanvasLayer

const STEP := 5

var title_text := "Add Honey"
var blurb := ""
var preview_fn: Callable      # func(lbs: int) -> String
var on_add: Callable          # func(lbs: int) -> void
var _amount := 0
var _have := 0
var _amt_lbl: Label
var _preview: Label
var _minus: Button
var _plus: Button
var _add: Button

static func open(host: Node, title: String, blurb_text: String, preview: Callable, add: Callable) -> HoneyAddPopup:
	var p := HoneyAddPopup.new()
	p.name = "HoneyPopup"
	p.title_text = title
	p.blurb = blurb_text
	p.preview_fn = preview
	p.on_add = add
	host.get_tree().current_scene.add_child(p)
	return p

func _ci():
	return get_node_or_null("/root/CraftingInventory")

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ci = _ci()
	_have = ci.get_count(FermentorTank.HONEY_ITEM) if ci else 0
	_amount = mini(10, _have)
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 300)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -220; panel.offset_right = 220
	panel.offset_top = -150; panel.offset_bottom = 150
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var info := Label.new()
	info.text = "%s\n%d lb on hand." % [blurb, _have]
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)
	_minus = Button.new()
	_minus.text = "−%d lb" % STEP
	_minus.pressed.connect(func(): _set_amount(_amount - STEP))
	_amt_lbl = Label.new()
	_amt_lbl.custom_minimum_size = Vector2(80, 0)
	_amt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plus = Button.new()
	_plus.text = "+%d lb" % STEP
	_plus.pressed.connect(func(): _set_amount(_amount + STEP))
	row.add_child(_minus); row.add_child(_amt_lbl); row.add_child(_plus)
	_preview = Label.new()
	_preview.add_theme_font_size_override("font_size", 13)
	_preview.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35))
	_preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_preview)
	_add = Button.new()
	_add.custom_minimum_size = Vector2(0, 34)
	_add.pressed.connect(_do_add)
	vbox.add_child(_add)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 30)
	cancel.pressed.connect(close)
	vbox.add_child(cancel)
	_refresh()

func _set_amount(n: int) -> void:
	_amount = clampi(n, 0, _have)
	_refresh()

func _refresh() -> void:
	_amt_lbl.text = "%d lb" % _amount
	_minus.disabled = _amount <= 0
	_plus.disabled = _amount >= _have
	_add.disabled = _amount <= 0
	_add.text = "Add %d lb of honey" % _amount
	_preview.text = str(preview_fn.call(_amount)) if preview_fn.is_valid() else ""

func _do_add() -> void:
	var ci = _ci()
	if _amount > 0 and ci and ci.remove(FermentorTank.HONEY_ITEM, _amount) and on_add.is_valid():
		on_add.call(_amount)
	close()

func close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()
