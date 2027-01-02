# tank_floor.gd — how tanks share the brewery floor (user 12-28: rows of tanks you
# can line up, stand back to back and walk between).
#
#   DRAW ORDER  whatever stands further SOUTH covers what's behind it. A small tank in
#               front of a big one used to vanish behind it (whoever was bought last won).
#   WALK CORE   tanks are tall, so they look like they fill far more floor than they
#               stand on. The player bumps into a slim core sized to her FEET, not her
#               whole body, so any gap of WALK_GAP_PX or more is an aisle. The forklift
#               and everyone else still go round the full footprint ("Col").
#   REACH       E and clicks are measured at the tank's feet, and the front-most tank
#               under the mouse is the one that gets the click.
#
# Static helpers; FermentorTank / BrightTank call tick() every frame.
class_name TankFloor

## Smallest gap between two tanks the player fits through (px; 50 px = 3 ft).
const WALK_GAP_PX: float = 20.0
const PX_PER_FT: float = 50.0 / 3.0

## The player's collider is 28×56 around her middle; only the last FOOT_H of it is
## what touches the floor.
const PLAYER_HALF_H: float = 28.0
const FOOT_H: float = 18.0
const SIDE_INSET: float = 5.0          # shoulders may brush a round tank's sides
const CORE_MIN_H: float = 6.0

## How far past the footprint you can stand and still press E.
const REACH_PX: float = 24.0

const HANGS: float = 100000.0
const CORE_NAME := "WalkCore"
const STANDING_GROUPS := ["fermentor_tanks", "bright_tanks", "filters", "co2_tanks",
	"packaging_lines", "swing_panels", "movable_fixtures", "brewhouse_site", "beer_kegs", "yeast_kegs"]
const ORDER_EVERY_SEC: float = 0.25

# ─── Every frame ─────────────────────────────────────────────────────────────

static var _order: Dictionary = {}     # parent instance id → {t, dirty}

static func tick(tank: Node2D, player: Node2D, delta: float) -> void:
	TankView.tick(tank.get_tree(), delta)
	if RoofTank.is_hung(tank):
		RoofTank.tick(tank, player, delta)
	_tick_core(tank, player)
	_tick_shadow(tank)
	_tick_tag(tank, player, delta)
	var p := tank.get_parent()
	if p == null:
		return
	var id := p.get_instance_id()
	if not _order.has(id):
		_order[id] = {"t": 0.0, "dirty": true, "frame": -1}
		p.child_order_changed.connect(_mark_dirty.bind(id))
		p.tree_exited.connect(func(): _order.erase(id), CONNECT_ONE_SHOT)
	var st: Dictionary = _order[id]
	if int(st["frame"]) == Engine.get_process_frames():
		return                              # another tank already did this parent
	st["frame"] = Engine.get_process_frames()
	st["t"] = float(st["t"]) - delta
	if bool(st["dirty"]) or float(st["t"]) <= 0.0:
		st["dirty"] = false
		st["t"] = ORDER_EVERY_SEC
		apply_draw_order(p)

static func _mark_dirty(id: int) -> void:
	if _order.has(id):
		_order[id]["dirty"] = true

# ─── Draw order ──────────────────────────────────────────────────────────────

## The order `parent`'s children are painted in: floor markings, then everything that
## stands on the floor from back (north) to front (south), then the rest (hoses…).
static func draw_list(parent: Node) -> Array:
	var flat: Array = []
	var standing: Array = []
	var rest: Array = []
	var sites: Array = []
	for c in parent.get_children():
		if c.is_in_group("brewhouse_site") and c.has_method("pick_rect"):
			sites.append(c)
	var i := 0
	for c in parent.get_children():
		i += 1
		if not (c is CanvasItem):
			continue
		if c is Control or c.is_in_group(CellarGear.FLAT_GROUP):
			flat.append(c)                  # slot markings and their names, hoses lying about
			continue
		var edge := _front_edge(c as Node2D, sites)
		if edge.x == INF:
			rest.append(c)
		else:
			standing.append([edge.x, edge.y, i, c])
	standing.sort_custom(func(a, b):
		if a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	return flat + standing.map(func(s): return s[3]) + rest

## Only the painting order changes; the tree (and so saves and menus) stays put.
static func apply_draw_order(parent: Node) -> void:
	var n := 0
	for c in draw_list(parent):
		RenderingServer.canvas_item_set_draw_index((c as CanvasItem).get_canvas_item(), n)
		n += 1

## (front edge in world y, level in a stack), or (INF, 0) for things that don't stand.
static func _front_edge(n: Node2D, sites: Array) -> Vector2:
	if RoofTank.is_hung(n):                 # from the ceiling: over everything on the floor
		return Vector2(HANGS + n.global_position.y, 0)
	if n is FermentorTank:
		var ft := n as FermentorTank
		return Vector2(ft.stack_base().footprint_rect_global().end.y, ft.stack_level())
	if n.is_in_group("keg_pallet_stations") or n.name == "KegsStorage":
		var pad := floor_rect(n)            # a mat on the floor: its kegs stand ON it
		return Vector2(pad.position.y, 0) if pad.size != Vector2.ZERO else Vector2(INF, 0)
	if n.is_in_group("brewhouse_site"):
		return Vector2(n.pick_rect().end.y, 0) if n.has_method("pick_rect") else Vector2(INF, 0)
	if n is WortPump:                       # rides on its brewhouse
		for s in sites:
			if (s.pick_rect() as Rect2).grow(20.0).has_point(n.global_position):
				return Vector2((s.pick_rect() as Rect2).end.y, 1)
	if n is Area2D:
		return Vector2(INF, 0)
	var known := n is StaticBody2D
	for g in STANDING_GROUPS:
		known = known or n.is_in_group(g)
	if not known and n.get_node_or_null("Visual") == null:
		return Vector2(INF, 0)
	var r := floor_rect(n)
	return Vector2(r.end.y, 0) if r.size != Vector2.ZERO else Vector2(INF, 0)

## The floor a thing stands on (world), from its "Col" collider or its "Visual".
static func floor_rect(n: Node2D) -> Rect2:
	var local := Rect2()
	var col := n.get_node_or_null("Col") as CollisionShape2D
	var vis := n.get_node_or_null("Visual") as Control
	if col != null and col.shape is RectangleShape2D:
		var sz: Vector2 = (col.shape as RectangleShape2D).size
		local = Rect2(col.position - sz * 0.5, sz)
	elif vis != null:
		local = Rect2(vis.position, vis.size)
	else:
		return Rect2()
	return Transform2D(n.global_rotation, n.global_position) * local

# ─── Walking ─────────────────────────────────────────────────────────────────

## The part of a footprint that stops the player (same space as `foot`).
static func core_rect(foot: Rect2) -> Rect2:
	var w := maxf(foot.size.x - 2.0 * SIDE_INSET, 4.0)
	# Coming from the south only her feet count, so the core stops short by the rest
	# of her: it's exactly "her foot box touches the footprint".
	var h := maxf(foot.size.y - (2.0 * PLAYER_HALF_H - FOOT_H), CORE_MIN_H)
	return Rect2(foot.position.x + (foot.size.x - w) * 0.5, foot.position.y, w, h)

static func _tick_core(tank: Node2D, player: Node2D) -> void:
	var col := tank.get_node_or_null("Col") as CollisionShape2D
	if col == null or not (col.shape is RectangleShape2D) or tank.get("ceiling_mount") == true:
		return
	var body := tank.get_node_or_null(CORE_NAME) as StaticBody2D
	if body == null:
		body = StaticBody2D.new()
		body.name = CORE_NAME
		var cs := CollisionShape2D.new()
		cs.name = "Core"
		cs.shape = RectangleShape2D.new()
		body.add_child(cs)
		tank.add_child(body)
	var shape_node := body.get_node("Core") as CollisionShape2D
	var foot_size: Vector2 = (col.shape as RectangleShape2D).size
	var core := core_rect(Rect2(col.position - foot_size * 0.5, foot_size))
	var rect := shape_node.shape as RectangleShape2D
	if rect.size != core.size:
		rect.size = core.size
	if shape_node.position != core.get_center():
		shape_node.position = core.get_center()
	if shape_node.disabled != col.disabled:    # upper tanks in a stack, a tank being moved
		shape_node.disabled = col.disabled
	# She ignores the full footprint and meets the core instead.
	if player is PhysicsBody2D and int(tank.get_meta("_walks_past", 0)) != player.get_instance_id():
		(player as PhysicsBody2D).add_collision_exception_with(tank)
		tank.set_meta("_walks_past", player.get_instance_id())

# ─── Floor shadow ────────────────────────────────────────────────────────────

## The render's floor shadow as its own sprite, flat on the floor below every tank. Left
## in the tank's picture it lay across the tank next door.
static func seat_shadow(tank: Node2D, art: Sprite2D, mat: ShaderMaterial) -> void:
	var sh := tank.get_node_or_null("TankShadow") as Sprite2D
	if sh == null:
		sh = Sprite2D.new()
		sh.name = "TankShadow"
		sh.centered = false
		sh.z_as_relative = false
		sh.z_index = -1
		tank.add_child(sh)
	sh.texture = art.texture
	sh.texture_filter = art.texture_filter
	sh.offset = art.offset
	sh.scale = art.scale
	sh.position = art.position
	var sm := ShaderMaterial.new()
	sm.shader = mat.shader
	for p in ["tex_mask", "has_passes", "foot", "shape_r"]:
		sm.set_shader_parameter(p, mat.get_shader_parameter(p))
	sm.set_shader_parameter("part", 2)
	sh.material = sm
	sh.set_meta("tank_mat", mat)
	sh.visible = true
	mat.set_shader_parameter("part", 1)

## A tank up in a rack throws its shadow on the tank below, not on the floor: it stays
## in the tank's picture.
static func _tick_shadow(tank: Node2D) -> void:
	var sh := tank.get_node_or_null("TankShadow") as Sprite2D
	if sh == null:
		return
	var on_floor := not (tank is FermentorTank and (tank as FermentorTank).stack_below() != null)
	if sh.visible != on_floor:
		sh.visible = on_floor
		(sh.get_meta("tank_mat") as ShaderMaterial).set_shader_parameter("part", 1 if on_floor else 0)

# ─── Name tag ────────────────────────────────────────────────────────────────

## A tank's name shows only while you're at it (user 12-28: "only show name labels when
## you walk up"): a small tag over your head, on the one tank E would open. A rack shows
## all its names, in the order they're stacked.
const TAG_FADE_SEC: float = 0.15
const TAG_OVER_HEAD: float = 12.0
const TAG_Z: int = 50                       # over the tanks, under the room's lighting

static var _at_hand: Node2D = null
static var _at_hand_frame: int = -1

static func _tick_tag(tank: Node2D, player: Node2D, delta: float) -> void:
	var lbl := tank.get_node_or_null("Label") as Label
	if lbl == null:
		return
	if not lbl.has_meta("tag"):
		lbl.set_meta("tag", true)
		_dress_tag(lbl)
	if _at_hand_frame != Engine.get_process_frames():
		_at_hand_frame = Engine.get_process_frames()
		var vim := tank.get_node_or_null("/root/VesselInteractionManager")
		_at_hand = _base_of(vim.tank_at_hand(player)) if vim != null and player != null else null
	var here := _at_hand != null and _base_of(tank) == _at_hand
	lbl.modulate.a = move_toward(lbl.modulate.a, 1.0 if here else 0.0, delta / TAG_FADE_SEC)
	lbl.visible = lbl.modulate.a > 0.0
	if not here:
		return
	lbl.reset_size()
	var level := (tank as FermentorTank).stack_level() if tank is FermentorTank else 0
	lbl.global_position = Vector2(tank.global_position.x - lbl.size.x * 0.5,
			player.global_position.y - PLAYER_HALF_H - TAG_OVER_HEAD - lbl.size.y - level * (lbl.size.y + 3.0)).round()

static func _base_of(tank: Node2D) -> Node2D:
	return (tank as FermentorTank).stack_base() if tank is FermentorTank else tank

static func _dress_tag(lbl: Label) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1b3342e6")         # navy + brass (DESIGN.md)
	sb.border_color = NLStyle.GOLD
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 7.0
	sb.content_margin_right = 7.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	lbl.add_theme_stylebox_override("normal", sb)
	lbl.add_theme_color_override("font_color", NLStyle.CHALK)
	lbl.add_theme_constant_override("line_spacing", -2)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.z_index = TAG_Z
	lbl.modulate.a = 0.0

# ─── Reach (E) and clicks ────────────────────────────────────────────────────

## Size a tank's "press E here" area to the floor round its feet. It used to be a fixed
## box round the middle of the body, which on a tall tank is way up off the floor.
static func fit_reach(tank: Node2D, area: Area2D) -> void:
	if area == null:
		return
	var col := tank.get_node_or_null("Col") as CollisionShape2D
	if col == null or not (col.shape is RectangleShape2D):
		return
	for c in area.get_children():
		if c is CollisionShape2D and (c as CollisionShape2D).shape is RectangleShape2D:
			var cs := c as CollisionShape2D
			(cs.shape as RectangleShape2D).size = (col.shape as RectangleShape2D).size + Vector2.ONE * REACH_PX * 2.0
			cs.position = col.position

## The footprint as seen from the player's middle: E measures from there, her feet are lower.
static func reach_rect(tank: Node2D) -> Rect2:
	var r := floor_rect(tank)
	r.position.y -= PLAYER_HALF_H - FOOT_H * 0.5
	return r

static func _tanks(tree: SceneTree) -> Array:
	var out: Array = []
	for g in ["fermentor_tanks", "bright_tanks"]:
		for t in tree.get_nodes_in_group(g):
			if t is Node2D and (t as Node2D).is_visible_in_tree():
				out.append(t)
	return out

## The tank you SEE at a world point: of all the tank bodies there, the front-most.
static func front_most_at(tree: SceneTree, at: Vector2) -> Node2D:
	var best: Node2D = null
	var best_edge := Vector2(-INF, 0)
	for t in _tanks(tree):
		var vis := t.get_node_or_null("Visual") as Control
		if vis == null or not Rect2(t.global_position + vis.position, vis.size).has_point(at):
			continue
		var edge := _front_edge(t, [])
		if best == null or edge.x > best_edge.x or (edge.x == best_edge.x and edge.y > best_edge.y):
			best = t
			best_edge = edge
	return best

## The tank whose feet are nearest to a click on the floor.
static func nearest_on_floor(tree: SceneTree, at: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d := INF
	for t in _tanks(tree):
		var r := floor_rect(t)
		var d := at.distance_to(at.clamp(r.position, r.end))
		if d < best_d:
			best_d = d
			best = t
	return best

## Which of `tanks` the player is looking at: the first footprint along her nose.
static func faced(player_pos: Vector2, facing: Vector2, tanks: Array) -> Node2D:
	if facing.length() < 0.1:
		return null
	var feet := player_pos + Vector2(0, PLAYER_HALF_H - FOOT_H * 0.5)
	var dir := facing.normalized()
	var s := 0.0
	while s <= 64.0:
		for t in tanks:
			if floor_rect(t).grow(3.0).has_point(feet + dir * s):
				return t
		s += 4.0
	return null
