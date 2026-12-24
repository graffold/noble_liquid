# tank_farm_placer.gd — the outdoor tank farm wing: where it fits, and drawing it.
#
# Landscaping (watershed_editor.gd) offers it once the owned brewhouse can fill it
# (TankFarm.available), and asks plan_at() where it would land under the cursor. The
# wing covers a 6 x 5 block of ground squares, sits flush against the brewery (or
# anything added on to it), and is a roof deck of roof-cut cylinders + a door into
# the cellar. The reinforced foundation under it is part of the price.
# Placed wings live in SiteGrid.tank_farms, so they're saved with the site.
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
const BLOCK := Vector2i(6, 5)      # ground squares under one wing
const CELLAR_SCENE: String = "res://scenes/tank_farm_cellar.tscn"
const CELLAR_SPAWN: Vector2 = Vector2(480, 545)   # cellar's south (outside) door entry

static func cost() -> float:
	return SiteGrid.HEAVY_FOUNDATION_COST * BLOCK.x * BLOCK.y

func _ready() -> void:
	for f in SiteGrid.tank_farms:
		_spawn_wing(f.rect.position)

## Where a wing would go with the cursor at `at`: { rect, cells, why }. `why` is ""
## when it fits, else what's wrong, in words for the player.
func plan_at(at: Vector2) -> Dictionary:
	var half := Vector2(BLOCK) * SiteGrid.BCELL * 0.5
	var c0: Vector2i = SiteGrid.out_cell_at(at - half + Vector2.ONE * SiteGrid.BCELL * 0.5)
	var block := Rect2(Vector2(c0) * SiteGrid.BCELL, half * 2.0)
	var cells: Array = []
	for y in BLOCK.y:
		for x in BLOCK.x:
			cells.append(c0 + Vector2i(x, y))
	# Sit flush against whichever side touches the brewery.
	var rect := Rect2(block.position, Vector2(MOD_W, MOD_H))
	var touches := true
	if _side_touches(c0, Vector2i(0, -1)) or _side_touches(c0, Vector2i(-1, 0)):
		pass                                                  # top-left corner is right already
	elif _side_touches(c0, Vector2i(1, 0)):
		rect.position.x = block.end.x - MOD_W
	else:
		touches = false
	return {"rect": rect, "cells": cells, "why": _problem(cells, rect, touches)}

## Is there brewery along this whole-block side?
func _side_touches(c0: Vector2i, dir: Vector2i) -> bool:
	for i in (BLOCK.y if dir.x != 0 else BLOCK.x):
		var c := c0 + (Vector2i(BLOCK.x if dir.x > 0 else -1, i) if dir.x != 0 else Vector2i(i, -1))
		if SiteGrid.is_building_square("brewery", c):
			return true
	return false

func _problem(cells: Array, rect: Rect2, touches: bool) -> String:
	for c in cells:
		if SiteGrid.is_building_square("brewery", c):
			return "The tank farm goes beside the brewery, not on it."
		if SiteGrid._in_no_build(c):
			return "The tank farm can't go on the street."
	# Its own south door needs somewhere to walk up to.
	var apron := Rect2(rect.position.x, rect.end.y, rect.size.x, SiteGrid.BCELL)
	if SiteGrid.outside_building_blocks(apron):
		return "The tank farm's door faces south. Leave room in front of it."
	if not touches:
		return "The tank farm has to touch the brewery."
	if rect.has_point(SiteGrid.outside_entrance_pos("brewery")) or rect.has_point(SiteGrid.outside_exit_spawn("brewery")):
		return "That would block the brewery's front door."
	for i in FarmState.cell_count():
		if FarmState.tile_world_rect(i).intersects(rect):
			return "There's farmland in the way."
	return ""

## Build it (the caller has checked `why` and taken the money).
func place(plan: Dictionary) -> void:
	for c in plan.cells:
		SiteGrid.heavy_prep_square(c)
	SiteGrid.add_tank_farm(plan.rect, _compute_door(plan.rect))
	_spawn_wing(plan.rect.position)
	_move_player_clear(plan.rect)

# Map the wing's touch edge/point on the brewery footprint (outside coords) into
# the brewery INTERIOR rect, so the brewery-side door lands on the matching wall.
func _compute_door(w: Rect2) -> Vector2:
	var b: Rect2 = SiteGrid.outside_building_footprint("brewery")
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
	return pos

# If the player is standing inside the new footprint, bump them just south of it
# (clear of the walls) so they don't get trapped in the building they just placed.
func _move_player_clear(r: Rect2) -> void:
	var player := get_tree().current_scene.find_child("Player", true, false) as Node2D
	if player != null and r.grow(12.0).has_point(player.global_position):
		player.global_position = Vector2(r.get_center().x, r.position.y + r.size.y + 72.0)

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
