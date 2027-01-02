# cip_hose.gd — a cleaning pathway's supply or return hose, lying between it and the vessel
# it's on, clean or no clean. Child of the vessel; CipLinesArt puts it there, and it goes when
# the hose does. The hanging and the flow are CipTankFx's.
class_name CipHose
extends CipTankFx

const SETTLE := 3.0                # seconds the hose swings before it lies still

var _n := 0
var _line := "out"
var _swing := SETTLE
var _ends := []

static func name_for(n: int, line: String) -> String:
	return "CipHose_%s%d" % [line, n]

static func of(n: int, line: String, on: Node2D) -> CipHose:
	var h := CipHose.new()
	h.name = name_for(n, line)
	h._n = n
	h._line = line
	h.tank = on
	return h

func _process(delta: float) -> void:
	var piece := CellarGear.pathway_piece(get_tree(), _n)
	if piece == null or CipLines.hose_on(_n, _line) != CipLines.end_of(tank):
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
		_draw_hoses_to(to_local(piece.outlet_global()), to_local(piece.inlet_global()), to_local(piece.global_position).y, [_line])

func _phase() -> String:
	for c: Dictionary in get_node("/root/CipSupplies").active_cips.values():
		if int(c.get("path", 0)) == _n:
			return str(c.get("phase", ""))
	return ""
