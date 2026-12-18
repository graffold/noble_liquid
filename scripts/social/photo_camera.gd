class_name PhotoCamera
extends CanvasLayer
## The player's CAMERA — take a real photo of the brewery you built: a tank, the
## brewhouse, a field of barley, the malt house… The viewfinder is a live square
## window onto the world (a SubViewport sharing the scene's 2D world, so the HUD is
## never in the shot). Pan / zoom anywhere, or jump between the nearby things worth
## shooting; SNAP saves a PNG to the camera roll (SocialMediaState.camera_roll) with
## what's in it, so posts like "What's brewing?" and "We grew this" can use it.
##
##   PhotoCamera.open(tree)            → opens over the current 2D scene
##   signals: shot_taken(shot: Dictionary), closed
## Keys: WASD/arrows pan · wheel or Q/E zoom · Tab / Shift+Tab next / previous subject
##       Space/Enter snap · Esc close.   Pad: left stick pan · LT/RT zoom ·
##       D-pad ◀▶ / LB RB subject · A snap · B close.   Mouse: drag the view, wheel zoom.

signal shot_taken(shot: Dictionary)
signal closed

const OUT_PX: int = 720
## Supersampling: the 2D view renders at SS× the photo and is scaled down when the
## shutter fires — cleaner edges and lines, no shimmer on fine art.
const SS: int = 2
const PHOTO_DIR := "user://photos"
const PAN_SPEED: float = 520.0        # screen-px of the viewfinder per second
const SUBJECT_GROUPS := {
	"fermentor_tanks": ["brewery", "Fermenter"],
	"bright_tanks": ["brewery", "Bright tank"],
	"brewhouse_site": ["brewery", "Brewhouse"],
	"foeders": ["cellar", "Foeder"],
	"sour_blend_tanks": ["cellar", "Blend tank"],
	"coolships": ["cellar", "Coolship"],
	"packaging_lines": ["brewery", "Packaging line"],
	"de_filters": ["brewery", "Filter"],
	"centrifuges": ["brewery", "Centrifuge"],
	"moonshine_still": ["still", "Still"],
}

var _vp: SubViewport
var _cam: Camera2D
var _preview: TextureRect
var _flash: ColorRect
var _subject_lbl: Label
var _status_lbl: Label
var _count_lbl: Label
var _subjects: Array = []            # [{rect (world), label, tags, base, beer}]
var _sub_i: int = -1
var _center: Vector2 = Vector2.ZERO
var _target: Vector2 = Vector2.ZERO
var _zoom: float = 1.0
var _min_zoom: float = 0.15
var _max_zoom: float = 6.0       # the 2D camera sets this to the closest SHARP zoom for the scene's art
var _target_zoom: float = 1.0
var _dragging: bool = false
var _shots: int = 0
var _busy: bool = false
var _scene_tag: String = "brewery"


static func open(tree: SceneTree) -> PhotoCamera:
	var cam := PhotoCamera.new()
	var host: Node = tree.current_scene if tree.current_scene else tree.root
	host.add_child(cam)
	return cam

## The quick rundown shown wherever the camera roll is still empty (BBCode).
static func how_to_bbcode() -> String:
	return "\n".join([
		"[font_size=22][color=#f2c04c]📷  No photos yet — here's how to take one[/color][/font_size]",
		"",
		"[b]1.  Go where the shot is.[/b]  The brewery, the farm, the malt house, the woods, the cave… or out on a delivery run.",
		"[b]2.  Open the camera.[/b]  Press [b]K[/b] — on a controller, press [b]Start[/b] and pick [b]📷 Camera[/b].",
		"[b]3.  Frame it.[/b]  Move with [b]WASD[/b] / the [b]left stick[/b] (or drag with the mouse). Zoom with the [b]wheel[/b], [b]Q / E[/b] or the [b]triggers[/b]. [b]Tab[/b] / the [b]D-pad[/b] jumps to the next tank, field, tree or cellar.",
		"[b]4.  Want yourself out of it?[/b]  Press [b]H[/b] (controller [b]Y[/b]) or the [b]🙈 Take me out[/b] button. Press it again to step back in.",
		"[b]5.  Snap.[/b]  [b]Space[/b] / [b]A[/b] takes the photo — it lands in your camera roll, right here.",
		"",
		"[b]On the road:[/b]  [b]K[/b] (or Pause → 📷 Camera) puts a camera round your car — swing it a full 360° with the stick / WASD, zoom with the triggers / Q E, and [b]Tab[/b] for ready-made angles.",
		"",
		"[color=#9e9a8a]Back here, pick your photo and drop a pint, can or bottle into it — or post it as it is.[/color]",
	])

## A ready-to-add RichTextLabel with the rundown.
static func how_to_label() -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.custom_minimum_size = Vector2(760, 0)
	r.add_theme_font_size_override("normal_font_size", 16)
	r.add_theme_font_size_override("bold_font_size", 16)
	r.add_theme_constant_override("line_separation", 6)
	r.text = how_to_bbcode()
	return r

## Can a photo be taken here? (2D scenes only — not while driving / in 3D.)
static func available(tree: SceneTree) -> bool:
	if tree.current_scene == null or tree.root.get_camera_3d() != null:
		return false
	return tree.current_scene.scene_file_path != "" and not tree.current_scene.scene_file_path.ends_with("title_screen.tscn")


func _ready() -> void:
	layer = 108
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_scene_tag = _tag_for_scene()
	# start where the player is looking
	var main_vp: Viewport = get_tree().root
	var pm = get_node_or_null("/root/PlayerMover")
	var vis: Vector2 = main_vp.get_visible_rect().size
	var mz: float = 1.0
	_center = main_vp.get_canvas_transform().affine_inverse() * (vis * 0.5)
	if pm != null and pm.get("camera") is Camera2D and is_instance_valid(pm.camera):
		var c: Camera2D = pm.camera
		_center = c.get_screen_center_position()
		mz = c.zoom.x
	_max_zoom = _sharp_limit(mz)
	_zoom = minf(float(OUT_PX) * mz / maxf(200.0, 0.62 * vis.y), _max_zoom)
	_target = _center
	_target_zoom = _zoom
	_build()
	_find_subjects()
	_hide_world_text()
	_update_subject_label()


## The closest zoom before the scene's art goes soft. The 2D art is textures made
## for the gameplay camera: the brewery's renders carry ~2 texels per world unit
## (sharp to 2×), the outside buildings 1, the forest / cave are tuned to the
## gameplay zoom. Past this a photo is just magnified pixels, so the camera stops.
func _sharp_limit(play_zoom: float) -> float:
	var scene: Node = get_tree().current_scene
	var dens: Array = []                  # [texels per world unit, on-screen area]
	var total: float = 0.0
	if scene != null:
		for sp in scene.find_children("*", "Sprite2D", true, false):
			var s := sp as Sprite2D
			if s.texture == null or not s.is_visible_in_tree():
				continue
			var gs: float = absf(s.global_scale.x)
			if gs <= 0.0001:
				continue
			var r: Rect2 = s.get_rect()
			var a: float = absf(r.size.x * r.size.y) * gs * gs
			dens.append([1.0 / gs, a])
			total += a
	var art: float = 0.0
	if total > 0.0:
		dens.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
		var acc: float = 0.0
		for d in dens:                    # area-weighted median texel density
			acc += float(d[1])
			if acc >= total * 0.5:
				art = float(d[0])
				break
	var limit: float = maxf(play_zoom * 1.25, minf(art, play_zoom * 2.0))
	return clampf(limit, 0.6, 3.0)

## Zoom in / out by `f`, stopping at the sharp limit (and saying so).
func _zoom_by(f: float) -> void:
	var want: float = _target_zoom * f
	_target_zoom = clampf(want, _min_zoom, _max_zoom)
	if f > 1.0 and want > _max_zoom + 0.001:
		_flash_status(_limit_note())

func _limit_note() -> String:
	return "🔍 That's as close as it stays sharp here — any closer would just blur the art."


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.set_meta("pad_ui_own_cursor", true)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.02, 0.03, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	_make_view()

	var vis: Vector2 = get_tree().root.get_visible_rect().size
	var side: float = clampf(minf(vis.y - 170.0, vis.x - 120.0), 300.0, 760.0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.set_anchors_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(col)
	var title := Label.new()
	title.text = "📷  CAMERA — frame your shot"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.30))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var frame := Control.new()
	frame.custom_minimum_size = Vector2(side, side)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.clip_contents = true
	col.add_child(frame)
	_preview = TextureRect.new()
	_preview.texture = _vp.get_texture()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_SCALE
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.mouse_filter = Control.MOUSE_FILTER_STOP
	_preview.gui_input.connect(_on_preview_input)
	frame.add_child(_preview)
	var grid := _Grid.new()
	grid.set_anchors_preset(Control.PRESET_FULL_RECT)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(grid)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_flash)

	_subject_lbl = Label.new()
	_subject_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subject_lbl.add_theme_font_size_override("font_size", 14)
	col.add_child(_subject_lbl)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 6)
	col.add_child(btns)
	for spec: Array in _button_specs():
		var b := Button.new()
		b.text = str(spec[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 36)
		b.pressed.connect(spec[1])
		btns.add_child(b)
		if str(spec[0]).ends_with("Take me out"):
			_player_btn = b
	_status_lbl = Label.new()
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.70, 0.70, 0.66))
	_status_lbl.text = _help_text()
	_status_lbl.set_meta("pad_prompts", {})
	col.add_child(_status_lbl)
	_count_lbl = Label.new()
	_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_lbl.add_theme_font_size_override("font_size", 12)
	_count_lbl.add_theme_color_override("font_color", Color(0.45, 0.85, 0.50))
	col.add_child(_count_lbl)


## The live view the camera looks through (the 3D camera overrides this).
func _make_view() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(OUT_PX * SS, OUT_PX * SS)
	_vp.msaa_2d = Viewport.MSAA_4X              # smooth edges on the drawn (vector) art
	_vp.world_2d = get_tree().root.world_2d
	_vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	add_child(_vp)
	_cam = Camera2D.new()
	_cam.enabled = true
	_cam.ignore_rotation = true
	_vp.add_child(_cam)
	_apply_cam()

func _button_specs() -> Array:
	return [["◀ Prev", func(): _step_subject(-1)], ["Next ▶", func(): _step_subject(1)],
		["－ Wider", func(): _zoom_by(1.0 / 1.25)],
		["＋ Closer", func(): _zoom_by(1.25)],
		["🙈 Take me out", _toggle_player], ["📸  SNAP", _snap], ["Done", _close]]

func _help_text() -> String:
	return "Move: WASD / stick · drag · Zoom: wheel / Q E / triggers · Subject: Tab / D-pad · You in/out: H / Y · Snap: Space / A · Done: Esc / B"

## Jump the view straight to where it's heading before the shutter fires.
func _settle() -> void:
	_center = _target
	_zoom = _target_zoom
	_apply_cam()


class _Grid:
	extends Control
	func _draw() -> void:
		var c := Color(1, 1, 1, 0.28)
		for i in [1, 2]:
			var f: float = float(i) / 3.0
			draw_line(Vector2(size.x * f, 0), Vector2(size.x * f, size.y), c, 1.0)
			draw_line(Vector2(0, size.y * f), Vector2(size.x, size.y * f), c, 1.0)
		var k: float = minf(size.x, size.y) * 0.06
		var w := Color(1, 1, 1, 0.85)
		for p: Vector2 in [Vector2(6, 6), Vector2(size.x - 6, 6), Vector2(size.x - 6, size.y - 6), Vector2(6, size.y - 6)]:
			var sx: float = 1.0 if p.x < size.x * 0.5 else -1.0
			var sy: float = 1.0 if p.y < size.y * 0.5 else -1.0
			draw_line(p, p + Vector2(k * sx, 0), w, 2.0)
			draw_line(p, p + Vector2(0, k * sy), w, 2.0)


# ── Moving the camera ─────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): v.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): v.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): v.y += 1
	var js := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if js.length() > 0.2:
		v += js
	if v != Vector2.ZERO:
		_target += v.limit_length(1.0) * PAN_SPEED * delta / _zoom
		_sub_i = -1
		_update_subject_label()
	var zin: float = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	if Input.is_key_pressed(KEY_E): zin += 1.0
	if Input.is_key_pressed(KEY_Q): zin -= 1.0
	if absf(zin) > 0.15:
		_zoom_by(exp(zin * 1.3 * delta))
	var k: float = 1.0 - exp(-10.0 * delta)
	_center = _center.lerp(_target, k)
	_zoom = lerpf(_zoom, _target_zoom, k)
	_apply_cam()

func _apply_cam() -> void:
	if _cam:
		_cam.position = _center
		_cam.zoom = Vector2(_zoom, _zoom) * float(SS)   # supersampled: the viewport is SS× the photo

func _input(event: InputEvent) -> void:
	if _busy:
		return
	var handled := true
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		_close()
	elif event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_SPACE or ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
			_snap()
		elif ke.keycode == KEY_H:
			_toggle_player()
		elif ke.keycode == KEY_TAB:
			_step_subject(-1 if ke.shift_pressed else 1)
		else:
			handled = false
	elif event is InputEventJoypadButton and event.pressed:
		var jb := event as InputEventJoypadButton
		match jb.button_index:
			JOY_BUTTON_A: _snap()
			JOY_BUTTON_Y: _toggle_player()
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_RIGHT_SHOULDER: _step_subject(1)
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_LEFT_SHOULDER: _step_subject(-1)
			JOY_BUTTON_DPAD_UP: _zoom_by(1.25)
			JOY_BUTTON_DPAD_DOWN: _zoom_by(1.0 / 1.25)
			_: handled = false
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

func _on_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(1.12)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(1.0 / 1.12)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var k: float = float(OUT_PX) / maxf(1.0, _preview.size.x)
		_target -= mm.relative * k / _zoom
		_center = _target
		_sub_i = -1
		_update_subject_label()


# ── What's worth shooting here ────────────────────────────────────────────────
func _tag_for_scene() -> String:
	var p: String = get_tree().current_scene.scene_file_path if get_tree().current_scene else ""
	if p.ends_with("main.tscn"): return "brewery"
	if p.ends_with("outside.tscn"): return "outside"
	if p.ends_with("malt_house.tscn"): return "malt"
	if p.ends_with("pelletizer.tscn"): return "hops"
	if p.ends_with("hop_nursery.tscn"): return "farm"
	if p.ends_with("cave.tscn"): return "cave"
	if p.contains("sour_warehouse") or p.contains("tank_farm") or p.contains("cellar"): return "cellar"
	if p.contains("forest"): return "forest"
	if p.contains("taproom"): return "taproom"
	return "elsewhere"

func _find_subjects() -> void:
	_subjects = []
	var tree := get_tree()
	for g: String in SUBJECT_GROUPS:
		for n in tree.get_nodes_in_group(g):
			if not (n is Node2D) or not (n as Node2D).is_visible_in_tree():
				continue
			var r: Rect2 = WorldPickHighlight.world_rect(n)
			if r.size.x < 2.0:
				continue
			var info: Array = SUBJECT_GROUPS[g]
			var tags: Array = [str(info[0])]
			if _scene_tag != "outside" and not (_scene_tag in tags):
				tags.append(_scene_tag)
			var s: Dictionary = _vessel_subject(n, g, str(info[1]))
			s["rect"] = r
			s["tags"] = tags
			_subjects.append(s)
	# the farm: one subject per crop growing
	var fs = get_node_or_null("/root/FarmState")
	if fs != null and (tree.current_scene.find_child("FarmGrid", true, false) != null):
		var by_crop: Dictionary = {}
		for i in int(fs.cell_count()):
			var c: Dictionary = fs.cells[i]
			var crop: int = int(c.get("crop_type", 0))
			var key: int = crop if crop != 0 else -1
			if crop == 0 and not bool(c.get("tilled", false)):
				continue
			if not by_crop.has(key):
				by_crop[key] = { "rect": fs.tile_world_rect(i), "n": 0, "ripe": 0, "grow": 0.0, "crop": crop, "trellis": false }
			var e: Dictionary = by_crop[key]
			e["rect"] = (e["rect"] as Rect2).merge(fs.tile_world_rect(i))
			e["n"] = int(e["n"]) + 1
			var st: int = int(c.get("state", 0))
			if st == FarmPlot.PlotState.HARVESTABLE:
				e["ripe"] = int(e["ripe"]) + 1
			if crop != 0:
				var need: float = maxf(1.0, float(fs.days_remaining(i) + int(c.get("days_growing", 0))))
				e["grow"] = float(e["grow"]) + clampf(float(c.get("days_growing", 0)) / need, 0.0, 1.0)
			if bool(c.get("has_trellis", false)):
				e["trellis"] = true
		for key in by_crop:
			var e2: Dictionary = by_crop[key]
			var crop2: int = int(e2["crop"])
			var n2: int = maxi(1, int(e2["n"]))
			var ripe: float = float(e2["ripe"]) / float(n2)
			var grow: float = float(e2["grow"]) / float(n2)
			var nm: String = "Tilled ground" if crop2 == 0 else FarmPlot.crop_display_name(crop2)
			var stage: String = "ripe — ready to harvest" if ripe > 0.5 else ("growing (%d%%)" % int(grow * 100.0) if crop2 != 0 else "waiting for seed")
			var base: float = 0.30 if crop2 == 0 else clampf(0.45 + 0.35 * grow + 0.2 * ripe, 0.0, 1.0)
			var tags2: Array = ["farm"]
			if crop2 == FarmPlot.CropType.HOPS:
				tags2.append("hops")
			_subjects.append({ "rect": e2["rect"], "label": "%s field — %s" % [nm, stage], "tags": tags2, "base": base,
				"detail": nm.to_lower() })
	# buildings on the outside map
	for nm2: String in ["MaltHouse", "Pelletizer", "HopHouse", "Greenhouse"]:
		var b = tree.current_scene.find_child(nm2, true, false)
		if b is Node2D:
			var tag: String = {"MaltHouse": "malt", "Pelletizer": "hops", "HopHouse": "hops", "Greenhouse": "farm"}[nm2]
			_subjects.append({ "rect": WorldPickHighlight.world_rect(b), "label": nm2.capitalize(), "tags": [tag],
				"base": 0.55, "detail": nm2.capitalize().to_lower() })
	# inside the malt house: the batch on the floor is the story
	if _scene_tag == "malt":
		var mh = get_node_or_null("/root/MaltHouseState")
		var busy: bool = mh != null and bool(mh.is_busy())
		var world: Node = tree.current_scene.find_child("World", false, false)
		var r3 := Rect2(_center - Vector2(300, 220), Vector2(600, 440))
		if world is Node2D:
			var fl = (world as Node).get_node_or_null("Floor")
			if fl is Control:
				r3 = (fl as Control).get_global_rect()
		_subjects.append({ "rect": r3, "label": "Malt house — %s" % ("a batch malting" if busy else "empty floor"),
			"tags": ["malt"], "base": 0.80 if busy else 0.45, "detail": "the malt house" })
	# the forest + the cave: things picked out by their script
	_find_scripted_subjects(tree.current_scene)
	# nearest first
	_subjects.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["rect"] as Rect2).get_center().distance_to(_center) < (b["rect"] as Rect2).get_center().distance_to(_center))

## Forest / cave things worth a photo, by script file → [label, tags, base, max kept].
## Trees are everywhere, so only the nearest few become jump targets.
const SCRIPTED_SUBJECTS := {
	"tree_node.gd":              ["Tree", ["forest"], 0.55, 6],
	"rubber_tree_node.gd":       ["Rubber tree", ["forest"], 0.60, 3],
	"forage_node.gd":            ["Forage find", ["forest"], 0.65, 6],
	"forest_plant_patch.gd":     ["Wild plants", ["forest"], 0.65, 4],
	"hidden_patch.gd":           ["Hidden patch", ["forest"], 0.70, 3],
	"trail_stop.gd":             ["Trail stop", ["forest"], 0.70, 4],
	"trailhead.gd":              ["Trailhead", ["forest"], 0.65, 2],
	"water_spring.gd":           ["Spring", ["forest"], 0.75, 3],
	"charring_pit_interaction.gd": ["Charring pit", ["forest"], 0.70, 2],
	"cellar_zone.gd":            ["Barrel cellar", ["cave", "cellar"], 0.85, 3],
	"gold_pan_spot.gd":          ["Gold pan spot", ["cave"], 0.65, 3],
	"spring_pump.gd":            ["Spring pump", ["cave"], 0.65, 2],
	"pantry_spot.gd":            ["Cave pantry", ["cave"], 0.60, 2],
	"bridge_site.gd":            ["Bridge", ["cave"], 0.70, 3],
	"cave_entrance_manifold.gd": ["Cave entrance", ["cave"], 0.70, 1],
	"freight_lift_node.gd":      ["Freight lift", ["cave"], 0.60, 2],
	"cooler_elevator_node.gd":   ["Cooler lift", ["cave"], 0.60, 2],
}

func _find_scripted_subjects(scene: Node) -> void:
	if scene == null:
		return
	var found: Dictionary = {}       # file → [[dist, Node2D]]
	var stack: Array = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasLayer:
			continue
		var sc = n.get_script()
		if sc is Script and n is Node2D and (n as Node2D).is_visible_in_tree():
			var file: String = (sc as Script).resource_path.get_file()
			if SCRIPTED_SUBJECTS.has(file):
				if not found.has(file):
					found[file] = []
				found[file].append([(n as Node2D).global_position.distance_to(_center), n])
		stack.append_array(n.get_children())
	for file: String in found:
		var spec: Array = SCRIPTED_SUBJECTS[file]
		var list: Array = found[file]
		list.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for i in mini(int(spec[3]), list.size()):
			var node: Node2D = list[i][1]
			var r: Rect2 = WorldPickHighlight.world_rect(node)
			if r.size.x < 24.0 or r.size.y < 24.0:
				r = r.grow_individual(maxf(0.0, (48.0 - r.size.x) * 0.5), maxf(0.0, (48.0 - r.size.y) * 0.5),
					maxf(0.0, (48.0 - r.size.x) * 0.5), maxf(0.0, (48.0 - r.size.y) * 0.5))
			if file.ends_with("tree_node.gd"):
				r = r.grow_individual(60.0, 150.0, 60.0, 10.0)   # the trunk's box → the whole tree, canopy and all
			var nm: String = str(spec[0])
			var label: String = nm if int(spec[3]) <= 1 else "%s %d" % [nm, i + 1]
			_subjects.append({ "rect": r, "label": label, "tags": (spec[1] as Array).duplicate(),
				"base": float(spec[2]), "detail": nm.to_lower() })


func _vessel_subject(n: Node, group: String, kind: String) -> Dictionary:
	var label: String = "%s — %s" % [kind, n.name]
	var base: float = 0.55
	var beer: String = ""
	var st: int = int(n.get("state")) if n.get("state") != null else -1
	if group == "fermentor_tanks":
		beer = str(n.get("recipe_name")) if n.get("recipe_name") != null else ""
		var names := ["empty", "fermenting", "diacetyl rest", "cold crashing", "conditioning", "ready", "cleaning", "filtering"]
		var sname: String = names[st] if st >= 0 and st < names.size() else ""
		label = "%s — %s" % [n.name, sname]
		base = 0.85 if st >= 1 and st <= 5 else (0.55 if st == 6 else 0.45)
	elif group == "bright_tanks":
		var bd = n.get("batch_data")
		if bd is Dictionary:
			beer = str((bd as Dictionary).get("recipe_name", ""))
		label = "%s — %s" % [n.name, "full of beer" if st == 1 or st == 2 else "empty"]
		base = 0.75 if st == 1 or st == 2 else 0.45
	elif group == "brewhouse_site":
		base = 0.70
	return { "label": label, "base": base, "beer": beer, "detail": kind.to_lower() }

func _step_subject(dir: int) -> void:
	if _subjects.is_empty():
		_flash_status("Nothing to jump to here — just frame it yourself.")
		return
	_sub_i = posmod(_sub_i + dir, _subjects.size()) if _sub_i >= 0 or dir > 0 else _subjects.size() - 1
	var r: Rect2 = _subjects[_sub_i]["rect"]
	_target = r.get_center()
	# fill about half the frame with it
	_target_zoom = clampf(float(OUT_PX) * 0.55 / maxf(150.0, maxf(r.size.x, r.size.y)), _min_zoom, _max_zoom)
	_update_subject_label()

func _update_subject_label() -> void:
	if _subject_lbl == null:
		return
	if _sub_i >= 0 and _sub_i < _subjects.size():
		_subject_lbl.text = "🎯  %s   (%d/%d)" % [str(_subjects[_sub_i]["label"]), _sub_i + 1, _subjects.size()]
	else:
		_subject_lbl.text = "%d things worth a photo nearby — Tab / D-pad to jump to one" % _subjects.size() if not _subjects.is_empty() else "Free framing"


# ── Snap ──────────────────────────────────────────────────────────────────────
func _snap() -> void:
	if _busy:
		return
	_busy = true
	_settle()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = _vp.get_texture().get_image()
	_flash.color = Color(1, 1, 1, 0.9)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.35)
	if img == null or img.is_empty():
		_flash_status("The camera jammed — try again.")
		_busy = false
		return
	img.convert(Image.FORMAT_RGB8)
	if img.get_width() != OUT_PX:
		img.resize(OUT_PX, OUT_PX, Image.INTERPOLATE_LANCZOS)   # supersampled → photo size
	DirAccess.make_dir_recursive_absolute(PHOTO_DIR)
	var tm = get_node_or_null("/root/TimeManager")
	var day: int = int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0
	var hour: int = int(tm.get("hour")) if tm else 12
	var path: String = "%s/shot_%d_%d.png" % [PHOTO_DIR, day, Time.get_ticks_msec()]
	img.save_png(path)
	var shot: Dictionary = _describe(img)
	shot["path"] = path
	shot["day"] = day
	shot["hour"] = hour
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm != null and sm.has_method("add_shot"):
		shot = sm.add_shot(shot)
	_shots += 1
	_count_lbl.text = "✔ Saved to your camera roll — %s  (%d this trip)" % [str(shot.get("label", "photo")), _shots]
	shot_taken.emit(shot)
	_busy = false

## What the photo is of + how good a shot it is (framing, light) → the shot dict.
func _describe(img: Image) -> Dictionary:
	var half: float = float(OUT_PX) * 0.5 / _zoom
	var F := Rect2(_center - Vector2(half, half), Vector2(half, half) * 2.0)
	var best: Dictionary = {}
	var best_q: float = -1.0
	var notes: Array = []
	var best_notes: Array = []
	for s in _subjects:
		var r: Rect2 = s["rect"]
		if not r.intersects(F):
			continue
		var inter: Rect2 = r.intersection(F)
		var vis: float = inter.get_area() / maxf(1.0, r.get_area())
		var fill: float = inter.get_area() / maxf(1.0, F.get_area())
		var c: Vector2 = (inter.get_center() - F.position) / F.size
		var fit: float = 1.0 - clampf(absf(fill - 0.35) / 0.45, 0.0, 1.0) * 0.5
		var q: float = float(s["base"]) * (0.6 + 0.4 * fit)
		var nn: Array = []
		if vis < 0.75 and fill < 0.85:
			q -= 0.15
			nn.append({ "text": "Cut off at the edge", "good": false })
		if fill < 0.06:
			q -= 0.12
			nn.append({ "text": "It's tiny in the shot — get closer", "good": false })
		var third: float = minf(absf(c.x - 1.0 / 3.0), absf(c.x - 2.0 / 3.0))
		if third < 0.07:
			q += 0.08
			nn.append({ "text": "Rule of thirds — nice framing", "good": true })
		elif absf(c.x - 0.5) < 0.06 and absf(c.y - 0.5) < 0.12:
			q += 0.04
			nn.append({ "text": "Centred — bold and clear", "good": true })
		if q > best_q:
			best_q = q
			best = s
			best_notes = nn
	var luma: float = 0.0
	var small: Image = img.duplicate()
	small.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	for y in 16:
		for x in 16:
			luma += small.get_pixel(x, y).get_luminance()
	luma /= 256.0
	var tags: Array = [_scene_tag] if _scene_tag != "outside" else []
	var label: String = "A shot of %s" % _scene_label()
	var beer: String = ""
	var detail: String = ""
	if best.is_empty():
		best_q = 0.30
		notes.append({ "text": "No clear subject in the shot", "good": false })
	else:
		label = str(best["label"])
		beer = str(best.get("beer", ""))
		detail = str(best.get("detail", ""))
		for t in best["tags"]:
			if not (t in tags):
				tags.append(t)
		notes.append({ "text": label, "good": true })
		notes.append_array(best_notes)
	if tags.is_empty():
		tags.append("outside")
	return { "label": label, "tags": tags, "subject_score": clampf(best_q, 0.05, 1.0), "notes": notes,
		"luma": snappedf(luma, 0.01), "beer": beer, "detail": detail, "scene": _scene_tag }

func _scene_label() -> String:
	return {"brewery": "the brewery", "outside": "the grounds", "malt": "the malt house", "hops": "the hop works",
		"farm": "the farm", "cellar": "the cellar", "cave": "the cave", "forest": "the forest", "taproom": "the taproom"}.get(_scene_tag, "the place")

func _flash_status(msg: String) -> void:
	_count_lbl.text = msg

func _close() -> void:
	if is_queued_for_deletion():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()


# ── Keep the game's labels out of the photo ───────────────────────────────────
## Player HELPERS drawn in the world are not part of the brewery: tank name /
## status tags, zone signs, the "+" hose hook-up squares on tanks and gear, and
## the green / blue pallet + keg loading zones. They move to a visibility layer
## the camera's viewport doesn't render (the main view still shows them).
## Building signs are baked art and stay; a valve with a hose on it is real kit
## and stays too.
const PHOTO_HIDE_LAYER: int = 1 << 19
var _hidden: Array = []          # [[CanvasItem, old visibility_layer]]
var _player_hidden: bool = false
## True while the camera is open: self-drawn name tags (swing panels) skip them.
static var hide_tags: bool = false
var _player_btn: Button

func _hide_world_text() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var stack: Array = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasLayer or n == self:
			continue               # HUD layers aren't in the shot anyway
		if _is_helper(n):
			_hide_item(n as CanvasItem)
			continue
		stack.append_array(n.get_children())
	_vp.canvas_cull_mask = 0xFFFFFFFF & ~PHOTO_HIDE_LAYER
	hide_tags = true
	_redraw_tagged()

func _is_helper(n: Node) -> bool:
	if n is Label or n is RichTextLabel or n is BaseButton or n is LineEdit:
		return true
	if n is PalletSlotMarker:
		return true                # KEGS / pallet drop zones
	if n is TankValve:
		var v := n as TankValve
		return not v.port_connected and not v.has_meta("ko_valve")   # the bare "+" hook-up
	# the keg pallet station's green floor box (its "Visual" ColorRect)
	if n is ColorRect and n.name == "Visual" and n.get_parent() != null:
		var sc = n.get_parent().get_script()
		if sc is Script and (sc as Script).resource_path.ends_with("keg_pallet_station.gd"):
			return true
	return false

func _hide_item(ci: CanvasItem) -> void:
	_hidden.append([ci, ci.visibility_layer])
	ci.visibility_layer = PHOTO_HIDE_LAYER

func _restore_world_text() -> void:
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as CanvasItem).visibility_layer = int(h[1])
	_hidden = []
	if hide_tags:
		hide_tags = false
		_redraw_tagged()

## You (the brewer) in the shot or not — H / pad Y / the button.
func _player_node() -> CanvasItem:
	var pm = get_node_or_null("/root/PlayerMover")
	if pm != null and pm.get("player") is CanvasItem and is_instance_valid(pm.player):
		return pm.player
	var p := get_tree().get_first_node_in_group("player")
	return p as CanvasItem

func _toggle_player() -> void:
	var p: CanvasItem = _player_node()
	if p == null:
		_flash_status("You're not in this scene.")
		return
	_player_hidden = not _player_hidden
	if _player_hidden:
		_hide_item(p)
	else:
		for i in range(_hidden.size() - 1, -1, -1):
			if _hidden[i][0] == p:
				p.visibility_layer = int(_hidden[i][1])
				_hidden.remove_at(i)
	if _player_btn:
		_player_btn.text = "🙂 Put me in" if _player_hidden else "🙈 Take me out"

func _exit_tree() -> void:
	_restore_world_text()

func _redraw_tagged() -> void:
	for n in get_tree().get_nodes_in_group("swing_panels"):
		if n is CanvasItem:
			(n as CanvasItem).queue_redraw()
