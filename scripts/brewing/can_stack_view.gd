extends Node2D
## Pallet of bulk EMPTY CANS (10 layers) — the storage room's empties-pallet look,
## attached by Pallet to any pallet holding empty_cans_bulk (line START pads too).
const LAYERS    : int   = 10
const LAYER_H   : float = 2.5
const PW        : float = 56.0
const PD        : float = 82.0
const CAN_RAD   : float = 2.0
const CAN_SP    : float = 4.5
const MAX_QTY   : int   = 7800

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
	# fill=1.0 → cutoff at very top (nothing removed)
	# fill=0.0 → cutoff at very bottom (all removed)
	var cutoff_y : float = PD * 0.5 - PD * fill

	var total_shift : float = (LAYERS - 1) * LAYER_H
	var layer_h     : float = PD - total_shift

	for layer in range(LAYERS):
		var y_off      : float = (LAYERS - 1 - layer) * LAYER_H
		var rect_top   : float = -PD * 0.5 + y_off
		var rect_bot   : float = rect_top + layer_h
		var draw_top   : float = maxf(rect_top, cutoff_y)
		if draw_top >= rect_bot:
			continue
		var t     : float = float(layer) / float(LAYERS - 1)
		var shade : float = lerp(0.55, 0.82, t)
		draw_rect(Rect2(-PW * 0.5, draw_top, PW, rect_bot - draw_top),
				  Color(shade * 0.92, shade * 0.92, shade, 1.0))

	# Can tops on the topmost visible layer only
	var cols : int = int(PW / CAN_SP)
	var rows : int = int(layer_h / CAN_SP)
	var x0   : float = -PW * 0.5 + CAN_RAD + 0.5
	var y0   : float = -PD * 0.5 + CAN_RAD + 0.5
	for row in range(rows):
		var cy : float = y0 + row * CAN_SP
		if cy < cutoff_y:
			continue   # row consumed from north
		for col in range(cols):
			var cx : float = x0 + col * CAN_SP
			draw_circle(Vector2(cx, cy), CAN_RAD,        Color(0.75, 0.75, 0.80, 1.0))
			draw_circle(Vector2(cx, cy), CAN_RAD * 0.45, Color(0.48, 0.48, 0.52, 1.0))

	# Shadow at the consumption line so the boundary reads clearly
	if cutoff_y > -PD * 0.5:
		draw_rect(Rect2(-PW * 0.5, cutoff_y, PW, 2.5), Color(0.0, 0.0, 0.0, 0.28))

