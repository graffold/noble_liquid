# new_heights.gd — NEW HEIGHTS test-drive map (user 2026-11-10: "put this into the game, but as New Heights, have it
# be accessible for test driving like the other ones"). A SEPARATE map: the old Heights (heights_campus.tscn) stays.
# Everything comes from Blender (art work/buildings 3d/export_new_heights_glb.py -> assets/new_heights/*.glb +
# new_heights.json): the campus hill + buildings, Scott's Addition, Main Street, Church Hill, the park + rail yard,
# the stadium and its lots, and the two buyable taprooms (run-down until bought; the pause menu can flip them).
# Collision is built here from the meshes themselves: flat stuff (ground, roads, lots, lawns) = trimesh per material
# so the van knows road from grass; standing stuff (buildings, trees, walls) = trimesh, minus glass/signs/trim detail.
extends Node3D

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")
const DATA_PATH := "res://assets/new_heights/new_heights.json"
const FLAT_H : float = 1.2              # a mesh no taller than this is ground (road / lot / lawn / verge)
const GRASS_KEYS := ["grass", "lawn", "nh_campus", "turf", "verge", "meadow", "hedge_base", "soil", "weeds", "dirt"]
const NO_COLLIDE := ["Glass", "GlassShine", "Signs", "Trim", "Lamps", "Lights", "Text", "Shine"]
const SMALL := ["Signs", "Glass", "GlassShine", "Lamps", "Patio", "Towers", "Lights", "Text", "Outdoor", "Trees", "Tracks"]

@export var smooth_motion : bool = true
var data : Dictionary = {}
var _van = null
var _vehicle_index : int = 0
var _start := Vector3.ZERO
var _start_yaw : float = 0.0
var _hud : Label = null
var _paused : bool = false
var _pause_layer : CanvasLayer = null
var _resume_btn : Button = null
var _tap_btn : Button = null
var _tap_fixed : bool = false
var _groups : Dictionary = {}           # collection name -> its GLB instance
var _mason = null                       # a MillDistrict helper: its generated brick materials
var stats : Dictionary = {"meshes": 0, "ground_shapes": 0, "solid_shapes": 0, "tris": 0}

func _exit_tree() -> void:
	if smooth_motion:
		get_tree().physics_interpolation = false
	if _mason != null:
		_mason.free()

func _sync_smooth_setting() -> void:
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		smooth_motion = bool(gs.smooth_motion)

func _ready() -> void:
	_sync_smooth_setting()
	if smooth_motion:
		get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		get_tree().physics_interpolation = true
	get_tree().paused = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("[NewHeights] missing %s (run export_new_heights_glb.py)" % DATA_PATH)
		return
	data = JSON.parse_string(f.get_as_text())
	_mason = load("res://scripts/logistics/mill_district.gd").new()
	_build_environment()
	_build_models()
	_set_taprooms(false)
	_build_stop_labels()
	_build_hud()
	_build_pause_menu()
	_find_start()
	var dr0 = get_node_or_null("/root/DeliveryRoutes")
	if dr0 and dr0.get("van_vehicle") != null:
		_vehicle_index = clampi(int(dr0.van_vehicle), 0, VDB.all_types().size() - 1)
	_spawn_van()
	var rd = load("res://scripts/logistics/nh_route_driver.gd").new()
	rd.name = "NhRouteDriver"
	rd.nh = self
	add_child(rd)
	print("[NewHeights] %d meshes, %d ground + %d solid collision shapes, %d stops" % [
		stats["meshes"], stats["ground_shapes"], stats["solid_shapes"], (data.get("stops", []) as Array).size()])


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.30, 0.50, 0.80)
	sm.sky_horizon_color = Color(0.82, 0.80, 0.74)
	sm.ground_horizon_color = Color(0.62, 0.64, 0.52)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.80, 0.80)
	env.fog_density = 0.00035
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48), deg_to_rad(32), 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


# ── the Blender map: one GLB per district collection ────────────────────────
func _build_models() -> void:
	var ground := StaticBody3D.new()          # one body per surface class: the van's ray asks which one it hit
	ground.name = "GroundPaved"
	ground.collision_layer = 1
	ground.collision_mask = 0
	add_child(ground)
	var grass := StaticBody3D.new()
	grass.name = "GroundGrass"
	grass.collision_layer = 1
	grass.collision_mask = 0
	grass.set_meta("grass", true)
	add_child(grass)
	var solid := StaticBody3D.new()
	solid.name = "Solid"
	solid.collision_layer = 1 | 4
	solid.collision_mask = 0
	solid.add_to_group("wall")
	add_child(solid)
	for e in data["files"]:
		var res = load(str(e["glb"]))
		if res == null:
			push_warning("[NewHeights] missing %s (import the project once)" % e["glb"])
			continue
		var inst : Node3D = res.instantiate()
		inst.name = str(e["group"])
		add_child(inst)
		_groups[str(e["group"])] = inst
		var is_tap : bool = str(e["group"]).begins_with("NH_Tap")
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			if m.mesh == null:
				continue
			stats["meshes"] += 1
			_fix_materials(m)
			_lod(m)
			_mason._masonry(m)
			if is_tap:
				continue                         # taproom collision is added per state (_set_taprooms)
			_collide(m, ground, grass, solid)
	# the taprooms: own bodies so the bought / unbought state swaps collision with the look
	for st in ["NH_TapRundown", "NH_TapFixed"]:
		if not _groups.has(st):
			continue
		var body := StaticBody3D.new()
		body.name = st + "_Solid"
		body.collision_layer = 1 | 4
		body.collision_mask = 0
		body.add_to_group("wall")
		add_child(body)
		var gb := StaticBody3D.new()
		gb.name = st + "_Ground"
		gb.collision_layer = 1
		gb.collision_mask = 0
		add_child(gb)
		for mi in (_groups[st] as Node).find_children("*", "MeshInstance3D", true, false):
			_collide(mi as MeshInstance3D, gb, gb, body)
		_groups[st + "_bodies"] = [body, gb]

## node name without Blender's ".004" duplicate suffix (Godot turns it into "_004")
static func _base(n: String) -> String:
	var r := RegEx.create_from_string("[._]\\d{3}$")
	return r.sub(n, "")

func _collide(m: MeshInstance3D, ground: StaticBody3D, grass: StaticBody3D, solid: StaticBody3D) -> void:
	var nm := _base(str(m.name))
	var aabb : AABB = m.get_aabb()
	var flat : bool = aabb.size.y <= FLAT_H
	if not flat:
		for k in NO_COLLIDE:
			if nm.ends_with(k) or nm.contains("_" + k):
				return
	var xf : Transform3D = m.global_transform if m.is_inside_tree() else Transform3D.IDENTITY
	for s in m.mesh.get_surface_count():
		var arr : Array = m.mesh.surface_get_arrays(s)
		var verts : PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		var faces := PackedVector3Array()
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			faces.resize((idx as PackedInt32Array).size())
			var ii : PackedInt32Array = idx
			for i in ii.size():
				faces[i] = xf * verts[ii[i]]
		else:
			faces.resize(verts.size())
			for i in verts.size():
				faces[i] = xf * verts[i]
		if faces.size() < 3:
			continue
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		stats["tris"] += faces.size() / 3
		if flat:
			var mat = m.get_active_material(s)
			var mname : String = (str(mat.resource_name) if mat != null else "").to_lower()
			var is_grass := false
			for k in GRASS_KEYS:
				if mname.contains(k):
					is_grass = true
			(grass if is_grass else ground).add_child(cs)
			stats["ground_shapes"] += 1
		else:
			solid.add_child(cs)
			stats["solid_shapes"] += 1

## glTF brings Blender's toon-tuned colours in pale + shiny (the lawns read cyan-white under the Godot sun): every
## lawn gets the old Heights' speckled grass, and nothing but glass / chrome keeps a specular sheen.
const GRASS_PALETTE := [Color(0.36,0.44,0.24), Color(0.30,0.40,0.20), Color(0.46,0.52,0.32)]
var _grass_mat : StandardMaterial3D = null
var _mat_done : Dictionary = {}
func _fix_materials(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		if not (src is StandardMaterial3D):
			continue
		var nm : String = str(src.resource_name).to_lower()
		if (nm.contains("grass") and not nm.contains("gold")) or nm.contains("nh_campus") or nm.contains("lawn"):
			mi.set_surface_override_material(i, _grass())
			continue
		if _mat_done.has(src):
			continue
		_mat_done[src] = true
		var sm := src as StandardMaterial3D
		if not (nm.contains("glass") or nm.contains("chrome")):
			sm.metallic_specular = 0.0
			# pale stone / paint blew out to pure white under the sun (the stadium, cream houses): cap the brightest
			# channel, keep the hue. Glowing surfaces keep their colour.
			var c : Color = sm.albedo_color
			var top : float = maxf(c.r, maxf(c.g, c.b))
			if top > 0.58 and not sm.emission_enabled:
				var k : float = 0.58 / top
				sm.albedo_color = Color(c.r * k, c.g * k, c.b * k, c.a)
		sm.roughness = maxf(sm.roughness, 0.15)

func _grass() -> StandardMaterial3D:
	if _grass_mat == null:
		var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
		img.fill(Color(0.33, 0.41, 0.22))
		var rng := RandomNumberGenerator.new()
		rng.seed = 1600
		for i in 900:
			var col : Color = GRASS_PALETTE[rng.randi() % GRASS_PALETTE.size()]
			var x := rng.randi() % 256
			var y := rng.randi() % 256
			var cs : int = 2 + (rng.randi() % 2)
			for dx in cs:
				for dy in cs:
					img.set_pixel((x + dx) % 256, (y + dy) % 256, col)
		img.generate_mipmaps()
		_grass_mat = StandardMaterial3D.new()
		_grass_mat.albedo_texture = ImageTexture.create_from_image(img)
		_grass_mat.metallic_specular = 0.0
		_grass_mat.roughness = 1.0
		_grass_mat.uv1_triplanar = true
		_grass_mat.uv1_world_triplanar = true
		_grass_mat.uv1_scale = Vector3(0.08, 0.08, 0.08)
		_grass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _grass_mat

## perf: small detail only near the car + no shadows; trim out to 420 m; the rest out to the fog
func _lod(mi: MeshInstance3D) -> void:
	var nm := _base(str(mi.name))
	var small := false
	for k in SMALL:
		if nm.ends_with(k):
			small = true
	if small:
		mi.visibility_range_end = 200.0
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif nm.ends_with("Trim"):
		mi.visibility_range_end = 320.0
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif mi.get_aabb().size.y <= FLAT_H:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # ground never needs to cast
	else:
		mi.visibility_range_end = 1100.0

## Buyable taprooms: run-down until bought. (Test map: the pause menu flips both.)
func _set_taprooms(fixed: bool) -> void:
	_tap_fixed = fixed
	for st in ["NH_TapRundown", "NH_TapFixed"]:
		if not _groups.has(st):
			continue
		var on : bool = (st == "NH_TapFixed") == fixed
		(_groups[st] as Node3D).visible = on
		for b in _groups.get(st + "_bodies", []):
			(b as StaticBody3D).process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
			for c in (b as Node).get_children():
				(c as CollisionShape3D).disabled = not on
	if _tap_btn != null:
		_tap_btn.text = "Taprooms: %s" % ("fixed up (bought)" if fixed else "run-down (for sale)")

## Floating names over every stop (test map: so you can find them)
func _build_stop_labels() -> void:
	var rows : Array = (data.get("stops", []) as Array).duplicate()
	for t in data.get("taprooms", []):
		var d : Dictionary = (t as Dictionary).duplicate()
		d["name"] = str(d["name"]) + "  (for sale)"
		rows.append(d)
	for s in rows:
		var p := Vector2(s["pos"][0], s["pos"][1])
		var o := Vector2(s["out"][0], s["out"][1])
		var at := p + o * 4.0
		var y := _ground_y(at.x, at.y)
		var l := Label3D.new()
		l.text = str(s["name"])
		l.font_size = 64
		l.pixel_size = 0.02
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = false
		l.modulate = Color(1.0, 0.92, 0.55)
		l.outline_size = 12
		l.outline_modulate = Color(0, 0, 0, 0.9)
		l.visibility_range_end = 260.0
		l.position = Vector3(at.x, y + 9.0, at.y)
		add_child(l)

func _ground_y(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 200.0, z), Vector3(x, -50.0, z))
	q.collision_mask = 1
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return float(r["position"].y) if not r.is_empty() else 0.0

## Start on the ring road (by Scott's Addition), facing along it
func _find_start() -> void:
	var ring : Array = data.get("ring", [])
	if ring.size() < 2:
		return
	var a := Vector2(ring[0][0], ring[0][1])
	var b := Vector2(ring[1][0], ring[1][1])
	_start = Vector3(a.x, 0.0, a.y)
	var d := (b - a).normalized()
	_start_yaw = atan2(-d.x, -d.y)


# ── van, HUD, input ──────────────────────────────────────────────────────────
func _spawn_van(at: Vector3 = Vector3.INF, yaw: float = INF) -> void:
	if _van != null and is_instance_valid(_van):
		_van.queue_free()
	var vt = VDB.at(_vehicle_index)
	var dv = load("res://scripts/logistics/delivery_vehicle.gd").new(vt.display_name)
	_van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	_van.vehicle = dv
	var p : Vector3 = _start if at == Vector3.INF else at
	_van.position = Vector3(p.x, _ground_y(p.x, p.z) + 1.5, p.z)
	_van.rotation.y = _start_yaw if yaw == INF else yaw
	_van.process_mode = Node.PROCESS_MODE_PAUSABLE
	_van.stick_to_ground = true
	add_child(_van)
	_van.reset_physics_interpolation()
	var cam = _van.get("_camera")
	if cam is Camera3D:
		(cam as Camera3D).near = 0.5            # depth precision (the Road Visibility Bot's fix for The Heights)
		(cam as Camera3D).far = 4000.0

func _reset_van() -> void:
	_spawn_van()

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(22, 18)
	_hud.add_theme_font_size_override("font_size", 20)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud)

## what's under the van: grass (slows it) or anything paved
func on_grass_at(p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p + Vector3(0, -4.0, 0))
	q.collision_mask = 1
	if _van != null and is_instance_valid(_van):
		q.exclude = [_van.get_rid()]
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	if r.is_empty():
		return true
	var c = r["collider"]
	return c != null and (c as Object).has_meta("grass")

func _process(_delta: float) -> void:
	if _van == null or not is_instance_valid(_van):
		return
	if _van.position.y < -40.0:
		_reset_van()
		return
	_van.on_grass = on_grass_at(_van.position)
	_van.on_dirt = false
	var mph : float = Vector3(_van.velocity.x, 0, _van.velocity.z).length() * 2.23694
	var boost : int = int(_van.get("boost") * 100.0) if _van.get("boost") != null else 0
	var flags : String = "  DRIFT!" if _van.get("drifting") else ""
	_hud.text = "NEW HEIGHTS · deliveries\n%s\n%.0f mph   boost %d%%%s\n%s\n[1-9] vehicle   [R] reset   START/Esc pause" % [
		VDB.at(_vehicle_index).display_name, mph, boost, flags, ("on grass" if _van.on_grass else "on road")]
	if _pad_y_pressed():
		_reset_van()

func _pad_y_pressed() -> bool:
	for pad in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_Y):
			return true
	return false

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _paused:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_R:
				_reset_van()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				_vehicle_index = clampi(e.keycode - KEY_1, 0, VDB.all_types().size() - 1)
				var here : Vector3 = _van.position if _van != null and is_instance_valid(_van) else _start
				var yaw : float = _van.rotation.y if _van != null and is_instance_valid(_van) else _start_yaw
				_spawn_van(here, yaw)

func _build_pause_menu() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 10
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_layer.visible = false
	add_child(_pause_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-160, -230)
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 10)
	_pause_layer.add_child(box)
	var title := Label.new()
	title.text = "PAUSED — New Heights"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)
	_resume_btn = _menu_button("Resume", box)
	_resume_btn.pressed.connect(_toggle_pause)
	_menu_button("📷  Camera  (K)", box).pressed.connect(func():
		_toggle_pause()
		if PhotoCamera3D.car_available(get_tree()):
			PhotoCamera3D.open_car(get_tree()))
	_menu_button("Reset Car", box).pressed.connect(func(): _toggle_pause(); _reset_van())
	_tap_btn = _menu_button("", box)
	_tap_btn.pressed.connect(func(): _set_taprooms(not _tap_fixed))
	_set_taprooms(_tap_fixed)
	_menu_button("Custom Gauges", box).pressed.connect(func(): _open_gauge_style(box))
	_menu_button("Test Track", box).pressed.connect(func(): _go("res://scenes/delivery_test_track_3d.tscn"))
	_menu_button("The New Heights 2.0 Remake", box).pressed.connect(func(): _go("res://scenes/heights2.tscn"))
	_menu_button("The Heights (old)", box).pressed.connect(func(): _go("res://scenes/heights_campus.tscn"))
	_menu_button("Crystal Oasis", box).pressed.connect(func(): _go("res://scenes/crystal_oasis.tscn"))
	_menu_button("Exit to Parking Lot", box).pressed.connect(_exit_to_outside)

func _menu_button(text: String, box: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 44)
	b.add_theme_font_size_override("font_size", 20)
	box.add_child(b)
	return b

func _toggle_pause() -> void:
	_paused = not _paused
	get_tree().paused = _paused
	_pause_layer.visible = _paused
	if _paused and _resume_btn:
		_resume_btn.grab_focus()

func _go(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)

func _exit_to_outside() -> void:
	get_tree().paused = false
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to("res://scenes/outside.tscn", Vector2(1750, 1180))
	else:
		get_tree().change_scene_to_file("res://scenes/outside.tscn")

func _open_gauge_style(menu: Control) -> void:
	menu.visible = false
	var panel := GaugeStylePanel.new()
	_pause_layer.add_child(panel)
	panel.closed.connect(func():
		menu.visible = true
		if _resume_btn:
			_resume_btn.grab_focus())
