# sour_warehouse_scene.gd — root of sour_warehouse.tscn. Dresses the room in the
# house look: a sealed-concrete floor tile, slatted louvres in the north wall over
# the coolship (the night air comes in there, like a real coolship room), and the
# Blender sprites on every piece of equipment (SourEquipmentArt), plus the cave
# air's visible mist on the Air Intake Manifold (CaveAirFlow).
#
# SOUR STAYS IN SOUR (user 12-07): wild yeast + bacteria (Brett, Lacto, Pedio)
# live deep in the oak and on the gear, so nothing from in here goes near the
# brewery's clean beer. A forklift-only gate sits across the door: you walk out,
# but the forklift and the barrel racks never leave. Sour beer leaves only
# sealed, off the warehouse's own bottling line.
#
# State lives on the equipment (each pulls its own save data); this script only
# draws. Safe to run before the art exists (it then leaves the placeholders).
extends Node2D

const FLOOR_TEX := "res://assets/sour_equipment/floor_tile.png"
const ROOM := Rect2(100, 100, 1400, 900)
## Louvre band in the north wall, over the coolship.
const LOUVRE_X := Vector2(150, 900)   # over the coolship's corner (room for the 250 BBL pan)

func _ready() -> void:
	_dress.call_deferred()   # after every child (foeders, coolship…) has finished its own _ready

func _dress() -> void:
	var world := get_node_or_null("World")
	if world == null:
		return
	_sour_lock(world)
	_restore_case_pallets()
	_bottle_hatch(world)
	for bp in get_tree().get_nodes_in_group("barrel_pallets"):
		WalkBehindFade.attach(bp, bp, func(): return BarrelArt.warehouse_stack_rect(bp.global_position, maxi(1, int(bp.stack_count))), 0.0)
	_floor(world)
	_louvres(world)
	if SourEquipmentArt.has_art():
		_art(world, "Coolship", "coolship", Vector2(120, 52))
		for f in get_tree().get_nodes_in_group("foeders"):
			_art(f, "", "foeder", Vector2(47, 47))
		# bigger coolships / foeders draw bigger (SourVesselSpec, user 12-21)
		for v in get_tree().get_nodes_in_group("foeders") + get_tree().get_nodes_in_group("coolships"):
			if v.has_method("apply_size_visual"):
				v.apply_size_visual()
		_art(world, "AirIntakeManifold", "air_intake", Vector2(45, 25))
		_art(world, "Bottling", "bottler750", Vector2(165, 40))
		_art(world, "BlendTank", "blend_tank", Vector2(45, 45))
		for t in get_tree().get_nodes_in_group("sour_blend_tanks"):
			if t.has_method("apply_size_visual"):
				t.apply_size_visual()
		_prop(world, "EmptyPallets", "pallet_stack")
		_prop(world, "Bottles750", "bottle_pallet")
	var intake := world.get_node_or_null("AirIntakeManifold")
	if intake and intake.get_node_or_null("CaveAirFlow") == null:
		var flow := CaveAirFlow.new()
		flow.name = "CaveAirFlow"
		intake.add_child(flow)
	PartsSinkArt.ensure(self)

const GATE_LAYER := 512   # physics layer 10: only forklifts hit it (like the cave bridge gate)
const LOCK_MSG := "Sour stays in sour — the forklift and the barrels never leave the Sour Warehouse. Wild yeast and bacteria live in the oak and would infect the brewery's clean beer. Sour beer leaves sealed, off the bottling line in here."
var _lock_toast_t := 0.0

## The forklift-only gate across the door + a warning just inside it.
func _sour_lock(world: Node) -> void:
	var door := world.get_node_or_null("DoorToOutside") as Node2D
	if door == null or world.get_node_or_null("SourForkliftGate") != null:
		return
	var gate := StaticBody2D.new()
	gate.name = "SourForkliftGate"
	gate.collision_layer = GATE_LAYER
	gate.collision_mask = 0
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(170, 24)
	col.shape = sh
	gate.add_child(col)
	gate.position = door.position + Vector2(0, -6)
	world.add_child(gate)
	for fl in _forklifts(world):
		fl.collision_mask = fl.collision_mask | GATE_LAYER
	var warn := Area2D.new()
	warn.name = "SourLockWarn"
	warn.collision_layer = 0
	warn.collision_mask = 1
	var wcol := CollisionShape2D.new()
	var wsh := RectangleShape2D.new()
	wsh.size = Vector2(220, 90)
	wcol.shape = wsh
	warn.add_child(wcol)
	warn.position = door.position + Vector2(0, -60)
	warn.body_entered.connect(_on_lock_warn)
	world.add_child(warn)

func _forklifts(world: Node) -> Array:
	var out: Array = []
	for n in world.get_children():
		if n is CharacterBody2D and n.has_method("interact_fork"):
			out.append(n)
	return out

## A forklift driven at the door is told why it can't go out.
func _on_lock_warn(body: Node) -> void:
	if not body.has_method("interact_fork"):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _lock_toast_t < 6.0:
		return
	_lock_toast_t = now
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(LOCK_MSG, 5.0)

func _floor(world: Node) -> void:
	var fl := world.get_node_or_null("Floor") as ColorRect
	if fl:
		fl.z_index = -2
	if not ResourceLoader.exists(FLOOR_TEX) or world.get_node_or_null("FloorTile"):
		return
	var tr := TextureRect.new()
	tr.name = "FloorTile"
	tr.texture = load(FLOOR_TEX)
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.position = ROOM.position
	tr.size = ROOM.size * 2.0          # drawn at half scale: 400 px tile = 200 game px
	tr.scale = Vector2(0.5, 0.5)
	tr.z_index = -2
	world.add_child(tr)
	world.move_child(tr, fl.get_index() + 1 if fl else 0)

func _louvres(world: Node) -> void:
	if world.get_node_or_null("Louvres"):
		return
	var band := Node2D.new()
	band.name = "Louvres"
	world.add_child(band)
	var wt := world.get_node_or_null("WallTop")
	world.move_child(band, wt.get_index() + 1 if wt else 0)   # in the wall, under the equipment
	var x := LOUVRE_X.x
	while x < LOUVRE_X.y:
		var frame := ColorRect.new()
		frame.position = Vector2(x, 98); frame.size = Vector2(58, 20)
		frame.color = Color(0.16, 0.15, 0.16)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band.add_child(frame)
		for k in 4:
			var slat := ColorRect.new()
			slat.position = Vector2(x + 3, 100 + k * 4.5); slat.size = Vector2(52, 2.5)
			slat.color = Color(0.82, 0.80, 0.74)
			slat.mouse_filter = Control.MOUSE_FILTER_IGNORE
			band.add_child(slat)
		x += 64.0
	var lbl := Label.new()
	lbl.text = "louvres — night air over the coolship"
	lbl.position = Vector2(LOUVRE_X.x, 80)
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color(0.7, 0.68, 0.6, 0.8))
	band.add_child(lbl)

func _art(parent_or_world: Node, child: String, kind: String, half: Vector2) -> void:
	var body: Node = parent_or_world.get_node_or_null(child) if child != "" else parent_or_world
	if body == null or body.get_node_or_null("SourArt"):
		return
	var a := SourEquipmentArt.new()
	a.kind = kind
	a.foot_half = half
	body.add_child(a)
	body.move_child(a, 0)               # under the body's own labels / valve
	# tall ones: walk behind them and they draw over you, see-through (user 12-08)
	if kind in ["foeder", "blend_tank"] and body is Node2D:
		WalkBehindFade.attach(body, a, a.art_rect, 0.0)

## A flat floor rect (EmptyPallets / Bottles750) → a still prop sprite at its centre.
func _prop(world: Node, rect_name: String, kind: String) -> void:
	var r := world.get_node_or_null(rect_name) as ColorRect
	if r == null or world.get_node_or_null(rect_name + "Art"):
		return
	var holder := Node2D.new()
	holder.name = rect_name + "Art"
	holder.position = r.position + r.size / 2.0
	world.add_child(holder)
	world.move_child(holder, r.get_index())
	r.visible = false
	var a := SourEquipmentArt.new()
	a.kind = kind
	holder.add_child(a)


# ── Bottled cases: they stay (and condition) here, then leave SEALED ──────────
## Case pallets are saved with the warehouse (SaveSystem "sour_case_pallets").
func _restore_case_pallets() -> void:
	var ss = get_node_or_null("/root/SaveSystem")
	if ss == null or not ss.has_method("get_pending_sour_case_pallets"):
		return
	var by_name := {}
	for p in get_tree().get_nodes_in_group("pallets"):
		by_name[String(p.name)] = p
	for d in ss.get_pending_sour_case_pallets():
		var nm := String(d.get("name", ""))
		if by_name.has(nm):
			if not (by_name[nm] is BarrelPallet):
				by_name[nm].load_save_data(d)
			continue
		var pal := Pallet.new()
		pal.name = nm if nm != "" else "SourPallet_%d" % randi()
		pal.custom_pallet_width = float(d.get("custom_width", 0.0))
		pal.custom_pallet_depth = float(d.get("custom_depth", 0.0))
		add_child(pal)
		pal.load_save_data(d)

const HATCH_SIZE := Vector2(120, 90)
const HATCH_COLOR := Color(0.55, 0.36, 0.5)
var _hatch_rect := Rect2()
var _hatch_toast_t := 0.0

## The Sealed Bottles hatch by the door: set a pallet of finished cases down in
## it and it goes through to the brewery (sealed bottles can't carry the bugs
## out). Bottles still conditioning are refused until they're ready.
func _bottle_hatch(world: Node) -> void:
	var door := world.get_node_or_null("DoorToOutside") as Node2D
	if door == null or world.get_node_or_null("SealedBottlesHatch") != null:
		return
	var h := Node2D.new()
	h.name = "SealedBottlesHatch"
	h.position = door.position + Vector2(-210, -58)   # clear floor left of the door
	h.z_index = -1
	world.add_child(h)
	var bg := ColorRect.new()
	bg.color = Color(HATCH_COLOR, 0.14)
	bg.position = -HATCH_SIZE * 0.5
	bg.size = HATCH_SIZE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(bg)
	var rr := ReferenceRect.new()
	rr.editor_only = false
	rr.border_color = HATCH_COLOR
	rr.border_width = 3.0
	rr.position = -HATCH_SIZE * 0.5
	rr.size = HATCH_SIZE
	rr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(rr)
	var l := Label.new()
	l.text = "SEALED BOTTLES OUT
→ to the brewery"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", Color(0.9, 0.78, 0.88))
	l.position = Vector2(-HATCH_SIZE.x * 0.5, -HATCH_SIZE.y * 0.5 + 4)
	l.size = Vector2(HATCH_SIZE.x, 30)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	_hatch_rect = Rect2(h.global_position - HATCH_SIZE * 0.5, HATCH_SIZE)
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(tend_hatch)
	h.add_child(t)

## Ship every finished-case pallet set down in the hatch. Returns how many went.
func tend_hatch() -> int:
	var sent := 0
	for p in get_tree().get_nodes_in_group("pallets"):
		if p is BarrelPallet or not is_instance_valid(p) or p.is_queued_for_deletion():
			continue
		if not p.has_meta("packaged_beer_data") or int(p.cargo_qty) <= 0:
			continue
		if p.carried_by != null or bool(p.get("is_being_moved")):
			continue
		if not _hatch_rect.has_point(p.global_position):
			continue
		if p.is_conditioning():
			var now := Time.get_ticks_msec() / 1000.0
			if now - _hatch_toast_t > 6.0:
				_hatch_toast_t = now
				var tm = get_node_or_null("/root/TimeManager")
				GameManager.show_toast("Not yet — still in the bottle: %s" % 					BottleConditioning.short_line(p.get_meta("packaged_beer_data"), tm.total_day_count() if tm else 0), 4.0)
			continue
		_ship(p)
		sent += 1
	return sent

func _ship(p: Node) -> void:
	var lost: int = p.finish_conditioning()
	var bd: Dictionary = p.get_meta("packaged_beer_data")
	var ss = get_node_or_null("/root/SaveSystem")
	if ss == null:
		return
	ss.ship_pallet_to_brewery(p.get_save_data())
	var msg := "Sent %d cases of %s through the hatch — they're waiting in the brewery by the empty bottles." % [
		int(p.cargo_qty), String(bd.get("recipe_name", bd.get("name", "sour")))]
	if lost > 0:
		msg += " (%d cases gushed in the racks — too much sugar in the blend.)" % lost
	GameManager.show_toast(msg, 5.0)
	p.queue_free()
