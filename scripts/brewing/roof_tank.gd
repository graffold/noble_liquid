# roof_tank.gd — the big tanks (TankFarm.OUTDOOR_ROOF_MIN_BBL and up) that stand on the roof.
#
# INSIDE you only see the bottom: a fermentor's cone or a bright tank's dish comes down through
# the ceiling, with its valves. The floor under it is free, so smaller tanks, a canning line or
# a walkway fit there (VesselMoveManager skips hanging tanks). It goes see-through when you walk
# behind it or while you're placing something.
# OUTSIDE the rest of it stands on the brewery's roof, over the same square (RoofTank.on_roof).
#
# The tank's own position is the ring in the ceiling; "Col" is the spot on the floor right below
# it, which is where E works and what has to be under a reinforced roof.
# Art: tools/blender/build_outdoor_tanks.py (assets/tanks/outdoor).
class_name RoofTank

const ART := "res://assets/tanks/outdoor/"
const DIA_PX := 186.0                # the art's tank is 3.4 m across, at half size
const OUTLET := { "fv": 147.0, "bbt": 88.0 }       # below the ring, at that size
const CIP_PORT := Vector2(-84, 118)  # end of the CIP pipe down the left side
const HEADROOM := 62.0               # from the outlet down to the floor spot
const SEE := 0.30                    # how solid it stays when it's in your way

static func kind_of(tank: Node) -> String:
	# (not `is BrightTank`: naming that class here would load it before the autoloads it needs)
	return "bbt" if str(tank.get_script().resource_path).ends_with("bright_tank.gd") else "fv"

static func scale_of(footprint_tiles: float) -> float:
	return VesselSilhouette.footprint_size_px(footprint_tiles) / DIA_PX

## Which picture of the top: bigger tanks are wider, so they need less height.
static func height_of(bbl: float) -> String:
	return "low" if bbl >= 1000.0 else "mid"

## Dress `tank` as the bottom of a roof tank. Returns its _feet_local_y.
static func hang(tank: Node2D) -> float:
	var kind := kind_of(tank)
	var k := scale_of(float(tank.get("footprint_tiles")))
	var wide := DIA_PX * k
	var outlet: float = OUTLET[kind] * k
	var feet: float = OUTLET["fv"] * k + HEADROOM          # both kinds stand over the same spot
	var shadow := _sprite(tank, "HangShadow", "hang_shadow", k)
	shadow.position.y = feet
	shadow.z_as_relative = false
	shadow.z_index = -1
	_sprite(tank, "HangArt", "hang_" + kind, k)
	var vis := tank.get_node_or_null("Visual") as ColorRect
	if vis:                              # clicks and the fill bar; not seen itself
		vis.position = Vector2(-wide * 0.5, 0)
		vis.size = Vector2(wide, outlet)
		vis.color = Color(0, 0, 0, 0)
	var col := tank.get_node_or_null("Col") as CollisionShape2D
	if col:
		var spot := RectangleShape2D.new()
		spot.size = Vector2(wide, wide * 0.5)
		col.shape = spot
		col.position = Vector2(0, feet)
	var valve := tank.get_node_or_null("FrontValve") as Node2D
	if valve:
		valve.set("valve_offset", Vector2(0, outlet))
		valve.position = Vector2(0, outlet)
	return feet

static func outlet_of(tank: Node) -> Vector2:
	return Vector2(0, OUTLET[kind_of(tank)] * scale_of(float(tank.get("footprint_tiles"))))

static func cip_port_of(tank: Node) -> Vector2:
	return CIP_PORT * scale_of(float(tank.get("footprint_tiles")))

static func is_hung(n: Node) -> bool:
	return n != null and n.get("ceiling_mount") == true

## Every frame: over everything that stands on the floor, and out of the way when it has to be.
static func tick(tank: Node2D, player: Node2D, delta: float) -> void:
	var art := tank.get_node_or_null("HangArt") as Sprite2D
	var vis := tank.get_node_or_null("Visual") as ColorRect
	if art == null or vis == null:
		return
	art.z_index = 1
	var in_way := false
	if player != null:
		in_way = Rect2(tank.global_position + vis.position, vis.size).grow_individual(20, 60, 20, 30).has_point(player.global_position)
	var vmm := tank.get_node_or_null("/root/VesselMoveManager")
	if vmm != null and vmm.get("_moving_vessel") != null and vmm.get("_moving_vessel") != tank:
		in_way = true
	art.modulate.a = move_toward(art.modulate.a, SEE if in_way else 1.0, delta * 4.0)

static func _sprite(tank: Node2D, name: String, file: String, k: float) -> Sprite2D:
	var s := tank.get_node_or_null(name) as Sprite2D
	if s == null:
		s = Sprite2D.new()
		s.name = name
		tank.add_child(s)
	s.texture = load(ART + file + ".png")
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.scale = Vector2.ONE * 0.5 * k
	return s

# ─── Outside ─────────────────────────────────────────────────────────────────

## The top of a roof tank, or an empty port's lid (kind ""), its foot at this node's position.
static func top(kind: String, height: String, k: float = 1.0) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = load(ART + ("cap.png" if kind == "" else "roof_%s_%s.png" % [kind, height]))
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.scale = Vector2.ONE * 0.5 * k
	return s

## The roof tanks in the brewery right now, from its last snapshot: [{ kind, square, bbl, k }].
static func on_roof(ctx: Node) -> Array:
	var out: Array = []
	var ss = ctx.get_node_or_null("/root/SaveSystem")
	var grid = ctx.get_node_or_null("/root/SiteGrid")
	if ss == null or grid == null:
		return out
	for d in ss.get_pending_roof_tanks():
		var k := scale_of(float(d["footprint_tiles"]))
		var spot := Vector2(float(d["position_x"]), float(d["position_y"]) + OUTLET["fv"] * k + HEADROOM)
		var sq = grid.square_at_interior("brewery", spot)
		if sq != null:
			out.append({ "kind": d["kind"], "square": sq, "bbl": float(d["capacity_bbl"]), "k": k })
	return out
