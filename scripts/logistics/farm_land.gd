# farm_land.gd: the ground, dirt roads, crops and buildings Maple Meadows' driving maps are made of. The map and the
# dirt lesson both build with it, so they look the same. Things come from the farm kit (tools/blender/build_farm_kit.py)
# by name, and stand on flat ground at y = 0.
extends Node3D
class_name FarmLand

const KIT := preload("res://assets/maple_meadows/farm_kit.glb")
const LETTERS := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
const CHUNK : float = 40.0          # crops and trees are drawn in squares this big, so what is behind you costs nothing
const PLAIN : float = 130.0         # trees further off than this are drawn plainer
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
	var n := line.size()
	var last := []
	for i in (n + 1 if closed else n):
		var a := line[posmod(i - 1, n)] if closed else line[maxi(i - 1, 0)]
		var b := line[posmod(i + 1, n)] if closed else line[mini(i + 1, n - 1)]
		var right := (b - a).normalized().orthogonal() * -1.0
		var row := [line[i % n] + right * (side - half), line[i % n] + right * (side + half)]
		if not last.is_empty():
			for p in [last[0], row[0], row[1], last[0], row[1], last[1]]:
				_corner(st, p, y)
		last = row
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
	if solid > 0.0:
		block(p, solid)
	return mi


## A building: seen from further off, and solid in its own shape.
func build(part: String, p: Vector2, yaw: float, size: float = 1.0, solid: bool = true) -> MeshInstance3D:
	var mi := stand(part, p, yaw, 0.0, size)
	mi.visibility_range_end = 1200.0
	if solid:
		if not _shapes.has(part):
			_shapes[part] = parts[part].create_trimesh_shape()
		_wall(mi, _shapes[part], Vector3.ZERO)
	return mi


func block(p: Vector2, radius: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 3.0
	_wall(self, shape, Vector3(p.x, 1.5, p.y))


## A straight wall you can't see. size = across, up, along.
func barrier(p: Vector2, size: Vector3, yaw: float) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var hold := Node3D.new()
	hold.position = Vector3(p.x, 0, p.y)
	hold.rotation.y = yaw
	add_child(hold)
	_wall(hold, shape, Vector3(0, size.y * 0.5, 0))


## White rail fence from one point to another.
func fence(a: Vector2, b: Vector2) -> void:
	var way := (b - a).normalized()
	var yaw := atan2(-way.y, way.x)
	for i in int(a.distance_to(b) / 4.0):
		stand("Fence", a + way * (i * 4.0 + 2.0), yaw)
	barrier((a + b) * 0.5, Vector3(a.distance_to(b), 1.3, 0.3), yaw)


## Something you can't drive through. The near-miss sensor sees it too.
func _wall(on: Node3D, shape: Shape3D, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4
	body.add_to_group("wall")
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.position = at
	on.add_child(body)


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

## Many of one thing. `turn` = how far each may be turned, `tall` = [shortest, tallest]. `flat` = cars drive it flat.
func plant(part: String, spots: PackedVector2Array, rng: RandomNumberGenerator, turn: float, tall: Array, seen: float, flat: bool = false, yaw: float = 0.0) -> void:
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
			placed.append(Transform3D(b, Vector3(here[i].x - middle.x, 0, here[i].y - middle.y)))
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
						plot["mm"].set_instance_transform(i, Transform3D(b, Vector3(s.x - plot["middle"].x, 0.02, s.y - plot["middle"].y)))
