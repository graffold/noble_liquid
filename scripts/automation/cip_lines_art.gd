# cip_lines_art.gd — draws the supply and return loops of hard pipe between cleaning pathways
# and vessels, flat on the floor, and keeps a CipHose on each vessel a pathway's hose is on.
# Art: tools/blender/build_hot_water_tank.py (pipe_*): green is supply, orange is return.
class_name CipLinesArt
extends Node2D

const TILE := 54.7                 # px per length of pipe
const PIC := 1.0 / 6.0             # as HotWaterTankArt
const VALVE_DOWN := 18.0           # px from a port to the middle of its valve's picture

var _was := []
var _risers: Array[Node2D] = []

static func ensure(parent: Node) -> void:
	if parent.get_node_or_null("CipLinesArt") == null:
		var a := CipLinesArt.new()
		a.name = "CipLinesArt"
		a.add_to_group(CellarGear.FLAT_GROUP)
		parent.add_child(a)

func _process(_delta: float) -> void:
	for n: int in get_node("/root/TankAutomation").numbers():
		for line: String in CipLines.LINES:
			var end := CipLines.hose_on(n, line)
			var on := CipLines.vessel(end) if end != "" else null
			if on != null and on.get_node_or_null(CipHose.name_for(n, line)) == null and CellarGear.pathway_piece(get_tree(), n) != null:
				on.add_child(CipHose.of(n, line, on))
	var now := []
	for p: Array in CipLines.pipes():
		now.append([p[3], CipLines.floor_spot(p[0], p[3]), CipLines.floor_spot(p[1], p[3]), _valve_pic(p[0], p[3]), _valve_pic(p[1], p[3])])
	if now != _was:                # laid, taken up, or something it's joined to was moved
		_was = now
		_put_up_risers()
		queue_redraw()

func _draw() -> void:
	for line: String in ["back", "out"]:
		var joints: Dictionary = {}
		for p: Array in _was:
			if p[0] != line or p[1] == Vector2.INF or p[2] == Vector2.INF:
				continue
			var a := to_local(p[1])
			var b := to_local(p[2])
			var corner := Vector2(b.x, a.y)
			_length("x_" + line, Vector2(minf(a.x, b.x), a.y), absf(a.x - b.x))
			_length("y_" + line, Vector2(b.x, minf(a.y, b.y)), absf(a.y - b.y))
			for j in [a, corner, b]:
				joints[(j as Vector2).round()] = true
		var t := HotWaterTankArt._pic("pipe_joint_" + line)
		for j: Vector2 in joints:
			draw_texture_rect(t, Rect2(j - t.get_size() * PIC * 0.5, t.get_size() * PIC), false)

## A straight stretch, cut from the picture of one length.
func _length(pic: String, from: Vector2, long: float) -> void:
	var t := HotWaterTankArt._pic("pipe_" + pic)
	var size := t.get_size() * PIC
	var done := 0.0
	while done < long:
		var bit := minf(TILE, long - done)
		if pic.begins_with("x"):
			draw_texture_rect_region(t, Rect2(from.x + done, from.y - size.y * 0.5, bit, size.y), Rect2(0, 0, bit / PIC, t.get_height()))
		else:
			draw_texture_rect_region(t, Rect2(from.x - size.x * 0.5, from.y + done, size.x, bit), Rect2(0, 0, t.get_width(), bit / PIC))
		done += TILE

## From the floor up to the port of everything that's piped, in front of it.
func _put_up_risers() -> void:
	for r in _risers:
		if is_instance_valid(r):
			r.queue_free()
	_risers.clear()
	var done := {}
	for p: Array in CipLines.pipes():
		for end: String in [p[0], p[1]]:
			var at: Node2D = CipLines.vessel(end) if end.begins_with("t") else CellarGear.pathway_piece(get_tree(), int(end.substr(1)))
			if at == null or done.has(end + p[3]):
				continue
			done[end + p[3]] = true
			var r := Node2D.new()
			r.draw.connect(_draw_riser.bind(r, _valve_pic(end, p[3]), at.to_local(CipLines.port_spot(end, p[3])), at.to_local(CipLines.floor_spot(end, p[3]))))
			at.add_child(r)
			_risers.append(r)

## A vessel's valve ("" = the skid has none).
func _valve_pic(end: String, line: String) -> String:
	if end.begins_with("p"):
		return ""
	return "pipe_valve_%s_%s" % ["auto" if CipLines.is_auto(end, line) else "hand", "open" if CipLines.is_open(end, line) else "shut"]

func _draw_riser(r: Node2D, valve: String, port: Vector2, foot: Vector2) -> void:
	var up := HotWaterTankArt._pic("pipe_up")
	var wide := up.get_width() * PIC
	r.draw_texture_rect(up, Rect2(foot.x - wide * 0.5, port.y, wide, maxf(foot.y - port.y, 0.0)), false)
	if valve != "":
		var t := HotWaterTankArt._pic(valve)
		var at := Vector2(foot.x, port.y + VALVE_DOWN)
		r.draw_texture_rect(t, Rect2(at - t.get_size() * PIC * 0.5, t.get_size() * PIC), false)
