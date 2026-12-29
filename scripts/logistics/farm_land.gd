# farm_land.gd: the ground, dirt roads, crops and buildings Maple Meadows' driving maps are made of. The map and the
# dirt lesson both build with it, so they look the same. Things come from the farm kit (tools/blender/build_farm_kit.py)
# by name. The ground is flat at y = 0, unless a map asks for hills (`hilly`): then everything is noted down as it is
# built, and settle() shapes the ground, lays the roads over it and puts every single thing down on it.
extends Node3D
class_name FarmLand

const KIT := preload("res://assets/maple_meadows/farm_kit.glb")
const LETTERS := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
const CHUNK : float = 40.0          # crops and trees are drawn in squares this big, so what is behind you costs nothing
const PLAIN : float = 130.0         # trees further off than this are drawn plainer
const STEP : float = 4.0            # hilly ground is made of squares this big, two triangles each
const GENTLE : float = 0.10         # between two pieces of level ground: metres up for every metre along
const STEEP : float = 0.17           # ... and anywhere at all, more or less
const TILE : int = 20               # ... and drawn this many squares at a time
const LOOK := {                     # [the colour, its flecks]
	"grass":   ["8fa653", ["7f9848", "a3b563", "c2b765"]],
	"yard":    ["7fa04f", ["6f9145", "93b35f", "a6bd66"]],
	"forest":  ["6d8445", ["5c733b", "8a7a42", "a06a35"]],
	"verge":   ["b59a62", ["a78c55", "c4aa72"]],
	"dirt":    ["a77b4e", ["b98d5e", "946a41", "c49a6b"]],
	"main":    ["b58c5e", ["c79f70", "a37b50", "d0aa7c"]],
	"rut":     ["8f6740", ["83603c"]],
	"gravel":  ["a39b8d", ["bdb5a6", "857d70", "cfc8ba", "736c60"]],
	"mud":     ["5a4029", ["4a3320", "6b4e34"]],
	"water":   ["5f9fb0", ["78b4c2", "a9d3da"]],
	"soil":    ["7a5a3c", ["6a4c32", "8a6847"]],
	"crop":    ["64803a", ["7a5a3c", "527030", "7f9848"]],
	"stubble": ["cdb468", ["bda257", "dcc57e"]],
	"pasture": ["9db45c", ["8ca551", "b1c46d"]],
}

var parts : Dictionary = {}          # name -> mesh
var _mats : Dictionary = {}
var _shapes : Dictionary = {}
var _crops : Dictionary = {}         # chunk -> [{mm, spots, basis}]: the ones that can be driven flat

# hills
var hilly : bool = false
var span := Vector2.ZERO             # from the middle to the edges of the shaped ground: whole STEPs, flat at the edge
var hills : Array = []               # [x, z, metres up (or down), how far it reaches]
var buildings : Array = []           # every build(): they stand on level ground
var _heights := PackedFloat32Array()
var _leans := PackedVector2Array()   # how steep it is at each corner, along x and z
var _wide : int = 0                  # corners in a row
var _deep : int = 0
var _pads : Array = []               # level ground: [from, to, radius, how far it blends out, height (INF = as the land lies), is that fixed?]
var _paint : Dictionary = {}         # square -> look
var _sheets : Array = []             # patches waiting to be laid: [shapes, look, y]
var _sitting : Array = []            # things waiting to be put down: [node, how (see sit())]
var _sown : Array = []               # plant() calls waiting


func _init() -> void:
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.85
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var straw : StandardMaterial3D = paint.duplicate()          # thin straw goes black with the sun behind it, so it isn't shaded
	straw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var kit := KIT.instantiate()
	for m in kit.find_children("*", "MeshInstance3D", true, false):
		parts[str(m.name)] = _one_piece(m.mesh, straw if m.name == "WheatRow" else paint)
	kit.free()


## A mesh with every colour painted onto its corners, so a whole barn is drawn in one go instead of once per colour.
static func _one_piece(from: Mesh, mat: Material) -> ArrayMesh:
	var pts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	for s in from.get_surface_count():
		var a := from.surface_get_arrays(s)
		var c : Color = from.surface_get_material(s).albedo_color
		for k in a[Mesh.ARRAY_INDEX]:
			index.append(k + pts.size())
		pts.append_array(a[Mesh.ARRAY_VERTEX])
		normals.append_array(a[Mesh.ARRAY_NORMAL])
		for k in a[Mesh.ARRAY_VERTEX].size():
			colors.append(c)
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = pts
	all[Mesh.ARRAY_NORMAL] = normals
	all[Mesh.ARRAY_COLOR] = colors
	all[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	mesh.surface_set_material(0, mat)
	return mesh


# ── ground ───────────────────────────────────────────────────────────────────

## A speckled ground colour, laid out by where it is in the world so two strips that cross match up.
func ground(look: String) -> StandardMaterial3D:
	if not _mats.has(look):
		var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
		img.fill(Color(LOOK[look][0]))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(look)
		var flecks : Array = LOOK[look][1]
		for i in 1400:
			var c := Color(flecks[rng.randi() % flecks.size()])
			var at := Vector2i(rng.randi() % 256, rng.randi() % 256)
			var size := 2 + rng.randi() % 3
			for x in size:
				for y in size:
					img.set_pixel((at.x + x) % 256, (at.y + y) % 256, c)
		img.generate_mipmaps()
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = ImageTexture.create_from_image(img)
		mat.metallic_specular = 0.0
		mat.roughness = 1.0
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[look] = mat
	return _mats[look]


## The flat ground everything stands on, and drives on.
func floor_box(middle: Vector2, size: Vector2) -> void:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, 2, size.y)
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(middle.x, -1, middle.y)
	add_child(body)
	var h := size * 0.5
	patch([PackedVector2Array([middle - h, middle + Vector2(h.x, -h.y), middle + h, middle + Vector2(-h.x, h.y)])], "grass", 0.0)


## Flat shapes of ground in one mesh.
func patch(shapes: Array, look: String, y: float) -> void:
	if shapes.is_empty():
		return
	if hilly:
		_sheets.append([shapes, look, y])
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for poly in shapes:
		for i in Geometry2D.triangulate_polygon(poly):
			_corner(st, poly[i], y)
	_lay(st, look)


## A strip of ground along a line, `side` metres right of it.
func ribbon(line: PackedVector2Array, half: float, look: String, y: float, side: float = 0.0, closed: bool = false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := []
	var n := line.size()
	var last := []
	for i in (n + 1 if closed else n):
		var a := line[posmod(i - 1, n)] if closed else line[maxi(i - 1, 0)]
		var b := line[posmod(i + 1, n)] if closed else line[mini(i + 1, n - 1)]
		var right := (b - a).normalized().orthogonal() * -1.0
		var row := [line[i % n] + right * (side - half), line[i % n] + right * (side + half)]
		if hilly and not last.is_empty():
			quads.append(PackedVector2Array([last[0], row[0], row[1], last[1]]))
		elif not last.is_empty():
			for p in [last[0], row[0], row[1], last[0], row[1], last[1]]:
				_corner(st, p, y)
		last = row
	if hilly:
		_sheets.append([quads, look, y])
	else:
		_lay(st, look)


## A round end, so two roads that meet leave no notch.
func disc(p: Vector2, radius: float, look: String, y: float) -> void:
	var poly := PackedVector2Array()
	for i in 14:
		poly.append(p + Vector2.from_angle(i * TAU / 14.0) * radius)
	patch([poly], look, y)


func _corner(st: SurfaceTool, p: Vector2, y: float) -> void:
	st.set_normal(Vector3.UP)
	st.set_uv(p / 6.0)
	st.add_vertex(Vector3(p.x, y, p.y))


func _lay(st: SurfaceTool, look: String) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = ground(look)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ── things ───────────────────────────────────────────────────────────────────

## Put one thing from the kit on the ground; `solid` > 0 gives it a round collider that wide.
func stand(part: String, p: Vector2, yaw: float, solid: float = 0.0, size: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = parts[part]
	mi.position = Vector3(p.x, 0, p.y)
	mi.rotation.y = yaw
	mi.scale = Vector3.ONE * size
	mi.visibility_range_end = 320.0
	add_child(mi)
	sit(mi)
	if solid > 0.0:
		block(p, solid)
	return mi


## A building: seen from further off, and solid in its own shape.
func build(part: String, p: Vector2, yaw: float, size: float = 1.0, solid: bool = true) -> MeshInstance3D:
	var mi := stand(part, p, yaw, 0.0, size)
	mi.visibility_range_end = 1200.0
	buildings.append(mi)
	if solid:
		if not _shapes.has(part):
			_shapes[part] = parts[part].create_trimesh_shape()
		_wall(mi, _shapes[part], Vector3.ZERO)
	return mi


func block(p: Vector2, radius: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 3.0
	sit(_wall(self, shape, Vector3(p.x, 1.5, p.y)))


## A straight wall you can't see. size = across, up, along.
func barrier(p: Vector2, size: Vector3, yaw: float) -> Node3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var hold := Node3D.new()
	hold.position = Vector3(p.x, 0, p.y)
	hold.rotation.y = yaw
	add_child(hold)
	sit(hold)
	_wall(hold, shape, Vector3(0, size.y * 0.5, 0))
	return hold


## White rail fence from one point to another.
func fence(a: Vector2, b: Vector2) -> void:
	var way := (b - a).normalized()
	var yaw := atan2(-way.y, way.x)
	for i in int(a.distance_to(b) / 4.0):
		var rail := stand("Fence", a + way * (i * 4.0 + 2.0), yaw)
		_sitting.back()[1] = "lean"
		var shape := BoxShape3D.new()
		shape.size = Vector3(4.0, 1.3, 0.3)
		_wall(rail, shape, Vector3(0, 0.65, 0))


## Something you can't drive through. The near-miss sensor sees it too.
func _wall(on: Node3D, shape: Shape3D, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4
	body.add_to_group("wall")
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.position = at
	on.add_child(body)
	return body


## Painted words, `at` measured from the thing they are painted on.
func words(on: Node3D, text: String, at: Vector3, height: float, color: String, width: float = 0.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = LETTERS
	l.font_size = 96
	l.outline_size = 0
	l.pixel_size = height / 96.0
	if width > 0.0:
		var wide := LETTERS.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 96).x
		l.pixel_size = minf(l.pixel_size, width / wide)
	l.modulate = Color(color)
	l.position = at
	l.visibility_range_end = 260.0
	on.add_child(l)


# ── crops and trees ──────────────────────────────────────────────────────────

## Many of one thing. `turn` = how far each may be turned, `tall` = [shortest, tallest]. `flat` = cars drive it flat,
## unless it's `firm`: then it only leans with the ground, like a fence.
func plant(part: String, spots: PackedVector2Array, rng: RandomNumberGenerator, turn: float, tall: Array, seen: float, flat: bool = false, yaw: float = 0.0, firm: bool = false) -> void:
	if hilly and _heights.is_empty():
		_sown.append([part, spots, rng, turn, tall, seen, flat, yaw, firm])
		return
	var chunk := CHUNK if flat else CHUNK * 2.0          # crops are thick on the ground, trees aren't
	var plots := {}
	for p in spots:
		plots.get_or_add(Vector2i((p / chunk).floor()), []).append(p)
	for key in plots:
		var here : Array = plots[key]
		var middle := (Vector2(key) + Vector2(0.5, 0.5)) * chunk
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = parts[part]
		mm.instance_count = here.size()
		var placed : Array[Transform3D] = []
		for i in here.size():
			var h := rng.randf_range(tall[0], tall[1])
			var b := Basis(Vector3.UP, yaw + rng.randf_range(-turn, turn)).scaled(Vector3(1.0, h, 1.0) if flat else Vector3.ONE * h)
			placed.append(Transform3D(tilt(here[i]) * b if flat else b, _foot(here[i], middle, flat)))
			mm.set_instance_transform(i, placed[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = Vector3(middle.x, 0, middle.y)        # the distance to it is measured from here
		node.visibility_range_end = seen
		if parts.has(part + "Far"):                       # a plainer one takes over in the distance
			var far : MultiMeshInstance3D = node.duplicate()
			far.multimesh = MultiMesh.new()
			far.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			far.multimesh.mesh = parts[part + "Far"]
			far.multimesh.instance_count = mm.instance_count
			for i in here.size():
				far.multimesh.set_instance_transform(i, placed[i])
			far.visibility_range_begin = PLAIN
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = PLAIN
			add_child(far)
		if flat:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if not firm:
				_crops.get_or_add(key, []).append({"mm": mm, "spots": here, "middle": middle, "yaw": yaw})
		add_child(node)


## Crops the car drives over are flattened, and stay flat.
func flatten(p: Vector2) -> void:
	var mid := Vector2i((p / CHUNK).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for plot in _crops.get(mid + Vector2i(x, y), []):
				for i in plot["spots"].size():
					var s : Vector2 = plot["spots"][i]
					var off := (s - p).rotated(plot["yaw"])
					if absf(off.x) < 2.2 and absf(off.y) < 1.8:
						var b := Basis(Vector3.UP, plot["yaw"]).scaled(Vector3(1.3, 0.08, 1.3))
						plot["mm"].set_instance_transform(i, Transform3D(tilt(s) * b, _foot(s, plot["middle"], true) + Vector3(0, 0.02, 0)))


## Where a plant goes in its square. A tree's foot is sunk a little, so the low side of a slope shows no gap.
func _foot(p: Vector2, middle: Vector2, flat: bool) -> Vector3:
	return Vector3(p.x - middle.x, height(p) - (0.0 if flat or not hilly else 0.12), p.y - middle.y)


# ── hills ────────────────────────────────────────────────────────────────────

## Keep the ground level here, for a building or a jump: `radius` round the line from `p` to `to`, easing out over
## `blend` metres. `at` = how high; left out, it's as high as the land is there.
func level(p: Vector2, radius: float, blend: float, at: float = INF, to: Vector2 = Vector2.INF) -> void:
	_pads.append([p, p if to == Vector2.INF else to, radius, blend, at, at != INF])


## Water is level, and so are its banks.
func wet(line: PackedVector2Array, radius: float, blend: float) -> void:
	for i in range(0, line.size() - 1, 4):
		level(line[i], radius, blend, 0.0, line[mini(i + 4, line.size() - 1)])


## Colour whole squares of the ground itself: a field.
func paint(r: Rect2, look: String) -> void:
	if not hilly:
		patch([PackedVector2Array([r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)])], look, 0.015)
		return
	for x in range(roundi((r.position.x + span.x) / STEP), roundi((r.end.x + span.x) / STEP)):
		for z in range(roundi((r.position.y + span.y) / STEP), roundi((r.end.y + span.y) / STEP)):
			_paint[Vector2i(x, z)] = look


## Put a thing on the ground where it is, once the ground is known. "lean" = tip it along the slope, like a fence.
func sit(node: Node3D, how: String = "") -> void:
	if hilly:
		_sitting.append([node, how])


## How high the ground is: exactly the triangle you see there.
func height(p: Vector2) -> float:
	if _heights.is_empty():
		return 0.0
	var g := (p + span) / STEP
	var x := clampi(int(g.x), 0, _wide - 2)
	var z := clampi(int(g.y), 0, _deep - 2)
	var fx := clampf(g.x - x, 0.0, 1.0)
	var fz := clampf(g.y - z, 0.0, 1.0)
	var i := z * _wide + x
	if fx > fz:                                       # the corner between the two triangles runs from (0, 0) to (1, 1)
		return _heights[i] + (_heights[i + 1] - _heights[i]) * fx + (_heights[i + _wide + 1] - _heights[i + 1]) * fz
	return _heights[i] + (_heights[i + _wide + 1] - _heights[i + _wide]) * fx + (_heights[i + _wide] - _heights[i]) * fz


## How steep it is, along x and z (0.1 = a metre up in ten).
func lean(p: Vector2) -> Vector2:
	if _heights.is_empty():
		return Vector2.ZERO
	var g := ((p + span) / STEP).clamp(Vector2.ZERO, Vector2(_wide - 1.001, _deep - 1.001))
	var i := int(g.y) * _wide + int(g.x)
	return _leans[i].lerp(_leans[i + 1], fposmod(g.x, 1.0)).lerp(_leans[i + _wide].lerp(_leans[i + _wide + 1], fposmod(g.x, 1.0)), fposmod(g.y, 1.0))


## Tips a thing over so it's square to the ground.
func tilt(p: Vector2) -> Basis:
	var s := lean(p)
	return Basis(Quaternion(Vector3.UP, Vector3(-s.x, 1.0, -s.y).normalized())) if s != Vector2.ZERO else Basis.IDENTITY


## Shape the ground, then lay and stand everything on it.
func settle() -> void:
	_shape_ground()
	_draw_ground()
	_lay_sheets()
	for s in _sitting:
		var n : Node3D = s[0]
		var p := Vector2(n.position.x, n.position.z)
		n.position.y += height(p)
		if s[1] == "lean":
			var along := Vector2(n.basis.x.x, n.basis.x.z).normalized()
			n.rotation.z = atan2(height(p + along * 2.0) - height(p - along * 2.0), 4.0)
	for s in _sown:
		plant.callv(s)
	_sheets.clear()
	_sitting.clear()
	_sown.clear()


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _raw(p: Vector2) -> float:
	var h := sin(p.x / 47.0) * sin(p.y / 39.0) * 1.1                # fields are never quite flat
	for k in hills:
		var d := p.distance_to(Vector2(k[0], k[1])) / float(k[3])
		if d < 1.0:
			h += float(k[2]) * (0.5 + 0.5 * cos(d * PI))
	var edge := span - p.abs()
	return h * _ease(minf(edge.x, edge.y) / 60.0)


## How far apart two pieces of level ground are, middle line to middle line.
static func _apart(a: Array, b: Array) -> float:
	var on := Geometry2D.get_closest_points_between_segments(a[0], a[1], b[0], b[1])
	return on[0].distance_to(on[1])


func _shape_ground() -> void:
	_wide = roundi(span.x * 2.0 / STEP) + 1
	_deep = roundi(span.y * 2.0 / STEP) + 1
	var out := PackedFloat32Array()
	out.resize(_wide * _deep)
	for k in hills + [null]:                          # each hill only touches the corners it reaches
		var box := Rect2(-span, span * 2.0)
		if k != null:
			box = box.intersection(Rect2(k[0] - k[3], k[1] - k[3], k[3] * 2.0, k[3] * 2.0))
		var a := Vector2i(((box.position + span) / STEP).floor())
		var b := Vector2i(((box.end + span) / STEP).ceil())
		for z in range(a.y, mini(b.y + 1, _deep)):
			for x in range(a.x, mini(b.x + 1, _wide)):
				var px := x * STEP - span.x
				var pz := z * STEP - span.y
				if k == null:
					out[z * _wide + x] = (out[z * _wide + x] + sin(px / 47.0) * sin(pz / 39.0) * 1.1) \
						* _ease(minf(span.x - absf(px), span.y - absf(pz)) / 60.0)
				else:
					var d : float = sqrt((px - k[0]) * (px - k[0]) + (pz - k[1]) * (pz - k[1])) / k[3]
					if d < 1.0:
						out[z * _wide + x] += k[2] * (0.5 + 0.5 * cos(d * PI))
	# level ground. Where two pieces of it reach each other, each counts for less the deeper you are in the other.
	for pad in _pads:
		if pad[4] == INF:
			var mid : Vector2 = (pad[0] + pad[1]) * 0.5
			pad[4] = _raw(mid)
			for other in _pads:                       # beside the creek, a yard is as low as the bank
				if other[5]:
					var d := mid.distance_to(Geometry2D.get_closest_point_to_segment(mid, other[0], other[1]))
					pad[4] *= _ease((d - other[2]) / other[3])
	var pairs := []                                   # neighbours at very different heights meet each other halfway
	for i in _pads.size():
		for k in i:
			var gap : float = maxf(_apart(_pads[i], _pads[k]) - _pads[i][2] - _pads[k][2], 0.0)
			if gap < 200.0 and not (_pads[i][5] and _pads[k][5]):
				pairs.append([_pads[i], _pads[k], gap * GENTLE])
	for turn in 100:
		for pair in pairs:
			var a : Array = pair[0]
			var b : Array = pair[1]
			var over : float = absf(a[4] - b[4]) - pair[2]
			if over > 0.0:
				over *= signf(a[4] - b[4]) * (1.0 if a[5] or b[5] else 0.5)
				a[4] -= 0.0 if a[5] else over
				b[4] += 0.0 if b[5] else over
	var near := {}                                    # corner -> [how much each pad counts, its height, ...]
	for pad in _pads:
		var box := Rect2(pad[0], Vector2.ZERO).expand(pad[1]).grow(pad[2] + pad[3]).intersection(Rect2(-span, span * 2.0))
		var a := Vector2i(((box.position + span) / STEP).floor())
		var b := Vector2i(((box.end + span) / STEP).ceil())
		for z in range(a.y, mini(b.y + 1, _deep)):
			for x in range(a.x, mini(b.x + 1, _wide)):
				var p := Vector2(x, z) * STEP - span
				var w := 1.0 - _ease((p.distance_to(Geometry2D.get_closest_point_to_segment(p, pad[0], pad[1])) - pad[2]) / pad[3])
				if w > 0.0:
					near.get_or_add(z * _wide + x, []).append(Vector2(minf(w, 0.9999), pad[4]))
	for i in near:
		var all := 1.0
		for n in near[i]:
			all *= 1.0 - n.x
		var sum := out[i] * all
		var total := all
		for n in near[i]:
			var w : float = n.x * all / (1.0 - n.x)
			sum += w * n.y
			total += w
		out[i] = sum / total
	var locked := {}
	for i in near:
		if near[i].any(func(n): return n.x > 0.999):
			locked[i] = true
	for turn in 3:
		_soften(out, locked)
	_leans.resize(out.size())
	for z in _deep:
		for x in _wide:
			var i := z * _wide + x
			if x > 0 and z > 0 and x < _wide - 1 and z < _deep - 1:
				_leans[i] = Vector2(out[i + 1] - out[i - 1], out[i + _wide] - out[i - _wide]) / (STEP * 2.0)
	_heights = out


## Wherever it's too steep, spread the climb out over more ground, leaving the level places alone.
func _soften(out: PackedFloat32Array, locked: Dictionary) -> void:
	var steep := {}
	for z in range(4, _deep - 4):
		for x in range(4, _wide - 4):
			var i := z * _wide + x
			var a := out[i + 1] - out[i - 1]
			var b := out[i + _wide] - out[i - _wide]
			if a * a + b * b > pow(STEEP * STEP * 2.0, 2.0):
				for n in range(-4, 5):
					steep[i + n] = true
					steep[i + n * _wide] = true
	var free := steep.keys().filter(func(i): return not locked.has(i) and i % _wide > 0 and i % _wide < _wide - 1 and i > _wide and i < out.size() - _wide)
	for turn in 25:
		for i in free:
			out[i] = (out[i - 1] + out[i + 1] + out[i - _wide] + out[i + _wide]) * 0.25


## The ground itself, a tile at a time, with the fields' squares in their own colours. Cars drive on these same triangles.
func _draw_ground() -> void:
	for tz in range(0, _deep - 1, TILE):
		for tx in range(0, _wide - 1, TILE):
			var w := mini(TILE, _wide - 1 - tx)
			var d := mini(TILE, _deep - 1 - tz)
			var pts := PackedVector3Array()
			var normals := PackedVector3Array()
			var uvs := PackedVector2Array()
			for z in range(tz, tz + d + 1):
				for x in range(tx, tx + w + 1):
					var i := z * _wide + x
					var p := Vector2(x, z) * STEP - span
					pts.append(Vector3(p.x, _heights[i], p.y))
					normals.append(Vector3(-_leans[i].x, 1.0, -_leans[i].y).normalized())
					uvs.append(p / 6.0)
			var index := {}
			for z in d:
				for x in w:
					var look : String = _paint.get(Vector2i(tx + x, tz + z), "grass")
					if not index.has(look):
						index[look] = PackedInt32Array()
					var i := z * (w + 1) + x
					index[look].append_array([i, i + 1, i + w + 2, i, i + w + 2, i + w + 1])
			var mesh := ArrayMesh.new()
			for look in index:
				_surface(mesh, look, pts, normals, uvs, index[look])
			var mi := _show(mesh)
			var body := StaticBody3D.new()
			var col := CollisionShape3D.new()
			col.shape = mesh.create_trimesh_shape()
			body.add_child(col)
			mi.add_child(body)


func _surface(mesh: ArrayMesh, look: String, pts: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, index = null) -> void:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = pts
	all[Mesh.ARRAY_NORMAL] = normals
	all[Mesh.ARRAY_TEX_UV] = uvs
	all[Mesh.ARRAY_INDEX] = index
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	mesh.surface_set_material(mesh.get_surface_count() - 1, ground(look))


func _show(mesh: ArrayMesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Roads and yards are cut along the ground's own triangles, so they lie on it exactly: nothing pokes through.
func _lay_sheets() -> void:
	var cut := []
	cut.resize(_sheets.size())
	var job := WorkerThreadPool.add_group_task(func(i): cut[i] = _cut(_sheets[i]), _sheets.size())
	WorkerThreadPool.wait_for_group_task_completion(job)
	var tiles := {}                                   # [tile, look] -> its pieces, so what's behind you costs nothing
	for i in cut.size():
		for tile in cut[i]:
			tiles.get_or_add([tile, _sheets[i][1]], []).append(cut[i][tile])
	for key in tiles:
		var pts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		for bit in tiles[key]:
			pts.append_array(bit[0])
			normals.append_array(bit[1])
			uvs.append_array(bit[2])
		var mesh := ArrayMesh.new()
		_surface(mesh, key[1], pts, normals, uvs)
		_show(mesh)


## One sheet, cut up: tile -> [corners, normals, uvs].
func _cut(sheet: Array) -> Dictionary:
	var out := {}
	for poly : PackedVector2Array in sheet[0]:
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			box = box.expand(p)
		var a := Vector2i(((box.position + span) / STEP).floor()).clamp(Vector2i.ZERO, Vector2i(_wide - 2, _deep - 2))
		var b := Vector2i(((box.end + span) / STEP).floor()).clamp(Vector2i.ZERO, Vector2i(_wide - 2, _deep - 2))
		var rim := {}                                 # a big one: only the squares its outline runs through need cutting
		var big := (b.x - a.x) * (b.y - a.y) > 60
		if big:
			for i in poly.size():
				var to := poly[(i + 1) % poly.size()]
				var bits := int(ceil(poly[i].distance_to(to)))
				for k in bits + 1:
					var c := Vector2i(((poly[i].lerp(to, float(k) / maxi(bits, 1)) + span) / STEP).floor())
					for n in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
						rim[c + n] = true
		for z in range(a.y, b.y + 1):
			for x in range(a.x, b.x + 1):
				var o := Vector2(x, z) * STEP - span
				var far := o + Vector2(STEP, STEP)
				var whole := big and not rim.has(Vector2i(x, z))
				if whole and not Geometry2D.is_point_in_polygon((o + far) * 0.5, poly):
					continue
				for tri in [PackedVector2Array([o, Vector2(far.x, o.y), far]), PackedVector2Array([o, far, Vector2(o.x, far.y)])]:
					for bit in ([tri] if whole else Geometry2D.intersect_polygons(tri, poly)):
						if bit.size() < 3:
							continue
						var tile := Vector2i(x, z) / (TILE * 2)
						if not out.has(tile):
							out[tile] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
						_fan(out[tile], bit, sheet[2])
	return out


func _fan(out: Array, bit: PackedVector2Array, y: float) -> void:
	var order := Geometry2D.triangulate_polygon(bit)
	for i in range(0, order.size(), 3):
		var a := bit[order[i]]
		var b := bit[order[i + 1]]
		var c := bit[order[i + 2]]
		for p in ([a, b, c] if (b - a).cross(c - a) > 0.0 else [a, c, b]):
			var s := lean(p)
			out[0].append(Vector3(p.x, height(p) + y, p.y))
			out[1].append(Vector3(-s.x, 1.0, -s.y).normalized())
			out[2].append(p / 6.0)
