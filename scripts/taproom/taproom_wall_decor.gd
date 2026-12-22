extends Node2D
class_name TaproomWallDecor
## Decor on the taproom's BACK WALL (user 12-03: "if taps are not in front I want
## players to be able to decorate it … using the label art as posters (classic row or
## hodgepodge) … the brewery logo as a sign … chalkboard art of the beers on tap").
##
## Data: GameManager.taproom_wall_decor — an Array of item dicts, in draw order
## (later = in front, so a hodgepodge can overlap):
##   kind    "poster" | "sign" | "chalkboard"
##   beer    poster: recipe name whose livery label is printed on it
##   finish  poster: black | wood | gold | tin     sign: gold | enamel
##   x, h    centre: room x, and screen px above the wall's floor line
##   size    scale (SIZE_RANGE per kind, free in SIZE_STEP steps)
##   medals  poster: show the beer's cup medals (foil seals) + fest wins (rosettes); default on
##   award   {event, medal, beer, year, shelf}: a CUP trophy (on a little oak shelf, or
##           shelf = false to stand it on a frame) or a FEST medal on a nail. Free: you won it.
##   lamp    brass picture light on top (also lights it while the taproom is open)
##
## Art: art work/taproom 3d/build_wall_decor.py → assets/taproom/wall/decor/ (Blender,
## same camera + lights as the wall, shadows baked onto a catcher). The player's own art
## is drawn UNDER the frames: a poster = its label printed flat
## (LiveryLogoLibrary.rasterize_label) on the label colour; a sign = the brewery logo
## (gold leaf on the speakeasy plaque, full colour on enamel); the chalkboard lists the
## beers on tap in chalk.
##
## Lives under TaproomBackWall (room coords); the wall designer (WallDecorEditor) draws
## its working copy with another instance (items_override).

const DECOR_DIR := "res://assets/taproom/wall/decor/"
const S := 54.7
const COS30 := 0.8660254
const POSTER_FINISHES := ["black", "wood", "gold", "tin"]
const SIGN_FINISHES := ["gold", "enamel"]
## Free sizing (user 12-03: "the player can decide the size of poster"): scale range
## per kind, nudged in SIZE_STEP steps in the designer.
const SIZE_RANGE := {"poster": Vector2(0.5, 1.8), "sign": Vector2(0.5, 1.6), "chalkboard": Vector2(0.8, 1.8),
		"plant": Vector2(0.7, 1.5), "greenwall": Vector2(0.6, 2.0), "mosaic": Vector2(0.4, 2.4), "award": Vector2(0.5, 3.0)}
const TROPHY_H := 0.62            # real height (m) of a trophy / a medal with its ribbon
const MEDAL_H := 0.5
const SHELF_H := 0.07
## ── Plants (12-03, user: "collect plants and use them as decorations in the taproom")
##   plant      {plant: ForestPlants id, holder: basket|planter|pot, finish (pot), day (hung)}
##              a basket hangs off a wall bracket, a planter box is screwed to the wall,
##              a pot stands on the floor against the wall (h is always 0). One dug plant
##              each; it fills out over its first PLANT_GROW_DAYS.
##   greenwall  {moss: a moss id, accents: [plant ids]} — a living wall: an oak frame
##              planted with GREENWALL_MOSS mosses, plus up to GREENWALL_MAX_ACCENTS
##              plants tucked into it (ferns, trailers, …).
## Plants go back into the collection (ForestPlants) when a piece is taken down.
const HOLDERS := ["basket", "planter", "pot"]
const POT_FINISHES := ["terracotta", "white"]
const HOLDER_COST := {"basket": 25.0, "planter": 40.0, "pot_terracotta": 20.0, "pot_white": 45.0}
const HOLDER_PLANT := {"basket": 0.8, "planter": 0.5, "pot": 1.0}   # plant scale in each holder
const HOLDER_NAME := {"basket": "Hanging basket", "planter": "Wall planter", "pot": "Floor pot"}
const PLANT_GROW_DAYS := 30
const GREENWALL_COST := 90.0
const GREENWALL_MOSS := 2
const GREENWALL_MAX_ACCENTS := 8
const GREENWALL_SLOTS := [Vector2(0.2, 0.3), Vector2(0.52, 0.24), Vector2(0.82, 0.32), Vector2(0.34, 0.58),
		Vector2(0.68, 0.56), Vector2(0.14, 0.82), Vector2(0.5, 0.86), Vector2(0.86, 0.8)]
## ── Wood mosaics (12-03, user: "wood mosaic on the taproom wall … would need to cut down
## trees for the wood"): {pattern, wood, shape}. Paid in forest wood (CraftingInventory)
## by area — WOOD_PER_M2 — plus MOSAIC_COST for glue + backing board. The art is a
## seamless Blender tile clipped to the shape, so slices stay real-size at any size.
const MOSAIC_PATTERNS := ["rounds", "endgrain", "chevron"]
const MOSAIC_WOODS := ["oak", "cherry", "cork", "mixed"]
const MOSAIC_SHAPES := {"wide": Vector2(1.6, 0.9), "tall": Vector2(0.8, 1.4), "square": Vector2(1.0, 1.0), "round": Vector2(1.1, 1.1)}
const MOSAIC_SHAPE_ORDER := ["wide", "tall", "square", "round"]
const WOOD_ITEM := {"oak": "oak_wood", "cherry": "cherry_wood", "cork": "cork_wood"}
const WOOD_PER_M2 := 8.0
const MOSAIC_COST := 15.0
const SIZE_STEP := 0.05
## Medals (user 12-03: "if a beer won a fest or medal have that added to the poster"):
## CUP medals = foil award seals on the poster paper, FEST wins = a prize rosette
## pinned to the frame. From BeerStats.awards(beer); posters update when a beer wins.
const SEAL_R_M := 0.085           # foil seal radius (m), = build_wall_decor.py
const MAX_SEALS := 3
const MAX_ROSETTES := 2
const MEDAL_RANK := {"Gold": 0, "Silver": 1, "Bronze": 2}
## Real size (m) of each piece's face — matches build_wall_decor.py
const BODY_M := {"poster": Vector2(0.58, 0.92), "sign": Vector2(0.81, 0.81), "chalkboard": Vector2(1.6, 1.05)}
const COST := {"poster": 35.0, "sign": 150.0, "chalkboard": 80.0}
const LAMP_COST := 25.0
const PAPER_PAD := 0.07          # label art inset on the poster paper (fraction)
const CHALK_COLS := [Color(0.97, 0.96, 0.92), Color(0.98, 0.88, 0.48), Color(0.97, 0.70, 0.72), Color(0.70, 0.88, 0.97)]

var items_override = null        # Array → draw this instead of GameManager's (the designer)
var selected := -1               # designer highlight
var bad := -1                    # designer: item drawn red (can't go there)
var _sig := ""

static var _meta: Dictionary = {}
static var _tex: Dictionary = {}       # sprite name → Texture2D
static var _art: Dictionary = {}       # bake key → Texture2D (null = failed / headless)
static var _paper: Dictionary = {}     # bake key → label colour
static var _pending: Dictionary = {}   # bake key → [WeakRef to waiting decor nodes]
static var _chalk_font: Font = null

# ── data helpers ─────────────────────────────────────────────────────────────
static func _gm() -> Node:
	var ml := Engine.get_main_loop()
	return (ml as SceneTree).root.get_node_or_null("GameManager") if ml is SceneTree else null

static func items() -> Array:
	var gm := _gm()
	return gm.get("taproom_wall_decor") if gm else []

static func meta() -> Dictionary:
	if _meta.is_empty():
		var p := DECOR_DIR + "decor_meta.json"
		if FileAccess.file_exists(p):
			var m = JSON.parse_string(FileAccess.get_file_as_string(p))
			if m is Dictionary:
				_meta = (m as Dictionary).get("items", {})
	return _meta

static func sprite(nm: String) -> Texture2D:
	if not _tex.has(nm):
		var p := DECOR_DIR + nm + ".png"
		_tex[nm] = load(p) if ResourceLoader.exists(p) else null
	return _tex[nm]

static func sprite_name(it: Dictionary) -> String:
	match str(it.get("kind", "")):
		"poster":
			var f := str(it.get("finish", "black"))
			return "tin_rim" if f == "tin" else "frame_" + f
		"sign":
			return "sign_" + str(it.get("finish", "gold"))
		"plant":
			var hd := str(it.get("holder", "basket"))
			return "holder_pot_" + str(it.get("finish", "terracotta")) if hd == "pot" else "holder_" + hd
		"greenwall":
			return "greenwall_" + str(it.get("moss", "cushion_moss"))
		"mosaic":
			return "mosaic_%s_%s" % [str(it.get("pattern", "rounds")), str(it.get("wood", "oak"))]
	return "chalkboard"

static func new_item(kind: String) -> Dictionary:
	var it := {"kind": kind, "x": 1700.0, "h": 70.0, "size": 1.0, "lamp": false}
	match kind:
		"poster":
			it["finish"] = "black"
			it["beer"] = ""
		"sign":
			it["finish"] = "gold"
		"chalkboard":
			it["size"] = 1.3
		"plant":
			it["plant"] = "sword_fern"
			it["holder"] = "basket"
			it["finish"] = "terracotta"
			it["day"] = _today()
		"greenwall":
			it["moss"] = "cushion_moss"
			it["accents"] = []
		"mosaic":
			it["pattern"] = "rounds"
			it["wood"] = "oak"
			it["shape"] = "wide"
			it["wood_used"] = 0
		"award":
			it["shelf"] = true
	return it

## The wall piece for a prize (a row from AwardArt.won()).
static func award_item(a: Dictionary) -> Dictionary:
	var it := new_item("award")
	for k in ["event", "medal", "beer", "year"]:
		it[k] = a[k]
	return it

static func award_tex(it: Dictionary) -> Texture2D:
	var id := AwardArt.art_id(str(it.get("event", "")), str(it.get("medal", "")))
	if not _tex.has("award:" + id):
		_tex["award:" + id] = AwardArt.texture(id)
	return _tex["award:" + id]

static func has_shelf(it: Dictionary) -> bool:
	return str(it.get("kind", "")) == "award" and bool(it.get("shelf", true)) and AwardArt.is_cup(str(it.get("event", "")))

## Prizes won that aren't on the wall yet (each one is a single real object).
static func awards_to_hang(only_beer := "") -> Array:
	var up := {}
	for it in items():
		if it is Dictionary and str(it.get("kind", "")) == "award":
			up[AwardArt.key(it)] = true
	return AwardArt.won(only_beer).filter(func(a): return not up.has(AwardArt.key(a)))

## Does an award sit on this poster (its middle is on it)?
static func is_on(aw: Dictionary, piece: Dictionary) -> bool:
	return str(aw.get("kind", "")) == "award" and body_rect(piece).has_point(body_rect(aw).get_center())

static func item_cost(it: Dictionary) -> float:
	var lamp := LAMP_COST if bool(it.get("lamp", false)) else 0.0
	match str(it.get("kind", "")):
		"plant":
			var hd := str(it.get("holder", "basket"))
			return float(HOLDER_COST.get("pot_" + str(it.get("finish", "terracotta")) if hd == "pot" else hd, 25.0)) + lamp
		"greenwall":
			return GREENWALL_COST + lamp
		"mosaic":
			return MOSAIC_COST + lamp
	return float(COST.get(str(it.get("kind", "")), 0.0)) + lamp

static func centre(it: Dictionary) -> Vector2:
	return Vector2(float(it.get("x", 1700.0)), TaproomBackWall.FLOOR_LINE - float(it.get("h", 70.0)))

## Floor pieces stand on the floor against the wall (their h stays 0).
static func is_floor(it: Dictionary) -> bool:
	return str(it.get("kind", "")) == "plant" and str(it.get("holder", "")) == "pot"

## The piece's face on the wall (room coords) — for overlap tests + the designer.
static func body_rect(it: Dictionary) -> Rect2:
	match str(it.get("kind", "")):
		"plant":
			return _plant_body(it)
		"greenwall":
			var gm: Dictionary = meta().get(sprite_name(it), {})
			if not gm.is_empty():
				return _sprite_body(gm, centre(it), float(it.get("size", 1.0)) / float(gm.get("scale", 3)))
			var gh := Vector2(1.2 * S, 0.9 * S * COS30) * float(it.get("size", 1.0)) * 0.5
			return Rect2(centre(it) - gh, gh * 2.0)
		"mosaic":
			var dm: Vector2 = MOSAIC_SHAPES.get(str(it.get("shape", "wide")), Vector2(1.6, 0.9))
			var mh := Vector2(dm.x * S, dm.y * S * COS30) * float(it.get("size", 1.0)) * 0.5
			return Rect2(centre(it) - mh, mh * 2.0)
		"award":
			var at := award_tex(it)
			var ah := (TROPHY_H if AwardArt.is_cup(str(it.get("event", ""))) else MEDAL_H) * S * COS30 * float(it.get("size", 1.0))
			var aw := ah * (float(at.get_width()) / at.get_height() if at else 0.7) / COS30
			var full := ah + (SHELF_H * S * COS30 * float(it.get("size", 1.0)) if has_shelf(it) else 0.0)
			return Rect2(centre(it) - Vector2(aw, full) * 0.5, Vector2(aw, full))
	var m: Vector2 = BODY_M.get(str(it.get("kind", "poster")), Vector2(0.6, 0.9))
	var sz := float(it.get("size", 1.0))
	var half := Vector2(m.x * S, m.y * S * COS30) * sz * 0.5
	return Rect2(centre(it) - half, half * 2.0)

## A sprite's "body" (meta, image px) on the wall, the sprite's anchor at `at`, scale k.
static func _sprite_body(m: Dictionary, at: Vector2, k: float) -> Rect2:
	var an: Array = m.get("anchor", [0, 0])
	var b: Array = m.get("body", [0, 0, m.get("w", 1), m.get("h", 1)])
	var origin := at - Vector2(float(an[0]), float(an[1])) * k
	return Rect2(origin + Vector2(float(b[0]), float(b[1])) * k, Vector2(float(b[2]), float(b[3])) * k)

static func _today() -> int:
	var ml := Engine.get_main_loop()
	var tm: Node = (ml as SceneTree).root.get_node_or_null("TimeManager") if ml is SceneTree else null
	return int(tm.call("total_day_count")) if tm and tm.has_method("total_day_count") else 0

## A plant fills out over its first weeks on the wall (0.8 → 1.0).
static func plant_growth(it: Dictionary) -> float:
	var days := _today() - int(it.get("day", _today()))
	return lerpf(0.8, 1.0, clampf(float(days) / PLANT_GROW_DAYS, 0.0, 1.0))

## Holder + plant(s): where each plant clump sits [[pos, scale, flip]] (room coords).
static func plant_spots(it: Dictionary) -> Array:
	var hm: Dictionary = meta().get(sprite_name(it), {})
	var pm: Dictionary = meta().get("plant_" + str(it.get("plant", "")), {})
	if hm.is_empty():
		return []
	var sz := float(it.get("size", 1.0))
	var k := sz / float(hm.get("scale", 3))
	var an: Array = hm.get("anchor", [0, 0])
	var origin := centre(it) - Vector2(float(an[0]), float(an[1])) * k
	var pk := sz * float(HOLDER_PLANT.get(str(it.get("holder", "basket")), 0.8)) * plant_growth(it) / float(pm.get("scale", 3))
	var out: Array = []
	var soils: Array = hm.get("soil", [an])
	for i in soils.size():
		var sp: Array = soils[i]
		out.append([origin + Vector2(float(sp[0]), float(sp[1])) * k, pk * (1.08 if i == 1 else 1.0), i == 1])
	return out

static func _plant_body(it: Dictionary) -> Rect2:
	var hm: Dictionary = meta().get(sprite_name(it), {})
	if hm.is_empty():
		var hh := Vector2(0.6 * S, 0.6 * S * COS30) * float(it.get("size", 1.0)) * 0.5
		return Rect2(centre(it) - hh, hh * 2.0)
	var r := _sprite_body(hm, centre(it), float(it.get("size", 1.0)) / float(hm.get("scale", 3)))
	var pm: Dictionary = meta().get("plant_" + str(it.get("plant", "")), {})
	if not pm.is_empty():
		for s in plant_spots(it):
			var pr := _sprite_body(pm, s[0], float(s[1]))
			if bool(s[2]):          # mirrored clump
				pr.position.x = (s[0] as Vector2).x * 2.0 - pr.end.x
			r = r.merge(pr)
	return r

## Wood a mosaic of this size takes: {CraftingInventory item: count}.
static func mosaic_wood(it: Dictionary) -> Dictionary:
	var dm: Vector2 = MOSAIC_SHAPES.get(str(it.get("shape", "wide")), Vector2(1.6, 0.9))
	var sz := float(it.get("size", 1.0))
	var area := dm.x * dm.y * sz * sz * (PI / 4.0 if str(it.get("shape", "")) == "round" else 1.0)
	var n := int(ceil(area * WOOD_PER_M2))
	var w := str(it.get("wood", "oak"))
	if w != "mixed":
		return {WOOD_ITEM.get(w, "oak_wood"): n}
	var third := int(ceil(n / 3.0))
	return {"oak_wood": maxi(n - third * 2, 1), "cherry_wood": third, "cork_wood": third}

static func mosaic_wood_total(it: Dictionary) -> int:
	var t := 0
	var d := mosaic_wood(it)
	for k in d:
		t += int(d[k])
	return t

## The mosaic's outline on the wall (room coords).
static func mosaic_poly(it: Dictionary) -> PackedVector2Array:
	var r := body_rect(it)
	var out := PackedVector2Array()
	if str(it.get("shape", "")) == "round":
		var c := r.get_center()
		for i in 48:
			var a := TAU * i / 48.0
			out.append(c + Vector2(cos(a) * r.size.x * 0.5, sin(a) * r.size.y * 0.5))
	else:
		out.append_array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	return out

## The plants a piece holds ({id: count}) — they go back to ForestPlants when it comes down.
static func plants_in(it: Dictionary) -> Dictionary:
	var out := {}
	match str(it.get("kind", "")):
		"plant":
			out[str(it.get("plant", ""))] = 1
		"greenwall":
			out[str(it.get("moss", "cushion_moss"))] = GREENWALL_MOSS
			for a in it.get("accents", []):
				out[str(a)] = int(out.get(str(a), 0)) + 1
	return out

## Posters can show any recipe that has a label designed in the livery editor.
static func label_recipes() -> Array:
	var out: Array = []
	var ml := Engine.get_main_loop()
	var rl: Node = (ml as SceneTree).root.get_node_or_null("RecipeLibrary") if ml is SceneTree else null
	if rl == null:
		return out
	for r in rl.call("get_all_recipes"):
		if r is Dictionary and r.get("livery") is Dictionary and not (r["livery"] as Dictionary).is_empty():
			out.append(str(r.get("name", "")))
	return out

static func recipe_livery(beer: String) -> Dictionary:
	var ml := Engine.get_main_loop()
	var rl: Node = (ml as SceneTree).root.get_node_or_null("RecipeLibrary") if ml is SceneTree else null
	if rl == null or beer == "":
		return {}
	for r in rl.call("get_all_recipes"):
		if r is Dictionary and str(r.get("name", "")) == beer:
			var liv = r.get("livery", {})
			return (liv as Dictionary) if liv is Dictionary else {}
	return {}

## Light pools for TaproomLights while open: every piece is lit, a lamp lights it more.
static func light_spots(room: Node2D) -> Array:
	var out: Array = []
	for it in items():
		if not (it is Dictionary):
			continue
		var r := body_rect(it)
		var rad := maxf(r.size.x, r.size.y) * (0.95 if bool(it.get("lamp", false)) else 0.7) + 18.0
		out.append([room.to_global(r.get_center()), rad])
	return out

# ── node ─────────────────────────────────────────────────────────────────────
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED    # wood mosaics are tiled
	var gm := _gm()
	if gm and gm.has_signal("wall_decor_changed"):
		gm.wall_decor_changed.connect(queue_redraw)
	var t := Timer.new()          # chalkboards follow the taps
	t.wait_time = 1.5
	t.autostart = true
	t.timeout.connect(_check_taps)
	add_child(t)

func _list() -> Array:
	return items_override if items_override is Array else items()

## Chalkboards follow the taps; posters follow their beer's medals + fest wins.
func _check_taps() -> void:
	var parts: Array = []
	var board := false
	for it in _list():
		if not (it is Dictionary):
			continue
		match str(it.get("kind", "")):
			"chalkboard":
				board = true
			"poster":
				var aw := poster_awards(str(it.get("beer", "")))
				parts.append([aw["seals"], aw["wins"]])
	if board:
		parts.append(on_tap())
	var s := JSON.stringify(parts)
	if s != _sig:
		_sig = s
		queue_redraw()

## Beers on tap right now, in tap order: [{name, style, abv}] (one line per beer).
func on_tap() -> Array:
	var taps: Array = get_tree().get_nodes_in_group("tap_handles")
	taps.sort_custom(func(a, b): return _tap_num(a) < _tap_num(b))
	var seen := {}
	var out: Array = []
	for t in taps:
		var slot = t.get("tap_slot")
		if slot == null or not is_instance_valid(slot):
			continue
		var keg = slot.get("connected_keg")
		if keg == null or not is_instance_valid(keg):
			continue
		# KegItem has beer_name; a brewery BeerKeg keeps it in batch_data — TapSlot knows both
		var nm := str(slot.call("get_beer_name")) if slot.has_method("get_beer_name") else str(keg.get("beer_name") if keg.get("beer_name") != null else "")
		if nm == "" or nm == "Unknown" or seen.has(nm):
			continue
		seen[nm] = true
		var abv := 0.0
		if t.has_method("_bb_abv"):
			abv = float(t.call("_bb_abv"))
		out.append({"name": nm, "style": str(keg.get("beer_style") if keg.get("beer_style") != null else ""), "abv": abv})
	return out

static func _tap_num(t: Node) -> int:
	var digits := ""
	for ch in str(t.name):
		if ch >= "0" and ch <= "9":
			digits += ch
	return int(digits) if digits != "" else 0

func _draw() -> void:
	var list := _list()
	for i in list.size():
		var it = list[i]
		if it is Dictionary:
			_draw_item(it, i)

func _draw_item(it: Dictionary, idx: int) -> void:
	var kind0 := str(it.get("kind", ""))
	if kind0 in ["plant", "greenwall", "mosaic", "award"]:
		match kind0:
			"plant": _draw_plant(it)
			"greenwall": _draw_greenwall(it)
			"mosaic": _draw_mosaic(it)
			"award": _draw_award(it)
		_draw_lamp(it, float(it.get("size", 1.0)) / 3.0)
		_draw_select(it, idx)
		return
	var nm := sprite_name(it)
	var m: Dictionary = meta().get(nm, {})
	var tex := sprite(nm)
	if m.is_empty() or tex == null:
		return
	var sz := float(it.get("size", 1.0))
	var k := sz / float(m.get("scale", 3))
	var an: Array = m.get("anchor", [0, 0])
	var origin := centre(it) - Vector2(float(an[0]), float(an[1])) * k
	var full := Rect2(origin, Vector2(float(m["w"]), float(m["h"])) * k)
	var kind := str(it.get("kind", ""))
	var tint := Color.WHITE
	var aw := {"seals": [], "wins": 0}
	if kind == "poster":
		var inner := _inner(m, origin, k)
		var key := _bake_label(str(it.get("beer", "")))
		var paper: Color = _paper.get(key, Color(0.86, 0.82, 0.72))
		draw_rect(inner, paper)
		var art: Texture2D = _art.get(key)
		if art:
			_draw_fit(art, inner.grow(-inner.size.x * PAPER_PAD))
		if bool(it.get("medals", true)):
			aw = poster_awards(str(it.get("beer", "")))
			_draw_seals(aw["seals"], inner, sz)
		if str(it.get("finish", "")) == "tin":
			tint = paper.lightened(0.08)
	elif kind == "sign":
		draw_texture_rect(tex, full, false)
		var ic: Array = m.get("inner_circle", [0, 0, 1])
		var c := origin + Vector2(float(ic[0]), float(ic[1])) * k
		var r := float(ic[2]) * k
		var logo: Texture2D = _art.get(_bake_logo(str(it.get("finish", "gold")) == "gold"))
		if logo:
			_draw_fit(logo, Rect2(c - Vector2(r, r * COS30) * 0.74, Vector2(r, r * COS30) * 1.48))
		_draw_lamp(it, k)
		_draw_select(it, idx)
		return
	draw_texture_rect(tex, full, false, tint)
	if kind == "chalkboard":
		_draw_chalk(_inner(m, origin, k))
	if int(aw["wins"]) > 0:
		_draw_rosettes(int(aw["wins"]), body_rect(it), sz)
	_draw_lamp(it, k)
	_draw_select(it, idx)

## A beer's awards for its poster: {"seals": ["Gold", …] best first (≤ MAX_SEALS),
## "wins": fest wins}, plus "lines" (text, newest first) for the designer.
static func poster_awards(beer: String) -> Dictionary:
	var out := {"seals": [], "wins": 0, "lines": []}
	var ml := Engine.get_main_loop()
	var bs: Node = (ml as SceneTree).root.get_node_or_null("BeerStats") if ml is SceneTree else null
	if bs == null or beer == "" or not bs.has_method("awards"):
		return out
	var seals: Array = []
	var all: Array = bs.call("awards", beer)
	for a in all:
		if not (a is Dictionary):
			continue
		var medal := str(a.get("medal", ""))
		if MEDAL_RANK.has(medal):
			seals.append(medal)
		elif medal == "Won":
			out["wins"] = int(out["wins"]) + 1
		if medal != "":
			(out["lines"] as Array).push_front("%s — %s, Yr %d" % ["Fest win" if medal == "Won" else medal + " medal",
					str(a.get("event", "")), int(a.get("year", 1))])
	seals.sort_custom(func(x, y): return int(MEDAL_RANK[x]) < int(MEDAL_RANK[y]))
	out["seals"] = seals.slice(0, MAX_SEALS)
	return out

## Foil seals stuck on the paper, bottom-right, overlapping leftwards (best in front).
func _draw_seals(seals: Array, paper: Rect2, sz: float) -> void:
	var r := SEAL_R_M * S * sz
	for i in range(seals.size() - 1, -1, -1):
		var nm := "seal_" + str(seals[i]).to_lower()
		var m: Dictionary = meta().get(nm, {})
		var tex := sprite(nm)
		if m.is_empty() or tex == null:
			continue
		var c := Vector2(paper.end.x - r * 1.05 - i * r * 1.35, paper.end.y - r * COS30 * 1.05)
		_draw_sprite_at(tex, m, c, sz)

## Prize rosettes pinned over the frame's top-right corner.
func _draw_rosettes(wins: int, body: Rect2, sz: float) -> void:
	var m: Dictionary = meta().get("rosette", {})
	var tex := sprite("rosette")
	if m.is_empty() or tex == null:
		return
	for i in range(mini(wins, MAX_ROSETTES) - 1, -1, -1):
		var c := Vector2(body.end.x - 0.07 * S * sz - i * 0.15 * S * sz, body.position.y + 0.09 * S * COS30 * sz)
		_draw_sprite_at(tex, m, c, sz)

func _draw_sprite_at(tex: Texture2D, m: Dictionary, at: Vector2, sz: float) -> void:
	var k := sz / float(m.get("scale", 3))
	var an: Array = m.get("anchor", [0, 0])
	draw_texture_rect(tex, Rect2(at - Vector2(float(an[0]), float(an[1])) * k, Vector2(float(m["w"]), float(m["h"])) * k), false)

# ── plants + mosaics ─────────────────────────────────────────────────────────
## Draw meta sprite `nm` with its anchor at `at`, scale k (mirrored if flip).
func _draw_meta(nm: String, at: Vector2, k: float, flip := false) -> bool:
	var m: Dictionary = meta().get(nm, {})
	var tex := sprite(nm)
	if m.is_empty() or tex == null:
		return false
	var an: Array = m.get("anchor", [0, 0])
	var sz := Vector2(float(m["w"]), float(m["h"])) * k
	if flip:
		draw_set_transform(at, 0.0, Vector2(-1, 1))
		draw_texture_rect(tex, Rect2(-Vector2(float(an[0]), float(an[1])) * k, sz), false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_texture_rect(tex, Rect2(at - Vector2(float(an[0]), float(an[1])) * k, sz), false)
	return true

func _draw_plant(it: Dictionary) -> void:
	var hn := sprite_name(it)
	var hm: Dictionary = meta().get(hn, {})
	var sz := float(it.get("size", 1.0))
	if not _draw_meta(hn, centre(it), sz / float(hm.get("scale", 3))):
		draw_rect(body_rect(it), Color(0.3, 0.5, 0.25, 0.6))
		return
	var pn := "plant_" + str(it.get("plant", ""))
	for s in plant_spots(it):
		_draw_meta(pn, s[0], float(s[1]), bool(s[2]))

func _draw_greenwall(it: Dictionary) -> void:
	var nm := sprite_name(it)
	var m: Dictionary = meta().get(nm, {})
	var sz := float(it.get("size", 1.0))
	if not _draw_meta(nm, centre(it), sz / float(m.get("scale", 3))):
		draw_rect(body_rect(it), Color(0.25, 0.45, 0.15))
	var inner := body_rect(it).grow(-0.08 * S * sz)
	var acc: Array = it.get("accents", [])
	var order: Array = []
	for i in mini(acc.size(), GREENWALL_SLOTS.size()):
		order.append(i)
	order.sort_custom(func(a, b): return (GREENWALL_SLOTS[a] as Vector2).y < (GREENWALL_SLOTS[b] as Vector2).y)
	for i in order:
		var pn := "plant_" + str(acc[i])
		var pm: Dictionary = meta().get(pn, {})
		var f: Vector2 = GREENWALL_SLOTS[i]
		var at := inner.position + inner.size * f
		_draw_meta(pn, at, sz * 0.56 / float(pm.get("scale", 3)), i % 2 == 1)

func _draw_award(it: Dictionary) -> void:
	var tex := award_tex(it)
	var r := body_rect(it)
	if tex == null:
		return
	var sz := float(it.get("size", 1.0))
	if has_shelf(it):
		var sh := SHELF_H * S * COS30 * sz
		r.size.y -= sh
		var plank := Rect2(r.position.x - 1.2 * sz, r.end.y - 1.6 * sz, r.size.x + 2.4 * sz, sh * 0.75)
		draw_rect(Rect2(plank.position + Vector2(0.8, 1.6) * sz, plank.size), Color(0, 0, 0, 0.32))
		for fx in [0.2, 0.8]:                                      # iron brackets
			var bx: float = plank.position.x + plank.size.x * fx
			draw_rect(Rect2(bx - 0.5 * sz, plank.end.y, 1.0 * sz, 2.2 * sz), Color(0.14, 0.12, 0.11))
		draw_rect(plank, Color(0.45, 0.29, 0.16))
		draw_rect(Rect2(plank.position, Vector2(plank.size.x, plank.size.y * 0.55)), Color(0.66, 0.46, 0.27))   # its lit top
	draw_texture_rect(tex, Rect2(r.position + Vector2(1.1, 1.3 if not has_shelf(it) else 0.0) * sz, r.size), false, Color(0, 0, 0, 0.35))
	draw_texture_rect(tex, r, false)

func _draw_mosaic(it: Dictionary) -> void:
	var sz := float(it.get("size", 1.0))
	var poly := mosaic_poly(it)
	var sh := PackedVector2Array()
	for p in poly:
		sh.append(p + Vector2(1.6, 2.2) * sz)
	draw_colored_polygon(sh, Color(0, 0, 0, 0.32))      # it stands proud of the wall
	var nm := sprite_name(it)
	var m: Dictionary = meta().get(nm, {})
	var tex := sprite(nm)
	if tex != null and not m.is_empty():
		var tile := Vector2(float(m["w"]), float(m["h"])) / float(m.get("scale", 3))
		var uvs := PackedVector2Array()
		for p in poly:
			uvs.append(p / tile)
		draw_polygon(poly, PackedColorArray([Color.WHITE]), uvs, tex)
	else:
		draw_colored_polygon(poly, Color(0.55, 0.4, 0.25))
	var edge := poly.duplicate()
	edge.append(poly[0])
	draw_polyline(edge, Color(0.09, 0.06, 0.04, 0.9), 1.0, true)

static func size_range(it: Dictionary) -> Vector2:
	return SIZE_RANGE.get(str(it.get("kind", "poster")), Vector2(0.5, 1.8))

## "58 × 92 cm" — the piece's real size.
static func size_text(it: Dictionary) -> String:
	match str(it.get("kind", "")):
		"mosaic":
			var d: Vector2 = MOSAIC_SHAPES.get(str(it.get("shape", "wide")), Vector2(1.6, 0.9)) * float(it.get("size", 1.0)) * 100.0
			if str(it.get("shape", "")) == "round":
				return "%d cm across" % int(round(d.x))
			return "%d × %d cm" % [int(round(d.x)), int(round(d.y))]
		"greenwall":
			return "%d × %d cm" % [int(round(120.0 * float(it.get("size", 1.0)))), int(round(90.0 * float(it.get("size", 1.0))))]
		"plant":
			var r := body_rect(it)
			return "%d cm across" % int(round(r.size.x / S * 100.0))
		"award":
			return "%d cm tall" % int(round(body_rect(it).size.y / (S * COS30) * 100.0))
	var m: Vector2 = BODY_M.get(str(it.get("kind", "poster")), Vector2(0.6, 0.9)) * float(it.get("size", 1.0)) * 100.0
	if str(it.get("kind", "")) == "sign":
		return "%d cm across" % int(round(m.x))
	return "%d × %d cm" % [int(round(m.x)), int(round(m.y))]

func _inner(m: Dictionary, origin: Vector2, k: float) -> Rect2:
	var r: Array = m.get("inner", [0, 0, 1, 1])
	return Rect2(origin + Vector2(float(r[0]), float(r[1])) * k, Vector2(float(r[2]), float(r[3])) * k)

## Texture fitted (aspect kept, squashed by cos30 like everything on the wall) + centred.
func _draw_fit(t: Texture2D, box: Rect2) -> void:
	var ts := t.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var w := ts.x
	var h := ts.y * COS30
	var f := minf(box.size.x / w, box.size.y / h)
	var sz := Vector2(w, h) * f
	draw_texture_rect(t, Rect2(box.get_center() - sz * 0.5, sz), false)

func _draw_lamp(it: Dictionary, k: float) -> void:
	if not bool(it.get("lamp", false)):
		return
	var m: Dictionary = meta().get("lamp", {})
	var tex := sprite("lamp")
	if m.is_empty() or tex == null:
		return
	var kk := clampf(k, 0.28, 0.45)
	var an: Array = m.get("anchor", [0, 0])
	var mount := Vector2(centre(it).x, body_rect(it).position.y - 2.0)
	draw_texture_rect(tex, Rect2(mount - Vector2(float(an[0]), float(an[1])) * kk, Vector2(float(m["w"]), float(m["h"])) * kk), false)

func _draw_select(it: Dictionary, idx: int) -> void:
	if idx != selected and idx != bad:
		return
	var r := body_rect(it).grow(3.0)
	var c := Color(1.0, 0.35, 0.3, 0.95) if idx == bad else Color(1.0, 0.86, 0.35, 0.95)
	draw_rect(r, c, false, 1.5)

# ── chalkboard ───────────────────────────────────────────────────────────────
static func chalk_font() -> Font:
	if _chalk_font == null:
		var f = load("res://assets/fonts/Caveat.ttf")
		if f is FontFile:
			var ff := (f as FontFile).duplicate() as FontFile
			ff.multichannel_signed_distance_field = true    # stays crisp at any zoom
			ff.msdf_pixel_range = 14
			_chalk_font = ff
		else:
			_chalk_font = ThemeDB.fallback_font
	return _chalk_font

func _draw_chalk(box: Rect2) -> void:
	var font := chalk_font()
	var beers := on_tap()
	box = box.grow_individual(-box.size.x * 0.05, -box.size.y * 0.06, -box.size.x * 0.05, -box.size.y * 0.06)
	var head_px := maxf(box.size.y * 0.24, 6.0)
	var head := "ON TAP" if not beers.is_empty() else "FRESH BEER SOON"
	_chalk_line(font, head, Vector2(box.get_center().x, box.position.y + head_px * 0.78), head_px, box.size.x, CHALK_COLS[1], true)
	var y0 := box.position.y + head_px * 1.05
	# underline flourish
	draw_line(Vector2(box.get_center().x - box.size.x * 0.22, y0), Vector2(box.get_center().x + box.size.x * 0.22, y0),
			Color(CHALK_COLS[0], 0.55), maxf(head_px * 0.05, 0.6))
	if beers.is_empty():
		return
	var cols := 2 if beers.size() > 4 else 1
	var rows := int(ceil(beers.size() / float(cols)))
	var avail := box.end.y - y0 - box.size.y * 0.02
	var line_h := minf(avail / maxf(rows, 1.0), box.size.y * 0.2)
	var px := line_h * 0.92
	var col_w := box.size.x / cols
	for i in beers.size():
		var b: Dictionary = beers[i]
		var c := floori(float(i) / rows)
		var r := i % rows
		var x := box.position.x + col_w * c
		var y := y0 + line_h * (r + 0.82)
		var abv := float(b.get("abv", 0.0))
		var tail := ("  %.1f%%" % abv) if abv > 0.0 else ""
		var col: Color = CHALK_COLS[i % CHALK_COLS.size()]
		_chalk_line(font, str(b.get("name", "")) + tail, Vector2(x + col_w * 0.5, y), px, col_w * 0.96, col, false)

## One centred chalk line, shrunk to fit `max_w`; a faint offset copy reads as chalk dust.
func _chalk_line(font: Font, txt: String, at: Vector2, px: float, max_w: float, col: Color, bold: bool) -> void:
	var fs := maxi(int(round(px)), 4)
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w > max_w and w > 0.0:
		fs = maxi(int(floor(fs * max_w / w)), 4)
		w = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := Vector2(at.x - w * 0.5, at.y)
	draw_string(font, p + Vector2(0.35, 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 0.25))
	draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 0.92))
	if bold:
		draw_string(font, p + Vector2(0.3, 0.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 0.6))

# ── baking the player's art (async, shared by every decor node) ──────────────
func _bake_label(beer: String) -> String:
	var d := recipe_livery(beer)
	if d.is_empty():
		return ""
	var key := "L%d" % JSON.stringify(d).hash()
	if not _paper.has(key):
		_paper[key] = LiveryDesign.from_dict(d).base_color
	if not _art.has(key):
		_start_bake(key, "label", d)
	return key

func _bake_logo(gold: bool) -> String:
	var gm := _gm()
	var d: Dictionary = gm.get("brewery_logo") if gm else {}
	if d.is_empty() or (d.get("elements", []) as Array).is_empty():
		return ""
	var key := "%s%d" % ["G" if gold else "C", JSON.stringify(d).hash()]
	if not _art.has(key):
		_start_bake(key, "gold" if gold else "logo", d)
	return key

func _start_bake(key: String, how: String, d: Dictionary) -> void:
	if _pending.has(key):
		(_pending[key] as Array).append(weakref(self))
		return
	if DisplayServer.get_name() == "headless":
		_art[key] = null        # nothing renders headless
		return
	_pending[key] = [weakref(self)]
	var tex: Texture2D = null
	if how == "label":
		tex = await LiveryLogoLibrary.rasterize_label(d)
	else:
		var raw: ImageTexture = await LiveryLogoLibrary.rasterize(d)
		if raw != null:
			var img := raw.get_image()
			if img != null and not img.is_empty():
				img.convert(Image.FORMAT_RGBA8)
				if how == "gold":
					_gold_leaf(img)
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
	_art[key] = tex
	for w in _pending.get(key, []):
		var n = (w as WeakRef).get_ref()
		if n and is_instance_valid(n):
			(n as CanvasItem).queue_redraw()
	_pending.erase(key)

## The logo as gold leaf: brightness → a gold ramp, alpha kept.
static func _gold_leaf(img: Image) -> void:
	var base := Color(0.78, 0.58, 0.24)

	var lite := Color(1.0, 0.91, 0.62)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var l := c.get_luminance()
			var g := base.lerp(lite, clampf(l, 0.0, 1.0))
			img.set_pixel(x, y, Color(g, c.a))
