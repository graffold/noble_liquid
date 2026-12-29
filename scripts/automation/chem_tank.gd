# chem_tank.gd — a caustic or acid tank: LevelControl's water, plus the chemical in it.
#
# Pure logic on the same plain Dictionary. The chemical is counted in ounces: `oz` is all of
# it, `mixed` the part that's spread evenly. What isn't mixed yet lies near the bottom, so
# the outlet runs strong at first and weak later.
#   by hand      pour in what you think is right and hope: the cheap way
#   going round  through its pathway's bypass (CipPathway) mixes the tank in a few minutes
#   meters       on the pathway read the strength and heat of what goes past them
#   dosing pump  feeds the tank as it goes round until the meter reads the target. Dose
#                faster than it mixes and the meter reads low, so it goes past the target.
#   heater       holds the heat you set while a temperature meter sees the tank going
#                round. Without one it's a switch, and it keeps heating until it's off.
# TankAutomation says when the pathway is this tank's to use: `loops` is its bypass and
# `meters` its conductivity meter ("" or the pipe it's on) while it is, `busy_with` is what
# has it otherwise. `can_read` and `can_feel` say if the pathway has the meters at all.
class_name ChemTank

const KINDS := {"caustic": "Caustic", "acid": "Acid"}
const PARTS := {
	"doser": {"name": "Dosing pump", "item": "dosing_pump", "buy": 180},    # or any other CipPump
	"heater": {"name": "Heater", "item": "tank_heater", "buy": 160},
}
## Where the water comes from → how warm it is (°F). "supply" is the brewery's own line,
## the one that fills the hot and cold water tanks.
const SOURCES := {"supply": 70.0, "hot": 150.0, "cold": 70.0}
const NO_TANK := {"gal": 0.0, "box": false}   # filling from a tank that isn't there

const OZ_PER_GAL_PCT := 1.28   # ounces that make a gallon 1% (as CipSession)
const MIX_TIME := 2.0          # game minutes for going round to mix in most of a dose
const STILL_TIME := 240.0      # the same with nothing moving it
const SETTLE := 2.0            # how much richer the unmixed part makes the outlet
const LOOP_GAL := 5.0          # going round needs this much, or the pump pulls air
const STILL_GOOD := 0.9        # share of the chemical a clean leaves working
const HEATER_GAL := 10.0       # and this much covers the heater
const HEAT_RATE := 2.0         # °F per game minute
const COOL_RATE := 0.05
const ROOM_F := 70.0
const PCT_MIN := 0.5
const PCT_MAX := 4.0
const EASE := 0.5              # % short of the target where the dosing pump starts to ease off
const HEAT_MIN := 80.0
const HEAT_MAX := 180.0
const BOIL_DRY := 200.0        # as hot as a heater nobody watches will get it
const TOO_HOT := 165.0         # caustic bakes the dirt on above this (as CipSession)
const LOOP_GPM := 20.0         # how fast a tank goes round the bypass, if the pump can
const HOLD := 5.0              # °F it may cool before going round to warm up again
const PAST := 1.1              # this far over the target counts as a miss

static func new_state(kind: String, factory: bool) -> Dictionary:
	var s := LevelControl.new_state(factory)
	s.merge({
		"chem": kind, "oz": 0.0, "mixed": 0.0, "temp": ROOM_F, "source": "supply", "starved": false,
		"loops": false, "meters": "", "feels": false, "can_read": false, "can_feel": false, "busy_with": "", "heat_on": false, "doser": factory, "heater": factory and kind == "caustic",
		"loop_on": true, "target": 2.0 if kind == "caustic" else 1.0, "rate": 6.0, "doser_pump": "diaphragm", "owed": 0.0, "loop_gpm": LOOP_GPM, "heat_to": 150.0,
		"dosing": false, "out_of": false, "past": false,
	})
	return s

static func is_chem(s: Dictionary) -> bool:
	return s.get("chem", "") != ""

## "hot water tank", "acid tank", ...
static func tank_name(s: Dictionary) -> String:
	if CipPathway.is_path(s):
		return "cleaning pathway %d" % s["pathway"]
	return "%s tank" % s["chem"] if is_chem(s) else "%s water tank" % ("cold" if s.get("cold", false) else "hot")

## The parts that fit this tank or pathway.
static func parts_for(s: Dictionary) -> Dictionary:
	if CipPathway.is_path(s):
		return CipPathway.PARTS
	var p := LevelControl.PARTS.duplicate()
	if is_chem(s):
		p.merge(PARTS)
		var pump: Dictionary = CipPump.KINDS[s["doser_pump"]]
		p["doser"] = {"name": PARTS["doser"]["name"], "item": pump["item"], "buy": pump["buy"]}
	return p

static func pct_of(oz: float, gal: float) -> float:
	return oz / (gal * OZ_PER_GAL_PCT) if gal > 0.01 else 0.0

## Strength if it were all mixed / what the outlet gives right now.
static func strength(s: Dictionary) -> float:
	return pct_of(s["oz"], s["gal"])

static func outlet_strength(s: Dictionary) -> float:
	return pct_of(float(s["mixed"]) + (float(s["oz"]) - float(s["mixed"])) * SETTLE, s["gal"])

static func loop_runs(s: Dictionary) -> bool:
	return s["loops"] and s["loop_on"] and float(s["gal"]) >= LOOP_GAL

## What the conductivity meter says, or -1 when it has nothing moving past it. On the
## outlet it reads what leaves the tank, on the return what has mixed on the way round.
static func reading(s: Dictionary) -> float:
	if s["meters"] == "" or not loop_runs(s):
		return -1.0
	return outlet_strength(s) if s["meters"] == "out" else pct_of(s["mixed"], s["gal"])

## The heat in words: a number if a temperature meter sees it, else what a hand would say.
static func heat_text(s: Dictionary) -> String:
	if s["feels"] and loop_runs(s):
		return "%.0f°F" % s["temp"]
	return "Feels hot" if float(s["temp"]) > 120.0 else ("Feels warm" if float(s["temp"]) > 90.0 else "Feels cold")

## No meter to go by, so the dosing pump goes by the water coming in: so much for each gallon.
static func doses_blind(s: Dictionary) -> bool:
	return s["box"] and s["doser"] and not s["can_read"]

static func holds_heat(s: Dictionary) -> bool:
	return s["heater"] and s["box"] and s["can_feel"]

static func doses_itself(s: Dictionary) -> bool:
	return s["box"] and s["doser"] and s["meters"] != "" and s["loops"]

## True when this tank has a reason to go round: something to mix in, to dose or to warm.
static func wants_loop(s: Dictionary) -> bool:
	if not s["loop_on"] or float(s["gal"]) < LOOP_GAL:
		return false
	var loose := float(s["oz"]) - float(s["mixed"])
	if holds_heat(s) and float(s["gal"]) >= HEATER_GAL and float(s["temp"]) < float(s["heat_to"]) - HOLD:
		return true
	return loose > float(s["oz"]) * 0.02 or (s["box"] and s["doser"] and s["can_read"] and not s["out_of"] and pct_of(s["mixed"], s["gal"]) < float(s["target"]) * 0.98)

## Caustic comes back from a clean: `gal` gallons with `oz` in them went out. With a meter
## on the return the valve turns as soon as it sees caustic, and again when it turns to
## water. Without one it's a guess: some goes down the drain and some rinse water gets in.
## Returns the gallons that went into the tank.
static func give_back(s: Dictionary, gal: float, oz: float, temp: float, metered: bool) -> float:
	var kept := 0.95 if metered else 0.70
	var water := 0.0 if metered else 0.25
	var fits := minf(1.0, (LevelControl.CAPACITY - float(s["gal"])) / maxf(gal * (kept + water), 0.01))
	var back := gal * (kept + water) * fits
	var chem := oz * kept * STILL_GOOD * fits
	s["temp"] = lerpf(s["temp"], temp, back / maxf(float(s["gal"]) + back, 0.01))
	s["gal"] = float(s["gal"]) + back
	s["oz"] = float(s["oz"]) + chem
	s["mixed"] = float(s["mixed"]) + chem
	return back

static func pour(s: Dictionary, oz: float) -> void:
	s["oz"] = float(s["oz"]) + oz

## Draws `gal` gallons for a clean. Returns {gal, oz}: what came, and the chemical in it.
static func draw(s: Dictionary, gal: float) -> Dictionary:
	var before: float = s["gal"]
	var got := LevelControl.take(s, gal)
	return {"gal": got, "oz": _lose(s, got, before)}

## Takes the chemical that leaves with `out` of the `had` gallons, and returns it.
static func _lose(s: Dictionary, out: float, had: float) -> float:
	if out <= 0.0 or had <= 0.0:
		return 0.0
	var part := minf(out / had, 1.0)
	var loose := float(s["oz"]) - float(s["mixed"])
	var from_mixed := float(s["mixed"]) * part
	var from_loose := loose * minf(part * SETTLE, 1.0)
	s["mixed"] = float(s["mixed"]) - from_mixed
	s["oz"] = float(s["oz"]) - from_mixed - from_loose
	return from_mixed + from_loose

## Runs the tank for `minutes`. `source` = the water tank it fills from ({} = the supply),
## `stock` = ounces of chemical on the shelf. Returns {spilled, used}.
static func step(s: Dictionary, minutes: float, source: Dictionary, stock: float) -> Dictionary:
	var spilled := false
	var used := 0.0
	while minutes > 0.0:
		var dt := minf(minutes, LevelControl.STEP)
		minutes -= LevelControl.STEP
		var had: float = s["gal"]
		var out := minf(LevelControl.DRAIN_RATE * dt, had) if s["draining"] else 0.0
		spilled = LevelControl.step(s, dt, source) or spilled
		var came := float(s["came"])
		_lose(s, out + maxf(had + came - out - LevelControl.CAPACITY, 0.0), had + came)
		if came > 0.0:
			s["temp"] = lerpf(s["temp"], SOURCES[s["source"]], came / (had + came))
		used += _dose_blind(s, came, stock - used) if doses_blind(s) else _dose(s, dt, stock - used)
		s["mixed"] = lerpf(s["mixed"], s["oz"], 1.0 - exp(-dt / (MIX_TIME * LOOP_GPM / float(s["loop_gpm"]) if loop_runs(s) else STILL_TIME)))
		_warm(s, dt)
		if not s["dosing"]:
			s["past"] = doses_itself(s) and strength(s) > float(s["target"]) * PAST
	return {"spilled": spilled, "used": used}

static func _dose(s: Dictionary, dt: float, stock: float) -> float:
	var wants := doses_itself(s) and loop_runs(s) and reading(s) < float(s["target"])
	s["out_of"] = wants and stock <= 0.0
	s["dosing"] = wants and stock > 0.0
	if not s["dosing"]:
		s["owed"] = 0.0
		return 0.0
	var pump: Dictionary = CipPump.KINDS[s["doser_pump"]]
	var ease := clampf((float(s["target"]) - reading(s)) / EASE, 0.1, 1.0)
	var owed: float = float(s["owed"]) + maxf(clampf(s["rate"], pump["lo"], pump["hi"]) * ease, pump["ease"]) * dt
	var oz := owed
	if pump["gulp"] > 0.0:
		oz = floorf(owed / float(pump["gulp"])) * float(pump["gulp"])
	s["owed"] = owed - oz
	oz = minf(oz, stock)
	pour(s, oz)
	return oz

## Right for the water that came in, give or take the pump's gulp, and never for what rinse
## water or a spill did since. A new fill starts a new count.
static func _dose_blind(s: Dictionary, came: float, stock: float) -> float:
	s["out_of"] = came > 0.0 and stock <= 0.0
	s["dosing"] = came > 0.0 and stock > 0.0
	if not s["dosing"]:
		s["owed"] = 0.0
		return 0.0
	var gulp: float = CipPump.KINDS[s["doser_pump"]]["gulp"]
	var owed: float = float(s["owed"]) + came * float(s["target"]) * OZ_PER_GAL_PCT
	var oz := owed
	if gulp > 0.0:
		oz = maxf(ceilf(owed / gulp), 0.0) * gulp
	s["owed"] = owed - oz
	oz = minf(oz, stock)
	pour(s, oz)
	return oz

static func _warm(s: Dictionary, dt: float) -> void:
	var t: float = s["temp"]
	var up_to := 0.0
	if holds_heat(s):
		up_to = s["heat_to"] if s["feels"] and loop_runs(s) else 0.0
	elif s["heater"] and s["heat_on"]:
		up_to = BOIL_DRY
	if t < up_to and float(s["gal"]) >= HEATER_GAL:
		s["temp"] = minf(t + HEAT_RATE * dt, up_to)
	else:
		s["temp"] = maxf(t - COOL_RATE * dt, ROOM_F)

## What to look at next about the chemical ("" = it's right).
static func hint(s: Dictionary) -> String:
	var what: String = KINDS[s["chem"]].to_lower()
	if float(s["gal"]) < LOOP_GAL:
		return "Fill the tank first. Going round needs %d gallons, or the pump pulls air." % int(LOOP_GAL)
	if s["out_of"]:
		return "The %s on the shelf has run out. Order more on the brewery computer." % what
	if s["heater"] and float(s["temp"]) > TOO_HOT and float(s["heat_to"]) <= TOO_HOT:
		return "It's far too hot. %s" % ("Let it cool." if holds_heat(s) or not s["heat_on"] else "Switch the heater off. A temperature meter and a control box would hold it for you.")
	if s["past"] and s["doser_pump"] != "diaphragm":
		return "It went past the target. %s A diaphragm pump puts in small, exact amounts." % ("A centrifugal pump can only dose %d oz at a time." % int(CipPump.KINDS["centrifugal"]["gulp"]) if s["doser_pump"] == "centrifugal" else "A lobe pump doses faster than this tank can mix.")
	if s["past"]:
		return "It went past the target: the dose went in faster than it could mix. Dose slower next time. More water brings it back down."
	if s["busy_with"] != "":
		return "Pathway %d is busy %s, so this tank waits its turn. A second pathway would let both run." % [s["path"], s["busy_with"]]
	if doses_blind(s) and s["doser_pump"] == "centrifugal":
		return "The dosing pump goes by the water coming in, but it can only put in %d oz at a time, so it's strong. A diaphragm pump is exact." % int(CipPump.KINDS["centrifugal"]["gulp"])
	if doses_blind(s):
		return "The dosing pump goes by the water coming in, so what's in there already isn't counted and nothing checks it. A bypass and a conductivity meter on its pathway would."
	if s["heater"] and not holds_heat(s) and float(s["temp"]) < float(s["heat_to"]) - HOLD:
		return "%s With a control box and a temperature meter on its pathway, the tank would hold %.0f°F by itself." % ["The heater is on, and stays on until you switch it off." if s["heat_on"] else "The heater is off.", s["heat_to"]]
	if s["chem"] == "acid" and s["heater"] and s["heat_on"]:
		return "Acid does its job cold, so heating it does nothing for the clean."
	if doses_itself(s):
		if not s["loop_on"]:
			return "The tank isn't going round, so the meter can't see it and nothing is dosed."
		return ""
	if not s["loops"]:
		if float(s["oz"]) > 0.0 and float(s["oz"]) - float(s["mixed"]) > float(s["oz"]) * 0.15:
			return "The %s is lying at the bottom. The first clean gets it strong and later ones weak. Going round a pathway with a bypass evens it out." % what
		return "Pouring by hand is cheap, but it's a guess. About %.1f oz a gallon makes %.0f%%." % [float(s["target"]) * OZ_PER_GAL_PCT, s["target"]]
	if s["meters"] == "":
		return "Going round mixes it, but no conductivity meter sees it. Put one on the pathway, on the skid side of the bypass."
	return "You can see the strength. A dosing pump and a control box would keep it there for you."
