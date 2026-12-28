# barrel_pallet.gd — a steel rack pallet that holds 2 oak barrels and stacks 8
# high. A Pallet variant: the forklift picks it up, carries, and stacks it like
# any other pallet, but it draws as a barrel rack and shows the stack as a tower.
#
# Each of the 2 barrels can hold its own sour batch (53 US gal). Hose a foeder to
# the rack's valve to fill an empty barrel; sample a filled barrel for its info;
# hose the rack to the bottler to package it. Aging is calendar-derived (like the
# foeder) so it advances even while the warehouse is unloaded.
extends Pallet
class_name BarrelPallet

const RACK_W: float = 120.0
const RACK_D: float = 80.0
const LEVEL_OFFSET_Y: float = 16.0   # each stacked level steps up for a tower look
const BARREL_W: float = 44.0
const BARREL_H: float = 58.0
## px per metre the top-view barrel art is drawn at (a 53-gal ≈ BARREL_W wide on the rack)
const TOP_PX_PER_M: float = 62.0

## A barrel holds 53 US gallons. (Bourbon-barrel standard.)
const BARREL_CAPACITY_GAL: float = 53.0
const GAL_PER_BBL: float = 31.0
const BARRELS_PER_RACK: int = 2
## Barrels age longer than foeders before they're "ready" to bottle: 6 months in
## oak (SourTimeline). Best between 6 and ~20 months; past that hot, dry spots
## drift to vinegar.
const BARREL_READY_DAYS: int = SourTimeline.BARREL_READY_DAYS

## Per-barrel beer state. Array of BARRELS_PER_RACK dicts:
##   { "batch_data": Dictionary, "souring_start_day": int, "fill_gal": float }
## An empty barrel has an empty batch_data.
var barrels: Array = []

var _valve = null
var _interact_area: Area2D = null

func _ready() -> void:
	# Wider footprint (two barrels side by side) + taller stack cap.
	custom_pallet_width = RACK_W
	custom_pallet_depth = RACK_D
	max_stack = 8
	super._ready()
	# A barrel pallet comes loaded with its 2 barrels.
	if cargo_var == "":
		load_cargo("barrels", 2)
	_init_barrels()
	add_to_group("barrel_pallets")
	_spawn_valve()
	_create_interact_area()
	# Self-restore from the save cache (the sour-warehouse scene has no root script
	# to drive SaveSystem.load_scene_data()).
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("get_pending_barrel_pallet_data"):
		var d: Dictionary = ss.get_pending_barrel_pallet_data(name)
		if not d.is_empty():
			load_save_data(d)
	queue_redraw()

# ─── Barrel beer state ─────────────────────────────────────────────────────────
func _init_barrels() -> void:
	if barrels.size() == BARRELS_PER_RACK:
		return
	barrels.clear()
	for i in range(BARRELS_PER_RACK):
		barrels.append({"batch_data": {}, "souring_start_day": 0, "fill_gal": 0.0})

func barrel_has_beer(idx: int) -> bool:
	return idx >= 0 and idx < barrels.size() and not (barrels[idx].get("batch_data", {}) as Dictionary).is_empty()

func _first_empty_barrel() -> int:
	for i in range(barrels.size()):
		if (barrels[i].get("batch_data", {}) as Dictionary).is_empty():
			return i
	return -1

func filled_barrel_count() -> int:
	var n := 0
	for i in range(barrels.size()):
		if barrel_has_beer(i):
			n += 1
	return n

## True once any barrel on this rack has held sour beer. Brett, Lacto and Pedio
## live deep in the oak where no cleaning reaches: the rack is a sour rack forever
## (and, like everything in the Sour Warehouse, never leaves it).
func is_sour_oak() -> bool:
	for b in barrels:
		if bool(b.get("sour_oak", false)) or not (b.get("batch_data", {}) as Dictionary).is_empty():
			return true
	return false

## Days a given barrel has been souring, derived from the calendar.
func barrel_days_souring(idx: int) -> int:
	if not barrel_has_beer(idx):
		return 0
	var start: int = int(barrels[idx].get("souring_start_day", 0))
	if start <= 0:
		return 0
	var tm = get_node_or_null("/root/TimeManager")
	return max(0, (tm.total_day_count() if tm else 0) - start)

## Fill the first empty barrel from a hose-connected foeder (draws 53 gal).
## Returns true on success.
func fill_barrel_from(foeder) -> bool:
	if foeder == null or not foeder.has_method("drain_bbl") or not foeder.has_beer():
		return false
	var idx := _first_empty_barrel()
	if idx < 0:
		return false   # rack full
	var src: Dictionary = (foeder.batch_data as Dictionary).duplicate(true)
	# Bake in whatever cave-air exposure accrued in the foeder before it's
	# gone — the barrel starts its own fresh (and much less sensitive)
	# exposure window on top of this baseline.
	if foeder.has_method("cave_notes"):
		src["cave_notes_prior"] = foeder.cave_notes()
	# The souring clock keeps running: carry the foeder's sour age (and how little
	# air it had) into the barrel, which adds its own days on top.
	if foeder.has_method("oak_notes"):
		src["oak_notes_prior"] = foeder.oak_notes()   # the foeder's own oak comes along
	if foeder.has_method("sour_age"):
		src["sour_age_prior"] = foeder.sour_age()
		src["sour_o2_days_prior"] = foeder.sour_age() * SourTimeline.FOEDER_O2
	var got: float = foeder.drain_bbl(BARREL_CAPACITY_GAL / GAL_PER_BBL)
	if got <= 0.0:
		return false
	# Dead-leg loss: beer left in header pipe on the way to this barrel. Returns 0
	# until the barrel is a tagged stop on a pipe network (placed via a Bulldog).
	var _fill_gal: float = got * GAL_PER_BBL
	var _loss_gal: float = PipeAutoRouter.network_transfer_loss(foeder, self)
	if _loss_gal > 0.05:
		_fill_gal = maxf(0.0, _fill_gal - _loss_gal)
		var _gm = get_node_or_null("/root/GameManager")
		if _gm and _gm.has_method("show_toast"):
			_gm.show_toast("Lost %.1f gal to the header dead-leg filling the barrel." % _loss_gal, 4.0)
	var tm = get_node_or_null("/root/TimeManager")
	barrels[idx] = {
		"batch_data": src,
		"souring_start_day": tm.total_day_count() if tm else 0,
		"fill_gal": _fill_gal,
		"sour_oak": true,   # once sour, always sour: the bugs live in the wood now
	}
	_refresh_label()
	queue_redraw()
	return true

## Pull beer out of a filled barrel (for the bottler). Returns gallons drained and
## empties the barrel when it runs dry. `which` picks a barrel, or -1 = first full.
func drain_barrel_gal(amount_gal: float, which: int = -1) -> float:
	var idx := which
	if idx < 0:
		idx = _first_ready_idx()   # the bottler only draws barrels that have had their time
	if idx < 0 or not barrel_has_beer(idx) or amount_gal <= 0.0:
		return 0.0
	_snapshot_for_packaging(idx)
	# the angels took their share: only what's left can be drawn
	var keep: float = maxf(0.01, 1.0 - angels_share(idx))
	var avail: float = available_gal(idx)
	var got: float = minf(amount_gal, avail)
	barrels[idx]["fill_gal"] = float(barrels[idx].get("fill_gal", 0.0)) - got / keep
	if available_gal(idx) <= 0.05:
		barrels[idx] = {"batch_data": {}, "souring_start_day": 0, "fill_gal": 0.0, "sour_oak": true}
	_refresh_label()
	queue_redraw()
	return got

## The batch data of the first filled barrel (for the bottler to read brand/scores).
func first_filled_batch() -> Dictionary:
	for i in range(barrels.size()):
		if barrel_has_beer(i):
			return barrels[i].get("batch_data", {})
	return {}

func _first_filled_idx() -> int:
	for i in range(barrels.size()):
		if barrel_has_beer(i):
			return i
	return -1

## A barrel is ready to bottle once it has had its time in oak (SourTimeline).
func barrel_ready(idx: int) -> bool:
	return barrel_has_beer(idx) and barrel_days_souring(idx) >= SourTimeline.BARREL_MIN_OAK_DAYS \
		and sour_age(idx) >= SourTimeline.BARREL_READY_AGE and not barrel_sick(idx)

## The beer's stage, sick window included.
func barrel_stage(idx: int) -> Dictionary:
	if not barrel_has_beer(idx):
		return {}
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	return SourTimeline.stage_for(sour_age(idx), int(bd.get("sour_start_day", 0)), SourTimeline._today())

func barrel_sick(idx: int) -> bool:
	return String(barrel_stage(idx).get("key", "")) == "sick"

func _first_ready_idx() -> int:
	for i in range(barrels.size()):
		if barrel_ready(i):
			return i
	return -1

## Days until the soonest filled barrel is ready (0 = one is ready, -1 = none full).
func days_to_ready() -> int:
	var best := -1
	for i in range(barrels.size()):
		if barrel_has_beer(i):
			var oak_left: int = max(0, SourTimeline.BARREL_MIN_OAK_DAYS - barrel_days_souring(i))
			var age_left: int = int(ceil(maxf(0.0, SourTimeline.BARREL_READY_AGE - sour_age(i)) / maxf(0.1, sour_rate(i))))
			var left: int = maxi(oak_left, age_left)
			best = left if best < 0 else mini(best, left)
	return best

## Cave-derived wild-yeast notes for the first filled barrel — barrels breathe
## far less than an open coolship or a souring foeder (sensitivity 0.3, scaled
## by how close the rack sits to the air intake). See CaveAirline.compute_notes()
## for the actual math.
const CAVE_SENSITIVITY := 0.3
const CAVE_FILL_DAYS := 90.0
func cave_notes() -> Dictionary:
	var i := _first_filled_idx()
	return _cave_notes_for(i) if i >= 0 else {}

func _cave_notes_for(idx: int) -> Dictionary:
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	var start_day: int = int(barrels[idx].get("souring_start_day", 0))
	var al = get_node_or_null("/root/CaveAirline")
	if al == null or start_day <= 0:
		return bd.get("cave_notes_prior", {})
	return al.compute_notes(bd.get("cave_notes_prior", {}), start_day, CAVE_SENSITIVITY * intake_multiplier(), CAVE_FILL_DAYS)

## What the bottler stamps onto its cases. The line only stamps a pallet AFTER
## drawing the beer, by which point the barrel it came from may have run dry —
## so every draw refreshes this snapshot of the barrel being drawn, and
## pkg_batch()/pkg_cave_notes() read it back.
var _pkg_snapshot: Dictionary = {}
func _snapshot_for_packaging(idx: int) -> void:
	var batch: Dictionary = (barrels[idx].get("batch_data", {}) as Dictionary).duplicate(true)
	batch["barrel_aged"] = true
	batch["barrel_days"] = barrel_days_souring(idx)
	batch["barrel_notes"] = _oak_notes_for(idx)
	batch["sour_age"] = sour_age(idx)
	batch["sour_stage"] = String(barrel_stage(idx).get("key", ""))
	batch["residual_sugar"] = SourTimeline.sugar(sour_age(idx))
	batch["sour_notes"] = sour_notes_for(idx)
	batch["barrel_spot"] = describe_spot()
	batch["sour_o2"] = sour_o2(idx)
	var tm = get_node_or_null("/root/TimeManager")
	_pkg_snapshot = {"batch": batch, "cave": _cave_notes_for(idx), "day": tm.total_day_count() if tm else 0}
# ─── Barrel aging: where the rack is stored ───────────────────────────────────
# Where a rack sits changes how its beer tastes. Four things about a spot:
#
#   SWING  → OAK. Wood "breathes": every time the room warms the beer soaks into
#            the staves, every time it cools it's pushed back out. So what pulls
#            oak (wood, toffee, coconut) is how much of the outdoor temperature
#            SWING reaches the spot, not how warm it is. Swings hardest: the top
#            of a tall stack, by the door, against an outer wall (most on the
#            sunny south/west walls). A rack packed in among full barrels is
#            buffered by their mass and swings less.
#   WARMTH → THE SOUR CLOCK. Lacto and Brett work faster warm (SourTimeline:
#            75 °F ≈ ×1.33, 55 °F ≈ ×0.67). Heat rises (+2 °F per level), the
#            sun walls run warm, and the cave air coming in at the intake is
#            cold. Warm racks get tart and funky sooner — and reach vinegar sooner.
#   DRYNESS → OXYGEN. High, sunny, drafty spots dry the staves, so more air gets
#            in: more Brett funk, more vinegar risk, and a bigger angels' share
#            (beer lost through the wood). Low and by the damp cave air = tight.
#   CAVE AIR → WILD NOTES. Racks near the Air Intake Manifold breathe more of the
#            piped cavern air (its wild-yeast notes).
#
# Outdoor weather is replayed from WeatherManager.air_temp_on_day(), so all of
# this is calendar-derived like the souring and works while the scene is
# unloaded. It reads the rack's CURRENT spot, so moving a rack re-rates its
# whole time in the barrel (it's a game: pick a spot and leave it).
const SWING_INDOOR := 0.2        # share of the outdoor swing felt mid-floor
const SWING_PER_LEVEL := 0.07    # + per stacked level above the floor
const SWING_DOOR := 0.6          # + right at the door, fading out by…
const SWING_DOOR_REACH := 500.0
const SWING_WALL := 0.25         # + against an outer wall, fading out by…
const SWING_WALL_REACH := 250.0
const SWING_SUN := 0.15          # + extra on the sunny south / west walls
## The day-to-night cycle: the weather replay is one temperature a day, so
## this is the part it misses — °F of swing a day for a mid-floor barrel
## (spot swing = SWING_INDOOR). Other spots feel more or less of it, just like
## the weather: the top of a tall stack by a sunny wall cycles hardest.
const STILL_ROOM_SWING_F := 1.0
## Oak notes a fresh barrel gives at full extraction, and the °F of felt swing
## that pulls ~63% of it (1 − 1/e). Saturating, so it levels off.
const OAK_NOTES := {"wood": 0.6, "toffee": 0.25, "coconut": 0.15}
const OAK_SWING_SCALE_F := 400.0
## Share of the vents' room swing a barrel feels (× its intake multiplier):
## small barrels follow the room closely.
const VENT_SWING_SHARE := 1.0
## Wild-note pickup right at the intake… and at INTAKE_FAR_DIST or further.
const INTAKE_NEAR_MULT := 1.3
const INTAKE_FAR_MULT := 0.75
const INTAKE_FAR_DIST := 900.0
## Warmth: the room is the weather outside (or cave air while it's pumped in);
## the spot adds its own.
const ROOM_BASE_F := 62.0        # fallback only: the room is the weather outside (+ cave air), user 12-21
const WARM_PER_LEVEL_F := 2.0    # heat rises
const WARM_SUN_F := 5.0          # south / west walls
const COOL_INTAKE_F := 5.0       # the cave air comes in cold
const INTAKE_REACH := 420.0      # how far the cold, damp cave air spreads
## Thermal mass: each full barrel close by damps this rack's swing…
const DENSITY_REACH := 260.0
const DENSITY_DAMP := 0.04
const DENSITY_MIN := 0.6          # …down to 60%
## Angels' share: beer lost through the wood per year (damp → dry spot).
const ANGELS_PER_YEAR_DAMP := 0.02
const ANGELS_PER_YEAR_DRY := 0.07
const ANGELS_CAP := 0.3

func _world_node(node_name: String) -> Node2D:
	var scene := get_tree().current_scene if is_inside_tree() else null
	return scene.find_child(node_name, true, false) as Node2D if scene else null

## Everything about this rack's spot, 0..1 unless noted. Cheap (no calendar loop).
##   level, door, wall, sun, intake (closeness), neighbors (full barrels nearby),
##   density (swing multiplier), swing (share of the outdoor swing),
##   warm_f (°F above the room), dryness, o2
func spot() -> Dictionary:
	var p := global_position
	var level: int = max(1, stack_count)
	var door := 0.0
	var dn := _world_node("DoorToOutside")
	if dn:
		door = 1.0 - clampf(p.distance_to(dn.global_position) / SWING_DOOR_REACH, 0.0, 1.0)
	var wall_d := INF
	var sun_d := INF
	# west + south walls catch the afternoon sun; north + east stay shaded
	for w in [["WallLeft", "x", true], ["WallRight", "x", false], ["WallTop", "y", false], ["WallBotL", "y", true]]:
		var n := _world_node(w[0])
		if n:
			var d := absf((p.x - n.global_position.x) if w[1] == "x" else (p.y - n.global_position.y))
			wall_d = minf(wall_d, d)
			if w[2]:
				sun_d = minf(sun_d, d)
	var wall := 0.0 if wall_d == INF else 1.0 - clampf(wall_d / SWING_WALL_REACH, 0.0, 1.0)
	var sun := 0.0 if sun_d == INF else 1.0 - clampf(sun_d / SWING_WALL_REACH, 0.0, 1.0)
	var intake := 0.0
	var inode := _world_node("AirIntakeManifold")
	if inode:
		intake = 1.0 - clampf(p.distance_to(inode.global_position) / INTAKE_REACH, 0.0, 1.0)
	var neighbors := 0
	if is_inside_tree():
		for o in get_tree().get_nodes_in_group("barrel_pallets"):
			if o == self or not is_instance_valid(o) or not (o is Node2D):
				continue
			if p.distance_to((o as Node2D).global_position) <= DENSITY_REACH and o.has_method("filled_barrel_count"):
				neighbors += int(o.filled_barrel_count()) * max(1, int(o.get("stack_count")))
	if filled_barrel_count() > 0:
		neighbors += (level - 1) * BARRELS_PER_RACK   # its own stack's other levels
	var density := maxf(DENSITY_MIN, 1.0 - DENSITY_DAMP * float(neighbors))
	var swing := (SWING_INDOOR + SWING_PER_LEVEL * float(level - 1) + SWING_DOOR * door + SWING_WALL * wall + SWING_SUN * sun) * density
	var warm := WARM_PER_LEVEL_F * float(level - 1) + WARM_SUN_F * sun - COOL_INTAKE_F * intake
	var dry := clampf(0.3 + 0.1 * float(level - 1) + 0.25 * sun + 0.2 * door - 0.4 * intake, 0.0, 1.0)
	return {
		"level": level, "door": door, "wall": wall, "sun": sun, "intake": intake,
		"neighbors": neighbors, "density": density, "swing": swing,
		"warm_f": warm, "dryness": dry, "o2": 0.15 + 0.6 * dry,
	}

## Share of the outdoor temperature swing this rack's spot feels (≈0.15 packed
## mid-floor up to ~1.6 for the top of a tall stack by the door on a sun wall).
func swing_exposure() -> float:
	return float(spot().swing)

## Short words for the spot ("top of 6 · sun wall · cave air · packed in").
func describe_spot(s: Dictionary = {}) -> String:
	if s.is_empty():
		s = spot()
	var parts: Array = []
	var lvl: int = int(s.level)
	parts.append("floor" if lvl <= 1 else ("top of %d" % lvl if lvl >= 4 else "%d high" % lvl))
	if float(s.sun) > 0.4:
		parts.append("sun wall")
	elif float(s.wall) > 0.4:
		parts.append("outer wall")
	if float(s.door) > 0.4:
		parts.append("by the door")
	if float(s.intake) > 0.3:
		parts.append("cave air")
	if int(s.neighbors) >= 6:
		parts.append("packed in")
	elif int(s.neighbors) == 0:
		parts.append("on its own")
	return " · ".join(parts)

## "warm · dry" — the two words that matter most for a sour.
func spot_feel(s: Dictionary = {}) -> String:
	if s.is_empty():
		s = spot()
	var w: float = float(s.warm_f)
	var t := "warm" if w >= 3.0 else ("cool" if w <= -2.0 else "mild")
	var d: float = float(s.dryness)
	var h := "dry" if d >= 0.55 else ("damp" if d <= 0.2 else "")
	return t if h == "" else "%s · %s" % [t, h]

## The barrel's climate since it was filled, replayed from the weather:
##   swing_f = total °F of swing felt, mean_f = average temperature at the spot.
var _clim_cache: Dictionary = {}
func _climate(idx: int) -> Dictionary:
	var start: int = int(barrels[idx].get("souring_start_day", 0)) if barrel_has_beer(idx) else 0
	if start <= 0:
		return {"swing_f": 0.0, "mean_f": ROOM_BASE_F, "days": 0, "vent_swing_f": 0.0, "vent_events": 0}
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else start
	var s := spot()
	var al = get_node_or_null("/root/CaveAirline")
	var key := "%d|%d|%d|%d|%d|%d|%d" % [today, start, int(global_position.x), int(global_position.y), stack_count, int(s.neighbors), int(al.revision) if al else 0]
	var c: Dictionary = _clim_cache.get(idx, {})
	if String(c.get("key", "")) == key:
		return c.val
	# The room = the weather outside, unless cave air is pumped in (user
	# 12-21). Replayed day by day: the weather's swings (a steady vent line
	# damps them), the pump-ins (vents on / off, warmer / colder air: felt
	# most near the intake), and the room's average temperature.
	var days: int = max(0, today - start)
	var rc: Dictionary = al.room_climate_between(start, today) if al and al.has_method("room_climate_between") \
		else {"weather_swing_f": 0.0, "vent_swing_f": 0.0, "events": 0, "mean_f": ROOM_BASE_F, "vent_share": 0.0}
	var vent_f: float = float(rc.vent_swing_f) * VENT_SWING_SHARE * intake_multiplier()
	# The cold patch by the intake is only there while the cave air blows.
	var intake_cool: float = COOL_INTAKE_F * float(s.intake) * (1.0 - float(rc.vent_share))
	var val := {
		"vent_swing_f": vent_f,
		"vent_events": int(rc.events),
		"swing_f": float(rc.weather_swing_f) * float(s.swing) + STILL_ROOM_SWING_F * float(days) * float(s.swing) / SWING_INDOOR + vent_f,
		"mean_f": float(rc.mean_f) + float(s.warm_f) + intake_cool,
		"days": days,
	}
	_clim_cache[idx] = {"key": key, "val": val}
	return val

## Total °F of temperature swing a barrel has felt since it was filled.
func felt_swing_f(idx: int) -> float:
	return float(_climate(idx).swing_f) if barrel_has_beer(idx) else 0.0

## Average temperature (°F) the barrel has sat at.
func mean_temp_f(idx: int) -> float:
	return float(_climate(idx).mean_f) if barrel_has_beer(idx) else ROOM_BASE_F

## How fast this spot runs the sour clock (×0.6 … ×1.4).
func sour_rate(idx: int) -> float:
	return SourTimeline.rate_for_temp(mean_temp_f(idx))

## The beer's sour age: its foeder days + barrel days scaled by the spot's warmth.
func sour_age(idx: int) -> float:
	if not barrel_has_beer(idx):
		return 0.0
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	return float(bd.get("sour_age_prior", 0.0)) + float(barrel_days_souring(idx)) * sour_rate(idx)

## Oxygen over the beer's whole life (foeder ≈ 0, then this barrel's spot).
func sour_o2(idx: int) -> float:
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	var prior_age: float = float(bd.get("sour_age_prior", 0.0))
	var here: float = float(barrel_days_souring(idx)) * sour_rate(idx)
	var total := prior_age + here
	if total <= 0.0:
		return float(spot().o2)
	# once Brett's pellicle has formed it shields the beer: less air gets to it
	var after: float = clampf(total - maxf(prior_age, SourTimeline.PELLICLE_AGE), 0.0, here)
	var o2_here: float = float(spot().o2) * ((here - after) + SourTimeline.PELLICLE_O2 * after)
	return (float(bd.get("sour_o2_days_prior", prior_age * SourTimeline.FOEDER_O2)) + o2_here) / total

## What the souring has added (tart, funk, vinegar…) + any coolship fault.
func sour_notes_for(idx: int) -> Dictionary:
	if not barrel_has_beer(idx):
		return {}
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	return SourTimeline.add_notes(bd.get("sour_notes_prior", {}), SourTimeline.notes(sour_age(idx), sour_o2(idx)))

## Share of the barrel lost to the angels so far (dry spots lose more).
func angels_share(idx: int) -> float:
	if not barrel_has_beer(idx):
		return 0.0
	var dry: float = float(spot().dryness)
	var per_year := lerpf(ANGELS_PER_YEAR_DAMP, ANGELS_PER_YEAR_DRY, dry)
	return clampf(per_year * float(barrel_days_souring(idx)) / 364.0, 0.0, ANGELS_CAP)

## Gallons you can actually draw (what's left after the angels' share).
func available_gal(idx: int) -> float:
	if not barrel_has_beer(idx):
		return 0.0
	return float(barrels[idx].get("fill_gal", 0.0)) * (1.0 - angels_share(idx))

## Cave-air pickup multiplier for this rack's spot (1.0 with no intake around).
func intake_multiplier() -> float:
	var intake := _world_node("AirIntakeManifold")
	if intake == null:
		return 1.0
	var t: float = clampf(global_position.distance_to(intake.global_position) / INTAKE_FAR_DIST, 0.0, 1.0)
	return lerpf(INTAKE_NEAR_MULT, INTAKE_FAR_MULT, t)

## 0–1: how much of a fresh barrel's oak this beer has pulled so far.
func oak_extraction(idx: int) -> float:
	return 1.0 - exp(-felt_swing_f(idx) / OAK_SWING_SCALE_F)

## One barrel's flavor as { note_key: intensity } — plain floats only, so it can
## be summed or fed to a FlavorProfile: its cave notes (scaled by the intake
## distance), its oak (by the swing its spot feels) and its souring (by the
## spot's warmth + air).
func barrel_aging_profile(idx: int) -> Dictionary:
	if not barrel_has_beer(idx):
		return {}
	var out: Dictionary = (_cave_notes_for(idx) as Dictionary).duplicate(true)
	out = SourTimeline.add_notes(out, _oak_notes_for(idx))
	return SourTimeline.add_notes(out, sour_notes_for(idx))

## One barrel's whole flavor right now: the recipe's flavor plus its cave notes,
## oak and souring. (barrel_aging_profile() is just what the Sour Warehouse added.)
func barrel_flavor(idx: int) -> Dictionary:
	if not barrel_has_beer(idx):
		return {}
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	return FlavorProfile.merged(bd.get("flavor_profile", {}), [barrel_aging_profile(idx)])

## Just the oak character one barrel has pulled so far { note_key: intensity }.
func _oak_notes_for(idx: int) -> Dictionary:
	var out := {}
	var extract := oak_extraction(idx)
	for k in OAK_NOTES.keys():
		out[k] = float(OAK_NOTES[k]) * extract
	# + whatever oak the beer already pulled in its foeder
	var bd: Dictionary = barrels[idx].get("batch_data", {}) if idx >= 0 and idx < barrels.size() else {}
	return SourTimeline.add_notes(bd.get("oak_notes_prior", {}), out)

## Days the vents swung this barrel's room since it was filled ("pump-ins").
func vent_events(idx: int) -> int:
	return int(_climate(idx).get("vent_events", 0)) if barrel_has_beer(idx) else 0

## Everything else about one barrel's aging (for the sample panel / bot journal).
func barrel_aging_info(idx: int) -> Dictionary:
	var s := spot()
	var has := barrel_has_beer(idx)
	return {
		"days": barrel_days_souring(idx),
		"ready_pct": clampf(float(barrel_days_souring(idx)) / BARREL_READY_DAYS, 0.0, 1.0),
		"swing_exposure": float(s.swing),
		"felt_swing_f": felt_swing_f(idx) if has else 0.0,
		"vent_swing_f": float(_climate(idx).get("vent_swing_f", 0.0)) if has else 0.0,
		"vent_events": vent_events(idx),
		"oak_extraction": oak_extraction(idx) if has else 0.0,
		"intake_mult": intake_multiplier(),
		"stack_level": max(1, stack_count),
		"position": global_position,
		"mean_temp_f": mean_temp_f(idx),
		"sour_rate": sour_rate(idx) if has else 1.0,
		"sour_age": sour_age(idx),
		"sour_stage": String(barrel_stage(idx).get("key", "")) if has else "",
		"residual_sugar": SourTimeline.sugar(sour_age(idx)) if has else 0.0,
		"pellicle": SourTimeline.has_pellicle(sour_age(idx)) if has else false,
		"o2": sour_o2(idx) if has else float(s.o2),
		"dryness": float(s.dryness),
		"angels_share": angels_share(idx),
		"spot": describe_spot(s),
	}

# ─── Packaging source interface (used by CanningRun/PackagingLine) ────────────
# Lets the bottler pull from a barrel rack. 1 US gallon = 8 US pints. The bottler
# draws from one barrel at a time (the first filled).
const PINTS_PER_GAL: float = 8.0
func pkg_ready() -> bool:
	return _first_ready_idx() >= 0
## Only barrels that have had their BARREL_READY_DAYS in oak can be bottled.
func pkg_pints() -> float:
	var gal := 0.0
	for i in range(barrels.size()):
		if barrel_ready(i):
			gal += available_gal(i)
	return gal * PINTS_PER_GAL
func pkg_draw_pints(p: float) -> float:
	return drain_barrel_gal(p / PINTS_PER_GAL) * PINTS_PER_GAL
func pkg_batch() -> Dictionary:
	if _pkg_snapshot_fresh():
		return _pkg_snapshot["batch"]
	var i := _first_ready_idx()
	if i < 0:
		i = _first_filled_idx()
	if i < 0:
		return {}
	_snapshot_for_packaging(i)
	return _pkg_snapshot["batch"]
## A snapshot only speaks for today's run — a later run re-reads the barrels.
func _pkg_snapshot_fresh() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return not _pkg_snapshot.is_empty() and int(_pkg_snapshot.get("day", -1)) == (tm.total_day_count() if tm else 0)
## Final cave-note bake for the bottler — from the barrel actually drawn.
func pkg_cave_notes() -> Dictionary:
	if not _pkg_snapshot_fresh():
		var i := _first_ready_idx()
		return _cave_notes_for(i) if i >= 0 else cave_notes()
	return _pkg_snapshot["cave"]
func pkg_display() -> String:
	var left := days_to_ready()
	return "Barrel Rack" if left <= 0 else "Barrel Rack (%d days to go in oak)" % left

## Override the wooden-pallet placeholder — the rack is drawn in _draw().
## We still create the cargo label (placed below the tower).
func _draw_placeholder() -> void:
	_label = Label.new()
	_label.name = "PalletLabel"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(-90, RACK_D * 0.5 + 4)
	_label.size = Vector2(180, 16)
	_label.add_theme_font_size_override("font_size", 9)
	add_child(_label)
	_refresh_label()

func _refresh_visual_stack() -> void:
	queue_redraw()
	_refresh_label()

func _draw() -> void:
	var levels: int = max(1, stack_count)
	# The Blender steel rack (house look, like the foeders): levels the forklift
	# stacked go straight up, each on the pins of the one below.
	if BarrelArt.draw_warehouse_stack(self, Vector2.ZERO, levels):
		return
	# Draw from the highest level down to the base so lower racks overlap in front.
	for lvl in range(levels - 1, -1, -1):
		_draw_rack_level(Vector2(0, -lvl * LEVEL_OFFSET_Y), lvl == 0)

func _draw_rack_level(c: Vector2, is_base: bool) -> void:
	# Steel rack frame.
	var frame := Rect2(c + Vector2(-RACK_W * 0.5, -RACK_D * 0.5), Vector2(RACK_W, RACK_D))
	draw_rect(frame, Color(0.58, 0.60, 0.63, 1.0), true)          # frame fill
	draw_rect(frame, Color(0.78, 0.80, 0.83, 1.0), false, 3.0)    # bright steel edge
	# Cross brace.
	draw_line(c + Vector2(-RACK_W * 0.5 + 4, 0), c + Vector2(RACK_W * 0.5 - 4, 0),
		Color(0.72, 0.74, 0.77, 0.8), 2.0)

	# Two barrels lying on the rack, side by side.
	for bx in [-30.0, 30.0]:
		# the Blender oak barrel (toon + ink, like the kegs), seen from above
		if BarrelArt.draw_top(self, c + Vector2(bx, 0), 53, TOP_PX_PER_M).has_area():
			continue
		var top_left := c + Vector2(bx - BARREL_W * 0.5, -BARREL_H * 0.5)
		var body := Rect2(top_left, Vector2(BARREL_W, BARREL_H))
		draw_rect(body, Color(0.45, 0.30, 0.16, 1.0), true)        # oak body
		# Steel hoops.
		draw_rect(Rect2(top_left + Vector2(0, 7), Vector2(BARREL_W, 4)), Color(0.30, 0.20, 0.10, 1.0))
		draw_rect(Rect2(top_left + Vector2(0, BARREL_H - 11), Vector2(BARREL_W, 4)), Color(0.30, 0.20, 0.10, 1.0))
		# Barrel head.
		draw_circle(c + Vector2(bx, 0), 11.0, Color(0.52, 0.36, 0.19, 1.0))
		draw_arc(c + Vector2(bx, 0), 11.0, 0, TAU, 16, Color(0.30, 0.20, 0.10, 1.0), 1.5)

	if not is_base:
		# Subtle shadow line under each upper level for depth.
		draw_line(c + Vector2(-RACK_W * 0.5, RACK_D * 0.5), c + Vector2(RACK_W * 0.5, RACK_D * 0.5),
			Color(0, 0, 0, 0.25), 2.0)

# ─── Label ─────────────────────────────────────────────────────────────────────
func _refresh_label() -> void:
	if _label == null:
		return
	var filled := filled_barrel_count()
	if filled > 0:
		_label.text = "Barrel Rack — %d/%d filled" % [filled, BARRELS_PER_RACK]
	else:
		_label.text = "Barrel Rack (empty)"
	if stack_count > 1:
		_label.text += " [x%d]" % stack_count
	if is_inside_tree():
		_label.text += "\n" + spot_feel()   # warm/cool · dry/damp: the spot at a glance

# ─── Valve + interaction (mirror of foeder/coolship) ───────────────────────────
func _spawn_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "racking_arm"
	_valve.valve_size = 14.0
	_valve.valve_offset = Vector2(0, RACK_D * 0.5 + 8)
	add_child(_valve)
	_valve.valve_clicked.connect(func(_v): _open_menu())

func _create_interact_area() -> void:
	_interact_area = Area2D.new()
	_interact_area.name = "BarrelInteractArea"
	_interact_area.input_pickable = true
	_interact_area.collision_layer = 0
	_interact_area.collision_mask = 1
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(RACK_W + 30, RACK_D + 30)
	col.shape = shape
	_interact_area.add_child(col)
	add_child(_interact_area)
	_interact_area.body_entered.connect(_on_body_entered)
	_interact_area.body_exited.connect(_on_body_exited)
	_interact_area.input_event.connect(_on_area_input)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D and body.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, "Barrel Rack")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D and body.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

func _on_area_input(_vp, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

func interact_from_manager() -> void:
	_open_menu()

## A foeder hose-connected to this rack's valve, or null.
func _connected_foeder() -> Node:
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var so = hose.get("source_owner")
		var to = hose.get("target_owner")
		if so == self or to == self:
			var other = to if so == self else so
			if other is Foeder:
				return other
	return null

func _start_hose_drag() -> void:
	if _valve == null or _valve.port_connected:
		return
	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(_valve, self)

# ─── Menu ──────────────────────────────────────────────────────────────────────
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("BarrelRackMenu", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "BarrelRackMenu"
	layer.layer = 90
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -190; panel.offset_right = 190
	panel.offset_top = -170;  panel.offset_bottom = 170
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Barrel Rack"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var status := Label.new()
	status.text = "%d / %d barrels filled%s" % [filled_barrel_count(), BARRELS_PER_RACK,
		"
Sour oak — these barrels stay in the Sour Warehouse for good" if is_sour_oak() else ""]
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	# Hose attach (complete an in-progress drag from another vessel, or start one).
	var active_drag = HoseDrag.find_active(get_tree())
	if active_drag != null:
		_add_btn(vbox, "Attach Hose to Valve", func():
			_close(layer)
			active_drag.complete_drag(_valve, self))
	else:
		_add_btn(vbox, "Attach Hose", func():
			_close(layer)
			_start_hose_drag())

	# Fill an empty barrel from a hose-connected foeder.
	var foeder = _connected_foeder()
	if foeder != null and foeder.has_beer() and _first_empty_barrel() >= 0:
		_add_btn(vbox, "Fill barrel from %s (53 gal)" % foeder.get_display_name(), func():
			_close(layer)
			if fill_barrel_from(foeder):
				_open_menu())
	elif foeder != null and _first_empty_barrel() < 0:
		var note := Label.new()
		note.text = "Rack is full — both barrels filled."
		note.add_theme_font_size_override("font_size", 11)
		note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(note)

	# Sample each filled barrel.
	for i in range(barrels.size()):
		if barrel_has_beer(i):
			var idx := i
			_add_btn(vbox, "Sample Barrel %d" % (idx + 1), func():
				_show_sample(idx))

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): _close(layer))
	vbox.add_child(close_btn)

	scene.add_child(layer)

func _add_btn(vbox: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(cb)
	vbox.add_child(b)

func _close(layer: CanvasLayer) -> void:
	layer.queue_free()

## "Wood 0.32, Barnyard 0.28, …" — the strongest notes you'd actually taste.
func _flavor_summary(flavor: Dictionary) -> String:
	var keys: Array = flavor.keys().filter(func(k): return float(flavor[k]) >= FlavorProfile.PERCEPTION_THRESHOLD)
	if keys.is_empty():
		return "—"
	keys.sort_custom(func(a, b): return float(flavor[a]) > float(flavor[b]))
	var parts: Array = []
	for k in keys.slice(0, 4):
		var n = FlavorDatabase.get_note(k)
		parts.append("%s %.2f" % [n.display if n else String(k), float(flavor[k])])
	return ", ".join(parts)

## Read-only sample readout for one barrel (non-consuming).
func _show_sample(idx: int) -> void:
	if not barrel_has_beer(idx):
		return
	var bd: Dictionary = barrels[idx].get("batch_data", {})
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("BarrelSample", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "BarrelSample"
	layer.layer = 91
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.5)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -250; panel.offset_right = 250
	panel.offset_top = -230;  panel.offset_bottom = 230
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Barrel %d — Sample" % (idx + 1)
	title.add_theme_font_size_override("font_size", 19)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var days := barrel_days_souring(idx)
	var ready_tag: String = "  ✓ ready to bottle" if barrel_ready(idx) else ("  (sick — wait)" if barrel_sick(idx) else "")
	var s := spot()
	var age := sour_age(idx)
	var st: Dictionary = barrel_stage(idx)
	var carb: Array = SourTimeline.carbonation(SourTimeline.sugar(age))
	var rows := [
		["Beer", str(bd.get("recipe_name", bd.get("name", "sour beer")))],
		["Style", str(bd.get("style", "—"))],
		["In oak", "%d days (needs %d in oak + a %d-day-old beer)%s" % [days, SourTimeline.BARREL_MIN_OAK_DAYS, SourTimeline.BARREL_READY_AGE, ready_tag]],
		["Sour", "%s — %d days old (clock ×%.2f)%s" % [st.name, int(round(age)), sour_rate(idx), " · pellicle" if SourTimeline.has_pellicle(age) else ""]],
		["Sugar", "%.0f%% left → %s in the bottle" % [SourTimeline.sugar(age) * 100.0, carb[0]]],
		["Spot", "%s  (%s)" % [describe_spot(s), spot_feel(s)]],
		["Climate", "%.0f°F average · %.0f°F of swing felt · cave air swung it %d×" % [mean_temp_f(idx), felt_swing_f(idx), vent_events(idx)]],
		["Oak", "%.0f%% pulled (swing ×%.2f)" % [oak_extraction(idx) * 100.0, float(s.swing)]],
		["Air", "oxygen %.0f%% · cave air ×%.2f" % [sour_o2(idx) * 100.0, intake_multiplier()]],
		["Volume", "%.0f gal (angels took %.1f%%)" % [available_gal(idx), angels_share(idx) * 100.0]],
		["Flavor", _flavor_summary(barrel_flavor(idx))],
		["Taste", SourFinish.barrel_taste(SourFinish.check({"sour_age": age, "sour_o2": sour_o2(idx), "actual_srm": FermentorTank.recipe_srm(bd), "flavor_profile": barrel_flavor(idx)}))],
		["ABV", "%.2f%%" % float(bd.get("current_abv", bd.get("target_abv", 0.0)))],
	]
	for r in rows:
		var row := Label.new()
		row.text = "%s:  %s" % [r[0], r[1]]
		row.add_theme_font_size_override("font_size", 13)
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size = Vector2(460, 0)
		vbox.add_child(row)
	var tip := Label.new()
	tip.text = String(st.tip)
	tip.add_theme_font_size_override("font_size", 11)
	tip.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(460, 0)
	vbox.add_child(tip)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): layer.queue_free())
	vbox.add_child(close_btn)

	scene.add_child(layer)

# ─── Save / Load ───────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var d := super.get_save_data()
	d["barrels"] = barrels.duplicate(true)
	return d

func load_save_data(data: Dictionary) -> void:
	super.load_save_data(data)   # cargo, stack, position
	if data.has("barrels"):
		var loaded: Array = data["barrels"]
		if loaded.size() == BARRELS_PER_RACK:
			barrels = loaded.duplicate(true)
	_refresh_label()
	queue_redraw()
