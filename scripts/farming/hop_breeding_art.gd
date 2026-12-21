# hop_breeding_art.gd — dresses the hop nursery with its Blender-rendered art
# (tools/blender/hop_nursery/, via NurseryArt):
#   • the room backdrop (brick aisles, gravel, glass walls, staging shelf),
#   • the breeding bench (oak, copper pollen pots, seed trays, magnifier),
#   • two raised hop beds with trellis + twine — one twine per breeding slot
#     (west bed = slots 0-2, east bed = slots 3-5). Each slot's seedling bine
#     climbs its twine as it matures: seedling → climbing → flowering → mature
#     (cones), following NurseryState days growing / mature_days().
# The flat placeholder rects stay underneath for collision and are hidden once
# the art is in. Without the art it draws the old 2D stand-ins.
extends Node2D

const BENCH_SCENE := "res://scenes/hop_breeding/breeding_bench.tscn"
const BED_SCENE := "res://scenes/hop_breeding/raised_hop_bed.tscn"
const CROP_SCENE := "res://scenes/hop_breeding/hop_crop_stages.tscn"
const STAGES: Array = ["seedling", "climbing", "flowering", "mature"]

const STAGE_FOR_PROGRESS := [
	[0.00, "seedling"],
	[0.28, "climbing"],
	[0.58, "flowering"],
	[0.86, "mature"],
]
## Hop bed footprint (game px) — solid like the greenhouse beds.
const HOP_BED_SIZE := Vector2(106, 32)
const HOP_BEDS := ["RaisedHopBedWest", "RaisedHopBedEast"]
const SLOTS_PER_BED := 3
## Placeholder visuals hidden once the rendered room is in.
const PLACEHOLDERS := ["Floor", "WallTop/V", "WallLeft/V", "WallRight/V", "WallBottomLeft/V",
		"WallBottomRight/V", "DoorVisual", "Sidewalk", "BreedingBench/V", "BreedingBench/Lbl",
		"Subtitle"]

var _art := false
var _slot_sprites: Array = []   # Sprite2D per breeding slot (null if no art)
var _shown: Array = []


static func stage_for_progress(progress: float) -> String:
	var stage := "seedling"
	for row in STAGE_FOR_PROGRESS:
		if progress >= float(row[0]):
			stage = String(row[1])
	return stage


func _ns():
	return get_node_or_null("/root/NurseryState")


func _ready() -> void:
	var world := get_parent()
	_art = NurseryArt.has("greenhouse_int")
	if _art:
		_dress_room(world)
	for b in HOP_BEDS.size():
		_setup_hop_bed(world.get_node_or_null(HOP_BEDS[b]) as Node2D, b)
	var ns = _ns()
	if ns:
		ns.changed.connect(_refresh)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(func(_a = 0, _b = 0, _c = 0): _refresh())
	_refresh()
	queue_redraw()


func _dress_room(world: Node) -> void:
	var bg := NurseryArt.make("greenhouse_int", "RoomArt")
	var origin: Array = NurseryArt.meta()["greenhouse_int"].get("origin", [390, 280])
	bg.position = Vector2(float(origin[0]), float(origin[1]))
	bg.z_index = -1                       # under everything, whatever the y-sort says
	world.add_child.call_deferred(bg)
	for p in PLACEHOLDERS:
		var n := world.get_node_or_null(p) as CanvasItem
		if n:
			n.visible = false
	# the room name moves up over the hedge outside the north glass
	var title := world.get_node_or_null("Title") as Label
	if title:
		title.position.y = -40.0
		title.z_index = 2
		title.add_theme_color_override("font_outline_color", Color(0.08, 0.14, 0.08, 0.9))
		title.add_theme_constant_override("outline_size", 6)
		title.add_theme_color_override("font_color", Color(0.93, 0.97, 0.86))
	var bench := world.get_node_or_null("BreedingBench") as Node2D
	if bench:
		var spr := NurseryArt.make("breeding_bench", "BenchArt")
		if spr:
			bench.add_child(spr)
			bench.move_child(spr, 0)


func _setup_hop_bed(bed: Node2D, b: int) -> void:
	for s in SLOTS_PER_BED:
		_slot_sprites.append(null)
		_shown.append("")
	if bed == null:
		return
	var body := StaticBody2D.new()
	body.name = "BedBody"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = HOP_BED_SIZE
	cs.shape = rs
	body.add_child(cs)
	bed.add_child(body)
	if not _art:
		return
	var spr := NurseryArt.make("bed_hop", "HopBedArt")
	if spr:
		bed.add_child(spr)
	for s in SLOTS_PER_BED:
		var slot_spr := Sprite2D.new()
		slot_spr.name = "Slot%d" % (b * SLOTS_PER_BED + s)
		slot_spr.visible = false
		bed.add_child(slot_spr)
		_slot_sprites[b * SLOTS_PER_BED + s] = slot_spr


## Stage shown for breeding slot i ("" = empty / not unlocked).
func slot_stage(i: int) -> String:
	var ns = _ns()
	if ns == null or i >= ns.slot_count() or i >= ns.slots.size() or ns.slots[i] == null:
		return ""
	return NurseryArt.hop_stage(ns.slot_days_growing(i), ns.mature_days())


func _refresh() -> void:
	for i in _slot_sprites.size():
		var spr: Sprite2D = _slot_sprites[i]
		if spr == null:
			continue
		var st := slot_stage(i)
		if st == _shown[i]:
			continue
		_shown[i] = st
		var key := "hop_%d_%s" % [i % SLOTS_PER_BED, st]
		if st == "" or not NurseryArt.apply(spr, key):
			spr.visible = false
	queue_redraw()


func _draw() -> void:
	if _art:
		return
	# 2D stand-ins when the rendered art is missing.
	_draw_bench(Vector2(390, 215))
	_draw_raised_bed(Vector2(250, 340), stage_for_progress(0.15))
	_draw_raised_bed(Vector2(530, 340), stage_for_progress(0.72))


func _draw_bench(p: Vector2) -> void:
	draw_rect(Rect2(p + Vector2(-78, -18), Vector2(156, 28)), Color(0.45, 0.30, 0.16))
	draw_rect(Rect2(p + Vector2(-78, -22), Vector2(156, 6)), Color(0.72, 0.45, 0.22))
	draw_circle(p + Vector2(-40, -28), 8.0, Color(0.72, 0.42, 0.22))
	draw_circle(p + Vector2(36, -28), 7.0, Color(0.55, 0.32, 0.18))
	draw_rect(Rect2(p + Vector2(-8, -34), Vector2(16, 10)), Color(0.35, 0.55, 0.28))


func _draw_raised_bed(p: Vector2, stage: String) -> void:
	draw_rect(Rect2(p + Vector2(-54, -16), Vector2(108, 36)), Color(0.40, 0.26, 0.14))
	draw_rect(Rect2(p + Vector2(-48, -12), Vector2(96, 26)), Color(0.24, 0.16, 0.09))
	draw_line(p + Vector2(-40, -28), p + Vector2(-40, 16), Color(0.38, 0.28, 0.16), 2.0)
	draw_line(p + Vector2(40, -28), p + Vector2(40, 16), Color(0.38, 0.28, 0.16), 2.0)
	draw_line(p + Vector2(-40, -28), p + Vector2(40, -28), Color(0.55, 0.50, 0.40), 1.2)
	_draw_crop(p + Vector2(0, 8), stage)


func _draw_crop(p: Vector2, stage: String) -> void:
	var leaf := Color(0.32, 0.58, 0.24)
	match stage:
		"seedling":
			draw_line(p, p + Vector2(0, -10), leaf, 1.5)
			draw_circle(p + Vector2(-3, -10), 3.0, leaf)
			draw_circle(p + Vector2(3, -11), 3.0, leaf.lightened(0.1))
		"climbing":
			draw_line(p, p + Vector2(0, -36), leaf.darkened(0.1), 2.0)
			for i in 5:
				var y := -8.0 - float(i) * 6.0
				var s := -1.0 if i % 2 == 0 else 1.0
				draw_circle(p + Vector2(s * 5.0, y), 3.2, leaf)
		"flowering":
			draw_line(p, p + Vector2(0, -40), leaf.darkened(0.1), 2.0)
			for i in 6:
				var y := -8.0 - float(i) * 6.0
				draw_circle(p + Vector2((-1.0 if i % 2 == 0 else 1.0) * 5.0, y), 3.0, leaf)
			draw_circle(p + Vector2(6, -28), 2.4, Color(0.92, 0.88, 0.45))
			draw_circle(p + Vector2(-7, -20), 2.2, Color(0.95, 0.90, 0.55))
		_:
			draw_line(p, p + Vector2(0, -42), leaf.darkened(0.15), 2.0)
			for i in 6:
				var y := -10.0 - float(i) * 5.5
				draw_circle(p + Vector2((-1.0 if i % 2 == 0 else 1.0) * 5.0, y), 3.0, leaf)
				draw_circle(p + Vector2((-1.0 if i % 2 == 0 else 1.0) * 8.0, y + 2.0), 2.4, Color(0.72, 0.86, 0.42))
