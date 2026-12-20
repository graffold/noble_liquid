# hop_breeding_art.gd — places breeding-house 3D art in the 2D hop nursery:
# wood/copper benches, raised hop beds, and multi-stage hop crops
# (seedling → climbing bine → flowering/pollen → mature cones).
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


static func stage_for_progress(progress: float) -> String:
	var stage := "seedling"
	for row in STAGE_FOR_PROGRESS:
		if progress >= float(row[0]):
			stage = String(row[1])
	return stage


func _ready() -> void:
	_spawn_bed(Vector2(250, 340), 0.15)
	_spawn_bed(Vector2(530, 340), 0.72)
	queue_redraw()


func _spawn_bed(pos: Vector2, progress: float) -> void:
	var bed := Node2D.new()
	bed.position = pos
	bed.name = "RaisedHopBed"
	add_child(bed)
	var crop := Node2D.new()
	crop.name = "HopCrop_%s" % stage_for_progress(progress)
	bed.add_child(crop)
	bed.set_meta("stage", stage_for_progress(progress))
	bed.set_meta("progress", progress)


func _draw() -> void:
	# 2D stand-ins so the nursery reads even before the 3D meshes are instanced.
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
