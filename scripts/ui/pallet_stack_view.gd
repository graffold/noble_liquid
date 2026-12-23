# pallet_stack_view.gd  (class_name PalletStackView)
# ─────────────────────────────────────────────────────────────────────────────
# 3D pallet-packing view. Kegs are cylinders (upright or on their side), cases
# are boxes; new items drop onto whatever's below so you build real layers.
#   wheel / two-finger swipe = rotate view · Ctrl+wheel / pinch = zoom · right-drag = orbit
#   pick a type on the left, LEFT-CLICK the pallet to place · RIGHT-click (or SHIFT-click) removes
#   R = rotate a side keg / case
# ─────────────────────────────────────────────────────────────────────────────
extends Node3D
class_name PalletStackView

const DB := preload("res://scripts/data/delivery_cargo_database.gd")
const BRANDS := preload("res://scripts/data/beer_brand_database.gd")
const CARGO_LOOK := preload("res://scripts/logistics/cargo_look.gd")
const IN2M : float = 0.0254

signal confirmed(stack)
signal cancelled()
signal loaded_truck(pallets)     # emitted with every finished pallet → go drive

var stack := PalletStack.new()
# available[brand_id][cargo_var] = count on hand
var available : Dictionary = {}
var _cur_cargo : String = "keg_half_full"
var _cur_orient : String = "up"
var _cur_rot : bool = false
var _cur_brand : String = ""     # which beer brand the next placement uses
var _armed : bool = false        # a palette type is armed → next click PLACES it
var _keep_armed : bool = false   # the piece in hand came off the palette → re-arm on drop

var _cam : Camera3D = null
var _items_node : Node3D = null
var _yaw : float = 0.6
var _pitch : float = 0.65
var _dist : float = 2.6
var _orbiting : bool = false
var _grab = null                # item currently being dragged
var _grab_plane_y : float = 0.0 # world-y plane the drag rides on
var _grab_off : Vector2 = Vector2.ZERO  # deck offset from cursor to item center
var _grab_prev_pos : Vector2 = Vector2.ZERO   # last valid state, to revert a bad drop
var _grab_prev_z : float = 0.0
var _grab_prev_rot : bool = false
var _note : String = ""         # transient status line ("no room", etc.)
var _auto_count : int = 0       # how many auto-layers dropped (drives the flip)
var _fast : bool = false        # skip case decoration while dragging (perf)
var _info : Label = null
var _warn : Label = null   # "unevenly packed" steering warning (shows when |L/R| > 200 lb)
var _confirm : Button = null
var _palette_lbls : Dictionary = {}
var _brand_btns : Dictionary = {}
var _pallets : Array = []        # finished pallets waiting to go on the truck
## Most pallets that can be loaded at a time (the biggest car, the Sky-Wagon, carries 2). A scene that knows the
## car can lower it to that car's pallet_slots.
var max_pallets : int = 2
## The car this pallet is going on (DeliveryVehicleDatabase display name). When set, the info panel says which way
## to stack for that car's drivetrain + pallet spot, how high it carries the pallet, and whether the pack helps.
var vehicle_name : String = ""
const CAR_ALPHA : float = 0.30
const MAX_DIST : float = 5.0
const MAX_DIST_CAR : float = 8.0  # far enough back to see the whole car
var _car : DeliveryVan3D = null   # that car, see-through, parked around the pallet being packed
var _car_pallets : int = -1       # finished pallets drawn on it so far
var _pallet_lbl : Label = null
var _new_btn : Button = null     # "Confirm → New Pallet" — disabled once the next pallet would be the last
var _brand_list : Array = []     # brands available to pack (from recipes)
## A scene can show only the beers in `available` (keyed by beer NAME): each uses its recipe's colour + label when
## one has that name, else `brand_colors[name]`. Used by the delivery routes (pack exactly what's on the truck).
var only_available_brands : bool = false
var brand_colors : Dictionary = {}
var title_text : String = "STACK THE PALLET"
var drive_text : String = "Load Truck & Drive ▶"
## What today's orders need, { beer: { cargo_var: n } } — shown as a checklist that counts DOWN as pieces go
## on the pallet(s). Empty = no checklist (free packing).
var order_totals : Dictionary = {}
var _orders_lbl : Label = null
## Today's tickets, one row each in the order list: [{ no, name, beer, need: { cargo_var: n } }]
## (DeliveryRoutes.order_tickets). Pieces on the pallet fill them in ticket order. Overrides order_totals.
var order_tickets : Array = []
## func(ticket_index) -> String: swap that ticket to another beer you have (returns the new beer,
## "" = nothing else to swap to). Unset = no 🔁 buttons.
var beer_changer : Callable = Callable()
## Show the step-by-step "how to load" guide as soon as the packer opens.
var show_tutorial : bool = false
signal tutorial_done
var _ticket_rows : Array = []     # [{ lbl: Label, btn: Button }] per ticket
var _palette_btns : Array = []    # the package buttons (tutorial highlight)
var _strap_btn : Button = null    # "Done — strap it down" (tutorial highlight)
var _hud_layer : CanvasLayer = null
var _orders_box : VBoxContainer = null
var _orders_panel : PanelContainer = null
var _active_font : Font = null   # font to draw the current case's text in (from its logo)

var _wm : float = DB.DECK_W_IN * IN2M
var _dm : float = DB.DECK_D_IN * IN2M


func setup(avail: Dictionary) -> void:
	available = avail.duplicate()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_brands()
	if available.is_empty():
		# No real inventory yet → give each brand test stock in every packaging.
		for b in _brand_list:
			available[b.id] = {"keg_half_full": 8, "keg_sixth_full": 20, "can_case_full": 30, "bottle_case_full": 20}
	# start on the first ticket's beer (the one you'll most likely pack first)
	for t in order_tickets:
		if _brand(str(t.get("beer", ""))) != null:
			_cur_brand = str(t["beer"])
			break
	if (_cur_brand == "" or not available.has(_cur_brand)) and not _brand_list.is_empty():
		_cur_brand = _brand_list[0].id
	if _brand_list.is_empty():
		_note = "✗ No packaged beer in the cold room — package some kegs or cases first."
	_build_world()
	_build_hud()
	var first := _first_hud_button()   # pad highlight starts on the first beer
	if first != null:
		first.call_deferred("grab_focus")
	_update_cam()
	_render()
	_rasterize_brand_logos()          # turn each beer's label design into a logo texture
	if show_tutorial:
		call_deferred("open_tutorial")


# ── brands: sourced from the player's created RECIPES (fallback = test brands) ──

const _LOGO_SYMS := ["★", "●", "■", "▲", "◆", "✚", "✦", "❖"]

func _load_brands() -> void:
	_brand_list = []
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl != null:
		var recs = rl.get_all_recipes()
		for i in recs.size():
			_brand_list.append(_brand_from_recipe(recs[i], i))
	if only_available_brands:
		var by_name := {}
		for b in _brand_list:
			by_name[b.display_name] = b
		_brand_list = []
		for nm in available:
			var b = by_name.get(nm)
			if b == null:
				b = BRANDS.Brand.new()
				b.display_name = str(nm)
				b.color = brand_colors.get(nm, Color(0.83, 0.66, 0.2))
				b.logo_symbol = _LOGO_SYMS[_brand_list.size() % _LOGO_SYMS.size()]
				b.logo_color = Color.BLACK if b.color.get_luminance() > 0.6 else Color.WHITE
			b.id = str(nm)
			_brand_list.append(b)
		return
	if _brand_list.is_empty():
		for b in BRANDS.all():         # no recipes saved yet → built-in test brands
			_brand_list.append(b)

func _brand_from_recipe(r: Dictionary, idx: int):
	var b = BRANDS.Brand.new()
	b.id = "recipe_%d" % idx
	b.display_name = str(r.get("name", "Beer %d" % (idx + 1)))
	b.style = str(r.get("style", ""))
	b.color = _parse_color(str(r.get("label_color", "d4a832ff")))
	b.logo_symbol = _LOGO_SYMS[idx % _LOGO_SYMS.size()]
	b.logo_color = Color.BLACK if b.color.get_luminance() > 0.6 else Color.WHITE
	b.logo_design = r.get("livery", {})     # the can/bottle label the player designed
	return b

func _parse_color(hex: String) -> Color:
	return Color.html(hex) if Color.html_is_valid(hex) else Color(0.83, 0.66, 0.2)

func _brand(id: String):
	for b in _brand_list:
		if b.id == id:
			return b
	return null

## Rasterize each brand's saved can/bottle label into a logo texture (async — the
## rasterizer awaits a couple of frames), then redraw so cases show the real logo.
func _rasterize_brand_logos() -> void:
	var LLL = load("res://scripts/ui/livery/livery_logo_library.gd")
	if LLL == null:
		return
	var any := false
	for b in _brand_list:
		var d = b.get("logo_design")
		if d != null and not (d as Dictionary).is_empty():
			var tex = await LLL.rasterize(d)
			if tex != null:
				b.logo_texture = tex
				any = true
	if any and is_instance_valid(self):
		_render()

## Brand visuals keyed by id, for the van's cargo renderer (which has no recipe access).
func brand_map() -> Dictionary:
	var m := {}
	for b in _brand_list:
		m[b.id] = {"color": b.color, "logo_symbol": b.logo_symbol,
			"logo_color": b.logo_color, "logo_texture": b.logo_texture}
	return m


# ── per-brand inventory helpers ──────────────────────────────────────────────

func _avail(brand: String, cargo: String) -> int:
	return int(available.get(brand, {}).get(cargo, 0))

func _dec_avail(brand: String, cargo: String) -> void:
	if available.has(brand):
		available[brand][cargo] = _avail(brand, cargo) - 1

func _inc_avail(brand: String, cargo: String) -> void:
	if not available.has(brand):
		available[brand] = {}
	available[brand][cargo] = _avail(brand, cargo) + 1


# ── 3D world ─────────────────────────────────────────────────────────────────

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.20, 0.28)
	sm.sky_horizon_color = Color(0.3, 0.32, 0.36)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	sun.light_energy = 1.0
	add_child(sun)

	# fill light from the other side so no face reads as much darker than the rest
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-30), deg_to_rad(-140), 0)
	fill.light_energy = 0.5
	add_child(fill)

	# pallet deck (wood)
	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(_wm, 0.10, _dm)
	deck.mesh = dm
	deck.position = Vector3(0, -0.05, 0)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.29, 0.16)
	deck.material_override = wood
	add_child(deck)

	# orientation labels — the pallet loads LONG-WAYS into the truck: its 48" length
	# (deck X) runs front↔back, its 40" width (deck Y) runs left↔right. deck X=0 is
	# the FRONT (the pallet's "left" edge that the forklift enters — leads into the truck).
	var fc := Color(1.0, 0.82, 0.2)     # FRONT stands out (toward the cab)
	var sc := Color(0.75, 0.85, 1.0)
	_add_ground_label("FRONT",     fc, Vector3(-_wm * 0.5 - 0.16, 0.02, 0), Vector3(0, 0, 1))
	_add_ground_label("BACK",      Color(0.7, 0.7, 0.7), Vector3(_wm * 0.5 + 0.16, 0.02, 0), Vector3(0, 0, 1))
	# Standing at the BACK facing FRONT: your LEFT is deck Y = DECK_D (+Z), RIGHT is deck Y = 0 (-Z).
	_add_ground_label("RIGHT SIDE", sc, Vector3(0, 0.02, -_dm * 0.5 - 0.13), Vector3(1, 0, 0))
	_add_ground_label("LEFT SIDE",  sc, Vector3(0, 0.02, _dm * 0.5 + 0.13), Vector3(1, 0, 0))

	_items_node = Node3D.new()
	add_child(_items_node)
	_ghost_node = Node3D.new()      # see-through preview of the picked package
	add_child(_ghost_node)

	_build_car()

	_cam = Camera3D.new()
	_cam.fov = 55.0
	add_child(_cam)
	_cam.make_current()


## The car the load is going on, see-through, sitting where it will be under this pallet:
## what you stack here is exactly where it rides.
func _build_car() -> void:
	_car = CarDisplay.make(self, vehicle_name)
	if _car == null:
		return                              # free packing, no car picked
	CarDisplay.make_see_through(_car, CAR_ALPHA)
	_car.rotation.y = PI * 0.5              # the car's nose (-Z) points at the deck's FRONT (-X)
	_dist = 3.4
	if _car.vehicle.spec().pallet_mount == "front_trunk":
		_yaw = -_yaw                        # pallet up front: look from the nose, not over the cab
	_place_car()

## Line the car up with the pallet being packed. On a two-pallet car the finished first
## pallet is drawn in its own spot, and the car shifts so the second lands behind it.
func _place_car() -> void:
	if _car == null or _car_pallets == _pallets.size():
		return
	_car_pallets = _pallets.size()
	_car.vehicle.pallets = _pallets + [stack]     # how many are aboard decides where each one sits
	var bed := Vector3(0, CarDisplay.bed_y(_car), _car._slot_z(_pallets.size()))
	_car.position = Vector3(0, -0.02, 0) - _car.basis * bed    # deck top a hair above the bed, so they don't flicker
	_car.clear_cargo()
	for i in _pallets.size():
		_car.render_cargo(_pallets[i], brand_map(), i)

func _max_dist() -> float:
	return MAX_DIST_CAR if _car != null else MAX_DIST

## A label lying flat on the ground beside the deck, marking a truck direction.
func _add_ground_label(txt: String, col: Color, pos: Vector3, fwd: Vector3) -> void:
	var l := Label3D.new()
	l.text = txt
	l.modulate = col
	l.font_size = 48
	l.pixel_size = 0.0022
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = true
	l.no_depth_test = true
	var b := Basis()
	b.z = Vector3(0, 1, 0)
	b.x = fwd.normalized()
	b.y = b.z.cross(b.x)
	l.transform = Transform3D(b, pos)
	add_child(l)


func _update_cam() -> void:
	var target := Vector3(0, 0.35, 0)
	var dir := Vector3(cos(_pitch) * sin(_yaw), sin(_pitch), cos(_pitch) * cos(_yaw))
	_cam.position = target + dir * _dist
	_cam.look_at(target, Vector3.UP)


## Rebuild the item meshes from the model.
func _render() -> void:
	for c in _items_node.get_children():
		c.queue_free()
	for it in stack.items:
		var s = DB.find(it.cargo_var)
		if s == null:
			continue
		var brand = _brand(it.brand_id)
		var base_col : Color = brand.color if brand != null else s.color
		var wx : float = it.pos.x * IN2M - _wm * 0.5
		var wz : float = it.pos.y * IN2M - _dm * 0.5
		var wy : float = (it.z + stack.item_height(it) * 0.5) * IN2M
		# the same toon kegs / cardboard cases the delivery car carries (CargoLook)
		var piece : Node3D
		var shell : Mesh                               # plain outer shape, for the halo
		if s.shape == "circle":
			var klogo : Dictionary = {}
			if brand != null:
				klogo = {"texture": brand.logo_texture, "symbol": brand.logo_symbol, "color": brand.logo_color}
			piece = CARGO_LOOK.make_keg(s.radius_in() * IN2M, s.height_in * IN2M, base_col, "tint", klogo)
			var cy := CylinderMesh.new()
			cy.top_radius = s.radius_in() * IN2M
			cy.bottom_radius = cy.top_radius
			cy.height = s.height_in * IN2M
			shell = cy
			if it.orient != "up":                      # keg on its side
				piece.rotation = Vector3(0, 0, deg_to_rad(90))   # lay along X
				if it.side_rot90:
					piece.rotation = Vector3(deg_to_rad(90), 0, 0)  # along Z
		else:                                          # case = box
			var e := stack.fp_ext(it)
			var size := Vector3(e.x * 2.0 * IN2M, s.height_in * IN2M, e.y * 2.0 * IN2M)
			piece = CARGO_LOOK.make_case(size, base_col)
			var bx := BoxMesh.new()
			bx.size = size
			shell = bx
		if not stack.is_item_valid(it):
			CARGO_LOOK.tint(piece, _state_mat(Color(0.9, 0.18, 0.12), false))   # invalid placement
		elif it == _grab:
			CARGO_LOOK.tint(piece, _state_mat(base_col.lightened(0.25), true))  # being dragged, glowing "in hand"
		piece.position = Vector3(wx, wy, wz)
		_items_node.add_child(piece)
		if not _fast and s.shape != "circle" and brand != null:
			_decorate_case(it, s, brand, Vector3(wx, wy, wz))
		if it == _grab or it == _hover_item:
			_add_halo(shell, piece.transform, it == _grab)
	if _hint_node != null and stack.items.size() != _hint_count:
		_clear_hint()
	_refresh_info()


## Flat toon colour for a piece's body (red = invalid spot, glow = carried).
func _state_mat(col: Color, glow: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	if glow:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.8, 0.2)
		m.emission_energy_multiplier = 0.35
	return m


## A see-through glowing shell around a piece: bright gold = picked up and
## moving, soft white = under the pad crosshair (A would pick it up).
func _add_halo(mesh: Mesh, xform: Transform3D, carried: bool) -> void:
	var halo := MeshInstance3D.new()
	halo.mesh = mesh
	halo.transform = xform
	halo.scale = Vector3.ONE * (1.12 if carried else 1.07)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_FRONT      # just the rim around the piece
	m.albedo_color = Color(1.0, 0.82, 0.15, 0.85) if carried else Color(1, 1, 1, 0.55)
	halo.material_override = m
	_items_node.add_child(halo)


## Dress a case: brand LOGO on all four side faces, and — like a real bottle case
## whose two top flaps run the long way — the beer NAME on one flap and the STYLE
## on the other. (Inked edges, tape and cardboard come from CargoLook.make_case.)
## (Test draws a symbol/text; a real imported logo texture would map here instead.)
func _decorate_case(it, s, brand, wpos: Vector3) -> void:
	var e := stack.fp_ext(it)
	var sx : float = e.x * 2.0 * IN2M
	var sy : float = s.height_in * IN2M
	var sz : float = e.y * 2.0 * IN2M
	var eps : float = 0.003
	# Use the brand logo's own font on the box text, when the logo carries one.
	_active_font = brand.logo_font if brand.get("logo_font") else null
	var txt = brand.logo_color             # readable against the brand-colored box

	var long_x : bool = sx >= sz
	var top : Vector3 = wpos + Vector3(0, sy * 0.5 + eps, 0)
	# face centers/normals: which vertical faces are the LONG (wide) ones vs SHORT
	var xp := wpos + Vector3(sx * 0.5 + eps, 0, 0);  var xpn := Vector3(1, 0, 0)
	var xm := wpos + Vector3(-sx * 0.5 - eps, 0, 0); var xmn := Vector3(-1, 0, 0)
	var zp := wpos + Vector3(0, 0, sz * 0.5 + eps);  var zpn := Vector3(0, 0, 1)
	var zm := wpos + Vector3(0, 0, -sz * 0.5 - eps); var zmn := Vector3(0, 0, -1)

	var lw : float = maxf(sx, sz)      # long-face width  (fit the name into this)
	var sw : float = minf(sx, sz)      # short-face width (fit the style into this)
	if it.cargo_var == "can_case_full":
		# CAN CASE: logo on TOP, beer NAME on the long sides, STYLE on the short sides
		_add_logo_top(brand, minf(sx, sz) * 0.82, top, Vector3(1, 0, 0) if long_x else Vector3(0, 0, 1))
		if long_x:      # long faces = ±Z (width sx); short faces = ±X (width sz)
			_add_face_label(brand.display_name, txt, 40, 0.0011, zp, zpn, lw)
			_add_face_label(brand.display_name, txt, 40, 0.0011, zm, zmn, lw)
			_add_face_label(brand.style,        txt, 34, 0.0011, xp, xpn, sw)
			_add_face_label(brand.style,        txt, 34, 0.0011, xm, xmn, sw)
		else:           # long faces = ±X; short faces = ±Z
			_add_face_label(brand.display_name, txt, 40, 0.0011, xp, xpn, lw)
			_add_face_label(brand.display_name, txt, 40, 0.0011, xm, xmn, lw)
			_add_face_label(brand.style,        txt, 34, 0.0011, zp, zpn, sw)
			_add_face_label(brand.style,        txt, 34, 0.0011, zm, zmn, sw)
	else:
		# BOTTLE CASE: logo on all four sides, name/style on the two top flaps + seam
		var lsz : float = sy * 0.7
		_add_logo_face(brand, lsz, xp, xpn)
		_add_logo_face(brand, lsz, xm, xmn)
		_add_logo_face(brand, lsz, zp, zpn)
		_add_logo_face(brand, lsz, zm, zmn)
		var fwd : Vector3 = Vector3(1, 0, 0) if long_x else Vector3(0, 0, 1)
		var short_axis : Vector3 = Vector3(0, 0, 1) if long_x else Vector3(1, 0, 0)
		var quarter : float = (sz if long_x else sx) * 0.25
		_add_top_label(brand.display_name, txt, 40, 0.0011, top + short_axis * quarter, fwd, lw)
		_add_top_label(brand.style,        txt, 40, 0.0011, top - short_axis * quarter, fwd, lw)
		var seam_len : float = sx if long_x else sz
		var seam_size : Vector3 = Vector3(seam_len, 0.004, 0.004) if long_x else Vector3(0.004, 0.004, seam_len)
		var seam_mat := StandardMaterial3D.new()
		seam_mat.albedo_color = brand.color.darkened(0.6)
		_add_bar(wpos + Vector3(0, sy * 0.5 + eps * 0.5, 0), seam_size, seam_mat)
	_active_font = null


func _add_bar(pos: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	_items_node.add_child(mi)

## Brand logo flat on the top face (real logo texture if the beer has one, else symbol).
func _add_logo_top(brand, size_m: float, pos: Vector3, fwd: Vector3) -> void:
	var b := Basis()
	b.z = Vector3(0, 1, 0)
	b.x = fwd.normalized()
	b.y = b.z.cross(b.x)
	if brand.logo_texture != null:
		_add_logo_quad(brand.logo_texture, size_m, pos, b)
	else:
		var l := _new_label(brand.logo_symbol, brand.logo_color, 96, 0.0019)
		l.transform = Transform3D(b, pos)
		_items_node.add_child(l)

## Brand logo on a vertical face (real logo texture if available, else symbol).
func _add_logo_face(brand, size_m: float, pos: Vector3, normal: Vector3) -> void:
	var b := Basis()
	b.z = normal.normalized()
	b.y = Vector3(0, 1, 0)
	b.x = b.y.cross(b.z)
	if brand.logo_texture != null:
		_add_logo_quad(brand.logo_texture, size_m, pos, b)
	else:
		var l := _new_label(brand.logo_symbol, brand.logo_color, 80, 0.0016)
		l.transform = Transform3D(b, pos)
		_items_node.add_child(l)

func _add_logo_quad(tex: Texture2D, size_m: float, pos: Vector3, basis: Basis) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size_m, size_m)
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.transform = Transform3D(basis, pos)
	_items_node.add_child(mi)

func _new_label(txt: String, col: Color, fs: int, px: float) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.modulate = col
	l.font_size = fs
	l.pixel_size = px
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = true
	if _active_font != null:
		l.font = _active_font       # draw box text in the logo's font
	return l

## A label lying on a vertical face, facing outward along `normal`, upright.
## `max_w` (world metres) shrinks the text so it fits the face, if given.
func _add_face_label(txt: String, col: Color, fs: int, px: float, pos: Vector3, normal: Vector3, max_w: float = 0.0) -> void:
	var l := _new_label(txt, col, fs, px)
	if max_w > 0.0:
		l.pixel_size = _fit_px(txt, fs, l.font, px, max_w)
	var b := Basis()
	b.z = normal.normalized()
	b.y = Vector3(0, 1, 0)
	b.x = b.y.cross(b.z)
	l.transform = Transform3D(b, pos)
	_items_node.add_child(l)

## A label lying flat on the top face, reading along `fwd`.
func _add_top_label(txt: String, col: Color, fs: int, px: float, pos: Vector3, fwd: Vector3, max_w: float = 0.0) -> void:
	var l := _new_label(txt, col, fs, px)
	if max_w > 0.0:
		l.pixel_size = _fit_px(txt, fs, l.font, px, max_w)
	var b := Basis()
	b.z = Vector3(0, 1, 0)
	b.x = fwd.normalized()
	b.y = b.z.cross(b.x)
	l.transform = Transform3D(b, pos)
	_items_node.add_child(l)

## Pixel size so `txt` at `fs` fits within `max_w` metres (never larger than `px`).
func _fit_px(txt: String, fs: int, font: Font, px: float, max_w: float) -> float:
	var f : Font = font if font != null else ThemeDB.fallback_font
	if f == null or txt == "":
		return px
	var w : float = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w <= 0.0:
		return px
	return minf(px, (max_w * 0.9) / w)


# ── input ────────────────────────────────────────────────────────────────────

func _unhandled_input(e: InputEvent) -> void:
	if tutorial_open():
		return            # the guide's dim backdrop owns the screen
	if not _synth and (e is InputEventMouseMotion or e is InputEventMouseButton):
		_last_mouse = e.position   # same point the click logic sees
	# the real mouse took over → back to mouse aiming (crosshair hides)
	if not _synth and (e is InputEventMouseButton or (e is InputEventMouseMotion and e.relative.length() > 2.0)):
		if _pad_mode:
			_pad_mode = false
			_update_pad_mark()
			_update_hover()
	# Trackpad: two-finger swipe turns the view (sideways) and tilts it (up/down);
	# pinch zooms.
	if e is InputEventPanGesture:
		_yaw -= e.delta.x * 0.05
		_pitch = clampf(_pitch + e.delta.y * 0.03, 0.15, 1.45)
		_update_cam()
		return
	if e is InputEventMagnifyGesture:
		_dist = clampf(_dist / e.factor, 1.4, _max_dist()); _update_cam()
		return
	if e is InputEventMouseButton:
		# Wheel (or a two-finger scroll that arrives as one) turns the view;
		# Ctrl + wheel zooms.
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			if not e.pressed:
				return
			var up: bool = e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_LEFT
			var f: float = e.factor if e.factor > 0.0 else 1.0
			if e.ctrl_pressed:
				_dist = clampf(_dist + (-0.2 if up else 0.2) * f, 1.4, _max_dist())
			else:
				_yaw += (0.12 if up else -0.12) * f
			_update_cam()
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			# right-click a piece = take it off the pallet; right-drag empty space = orbit
			if e.pressed and _grab == null:
				var hit = _pick_item(e.position)
				if hit != null:
					_remove(hit)
					_note = "removed — back in the list"
					_refresh_info()
					return
			_orbiting = e.pressed
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				var under = _pick_item(e.position)     # 3D item under the cursor
				if Input.is_key_pressed(KEY_SHIFT):
					if under != null:
						_remove(under)
					return
				if _armed:
					# PLACE the selected type. If aimed at an item, center on it so
					# it drops on top (a case onto a keg); else drop at the deck point.
					var pos_deck
					if _cur_orient == "side":
						pos_deck = _mouse_to_deck(e.position)   # place a side keg where clicked (nests into a V)
					elif under != null:
						pos_deck = under.pos
					else:
						pos_deck = _mouse_to_deck(e.position)
					_armed = false             # off while this one is dragged into place
					if pos_deck == null:
						_rearm()
						_render()
						return
					var it = _place(pos_deck)
					if it == null:
						_rearm()
						_render()
						return
					if stack._is_side(it):
						stack.snap_side_keg(it)      # nest into a V, or snap flush beside
						it.z = stack.drop_z(it)
					# only KEEP it if a valid resting spot exists — else don't add it
					stack.resolve_overlaps(it)
					if not stack.is_item_valid(it):
						stack.clamp_to_deck(it)      # nudge fully onto the pallet
						stack.resolve_overlaps(it)
					if not stack.is_item_valid(it):
						_remove(it)                  # refund + remove, pallet stays clean
						_note = "✗ no room there — not placed"
						_grab = null
						_rearm()
					else:
						_grab = it
						_keep_armed = true           # drop it, then the next one's ready
						_grab_prev_pos = it.pos
						_grab_prev_z = it.z
						_grab_prev_rot = it.side_rot90
						_grab_plane_y = it.z * IN2M
						_grab_off = Vector2.ZERO
						_note = ""
					_render()
				elif under != null:
					# MOVE an existing item; lock dragging to its height plane
					_grab = under
					_grab_prev_pos = under.pos       # remember good spot to revert to
					_grab_prev_z = under.z
					_grab_prev_rot = under.side_rot90
					_grab_plane_y = _grab.z * IN2M
					var p = _ray_plane(e.position, _grab_plane_y)
					_grab_off = (_grab.pos - p) if p != null else Vector2.ZERO
			else:
				if _grab != null:
					stack.resolve_overlaps(_grab)   # slide it in BESIDE its neighbors
					if not stack.is_item_valid(_grab):
						# bad drop → snap back to where it was
						_grab.pos = _grab_prev_pos
						_grab.side_rot90 = _grab_prev_rot
						_grab.z = stack.drop_z(_grab)
						_note = "✗ wouldn't fit — moved back"
					else:
						_note = ""
					stack._resettle()
					_grab = null
					_fast = false              # back to full detail now the drag is done
					if _keep_armed:
						_keep_armed = false
						_rearm()                   # next one of the same beer is ready
					_render()
	elif e is InputEventMouseMotion:
		if _orbiting:
			_yaw -= e.relative.x * 0.008
			_pitch = clampf(_pitch + e.relative.y * 0.008, 0.15, 1.45)
			_update_cam()
		elif _grab != null:
			var p = _ray_plane(e.position, _grab_plane_y)
			if p != null:
				_grab.pos = p + _grab_off
				if stack.is_case(_grab):
					stack.snap_case(_grab)      # magnet flush to a neighbouring case
				elif stack._is_side(_grab):
					stack.snap_side_keg(_grab)  # snap into a V (nest) or flush beside
				_grab.z = stack.drop_z(_grab)
				_grab_plane_y = _grab.z * IN2M
				_fast = true                    # plain boxes while dragging (smooth)
				_render()
	elif e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R:
		_rotate_action()


## R / pad X: rotate the piece in hand, else the one under the cursor, else the
## orientation of the next placement.
func _rotate_action() -> void:
	if _grab != null:
		# rotating the piece in hand — final fit is checked on release
		_grab.side_rot90 = not _grab.side_rot90
		_cur_rot = _grab.side_rot90
		_grab.z = stack.drop_z(_grab)
		_render()
	else:
		var hov = _pick_item(_cursor_pos())
		if hov != null:
			# rotate a placed piece; revert if it no longer fits
			var old = hov.side_rot90
			hov.side_rot90 = not old
			stack.resolve_overlaps(hov)
			if not stack.is_item_valid(hov):
				hov.side_rot90 = old
				hov.z = stack.drop_z(hov)
				_note = "✗ can't rotate there"
			else:
				_note = ""
			stack._resettle()
			_render()
		else:
			_cur_rot = not _cur_rot      # rotation for the next placement
			_refresh_info()


func _mouse_to_deck(mpos: Vector2):
	return _ray_plane(mpos, 0.0)

## Intersect the mouse ray with the horizontal plane at world-y `plane_y`.
## Returns deck coords (inches) or null.
func _ray_plane(mpos: Vector2, plane_y: float):
	var from := _cam.project_ray_origin(mpos)
	var dir := _cam.project_ray_normal(mpos)
	if absf(dir.y) < 1.0e-5:
		return null
	var t : float = (plane_y - from.y) / dir.y
	if t < 0.0:
		return null
	var hit := from + dir * t
	return Vector2((hit.x + _wm * 0.5) / IN2M, (hit.z + _dm * 0.5) / IN2M)

## Ray-pick the nearest item whose 3D box the cursor ray passes through.
func _pick_item(mpos: Vector2):
	var from := _cam.project_ray_origin(mpos)
	var dir := _cam.project_ray_normal(mpos)
	var best = null
	var best_t : float = INF
	for it in stack.items:
		var e := stack.fp_ext(it)                       # deck half-extents (in)
		var hh : float = stack.item_height(it) * 0.5     # half-height (in)
		var c := Vector3(
			it.pos.x * IN2M - _wm * 0.5,
			(it.z + stack.item_height(it) * 0.5) * IN2M,
			it.pos.y * IN2M - _dm * 0.5)
		var half := Vector3(e.x * IN2M, hh * IN2M, e.y * IN2M)
		var t = _ray_box(from, dir, c - half, c + half)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = it
	return best

## Slab ray/AABB test → nearest positive hit distance, or -1.
func _ray_box(ro: Vector3, rd: Vector3, bmin: Vector3, bmax: Vector3) -> float:
	var tmin : float = -INF
	var tmax : float = INF
	for a in 3:
		var o : float = ro[a]
		var d : float = rd[a]
		if absf(d) < 1.0e-8:
			if o < bmin[a] or o > bmax[a]:
				return -1.0
		else:
			var t1 : float = (bmin[a] - o) / d
			var t2 : float = (bmax[a] - o) / d
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	if tmax < 0.0:
		return -1.0
	return tmin if tmin >= 0.0 else tmax


# ── actions ──────────────────────────────────────────────────────────────────

func _place(deck: Vector2):
	if _avail(_cur_brand, _cur_cargo) <= 0:
		return null
	var it = stack.add_dropped(_cur_cargo, deck, _cur_orient, _cur_rot, _cur_brand)
	_dec_avail(_cur_brand, _cur_cargo)
	_render()
	return it

func _remove(it) -> void:
	_inc_avail(it.brand_id, it.cargo_var)
	stack.remove(it)
	_render()

## Drop a whole flat layer of the current brand's cases at once (stacks in columns).
func _auto_layer(cargo: String) -> void:
	var pat = stack.layer_pattern(cargo, _auto_count)
	var placed := 0
	for p in pat:
		if _avail(_cur_brand, cargo) <= 0:
			break
		var it = stack.add_dropped(cargo, p["pos"], "up", p["rot"], _cur_brand)
		if stack.is_item_valid(it):
			_dec_avail(_cur_brand, cargo)
			placed += 1
		else:
			stack.items.erase(it)          # skip any that don't fit/aren't supported
	if placed > 0:
		_auto_count += 1
		_note = "auto-placed a layer of %d %s" % [placed, _brand_name(_cur_brand)]
	else:
		_note = "✗ couldn't place a layer (no room / out of stock)"
	_armed = false
	_grab = null
	_render()

func _clear() -> void:
	for it in stack.items:
		_inc_avail(it.brand_id, it.cargo_var)
	stack.clear()
	_auto_count = 0
	_render()

func _brand_name(id: String) -> String:
	var b = _brand(id)
	return b.display_name if b != null else id

## Finish this pallet and start a fresh one (a delivery may need several pallets).
func _confirm_new() -> void:
	if _pallets.size() + 1 >= max_pallets:       # this pallet is the last one that fits → it goes straight on the truck
		_note = "✗ only %d pallets fit — press Load Truck & Drive" % max_pallets
		_render()
		return
	if stack.unit_count() > 0 and stack.all_valid():
		var more = _next_that_fits()
		if more != null:                         # fill this one all the way first
			_note = "✗ Fill pallet %d first — a %s of %s still fits in the glowing spot" % [
				_pallets.size() + 1, _ONE_LABEL.get(more.cargo_var, more.cargo_var), _brand_name(more.brand_id)]
			_render()
			_show_hint(more)
			return
		if _still_to_load().is_empty():
			_note = "✓ Everything is on this pallet already — no second one needed"
			_render()
			return
	if not _finish_current():
		return
	stack = PalletStack.new()
	_auto_count = 0
	_grab = null
	_note = "✓ pallet #%d loaded — build the next one" % _pallets.size()
	_place_car()
	confirmed.emit(_pallets[-1])
	_render()

## Beer still waiting to go on, [[beer, cargo_var]]: what today's orders are missing, or —
## with the orders all on, or none given — anything left in stock. Only beer you really have.
func _still_to_load() -> Array:
	var need := {}
	for t in order_tickets:
		for cv in t["need"]:
			var k := [str(t["beer"]), cv]
			need[k] = int(need.get(k, 0)) + int(t["need"][cv])
	if order_tickets.is_empty():
		for beer in order_totals:
			for cv in order_totals[beer]:
				need[[beer, cv]] = int(order_totals[beer][cv])
	for p in _pallets + [stack]:
		for it in p.items:
			var k := [it.brand_id, it.cargo_var]
			if need.has(k):
				need[k] -= 1
	var out: Array = need.keys().filter(func(k): return need[k] > 0 and _avail(k[0], k[1]) > 0)
	if out.is_empty():
		for beer in available:
			for cv in available[beer]:
				if _avail(beer, cv) > 0:
					out.append([beer, cv])
	return out

## A piece still to load that fits on this pallet, sitting where it fits (null = it's full).
func _next_that_fits():
	var tried := {}                              # the fit only depends on the package, not the beer
	for k in _still_to_load():
		if tried.has(k[1]):
			continue
		tried[k[1]] = true
		var it = stack.find_spot(k[1])
		if it != null:
			it.brand_id = k[0]
			return it
	return null

## Glow where one more piece fits, until the pallet changes.
func _show_hint(it) -> void:
	_clear_hint()
	_hint_node = Node3D.new()
	add_child(_hint_node)
	_hint_count = stack.items.size()
	_draw_ghost(_hint_node, it, Color(1.0, 0.82, 0.15, 0.45), Color(1.0, 0.9, 0.4))

func _clear_hint() -> void:
	if _hint_node != null:
		_hint_node.queue_free()
		_hint_node = null

## Finish this pallet (if any) and send every loaded pallet to the truck / driving.
func _confirm_truck() -> void:
	if stack.unit_count() > 0:
		if not _finish_current():
			return
	if _pallets.is_empty():
		_note = "✗ nothing loaded yet"
		_render()
		return
	loaded_truck.emit(_pallets)
	queue_free()

## Validate + bank the current pallet. Returns false (with a message) if it can't.
func _finish_current() -> bool:
	if stack.unit_count() == 0:
		_note = "✗ this pallet is empty"
		_render()
		return false
	if not stack.all_valid():
		_note = "✗ fix the red pieces before loading"
		_render()
		return false
	_pallets.append(stack)
	return true


# ── HUD ──────────────────────────────────────────────────────────────────────

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	# this view drives its own pad highlight (and drops it so A can place)
	_hud_layer = layer
	layer.set_meta("pad_ui_no_autofocus", true)
	layer.set_meta("pad_ui_own_cursor", true)   # …and its own crosshair (no PadUI mouse cursor)
	add_child(layer)
	_pad_mark = Control.new()
	_pad_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad_mark.visible = false
	_pad_mark.z_index = 10
	_pad_mark.draw.connect(_draw_pad_mark)
	layer.add_child(_pad_mark)

	var title := Label.new()
	title.text = title_text
	title.position = Vector2(24, 20)
	title.add_theme_font_size_override("font_size", 24)
	layer.add_child(title)

	# ── beer brand selector (choose the brand FIRST, then the packaging) ──
	var brand_head := Label.new()
	brand_head.text = "① Beer:"
	brand_head.position = Vector2(24, 54)
	brand_head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	layer.add_child(brand_head)
	var bx0 := 108.0
	for br in _brand_list:
		var bb := Button.new()
		bb.text = br.display_name
		bb.position = Vector2(bx0, 50)
		# wide enough for the beer's whole name (long names used to run into the next button)
		var bw: float = maxf(92.0, ThemeDB.fallback_font.get_string_size(br.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 22.0)
		bb.custom_minimum_size = Vector2(bw, 30)
		bb.add_theme_font_size_override("font_size", 12)
		bb.add_theme_color_override("font_color", br.color.lightened(0.35))
		bb.pressed.connect(_select_brand.bind(br.id))
		layer.add_child(bb)
		_brand_btns[br.id] = bb
		bx0 += bw + 6.0

	var y := 96.0
	var head := Label.new()
	head.text = "② Package — then click the pallet to drop it:"
	head.position = Vector2(24, y)
	head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	layer.add_child(head)
	y += 30
	var opts := [
		["1/2 Keg  (upright)", "keg_half_full", "up"],
		["1/2 Keg  (on side)", "keg_half_full", "side"],
		["1/6 Keg  (upright)", "keg_sixth_full", "up"],
		["1/6 Keg  (on side)", "keg_sixth_full", "side"],
		["Can Case", "can_case_full", "up"],
		["Bottle Case", "bottle_case_full", "up"],
	]
	for o in opts:
		var b := Button.new()
		b.text = o[0]
		b.position = Vector2(24, y)
		b.custom_minimum_size = Vector2(190, 34)
		b.pressed.connect(_select.bind(o[1], o[2]))
		layer.add_child(b)
		var cnt := Label.new()
		cnt.position = Vector2(222, y + 6)
		layer.add_child(cnt)
		_palette_lbls[o[1]] = (_palette_lbls.get(o[1], []) as Array) + [cnt]   # upright + on-side both show the count
		_palette_btns.append(b)
		y += 36

	var auto_head := Label.new()
	auto_head.text = "Auto-fill a flat layer (10 cases; columns) —  R = rotate a piece"
	auto_head.position = Vector2(24, y + 2)
	auto_head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	layer.add_child(auto_head)
	y += 26
	var auto_can := Button.new()
	auto_can.text = "＋ Can Layer"
	auto_can.position = Vector2(24, y)
	auto_can.custom_minimum_size = Vector2(120, 32)
	auto_can.pressed.connect(_auto_layer.bind("can_case_full"))
	layer.add_child(auto_can)
	var auto_bot := Button.new()
	auto_bot.text = "＋ Bottle Layer"
	auto_bot.position = Vector2(150, y)
	auto_bot.custom_minimum_size = Vector2(130, 32)
	auto_bot.pressed.connect(_auto_layer.bind("bottle_case_full"))
	layer.add_child(auto_bot)
	y += 42

	# right-hand column: today's orders on top, the load readout (+ car advice) under it
	var col := VBoxContainer.new()
	col.position = Vector2(856, 12)
	col.custom_minimum_size = Vector2(412, 0)
	col.add_theme_constant_override("separation", 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(col)
	_orders_panel = PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.06, 0.07, 0.09, 0.82)
	psb.border_color = Color(1.0, 0.85, 0.4, 0.55)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(6)
	psb.content_margin_left = 10; psb.content_margin_right = 10
	psb.content_margin_top = 8; psb.content_margin_bottom = 8
	_orders_panel.add_theme_stylebox_override("panel", psb)
	_orders_panel.visible = not order_totals.is_empty() or not order_tickets.is_empty()
	col.add_child(_orders_panel)
	_orders_box = VBoxContainer.new()
	_orders_box.add_theme_constant_override("separation", 4)
	_orders_panel.add_child(_orders_box)
	_orders_lbl = Label.new()
	_orders_lbl.custom_minimum_size = Vector2(390, 0)
	_orders_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_orders_lbl.add_theme_font_size_override("font_size", 14)
	_orders_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_orders_lbl.add_theme_constant_override("outline_size", 4)
	_orders_box.add_child(_orders_lbl)
	_build_ticket_rows()

	_info = Label.new()
	# with a car picked the info grows several advice lines (they used to run over the buttons)
	_info.custom_minimum_size = Vector2(412, 0)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", 14)
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_info.add_theme_constant_override("outline_size", 4)
	col.add_child(_info)

	_warn = Label.new()
	# sits in the empty gap under the auto-layer buttons (top-left covered the title + brand picker)
	_warn.position = Vector2(24, y + 4)
	_warn.add_theme_font_size_override("font_size", 18)
	_warn.add_theme_color_override("font_color", Color(1.0, 0.78, 0.2))
	_warn.add_theme_color_override("font_outline_color", Color(0.25, 0.0, 0.0))
	_warn.add_theme_constant_override("outline_size", 6)
	_warn.visible = false
	layer.add_child(_warn)

	_pallet_lbl = Label.new()
	_pallet_lbl.position = Vector2(24, y + 88)
	_pallet_lbl.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	layer.add_child(_pallet_lbl)

	var b_new := Button.new()
	b_new.text = "Confirm → New Pallet"
	b_new.position = Vector2(24, y + 108)
	b_new.custom_minimum_size = Vector2(256, 36)
	b_new.pressed.connect(_confirm_new)
	layer.add_child(b_new)
	_new_btn = b_new
	var b_truck := Button.new()
	b_truck.text = drive_text
	b_truck.position = Vector2(24, y + 148)
	b_truck.custom_minimum_size = Vector2(256, 36)
	b_truck.pressed.connect(_confirm_truck)
	layer.add_child(b_truck)
	var clr := Button.new()
	clr.text = "Clear"
	clr.position = Vector2(24, y + 188)
	clr.custom_minimum_size = Vector2(124, 32)
	clr.pressed.connect(_clear)
	layer.add_child(clr)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.position = Vector2(156, y + 188)
	cancel.custom_minimum_size = Vector2(124, 32)
	cancel.pressed.connect(func(): cancelled.emit(); queue_free())
	layer.add_child(cancel)
	var help := Button.new()
	help.text = "❓ How to load a pallet"
	help.position = Vector2(24, y + 226)
	help.custom_minimum_size = Vector2(256, 30)
	help.pressed.connect(open_tutorial)
	layer.add_child(help)
	_strap_btn = b_truck
	_highlight_brand()

	var hint := Label.new()
	hint.text = "pad: D-pad pick · A press, then A drops it in the outline (red = won't fit) · A on a piece = pick up / put down · B remove · X rotate · LB/RB orbit · LT zoom\nmouse: click to drop in the outline · drag to move · right-click = remove · wheel / two-finger swipe = turn view · Ctrl+wheel = zoom · R rotate"
	hint.position = Vector2(24, 670)   # two lines: 700 put the mouse line off the bottom
	hint.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	layer.add_child(hint)


func _select(cargo: String, orient: String) -> void:
	_cur_cargo = cargo
	_cur_orient = orient
	_armed = true          # next click drops one of these (and keeps going)
	_refresh_info()


## After a drop, stay armed with the same beer + packaging so the player can
## put cases down back to back — until that stock runs out.
func _rearm() -> void:
	_armed = _avail(_cur_brand, _cur_cargo) > 0
	if not _armed:
		_note = "out of %s %s — pick another" % [_brand_name(_cur_brand), DB.find(_cur_cargo).display_name]
	_refresh_info()


## Esc / B while armed: put the pick down (back to clicking pieces to move them).
func disarm() -> bool:
	if not _armed and not _keep_armed:
		return false
	_armed = false
	_keep_armed = false
	_refresh_info()
	return true


func _select_brand(id: String) -> void:
	_cur_brand = id
	_highlight_brand()
	_refresh_info()


func _highlight_brand() -> void:
	for bid in _brand_btns:
		var b : Button = _brand_btns[bid]
		var br = _brand(bid)
		var base : Color = br.color.lightened(0.35) if br != null else Color.WHITE
		if bid == _cur_brand:
			b.modulate = Color(1, 1, 1)
			b.text = "▶ " + (br.display_name if br != null else bid)
		else:
			b.modulate = Color(0.65, 0.65, 0.65)
			b.text = (br.display_name if br != null else bid)
		b.add_theme_color_override("font_color", base)


func _refresh_info() -> void:
	for cv in _palette_lbls:
		for pl in _palette_lbls[cv]:
			(pl as Label).text = "× %d" % _avail(_cur_brand, cv)
			(pl as Label).modulate = Color(1, 1, 1) if _avail(_cur_brand, cv) > 0 else Color(1, 1, 1, 0.4)
	_refresh_orders()
	var com = stack.center_of_mass()
	var wd = stack.weight_distribution()
	var lr : float = wd["left"] - wd["right"]     # + = heavy LEFT
	var fb : float = wd["front"] - wd["back"]     # + = heavy FRONT
	var lr_txt : String = "balanced" if absf(lr) < 1.0 else ("%.0f lb %s" % [absf(lr), "LEFT" if lr > 0.0 else "RIGHT"])
	var fb_txt : String = "balanced" if absf(fb) < 1.0 else ("%.0f lb %s" % [absf(fb), "FRONT" if fb > 0.0 else "BACK"])
	var _uneven : bool = absf(lr) > 200.0
	if _warn:
		_warn.visible = _uneven
		if _uneven:
			_warn.text = "⚠ UNEVENLY PACKED — %.0f lb %s\nThe truck will pull the steering %s." % [absf(lr), "LEFT" if lr > 0.0 else "RIGHT", "left" if lr > 0.0 else "right"]
	if _info:
		var brand = _brand(_cur_brand)
		var brand_line : String = "%s — %s" % [brand.display_name, brand.style] if brand != null else "(no brand)"
		var mode := "ARMED ▶ click to place (keeps going · Esc / B to stop)" if _armed else "click a piece to move"
		var note_line := ("\n" + _note) if _note != "" else ""
		_info.text = "%s  ·  %s (%s)\n%s%s\nWeight %.0f lb · Items %d · Top-heavy %.0f%%\nL/R: %s · F/B: %s" % [
			brand_line, DB.find(_cur_cargo).display_name, _cur_orient, mode, note_line,
			stack.total_weight(), stack.unit_count(), com["height"] * 100.0, lr_txt, fb_txt]
		# per-car packing advice: which way loads THIS car's drive wheels, and how high it carries the pallet
		var advice : Dictionary = DeliveryVehicle.packing_advice(vehicle_name, -fb, com["height"]) if vehicle_name != "" else {"lines": [], "good": 0}
		if not advice["lines"].is_empty():
			_info.text += "\n\n" + "\n".join(advice["lines"])
		_info.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3) if (_uneven or advice["good"] < 0) else Color(0.9, 0.95, 1.0))
	var last : bool = _pallets.size() + 1 >= max_pallets
	if _pallet_lbl:
		_pallet_lbl.text = "Pallet %d of %d%s" % [_pallets.size() + 1, max_pallets, "  (last one — Load Truck & Drive)" if last else "  (fill it up before the next one)"]
	if _new_btn:
		_new_btn.disabled = last

const _ORDER_LABEL := { "can_case_full": "Can cases", "bottle_case_full": "Bottle cases",
	"keg_half_full": "1/2 bbl kegs", "keg_sixth_full": "1/6 bbl kegs" }

## The orders checklist: per beer + package, how many the tickets need and how many are STILL to
## go on the pallet (counts what's on every pallet, finished ones included).
func _refresh_orders() -> void:
	if _orders_lbl != null and not order_tickets.is_empty():
		_refresh_tickets()
		return
	if _orders_lbl == null or order_totals.is_empty():
		return
	var on := {}
	for p in _pallets + [stack]:
		for it in p.items:
			var k := "%s|%s" % [it.brand_id, it.cargo_var]
			on[k] = int(on.get(k, 0)) + 1
	var lines: Array = ["ORDERS TO LOAD — all of today's tickets"]
	var cases_left := 0
	var kegs_left := 0
	var cases_all := 0
	var kegs_all := 0
	for beer in order_totals:
		lines.append(str(beer))
		for cv in order_totals[beer]:
			var need: int = int(order_totals[beer][cv])
			var left: int = maxi(0, need - int(on.get("%s|%s" % [beer, cv], 0)))
			var is_keg: bool = str(cv).begins_with("keg")
			if is_keg:
				kegs_left += left
				kegs_all += need
			else:
				cases_left += left
				cases_all += need
			lines.append("   %s %s: %d needed — %s" % ["✔" if left == 0 else "•", _ORDER_LABEL.get(cv, cv), need,
				"all on" if left == 0 else "%d to load" % left])
	lines.append("TOTAL: %d of %d cases · %d of %d kegs still to load" % [cases_left, cases_all, kegs_left, kegs_all])
	_orders_lbl.text = "\n".join(lines)
	_orders_lbl.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6) if cases_left + kegs_left == 0 else Color(1.0, 0.9, 0.55))

const _ONE_LABEL := { "can_case_full": "can case", "bottle_case_full": "bottle case",
	"keg_half_full": "1/2 bbl keg", "keg_sixth_full": "1/6 bbl keg" }

## One row per ticket (label + 🔁 swap-beer button); built once, texts refreshed live.
func _build_ticket_rows() -> void:
	for r in _ticket_rows:
		if is_instance_valid(r["row"]):
			r["row"].queue_free()
	_ticket_rows = []
	if _orders_box == null:
		return
	for i in order_tickets.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_orders_box.add_child(row)
		var lbl := Label.new()
		lbl.custom_minimum_size = Vector2(304 if beer_changer.is_valid() else 390, 0)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		lbl.add_theme_constant_override("outline_size", 4)
		row.add_child(lbl)
		var btn: Button = null
		if beer_changer.is_valid():
			btn = Button.new()
			btn.text = "🔁 Beer"
			btn.tooltip_text = "Fill this order with a different beer from the cold room"
			btn.custom_minimum_size = Vector2(80, 30)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			btn.add_theme_font_size_override("font_size", 13)
			btn.pressed.connect(_swap_ticket_beer.bind(i))
			row.add_child(btn)
		_ticket_rows.append({ "row": row, "lbl": lbl, "btn": btn })

func _swap_ticket_beer(i: int) -> void:
	if not beer_changer.is_valid() or i >= order_tickets.size():
		return
	var nb: String = str(beer_changer.call(i))
	if nb == "":
		_note = "No other beer in the cold room comes in %s's package." % str(order_tickets[i]["name"])
	else:
		order_tickets[i]["beer"] = nb
		_note = "✓ %s now gets %s" % [str(order_tickets[i]["name"]), nb]
		if _brand(nb) != null:
			_cur_brand = nb
			_highlight_brand()
	_refresh_info()

## Fill tickets in order from what's on the pallet(s); each row says what's still missing.
func _refresh_tickets() -> void:
	var on := {}
	for p in _pallets + [stack]:
		for it in p.items:
			var k := "%s|%s" % [it.brand_id, it.cargo_var]
			on[k] = int(on.get(k, 0)) + 1
	var stock_on := on.duplicate()          # pieces on the pallet, for the "have enough?" check
	var done_n := 0
	for i in order_tickets.size():
		var t: Dictionary = order_tickets[i]
		var beer: String = str(t["beer"])
		var parts: Array = []
		var done := true
		var short_stock := false
		for cv in t["need"]:
			var need: int = int(t["need"][cv])
			var k := "%s|%s" % [beer, cv]
			var got: int = mini(need, int(on.get(k, 0)))
			on[k] = int(on.get(k, 0)) - got
			if got < need:
				done = false
				if _avail(beer, cv) + int(stock_on.get(k, 0)) < need:
					short_stock = true
			parts.append("%d × %s%s" % [need, _ONE_LABEL.get(cv, cv),
				" ✔" if got >= need else ("  (%d on)" % got if got > 0 else "")])
		if done:
			done_n += 1
		if i < _ticket_rows.size():
			var lbl: Label = _ticket_rows[i]["lbl"]
			lbl.text = "%s #%d  %s\n     %s — %s%s" % ["✔" if done else "☐", int(t.get("no", i + 1)), str(t["name"]),
				beer, ", ".join(parts), "\n     ⚠ not enough in the cold room — 🔁 pick another beer" if short_stock else ""]
			lbl.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6) if done
				else (Color(1.0, 0.55, 0.4) if short_stock else Color(1.0, 0.92, 0.6)))
	_orders_lbl.text = "TODAY'S ORDERS — %d of %d ticket%s on the pallet" % [done_n, order_tickets.size(),
		"" if order_tickets.size() == 1 else "s"]
	_orders_lbl.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6) if done_n == order_tickets.size() else Color(1.0, 0.85, 0.4))


# ── controller ───────────────────────────────────────────────────────────────
# Buttons: D-pad (or left stick) moves the highlight · A presses it.
# Pallet:  picking a packaging lets go of the highlight and hands the pad to the
#          pallet — a crosshair (right stick, or left stick) aims, A drops the
#          piece there, again and again. With nothing picked, A on a piece
#          PICKS IT UP (it glows), the stick carries it, A puts it down, B puts
#          it back where it was. RT = mouse-style hold-to-drag.
#          X rotate · Y remove the piece under the crosshair · LB/RB orbit ·
#          LT zoom · D-pad brings the highlight back to the buttons.
# Polled, since this view lives in a SubViewport (pad events don't reach its
# buttons) and trigger axes stream events while held. The crosshair is our own
# (not the OS mouse), so it works the same at any window size.
const NAV_DELAY := 0.35          # hold a direction this long before it repeats…
const NAV_REPEAT := 0.12         # …then step this often
const PAD_CURSOR_SPEED := 700.0  # crosshair px/s at full tilt
var _pad_prev : Dictionary = {}
var _nav_dir := Vector2i.ZERO
var _nav_timer := 0.0
var _last_pad_btn: BaseButton = null   # packaging button A last picked
var _pad_mode := false                  # last input was the pad → crosshair is the cursor
var _pad_cur := Vector2(-1, -1)         # crosshair, packer viewport coords
var _pad_mark: Control = null           # the crosshair drawing
var _carrying := false                  # a piece picked up with A, waiting for A to set it down
var _rt_drag := false
var _hover_item = null                  # piece under the crosshair (A would pick it up)
var _synth := false                     # an event we made ourselves (not the real mouse)
var _last_mouse := Vector2(-1, -1)      # last real mouse position seen by this view

func _pad_edge(key: String, down: bool) -> int:
	var was : bool = _pad_prev.get(key, false)
	_pad_prev[key] = down
	return (1 if down else -1) if down != was else 0

func _stick(p: int, ax_x: int, ax_y: int) -> Vector2:
	var s := Vector2(Input.get_joy_axis(p, ax_x), Input.get_joy_axis(p, ax_y))
	if s.length() < 0.2:
		return Vector2.ZERO
	return s.normalized() * minf(1.0, (s.length() - 0.2) / 0.8)

func _process(delta: float) -> void:
	_update_ghost()
	var pads: Array = Input.get_connected_joypads()
	if pads.is_empty():
		pads = [0]   # Input still tracks device 0 before it reports in
	var rt := false; var lt := false; var bx := false; var by := false; var ba := false
	var orbit := 0.0
	var dpad := Vector2i.ZERO
	var lstick := Vector2.ZERO
	var rstick := Vector2.ZERO
	for p in pads:
		rt = rt or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT) > 0.5
		lt = lt or Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT) > 0.5
		ba = ba or Input.is_joy_button_pressed(p, JOY_BUTTON_A)
		bx = bx or Input.is_joy_button_pressed(p, JOY_BUTTON_X)
		by = by or Input.is_joy_button_pressed(p, JOY_BUTTON_Y)
		if Input.is_joy_button_pressed(p, JOY_BUTTON_LEFT_SHOULDER): orbit -= 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_RIGHT_SHOULDER): orbit += 1.0
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT): dpad.x = -1
		elif Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT): dpad.x = 1
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_UP): dpad.y = -1
		elif Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_DOWN): dpad.y = 1
		var l := _stick(p, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
		var r := _stick(p, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		if l.length() > lstick.length(): lstick = l
		if r.length() > rstick.length(): rstick = r
	var any_pad := rt or lt or ba or bx or by or orbit != 0.0 or dpad != Vector2i.ZERO \
			or lstick != Vector2.ZERO or rstick != Vector2.ZERO
	if any_pad and not _pad_mode:
		_pad_mode = true
		if _pad_cur.x < 0.0:
			_pad_cur = _cam.unproject_position(Vector3(0, 0.1, 0))   # start on the pallet
	# the how-to guide is up: only its buttons (D-pad / stick + A), nothing on the pallet
	if tutorial_open():
		var tnav := dpad
		if tnav == Vector2i.ZERO and lstick.length() > 0.6:
			tnav = Vector2i(signi(roundi(lstick.x)), signi(roundi(lstick.y)))
		_pad_nav(tnav, delta)
		if _pad_edge("a", ba) > 0:
			var tf := get_viewport().gui_get_focus_owner() as BaseButton
			if tf != null and tf.is_visible_in_tree() and not tf.disabled:
				tf.pressed.emit()
		_tut_t += delta
		if _tut_frame != null:
			_tut_frame.queue_redraw()
		return
	var on_buttons: bool = get_viewport().gui_get_focus_owner() != null

	# ── highlight navigation: D-pad always, the left stick only on the buttons
	var nav := dpad
	if on_buttons and nav == Vector2i.ZERO and lstick.length() > 0.6:
		nav = Vector2i(signi(roundi(lstick.x)), signi(roundi(lstick.y)))
	if _carrying:
		nav = Vector2i.ZERO   # carrying: the D-pad doesn't jump back to the buttons
	_pad_nav(nav, delta)

	# ── crosshair: right stick always, left stick once the highlight is off
	var aim := rstick
	if not on_buttons and lstick.length() > rstick.length():
		aim = lstick
	if aim != Vector2.ZERO:
		aim = aim.normalized() * aim.length() * aim.length()   # ease in: fine control
		var rect := get_viewport().get_visible_rect()
		var step_px := aim * PAD_CURSOR_SPEED * delta
		_pad_cur = (_pad_cur + step_px).clamp(rect.position, rect.end - Vector2.ONE)
		if _grab != null:
			var mv := InputEventMouseMotion.new()
			mv.position = _pad_cur
			mv.relative = step_px
			_synth = true
			_unhandled_input(mv)
			_synth = false
		_update_hover()
	_update_pad_mark()

	# ── A: press the highlighted button, else act on the pallet at the crosshair
	if _pad_edge("a", ba) > 0:
		var f := get_viewport().gui_get_focus_owner() as BaseButton
		if f != null and f.is_visible_in_tree() and not f.disabled:
			f.pressed.emit()
			if _armed and (f.text.contains("Keg") or f.text.contains("Case")):
				_last_pad_btn = f
				f.release_focus()          # hand A over to the pallet
				_update_hover()
		else:
			_pad_a_on_pallet()
	# ── RT: mouse-style hold to drag (or tap to drop)
	var click := _pad_edge("rt", rt)
	if click > 0 and not _carrying:
		_rt_drag = true
		_pad_click(_pad_cur, true)
	elif click < 0 and _rt_drag:
		_rt_drag = false
		_pad_click(_pad_cur, false)
		_update_hover()
	if _pad_edge("x", bx) > 0:
		_rotate_action()
	if _pad_edge("y", by) > 0 and _grab == null:
		var under = _pick_item(_cursor_pos())
		if under != null:
			_remove(under)
			_update_hover()
	if _pad_edge("lt", lt) > 0:
		_dist = 1.6 if _dist >= _max_dist() - 1.4 else _dist + 1.0
		_update_cam()
	if orbit != 0.0:
		_yaw -= orbit * 1.8 * delta
		_update_cam()

## A with no button highlighted: put down what you're carrying, else drop the
## picked packaging, else pick up the piece under the crosshair.
func _pad_a_on_pallet() -> void:
	if _carrying and _grab != null:
		_carrying = false
		_pad_click(_pad_cur, false)        # set it down here (it snaps back if it can't fit)
		_update_hover()
		return
	if _armed:
		_pad_click(_pad_cur, true)
		_pad_click(_pad_cur, false)        # drop it straight down
		_update_hover()
		return
	if _pick_item(_pad_cur) == null:
		return
	_pad_click(_pad_cur, true)              # grab it…
	_carrying = _grab != null               # …and keep it until the next A
	if _carrying:
		_note = "MOVING — aim with the stick · A put it down · B put it back"
		_hover_item = null
		_render()
		_refresh_info()

## B while carrying: put the piece back where it was picked up from.
func cancel_carry() -> bool:
	if not _carrying or _grab == null:
		return false
	_grab.pos = _grab_prev_pos
	_grab.side_rot90 = _grab_prev_rot
	_grab.z = stack.drop_z(_grab)
	stack._resettle()
	_grab = null
	_carrying = false
	_fast = false
	_keep_armed = false
	_note = "put back"
	_render()
	_refresh_info()
	return true

## Where the next click lands: the crosshair on a pad, the mouse otherwise.
func _cursor_pos() -> Vector2:
	return _pad_cur if _pad_mode and _pad_cur.x >= 0.0 else _last_mouse

## Re-render only when the piece under the crosshair changes (it gets a soft glow).
func _update_hover() -> void:
	var h = null
	if _pad_mode and _grab == null and not _armed and get_viewport().gui_get_focus_owner() == null:
		h = _pick_item(_pad_cur)
	if h != _hover_item:
		_hover_item = h
		_render()

func _update_pad_mark() -> void:
	if _pad_mark == null:
		return
	# the ghost (picked package) or the carried piece shows where you are — the
	# crosshair is only for aiming at a piece to pick up
	var show := _pad_mode and _pad_cur.x >= 0.0 and not _ghost_node.visible and not _carrying
	_pad_mark.visible = show
	if show:
		_pad_mark.position = _pad_cur
		_pad_mark.queue_redraw()

func _draw_pad_mark() -> void:
	var c := Color(1.0, 0.85, 0.2) if (_carrying or _armed) else Color(1, 1, 1)
	if get_viewport().gui_get_focus_owner() != null:
		c.a = 0.45                      # dimmed while the buttons have the pad
	_pad_mark.draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 32, Color(0, 0, 0, 0.6 * c.a), 5.0)
	_pad_mark.draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 32, c, 2.5)
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_pad_mark.draw_line(d * 6.0, d * 22.0, c, 2.5)

## Step the highlighted button one way (a held direction repeats).
func _pad_nav(dir: Vector2i, delta: float) -> void:
	if dir == Vector2i.ZERO:
		_nav_dir = dir
		return
	if dir == _nav_dir:
		_nav_timer -= delta
		if _nav_timer > 0.0:
			return
		_nav_timer = NAV_REPEAT
	else:
		_nav_dir = dir
		_nav_timer = NAV_DELAY
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not f.is_visible_in_tree() or (tutorial_open() and not _tut.is_ancestor_of(f)):
		var back: Control = _last_pad_btn if is_instance_valid(_last_pad_btn) and _last_pad_btn.is_visible_in_tree() else _first_hud_button()
		if tutorial_open():
			back = _tut_next
		if back != null:
			back.grab_focus()
		_update_hover()
		return
	# vertical wins on a diagonal
	var step := Vector2(0, dir.y) if dir.y != 0 else Vector2(dir.x, 0)
	# The HUD buttons sit loose on a CanvasLayer (no shared container), so
	# Godot's own find_valid_focus_neighbor sees none — pick the nearest
	# button that way ourselves. Buttons that overlap this one sideways (the
	# same column for up/down, the same row for left/right) win, nearest row
	# first — so down from a layer button lands on the wide "Done" button
	# right below it, not on "Clear" a row further down that lines up better.
	var fr := (f as Control).get_global_rect()
	var from := fr.get_center()
	var best: Control = null
	var best_score := INF
	for b in _hud_buttons():
		if b == f:
			continue
		var br: Rect2 = b.get_global_rect()
		var d: Vector2 = br.get_center() - from
		var along := d.dot(step)
		if along <= 4.0:
			continue
		var overlaps: bool = (br.position.x < fr.end.x and br.end.x > fr.position.x) if step.y != 0.0 \
			else (br.position.y < fr.end.y and br.end.y > fr.position.y)
		var score := along + absf(d.cross(step)) * (0.25 if overlaps else 3.0) + (0.0 if overlaps else 10000.0)
		if score < best_score:
			best_score = score
			best = b
	if best != null:
		best.grab_focus()

func _hud_buttons() -> Array:
	var out: Array = []
	var root: Node = _tut if tutorial_open() else self    # the guide's buttons only, while it's up
	for n in root.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if b.is_visible_in_tree() and not b.disabled and b.focus_mode != Control.FOCUS_NONE:
			out.append(b)
	return out

func _first_hud_button() -> Control:
	var bs := _hud_buttons()
	return bs[0] if not bs.is_empty() else null

## A pad click on the pallet at `pos` (packer viewport coords) — same as a mouse press / release.
func _pad_click(pos: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = pos
	_synth = true
	_unhandled_input(ev)
	_synth = false

## B / Esc, in order: put back the piece you're carrying · (pad) take the piece
## under the crosshair off the pallet · put down the picked packaging.
## Returns false when there was nothing to do (then B cancels the packer).
func pad_cancel() -> bool:
	if tutorial_open():
		close_tutorial()
		return true
	if cancel_carry():
		return true
	if _pad_mode and _grab == null and get_viewport().gui_get_focus_owner() == null:
		var under = _pick_item(_pad_cur)
		if under != null:
			_remove(under)
			_note = "removed — back in the list"
			_hover_item = null
			_update_hover()
			_refresh_info()
			return true
	return disarm()


# ── drop preview ("ghost") ───────────────────────────────────────────────────
# With a packaging picked, a see-through copy of exactly that package sits where
# a click / A would put it — same snapping, stacking height and on-side
# rotation as the real drop — with a bright outline (red if it won't fit).
# Mouse and pad alike; rebuilt only when the aim or the pick changes.
var _ghost_node : Node3D = null
var _ghost_key := ""
var _hint_node : Node3D = null    # "one more fits here" (see _show_hint)
var _hint_count : int = 0         # pieces on the pallet when it was shown

func _update_ghost() -> void:
	if _ghost_node == null:
		return
	var on_buttons: bool = get_viewport().gui_get_focus_owner() != null and _pad_mode
	var want: bool = _armed and _grab == null and not on_buttons and _avail(_cur_brand, _cur_cargo) > 0
	var p := _cursor_pos()
	want = want and p.x >= 0.0         # no aim yet (mouse never moved over the view)
	var key := "%s|%d|%d|%s|%s|%s|%s|%d|%.2f|%.2f" % [want, roundi(p.x), roundi(p.y), _cur_cargo, _cur_orient,
			_cur_rot, _cur_brand, stack.items.size(), _yaw, _dist]
	if key == _ghost_key:
		return
	_ghost_key = key
	for c in _ghost_node.get_children():
		c.queue_free()
	_ghost_node.visible = false
	if not want:
		return
	var sim = _simulate_drop(p)
	if sim == null:
		return
	var it = sim[0]
	var ok: bool = sim[1]
	var s = DB.find(it.cargo_var)
	if s == null:
		return
	var brand = _brand(it.brand_id)
	var base_col : Color = brand.color if brand != null else s.color
	_draw_ghost(_ghost_node, it, Color(base_col, 0.35) if ok else Color(0.95, 0.2, 0.15, 0.35),
		Color(1, 1, 1) if ok else Color(1.0, 0.3, 0.25))
	_ghost_node.visible = true

## A see-through copy of piece `it` with a bright outline, added under `parent`.
func _draw_ghost(parent: Node3D, it, fill_col: Color, line_col: Color) -> void:
	var body := MeshInstance3D.new()
	_shape_item_mesh(body, it, DB.find(it.cargo_var))
	var fill := StandardMaterial3D.new()
	fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill.albedo_color = fill_col
	body.material_override = fill
	parent.add_child(body)
	# the outline: every edge of a case, the top + bottom rim of a keg
	var line := StandardMaterial3D.new()
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line.albedo_color = line_col
	var frame := Node3D.new()
	frame.transform = body.transform
	parent.add_child(frame)
	const W := 0.006                                # line thickness (m)
	if body.mesh is BoxMesh:
		var h: Vector3 = (body.mesh as BoxMesh).size * 0.5
		for a in 3:                                  # 4 edges along each axis
			var b := (a + 1) % 3
			var c := (a + 2) % 3
			for sb in [-1.0, 1.0]:
				for sc in [-1.0, 1.0]:
					var bar := MeshInstance3D.new()
					var bm := BoxMesh.new()
					var sz := Vector3(W, W, W)
					sz[a] = h[a] * 2.0 + W
					bm.size = sz
					bar.mesh = bm
					var pos := Vector3.ZERO
					pos[b] = h[b] * sb
					pos[c] = h[c] * sc
					bar.position = pos
					bar.material_override = line
					frame.add_child(bar)
	else:
		var cy := body.mesh as CylinderMesh
		for sy in [-1.0, 1.0]:
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = cy.top_radius - W * 0.5
			tm.outer_radius = cy.top_radius + W * 0.5
			ring.mesh = tm
			ring.position = Vector3(0, cy.height * 0.5 * sy, 0)
			ring.material_override = line
			frame.add_child(ring)

## Where a drop at screen point `p` would land: [item, fits]. Runs the same
## steps as a real drop on a throwaway item, then takes it back off.
func _simulate_drop(p: Vector2):
	var under = _pick_item(p)
	var pos_deck
	if _cur_orient == "side" or under == null:
		pos_deck = _mouse_to_deck(p)
	else:
		pos_deck = under.pos
	if pos_deck == null:
		return null
	var it = stack.add_dropped(_cur_cargo, pos_deck, _cur_orient, _cur_rot, _cur_brand)
	if stack._is_side(it):
		stack.snap_side_keg(it)
		it.z = stack.drop_z(it)
	stack.resolve_overlaps(it)
	if not stack.is_item_valid(it):
		stack.clamp_to_deck(it)
		stack.resolve_overlaps(it)
	var ok: bool = stack.is_item_valid(it)
	stack.items.erase(it)
	return [it, ok]

## Size, place and turn `mi` like the piece `it` (same as _render draws it).
func _shape_item_mesh(mi: MeshInstance3D, it, s) -> void:
	if s.shape == "circle":
		var cy := CylinderMesh.new()
		cy.top_radius = s.radius_in() * IN2M
		cy.bottom_radius = cy.top_radius
		cy.height = s.height_in * IN2M
		mi.mesh = cy
		if it.orient != "up":
			mi.rotation = Vector3(deg_to_rad(90), 0, 0) if it.side_rot90 else Vector3(0, 0, deg_to_rad(90))
	else:
		var bx := BoxMesh.new()
		var e := stack.fp_ext(it)
		bx.size = Vector3(e.x * 2.0 * IN2M, s.height_in * IN2M, e.y * 2.0 * IN2M)
		mi.mesh = bx
	mi.position = Vector3(it.pos.x * IN2M - _wm * 0.5, (it.z + stack.item_height(it) * 0.5) * IN2M, it.pos.y * IN2M - _dm * 0.5)


# ── step-by-step guide: "how to load a pallet" (user 12-14) ──────────────────
# Opens on its own the first time (show_tutorial), and from "❓ How to load a
# pallet" any time. A dim backdrop + gold frame around the part of the screen
# each step talks about. The uneven-load steps swap in a DEMO pallet (two
# half-barrels) so the real warning + readout show what a lopsided load does;
# the player's own pallet comes back untouched when the guide moves on.
var _tut : CanvasLayer = null
var _tut_i := 0
var _tut_t := 0.0
var _tut_rect := Rect2()
var _tut_frame : Control = null
var _tut_card : PanelContainer = null
var _tut_title : Label = null
var _tut_body : Label = null
var _tut_count : Label = null
var _tut_back : Button = null
var _tut_next : Button = null
var _demo_saved = null            # the player's real pallet while a demo pallet is shown

func tutorial_open() -> bool:
	return _tut != null and is_instance_valid(_tut)

func _tut_steps() -> Array:
	var swap := "\nWant a ticket filled with a different beer? Press 🔁 Beer on its line in the order list." if beer_changer.is_valid() else ""
	return [
		{ "target": "orders", "title": "Today's orders",
			"body": "This list is every delivery ticket for today: who it's for, which beer, and how much.\nAs you pack, each ticket ticks off ✔. When every ticket has a ✔, the van has everything it needs." if not order_tickets.is_empty()
				else "The list on the right shows what today's orders need. It counts down as you pack." },
		{ "target": "beers", "title": "Pick the beer",
			"body": "These buttons are the beers in your cold room. Pick one first — the number beside each package shows how many of that beer you have." + swap },
		{ "target": "package", "title": "Pick a package, then drop it",
			"body": "Choose 1/2 keg, 1/6 keg, can case or bottle case, then click the pallet (pad: A). A see-through outline shows where it lands — RED means it won't fit there.\n• Kegs stand side by side (never keg on keg).\n• Cases stack on cases, or on top of upright kegs.\n• At least ¾ of a piece's bottom must sit on something.\n• Click a piece to move it · right-click (pad: B) takes it off." },
		{ "target": "pallet", "demo": "uneven", "card": "top", "title": "What an UNEVEN load does",
			"body": "Two half-barrels, both on the LEFT side. More than 200 lb heavier on one side and you get the ⚠ warning. On the road the van will:\n• lean toward the heavy side\n• pull the steering toward it — hold the wheel the other way to drive straight\n• turn quicker toward the heavy side, slower away from it\n• lose some grip in corners\nThe more lopsided, the harder it pulls — 700 lb+ really yanks." },
		{ "target": "pallet", "demo": "balanced", "card": "top", "title": "Balance it",
			"body": "Same two kegs, one on each side: the warning is gone and the van drives straight.\nAlso watch the readout on the right:\n• F/B (front / back) — the car's tip says which way helps ITS drive wheels.\n• Top-heavy % — keep heavy kegs LOW. A tall load brakes longer, leans more, and can tip over and SPILL in a hard turn." },
		{ "target": "pallet", "card": "top", "title": "Think about the drop order",
			"body": "You unload one stop at a time. Anything stacked on top of a stop's beer has to be moved first — that costs time at the curb.\nPut the first stop's order where you can reach it: on top, or on an edge." },
		{ "target": "strap", "title": "Strap it down",
			"body": "When the list is all ✔, press \"%s\". Only then does the beer leave the cold room. Next you pick the stop order on the map, then drive.\nOpen this guide again any time with ❓ How to load a pallet.%s" % [drive_text.strip_edges(),
				"\nThis car takes %d pallets: fill the first one all the way, then press Confirm → New Pallet." % max_pallets if max_pallets > 1 else ""] },
	]

func open_tutorial() -> void:
	if tutorial_open():
		return
	cancel_carry()
	disarm()
	_tut = CanvasLayer.new()
	_tut.layer = 5
	_tut.set_meta("pad_ui_no_autofocus", true)
	_tut.set_meta("pad_ui_own_cursor", true)
	add_child(_tut)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.38)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_tut.add_child(dim)
	_tut_frame = Control.new()
	_tut_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tut_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut_frame.draw.connect(_draw_tut_frame)
	_tut.add_child(_tut_frame)
	_tut_card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.1, 0.13, 0.97)
	sb.border_color = Color(1.0, 0.85, 0.4)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18; sb.content_margin_right = 18
	sb.content_margin_top = 14; sb.content_margin_bottom = 14
	_tut_card.add_theme_stylebox_override("panel", sb)
	_tut.add_child(_tut_card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_tut_card.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	_tut_title = Label.new()
	_tut_title.add_theme_font_size_override("font_size", 22)
	_tut_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_tut_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_tut_title)
	_tut_count = Label.new()
	_tut_count.add_theme_font_size_override("font_size", 14)
	_tut_count.modulate = Color(0.8, 0.8, 0.8)
	top.add_child(_tut_count)
	_tut_body = Label.new()
	_tut_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_body.custom_minimum_size = Vector2(520, 0)
	_tut_body.add_theme_font_size_override("font_size", 16)
	box.add_child(_tut_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	var skip := Button.new()
	skip.text = "Skip guide"
	skip.custom_minimum_size = Vector2(120, 36)
	skip.pressed.connect(close_tutorial)
	row.add_child(skip)
	_tut_back = Button.new()
	_tut_back.text = "◀ Back"
	_tut_back.custom_minimum_size = Vector2(110, 36)
	_tut_back.pressed.connect(func(): _tut_go(_tut_i - 1))
	row.add_child(_tut_back)
	_tut_next = Button.new()
	_tut_next.custom_minimum_size = Vector2(170, 36)
	_tut_next.pressed.connect(func(): _tut_go(_tut_i + 1))
	row.add_child(_tut_next)
	_tut_go(0)

func _tut_go(i: int) -> void:
	var steps := _tut_steps()
	if i >= steps.size():
		close_tutorial()
		return
	_tut_i = clampi(i, 0, steps.size() - 1)
	var st: Dictionary = steps[_tut_i]
	_tut_title.text = str(st["title"])
	_tut_body.text = str(st["body"])
	_tut_count.text = "step %d of %d" % [_tut_i + 1, steps.size()]
	_tut_back.disabled = _tut_i == 0
	_tut_next.text = "Start loading ✔" if _tut_i == steps.size() - 1 else "Next ▶"
	var demo: String = str(st.get("demo", ""))
	if demo != "":
		_demo_show(demo)
	else:
		_demo_end()
	# card at the bottom middle — or at the top while the step is about the pallet itself
	var at_top: bool = str(st.get("card", "")) == "top"
	_tut_card.anchor_left = 0.5
	_tut_card.anchor_right = 0.5
	_tut_card.anchor_top = 0.0 if at_top else 1.0
	_tut_card.anchor_bottom = _tut_card.anchor_top
	_tut_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tut_card.grow_vertical = Control.GROW_DIRECTION_END if at_top else Control.GROW_DIRECTION_BEGIN
	_tut_card.offset_left = -290.0
	_tut_card.offset_right = 290.0
	_tut_card.offset_top = 14.0 if at_top else -40.0
	_tut_card.offset_bottom = _tut_card.offset_top
	_tut_card.reset_size()
	_tut_rect = _tut_target_rect(str(st["target"]))
	_tut_next.grab_focus()
	_tut_frame.queue_redraw()

func close_tutorial() -> void:
	if not tutorial_open():
		return
	_demo_end()
	_tut.queue_free()
	_tut = null
	_tut_frame = null
	_render()
	var first := _first_hud_button()
	if first != null and _pad_mode:
		first.grab_focus()
	tutorial_done.emit()

## Swap in a demo pallet: two upright half-barrels, both LEFT ("uneven") or one each side ("balanced").
func _demo_show(kind: String) -> void:
	if _demo_saved == null:
		_demo_saved = stack
	var d := PalletStack.new()
	var brand: String = _cur_brand
	var cx: float = DB.DECK_W_IN * 0.5
	var left_y: float = DB.DECK_D_IN - 9.0       # deck Y high = the truck's LEFT side
	var right_y: float = 9.0
	if kind == "uneven":
		d.add_dropped("keg_half_full", Vector2(cx - 11.0, left_y), "up", false, brand)
		d.add_dropped("keg_half_full", Vector2(cx + 11.0, left_y), "up", false, brand)
	else:
		d.add_dropped("keg_half_full", Vector2(cx, left_y), "up", false, brand)
		d.add_dropped("keg_half_full", Vector2(cx, right_y), "up", false, brand)
	stack = d
	_render()

func _demo_end() -> void:
	if _demo_saved == null:
		return
	stack = _demo_saved
	_demo_saved = null
	_render()

func _union(rects: Array) -> Rect2:
	var r := Rect2()
	for x in rects:
		r = x if r.size == Vector2.ZERO else r.merge(x)
	return r

func _tut_target_rect(target: String) -> Rect2:
	match target:
		"orders":
			if _orders_panel != null and _orders_panel.visible:
				return _orders_panel.get_global_rect()
		"beers":
			var rs: Array = []
			for id in _brand_btns:
				rs.append((_brand_btns[id] as Control).get_global_rect())
			return _union(rs) if not rs.is_empty() else Rect2(20, 46, 260, 36)
		"package":
			var rs: Array = []
			for b in _palette_btns:
				rs.append((b as Control).get_global_rect())
			var u := _union(rs)
			u.size.x = 262.0
			return u
		"strap":
			if _strap_btn != null:
				return _strap_btn.get_global_rect()
		"pallet":
			var rs: Array = []
			for cx in [-_wm * 0.5, _wm * 0.5]:
				for cz in [-_dm * 0.5, _dm * 0.5]:
					for cy in [0.0, 0.75]:
						var p := _cam.unproject_position(Vector3(cx, cy, cz))
						rs.append(Rect2(p, Vector2.ONE))
			return _union(rs)
	return Rect2()

func _draw_tut_frame() -> void:
	if _tut_rect.size == Vector2.ZERO:
		return
	var a: float = 0.6 + 0.4 * sin(_tut_t * 4.0)
	_tut_frame.draw_rect(_tut_rect.grow(8.0), Color(1.0, 0.85, 0.3, a), false, 4.0)
