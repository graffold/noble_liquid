# cip_lines_art.gd — draws the hard pipe between cleaning pathways and vessels, flat on the
# floor, and keeps a CipHoses on each vessel whose pathway's hoses are on it.
# Art: tools/blender/build_hot_water_tank.py (pipe_*).
class_name CipLinesArt
extends Node2D

const TILE := 54.7                 # px per length of pipe
const PIC := 1.0 / 6.0             # as HotWaterTankArt

var _was := []
var _risers: Array[Node2D] = []

static func ensure(parent: Node) -> void:
	if parent.get_node_or_null("CipLinesArt") == null:
		var a := CipLinesArt.new()
		a.name = "CipLinesArt"
		a.add_to_group(CellarGear.FLAT_GROUP)
		parent.add_child(a)

func _process(_delta: float) -> void:
	for n in range(1, CipPathway.COUNT + 1):
		var on := CipLines.vessel(CipLines.hose_on(n)) if CipLines.hose_on(n) != "" else null
		if on != null and on.get_node_or_null("CipHoses%d" % n) == null and CellarGear.pathway_piece(get_tree(), n) != null:
			on.add_child(CipHoses.of(n, on))
	var now := []
	for p: Array in CipLines.pipes():
		now.append([p[0], CipLines.floor_spot(p[0]), p[1], CipLines.floor_spot(p[1])])
	if now != _was:                # laid, taken up, or something it's joined to was moved
		_was = now
		_put_up_risers()
		queue_redraw()

func _draw() -> void:
	var joints: Dictionary = {}
	for p: Array in _was:
		if p[1] == Vector2.INF or p[3] == Vector2.INF:
			continue
		var a := to_local(p[1])
		var b := to_local(p[3])
		var corner := Vector2(b.x, a.y)
		_length("x", Vector2(minf(a.x, b.x), a.y), absf(a.x - b.x))
		_length("y", Vector2(b.x, minf(a.y, b.y)), absf(a.y - b.y))
		for j in [a, corner, b]:
			joints[(j as Vector2).round()] = true
	for j: Vector2 in joints:
		var t: Texture2D = HotWaterTankArt._pic("pipe_joint")
		draw_texture_rect(t, Rect2(j - t.get_size() * PIC * 0.5, t.get_size() * PIC), false)

## A straight stretch, cut from the picture of one length.
func _length(way: String, from: Vector2, long: float) -> void:
	var t: Texture2D = HotWaterTankArt._pic("pipe_" + way)
	var size := t.get_size() * PIC
	var done := 0.0
	while done < long:
		var bit := minf(TILE, long - done)
		if way == "x":
			draw_texture_rect_region(t, Rect2(from.x + done, from.y - size.y * 0.5, bit, size.y), Rect2(0, 0, bit / PIC, t.get_height()))
		else:
			draw_texture_rect_region(t, Rect2(from.x - size.x * 0.5, from.y + done, size.x, bit), Rect2(0, 0, t.get_width(), bit / PIC))
		done += TILE

## From the floor up to the two ports of everything that's piped, in front of it.
func _put_up_risers() -> void:
	for r in _risers:
		if is_instance_valid(r):
			r.queue_free()
	_risers.clear()
	var ends := {}
	for p: Array in CipLines.pipes():
		ends[p[0]] = true
		ends[p[1]] = true
	for end: String in ends:
		var at: Node2D = CipLines.vessel(end) if end.begins_with("t") else CellarGear.pathway_piece(get_tree(), int(end.substr(1)))
		if at == null:
			continue
		var r := Node2D.new()
		r.draw.connect(_draw_riser.bind(r, at, at.to_local(CipLines.floor_spot(end))))
		at.add_child(r)
		_risers.append(r)

func _draw_riser(r: Node2D, at: Node2D, foot: Vector2) -> void:
	var up: Texture2D = HotWaterTankArt._pic("pipe_up")
	var wide := up.get_width() * PIC
	var ports: Array[Vector2] = []
	var g := {"valid": false}
	if at is CellarGear:
		ports = [at.to_local(at.outlet_global())]      # straight down past the return
	else:
		g = CipArm.geometry(at)
		ports = [g["outlet"]]
	if g["valid"]:
		ports.append(g["port"])
		var from := minf(g["port"].x, foot.x)
		var x: Texture2D = HotWaterTankArt._pic("pipe_x")
		var long := absf(g["port"].x - foot.x)
		var tall := x.get_height() * PIC
		r.draw_texture_rect_region(x, Rect2(from, foot.y - tall * 0.5, long, tall), Rect2(0, 0, minf(long / PIC, x.get_width()), x.get_height()))
	for port in ports:
		r.draw_texture_rect(up, Rect2(port.x - wide * 0.5, port.y, wide, maxf(foot.y - port.y, 0.0)), false)
