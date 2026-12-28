# cozy_brewery.gd — a neat, finished-looking brewery to walk around in (user 12-28: "make a
# cozy layout of brewery with different size and style tanks … rows, including the front and
# back rows, of FV").
#
# Naming a new brewery "Test Cozy" builds it (TestSetup). It is a floor a player could
# make: everything goes down through VesselMoveManager's own placing rules, and the starter
# tanks, brewhouse and packaging lines are all still there.
#
#   block 1   tall uprights facing the brewhouse (you see their backs), and back to back
#             with them a front row of stubbies and little ones, with a way through the middle
#   aisle
#   block 2   lager tanks lying down (the big ones racked), facing the aisle, and a front row of little ones
#   sides     bright tanks at their keg zones
# Tall behind short, so both rows of a block show. Nothing over 30 BBL, so the tanks are
# still seen from the front (TankView).
class_name CozyBrewery

const AWAY := Vector2(-3000, -3000)
const FLOOR := "8f6750"                       # warm brown hex tile
# TankPaint dicts: {c: colour, f: finish} (3 = metallic, 7 = satin)
const CREAM := {"body": {"c": [0.93, 0.86, 0.72], "f": 7}, "trim": {"c": [0.80, 0.46, 0.26], "f": 3}}
const GREEN := {"body": {"c": [0.24, 0.42, 0.30], "f": 7}, "trim": {"c": [0.86, 0.68, 0.26], "f": 3}}
const RED := {"body": {"c": [0.62, 0.20, 0.15], "f": 7}, "trim": {"c": [0.93, 0.86, 0.72], "f": 7}}
const TEAL := {"body": {"c": [0.20, 0.46, 0.48], "f": 7}, "trim": {"c": [0.80, 0.46, 0.26], "f": 3}}

## front = where a row's south edge lines up; x = the first tank's left edge; north = faces
## away from us. Tanks: "15" upright, "15s" stubby, "15h" lying, "+15h" racked on
## the one before, "15b" bright, or the name of a starter tank to move here.
const ROWS := [
	{"front": 465.0, "x": 58.0, "gap": 20.0, "paint": CREAM, "north": true, "tanks": ["30", "15", "15", "15", "15"]},
	{"front": 465.0, "x": 560.0, "gap": 20.0, "paint": CREAM, "north": true, "tanks": ["15", "15", "15", "30", "30"]},
	{"front": 562.0, "x": 58.0, "gap": 20.0, "paint": GREEN, "tanks": ["15s", "FV1", "15s", "FV2", "15s"]},
	{"front": 562.0, "x": 560.0, "gap": 20.0, "paint": GREEN, "tanks": ["15s", "FV3", "15s", "FV4", "15s"]},
	{"front": 735.0, "x": 420.0, "gap": 26.0, "paint": RED, "north": true, "tanks": ["30h", "+30h", "15h", "5h"]},
	{"front": 796.0, "x": 420.0, "gap": 30.0, "paint": CREAM, "tanks": ["5", "5", "5", "5", "5", "5"]},
	{"front": 700.0, "x": 88.0, "gap": 77.0, "paint": TEAL, "tanks": ["BBT1", "BBT2"]},
	{"front": 745.0, "x": 900.0, "gap": 26.0, "paint": TEAL, "tanks": ["15b", "30b"]},
]
const NAMES := ["Maple", "Juniper", "Hazel", "Willow", "Alder", "Rowan", "Birch", "Aspen", "Linden", "Elder",
	"Toad", "Pip", "Bramble", "Squeak", "Badger", "Otter", "Clover", "Hedgehog", "Thistle", "Mole",
	"Hansel", "Gretel", "Old Fritz", "Moritz", "Acorn", "Button", "Biscuit", "Crumb", "Nutmeg", "Pebble",
	"Brook", "Rill", "Beck", "River"]
## Starter kit that stands where the rows go → its new spot.
const MOVED := {"CipPump": Vector2(500, 235), "MaltStagingArea": Vector2(700, 178), "SwingPanelA": Vector2(350, 845),
	"DEFilter1": Vector2(350, 660)}

## Brewery gear lying about: [item, spot, turned round]
const GEAR := [["coil_wine", Vector2(150, 612), false], ["hose_run", Vector2(330, 590), false], ["station", Vector2(518, 520), false],
	["sign", Vector2(640, 640), false], ["trolley", Vector2(860, 618), false], ["ladder", Vector2(1040, 500), false],
	["boots", Vector2(980, 575), false], ["bucket", Vector2(255, 640), false], ["kegs", Vector2(490, 840), false],
	["coil_blue", Vector2(640, 840), true], ["co2", Vector2(1085, 640), false]]

## Build it in the open brewery. Returns {tanks, refused (what the game wouldn't allow)}.
static func build(tree: SceneTree) -> Dictionary:
	var out := {"tanks": [], "refused": []}
	var brewery := tree.current_scene.get_node_or_null("World/Brewery")
	var vmm := tree.root.get_node_or_null("VesselMoveManager")
	if brewery == null or vmm == null:
		push_warning("[CozyBrewery] No brewery here — nothing built.")
		return out
	tree.root.get_node("SiteGrid").set_all_epoxy_style("brewery", "hex", FLOOR)
	for c in brewery.get_children():          # the painted "(FV 5)" spots and headings
		if c is Control and ("Slot" in c.name or "Expand" in c.name or c.name in ["FVTitle", "BBTTitle", "BottleTitle"]):
			c.hide()
	# out of the way first, so a starter piece can't block another one's new spot
	for n in ["FV1", "FV2", "FV3", "FV4", "BBT1", "BBT2"] + MOVED.keys():
		if brewery.has_node(n):
			brewery.get_node(n).global_position = AWAY
	for r: Dictionary in ROWS:
		var x: float = r["x"]
		var below: Node2D = null
		for spec: String in r["tanks"]:
			var t := _tank(tree, brewery, spec)
			t.set("custom_name", NAMES[out["tanks"].size()])
			t.call("set_paint", r["paint"])
			if r.get("north", false):
				t.call("set_facing", "north")
			var foot: Rect2 = t.call("footprint_rect_global")
			var at := t.global_position + Vector2(x, float(r["front"]) - foot.size.y) - foot.position
			if spec.begins_with("+"):
				at = below.global_position - Vector2(0, t.call("stack_pitch_px"))
			else:
				x += foot.size.x + float(r["gap"])
			_put(vmm, t, at, out)
			below = t
			vmm._tanks_moved_today.erase(vmm.tank_lock_key(t))      # settled: ready to fill today
			out["tanks"].append(t)
	for n: String in MOVED:
		if brewery.has_node(n):
			_put(vmm, brewery.get_node(n), MOVED[n], out)
	_set_out_gear(tree)
	return out

## A moment later, so the gear sees the tanks where they stand now.
static func _set_out_gear(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.physics_frame
	for g: Array in GEAR:
		var why := CellarGear.blocked(tree, g[0], g[1], g[2])
		if why == "":
			CellarGear.put(tree, g[0], g[1], g[2])
		else:
			push_warning("[CozyBrewery] no room for %s: %s" % [g[0], why])

## Put it down the way the player does, or note why the game said no.
static func _put(vmm: Node, n: Node2D, at: Vector2, out: Dictionary) -> void:
	vmm.start_move(n)
	vmm._try_place(at)
	if vmm.is_moving:
		out["refused"].append("%s: %s" % [n.name, vmm._reject_reason])
		vmm.cancel_move()

static func _tank(tree: SceneTree, brewery: Node, spec: String) -> Node2D:
	if brewery.has_node(spec):
		return brewery.get_node(spec)
	var bbl := int(spec)
	var t: Node2D
	if spec.ends_with("b"):
		t = VesselFactory.create_bright_tank(VesselFactory.next_bright_tank_id(tree), bbl, AWAY)
	else:
		var dims := VesselFactory.horizontal_dims(bbl) if spec.ends_with("h") \
				else VesselFactory.fermentor_dims(bbl, "stubby" if spec.ends_with("s") else "normal")
		t = VesselFactory.create_fermentor(VesselFactory.next_fermentor_id(tree), bbl, AWAY, dims)
	brewery.add_child(t)
	return t
