# vessel_silhouette.gd
# Shared 2.5D tank rendering for tall vessels (fermentors, bright tanks, silos…).
#
# View: a 45° oblique. WIDTH (diameter) and HEIGHT stay true lengths on screen; DEPTH
# is shown by drawing circles as ellipses (ratio VIEW_DEPTH). The four legs land at the
# corners of the floor box — that box IS the footprint (collision + pad). Splitting the
# footprint from the tall body lets the player walk behind it; depth ordering + the
# "player window" cutout draw the body over her (translucent) when she's behind.
#
# Host = Node2D (StaticBody2D) with children: Visual (ColorRect = cylinder body, kept
# for fill/click logic), Col (CollisionShape2D), and optionally Label. Call build() from
# _ready()/after load, and update_occlusion() from _process().
class_name VesselSilhouette

const PX_PER_TILE: float = 50.0          # 1 tile = 3 ft ≈ 50 px
const PX_PER_FT: float = PX_PER_TILE / 3.0
const DOME_FT: float = 0.4
const MIN_LEGS_FT: float = 1.0
const VIEW_DEPTH: float = 0.5            # ellipse minor/major — the "45°" foreshortening
const LEG_SPREAD: float = 0.44           # leg x as a fraction of diameter

## Player-window cutout (spec §7). World-space shader → immune to canvas_items stretch.
const HOLE_RADIUS_PX: float = 42.0
const HOLE_SOFT_PX: float = 20.0
const HOLE_MIN_ALPHA: float = 0.45

static var _hole_shader: Shader = null
static func get_hole_shader() -> Shader:
	if _hole_shader == null:
		_hole_shader = Shader.new()
		_hole_shader.code = "\n".join([
			"shader_type canvas_item;",
			"varying vec2 world_pos;",
			"uniform vec2 hole_center = vec2(0.0);",
			"uniform float hole_radius = 0.0;",
			"uniform float hole_soft = 20.0;",
			"uniform float hole_min_alpha = 0.45;",
			"void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }",
			"void fragment() {",
			"\tif (hole_radius > 0.0) {",
			"\t\tfloat d = distance(world_pos, hole_center);",
			"\t\tfloat a = smoothstep(hole_radius - hole_soft, hole_radius, d);",
			"\t\tCOLOR.a *= max(a, hole_min_alpha);",
			"\t\tfloat rim = (1.0 - a) * smoothstep(hole_radius - hole_soft - 3.0, hole_radius - hole_soft, d);",
			"\t\tCOLOR.rgb *= (1.0 - 0.30 * rim);",
			"\t}",
			"}",
		])
	return _hole_shader

static func footprint_size_px(footprint_tiles: float) -> float:
	return footprint_tiles * PX_PER_TILE

## Total drawn height (px) of a horizontal tank = diameter + saddle legs. Used as
## the vertical pitch when stacking horizontals: raising the next tank by this puts
## its feet on the lower tank's top rim (sitting in the rack cradle).
static func horizontal_height_px(height_ft: float) -> float:
	return (height_ft + MIN_LEGS_FT) * PX_PER_FT

## True floor rect the vessel occupies, read from the base collider (orientation-agnostic).
static func footprint_rect_global(host: Node2D, _footprint_tiles: float, _feet_local_y: float) -> Rect2:
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col and col.shape is RectangleShape2D:
		var sz: Vector2 = (col.shape as RectangleShape2D).size
		return Rect2(host.global_position + col.position - sz / 2.0, sz)
	return Rect2(host.global_position, Vector2.ZERO)

## Build the oblique silhouette, size the base collider, draw the leg-box footprint,
## and wire the window material. cfg: { footprint_tiles, height_ft, cone_drop_ft,
## orientation?, body_color? }. Returns { "feet_local_y", "hole_mat" }.
## Take the drawn pieces off again (RoofTank has its own pictures).
static func clear(host: Node2D) -> void:
	_free_pieces(host)

static func build(host: Node2D, cfg: Dictionary) -> Dictionary:
	_free_pieces(host)
	var result: Dictionary
	if String(cfg.get("orientation", "vertical")) == "horizontal":
		result = _build_horizontal(host, cfg)
	elif String(cfg.get("style", "")) == "kettle":
		result = _build_kettle(host, cfg)
	elif String(cfg.get("style", "")) == "brewhouse":
		result = _build_brewhouse(host, cfg)
	elif String(cfg.get("style", "")) == "ceiling_cone":
		result = _build_ceiling_cone(host, cfg)
	else:
		result = _build_vertical(host, cfg)
	var hole_mat := ShaderMaterial.new()
	hole_mat.shader = get_hole_shader()
	hole_mat.set_shader_parameter("hole_soft", HOLE_SOFT_PX)
	hole_mat.set_shader_parameter("hole_min_alpha", HOLE_MIN_ALPHA)
	for c in host.get_children():
		if c is CanvasItem and not (c.name in ["Footprint", "Label", "Col"]):
			c.material = hole_mat
	result["hole_mat"] = hole_mat
	return result

## Free the cosmetic pieces (all Polygon2D/Line2D except the reused Footprint pad).
static func _free_pieces(host: Node2D) -> void:
	for c in host.get_children():
		if (c is Polygon2D or c is Line2D) and c.name != "Footprint":
			c.free()

static func _build_vertical(host: Node2D, cfg: Dictionary) -> Dictionary:
	var footprint_tiles: float = cfg.get("footprint_tiles", 1.0)
	var height_ft: float = cfg.get("height_ft", 8.0)
	var cone_drop_ft: float = cfg.get("cone_drop_ft", 2.5)
	var body_color: Color = cfg.get("body_color", Color(0.58, 0.61, 0.65))
	# Surface finish: "chrome" (polished, high-contrast reflections) or "matte" (brushed,
	# low-contrast). `ring_finish` sets the girth bands independently (usually the opposite).
	var finish: String = String(cfg.get("finish", "standard"))
	var ring_finish: String = String(cfg.get("ring_finish", "standard"))
	var base_color := body_color
	if finish == "chrome":
		base_color = body_color.lightened(0.05)
	elif finish == "matte":
		base_color = body_color.lerp(Color(0.52, 0.53, 0.55), 0.28)

	# roof_cut: tank penetrates a floor/roof — hide the cone, legs, valve and low
	# manway (all "inside" the building); the cylinder is cut flush at its bottom rim.
	var roof_cut := bool(cfg.get("roof_cut", false))
	var w := footprint_size_px(footprint_tiles)          # diameter (true width)
	var rx := w / 2.0
	var ry := rx * VIEW_DEPTH                             # depth radius of a base circle
	var total := height_ft * PX_PER_FT                    # true height
	var half := total / 2.0
	var dome_rise := maxf(DOME_FT * PX_PER_FT, rx * 0.38)  # dished-head rise (reads as a real dome)
	var cone := cone_drop_ft * PX_PER_FT
	var legs := maxf(cone_drop_ft + 0.3, MIN_LEGS_FT) * PX_PER_FT
	var body_h := maxf(total - dome_rise - legs, PX_PER_FT)

	var top_rim_cy := -half + dome_rise
	var bot_rim_cy := top_rim_cy + body_h
	var feet_cy := bot_rim_cy + legs                     # = +half (floor-box center)
	var cone_tip := bot_rim_cy + cone

	# ── Cylinder body (the ColorRect other systems read for the fill bar + clicks) ──
	var visual := host.get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = Vector2(-rx, top_rim_cy)
		visual.size = Vector2(w, body_h)
		visual.color = base_color

	# Name label just below the floor box.
	var lbl := host.get_node_or_null("Label") as Label
	if lbl:
		lbl.position = Vector2(-35, feet_cy + ry + 4)
		lbl.size = Vector2(70, 18)

	# ── Legs: attach UP onto the lower cylinder wall (that's how it stands) and run
	#    straight down past the cone to the floor. Tank-coloured so they read as steel
	#    legs, distinct from the darker cone between them. ──
	var leg_x := w * LEG_SPREAD
	var leg_thick := maxf(w * 0.075, 4.0)
	var attach_y := bot_rim_cy - body_h * 0.14          # legs grab the cylinder here
	if not roof_cut:
		_leg(host, "BackLegL", Vector2(-leg_x, attach_y - ry), Vector2(-leg_x, feet_cy - ry), leg_thick, base_color.darkened(0.22), -1)
		_leg(host, "BackLegR", Vector2(leg_x, attach_y - ry), Vector2(leg_x, feet_cy - ry), leg_thick, base_color.darkened(0.22), -1)

	# ── Bottom rim + cone (skipped when the cone lives inside the building) ──
	if not roof_cut:
		# Far rim of the cylinder→cone junction (full ellipse); the cone covers its front.
		_poly(host, "BottomRim", _ellipse(0, bot_rim_cy, rx, ry), body_color.darkened(0.22), 0)
		# Cone = the FRONT half of the rim (curving down to +ry) converging to the tip. Using
		# the front arc (not a flat line) makes it a solid, opaque, 3-D cone — no see-through
		# to the back — and the metal finish flows straight down onto it.
		var cone_pts := _arc_front(0, bot_rim_cy, rx, ry)
		cone_pts.append(Vector2(0, cone_tip))
		_poly(host, "Cone", cone_pts, body_color.darkened(0.10), 0)
		if ring_finish == "chrome" or ring_finish == "matte":
			_gradient_shape(host, "ConeShade", cone_pts, -rx, rx, _finish_gradient(ring_finish), 0)
		# Soft specular streak down the cone centre → reads as a curved surface.
		var cone_hi_a := 0.20 if ring_finish == "chrome" else 0.09
		_poly(host, "ConeHi", PackedVector2Array([
			Vector2(-rx * 0.10, bot_rim_cy + ry * 0.6), Vector2(rx * 0.10, bot_rim_cy + ry * 0.6),
			Vector2(0, cone_tip)]), Color(1, 1, 1, cone_hi_a), 0)
	else:
		# Cylinder passes through the roof — a subtle collar where it meets the deck.
		_poly(host, "RoofCollar", _ellipse(0, bot_rim_cy, rx, ry), body_color.darkened(0.26), 0)

	# ── Cylinder shading — finish-dependent (chrome = high-contrast reflections, matte
	#    = soft low-contrast, standard = the original subtle look) ──
	_body_shading(host, finish, rx, top_rim_cy, bot_rim_cy)

	# ── Girth bands (rings) — finish set independently of the body ──
	var band_thick := maxf(w * 0.03, 1.5)
	_ring_band(host, "Band1", top_rim_cy + body_h * 0.34, rx, ry, body_color, ring_finish, band_thick)
	_ring_band(host, "Band2", top_rim_cy + body_h * 0.67, rx, ry, body_color, ring_finish, band_thick)

	# ── Side-mounted oval pressure manway (FV 15 BBL+), facing south (front) ──
	# Shadowless/pressure style: a tall oval door clamped to the body low down,
	# its bottom edge ~9 in above where the cone starts.
	if bool(cfg.get("side_manway", false)) and not roof_cut:
		var drx := minf(rx * 0.5, 0.9 * PX_PER_FT)            # WIDE axis (left↔right), fits the body
		var dry := drx * 0.62                                  # short axis (up↕down)
		# The cone visually begins at the FRONT of the bottom ellipse (bot_rim_cy + ry),
		# which sits a full `ry` below the shoulder centre — big on large tanks. Anchor
		# the door to that front edge so the gap reads as a few inches on every size.
		var gap := 0.35 * PX_PER_FT                            # ~4 in of shell above the cone
		var door_cy := (bot_rim_cy + ry) - gap - dry           # bottom edge sits just above the cone
		_poly(host, "SideManwayRim", _ellipse(0, door_cy, drx * 1.12, dry * 1.16), body_color.darkened(0.30), 0)
		_poly(host, "SideManway", _ellipse(0, door_cy, drx, dry), body_color.lightened(0.05), 0)
		_poly(host, "SideManwayHi", _ellipse(-drx * 0.22, door_cy - dry * 0.24, drx * 0.5, dry * 0.5), Color(1, 1, 1, 0.08), 0)
		# Horizontal yoke bar (the pressure clamp) spanning the wide axis, center dog nut.
		_poly(host, "SideManwayYoke", PackedVector2Array([
			Vector2(-drx * 1.08, door_cy - dry * 0.15), Vector2(drx * 1.08, door_cy - dry * 0.15),
			Vector2(drx * 1.08, door_cy + dry * 0.15), Vector2(-drx * 1.08, door_cy + dry * 0.15)
		]), body_color.darkened(0.22), 0)
		_poly(host, "SideManwayNut", _ellipse(0, door_cy, dry * 0.30, dry * 0.30), body_color.darkened(0.40), 0)

	# ── Domed top (curved head) + manway ──
	_build_dome(host, rx, ry, top_rim_cy, dome_rise, body_color, ring_finish)
	if bool(cfg.get("top_manway", false)):
		# Prominent bolted lid on top (nano 5 BBL FV — Hoplex-style top manway).
		var mrx := rx * 0.55
		var mry := ry * 0.60
		var mc_y := top_rim_cy - dome_rise * 0.45
		if bool(cfg.get("raised_manway", false)):
			# Lift the manway onto a short cylindrical collar rising off the dome,
			# so the bolted lid stands proud of the tank top instead of flush.
			# Door as wide as the full lid, but the raise (collar) only half as tall.
			var neck_r := mrx * 0.86
			var neck_ry := mry * 0.86
			var neck_base_y := top_rim_cy - dome_rise * 0.72   # just above the dome crown
			var neck_h := maxf(mry * 2.6, PX_PER_FT * 0.75) * 0.5
			mc_y = neck_base_y - neck_h                         # lid rides on top of the collar
			# Base flange where the collar meets the dome.
			_poly(host, "ManwayFlange", _ellipse(0, neck_base_y, neck_r * 1.18, neck_ry * 1.18), body_color.darkened(0.22), 0)
			# Collar wall (short cylinder).
			_poly(host, "ManwayNeck", PackedVector2Array([
				Vector2(-neck_r, neck_base_y), Vector2(neck_r, neck_base_y),
				Vector2(neck_r, mc_y), Vector2(-neck_r, mc_y)
			]), body_color.darkened(0.05), 0)
			# Right-side shading down the collar.
			_poly(host, "ManwayNeckShade", PackedVector2Array([
				Vector2(neck_r * 0.30, neck_base_y), Vector2(neck_r, neck_base_y),
				Vector2(neck_r, mc_y), Vector2(neck_r * 0.30, mc_y)
			]), Color(0, 0, 0, 0.14), 0)
		_poly(host, "ManwayRim", _ellipse(0, mc_y, mrx * 1.16, mry * 1.16), body_color.darkened(0.28), 0)
		_poly(host, "Manway", _ellipse(0, mc_y, mrx, mry), body_color.lightened(0.06), 0)
		for ang: float in [0.0, PI / 3.0, 2.0 * PI / 3.0, PI, 4.0 * PI / 3.0, 5.0 * PI / 3.0]:
			_poly(host, "Bolt%d" % int(rad_to_deg(ang)),
				_ellipse(cos(ang) * mrx * 1.02, mc_y + sin(ang) * mry * 1.02, mrx * 0.11, mrx * 0.11),
				body_color.darkened(0.42), 0)
		_poly(host, "ManwayWheel", _ellipse(0, mc_y, mrx * 0.3, mry * 0.3), body_color.darkened(0.34), 0)
	else:
		_poly(host, "Manway", _ellipse(0, top_rim_cy - dome_rise * 0.5, rx * 0.32, ry * 0.32), body_color.darkened(0.05), 0)

	# ── Racking valve on the cone front (inside the building when roof_cut) ──
	if not roof_cut:
		var valve_sz := maxf(w * 0.12, 6.0)
		_poly(host, "Valve", PackedVector2Array([
			Vector2(-valve_sz * 0.5, cone_tip - valve_sz * 1.6), Vector2(valve_sz * 0.5, cone_tip - valve_sz * 1.6),
			Vector2(valve_sz * 0.5, cone_tip - valve_sz * 0.6), Vector2(-valve_sz * 0.5, cone_tip - valve_sz * 0.6)
		]), body_color.darkened(0.35), 0)

		# ── Front legs (in front of the cone; tank-coloured so they stand out from it) ──
		_leg(host, "FrontLegL", Vector2(-leg_x, attach_y + ry), Vector2(-leg_x, feet_cy + ry), leg_thick, base_color.lightened(0.02), 0)
		_leg(host, "FrontLegR", Vector2(leg_x, attach_y + ry), Vector2(leg_x, feet_cy + ry), leg_thick, base_color.lightened(0.02), 0)

		# ── Footprint box (the parallelogram the legs stand on) ──
		_ensure_pad(host, PackedVector2Array([
			Vector2(-leg_x, feet_cy + ry), Vector2(leg_x, feet_cy + ry),
			Vector2(leg_x, feet_cy - ry), Vector2(-leg_x, feet_cy - ry)
		]))

	# ── Base collision: the floor box (width = diameter, depth foreshortened) ──
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col:
		var rect := RectangleShape2D.new()
		var depth := 2.0 * ry + 12.0
		rect.size = Vector2(w, depth)
		col.shape = rect
		col.position = Vector2(0, bot_rim_cy if roof_cut else feet_cy)

	# roof_cut: the "floor contact" is the bottom rim (the roof line), not the feet.
	return { "feet_local_y": bot_rim_cy if roof_cut else feet_cy }

# ── Ceiling-mounted cone: the conical bottom of an outdoor roof tank, hanging
#    through the cellar ceiling. Origin (0,0) is the ceiling attach point; the cone
#    hangs DOWN (+y) to a truncated outlet + butterfly valve. Complement of roof_cut.
#    cfg: { footprint_tiles = top diameter, cone_len_ft = hang length, body_color? }
static func _build_ceiling_cone(host: Node2D, cfg: Dictionary) -> Dictionary:
	var footprint_tiles: float = cfg.get("footprint_tiles", 3.0)
	var cone_len_ft: float = cfg.get("cone_len_ft", 12.0)
	var body_color: Color = cfg.get("body_color", Color(0.70, 0.73, 0.78))
	var w := footprint_size_px(footprint_tiles)
	var rx := w / 2.0
	var ry := rx * VIEW_DEPTH
	var clen := cone_len_ft * PX_PER_FT
	var br := rx * 0.16                                   # truncated outlet radius (not a point)
	var out_y := clen
	var valve_y := out_y + maxf(PX_PER_FT * 0.9, 14.0)
	# frustum body + shading
	_poly(host, "ConeBody", PackedVector2Array([
		Vector2(-rx, 0), Vector2(rx, 0), Vector2(br, out_y), Vector2(-br, out_y)
	]), body_color, 0)
	_poly(host, "ConeShade", PackedVector2Array([
		Vector2(0, 0), Vector2(rx, 0), Vector2(br, out_y), Vector2(0, out_y)
	]), Color(0, 0, 0, 0.15), 0)
	_poly(host, "ConeHi", PackedVector2Array([
		Vector2(-rx, 0), Vector2(-rx * 0.42, 0), Vector2(-br * 0.7, out_y), Vector2(-br, out_y)
	]), Color(1, 1, 1, 0.10), 0)
	# shoulder ring where it meets the ceiling + dished face seen from below
	_poly(host, "ConeShoulder", _ellipse(0, 0, rx * 1.06, ry * 1.06), body_color.darkened(0.20), 0)
	_poly(host, "ConeFace", _ellipse(0, 0, rx * 0.80, ry * 0.80), body_color.lightened(0.08), 0)
	# outlet flange + racking pipe + butterfly valve at the tip
	_poly(host, "ConeOutlet", _ellipse(0, out_y, br, br * 0.5), body_color.darkened(0.14), 0)
	_poly(host, "ConeValvePipe", PackedVector2Array([
		Vector2(-8, out_y), Vector2(8, out_y), Vector2(8, valve_y), Vector2(-8, valve_y)
	]), body_color.darkened(0.10), 0)
	_poly(host, "ConeValve", _ellipse(0, valve_y + 8, 15.0, 8.0), body_color.darkened(0.30), 0)
	# Visual ColorRect (kept invisible — the polys are the look) for occlusion/clicks.
	var visual := host.get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = Vector2(-rx, 0)
		visual.size = Vector2(w, valve_y + 16.0)
		visual.color = Color(0, 0, 0, 0)
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col:
		var rect := RectangleShape2D.new()
		rect.size = Vector2(w, valve_y + 16.0)
		col.shape = rect
		col.position = Vector2(0, (valve_y + 16.0) / 2.0)
	return { "feet_local_y": valve_y + 16.0 }

# ── Horizontal (lager) tank: a cylinder lying on saddle legs ─────────────────
# footprint_tiles encodes the tank LENGTH; height_ft encodes the diameter.
static func _build_horizontal(host: Node2D, cfg: Dictionary) -> Dictionary:
	var length := footprint_size_px(cfg.get("footprint_tiles", 3.0))     # true length
	var dia := float(cfg.get("height_ft", 4.0)) * PX_PER_FT               # diameter
	var body_color: Color = cfg.get("body_color", Color(0.58, 0.61, 0.65))

	var legs := MIN_LEGS_FT * PX_PER_FT
	var total := dia + legs
	var half := total / 2.0
	var body_top := -half
	var body_bot := -half + dia
	var cy := (body_top + body_bot) / 2.0
	var feet_cy := half
	var cap_r := dia * 0.36
	var half_len := length / 2.0
	var depth_ry := (dia / 2.0) * VIEW_DEPTH

	# Rectangular body bounds (invisible ColorRect kept for fill/click logic).
	var visual := host.get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = Vector2(-half_len, body_top)
		visual.size = Vector2(length, dia)
		visual.color = Color(body_color, 0.0)   # invisible; the capsule below is the body

	var lbl := host.get_node_or_null("Label") as Label
	if lbl:
		lbl.position = Vector2(-35, feet_cy + depth_ry + 4)
		lbl.size = Vector2(70, 18)

	# Saddle supports (back then front for depth).
	var sad_x := half_len * 0.55
	for sx in [-sad_x, sad_x]:
		_poly(host, "SaddleB_%d" % int(sx), PackedVector2Array([
			Vector2(sx - dia * 0.18, body_bot - depth_ry), Vector2(sx + dia * 0.18, body_bot - depth_ry),
			Vector2(sx + dia * 0.30, feet_cy - depth_ry), Vector2(sx - dia * 0.30, feet_cy - depth_ry)
		]), body_color.darkened(0.5), -1)
		_poly(host, "SaddleF_%d" % int(sx), PackedVector2Array([
			Vector2(sx - dia * 0.18, body_bot + depth_ry), Vector2(sx + dia * 0.18, body_bot + depth_ry),
			Vector2(sx + dia * 0.30, feet_cy + depth_ry), Vector2(sx - dia * 0.30, feet_cy + depth_ry)
		]), body_color.darkened(0.4), 0)

	# Capsule body (rounded horizontal cylinder).
	_poly(host, "HBody", _capsule(half_len, cy, cap_r, dia / 2.0), body_color, 0)
	# Top sheen + bottom shade for roundness.
	_poly(host, "HHi", _capsule(half_len, cy - dia * 0.18, cap_r * 0.9, dia * 0.16), Color(1, 1, 1, 0.10), 0)
	_poly(host, "HShade", _capsule(half_len, cy + dia * 0.30, cap_r * 0.95, dia * 0.14), Color(0, 0, 0, 0.12), 0)
	# End cap ellipse (the near end reads as a disc).
	_poly(host, "HEnd", _ellipse(half_len - cap_r * 0.4, cy, cap_r * 0.55, dia / 2.0), body_color.darkened(0.16), 0)
	# Girth rings.
	for gx in [-length * 0.18, length * 0.18]:
		_ring(host, "Ring_%d" % int(gx), gx, cy, cap_r * 0.4, dia / 2.0, body_color.darkened(0.26), maxf(dia * 0.03, 1.5))
	# Manway on top.
	_poly(host, "HManway", _ellipse(0, cy - dia * 0.32, cap_r * 0.5, dia * 0.14), body_color.darkened(0.05), 0)

	# Footprint box (length × foreshortened depth) + collision.
	var fw := length * 0.9
	_ensure_pad(host, PackedVector2Array([
		Vector2(-fw / 2.0, feet_cy + depth_ry), Vector2(fw / 2.0, feet_cy + depth_ry),
		Vector2(fw / 2.0, feet_cy - depth_ry), Vector2(-fw / 2.0, feet_cy - depth_ry)
	]))
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col:
		var rect := RectangleShape2D.new()
		rect.size = Vector2(fw, 2.0 * depth_ry + 12.0)
		col.shape = rect
		col.position = Vector2(0, feet_cy)

	return { "feet_local_y": feet_cy }

# ── Brewhouse vessel (mash tun / boil kettle): a WIDE, SQUAT kettle ──────────
# Same oblique steel look as the fermentors, but short + fat with a domed top,
# a shallow dished bottom, short legs, and a top fitting (vapor stack on the
# kettle, rake drive on the mash tun). body_color reflects the vessel contents.
static func _build_brewhouse(host: Node2D, cfg: Dictionary) -> Dictionary:
	var footprint_tiles: float = cfg.get("footprint_tiles", 3.2)
	var height_ft: float = cfg.get("height_ft", 7.0)
	var dish_ft: float = cfg.get("cone_drop_ft", 0.5)
	var body_color: Color = cfg.get("body_color", Color(0.58, 0.61, 0.65))
	var top_fitting: String = String(cfg.get("top_fitting", "none"))

	var w := footprint_size_px(footprint_tiles)          # diameter (true width)
	var rx := w / 2.0
	var ry := rx * VIEW_DEPTH
	var total := height_ft * PX_PER_FT
	var half := total / 2.0
	var dome_rise := 0.7 * PX_PER_FT
	var legs := MIN_LEGS_FT * PX_PER_FT
	var dish := dish_ft * PX_PER_FT
	var body_h := maxf(total - dome_rise - legs, PX_PER_FT)

	var top_rim_cy := -half + dome_rise
	var bot_rim_cy := top_rim_cy + body_h
	var feet_cy := bot_rim_cy + legs

	# ── Cylinder body (the ColorRect other systems read for state color + clicks) ──
	var visual := host.get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = Vector2(-rx, top_rim_cy)
		visual.size = Vector2(w, body_h)
		visual.color = body_color

	var lbl := host.get_node_or_null("Label") as Label
	if lbl:
		lbl.position = Vector2(-40, feet_cy + ry + 4)
		lbl.size = Vector2(80, 18)

	# ── Back legs ──
	var leg_x := w * LEG_SPREAD
	var leg_thick := maxf(w * 0.05, 3.0)
	_leg(host, "BackLegL", Vector2(-leg_x, bot_rim_cy - ry), Vector2(-leg_x, feet_cy - ry), leg_thick, body_color.darkened(0.5), -1)
	_leg(host, "BackLegR", Vector2(leg_x, bot_rim_cy - ry), Vector2(leg_x, feet_cy - ry), leg_thick, body_color.darkened(0.5), -1)

	# ── Shallow dished bottom + bottom rim ──
	_poly(host, "Dish", _ellipse(0, bot_rim_cy + dish * 0.45, rx * 0.99, ry + dish * 0.5), body_color.darkened(0.16), 0)
	_poly(host, "BottomRim", _ellipse(0, bot_rim_cy, rx, ry), body_color.darkened(0.22), 0)

	# ── Cylinder shading ──
	_poly(host, "BodyHi", PackedVector2Array([
		Vector2(-rx * 0.74, top_rim_cy), Vector2(-rx * 0.30, top_rim_cy),
		Vector2(-rx * 0.30, bot_rim_cy), Vector2(-rx * 0.74, bot_rim_cy)
	]), Color(1, 1, 1, 0.10), 0)
	_poly(host, "BodyShade", PackedVector2Array([
		Vector2(rx * 0.42, top_rim_cy), Vector2(rx, top_rim_cy),
		Vector2(rx, bot_rim_cy), Vector2(rx * 0.42, bot_rim_cy)
	]), Color(0, 0, 0, 0.13), 0)

	# ── Girth band across the middle ──
	_arc_line(host, "Band1", 0, top_rim_cy + body_h * 0.52, rx, ry, body_color.darkened(0.28), maxf(w * 0.025, 1.5))

	# ── Lower-body door: a big grain-out door (mash tun) or a small hatch ──
	if bool(cfg.get("grain_door", false)):
		# Large hinged grain-out door on the OUTER-lower side (opposite the manway,
		# facing the open floor) so the player can rake spent grain out onto it.
		var gside := -1.0
		var msd: float = cfg.get("manway_side", 0.0)
		if absf(msd) > 0.5:
			gside = -signf(msd)
		var gdw := w * 0.30
		var gdh := body_h * 0.54
		var gdcx := gside * rx * 0.30
		var gdcy := top_rim_cy + body_h * 0.60
		var gl := gdcx - gdw * 0.5
		var gr := gdcx + gdw * 0.5
		var gt := gdcy - gdh * 0.5
		var gb := gdcy + gdh * 0.5
		_poly(host, "GrainFrame", PackedVector2Array([
			Vector2(gl - 2.5, gt - 2.5), Vector2(gr + 2.5, gt - 2.5), Vector2(gr + 2.5, gb + 2.5), Vector2(gl - 2.5, gb + 2.5)
		]), body_color.darkened(0.42), 0)
		_poly(host, "GrainDoor", PackedVector2Array([
			Vector2(gl, gt), Vector2(gr, gt), Vector2(gr, gb), Vector2(gl, gb)
		]), body_color.darkened(0.22), 0)
		# Hinge knuckles down the OUTER edge.
		var hinge_x := gdcx + gside * gdw * 0.5
		for hy: float in [0.22, 0.5, 0.78]:
			_poly(host, "GrainHinge%d" % int(hy * 100),
				_ellipse(hinge_x, lerpf(gt, gb, hy), 3.0, 4.5), body_color.darkened(0.52), 0)
		# Vertical latch handle near the INNER edge.
		var handle_x := gdcx - gside * gdw * 0.32
		_leg(host, "GrainLatch", Vector2(handle_x, gdcy - gdh * 0.16), Vector2(handle_x, gdcy + gdh * 0.16),
			maxf(w * 0.03, 2.5), body_color.darkened(0.5), 0)
	else:
		var hatch_w := w * 0.20
		var hatch_h := body_h * 0.34
		var hatch_cy := top_rim_cy + body_h * 0.66
		_poly(host, "Hatch", PackedVector2Array([
			Vector2(-hatch_w * 0.5, hatch_cy - hatch_h * 0.5), Vector2(hatch_w * 0.5, hatch_cy - hatch_h * 0.5),
			Vector2(hatch_w * 0.5, hatch_cy + hatch_h * 0.5), Vector2(-hatch_w * 0.5, hatch_cy + hatch_h * 0.5)
		]), body_color.darkened(0.30), 0)
		_poly(host, "HatchBolt", _ellipse(0, hatch_cy, hatch_w * 0.12, hatch_w * 0.12), body_color.lightened(0.15), 0)

	# ── Sight glass tube on the front-right ──
	var sg_x := rx * 0.60
	var sg_w := maxf(w * 0.035, 2.5)
	_poly(host, "SightGlass", PackedVector2Array([
		Vector2(sg_x - sg_w, top_rim_cy + body_h * 0.12), Vector2(sg_x + sg_w, top_rim_cy + body_h * 0.12),
		Vector2(sg_x + sg_w, bot_rim_cy - body_h * 0.06), Vector2(sg_x - sg_w, bot_rim_cy - body_h * 0.06)
	]), Color(0.85, 0.90, 0.95, 0.55), 0)

	# ── Domed top ──
	_poly(host, "Dome", _ellipse(0, top_rim_cy - dome_rise * 0.4, rx, ry + dome_rise * 0.6), body_color.lightened(0.12), 0)
	var dome_top_cy := top_rim_cy - dome_rise

	# ── Top fitting: vapor stack (kettle) or rake drive (mash tun) ──
	if top_fitting == "stack":
		var st_w := w * 0.15
		var st_h := total * 0.42
		_poly(host, "Stack", PackedVector2Array([
			Vector2(-st_w * 0.6, dome_top_cy), Vector2(st_w * 0.6, dome_top_cy),
			Vector2(st_w * 0.42, dome_top_cy - st_h), Vector2(-st_w * 0.42, dome_top_cy - st_h)
		]), body_color.darkened(0.10), 0)
		_poly(host, "StackCap", _ellipse(0, dome_top_cy - st_h, st_w * 0.55, st_w * 0.55 * VIEW_DEPTH), body_color.darkened(0.28), 0)
	elif top_fitting == "rake":
		var mt_w := w * 0.22
		var mt_h := 0.9 * PX_PER_FT
		_leg(host, "RakeShaftL", Vector2(-mt_w * 0.4, dome_top_cy), Vector2(-mt_w * 0.4, dome_top_cy - mt_h), maxf(w * 0.03, 2.0), body_color.darkened(0.4), 0)
		_leg(host, "RakeShaftR", Vector2(mt_w * 0.4, dome_top_cy), Vector2(mt_w * 0.4, dome_top_cy - mt_h), maxf(w * 0.03, 2.0), body_color.darkened(0.4), 0)
		_poly(host, "RakeMotor", PackedVector2Array([
			Vector2(-mt_w * 0.5, dome_top_cy - mt_h), Vector2(mt_w * 0.5, dome_top_cy - mt_h),
			Vector2(mt_w * 0.5, dome_top_cy - mt_h - mt_w * 0.5), Vector2(-mt_w * 0.5, dome_top_cy - mt_h - mt_w * 0.5)
		]), body_color.darkened(0.22), 0)

	# ── Manway door ──
	# manway_side ≠ 0 → a proper hinged pressure door on the inner-upper body, at
	# the catwalk-platform height so the player can reach it from the stairs.
	var ms: float = cfg.get("manway_side", 0.0)
	if absf(ms) > 0.5:
		var dcx := ms * rx * 0.52
		var dcy := top_rim_cy + body_h * 0.12
		var drx := w * 0.10
		var dry := w * 0.135
		_poly(host, "ManwayRim", _ellipse(dcx, dcy, drx * 1.20, dry * 1.16), body_color.darkened(0.32), 0)
		_poly(host, "ManwayDoor", _ellipse(dcx, dcy, drx, dry), body_color.lightened(0.06), 0)
		# Four dog bolts around the rim.
		for ang: float in [0.0, PI * 0.5, PI, PI * 1.5]:
			_poly(host, "ManwayBolt%d" % int(rad_to_deg(ang)),
				_ellipse(dcx + cos(ang) * drx * 0.95, dcy + sin(ang) * dry * 0.95, drx * 0.14, drx * 0.14),
				body_color.darkened(0.42), 0)
		# Central hand-wheel + spokes.
		_poly(host, "ManwayWheel", _ellipse(dcx, dcy, drx * 0.34, dry * 0.34), body_color.darkened(0.36), 0)
		_leg(host, "ManwaySpokeH", Vector2(dcx - drx * 0.34, dcy), Vector2(dcx + drx * 0.34, dcy), 2.0, body_color.darkened(0.46), 0)
		_leg(host, "ManwaySpokeV", Vector2(dcx, dcy - dry * 0.34), Vector2(dcx, dcy + dry * 0.34), 2.0, body_color.darkened(0.46), 0)
	else:
		_poly(host, "Manway", _ellipse(rx * 0.30, dome_top_cy + dome_rise * 0.35, rx * 0.26, ry * 0.26), body_color.darkened(0.05), 0)

	# ── Front legs ──
	_leg(host, "FrontLegL", Vector2(-leg_x, bot_rim_cy + ry), Vector2(-leg_x, feet_cy + ry), leg_thick, body_color.darkened(0.4), 0)
	_leg(host, "FrontLegR", Vector2(leg_x, bot_rim_cy + ry), Vector2(leg_x, feet_cy + ry), leg_thick, body_color.darkened(0.4), 0)

	# ── Footprint pad + base collision ──
	_ensure_pad(host, PackedVector2Array([
		Vector2(-leg_x, feet_cy + ry), Vector2(leg_x, feet_cy + ry),
		Vector2(leg_x, feet_cy - ry), Vector2(-leg_x, feet_cy - ry)
	]))
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col:
		var rect := RectangleShape2D.new()
		rect.size = Vector2(w, 2.0 * ry + 12.0)
		col.shape = rect
		col.position = Vector2(0, feet_cy)

	return { "feet_local_y": feet_cy }

# ── Simple kettle (5 BBL nano rig): straight-wall pot, flat lid, tripod legs ──
# No dome, rake, stack or big pressure manway — a plain brew kettle you reach from
# the floor (Blichmann-style). Same oblique steel look as the other vessels.
static func _build_kettle(host: Node2D, cfg: Dictionary) -> Dictionary:
	var footprint_tiles: float = cfg.get("footprint_tiles", 1.2)
	var height_ft: float = cfg.get("height_ft", 6.5)
	var body_color: Color = cfg.get("body_color", Color(0.58, 0.61, 0.65))
	var w := footprint_size_px(footprint_tiles)
	var rx := w / 2.0
	var ry := rx * VIEW_DEPTH
	var total := height_ft * PX_PER_FT
	var half := total / 2.0
	var legs := MIN_LEGS_FT * PX_PER_FT * 1.15          # modest tripod stand
	var lid_rise := 0.3 * PX_PER_FT
	var body_h := maxf(total - legs - lid_rise, PX_PER_FT)
	var top_cy := -half + lid_rise
	var bot_cy := top_cy + body_h
	var feet_cy := bot_cy + legs

	var visual := host.get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = Vector2(-rx, top_cy)
		visual.size = Vector2(w, body_h)
		visual.color = body_color
	var lbl := host.get_node_or_null("Label") as Label
	if lbl:
		lbl.position = Vector2(-40, feet_cy + ry + 4)
		lbl.size = Vector2(80, 18)

	var leg_x := w * LEG_SPREAD
	var leg_thick := maxf(w * 0.045, 2.5)
	# Back legs (splay outward toward the feet).
	_leg(host, "BackLegL", Vector2(-leg_x, bot_cy - ry), Vector2(-leg_x * 1.12, feet_cy - ry), leg_thick, body_color.darkened(0.5), -1)
	_leg(host, "BackLegR", Vector2(leg_x, bot_cy - ry), Vector2(leg_x * 1.12, feet_cy - ry), leg_thick, body_color.darkened(0.5), -1)
	# Flat bottom.
	_poly(host, "BottomRim", _ellipse(0, bot_cy, rx, ry), body_color.darkened(0.22), 0)
	# Cylinder shading.
	_poly(host, "BodyHi", PackedVector2Array([
		Vector2(-rx * 0.72, top_cy), Vector2(-rx * 0.32, top_cy),
		Vector2(-rx * 0.32, bot_cy), Vector2(-rx * 0.72, bot_cy)]), Color(1, 1, 1, 0.10), 0)
	_poly(host, "BodyShade", PackedVector2Array([
		Vector2(rx * 0.42, top_cy), Vector2(rx, top_cy),
		Vector2(rx, bot_cy), Vector2(rx * 0.42, bot_cy)]), Color(0, 0, 0, 0.13), 0)
	# Girth band.
	_arc_line(host, "Band", 0, top_cy + body_h * 0.5, rx, ry, body_color.darkened(0.26), maxf(w * 0.02, 1.5))
	# Sight-glass tube on the front-right.
	_poly(host, "SightGlass", PackedVector2Array([
		Vector2(rx * 0.6 - 2.5, top_cy + body_h * 0.15), Vector2(rx * 0.6 + 2.5, top_cy + body_h * 0.15),
		Vector2(rx * 0.6 + 2.5, bot_cy - body_h * 0.08), Vector2(rx * 0.6 - 2.5, bot_cy - body_h * 0.08)]),
		Color(0.85, 0.90, 0.95, 0.55), 0)
	# Flat lid (a slightly raised disc) + rim.
	_poly(host, "LidRim", _ellipse(0, top_cy, rx, ry), body_color.darkened(0.18), 0)
	_poly(host, "Lid", _ellipse(0, top_cy - lid_rise * 0.5, rx * 0.95, ry * 0.95), body_color.lightened(0.12), 0)
	# Lid handle (little arch).
	var hh := rx * 0.22
	var lh_y := top_cy - lid_rise * 0.5
	_leg(host, "HandleL", Vector2(-hh, lh_y), Vector2(-hh, lh_y - 7.0), 2.5, body_color.darkened(0.4), 0)
	_leg(host, "HandleR", Vector2(hh, lh_y), Vector2(hh, lh_y - 7.0), 2.5, body_color.darkened(0.4), 0)
	_leg(host, "HandleTop", Vector2(-hh, lh_y - 7.0), Vector2(hh, lh_y - 7.0), 2.5, body_color.darkened(0.4), 0)
	# Front-lower drain valve.
	_poly(host, "Valve", _ellipse(rx * 0.42, top_cy + body_h * 0.78, w * 0.05, w * 0.05), body_color.darkened(0.3), 0)
	# Front legs.
	_leg(host, "FrontLegL", Vector2(-leg_x, bot_cy + ry), Vector2(-leg_x * 1.12, feet_cy + ry), leg_thick, body_color.darkened(0.4), 0)
	_leg(host, "FrontLegR", Vector2(leg_x, bot_cy + ry), Vector2(leg_x * 1.12, feet_cy + ry), leg_thick, body_color.darkened(0.4), 0)
	# Footprint pad + base collision.
	_ensure_pad(host, PackedVector2Array([
		Vector2(-leg_x * 1.12, feet_cy + ry), Vector2(leg_x * 1.12, feet_cy + ry),
		Vector2(leg_x * 1.12, feet_cy - ry), Vector2(-leg_x * 1.12, feet_cy - ry)]))
	var col := host.get_node_or_null("Col") as CollisionShape2D
	if col:
		var rect := RectangleShape2D.new()
		rect.size = Vector2(w, 2.0 * ry + 12.0)
		col.shape = rect
		col.position = Vector2(0, feet_cy)
	return {"feet_local_y": feet_cy}

## Per-frame depth ordering + window. Pass/return the cached player so the vessel keeps
## the reference. Player behind → vessel draws over her (z=1) with a soft window cut at
## her position; otherwise z=0 and the window closes. floor_y: world y of the feet when
## they aren't the host's own (a tank up in a stack stands where its bottom tank does).
static func update_occlusion(host: Node2D, cached_player: Node2D, feet_local_y: float, hole_mat: ShaderMaterial, floor_y: float = INF) -> Node2D:
	if cached_player == null or not is_instance_valid(cached_player):
		var scene := host.get_tree().current_scene
		cached_player = (scene.find_child("Player", true, false) as Node2D) if scene else null
		if cached_player == null:
			return null
	var player_feet: float = cached_player.global_position.y + 28.0
	var my_base: float = floor_y if floor_y != INF else host.global_position.y + feet_local_y
	var behind: bool = player_feet < my_base
	host.z_index = 1 if behind else 0
	if hole_mat:
		if behind:
			hole_mat.set_shader_parameter("hole_center", cached_player.global_position)
			hole_mat.set_shader_parameter("hole_radius", HOLE_RADIUS_PX)
		else:
			hole_mat.set_shader_parameter("hole_radius", 0.0)
	return cached_player

# ─── surface finish ───────────────────────────────────────────────────────────

## Vertical shading stripes across the cylinder body. Chrome = strong bright/dark
## reflection banding; matte = soft low-contrast; standard = the original two stripes.
static func _body_shading(host: Node2D, finish: String, rx: float, y0: float, y1: float) -> void:
	if finish == "chrome" or finish == "matte":
		var rect := PackedVector2Array([Vector2(-rx, y0), Vector2(rx, y0), Vector2(rx, y1), Vector2(-rx, y1)])
		_gradient_shape(host, finish + "Shade", rect, -rx, rx, _finish_gradient(finish), 0)
	else:
		_stripe(host, "BodyHi", -rx * 0.72, -rx * 0.28, y0, y1, Color(1, 1, 1, 0.10))
		_stripe(host, "BodyShade", rx * 0.45, rx * 1.00, y0, y1, Color(0, 0, 0, 0.13))

## The reflection gradient for a finish. Chrome = dark edges → soft bright vertical
## highlight → darker reflection band → secondary glint. Matte = soft, broad, flat.
static func _finish_gradient(finish: String) -> Gradient:
	var g := Gradient.new()
	if finish == "chrome":
		g.offsets = PackedFloat32Array([0.00, 0.10, 0.30, 0.42, 0.52, 0.68, 0.82, 1.00])
		g.colors = PackedColorArray([
			Color(0.05, 0.06, 0.08, 0.48), Color(0.12, 0.13, 0.15, 0.14),
			Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.72), Color(1, 1, 1, 0.22),
			Color(0.10, 0.11, 0.13, 0.16), Color(1, 1, 1, 0.34), Color(0.04, 0.05, 0.07, 0.46)])
	else:  # matte
		g.offsets = PackedFloat32Array([0.0, 0.4, 0.75, 1.0])
		g.colors = PackedColorArray([
			Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.02), Color(0, 0, 0, 0.05), Color(0, 0, 0, 0.09)])
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	return g

## Map a horizontal gradient across [x_left, x_right] over ANY polygon (body, cone, dome).
static func _gradient_shape(host: Node2D, nm: String, pts: PackedVector2Array,
		x_left: float, x_right: float, grad: Gradient, z: int) -> void:
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 4
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 0)
	var span := maxf(x_right - x_left, 0.001)
	var uv := PackedVector2Array()
	for v in pts:
		uv.append(Vector2(clampf((v.x - x_left) / span, 0.0, 1.0) * 128.0, 2.0))
	var p := Polygon2D.new()
	p.name = nm
	p.polygon = pts
	p.uv = uv
	p.texture = tex
	p.z_index = z
	host.add_child(p)

## A curved dished head: crown arc over the top + front rim arc, filled + finish-shaded,
## with a crown glint and a shaded front lip so it reads as a rounded 3-D dome.
static func _build_dome(host: Node2D, rx: float, ry: float, top_rim_cy: float,
		dome_h: float, body_color: Color, ring_finish: String) -> void:
	var steps := 26
	var pts := PackedVector2Array()
	for i in range(steps + 1):                       # crown: left → peak → right (top half)
		var a := PI + PI * float(i) / float(steps)
		pts.append(Vector2(rx * cos(a), top_rim_cy + dome_h * sin(a)))
	for i in range(steps + 1):                       # front rim: right → front → left (near half)
		var a2 := PI * float(i) / float(steps)
		pts.append(Vector2(rx * cos(a2), top_rim_cy + ry * sin(a2)))
	_poly(host, "Dome", pts, body_color.lightened(0.07), 0)
	if ring_finish == "chrome" or ring_finish == "matte":
		_gradient_shape(host, "DomeShade", pts, -rx, rx, _finish_gradient(ring_finish), 0)
	# Vertical shading so it reads domed (not a flat disc): bright cap near the crown,
	# gentle shade sinking toward the front lip.
	var vg := Gradient.new()
	vg.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	vg.colors = PackedColorArray([Color(1, 1, 1, 0.20), Color(1, 1, 1, 0.03), Color(0, 0, 0, 0.16)])
	vg.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	var tex := GradientTexture2D.new()
	tex.gradient = vg
	tex.width = 4
	tex.height = 128
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)                      # VERTICAL gradient (crown → front lip)
	var y_top := top_rim_cy - dome_h
	var y_bot := top_rim_cy + ry
	var span := maxf(y_bot - y_top, 0.001)
	var uv := PackedVector2Array()
	for v in pts:
		uv.append(Vector2(2.0, clampf((v.y - y_top) / span, 0.0, 1.0) * 128.0))
	var p := Polygon2D.new()
	p.name = "DomeVShade"
	p.polygon = pts
	p.uv = uv
	p.texture = tex
	p.z_index = 0
	host.add_child(p)
	# tight crown glint (upper-left specular)
	_poly(host, "DomeGlint", _ellipse(-rx * 0.26, top_rim_cy - dome_h * 0.55, rx * 0.22, dome_h * 0.26), Color(1, 1, 1, 0.28), 0)
	# front lip line (seats the dome on the cylinder)
	_arc_line(host, "DomeLip", 0, top_rim_cy, rx, ry, body_color.darkened(0.16), maxf(rx * 0.05, 1.5))

## A girth ring (front ellipse arc). Chrome = darker base + a bright specular highlight;
## matte = a single flat muted arc; standard = the original darkened arc.
static func _ring_band(host: Node2D, nm: String, cy: float, rx: float, ry: float,
		body_color: Color, ring_finish: String, thick: float) -> void:
	match ring_finish:
		"chrome":
			_arc_line(host, nm, 0, cy, rx, ry, body_color.darkened(0.34), thick * 1.25)
			_arc_line(host, nm + "Hi", 0, cy - maxf(thick * 0.5, 1.0), rx, ry, Color(1, 1, 1, 0.55), maxf(thick * 0.5, 1.0))
		"matte":
			_arc_line(host, nm, 0, cy, rx, ry, body_color.darkened(0.14), thick)
		_:
			_arc_line(host, nm, 0, cy, rx, ry, body_color.darkened(0.28), thick)

static func _stripe(host: Node2D, nm: String, x0: float, x1: float, y0: float, y1: float, col: Color) -> void:
	_poly(host, nm, PackedVector2Array([
		Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]), col, 0)

# ─── internals ──────────────────────────────────────────────────────────────

static func _ellipse(cx: float, cy: float, rx: float, ry: float, steps: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(Vector2(cx + rx * cos(a), cy + ry * sin(a)))
	return pts

## Bottom (front-facing) half of an ellipse, left to right.
static func _arc_front(cx: float, cy: float, rx: float, ry: float, steps: int = 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps + 1):
		var a := PI * float(i) / float(steps)
		pts.append(Vector2(cx - rx * cos(a), cy + ry * sin(a)))
	return pts

## Rounded-rectangle (stadium/capsule) outline for a horizontal cylinder.
static func _capsule(half_len: float, cy: float, cap_r: float, ry: float, steps: int = 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sx := half_len - cap_r
	for i in range(steps + 1):
		var a := -PI / 2.0 + PI * float(i) / float(steps)
		pts.append(Vector2(sx + cap_r * cos(a), cy + ry * sin(a)))
	for i in range(steps + 1):
		var a := PI / 2.0 + PI * float(i) / float(steps)
		pts.append(Vector2(-sx + cap_r * cos(a), cy + ry * sin(a)))
	return pts

## Closed vertical ellipse (a girth ring around a horizontal cylinder).
static func _ring(host: Node2D, nm: String, cx: float, cy: float, rx: float, ry: float, col: Color, thick: float) -> void:
	var ln := Line2D.new()
	ln.name = nm
	ln.width = thick
	ln.default_color = col
	ln.z_index = 0
	var pts := _ellipse(cx, cy, rx, ry, 20)
	pts.append(pts[0])
	ln.points = pts
	host.add_child(ln)

static func _poly(host: Node2D, nm: String, pts: PackedVector2Array, col: Color, z: int) -> void:
	var p := Polygon2D.new()
	p.name = nm
	p.polygon = pts
	p.color = col
	p.z_index = z
	host.add_child(p)

static func _arc_line(host: Node2D, nm: String, cx: float, cy: float, rx: float, ry: float, col: Color, thick: float) -> void:
	var ln := Line2D.new()
	ln.name = nm
	ln.width = thick
	ln.default_color = col
	ln.z_index = 0
	ln.points = _arc_front(cx, cy, rx, ry, 16)
	host.add_child(ln)

static func _leg(host: Node2D, nm: String, a: Vector2, b: Vector2, thick: float, col: Color, z: int) -> void:
	var leg := Line2D.new()
	leg.name = nm
	leg.width = thick
	leg.default_color = col
	leg.z_index = z
	leg.add_point(a)
	leg.add_point(b)
	host.add_child(leg)

static func _ensure_pad(host: Node2D, quad: PackedVector2Array) -> void:
	var pad := host.get_node_or_null("Footprint") as Polygon2D
	if pad == null:
		# Replace any old ColorRect pad from earlier versions.
		var old = host.get_node_or_null("Footprint")
		if old:
			old.free()
		pad = Polygon2D.new()
		pad.name = "Footprint"
		pad.z_index = -2
		host.add_child(pad)
	pad.polygon = quad
	pad.color = Color(0.10, 0.10, 0.12, 0.28)
