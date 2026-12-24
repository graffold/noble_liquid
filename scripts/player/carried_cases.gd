# carried_cases.gd — the beer cases in the player's arms, in every scene: the one being
# moved (player.carried_case) and the ones packed for the trail (TrailState.carried).
# Drawn with the same baked case art as the pallets. A small note on screen says what's
# packed for the trail. Added by player_controller.gd.
class_name CarriedCases
extends Node2D

const CASE_VIEW := preload("res://scripts/brewing/case_load_view.gd")
const KEG_ART := preload("res://scripts/brewing/keg_art_baker.gd")
const KEG_LOGO := preload("res://scripts/brewing/keg_logo.gd")

var _note: CanvasLayer = null
var _note_lbl: Label = null
var _face := Vector2.DOWN

func _ready() -> void:
	_note = CanvasLayer.new()
	_note.layer = 20
	add_child(_note)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_top = -96
	panel.offset_bottom = -96
	_note.add_child(panel)
	_note_lbl = Label.new()
	_note_lbl.add_theme_font_size_override("font_size", 14)
	panel.add_child(_note_lbl)
	var ts = get_node_or_null("/root/TrailState")
	if ts:
		ts.changed.connect(refresh)
	refresh()

## What's in his arms, bottom first: [{cargo_var, beer_data}], one per case.
func cases() -> Array:
	var out: Array = []
	var ts = get_node_or_null("/root/TrailState")
	if ts:
		for c in ts.carried_list():
			for i in int(ceil(float(c.cans) / Trails.CANS_PER_CASE)):
				out.append({"cargo_var": "bottle_cases_full" if c.pkg == "bottle" else "can_cases_full", "beer_data": c.bd})
	var moving = get_parent().get("carried_case")
	if moving is Dictionary and not moving.is_empty():
		out.append(moving)
	return out

func note_text() -> String:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return ""
	var bits: Array = []
	for c in ts.carried_list():
		var full: int = int(c.cans) / Trails.CANS_PER_CASE
		var what := "bottles" if c.pkg == "bottle" else "cans"
		if int(c.cans) % Trails.CANS_PER_CASE == 0:
			bits.append("%d case%s of %s (%s)" % [full, "" if full == 1 else "s", c.beer, what])
		else:
			bits.append("%d %s of %s" % [int(c.cans), what, c.beer])
	return "" if bits.is_empty() else "For the trail: " + " · ".join(bits)

func refresh() -> void:
	_note_lbl.text = note_text()
	_note.visible = _note_lbl.text != ""
	queue_redraw()

func _process(_dt: float) -> void:
	# hands full with a keg, or driving something: the cases are out of sight
	var mover = get_node_or_null("/root/PlayerMover")
	visible = get_parent().get("is_carrying_keg") != true and (mover == null or int(mover.get("mode")) == 0)
	var spr := _sprite()
	rotation = spr.rotation if spr else 0.0   # the turned taproom view
	var f: Vector2 = mover.last_facing if mover and mover.last_facing != Vector2.ZERO else Vector2.DOWN
	f = f.rotated(-rotation)
	if f.is_equal_approx(_face):
		return
	_face = f
	# walking away from us, his back hides them
	if spr:
		get_parent().move_child(self, 0 if f.y < -0.5 else -1)
	queue_redraw()

func _sprite() -> Node2D:
	var spr = get_parent().get_node_or_null("BrewerSprite")
	if spr == null:
		spr = get_parent().get_node_or_null("Visual")
	return spr as Node2D

func _draw() -> void:
	var at := Vector2(_face.x * 9.0, 8.0)   # held against his chest
	for c in cases():
		var bd: Dictionary = c.get("beer_data", {})
		var cv := str(c.get("cargo_var", "can_cases_full"))
		var size_in: Vector3 = CASE_VIEW.CASE_SIZE.get(cv, CASE_VIEW.CASE_SIZE["can_cases_full"])
		var lc := str(bd.get("label_color", ""))
		var brand: Color = Color(lc) if lc != "" and Color.html_is_valid(lc) else Color(0.80, 0.66, 0.46)
		var logo: Dictionary = KEG_LOGO.design_for_batch(bd) if not bd.is_empty() else {}
		var tex: Texture2D = KEG_ART.request_case(size_in, brand, queue_redraw, logo, cv != "can_cases_full")
		var px: Vector2 = KEG_ART.case_size_px(size_in)
		var h: float = size_in.y * cos(deg_to_rad(KEG_ART.SIDE_TILT_DEG)) * KEG_ART.ART_PX_PER_IN
		var r := Rect2(at - Vector2(px.x * 0.5, px.y * 0.5 + h * 0.5), px)
		if tex != null:
			draw_texture_rect(tex, r, false)
		else:
			draw_rect(r.grow(-1.0), brand)   # the frame before it's baked
		at.y -= h
