# cellar_overlay.gd — draws the cave cellar (CaveCellarState) on the cave's
# current 2D slice: barrel racks (barrels on a wooden cradle, mold specks when
# musty), chimney pipes running up to the surface, and draft doors on openings.
# Lives under the cave controller's World; reads its view (front/side + slice).
extends Node2D

var ctrl: Node = null   # cave_dig_controller (for _uv_of / the visible slice)
var _t := 0.0

func _cc():
	return get_node_or_null("/root/CaveCellarState")

func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = 0.25
		queue_redraw()

func _visible(c: Vector3i) -> bool:
	if ctrl == null:
		return false
	if int(ctrl.get("_view_mode")) == 0:   # FRONT
		return c.z == int(ctrl.get("_fixed_depth"))
	return c.x == int(ctrl.get("_fixed_col"))

func _cell_rect(c: Vector3i) -> Rect2:
	var uv: Vector2i = ctrl._uv_of(c)
	var w: float = float(ctrl.CELL_W)
	var h: float = float(ctrl.CELL_H)
	return Rect2(ctrl.GRID_ORIGIN + Vector2(uv.x * w, uv.y * h), Vector2(w, h))

func _draw() -> void:
	var cc = _cc()
	if cc == null or ctrl == null:
		return
	# chimneys: the pipe runs straight up the column to the surface
	for k in cc.chimneys:
		var c: Vector3i = CaveAging.unkey(str(k))
		if not _visible(c):
			continue
		var r := _cell_rect(c)
		var top: float = float(ctrl.GRID_ORIGIN.y) - 30.0
		var x := r.position.x + r.size.x * 0.75
		draw_line(Vector2(x, r.position.y + r.size.y * 0.55), Vector2(x, top), Color(0.45, 0.42, 0.4), 9.0)
		draw_line(Vector2(x - 2, r.position.y + r.size.y * 0.55), Vector2(x - 2, top), Color(0.62, 0.6, 0.58), 2.0)
		draw_rect(Rect2(x - 12, r.position.y + r.size.y * 0.55, 24, 8), Color(0.38, 0.35, 0.33))   # intake hood
		var shut: bool = not cc.is_open("chimney:" + str(k))
		draw_rect(Rect2(x - 9, top - 10, 18, 10), Color(0.55, 0.3, 0.2) if shut else Color(0.38, 0.36, 0.34))   # cap (damper)
	# draft doors on openings
	var ops: Dictionary = cc.openings()
	for id in cc.doors:
		if not ops.has(id):
			continue
		if str(id).begins_with("chimney:"):
			continue   # a chimney's damper is drawn on its cap
		var closed: bool = not cc.is_open(str(id))
		# ONE door across the whole opening (bounding box of its visible cells)
		var box := Rect2()
		var any := false
		for oc in ops[id]:
			if _visible(oc):
				box = _cell_rect(oc) if not any else box.merge(_cell_rect(oc))
				any = true
		if not any:
			continue
		var col := Color(0.5, 0.34, 0.18)
		var door := Rect2(box.position.x + 2, box.position.y + 10, 22, box.size.y - 20)   # on the outer edge
		if str(id) == "back_exit":
			door = Rect2(box.position.x + 8, box.position.y + 2, box.size.x - 16, 18)
		if closed:
			draw_rect(door, col)
			draw_rect(door, Color(0.3, 0.2, 0.1), false, 2.0)
			draw_circle(door.get_center() + Vector2(6, 0), 3.0, Color(0.75, 0.7, 0.5))   # latch
		else:
			draw_rect(Rect2(door.position, Vector2(6, door.size.y) if str(id) != "back_exit" else Vector2(door.size.x, 5)), col)   # swung open
	# barrel racks
	for k in cc.racks:
		var c2: Vector3i = CaveAging.unkey(str(k))
		if CaveAging.is_pantry_cell(c2):
			continue   # the pantry draws its own racks
		if not _visible(c2):
			continue
		var r3 := _cell_rect(c2)
		var base_y := r3.position.y + r3.size.y - 8
		draw_rect(Rect2(r3.position.x + 4, base_y, r3.size.x - 8, 5), Color(0.42, 0.28, 0.15))   # cradle
		var barrels: Array = cc.racks[k]
		for i in barrels.size():
			var bx := r3.position.x + 8 + (i % 2) * 26
			var by := base_y - 26 - int(i / 2.0) * 26
			draw_rect(Rect2(bx, by, 24, 24), Color(0.55, 0.33, 0.17))
			draw_line(Vector2(bx, by + 6), Vector2(bx + 24, by + 6), Color(0.3, 0.3, 0.3), 2.0)    # hoops
			draw_line(Vector2(bx, by + 18), Vector2(bx + 24, by + 18), Color(0.3, 0.3, 0.3), 2.0)
			var st: Dictionary = cc.barrel_state(c2, i)
			if bool(st.musty):
				for m in 4:
					draw_circle(Vector2(bx + 5 + m * 5, by + 10 + (m % 2) * 4), 2.0, Color(0.55, 0.7, 0.45))
