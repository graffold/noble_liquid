# cip_hoses.gd — a cleaning pathway's two hoses, lying between it and the vessel they're on,
# clean or no clean. Child of the vessel; CipLinesArt puts it there, and it goes when the
# hoses do. The hanging and the flow are CipTankFx's.
class_name CipHoses
extends CipTankFx

const SETTLE := 3.0                # seconds the hoses swing before they lie still

var _n := 0
var _swing := SETTLE
var _ends := []

static func of(n: int, on: Node2D) -> CipHoses:
	var h := CipHoses.new()
	h.name = "CipHoses%d" % n
	h._n = n
	h.tank = on
	return h

func _process(delta: float) -> void:
	var piece := CellarGear.pathway_piece(get_tree(), _n)
	if piece == null or CipLines.hose_on(_n) != CipLines.end_of(tank):
		queue_free()
		return
	var ends := [piece.global_position, tank.global_position]
	if ends != _ends:
		_ends = ends
		_swing = SETTLE
	_dt = delta if _swing > 0.0 else 0.0
	_swing -= delta
	if _swing > -delta or _running():
		_t += delta
		queue_redraw()

func _draw() -> void:
	var piece := CellarGear.pathway_piece(get_tree(), _n)
	if piece != null:
		_draw_hoses_to(to_local(piece.outlet_global()), to_local(piece.inlet_global()), to_local(piece.global_position).y)

func _phase() -> String:
	for c: Dictionary in get_node("/root/CipSupplies").active_cips.values():
		if int(c.get("path", 0)) == _n:
			return str(c.get("phase", ""))
	return ""
