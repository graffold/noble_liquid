# tank_farm_placer.gd — the outside "Place Outside Tank Farm" flow.
#
# A HUD button arms a drag-ghost of the first tank-farm module footprint. It turns
# GREEN only while it shares an edge with the brewery's outside Roof footprint (the
# one connection point to the OG building), RED otherwise. Left-click places the
# wing (a roof deck of roof-cut cylinders + a door into the cellar); right-click /
# Esc cancels. Placements persist for the session (respawn on scene reload).
#
# The 100 BBL brewhouse gate is live: outdoor/roof tanks stay locked until the
# owned brewhouse can fill them, and the pad needs reinforced heavy foundation.
extends Node2D
class_name TankFarmPlacer

const COLS: int = 3
const ROWS: int = 2
const PITCH_X: float = 168.0      # tight tank spacing
const PITCH_Y: float = 172.0
const PAD_X: float = 34.0
const PAD_TOP: float = 26.0
const PAD_BOT: float = 54.0       # room for the cylinder + door on the south edge
const MOD_W: float = PAD_X * 2.0 + PITCH_X * COLS          # deck footprint width
const MOD_H: float = PAD_TOP + PAD_BOT + PITCH_Y * ROWS    # deck footprint height
const TOL: float = 34.0
const CELLAR_SCENE: String = "res://scenes/tank_farm_cellar.tscn"
const CELLAR_SPAWN: Vector2 = Vector2(480, 545)   # cellar's south (outside) door entry

## Session memory of placed wings (top-left positions). Persists across the
## outside↔brewery scene reloads within a run.
static var placements: Array[Vector2] = []
## Matching interior door position (brewery scene coords) per placement — the
## brewery-side cellar door lands here so it's on the edge the wing attaches to.
static var door_infos: Array = []

var _placing: bool = false
var _ghost: ColorRect = null
var _btn: Button = null

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.name = "TFPlacerUI"
	add_child(layer)
	_btn = Button.new()
	_btn.text = "Place Outside Tank Farm"
	_btn.position = Vector2(20, 96)
	_btn.pressed.connect(_start)
	layer.add_child(_btn)
	_refresh_lock()
	for p in placements:
		_spawn_wing(p)

func _refresh_lock() -> void:
	if _btn == null:
		return
	var why := TankFarm.lock_reason(self)
	_btn.disabled = why != ""
	_btn.tooltip_text = why
	if why != "":
		_btn.text = "Place Outside Tank Farm (locked)"
	else:
		_btn.text = "Place Outside Tank Farm"

func _roof_rect() -> Rect2:
	var scene := get_tree().current_scene
	var roof := scene.get_node_or_null("World/Building/Roof") as Control
	if roof == null:
		roof = scene.find_child("Roof", true, false) as Control
	if roof == null:
		return Rect2()
	return roof.get_global_rect()

func _start() -> void:
	if _placing:
		return
	_refresh_lock()
	if not TankFarm.available(self):
		_toast_lock()
		return
	_placing = true
	_btn.visible = false
	_ghost = ColorRect.new()
	_ghost.size = Vector2(MOD_W, MOD_H)
	_ghost.z_index = 4000
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ghost)

func _process(_dt: float) -> void:
	if _btn != null and not _placing:
		_refresh_lock()
	if not _placing or _ghost == null:
		return
	var raw := Rect2(get_global_mouse_position() - _ghost.size * 0.5, _ghost.size)
	var snapped := _snap(raw)
	_ghost.global_position = snapped.position
	var ok := _roof_rect().size != Vector2.ZERO and _pad_ready(snapped)
	_ghost.color = Color(0.30, 0.80, 0.35, 0.45) if ok else Color(0.85, 0.28, 0.25, 0.45)

# Snap the footprint flush against the brewery's nearest edge (never overlapping),
# sliding it along that edge (clamped to the edge's extent).
func _snap(r: Rect2) -> Rect2:
	var b := _roof_rect()
	if b.size == Vector2.ZERO:
		return r
	var c := r.get_center()
	var bc := b.get_center()
	var dx := c.x - bc.x
	var dy := c.y - bc.y
	if absf(dy) >= absf(dx):
		if dy >= 0.0:
			r.position.y = b.position.y + b.size.y            # flush below south edge
		else:
			r.position.y = b.position.y - r.size.y            # flush above north edge
		r.position.x = clampf(r.position.x, b.position.x, b.position.x + b.size.x - r.size.x)
	else:
		if dx >= 0.0:
			r.position.x = b.position.x + b.size.x            # flush right of east edge
		else:
			r.position.x = b.position.x - r.size.x            # flush left of west edge
		r.position.y = clampf(r.position.y, b.position.y, b.position.y + b.size.y - r.size.y)
	return r

func _input(event: InputEvent) -> void:
	if not _placing or _ghost == null:
		return
	if event is InputEventMouseButton and event.pressed:
		if MenuStack.pointer_over_ui():
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			var r := Rect2(_ghost.global_position, _ghost.size)   # already snapped flush
			if _roof_rect().size != Vector2.ZERO and _pad_ready(r):
				placements.append(r.position)
				door_infos.append(_compute_door(r))
				_spawn_wing(r.position)
				_move_player_clear(r)
				_end()
			elif not _pad_ready(r):
				_toast_lock("Reinforce the earth first — Heavy Foundation on every square under the tank farm.")
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_end()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_end()
		get_viewport().set_input_as_handled()

# Map the wing's touch edge/point on the brewery footprint (outside coords) into
# the brewery INTERIOR rect, so the brewery-side door lands on the matching wall.
func _compute_door(w: Rect2) -> Dictionary:
	var b := _roof_rect()
	var inr: Rect2 = ExpansionDefs.interior_rect("brewery")
	if inr.size == Vector2.ZERO:
		inr = Rect2(20, 20, 1980, 1180)
	var wc := w.get_center()
	var pos := Vector2.ZERO
	if wc.y >= b.position.y + b.size.y - TOL * 2.0:            # wing south of brewery
		var tx: float = clampf((wc.x - b.position.x) / b.size.x, 0.06, 0.94)
		pos = Vector2(inr.position.x + tx * inr.size.x, inr.position.y + inr.size.y - 60.0)
	elif wc.y <= b.position.y + TOL * 2.0:                     # north
		var txn: float = clampf((wc.x - b.position.x) / b.size.x, 0.06, 0.94)
		pos = Vector2(inr.position.x + txn * inr.size.x, inr.position.y + 60.0)
	elif wc.x <= b.position.x + TOL * 2.0:                     # west
		var ty: float = clampf((wc.y - b.position.y) / b.size.y, 0.06, 0.94)
		pos = Vector2(inr.position.x + 60.0, inr.position.y + ty * inr.size.y)
	else:                                                      # east
		var tye: float = clampf((wc.y - b.position.y) / b.size.y, 0.06, 0.94)
		pos = Vector2(inr.position.x + inr.size.x - 60.0, inr.position.y + tye * inr.size.y)
	return {"pos": pos}

# If the player is standing inside the new footprint, bump them just south of it
# (clear of the walls) so they don't get trapped in the building they just placed.
func _move_player_clear(r: Rect2) -> void:
	var player := get_tree().current_scene.find_child("Player", true, false) as Node2D
	if player != null and r.grow(12.0).has_point(player.global_position):
		player.global_position = Vector2(r.get_center().x, r.position.y + r.size.y + 72.0)

## Every 100px square under the wing must be heavy-prepped (reinforced earth).
func _pad_ready(r: Rect2) -> bool:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or not sg.has_method("is_heavy_prep"):
		return false
	var c0: Vector2i = sg.out_cell_at(r.position)
	var c1: Vector2i = sg.out_cell_at(r.end - Vector2(1, 1))
	for row in range(mini(c0.y, c1.y), maxi(c0.y, c1.y) + 1):
		for col in range(mini(c0.x, c1.x), maxi(c0.x, c1.x) + 1):
			if not sg.is_heavy_prep(Vector2i(col, row)):
				return false
	return true

func _toast_lock(msg: String = "") -> void:
	var gm = get_node_or_null("/root/GameManager")
	var text := msg if msg != "" else TankFarm.lock_reason(self)
	if gm and gm.has_method("show_toast") and text != "":
		gm.show_toast(text)

func _end() -> void:
	_placing = false
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	if _btn != null:
		_btn.visible = true

func _spawn_wing(top_left: Vector2) -> void:
	var wing := Node2D.new()
	wing.name = "TankFarmWing"
	wing.position = top_left
	wing.add_to_group("tank_farm_wing")
	add_child(wing)
	# deck (above the ground layers)
	var deck := ColorRect.new()
	deck.size = Vector2(MOD_W, MOD_H)
	deck.color = Color(0.55, 0.57, 0.60, 1.0)
	deck.z_index = 2
	deck.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wing.add_child(deck)
	var lbl := Label.new()
	lbl.text = "OUTSIDE TANK FARM"
	lbl.position = Vector2(16.0, 6.0)
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(0.20, 0.22, 0.26))
	lbl.z_index = 3
	wing.add_child(lbl)
	# solid building walls around the footprint, with a gap at the south door
	var wt := 14.0
	var gap := 150.0
	var gx0 := MOD_W * 0.5 - gap * 0.5
	var gx1 := MOD_W * 0.5 + gap * 0.5
	_wing_wall(wing, 0.0, 0.0, MOD_W, wt)                       # north
	_wing_wall(wing, 0.0, 0.0, wt, MOD_H)                       # west
	_wing_wall(wing, MOD_W - wt, 0.0, wt, MOD_H)                # east
	_wing_wall(wing, 0.0, MOD_H - wt, gx0, wt)                  # south-left of door
	_wing_wall(wing, gx1, MOD_H - wt, MOD_W - gx1, wt)          # south-right of door
	# One deck spot per cellar slot: a sized roof cylinder where a tank was bought,
	# else a capped port (empty spot ready for a tank).
	for j in range(ROWS):
		for i in range(COLS):
			var idx := j * COLS + i
			var pos := Vector2(PAD_X + PITCH_X * (i + 0.5), PAD_TOP + PITCH_Y * (j + 0.55))
			var typ := CellarSlots.get_type(Vector2i(0, 0), idx)
			if typ == "":
				_spawn_cap(wing, pos)
			else:
				_spawn_roof_tank(wing, pos, CellarSlots.slot_size(Vector2i(0, 0), idx))
	# door into the cellar on the south edge
	_add_wing_door(wing)

# Bigger tanks read as TALLER (not wider) — constant footprint, taller cylinder.
func _roof_height(size: int) -> float:
	if size >= 1000:
		return 17.0
	if size >= 500:
		return 11.5
	return 8.0

func _spawn_roof_tank(wing: Node2D, pos: Vector2, size: int) -> void:
	var t := StaticBody2D.new()
	var vis := ColorRect.new()
	vis.name = "Visual"
	t.add_child(vis)
	var col := CollisionShape2D.new()
	col.name = "Col"
	var rs := RectangleShape2D.new()
	rs.size = Vector2(40, 40)
	col.shape = rs
	t.add_child(col)
	wing.add_child(t)
	VesselSilhouette.build(t, {
		"footprint_tiles": 3.0, "height_ft": _roof_height(size), "cone_drop_ft": 3.0,
		"roof_cut": true, "body_color": Color(0.62, 0.65, 0.70),
	})
	t.position = pos
	t.z_index = 100 + int(pos.y)

func _spawn_cap(wing: Node2D, pos: Vector2) -> void:
	# a covered port — a low flat cap: rim + lid + handle knob
	var rim := Polygon2D.new()
	rim.polygon = _ellipse_pts(pos, 44.0, 22.0)
	rim.color = Color(0.40, 0.42, 0.46, 1.0)
	rim.z_index = 20 + int(pos.y)
	wing.add_child(rim)
	var lid := Polygon2D.new()
	lid.polygon = _ellipse_pts(pos - Vector2(0.0, 4.0), 38.0, 19.0)
	lid.color = Color(0.52, 0.54, 0.58, 1.0)
	lid.z_index = 21 + int(pos.y)
	wing.add_child(lid)
	var knob := Polygon2D.new()
	knob.polygon = _ellipse_pts(pos - Vector2(0.0, 4.0), 8.0, 4.0)
	knob.color = Color(0.36, 0.38, 0.42, 1.0)
	knob.z_index = 22 + int(pos.y)
	wing.add_child(knob)

func _ellipse_pts(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(24):
		var a := TAU * k / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _wing_wall(wing: Node2D, x: float, y: float, w: float, h: float) -> void:
	if w <= 0.0 or h <= 0.0:
		return
	var vis := ColorRect.new()
	vis.position = Vector2(x, y)
	vis.size = Vector2(w, h)
	vis.color = Color(0.42, 0.44, 0.48, 1.0)
	vis.z_index = 6
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wing.add_child(vis)
	var body := StaticBody2D.new()
	body.position = Vector2(x + w * 0.5, y + h * 0.5)
	var col := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(w, h)
	col.shape = rs
	body.add_child(col)
	wing.add_child(body)

func _add_wing_door(wing: Node2D) -> void:
	var dpos := Vector2(MOD_W * 0.5, MOD_H)
	var dvis := ColorRect.new()
	dvis.position = dpos - Vector2(70.0, 8.0)
	dvis.size = Vector2(140.0, 18.0)
	dvis.color = Color(0.62, 0.45, 0.2, 1.0)
	dvis.z_index = 200
	dvis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wing.add_child(dvis)
	var d := Area2D.new()
	d.name = "DoorToCellar"
	d.set_script(load("res://scripts/player/door.gd"))
	d.position = dpos
	d.set("target_scene", CELLAR_SCENE)
	d.set("spawn_position", CELLAR_SPAWN)
	var col := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(140.0, 30.0)
	col.shape = rs
	d.add_child(col)
	wing.add_child(d)
	var dl := Label.new()
	dl.text = "TANK FARM ↓"
	dl.position = dpos + Vector2(-46.0, 10.0)
	dl.add_theme_font_size_override("font_size", 12)
	dl.add_theme_color_override("font_color", Color(0.9, 0.7, 0.3, 1.0))
	dl.z_index = 200
	wing.add_child(dl)
