# watershed_manager.gd — Autoload "WatershedManager".
#
# PHASE 1 of the watershed system: a coarse elevation + surface-water grid over
# the outside map. Water obeys one rule — it flows downhill — and the creek along
# the east edge is the sink. Rain adds water; sun/soil evaporates it. For now the
# terrain is a fixed west-high → east-low slope (toward the creek) with a few low
# pockets so water visibly pools; later phases let the player dig/fill/trench to
# reshape the whole watershed.
#
# The sim is authority here (saved, ticks daily on the sleep day-roll); the view
# (watershed_view.gd in outside.tscn) just renders the water and can nudge the
# sim so puddles visibly creep + drain while the player is out on the map.
extends Node

signal changed

# Grid geometry — covers the grass (x60..4060, y20..1400); creek is east of it.
const ORIGIN := Vector2(60.0, 20.0)
const CELL_PX := 200.0
const COLS := 20
const ROWS := 7
const MAX_TIER := 4          # elevation tiers 0 (low) .. 4 (high)

# Tuning
const RAIN_ADD := 0.6        # water added to each land cell on a rainy day (was 3.0: the yard was a pond)
const HOLD_MAX := 4.6        # the most one cell holds; the rest soaks away, so rain never piles up into ponds
const EVAP := 0.5            # water lost per day to sun/soil
const FLOW_RATE := 0.35      # fraction of a cell's water that can move per step
const TRENCH_FLOW := 0.9     # trench cells carry water fast (a dug channel)
const ELEV_WEIGHT := 8.0     # how much 1 elevation tier outweighs 1 unit of water
const WATER_VIS_MAX := 6.0   # water amount that renders as a full-strength puddle

var elevation: Array = []    # int tier per cell
var water: Array = []        # float surface water per cell
var trench: Array = []       # bool per cell — a dug channel that drains fast

func _ready() -> void:
	if elevation.is_empty():
		_build_default()

# ─── Grid helpers ─────────────────────────────────────────────────────────────
func _count() -> int: return COLS * ROWS
func _idx(c: int, r: int) -> int: return r * COLS + c
func in_bounds(c: int, r: int) -> bool: return c >= 0 and c < COLS and r >= 0 and r < ROWS
func _is_sink(c: int) -> bool: return c >= COLS - 1   # east edge drains into the creek

func _build_default() -> void:
	elevation.resize(_count())
	water.resize(_count())
	trench.resize(_count())
	for r in ROWS:
		for c in COLS:
			var i := _idx(c, r)
			# West (col 0) high → east (creek) low, so runoff heads to the creek.
			elevation[i] = int(round(float(COLS - 1 - c) / float(COLS - 1) * MAX_TIER))
			water[i] = 0.0
			trench[i] = false
	# A few natural low pockets so water gathers somewhere interesting.
	_lower(8, 4, 2)
	_lower(4, 5, 1)
	_lower(12, 2, 1)

	# ── TEST AID: a fresh game starts with a day's rain already on the ground so
	# the watershed is visible on Day 1 without sleeping first. Remove (or gate
	# behind a debug flag) when done testing.
	add_rain(RAIN_ADD * 1.5)
	settle(3)

func _lower(c: int, r: int, amt: int) -> void:
	if in_bounds(c, r):
		var i := _idx(c, r)
		elevation[i] = maxi(0, int(elevation[i]) - amt)

# ─── Simulation ───────────────────────────────────────────────────────────────
func add_rain(amount: float) -> void:
	for c in COLS:
		if _is_sink(c):
			continue
		for r in ROWS:
			water[_idx(c, r)] = minf(float(water[_idx(c, r)]) + amount, HOLD_MAX)
	changed.emit()

func _surface(i: int) -> float:
	return float(elevation[i]) * ELEV_WEIGHT + float(water[i])

## One downhill flow iteration — each cell pushes water toward its lowest neighbor.
func step() -> void:
	var nw := water.duplicate()
	for r in ROWS:
		for c in COLS:
			var i := _idx(c, r)
			if _is_sink(c):
				nw[i] = 0.0            # creek carries it away
				continue
			var w := float(water[i])
			if w <= 0.02:
				continue
			var my_h := _surface(i)
			var best := -1
			var best_h := my_h
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nc := c + d.x
				var nr := r + d.y
				if not in_bounds(nc, nr):
					continue
				var nh := _surface(_idx(nc, nr))
				if nh < best_h:
					best_h = nh
					best = _idx(nc, nr)
			if best >= 0:
				# Trench cells act like a channel: move most of their water fast.
				var rate := TRENCH_FLOW if bool(trench[i]) else FLOW_RATE
				var damp := 0.95 if bool(trench[i]) else 0.5
				var move := minf(w * rate, (my_h - best_h) * damp)
				if move > 0.0:
					nw[i] = float(nw[i]) - move
					nw[best] = float(nw[best]) + move
	water = nw
	_soak()
	changed.emit()

func _soak() -> void:
	for i in water.size():
		water[i] = minf(float(water[i]), HOLD_MAX)

func settle(n: int) -> void:
	for _k in n:
		step()

func evaporate(amount: float) -> void:
	for i in water.size():
		water[i] = maxf(0.0, float(water[i]) - amount)
	changed.emit()

# Driven by the sleep day-roll (end_day_hud) after WeatherManager, so it sees
# today's rain.
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var weather = get_node_or_null("/root/WeatherManager")
	var rained: bool = weather.auto_waters_today() if (weather and weather.has_method("auto_waters_today")) else false
	if rained:
		add_rain(RAIN_ADD)
	settle(6)
	evaporate(EVAP)

# ─── Terraforming (Phase 2) ───────────────────────────────────────────────────
## Lower a cell one elevation tier (min 0). Water then wants to gather here.
func dig(c: int, r: int) -> void:
	if not in_bounds(c, r):
		return
	var i := _idx(c, r)
	elevation[i] = maxi(0, int(elevation[i]) - 1)
	changed.emit()

## Set a cell's elevation directly (clamped) — used to grade a whole pad flat.
func set_elevation(c: int, r: int, tier: int) -> void:
	if not in_bounds(c, r):
		return
	elevation[_idx(c, r)] = clampi(tier, 0, MAX_TIER)
	changed.emit()

## Raise a cell one tier (max MAX_TIER) — berms, mounds, dams to divert flow.
func raise_ground(c: int, r: int) -> void:
	if not in_bounds(c, r):
		return
	var i := _idx(c, r)
	elevation[i] = mini(MAX_TIER, int(elevation[i]) + 1)
	changed.emit()

## Cut a trench: mark it a fast channel AND drop it one tier so it sits below its
## surroundings and actually carries water.
func make_trench(c: int, r: int) -> void:
	if not in_bounds(c, r):
		return
	var i := _idx(c, r)
	trench[i] = true
	elevation[i] = maxi(0, int(elevation[i]) - 1)
	changed.emit()

## Fill a trench back in (clears the channel flag; leaves elevation as-is).
func remove_trench(c: int, r: int) -> void:
	if not in_bounds(c, r):
		return
	trench[_idx(c, r)] = false
	changed.emit()

func is_trench(c: int, r: int) -> bool:
	return in_bounds(c, r) and bool(trench[_idx(c, r)])

## World position → cell (c,r), or (-1,-1) if off the grid.
func world_to_cell(p: Vector2) -> Vector2i:
	var c := int(floor((p.x - ORIGIN.x) / CELL_PX))
	var r := int(floor((p.y - ORIGIN.y) / CELL_PX))
	return Vector2i(c, r) if in_bounds(c, r) else Vector2i(-1, -1)

## Top-left world position of a cell.
func cell_origin(c: int, r: int) -> Vector2:
	return ORIGIN + Vector2(float(c) * CELL_PX, float(r) * CELL_PX)

# ─── Accessors (for the view) ─────────────────────────────────────────────────
func water_at(c: int, r: int) -> float:
	return float(water[_idx(c, r)]) if in_bounds(c, r) else 0.0

func elevation_at(c: int, r: int) -> int:
	return int(elevation[_idx(c, r)]) if in_bounds(c, r) else 0

## Free moisture (0..1) the ground at a world position gives a crop on a dry day —
## LOW / downhill ground collects runoff and holds water, so it needs less hand
## watering. Combines how low the tier is with any water actually pooled there.
## Used by FarmState to soften the missed-water penalty (farming only).
func moisture_bonus_at(p: Vector2) -> float:
	var c := world_to_cell(p)
	if c.x < 0:
		return 0.0
	var low := 1.0 - float(elevation_at(c.x, c.y)) / float(MAX_TIER)   # tier 0 = fully low
	var pooled := clampf(water_at(c.x, c.y) / WATER_VIS_MAX, 0.0, 1.0)
	return clampf(low * 0.6 + pooled * 0.4, 0.0, 1.0)

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"elevation": elevation.duplicate(),
		"water": water.duplicate(),
		"trench": trench.duplicate(),
	}

func load_save_data(data: Dictionary) -> void:
	var e = data.get("elevation", [])
	var w = data.get("water", [])
	var t = data.get("trench", [])
	if e is Array and (e as Array).size() == _count():
		elevation = (e as Array).duplicate()
	if w is Array and (w as Array).size() == _count():
		water = (w as Array).duplicate()
		_soak()                   # saves from the wetter days drain
	if t is Array and (t as Array).size() == _count():
		trench = (t as Array).duplicate()
	if elevation.is_empty():
		_build_default()
	elif trench.size() != _count():
		trench.resize(_count())   # older save without trenches
	changed.emit()
