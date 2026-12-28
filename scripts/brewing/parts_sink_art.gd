extends Sprite2D
class_name PartsSinkArt
## Blender-rendered Parts Sink (art work/parts sink 3d/build_sink.py): a one-bowl
## stainless utility sink with backsplash, wall-mount gooseneck faucet and galvanized
## legs, rendered with the Brewer's Desk pipeline (30° ortho, 2x, anchor pixel).
## The anchor (floor point under the front-centre edge) sits on the front edge of the
## old 60 x 50 sink rect; the flat SinkVisual / BasinVisual rects are hidden.

## Faucet finish the user picked (11-07) from copper / brass / black / red.
const FAUCET := "black"
const TEX := "res://assets/brewery/sink/sink_" + FAUCET + ".png"
const META := "res://assets/brewery/sink/sink_meta.json"
const SINK_FRONT := Vector2(0.0, 25.0)

## The taproom's 3-compartment GLASS SINK (wash / rinse / sanitize), built the same
## way (art work/parts sink 3d/build_sink3.py). Replaces the flat "Dishwasher" box;
## the wash-glasses interaction is unchanged.
## One render per facing (front direction), anchored on the floor under the sink's
## centre = the Dishwasher node's origin: glass_sink_<facing>.png.
const GLASS_DIR := "res://assets/taproom/glass_sink/"
const GLASS_META := "res://assets/taproom/glass_sink/glass_sink_meta.json"

static func ensure_glass_sink(scene_root: Node) -> void:
	var dw := scene_root.get_node_or_null("World/Taproom/Dishwasher") as Node2D
	if dw == null or dw.get_node_or_null("GlassSinkArt") != null \
			or not ResourceLoader.exists(GLASS_DIR + "glass_sink_west.png"):
		return
	var meta: Dictionary = {}
	var f := FileAccess.open(GLASS_META, FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			meta = m
	for path in ["Visual", "Basin"]:
		var n := dw.get_node_or_null(path) as CanvasItem
		if n:
			n.visible = false
			n.set_meta("keep_hidden", true)
	var title := dw.get_node_or_null("Title") as Label
	if title:
		title.text = "GLASS SINK"
	var s := Sprite2D.new()
	s.name = "GlassSinkArt"
	s.centered = false
	s.scale = Vector2(0.5, 0.5)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.set_meta("fixture_art", true)
	dw.add_child(s)
	dw.move_child(s, 0)
	# Movable + rotatable (user 11-09). Starts at the SERVING end of the bar (12-08: it
	# used to sit in the sign gap at the north end, hiding the OPEN/CLOSED sign and
	# stealing E from glasses on the bar), carrying the bar line on, front to the lane.
	var fx := RotatableFixture.adopt(dw, {
		"facing": "north", "footprint_ns": Vector2(88, 36), "interact_ns": Vector2(100, 40),
		"solid_path": "SolidBody", "interact_path": "InteractArea",
		"title_path": "Title", "hint_path": "Hint", "north_label_lift": 40.0})
	# The render is picked by how it faces ON SCREEN (the room turns with the camera —
	# TaproomView) and the sprite turns in place about the sink's floor centre.
	var tv := dw.get_node_or_null("/root/TaproomView")
	s.add_to_group("room_upright")
	var show := func() -> void:
		var fc := str(fx.get("facing"))
		if tv:
			fc = str(tv.room_facing_on_screen(fc))
			s.rotation = tv.room_upright_rot()
		var key := "glass_sink_" + fc
		var an = meta.get(key, {}).get("anchor", [0, 0])
		s.texture = load(GLASS_DIR + key + ".png")
		s.position = Vector2.ZERO
		s.offset = -Vector2(float(an[0]), float(an[1]))
	fx.facing_changed.connect(func(_f): show.call())
	if tv:
		# A static function's lambda has no owner, so Godot won't disconnect it when the
		# room is freed: do it here, or the next view turn runs it on a dead sink.
		var on_swap := func(_t): show.call()
		tv.view_swapped.connect(on_swap)
		s.tree_exiting.connect(func(): tv.view_swapped.disconnect(on_swap), CONNECT_ONE_SHOT)
	show.call()

static func ensure(scene_root: Node) -> void:
	var sink := scene_root.find_child("PartsSink", true, false) as Node2D
	if sink == null or sink.get_node_or_null("SinkArt") != null or not ResourceLoader.exists(TEX):
		return
	var a := Vector2.ZERO
	var f := FileAccess.open(META, FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			var an = m.get("sink_" + FAUCET, {}).get("anchor", [0, 0])
			a = Vector2(float(an[0]), float(an[1]))
	var s := PartsSinkArt.new()
	s.name = "SinkArt"
	s.texture = load(TEX)
	s.centered = false
	s.scale = Vector2(0.5, 0.5)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.position = SINK_FRONT - a * 0.5
	sink.add_child(s)
	sink.move_child(s, 0)                       # labels draw over the art
	for path in ["SinkVisual", "BasinVisual"]:
		var n := sink.get_node_or_null(path) as CanvasItem
		if n:
			n.visible = false
			n.set_meta("keep_hidden", true)
	var title := sink.get_node_or_null("SinkTitle") as Control
	if title:                                   # clear the backsplash + faucet
		title.position.y = -62.0
