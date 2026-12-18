# paint_shop_page.gd — the brewery computer's "Paint" tab (PaintState, user
# 12-02): colours you've unlocked from cave minerals, then pick a tank (or all
# the pipes) and a colour. Each job uses one of that colour's mineral.
class_name PaintShopPage
extends VBoxContainer

var _target: String = "__pipes"   # a vessel node name, or "__pipes"
var _msg: Label

func _ps():
	return get_node_or_null("/root/PaintState")

func _ready() -> void:
	name = "Paint"
	add_theme_constant_override("separation", 8)
	var ps = _ps()
	if ps:
		ps.changed.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	var ps = _ps()
	if ps == null:
		return
	_add(_lbl("Paint Shop", 20, Color(0.95, 0.9, 0.8)))
	_add(_lbl("Colours come from minerals you dig in the cave — each one unlocks when you first find it, and every paint job uses one of it.",
			12, Color(0.65, 0.63, 0.55)))
	# what to paint
	var who := OptionButton.new()
	who.add_item("All the brewery's pipes")
	who.set_item_metadata(0, "__pipes")
	var sel := 0
	for v in ps.paintable_vessels():
		who.add_item("Tank: %s" % String(v[1]))
		who.set_item_metadata(who.item_count - 1, String(v[0]))
		if String(v[0]) == _target:
			sel = who.item_count - 1
	who.select(sel)
	_target = String(who.get_item_metadata(sel))
	who.item_selected.connect(func(i): _target = String(who.get_item_metadata(i)); _rebuild())
	_add(who)
	var now: String = ps.pipe_paint if _target == "__pipes" else String(ps.vessel_paint.get(_target, "steel"))
	_add(_lbl("Now: %s" % String(ps.PIGMENTS[now]["name"]), 13, Color(0.85, 0.82, 0.7)))
	var grid := GridContainer.new()
	grid.columns = 2
	for pid in ps.ORDER:
		var p: Dictionary = ps.PIGMENTS[pid]
		var b := Button.new()
		b.custom_minimum_size = Vector2(260, 36)
		var ok: bool = ps.is_unlocked(pid)
		var why: String = ps.cost_block(pid)
		var m := String(p["mineral"])
		b.text = String(p["name"]) + ("" if m == "" else "  (1 %s)" % m.replace("_", " ")) if ok else "??? — not found yet"
		b.disabled = why != "" or pid == now
		b.tooltip_text = why
		var sw := StyleBoxFlat.new()
		sw.bg_color = Color(0.25, 0.26, 0.28) * Color(p["color"]) if ok else Color(0.15, 0.15, 0.16)
		b.add_theme_stylebox_override("normal", sw)
		b.pressed.connect(_paint.bind(String(pid)))
		grid.add_child(b)
	_add(grid)
	_msg = _lbl("", 12, Color(1.0, 0.75, 0.45))
	_add(_msg)

func _paint(pid: String) -> void:
	var ps = _ps()
	var why: String = ps.paint_pipes(pid) if _target == "__pipes" else ps.paint_vessel(_target, pid)
	_rebuild()
	if _msg:
		_msg.text = why if why != "" else "Painted."

func _add(n: Control) -> void:
	add_child(n)

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
