extends Node2D
class_name GlassStorageArt
## Blender-rendered GLASS STORAGE (art work/taproom 3d/build_glass_storage.py): one
## wall unit per taproom bar style (GameManager.bar_style), modelled in the back-bar
## tap bays' coordinates. The render is the EMPTY unit; this node lines up the
## glasses the player actually has in storage (FloorInventory, the 17 glassware
## types) on its three rows — two wall shelves + the base cabinet top — using the
## real Blender glass sprites (assets/glassware/<key>.png, 26 px/cm side view) shrunk
## to taproom scale. Re-draws when the inventory or the bar style changes.
##
## Local space = the GlassStorage node: y 0 = wall top, the cabinet front meets the
## floor at y ≈ 54.

const ART_DIR := "res://assets/taproom/glass_storage/"
const GLASS_DIR := "res://assets/glassware/"
const SPRITE_PX_PER_CM := 26.0          # glass sprites (render_sprites.py)
const TAPROOM_PX_PER_M := 54.7
const COS30 := 0.8660254
## Most glasses of one type shown before it just reads as "a lot" (keeps variety).
const MAX_PER_TYPE := 14
const GAP := 0.7                        # px between glasses
## Cabinet front meets the floor here (local px): 46 + 0.30 m * sin30 * 54.7.
const CAB_FRONT_Y := 54.2

var _meta: Dictionary = {}
var _glass_meta: Dictionary = {}
var _bg: Texture2D = null
var _style := ""
var _layout: Array = []                 # [{tex, pos, size}]

static func ensure(main: Node) -> void:
	var gs := main.get_node_or_null("World/Taproom/GlassStorage") as Node2D
	if gs == null or gs.get_node_or_null("StorageArt") != null:
		return
	if not ResourceLoader.exists(ART_DIR + "storage_rustic.png"):
		return                                  # art missing → keep the flat rect
	var vis := gs.get_node_or_null("Visual") as CanvasItem
	if vis:
		vis.visible = false
		vis.set_meta("keep_hidden", true)
	# Movable + rotatable (user 11-09). The node origin moves from the wall top to the
	# PIVOT (floor under the footprint centre) so it turns in place; the scene's
	# (1890, 24) wall-top spot becomes (1890, 24 + PIVOT_Y).
	if gs.get_script() == null:
		gs.position.y += PIVOT_Y
	RotatableFixture.adopt(gs, {
			"facing": "east", "footprint_ns": Vector2(180, 40), "interact_ns": Vector2(200, 44),   # default: the NORTH wall (room x 1350 — the room is turned, user 12-03), front into the seating
		"solid_path": "Cabinet", "interact_path": "Interact",
		"title_path": "Title", "hint_path": "Interact/Hint", "north_label_lift": 60.0})
	var art := GlassStorageArt.new()
	art.name = "StorageArt"
	art.set_meta("fixture_art", true)
	gs.add_child(art)
	gs.move_child(art, 0)

## Local y of the pivot below the wall-top origin the art was modelled from:
## 46 (wall/floor line) + half the 0.30 m cabinet depth seen at 30° (0.15·0.5·54.7).
const PIVOT_Y := 50.1

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_meta = _read_json(ART_DIR + "glass_storage_meta.json")
	_glass_meta = _read_json(GLASS_DIR + "glass_sprites.json")
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("bar_style_changed"):
		gm.bar_style_changed.connect(func(_s): refresh())
	var fi := get_node_or_null("/root/FloorInventory")
	if fi and fi.has_signal("changed"):
		fi.changed.connect(refresh)
	# Stand upright on screen + re-pick the render when the view swaps (TaproomView).
	add_to_group("room_upright")
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		rotation = tv.room_upright_rot()
		tv.view_swapped.connect(func(_t): refresh())
	var par := get_parent()
	if par and par.has_signal("facing_changed"):
		par.facing_changed.connect(func(_f): refresh())
	refresh()

## The facing as SEEN on screen: the taproom turns with the camera (TaproomView), so
## a unit facing east in the room shows its front (south) render while closed.
func _facing() -> String:
	var f = get_parent().get("facing") if get_parent() else null
	var fc: String = str(f) if f != null else "south"
	var tv := get_node_or_null("/root/TaproomView")
	return str(tv.room_facing_on_screen(fc)) if tv else fc

## Background rect (local, pivot space) for the current style + facing.
var _bg_rect := Rect2()

## The 3 glass rows as [start, end] points in pivot space (screen px). South rows run
## left→right along the shelves; east/west rows run along the shelf INTO the room
## (foreshortened); facing north the back panel hides the glasses (no rows).
func _row_lines() -> Array:
	var fc := _facing()
	var out: Array = []
	if fc == "south":
		for r in _meta.get("rows", []):
			var y: float = float(r["y"]) - PIVOT_Y
			out.append([Vector2(float(r["x0"]), y), Vector2(float(r["x1"]), y)])
		return out
	if fc == "north":
		return out
	var v: Dictionary = _meta.get("views", {}).get("storage_%s_%s" % [_style, fc], {})
	var an: Array = v.get("anchor", [0, 0])
	var a0 := Vector2(float(an[0]), float(an[1]))
	for r in v.get("rows", []):
		out.append([Vector2(float(r[0][0]), float(r[0][1])) - a0, Vector2(float(r[1][0]), float(r[1][1])) - a0])
	return out

static func _read_json(p: String) -> Dictionary:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}

## Glass types + how many of each are in storage, in the Glass Storage menu's order.
func _stock() -> Array:
	var out: Array = []
	var fi := get_node_or_null("/root/FloorInventory")
	if fi == null:
		return out
	for g in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
		var n: int = int(fi.in_storage(g.inventory_var))
		if n > 0 and ResourceLoader.exists(GLASS_DIR + g.inventory_var + ".png"):
			out.append([g.inventory_var, n])
	return out

func refresh() -> void:
	var gm := get_node_or_null("/root/GameManager")
	_style = str(gm.bar_style) if gm else "rustic"
	var fc := _facing()
	if fc == "south":
		var p := ART_DIR + "storage_%s.png" % _style
		_bg = load(p) if ResourceLoader.exists(p) else load(ART_DIR + "storage_rustic.png")
		var fr: Array = _meta.get("frame", [-96, -8, 192, 70])
		_bg_rect = Rect2(float(fr[0]), float(fr[1]) - PIVOT_Y, float(fr[2]), float(fr[3]))
	else:
		var key := "storage_%s_%s" % [_style, fc]
		var v: Dictionary = _meta.get("views", {}).get(key, {})
		_bg = load(ART_DIR + key + ".png") if ResourceLoader.exists(ART_DIR + key + ".png") else null
		var an: Array = v.get("anchor", [0, 0])
		_bg_rect = Rect2(-float(an[0]), -float(an[1]), float(v.get("w", 0)), float(v.get("h", 0)))
	_layout = _build_layout(_stock())
	queue_redraw()

## Glasses fill the rows top shelf → bottom, left to right, grouped by type. Each type
## shows min(count, MAX_PER_TYPE); if that still overflows, every type is cut back
## evenly so each owned type keeps at least one glass on show.
func _build_layout(stock: Array) -> Array:
	var lines: Array = _row_lines()
	if lines.is_empty() or stock.is_empty():
		return []
	var sx: float = TAPROOM_PX_PER_M / 100.0 / SPRITE_PX_PER_CM     # px per sprite px (across)
	var sy: float = sx * COS30                                       # 30° camera shortens height
	if _facing() in ["west", "east"]:
		return _build_side_layout(stock, lines, sx, sy)
	# Every row holds the same real shelf length (ROW_LEN world px); glasses are spaced
	# by their real width along it and mapped onto the row's screen line.
	var cap_px: float = ROW_LEN * lines.size()
	var shown: Dictionary = {}
	var limit := MAX_PER_TYPE
	while true:
		var need := 0.0
		for s in stock:
			var w: float = _tex_w(s[0]) * sx + GAP
			need += w * mini(int(s[1]), limit)
		if need <= cap_px * 0.98 or limit <= 1:
			for s in stock:
				shown[s[0]] = mini(int(s[1]), limit)
			break
		limit -= 1
	var out: Array = []
	var ri := 0
	var t := 0.0                                  # distance along the current row
	for s in stock:
		var key: String = s[0]
		var tex: Texture2D = load(GLASS_DIR + key + ".png")
		var k: float = DISPLAY_SCALE if display_mode == "display" else 1.0
		var sz := Vector2(tex.get_width() * sx, tex.get_height() * sy) * k
		var gap: float = GAP * (6.0 if display_mode == "display" else 1.0)
		var n: int = 1 if display_mode == "display" else int(shown[key])
		for i in n:
			if t + sz.x > ROW_LEN:
				ri += 1
				if ri >= lines.size():
					return _depth_sorted(out)
				t = 0.0
			var a: Vector2 = lines[ri][0]
			var b: Vector2 = lines[ri][1]
			var pt: Vector2 = a.lerp(b, (t + sz.x * 0.5) / ROW_LEN)   # base centre of the glass
			out.append({"tex": tex, "key": key, "pos": pt - Vector2(sz.x * 0.5, sz.y), "size": sz,
					"row": ri, "count": int(s[1])})
			t += sz.x + gap
	return _depth_sorted(out)

## Shelf length each row holds (world px; the unit's ROW_X span).
const ROW_LEN := 168.0

## SIDE views (user 11-09: "hard to see the glass types from the side"). Seen end-on,
## all three shelves fall on one screen column, so real spacing piles every glass on
## top of the next. Instead: ONE glass per owned type, a bit larger, evenly spaced
## along each shelf. The shelves are STEPPED (top 0.10 m deep, middle 0.20, cabinet
## 0.30) so each row stands on its own step = its own column from the side.
const SIDE_SCALE := 1.15

func _build_side_layout(stock: Array, lines: Array, sx: float, sy: float) -> Array:
	var out: Array = []
	var nrows: int = lines.size()
	var per_row: int = ceili(float(stock.size()) / nrows)
	for i in stock.size():
		var key: String = stock[i][0]
		var r: int = i / per_row
		var j: int = i % per_row
		var in_row: int = mini(per_row, stock.size() - r * per_row)
		var tex: Texture2D = load(GLASS_DIR + key + ".png")
		var sz := Vector2(tex.get_width() * sx, tex.get_height() * sy) * SIDE_SCALE
		var a: Vector2 = lines[r][0]
		var b: Vector2 = lines[r][1]
		var pt: Vector2 = a.lerp(b, (j + 0.5) / float(in_row))
		out.append({"tex": tex, "key": key, "pos": pt - Vector2(sz.x * 0.5, sz.y), "size": sz,
				"row": r, "count": int(stock[i][1])})
	return _depth_sorted(out)

## Back-to-front: glasses further up the screen (further back) draw first.
static func _depth_sorted(arr: Array) -> Array:
	arr.sort_custom(func(p, q): return (p["pos"].y + p["size"].y) < (q["pos"].y + q["size"].y))
	return arr

func _tex_w(key: String) -> float:
	var m: Dictionary = _glass_meta.get(key, {})
	return float(m.get("w", 240))

## How the glasses are shown — options mocked up for the user (11-09: "pint glasses are
## hard to see"):
##   plain    clear glass as rendered (the original)
##   backlit  warm light panel glowing behind each shelf row → glasses read as silhouettes
##   frosted  chilled, frosted-white glasses that pop on any wall
##   outlined thin dark outline around each clear glass
##   display  ONE larger glass per type on backlit rows with a "×N" count tag
const DISPLAY_MODES := ["plain", "backlit", "frosted", "outlined", "display"]
const DISPLAY_SCALE := 1.4
## User picks 11-09: FROSTED on dark storage walls, OUTLINED on light ones (LIGHT_WALLS).
const LIGHT_WALLS := ["rustic", "modern"]   # light storage backs → outlined glasses
var display_mode := "frosted":
	set(v):
		display_mode = v if DISPLAY_MODES.has(v) else "plain"
		if is_inside_tree():
			refresh()

func _draw() -> void:
	if _bg:
		draw_texture_rect(_bg, _bg_rect, false)
	if display_mode in ["backlit", "display"] and _facing() == "south":
		_draw_backlight()
	# soft shadow under each glass
	for g in _layout:
		var p: Vector2 = g["pos"]
		var s: Vector2 = g["size"]
		draw_rect(Rect2(p.x + s.x * 0.12, p.y + s.y - 0.6, s.x * 0.76, 0.8), Color(0, 0, 0, 0.28))
	const RING := [Vector2(-0.45, 0), Vector2(0.45, 0), Vector2(0, -0.45), Vector2(0, 0.45)]
	for g in _layout:
		var r := Rect2(g["pos"], g["size"])
		var sil: Texture2D = _silhouette(g["key"], g["tex"], r.size)
		match display_mode:
			"frosted":      # chilled frosty-white glass, real highlights on top
				if LIGHT_WALLS.has(_style) or _facing() in ["west", "east"]:   # outlined: light walls + side views
					for o in RING:
						draw_texture_rect(sil, Rect2(r.position + o, r.size), false, Color(0.05, 0.05, 0.06, 0.85))
					draw_texture_rect(sil, r, false, Color(0.80, 0.86, 0.92, 0.55))
					draw_texture_rect(g["tex"], r, false, Color(1.3, 1.3, 1.35, 1.0))
				else:
					draw_texture_rect(sil, r, false, Color(0.90, 0.94, 0.98, 0.80))
					draw_texture_rect(g["tex"], r, false, Color(1.2, 1.2, 1.25, 1.0))
			"outlined":     # crisp dark outline + faint light body
				for o in RING:
					draw_texture_rect(sil, Rect2(r.position + o, r.size), false, Color(0.05, 0.05, 0.06, 0.85))
				draw_texture_rect(sil, r, false, Color(0.80, 0.86, 0.92, 0.55))
				draw_texture_rect(g["tex"], r, false, Color(1.3, 1.3, 1.35, 1.0))
			"backlit", "display":   # dark-edged shapes against the glowing panel
				for o in RING:
					draw_texture_rect(sil, Rect2(r.position + o, r.size), false, Color(0.18, 0.12, 0.08, 0.55))
				draw_texture_rect(sil, r, false, Color(1.0, 0.95, 0.85, 0.30))
				draw_texture_rect(g["tex"], r, false, Color(1.3, 1.25, 1.15, 1.0))
			_:
				draw_texture_rect(g["tex"], r, false, Color(1.15, 1.15, 1.2, 1.0))
	if display_mode == "display":
		_draw_counts()

## A solid version of a (mostly clear) glass sprite: alpha pushed up so the whole glass
## shape is opaque, colour white (tinted by the draw). Built once per glass at ~4x its
## on-screen size, so it is cheap. Used for frost, outlines and backlit edges.
static var _sil_cache: Dictionary = {}
func _silhouette(key: String, tex: Texture2D, sz: Vector2) -> Texture2D:
	var w := maxi(4, ceili(sz.x * 4.0))
	var h := maxi(4, ceili(sz.y * 4.0))
	var ck := "%s_%d_%d" % [key, w, h]
	if _sil_cache.has(ck):
		return _sil_cache[ck]
	var img := tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	for y in h:
		for x in w:
			var a: float = clampf(img.get_pixel(x, y).a * 5.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	var t := ImageTexture.create_from_image(img)
	_sil_cache[ck] = t
	return t

## Warm LED glow behind every row that holds glasses: brightest along the shelf (the
## light strip), fading up the wall, so each glass is a dark-edged shape on light.
func _draw_backlight() -> void:
	var rows: Array = _meta.get("rows", [])
	var tall: Dictionary = {}
	for g in _layout:
		var r: int = g["row"]
		tall[r] = maxf(float(tall.get(r, 0.0)), (g["size"] as Vector2).y)
	for r in tall:
		var y1: float = float(rows[r]["y"]) - PIVOT_Y
		var y0: float = y1 - float(tall[r]) - 2.0
		var x0: float = float(rows[r]["x0"]) - 2.0
		var x1: float = float(rows[r]["x1"]) + 2.0
		var top := Color(1.0, 0.86, 0.62, 0.10)
		var bot := Color(1.0, 0.90, 0.70, 0.78)
		draw_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]),
				PackedColorArray([top, top, bot, bot]))
		draw_rect(Rect2(x0, y1 - 0.6, x1 - x0, 0.6), Color(1.0, 0.97, 0.88, 0.95))   # the LED strip

## Small dark tag with the count under each display glass.
func _draw_counts() -> void:
	var font := ThemeDB.fallback_font
	for g in _layout:
		var p: Vector2 = g["pos"]
		var s: Vector2 = g["size"]
		var txt := "×%d" % int(g["count"])
		var fs := 4
		var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var c := Vector2(p.x + s.x * 0.5, p.y + s.y + 0.4)
		draw_rect(Rect2(c.x - w * 0.5 - 0.5, c.y, w + 1.0, 4.2), Color(0.08, 0.06, 0.05, 0.75))
		draw_string(font, Vector2(c.x - w * 0.5, c.y + 3.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.95, 0.8))

## For tools/tests: how many glasses are on show.
func shown_count() -> int:
	return _layout.size()
