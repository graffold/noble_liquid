# headlamp_state.gd — Autoload "HeadlampState": the HEADLAMP BATTERY is the
# cave's push-your-luck meter (user 12-02, picked). Below the Iron Seams (Band 3
# down) it's pitch dark: your headlamp drains as game time passes down there.
# Run it flat with no charged spare and you BLACK OUT — wake at the brewery the
# next morning, a day gone, and some of what you dug this trip dropped in the
# dark (CaveState.blackout_loss). So: turn back now, or gamble one more floor?
#
#   • The lamp runs on the best cell you own: the OG's old cell 3 h · a Portable
#     Battery (copper-zinc, Band 1 finds) 5 h · a Salt Battery 8 h · a Lithium
#     Battery 12 h.
#   • Charged spare Portable Batteries swap in AUTOMATICALLY when the lamp dies
#     (the spent one becomes a Flat Battery).
#   • Every morning the lamp is full again (charged at home). Flat batteries
#     only come back on a SOLAR PANEL: each Small Solar Panel you own recharges
#     one flat battery a day — on a rainy day, half of them (rounded up).
extends Node

signal changed

const CELLS := [   # best first: [item, minutes, name]
	["lithium_battery", 720.0, "Lithium Battery"],
	["salt_battery", 480.0, "Salt Battery"],
	["portable_battery", 300.0, "Portable Battery"],
]
const OLD_CELL_MIN := 180.0
const DARK_FROM_BAND := 3
const WARN_AT := [0.25, 0.1]

var charge_min: float = OLD_CELL_MIN   # SAVED
var _last_min: float = -1.0
var _warned: Dictionary = {}

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(_on_day_changed)

func _inv():
	return get_node_or_null("/root/CraftingInventory")

## The lamp's cell: [minutes, name].
func cell() -> Array:
	var inv = _inv()
	for c in CELLS:
		if inv and int(inv.get_count(String(c[0]))) > 0:
			return [float(c[1]), String(c[2])]
	return [OLD_CELL_MIN, "the OG's old cell"]

func max_min() -> float:
	return float(cell()[0])

func spares() -> int:
	var inv = _inv()
	return int(inv.get_count("portable_battery")) if inv else 0

func is_dark(row: int) -> bool:
	return CaveState.band_of_row(row) >= DARK_FROM_BAND and row > CaveState.ENTRY_ROW

func now_min() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	var d: int = int(tm.total_day_count()) if tm.has_method("total_day_count") else 1
	return float(d) * 1440.0 + float(tm._day_timer) / float(tm.REAL_SECONDS_PER_DAY) * 1440.0

## Called every frame by the cave view. Drains while you're on a dark floor.
## Returns "dead" when it's out (and no spare), "swapped" when a spare went in,
## "warn" at the low marks, else "".
func tick(row: int) -> String:
	var now := now_min()
	if not is_dark(row):
		_last_min = now
		return ""
	if _last_min < 0.0 or now < _last_min:
		_last_min = now
		return ""
	var used := now - _last_min
	_last_min = now
	if used <= 0.0:
		return ""
	return drain(used)

func drain(minutes: float) -> String:
	charge_min = maxf(0.0, charge_min - minutes)
	changed.emit()
	if charge_min <= 0.0:
		var inv = _inv()
		if spares() > 0:
			inv.remove("portable_battery", 1)
			inv.add("flat_battery", 1)
			charge_min = max_min()
			_warned.clear()
			return "swapped"
		return "dead"
	var frac := charge_min / maxf(1.0, max_min())
	for w in WARN_AT:
		if frac <= float(w) and not _warned.has(w):
			_warned[w] = true
			return "warn"
	return ""

func text() -> String:
	var m := int(charge_min)
	return "Headlamp: %dh %02dm (%s) · spares: %d" % [m / 60, m % 60, String(cell()[1]), spares()]

## Morning: the lamp's charged at home; solar panels bring flat batteries back.
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	_warned.clear()
	_last_min = -1.0
	var inv = _inv()
	if inv != null:
		var panels: int = int(inv.get_count("small_solar_panel"))
		var sea = get_node_or_null("/root/CaveSeasons")
		if sea and sea.has_method("weather_on") and int(sea.weather_on(int(sea._today()))) == 0:   # rainy
			panels = (panels + 1) / 2   # rain: half the panels (rounded up)
		var n: int = mini(panels, int(inv.get_count("flat_battery")))
		if n > 0:
			inv.remove("flat_battery", n)
			inv.add("portable_battery", n)
	charge_min = max_min()   # after the panels: a recharged battery is the lamp's cell again
	changed.emit()

func refill() -> void:
	charge_min = max_min()
	_warned.clear()
	_last_min = -1.0
	changed.emit()

func get_save_data() -> Dictionary:
	return {"charge": charge_min}

func load_save_data(d: Dictionary) -> void:
	charge_min = float(d.get("charge", max_min()))
	_last_min = -1.0
	_warned.clear()
	changed.emit()

func reset() -> void:
	charge_min = OLD_CELL_MIN
	_last_min = -1.0
	_warned.clear()
