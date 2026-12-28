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
	return ctrl.is_cell_visible(c)

func _cell_rect(c: Vector3i) -> Rect2:
	var uv: Vector2i = ctrl._uv_of(c)
	var w: float = float(ctrl.CELL_W)
	var h: float = float(ctrl.CELL_H)
	return Rect2(ctrl.GRID_ORIGIN + Vector2(uv.x * w, uv.y * h), Vector2(w, h))

func _draw() -> void:
	var cc = _cc()
	if cc == null or ctrl == null:
		return
	# chimneys: seen from above, a round pipe going up through the ceiling
	for k in cc.chimneys:
		var c: Vector3i = CaveAging.unkey(str(k))
		if not _visible(c):
			continue
		var r := _cell_rect(c)
		var ctr := r.position + Vector2(r.size.x * 0.72, r.size.y * 0.3)
		var shut: bool = not cc.is_open("chimney:" + str(k))
		draw_circle(ctr, 11.0, Color(0.38, 0.35, 0.33))
		draw_circle(ctr, 7.0, Color(0.55, 0.3, 0.2) if shut else Color(0.1, 0.1, 0.11))   # damper shut / open to the sky
		draw_arc(ctr, 11.0, 0.0, TAU, 20, Color(0.62, 0.6, 0.58), 2.0)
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
		# the Blender barrels (toon, like the brewery kegs) lying on their oak cradle
		var barrels: Array = cc.racks[k]
		var sizes: Array = []
		var musty: Array = []
		for i in barrels.size():
			sizes.append(CaveAging.barrel_size(barrels[i]))
			musty.append(bool(cc.barrel_state(c2, i).musty))
		# no forklift down here: hand-stacked on oak gantry timbers, a cellar pyramid
		if not BarrelArt.draw_cave_stack(self, r3.get_center() + Vector2(0, r3.size.y * 0.06), sizes, 67.0, musty):
			BarrelArt.draw_rack(self, Vector2(r3.position.x + r3.size.x * 0.5, r3.position.y + r3.size.y - 2), sizes, 67.0, musty)
	for k in cc.beer_racks:
		var c3: Vector3i = CaveAging.unkey(str(k))
		if CaveAging.is_pantry_cell(c3) or CaveAging.is_brewery_cell(c3) or not _visible(c3):
			continue
		var r4 := _cell_rect(c3)
		var moldy: Array = (cc.beer_racks[k] as Array).map(func(b): return bool(BeerBarrels.now(cc, b, c3).musty))
		if not BarrelArt.draw_cave_stack(self, r4.get_center() + Vector2(0, r4.size.y * 0.06), [BeerBarrels.SIZE], 67.0, moldy):
			BarrelArt.draw_rack(self, Vector2(r4.position.x + r4.size.x * 0.5, r4.position.y + r4.size.y - 2), [BeerBarrels.SIZE], 67.0, moldy)
