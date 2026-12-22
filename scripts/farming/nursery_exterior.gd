# nursery_exterior.gd — the hop nursery seen from outside (outside.tscn,
# World/Nursery): a Blender-rendered Victorian glasshouse on the old 200 x 160
# footprint (tools/blender/hop_nursery/exterior.py), drawn like the brewery's
# outbuildings: the building at z 6 (over the player, so it hides you when you
# walk behind it) and its flagstone path + ground shadow at z 4 (under you).
#
# The glass is see-through, and what you see through it is what's REALLY
# growing inside. The building comes in two layers with the live contents
# sandwiched between them:
#   greenhouse_ext_back  floor + north wall + staging shelf (behind the plants)
#   Inside               a small copy of the room's layout: the six greenhouse
#                        beds with each plant at its current growth stage
#                        (GreenhouseState), the two hop beds with each breeding
#                        slot's bine (NurseryState), and the breeding bench
#   greenhouse_ext       the front: south gable + doors, side walls, glazed roof
# Inside updates whenever you plant, harvest, cross or a day passes.
# Hides the flat placeholder box once the art is in; the collision box and the
# Entrance door stay as they were.
extends Node2D

const PLACEHOLDERS := ["V", "DoorVisual", "Sidewalk", "L", "L2", "EnterLbl"]

## The inside is bigger than the glasshouse looks (a cozy-game classic): the
## room's layout is shrunk by INSIDE_SCALE about its centre to fit the footprint,
## and the beds + plants drawn a little larger (SPRITE_SCALE) so they read
## through the glass.
const INSIDE_SCALE := 0.27
const SPRITE_SCALE := 0.34
const ROOM_CENTER := Vector2(390, 280)      # hop_nursery.tscn room centre
const HOP_BED_POSITIONS := [Vector2(250, 340), Vector2(530, 340)]   # RaisedHopBedWest / East
const BENCH_POSITION := Vector2(390, 215)                           # BreedingBench
const SLOTS_PER_BED := 3

var _inside: Node2D = null
var _shown := ""      # signature of what's drawn, so a refresh only rebuilds on change


func _ready() -> void:
	var house := NurseryArt.make("greenhouse_ext", "GreenhouseArt")
	if house == null:
		return
	var ground := NurseryArt.make("greenhouse_ext_ground", "GreenhouseGround")
	if ground:
		ground.z_index = 4
		add_child(ground)
	var back := NurseryArt.make("greenhouse_ext_back", "GreenhouseBack")
	if back:
		back.z_index = 6
		add_child(back)
		_inside = Node2D.new()
		_inside.name = "Inside"
		_inside.z_index = 6
		_inside.y_sort_enabled = true
		add_child(_inside)
	house.z_index = 6
	add_child(house)
	var building := get_parent()
	for p in PLACEHOLDERS:
		var n := building.get_node_or_null(p) as CanvasItem
		if n:
			n.visible = false
	if _inside == null:
		return
	var gs = get_node_or_null("/root/GreenhouseState")
	if gs:
		gs.changed.connect(refresh)
	var ns = get_node_or_null("/root/NurseryState")
	if ns:
		ns.changed.connect(refresh)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(func(_a = 0, _b = 0, _c = 0): refresh())
	refresh()


## Where a point of the hop nursery room lands inside the glasshouse.
static func room_to_inside(p: Vector2) -> Vector2:
	return (p - ROOM_CENTER) * INSIDE_SCALE


## Sprite keys for what's inside right now: [[position, [keys...]], ...]
## (each entry is one y-sorted spot; its keys draw back to front).
func contents() -> Array:
	var out: Array = []
	var gs = get_node_or_null("/root/GreenhouseState")
	var bed_pos: Array = preload("res://scripts/farming/greenhouse_beds.gd").POSITIONS
	var n: int = gs.BED_COUNT if gs else bed_pos.size()
	for i in mini(n, bed_pos.size()):
		var keys := ["bed_greenhouse"]
		var plant := NurseryArt.bed_key(gs, i)
		if plant != "":
			keys.append(plant)
		out.append([room_to_inside(bed_pos[i]), keys])
	var ns = get_node_or_null("/root/NurseryState")
	for b in HOP_BED_POSITIONS.size():
		var keys := ["bed_hop"]
		for s in SLOTS_PER_BED:
			var st := NurseryArt.hop_slot_stage(ns, b * SLOTS_PER_BED + s)
			if st != "":
				keys.append("hop_%d_%s" % [s, st])
		out.append([room_to_inside(HOP_BED_POSITIONS[b]), keys])
	out.append([room_to_inside(BENCH_POSITION), ["breeding_bench"]])
	return out


func refresh() -> void:
	if _inside == null:
		return
	var items := contents()
	var sig := str(items)
	if sig == _shown:
		return
	_shown = sig
	for c in _inside.get_children():
		c.queue_free()
	for item in items:
		var spot := Node2D.new()
		spot.position = item[0]
		spot.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
		for key in item[1]:
			var spr := NurseryArt.make(String(key))
			if spr:
				spot.add_child(spr)
		_inside.add_child(spot)
