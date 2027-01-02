# pipe_meters.gd — what's inside the pipe, and the meters that read it.
#
# Every part remembers what stands in it (ConnectablePart.holds: what, how warm it went in and
# when, {} = air). Beer and wort fill it as far as the open valves let them (HardPipe.beer_through),
# a wash leaves water. A dead leg keeps what it had.
#
# Meters go on any pipe or fitting (ConnectablePart.meters) and on tanks (`meters` there). A meter
# knows nothing but what is at its own spot. They're the cleaning pathway's meters, and on a tank
# a radar level sensor too. Fitted in plumbing mode; anything that wants a number asks reading().
class_name PipeMeters

const ON_PIPE := ["conductivity", "temperature", "flow", "turbidity"]
const ON_TANK := ["level", "temperature", "turbidity", "conductivity"]
const LEVEL := {"name": "Radar level sensor", "item": "radar_level_sensor", "buy": 220, "pic": "part_radar"}

## Conductivity in mS and how cloudy (0 clear … 1 you can't see through it).
const FLUIDS := {
	"water": {"ms": 0.3, "cloudy": 0.0},
	"wort": {"ms": 2.6, "cloudy": 0.35},
	"beer": {"ms": 1.9, "cloudy": 0.25},
	"trub": {"ms": 1.9, "cloudy": 1.0},
	"yeast": {"ms": 1.9, "cloudy": 0.72},
	"caustic": {"ms": 85.0, "cloudy": 0.10},
}
const ROOM_F := 68.0
const COOLS_IN := 60.0          # minutes for most of the heat to leave a pipe
const BBT_F := 34.0
const PIC_SCALE := 0.13         # the pathway's pictures, at a pipe's size
const TANK_SCALE := 0.10        # and on a tank's shell

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func _now() -> float:
	return _root().get_node("CipSupplies").now_gm()

static func kind(type: String) -> Dictionary:
	return LEVEL if type == "level" else CipPathway.METERS[type]

# ─── What's inside ───────────────────────────────────────────────────────────

static func fluid(what: String, temp_f: float, cloudy := -1.0) -> Dictionary:
	return {"what": what, "temp": temp_f, "at": _now(), "cloudy": cloudy if cloudy >= 0.0 else float(FLUIDS[what]["cloudy"])}

## `what` fills these parts.
static func fill(parts: Array[ConnectablePart], what: Dictionary) -> void:
	for p in parts:
		p.holds = what.duplicate()

## `gal` gallons go past these parts: their flow meters add them up.
static func flowed(parts: Array[ConnectablePart], gal: float) -> void:
	for p in parts:
		for m: Dictionary in p.meters:
			if m["type"] == "flow":
				m["seen"] = float(m.get("seen", 0.0)) + gal

## What stands in a part now ({} = air). Caustic is rinsed out at the end of its wash, and
## what stands in a pipe takes on the warmth of the room.
static func inside(part: ConnectablePart) -> Dictionary:
	if part.holds.is_empty():
		return {}
	var h: Dictionary = part.holds.duplicate()
	if h["what"] == "caustic" and not HardPipe.being_cleaned(part):
		h = fluid("water", ROOM_F)
	h["temp"] = ROOM_F + (float(h["temp"]) - ROOM_F) * exp(-maxf(_now() - float(h["at"]), 0.0) / COOLS_IN)
	return h

## The same for a tank, with "level" 0 … 1.
static func in_tank(tank: Node) -> Dictionary:
	if tank.has_method("contents"):            # a yeast prop tank
		return tank.contents()
	var level: float = tank.beer_fill_fraction()
	if level <= 0.0:
		return {"level": 0.0}
	var temp := BBT_F
	var cloudy := float((tank.batch_data as Dictionary).get("post_filter_turbidity", FLUIDS["beer"]["cloudy"]))
	if tank is FermentorTank:
		temp = tank.current_temp_f
		cloudy = tank.cloudiness()
	return {"what": "beer", "temp": temp, "cloudy": cloudy, "level": level}

# ─── Meters ──────────────────────────────────────────────────────────────────

static func can_fit(on: Node, type: String) -> bool:
	if on.meters.any(func(m: Dictionary) -> bool: return m["type"] == type):
		return false
	if on is ConnectablePart and on.pump != "":
		return false                           # there's no room beside a pump
	return ON_PIPE.has(type) and not on._is_valve_part() if on is ConnectablePart else ON_TANK.has(type)

## Out of the inventory, or bought.
static func fit(on: Node, type: String) -> Dictionary:
	if not can_fit(on, type):
		return {"ok": false, "msg": "That doesn't go on there."}
	var k := kind(type)
	var em := _root().get_node("EconomyManager")
	if not _root().get_node("CraftingInventory").remove(k["item"]):
		if not em.can_afford(float(k["buy"])):
			return {"ok": false, "msg": "You can't afford that."}
		em.spend_money(float(k["buy"]))
	on.meters.append({"type": type, "seen": 0.0})
	show_on(on)
	return {"ok": true, "msg": "%s fitted." % k["name"]}

static func take_off(on: Node, type: String) -> Dictionary:
	for m: Dictionary in on.meters:
		if m["type"] == type:
			on.meters.erase(m)
			_root().get_node("CraftingInventory").add(kind(type)["item"])
			show_on(on)
			return {"ok": true, "msg": "%s is back on the shelf." % kind(type)["name"]}
	return {"ok": false, "msg": "There's none on there."}

static func take_all_off(on: Node) -> void:
	for m: Dictionary in on.meters.duplicate():
		take_off(on, m["type"])

## The number a meter of `type` shows there (NAN = none fitted, or nothing to read).
## mS, °F, gallons seen, and 0 … 1 for cloudiness and level.
static func reading(on: Node, type: String) -> float:
	for m: Dictionary in on.meters:
		if m["type"] == type:
			if type == "flow":
				return float(m.get("seen", 0.0))
			var h := inside(on) if on is ConnectablePart else in_tank(on)
			if type == "level":
				return h["level"]
			if not h.has("what"):
				return NAN
			match type:
				"conductivity": return float(h.get("ms", FLUIDS[h["what"]]["ms"]))
				"temperature": return float(h["temp"])
				"turbidity": return float(h["cloudy"])
	return NAN

static func text(on: Node, type: String) -> String:
	var v := reading(on, type)
	if is_nan(v):
		return "nothing to read"
	match type:
		"conductivity": return "%.1f mS" % v
		"temperature": return "%.0f°F" % v
		"flow": return "%.0f gal" % v
		"turbidity": return "%.0f%% cloudy" % (v * 100.0)
	return "%.0f%% full" % (v * 100.0)

# ─── On the floor ────────────────────────────────────────────────────────────

## The middle of the row of meters: on the pipe, or low on the tank's shell.
static func spot(on: Node) -> Vector2:
	return (on as Node2D).global_position if on is ConnectablePart else HeaderRouter.default_valve(on).global_position + Vector2(0, -44)

static func show_on(on: Node) -> void:
	var old := on.get_node_or_null("Meters")
	if old != null:
		old.free()
	if on.meters.is_empty():
		return
	var row := Node2D.new()
	row.name = "Meters"
	row.z_index = 1
	on.add_child(row)
	row.global_position = spot(on)
	for i: int in on.meters.size():
		var s := Sprite2D.new()
		var pic: Texture2D = load(HotWaterTankArt.DIR + kind(on.meters[i]["type"])["pic"] + ".png")
		var used := Rect2(pic.get_image().get_used_rect())
		s.texture = pic
		s.region_enabled = true
		s.region_rect = used
		s.scale = Vector2.ONE * (PIC_SCALE if on is ConnectablePart else TANK_SCALE)
		s.position.x = (i - (on.meters.size() - 1) * 0.5) * (12.0 if on is ConnectablePart else 9.0)
		row.add_child(s)

## Meters as they come out of a save.
static func from_save(list: Array) -> Array:
	return list.filter(func(m: Variant) -> bool: return m is Dictionary and (ON_PIPE + ON_TANK).has(m.get("type", "")))
