# Close-ups of the toon cargo (ridged kegs, textured cases) on the van + a G-force rattle check (needs a window):
#   Godot --path . -s res://tools/_cargo_shot.gd -- out=<dir>
# Packs a mixed pallet like _delivery_shot.gd, then shoots the bed parked, and again mid hard-brake / hard-turn
# (faked by kicking the van's velocity), and prints the biggest rattle offset/tilt (must stay inside the clamps).
extends SceneTree

var OUT := "user://"
var _scene = null
var _f : int = 0
var _cam : Camera3D = null
var _max_off : float = 0.0
var _max_tilt : float = 0.0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _setup() -> void:
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 1; tm.day = 2; tm.hour = 10
	tm.minute_of_day = 600.0
	tm._day_timer = (10.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck = {
		"Haze Craze": { "cases": 9, "can_cases": 9, "bottle_cases": 0, "bbl": 1.5 + VenueAccounts.SIXTEL_BBL,
			"keg_money_per_bbl": 380.0, "quality": 80.0, "style": "New England IPA" },
		"Bluff Line Pilsner": { "cases": 10, "can_cases": 0, "bottle_cases": 10, "bbl": 0.0,
			"keg_money_per_bbl": 380.0, "quality": 75.0, "style": "Pilsner" } }
	var orders := [["The Tap List", "craft_bar", 2, 1.0], ["Stadium Beer Depot", "bottle_shop", 10, 0.0],
		["Campus Pub", "pub", 0, VenueAccounts.SIXTEL_BBL], ["The Foundry", "dive_bar", 3, 0.5], ["Mama Rosa's", "restaurant", 4, 0.0]]
	for o in orders:
		var s := { "venue_id": "the_heights:" + str(o[0]).to_lower().replace(" ", "_"), "name": o[0], "borough": "the_heights",
			"type": o[1], "day": 1, "beer": "Haze Craze" if o[1] != "bottle_shop" else "Bluff Line Pilsner",
			"cases": o[2], "bbl": o[3], "status": "loaded", "late": false }
		dr.stops.append(s)
		dr.ensure_invoice(s, int(o[2]) if o[1] != "bottle_shop" else 0)
	_scene = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_scene)

func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(OUT + name + ".png")
	print("[shot] ", name)

func _pack(view) -> void:
	var st = view.stack
	var put := func(cv: String, pos: Vector2, brand: String, rot: bool = false):
		st.add_dropped(cv, pos, "up", rot, brand)
		view.available[brand][cv] = int(view.available[brand][cv]) - 1
	for p in st.layer_pattern("bottle_case_full"):
		put.call("bottle_case_full", p["pos"], "Bluff Line Pilsner", p["rot"])
	for pos in [Vector2(9, 9), Vector2(9, 31), Vector2(27, 9)]:
		put.call("keg_half_full", pos, "Haze Craze")
	put.call("keg_sixth_full", Vector2(27, 31), "Haze Craze")
	for pos in [Vector2(9, 9), Vector2(9, 31), Vector2(27, 9)]:
		for k in 3:
			put.call("can_case_full", pos, "Haze Craze")
	view._render()
	print("[pack] valid=", st.all_valid(), " pieces=", st.unit_count())

func _aim(van, from_local: Vector3) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		_cam.fov = 40.0
		root.add_child(_cam)
	var body = van._body
	var tgt : Vector3 = body.global_transform * Vector3(0, van._bed_y + 0.55, van._cargo_z)
	_cam.global_position = body.global_transform * from_local
	_cam.look_at(tgt, Vector3.UP)
	_cam.make_current()

func _track(van) -> void:
	for r in van._rattle:
		_max_off = maxf(_max_off, (r["off"] as Vector3).length())
		_max_tilt = maxf(_max_tilt, maxf(absf(r["tilt"].x), absf(r["tilt"].y)))

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_setup()
		return false
	var rd = _scene.get_node_or_null("DeliveryRoute")
	var van = _scene.get("_van") if _scene else null
	if van != null and _f > 60:
		_track(van)
	match _f:
		42:
			_pack(rd._overlay._view)
		45:
			_shot("cargo_0_packer")
			var v = rd._overlay._view
			v._grab = v.stack.items[v.stack.items.size() - 1]   # top can case "in hand"
			v._hover_item = v.stack.items[12]
			v._render()
		48:
			_shot("cargo_0b_packer_grab")
			var v2 = rd._overlay._view
			v2._grab = null
			v2._hover_item = null
			v2._render()
		50:
			rd._overlay._view._confirm_truck()
		70:
			print("[cargo] rattle pieces=", van._rattle.size())
			_aim(van, Vector3(2.4, 2.3, 3.6))
		80:
			_shot("cargo_1_rear_quarter")
			_aim(van, Vector3(-1.6, 3.2, van._cargo_z + 1.4))
		88:
			_shot("cargo_2_top")
			_aim(van, Vector3(0.9, van._bed_y + 0.9, van._cargo_z + 2.0))
		96:
			_shot("cargo_3_close")
			_max_off = 0.0; _max_tilt = 0.0
		97, 98, 99, 100, 101, 102:
			# fake a hard stop + flick: kick the body velocity sideways and backwards each frame
			van.velocity += van._body.global_basis * Vector3(0.9 if _f % 2 == 0 else -0.9, 0.0, 0.6)
		104:
			_shot("cargo_4_rattle")
			print("[rattle] max offset=%.4f m (cap %.3f)  max tilt=%.3f rad (cap %.3f)" % [
				_max_off, sqrt(2.0 * pow(van.RATTLE_SHIFT_MAX, 2) + pow(van.RATTLE_HOP_MAX, 2)), _max_tilt, van.RATTLE_TILT_MAX])
		140:
			print("[rattle] settled max offset now=%.4f" % [van._rattle.reduce(func(a, r): return maxf(a, (r["off"] as Vector3).length()), 0.0)])
			return true
	return false
