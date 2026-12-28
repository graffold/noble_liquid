# world_pick_highlight.gd
# Shared look for "pick a thing in the world" menus (user 12-08):
#   • the menu keeps OFF the things you can pick (it slides to the emptiest side
#     of the screen), and goes see-through if it really can't avoid them;
#   • the screen is no longer blacked out, so you can see what you're picking;
#   • whichever choice is highlighted in the menu (pad focus or mouse hover)
#     glows gold on the real thing in the world, with its name over it. The other
#     choices get a faint outline so you can see what's on offer.
#
# Use:
#   WorldPickHighlight.attach(menu_layer, panel, [node_a, node_b], [btn_a, btn_b], ["FV 1", "FV 2"])
# A target is a Node2D, or a SPOT on one: {"node": tank, "rect": Rect2 in the
# tank's local coords} (a valve that has no node of its own yet).
# Menus with no buttons per choice (the tank-valve diagrams) set `selector`, a
# Callable returning the chosen index (-1 = none), polled every frame; `avoid`
# lists extra things the menu must not cover (the whole tank behind the valves).
# The highlight frees itself when menu_layer leaves the tree.
class_name WorldPickHighlight
extends Node2D

## Backdrop colour pickers should use instead of the old near-black dim.
const BACKDROP := Color(0.05, 0.04, 0.03, 0.18)
const GOLD := Color(1.0, 0.82, 0.25)
const MARGIN := 16.0

var targets: Array = []      # Node2D or {node, rect} per choice (null = nothing to show)
var labels: Array = []       # name shown over the highlighted thing
var selected: int = 0
var panel: Control = null
var _t: float = 0.0
var _placed_frames: int = 0
var selector: Callable = Callable()
var avoid: Array = []

static func attach(menu_layer: Node, menu_panel: Control, pick_targets: Array,
		buttons: Array, pick_labels: Array = []) -> WorldPickHighlight:
	var first: Node2D = null
	for t in pick_targets:
		first = target_node(t)
		if first != null:
			break
	if first == null:
		return null
	var hl := WorldPickHighlight.new()
	hl.name = "WorldPickHighlight"
	hl.targets = pick_targets
	hl.labels = pick_labels
	hl.panel = menu_panel
	hl.top_level = true
	hl.z_as_relative = false
	hl.z_index = 4000
	hl.process_mode = Node.PROCESS_MODE_ALWAYS
	# Draw in the same canvas (camera) as the things being picked.
	first.get_viewport().add_child(hl)
	for i in buttons.size():
		var b = buttons[i]
		if b is Control:
			var idx: int = i
			(b as Control).focus_entered.connect(func(): hl.select(idx))
			(b as Control).mouse_entered.connect(func(): hl.select(idx))
	if menu_layer != null:
		menu_layer.tree_exiting.connect(func():
			if is_instance_valid(hl):
				hl.queue_free())
	return hl

## For the head-on tank-valve diagrams (hose / CIP pickers): each valve id is
## outlined ON the real tank — its TankValve node if it has one yet, otherwise the
## spot `offsets[id]` (tank-local) where it would be made. The gold follows the
## diagram's hovered valve (mouse or PadUI.valve_nav), and the menu keeps off the
## whole tank. `names` maps id → label for the tag.
static func attach_valves(menu_layer: Node, menu_panel: Control, owner: Node2D,
		diagram: Control, ids: Array, offsets: Dictionary, names: Dictionary = {}) -> WorldPickHighlight:
	if owner == null or not is_instance_valid(owner):
		return null
	var pick: Array = []
	var tags: Array = []
	for id in ids:
		var node: Node2D = null
		for c in owner.find_children("*", "Area2D", true, false):
			if str(c.get("valve_id")) == str(id):
				node = c
				break
		if node != null:
			pick.append({"node": node, "rect": Rect2(-10, -10, 20, 20)})
		else:
			var off: Vector2 = offsets.get(id, Vector2.ZERO)
			pick.append({"node": owner, "rect": Rect2(off - Vector2(10, 10), Vector2(20, 20))})
		tags.append(str(names.get(id, str(id).capitalize())))
	var hl := attach(menu_layer, menu_panel, pick, [], tags)
	if hl == null:
		return null
	hl.selected = -1
	hl.avoid = [owner]
	hl.selector = func() -> int:
		if not is_instance_valid(diagram):
			return -1
		return ids.find(str(diagram.get("_hovered_valve")))
	return hl

## "This is the one you opened": glow ONE thing while the menu it just opened is
## up (user 12-08: between two tanks / kegs the player must see which one). Frees
## itself when MenuStack drops back to `depth_before` — or after a few frames if
## no menu ever opened.
static func focus(owner: Node2D, label: String, depth_before: int) -> WorldPickHighlight:
	var hl := attach(null, null, [owner], [], [label])
	if hl == null:
		return null
	hl.selected = 0
	hl._focus_depth = depth_before
	return hl

var _focus_depth: int = -1
var _focus_frames: int = 0
var _layers_before: Dictionary = {}   # CanvasLayer ids that existed before the menu
var _adopt_tries: int = 0

## Snapshot of every CanvasLayer now (call BEFORE opening the menu).
static func layer_snapshot(tree: SceneTree) -> Dictionary:
	var ids := {}
	for l in tree.root.find_children("*", "CanvasLayer", true, false):
		ids[l.get_instance_id()] = true
	return ids

## Take over the menu the vessel just opened (a new CanvasLayer with a full-
## screen dark backdrop + one ordinary-size panel — how every tank / keg menu is
## built): backdrop goes see-through, the panel slides off the vessel, and the
## glow goes when that layer closes. Big full-screen screens are left as they are.
func adopt_new_menu(layers_before: Dictionary) -> void:
	_layers_before = layers_before
	_adopt_tries = 6

func _try_adopt() -> void:
	if _adopt_tries <= 0:
		return
	_adopt_tries -= 1
	var vs: Vector2 = get_viewport_rect().size
	for l in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if _layers_before.has(l.get_instance_id()) or not (l as CanvasLayer).visible:
			continue
		var bg: ColorRect = null
		var pnl: Control = null
		for c in l.get_children():
			if c is ColorRect and bg == null and (c as ColorRect).anchor_right >= 1.0 \
					and (c as ColorRect).anchor_bottom >= 1.0 and (c as ColorRect).color.a >= 0.5:
				bg = c
			elif (c is PanelContainer or c is Panel) and pnl == null:
				pnl = c
		if bg == null or pnl == null:
			continue
		var ps: Vector2 = pnl.get_combined_minimum_size().max(pnl.size)
		if ps.x > vs.x * 0.75 or ps.y > vs.y * 0.92:
			continue          # a full-screen screen, not a pop-up menu — leave it
		bg.color = Color(bg.color, BACKDROP.a)
		bg.set_meta("pad_modal", true)
		panel = pnl
		_placed_frames = 0
		l.tree_exiting.connect(func():
			if is_instance_valid(self):
				queue_free())
		_adopt_tries = 0
		return

func _check_focus_done() -> void:
	if _focus_depth < 0:
		return
	_try_adopt()
	_focus_frames += 1
	var ms = get_node_or_null("/root/MenuStack")
	var depth: int = int(ms.get("_depth")) if ms else 0
	if depth > _focus_depth:
		_focus_frames = 1000          # a menu is up — stay until it closes
	elif _focus_frames > 4:
		queue_free()

func select(idx: int) -> void:
	selected = idx
	queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	_check_focus_done()
	if selector.is_valid():
		var s = selector.call()
		if s is int and s != selected:
			selected = s
	# Lay the panel out once its size is known (a couple of frames), then leave it.
	if panel != null and is_instance_valid(panel) and _placed_frames < 3:
		_placed_frames += 1
		_place_panel()
	queue_redraw()

# ── where the menu goes ──────────────────────────────────────────────────────

func _place_panel() -> void:
	var vs: Vector2 = panel.get_viewport_rect().size
	var ps: Vector2 = panel.get_combined_minimum_size().max(panel.size)
	if ps.x < 1.0 or ps.y < 1.0:
		return
	var screen := Rect2(Vector2.ZERO, vs)
	var u := Rect2()
	var have := false
	for t in targets + avoid:
		if target_node(t) == null:
			continue
		var r := target_screen_rect(t).grow(MARGIN).intersection(screen)
		if r.size == Vector2.ZERO:
			continue
		u = r if not have else u.merge(r)
		have = true
	var pos: Vector2
	var overlaps := false
	if not have:
		pos = (vs - ps) * 0.5
	else:
		# The four gaps around the things being picked; take the roomiest one
		# the panel fits in (prefer left/right — menus are taller than wide).
		var gaps := [
			Rect2(0, 0, u.position.x, vs.y),
			Rect2(u.end.x, 0, vs.x - u.end.x, vs.y),
			Rect2(0, 0, vs.x, u.position.y),
			Rect2(0, u.end.y, vs.x, vs.y - u.end.y),
		]
		var best := -1
		var best_room := -INF
		for i in gaps.size():
			var g: Rect2 = gaps[i]
			var room: float = minf(g.size.x - ps.x, g.size.y - ps.y)
			if room >= 0.0:
				room += 10000.0     # fits → always beats one that doesn't
			if room > best_room:
				best_room = room
				best = i
		# Sit right BESIDE the picks on that side (short glance between the
		# button and the glowing thing), lined up with their middle.
		var c: Vector2 = u.get_center()
		match best:
			0: pos = Vector2(u.position.x - MARGIN - ps.x, c.y - ps.y * 0.5)
			1: pos = Vector2(u.end.x + MARGIN, c.y - ps.y * 0.5)
			2: pos = Vector2(c.x - ps.x * 0.5, u.position.y - MARGIN - ps.y)
			_: pos = Vector2(c.x - ps.x * 0.5, u.end.y + MARGIN)
		overlaps = best_room < 10000.0
	pos = pos.clamp(Vector2(MARGIN, MARGIN), (vs - ps - Vector2(MARGIN, MARGIN)).max(Vector2.ZERO))
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = pos
	# Nowhere clear to put it → see-through so the picks still show.
	panel.modulate.a = 0.82 if overlaps else 1.0

# ── drawing the glow ─────────────────────────────────────────────────────────

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var zoom: float = maxf(get_viewport().get_canvas_transform().get_scale().x, 0.01)
	var px: float = 1.0 / zoom          # one screen pixel in world units
	for i in targets.size():
		var t = targets[i]
		if target_node(t) == null:
			continue
		var r := target_rect(t).grow(4.0 * px)
		if i == selected:
			continue
		draw_rect(r, Color(1, 1, 1, 0.07), true)
		draw_rect(r, Color(1, 1, 1, 0.45), false, 1.5 * px)
	if selected < 0 or selected >= targets.size():
		return
	var s = targets[selected]
	if target_node(s) == null:
		return
	var pulse: float = 0.5 + 0.5 * sin(_t * 6.0)
	var sr := target_rect(s).grow((6.0 + 3.0 * pulse) * px)
	draw_rect(sr, Color(GOLD, 0.16 + 0.10 * pulse), true)
	draw_rect(sr.grow(3.0 * px), Color(GOLD, 0.25), false, 6.0 * px)
	draw_rect(sr, Color(GOLD, 0.95), false, 3.0 * px)
	# Name tag above it.
	var txt: String = str(labels[selected]) if selected < labels.size() else ""
	if txt != "":
		var fs: int = 15
		var tw: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_set_transform(Vector2(sr.get_center().x, sr.position.y - 8.0 * px), 0.0, Vector2(px, px))
		var box := Rect2(Vector2(-tw.x * 0.5 - 8, -tw.y - 6), Vector2(tw.x + 16, tw.y + 8))
		draw_rect(box, Color(0.08, 0.06, 0.03, 0.88), true)
		draw_rect(box, GOLD, false, 2.0)
		draw_string(font, Vector2(-tw.x * 0.5, -8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.95, 0.8))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# ── rect helpers ─────────────────────────────────────────────────────────────

## The live Node2D behind a target (a node, or {node, rect}); null if gone.
static func target_node(t) -> Node2D:
	var n = t.get("node") if t is Dictionary else t
	if n is Node2D and is_instance_valid(n) and (n as Node2D).is_inside_tree():
		return n
	return null

## A target's footprint in world coords.
static func target_rect(t) -> Rect2:
	var n := target_node(t)
	if t is Dictionary and t.has("rect"):
		return n.get_global_transform() * (t["rect"] as Rect2)
	return world_rect(n)

## A target's footprint on screen.
static func target_screen_rect(t) -> Rect2:
	return target_node(t).get_viewport().get_canvas_transform() * target_rect(t)

## The thing's body footprint in world (canvas) coordinates.
static func world_rect(n: Node2D) -> Rect2:
	if n.has_method("pick_rect"):
		return n.pick_rect()
	# What the player actually SEES: the drawn art (TankArt etc. — Sprite2Ds)
	# plus the "Visual" body box every vessel has.
	var out := Rect2()
	var have := false
	var vis = n.get_node_or_null("Visual")
	if vis is Control and (vis as Control).is_visible_in_tree() \
			and (vis as Control).size.x > 1.0 and (vis as Control).size.y > 1.0:
		out = (vis as Control).get_global_rect()
		have = true
	var sprites: Array = n.find_children("*", "Sprite2D", true, false)
	if n is Sprite2D:
		sprites.append(n)
	for sp in sprites:
		var s := sp as Sprite2D
		if s.texture == null or not s.is_visible_in_tree():
			continue
		var r: Rect2 = s.get_global_transform() * TankView.seen_rect(s)
		out = r if not have else out.merge(r)
		have = true
	if have:
		return out
	# Smallest collision shape = the body (not a big proximity area).
	var best := Rect2()
	var best_area: float = INF
	var shapes: Array = n.find_children("*", "CollisionShape2D", true, false)
	for cs in shapes:
		var shp: Shape2D = (cs as CollisionShape2D).shape
		if shp == null:
			continue
		var r: Rect2 = shp.get_rect()
		r = (cs as CollisionShape2D).get_global_transform() * r
		var area: float = r.size.x * r.size.y
		if area > 0.0 and area < best_area:
			best_area = area
			best = r
	if best_area < INF:
		return best
	return Rect2(n.global_position - Vector2(20, 20), Vector2(40, 40))

## The thing's footprint on screen (the menu's CanvasLayer coordinates).
static func screen_rect(n: Node2D) -> Rect2:
	var ct: Transform2D = n.get_viewport().get_canvas_transform()
	return ct * world_rect(n)
