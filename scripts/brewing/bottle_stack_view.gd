extends Node2D
## Pallet of bulk EMPTY BOTTLES (5 layers, hex-packed) — the storage room's look,
## attached by Pallet to any pallet holding empty_bottles_bulk (line START pads too).
const LAYERS   : int   = 5
const LAYER_H  : float = 3.5
const PW       : float = 56.0
const PD       : float = 82.0
const BTL_RAD  : float = 2.5
const BTL_SP   : float = 5.5
const MAX_QTY  : int   = 2280

var _last_qty: int = -1

func _ready() -> void:
	z_index = 1

func _process(_delta: float) -> void:
	var pal = get_parent()
	if pal == null:
		return
	var qty := int(pal.cargo_qty) if "cargo_qty" in pal else MAX_QTY
	if qty != _last_qty:
		_last_qty = qty
		queue_redraw()

func _draw() -> void:
	var pal = get_parent()
	var qty := MAX_QTY
	if pal and "cargo_qty" in pal:
		qty = int(pal.cargo_qty)
	var fill := clampf(float(qty) / float(MAX_QTY), 0.0, 1.0)
	if fill <= 0.0:
		return

	# Rows consumed from north (top). cutoff_y moves south as pallet empties.
	var cutoff_y : float = PD * 0.5 - PD * fill

	var total_shift : float = (LAYERS - 1) * LAYER_H
	var layer_h     : float = PD - total_shift

	for layer in range(LAYERS):
		var y_off    : float = (LAYERS - 1 - layer) * LAYER_H
		var rect_top : float = -PD * 0.5 + y_off
		var rect_bot : float = rect_top + layer_h
		var draw_top : float = maxf(rect_top, cutoff_y)
		if draw_top >= rect_bot:
			continue
		var t     : float = float(layer) / float(LAYERS - 1)
		var shade : float = lerp(0.28, 0.55, t)
		draw_rect(Rect2(-PW * 0.5, draw_top, PW, rect_bot - draw_top),
				  Color(shade * 0.90, shade * 0.55, shade * 0.18, 1.0))

	# Bottle tops on the visible portion only
	var cols : int = int(PW / BTL_SP)
	var rows : int = int(layer_h / BTL_SP)
	var x0   : float = -PW * 0.5 + BTL_RAD + 0.5
	var y0   : float = -PD * 0.5 + BTL_RAD + 0.5
	for row in range(rows):
		var cy      : float = y0 + row * BTL_SP
		if cy < cutoff_y:
			continue   # row consumed from north
		var x_shift : float = BTL_SP * 0.5 if (row % 2 == 1) else 0.0
		for col in range(cols):
			var cx : float = x0 + col * BTL_SP + x_shift
			draw_circle(Vector2(cx, cy), BTL_RAD,        Color(0.55, 0.30, 0.08, 1.0))
			draw_circle(Vector2(cx, cy), BTL_RAD * 0.55, Color(0.30, 0.15, 0.04, 1.0))
			draw_circle(Vector2(cx, cy), BTL_RAD * 0.28, Color(0.80, 0.70, 0.20, 1.0))

	# Shadow at the consumption line
	if cutoff_y > -PD * 0.5:
		draw_rect(Rect2(-PW * 0.5, cutoff_y, PW, 2.5), Color(0.0, 0.0, 0.0, 0.28))
