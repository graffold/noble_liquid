# cip_hose_drag.gd — carrying a cleaning pathway's supply or return hose to a tank, the way
# every hose in the brewery is carried (HoseDrag). There's no valve to pick: the supply goes
# on the tank's CIP arm, the return on the bottom of its cone.
#   CipHoseDrag.carry(pathway_number, "out" or "back")
class_name CipHoseDrag
extends HoseDrag

var _n := 0
var _line := "out"
var _was := ""                     # the vessel it was on, if it's dropped

static func carry(n: int, line: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var piece := CellarGear.pathway_piece(tree, n)
	if piece == null or CipLines.hoses_stuck(n) != "":
		return
	cancel_all_active(tree)
	var d := CipHoseDrag.new()
	d.name = "HoseDrag"
	d._n = n
	d._line = line
	d.source_owner = piece
	tree.current_scene.add_child(d)
	d._player = d._find_player()
	if d._player == null:
		d.queue_free()
		return
	d._was = CipLines.hose_on(n, line)
	CipLines.move_hose(n, line, "", 0.0)
	d._begin_drag()
	d.waypoints[0] = CipLines.port_spot("p%d" % n, line)
	d._last_waypoint_pos = d._player.global_position

func _update_nearby_target() -> void:
	_nearby_target = {}
	var best := VESSEL_ATTACH_DIST
	for t in CipLines.vessels():
		var far := _player.global_position.distance_to(t.global_position)
		if far < best:
			best = far
			_nearby_target = {"type": "cip", "node": t, "label": "%s (%s)" % [t.get_display_name(), CipLines.LINES[_line]]}
	_show_nearby_target()

func _on_action_pressed() -> void:
	if _nearby_target.is_empty():
		_cancel()
	else:
		complete_drag(null, _nearby_target["node"])

func complete_drag(_target_valve: Node, target_owner: Node) -> void:
	var end := CipLines.end_of(target_owner)
	if end != "":                  # a filter, a keg…: nothing to clean there
		_was = end
	_cancel()

func _cancel() -> void:
	CipLines.move_hose(_n, _line, _was, 0.0)
	super()
