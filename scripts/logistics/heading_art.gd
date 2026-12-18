extends Node2D
class_name HeadingArt
## Blender sprites for a vehicle that turns freely (user 12-03: forklift + pallet jack
## remade in Blender — art work/forklift 3d/build_forklift.py).
##
## The art is rendered at N_HEAD (32) screen headings in the house 30° look, several
## LAYERS per heading (shadow / body / front / carriage / tines …) that the owner stacks
## with z_index so a carried pallet slots in between. This node is a direct child of
## the vehicle (whose rotation = its heading, forks along local -Y):
##   • picks the frame nearest the heading AS SEEN ON SCREEN (vehicle rotation minus
##     the TaproomView camera angle, so it also works in the turned open-taproom view),
##   • counter-rotates itself by that frame's angle, so the frame draws upright and only
##     the < ±5.6° remainder turns the sprite (the footprint stays glued to the body),
##   • lifts the layers named in `lift_roles` by `lift` px straight up the screen.

const N_HEAD := 32
const STEP := TAU / N_HEAD

var art_dir := ""
var meta: Dictionary = {}
var lift := 0.0
var lift_roles: Array = []
var _files: Dictionary = {}      # role -> file stem (e.g. "back" -> "yellow_back")
var _spr: Dictionary = {}        # role -> Sprite2D
var _k := -1
var _lift_shown := -1.0

static var _metas: Dictionary = {}

static func load_meta(path: String) -> Dictionary:
	if not _metas.has(path):
		var m = null
		if FileAccess.file_exists(path):
			m = JSON.parse_string(FileAccess.get_file_as_string(path))
		_metas[path] = m if m is Dictionary else {}
	return _metas[path]

## roles: Array of [role, file_stem]. Returns false (and builds nothing) if the art
## isn't there, so the caller can keep its placeholder.
func setup(dir: String, meta_file: String, roles: Array) -> bool:
	art_dir = dir
	meta = load_meta(dir + meta_file)
	if meta.is_empty() or not (meta.get("frames") is Array) or (meta["frames"] as Array).size() < N_HEAD:
		return false
	for r in roles:
		var s := Sprite2D.new()
		s.name = "Art_" + str(r[0])
		s.centered = false
		s.scale = Vector2.ONE / float(meta.get("scale", 2))
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(s)
		_spr[r[0]] = s
		_files[r[0]] = r[1]
	refresh()
	return true

func sprite(role: String) -> Sprite2D:
	return _spr.get(role)

## The vehicle's heading as it looks on screen (radians, clockwise from screen-up).
func screen_heading() -> float:
	var par := get_parent() as Node2D
	var a := 0.0
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		a = float(tv.get("angle"))
	return (par.global_rotation if par else 0.0) - a

func frame_index() -> int:
	return posmod(int(round(screen_heading() / STEP)), N_HEAD)

## Forks pointing down the screen (toward the camera) → they and their load are in
## front of the body; up the screen → behind it.
func forks_toward_camera() -> bool:
	return cos(frame_index() * STEP) < 0.0

## Remainder between the true screen heading and the frame shown (for upright extras).
func residual() -> float:
	return wrapf(screen_heading() - frame_index() * STEP, -PI, PI)

func _frame() -> Dictionary:
	return meta["frames"][_k] if _k >= 0 else {}

func _anchor() -> Vector2:
	var a: Array = _frame().get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1]))

## A point the meta stores in frame px (e.g. "hip") → this node's local px.
func meta_point(key: String) -> Vector2:
	var p = _frame().get(key)
	if not (p is Array):
		return Vector2.ZERO
	return (Vector2(float(p[0]), float(p[1])) - _anchor()) / float(meta.get("scale", 2))

func _process(_d: float) -> void:
	refresh()

func refresh() -> void:
	if meta.is_empty():
		return
	var k := frame_index()
	rotation = -k * STEP
	if k != _k:
		_k = k
		var f: Dictionary = _frame()
		var an := _anchor()
		var layers: Dictionary = f.get("layers", {})
		for role in _spr:
			var s: Sprite2D = _spr[role]
			var stem: String = _files[role]
			var r = layers.get(stem)
			if not (r is Array):
				s.visible = false
				continue
			var p := "%s%s_%02d.png" % [art_dir, stem, k]
			if not ResourceLoader.exists(p):
				s.visible = false
				continue
			s.texture = load(p)
			s.offset = Vector2(float(r[0]), float(r[1])) - an
			s.visible = true
		_lift_shown = -1.0
	if _lift_shown != lift:
		_lift_shown = lift
		for role in _spr:
			(_spr[role] as Sprite2D).position = Vector2(0, -lift) if role in lift_roles else Vector2.ZERO

## World-space vector that points straight up the screen (for lifting a load).
func screen_up_world() -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	var a: float = float(tv.get("angle")) if tv else 0.0
	return Vector2.UP.rotated(a)
