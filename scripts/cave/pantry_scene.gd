# pantry_scene.gd — the OG's hidden pantry room (scenes/pantry.tscn). User 11-26.
#
# Drawn like the BREWERY, not the cave grid: warm plank floor, whitewashed
# stone walls, wooden shelving, a lantern — a real room the OG kept. Built
# from PantryState: open tiles are floor, the rest is rock (solid, and the
# ones next to the floor can be dug out). Every fixture / dig spot / empty
# floor tile is a walk-up spot (pantry_spot.gd, A/E menu).
#   • West door → back into the cave crawlway.
#   • North ladder (the hatch) → up into the still valley.
class_name PantryScene
extends Node2D

const TILE := 72.0
const ORIGIN := Vector2(72.0, 72.0)
const PANTRY_SCENE_PATH := "res://scenes/pantry.tscn"
const CAVE_SCENE := "res://scenes/cave.tscn"
const FOREST_SCENE := "res://scenes/forest.tscn"
## Where the forest-side hatch drops you out (the valley, beside the hatch).
const VALLEY_SPAWN_OFFSET := Vector2(0, 70)

const FRUIT_COLORS := {
	"apples": Color(0.78, 0.16, 0.14), "pears": Color(0.72, 0.78, 0.3), "peaches": Color(0.95, 0.6, 0.35),
	"cherries": Color(0.5, 0.05, 0.12), "foraged_fruit": Color(0.42, 0.22, 0.55), "potatoes": Color(0.6, 0.45, 0.28),
	"bananas": Color(0.98, 0.86, 0.25),
}

var _world: Node2D
var _rock_body: StaticBody2D
var _spots: Node2D
var _hud: Label

static func tile_center(t: Vector2i) -> Vector2:
	return ORIGIN + (Vector2(t) + Vector2(0.5, 0.5)) * TILE

## Arriving from the cave: the floor tile just east of the door nook.
static func door_spawn() -> Vector2:
	return tile_center(Pantry.DOOR_TILE + Vector2i(1, 0))

## Arriving down the hatch ladder from the valley.
static func hatch_spawn() -> Vector2:
	return tile_center(Pantry.HATCH_TILE + Vector2i(0, 1))

static func valley_spawn() -> Vector2:
	return Moonshine.CAVE_EXIT_POS + Vector2(-120, -20) + VALLEY_SPAWN_OFFSET

func _p():
	return get_node_or_null("/root/PantryState")

func _ready() -> void:
	_world = get_node_or_null("World")
	if _world == null:
		_world = Node2D.new()
		_world.name = "World"
		add_child(_world)
	_rock_body = StaticBody2D.new()
	_rock_body.name = "Rock"
	_world.add_child(_rock_body)
	_spots = Node2D.new()
	_spots.name = "Spots"
	_world.add_child(_spots)
	# doors: west → cave, north ladder → valley
	var cave_door := Area2D.new()
	cave_door.name = "DoorToCave"
	cave_door.set_script(load("res://scripts/player/door.gd"))
	cave_door.set("target_scene", CAVE_SCENE)
	cave_door.set("spawn_position", _cave_spawn())
	var cc := CollisionShape2D.new()
	var cs := RectangleShape2D.new()
	cs.size = Vector2(20, TILE - 10)
	cc.shape = cs
	cave_door.add_child(cc)
	cave_door.position = tile_center(Pantry.DOOR_TILE) + Vector2(-TILE * 0.5 + 12, 0)
	_world.add_child(cave_door)
	var ladder := Area2D.new()
	ladder.name = "LadderToValley"
	ladder.set_script(load("res://scripts/player/door.gd"))
	ladder.set("target_scene", FOREST_SCENE)
	ladder.set("spawn_position", valley_spawn())
	var lc := CollisionShape2D.new()
	var ls := RectangleShape2D.new()
	ls.size = Vector2(TILE - 20, 20)
	lc.shape = ls
	ladder.add_child(lc)
	ladder.position = tile_center(Pantry.HATCH_TILE) + Vector2(0, -TILE * 0.5 + 12)
	_world.add_child(ladder)
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	_hud = Label.new()
	_hud.add_theme_font_size_override("font_size", 14)
	_hud.add_theme_color_override("font_color", Color(0.95, 0.88, 0.65))
	_hud.position = Vector2(16, 16)
	layer.add_child(_hud)
	var p = _p()
	if p:
		p.changed.connect(_on_pantry_changed)
	var carry = get_node_or_null("/root/CarryState")
	if carry:
		carry.changed.connect(_update_hud)
	_rebuild()
	_first_visit.call_deferred()
	_clamp_camera.call_deferred()
	_keep_player_on_floor()
	var cellar = get_node_or_null("/root/CaveCellarState")
	if cellar and cellar.has_signal("changed"):
		cellar.changed.connect(queue_redraw)   # barrels racked / emptied

func _cave_spawn() -> Vector2:
	# same maths as CaveDigController.pantry_spawn() (front view cell centre)
	var c: Vector3i = CaveState.PANTRY_DOOR_CELL
	# top-down floor view: u = col - VIEW_OX, v = (DEPTH-1) - depth - VIEW_OZ, 64-px squares
	return Vector2(60.0, 60.0) + Vector2((c.x - CaveState.VIEW_OX + 1) * 64.0 + 32.0, (CaveState.DEPTH - 1 - c.z - CaveState.VIEW_OZ) * 64.0 + 32.0)

func _first_visit() -> void:
	var p = _p()
	if p == null or p.visited:
		return
	p.visited = true
	var lr = get_node_or_null("/root/LessonRunner")
	if lr and lr.get("completed") is Dictionary and (lr.completed as Dictionary).has("theo_mythical_still"):
		var pd = get_node_or_null("/root/PortraitDialogue")
		if pd == null:
			return
		pd.say(PortraitLibrary.slugify("Theo"), [
			"Well, I'll be. So THIS is where he kept it all.",
			"Cold as a springhouse in here. Fruit'll keep a month on those shelves — longer if you pick it green and let it ripen down here.",
			"Mind the bananas, though. Put 'em next to ripe fruit and the whole shelf goes soft. Next to green fruit, though… ripens it right up.",
			"Go through his crates. A man who built a still in a hole in the ground didn't leave it empty.",
		], "Theo")

## Fruit moving about only needs a redraw; spots are rebuilt only when the
## room itself changes (digging, building) — rebuilding them under an open
## shelf menu would free the spot that owns it.
var _layout_sig := ""

func _on_pantry_changed() -> void:
	var p = _p()
	if p and _sig(p) != _layout_sig:
		_rebuild()
	else:
		queue_redraw()
		_update_hud()

func _sig(p) -> String:
	return str(p.open_tiles.size()) + "|" + str(p.fixtures)

func _rebuild() -> void:
	queue_redraw()
	for c in _rock_body.get_children():
		c.queue_free()
	for c in _spots.get_children():
		c.queue_free()
	var p = _p()
	if p == null:
		return
	_layout_sig = _sig(p)
	# rock: every closed tile in the grid + a frame around it
	for y in range(-1, Pantry.GRID_H + 1):
		for x in range(-1, Pantry.GRID_W + 1):
			var t := Vector2i(x, y)
			if p.is_open(t):
				continue
			var col := CollisionShape2D.new()
			var sh := RectangleShape2D.new()
			sh.size = Vector2(TILE, TILE)
			col.shape = sh
			col.position = tile_center(t)
			_rock_body.add_child(col)
	# spots
	for k in p.fixtures:
		_add_spot(Pantry.untkey(k), str(p.fixtures[k]))
	for t in p.diggable_tiles():
		_add_spot(t, "dig")
	for t in p.open_tiles:
		if p.is_buildable(t):
			_add_spot(t, "build")
	_update_hud()

func _add_spot(t: Vector2i, kind: String) -> void:
	var s := Area2D.new()
	s.set_script(load("res://scripts/cave/pantry_spot.gd"))
	s.set("tile", t)
	s.set("kind", kind)
	s.position = tile_center(t)
	_spots.add_child(s)

func _update_hud() -> void:
	var p = _p()
	var carry = get_node_or_null("/root/CarryState")
	if p == null or _hud == null:
		return
	_hud.text = "The OG's Pantry   ·   shelves %.0f / %.0f lb   ·   %s\nCold and dark: ripe fruit keeps a month here. Keep bananas away from the fruit." % [
			p.stored_lbs(), p.capacity(), carry.hud_text() if carry else ""]

# ── Drawing: the brewery's look (user 11-26) ─────────────────────────────────
# Blender art from "art work/pantry 3d/build_pantry.py" (assets/pantry/), same
# camera + scale as the brewery's hop shelf / chairs (drawn ×0.5): big
# flagstone floor, fieldstone walls with a 3/4 face on north edges, a wooden
# shelf that shows a crate per ~25 lb (green crates for green fruit), the OG's
# crates, the barrel rack, the carrier rack.
const ART := "res://assets/pantry/"
const SPRITE_SCALE := 0.5
const PANTRY_PX_PER_M := 54.7    # the pantry art scale (109.4 px/m drawn ×0.5) — barrels drawn to it
const LBS_PER_CRATE := 25.0
const WALL_FACE := 26.0           # px of north wall face showing above a floor tile
var _tex: Dictionary = {}
var _meta: Dictionary = {}

func _art(name: String) -> Texture2D:
	if not _tex.has(name):
		var p := ART + name + ".png"
		_tex[name] = load(p) if ResourceLoader.exists(p) else null
	return _tex[name]

func _sprite_meta(name: String) -> Dictionary:
	if _meta.is_empty():
		var t := FileAccess.get_file_as_string(ART + "pantry_meta.json")
		var j = JSON.parse_string(t) if t != "" else null
		_meta = (j.get("sprites", {}) as Dictionary) if j is Dictionary else {}
	return _meta.get(name, {})

## Draw a sprite so its object origin (bottom centre) lands on `at`.
func _blit(name: String, at: Vector2, mod := Color.WHITE) -> void:
	var tex := _art(name)
	if tex == null:
		return
	var m := _sprite_meta(name)
	var anchor := Vector2(m.get("anchor", [tex.get_width() * 0.5, tex.get_height()])[0], m.get("anchor", [0, tex.get_height()])[1])
	draw_texture_rect(tex, Rect2(at - anchor * SPRITE_SCALE, tex.get_size() * SPRITE_SCALE), false, mod)

func _room_rect() -> Rect2:
	return Rect2(ORIGIN - Vector2(TILE, TILE), Vector2(Pantry.GRID_W + 2, Pantry.GRID_H + 2) * TILE)

## Region of a whole-room texture under a world rect (textures span the room).
func _tex_region(tex: Texture2D, r: Rect2) -> Rect2:
	var room := _room_rect()
	var sx := tex.get_width() / room.size.x
	var sy := tex.get_height() / room.size.y
	return Rect2((r.position - room.position) * Vector2(sx, sy), r.size * Vector2(sx, sy))

func _draw() -> void:
	var p = _p()
	if p == null:
		return
	var room := _room_rect()
	var wall := _art("stone_wall")
	var floor_tex := _art("flagstone_floor")
	# rock everywhere, darker the further from the room
	if wall:
		draw_texture_rect(wall, room, false, Color(0.55, 0.52, 0.48))
	else:
		draw_rect(room, Color(0.2, 0.19, 0.17))
	for y in range(-1, Pantry.GRID_H + 1):
		for x in range(-1, Pantry.GRID_W + 1):
			var t := Vector2i(x, y)
			var tr := Rect2(ORIGIN + Vector2(t) * TILE, Vector2(TILE, TILE))
			if p.is_open(t):
				if floor_tex:
					draw_texture_rect_region(floor_tex, tr, _tex_region(floor_tex, tr))
				else:
					draw_rect(tr, Color(0.45, 0.4, 0.33))
			elif p.is_diggable(t):
				draw_rect(tr, Color(1.0, 0.9, 0.75, 0.06))
				var m := tr.get_center()   # the OG's chalk X
				draw_line(m + Vector2(-9, -9), m + Vector2(9, 9), Color(0.93, 0.9, 0.84, 0.55), 2.0)
				draw_line(m + Vector2(9, -9), m + Vector2(-9, 9), Color(0.93, 0.9, 0.84, 0.55), 2.0)
			else:
				draw_rect(tr, Color(0.0, 0.0, 0.0, 0.38))
	# walls: a 3/4 face on every north edge, soft shadows on the floor beside walls
	for t in p.open_tiles:
		var tr := Rect2(ORIGIN + Vector2(t) * TILE, Vector2(TILE, TILE))
		if not p.is_open(t + Vector2i(0, -1)):
			var face := Rect2(tr.position, Vector2(TILE, WALL_FACE))
			if wall:
				draw_texture_rect_region(wall, face, _tex_region(wall, face), Color(0.42, 0.39, 0.35))
			else:
				draw_rect(face, Color(0.3, 0.28, 0.25))
			draw_line(face.position, face.position + Vector2(TILE, 0), Color(0.75, 0.7, 0.62, 0.55), 2.0)   # lit top edge
			for i in 6:
				draw_rect(Rect2(tr.position + Vector2(0, WALL_FACE + i * 3), Vector2(TILE, 3)), Color(0, 0, 0, 0.22 - i * 0.035))
		if not p.is_open(t + Vector2i(-1, 0)):
			for i in 4:
				draw_rect(Rect2(tr.position + Vector2(i * 3, 0), Vector2(3, TILE)), Color(0, 0, 0, 0.16 - i * 0.04))
		if not p.is_open(t + Vector2i(1, 0)):
			for i in 4:
				draw_rect(Rect2(tr.position + Vector2(TILE - (i + 1) * 3, 0), Vector2(3, TILE)), Color(0, 0, 0, 0.12 - i * 0.03))
		if not p.is_open(t + Vector2i(0, 1)):
			draw_rect(Rect2(tr.position + Vector2(0, TILE - 4), Vector2(TILE, 4)), Color(0.2, 0.18, 0.15))   # south wall lip
	# lantern light pooling round the OG's room
	var mid := tile_center(Vector2i(4, 8)) + Vector2(TILE * 0.5, 0)
	for i in 6:
		draw_circle(mid, 300.0 - i * 45.0, Color(1.0, 0.8, 0.45, 0.03))
	_draw_ladder(Pantry.HATCH_TILE)
	_draw_door(Pantry.DOOR_TILE)
	# fixtures, back rows first so lower ones overlap them
	var keys: Array = p.fixtures.keys()
	keys.sort_custom(func(a, b): return Pantry.untkey(a).y < Pantry.untkey(b).y)
	for k in keys:
		var t := Pantry.untkey(k)
		var foot := tile_center(t) + Vector2(0, TILE * 0.32)   # back against the tile's north edge
		match str(p.fixtures[k]):
			"shelf": _draw_shelf(foot, p.shelf_lots(k), p.ethylene_at(k))
			"rack":
				var cc = get_node_or_null("/root/CaveCellarState")
				# the Blender barrels (toon + ink, like the brewery kegs) on their oak cradle
				var rc: Vector3i = p.rack_cell(t)
				var rk: Array = (cc.rack(rc) as Array) if cc else []
				var sizes: Array = []
				var musty: Array = []
				for i in rk.size():
					sizes.append(CaveAging.barrel_size(rk[i]))
					musty.append(bool(cc.barrel_state(rc, i).musty))
				if BarrelArt.draw_cave_stack(self, foot - Vector2(0, 0.5 * PANTRY_PX_PER_M), sizes, PANTRY_PX_PER_M, musty):
					pass   # hand-stacked on oak timbers, like the cave cellar
				elif BarrelArt.tex("cradle_end") != null:
					BarrelArt.draw_rack(self, foot, sizes, PANTRY_PX_PER_M, musty)
				else:
					_blit("barrel_rack_%d" % clampi(rk.size(), 0, 4), foot)
			"crate": _blit("og_crates_empty" if p.stash_taken else "og_crates_full", foot)
			"hooks": _blit("carrier_rack", foot)

func _draw_shelf(foot: Vector2, lots: Array, eth: bool) -> void:
	_blit("pantry_shelf", foot)
	var m := _sprite_meta("pantry_shelf")
	var slots: Array = m.get("slots", [])
	var anchor := Vector2(m.get("anchor", [70, 164])[0], m.get("anchor", [70, 164])[1])
	var crates: Array = []   # [sprite, modulate]
	for l in lots:
		var item := str(l.item)
		var name := "crate_%s%s" % [item, "_green" if bool(l.green) and _art("crate_%s_green" % item) != null else ""]
		var mod := Color.WHITE
		if _art(name) == null:   # no crate art for this fruit yet: a plain crate tinted its colour
			name = "crate_empty"
			mod = (FruitDB.by_item(item).get("color", Color.WHITE) as Color).lerp(Color.WHITE, 0.4)
		if float(l.life) < 0.0:
			mod = Color(0.55, 0.45, 0.35)   # rotting: brown and dull
		for i in int(ceil(float(l.lbs) / LBS_PER_CRATE)):
			crates.append([name, mod])
	for i in mini(crates.size(), slots.size()):
		var s: Array = slots[i]
		_blit(crates[i][0], foot + (Vector2(s[0], s[1]) - anchor) * SPRITE_SCALE, crates[i][1])
	if crates.size() > slots.size():
		pass   # (shelf caps at SHELF_LBS, so this never overflows)
	if eth:   # banana gas: a faint yellow haze round the shelf
		draw_circle(foot + Vector2(0, -40), 46.0, Color(0.98, 0.86, 0.25, 0.10))

func _draw_door(t: Vector2i) -> void:
	var o := ORIGIN + Vector2(t) * TILE
	draw_rect(Rect2(o + Vector2(0, 6), Vector2(16, TILE - 12)), Color(0.3, 0.2, 0.12))
	draw_rect(Rect2(o + Vector2(2, 9), Vector2(12, TILE - 18)), Color(0.5, 0.34, 0.2))
	for i in 3:
		draw_line(o + Vector2(2, 20 + i * 16), o + Vector2(14, 20 + i * 16), Color(0.34, 0.23, 0.13), 1.5)
	draw_circle(o + Vector2(12, TILE * 0.5), 2.0, Color(0.75, 0.7, 0.5))

func _draw_ladder(t: Vector2i) -> void:
	var o := ORIGIN + Vector2(t) * TILE
	draw_rect(Rect2(o + Vector2(14, 0), Vector2(TILE - 28, 16)), Color(0.85, 0.95, 0.7, 0.55))   # daylight down the hatch
	for x in [20.0, TILE - 20.0]:
		draw_line(o + Vector2(x, 2), o + Vector2(x, TILE - 6), Color(0.38, 0.27, 0.17), 4.0)
	for i in 5:
		draw_line(o + Vector2(20, 10 + i * 12), o + Vector2(TILE - 20, 10 + i * 12), Color(0.45, 0.32, 0.2), 3.0)

## Keep the camera inside the room's rock frame (no grey void past the edge).
func _clamp_camera() -> void:
	await get_tree().process_frame
	var r := _room_rect()
	for cam in find_children("*", "Camera2D", true, false):
		var c := cam as Camera2D
		c.limit_left = int(r.position.x)
		c.limit_top = int(r.position.y)
		c.limit_right = int(r.end.x)
		c.limit_bottom = int(r.end.y)

## Safety net: never leave the player standing inside rock (a stale save, a bad
## spawn) — put them on the nearest floor tile.
func _keep_player_on_floor() -> void:
	for i in 3:
		await get_tree().process_frame   # PlayerMover places the player a frame after load
	var p = _p()
	var pl := find_child("Player", true, false) as Node2D
	if p == null or pl == null:
		return
	var t := Vector2i(floor((pl.position.x - ORIGIN.x) / TILE), floor((pl.position.y - ORIGIN.y) / TILE))
	if not p.is_open(t) or t == Pantry.DOOR_TILE or t == Pantry.HATCH_TILE:
		pl.position = tile_center(p.nearest_open(t))
