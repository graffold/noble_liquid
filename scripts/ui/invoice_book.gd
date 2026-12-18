# invoice_book.gd — the top-bound invoice pad the driver keeps on the dash.
#
# Sits small and slightly tilted in the bottom-left corner while you drive; hold
# invoice_raise (Tab / Y) to bring it up full-size to read. flip(±1) turns a page
# (invoice_prev / invoice_next: Q / E, LB / RB) — the old page lifts up over the
# red binding, or the previous one drops back down. Flipping is free; the driver
# (DeliveryRouteDriver) points the overhead arrow at whatever page is showing.
class_name InvoiceBook
extends Control

signal page_changed(index: int)

const SMALL_SCALE: float = 0.46
const RAISED_SCALE: float = 0.82
const SMALL_TILT: float = -0.035
const MARGIN := Vector2(18, 14)
const FLIP_TIME: float = 0.22
const BIND_H: float = 30.0

var pages: Array = []          # invoice dicts (InvoicePage.set_invoice)
var index: int = 0
var raised: bool = false

var _holder: Control
var _page: InvoicePage
var _flip: InvoicePage
var _flip_tween: Tween = null
var _hint: Label
var _status: String = ""

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder = Control.new()
	_holder.size = InvoicePage.PAGE
	_holder.pivot_offset = Vector2(InvoicePage.PAGE.x * 0.5, 0.0)
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	# the pad's thickness: pages underneath, offset down-right, and a soft shadow
	for i in [3, 2, 1]:
		var under := Panel.new()
		under.position = Vector2(i * 2.5, i * 4.0)
		under.size = InvoicePage.PAGE
		under.add_theme_stylebox_override("panel", _flat(InvoicePage.PAPER.darkened(0.05 * i), 0,
			Color(0, 0, 0, 0.35) if i == 3 else Color(0, 0, 0, 0), 14))
		under.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holder.add_child(under)
	_page = InvoicePage.new()
	_holder.add_child(_page)
	_flip = InvoicePage.new()
	_flip.pivot_offset = Vector2(InvoicePage.PAGE.x * 0.5, 0.0)
	_flip.visible = false
	_holder.add_child(_flip)
	var binding := Panel.new()       # the red tape binding across the top
	binding.position = Vector2(-8, -BIND_H + 6)
	binding.size = Vector2(InvoicePage.PAGE.x + 16, BIND_H + 10)
	binding.add_theme_stylebox_override("panel", _flat(Color(0.88, 0.22, 0.12), 12, Color(0, 0, 0, 0.3), 6))
	binding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.add_child(binding)
	var sheen := ColorRect.new()
	sheen.color = Color(1, 1, 1, 0.16)
	sheen.position = Vector2(4, 6)
	sheen.size = Vector2(InvoicePage.PAGE.x + 8, 8)
	sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	binding.add_child(sheen)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)
	_place(true)
	_refresh()

static func _flat(col: Color, radius: int, shadow: Color = Color(0, 0, 0, 0), shadow_size: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.shadow_color = shadow
	sb.shadow_size = shadow_size
	return sb

# ── pages ────────────────────────────────────────────────────────────────────

## Replace the pages (e.g. after a delivery stamps one). Keeps the page you're on.
func set_pages(p: Array, keep_index: int = -1) -> void:
	pages = p
	index = clampi(keep_index if keep_index >= 0 else index, 0, maxi(pages.size() - 1, 0))
	_refresh()

func current() -> Dictionary:
	return pages[index] if index < pages.size() else {}

func flip(dir: int) -> void:
	flip_to(index + dir)

func flip_to(i: int) -> void:
	if pages.is_empty():
		return
	i = clampi(i, 0, pages.size() - 1)
	if i == index:
		return
	_finish_flip()
	var forward: bool = i > index
	var old: Dictionary = current()
	index = i
	_flip.visible = true
	_flip.scale = Vector2.ONE
	if forward:
		# the old page lifts up over the binding, revealing the new one under it
		_flip.set_invoice(old)
		_page.set_invoice(current())
		_flip_tween = create_tween()
		_flip_tween.tween_property(_flip, "scale:y", 0.0, FLIP_TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		# the previous page comes back down over the current one
		_flip.set_invoice(current())
		_flip.scale.y = 0.0
		_flip_tween = create_tween()
		_flip_tween.tween_property(_flip, "scale:y", 1.0, FLIP_TIME).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_flip_tween.tween_callback(_finish_flip)
	_update_hint()
	page_changed.emit(index)

func _finish_flip() -> void:
	if _flip_tween and _flip_tween.is_valid():
		_flip_tween.kill()
	_flip_tween = null
	_flip.visible = false
	_page.set_invoice(current())

func _refresh() -> void:
	if _page == null:
		return
	_finish_flip()
	_page.set_invoice(current() if not pages.is_empty() else { "notes": "No orders on the truck for The Heights today." })
	_update_hint()

## A short line the driver sets under the page count (distance to the stop…).
func set_status(text: String) -> void:
	if text != _status:
		_status = text
		_update_hint()

func _update_hint() -> void:
	if _hint == null:
		return
	var head: String = "Invoice %d of %d" % [index + 1, pages.size()] if not pages.is_empty() else "Invoice book"
	_hint.text = "%s%s\n◀ Q/LB   E/RB ▶   hold Tab/Y: read   G/Back: GPS" % [head, ("   ·   " + _status) if _status != "" else ""]

# ── small ⇄ raised ───────────────────────────────────────────────────────────

func set_raised(on: bool) -> void:
	if on == raised:
		return
	raised = on
	_place(false)

func _place(instant: bool) -> void:
	var vp: Vector2 = get_viewport_rect().size
	var s: float = RAISED_SCALE * minf(1.0, vp.y / 720.0) if raised else SMALL_SCALE * minf(1.0, vp.y / 720.0)
	var page_sz: Vector2 = InvoicePage.PAGE * s
	var pos: Vector2
	if raised:
		# held up near the top, clear of the date/time strip along the bottom
		pos = Vector2((vp.x - page_sz.x) * 0.5, 14.0 + BIND_H * s)
	else:
		pos = Vector2(MARGIN.x, vp.y - page_sz.y - MARGIN.y)
	# the holder scales about its top-centre pivot, so offset the position by it
	var target_pos: Vector2 = pos - _holder.pivot_offset * (1.0 - s)
	var rot: float = 0.0 if raised else SMALL_TILT
	_hint.position = Vector2(MARGIN.x, pos.y - BIND_H * s - 46)
	_hint.visible = not raised
	if instant:
		_holder.scale = Vector2(s, s)
		_holder.position = target_pos
		_holder.rotation = rot
		return
	var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_holder, "scale", Vector2(s, s), 0.18)
	tw.tween_property(_holder, "position", target_pos, 0.18)
	tw.tween_property(_holder, "rotation", rot, 0.18)
