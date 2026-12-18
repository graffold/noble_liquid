# pints_ready_hud.gd
# Small taproom HUD (top-center) showing how many poured pints are sitting on the
# bar ready to serve, out of the bar's staging capacity. Built programmatically
# and parented under TaproomSystems, so it appears on open and frees on close.
extends CanvasLayer

var _count_label: Label
var _icons_box: HBoxContainer

const PINT_READY: Color = Color(0.93, 0.62, 0.13)   # amber = a full pint
const PINT_EMPTY: Color = Color(1, 1, 1, 0.12)       # empty staging slot

func _ready() -> void:
	layer = 50
	_build()
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_signal("orders_changed"):
		om.orders_changed.connect(_refresh)
	_refresh()

func _build() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -130
	panel.offset_right = 130
	# Bottom-centre (above the tap readout): the taps hug the top wall, and a
	# top-centre panel sat right over the tap handles whenever you were behind the bar.
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_top = -192
	panel.offset_bottom = -134
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 13)
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_count_label)

	_icons_box = HBoxContainer.new()
	_icons_box.add_theme_constant_override("separation", 3)
	_icons_box.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(_icons_box)
	# (user 12-08) movable + resizable during service; grows up from its bottom edge
	HudGrip.attach(self, panel, "pints_ready", Vector2(0.5, 1.0))

func _refresh() -> void:
	if _count_label == null:
		return
	var om := get_node_or_null("/root/OrderManager")
	var ready: int = int(om.staged_count()) if om and om.has_method("staged_count") else 0
	var cap: int = int(om.bar_capacity()) if om and om.has_method("bar_capacity") else 5
	var pints: Array = om.staged_pints() if om and om.has_method("staged_pints") else []

	_count_label.text = "🍺  Pints ready for service:  %d / %d" % [ready, cap]
	var col: Color = Color(0.6, 0.6, 0.6)
	if ready >= cap and cap > 0:
		col = Color(1.0, 0.55, 0.3)   # bar full — go serve!
	elif ready > 0:
		col = Color(0.5, 0.95, 0.5)
	_count_label.add_theme_color_override("font_color", col)

	# Rebuild the row of pint icons — each ready pint shows its beer's BRAND colour
	# so the player can tell which beer is already poured; empty slots stay faint.
	for c in _icons_box.get_children():
		c.queue_free()
	for i in range(cap):
		var pint := ColorRect.new()
		pint.custom_minimum_size = Vector2(12, 18)
		if i < ready:
			pint.color = _brand_of(pints[i]) if i < pints.size() else PINT_READY
		else:
			pint.color = PINT_EMPTY
		_icons_box.add_child(pint)

## The brand colour of a staged pint (label_color, stored as an html hex string).
func _brand_of(pint: Dictionary) -> Color:
	var lc = pint.get("label_color", "")
	if lc is Color:
		return lc
	if typeof(lc) == TYPE_STRING and str(lc) != "":
		return Color(str(lc))
	return PINT_READY
