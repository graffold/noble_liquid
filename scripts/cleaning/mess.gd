# mess.gd — A floor mess the player must clean.
#
# Made by brewing activities (grain-out, boil-over, knock-out, spills, etc.).
# A mess has a SOLIDITY (0 = watery, 1 = caked solid) that drives how long it
# takes to clean, and a KIND that picks the tool automatically:
#   LIQUID → garden hose,  SOLID → broom (malt/hops/grain).
# Messes dry out and cake over time (age) → slower to clean, and organic ones
# left near an active fermentor can infect the beer (handled by MessManager).
extends Node2D
class_name Mess

enum Kind { LIQUID, SOLID }

# ── Identity / state ─────────────────────────────────────────────────────────
var kind: int        = Kind.LIQUID
var solidity: float  = 0.3        # 0 watery … 1 caked. Drives clean time.
var size: float      = 1.0        # ~0.5 small … 2.0 big
var age_days: int    = 0
var infectious: bool = true       # organic spills can infect; pure dust less so
var label: String    = "Spill"
var clean_progress: float = 0.0
## Persistence handle — assigned by MessManager so a mess survives save/load and
## scene changes (see MessManager._saved_messes). -1 = not yet tracked.
var record_id: int = -1
## Which building this mess lives in (tagged at spawn, so its record stays correct
## even while a scene is tearing down). Set by MessManager.
var building: String = ""
## Game hour (total) when the mess was made — growth is measured from here so a
## mess keeps worsening even while its scene is unloaded (you left the building).
var spawn_total_hour: int = 0
## Original size/solidity the growth curve starts from.
var base_size: float = 1.0
var base_solidity: float = 0.3

# Set by MessManager while the player hoses this mess: draws the water jet pushing it
# toward the nearest drain (hose_dir = unit vector toward that drain).
var being_hosed: bool = false
var hose_dir: Vector2 = Vector2.ZERO

# ── Tuning ───────────────────────────────────────────────────────────────────
const BASE_CLEAN_SEC: float  = 2.5    # small fresh liquid mess
const SOLID_CLEAN_MULT: float = 4.0   # a fully-solid mess takes this much longer
const AGE_CLEAN_MULT: float  = 0.5    # each day adds this fraction to clean time
const AGE_SOLIDIFY: float     = 0.12  # solidity gained per day as it dries

# ── Growth over elapsed game-time ──────────────────────────────────────────
# A neglected mess spreads + cakes the longer it sits, so the player can SEE it
# getting bad — and it keeps worsening off-screen (measured from spawn_total_hour)
# so leaving the building doesn't pause the rot.
const GROWTH_FULL_HOURS: float = 48.0   # hours to reach full spread/cake
const SIZE_GROWTH_MAX: float   = 1.8    # grows up to 1.8× its original size
const SOLIDIFY_GROWTH: float   = 0.70   # cakes up to +0.70 solidity

func setup(p_kind: int, p_solidity: float, p_size: float, p_label: String,
		p_infectious: bool = true) -> void:
	kind       = p_kind
	solidity   = clampf(p_solidity, 0.0, 1.0)
	size       = maxf(p_size, 0.3)
	label      = p_label
	infectious = p_infectious
	# Remember where growth starts from (MessManager sets spawn_total_hour + then
	# calls update_growth so a restored mess reflects its accrued rot immediately).
	base_size     = size
	base_solidity = solidity
	# Draw order is handled by MessManager (placed just above the floor, under
	# equipment/player) — don't push z below the opaque floor or it'd be hidden.
	queue_redraw()

## Recompute size / solidity / age from elapsed game-time since spawn. Called by
## MessManager both while the mess is live (visible creep) and on restore (so a
## mess you left behind reappears bigger and more caked).
func update_growth(now_total_hour: int) -> void:
	var elapsed_h: float = maxf(float(now_total_hour - spawn_total_hour), 0.0)
	age_days = int(elapsed_h / 24.0)
	var f: float = clampf(elapsed_h / GROWTH_FULL_HOURS, 0.0, 1.0)
	size     = base_size * lerpf(1.0, SIZE_GROWTH_MAX, f)
	solidity = clampf(base_solidity + SOLIDIFY_GROWTH * f, 0.0, 1.0)
	queue_redraw()

## Seconds of held-Q cleaning needed to fully remove this mess.
func clean_time() -> float:
	var t: float = BASE_CLEAN_SEC * size
	t *= 1.0 + solidity * (SOLID_CLEAN_MULT - 1.0)
	t *= 1.0 + float(age_days) * AGE_CLEAN_MULT
	return maxf(t, 0.4)

## Everything is hosed now (water washes solids toward the drain too).
func tool_name() -> String:
	return "hose"

## Advance cleaning by delta seconds. Returns true once fully cleaned.
func apply_clean(delta: float) -> bool:
	clean_progress += delta
	queue_redraw()
	return clean_progress >= clean_time()

## Called once per game day: dries out (harder to clean).
func age_one_day() -> void:
	age_days += 1
	solidity = minf(solidity + AGE_SOLIDIFY, 1.0)
	queue_redraw()

# ── Visual ───────────────────────────────────────────────────────────────────

func _draw() -> void:
	# Shrink as it's cleaned, so you can see progress eat away at it.
	var frac: float = clampf(clean_progress / clean_time(), 0.0, 1.0)
	var r: float = 18.0 * size * lerpf(1.0, 0.18, frac)
	if kind == Kind.SOLID:
		# A grainy pile — a cluster of small tan/brown blobs.
		var base := Color(0.62, 0.48, 0.26).lerp(Color(0.42, 0.32, 0.18), solidity)
		var pts := [Vector2(0, 0), Vector2(-r * 0.5, r * 0.2), Vector2(r * 0.5, r * 0.15),
			Vector2(-r * 0.2, -r * 0.4), Vector2(r * 0.3, -r * 0.3)]
		for p in pts:
			draw_circle(p, r * 0.55, base)
		for i in range(int(8 * size)):
			var a := randf() * TAU
			var rr := randf() * r
			draw_circle(Vector2(cos(a), sin(a)) * rr, 1.5, base.darkened(0.25))
	else:
		# A wet puddle — overlapping translucent dark blobs.
		var wet := Color(0.20, 0.14, 0.08, 0.55).lerp(Color(0.30, 0.26, 0.12, 0.7), solidity)
		draw_circle(Vector2.ZERO, r, wet)
		draw_circle(Vector2(r * 0.6, r * 0.2), r * 0.6, wet)
		draw_circle(Vector2(-r * 0.5, r * 0.3), r * 0.5, wet)
		# a faint sheen highlight
		draw_circle(Vector2(-r * 0.2, -r * 0.2), r * 0.25, Color(0.9, 0.9, 1.0, 0.10))

	# Water jet pushing the mess toward the nearest drain while being hosed.
	if being_hosed and hose_dir != Vector2.ZERO:
		var phase: float = fmod(float(Time.get_ticks_msec()) / 220.0, 1.0)
		var perp: Vector2 = Vector2(-hose_dir.y, hose_dir.x)
		var jetlen: float = r * 1.8 + 12.0
		for i in range(3):
			var off: Vector2 = perp * (float(i - 1) * 7.0)
			var start: Vector2 = off - hose_dir * (r + 6.0)
			var tip: Vector2 = start + hose_dir * (jetlen * phase + r)
			draw_line(start, tip, Color(0.55, 0.8, 1.0, 0.55), 2.0)
			draw_circle(tip, 2.4, Color(0.75, 0.92, 1.0, 0.85))

	# Cleaning progress bar (only while being cleaned).
	if clean_progress > 0.0:
		var bw: float = 30.0
		var by: float = -r - 8.0
		draw_rect(Rect2(-bw * 0.5, by, bw, 4.0), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-bw * 0.5, by, bw * frac, 4.0), Color(0.4, 0.85, 0.95))
