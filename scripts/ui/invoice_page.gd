# invoice_page.gd — one page of the delivery invoice book (InvoiceBook).
#
# Drawn like a carbonless duplicate pad: blue printed form (Invoice title, Date
# box, From / To box, Quantity · Description · Unit Price · Amount table, Notes,
# Sub-total / Tax / TOTAL), the red page number top right, and everything the
# brewer fills in written in pen (Caveat, a handwriting font — OFL, see
# assets/fonts/Caveat_OFL.txt). A delivered page turns pink and gets a red DELIVERED stamp.
#
# set_invoice({ no, date, from, to, area, lines: [{qty, desc, unit, amount}],
#               notes, delivered, stamp, late })
class_name InvoicePage
extends Control

const PAGE := Vector2(520, 760)
const PAPER := Color(0.985, 0.975, 0.94)
const PAPER_DONE := Color(1.0, 0.84, 0.89)     # a delivered ticket is the pink copy
const BLUE := Color(0.16, 0.33, 0.74)
const SHADE := Color(0.80, 0.87, 0.96)
const RED := Color(0.86, 0.13, 0.22)
const INK := Color(0.09, 0.11, 0.30)
const ROWS := 8
# table columns (x): quantity | description | unit $ | ¢ | amount $ | ¢
const COL := [14.0, 84.0, 322.0, 384.0, 412.0, 478.0, 506.0]
const TABLE_TOP := 278.0
const HEAD_H := 26.0
const ROW_H := 38.0

static var _hand_font: Font = null
static var _print_font: Font = null
static var _bold_font: Font = null
static var _title_font: Font = null
static var _num_font: Font = null
static var _logo: Texture2D = null
## The player's own brewery logo (GameManager.brewery_logo), rasterized once; falls back to _logo.
static var _brewery_logo: Texture2D = null
static var _brewery_logo_hash: int = 0

var invoice: Dictionary = {}

func _init() -> void:
	custom_minimum_size = PAGE
	size = PAGE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_fonts()

static func _load_fonts() -> void:
	if _hand_font != null:
		return
	_hand_font = load("res://assets/fonts/Caveat.ttf")
	var pf := SystemFont.new()
	pf.font_names = PackedStringArray(["Arial", "Helvetica", "Liberation Sans", "sans-serif"])
	_print_font = pf
	var bf := SystemFont.new()
	bf.font_names = pf.font_names
	bf.font_weight = 700
	_bold_font = bf
	var tf := SystemFont.new()
	tf.font_names = PackedStringArray(["Georgia", "Times New Roman", "Liberation Serif", "serif"])
	tf.font_weight = 700
	_title_font = tf
	var nf := SystemFont.new()
	nf.font_names = PackedStringArray(["Courier New", "Consolas", "Liberation Mono", "monospace"])
	nf.font_weight = 700
	_num_font = nf
	_logo = load("res://assets/branding/logo.svg")

func set_invoice(d: Dictionary) -> void:
	invoice = d
	queue_redraw()
	_ensure_brewery_logo()

func _ensure_brewery_logo() -> void:
	var gm = Engine.get_main_loop().root.get_node_or_null("/root/GameManager") if Engine.get_main_loop() else null
	if gm == null or (gm.brewery_logo.get("elements", []) as Array).is_empty():
		return
	var h: int = gm.brewery_logo.hash()
	if h == _brewery_logo_hash:
		return
	_brewery_logo_hash = h
	var tex = await LiveryLogoLibrary.rasterize(gm.brewery_logo)
	if tex != null:
		_brewery_logo = tex
		if is_instance_valid(self):
			queue_redraw()

# ── drawing ──────────────────────────────────────────────────────────────────

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, PAGE), PAPER_DONE if bool(invoice.get("delivered", false)) else PAPER)
	_draw_header()
	_draw_from_to()
	_draw_table()
	_draw_totals()
	if bool(invoice.get("delivered", false)):
		_draw_stamp()

func _box(r: Rect2, fill: Color = Color(0, 0, 0, 0), radius: int = 10) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = BLUE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	draw_style_box(sb, r)

func _label(text: String, pos: Vector2, fsize: int = 12, bold: bool = false, w: float = -1.0,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, col: Color = BLUE) -> void:
	draw_string(_bold_font if bold else _print_font, pos, text, align, w, fsize, col)

## Pen writing: a hair of tilt + drift per item so it doesn't look typeset, and it
## shrinks to fit its space.
func _hand(text: String, pos: Vector2, fsize: int, w: float = -1.0,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, col: Color = INK) -> void:
	if text == "":
		return
	if w > 0.0:
		while fsize > 14 and _hand_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > w:
			fsize -= 1
	var h: int = hash(text + str(invoice.get("no", 0)) + str(pos))
	var tilt: float = float((h & 0xff) - 128) / 128.0 * 0.025
	var drift := Vector2(float(((h >> 8) & 0xff) - 128) / 128.0 * 1.5, float(((h >> 16) & 0xff) - 128) / 128.0 * 1.2)
	draw_set_transform(pos + drift, tilt, Vector2.ONE)
	draw_string(_hand_font, Vector2.ZERO, text, align, w, fsize, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_header() -> void:
	draw_string(_title_font, Vector2(24, 80), "Invoice", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, BLUE)
	_box(Rect2(196, 44, 170, 42), Color(SHADE, 0.35))
	_label("Date:", Vector2(203, 57), 11)
	_hand(str(invoice.get("date", "")), Vector2(212, 80), 24, 150.0)
	if invoice.has("no"):
		# right-aligned in a 130 px box ending at x 500 (draw_string's x is the box's left edge)
		draw_string(_num_font, Vector2(370, 78), "%05d" % int(invoice["no"]), HORIZONTAL_ALIGNMENT_RIGHT, 130, 30, RED)

func _draw_from_to() -> void:
	var r := Rect2(18, 98, 484, 170)
	_box(r)
	_label("From:", Vector2(26, 112), 11)
	var logo: Texture2D = _brewery_logo if _brewery_logo != null else _logo
	if logo:
		draw_texture_rect(logo, Rect2(28, 116, 36, 36), false)
	var brewery: String = str(invoice.get("from", "Liquid Bliss"))
	if brewery.to_lower().find("brew") < 0:
		brewery += " Brewing Co."
	var bsize := 22
	while bsize > 13 and _bold_font.get_string_size(brewery, HORIZONTAL_ALIGNMENT_LEFT, -1, bsize).x > 400:
		bsize -= 1
	draw_string(_bold_font, Vector2(72, 136), brewery, HORIZONTAL_ALIGNMENT_LEFT, -1, bsize, BLUE)
	_label("Brewery & Taproom  ·  Maple Meadows", Vector2(72, 150), 10)
	draw_line(Vector2(18, 156), Vector2(502, 156), BLUE, 1.5)
	draw_line(Vector2(262, 156), Vector2(262, 184), BLUE, 1.5)
	_label("Phone: (555) 014-2337", Vector2(26, 175), 11)
	_label("Brewer's Permit No.:", Vector2(268, 175), 11)
	_label("BR-MM-04271", Vector2(390, 175), 11, true)
	draw_line(Vector2(18, 184), Vector2(502, 184), BLUE, 2.0)
	_label("To:", Vector2(26, 198), 11)
	_hand(str(invoice.get("to", "")), Vector2(56, 220), 34, 430.0)
	draw_line(Vector2(26, 228), Vector2(494, 228), Color(BLUE, 0.6), 1.0)
	_hand(str(invoice.get("area", "")), Vector2(34, 256), 25, 456.0)

func _draw_table() -> void:
	var bottom: float = TABLE_TOP + HEAD_H + ROWS * ROW_H
	var r := Rect2(COL[0], TABLE_TOP, COL[6] - COL[0], bottom - TABLE_TOP)
	var sb := StyleBoxFlat.new()
	sb.bg_color = SHADE
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	draw_style_box(sb, Rect2(r.position, Vector2(r.size.x, HEAD_H)))
	_box(r)
	draw_line(Vector2(COL[0], TABLE_TOP + HEAD_H), Vector2(COL[6], TABLE_TOP + HEAD_H), BLUE, 2.0)
	for c in [1, 2, 4]:
		draw_line(Vector2(COL[c], TABLE_TOP), Vector2(COL[c], bottom), BLUE, 1.5)
	for c in [3, 5]:      # the cents columns start under the header
		draw_line(Vector2(COL[c], TABLE_TOP + HEAD_H), Vector2(COL[c], bottom), BLUE, 1.0)
	for i in range(1, ROWS):
		var y: float = TABLE_TOP + HEAD_H + i * ROW_H
		draw_line(Vector2(COL[0], y), Vector2(COL[6], y), Color(BLUE, 0.75), 1.0)
	var hy: float = TABLE_TOP + 18
	_label("Quantity", Vector2(COL[0], hy), 12, false, COL[1] - COL[0], HORIZONTAL_ALIGNMENT_CENTER)
	_label("Description", Vector2(COL[1], hy), 12, false, COL[2] - COL[1], HORIZONTAL_ALIGNMENT_CENTER)
	_label("Unit Price", Vector2(COL[2], hy), 12, false, COL[4] - COL[2], HORIZONTAL_ALIGNMENT_CENTER)
	_label("Amount", Vector2(COL[4], hy), 12, false, COL[6] - COL[4], HORIZONTAL_ALIGNMENT_CENTER)
	var lines: Array = invoice.get("lines", [])
	for i in mini(lines.size(), ROWS):
		var l: Dictionary = lines[i]
		var y: float = TABLE_TOP + HEAD_H + (i + 1) * ROW_H - 9
		_hand(str(int(l["qty"])), Vector2(COL[0], y), 30, COL[1] - COL[0], HORIZONTAL_ALIGNMENT_CENTER)
		_hand(str(l["desc"]), Vector2(COL[1] + 6, y), 25, COL[2] - COL[1] - 10)
		_money(float(l["unit"]), 2, y)
		_money(float(l["amount"]), 4, y)
	if lines.is_empty():
		_hand("— no order —", Vector2(COL[1] + 6, TABLE_TOP + HEAD_H + ROW_H - 9), 25)

## Dollars right-aligned in the column, cents in the little column after it.
func _money(v: float, col: int, y: float, fsize: int = 26) -> void:
	var cents: int = int(round(v * 100.0))
	_hand(_commas(cents / 100), Vector2(COL[col], y), fsize, COL[col + 1] - COL[col] - 6, HORIZONTAL_ALIGNMENT_RIGHT)
	_hand("%02d" % (cents % 100), Vector2(COL[col + 1], y), fsize - 4, COL[col + 2] - COL[col + 1], HORIZONTAL_ALIGNMENT_CENTER)

static func _commas(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out

func _draw_totals() -> void:
	var top: float = TABLE_TOP + HEAD_H + ROWS * ROW_H + 12
	var notes := Rect2(14, top, 300, 752 - top)
	_box(notes)
	_label("Notes:", Vector2(22, top + 16), 12)
	var n: String = str(invoice.get("notes", ""))
	if n != "":
		draw_set_transform(Vector2(24, top + 42), -0.012, Vector2.ONE)
		draw_multiline_string(_hand_font, Vector2.ZERO, n, HORIZONTAL_ALIGNMENT_LEFT, 280, 21, 3, INK)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var tr := Rect2(322, top, 184, 752 - top)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(SHADE, 0.6)
	sb.set_corner_radius_all(10)
	draw_style_box(sb, tr)
	_box(tr)
	var rh: float = tr.size.y / 3.0
	draw_line(Vector2(392, top), Vector2(392, tr.end.y), BLUE, 1.5)
	draw_line(Vector2(COL[5], top), Vector2(COL[5], tr.end.y), BLUE, 1.0)
	for i in [1, 2]:
		draw_line(Vector2(322, top + rh * i), Vector2(506, top + rh * i), BLUE, 1.5)
	var sub := 0.0
	for l in invoice.get("lines", []):
		sub += float(l["amount"])
	var labels := ["Sub-total", "Tax", "TOTAL"]
	for i in 3:
		var y: float = top + rh * i + rh * 0.5 + 6
		_label(labels[i], Vector2(326, y), 15 if i == 2 else 13, i == 2)
		_label("$", Vector2(398, y), 15, i == 2)
	if invoice.get("lines", []).is_empty():
		return
	var cents: int = int(round(sub * 100.0))
	for i in [0, 2]:      # sub-total and total are the same: wholesale to a retailer is tax-free (resale)
		var y: float = top + rh * i + rh * 0.5 + 9
		_hand(_commas(cents / 100), Vector2(410, y), 28 if i == 2 else 26, COL[5] - 416, HORIZONTAL_ALIGNMENT_RIGHT)
		_hand("%02d" % (cents % 100), Vector2(COL[5], y), 22, COL[6] - COL[5], HORIZONTAL_ALIGNMENT_CENTER)
	_hand("resale", Vector2(410, top + rh * 1.5 + 9), 22, COL[5] - 416, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_stamp() -> void:
	var c := Vector2(262, 470)
	draw_set_transform(c, -0.26, Vector2.ONE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(RED, 0.78)
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, Rect2(-170, -52, 340, 104))
	draw_string(_title_font, Vector2(-170, 8), "DELIVERED", HORIZONTAL_ALIGNMENT_CENTER, 340, 50, Color(RED, 0.78))
	draw_string(_bold_font, Vector2(-170, 38), str(invoice.get("stamp", "")), HORIZONTAL_ALIGNMENT_CENTER, 340, 17, Color(RED, 0.78))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
