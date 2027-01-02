# main_scene.gd — Attached to the root node of main.tscn.
# Tells GameManager to start the game and restores scene-level save data
# (tanks, vessels) once all nodes are ready. Also drives Plan A taproom mode:
# the taproom is a MODE of this scene, signalled by GameManager — no scene swap.
extends Node2D

@onready var _taproom_tint: ColorRect = get_node_or_null("World/TaproomTint")
@onready var _brewery_tint: ColorRect = get_node_or_null("World/BreweryTint")
## Warm "lights on" glow over the ACTIVE side (built in code, additive blend).
var _taproom_glow: ColorRect = null
var _brewery_glow: ColorRect = null
## The mode lighting splits the building at x=1150, which runs through the cold
## room — so the dim/glow overlays are rebuilt as pieces that SKIP the cold box,
## and the cold box gets its own always-on light (it's a walk-in cooler; the
## lights stay on in both modes). Rebuilt when the cold box is extended.
const COLD_LIGHT_COLOR := Color(0.85, 0.95, 1.0, 0.14)
var _dim_pieces := {"taproom": [], "brewery": []}    # mode -> Array[ColorRect]
var _glow_pieces := {"taproom": [], "brewery": []}
var _cold_light: ColorRect = null
var _glow_mat: CanvasItemMaterial = null
var _taproom_open_now: bool = false

## Crafting benches are brewery equipment (see crafting_station_ui.gd's
## block_brewing_if_taproom gate) — a small hanging lamp + warm glow over each
## one, lit while in brewery mode and dark while the taproom is open.
## (the workshops now carry their own light sources — WorkshopArt; no generic lamp bar)
const BENCH_NAMES := []
const BENCH_LAMP_LIT_COLOR := Color(1.0, 0.92, 0.55, 1.0)
const BENCH_LAMP_OFF_COLOR := Color(0.25, 0.24, 0.22, 1.0)
var _bench_lamps: Array = []
var _bench_glows: Array = []

# ── Mode camera zoom ──────────────────────────────────────────────────────────
# Zooming the camera is PURELY visual: it changes what the viewport renders, not
# player speed (PlayerMover.speed/run_speed) nor any interaction distance (those
# are world-space pixel checks). So we can pull the view in for the taproom
# without touching movement or what the player can reach.
# Tweakable in the Godot inspector (select the main.tscn root node):
@export var taproom_zoom: Vector2 = Vector2(1.35, 1.35)   # zoomed IN for serving
@export var brewery_zoom: Vector2 = Vector2(1.0, 1.0)      # normal brewery view
@export var zoom_tween_time: float = 0.6                   # seconds to ease
var _zoom_tween: Tween = null

# ── Player zoom (mouse wheel / D-pad up-down) ─────────────────────────────────
# A multiplier ON TOP of the mode zoom above, so opening/closing the taproom keeps
# the player's chosen zoom. Wheel up / D-pad up = in, wheel down / D-pad down = out.
const USER_ZOOM_MIN := 0.6
const USER_ZOOM_MAX := 2.6
const USER_ZOOM_STEP := 1.15
const USER_ZOOM_EASE := 0.12           # seconds per step (short = responsive)
var _user_zoom: float = 1.0
var _mode_zoom: Vector2 = Vector2.ONE

# ── Taproom serving system (created on open, freed on close) ──────────────────
const CUSTOMER_SCENE_PATH := "res://scenes/taproom/customer_base.tscn"
const SPAWNER_SCRIPT_PATH := "res://scripts/taproom/customer_spawner.gd"
const ORDER_MANAGER_PATH  := "res://scripts/taproom/order_manager.gd"
const TOGO_MANAGER_PATH   := "res://scripts/taproom/togo_manager.gd"

# ROOM-LOCAL coords (World/Taproom is turned as one unit — TaproomView.place_room;
# these are the old world numbers, which ARE the room frame). Bar-stool seat x positions + the customer-side seat row y.
const BAR_SEAT_X := [1392.0, 1452.0, 1512.0, 1572.0, 1632.0, 1692.0, 1752.0, 1812.0]
const BAR_SEAT_Y := 258.0   # stools tucked right up to the bar counter (y 215–245) — moved in twice (user 11-09); taps on the back wall
# Table centers; each gets 4 surrounding seats.
const TABLE_CENTERS := [
	Vector2(1490, 340), Vector2(1650, 340), Vector2(1850, 340),   # 1490: room to stand at the
	Vector2(1490, 500), Vector2(1700, 500),                       # glass shelf (north wall)
]
# Where customers enter/leave the taproom (bottom of the seating area).
const CUSTOMER_ENTRANCE := Vector2(1650, 700)
# Flippable service sign — the host stand at the customer end of the bar (taps
# took the back wall). Tune to taste.
const SERVICE_SIGN_POS := Vector2(1912, 258)

# The brewery building's interior bounds (from World/FloorMain). The camera is
# clamped to this so the view never drifts off the floor into the empty grey.
const BREWERY_BOUNDS := Rect2(20, 20, 1980, 1180)

var _taproom_systems: Node = null
var _spawner: Node = null

## The portable CIP pump cart (movable fixture "CipPump"). Built in code rather
## than main.tscn; FixtureMover.apply_layout() then restores where the player
## last wheeled it. Default spot: just right of the first fermentor.
func _spawn_cip_pump() -> void:
	var parent := get_node_or_null("World/Brewery")
	if parent == null:
		parent = get_node_or_null("World")
	if parent == null or parent.get_node_or_null("CipPump") != null:
		return
	var cs = get_node_or_null("/root/CipSupplies")
	if cs and not bool(cs.get("owns_pump")):
		return
	var cart := CipPumpCart.new()
	cart.name = "CipPump"
	var pos := Vector2(700, 400)
	var tanks := get_tree().get_nodes_in_group("fermentor_tanks")
	if not tanks.is_empty():
		var t: Node2D = tanks[0]
		var fy: float = float(t.get("_feet_local_y")) if t.get("_feet_local_y") != null else 40.0
		var v := t.get_node_or_null("Visual") as Control
		var rx: float = v.size.x * 0.5 if v else 30.0
		pos = t.global_position + Vector2(rx + 40.0, fy)
	parent.add_child(cart)
	cart.global_position = pos

## The Water Station (HLT + CLT + incoming water manifold, WaterState) — movable
## fixture "WaterStation", built in code like the CIP cart. Default: the top-left
## corner; it only moves to spots flush against a wall (WALL_ONLY_FIXTURES).
func _spawn_water_station() -> void:
	var parent := get_node_or_null("World/Brewery")
	if parent == null:
		parent = get_node_or_null("World")
	if parent == null or parent.get_node_or_null("WaterStation") != null:
		return
	var ws := WaterStation.new()
	ws.name = "WaterStation"
	parent.add_child(ws)
	ws.global_position = WaterStation.default_position()   # top-left corner, against the walls
	# a bigger brewhouse can fill the corner — slide to the nearest clear wall spot once
	# everything else exists (FixtureMover.apply_layout() then restores a moved station)
	ws.call_deferred("_settle_default")

## Plate heat exchanger beside the knockout vessel (movable fixture). Use it to
## knock out; it shows live coolant / wort flow while the KO runs.
func _spawn_heat_exchanger() -> void:
	var parent := get_node_or_null("World/Brewery")
	if parent == null:
		parent = get_node_or_null("World")
	if parent == null or parent.get_node_or_null("HeatExchanger") != null:
		return
	var hx := HeatExchanger.new()
	hx.name = "HeatExchanger"
	parent.add_child(hx)
	# Vessels may still be building — seat it next to the KO vessel once they exist
	# (FixtureMover.apply_layout() then restores a player-moved HX).
	hx.call_deferred("_settle_default")

## Bottle-release gear: the folding table and serving station are out while a
## release is booked, else put away.
func _ensure_release_gear() -> void:
	FoldingTable.ensure(self)
	ReleaseFixture.ensure_out(self, "ReleaseStation", func(): return ReleaseStation.new())

func _ready() -> void:
	# Re-enable the day/night cycle now that we're in gameplay
	DayNightCycle.enabled = true
	# Restore scene-instance data (fermentor tanks, bright tanks, vessels)
	# This must happen after all scene nodes exist but before start_game().
	# Turn World/Taproom into place FIRST (taps on the east wall, user 12-03) so every
	# taproom child, saved tap and keg reconnect below sees its final position.
	var tv0 := get_node_or_null("/root/TaproomView")
	if tv0:
		tv0.place_room(self)
	TapLayout.ensure(self)       # player-added taps first, so saved kegs can reconnect to them
	SaveSystem.load_scene_data()
	_spawn_cip_pump()
	_spawn_water_station()
	_spawn_heat_exchanger()
	_ensure_release_gear()
	CellarGear.ensure_all(self)         # hoses, kegs, ladder… the player set out
	SupplyRack.ensure(self)             # the first rack for crowns, lids and labels
	var tes_r := get_node_or_null("/root/TaproomEventsState")
	if tes_r and not tes_r.events_changed.is_connected(_ensure_release_gear):
		tes_r.events_changed.connect(_ensure_release_gear)
	TaproomBarArt.ensure(self)   # 3D bar counter + stools in the chosen style
	FestGate.ensure_indoors(self) # the way into your FEST when you hold it in the taproom (tables away)
	TaproomBackWall.ensure(self) # back wall face (open view) — posters, signs, chalkboard hang here
	CaveTaproomDecorView.ensure(self)  # cave stone bar top / mosaic / quartz + copper (in TaproomBarArt, turns with the room)
	PatioArea.ensure(self)       # OUTDOOR taproom past the patio door: container bar, picnic tables, fence (user 12-04)
	ServingStation.ensure(self)  # bar mat + brace rails where poured pints wait (no stool in front)
	GlassStorageArt.ensure(self) # 3D glass storage (per style) showing the stored glasses
	MaltStorageArt.ensure(self)  # Blender malt rack + pallets (the real stock) and the grain scale
	HopStorageArt.ensure(self)   # cold room: Blender hop shelf (shows hop stock) + hop scale, rotatable
	BrewersDeskArt.ensure(self)  # Blender desk + computer + radio in the chosen styles
	PartsSinkArt.ensure(self)    # Blender stainless parts sink
	PartsSinkArt.ensure_glass_sink(self)   # Blender 3-bowl glass sink in the taproom
	WorkshopArt.ensure(self)     # Blender glass / metal / wood workshops on their own floors, rotatable
	# Re-apply any player-moved brewery fixtures (grain scale, desk, sink, …).
	# Deferred so every fixture node exists first.
	var fm = get_node_or_null("/root/FixtureMover")
	if fm and fm.has_method("apply_layout"):
		fm.call_deferred("apply_layout")
	# Brewery Build Mode controller (grow-outward expansion + cold-box editing).
	# Lives under World so its generated geometry sits in world space.
	var world := get_node_or_null("World")
	if world and world.get_node_or_null("BreweryBuild") == null:
		var bb_script: Script = load("res://scripts/core/brewery_build.gd")
		if bb_script:
			var bb := Node2D.new()
			bb.name = "BreweryBuild"
			bb.set_script(bb_script)
			world.add_child(bb)
	GameManager.start_game()

	# Clicks go to the TOPMOST thing under the mouse first (by z), so a valve on
	# top of a hose / tank / part gets the click instead of whatever is behind it.
	get_viewport().physics_object_picking_sort = true

	# "KO-test" save slot: stage a boiled Pale Ale ready to whirlpool + knock out
	# (once per load — re-entering the brewery doesn't stage another).
	if SaveSystem.ko_test_pending:
		SaveSystem.ko_test_pending = false
		(func(): TestSetup.stage_ko_test(get_tree())).call_deferred()

	# Brand-new game: Detailed asks the player to name their brewery (and
	# optionally the farm). Fast / Medium already applied a starter identity,
	# so they skip the overlay chain and land on Day 1. Runs once — clear the
	# flag so re-entering the brewery doesn't re-ask.
	if GameManager.is_new_game:
		GameManager.is_new_game = false
		if GameManager.lines_start_broken:
			GameManager.lines_start_broken = false
			LineRepair.break_all(get_tree())
		var skip_overlays: bool = GameManager.skip_setup_overlays
		GameManager.skip_setup_overlays = false
		if skip_overlays:
			TestSetup.maybe_apply.call_deferred(get_tree(), GameManager.brewery_name)
			call_deferred("_save_started_game")
		else:
			var prompt_script: Script = load("res://scripts/ui/brewery_naming_prompt.gd")
			if prompt_script:
				var prompt := CanvasLayer.new()
				prompt.set_script(prompt_script)
				add_child(prompt)
	else:
		# Loading a save already sitting on a Fest / Cup day: show the morning prompt.
		var fest_am = get_node_or_null("/root/FestMorning")
		if fest_am and fest_am.has_method("prompt_if_needed"):
			fest_am.prompt_if_needed.call_deferred()

	# Plan A: react to taproom mode flips (lighting + later: brewing lock, customers)
	if not GameManager.taproom_mode_changed.is_connected(_on_taproom_mode_changed):
		GameManager.taproom_mode_changed.connect(_on_taproom_mode_changed)
	# Apply the correct lighting for whatever mode we loaded into.
	_setup_mode_lighting()
	_apply_mode_lighting(GameManager.is_taproom_mode())
	_apply_mode_zoom(GameManager.is_taproom_mode(), true)   # snap on load, no anim
	_apply_camera_limits()   # keep the view inside the building (no grey void)
	# Taproom open = camera turned to face the east (tap) wall. Snap on load.
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		tv.set_turned(GameManager.is_taproom_mode() and tv.player_in_taproom(true), false)

## Fast / Medium new games skip the naming chain, so persist the starter
## identity once the brewery scene (and its deferred spawners) are up.
func _save_started_game() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if SaveSystem.active_slot >= 0:
		SaveSystem.save_game()


func _on_taproom_mode_changed(is_open: bool) -> void:
	_apply_mode_lighting(is_open)
	_apply_mode_zoom(is_open)
	if is_open:
		_open_taproom_systems()
	else:
		_close_taproom_systems()

# ── Taproom serving lifecycle ────────────────────────────────────────────────

## Spins up the customer spawner (+ order/to-go managers + seats) so customers
## start walking in. The spawner's own _process gates on GameManager == TAPROOM.
func _open_taproom_systems() -> void:
	if _taproom_systems != null and is_instance_valid(_taproom_systems):
		return
	_boot_order_manager()

	_taproom_systems = Node.new()
	_taproom_systems.name = "TaproomSystems"
	add_child(_taproom_systems)

	# To-go manager — must be a SIBLING of the spawner so its "../ToGoManager"
	# lookup resolves when wiring up customer to-go purchases.
	var togo_script = load(TOGO_MANAGER_PATH)
	if togo_script:
		var togo := Node.new()
		togo.set_script(togo_script)
		togo.name = "ToGoManager"
		_taproom_systems.add_child(togo)

	# Customer spawner
	var spawner_script = load(SPAWNER_SCRIPT_PATH)
	_spawner = Node.new()
	_spawner.set_script(spawner_script)
	_spawner.name = "CustomerSpawner"
	var cs = load(CUSTOMER_SCENE_PATH)
	if cs:
		_spawner.set("customer_scene", cs)
	_taproom_systems.add_child(_spawner)

	# Register seats (positions are copied, so the markers can live under
	# _taproom_systems and get freed with it on close).
	# Customers spawn at the building door and walk to a seat.
	var door := get_node_or_null("World/DoorToOutside") as Node2D
	var entrance: Vector2 = door.global_position if door else CUSTOMER_ENTRANCE
	# Bar stools = solo walk-in seats; each table center becomes a group of 4 seats
	# a party can claim together.
	var bar_seats: Array = []
	for x in BAR_SEAT_X:
		if ServingStation.seat_open(x):   # no stool in front of the serving station
			bar_seats.append(_room_pt(Vector2(x, BAR_SEAT_Y)))
	# patio container bar stools (user 12-07) — solo seats like the indoor bar
	var ps0 := get_node_or_null("/root/PatioState")
	if ps0:
		for x in ps0.bar_seat_xs():
			bar_seats.append(_room_pt(Vector2(float(x), ps0.BAR_SEAT_Y)))
	var tables: Array = []
	for c in TABLE_CENTERS:
		var tseats: Array = []
		for off in [Vector2(-34, 0), Vector2(34, 0), Vector2(0, -34), Vector2(0, 34)]:
			tseats.append(_room_pt(c + off))
		tables.append(tseats)
	# Patio picnic tables (PatioState, room-local; 6 seats each). Their slot goes with
	# them so the spawner can skip tables the weather rules out today.
	var patio_slots: Array = []
	for t in tables:
		patio_slots.append(-1)
	var ps := get_node_or_null("/root/PatioState")
	if ps:
		for i in ps.TABLE_SLOTS.size():
			if not ps.tables[i]:
				continue
			var pseats: Array = []
			for off in ps.SEAT_OFFSETS:
				pseats.append(_room_pt(ps.TABLE_SLOTS[i] + off))
			tables.append(pseats)
			patio_slots.append(i)
	if _spawner.has_method("register_tables"):
		_spawner.register_tables(bar_seats, tables, entrance, entrance, patio_slots)
	if _spawner.has_method("on_taproom_opened"):
		_spawner.on_taproom_opened()

	# Flippable service sign on the wall by the bar: TABLE SERVICE ↔ ORDER AT BAR.
	var sign_script = load("res://scripts/taproom/taproom_service_sign.gd")
	if sign_script:
		var svc_sign := Node2D.new()
		svc_sign.set_script(sign_script)
		svc_sign.name = "ServiceSign"
		svc_sign.position = SERVICE_SIGN_POS
		_room_session().add_child(svc_sign)   # room-local: turns with the bar

	# Pints-ready HUD (bottom-centre) — shows how many poured pints are on the bar.
	var hud_script = load("res://scripts/taproom/pints_ready_hud.gd")
	if hud_script:
		var hud := CanvasLayer.new()
		hud.set_script(hud_script)
		hud.name = "PintsReadyHUD"
		_taproom_systems.add_child(hud)

	# Bar pint rail — the physical poured pints sitting on the bar pass. Mirrors
	# OrderManager's staged pints; lives in the world (Node2D), frees on close.
	var rail_script = load("res://scripts/taproom/bar_pint_rail.gd")
	if rail_script:
		var rail := Node2D.new()
		rail.set_script(rail_script)
		rail.name = "BarPintRail"
		_room_session().add_child(rail)   # draws in room-local coords on the bar top
		var prail := Node2D.new()          # the patio bar's serving mat (container taps)
		prail.set_script(rail_script)
		prail.set("patio", true)
		prail.name = "PatioPintRail"
		_room_session().add_child(prail)

	# Bottle release today → the sales side of the folding table.
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.bottle_release_today() != "":
		var rd := ReleaseDay.new()
		rd.name = "ReleaseDay"
		rd.table = FoldingTable.ensure(self)
		_taproom_systems.add_child(rd)
		rd.finished.connect(_show_release_recap)
		var tender := StaffBartender.pick(get_tree())
		GameManager.show_toast("🍾 Release day! " + ("%s has the taproom." % tender.employee_name if tender != null
				else "You haven't hired anyone, so a temp has the taproom and keeps half the money."), 6.0)

	# Order-ticket HUD (top-left) — who's waiting, what they want, how patient.
	var tickets_script = load("res://scripts/taproom/order_tickets_hud.gd")
	if tickets_script:
		var tickets := CanvasLayer.new()
		tickets.set_script(tickets_script)
		tickets.name = "OrderTicketsHUD"
		_taproom_systems.add_child(tickets)

	# Persistent comment log — delivered-beer reactions stay readable after a rush.
	var clog_script = load("res://scripts/taproom/taproom_comment_log.gd")
	if clog_script:
		var clog := CanvasLayer.new()
		clog.set_script(clog_script)
		clog.name = "TaproomCommentLog"
		_taproom_systems.add_child(clog)

	print("[MainScene] Taproom opened — %d bar + %d tables, customers incoming." % [bar_seats.size(), tables.size()])

## How the bottle release went. A moment's pause first, so "SOLD OUT!" lands, and never
## on top of another menu.
func _show_release_recap() -> void:
	await get_tree().create_timer(1.5, false).timeout
	var ms = get_node_or_null("/root/MenuStack")
	while is_inside_tree() and ms and ms.is_open():
		await get_tree().process_frame
	if is_inside_tree():
		ReleaseRecap.open(self, TaproomEventsState.last_release)

func _close_taproom_systems() -> void:
	if _spawner and is_instance_valid(_spawner) and _spawner.has_method("on_taproom_closed"):
		_spawner.on_taproom_closed()
	if _taproom_systems and is_instance_valid(_taproom_systems):
		var rd := _taproom_systems.get_node_or_null("ReleaseDay") as ReleaseDay
		if rd:
			rd.close_sales("The taproom closed.")
		_taproom_systems.queue_free()   # frees spawner + its customer children + togo + seats
	var rs := get_node_or_null("World/Taproom/TaproomSession")
	if rs:
		rs.name = "TaproomSession_closing"   # a quick reopen must not find it
		rs.queue_free()
	_taproom_systems = null
	_spawner = null
	var om = get_node_or_null("/root/OrderManager")
	if om and om.has_method("clear_session"):
		om.clear_session()

## Builds Marker2D seat nodes (bar stools + table seats) under _taproom_systems.
func _build_seat_markers() -> Array:
	var seats: Array = []
	for x in BAR_SEAT_X:
		if ServingStation.seat_open(x):
			seats.append(_make_seat(_room_pt(Vector2(x, BAR_SEAT_Y))))
	for c in TABLE_CENTERS:
		for off in [Vector2(-34, 0), Vector2(34, 0), Vector2(0, -34), Vector2(0, 34)]:
			seats.append(_make_seat(_room_pt(c + off)))
	return seats

## Room-local (old world frame) → world, through the turned World/Taproom.
func _room_pt(p: Vector2) -> Vector2:
	var r := get_node_or_null("World/Taproom") as Node2D
	return r.to_global(p) if r else p

## Session-only nodes that draw in ROOM coords (service sign, pint rail): a
## Node2D under World/Taproom, freed with the rest of the session on close.
func _room_session() -> Node2D:
	var r := get_node_or_null("World/Taproom")
	var s: Node2D = (r.get_node_or_null("TaproomSession") as Node2D) if r else null
	if s == null:
		s = Node2D.new()
		s.name = "TaproomSession"
		(r if r else self).add_child(s)
	return s

func _make_seat(pos: Vector2) -> Marker2D:
	var m := Marker2D.new()
	_taproom_systems.add_child(m)
	m.global_position = pos
	return m

## Adds OrderManager to /root (session-scoped serving manager) if not present.
func _boot_order_manager() -> void:
	if get_node_or_null("/root/OrderManager") != null:
		return
	var om_script = load(ORDER_MANAGER_PATH)
	if om_script == null:
		return
	var om := Node.new()
	om.set_script(om_script)
	om.name = "OrderManager"
	get_tree().root.add_child(om)

## Brewing mode  → brewery lit, taproom dimmed.
## Taproom mode  → taproom lit, brewery dimmed.
## One-time setup: make the dim overlays render ON TOP of all world content (they
## were drawing under the equipment, so the mode barely showed), tune them to a
## clear "off" shadow, and build a warm additive glow for the ACTIVE side so it
## reads as "lights on". Works alongside the day/night CanvasModulate.
func _setup_mode_lighting() -> void:
	var world := get_node_or_null("World")
	if world == null:
		return
	var dim_col := Color(0.04, 0.05, 0.10, 0.55)   # cool, dark "this side is closed"
	for tint in [_taproom_tint, _brewery_tint]:
		if tint:
			tint.color = dim_col
			tint.z_index = 100
			tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glow_mat := CanvasItemMaterial.new()
	glow_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow_mat = glow_mat
	# Match the tint regions: brewery = left (0–1150), taproom = right (1150–2000).
	# These whole-side glows stay as references; the visible lighting is the cut-out
	# pieces built by _rebuild_region_lighting (which skip the cold box).
	_brewery_glow = _make_glow(world, glow_mat, Rect2(0, 20, 1150, 1180))
	_taproom_glow = _make_glow(world, glow_mat, Rect2(1150, 20, 850, 1180))
	_rebuild_region_lighting()
	var sg = get_node_or_null("/root/SiteGrid")
	if sg != null and sg.has_signal("changed") and not sg.changed.is_connected(_on_site_grid_changed):
		sg.changed.connect(_on_site_grid_changed)

	# Bench lamps: the crafting benches sit on the taproom SIDE of that split
	# (against the south wall, east of the exit door) but are brewery equipment,
	# so they get their own lit-in-brewery-mode lamp rather than following the
	# regional glow above.
	_bench_lamps.clear()
	_bench_glows.clear()
	var brewery := world.get_node_or_null("Brewery")
	if brewery:
		for bname in BENCH_NAMES:
			var bench = brewery.get_node_or_null(bname)
			if bench == null or not (bench is Node2D):
				continue
			var bp: Vector2 = bench.position
			var lamp := ColorRect.new()
			lamp.color = BENCH_LAMP_LIT_COLOR
			lamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lamp.offset_left = bp.x - 20
			lamp.offset_right = bp.x + 20
			lamp.offset_top = bp.y - 108
			lamp.offset_bottom = bp.y - 98
			lamp.z_index = 101
			world.add_child(lamp)
			_bench_lamps.append(lamp)

			var glow := _make_glow(world, glow_mat, Rect2(bp.x - 90, bp.y - 150, 180, 130))
			glow.color = Color(1.0, 0.85, 0.5, 0.30)
			_bench_glows.append(glow)

## Live cold-box footprint (walls included), or an empty rect if there's none.
func _cold_box_rect() -> Rect2:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return Rect2()
	var cr: Array = sg.cold_rect
	if cr.size() != 4:
		return Rect2()
	# + wall caps (10) all round, and the south wall's 3/4 front face (ColdRoomArt.F)
	# below it, so the mode tint never shades half the cold room's walls.
	return Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3])).grow_individual(10.0, 10.0, 10.0, 30.0)

## `a` minus `hole`, as up to 4 non-overlapping rects (top/bottom bands + sides).
static func _rect_minus(a: Rect2, hole: Rect2) -> Array:
	var h := a.intersection(hole)
	if h.size.x <= 0.0 or h.size.y <= 0.0:
		return [a]
	var out: Array = []
	if h.position.y > a.position.y:
		out.append(Rect2(a.position.x, a.position.y, a.size.x, h.position.y - a.position.y))
	if h.end.y < a.end.y:
		out.append(Rect2(a.position.x, h.end.y, a.size.x, a.end.y - h.end.y))
	if h.position.x > a.position.x:
		out.append(Rect2(a.position.x, h.position.y, h.position.x - a.position.x, h.size.y))
	if h.end.x < a.end.x:
		out.append(Rect2(h.end.x, h.position.y, a.end.x - h.end.x, h.size.y))
	return out

func _rect_of(c: Control) -> Rect2:
	return Rect2(c.offset_left, c.offset_top, c.offset_right - c.offset_left, c.offset_bottom - c.offset_top)

## (Re)build the dim + glow overlays as pieces that skip the cold box, plus the
## cold box's own always-on light.
func _rebuild_region_lighting() -> void:
	var world := get_node_or_null("World")
	if world == null:
		return
	for key in ["taproom", "brewery"]:
		for p in _dim_pieces[key] + _glow_pieces[key]:
			if is_instance_valid(p):
				p.queue_free()
		_dim_pieces[key] = []
		_glow_pieces[key] = []
	var hole := _cold_box_rect()
	var srcs := {"taproom": [_taproom_tint, _taproom_glow], "brewery": [_brewery_tint, _brewery_glow]}
	for key in srcs:
		var tint: ColorRect = srcs[key][0]
		var glow: ColorRect = srcs[key][1]
		if tint:
			for r in _rect_minus(_rect_of(tint), hole):
				var piece := ColorRect.new()
				piece.color = tint.color
				piece.z_index = tint.z_index
				piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
				piece.position = r.position
				piece.size = r.size
				world.add_child(piece)
				_dim_pieces[key].append(piece)
		if glow:
			for r in _rect_minus(_rect_of(glow), hole):
				var gp := _make_glow(world, _glow_mat, r)
				gp.color = glow.color
				_glow_pieces[key].append(gp)
	if is_instance_valid(_cold_light):
		_cold_light.queue_free()
	_cold_light = null
	if hole.size.x > 0.0:
		_cold_light = _make_glow(world, _glow_mat, hole.grow_individual(-10.0, -10.0, -10.0, -30.0))
		_cold_light.color = COLD_LIGHT_COLOR
		_cold_light.visible = true
	_apply_mode_lighting(_taproom_open_now)

func _on_site_grid_changed() -> void:
	_rebuild_region_lighting()

func _make_glow(parent: Node, mat: CanvasItemMaterial, r: Rect2) -> ColorRect:
	var glow := ColorRect.new()
	glow.color = Color(0.95, 0.78, 0.45, 0.16)   # warm, subtle "lights on"
	glow.material = mat
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.offset_left = r.position.x
	glow.offset_top = r.position.y
	glow.offset_right = r.position.x + r.size.x
	glow.offset_bottom = r.position.y + r.size.y
	glow.z_index = 99
	glow.visible = false
	parent.add_child(glow)
	return glow

## Dim the INACTIVE side; warm-glow the ACTIVE side. Brewing = brewery lit /
## taproom dark; serving = taproom lit / brewery dark.
func _apply_mode_lighting(taproom_open: bool) -> void:
	_taproom_open_now = taproom_open
	# The whole-side overlays are replaced by cut-out pieces (see below).
	for n in [_taproom_tint, _brewery_tint, _taproom_glow, _brewery_glow]:
		if n:
			n.visible = false
	for p in _dim_pieces["taproom"]:
		if is_instance_valid(p): p.visible = not taproom_open   # dim taproom while brewing
	# Bottle release: the line and the sales table are out in the brewery — lights stay on.
	var tes = get_node_or_null("/root/TaproomEventsState")
	var release: bool = tes != null and tes.bottle_release_today() != ""
	for p in _dim_pieces["brewery"]:
		if is_instance_valid(p): p.visible = taproom_open and not release   # dim brewery while serving
	for p in _glow_pieces["taproom"]:
		if is_instance_valid(p): p.visible = false              # (open-hours light = TaproomLights pools)
	var tl := TaproomLights.ensure(self)   # dim evening base + warm pools at tables / bar / taps
	if tl:
		tl.set_open(taproom_open)
	for p in _glow_pieces["brewery"]:
		if is_instance_valid(p): p.visible = not taproom_open or release   # light brewery while brewing
	if is_instance_valid(_cold_light):
		_cold_light.visible = true                              # cooler lights: always on
	# Bench lamps: lit in brewery mode, dark while the taproom is open (the
	# benches themselves are locked out then too — see block_brewing_if_taproom).
	var bench_lit := not taproom_open
	for lamp in _bench_lamps:
		if is_instance_valid(lamp):
			lamp.color = BENCH_LAMP_LIT_COLOR if bench_lit else BENCH_LAMP_OFF_COLOR
	for glow in _bench_glows:
		if is_instance_valid(glow):
			glow.visible = bench_lit

## Pull the camera IN for the taproom, back OUT for the brewery. Visual only —
## the player camera lives on PlayerMover (zoom doesn't affect speed/reach).
## `instant` snaps without a tween (used on initial load so it doesn't animate
## from a stale value). The camera may not be wired on the very first frame, so
## retry once next frame before giving up.
func _apply_mode_zoom(taproom_open: bool, instant: bool = false) -> void:
	var cam: Camera2D = PlayerMover.camera
	if cam == null:
		await get_tree().process_frame
		cam = PlayerMover.camera
		if cam == null:
			return
	_mode_zoom = taproom_zoom if taproom_open else brewery_zoom
	_tween_zoom(cam, 0.0 if instant else zoom_tween_time)

## Ease the camera to mode zoom × the player's zoom (0 s = snap).
func _tween_zoom(cam: Camera2D, secs: float) -> void:
	var target: Vector2 = _mode_zoom * _user_zoom
	if _zoom_tween and _zoom_tween.is_valid():
		_zoom_tween.kill()
	if secs <= 0.0:
		cam.zoom = target
		return
	_zoom_tween = create_tween()
	_zoom_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_zoom_tween.tween_property(cam, "zoom", target, secs)

## In-world knockout: zoom IN on the work (kettle → FV) so valves / hoses are
## big enough to read and click. The KO itself steers cam.offset to keep the
## path framed beside its panels. Off = the player's own zoom + view back.
var _ko_saved_zoom: float = -1.0
var _ko_off_tween: Tween = null

func set_ko_view(on: bool, zoom: float = 1.9) -> void:
	var cam: Camera2D = PlayerMover.camera
	if cam == null:
		return
	if on:
		if _ko_saved_zoom < 0.0:
			_ko_saved_zoom = _user_zoom
		var uz: float = clampf(zoom / maxf(_mode_zoom.x, 0.1), USER_ZOOM_MIN, USER_ZOOM_MAX)
		if absf(uz - _user_zoom) < 0.02:
			return
		_user_zoom = uz
		_tween_zoom(cam, zoom_tween_time)
		return
	if _ko_saved_zoom >= 0.0:
		_user_zoom = _ko_saved_zoom
		_ko_saved_zoom = -1.0
	_tween_zoom(cam, zoom_tween_time)
	if _ko_off_tween and _ko_off_tween.is_valid():
		_ko_off_tween.kill()
	_ko_off_tween = create_tween()
	_ko_off_tween.tween_property(cam, "offset", Vector2.ZERO, zoom_tween_time)

## Mouse wheel / D-pad up-down zoom. Unhandled only, and skipped while a menu has
## focus or the game is paused, so scroll lists and D-pad menu navigation (ui_up/
## ui_down) keep working.
func _unhandled_input(event: InputEvent) -> void:
	var dir := 0
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			dir = 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dir = -1
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_DPAD_UP:
			dir = 1
		elif event.button_index == JOY_BUTTON_DPAD_DOWN:
			dir = -1
	if dir == 0:
		return
	if get_tree().paused or get_viewport().gui_get_focus_owner() != null:
		return
	var cam: Camera2D = PlayerMover.camera
	if cam == null:
		return
	_user_zoom = clampf(_user_zoom * pow(USER_ZOOM_STEP, dir), USER_ZOOM_MIN, USER_ZOOM_MAX)
	_tween_zoom(cam, USER_ZOOM_EASE)
	get_viewport().set_input_as_handled()

## Clamp the player camera to the building floor so the view never scrolls off
## into the empty grey around it (and so more of the taproom fits on screen). The
## camera lives on PlayerMover and is wired a frame late, so retry once if needed.
func _apply_camera_limits() -> void:
	var cam: Camera2D = PlayerMover.camera
	if cam == null:
		await get_tree().process_frame
		cam = PlayerMover.camera
		if cam == null:
			return
	var b: Rect2 = _brewery_view_bounds()
	cam.limit_left   = int(b.position.x)
	cam.limit_top    = int(b.position.y)
	cam.limit_right  = int(b.end.x)
	cam.limit_bottom = int(b.end.y)
	cam.limit_smoothed = true
	refresh_camera_top()

## Headroom under the Brew Day bar(s) (user 12-08): while a brew-day bar covers
## the top of the screen, let the camera scroll that much higher so the top of
## the room (taps, the FV row) can come out from under it. Skipped while the
## taproom's turned view has the limits opened.
## How far (world px) upright art on the top wall pokes above the room edge.
const TOP_WALL_ART_HEADROOM: float = 40.0

func refresh_camera_top(exclude: Node = null) -> void:
	# The strip above the room is painted as wall, not left as grey void.
	var cap := TopWallCap.ensure(self)
	if cap:
		cap.set_bases(_top_cap_bases())
	var cam: Camera2D = PlayerMover.camera
	if cam == null or cam.limit_left <= -1000000:
		return
	var cover: float = BrewDayHud.top_cover_px(get_tree(), exclude)
	var b: Rect2 = _brewery_view_bounds()
	var lift: float = cover / maxf(cam.zoom.y, 0.01)
	if cover > 0.0:
		# Art against the top wall (glass sink, glass shelves) stands UP past the
		# room edge, so give it room too (user 12-08: sink + glasses still clipped).
		lift += TOP_WALL_ART_HEADROOM
	cam.limit_top = int(b.position.y - lift)

## What the top wall cap (TopWallCap) sits on: the building — core room and
## expansion squares, each with its outer wall — and the patio lawn (grass carries on).
func _top_cap_bases() -> Array:
	var wt: float = 8.0   # BuildingInterior.WALL_T
	var out: Array = [[BREWERY_BOUNDS.grow(wt), "wall"]]
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("claimed_squares"):
		for cell in sg.claimed_squares("brewery"):
			out.append([(sg.interior_cell_rect("brewery", cell) as Rect2).grow(wt), "wall"])
	var ps = get_node_or_null("/root/PatioState")
	var room := get_node_or_null("World/Taproom") as Node2D
	if ps and room:
		var lawn: Rect2 = ps.LAWN
		var a: Vector2 = room.to_global(lawn.position)
		var c: Vector2 = room.to_global(lawn.end)
		out.append([Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs()), "lawn"])
	# Anything else the camera can see (the outdoor strip between the east wall
	# and the lawn — the taproom wall top) carries on up to the view's top edge.
	out.append([_brewery_view_bounds(), "fill"])
	return out

## Camera bounds = the base room plus any per-square expansion, so the view can
## follow the player into newly-built rooms instead of stopping at the old wall.
func _brewery_view_bounds() -> Rect2:
	var b: Rect2 = BREWERY_BOUNDS
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("claimed_squares"):
		for cell in sg.claimed_squares("brewery"):
			var r: Rect2 = sg.interior_cell_rect("brewery", cell)
			b = b.merge(r)
	# the patio outside the east (tap) wall — PatioState.LAWN, room-local → world
	var ps = get_node_or_null("/root/PatioState")
	var room := get_node_or_null("World/Taproom") as Node2D
	if ps and room:
		var lawn: Rect2 = ps.LAWN
		var a: Vector2 = room.to_global(lawn.position)
		var c: Vector2 = room.to_global(lawn.end)
		b = b.merge(Rect2(Vector2(minf(a.x, c.x), minf(a.y, c.y)), (c - a).abs()))
	return b
