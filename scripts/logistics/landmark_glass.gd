# landmark_glass.gd — every place worth finding in The Heights has its own kind of window glass, so you can tell
# them apart from the car. data/heights_glass.json says which glass goes where; the tiles are rendered by
# tools/blender/heights_glass.py.
#
# The map's windows share two plain materials across a whole block, so this lays a thin patterned pane over the
# windows of one building and leaves its neighbours alone.
class_name LandmarkGlass
extends RefCounted

const DATA_PATH := "res://data/heights_glass.json"
const TILE_DIR := "res://assets/heights2/glass/"
const WINDOWS := ["hb_glass", "hb_glass_block", "hb_glass_dark", "hb_glass_atrium"]
const LIT := ["hb_lounge_glow", "hb_lab_glow"]      # shop windows with the lights on
const PROUD := 0.03                                 # metres the pane stands in front of the old one
const FRONT := 0.6                                  # a box reaches this far past the stop's own spot
const SEEN_FROM := 700.0

static func looks() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))["looks"]

## Glaze the whole map. `stops` = heights2.json's stops + taprooms. Returns {landmark name: square metres of new glass}.
static func dress(map: Node3D, stops: Array) -> Dictionary:
	var at := {}
	for s in stops:
		at[str(s["name"])] = s
	var done := {}
	var all := looks()
	for look in all:
		done[str(look["name"])] = 0.0
	for node in map.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var kind := str(src.resource_name) if src != null else ""
			var lit: bool = kind in LIT
			if not lit and not kind in WINDOWS:
				continue
			var here := all.filter(func(l): return _may_be_on(l, mi, map, at))
			if here.is_empty():
				continue
			var arr := mi.mesh.surface_get_arrays(s)
			for look in here:
				done[str(look["name"])] += _glaze(mi, arr, look, at.get(str(look["name"]), {}), lit)
	return done

static func _may_be_on(look: Dictionary, mi: MeshInstance3D, map: Node3D, at: Dictionary) -> bool:
	if look.has("node"):
		return str(mi.name).begins_with(str(look["node"]))
	var top: Node = mi
	while top.get_parent() != null and top.get_parent() != map:
		top = top.get_parent()
	if look.has("model"):
		return str(top.name).begins_with("Model_%s_" % look["model"])
	if str(top.name).begins_with("Model_") or not at.has(str(look["name"])):
		return false
	var pos: Array = at[str(look["name"])]["pos"]
	var box := mi.global_transform * mi.get_aabb()
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow(1.0).has_point(Vector2(pos[0], pos[1])) \
		or box.get_center().distance_to(Vector3(pos[0], box.get_center().y, pos[1])) < 40.0 + box.size.length() * 0.5

## Lay `look`'s glass over the triangles of one surface that belong to that building.
static func _glaze(mi: MeshInstance3D, arr: Array, look: Dictionary, stop: Dictionary, lit: bool) -> float:
	var xf := mi.global_transform
	var back := xf.affine_inverse()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx := PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] is PackedInt32Array:
		idx = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array(range(verts.size()))
	var origin := xf.origin
	var out := Vector3.ZERO
	if look.has("box"):
		origin = Vector3(stop["pos"][0], 0, stop["pos"][1])
		out = Vector3(stop["out"][0], 0, stop["out"][1]).normalized()
	var along := Vector3(-out.z, 0, out.x)
	var tile: Texture2D = load(TILE_DIR + str(look["pattern"]) + ".png")
	var size := float(look["size"])
	var tall := size * tile.get_height() / tile.get_width()
	var area := 0.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for t in range(0, idx.size() - 2, 3):
		var p := [xf * verts[idx[t]], xf * verts[idx[t + 1]], xf * verts[idx[t + 2]]]
		if look.has("box"):
			var mid: Vector3 = (p[0] + p[1] + p[2]) / 3.0 - origin
			var u := mid.dot(along)
			var d := mid.dot(out)
			if u < look["box"][0] or u > look["box"][1] or d < look["box"][2] or d > FRONT:
				continue
		var n := (xf.basis * (norms[idx[t]] + norms[idx[t + 1]] + norms[idx[t + 2]])).normalized()
		if absf(n.y) > 0.7:
			continue                                   # a skylight or a sill, not a window
		var right := Vector3.UP.cross(n).normalized()
		for v: Vector3 in p:
			var from := v - origin
			st.set_uv(Vector2(from.dot(right) / size, -v.y / tall))
			st.set_normal(back.basis * n)
			st.add_vertex(back * (v + n * PROUD))
		area += (p[1] - p[0]).cross(p[2] - p[0]).length() * 0.5
	if area <= 0.0:
		return 0.0
	var pane := MeshInstance3D.new()
	pane.name = "LandmarkGlass"
	pane.mesh = st.commit()
	pane.material_override = _material(look, tile, lit)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pane.visibility_range_end = SEEN_FROM
	mi.add_child(pane)
	return area

## Still a StandardMaterial3D called "…glass…", so headlights and underglow reflect in it (CarLights).
static func _material(look: Dictionary, tile: Texture2D, lit: bool) -> StandardMaterial3D:
	var tint := Color(look["tint"][0], look["tint"][1], look["tint"][2])
	var m := StandardMaterial3D.new()
	m.resource_name = "hb_glass_" + str(look["pattern"])
	m.albedo_texture = tile
	m.albedo_color = tint * (0.55 if lit else 0.6)
	m.albedo_color.a = 1.0
	if lit:                                  # the drinkers and bottles inside still show through
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.72
	m.roughness = 0.15
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission = tint
	m.emission_texture = tile
	m.emission_energy_multiplier = 0.55 if lit else 0.25
	return m
