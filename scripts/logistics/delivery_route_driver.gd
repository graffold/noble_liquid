# delivery_route_driver.gd — DRIVE today's delivery route in a district.
#
# heights_campus.gd adds one of these when DeliveryRoutes has loaded stops in The
# Heights. The route is an INVOICE BOOK (InvoiceBook): one handwritten page per
# stop, in the order they were written — no route is planned for you. Flip the
# pages (Q/E, LB/RB) and an arrow over the van points at the store on the page
# you're showing; that store's curb gets a beam. Working out a good order is the
# player's job: flip through, or pull out the GPS phone (DeliveryPhone, G/Back)
# to see every stop at once — the phone costs game time, the book doesn't.
#
# THE BEER IS REAL CARGO: before you drive, you pack today's order by hand onto
# the car's pallet (PalletPackOverlay → PalletStackView). Drive near a stop and
# the shop glows, with drop-off pads at its FRONT curb and, where there's room,
# round the BACK. Park on either and stop: that shop's beer comes off the pallet
# (anything stacked on top of it costs DIG_MINUTES each to dig out, and the rest
# settles), you're paid for what came off, the car gets lighter, and the ticket
# turns pink. Then: re-pack the pallet (REPACK_BASE + REPACK_PER_PIECE game
# minutes per piece moved) or keep driving. P / X re-packs any time you're stopped.
# A car without a DeliveryVehicle (tests' fake van) delivers straight off the
# paper truck, as before.
extends Node3D

const DoneCard := preload("res://scripts/ui/deliveries_done_card.gd")
const DROP_RADIUS: float = 7.0       # metres from the curb point
const STOP_SPEED: float = 2.5        # m/s — basically stopped
const GLOW_RANGE: float = 70.0       # a stop's shop lights up when the van is this close
const BACK_GAP: float = 7.0          # the back pad sits this far behind the building
const DIG_MINUTES: float = 2.0       # per piece stacked on top of beer that has to come off
const REPACK_BASE: float = 5.0
const REPACK_PER_PIECE: float = 1.5
const BOROUGH := "the_heights"
const CENTRAL_RADIUS: float = 160.0  # metres from the campus roundabout that count as "central"
const ARROW_HEIGHT: float = 4.0      # over the van's origin — only used when there is no camera
# (2026-10-31, user) the arrow rides the TOP-CENTRE of the screen, a fixed distance in front of the chase cam
const ARROW_SCREEN_Y: float = 0.14   # 0 = top edge, 1 = bottom edge
const ARROW_CAM_DIST: float = 9.0    # metres in front of the camera (sets its size on screen)
const ARROW_SCALE: float = 0.95
const ARROW_ALPHA: float = 0.55     # see-through (2026-10-31, user)
const AUTO_FLIP_DELAY: float = 1.4   # after a drop-off, turn to the next open page

var campus: Node = null              # heights_campus.gd (has _van, mill, main_st, _segs)
var _markers: Dictionary = {}        # stop name -> Node3D marker
var _curbs: Dictionary = {}          # stop name -> Vector3
var _book: InvoiceBook = null
var _phone: DeliveryPhone = null
var _arrow: Node3D = null
var _arrow_dir := Vector3.FORWARD     # smoothed ground direction to the stop
var _arrow_rot := Quaternion.IDENTITY # smoothed arrow orientation (eased, never snapped)
var _hud: Label = null
var _flash: String = ""
var _flash_t: float = 0.0
var _auto_flip_t: float = -1.0
var _zones: Dictionary = {}          # stop name -> [front curb, back pad?] drop-off points
var _glow_mats: Dictionary = {}      # stop name -> the shop's glow material (pulses as you near)
var _blocked: Dictionary = {}        # stop name -> true while parked there with none of its beer on board
# the car's real load (pallet mode)
var pallets: Array = []              # PalletStack per pallet slot
var loose: Dictionary = {}           # beer in the cab but not on a pallet: { beer: { cargo_var: n } }
var _brand_map: Dictionary = {}
var _van_ref = null                  # the van the cargo was put on (a respawn needs it re-applied)
var _overlay: PalletPackOverlay = null
var _choice: CanvasLayer = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_snapshot_run()
	_place_markers()
	_build_ui()
	_build_arrow()
	_rebuild_pages(true)
	_flash = "Flip the invoice book to pick a stop — park on a glowing pad (front or back) to drop off."
	_flash_t = 8.0
	# packed at the car in the parking lot? that load comes along
	if _pallet_mode() and pallets.is_empty() and not (_dr().van_pallets as Array).is_empty():
		for d in _dr().van_pallets:
			var ps := PalletStack.new()
			ps.from_dict(d)
			pallets.append(ps)
		loose = (_dr().van_loose as Dictionary).duplicate(true)
		_say("Your pallet is loaded (%d pieces) — flip the tickets and go." % _pallet_pieces(), 7.0)
	if _pallet_mode() and not pallets.is_empty():
		_apply_cargo()                 # handed a load already (tests)
	if _pallet_mode() and pallets.is_empty() and not _markers.is_empty():
		_open_packer.call_deferred(true)

## Real cargo on a real car (a test's fake van has no DeliveryVehicle).
func _pallet_mode() -> bool:
	var van = campus.get("_van") if campus else null
	return van != null and is_instance_valid(van) and van.get("vehicle") != null

func _dr():
	return get_node_or_null("/root/DeliveryRoutes")

# ── stops ────────────────────────────────────────────────────────────────────

func _curb_for(name: String) -> Vector3:
	for d in _districts():
		if d != null and is_instance_valid(d) and d.has_method("poi_curb"):
			var p: Vector3 = d.poi_curb(name)
			if p != Vector3.INF:
				return p
	return Vector3.INF

## Today's Heights stops you can drive to, loaded or already delivered, in
## invoice-number order (the order the pages were written in).
func _book_stops() -> Array:
	var dr = _dr()
	if dr == null:
		return []
	var names: Array = dr.drivable_names(BOROUGH)
	var out: Array = []
	for s in dr.todays_stops():
		if s["borough"] == BOROUGH and names.has(s["name"]) and s["status"] in ["loaded", "delivered"] \
				and _curbs.has(s["name"]):
			dr.ensure_invoice(s)
			out.append(s)
	out.sort_custom(func(a, b): return int(a["invoice_no"]) < int(b["invoice_no"]))
	return out

func _place_markers() -> void:
	var dr = _dr()
	if dr == null:
		return
	for s in dr.todays_stops():
		if s["borough"] != BOROUGH or not (s["status"] in ["loaded", "delivered"]):
			continue
		var p := _curb_for(str(s["name"]))
		if p == Vector3.INF:
			continue
		_curbs[s["name"]] = p
		if s["status"] == "loaded":
			var shop: Dictionary = _shop_box(str(s["name"]))
			_zones[s["name"]] = [p]
			var back = _back_pad(shop, p)
			if back != null:
				_zones[s["name"]].append(back)
			_markers[s["name"]] = _make_marker(p, s, shop)

## The shop's building box from the district export (tagged with its name), in world space.
func _shop_box(name: String) -> Dictionary:
	for d in _districts():
		if d == null or not is_instance_valid(d) or not (d.get("data") is Dictionary):
			continue
		for b in d.data.get("boxes", []):
			if str(b.get("tag", "")) == name:
				var p: Dictionary = d.poi.get(name, {}) if d.get("poi") is Dictionary else {}
				return { "district": d, "center": d.to_global(Vector3(b["c"][0], b["c"][1], b["c"][2])),
					"half": Vector3(b["half"][0], b["half"][1], b["half"][2]), "yaw": float(b.get("yaw", 0.0)),
					"out": p.get("out", Vector3.ZERO) }
	return {}

## A drop-off spot round the back of the shop, if that ground isn't another building.
func _back_pad(shop: Dictionary, front: Vector3):
	if shop.is_empty() or (shop["out"] as Vector3).length() < 0.5:
		return null
	var out: Vector3 = (shop["out"] as Vector3).normalized()
	var yaw: float = shop["yaw"]
	var ax := Vector3(cos(yaw), 0, -sin(yaw))
	var az := Vector3(sin(yaw), 0, cos(yaw))
	var depth: float = absf(ax.dot(out)) * shop["half"].x + absf(az.dot(out)) * shop["half"].z
	var c: Vector3 = shop["center"]
	var p := Vector3(c.x, front.y, c.z) - out * (depth + BACK_GAP)
	var d = shop["district"]
	for b in d.data.get("boxes", []):
		var bc: Vector3 = d.to_global(Vector3(b["c"][0], b["c"][1], b["c"][2]))
		var by: float = float(b.get("yaw", 0.0))
		var rel := Vector3(p.x - bc.x, 0, p.z - bc.z)
		var lx: float = rel.dot(Vector3(cos(by), 0, -sin(by)))
		var lz: float = rel.dot(Vector3(sin(by), 0, cos(by)))
		if absf(lx) < float(b["half"][0]) + 3.0 and absf(lz) < float(b["half"][2]) + 3.0:
			return null                 # a building (or lamp) is standing there
	return p

func _make_marker(p: Vector3, s: Dictionary, shop: Dictionary) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.82, 0.25, 0.55)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.75, 0.2)
	glow.emission_energy_multiplier = 2.0
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for z in _zones[s["name"]]:          # a pad at the front curb (and the back, if there's room)
		var pad := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = DROP_RADIUS * 0.6
		pm.bottom_radius = DROP_RADIUS * 0.6
		pm.height = 0.15
		pad.mesh = pm
		pad.material_override = glow
		pad.position = z + Vector3(0, 0.1, 0)
		root.add_child(pad)
	if not shop.is_empty():
		# the shop itself glows: a pulsing see-through shell just outside its walls
		var shell := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = shop["half"] * 2.0 + Vector3(0.8, 0.6, 0.8)
		shell.mesh = sb
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(1.0, 0.85, 0.35, 0.0)
		sm.emission_enabled = true
		sm.emission = Color(1.0, 0.7, 0.15)
		sm.emission_energy_multiplier = 1.5
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		shell.material_override = sm
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.position = shop["center"]
		shell.rotation.y = shop["yaw"]
		shell.name = "Glow"
		shell.visible = false
		root.add_child(shell)
		_glow_mats[s["name"]] = sm
	# the beam + name only show for the page that's open in the invoice book
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var bm := CylinderMesh.new()
	bm.top_radius = 0.6
	bm.bottom_radius = 0.6
	bm.height = 14.0
	beam.mesh = bm
	beam.material_override = glow
	beam.position = p + Vector3(0, 7.0, 0)
	beam.visible = false
	root.add_child(beam)
	var lbl := Label3D.new()
	lbl.name = "Name"
	lbl.text = str(s["name"])
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 64
	lbl.outline_size = 12
	lbl.position = p + Vector3(0, 15.5, 0)
	lbl.visible = false
	root.add_child(lbl)
	return root

## "The Heights · Mill District · north-east" — where the store is, from the
## campus roundabout at the middle of the borough (world -Z is north).
func _area_for(name: String) -> String:
	var district := ""
	for d in _districts():
		if d != null and is_instance_valid(d) and d.get("poi") is Dictionary and d.poi.has(name):
			district = "Mill District" if d == campus.get("mill") else ("Main Street" if d == campus.get("main_st") else str(d.get("area_name")))
	var dir: String = COMPASS[_compass(name)]
	return "The Heights · %s · %s" % [district, dir] if district != "" else "The Heights · %s" % dir

## Every street district a stop can be in: Brewery Row, Main Street, and the 2026-11 re-layout areas (Union Hill,
## the stadium, the campus stops). Test campuses may only have mill / main_st.
func _districts() -> Array:
	var out: Array = [campus.get("mill"), campus.get("main_st")]
	var pa = campus.get("plan_areas")
	if pa is Array:
		out.append_array(pa)
	return out

const COMPASS := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west", "central"]
const COMPASS_SHORT := ["N", "NE", "E", "SE", "S", "SW", "W", "NW", "central"]

## 0-7 = N, NE … NW of the campus roundabout; 8 = central.
func _compass(name: String) -> int:
	var p: Vector3 = _curbs.get(name, Vector3.ZERO)
	if Vector2(p.x, p.z).length() <= CENTRAL_RADIUS:
		return 8
	var deg: float = fposmod(rad_to_deg(atan2(p.x, -p.z)), 360.0)
	return int(round(deg / 45.0)) % 8

# ── the invoice book ─────────────────────────────────────────────────────────

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_book = InvoiceBook.new()
	layer.add_child(_book)
	_book.page_changed.connect(func(_i): _point_at_page())
	_hud = Label.new()
	_hud.anchor_left = 1.0
	_hud.anchor_right = 1.0
	_hud.offset_left = -470
	_hud.offset_right = -18
	_hud.offset_top = 18
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud.add_theme_font_size_override("font_size", 17)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud)
	_phone = DeliveryPhone.new()
	_phone.roads = campus.get("_segs") if campus.get("_segs") != null else []
	_phone.blocks = _district_blocks()
	_phone.pins_source = _phone_pins
	_phone.van_source = func() -> Array:
		var van = campus.get("_van")
		if van == null or not is_instance_valid(van):
			return []
		var f: Vector3 = -van.global_transform.basis.z
		return [Vector2(van.position.x, van.position.z), Vector2(f.x, f.z)]
	add_child(_phone)

func _rebuild_pages(first: bool = false) -> void:
	var stops := _book_stops()
	var keep: int = _book.index
	var pages: Array = []
	for s in stops:
		pages.append(_page_for(s))
	if first:
		keep = 0
		for i in stops.size():
			if stops[i]["status"] == "loaded":
				keep = i
				break
	_book.set_pages(pages, keep)
	_point_at_page()

func _page_for(s: Dictionary) -> Dictionary:
	return _dr().invoice_page(s, _area_for(str(s["name"])))

## Arrow + beam follow the page that's showing.
func _point_at_page() -> void:
	var page: Dictionary = _book.current()
	var target: String = str(page.get("name", "")) if not bool(page.get("delivered", true)) else ""
	for name in _markers:
		var m: Node3D = _markers[name]
		m.get_node("Beam").visible = name == target
		m.get_node("Name").visible = name == target
	_arrow.visible = target != "" and _curbs.has(target)
	_arrow.set_meta("target", target)

func _phone_pins() -> Array:
	var cur: String = str(_book.current().get("name", ""))
	var out: Array = []
	for s in _book_stops():
		var p: Vector3 = _curbs[s["name"]]
		out.append({ "pos": Vector2(p.x, p.z), "no": int(s["invoice_no"]), "name": s["name"],
			"dir": COMPASS_SHORT[_compass(str(s["name"]))], "current": s["name"] == cur, "delivered": s["status"] == "delivered" })
	return out

## Building footprints of the street districts for the phone map (world xz).
func _district_blocks() -> Array:
	var out: Array = []
	for d in _districts():
		if d == null or not is_instance_valid(d) or not (d.get("data") is Dictionary):
			continue
		for b in d.data.get("boxes", []):
			var c: Vector3 = d.to_global(Vector3(b["c"][0], b["c"][1], b["c"][2]))
			var hx: float = float(b["half"][0])
			var hz: float = float(b["half"][2])
			var yaw: float = float(b.get("yaw", 0.0))
			var ax := Vector2(cos(yaw), -sin(yaw))     # local +X after a Y rotation, in xz
			var az := Vector2(sin(yaw), cos(yaw))      # local +Z
			var cc := Vector2(c.x, c.z)
			out.append(PackedVector2Array([cc + ax * hx + az * hz, cc - ax * hx + az * hz,
				cc - ax * hx - az * hz, cc + ax * hx - az * hz]))
	return out

# ── the arrow over the van ───────────────────────────────────────────────────

func _build_arrow() -> void:
	_arrow = Node3D.new()
	# placed from the DRAWN camera every frame: if physics interpolation also smoothed it, the two fought and the
	# arrow hopped up and down (user 2026-11-02 "jumps up and down a lot ... looks janky")
	_arrow.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_arrow)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.78, 0.15)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.62, 0.08)
	mat.emission_energy_multiplier = 0.35
	mat.roughness = 0.45                          # lit, so its faces shade and it reads as a 3D arrow
	mat.no_depth_test = true                      # stays visible through the roof / a pallet
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # see-through so it never hides the road ahead
	mat.albedo_color.a = ARROW_ALPHA
	mat.render_priority = 2
	var edge := mat.duplicate() as StandardMaterial3D
	edge.albedo_color = Color(0.12, 0.06, 0.0, ARROW_ALPHA * 0.6)
	edge.emission_enabled = false
	edge.render_priority = 1
	for pass_i in 2:                              # a dark outline copy under the bright arrow
		var grow: float = 1.18 if pass_i == 0 else 1.0
		var m: Material = edge if pass_i == 0 else mat
		var shaft := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.7, 0.35, 2.2) * grow
		shaft.mesh = sm
		shaft.material_override = m
		shaft.position = Vector3(0, 0, 0.5)
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arrow.add_child(shaft)
		var head := MeshInstance3D.new()
		var hm := PrismMesh.new()
		hm.size = Vector3(1.8, 1.5, 0.35) * grow
		head.mesh = hm
		head.material_override = m
		head.rotation.x = -PI * 0.5               # the prism's apex (+Y) now points forward (-Z)
		head.position = Vector3(0, 0, -1.35)
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arrow.add_child(head)
	_arrow.scale = Vector3.ONE * ARROW_SCALE
	_arrow.visible = false

func _update_arrow(van: Node3D, t: float) -> void:
	var target: String = str(_arrow.get_meta("target", ""))
	if target == "" or not _curbs.has(target):
		_arrow.visible = false
		_book.set_status("delivered ✔" if bool(_book.current().get("delivered", false)) else "")
		return
	_arrow.visible = true
	var vp: Vector3 = van.get_global_transform_interpolated().origin
	var c: Vector3 = _curbs[target]
	var d := Vector3(c.x - vp.x, 0.0, c.z - vp.z)
	var dist: float = d.length()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam:
		# the camera moves in physics and draws interpolated (Heights) — follow the DRAWN camera or the arrow judders
		var ct: Transform3D = cam.get_global_transform_interpolated()
		var ndc_y: float = 1.0 - 2.0 * ARROW_SCREEN_Y
		var lift: float = tan(deg_to_rad(cam.fov) * 0.5) * ndc_y * ARROW_CAM_DIST
		_arrow.position = ct * Vector3(0.0, lift + sin(t * 2.0) * 0.03, -ARROW_CAM_DIST)   # a slow, small bob
	else:
		_arrow.position = vp + Vector3(0, ARROW_HEIGHT + sin(t * 2.0) * 0.05, 0)
	if dist > 0.5:
		_arrow_dir = _arrow_dir.slerp(d / dist, 0.25).normalized()
	# point along the ground toward the stop, dipping the nose at the curb as you
	# arrive — and turn the arrow's flat face toward the chase cam (rolling and
	# pitching about that heading) so it never reads edge-on
	var fwd: Vector3 = _arrow_dir.lerp(Vector3.DOWN, 0.6 * clampf(1.0 - (dist - DROP_RADIUS) / 30.0, 0.0, 1.0)).normalized()
	var up := Vector3.UP
	if cam:
		up = (Vector3.UP + (cam.get_global_transform_interpolated().origin - _arrow.position).normalized() * 1.6).normalized()
	up = (up - fwd * up.dot(fwd)).normalized()
	if up.length() < 0.5:
		up = Vector3.UP
	var z: Vector3 = -fwd
	var want := Basis(up.cross(z).normalized(), up, z).get_rotation_quaternion()
	_arrow_rot = _arrow_rot.slerp(want, clampf(get_process_delta_time() * 8.0, 0.0, 1.0)) if _arrow_rot != Quaternion.IDENTITY else want
	_arrow.basis = Basis(_arrow_rot).scaled(Vector3.ONE * ARROW_SCALE)
	_book.set_status("%s  →  %.0f m" % [target, dist])

# ── per frame ────────────────────────────────────────────────────────────────

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("invoice_next"):
		_book.flip(1)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("invoice_prev"):
		_book.flip(-1)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("repack_pallet") and _pallet_mode():
		var van = campus.get("_van")
		if Vector3(van.velocity.x, 0, van.velocity.z).length() > STOP_SPEED:
			_say("Stop the car to re-pack the pallet.")
		else:
			_open_packer(false)
		get_viewport().set_input_as_handled()

func _say(text: String, secs: float = 4.0) -> void:
	_flash = text
	_flash_t = secs

func _process(delta: float) -> void:
	var van = campus.get("_van") if campus else null
	var dr = _dr()
	if van == null or not is_instance_valid(van) or dr == null:
		return
	if van != _van_ref and _van_ref != null and _pallet_mode():
		_apply_cargo()                 # [1-9] / [R] spawned a fresh car — put the load back on it
	_book.set_raised(Input.is_action_pressed("invoice_raise"))
	var vp: Vector3 = van.position
	var speed: float = Vector3(van.velocity.x, 0, van.velocity.z).length()
	var tm = get_node_or_null("/root/TimeManager")
	var hour: float = float(tm.minute_of_day) / 60.0 if tm and tm.get("minute_of_day") != null else 10.0
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 3.0)
	var left := 0
	for name in _markers.keys():
		var idx: int = dr.loaded_stop_index_for(str(name))
		if idx < 0:
			_remove(str(name))
			continue
		left += 1
		var near := INF
		for z in _zones[name]:
			near = minf(near, Vector2(vp.x - z.x, vp.z - z.z).length())
		# the shop lights up as you come close
		var glow: Node = _markers[name].get_node_or_null("Glow")
		if glow:
			glow.visible = near < GLOW_RANGE
			_glow_mats[name].albedo_color.a = (0.22 + 0.22 * pulse) * clampf((GLOW_RANGE - near) / 25.0, 0.0, 1.0)
		if near > DROP_RADIUS:
			_blocked.erase(name)
			continue
		if speed > STOP_SPEED or _blocked.has(name):
			continue
		var was_current: bool = _book.current().get("name", "") == name
		var r: Dictionary = _drop_off(idx) if _pallet_mode() else dr.deliver_stop(idx)
		_say(str(r.get("text", "")), 5.0)
		if not bool(r.get("ok", false)):
			_blocked[name] = true      # don't retry every frame while parked here
			continue
		dr.stops[idx]["delivered_at"] = DeliveryRoutes._clock(hour)
		_remove(str(name))
		left -= 1
		_rebuild_pages()
		if was_current:
			_auto_flip_t = AUTO_FLIP_DELAY
		if _markers.keys().all(func(n): return dr.loaded_stop_index_for(str(n)) < 0):
			var card := DoneCard.open(self, DoneCard.summary(dr, false))
			if campus.has_method("_exit_to_outside"):
				card.head_back.connect(campus._exit_to_outside)
		elif _pallet_mode():
			_offer_repack(r)
	if _auto_flip_t > 0.0:
		_auto_flip_t -= delta
		if _auto_flip_t <= 0.0:
			_flip_to_next_open()
	_update_arrow(van, Time.get_ticks_msec() / 1000.0)
	var lines: Array = ["🚚 Heights deliveries — %d of %d left   (%s)" % [left, _book.pages.size(), DeliveryRoutes._clock(hour)]]
	var page: Dictionary = _book.current()
	if not page.is_empty() and not bool(page.get("delivered", false)):
		var s_idx: int = dr.loaded_stop_index_for(str(page["name"]))
		if s_idx >= 0 and not dr.in_window(str(dr.stops[s_idx]["type"]), hour):
			lines.append("⏰ %s is outside its drop-off window" % page["name"])
	if left == 0:
		lines.append("Route complete! Pause (Esc) → Exit to Parking Lot.")
		_book.set_status("all delivered")
	if _flash_t > 0.0:
		_flash_t -= delta
		lines.append(_flash)
	_hud.text = "\n".join(lines)

func _flip_to_next_open() -> void:
	var n: int = _book.pages.size()
	for k in range(1, n + 1):
		var i: int = (_book.index + k) % n
		if not bool(_book.pages[i].get("delivered", false)):
			_book.flip_to(i)
			return

func _remove(name: String) -> void:
	if _markers.has(name):
		_markers[name].queue_free()
		_markers.erase(name)
		_glow_mats.erase(name)

# ── the load: pack it, take beer off at a stop, re-pack ───────────────────────

## What today's open Heights tickets need, capped by the truck (DeliveryRoutes.pieces_for_today).
func _truck_pieces() -> Dictionary:
	return _dr().pieces_for_today()

## start = the hand-pack before you drive (everything is loose), else re-pack what's on the car.
func _open_packer(start: bool) -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	var van = campus.get("_van")
	var avail: Dictionary = _truck_pieces() if start else loose.duplicate(true)
	if start:
		pallets = []
	if pallets.is_empty() and avail.is_empty():
		_say("Nothing to pack.")
		return
	var colors := {}
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl:
		for r in rl.get_all_recipes():
			var hex: String = str(r.get("label_color", ""))
			if Color.html_is_valid(hex):
				colors[str(r.get("name", ""))] = Color.html(hex)
	_overlay = PalletPackOverlay.new()
	add_child(_overlay)
	_overlay.open(pallets, avail, str(van.vehicle.vehicle_name),
		int(van.vehicle.slots()), "LOAD TODAY'S DELIVERIES" if start else "RE-PACK THE PALLET",
		"Load the car & drive ▶" if start else "Done — drive ▶", colors, _dr().pieces_for_today())
	_overlay.finished.connect(func(p: Array, left: Dictionary, moved: int, brands: Dictionary):
		pallets = p
		loose = left
		if start and not _run_start.is_empty():
			_run_start["van_pallets"] = p.map(func(s): return s.to_dict())   # restart puts THIS load back
			_run_start["van_loose"] = left.duplicate(true)
		if not brands.is_empty():
			_brand_map = brands
		_apply_cargo()
		var mins: float = 0.0 if start or moved == 0 else REPACK_BASE + REPACK_PER_PIECE * moved
		_spend(mins)
		var cab: int = _count(loose)
		var msg: String = ("Loaded %d piece(s) on the pallet." % _pallet_pieces()) if start else \
			("Re-packed — %d piece(s) moved (+%d min)." % [moved, int(mins)] if moved > 0 else "Pallet left as it was.")
		_say(msg + ("  %d piece(s) riding loose in the cab — they can't be dropped off until they're on the pallet (P / X)." % cab if cab > 0 else ""), 7.0))
	_overlay.cancelled.connect(func():
		if start:
			loose = avail
			_say("Drove off without packing — park and press P / X to load the pallet.", 7.0))

func _count(d: Dictionary) -> int:
	var n := 0
	for b in d:
		for cv in d[b]:
			n += int(d[b][cv])
	return n

func _pallet_pieces() -> int:
	var n := 0
	for p in pallets:
		n += p.unit_count()
	return n

func _spend(mins: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes") and mins > 0.0:
		tm.spend_minutes(mins)

## Put the pallets on the car: handling (weight, balance, height) + the drawn cargo.
func _apply_cargo() -> void:
	var van = campus.get("_van")
	if van == null or not is_instance_valid(van) or van.get("vehicle") == null:
		return
	_van_ref = van
	# remember the load on the delivery manifest, so it survives leaving the drive / a save
	var dr = _dr()
	if dr:
		dr.van_pallets = pallets.map(func(p): return p.to_dict())
		dr.van_loose = loose.duplicate(true)
	var dv = van.vehicle
	dv.pallets.clear()
	for p in pallets:
		dv.add_pallet(p)
	if van.has_method("refresh"):
		van.refresh()
	if _brand_map.is_empty():
		_brand_map = recipe_brand_map()
	if van.has_method("clear_cargo"):
		van.clear_cargo()
		for i in mini(pallets.size(), dv.slots()):
			van.render_cargo(pallets[i], _brand_map, i)

## Take this stop's beer off the pallet(s) and deliver what actually came off.
func _drop_off(idx: int) -> Dictionary:
	var dr = _dr()
	var s: Dictionary = dr.stops[idx]
	dr.ensure_invoice(s)
	var beer: String = str(s["beer"])
	var taken := { "can_case_full": 0, "bottle_case_full": 0, "keg_half_full": 0, "keg_sixth_full": 0 }
	var dig := 0
	for l in s.get("invoice_lines", []):
		var cv: String = DeliveryRoutes.line_cargo(l)
		var need: int = int(l["qty"])
		while need > 0:
			var hit := _top_piece(beer, cv)
			if hit.is_empty():
				break
			dig += _pieces_above(hit["stack"], hit["item"])
			hit["stack"].items.erase(hit["item"])
			hit["stack"]._resettle()
			taken[cv] = int(taken[cv]) + 1
			need -= 1
	var cases: int = int(taken["can_case_full"]) + int(taken["bottle_case_full"])
	var bbl: float = int(taken["keg_half_full"]) * VenueAccounts.HALF_BBL + int(taken["keg_sixth_full"]) * VenueAccounts.SIXTEL_BBL
	if cases == 0 and bbl < 0.01:
		var in_cab: bool = loose.has(beer) and _count({ beer: loose[beer] }) > 0
		return { "ok": false, "text": ("%s's %s is loose in the cab — press P / X to put it on the pallet." % [s["name"], beer]) if in_cab
			else "You don't have any %s on the car for %s." % [beer, s["name"]] }
	_spend(dig * DIG_MINUTES)
	var r: Dictionary = dr.deliver_stop(idx, cases, bbl)
	_apply_cargo()                       # lighter car, and the cargo drawing loses what came off
	if dig > 0:
		r["text"] = str(r.get("text", "")) + "  (dug out from under %d piece(s): +%d min)" % [dig, int(dig * DIG_MINUTES)]
	r["dig"] = dig
	return r

## The highest piece of this beer + package on the car (the easiest one to get at).
func _top_piece(beer: String, cv: String) -> Dictionary:
	var best := {}
	for p in pallets:
		for it in p.items:
			if it.brand_id == beer and it.cargo_var == cv and (best.is_empty() or it.z > best["item"].z):
				best = { "stack": p, "item": it }
	return best

## How many pieces sit on top of `it` (directly or higher up, over its footprint).
static func _pieces_above(stack, it) -> int:
	var n := 0
	var top: float = stack.top(it)
	for o in stack.items:
		if o != it and o.z >= top - 0.5 and stack._fp_overlap(o, it):
			n += 1
	return n

## After a drop-off: re-pack the pallet (costs time) or keep driving.
func _offer_repack(r: Dictionary) -> void:
	if _pallet_pieces() == 0 and loose.is_empty():
		return                           # nothing left to move
	_choice = CanvasLayer.new()
	_choice.layer = 15
	_choice.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_choice)
	get_tree().paused = true
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-250, -110)
	panel.custom_minimum_size = Vector2(500, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.09, 0.08, 0.07, 0.94)
	ps.set_corner_radius_all(10)
	ps.set_content_margin_all(16)
	ps.border_color = Color(0.86, 0.13, 0.22)
	ps.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", ps)
	_choice.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var head := Label.new()
	head.text = "✔ %s" % str(r.get("text", "Delivered"))
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_theme_font_size_override("font_size", 17)
	box.add_child(head)
	var sub := Label.new()
	sub.text = "The pallet's lighter now. Move the beer around before the next stop?"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sub)
	var b1 := Button.new()
	b1.text = "Re-pack the pallet  (%d min + %.1f min per piece moved)" % [int(REPACK_BASE), REPACK_PER_PIECE]
	b1.custom_minimum_size = Vector2(480, 44)
	box.add_child(b1)
	var b2 := Button.new()
	b2.text = "Keep driving ▶"
	b2.custom_minimum_size = Vector2(480, 44)
	box.add_child(b2)
	b1.pressed.connect(func(): _close_choice(); _open_packer(false))
	b2.pressed.connect(_close_choice)
	# B / Esc / Start = keep driving (a shortcut, so the pause menu underneath never sees it)
	var sc := Shortcut.new()
	for act in ["ui_cancel", "pause"]:
		var ev := InputEventAction.new()
		ev.action = act
		ev.pressed = true
		sc.events.append(ev)
	b2.shortcut = sc
	b2.shortcut_in_tooltip = false
	b2.grab_focus()

func _close_choice() -> void:
	if _choice != null and is_instance_valid(_choice):
		_choice.queue_free()
	_choice = null
	get_tree().paused = false

## Beer colours for drawing the cargo when the packer didn't hand some over (a load packed
## at the car, or one restored from a save): each recipe's label colour.
static func recipe_brand_map() -> Dictionary:
	var out := {}
	var rl = Engine.get_main_loop().root.get_node_or_null("/root/RecipeLibrary") if Engine.get_main_loop() else null
	if rl == null:
		return out
	for r in rl.get_all_recipes():
		var hex: String = str(r.get("label_color", ""))
		var col: Color = Color.html(hex) if Color.html_is_valid(hex) else Color(0.83, 0.66, 0.2)
		out[str(r.get("name", ""))] = { "color": col, "logo_symbol": "", "logo_color": Color.WHITE, "logo_texture": null }
	return out

# ── TEST: restart today's run with the same load (try the route in another car) ─

var _run_start: Dictionary = {}

## Everything a delivery run changes, as it was when you drove into the zone.
func _snapshot_run() -> void:
	var dr = _dr()
	if dr == null:
		return
	var tm = get_node_or_null("/root/TimeManager")
	var em = get_node_or_null("/root/EconomyManager")
	var va = get_node_or_null("/root/VenueAccounts")
	var bs = get_node_or_null("/root/BeerStats")
	_run_start = {
		"stops": dr.stops.duplicate(true), "truck": dr.truck.duplicate(true), "next_invoice": dr.next_invoice,
		"van_pallets": dr.van_pallets.duplicate(true), "van_loose": dr.van_loose.duplicate(true),
		"week_paid": dr.week_paid, "week_cases": dr.week_cases, "week_bbl": dr.week_bbl,
		"log_lines": dr.log_lines.duplicate(),
		"venues": va.venues.duplicate(true) if va else {},
		"money": float(em.money) if em else 0.0,
		"daily_wholesale": float(em._daily_wholesale) if em else 0.0,
		"beer_stats": bs.beers.duplicate(true) if bs else {},
		"day_timer": float(tm._day_timer) if tm else 0.0,
	}

## Put the tickets, the pallet, the shops, the money and the clock back to when the
## run began, then reload the zone — same route, same load, drive it in any car.
func restart_run() -> void:
	var dr = _dr()
	if dr == null or _run_start.is_empty():
		return
	dr.stops = (_run_start["stops"] as Array).duplicate(true)
	dr.truck = (_run_start["truck"] as Dictionary).duplicate(true)
	dr.next_invoice = int(_run_start["next_invoice"])
	dr.van_pallets = (_run_start["van_pallets"] as Array).duplicate(true)
	dr.van_loose = (_run_start["van_loose"] as Dictionary).duplicate(true)
	dr.week_paid = float(_run_start["week_paid"])
	dr.week_cases = int(_run_start["week_cases"])
	dr.week_bbl = float(_run_start["week_bbl"])
	dr.log_lines = (_run_start["log_lines"] as Array).duplicate()
	var va = get_node_or_null("/root/VenueAccounts")
	if va and not (_run_start["venues"] as Dictionary).is_empty():
		va.venues = (_run_start["venues"] as Dictionary).duplicate(true)
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.money = float(_run_start["money"])
		em._daily_wholesale = float(_run_start.get("daily_wholesale", 0.0))   # today's report forgets the restarted run
	var bs = get_node_or_null("/root/BeerStats")
	if bs:
		bs.beers = (_run_start["beer_stats"] as Dictionary).duplicate(true)
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm._day_timer = float(_run_start["day_timer"])
		tm.spend_minutes(0.0001)          # re-derive hour / minute_of_day from the timer
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/heights_campus.tscn")
