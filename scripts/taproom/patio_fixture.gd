extends Node2D
class_name PatioFixture
## A fixed patio fixture (glass storage / glass sink by the container bar). Origin =
## the floor under its footprint centre, front facing room south (toward the patio).
## GlassStorageArt reads `facing` / `facing_changed` from its parent, like it does
## from the movable indoor unit (RotatableFixture) — these just never move.

signal facing_changed(facing: String)

var facing := "south"
var _sink: Sprite2D = null
var _sink_meta: Dictionary = {}

## The way the front points, in room axes.
func front_vec() -> Vector2:
	match facing:
		"west": return Vector2(-1, 0)
		"north": return Vector2(0, -1)
		"east": return Vector2(1, 0)
	return Vector2(0, 1)

func is_sideways() -> bool:
	return facing == "east" or facing == "west"

## size = (along the front, depth) — turned to room axes for an east/west facing.
func add_solid(size: Vector2) -> void:
	set_meta("depth", size.y)
	if is_sideways():
		size = Vector2(size.y, size.x)
	var b := StaticBody2D.new()
	b.name = "SolidBody"
	var cs := CollisionShape2D.new()
	cs.name = "Col"
	var sh := RectangleShape2D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	add_child(b)

func add_interact(script: Script, size: Vector2, title: String, hint: String) -> void:
	var depth: float = float(get_meta("depth", 40.0))
	var a := Area2D.new()
	a.name = "InteractArea"
	a.input_pickable = true
	a.collision_layer = 0
	a.collision_mask = 3
	var fv := front_vec()
	a.position = fv * (depth * 0.5 + size.y * 0.5 - 6.0)
	if is_sideways():
		size = Vector2(size.y, size.x)
	var cs := CollisionShape2D.new()
	cs.name = "Col"
	var sh := RectangleShape2D.new()
	sh.size = size
	cs.shape = sh
	a.add_child(cs)
	a.set_script(script)
	add_child(a)
	# both lines ride one upright holder, so they stay stacked in either view
	var tag := Node2D.new()
	tag.name = "Tag"
	tag.position = fv * (depth * 0.5 + (40.0 if is_sideways() else 15.0))
	tag.add_to_group("room_upright")
	add_child(tag)
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		tag.rotation = tv.room_upright_rot()
	for t in [[title, 10, Color(0.62, 0.66, 0.72), -7.0], [hint, 9, Color(0.85, 0.8, 0.55, 0.85), 6.0]]:
		var l := Label.new()
		l.text = str(t[0])
		l.add_theme_font_size_override("font_size", int(t[1]))
		l.add_theme_color_override("font_color", t[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size = Vector2(140, 14)
		l.position = Vector2(-70, float(t[3]))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_child(l)

## The 3-compartment glass sink render (same art as the indoor sink).
func add_sink_art() -> void:
	var f := FileAccess.open(PartsSinkArt.GLASS_META, FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_sink_meta = m
	_sink = Sprite2D.new()
	_sink.name = "GlassSinkArt"
	_sink.centered = false
	_sink.scale = Vector2(0.5, 0.5)
	_sink.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sink.add_to_group("room_upright")
	add_child(_sink)
	move_child(_sink, 0)
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		tv.view_swapped.connect(func(_t): _show_sink())
	_show_sink()

func _show_sink() -> void:
	if _sink == null:
		return
	var fc := facing
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		fc = str(tv.room_facing_on_screen(fc))
		_sink.rotation = tv.room_upright_rot()
	var key := "glass_sink_" + fc
	var p := PartsSinkArt.GLASS_DIR + key + ".png"
	if not ResourceLoader.exists(p):
		return
	var an = _sink_meta.get(key, {}).get("anchor", [0, 0])
	_sink.texture = load(p)
	_sink.offset = -Vector2(float(an[0]), float(an[1]))
