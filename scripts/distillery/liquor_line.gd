# liquor_line.gd — the legal distillery's bottling line (in distillery.tscn). Until you buy it, it's a
# marked spot on the floor. It's drawn by the beer lines' PackagingLineArt, with a pallet of empty
# liquor bottles at the start and boxes of full ones at the end. DistilleryState does the bottling.
extends "res://scripts/distillery/distillery_spot.gd"

const AMBER := Color(0.80, 0.46, 0.16)
const CLEAR := Color(0.80, 0.88, 0.90)
const CASES_FULL := 40                    # bottles in each layer of boxes on the end pallet

var art: PackagingLineArt = null
var _spot: Sprite2D
var _glass: Sprite2D
var _cases: Sprite2D
var _shape := CollisionShape2D.new()
var _done: int = 0

func _ready() -> void:
	super()
	var half := PackagingLineSpec.size_px(PackagingLineSpec.LIQUOR, 0) * 0.5
	_spot = _pic(Vector2.ZERO)
	art = PackagingLineArt.new()
	art.setup(PackagingLineSpec.LIQUOR, 0)
	art.in_pads = PackagingLineSpec.in_pad_offsets(half, 1)
	art.out_pads = PackagingLineSpec.out_pad_offsets(half, 1)
	_glass = _pic(art.in_pads[0])
	_cases = _pic(art.out_pads[0])
	add_child(art)
	art.z_index = 0
	var body := StaticBody2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(art.out_pads[0].x - art.in_pads[0].x + PackagingLineSpec.PAD_W, half.y * 2.0)
	_shape.shape = rs
	body.add_child(_shape)
	add_child(body)
	var ds = get_node("/root/DistilleryState")
	ds.changed.connect(_show)
	get_node("/root/CraftingInventory").changed.connect(_show)
	_done = int(ds.line.get("done", 0))
	_show()

func _process(_delta: float) -> void:
	art.running = get_node("/root/DistilleryState").line_running()

func _show() -> void:
	var ds = get_node("/root/DistilleryState")
	art.visible = ds.line_owned
	_shape.set_deferred("disabled", not ds.line_owned)
	_spot.visible = not ds.line_owned
	_put(_spot, "liq_spot")
	_glass.visible = ds.line_owned
	_cases.visible = ds.line_owned
	if not ds.line_owned:
		return
	# what's still to come off the pallet counts as on it
	var empties: int = ds.glass() + int(ds.line.get("left", 0)) * Distillery.BOTTLES_PER_CASE
	_put(_glass, "liq_glass_%d" % clampi(ceili(empties * 3.0 / Distillery.GLASS_PALLET), 0, 3))
	var full := 0
	for k in ds.bottles:
		full += int(ds.bottles[k])
	var layers := clampi(ceili(float(full) / CASES_FULL), 0, 3)
	_put(_cases, "liq_cases_%d" % layers if layers > 0 else "liq_glass_0")
	var done := int(ds.line.get("done", 0))
	for i in maxi(done - _done, 0) / Distillery.BOTTLES_PER_CASE:
		art.on_case_produced()
	_done = done
	if not ds.line.is_empty():
		var style := str(Distillery.split_key(str(ds.line.key)).style)
		art.spirit_color = AMBER if Distillery.family_of(style) == "whiskey" else CLEAR
		art.brand_color = Color(str(ds.label_for(style).color))

func _pic(at: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.position = at
	s.scale = Vector2(0.5, 0.5)
	s.centered = false
	add_child(s)
	return s

func _put(s: Sprite2D, key: String) -> void:
	var m: Dictionary = PackagingLineArt._load_meta()[key]
	s.texture = PackagingLineArt._tex(key)
	s.offset = -Vector2(float(m.anchor[0]), float(m.anchor[1]))
