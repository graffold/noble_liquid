extends Node2D
class_name TablePlants
## Potted forest plants on the taproom TABLES (in the middle) and on the BAR TOP between
## two seats (user 12-03: "plants can go in pots on the tables (middle) and on the bar
## (between the seats)"). Data: GameManager.taproom_table_plants = {spot_id: {plant, pot}}
##   "table:<TableN>"  the middle of that table
##   "bar:<StoolN>"    the bar top between that stool and the next open one to its right
## Plants come out of the ForestPlants collection when potted and go back when taken off
## (WallDecorEditor → "Table & bar plants…"). Art (Blender, build_plant_decor.py):
## tablepot_<pot>.png + potted_<id>.png, 4× scale, heights squashed like the bar art; a
## pot's "soil" point is where the plant's anchor goes.
##
## Lives under TaproomBarArt (spawned there). Each filled spot is a small upright node
## standing at the spot's FLOOR point and drawn up by the top's height, so it turns with
## the room like the stools and tables. Bar pots draw right over the counter (z 1, under
## the seated guests, z 2); table pots over the guests like the glasses on tables (z 3).

const POTS := ["terracotta", "white"]
const POT_NAME := {"terracotta": "Terracotta", "white": "White glaze"}
const POT_COST := {"terracotta": 12.0, "white": 20.0}
## Height of the top above its floor point in game px: metres × cos 30° × 0.739 × 54.7
## (render_bar_game.py projection) — table 0.75 m, bar 1.07 m.
const TABLE_TOP_H := 26.3
const BAR_TOP_H := 37.5
const BAR_IN := 3.0             # back from the counter front (room px): the 1.07 m height lands on the top's front edge, this puts the pot mid-top
const TABLE_Z := 3
const BAR_Z := 1
## Ceiling hanging baskets (user 12-03: "and also hanging baskets of plants"): above each
## table and over the bar between two seats, ids "hang:<spot>". Art = hang_<style>_<id>
## (basket + plant in one render, anchor = the soil). The soil hangs 2.0 m up.
const HANG_STYLES := ["rattan", "macrame"]
const HANG_NAME := {"rattan": "Rattan basket on chains", "macrame": "Macramé hanger, white pot"}
const HANG_COST := {"rattan": 25.0, "macrame": 30.0}
const HANG_H := 70.0
const HANG_Z := 40              # over heads, under the room dimming (TaproomLights z 99+)
## Each basket's soft shadow (hangshadow_<table|bar>_<style>_<id>, Blender: cast onto the
## tabletop / bar top under a near-overhead light). Drawn first, over the tables, chairs and
## counter (z 1, bar sprite comes earlier) and under the guests (z 2) and pots.
const SHADOW_Z := 1
const SHADOW_A := 0.55

static func is_hang(id: String) -> bool:
	return id.begins_with("hang:")

static func holders(id: String) -> Array:
	return HANG_STYLES if is_hang(id) else POTS

static func holder_name(id: String, h: String) -> String:
	return str((HANG_NAME if is_hang(id) else POT_NAME).get(h, h))

static func holder_cost(id: String, h: String) -> float:
	return float((HANG_COST if is_hang(id) else POT_COST).get(h, 0.0))

var _nodes: Array = []

func _ready() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.table_plants_changed.connect(rebuild)
		if gm.has_signal("serving_slots_changed"):
			gm.serving_slots_changed.connect(func(_n): rebuild())
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t): rebuild())
	rebuild.call_deferred()

static func data(tree: SceneTree) -> Dictionary:
	var gm = tree.root.get_node_or_null("GameManager")
	return gm.taproom_table_plants if gm else {}

static func at(tree: SceneTree, id: String) -> Dictionary:
	var d = data(tree).get(id, {})
	return d if d is Dictionary else {}

## Every spot in the room right now: [{id, kind "table"|"bar"|"hang", label, floor (room px), h}].
## hang = the ceiling baskets above the same tables + bar gaps.
static func spots(taproom: Node, hang := false) -> Array:
	var out: Array = []
	if taproom == null:
		return out
	if hang:
		for s in spots(taproom):
			var lb := str(s["label"])
			out.append({"id": "hang:" + str(s["id"]), "kind": "hang", "surf": str(s["kind"]), "floor": s["floor"], "h": HANG_H,
					"label": ("Over the bar" + lb.substr(3)) if str(s["kind"]) == "bar" else "Above " + lb.to_lower()})
		return out
	var tables: Array = []
	var stools: Array = []
	for n in taproom.get_children():
		var nm := String(n.name)
		if n is StaticBody2D and nm.begins_with("Table"):
			tables.append(n)
		elif n is ColorRect and nm.begins_with("Stool") and nm != "StoolsInfo":
			var r := n as ColorRect
			var cx := r.position.x + r.size.x * 0.5
			if ServingStation.seat_open(cx):
				stools.append([cx, nm])
	tables.sort_custom(func(a, b): return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	for i in tables.size():
		var t: Node2D = tables[i]
		out.append({"id": "table:" + String(t.name), "kind": "table", "label": "Table %d" % (i + 1),
				"floor": t.position, "h": TABLE_TOP_H})
	var counter := taproom.get_node_or_null("BarCounter") as Node2D
	if counter:
		stools.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var fy := counter.position.y + 15.0 - BAR_IN       # BarCounter is 30 tall, centred
		for i in range(stools.size() - 1):
			var x := (float(stools[i][0]) + float(stools[i + 1][0])) * 0.5
			out.append({"id": "bar:" + str(stools[i][1]), "kind": "bar",
					"label": "Bar, seats %d & %d" % [i + 1, i + 2], "floor": Vector2(x, fy), "h": BAR_TOP_H})
	return out

## Spot ids holding a plant that no spot exists for any more (the serving station
## grew over the seat, a table went): the editor offers to take those back.
static func orphans(taproom: Node) -> Array:
	var have := {}
	for s in spots(taproom) + spots(taproom, true):
		have[str(s["id"])] = true
	var out: Array = []
	for id in data(taproom.get_tree()):
		if not have.has(str(id)):
			out.append(str(id))
	return out

func rebuild() -> void:
	for n in _nodes:
		(n as Node).queue_free()
	_nodes.clear()
	var d := data(get_tree())
	if d.is_empty():
		return
	var room := get_parent()
	if room and room.name == "TaproomBarArt":      # by name: a class check drags the pour scripts into -s tests
		room = room.get_parent()
	var filled: Array = []      # [spot, entry]
	for s in spots(room) + spots(room, true):
		var e = d.get(str(s["id"]), {})
		if e is Dictionary and str(e.get("plant", "")) != "":
			filled.append([s, e])
	for f in filled:            # basket shadows first: everything else draws over them
		if str(f[0]["kind"]) == "hang":
			var sh := _add(f[0], f[1], SHADOW_Z)
			sh.sprite = "hangshadow_%s_%s_%s" % [str(f[0].get("surf", "table")), str(f[1].get("pot", "rattan")), sh.plant]
			sh.tint = Color(1, 1, 1, SHADOW_A)
			sh.quiet = true
	for f in filled:
		var s: Dictionary = f[0]
		var p := _add(s, f[1], {"bar": BAR_Z, "hang": HANG_Z}.get(str(s["kind"]), TABLE_Z))
		if str(s["kind"]) == "hang":
			p.sprite = "hang_%s_%s" % [p.pot, p.plant]

func _add(s: Dictionary, e: Dictionary, z: int) -> PottedPlant:
	var p := PottedPlant.new()
	p.plant = str(e["plant"])
	p.pot = str(e.get("pot", "rattan" if str(s["kind"]) == "hang" else "terracotta"))
	p.top_h = float(s["h"])
	p.flip = (absi(hash(str(s["id"]))) & 1) == 0
	p.position = s["floor"]
	p.z_index = z
	p.add_to_group("room_upright")
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		p.rotation = tv.room_upright_rot()
	add_child(p)
	_nodes.append(p)
	return p

## One pot + plant, standing at its floor point; drawn up by the top's height.
class PottedPlant extends Node2D:
	var plant := ""
	var pot := "terracotta"
	var top_h := 26.0
	var flip := false
	var sprite := ""           # one sprite holding pot + plant (a hanging basket), anchored at the soil
	var tint := Color.WHITE
	var quiet := false          # missing art: draw nothing (a shadow) instead of a placeholder dot

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		var meta := TaproomWallDecor.meta()
		var pm: Dictionary = meta.get("tablepot_" + pot, {})
		var lm: Dictionary = meta.get("potted_" + plant, {})
		var pt := TaproomWallDecor.sprite("tablepot_" + pot)
		var lt := TaproomWallDecor.sprite("potted_" + plant)
		var base := Vector2(0.0, -top_h)
		if sprite != "":
			var hm: Dictionary = meta.get(sprite, {})
			var ht := TaproomWallDecor.sprite(sprite)
			if hm.is_empty() or ht == null:
				if not quiet:
					draw_circle(base, 5.0, Color(0.3, 0.55, 0.25))
				return
			var kh := 1.0 / float(hm.get("scale", 4))
			draw_set_transform(base, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
			draw_texture_rect(ht, Rect2(-_v(hm.get("anchor", [0, 0])) * kh, Vector2(float(hm["w"]), float(hm["h"])) * kh), false, tint)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return
		if pm.is_empty() or pt == null:
			draw_circle(base, 4.0, Color(0.3, 0.55, 0.25))
			return
		var k := 1.0 / float(pm.get("scale", 4))
		var pa := _v(pm.get("anchor", [0, 0]))
		draw_texture_rect(pt, Rect2(base - pa * k, Vector2(float(pm["w"]), float(pm["h"])) * k), false)
		if lm.is_empty() or lt == null:
			return
		var soil_l: Array = pm.get("soil", [])
		var soil := base + ((_v(soil_l[0]) - pa) * k if not soil_l.is_empty() else Vector2(0, -6))
		var kl := 1.0 / float(lm.get("scale", 4))
		var la := _v(lm.get("anchor", [0, 0]))
		draw_set_transform(soil, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
		draw_texture_rect(lt, Rect2(-la * kl, Vector2(float(lm["w"]), float(lm["h"])) * kl), false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	static func _v(a) -> Vector2:
		return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() >= 2 else Vector2.ZERO
