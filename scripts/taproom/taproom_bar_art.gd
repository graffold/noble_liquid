extends Node2D
class_name TaproomBarArt
## The taproom bar counter + bar stools as Blender-rendered 3D sprites, in one of six
## styles (GameManager.bar_style). Source: art work/taproom 3d/build_bar*.py +
## render_bar_game.py → assets/taproom/bar/bar_<style>.png, stool_<style>.png and
## bar_meta.json (image size + anchor pixel; rendered at 2x game scale).
##
## The bar sprite's anchor (front floor line, centre) sits on the BarCounter's front
## edge; it draws above the bartender (z 1) so the counter hides their legs, while
## stools/customers south of it stay in front. Collision, seats and the old ColorRect
## nodes are untouched — the flat visuals are just hidden while art is present.

const STYLES := ["rustic", "industrial", "pub", "modern", "deco", "barrel"]
const STYLE_NAMES := {"rustic": "Rustic Barnwood", "industrial": "Industrial", "pub": "Classic Pub",
	"modern": "Modern Brewery", "deco": "Speakeasy Deco", "barrel": "Barrel Stave"}
const ART_DIR := "res://assets/taproom/bar/"
const ART_SCALE := 0.5            # sprites are rendered at 2x
const STOOL_FLOOR_DY := 23.0      # stool feet below the old stool box centre: seat lands at a seated customer's hips (BAR_SEAT_Y 258, user 11-09: stools closer to the bar ×2)

var _meta: Dictionary = {}
var _bar: Sprite2D
var _stools: Array = []
var _hidden: Array = []

func _ready() -> void:
	var f := FileAccess.open(ART_DIR + "bar_meta.json", FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_meta = m
	var gm := get_node_or_null("/root/GameManager")
	if gm and not gm.bar_style_changed.is_connected(_on_style):
		gm.bar_style_changed.connect(_on_style)
	if gm and gm.has_signal("serving_slots_changed"):   # wider station = fewer stools
		gm.serving_slots_changed.connect(func(_n): apply_style(str(gm.bar_style)))
	# The room turns (TaproomView): chairs re-pick their views + draw order when the
	# camera swaps between the open (turned) and closed views.
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t): apply_style(str(gm.bar_style) if gm else "rustic"))
	apply_style(str(gm.bar_style) if gm else "rustic")
	# Potted plants on the tables + the bar top between seats (after the bar sprite, so a
	# bar pot at the same z draws over the counter).
	var tp := TablePlants.new()
	tp.name = "TablePlants"
	add_child(tp)

func _on_style(style: String) -> void:
	apply_style(style)

func apply_style(style: String) -> void:
	if not STYLES.has(style):
		style = "rustic"
	_apply_floor(style)
	var bar_tex := _tex("bar_" + style)
	var stool_tex := _tex("stool_" + style)
	var taproom := get_parent()
	if bar_tex == null or taproom == null:
		_restore_flat()
		return
	var counter := taproom.get_node_or_null("BarCounter") as Node2D
	if counter == null:
		return
	# ── counter ──
	if _bar == null:
		_bar = Sprite2D.new()
		_bar.name = "BarSprite"
		_bar.z_index = 1
		_bar.centered = false
		_bar.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(_bar)
	# The room is turned (TaproomView): open = seen from the customer side (front
	# render); closed = the counter runs down the screen with the customers on the
	# left, seen from its south end (render_bar_side.py → bar_<style>_side).
	var key := "bar_" + style
	var q := _quarters()
	if q % 2 == 1 and _tex(key + "_side") != null:
		key += "_side"
		bar_tex = _tex(key)
	var bm: Dictionary = _meta.get(key, {})
	_bar.texture = bar_tex
	_bar.scale = Vector2(ART_SCALE, ART_SCALE)
	_bar.flip_h = q == 3             # turned the other way: customers on the right
	var front := counter.position + Vector2(0.0, 15.0)        # BarCounter is 30 tall, centred
	_bar.position = front                                      # origin = front-centre floor point
	_bar.offset = -_anchor(bm)
	if _bar.flip_h:
		_bar.offset.x = _anchor(bm).x - bar_tex.get_width()
	_upright(_bar)
	_hide(counter.get_node_or_null("Visual"))
	# ── stools: one sprite per old Stool<N> box ──
	for s in _stools:
		(s as Node).queue_free()
	_stools.clear()
	var sm: Dictionary = _meta.get("stool_" + style, {})
	var sa := _anchor(sm)
	for n in taproom.get_children():
		if n is ColorRect and String(n.name).begins_with("Stool") and String(n.name) != "StoolsInfo":
			var r := n as ColorRect
			if not ServingStation.seat_open(r.position.x + r.size.x * 0.5):
				_hide(r)          # the serving station took this seat (user 11-09)
				continue
			var spr := Sprite2D.new()
			spr.centered = false
			spr.texture = stool_tex
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2(ART_SCALE, ART_SCALE)
			var feet := r.position + r.size * 0.5 + _screen_down() * STOOL_FLOOR_DY
			spr.position = feet               # origin = the floor point, so it turns in place
			spr.offset = -sa
			_upright(spr)
			add_child(spr)
			_stools.append(spr)
			_hide(r)
	var info := taproom.get_node_or_null("StoolsInfo") as CanvasItem
	_hide(info)
	_apply_tables(style, taproom)

## Tables: one table sprite per Table<N> StaticBody2D + a chair at each of its 4 seats
## (main_scene TABLE seat offsets ±34), each chair turned to face the table. Drawn back
## to front: far chair, side chairs (tucked under the top), table, near chair.
const SEAT_OFF := 34.0
const CHAIR_FEET_DY := 24.0       # chair feet below the seat point (same as the stools)
var _table_sprites: Array = []

## FEST day in the taproom: the tables are put away (FestGate).
var _tables_out := true
func show_tables(on: bool) -> void:
	_tables_out = on
	for s in _table_sprites:
		if is_instance_valid(s):
			(s as CanvasItem).visible = on
	var tp := find_child("TablePlants", true, false) as CanvasItem
	if tp:
		tp.visible = on

func _apply_tables(style: String, taproom: Node) -> void:
	for s in _table_sprites:
		(s as Node).queue_free()
	_table_sprites.clear()
	if _tex("table_" + style) == null:
		return
	# The room may be turned on screen (TaproomView): each chair faces the table in
	# ROOM terms, so pick the view it shows on SCREEN, drop its feet toward screen-down,
	# and draw back to front by what's far / beside / near on screen.
	var down := _screen_down()
	for n in taproom.get_children():
		if not (n is StaticBody2D and String(n.name).begins_with("Table")):
			continue
		var c: Vector2 = (n as Node2D).position
		var pieces: Array = []   # [order, key, floor_pt]
		for seat in [[Vector2(0.0, -SEAT_OFF), "south"], [Vector2(-SEAT_OFF, 0.0), "east"],
				[Vector2(SEAT_OFF, 0.0), "west"], [Vector2(0.0, SEAT_OFF), "north"]]:
			var view: String = CHAIR_VIEW[_on_screen(str(seat[1]))]
			pieces.append([CHAIR_ORDER[view], "chair_%s_%s" % [style, view], c + seat[0] + down * CHAIR_FEET_DY])
		pieces.append([2, "table_" + style, c])
		pieces.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
		for p in pieces:
			_place(str(p[1]), p[2])
		_hide(n.get_node_or_null("Visual"))

## Chair render per on-screen facing, and its draw slot around the table:
## far chair (faces us) → side chairs (tucked under the top) → table → near chair.
const CHAIR_VIEW := {"south": "front", "east": "faceright", "west": "faceleft", "north": "back"}
const CHAIR_ORDER := {"front": 0, "faceright": 1, "faceleft": 1, "back": 3}

## Room-local facing → how it faces on screen right now (identity without TaproomView).
func _on_screen(f: String) -> String:
	var tv := get_node_or_null("/root/TaproomView")
	return str(tv.room_facing_on_screen(f)) if tv else f

## Screen-down as a room-local direction (room +y when the view is turned).
func _screen_down() -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	if tv == null:
		return Vector2.DOWN
	return Vector2.DOWN.rotated(-float(tv.room_screen_quarters()) * PI * 0.5)

func _quarters() -> int:
	var tv := get_node_or_null("/root/TaproomView")
	return int(tv.room_screen_quarters()) if tv else 0

## Stands upright on screen whichever way the room is turned (TaproomView group).
func _upright(spr: Node2D) -> void:
	spr.add_to_group("room_upright")
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		spr.rotation = tv.room_upright_rot()

func _place(key: String, floor_pt: Vector2) -> void:
	var tex := _tex(key)
	if tex == null:
		return
	var spr := Sprite2D.new()
	spr.centered = false
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	spr.scale = Vector2(ART_SCALE, ART_SCALE)
	spr.position = floor_pt                       # origin = floor point: turns in place
	spr.offset = -_anchor(_meta.get(key, {}))
	_upright(spr)
	add_child(spr)
	spr.visible = _tables_out
	_table_sprites.append(spr)

func _anchor(m: Dictionary) -> Vector2:
	var a = m.get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO

func _tex(n: String) -> Texture2D:
	var p := ART_DIR + n + ".png"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

func _hide(ci: CanvasItem) -> void:
	if ci != null and ci.visible:
		ci.visible = false
		_hidden.append(ci)

func _restore_flat() -> void:
	for ci in _hidden:
		if is_instance_valid(ci):
			(ci as CanvasItem).visible = true
	_hidden.clear()
	if _bar:
		_bar.texture = null
	for s in _stools + _table_sprites:
		(s as Node).queue_free()
	_stools.clear()
	_table_sprites.clear()

## Spawns the art node under World/Taproom (idempotent). Called from main_scene.
static func ensure(main: Node) -> void:
	var taproom := main.get_node_or_null("World/Taproom")
	if taproom == null or taproom.get_node_or_null("TaproomBarArt") != null:
		return
	var art := TaproomBarArt.new()
	art.name = "TaproomBarArt"
	taproom.add_child(art)
	_add_wood_floor(main)
	# Used glasses left on the bar / tables + the ones the player is carrying.
	var glasses := LooseGlassesView.new()
	glasses.name = "LooseGlasses"
	taproom.add_child(glasses)

## Wood-plank taproom floor (seamless 512 px tile = 256 game px, generated from the
## Blender bar sheet's floor look). Laid in World right BEFORE TaproomTint so the
## tint, walls, furniture and people all draw over it.
const FLOOR_TEX := "res://assets/taproom/floor/wood_floor.png"
## Each style has its own floor, picked to contrast its bar + furniture (user 11-08):
## art work/taproom 3d/make_floors.py → floor_<style>.png (same 512 px = 256 game px tile).
static func floor_tex_for(style: String) -> Texture2D:
	var p := "res://assets/taproom/floor/floor_%s.png" % style
	return load(p) if ResourceLoader.exists(p) else load(FLOOR_TEX)

func _apply_floor(style: String) -> void:
	if get_tree() == null:
		return
	# Planks keep running the same way ON SCREEN when the open view turns 90°
	# (TaproomView): the floor is fixed in the world, so its texture turns instead.
	var tv := get_node_or_null("/root/TaproomView")
	var turned: bool = tv != null and bool(tv.get("turned"))
	for fl in get_tree().get_nodes_in_group(WOOD_FLOOR_GROUP):
		(fl as Polygon2D).texture = floor_tex_for(style)
		(fl as Polygon2D).texture_rotation = PI * 0.5 if turned else 0.0

const WOOD_FLOOR_GROUP := "taproom_wood_floor"

## (Re)lay the taproom floor = the taproom rect MINUS the cold box, so the cold room
## always keeps its own floor. Re-runs whenever SiteGrid changes (the player can
## extend the cold box into the taproom, in any direction), clipping with
## Geometry2D so any overlap shape works — not just the starting top-left corner.
static func _add_wood_floor(main: Node) -> void:
	var world := main.get_node_or_null("World")
	var tint := main.get_node_or_null("World/TaproomTint") as Control
	if world == null or tint == null or not ResourceLoader.exists(FLOOR_TEX):
		return
	for old in main.get_tree().get_nodes_in_group(WOOD_FLOOR_GROUP):
		old.free()
	var r := Rect2(tint.position, tint.size)
	var pieces: Array = [PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])]
	var sg := main.get_node_or_null("/root/SiteGrid")
	if sg != null and sg.get("cold_rect") is Array and (sg.cold_rect as Array).size() == 4:
		var cr: Array = sg.cold_rect
		var c := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
		if c.intersects(r):
			var hole := PackedVector2Array([c.position, Vector2(c.end.x, c.position.y), c.end, Vector2(c.position.x, c.end.y)])
			pieces = []
			# The cold box always touches the building's north wall, so the clip
			# never leaves an enclosed hole — every returned polygon is floor.
			for poly in Geometry2D.clip_polygons(pieces_base(r), hole):
				pieces.append(poly)
		# keep the floor in step with the cold box (connect once per scene)
		if not main.has_meta("wood_floor_tracks_cold") and sg.has_signal("changed"):
			main.set_meta("wood_floor_tracks_cold", true)
			# static function: nothing disconnects this lambda for us when the scene goes
			var on_changed := func():
				if is_instance_valid(main) and main.is_inside_tree():
					_add_wood_floor(main)
			sg.changed.connect(on_changed)
			main.tree_exiting.connect(func(): sg.changed.disconnect(on_changed), CONNECT_ONE_SHOT)
	var gm := main.get_node_or_null("/root/GameManager")
	var tex := floor_tex_for(str(gm.bar_style) if gm else "rustic")
	var idx := tint.get_index()
	for i in pieces.size():
		var fl := Polygon2D.new()
		fl.name = "TaproomWoodFloor" if i == 0 else "TaproomWoodFloor%d" % i
		fl.add_to_group(WOOD_FLOOR_GROUP)
		fl.polygon = pieces[i]
		fl.texture = tex
		fl.texture_scale = Vector2(2.0, 2.0)            # 512 px tile → 256 world px
		var tv := main.get_node_or_null("/root/TaproomView")
		fl.texture_rotation = PI * 0.5 if tv != null and bool(tv.get("turned")) else 0.0
		fl.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		fl.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		world.add_child(fl)
		world.move_child(fl, idx)

static func pieces_base(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
