# taproom_props.gd — the baked things in a secret taproom (solar fridge, trash can,
# empties): assets/forest/taproom/, rendered by tools/blender/forest_taproom/build.py.
class_name TaproomProps
extends RefCounted

const ART_DIR := "res://assets/forest/taproom/"
static var _meta: Dictionary = {}
static var _tex: Dictionary = {}

static func _load() -> void:
	if not _meta.is_empty():
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(ART_DIR + "taproom_meta.json"))
	if not (d is Dictionary):
		return
	_meta = d
	for k in _meta:
		if _meta[k] is Array:
			continue   # beer_cells
		_tex[k] = load(ART_DIR + str(k) + ".png")

## Draw prop `key` with its ground point at `at`.
static func draw(ci: CanvasItem, key: String, at: Vector2) -> void:
	_load()
	var t: Texture2D = _tex.get(key)
	if t == null:
		return
	var m: Dictionary = _meta[key]
	ci.draw_texture_rect(t, Rect2(at - Vector2(float(m.anchor[0]), float(m.anchor[1])) * 0.5, Vector2(float(m.w), float(m.h)) * 0.5), false)

# ── Your beer in the fridge ──────────────────────────────────────────────────

## Glass colours, LiveryDesign.GlassColor order: brown, green, blue, matte black, clear.
const GLASS := [Color("7a431c"), Color("2f7040"), Color("2c4f9e"), Color("35353a"), Color("e6d6a0")]

## The colours a beer's cans / bottles have in the label editor. `key` + `e` = an entry in a
## stop's fridge: {body (bottle: its label), lid (bottle: its cap), glass}.
static func beer_colors(key: String, e: Dictionary) -> Dictionary:
	var bottle := str(e.get("pkg", "can")) == "bottle"
	var beer := key.trim_suffix(" (bottles)") if bottle else key
	var rl = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("RecipeLibrary")
	var recipe: Dictionary = rl.find_by_name(beer) if rl else {}
	var d := LiveryDesign.new()
	var brand := str(recipe.get("label_color", e.get("color", "")))   # no label designed: the brand colour
	if brand != "" and Color.html_is_valid(brand):
		d.base_color = Color(brand)
	var liv = recipe.get("livery", {})
	if liv is Dictionary and not liv.is_empty():
		d = LiveryDesign.from_dict(liv)
	return {"body": d.base_color, "lid": d.crown_color if bottle else d.lid_color, "glass": GLASS[clampi(d.glass, 0, GLASS.size() - 1)]}

## Which beer stands in each of `spots` places: [fridge key, …], short when it isn't full.
## Every beer in there shows, even its last few.
static func beer_places(fridge: Dictionary, cap: int, spots: int) -> Array:
	var n := {}
	var total := 0
	for b in fridge:
		if int(fridge[b].cans) > 0:
			n[b] = ceili(float(fridge[b].cans) * spots / cap)
			total += int(n[b])
	while total > spots:   # rounding up went over: the beer with the most gives one up
		var most = n.keys().reduce(func(a, b): return b if int(n[b]) > int(n[a]) else a)
		if int(n[most]) <= 1:
			break
		n[most] = int(n[most]) - 1
		total -= 1
	var out: Array = []
	for b in n:
		for i in int(n[b]):
			out.append(b)
	return out.slice(0, spots)

## A solar fridge with your beer in it, in its own colours. `og` = the one with the stickers.
static func draw_fridge(ci: CanvasItem, og: bool, fridge: Dictionary, cap: int, at: Vector2) -> void:
	_load()
	var pre := "fridge_og_" if og else "fridge_"
	draw(ci, pre + "empty", at)
	var cells: Array = _meta.get("beer_cells", [])
	var places := beer_places(fridge, cap, cells.size())
	for i in places.size():
		var e: Dictionary = fridge[places[i]]
		var c := beer_colors(places[i], e)
		if str(e.get("pkg", "can")) == "bottle":
			_draw_cell(ci, pre + "bottle", cells[i], at, c.glass)
			_draw_cell(ci, pre + "bottle_label", cells[i], at, c.body)
			_draw_cell(ci, pre + "bottle_cap", cells[i], at, c.lid)
		else:
			_draw_cell(ci, pre + "can", cells[i], at, c.body)
			_draw_cell(ci, pre + "can_lid", cells[i], at, c.lid)

static func _draw_cell(ci: CanvasItem, key: String, cell: Array, at: Vector2, col: Color) -> void:
	var t: Texture2D = _tex.get(key)
	if t == null:
		return
	var src := Rect2(cell[0], cell[1], cell[2], cell[3])
	var a: Array = _meta[key].anchor
	ci.draw_texture_rect_region(t, Rect2(at + (src.position - Vector2(a[0], a[1])) * 0.5, src.size * 0.5), src, Color(col, 1.0))
