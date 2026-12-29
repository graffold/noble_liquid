# moonshine_state.gd — Autoload "MoonshineState" (class_name Moonshine).
#
# The hidden still in the forest (design: "Forest & Moonshine Plan").
# This one is ILLEGAL. The legal distillery (Distillery, distillery_state.gd) extends it: the same mash,
# stills and cuts, with its own rules for grain, water, heat and selling. The two never share a jar.
#
# THE BATCH
#   1. MASH (mash minigame at the still): a mash bill of (see INGREDIENTS)
#        corn, barley, wheat, rye — raw farm grain (IngredientInventory.raw_grain_lbs)
#        sugar beets — farm crop (raw_grain_lbs["sugar_beet"]) — already sugar, no conversion
#        potatoes  — forest forage (CraftingInventory "potatoes") — starch, ~15% sugar
#      Starch (grain, potatoes) needs malt to convert: INGREDIENTS[].malt lb of
#      OFF-BOOKS malt per lb (skimmed barley malted off the books, or malt-house
#      shrink) — never the brewery's 2-row. The mash score (cook ~190°F, convert ~150°F, cool to 80°F) decides how
#      much of that starch turns to sugar. Beet sugar doesn't care.
#   2. FERMENT overnight (load-and-wait, like the malt house).
#   Not sure of a recipe? A TEST RUN is a tenth of it in a little 5-gallon still:
#      hardly any smoke, one jar to taste, and the notebook learns where its hearts fall.
#   3. RUN THE STILL with one charred wood (charring pit) as fuel, and make the
#      CUTS while jarring (cuts minigame): keeping more heads + tails = more jars,
#      lower quality. Jars land by star (1–5).
#
# SUSPICION (0–100): running the still makes smoke (+8 by day, +3 at night),
# cutting trees near the still loses cover (+5 each). A quiet day with the still
# cold lets it fall (−4). At 70 Theo warns you; at 100 the agent's coming (see The agent).
#
# SELLING: a shady buyer meets you at the still on Fridays + Saturdays and takes
# up to BUYER_JARS_PER_DAY jars a day. Once he trusts you: special requests, and the drop-off stump.
class_name Moonshine
extends Node

signal changed
signal suspicion_maxed

## Where the still is hidden in the forest scene (forest_scene_controller.gd).
const STILL_POS := Vector2(1650.0, 5250.0)   # inside the farm trail's bend near the start (user 11-21)
const STILL_CLEAR_RADIUS := 220.0       # trees/forage near it are cleared away
const COVER_RADIUS := 420.0             # cutting trees inside this ring hurts cover

# ── Cave water (user 11-21) ──────────────────────────────────────────────────
# The cave's secret limestone spring (CaveState.SPRING_CELL, Deepstone Dark) has
# an old iron pipe running to a BACK EXIT that comes out right here beside the
# still. The exit is a two-way door (cave ↔ still) that only exists once the
# spring is found — haul things to the still through the cave, no forest path
# for hikers or the ranger to follow.
const CAVE_EXIT_POS := Vector2(1780.0, 5120.0)
const CAVE_EXIT_SPAWN_OFFSET := Vector2(0.0, 85.0)   # where you land coming OUT of the cave
## The VALLEY (user 11-25): a ring of high rocks round the still. The only way
## in is the cave's back exit — except one gap on the west side choked with
## old-growth brush, which the player can clear ("expand") into a forest path.
const VALLEY_RADIUS := 320.0            # a small, tight valley (user 11-25: "much smaller")
const VALLEY_ROCK_R := 50.0             # each boulder's collision radius
const VALLEY_GAP_ANGLE := PI            # the choked gap faces west, toward the forest entrance
const VALLEY_GAP_HALF := 0.23           # radians each side of the gap's centre (~150 px wide)

static func valley_gap_pos() -> Vector2:
	return STILL_POS + Vector2(cos(VALLEY_GAP_ANGLE), sin(VALLEY_GAP_ANGLE)) * VALLEY_RADIUS
## Hooking the old cave pipe up to the still: a few ft of new pipe + an hour.
## No one knows the water's there, so it adds NO suspicion.
const CAVE_WATER_PIPE := 4
const CAVE_WATER_MINUTES := 60.0
## Limestone water is bourbon-country water: whiskeys run with it grade better.
const CAVE_WATER_BONUS := 12.0          # quality points (0–100 scale) before the star
const CAVE_WATER_STYLES: Array = ["bourbon", "corn_whiskey", "rye_whiskey", "wheat_whiskey", "malt_whiskey"]

## Quart jars from each lb of sugar (≈ a 10% wash run at ~55% ABV).
const JARS_PER_SUGAR_LB := 0.4
const FERMENT_HOURS := 8.0            # and never before the next day
const FUEL_ITEM := "charred_wood"
const JAR_ITEM := "mason_jar"          # empty quart jars, used up by runs (user 11-26)
const JUG_ITEM := "glass_jug"         # gallon glass jugs (user 11-30): 4 quarts each
const JUG_QUARTS := 4
const LEGACY_JARS := 24               # saves from before jars were needed get a crate
const POTATO_ITEM := "potatoes"
## Feed Co-op corn (computer Supplies tab).
const CORN_SACK_LBS := 50.0
const CORN_SACK_PRICE := 18.0

const SUS_SMOKE_DAY := 8.0
const SUS_SMOKE_NIGHT := 3.0
const SUS_TEST_RUN := 1.0
const SUS_TREE_NEAR := 5.0
const SUS_QUIET_DAY := -4.0
const SUS_MAX := 100.0

const BUYER_DAYS := [4, 5]               # TimeManager.day_of_week(): Fri, Sat
const BUYER_JARS_PER_DAY := 12
## Jars sold to him in all → jars he'll take a day. He finds more customers as he gets to know your stuff.
const BUYER_STEPS := {0: BUYER_JARS_PER_DAY, 60: 18, 150: 24, 300: 36}
const JAR_BASE_PRICE := 22.0             # 3★ jar; ±20% per star

## The wash in the fermenter: {} = empty, else
## { sugar_lbs, day_started, bill: {corn, beet, potato}, mash_score }
var wash: Dictionary = {}
## The test still's jug, beside the big fermenter: {} or { bill (the FULL recipe), recipe, water_gal, day_started, spirit_gal }
var test_wash: Dictionary = {}
## What the notebook knows: recipe_key(bill) → { bill, recipe, water_gal, hearts_start, runs, star, style, day }
var recipe_notes: Dictionary = {}
## Jars on hand by star: { "1".."5": count }
var jars: Dictionary = {}   # "style|star" → count, e.g. "bourbon|4": 6
var jar_flavors: Dictionary = {}   # the same keys → flavor, only for lots that differ from their style
var suspicion: float = 0.0
## The agent. SAVED.
var agent_day: int = -1              # the day he's coming, -1 = he isn't
var strikes: int = 0                 # times he's caught you lately
var last_strike_day: int = -1
var theo_warned: bool = false        # already said it, until things cool down
var jars_hidden: bool = false        # carried into the cave until he's been
var agent_note: String = ""          # what he found last time, for the still's menu
var last_run_day: int = -99
var sold_day: int = -1
var sold_today: int = 0
var sold_total: int = 0
## Hollis's special request: {} or { style, star, n, pay (the lot), due }. SAVED.
var request: Dictionary = {}
var next_request_day: int = -1
var requests_done: int = 0
## Jars in the drop-off stump: { n, pay, day }; and cash he's left there. SAVED.
var drop: Dictionary = {}
var drop_cash: float = 0.0
## The still on the fire, the ones you own, and the thumper (StillTypes). SAVED.
var still_id: String = StillTypes.FIRST
var stills_owned: Array = [StillTypes.FIRST]
var thumper_owned: bool = false
var thumper_on: bool = false
var total_jars_made: int = 0
var runs_done: int = 0                # SAVED — still runs made (the notebook gets sharper, user 11-30)
var fill_jugs: bool = true            # SAVED — run into gallon jugs first (then jars)
## Recent reasons suspicion moved: [{day, amount, why}] (newest last, 8 kept)
var suspicion_log: Array = []
## The cave's limestone spring is piped to the still (SAVED).
var cave_water_piped: bool = false
var theo_pipe_used: bool = false     # SAVED — Theo's set-aside hookup pipe went in (user 11-27)
## The mythical still (user 11-25): an old still in a rock-ringed VALLEY you can
## only reach through the cave's back exit. You FIND it (walk up to it), FIX it
## (STILL_FIX_PRICE), and the cave water needs a battery PUMP at the spring
## (no sun underground → no solar). Clearing the choked gap in the rocks
## ("expanding") opens a forest path into the valley — hikers can find it.
var still_found: bool = false        # SAVED
var still_fixed: bool = false        # SAVED
var valley_opened: bool = false      # SAVED — the forest path into the valley is cleared
var cave_pump: bool = false          # SAVED — a battery pump sits at the cave spring
var cave_pump_charge: float = 0.0    # SAVED — % battery
## The OG's hand pump at the spring (user 11-26): fix it (gaskets), then work the
## handle to fill the still's header tank. A mash takes one tankful, a run one
## more (worm cooling). A battery pump at the spring does it for you.
var hand_pump_fixed: bool = false    # SAVED
var still_water: int = 0             # SAVED — tankfuls waiting in the header tank (0..TANK_FILLS)
const HAND_PUMP_GASKETS := 2
const HAND_PUMP_FIX_MINUTES := 30.0
const HAND_PUMP_MINUTES := 40.0      # per tankful, working the handle
const TANK_FILLS := 2

const STILL_FIX_PRICE := 900.0
const STILL_FIX_MINUTES := 180.0
const CAVE_PUMP_MINUTES := 45.0
const CAVE_PUMP_DRAIN_MASH := 15.0   # % battery a mash-in pumps (the mash is mostly water)
const CAVE_PUMP_DRAIN_RUN := 10.0    # % battery a run pumps (cooling water through the worm)
const VALLEY_CLEAR_MINUTES := 240.0
const VALLEY_CLEAR_WOOD := 8         # oak from the brush you clear
const SUS_OPEN_PATH_DAY := 2.0       # every day, someone might wander up the cleared path

# ── The still itself ─────────────────────────────────────────────────────────

func _spend(m: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(m)

func _notify(event: String) -> void:
	var lr = get_node_or_null("/root/LessonRunner")
	if lr and lr.has_method("notify"):
		lr.notify(event, {})

## Theo's still lessons (user 11-25): the reveal once the cave spring is found,
## the how-to once the still is fixed. Called when the spring is found, when the
## still is fixed, and whenever the cave / forest loads (so a save that cut a
## lesson short picks it up again — its steps skip what's already done).
## Returns the lesson id it started ("" = none).
func maybe_start_theo() -> String:
	var lr = get_node_or_null("/root/LessonRunner")
	if lr == null or lr.is_running() or not cave_spring_found():
		return ""
	var id := ""
	if not lr.completed.has("theo_mythical_still"):
		id = "theo_mythical_still"
	elif still_fixed and not lr.completed.has("theo_still_howto"):
		id = "theo_still_howto"
	if id != "":
		lr.start_lesson(id)
	return id

## The player walked up to the old still for the first time.
func find_still() -> bool:
	if still_found:
		return false
	still_found = true
	_notify("still_found")
	changed.emit()
	return true

func fix_block_reason() -> String:
	if still_fixed:
		return "The still's already fixed."
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(STILL_FIX_PRICE):
		return "Fixing the still costs $%d (new copper, seals, a worm that doesn't leak)." % int(STILL_FIX_PRICE)
	return ""

func fix_still() -> String:
	var why := fix_block_reason()
	if why != "":
		return why
	var econ = get_node_or_null("/root/EconomyManager")
	if econ:
		econ.spend_money(STILL_FIX_PRICE)
	still_fixed = true
	still_found = true
	_spend(STILL_FIX_MINUTES)
	_notify("still_fixed")
	changed.emit()
	maybe_start_theo.call_deferred()
	return ""

# ── Which still's on the fire (StillTypes) ───────────────────────────────────

const STILL_SWAP_MINUTES := 60.0

func still() -> Dictionary:
	return StillTypes.get_still(still_id)

func has_thumper() -> bool:
	return thumper_on and bool(still().takes_thumper)

## Out in the open, with a permit? (Distillery says yes.)
func is_legal() -> bool:
	return false

## The stills you can have here.
func still_choices() -> Array:
	return StillTypes.STILLS.keys().filter(func(id): return not bool(StillTypes.STILLS[id].get("legal", false)))

func still_block_reason(id: String) -> String:
	if not still_fixed:
		return "Fix the old still first."
	if id == still_id:
		return "It's on the fire now."
	var t := StillTypes.get_still(id)
	if has_wash() and float(wash.get("water_gal", 0.0)) > float(t.gal) + 0.01:
		return "The wash you've got won't fit in it. Run that first."
	if id in stills_owned:
		return ""
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(float(t.price)):
		return "It costs $%d." % int(t.price)
	return ""

## Buy it if you haven't, and set it on the fire. The old one's kept for later.
func set_still(id: String) -> String:
	var why := still_block_reason(id)
	if why != "":
		return why
	if not id in stills_owned:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ:
			econ.spend_money(float(StillTypes.get_still(id).price))
		stills_owned.append(id)
	still_id = id
	_spend(STILL_SWAP_MINUTES)
	changed.emit()
	return ""

## Buy the thumper, or put it in and out of the line.
func toggle_thumper() -> String:
	if not still_fixed:
		return "Fix the old still first."
	if not bool(still().takes_thumper):
		return "The column does the thumper's job already."
	if not thumper_owned:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ and not econ.spend_money(StillTypes.THUMPER_PRICE):
			return "A thumper costs $%d." % int(StillTypes.THUMPER_PRICE)
		thumper_owned = true
	thumper_on = not thumper_on
	changed.emit()
	return ""

func pot_gal() -> float:
	return float(still().gal)

func fuel_per_run() -> int:
	return int(still().fuel)

## The heat for a run: what it says on the button, why there isn't any, and using it up.
func fuel_text() -> String:
	return "%d charred wood · %d on hand" % [fuel_per_run(), fuel_on_hand()]

func fuel_block_reason() -> String:
	return "You need %d charred wood to fire the still (charring pit)." % fuel_per_run() if fuel_on_hand() < fuel_per_run() else ""

func _burn_fuel() -> void:
	var c = _craft()
	if c:
		c.remove(FUEL_ITEM, fuel_per_run())

func run_minutes() -> float:
	return float(still().minutes) + (StillTypes.THUMPER_MINUTES if has_thumper() else 0.0)

func mash_minutes() -> float:
	return 60.0 * float(still().scale)

func smoke(night: bool) -> float:
	return roundf((SUS_SMOKE_NIGHT if night else SUS_SMOKE_DAY) * float(still().smoke))

## How much more (or less) of the alcohol this still gets back.
func yield_mult() -> float:
	return float(still().yield) * (StillTypes.THUMPER_YIELD if has_thumper() else 1.0)

func hearts_extra() -> float:
	return float(still().hearts) + (StillTypes.THUMPER_HEARTS if has_thumper() else 0.0)

func hearts_shift() -> float:
	return float(still().shift)

func flavor_mult() -> float:
	return float(still().flavor) * (StillTypes.THUMPER_FLAVOR if has_thumper() else 1.0)

## Where the notebook puts this recipe's hearts on the still in use (-1 = never made it).
func noted_hearts(bill: Dictionary) -> float:
	var n := note_for(bill)
	return float(n.hearts_start) + hearts_shift() if not n.is_empty() else -1.0

# ── The cave pump (battery — no sun underground) ─────────────────────────────

func cave_pump_price() -> float:
	return float((Trails.PUMPS["battery"] as Dictionary).price)

func cave_pump_block_reason() -> String:
	if cave_pump:
		return "There's already a pump at the spring."
	if not cave_water_piped:
		return "Hook up the cave pipe first."
	var ts_k = get_node_or_null("/root/TrailState")
	if ts_k and ts_k.pump_kits() > 0:
		return ""   # (12-11) a starter pump kit
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(cave_pump_price()):
		return "A battery pump costs $%d." % int(cave_pump_price())
	return ""

func install_cave_pump() -> String:
	var why := cave_pump_block_reason()
	if why != "":
		return why
	var inv_k = get_node_or_null("/root/CraftingInventory")
	if not (inv_k and inv_k.remove(Trails.PUMP_KIT_ITEM, 1)):
		var econ = get_node_or_null("/root/EconomyManager")
		if econ:
			econ.spend_money(cave_pump_price())
	cave_pump = true
	cave_pump_charge = 100.0
	_spend(CAVE_PUMP_MINUTES)
	_notify("cave_pump_installed")
	changed.emit()
	return ""

## A flat battery: a charged one from town, or charged off a trail spring's
## solar bank if you have one with spare charge.
func swap_cave_battery() -> String:
	if not cave_pump:
		return "No pump at the spring."
	var how := ""
	var ts = get_node_or_null("/root/TrailState")
	var donor: String = str(ts._solar_donor()) if ts and ts.has_method("_solar_donor") else ""
	if donor != "":
		ts.pumps[donor]["charge"] = float(ts.pumps[donor].charge) - Trails.SOLAR_SHARE
		ts.changed.emit()
		how = "charged off your solar bank"
	else:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ and not econ.spend_money(Trails.SWAP_PRICE):
			return "A charged battery costs $%d." % int(Trails.SWAP_PRICE)
		how = "a charged battery from town ($%d)" % int(Trails.SWAP_PRICE)
	cave_pump_charge = 100.0
	_spend(Trails.SWAP_MINUTES)
	changed.emit()
	return "Swapped in %s." % how

## Why the still has no water right now ("" = cave water is flowing).
func water_block_reason(need: float = 0.0) -> String:
	if not cave_water_piped:
		return "The still needs water — hook up the old cave pipe."
	var fills: int = int(still().tankfuls) if need > 0.0 else 1
	if battery_can_pump(need * float(still().scale)) or still_water >= fills:
		return ""
	if fills > TANK_FILLS and not cave_pump:
		return "This still drinks %d tankfuls and the tank only holds %d. It needs a battery pump at the spring." % [fills, TANK_FILLS]
	if fills > still_water and still_water > 0:
		return "This still takes %d tankfuls (%d in the tank)." % [fills, still_water]
	if cave_pump:
		return "The tank's dry and the cave pump's battery is flat (%d%%) — swap it, or hand-pump at the spring." % int(cave_pump_charge)
	if hand_pump_fixed:
		return "The still's tank is dry — hand-pump water up at the cave spring."
	return "No water up here — fix the OG's hand pump down at the cave spring."

func battery_can_pump(need: float) -> bool:
	return cave_pump and cave_pump_charge > 0.0 and cave_pump_charge >= need - 0.01

func has_still_water() -> bool:
	return still_water >= 1

## Use one job's water: the battery pump if it can, else a tankful.
func _use_water(drain: float) -> void:
	drain *= float(still().scale)
	if battery_can_pump(drain):
		cave_pump_charge = maxf(0.0, cave_pump_charge - drain)
	else:
		still_water = maxi(0, still_water - int(still().tankfuls))

func hand_pump_fix_reason() -> String:
	if hand_pump_fixed:
		return "The hand pump works."
	var c = _craft()
	if c == null or int(c.get_count("gasket")) < HAND_PUMP_GASKETS:
		return "The leathers are rotted through — it needs %d gaskets (wood bench, from rubber)." % HAND_PUMP_GASKETS
	return ""

func fix_hand_pump() -> String:
	var why := hand_pump_fix_reason()
	if why != "":
		return why
	_craft().remove("gasket", HAND_PUMP_GASKETS)
	hand_pump_fixed = true
	_spend(HAND_PUMP_FIX_MINUTES)
	_notify("hand_pump_fixed")
	changed.emit()
	return ""

func hand_pump_reason() -> String:
	if not hand_pump_fixed:
		return "Fix the hand pump first."
	if not cave_water_piped:
		return "The pipe isn't hooked up at the still end yet — the water would just pour out on the ground."
	if still_water >= TANK_FILLS:
		return "The still's tank is full (%d/%d)." % [still_water, TANK_FILLS]
	return ""

## Work the handle: one tankful up to the still.
func hand_pump() -> String:
	var why := hand_pump_reason()
	if why != "":
		return why
	still_water += 1
	_spend(HAND_PUMP_MINUTES)
	_notify("hand_pumped")
	changed.emit()
	return ""

func cave_water_flowing() -> bool:
	return water_block_reason() == ""

# ── The valley (rock ring) ───────────────────────────────────────────────────

func clear_valley_block_reason() -> String:
	if valley_opened:
		return "The path is already cleared."
	if not still_found:
		return "Just thick brush."
	return ""

## Clear the choked gap in the rocks: a real forest path into the valley.
## Quicker hauling — but now anyone can walk up to the still.
func clear_valley_path() -> String:
	var why := clear_valley_block_reason()
	if why != "":
		return why
	valley_opened = true
	var c = _craft()
	if c:
		c.add("oak_wood", VALLEY_CLEAR_WOOD)
	_spend(VALLEY_CLEAR_MINUTES)
	add_suspicion(SUS_TREE_NEAR, "cleared a path to the still")
	_notify("valley_opened")
	changed.emit()
	return ""

# ── Cave water ───────────────────────────────────────────────────────────────

func cave_spring_found() -> bool:
	var cs = get_node_or_null("/root/CaveState")
	return cs != null and cs.has_method("spring_found") and bool(cs.spring_found())

## Why the cave water can't be hooked up to the still yet ("" = it can).
func cave_water_block_reason() -> String:
	if cave_water_piped:
		return "Cave water is already piped to the still."
	if not cave_spring_found():
		return "No water source for the still yet."
	if theo_pipe_ready():
		return ""
	var c = _craft()
	if c == null or int(c.get_count("pipe")) < CAVE_WATER_PIPE:
		return "Need %d ft of pipe (metal shop) to hook up the old cave pipe." % CAVE_WATER_PIPE
	return ""

## Theo brings the pipe for the hookup himself (user 11-27): it's set aside for
## the still, not dropped in the inventory where the brewery's plumbing would use it.
func theo_pipe_ready() -> bool:
	if cave_water_piped or theo_pipe_used:
		return false
	var lr = get_node_or_null("/root/LessonRunner")
	return lr != null and lr.has_method("has_flag") and lr.has_flag("theo_still_kit")

## Hook the old cave pipe up to the still. Secret — NO suspicion.
func pipe_cave_water() -> String:
	var why := cave_water_block_reason()
	if why != "":
		return why
	if theo_pipe_ready():
		theo_pipe_used = true          # Theo's pipe
	else:
		_craft().remove("pipe", CAVE_WATER_PIPE)
	cave_water_piped = true
	_spend(CAVE_WATER_MINUTES)
	_notify("cave_water_piped")
	changed.emit()
	return ""

## Quality points the cave water adds to a run of `style` (0 if not piped / not a whiskey).
func cave_water_bonus_for(style: String) -> float:
	return CAVE_WATER_BONUS if cave_water_piped and style in CAVE_WATER_STYLES else 0.0

# ── Clock ─────────────────────────────────────────────────────────────────────

func today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm else 1

func _hour() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.hour) if tm else 12

func is_night() -> bool:
	var h := _hour()
	return h >= 20 or h < 6

# ── Ingredients ───────────────────────────────────────────────────────────────
# Everything that can go in the mash. "raw" = IngredientInventory.raw_grain_lbs key
# (farm-grown or bought raw grain); "craft" = CraftingInventory item (forest finds).
# sugar = fermentable sugar per lb at a perfect mash; malt = lbs of 2-row malt
# needed per lb to convert its starch (0 = already sugar, e.g. beets).
const BASE_INGREDIENTS: Array = [
	{"key": "corn",   "label": "Corn",        "raw": "corn",       "sugar": 0.65, "malt": 0.12, "step": 25.0},
	{"key": "barley", "label": "Barley",      "raw": "barley",     "sugar": 0.60, "malt": 0.10, "step": 25.0},
	{"key": "wheat",  "label": "Wheat",       "raw": "wheat",      "sugar": 0.62, "malt": 0.12, "step": 25.0},
	{"key": "rye",    "label": "Rye",         "raw": "rye",        "sugar": 0.58, "malt": 0.12, "step": 25.0},
	{"key": "beet",   "label": "Sugar beets", "raw": "sugar_beet", "sugar": 0.16, "malt": 0.0,  "step": 25.0},
	{"key": "potato", "label": "Potatoes",    "craft": "potatoes", "sugar": 0.15, "malt": 0.04, "step": 5.0},
]
# Fruit (forest patches + greenhouse beds, FruitDB) — already sugar, no malt. A
# fruit-majority wash = brandy (or rum from sugarcane, agave spirit from agave),
# named by the main fruit. Built from FruitDB so every fruit there can be mashed.
static var INGREDIENTS: Array = _build_ingredients()

static func _build_ingredients() -> Array:
	var out: Array = BASE_INGREDIENTS.duplicate(true)
	for k in FruitDB.FRUITS:
		var d: Dictionary = FruitDB.FRUITS[k]
		out.append({"key": str(k), "label": str(d.label), "craft": str(d.item), "sugar": float(d.sugar),
				"brix": FruitDB.brix(str(k)), "juice_lb": FruitDB.juice_water_lb(str(k)),
				"malt": 0.0, "step": 5.0, "fruit": true})
	return out

# ── Liquor styles (user 11-19) ────────────────────────────────────────────────
# The mash bill decides the style (by weight share of the bill):
#   brandy        fruit ≥ 51%, named by the main fruit (applejack, poire, peach, kirsch)
#   corn whiskey  corn ≥ 80% (unaged)
#   bourbon       corn ≥ 51% — needs a new charred oak barrel to age (aging = later step)
#   rye / wheat / malt whiskey   rye / wheat / barley ≥ 51%
#   sugar shine   beets ≥ 51%
#   moonshine     anything else (and any run that wasn't clean enough for vodka/gin)
# Or RUN AS (a choice when you fire the still):
#   vodka  any wash, cut clean: VODKA_MIN_STAR or better, else it's just moonshine
#   gin    vodka + GIN_HERBS wild herbs as botanicals
# mult = buyer price multiplier on top of the star price.
const BASE_STYLES: Dictionary = {
	"moonshine":     {"name": "Moonshine",     "mult": 1.0},
	"sugar_shine":   {"name": "Sugar shine",   "mult": 0.8},
	"corn_whiskey":  {"name": "Corn whiskey",  "mult": 1.1},
	"bourbon":       {"name": "Bourbon",       "mult": 1.4, "note": "unaged — needs a new charred oak barrel"},
	"rye_whiskey":   {"name": "Rye whiskey",   "mult": 1.3},
	"wheat_whiskey": {"name": "Wheat whiskey", "mult": 1.25},
	"malt_whiskey":  {"name": "Malt whiskey",  "mult": 1.3},
	"vodka":         {"name": "Vodka",         "mult": 1.1},
	"gin":           {"name": "Gin",           "mult": 1.25},
	# from the Blending Vat (SpiritBlend), when more than one kind goes in
	"blended_whiskey": {"name": "Blended whiskey",      "mult": 1.25},
	"blended_fruit":   {"name": "Blended fruit spirit", "mult": 1.2},
	"house_blend":     {"name": "House blend",          "mult": 1.0},
}
## + one fruit spirit per FruitDB fruit (applejack, kirsch, rum, agave spirit…).
static var STYLES: Dictionary = _build_styles()
## mash key → the style a majority of that fruit makes
static var BRANDY_FOR: Dictionary = _build_brandy_for()

static func _build_styles() -> Dictionary:
	var out: Dictionary = BASE_STYLES.duplicate(true)
	for k in FruitDB.FRUITS:
		var d: Dictionary = FruitDB.FRUITS[k]
		out[str(d.style)] = {"name": str(d.style_name), "mult": float(d.mult)}
	return out

static func _build_brandy_for() -> Dictionary:
	var out := {}
	for k in FruitDB.FRUITS:
		out[str(k)] = str(FruitDB.FRUITS[k].style)
	return out
const RUN_MODES: Array = ["natural", "vodka", "gin"]
const VODKA_MIN_STAR := 4
const GIN_HERBS := 3
const HERB_ITEM := "wild_herbs"

## Barrel-aged spirits (CaveAging): "aged_<style>" — named and priced off the base style.
const AGED_MULT := 1.6

static func style_name(style: String) -> String:
	if style.begins_with("aged_"):
		return "Barrel-aged " + style_name(style.substr(5)).to_lower()
	return str((STYLES.get(style, STYLES["moonshine"]) as Dictionary).get("name", style))

## Buyer price multiplier for a style (aged spirits pay AGED_MULT more).
static func style_mult(style: String) -> float:
	if style.begins_with("aged_"):
		return style_mult(style.substr(5)) * AGED_MULT
	return float((STYLES.get(style, STYLES["moonshine"]) as Dictionary).get("mult", 1.0))

## Share of the bill (by weight) for each ingredient key + the fruit total.
static func bill_shares(bill: Dictionary) -> Dictionary:
	var total := 0.0
	for k in bill:
		total += float(bill[k])
	var out := {"_fruit": 0.0}
	if total <= 0.0:
		return out
	for k in bill:
		var s: float = float(bill[k]) / total
		out[str(k)] = s
		if bool(ingredient(str(k)).get("fruit", false)):
			out["_fruit"] = float(out["_fruit"]) + s
	return out

## The style a mash bill makes on its own ("natural" run), with the reason.
## Returns { style, name, why }.
static func natural_style(bill: Dictionary) -> Dictionary:
	var sh := bill_shares(bill)
	var pick := func(style: String, why: String) -> Dictionary:
		return {"style": style, "name": style_name(style), "why": why}
	if float(sh.get("_fruit", 0.0)) >= 0.51:
		var best := ""
		var best_s := -1.0
		for k in BRANDY_FOR:
			if float(sh.get(k, 0.0)) > best_s:
				best_s = float(sh.get(k, 0.0))
				best = str(k)
		return pick.call(str(BRANDY_FOR[best]), "%d%% fruit" % int(round(float(sh._fruit) * 100.0)))
	var corn: float = float(sh.get("corn", 0.0))
	if corn >= 0.80:
		return pick.call("corn_whiskey", "%d%% corn" % int(round(corn * 100.0)))
	if corn >= 0.51:
		return pick.call("bourbon", "%d%% corn" % int(round(corn * 100.0)))
	for g in [["rye", "rye_whiskey"], ["wheat", "wheat_whiskey"], ["barley", "malt_whiskey"]]:
		var s: float = float(sh.get(g[0], 0.0))
		if s >= 0.51:
			return pick.call(str(g[1]), "%d%% %s" % [int(round(s * 100.0)), g[0]])
	if float(sh.get("beet", 0.0)) >= 0.51:
		return pick.call("sugar_shine", "%d%% beets" % int(round(float(sh.beet) * 100.0)))
	return pick.call("moonshine", "no grain or fruit over 51%")

## What a run actually makes: the bill's style, or vodka / gin if you ran it for
## that AND cut it clean enough. Returns { style, name, why }.
static func style_for(bill: Dictionary, mode: String, star: int) -> Dictionary:
	if mode == "vodka" or mode == "gin":
		if star < VODKA_MIN_STAR:
			return {"style": "moonshine", "name": style_name("moonshine"),
					"why": "not a clean enough cut for %s (needs %d★)" % [mode, VODKA_MIN_STAR]}
		return {"style": mode, "name": style_name(mode), "why": "a clean %d★ cut" % star + (" + botanicals" if mode == "gin" else "")}
	return natural_style(bill)

static func ingredient(key: String) -> Dictionary:
	for d in INGREDIENTS:
		if str(d.key) == key:
			return d
	return {}

func _ing():
	return get_node_or_null("/root/IngredientInventory")

func _craft():
	return get_node_or_null("/root/CraftingInventory")

# ── Off the books ─────────────────────────────────────────────────────────────
# Stock that never shows in the brewery's records (user 11-18). Keyed by the raw
# grain key ("corn", "barley", "sugar_beet"…) plus "malt" (stashed malt).
#   • harvest skimming  — FarmState.harvest(i, "extra" | "pct5")
#   • malting it        — the malt house runs an off-books batch → "malt"
#   • malt-house shrink — log 5% of a normal batch as loss, stash it → "malt"
# The still's conversion malt comes ONLY from here — never the brewery's 2-row
# (stealing from the brewery's own books is not in the game).
var off_books: Dictionary = {}
## Paper-trail tallies for the future TTB records check:
##   underreported_lbs — skimmed BELOW a field's normal yield (the risky kind)
##   shrink_lbs        — malt logged as malting loss
var underreported_lbs: float = 0.0
var shrink_lbs: float = 0.0

func off_books_lbs(key: String) -> float:
	return float(off_books.get(key, 0.0))

func add_off_books(key: String, lbs: float) -> void:
	if lbs <= 0.0:
		return
	off_books[key] = off_books_lbs(key) + lbs
	changed.emit()

## Take from the stash. Returns false (and takes nothing) if it's short.
func take_off_books(key: String, lbs: float) -> bool:
	if lbs > off_books_lbs(key) + 0.001:
		return false
	off_books[key] = maxf(off_books_lbs(key) - lbs, 0.0)
	changed.emit()
	return true

func note_underreport(lbs: float) -> void:
	underreported_lbs += maxf(lbs, 0.0)

func note_shrink(lbs: float) -> void:
	shrink_lbs += maxf(lbs, 0.0)

## Lbs of a mash ingredient on hand: on the books + off the books.
func on_hand(key: String) -> float:
	return on_books(key) + off_books_of(key)

## The off-books part of a mash ingredient (raw grain keys only).
func off_books_of(key: String) -> float:
	var d := ingredient(key)
	if d.has("raw"):
		return off_books_lbs(str(d.raw))
	# fruit / potatoes kept (ripe) in the OG's pantry — off the books (PantryState)
	var p = get_node_or_null("/root/PantryState")
	if d.has("craft") and p:
		return float(p.ripe_lbs(str(d.craft)))
	return 0.0

## The on-the-books part (inventory) of a mash ingredient.
func on_books(key: String) -> float:
	var d := ingredient(key)
	if d.has("raw"):
		var i = _ing()
		return float(i.raw_grain(str(d.raw))) if i else 0.0
	if d.has("craft"):
		var c = _craft()
		return float(c.get_count(str(d.craft))) if c else 0.0
	return 0.0

func corn_on_hand() -> float: return on_hand("corn")
func beets_on_hand() -> float: return on_hand("beet")
func potatoes_on_hand() -> float: return on_hand("potato")

## Conversion malt for the still — the off-books stash only.
func malt_on_hand() -> float:
	return off_books_lbs("malt")

func fuel_on_hand() -> int:
	var c = _craft()
	return int(c.get_count(FUEL_ITEM)) if c else 0

## What the bill needs to convert its starch, for the menu, and why that's a problem ("" = it isn't).
func malt_text(m: float) -> String:
	return "Needs %.0f lb of off-books malt to convert the starch (%.0f stashed)." % [m, malt_on_hand()]

func malt_short(m: float) -> String:
	return "Need %.0f lb of off-books malt to convert the starch (%.0f stashed). Skim barley at harvest and malt it off the books." % [m, malt_on_hand()]

## 2-row malt a mash bill ({key: lbs}) needs to convert its starch.
static func malt_needed(bill: Dictionary) -> float:
	var m := 0.0
	for k in bill:
		m += float(bill[k]) * float(ingredient(str(k)).get("malt", 0.0))
	return m

## Sugar a mash bill gives at a given mash score (0–1). Starch conversion runs
## from 55% (a botched mash) to 100% (perfect); beet sugar is all there.
static func sugar_for(bill: Dictionary, mash_score: float) -> float:
	var conv: float = lerpf(0.55, 1.0, clampf(mash_score, 0.0, 1.0))
	var s := 0.0
	for k in bill:
		var d := ingredient(str(k))
		var part: float = float(bill[k]) * float(d.get("sugar", 0.0))
		s += part * (conv if float(d.get("malt", 0.0)) > 0.0 else 1.0)
	return s

# ── Wash + run math in real units (user 11-30) ───────────────────────────────
# Brewing shows all its numbers; the still now does too — off the books, in the
# player's NOTEBOOK (rough ± ranges that tighten with every run you've made).
#   sugar   each ingredient's fermentable sugar % (FruitDB / INGREDIENTS)
#   water   the player picks gallons (the pot takes up to POT_MAX_GAL — one
#           tankful from the spring). Fruit adds its juice; grain soaks some up.
#   °Plato  = sugar ÷ (sugar + water) by weight — the wash's strength
#   ABV     ≈ °P × PLATO_TO_ABV (a wash ferments right out), capped by what the
#           yeast can stand (YEAST_MAX_ABV) — past that, sugar's wasted
#   spirit  the still gets back STILL_RECOVERY of the alcohol. Off the worm the
#           proof falls through the run: ~RUN_ABV_START at the first drops to
#           ~RUN_ABV_END at the end (it holds up through the hearts, then falls
#           off), so a stretch of the run (0–1 by volume)
#           holds ∫ABV of alcohol. HEADS (first) + TAILS (last) are the waste.
const QUART_GAL := 0.25                  # a mason jar
const POT_MAX_GAL := 50.0                # water the first still's pot takes (pot_gal() = the one in use)
const WATER_STEP_GAL := 1.0
const MIN_WATER_PER_STARCH_LB := 0.2     # thinner than this won't stir (grain / potatoes)
const WATER_LB_PER_GAL := 8.34
const GRAIN_ABSORB_GAL_PER_LB := 0.05
const PLATO_TO_ABV := 0.0053             # 14 °P → ~7.4% ABV
const YEAST_MAX_ABV := 0.14
const STILL_RECOVERY := 0.9
const RUN_ABV_START := 0.85
const RUN_ABV_END := 0.15
const TARGET_PLATO := 14.0               # what the default water aims for
## Where the hearts usually fall in a run (the notebook's guess; the real run
## shifts it — CutsMinigame).
const TYPICAL_HEADS := 0.29
const TYPICAL_HEARTS := 0.33
## How much of a run is heads depends on what was mashed: sugar runs clean, fruit skins and potatoes
## throw more. A mixed mash falls in between, so a recipe's hearts are always in about the same place.
const HEADS_SHARE := {"corn": 0.26, "barley": 0.28, "wheat": 0.25, "rye": 0.30, "beet": 0.22, "potato": 0.35,
		"sugarcane": 0.22, "honey": 0.23, "agave": 0.31}
const FRUIT_HEADS := 0.33
const HEADS_DRIFT := 0.02                # no two runs are quite the same (± share of the run)
## Notebook ± by how many runs you've made: green → seasoned.
const NOTEBOOK_SPREAD_NEW := 0.25
const NOTEBOOK_SPREAD_PRO := 0.06
const NOTEBOOK_RUNS_TO_PRO := 10

## Lb of starch ingredients (grain, potatoes) in a bill — they soak up water.
static func starch_lbs(bill: Dictionary) -> float:
	var s := 0.0
	for k in bill:
		if float(ingredient(str(k)).get("malt", 0.0)) > 0.0:
			s += float(bill[k])
	return s

## Gallons of water the fruit/honey in a bill brings (its juice, less its sugar) —
## FruitDB brix + juice, so pure juice reads its own Brix (user 12-03).
static func juice_gal(bill: Dictionary) -> float:
	var w := 0.0
	for k in bill:
		w += float(bill[k]) * float(ingredient(str(k)).get("juice_lb", 0.0))
	return w / WATER_LB_PER_GAL

static func fruit_lbs(bill: Dictionary) -> float:
	var s := 0.0
	for k in bill:
		if bool(ingredient(str(k)).get("fruit", false)):
			s += float(bill[k])
	return s

## Gallons of wash in the fermenter from a bill + water.
static func wash_gal(bill: Dictionary, water_gal: float) -> float:
	return maxf(water_gal + juice_gal(bill)
			- (starch_lbs(bill) + malt_needed(bill)) * GRAIN_ABSORB_GAL_PER_LB, 0.5)

## Water that puts the wash near TARGET_PLATO (capped to the pot). Juice that's
## already stronger than that (but not past what the yeast can finish) goes in
## neat — watering a 22 °Bx grape must down to 14 °P just throws ABV away.
## Honey (82 °Bx) and the like still get thinned to TARGET_PLATO.
static func default_water_gal(bill: Dictionary, pot: float = POT_MAX_GAL) -> float:
	var sugar := sugar_for(bill, 0.8)
	if starch_lbs(bill) <= 0.0 and juice_gal(bill) > 0.0:
		var neat: float = 100.0 * sugar / maxf(sugar + juice_gal(bill) * WATER_LB_PER_GAL, 0.01)
		if neat >= TARGET_PLATO and neat * PLATO_TO_ABV <= YEAST_MAX_ABV:
			return 0.0
	var need_lb := sugar * (100.0 / TARGET_PLATO - 1.0)
	var gal := need_lb / WATER_LB_PER_GAL - juice_gal(bill) + starch_lbs(bill) * GRAIN_ABSORB_GAL_PER_LB
	gal = maxf(gal, starch_lbs(bill) * MIN_WATER_PER_STARCH_LB)
	# juice alone can carry a wash (cider / wine before the still) — no water needed
	return clampf(round(gal), 0.0 if juice_gal(bill) > 0.0 else 1.0, pot)

## Everything about a wash: {sugar_lbs, wash_gal, plato, abv, abv_potential,
## wasted_sugar_lbs, alcohol_gal, spirit_gal (the whole run), proof_avg}.
static func wash_numbers(bill: Dictionary, water_gal: float, mash_score: float) -> Dictionary:
	var sugar := sugar_for(bill, mash_score)
	var wg := wash_gal(bill, water_gal)
	var plato: float = 100.0 * sugar / maxf(sugar + wg * WATER_LB_PER_GAL, 0.01)
	var abv_pot := plato * PLATO_TO_ABV
	var abv := minf(abv_pot, YEAST_MAX_ABV)
	var wasted := sugar * (1.0 - abv / abv_pot) if abv_pot > 0.0 else 0.0
	var alcohol := wg * abv * STILL_RECOVERY
	var avg_run_abv := _abv_between(0.0, 1.0)
	return {"sugar_lbs": sugar, "wash_gal": wg, "plato": plato, "abv": abv, "abv_potential": abv_pot,
			"wasted_sugar_lbs": wasted, "alcohol_gal": alcohol, "spirit_gal": alcohol / avg_run_abv,
			"proof_avg": avg_run_abv * 200.0}

## ABV coming off the worm at a point in the run (0–1).
static func run_abv_at(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return RUN_ABV_START - (RUN_ABV_START - RUN_ABV_END) * t * t   # holds up, then falls off into the tails

## Average ABV of the run between a and b (the curve above, integrated).
static func _abv_between(a: float, b: float) -> float:
	if b - a < 0.0001:
		return run_abv_at(a)
	return RUN_ABV_START - (RUN_ABV_START - RUN_ABV_END) * (a * a + a * b + b * b) / 3.0

## A stretch [a, b] of a run of `spirit_gal`: {gal, alcohol_gal, proof, quarts}.
static func cut_volume(spirit_gal: float, a: float, b: float) -> Dictionary:
	var lo := clampf(minf(a, b), 0.0, 1.0)
	var hi := clampf(maxf(a, b), 0.0, 1.0)
	var gal := spirit_gal * (hi - lo)
	var abv_mid := _abv_between(lo, hi)
	return {"gal": gal, "alcohol_gal": gal * abv_mid, "proof": abv_mid * 200.0, "quarts": int(floor(gal / QUART_GAL + 0.0001))}

## Where this mash bill's hearts start (share of the run).
static func hearts_start_for(bill: Dictionary) -> float:
	var sh := bill_shares(bill)
	if sh.size() <= 1:
		return TYPICAL_HEADS
	var x := 0.0
	for k in bill:
		x += float(sh[k]) * float(HEADS_SHARE.get(k, FRUIT_HEADS))
	return x

## A cleaner mash widens the hearts.
static func hearts_width(mash_score: float) -> float:
	return lerpf(0.26, 0.40, clampf(mash_score, 0.0, 1.0))

## The notebook's guess for a run of `spirit_gal`: heads to toss, hearts to keep,
## tails (feints). Uses where the hearts USUALLY fall (TYPICAL_*) unless the
## notebook knows this recipe, widened by a cleaner mash.
static func cut_guess(spirit_gal: float, mash_score: float = 0.75, hs: float = TYPICAL_HEADS, extra: float = 0.0) -> Dictionary:
	var he := minf(hs + hearts_width(mash_score) + extra, 1.0)
	return {"heads": cut_volume(spirit_gal, 0.0, hs), "hearts": cut_volume(spirit_gal, hs, he),
			"tails": cut_volume(spirit_gal, he, 1.0), "all": cut_volume(spirit_gal, 0.0, 1.0)}

## How rough the notebook's numbers are (± share) — tightens with runs made.
func notebook_spread() -> float:
	return lerpf(NOTEBOOK_SPREAD_NEW, NOTEBOOK_SPREAD_PRO, clampf(float(runs_done) / float(NOTEBOOK_RUNS_TO_PRO), 0.0, 1.0))

## "12–16" style range for a notebook number.
func nb_range(v: float, fmt: String = "%.0f") -> String:
	var u := notebook_spread()
	var lo := v * (1.0 - u)
	var hi := v * (1.0 + u)
	var a := fmt % lo
	var b := fmt % hi
	return a if a == b else "%s–%s" % [a, b]

static func jars_for_sugar(sugar_lbs: float) -> float:
	return sugar_lbs * JARS_PER_SUGAR_LB

## Buy raw corn from the Feed Co-op. Returns "" on success.
func buy_corn(sacks: int) -> String:
	if sacks <= 0:
		return "Pick how many sacks."
	var cost: float = CORN_SACK_PRICE * float(sacks)
	var em = get_node_or_null("/root/EconomyManager")
	if em and not em.spend_money(cost):
		return "Not enough money (need $%d)." % int(cost)
	var i = _ing()
	if i:
		i.add_raw_grain("corn", CORN_SACK_LBS * float(sacks))
	changed.emit()
	return ""

# ── Mash → wash ──────────────────────────────────────────────────────────────

func has_wash() -> bool:
	return not wash.is_empty()

func _minute() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return float(tm.minute_of_day) if tm else 720.0

## Hours until a wash (the big one or the test jug) is done: overnight, at least FERMENT_HOURS.
func ferment_hours_left(w: Dictionary) -> float:
	var days: int = today() - int(w.get("day_started", today()))
	var gone: float = days * 24.0 + (_minute() - float(w.get("minute_started", 0.0))) / 60.0
	return maxf(maxf(FERMENT_HOURS - gone, 24.0 - _minute() / 60.0 if days <= 0 else 0.0), 0.0)

func wash_ready() -> bool:
	return has_wash() and ferment_hours_left(wash) <= 0.0

# ── Recipes (user 11-19): pick one before building the bill ──────────────────
#   all_grain  100% grain (corn, barley, wheat, rye) and ONLY off-the-books
#              grain (skimmed at harvest) — nothing logged is touched
#   mixed      grain (off-books first, then logged) + sugar beets + found or
#              hidden-patch produce (fruit, potatoes)
const RECIPES: Dictionary = {
	"all_grain": {"name": "All-grain (off the books)", "keys": ["corn", "barley", "wheat", "rye"], "off_books_only": true},
	"mixed":     {"name": "Mixed (grain + fruit / potatoes)", "keys": [], "off_books_only": false},
}

static func recipe_allows(recipe: String, key: String) -> bool:
	var keys: Array = (RECIPES.get(recipe, RECIPES["mixed"]) as Dictionary).get("keys", [])
	return keys.is_empty() or key in keys

## What this recipe can draw on for an ingredient.
func available_for(recipe: String, key: String) -> float:
	if not recipe_allows(recipe, key):
		return 0.0
	if bool((RECIPES.get(recipe, RECIPES["mixed"]) as Dictionary).get("off_books_only", false)):
		return off_books_of(key)
	return on_hand(key)

## Why this mash bill ({key: lbs}) can't go in right now ("" = it can).
func can_mash(bill: Dictionary, recipe: String = "mixed", water_gal: float = -1.0) -> String:
	if not still_fixed:
		return "The still's broken — fix it first."
	var wet := water_block_reason(CAVE_PUMP_DRAIN_MASH)
	if wet != "":
		return wet
	if has_wash():
		return "There's already a wash in the fermenter. Run it first."
	var total := 0.0
	for k in bill:
		total += float(bill[k])
	if total <= 0.0:
		return "Add some grain." if recipe == "all_grain" else "Add some grain, beets, fruit or potatoes."
	for k in bill:
		var lbs := float(bill[k])
		if lbs <= 0.0:
			continue
		if not recipe_allows(recipe, str(k)):
			return "%s isn't grain — use the Mixed recipe." % str(ingredient(str(k)).get("label", k))
		if lbs > available_for(recipe, str(k)) + 0.01:
			var where := " off the books" if recipe == "all_grain" else " on hand"
			return "Not enough %s (%.0f lb%s)." % [str(ingredient(str(k)).get("label", k)).to_lower(), available_for(recipe, str(k)), where]
	if water_gal >= 0.0:
		if water_gal > pot_gal() + 0.01:
			return "The pot only takes %d gal of water." % int(pot_gal())
		if water_gal < starch_lbs(bill) * MIN_WATER_PER_STARCH_LB - 0.01:
			return "Too thick to stir — %.0f lb of grain / potatoes needs at least %.0f gal of water." % [starch_lbs(bill), ceil(starch_lbs(bill) * MIN_WATER_PER_STARCH_LB)]
	var m := malt_needed(bill)
	if m > malt_on_hand() + 0.01:
		return malt_short(m)
	return ""

## Use the ingredients and set the wash fermenting. Returns "" on success.
func start_mash(bill: Dictionary, mash_score: float, recipe: String = "mixed", water_gal: float = -1.0) -> String:
	if water_gal < 0.0:
		water_gal = default_water_gal(bill, pot_gal())
	var why := can_mash(bill, recipe, water_gal)
	if why != "":
		return why
	_use_ingredients(bill)
	var wn := wash_numbers(bill, water_gal, mash_score)
	wash = {"sugar_lbs": sugar_for(bill, mash_score), "day_started": today(), "minute_started": _minute(),
			"bill": bill.duplicate(), "mash_score": mash_score, "recipe": recipe,
			"water_gal": water_gal, "wash_gal": wn.wash_gal, "plato": wn.plato, "abv": wn.abv,
			"spirit_gal": wn.spirit_gal, "wasted_sugar_lbs": wn.wasted_sugar_lbs}
	_use_water(CAVE_PUMP_DRAIN_MASH)
	_spend(mash_minutes())
	_notify("still_mashed")
	changed.emit()
	return ""

func _use_ingredients(bill: Dictionary) -> void:
	var i = _ing()
	var c = _craft()
	for k in bill:
		var lbs := float(bill[k])
		if lbs <= 0.0:
			continue
		var d := ingredient(str(k))
		if d.has("raw"):
			# off-books stock first (it leaves no trace), then the books
			var from_stash: float = minf(lbs, off_books_lbs(str(d.raw)))
			if from_stash > 0.0:
				take_off_books(str(d.raw), from_stash)
			if lbs - from_stash > 0.0 and i:
				i.consume_raw_grain(str(d.raw), lbs - from_stash)
		elif d.has("craft"):
			# the pantry (off the books, oldest first), then the brewery's cold storage
			var pan = get_node_or_null("/root/PantryState")
			var from_pan: float = minf(lbs, float(pan.ripe_lbs(str(d.craft)))) if pan else 0.0
			if from_pan > 0.0:
				pan.take(str(d.craft), from_pan)
			if lbs - from_pan > 0.0 and c:
				c.remove(str(d.craft), int(round(lbs - from_pan)))
	var m := malt_needed(bill)
	if m > 0.0:
		take_off_books("malt", m)

# ── Test runs + recipe notes ─────────────────────────────────────────────────
# The little test still has its own jug, so it can work while the big fermenter's busy. The real thing
# teaches the notebook just as much: a test only makes the first try cheap.
const TEST_SHARE := 0.1
const TEST_MASH := 0.8                   # a small pot is easy to hold steady, so there's no mash to play

## The same for any size of batch: { corn: 70, rye: 30 } → "corn:70,rye:30" (nearest 5%).
static func recipe_key(bill: Dictionary) -> String:
	var sh := bill_shares(bill)
	var parts: PackedStringArray = []
	for k in bill:
		var pct := int(round(float(sh.get(k, 0.0)) * 20.0)) * 5
		if pct > 0:
			parts.append("%s:%d" % [k, pct])
	parts.sort()
	return ",".join(parts)

## "70% corn, 30% rye", biggest first.
static func recipe_line(bill: Dictionary) -> String:
	var sh := bill_shares(bill)
	var keys := bill.keys().filter(func(k): return float(bill[k]) > 0.0)
	keys.sort_custom(func(a, b): return float(bill[a]) > float(bill[b]))
	return ", ".join(keys.map(func(k): return "%d%% %s" % [int(round(float(sh[k]) * 100.0)), str(ingredient(str(k)).get("label", k)).to_lower()]))

func note_for(bill: Dictionary) -> Dictionary:
	return recipe_notes.get(recipe_key(bill), {})

func _write_note(bill: Dictionary, recipe: String, water_gal: float, hearts_start: float, star: int) -> void:
	if bill.is_empty():
		return
	var key := recipe_key(bill)
	var old: Dictionary = recipe_notes.get(key, {})
	var n := int(old.get("runs", 0))
	var kept: Dictionary = bill.duplicate()
	for k in bill:
		if float(bill[k]) <= 0.0:
			kept.erase(k)
	recipe_notes[key] = {"bill": kept, "recipe": recipe, "water_gal": water_gal, "runs": n + 1,
			"hearts_start": (float(old.get("hearts_start", 0.0)) * n + hearts_start) / float(n + 1),
			"star": maxi(star, int(old.get("star", 0))), "style": str(natural_style(bill).style), "day": today()}

static func test_bill(bill: Dictionary) -> Dictionary:
	var out := {}
	for k in bill:
		if float(bill[k]) > 0.0:
			out[k] = float(bill[k]) * TEST_SHARE
	return out

## Why a test of this (full-size) recipe can't go in the jug ("" = it can). A bucket does for water.
func can_test(bill: Dictionary, recipe: String = "mixed") -> String:
	if not still_fixed:
		return "The still's broken — fix it first."
	if not cave_water_piped and water_block_reason() != "":
		return water_block_reason()
	if not test_wash.is_empty():
		return "There's already a test in the jug. Run it first."
	var small := test_bill(bill)
	if small.is_empty():
		return "Pick what goes in first."
	for k in small:
		if not recipe_allows(recipe, str(k)) or float(small[k]) > available_for(recipe, str(k)) + 0.01:
			return "Not enough %s for a test." % str(ingredient(str(k)).get("label", k)).to_lower()
	if malt_needed(small) > malt_on_hand() + 0.01:
		return "A test needs %.1f lb of off-books malt (%.1f stashed)." % [malt_needed(small), malt_on_hand()]
	return ""

## Set a tenth of `bill` fermenting in the jug. Returns "" on success.
func start_test(bill: Dictionary, recipe: String = "mixed", water_gal: float = -1.0) -> String:
	var why := can_test(bill, recipe)
	if why != "":
		return why
	if water_gal < 0.0:
		water_gal = default_water_gal(bill, pot_gal())
	_use_ingredients(test_bill(bill))
	test_wash = {"bill": bill.duplicate(), "recipe": recipe, "water_gal": water_gal, "day_started": today(), "minute_started": _minute(),
			"spirit_gal": float(wash_numbers(bill, water_gal, TEST_MASH).spirit_gal) * TEST_SHARE}
	_notify("still_test_mashed")
	changed.emit()
	return ""

func test_ready() -> bool:
	return not test_wash.is_empty() and ferment_hours_left(test_wash) <= 0.0

## Run the test: the cut's graded like a big one and the notebook learns the recipe, but there's only
## a jar to taste. Returns the graded result (with "error" on failure).
func run_test(cut_start: float, cut_end: float, hearts_start: float, hearts_end: float) -> Dictionary:
	if not test_ready():
		return {"error": "No test is ready to run."}
	var bill: Dictionary = test_wash.bill
	var res := grade_cut(cut_start, cut_end, hearts_start, hearts_end, float(test_wash.spirit_gal) / QUART_GAL)
	var st := natural_style(bill)
	_add_water_bonus(res, str(st.style))
	res["style"] = str(st.style)
	res["style_name"] = str(st.name)
	# the little still always gives one jar; with no empty jar you just taste it
	res["jars"] = 1 if float(res["kept"]) > 0.0 and empty_jars() > 0 else 0
	if int(res["jars"]) > 0:
		_use_glass(1)
		add_jars(str(st.style), int(res["star"]), 1)
		total_jars_made += 1
	_write_note(bill, str(test_wash.recipe), float(test_wash.water_gal), hearts_start, int(res["star"]))
	test_wash = {}
	last_run_day = today()               # the stove was lit: not a quiet day
	_notify("still_test_run")
	add_suspicion(SUS_TEST_RUN, "a wisp of smoke from a test run")
	changed.emit()
	return res

# Cave limestone water: whiskeys grade better.
func _add_water_bonus(res: Dictionary, style: String) -> void:
	var wb := cave_water_bonus_for(style)
	if wb > 0.0 and float(res["kept"]) > 0.0:
		res["quality"] = minf(float(res["quality"]) + wb, 100.0)
		res["star"] = star_for(float(res["quality"]))
		res["water_bonus"] = wb

# ── Run the still ────────────────────────────────────────────────────────────

func can_run(mode: String = "natural") -> String:
	if not still_fixed:
		return "The still's broken — fix it first."
	if not has_wash():
		return "Nothing to run — mash in first."
	if not wash_ready():
		return "The wash is still fermenting (ready in about %d h)." % ceili(ferment_hours_left(wash))
	if empty_quarts() <= 0:
		return "No empty jars or jugs to run into. The OG's crates, the glass station, or the store (Supplies)."
	if fuel_block_reason() != "":
		return fuel_block_reason()
	if mode == "gin" and herbs_on_hand() < GIN_HERBS:
		return "Gin needs %d wild herbs for the botanicals (%d on hand)." % [GIN_HERBS, herbs_on_hand()]
	var wet := water_block_reason(CAVE_PUMP_DRAIN_RUN)
	if wet != "":
		return wet + " The worm needs cooling water."
	return ""

## Empty quart jars (CraftingInventory "mason_jar") — a run fills one per jar (user 11-26).
func empty_jars() -> int:
	var c = _craft()
	return int(c.get_count(JAR_ITEM)) if c else 0

## Empty gallon glass jugs (user 11-30) — 4 quarts each.
func empty_jugs() -> int:
	var c = _craft()
	return int(c.get_count(JUG_ITEM)) if c else 0

## Quarts of empty glass you can run into: jars + jugs (if you fill jugs).
func empty_quarts() -> int:
	return empty_jars() + (empty_jugs() * JUG_QUARTS if fill_jugs else 0)

## Use up glass for `q` quarts: whole jugs first (if fill_jugs), then jars.
## Returns {jugs, jars}.
func _use_glass(q: int) -> Dictionary:
	var c = _craft()
	var jugs := 0
	if fill_jugs:
		jugs = mini(q / JUG_QUARTS, empty_jugs())
	var jars_n := mini(q - jugs * JUG_QUARTS, empty_jars())
	if jars_n < q - jugs * JUG_QUARTS and fill_jugs and empty_jugs() > jugs:
		jugs += 1   # the last odd quarts go in one more jug
	if c:
		if jugs > 0: c.remove(JUG_ITEM, jugs)
		if jars_n > 0: c.remove(JAR_ITEM, jars_n)
	return {"jugs": jugs, "jars": jars_n}

func herbs_on_hand() -> int:
	var c = _craft()
	return int(c.get_count(HERB_ITEM)) if c else 0

## The style the wash in the fermenter would make on a natural run.
func wash_style() -> Dictionary:
	return natural_style(wash.get("bill", {}) as Dictionary) if has_wash() else {}

## Gallons of spirit the whole run gives on the still in use (old washes: from the sugar).
func wash_spirit_gal() -> float:
	var gal: float = float(wash.spirit_gal) if wash.has("spirit_gal") else jars_for_sugar(float(wash.get("sugar_lbs", 0.0))) * QUART_GAL
	return gal * yield_mult()

## Quarts the whole run gives (= jars if you kept it all).
func potential_jars() -> float:
	return wash_spirit_gal() / QUART_GAL

## Grade a cut: kept = [start, end] of the run (0–1) the player jarred;
## hearts = [hs, he]. Returns { jars, quality, star, kept, hearts_frac }.
static func grade_cut(start: float, end: float, hs: float, he: float, potential: float) -> Dictionary:
	var a := clampf(minf(start, end), 0.0, 1.0)
	var b := clampf(maxf(start, end), 0.0, 1.0)
	var kept := b - a
	if kept <= 0.0001:
		return {"jars": 0, "quality": 0.0, "star": 1, "kept": 0.0, "hearts_frac": 0.0}
	var heads := maxf(minf(b, hs) - a, 0.0)
	var hearts := maxf(minf(b, he) - maxf(a, hs), 0.0)
	var tails := maxf(b - maxf(a, he), 0.0)
	var q: float = clampf(100.0 * (hearts - 1.3 * heads - 0.5 * tails) / kept, 0.0, 100.0)
	return {"jars": int(floor(potential * kept)), "quality": q, "star": star_for(q),
			"kept": kept, "hearts_frac": hearts / kept}

static func star_for(q: float) -> int:
	if q >= 90.0: return 5
	if q >= 75.0: return 4
	if q >= 55.0: return 3
	if q >= 35.0: return 2
	return 1

## Fire the still and jar the cut. Uses the fuel, empties the fermenter, adds the
## jars + smoke suspicion. Returns the graded result (with "error" on failure).
func run_still(cut_start: float, cut_end: float, hearts_start: float, hearts_end: float, mode: String = "natural") -> Dictionary:
	var why := can_run(mode)
	if why != "":
		return {"error": why}
	var c = _craft()
	_burn_fuel()
	var res := grade_cut(cut_start, cut_end, hearts_start, hearts_end, potential_jars())
	# the volumes (user 11-30): what you kept, its proof, what went to waste
	var sg := wash_spirit_gal()
	var kept := cut_volume(sg, cut_start, cut_end)
	res["spirit_gal"] = sg
	res["kept_gal"] = float(kept.gal)
	res["proof"] = float(kept.proof)
	res["heads_tossed_gal"] = sg * clampf(minf(cut_start, cut_end), 0.0, 1.0)
	res["tails_tossed_gal"] = sg * (1.0 - clampf(maxf(cut_start, cut_end), 0.0, 1.0))
	res["hearts_at"] = [hearts_start, hearts_end]
	# only as much as you have empty glass for — the rest of the cut is lost
	if int(res["jars"]) > empty_quarts():
		res["short_jars"] = int(res["jars"]) - empty_quarts()
		res["jars"] = empty_quarts()
	if int(res["jars"]) > 0:
		res["glass"] = _use_glass(int(res["jars"]))
	runner_note_run()
	var sb := StillTypes.quality_for(still(), str(natural_style(wash.get("bill", {})).style) if mode == "natural" else mode)
	if sb != 0.0 and float(res["quality"]) > 0.0:
		res["quality"] = clampf(float(res["quality"]) + sb, 0.0, 100.0)
		res["star"] = star_for(float(res["quality"]))
	var st := style_for(wash.get("bill", {}) as Dictionary, mode, int(res["star"]))
	# (only natural-run styles get it, so the star bump can't change the style)
	if int(res["jars"]) > 0:
		_add_water_bonus(res, str(st.style))
	if str(st.style) == "gin" and c:
		c.remove(HERB_ITEM, GIN_HERBS)     # botanicals only go in a gin that came out clean
	res["style"] = str(st.style)
	res["style_name"] = str(st.name)
	res["style_why"] = str(st.why)
	var fm := flavor_mult()
	add_jars(str(st.style), int(res["star"]), int(res["jars"]),
			{} if is_equal_approx(fm, 1.0) else SpiritFlavor.stronger(SpiritFlavor.of(str(st.style), int(res["star"])), fm))
	total_jars_made += int(res["jars"])
	_write_note(wash.get("bill", {}), str(wash.get("recipe", "mixed")), float(wash.get("water_gal", 0.0)), hearts_start - hearts_shift(), int(res["star"]))
	wash = {}
	_use_water(CAVE_PUMP_DRAIN_RUN)
	_notify("still_run")
	last_run_day = today()
	add_suspicion(smoke(is_night()), "smoke from the still" + (" (at night)" if is_night() else ""))
	_spend(run_minutes())
	changed.emit()
	return res

func runner_note_run() -> void:
	runs_done += 1

func jar_count() -> int:
	var n := 0
	for k in jars:
		n += int(jars[k])
	return n

# Jars are kept by "style|star" (e.g. "bourbon|4").
static func jar_key(style: String, star: int) -> String:
	return "%s|%d" % [style, star]

## `flavor` = what these taste of when it isn't just the style's own (barrels, blends).
func add_jars(style: String, star: int, n: int, flavor: Dictionary = {}) -> void:
	if n <= 0:
		return
	var k := jar_key(style, star)
	var had := int(jars.get(k, 0))
	if had <= 0:
		jar_flavors.erase(k)
	if not flavor.is_empty() or jar_flavors.has(k):
		jar_flavors[k] = SpiritFlavor.mix([{"flavor": jar_flavor(style, star), "quarts": had},
				{"flavor": flavor if not flavor.is_empty() else SpiritFlavor.of(style, star), "quarts": n}])
	jars[k] = int(jars.get(k, 0)) + n
	changed.emit()

func jar_flavor(style: String, star: int) -> Dictionary:
	return jar_flavors.get(jar_key(style, star), SpiritFlavor.of(style, star))

func jars_of(style: String, star: int) -> int:
	return int(jars.get(jar_key(style, star), 0))

## Every jar lot on hand: [{style, name, star, n}], best style + star first.
func jar_entries() -> Array:
	var out: Array = []
	for k in jars:
		var n := int(jars[k])
		if n <= 0:
			continue
		var parts: PackedStringArray = str(k).split("|")
		var style: String = parts[0] if parts.size() == 2 else "moonshine"
		var star: int = int(parts[1]) if parts.size() == 2 else int(k)
		out.append({"style": style, "name": style_name(style), "star": star, "n": n})
	out.sort_custom(func(a, b):
		var ma: float = style_mult(str(a.style))
		var mb: float = style_mult(str(b.style))
		return ma > mb or (is_equal_approx(ma, mb) and int(a.star) > int(b.star)))
	return out

# ── Suspicion ────────────────────────────────────────────────────────────────

func add_suspicion(amount: float, why: String) -> void:
	var before := suspicion
	suspicion = clampf(suspicion + amount, 0.0, SUS_MAX)
	if is_equal_approx(before, suspicion):
		return
	suspicion_log.append({"day": today(), "amount": amount, "why": why})
	while suspicion_log.size() > 8:
		suspicion_log.pop_front()
	changed.emit()
	if suspicion >= SUS_WARN and before < SUS_WARN and suspicion < SUS_MAX and not theo_warned:
		theo_warned = true
		_text("Theo", ["Fella in a pressed shirt was at the diner asking who's been buying corn. Let the still sit cold a few days."])
	elif suspicion < SUS_CALM:
		theo_warned = false
	if suspicion >= SUS_MAX and before < SUS_MAX:
		suspicion_maxed.emit()
		_book_agent()

# ── The agent ────────────────────────────────────────────────────────────────
# At 100 he's on his way, AGENT_NOTICE_DAYS later, and Theo gives you the day. Clear up first (no wash,
# no test, no jars lying about, a cold still) and he finds nothing to charge you with. Caught, it costs a
# fine, the jars and whatever's fermenting; from the second time he wrecks the still too. Barrels and
# the vat are in the cave, where he never looks. It never costs more money than you've got.
const SUS_WARN := 70.0
const SUS_CALM := 50.0
const AGENT_NOTICE_DAYS := 2
const FINES := [750.0, 2000.0]            # first time, every time after
const LEGAL_FINE_MULT := 2.0              # with a distillery's license to lose, it costs twice as much
const SUS_AFTER_CAUGHT := 30.0
const SUS_AFTER_CLEAN := 40.0
const STRIKE_FADE_DAYS := 91              # a season without trouble and he's forgotten you
const HIDE_MINUTES := 120.0

func _text(npc: String, lines: Array) -> void:
	var lr = get_node_or_null("/root/LessonRunner")
	if lr:
		lr.scheduled.append({"due_day": today(), "npc": npc, "lines": lines, "id": npc.to_lower() + "_still"})

func _book_agent() -> void:
	if agent_day >= 0 or not still_fixed:
		return
	agent_day = today() + AGENT_NOTICE_DAYS
	_text("Theo", ["It's happening. There's a revenue agent coming up to the still in %d days." % AGENT_NOTICE_DAYS,
			"Fire out, barrels in the cave, no jars, nothing in the fermenter. He can't charge you for an old pot."])

## What he'd find if he walked in now, for the still's menu and for him.
func evidence() -> Array:
	var out: Array = []
	if jar_count() > 0 and not jars_hidden:
		out.append("%d jars" % jar_count())
	if has_wash():
		out.append("a wash in the fermenter")
	if not test_wash.is_empty():
		out.append("a test in the jug")
	if last_run_day >= today() - 1:
		out.append("a still that's warm")
	return out

func next_fine() -> float:
	return float(FINES[mini(strikes, FINES.size() - 1)]) * (LEGAL_FINE_MULT if distillery_open() else 1.0)

## Is the legal distillery running? Then there's a license to lose too.
func distillery_open() -> bool:
	var d = get_node_or_null("/root/DistilleryState")
	return d != null and bool(d.still_fixed)

## Carry every jar into the cave. They can't be sold until he's been and gone.
func hide_jars() -> String:
	if agent_day < 0:
		return "Nobody's coming."
	if jars_hidden or jar_count() <= 0:
		return "There are no jars out."
	jars_hidden = true
	_spend(HIDE_MINUTES)
	changed.emit()
	return ""

## Pour out what's fermenting (the big wash and the test jug).
func dump_wash() -> void:
	wash = {}
	test_wash = {}
	changed.emit()

func _agent_visit() -> void:
	agent_day = -1
	var found := evidence()
	if found.is_empty():
		suspicion = SUS_AFTER_CLEAN
		agent_note = "The agent came by and found a cold still and nothing else. He left empty-handed."
		_text("Theo", ["He poked around for an hour and left with muddy shoes. Nicely done."])
	else:
		var em = get_node_or_null("/root/EconomyManager")
		var fine: float = minf(next_fine(), floorf(maxf(float(em.money), 0.0))) if em else 0.0
		if em:
			em.spend_money(fine)
		strikes += 1
		last_strike_day = today()
		if not jars_hidden:
			jars = {}
			jar_flavors = {}
		wash = {}
		test_wash = {}
		suspicion = SUS_AFTER_CAUGHT
		agent_note = "The agent found %s. A $%d fine, and he took what he found." % [", ".join(found), int(fine)]
		if strikes > 1:
			still_fixed = false
			agent_note += " He took an axe to the still, too."
		if distillery_open():
			var shut: int = get_node("/root/DistilleryState").suspend()
			agent_note += " And he shut the distillery for %d days." % shut
		_text("Theo", [agent_note, "The barrels in the cave are fine. He never found the way in." if strikes == 1
				else "It'll fix. It's been fixed before. Lie low a while."])
	jars_hidden = false
	theo_warned = false
	changed.emit()

## A tree came down in the forest (tree_node.gd). Near the still = lost cover.
func on_tree_felled(pos: Vector2) -> void:
	if pos.distance_to(STILL_POS) <= COVER_RADIUS:
		add_suspicion(SUS_TREE_NEAR, "a tree cut near the still")

## Driven each night by EndDayHud._advance_offscene_day_systems().
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	# yesterday the still stayed cold → things quiet down
	if last_run_day < today() - 1:
		add_suspicion(SUS_QUIET_DAY, "a quiet day")
	if valley_opened:
		add_suspicion(SUS_OPEN_PATH_DAY, "a cleared path leads to the still")
	if strikes > 0 and today() - last_strike_day >= STRIKE_FADE_DAYS:
		strikes = 0
	_hollis_night()
	if agent_day >= 0 and today() >= agent_day:
		_agent_visit()
	elif suspicion >= SUS_MAX:
		_book_agent()                 # a save from before he came round
	changed.emit()

# ── The buyer ────────────────────────────────────────────────────────────────

func buyer_here() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return tm != null and int(tm.day_of_week()) in BUYER_DAYS

func buyer_daily() -> int:
	var n := 0
	for at in BUYER_STEPS:
		if sold_total >= int(at):
			n = int(BUYER_STEPS[at])
	return n

## Jars to sell him before he takes more a day (0 = that's all he can move).
func buyer_next_step() -> int:
	for at in BUYER_STEPS:
		if sold_total < int(at):
			return int(at) - sold_total
	return 0

func buyer_jars_left_today() -> int:
	return maxi(buyer_daily() - (sold_today if sold_day == today() else 0), 0)

## Price of a jar: the star price × the style's multiplier (bourbon, kirsch… pay more).
static func price_for(star: int, style: String = "moonshine") -> float:
	var mult: float = style_mult(style)
	return round(JAR_BASE_PRICE * (1.0 + 0.2 * float(star - 3)) * mult)

## Sell `count` jars of `style` at `star` to the buyer. Returns "" on success.
func sell(style: String, star: int, count: int) -> String:
	if not buyer_here():
		return "The buyer only comes out Fridays and Saturdays."
	if jars_hidden:
		return "The jars are hidden in the cave until the agent's been."
	var sk := jar_key(style, star)
	var have := int(jars.get(sk, 0))
	count = mini(count, mini(have, buyer_jars_left_today()))
	if count <= 0:
		return "Nothing to sell." if have <= 0 else "He's taken all he'll take today."
	if sold_day != today():
		sold_day = today()
		sold_today = 0
	jars[sk] = have - count
	sold_today += count
	sold_total += count
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.add_money(price_for(star, style) * count)
	changed.emit()
	return ""

# ── Once Hollis trusts you ───────────────────────────────────────────────────
# After HOLLIS_TRUST jars sold he does two more things:
#   • special requests: a style, a star and a count by a Saturday, for REQUEST_PAY times the usual.
#     It doesn't use up what he'll take that day. Missing one, or saying no, costs nothing.
#   • the drop-off: leave up to DROP_MAX jars in a hollow stump by the back road, any day. He empties it
#     overnight and leaves DROP_PAY times the usual, but every trip gets you noticed (less at night).
const HOLLIS_TRUST := 60                 # the first of the BUYER_STEPS
const REQUEST_PAY := 1.5
const REQUEST_GAP_DAYS := 5              # between one ending and the next
const DROP_POS := Vector2(290.0, 5510.0) # by the road out, inside the exit's clearing
const DROP_MAX := 12
const DROP_PAY := 1.3
const SUS_DROP_DAY := 8.0
const SUS_DROP_NIGHT := 4.0
## What he asks for beyond what you've made: things anyone with the valley can make.
const REQUEST_STRETCH := ["bourbon", "corn_whiskey", "rye_whiskey", "wheat_whiskey", "peach_brandy", "applejack", "kirsch"]

func hollis_trusts() -> bool:
	return sold_total >= HOLLIS_TRUST

## Styles you've run before → the best star you got.
func _made_styles() -> Dictionary:
	var out := {}
	for k in recipe_notes:
		var n: Dictionary = recipe_notes[k]
		var st := str(n.get("style", ""))
		if STYLES.has(st):
			out[st] = maxi(int(out.get(st, 0)), int(n.get("star", 1)))
	return out

func _new_request() -> void:
	var made := _made_styles()
	var stretch: Array = REQUEST_STRETCH.filter(func(x): return STYLES.has(x) and not made.has(x))
	var style := "moonshine"
	var star := 3
	var weeks := 1
	if not stretch.is_empty() and (made.is_empty() or randf() < 0.3):
		style = str(stretch.pick_random())   # something new: an easy star and an extra week
		weeks = 2
	else:
		style = str(made.keys().pick_random()) if not made.is_empty() else style
		star = clampi(int(made.get(style, 3)), 3, 4)
	var n: int = [6, 8, 10, 12].pick_random()
	var tm = get_node_or_null("/root/TimeManager")
	var to_sat: int = posmod(int(BUYER_DAYS[1]) - int(tm.day_of_week()), 7) if tm else 0
	request = {"style": style, "star": star, "n": n, "due": today() + to_sat + 7 * weeks,
			"pay": round(price_for(star, style) * REQUEST_PAY) * n}
	_text("Hollis", ["Got a fella after %s. He'll pay $%d for the lot. You've got till Saturday, %d days off." % [request_text(), int(request.pay), request_days_left()]])

func request_text() -> String:
	return "" if request.is_empty() else "%d jars of %s, %d★ or better" % [int(request.n), style_name(str(request.style)).to_lower(), int(request.star)]

func request_days_left() -> int:
	return maxi(int(request.get("due", today())) - today(), 0)

## Jars on hand that would do.
func request_have() -> int:
	var n := 0
	for star in range(int(request.get("star", 9)), 6):
		n += jars_of(str(request.style), star)
	return n

func fill_request() -> String:
	if request.is_empty():
		return "He's not after anything special."
	if not buyer_here():
		return "The buyer only comes out Fridays and Saturdays."
	if jars_hidden:
		return "The jars are hidden in the cave until the agent's been."
	var left := int(request.n)
	if request_have() < left:
		return "You've got %d of the %d jars." % [request_have(), left]
	for star in range(int(request.star), 6):   # the plainest that'll do goes first
		var k := jar_key(str(request.style), star)
		var take: int = mini(left, int(jars.get(k, 0)))
		if take > 0:
			jars[k] = int(jars[k]) - take
			left -= take
	sold_total += int(request.n)
	requests_done += 1
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		em.add_money(float(request.pay))
	end_request()
	return ""

## Done, turned down or run out: he'll have another in a few days.
func end_request() -> void:
	request = {}
	next_request_day = today() + REQUEST_GAP_DAYS
	changed.emit()

func drop_price(star: int, style: String) -> float:
	return round(price_for(star, style) * DROP_PAY)

func drop_room() -> int:
	return DROP_MAX - int(drop.get("n", 0))

func drop_suspicion() -> float:
	return SUS_DROP_NIGHT if is_night() else SUS_DROP_DAY

## Leave jars in the stump. The first of the day is the trip that gets noticed.
func leave_jars(style: String, star: int, count: int) -> String:
	if not hollis_trusts():
		return "Just a hollow stump."
	if jars_hidden:
		return "The jars are hidden in the cave until the agent's been."
	count = mini(count, mini(jars_of(style, star), drop_room()))
	if count <= 0:
		return "The stump's full." if drop_room() <= 0 else "You've none of those."
	var new_trip := drop.is_empty()
	if new_trip:
		drop = {"n": 0, "pay": 0.0, "day": today()}
	jars[jar_key(style, star)] = jars_of(style, star) - count
	drop["n"] = int(drop.n) + count
	drop["pay"] = float(drop.pay) + drop_price(star, style) * count
	if new_trip:
		add_suspicion(drop_suspicion(), "a trip to the drop-off" + (" (at night)" if is_night() else ""))
	changed.emit()
	return ""

func take_drop_cash() -> float:
	var got := drop_cash
	drop_cash = 0.0
	var em = get_node_or_null("/root/EconomyManager")
	if em and got > 0.0:
		em.add_money(got)
	changed.emit()
	return got

func _hollis_night() -> void:
	if not drop.is_empty() and today() > int(drop.day):
		drop_cash += float(drop.pay)
		sold_total += int(drop.n)
		drop = {}
	if not request.is_empty() and today() > int(request.due):
		_text("Hollis", ["That fella got tired of waiting. No harm done. I'll find you another."])
		end_request()
	elif request.is_empty() and hollis_trusts() and still_fixed and today() >= next_request_day:
		_new_request()

# ── Hidden forest patches (user 11-19) ───────────────────────────────────────
# Secret plots tucked into the trees near the still. What grows here is never on
# the farm's records — fully off the books. Planting uses some of the crop as
# seed (seed potatoes / a fruit for its pits+seeds → a sapling).
#   potatoes  — one crop: ready in PATCH_CROPS.potato.grow days, then replant
#   fruit trees (apple, pear, peach, cherry) — slow to bear the first time, then
#               fruit again every `regrow` days until you dig the tree out
# Harvests go to CraftingInventory (same items as forage: "potatoes", "apples"…).
const PATCH_POSITIONS: Array = [
	# tucked inside the small rock valley (user 11-25) — same 4 slots, so saved plantings keep their index
	Vector2(1475.0, 5150.0), Vector2(1500.0, 5390.0), Vector2(1840.0, 5340.0), Vector2(1690.0, 5440.0),
]
const PATCH_CLEAR_RADIUS := 75.0
const PATCH_CROPS: Dictionary = {
	"potato": {"label": "Potatoes",    "item": "potatoes", "seed": 5,  "grow": 5, "yield": 60, "tree": false},
	"apple":  {"label": "Apple tree",  "item": "apples",   "seed": 5,  "grow": 8, "regrow": 3, "yield": 40, "tree": true},
	"pear":   {"label": "Pear tree",   "item": "pears",    "seed": 5,  "grow": 8, "regrow": 3, "yield": 40, "tree": true},
	"peach":  {"label": "Peach tree",  "item": "peaches",  "seed": 5,  "grow": 8, "regrow": 3, "yield": 40, "tree": true},
	"cherry": {"label": "Cherry tree", "item": "cherries", "seed": 5,  "grow": 9, "regrow": 3, "yield": 35, "tree": true},
}
## patch index → { crop, ready_day, harvests } ({} = empty patch)
var patches: Dictionary = {}

func patch(i: int) -> Dictionary:
	return (patches.get(str(i), {}) as Dictionary)

func patch_days_left(i: int) -> int:
	var p := patch(i)
	return maxi(int(p.get("ready_day", today())) - today(), 0) if not p.is_empty() else 0

func patch_ready(i: int) -> bool:
	return not patch(i).is_empty() and patch_days_left(i) <= 0

## Why this crop can't be planted here ("" = it can).
func can_plant(i: int, crop: String) -> String:
	if i < 0 or i >= PATCH_POSITIONS.size():
		return "No patch there."
	if not patch(i).is_empty():
		return "Something's already growing here."
	var d: Dictionary = PATCH_CROPS.get(crop, {})
	if d.is_empty():
		return "Can't grow that here."
	var c = _craft()
	var have: int = int(c.get_count(str(d.item))) if c else 0
	if have < int(d.seed):
		return "You need %d lb of %s to plant (seed)." % [int(d.seed), str(d.item)]
	return ""

func plant_patch(i: int, crop: String) -> String:
	var why := can_plant(i, crop)
	if why != "":
		return why
	var d: Dictionary = PATCH_CROPS[crop]
	var c = _craft()
	if c:
		c.remove(str(d.item), int(d.seed))
	patches[str(i)] = {"crop": crop, "ready_day": today() + int(d.grow), "harvests": 0}
	changed.emit()
	return ""

## Pick a ready patch. Potatoes empty the patch; trees fruit again later.
## Returns "" on success.
func harvest_patch(i: int) -> String:
	if not patch_ready(i):
		return "Nothing ready to pick yet."
	var p := patch(i)
	var d: Dictionary = PATCH_CROPS.get(str(p.crop), {})
	var c = _craft()
	if c:
		c.add(str(d.item), int(d.yield))
	if bool(d.get("tree", false)):
		p["ready_day"] = today() + int(d.get("regrow", 3))
		p["harvests"] = int(p.get("harvests", 0)) + 1
		patches[str(i)] = p
	else:
		patches.erase(str(i))
	changed.emit()
	return ""

func clear_patch(i: int) -> void:
	patches.erase(str(i))
	changed.emit()

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"jars_needed": true, "wash": wash.duplicate(true), "test_wash": test_wash.duplicate(true), "recipe_notes": recipe_notes.duplicate(true), "jars": jars.duplicate(), "jar_flavors": jar_flavors.duplicate(true), "suspicion": suspicion,
			"agent_day": agent_day, "strikes": strikes, "last_strike_day": last_strike_day, "theo_warned": theo_warned,
			"jars_hidden": jars_hidden, "agent_note": agent_note,
			"last_run_day": last_run_day, "sold_day": sold_day, "sold_today": sold_today, "sold_total": sold_total,
			"request": request.duplicate(), "next_request_day": next_request_day, "requests_done": requests_done,
			"drop": drop.duplicate(), "drop_cash": drop_cash,
			"still_id": still_id, "stills_owned": stills_owned.duplicate(), "thumper_owned": thumper_owned, "thumper_on": thumper_on,
			"total_jars_made": total_jars_made, "runs_done": runs_done, "fill_jugs": fill_jugs, "suspicion_log": suspicion_log.duplicate(true),
			"off_books": off_books.duplicate(), "underreported_lbs": underreported_lbs, "shrink_lbs": shrink_lbs,
			"patches": patches.duplicate(true), "cave_water_piped": cave_water_piped, "theo_pipe_used": theo_pipe_used,
			"still_found": still_found, "still_fixed": still_fixed, "valley_opened": valley_opened,
			"cave_pump": cave_pump, "cave_pump_charge": cave_pump_charge,
			"hand_pump_fixed": hand_pump_fixed, "still_water": still_water}

func load_save_data(d: Dictionary) -> void:
	patches = (d.get("patches", {}) as Dictionary).duplicate(true) if d.get("patches", {}) is Dictionary else {}
	off_books = {}
	var ob = d.get("off_books", {})
	if ob is Dictionary:
		for k in ob:
			off_books[str(k)] = float(ob[k])
	underreported_lbs = float(d.get("underreported_lbs", 0.0))
	shrink_lbs = float(d.get("shrink_lbs", 0.0))
	wash = (d.get("wash", {}) as Dictionary).duplicate(true) if d.get("wash", {}) is Dictionary else {}
	test_wash = (d.get("test_wash", {}) as Dictionary).duplicate(true)
	recipe_notes = (d.get("recipe_notes", {}) as Dictionary).duplicate(true)
	jar_flavors = (d.get("jar_flavors", {}) as Dictionary).duplicate(true)
	jars = {}
	var j = d.get("jars", {})
	if j is Dictionary:
		for k in j:
			# older saves kept jars by star only ("3") → plain moonshine
			var key: String = str(k) if str(k).find("|") >= 0 else jar_key("moonshine", int(str(k)))
			jars[key] = int(jars.get(key, 0)) + int(j[k])
	suspicion = float(d.get("suspicion", 0.0))
	agent_day = int(d.get("agent_day", -1))
	strikes = int(d.get("strikes", 0))
	last_strike_day = int(d.get("last_strike_day", -1))
	theo_warned = bool(d.get("theo_warned", false))
	jars_hidden = bool(d.get("jars_hidden", false))
	agent_note = str(d.get("agent_note", ""))
	cave_water_piped = bool(d.get("cave_water_piped", false))
	theo_pipe_used = bool(d.get("theo_pipe_used", false))
	last_run_day = int(d.get("last_run_day", -99))
	sold_day = int(d.get("sold_day", -1))
	sold_today = int(d.get("sold_today", 0))
	sold_total = int(d.get("sold_total", 0))
	request = (d.get("request", {}) as Dictionary).duplicate()
	next_request_day = int(d.get("next_request_day", -1))
	requests_done = int(d.get("requests_done", 0))
	drop = (d.get("drop", {}) as Dictionary).duplicate()
	drop_cash = float(d.get("drop_cash", 0.0))
	still_id = str(d.get("still_id", StillTypes.FIRST))
	stills_owned = (d.get("stills_owned", [StillTypes.FIRST]) as Array).duplicate()
	thumper_owned = bool(d.get("thumper_owned", false))
	thumper_on = bool(d.get("thumper_on", false))
	total_jars_made = int(d.get("total_jars_made", 0))
	runs_done = int(d.get("runs_done", mini(int(d.get("total_jars_made", 0)) / 10, NOTEBOOK_RUNS_TO_PRO)))
	fill_jugs = bool(d.get("fill_jugs", true))
	suspicion_log = (d.get("suspicion_log", []) as Array).duplicate(true) if d.get("suspicion_log", []) is Array else []
	cave_pump = bool(d.get("cave_pump", false))
	cave_pump_charge = float(d.get("cave_pump_charge", 0.0))
	still_water = clampi(int(d.get("still_water", 0)), 0, TANK_FILLS)
	# saves from before the hand pump (11-26): a still already set up keeps working
	hand_pump_fixed = bool(d.get("hand_pump_fixed", bool(d.get("still_fixed", false)) or cave_pump))
	if d.has("still_fixed"):
		still_found = bool(d.get("still_found", false))
		still_fixed = bool(d.get("still_fixed", false))
		valley_opened = bool(d.get("valley_opened", false))
	else:
		# Saves from before the valley (11-25): a player who already used the
		# still found it the old way through the forest — keep it fixed, the
		# path open, and give them water so they aren't locked out.
		var used: bool = total_jars_made > 0 or not wash.is_empty()
		still_found = used
		still_fixed = used
		valley_opened = used
		if used and not cave_pump:
			cave_water_piped = true
			cave_pump = true
			cave_pump_charge = 100.0
	# Saves from before jars were used up (11-26): a still that's been running
	# gets a crate of empties so the next run isn't blocked.
	if not d.has("jars_needed") and still_fixed:
		var c = _craft()
		if c and int(c.get_count(JAR_ITEM)) <= 0:
			c.add(JAR_ITEM, LEGACY_JARS)
	changed.emit()

func reset() -> void:
	theo_pipe_used = false
	wash = {}
	test_wash = {}
	recipe_notes = {}
	patches = {}
	off_books = {}
	underreported_lbs = 0.0
	shrink_lbs = 0.0
	jars = {}
	jar_flavors = {}
	suspicion = 0.0
	agent_day = -1
	strikes = 0
	last_strike_day = -1
	theo_warned = false
	jars_hidden = false
	agent_note = ""
	cave_water_piped = false
	still_found = false
	still_fixed = false
	valley_opened = false
	cave_pump = false
	cave_pump_charge = 0.0
	hand_pump_fixed = false
	still_water = 0
	last_run_day = -99
	sold_day = -1
	sold_today = 0
	sold_total = 0
	request = {}
	next_request_day = -1
	requests_done = 0
	drop = {}
	drop_cash = 0.0
	still_id = StillTypes.FIRST
	stills_owned = [StillTypes.FIRST]
	thumper_owned = false
	thumper_on = false
	total_jars_made = 0
	runs_done = 0
	fill_jugs = true
	suspicion_log = []
	changed.emit()
