# forest_life_layer.gd — the scene side of ForestLife (living forest step 3, 12-02).
# forest_scene_controller.gd makes one after the ground + birds. It
#   • puts the finds where ForestLife.find_pos() says (ForestFind nodes, Blender art),
#     plus the old orchard's apple + pear trees (ordinary forage patches);
#   • hands ForestLife the standing trees so storms you missed blow some down
#     (windfalls) and the beaver gnaws a few near his dam;
#   • lays out windfalls and the beaver's dam: pond + beaver;
#   • builds the four places (the old giant, the fire tower, the brewhouse ruin, the dock);
#   • opens the view out when you climb the hunting stand or the fire tower;
#   • tells you once about storms that came through while you were away.
class_name ForestLifeLayer
extends Node2D

const GROUND_Z := -1
const STAND_R := 60.0
const STAND_ZOOM := 0.42
const ORCHARD_TREES := 6

var _world: Node2D = null
var _ctl: Node = null
var _ground: Node2D = null
var _dam_fx: Node2D = null
var _stands: Array = []          # [{pos, say}]: where the view opens out
var _tall: Array = []            # [{node, y, half, up}]: things you can walk behind
var _on_stand := false
var _cam_before := Vector2.ZERO
var finds: Dictionary = {}       # id → ForestFind (tests read this)
var windfall_nodes: Dictionary = {}
var orchard: Array = []
var plants: Dictionary = {}     # patch id → ForestPlantPatch (wild plants for the taproom, 12-03)

func _fl():
	return get_node_or_null("/root/ForestLife")

func setup(ctl: Node, world: Node2D, ground: Node2D) -> void:
	_ctl = ctl
	_world = world
	_ground = ground
	var fl = _fl()
	if fl == null:
		return
	_spawn_finds(fl)
	_spawn_places(fl)
	_spawn_orchard(fl)
	_spawn_plants()
	var trees := standing_trees()
	fl.apply_storms(trees)
	fl.apply_gnaws(trees)
	for w in fl.windfalls:
		_spawn_windfall(w)
	_build_dam()
	fl.changed.connect(_on_changed)
	var news: String = fl.take_storm_news()
	if news != "":
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.call_deferred("show_toast", news, 5.0)

# ── finds ────────────────────────────────────────────────────────────────────
func _spawn_finds(fl) -> void:
	for id in fl.FIND_ORDER:
		var p: Vector2 = fl.find_pos(id)
		if p == Vector2.INF:
			continue
		var k: String = str(fl.FINDS[id].kind)
		if k == "orchard":
			continue
		var f := _make_find(id, k, p)
		finds[id] = f
		match k:
			"hive": _block(f, Vector2(40, 26) if id == "hive_old" else Vector2(22, 16), Vector2(0, -4))
			"hop": _block(f, Vector2(14, 10), Vector2(0, -3))
			"mine": _block(f, Vector2(190, 36), Vector2(0, -34))
			"stand": _stands.append({"pos": p, "say": "Up the hunting stand — the glade and the woods around it open out below you."})
		if k in ["camp", "marker"]:
			f.z_index = GROUND_Z

# ── the places ───────────────────────────────────────────────────────────────
func _spawn_places(fl) -> void:
	for id in fl.PLACES:
		var p: Vector2 = fl.PLACES[id].pos
		var f := _make_find(id, id, p)
		finds[id] = f
		match str(id):
			"giant":
				_block(f, Vector2(104, 46), Vector2(0, -14))
				var art := TreeArt.new()
				art.name = "Art"
				art.species = "Giant"
				f.add_child(art)
				_tall.append({"node": f, "y": p.y + 8.0, "half": 0.0, "up": 0.0})   # (its leaves fade by themselves)
				if _ctl and _ctl.get("_tree_arts") != null:
					_ctl._tree_arts.append(art)
			"tower":
				_block(f, Vector2(120, 84), Vector2.ZERO)
				_stands.append({"pos": p + fl.TOWER_FOOT, "say": "Up the fire tower — the crag, the old growth and the creek, all the way to the marsh."})
				_tall.append({"node": f, "y": p.y, "half": 80.0, "up": 300.0})
			"ruin":
				_block(f, Vector2(232, 20), Vector2(0, -76))       # back wall + chimney
				_block(f, Vector2(20, 150), Vector2(-115, 0))      # west
				_block(f, Vector2(20, 100), Vector2(115, 22))      # east
				_block(f, Vector2(74, 16), Vector2(-78, 74))       # front, each side of the doorway
				_block(f, Vector2(66, 16), Vector2(82, 74))
				_tall.append({"node": f, "y": p.y - 76.0, "half": 125.0, "up": 110.0})
			"dock":
				f.z_index = GROUND_Z   # you walk on it

## Behind a tall place it draws over the player (and thins out so you can see yourself);
## in front of it, or inside the ruin, the player's on top.
func _sort_tall(at: Vector2) -> void:
	for t in _tall:
		var n: Node2D = t.node
		var behind: bool = at.y < float(t.y)
		n.z_index = 0 if behind else GROUND_Z
		var hidden: bool = behind and at.y > float(t.y) - float(t.up) and absf(at.x - n.position.x) < float(t.half)
		n.modulate.a = move_toward(n.modulate.a, 0.45 if hidden else 1.0, 0.06)

func _make_find(id: String, k: String, p: Vector2, extra: Dictionary = {}) -> ForestFind:
	var f := ForestFind.new()
	f.name = "Find_%s" % id.replace(":", "_")
	f.find_id = id
	f.kind = k
	f.data = extra
	f.position = p
	_world.add_child(f)
	return f

func _block(parent: Node2D, size: Vector2, off: Vector2) -> void:
	var sb := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = size
	cs.shape = sh
	cs.position = off
	sb.add_child(cs)
	parent.add_child(sb)

func _spawn_orchard(fl) -> void:
	var c: Vector2 = fl.find_pos("orchard")
	if c == Vector2.INF or _ctl == null or not _ctl.has_method("_spawn_forage"):
		return
	for i in ORCHARD_TREES:
		var p := c + Vector2(float(i % 3 - 1) * 95.0 + (14.0 if i >= 3 else 0.0), float(i / 3) * 90.0 - 45.0)
		if ForestGround.water_near(p, 40.0) or ForestGround.is_special(p):
			continue
		var fruit := "apples" if i % 2 == 0 else "pears"
		var def := {"yield_var": fruit, "label": "Old orchard %s" % ("apple" if fruit == "apples" else "pear"), "amount": 20}
		orchard.append(_ctl._spawn_forage("Orchard%d" % i, p, def, 6000 + i))

# ── storms ───────────────────────────────────────────────────────────────────
## The standing trees as ForestLife wants them: [{id, pos, species, wood, n, stage, zone}].
func standing_trees() -> Array:
	var out: Array = []
	var fs = get_node_or_null("/root/ForestState")
	for n in _world.get_children():
		if not (n is TreeNode) or n.is_queued_for_deletion():
			continue
		var t := n as TreeNode
		if t.node_id == "" or (fs and fs.is_felled(t.node_id)):
			continue
		var wood: int = int(round(float(t.eff_yield_per_hit() * t.eff_hits() + t.eff_fell_bonus()) * 0.7))
		out.append({"id": t.node_id, "pos": t.position, "species": t.species_label, "wood": t.yield_var,
				"n": maxi(wood, 2), "stage": t.stage, "zone": ForestGround.zone_id(t.position)})
	return out

func _spawn_windfall(w: Dictionary) -> void:
	var a := Vector2(float(w.x), float(w.y))
	var mid: Vector2 = a + Vector2.from_angle(float(w.ang)) * _fl().WINDFALL_LEN * 0.5
	var f := _make_find(str(w.id), "windfall", mid, w)
	f.z_index = GROUND_Z
	# the trunk is in the way (you can step round the root end or the crown)
	var sb := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(_fl().WINDFALL_LEN * 0.8, 14.0)
	cs.shape = sh
	cs.rotation = float(w.ang)
	sb.add_child(cs)
	f.add_child(sb)
	windfall_nodes[str(w.id)] = f

# ── the beaver ───────────────────────────────────────────────────────────────
var _dam_sig := ""

func _on_changed() -> void:
	_build_dam()

func _build_dam() -> void:
	var fl0 = _fl()
	var sig := "" if fl0 == null else "%d:%s:%d" % [fl0.dam_start, str(fl0.dam_built()), mini(maxi(fl0.dam_days(), 0), 99)]
	if sig == _dam_sig:
		return
	_dam_sig = sig
	if _dam_fx and is_instance_valid(_dam_fx):
		_dam_fx.queue_free()
		_dam_fx = null
	if finds.has("dam") and is_instance_valid(finds["dam"]):
		finds["dam"].queue_free()
		finds.erase("dam")
	var fl = _fl()
	if fl == null or fl.dam_start < 0:
		return
	var s: Dictionary = fl.dam_site()
	if s.is_empty():
		return
	var pos: Vector2 = s.pos
	var tan: Vector2 = s.tan
	var up: Vector2 = s.up
	if up.dot(tan) < 0.0:
		tan = -tan
	_dam_fx = Node2D.new()
	_dam_fx.name = "BeaverDam"
	_dam_fx.z_index = GROUND_Z
	var at: int = _ground.get_index() + 1 if _ground and _ground.get_parent() == _world else _world.get_child_count()
	_world.add_child(_dam_fx)
	_world.move_child(_dam_fx, at)   # over the creeks (the pond swallows the brook); it stops short of the dam itself
	var built: bool = fl.dam_built()
	if built:
		_add_pond(_dam_fx, pos + tan * (fl.DAM_HALF + 150.0 + 30.0), tan, 150.0, 85.0)
	var beaver_at: Vector2 = pos + Vector2(-tan.y, tan.x) * (float(s.hw) + 34.0) + tan * 26.0
	var days: int = fl.dam_days()
	var bv := Node2D.new()   # over the pond
	bv.name = "Beaver"
	_dam_fx.add_child(bv)
	bv.draw.connect(func():
		ForestGround.art_load()
		# the dam (ForestGround draws it as a crossing too, but the pond sits over the creeks)
		var nrm := Vector2(-tan.y, tan.x)
		var ang: float = fposmod(rad_to_deg(nrm.angle()), 180.0)
		var hd: int = (int(round(ang / 45.0)) % 4) * 45
		var resid: float = deg_to_rad(wrapf(ang - float(hd), -90.0, 90.0))
		var k: float = 1.0 if built else float(days) / float(fl.DAM_BUILD_DAYS)   # half a dam: the sticks pile up over the week
		bv.draw_set_transform(pos, resid, Vector2.ONE)
		ForestGround._sprite(bv, "dam_b_%d" % hd, Vector2.ZERO, Color(1, 1, 1, clampf(0.25 + 0.75 * k, 0.25, 1.0)), 0.55 + 0.45 * k)
		bv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		ForestGround._sprite(bv, "beaver", beaver_at))
	var f := _make_find("dam", "dam", pos)
	f.z_index = GROUND_Z
	finds["dam"] = f

func _add_pond(host: Node2D, c: Vector2, tan: Vector2, rx: float, ry: float) -> void:
	ForestGround._water_textures()
	var poly := PackedVector2Array()
	var uv := PackedVector2Array()
	for i in 36:
		var a := TAU * float(i) / 36.0
		var wob := 1.0 + 0.08 * sin(a * 3.0 + 0.7) + 0.05 * sin(a * 5.0)
		var q := Vector2(cos(a) * rx * wob, sin(a) * ry * wob)
		poly.append(q)
		uv.append((q + Vector2(rx, ry)) / Vector2(rx * 2.0, ry * 2.0) * 4.0)
	var pw := Polygon2D.new()
	pw.name = "Pond"
	pw.polygon = poly
	pw.uv = uv
	pw.texture = ForestGround._white_tex
	pw.position = c
	pw.rotation = tan.angle()
	if TrailArt.tex("bank_b") != null:   # a muddy bank round it, like the reed pond
		var half_b: float = float(TrailArt.meta("bank_b").path_w) * 0.5
		var ring := PackedVector2Array()
		for i in 37:
			var a2 := TAU * float(i) / 36.0
			var wob2 := 1.0 + 0.08 * sin(a2 * 3.0 + 0.7) + 0.05 * sin(a2 * 5.0)
			ring.append(c + Vector2(cos(a2) * (rx * wob2 - half_b * 0.6), sin(a2) * (ry * wob2 - half_b * 0.6)).rotated(tan.angle()))
		var bank := TrailArt.strip_line("bank_b", ring)
		bank.closed = true
		bank.name = "PondBank"
		host.add_child(bank)
	if _ground and _ground.has_method("_water_mat"):
		var m: ShaderMaterial = _ground._water_mat(ForestGround.DEEP, rx * 2.0, true,
				ForestGround.visit_frozen and not bool(ForestGround.nearest_creek(c).spring))
		m.set_shader_parameter("pond_size", Vector2(rx * 2.0, ry * 2.0))
		m.set_shader_parameter("clear", 0.85)   # no stream bed drawn under this one
		pw.material = m
	else:
		pw.color = Color(0.12, 0.3, 0.4)
	host.add_child(pw)
	var sb := StaticBody2D.new()
	var cp := CollisionPolygon2D.new()
	var inner := PackedVector2Array()
	for q in poly:
		inner.append(q * 0.85)
	cp.polygon = inner
	sb.add_child(cp)
	sb.position = c
	sb.rotation = tan.angle()
	host.add_child(sb)

# ── the hunting stand ────────────────────────────────────────────────────────
func _process(_delta: float) -> void:
	if _stands.is_empty():
		return
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null or not (pl is Node2D):
		return
	var at: Vector2 = _world.to_local((pl as Node2D).global_position)
	_sort_tall(at)
	var on := false
	var say := ""
	for s in _stands:
		if at.distance_to(s.pos) < STAND_R:
			on = true
			say = str(s.say)
	if on == _on_stand:
		return
	_on_stand = on
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	if on:
		_cam_before = cam.zoom
		create_tween().tween_property(cam, "zoom", Vector2(STAND_ZOOM, STAND_ZOOM), 1.0)
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast(say, 3.0)
	elif _cam_before != Vector2.ZERO:
		create_tween().tween_property(cam, "zoom", _cam_before, 0.8)
		_cam_before = Vector2.ZERO

# ── wild plants (ForestPlants, 12-03) ────────────────────────────────────────
## A patch for every wild plant spot: dig divisions to decorate the taproom.
func _spawn_plants() -> void:
	var fp = get_node_or_null("/root/ForestPlants")
	if fp == null:
		return
	for p in fp.patches():
		var n := ForestPlantPatch.new()
		n.name = "Plant_%s" % str(p.id)
		n.patch_id = str(p.id)
		n.pid = str(p.pid)
		n.position = p.pos
		_world.add_child(n)
		plants[str(p.id)] = n
