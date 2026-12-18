# pallet_packing_screen.gd  (class_name PalletPackingScreen)
# ─────────────────────────────────────────────────────────────────────────────
# The pallet-loading puzzle. Pick items from inventory, drag them onto the
# 48"x40" deck (kegs = circles/cylinders, cases = rectangles), no overlaps. Where
# you put the weight sets the center-of-mass shown live, which drives the van's
# handling. Confirm hands back a PalletPack.
#
#   var scr = PalletPackingScreen.new()
#   scr.setup({"keg_half_full": 8, "can_case_full": 30, ...})   # inventory
#   host.add_child(scr)
#   scr.confirmed.connect(func(pack): ...)
# ─────────────────────────────────────────────────────────────────────────────
extends Control
class_name PalletPackingScreen

const DB := preload("res://scripts/data/delivery_cargo_database.gd")
const SCALE : float = 12.0   # px per inch

signal confirmed(pack)
signal cancelled()

var pack := PalletPack.new()
var available : Dictionary = {}          # cargo_var -> count left to place
var _deck_origin := Vector2(90, 130)
var _selected = null
var _drag : bool = false
var _drag_off := Vector2.ZERO
var _info : Label = null
var _confirm : Button = null
var _palette_lbls : Dictionary = {}
var _dbg : Label = null


func setup(avail: Dictionary) -> void:
	available = avail.duplicate()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if available.is_empty():
		available = {"keg_half_full": 8, "keg_sixth_full": 20, "can_case_full": 30, "bottle_case_full": 20}
	_build_ui()
	queue_redraw()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.05, 0.99)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE   # let deck drags reach _gui_input
	add_child(bg)

	var title := Label.new()
	title.text = "LOAD THE PALLET"
	title.position = Vector2(90, 60)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size", 28)
	add_child(title)

	var dw : float = DB.DECK_W_IN * SCALE
	var dh : float = DB.DECK_D_IN * SCALE
	# orientation labels around the deck
	_edge_label("FRONT  (toward cab)", Vector2(_deck_origin.x + dw * 0.5 - 70, _deck_origin.y - 26))
	_edge_label("BACK", Vector2(_deck_origin.x + dw * 0.5 - 16, _deck_origin.y + dh + 6))
	_edge_label("L", Vector2(_deck_origin.x - 18, _deck_origin.y + dh * 0.5))
	_edge_label("R", Vector2(_deck_origin.x + dw + 8, _deck_origin.y + dh * 0.5))

	# palette (inventory) on the right
	var px : float = _deck_origin.x + dw + 70
	var py : float = _deck_origin.y
	var head := Label.new()
	head.text = "INVENTORY  (click to add)"
	head.position = Vector2(px, py - 32)
	add_child(head)
	for cv in ["keg_half_full", "keg_sixth_full", "can_case_full", "bottle_case_full"]:
		var s = DB.find(cv)
		var b := Button.new()
		b.text = s.display_name
		b.position = Vector2(px, py)
		b.custom_minimum_size = Vector2(210, 40)
		b.pressed.connect(_add.bind(cv))
		add_child(b)
		var cnt := Label.new()
		cnt.position = Vector2(px + 222, py + 8)
		add_child(cnt)
		_palette_lbls[cv] = cnt
		py += 50

	_info = Label.new()
	_info.position = Vector2(px, py + 24)
	_info.add_theme_font_size_override("font_size", 16)
	add_child(_info)

	_confirm = Button.new()
	_confirm.text = "Confirm Load"
	_confirm.position = Vector2(px, py + 150)
	_confirm.custom_minimum_size = Vector2(210, 46)
	_confirm.pressed.connect(_on_confirm)
	add_child(_confirm)

	var clr := Button.new()
	clr.text = "Clear"
	clr.position = Vector2(px, py + 204)
	clr.custom_minimum_size = Vector2(100, 40)
	clr.pressed.connect(_clear)
	add_child(clr)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.position = Vector2(px + 110, py + 204)
	cancel.custom_minimum_size = Vector2(100, 40)
	cancel.pressed.connect(func(): cancelled.emit(); queue_free())
	add_child(cancel)

	var hint := Label.new()
	hint.text = "drag to place  ·  R = rotate a case  ·  right-click / Delete = remove"
	hint.position = Vector2(_deck_origin.x, _deck_origin.y + dh + 30)
	hint.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	add_child(hint)
	_refresh()


func _edge_label(text: String, pos: Vector2) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	add_child(l)


# ── drawing ──────────────────────────────────────────────────────────────────

func _draw() -> void:
	var org := _deck_origin
	var w : float = DB.DECK_W_IN * SCALE
	var h : float = DB.DECK_D_IN * SCALE
	var oh : float = PalletPack.OVERHANG_IN * SCALE
	# the load area (deck + allowed overhang) — kegs may hang out to here
	draw_rect(Rect2(org - Vector2(oh, oh), Vector2(w + 2.0 * oh, h + 2.0 * oh)), Color(0.20, 0.17, 0.12))
	draw_rect(Rect2(org - Vector2(oh, oh), Vector2(w + 2.0 * oh, h + 2.0 * oh)), Color(0.35, 0.30, 0.20), false, 1.5)
	draw_rect(Rect2(org, Vector2(w, h)), Color(0.40, 0.28, 0.16))          # pallet deck
	draw_rect(Rect2(org, Vector2(w, h)), Color(0.62, 0.46, 0.26), false, 3.0)

	for it in pack.items:
		var s = DB.find(it.cargo_var)
		if s == null:
			continue
		var p : Vector2 = org + it.pos * SCALE
		var valid : bool = pack.item_valid(it)
		var col : Color = s.color
		if it == _selected:
			col = col.lightened(0.25)
		var edge : Color = Color(0.9, 0.15, 0.1) if not valid else Color(0, 0, 0, 0.55)
		if s.shape == "circle":
			var r : float = s.radius_in() * SCALE
			draw_circle(p, r, col)
			draw_arc(p, r, 0.0, TAU, 40, edge, 2.5)
		else:
			var e : Vector2 = pack._rect_ext(it) * SCALE
			draw_rect(Rect2(p - e, e * 2.0), col)
			draw_rect(Rect2(p - e, e * 2.0), edge, false, 2.5)

	# deck centre + live centre-of-mass
	var center : Vector2 = org + Vector2(w * 0.5, h * 0.5)
	draw_circle(center, 4.0, Color(1, 1, 1, 0.5))
	var com = pack.center_of_mass()
	if com["weight"] > 0.0:
		var cpos : Vector2 = org + Vector2(
			(0.5 + com["x_bias"] * 0.5) * w,
			(0.5 + com["y_bias"] * 0.5) * h)
		draw_line(center, cpos, Color(1, 0.8, 0.2), 2.0)
		draw_circle(cpos, 7.0, Color(1, 0.55, 0.1))


# ── input ────────────────────────────────────────────────────────────────────

func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var inches : Vector2 = (e.position - _deck_origin) / SCALE
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				var it = _item_at(inches)
				if it:
					_selected = it
					_drag = true
					_drag_off = inches - it.pos
					queue_redraw()
			else:
				_drag = false
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			var it2 = _item_at(inches)
			if it2:
				_remove(it2)
	elif e is InputEventMouseMotion:
		if _drag and _selected:
			_selected.pos = (e.position - _deck_origin) / SCALE - _drag_off
			_refresh()
			queue_redraw()
	elif e is InputEventKey and e.pressed and not e.echo and _selected != null:
		var s = DB.find(_selected.cargo_var)
		if e.keycode == KEY_R and s and s.shape == "rect":
			_selected.rot90 = not _selected.rot90
			_refresh(); queue_redraw()
		elif e.keycode == KEY_DELETE:
			_remove(_selected)
			_selected = null
	elif e is InputEventJoypadButton and e.pressed and _selected != null:
		# Controller: X rotates, Y removes the selected item.
		var s = DB.find(_selected.cargo_var)
		if e.button_index == JOY_BUTTON_X and s and s.shape == "rect":
			_selected.rot90 = not _selected.rot90
			_refresh(); queue_redraw()
		elif e.button_index == JOY_BUTTON_Y:
			_remove(_selected)
			_selected = null


func _item_at(inches: Vector2):
	for i in range(pack.items.size() - 1, -1, -1):
		var it = pack.items[i]
		var s = DB.find(it.cargo_var)
		if s == null:
			continue
		if s.shape == "circle":
			if inches.distance_to(it.pos) <= s.radius_in():
				return it
		else:
			var ex = pack._rect_ext(it)
			if absf(inches.x - it.pos.x) <= ex.x and absf(inches.y - it.pos.y) <= ex.y:
				return it
	return null


# ── actions ──────────────────────────────────────────────────────────────────

func _add(cargo_var: String) -> void:
	if int(available.get(cargo_var, 0)) <= 0:
		return
	var spawn := Vector2(DB.DECK_W_IN * 0.5, DB.DECK_D_IN * 0.5) \
		+ Vector2(randf_range(-7, 7), randf_range(-7, 7))
	_selected = pack.add_free(cargo_var, spawn)
	available[cargo_var] = int(available[cargo_var]) - 1
	_refresh(); queue_redraw()

func _remove(it) -> void:
	available[it.cargo_var] = int(available.get(it.cargo_var, 0)) + 1
	pack.remove(it)
	if _selected == it:
		_selected = null
	_refresh(); queue_redraw()

func _clear() -> void:
	for it in pack.items:
		available[it.cargo_var] = int(available.get(it.cargo_var, 0)) + 1
	pack.clear()
	_selected = null
	_refresh(); queue_redraw()

func _on_confirm() -> void:
	if pack.is_valid() and pack.items.size() > 0:
		confirmed.emit(pack)
		queue_free()


func _refresh() -> void:
	for cv in _palette_lbls:
		_palette_lbls[cv].text = "x %d" % int(available.get(cv, 0))
	var com = pack.center_of_mass()
	var bal : float = Vector2(com["x_bias"], com["y_bias"]).length()
	var ok : bool = pack.is_valid() and pack.items.size() > 0
	_info.text = "Weight: %.0f lb\nDeck used: %.0f%%\nBalance: %.2f  (0 = centered)\n%s" % [
		pack.total_weight(), pack.fill_fraction() * 100.0, bal,
		"Ready to load" if ok else "resolve red overlaps / add items"]
	if _confirm:
		_confirm.disabled = not ok
