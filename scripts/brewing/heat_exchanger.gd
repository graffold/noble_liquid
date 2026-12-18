# heat_exchanger.gd — the brewery's plate heat exchanger (movable fixture "HeatExchanger").
#
# A compact fixture beside the knockout vessel (whirlpool, else boil kettle).
# Walk up + E (or click it) → Use / Move / Close (FixtureMover). Use = start the
# in-world knockout when the brew is at the KNOCKOUT step. While knocking out,
# E / click opens the big HX CLOSE-UP (pump, water wheel, glycol ball valve,
# temperature ribbon) — the fixture itself stays small and simple.
#
# Port layout (matches real brewery HX; see in-world-knockout design):
#   wort IN   top-left            wort OUT   bottom-right (thermometer)
#   Stage 1 cold water: IN top-right (red handwheel)  → OUT bottom-left → HLT
#   Stage 2 glycol:     IN top-right (yellow ball valve) → OUT bottom-left → return
#   Water and glycol run on separate lines and never mix.
#
# While a knockout runs it reads the live KnockoutSim: coolant lines flow when
# their valve is open, a temperature ribbon slides down the wort side to the
# outlet thermometer, and the dial reads the outlet temp. Spawned in code by
# main_scene._spawn_heat_exchanger().
class_name HeatExchanger
extends Node2D

## Floor footprint (centred on the node) and full art bounds (local, unscaled).
const SIZE := Vector2(84.0, 40.0)
const ART_RECT := Rect2(-46.0, -100.0, 92.0, 106.0)
## In-world size: a compact fixture next to the kettle (the close-up is the big view).
const BASE_SCALE := 0.5

# Geometry of the plate pack (local, unscaled)
const HX := Rect2(-22.0, -84.0, 44.0, 74.0)
const MID_Y := -47.0
const Y_WORT_IN := -78.0
const Y_WATER_IN := -72.0
const Y_WATER_OUT := -52.0
const Y_GLY_IN := -41.0
const Y_GLY_OUT := -15.0
const Y_WORT_OUT := -21.0

const STEEL := Color(0.80, 0.81, 0.84)
const STEEL_D := Color(0.50, 0.53, 0.57)
const FRAME := Color(0.33, 0.33, 0.35)
const BEER := Color(0.77, 0.48, 0.17)
const WATER := Color(0.22, 0.54, 0.87)
const WATER_WARM := Color(0.85, 0.35, 0.19)
const GLYCOL := Color(0.11, 0.62, 0.46)
const GLYCOL_WARM := Color(0.36, 0.79, 0.65)
const RIBBON_CELLS := 16

var _t: float = 0.0


static func size_scale() -> float:
	var bl = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/BrewhouseLoadout")
	var bbl: float = float(bl.size_bbl) if bl else 5.0
	return clampf(sqrt(bbl / 5.0), 1.0, 2.0)


func reserved_rect() -> Rect2:
	var k := scale.x
	return Rect2(ART_RECT.position * k, ART_RECT.size * k)


func _ready() -> void:
	add_to_group("heat_exchanger")
	add_to_group("movable_fixtures")
	z_index = 1
	# Keep animating while the KO panel pauses the tree ([V] "View pipes").
	process_mode = Node.PROCESS_MODE_ALWAYS
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.color = Color(0, 0, 0, 0)
	vis.position = ART_RECT.position
	vis.size = ART_RECT.size
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vis)
	_apply_size()
	var bl = get_node_or_null("/root/BrewhouseLoadout")
	if bl and bl.has_signal("changed"):
		bl.changed.connect(_apply_size)

	var body := StaticBody2D.new()
	body.name = "Col"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(56.0, 18.0)
	cs.shape = rs
	cs.position = Vector2(0, -8)
	body.add_child(cs)
	add_child(body)

	var area := Area2D.new()
	area.name = "Interact"
	area.set_script(load("res://scripts/brewing/water_station_interact.gd"))
	var acs := CollisionShape2D.new()
	var ars := RectangleShape2D.new()
	ars.size = Vector2(220, 200)    # local (node is scaled down) → ~110×100 px walk-up zone
	acs.position = Vector2(0, -30)
	acs.shape = ars
	area.add_child(acs)
	add_child(area)
	area.body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(area, self, "Heat Exchanger"))
	area.body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(area))

	# Click the HX itself → close-up (during KO) or the Use / Move menu.
	var click := Area2D.new()
	click.name = "Click"
	click.input_pickable = true
	var ccs := CollisionShape2D.new()
	var crs := RectangleShape2D.new()
	crs.size = ART_RECT.size
	ccs.shape = crs
	ccs.position = ART_RECT.get_center()
	click.add_child(ccs)
	add_child(click)
	click.input_event.connect(func(_vp: Node, ev: InputEvent, _i: int):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			interact_from_manager()
			get_viewport().set_input_as_handled())


func _apply_size() -> void:
	var k := size_scale() * BASE_SCALE
	scale = Vector2(k, k)
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


# ── Placement ────────────────────────────────────────────────────────────────

## The vessel knockout runs from: the one with the output valve (whirlpool if the
## rig has one, else the boil kettle). Prefers one whose brew is at KNOCKOUT.
static func find_ko_vessel(tree: SceneTree) -> Node2D:
	var best: Node2D = null
	for v in tree.get_nodes_in_group("vessels"):
		if not (v is Node2D) or not bool(v.get("has_output_valve")):
			continue
		if best == null:
			best = v
		var vi = v.get_node_or_null("VesselInteraction")
		var bm = vi._get_brewhouse_manager() if vi and vi.has_method("_get_brewhouse_manager") else null
		if bm != null and bm.is_brewing and bm.current_step == BrewhouseManager.BrewStep.KNOCKOUT:
			return v
	return best


## Default spot: just right of the knockout vessel, on the floor line.
func default_position() -> Vector2:
	var v := find_ko_vessel(get_tree())
	if v == null:
		return Vector2(320, 320)
	var half_w: float = 50.0
	var col = v.get_node_or_null("Col")
	if col and col.shape is RectangleShape2D:
		half_w = (col.shape as RectangleShape2D).size.x * 0.5 * absf(v.global_scale.x)
	# Leave room for the kettle's KO level gauge between the vessel and the HX.
	return v.global_position + Vector2(half_w + 60.0, 30.0)


func _settle_default() -> void:
	global_position = default_position()


# ── Use ──────────────────────────────────────────────────────────────────────

func interact_from_manager() -> void:
	# Knocking out in the brewery → straight to the HX close-up (dials + ribbon).
	var ko = get_tree().root.get_node_or_null("KnockoutMinigame")
	if ko != null and not ko.is_queued_for_deletion() and ko.has_method("toggle_closeup"):
		ko.toggle_closeup()
		return
	var fm = get_node_or_null("/root/FixtureMover")
	if fm and fm.has_method("open_menu"):
		fm.open_menu(self, "Heat Exchanger", Callable(self, "use"))
	else:
		use()


## Start knockout through this HX (if a brew is ready for it).
func use() -> void:
	var v := find_ko_vessel(get_tree())
	var vi = v.get_node_or_null("VesselInteraction") if v else null
	var bm = vi._get_brewhouse_manager() if vi and vi.has_method("_get_brewhouse_manager") else null
	var msg: String = ""
	if bm == null or not bm.is_brewing or bm.current_step != BrewhouseManager.BrewStep.KNOCKOUT:
		msg = "Nothing to knock out yet — finish the boil and whirlpool first."
	else:
		var prereq: String = bm.check_prereq(BrewhouseManager.BrewStep.KNOCKOUT)
		if prereq != "":
			msg = prereq
	if msg != "":
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast(msg, 3.0)
		return
	vi._launch_knockout_minigame(bm, v)


# ── Live state ───────────────────────────────────────────────────────────────

func _live_sim() -> KnockoutSim:
	var ko = get_tree().root.get_node_or_null("KnockoutMinigame")
	if ko == null or ko.is_queued_for_deletion():
		return null
	var s = ko.get("_sim")
	return s as KnockoutSim


func _target_temp() -> float:
	var ko = get_tree().root.get_node_or_null("KnockoutMinigame")
	return float(ko.get("_target_temp_f")) if ko else 68.0


# ── Art ──────────────────────────────────────────────────────────────────────

## Simple in-world art: plate pack + six colour-coded port stubs. Detail (labels,
## dials, ribbon) lives in the HX close-up panel (click it / E while knocking out).
func _draw() -> void:
	var sim := _live_sim()
	var target: float = _target_temp()
	var moving: bool = sim != null and sim.pump > 0.0
	var water_on: bool = sim != null and sim.water_gpm() > 0.0
	var gly_on: bool = sim != null and sim.glycol_gpm() > 0.0

	draw_rect(Rect2(-30, -6, 60, 7), Color(0.25, 0.26, 0.28))                  # skid
	# Coolant: in top-right, out bottom-left, each stage on its own line
	_pipe(Vector2(42, Y_WATER_IN), Vector2(HX.end.x, Y_WATER_IN), WATER, water_on)
	_pipe(Vector2(HX.position.x, Y_WATER_OUT), Vector2(-42, Y_WATER_OUT),
		WATER_WARM if (water_on and moving) else WATER, water_on)
	_pipe(Vector2(42, Y_GLY_IN), Vector2(HX.end.x, Y_GLY_IN), GLYCOL, gly_on)
	_pipe(Vector2(HX.position.x, Y_GLY_OUT), Vector2(-42, Y_GLY_OUT),
		GLYCOL_WARM if (gly_on and moving) else GLYCOL, gly_on)
	# Wort: in top-left, out bottom-right (coloured by outlet temp while running)
	_pipe(Vector2(-42, Y_WORT_IN), Vector2(HX.position.x, Y_WORT_IN), BEER, moving)
	var out_col: Color = KnockoutSim.temp_color(sim.outlet_temp_f, target) if moving else BEER
	# Wort out stays beer-coloured; the temp lamp (orange/yellow/green/blue,
	# never red) shows the temperature.
	_pipe(Vector2(HX.end.x, Y_WORT_OUT), Vector2(42, Y_WORT_OUT), BEER, moving)
	# Plate pack
	draw_rect(Rect2(HX.position.x - 5, HX.position.y - 4, 5, HX.size.y + 8), FRAME)
	draw_rect(Rect2(HX.end.x, HX.position.y - 4, 5, HX.size.y + 8), FRAME)
	draw_rect(HX, STEEL)
	var px: float = HX.position.x + 5.0
	while px < HX.end.x:
		draw_line(Vector2(px, HX.position.y), Vector2(px, HX.end.y), STEEL_D, 1.0)
		px += 5.0
	draw_rect(Rect2(HX.position.x, MID_Y - 1.5, HX.size.x, 3.0), FRAME)
	# Outlet temp lamp: green on target, amber warm, red hot, blue cold
	var lamp := Vector2(HX.get_center().x, HX.position.y - 9)
	draw_circle(lamp, 5.0, Color(0.12, 0.11, 0.10))
	draw_circle(lamp, 3.5, out_col if moving else Color(0.4, 0.4, 0.38))
	# "Click me" hint while a knockout is running
	if sim != null:
		var a: float = 0.35 + 0.35 * (0.5 + 0.5 * sin(_t * 4.0))
		draw_rect(Rect2(HX.position.x - 8, HX.position.y - 16, HX.size.x + 16, HX.size.y + 24),
			Color(0.94, 0.62, 0.15, a), false, 2.0)


func _pipe(a: Vector2, b: Vector2, col: Color, flowing: bool) -> void:
	draw_line(a, b, Color(0.55, 0.57, 0.60, 0.55), 5.0)     # see-through wall
	if not flowing:
		draw_line(a, b, Color(col.r, col.g, col.b, 0.35), 2.0)
		return
	var L: float = a.distance_to(b)
	if L < 1.0:
		return
	var u: Vector2 = (b - a) / L
	var s: float = fmod(_t * 24.0, 7.0) - 7.0
	while s < L:
		var s0: float = maxf(s, 0.0)
		var s1: float = minf(s + 4.0, L)
		if s1 > s0:
			draw_line(a + u * s0, a + u * s1, col, 2.5)
		s += 7.0


func _badge(c: Vector2, open: bool) -> void:
	draw_circle(c, 4.5, Color(0.92, 0.95, 0.87) if open else Color(0.99, 0.92, 0.92))
	draw_arc(c, 4.5, 0, TAU, 14, Color(0.23, 0.43, 0.07) if open else Color(0.64, 0.18, 0.18), 1.0)
	if open:   # ▲ points left, into the HX (coolant flows right → left)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-3, 0), c + Vector2(2, -2.5), c + Vector2(2, 2.5)]),
			Color(0.23, 0.43, 0.07))
	else:
		var xc := Color(0.64, 0.18, 0.18)
		draw_line(c + Vector2(-2.2, -2.2), c + Vector2(2.2, 2.2), xc, 1.2)
		draw_line(c + Vector2(2.2, -2.2), c + Vector2(-2.2, 2.2), xc, 1.2)


func _along(path: PackedVector2Array, f: float) -> Vector2:
	var total: float = 0.0
	for i in range(path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	var s: float = clampf(f, 0.0, 1.0) * total
	for i in range(path.size() - 1):
		var l: float = path[i].distance_to(path[i + 1])
		if s <= l or i == path.size() - 2:
			return path[i].lerp(path[i + 1], clampf(s / maxf(l, 0.001), 0.0, 1.0))
		s -= l
	return path[path.size() - 1]
