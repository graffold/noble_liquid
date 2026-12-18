# parts_style_preview.gd — PROTOTYPE (preview only, not wired into the game).
# Redraws every ConnectablePart in a proposed style so we can look at it in the
# real brewery before building it for real:
#   "schematic" (C) — flat symbols, light pipe + dark outline, drawn ABOVE tanks
#   "badge"     (B) — each tank's plumbing collapsed to one small pill
#   "auto"    (B+C) — schematic for plumbing near `focus` (or when zoomed in),
#                     badge everywhere else
# The real parts are hidden while a preview mode is on.
class_name PartsStylePreview
extends Node2D

var mode: String = "schematic"
var focus: Vector2 = Vector2.INF        # world point the player is at (auto mode)
var detail_radius: float = 60.0
var detail_zoom: float = 1.7            # camera zoom at/above which auto = full detail

const PIPE := Color(0.90, 0.89, 0.85)       # stainless, light
const OUTLINE := Color(0.12, 0.12, 0.12)
const OPEN_C := Color(0.47, 0.76, 0.29)
const SHUT_C := Color(0.89, 0.29, 0.29)
const GLASS_C := Color(0.94, 0.62, 0.15)
const DRAIN_C := Color(0.33, 0.62, 0.85)
const HOSE_C := Color(0.55, 0.30, 0.18)
const KEG_C := Color(0.62, 0.66, 0.72)
const BADGE_BG := Color(0.95, 0.94, 0.90)

var _t: float = 0.0


func _ready() -> void:
	z_as_relative = false
	z_index = 3000
	top_level = true
	global_position = Vector2.ZERO


func set_mode(m: String) -> void:
	mode = m
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if p is CanvasItem:
			p.visible = (m == "current")
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


# ── Clusters: the parts hanging off one tank valve ───────────────────────────

func _clusters() -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart) or seen.has(p.get_instance_id()):
			continue
		var group: Array = []
		var stack: Array = [p]
		var anchor = null
		while not stack.is_empty():
			var q = stack.pop_back()
			if q == null or not is_instance_valid(q) or seen.has(q.get_instance_id()):
				continue
			seen[q.get_instance_id()] = true
			group.append(q)
			if anchor == null and q.has_meta("attach_pos"):
				anchor = q.get_meta("attach_pos")
			for port in q.ports:
				var c = port.get("connected_to_part")
				if c != null and is_instance_valid(c):
					stack.append(c)
		if anchor == null:
			anchor = (group[0] as Node2D).global_position
		out.append({"parts": group, "anchor": anchor})
	return out


const BAKER := preload("res://scripts/brewing/part_art_baker.gd")

## How long each part's arms are drawn vs the game's port layout (1 = as is).
## Tees / crosses / sight glasses were too long in the toon look.
var compact: bool = true
const COMPACT_K := {
	"cross_fitting": 0.5, "t_fitting": 0.55, "sight_glass_part": 0.62,
	"butterfly_valve": 0.8, "pipe_3ft": 0.6, "pipe_6ft": 0.6, "pipe_9ft": 0.6,
	"elbow_90": 0.65, "manifold_4": 0.7,
}
## How the valve shows open / shut (PartArtBaker): lever, collar, window, tag, flow
var valve_style: String = "lever"


func _k(p) -> float:
	return float(COMPACT_K.get(str(p.part_key), 1.0)) if compact else 1.0


## Port vectors (rotated, relative to the part centre), shortened by _k.
func _ports_rel(p) -> Array:
	var c: Vector2 = (p as Node2D).global_position
	var k: float = _k(p)
	var out: Array = []
	for g in _ports_g(p):
		out.append((g - c) * k)
	return out


## Lay every cluster out again from its tank, with the shortened parts, so all
## joints still meet. Returns part instance id → drawn centre.
func _compact_layout() -> Dictionary:
	var pos: Dictionary = {}
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart) or not p.has_meta("attach_pos"):
			continue
		var a: Vector2 = p.get_meta("attach_pos")
		var ap: int = int(p.get_meta("attach_port", 0))
		var rel: Array = _ports_rel(p)
		pos[p.get_instance_id()] = a + Vector2(0, 4) - rel[ap]
		var stack: Array = [p]
		while not stack.is_empty():
			var q = stack.pop_back()
			var qc: Vector2 = pos[q.get_instance_id()]
			var qr: Array = _ports_rel(q)
			for i in range(q.ports.size()):
				var o = q.ports[i].get("connected_to_part")
				if o == null or not is_instance_valid(o) or pos.has(o.get_instance_id()):
					continue
				var oi: int = int(q.ports[i].get("connected_to_port_index", -1))
				if oi < 0:
					for j in range(o.ports.size()):
						if o.ports[j].get("connected_to_part") == q:
							oi = j
				var orl: Array = _ports_rel(o)
				if oi < 0 or oi >= orl.size() or i >= qr.size():
					continue
				pos[o.get_instance_id()] = qc + qr[i] - orl[oi]
				stack.append(o)
	return pos


## D: keg-style toon 3D parts (PartArtBaker), lower parts drawn in front.
func _draw_toon() -> void:
	var lay: Dictionary = _compact_layout()
	var parts: Array = []
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if p is ConnectablePart:
			parts.append(p)
	var cpos := func(p) -> Vector2:
		return lay.get(p.get_instance_id(), (p as Node2D).global_position)
	parts.sort_custom(func(a, b): return cpos.call(a).y < cpos.call(b).y)
	for p in parts:
		var c: Vector2 = cpos.call(p)
		var pts: Array = _ports_rel(p)
		var state := ""
		if p.part_key == "butterfly_valve":
			state = ("open" if p.is_open else "shut") + ":" + valve_style
		elif p.part_key == "sight_glass_part":
			state = str(p.get_meta("preview_liquid", ""))
		var extra: Dictionary = {}
		if p.has_meta("attach_pos"):
			extra = {"tank": (p.get_meta("attach_pos") as Vector2) - c, "port": int(p.get_meta("attach_port", 0))}
		var art: Dictionary = BAKER.request(str(p.part_key), pts, state, extra, queue_redraw)
		if art.is_empty():
			continue
		var h: float = art["half"]
		draw_texture_rect(art["tex"], Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0), false)
		if valve_style == "x_pulse" and p.part_key == "butterfly_valve" and p.is_open and pts.size() >= 2:
			# open valves "breathe": a soft green glow along the bar
			var d: Vector2 = ((pts[1] - pts[0]) as Vector2).normalized()
			var a: float = 0.22 + 0.18 * sin(_t * 4.0)
			var hc: Vector2 = c + Vector2(0, -1.6)
			for w in [16.0, 11.0, 7.0]:
				draw_line(hc - d * 11.0, hc + d * 11.0, Color(0.45, 1.0, 0.35, a * (7.0 / w)), w, true)


func _draw() -> void:
	if mode == "current":
		return
	if mode == "toon":
		_draw_toon()
		return
	var cam: Camera2D = get_viewport().get_camera_2d()
	var zoom: float = cam.zoom.x if cam else 1.0
	for cl in _clusters():
		var detail: bool = mode == "schematic"
		if mode == "auto":
			detail = zoom >= detail_zoom or (focus != Vector2.INF and _near(cl, focus))
		if detail:
			_draw_schematic(cl["parts"])
		else:
			_draw_badge(cl)


## Only the tank you're standing at opens up (tanks are ~100 px apart).
func _near(cl: Dictionary, pt: Vector2) -> bool:
	return (cl["anchor"] as Vector2).distance_to(pt) < detail_radius


# ── C: schematic symbols ─────────────────────────────────────────────────────

func _ports_g(p: ConnectablePart) -> Array:
	var out: Array = []
	for lp in p._get_port_positions():
		out.append(p.to_global(lp))
	return out


func _draw_schematic(parts: Array) -> void:
	# pass 1: all pipe runs (outline under, then light pipe) so joints merge
	for w in [[7.0, OUTLINE], [4.0, PIPE]]:
		for p in parts:
			var c: Vector2 = (p as Node2D).global_position
			var col: Color = w[1]
			if p.part_key == "brew_hose" and w[1] == PIPE:
				col = HOSE_C
			for g in _ports_g(p):
				draw_line(c, g, col, w[0])
				draw_circle(g, w[0] * 0.5, col)
			if p.has_meta("attach_pos"):
				var a: Vector2 = p.get_meta("attach_pos")
				var near: Vector2 = _ports_g(p)[int(p.get_meta("attach_port", 0))]
				draw_line(a, near, col, w[0])
	# pass 2: symbols
	for p in parts:
		_symbol(p)
	# pass 3: open ends (where a hose or the next part can go)
	for p in parts:
		var g: Array = _ports_g(p)
		for i in range(mini(g.size(), p.ports.size())):
			var used: bool = p.ports[i].get("connected_to_part") != null or bool(p.ports[i].get("is_occupied", false))
			if not used and p.part_key not in ["drain_hose", "keg_coupler"]:
				draw_circle(g[i], 4.5, OUTLINE)
				draw_circle(g[i], 2.5, PIPE)
	# tank hookup: a small dark clamp square at the tank valve
	for p in parts:
		if p.has_meta("attach_pos"):
			var a: Vector2 = p.get_meta("attach_pos")
			draw_rect(Rect2(a - Vector2(4, 4), Vector2(8, 8)), OUTLINE)
			draw_rect(Rect2(a - Vector2(2.5, 2.5), Vector2(5, 5)), PIPE)


func _axis(p: ConnectablePart) -> Vector2:
	var g: Array = _ports_g(p)
	if g.size() >= 2:
		return ((g[1] - g[0]) as Vector2).normalized()
	return Vector2.RIGHT


func _symbol(p: ConnectablePart) -> void:
	var c: Vector2 = (p as Node2D).global_position
	var key: String = str(p.part_key)
	match key:
		"butterfly_valve":
			var d: Vector2 = _axis(p)
			var n := Vector2(-d.y, d.x)
			var s := 8.0
			var tri1 := PackedVector2Array([c, c - d * s + n * s * 0.8, c - d * s - n * s * 0.8])
			var tri2 := PackedVector2Array([c, c + d * s + n * s * 0.8, c + d * s - n * s * 0.8])
			var fill: Color = OPEN_C if p.is_open else PIPE
			for t in [tri1, tri2]:
				draw_colored_polygon(t, fill)
				draw_polyline(PackedVector2Array([t[0], t[1], t[2], t[0]]), OUTLINE if p.is_open else SHUT_C, 2.0)
			if not p.is_open:
				draw_line(c + n * 9.0, c - n * 9.0, SHUT_C, 2.5)
		"sight_glass_part":
			var d2: Vector2 = _axis(p)
			var n2 := Vector2(-d2.y, d2.x)
			var pts := PackedVector2Array([c - d2 * 9 - n2 * 5, c + d2 * 9 - n2 * 5, c + d2 * 9 + n2 * 5, c - d2 * 9 + n2 * 5])
			draw_colored_polygon(pts, OUTLINE)
			var inner := PackedVector2Array([c - d2 * 7 - n2 * 3, c + d2 * 7 - n2 * 3, c + d2 * 7 + n2 * 3, c - d2 * 7 + n2 * 3])
			draw_colored_polygon(inner, GLASS_C)
		"t_fitting", "cross_fitting", "manifold_4":
			draw_circle(c, 4.0, OUTLINE)
			draw_circle(c, 2.2, PIPE)
		"drain_hose":
			# down arrow into a little grate: "goes to the floor drain"
			var top: Vector2 = _ports_g(p)[0]
			var tip: Vector2 = top + Vector2(0, 18)
			draw_line(top, tip - Vector2(0, 4), OUTLINE, 5.0)
			draw_line(top, tip - Vector2(0, 4), DRAIN_C, 3.0)
			var arrow := PackedVector2Array([tip, tip + Vector2(-6, -7), tip + Vector2(6, -7)])
			draw_colored_polygon(arrow, DRAIN_C)
			draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[0]]), OUTLINE, 1.5)
			for i in 3:
				draw_line(tip + Vector2(-7 + i * 7, 3), tip + Vector2(-5 + i * 7, 3), OUTLINE, 1.5)
		"keg_coupler":
			# small keg under the coupler: where harvested yeast goes
			var top2: Vector2 = _ports_g(p)[0]
			var k: Vector2 = top2 + Vector2(0, 14)
			draw_line(top2, k - Vector2(0, 7), OUTLINE, 5.0)
			draw_line(top2, k - Vector2(0, 7), PIPE, 3.0)
			var r := Rect2(k - Vector2(7, 8), Vector2(14, 17))
			draw_rect(r, OUTLINE)
			draw_rect(r.grow(-1.5), KEG_C)
			draw_line(k + Vector2(-6, -3), k + Vector2(6, -3), OUTLINE, 1.2)
			draw_line(k + Vector2(-6, 4), k + Vector2(6, 4), OUTLINE, 1.2)
			draw_circle(k - Vector2(0, 8), 2.5, OUTLINE)
		"brew_hose":
			pass   # drawn as the brown run in pass 1


# ── B: one badge per tank ────────────────────────────────────────────────────

func _draw_badge(cl: Dictionary) -> void:
	var icons: Array = []
	var any_open := false
	for p in cl["parts"]:
		var key: String = str(p.part_key)
		if key == "butterfly_valve":
			icons.append(["valve", p.is_open])
			any_open = any_open or p.is_open
		elif key == "sight_glass_part":
			icons.append(["glass", true])
		elif key == "drain_hose":
			icons.append(["drain", true])
		elif key == "keg_coupler":
			icons.append(["keg", true])
		elif key == "brew_hose":
			icons.append(["hose", true])
	var a: Vector2 = cl["anchor"]
	var w: float = 10.0 + icons.size() * 12.0
	var r := Rect2(a + Vector2(-w * 0.5, 4), Vector2(w, 14))
	# short stub from the tank valve to the badge
	draw_line(a, a + Vector2(0, 5), OUTLINE, 3.0)
	draw_rect(r.grow(1.0), OUTLINE)
	draw_rect(r, BADGE_BG)
	var x: float = r.position.x + 11.0
	var y: float = r.get_center().y
	for ic in icons:
		var c := Vector2(x, y)
		match ic[0]:
			"valve":
				draw_circle(c, 3.8, OPEN_C if ic[1] else SHUT_C)
			"glass":
				draw_rect(Rect2(c - Vector2(4, 3), Vector2(8, 6)), GLASS_C)
				draw_rect(Rect2(c - Vector2(4, 3), Vector2(8, 6)), OUTLINE, false, 1.0)
			"drain":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, 4), c + Vector2(-4, -3), c + Vector2(4, -3)]), DRAIN_C)
			"keg":
				draw_rect(Rect2(c - Vector2(3, 4), Vector2(6, 8)), KEG_C)
				draw_rect(Rect2(c - Vector2(3, 4), Vector2(6, 8)), OUTLINE, false, 1.0)
			"hose":
				draw_arc(c, 3.5, 0, TAU, 12, HOSE_C, 2.0)
		x += 12.0
