# forest_state.gd — Autoload "ForestState".
#
# Tracks per-node forest state that must survive leaving the scene / sleeping:
# which trees are felled (stumps) and when they'll regrow, plus a single
# canopy_density value that thins as trees are felled and slowly regenerates.
# Undergrowth forage spots and rubber taps are cosmetic-scale and don't need
# persistence, so they're not tracked here (see forage_node.gd / rubber_tree_node.gd).
extends Node

signal canopy_changed
signal ground_changed   # a crossing built / a log rotted / brambles cleared (ForestGround)

const CANOPY_LOSS_PER_FELL: float = 0.05
const CANOPY_REGEN_PER_DAY: float = 0.01

# Employee automation (see _try_auto_forest() below): weighted species mix,
# matching forest_scene_controller.gd's own TREE_SPECIES so an off-screen
# chopping day pulls the same kind of wood a player would find walking the
# grove — without needing the forest scene loaded at all.
const AUTO_TREE_SPECIES: Array = [
	{"w": 40, "yield_var": "oak_wood",    "hits": 3, "yield_per_hit": 2, "fell_bonus": 6},
	{"w": 32, "yield_var": "cherry_wood", "hits": 3, "yield_per_hit": 2, "fell_bonus": 6},
	{"w": 28, "yield_var": "cork_wood",   "hits": 2, "yield_per_hit": 2, "fell_bonus": 4},
]
const AUTO_TREES_PER_DAY: int = 3        # a rough "day's work" worth of felling
const AUTO_CANOPY_LOSS: float = 0.03     # softer than a full day of player chopping many trees

var canopy_density: float = 1.0     # 0..1, thins as trees are felled

# node_id -> { "day_felled": int, "regrow_days": int }
var _felled: Dictionary = {}

## Deterministic seed for the procedurally-scattered grove (see
## scripts/forest/forest_scene_controller.gd) — same pattern as
## CaveState._seed: rolled once on first use, then SAVED so the exact same
## tree/forage layout regenerates every time the forest scene loads (felled/
## regrow state is keyed by node_id, which is derived from generation order,
## so the layout itself must stay stable across reloads).
var _seed: int = 0

func _ready() -> void:
	if _seed == 0:
		_seed = randi()

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

## True if the tree at `node_id` is currently a stump (not yet regrown).
## Self-heals: once regrow_days have passed, the stump entry is cleared here —
## and (step 2) a SAPLING comes up in its place: squirrels plant acorns, so a
## cut tree grows back from nothing unless you dig the stump and keep it clear.
func is_felled(node_id: String) -> bool:
	if not _felled.has(node_id):
		return false
	var info: Dictionary = _felled[node_id]
	var regrow_days := int(info.get("regrow_days", 3))
	if _today() - int(info.get("day_felled", 0)) >= regrow_days:
		born[node_id] = int(info.get("day_felled", 0)) + regrow_days
		_felled.erase(node_id)
		return false
	return true

func fell(node_id: String, regrow_days: int = STUMP_DAYS, pos: Vector2 = Vector2.INF) -> void:
	_felled[node_id] = { "day_felled": _today(), "regrow_days": regrow_days }
	canopy_density = clampf(canopy_density - CANOPY_LOSS_PER_FELL, 0.0, 1.0)
	if pos != Vector2.INF:
		fell_log.append({"day": _today(), "x": pos.x, "y": pos.y})
		_trim_fell_log()
		ForestGround.refresh_erosion(self)
		ground_changed.emit()
	canopy_changed.emit()

# ─── Tree life (step 2, 12-02): sapling → young → mature → old ───────────────
# Every tree has an age. The forest you walk into is a mix (more old trees in the
# old-growth stand); everything keeps ageing day by day. Young trees give little
# wood; old trees take longer to fell but give the most, plus long straight beams.
# Old growth takes years to come back, so it's worth leaving some.
enum Stage { SAPLING, YOUNG, MATURE, OLD }
const STAGE_NAMES := ["Sapling", "Young", "Mature", "Old"]
const SAPLING_DAYS := 28          # a month as a sapling (can't be cut)
const YOUNG_DAYS := 112           # young until ~4 months
const OLD_DAYS := 448             # old from ~16 months (4 seasons × 4 months … a long while)
const STUMP_DAYS := 10            # a stump sprouts again (acorns) after this
const DUG_DAYS := 45              # a dug-out stump spot stays bare this long …
                                  # … and for good while you keep walking it (TreeNode)
const DIG_MINUTES := 40.0
const DIG_WOOD := 2               # root wood from digging a stump

## node_id → the day a tree came back as a sapling (only trees that regrew).
var born: Dictionary = {}

## Day-0 age of a generated tree: a stable mix per id. `old_stand` = it's in the
## old-growth zone (mostly old trees there).
static func initial_age(node_id: String, old_stand: bool) -> int:
	var h := float(abs(hash(node_id + "#age")) % 10000) / 10000.0
	var h2 := float(abs(hash(node_id + "#age2")) % 10000) / 10000.0
	if old_stand:
		return int(lerpf(OLD_DAYS + 20, OLD_DAYS * 3, h2)) if h < 0.75 else int(lerpf(YOUNG_DAYS + 10, OLD_DAYS - 20, h2))
	if h < 0.03:
		return int(lerpf(4, SAPLING_DAYS - 2, h2))
	if h < 0.12:
		return int(lerpf(SAPLING_DAYS + 5, YOUNG_DAYS - 5, h2))
	if h < 0.72:
		return int(lerpf(YOUNG_DAYS + 5, OLD_DAYS - 5, h2))
	return int(lerpf(OLD_DAYS + 5, OLD_DAYS * 2.5, h2))

func tree_age(node_id: String, old_stand: bool = false) -> int:
	if born.has(node_id):
		return maxi(_today() - int(born[node_id]), 0)
	return initial_age(node_id, old_stand) + _today()

static func stage_for_age(age: int) -> int:
	if age < SAPLING_DAYS:
		return Stage.SAPLING
	if age < YOUNG_DAYS:
		return Stage.YOUNG
	if age < OLD_DAYS:
		return Stage.MATURE
	return Stage.OLD

func tree_stage(node_id: String, old_stand: bool = false) -> int:
	return stage_for_age(tree_age(node_id, old_stand))

## Dig the stump out: no sapling for DUG_DAYS (longer while the spot is walked).
func dig_stump(node_id: String) -> void:
	if not _felled.has(node_id):
		return
	_felled[node_id] = {"day_felled": _today(), "regrow_days": DUG_DAYS, "dug": true}

func is_dug(node_id: String) -> bool:
	return _felled.has(node_id) and bool((_felled[node_id] as Dictionary).get("dug", false))

## A dug spot that's walked (a worn track over it) stays bare: restart its clock.
func keep_clear(node_id: String) -> void:
	if is_dug(node_id):
		_felled[node_id]["day_felled"] = _today()

# ─── Clear-cutting costs (step 2) ────────────────────────────────────────────
# Fell a lot in one patch and the bare ground goes to mud (ForestGround); fell a
# lot upstream of a spring and the mud washes in — the spring runs cloudy and you
# can't fill the brewery's tanks from it until it settles.
const MUD_RADIUS := 240.0         # 3+ trees down within this, inside MUD_WINDOW days → mud
const MUD_TREES := 3
const MUD_WINDOW := 30
const SILT_RADIUS := 750.0        # 8+ trees down this near a spring in SILT_WINDOW days …
const SILT_TREES := 8
const SILT_WINDOW := 21
const SILT_CLEAR_DAYS := 14       # … and it runs cloudy until this long after the last one
const FELL_LOG_DAYS := 60
var fell_log: Array = []          # [{day, x, y}]

func _trim_fell_log() -> void:
	var today := _today()
	var keep: Array = []
	for e in fell_log:
		if today - int(e.day) <= FELL_LOG_DAYS:
			keep.append(e)
	fell_log = keep

## Recent fells near p (within r px, within `window` days).
func fells_near(p: Vector2, r: float, window: int) -> Array:
	var out: Array = []
	var today := _today()
	for e in fell_log:
		if today - int(e.day) <= window and Vector2(float(e.x), float(e.y)).distance_to(p) <= r:
			out.append(e)
	return out

## Days until spring `water` runs clear again (0 = it's clear).
func spring_cloudy_days(water: String) -> int:
	if not Trails.SPRINGS.has(water):
		return 0
	var p: Vector2 = Trails.SPRINGS[water].pos
	var near := fells_near(p, SILT_RADIUS, FELL_LOG_DAYS)
	if near.size() < SILT_TREES:
		return 0
	near.sort_custom(func(a, b): return int(a.day) < int(b.day))
	# the latest run of SILT_TREES fells inside one SILT_WINDOW
	var today := _today()
	for i in range(near.size() - 1, SILT_TREES - 2, -1):
		var first: Dictionary = near[i - SILT_TREES + 1]
		var last: Dictionary = near[i]
		if int(last.day) - int(first.day) <= SILT_WINDOW:
			return maxi(int(last.day) + SILT_CLEAR_DAYS - today, 0)
	return 0

## "" if the spring is clear, else why you can't fill from it.
func spring_cloudy_reason(water: String) -> String:
	var d := spring_cloudy_days(water)
	if d <= 0:
		return ""
	return "%s is running cloudy — mud off the clear-cut upstream. It'll settle in %d day%s." % [
			str(Trails.SPRINGS[water].name), d, "" if d == 1 else "s"]

# ─── Day roll (driven by end_day_hud sleep path, like MaltHouseState) ────────
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	canopy_density = clampf(canopy_density + CANOPY_REGEN_PER_DAY, 0.0, 1.0)
	canopy_changed.emit()
	ForestGround.day_tick(self)   # logs over the creek rot, cleared brambles grow back
	_trim_fell_log()
	ForestGround.refresh_erosion(self)   # clear-cut mud dries out after a while
	_try_auto_forest()


# ─── Employee automation (the Planner's FOREST day + "trades" focus) ────────
## Checked once each morning: if today's WeeklyPlan focus is FOREST and
## someone's weekly focus is "trades", that employee spends the day chopping
## wood off-screen — same "planned, not enforced" philosophy as auto-brew/
## auto-farm. This is a "black box" day like auto-brew's (see
## BrewhouseManager.start_auto_brew()): it skips the real tree/stump/swing
## simulation entirely — no specific tree is felled or marked as a stump —
## and just banks logs plus a little canopy thinning, the way a real felling
## day would.
func _try_auto_forest() -> void:
	var wp = get_node_or_null("/root/WeeklyPlan")
	var tm = get_node_or_null("/root/TimeManager")
	var sr = get_node_or_null("/root/StaffRoster")
	if wp == null or tm == null or sr == null:
		return
	if not wp.is_forest_day(tm.total_day_count()):
		return
	var forester_id: String = _find_auto_forester(sr, wp)
	if forester_id == "":
		return
	_run_auto_forest_day(forester_id)


## The trades-focused employee to credit today's chopping to (lead preferred,
## same tie-break as BrewhouseManager._find_auto_brewer()). "" if nobody's on
## trades duty this week.
func _find_auto_forester(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "trades":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)


## Banks a day's worth of off-screen chopping to CraftingInventory, scaled by
## `employee_id`'s "foresting" skill (LearningSystem.skill_roll() — the same
## skill-narrows-the-spread stand-in already used for auto-brew), and grows
## that skill a little from the day's work.
func _run_auto_forest_day(employee_id: String) -> void:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return
	var ls = get_node_or_null("/root/LearningSystem")
	var roll: float = ls.skill_roll("foresting", employee_id) if ls else 0.5
	for i in range(AUTO_TREES_PER_DAY):
		var species: Dictionary = _pick_weighted_species()
		var per_tree: int = int(species.get("hits", 3)) * int(species.get("yield_per_hit", 2)) \
				+ int(species.get("fell_bonus", 6))
		var amount: int = int(round(per_tree * lerpf(0.6, 1.3, roll)))
		inv.add(String(species.get("yield_var", "oak_wood")), amount)
	canopy_density = clampf(canopy_density - AUTO_CANOPY_LOSS, 0.0, 1.0)
	canopy_changed.emit()
	if ls:
		ls.add_practice("foresting", 2.5, employee_id, roll)


## Weighted pick, boosted by any priority the player has set on a species
## (see ResourcePriority) — e.g. marking Cork "High" makes it turn up in more
## of the day's felling without making Oak/Cherry impossible to get.
func _pick_weighted_species() -> Dictionary:
	var rp = get_node_or_null("/root/ResourcePriority")
	var total := 0.0
	for p in AUTO_TREE_SPECIES:
		total += _species_weight(p, rp)
	var r := randf() * total
	var acc := 0.0
	for p in AUTO_TREE_SPECIES:
		acc += _species_weight(p, rp)
		if r <= acc:
			return p
	return AUTO_TREE_SPECIES[AUTO_TREE_SPECIES.size() - 1]


func _species_weight(species: Dictionary, rp: Node) -> float:
	var mult: float = rp.weight_mult(String(species.get("yield_var", ""))) if rp else 1.0
	return float(species.get("w", 1)) * mult

## Public accessor for the scene controller — regenerates the grove layout.
func grove_seed() -> int:
	if _seed == 0:
		_seed = randi()
	return _seed

# ─── Fruit patches (user 11-26) ───────────────────────────────────────────────
# Wild fruit trees / bushes (FruitDB "forest") fruit only in their season, and
# you pick a QUARTER of the crop at a time. Each patch remembers its crop for
# the season it last fruited:
#   • leave the last ¼ → next fruiting season it's back to a FULL crop, and
#     SPROUT_CHANCE it seeds a new patch nearby (the forest spreads);
#   • strip it bare → next season only HALF a crop (STRIP_MULT); strip it again
#     and it stays thin. Stripping beside a trail gets noticed (trail_strips) —
#     hikers talk, no fine.
# A patch untouched for over a year has recovered: full crop again.
const SPROUT_CHANCE := 0.25
const STRIP_MULT := 0.5
const MAX_SPROUTS := 40

## node id → {k: season key it last fruited, max: lbs that season, left: lbs left,
##            stripped: bool (stripped bare that season)}
var patches: Dictionary = {}
## new patches the forest grew: [{fruit, x, y, born}] (born = season key; fruits from the next one)
var sprouts: Array = []
var trail_strips: int = 0

func _patch_for(id: String, fruit: String, season_key: int) -> Dictionary:
	var full := FruitDB.full_lbs(fruit)
	var p: Dictionary = patches.get(id, {})
	if p.is_empty():
		p = {"k": season_key, "max": full, "left": full, "stripped": false}
		patches[id] = p
	elif int(p.k) != season_key:
		# a new fruiting season: how did you leave it last time?
		var mx := full
		if bool(p.get("stripped", false)) and season_key - int(p.k) <= 4:
			mx = full * STRIP_MULT
		p.k = season_key
		p.max = mx
		p.left = mx
		p.stripped = false
	return p

## lbs on the patch right now (0 out of season)
func patch_left(id: String, fruit: String, season_key: int, season: int) -> float:
	if not FruitDB.in_season(fruit, season):
		return 0.0
	return float(_patch_for(id, fruit, season_key).left)

func patch_max(id: String, fruit: String, season_key: int) -> float:
	return float(_patch_for(id, fruit, season_key).max)

## One pick's worth: a quarter of a FULL crop (or what's left).
static func quarter_lbs(fruit: String) -> float:
	return FruitDB.full_lbs(fruit) * 0.25

## Take `lbs` off the patch. Returns {taken, stripped, sprout_rolled}.
func take_from_patch(id: String, fruit: String, season_key: int, lbs: float) -> Dictionary:
	var p := _patch_for(id, fruit, season_key)
	var t: float = minf(lbs, float(p.left))
	p.left = float(p.left) - t
	var stripped := float(p.left) < 0.5
	if stripped:
		p.left = 0.0
		p.stripped = true
	return {"taken": t, "stripped": stripped}

## Called when a patch first comes into a new season with the last ¼ left last
## time: maybe it seeded a sprout. The scene asks once per patch per season.
func maybe_sprout(id: String, fruit: String, pos: Vector2, season_key: int, roll: float) -> bool:
	var p: Dictionary = patches.get(id, {})
	if p.is_empty() or int(p.k) == season_key or bool(p.get("stripped", false)):
		return false
	if int(p.get("sprout_k", -1)) == season_key or sprouts.size() >= MAX_SPROUTS:
		return false
	p["sprout_k"] = season_key
	if roll >= SPROUT_CHANCE:
		return false
	var a := roll / SPROUT_CHANCE * TAU
	var at := pos + Vector2.from_angle(a) * 95.0
	sprouts.append({"fruit": fruit, "x": at.x, "y": at.y, "born": season_key})
	return true

func note_trail_strip() -> void:
	trail_strips += 1

# ─── Wild volunteer saplings (user 11-27) ─────────────────────────────────────
# Greenhouse fruit that came up wild (FruitDB.VOLUNTEERS). Alive spring–fall,
# killed by winter frost; a new one comes up at the same spot next spring. Dig
# one up → a sapling item for a greenhouse bed; the spot's empty till next year.
## node id → year it was dug up
var dug_volunteers: Dictionary = {}

## ForestGround (12-02): crossings you built or felled ({kind, x, y, tx, ty, hw,
## creek, day}) and bramble cells you cleared ("cx,cy" → the day).
var crossings: Array = []
var cleared: Dictionary = {}

func volunteer_dug(id: String, year: int) -> bool:
	return int(dug_volunteers.get(id, -999)) == year

func dig_volunteer(id: String, year: int) -> void:
	dug_volunteers[id] = year

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "canopy_density": canopy_density, "felled": _felled.duplicate(true), "seed": _seed,
			"patches": patches.duplicate(true), "sprouts": sprouts.duplicate(true), "trail_strips": trail_strips,
			"dug_volunteers": dug_volunteers.duplicate(), "crossings": crossings.duplicate(true), "cleared": cleared.duplicate(),
			"born": born.duplicate(), "fell_log": fell_log.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	canopy_density = float(data.get("canopy_density", 1.0))
	_felled = (data.get("felled", {}) as Dictionary).duplicate(true)
	_seed = int(data.get("seed", 0))
	patches = (data.get("patches", {}) as Dictionary).duplicate(true)
	sprouts = (data.get("sprouts", []) as Array).duplicate(true)
	trail_strips = int(data.get("trail_strips", 0))
	dug_volunteers = (data.get("dug_volunteers", {}) as Dictionary).duplicate()
	crossings = (data.get("crossings", []) as Array).duplicate(true)
	cleared = (data.get("cleared", {}) as Dictionary).duplicate()
	born = (data.get("born", {}) as Dictionary).duplicate()
	fell_log = (data.get("fell_log", []) as Array).duplicate(true)
	ForestGround.refresh_erosion(self)
	ForestGround.refresh_crossings()
