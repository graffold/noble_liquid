extends Node2D
class_name PatioArea
## The OUTDOOR TAPROOM, drawn + made solid (user 12-04). Lives under World/Taproom,
## so everything here is ROOM-LOCAL (see PatioState for the layout) and turns with
## the room (TaproomView). Art = Blender renders (art work/taproom 3d/build_patio.py,
## make_patio_floors.py) in assets/taproom/patio/:
##   lawn (off limits) → drinking floor (gravel / flagstone / pavers / deck) → staff mat
##   → fence + low staff divider → container bar → picnic tables → umbrellas, heaters.
## Each piece picks its render by how it sits ON SCREEN: turned (taproom open) the
## container shows its tap front and the tables run left-right; closed, the side views.

const DIR := "res://assets/taproom/patio/"
const FLOOR_DIR := "res://assets/taproom/patio/floor/"
const ART := 0.5                     # renders are 2x

var _meta: Dictionary = {}
var _art: Node2D = null              # everything rebuilt on a change
var _umbrellas: Array = []           # [{spr, c}] fade when the player is underneath
var _glows: Array = []               # heater glow sprites
var _built_key := ""
## (user 12-08) "the outside view needs to show the tables and storage container":
## the same patio drawn on the OUTSIDE map (OutsidePatio, see ensure_outside) — art
## only: no taps, kegs, guests, drop pad or staff labels; one solid block for the lot.
var display_only := false

static func ensure(main: Node) -> void:
	var room := main.get_node_or_null("World/Taproom") as Node2D
	if room == null or room.get_node_or_null("PatioArea") != null:
		return
	var p := PatioArea.new()
	p.name = "PatioArea"
	room.add_child(p)
	room.move_child(p, mini(1, room.get_child_count() - 1))   # right after the back wall: under taps, people, labels
	p._seed_taps(main)
	p._make_fixtures()
	p._open_building_wall(main)
	p._make_keg_cooler(main)
	var kb := PatioKegBays.new()
	kb.name = "KegBays"
	p.add_child(kb)

## The patio on the OUTSIDE map: the same art, seen from the yard. It hangs off the
## taproom's east wall the way it does inside (the room frame turned a quarter, so the
## tap wall runs north-south and the container is the far, east side), at 0.8 scale so
## it fits between the wall and the malt house; it covers the old placeholder seating.
const OUT_SCALE := 0.8
const OUT_SOUTH_Y := 440.0          # patio's south fence on the map (the loading dock is below)
const OUT_EAST_MAX := 2960.0        # stay west of the malt house / sour warehouse

static func ensure_outside(scene: Node) -> void:
	if not is_instance_valid(scene) or scene.find_child("OutsidePatio", true, false) != null:
		return
	var world := scene.get_node_or_null("World") as Node2D
	var ps := scene.get_node_or_null("/root/PatioState")
	if world == null or ps == null:
		return
	var east := 2300.0
	var sg := scene.get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("outside_building_footprint"):
		var fp: Rect2 = sg.outside_building_footprint("brewery")
		if fp.has_area():
			east = fp.end.x
	var depth: float = (ps.WALL_Y - ps.AREA.position.y) * OUT_SCALE
	east = minf(east, OUT_EAST_MAX - depth)
	# room → map: map = holder + R(90°)·(s·room) = holder + s·(-ly, lx)
	var holder := Node2D.new()
	holder.name = "OutsidePatio"
	holder.rotation = PI * 0.5
	holder.scale = Vector2(OUT_SCALE, OUT_SCALE)
	holder.position = Vector2(east + ps.WALL_Y * OUT_SCALE, OUT_SOUTH_Y - ps.AREA.end.x * OUT_SCALE)
	holder.z_index = 0
	var pa := PatioArea.new()
	pa.name = "PatioArea"
	pa.display_only = true
	holder.add_child(pa)
	world.add_child(holder)
	# the old flat stand-ins this replaces
	var ob := world.get_node_or_null("OutsideBar")
	if ob:
		ob.queue_free()
	var sc := world.get_node_or_null("Building/ServCounter")
	if sc:
		for c in sc.get_children():
			if c is CanvasItem:
				(c as CanvasItem).visible = false

## Outside: the fenced lot is one solid block (nobody walks in from the yard).
func _outside_solid(ps: Node) -> void:
	var body := StaticBody2D.new()
	body.name = "PatioLot"
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	var r := Rect2(ps.AREA.position, Vector2(ps.AREA.size.x, ps.WALL_Y - ps.AREA.position.y))
	sh.size = r.size
	cs.shape = sh
	cs.position = r.get_center()
	body.add_child(cs)
	_art.add_child(body)

func _ready() -> void:
	var f := FileAccess.open(DIR + "patio_meta.json", FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_meta = m
	var ps := get_node_or_null("/root/PatioState")
	if ps:
		ps.changed.connect(rebuild)
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("bar_style_changed"):
		gm.bar_style_changed.connect(func(_s): rebuild())
	var tv := get_node_or_null("/root/TaproomView")
	if tv and not display_only:
		tv.view_swapped.connect(func(_t): rebuild())
	rebuild()

func _ps() -> Node:
	return get_node_or_null("/root/PatioState")

# ── screen helpers ───────────────────────────────────────────────────────────
func _quarters() -> int:
	if display_only:
		return posmod(int(round(global_rotation / (PI * 0.5))), 4)
	var tv := get_node_or_null("/root/TaproomView")
	return int(tv.room_screen_quarters()) if tv else 0

## A room-local vector as it points on screen right now.
func _screen_vec(v: Vector2) -> Vector2:
	return v.rotated(float(_quarters()) * PI * 0.5)

func _upright(n: Node2D) -> void:
	if display_only:
		n.rotation = -global_rotation
		return
	n.add_to_group("room_upright")
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		n.rotation = tv.room_upright_rot()

func _tex(key: String) -> Texture2D:
	var p := DIR + key + ".png"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

func _anchor(key: String, k := "anchor") -> Vector2:
	var a = _meta.get(key, {}).get(k, [0, 0])
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO

func _sprite(key: String, at: Vector2, z := 0, parent: Node = null) -> Sprite2D:
	var tex := _tex(key)
	if tex == null:
		return null
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.scale = Vector2(ART, ART)
	s.offset = -_anchor(key)
	s.position = at
	s.z_index = z
	_upright(s)
	(parent if parent else _art).add_child(s)
	return s

# ── build ────────────────────────────────────────────────────────────────────
func rebuild() -> void:
	if _art:
		_art.queue_free()
	_umbrellas.clear()
	_glows.clear()
	_art = Node2D.new()
	_art.name = "Art"
	add_child(_art)
	move_child(_art, 0)
	var ps := _ps()
	if ps == null:
		return
	var face_on: bool = _quarters() == 0
	_ground(ps, face_on)
	_fences(ps)
	_container(ps)
	_bar(ps)
	_tables(ps)
	_heaters(ps)
	if display_only:
		_outside_solid(ps)
		return
	_labels(ps)
	_solids(ps)
	var pad := DropPad.new()
	pad.name = "PatioDropPad"
	pad.area = self
	pad.z_index = 1
	_art.add_child(pad)

func _poly(rect: Rect2, tex_path: String, col := Color.WHITE) -> Polygon2D:
	var p := Polygon2D.new()
	var pts := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	p.polygon = pts
	p.color = col
	if tex_path != "" and ResourceLoader.exists(tex_path):
		p.texture = load(tex_path)
		p.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var uv := PackedVector2Array()
		for q in pts:
			uv.append(q * 2.0)          # 512 px tile = 256 game px
		p.uv = uv
	_art.add_child(p)
	return p

func _ground(ps: Node, face_on: bool) -> void:
	if not display_only:
		_poly(ps.LAWN, FLOOR_DIR + "lawn.png")
	var area: Rect2 = ps.AREA
	_poly(Rect2(area.position, Vector2(area.size.x, ps.WALL_Y - area.position.y)), FLOOR_DIR + "%s.png" % ps.floor_kind)
	_poly(ps.STAFF, FLOOR_DIR + "staff_mat.png")
	# safety edge along the staff strip
	var edge := ColorRect.new()
	edge.color = Color(0.86, 0.68, 0.12, 0.9)
	edge.position = Vector2(ps.STAFF.position.x, ps.STAFF.end.y - 3.0)
	edge.size = Vector2(ps.STAFF.size.x, 3.0)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.add_child(edge)
	if display_only:
		return                           # outside: the building's own art is the wall
	# the building wall's top (and its whole thickness while the face is edge-on)
	var y0: float = ps.WALL_Y
	var y1: float = -68.0 if face_on else 12.0
	var wall_col := Color(0.24, 0.20, 0.17)
	for seg in [[ps.LAWN.position.x, ps.DOOR_X0], [ps.DOOR_X1, ps.LAWN.end.x]]:
		var r := ColorRect.new()
		r.color = wall_col
		r.position = Vector2(float(seg[0]), y0)
		r.size = Vector2(float(seg[1]) - float(seg[0]), y1 - y0)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_art.add_child(r)
	# threshold: the patio floor runs in through the doorway (face-on, TaproomBackWall
	# draws the doorway itself, behind its door art)
	if not face_on:
		_poly(Rect2(ps.DOOR_X0, y0, ps.DOOR_X1 - ps.DOOR_X0, y1 - y0), FLOOR_DIR + "%s.png" % ps.floor_kind)

## A straight fence run a→b in room px (whole 100 px segments) with a post at each end.
func _fence_run(st: String, a: Vector2, b: Vector2, z := 0) -> void:
	var d := b - a
	var n := int(round(d.length() / 100.0))
	if n <= 0:
		return
	var step := d / float(n)
	for i in n:
		var p0 := a + step * i
		var p1 := p0 + step
		var sv := _screen_vec(step)
		var key: String
		var at: Vector2
		if absf(sv.x) >= absf(sv.y):
			key = "fence_%s_h" % st
			at = p0 if sv.x > 0.0 else p1      # h art: post on the LEFT end
		else:
			key = "fence_%s_v" % st
			at = p0 if sv.y > 0.0 else p1      # v art: post on the TOP end
		_sprite(key, at, z)
	# closing post at whichever end the segments didn't put one
	var last: Vector2 = b
	var sv_all := _screen_vec(d)
	if absf(sv_all.x) >= absf(sv_all.y):
		last = b if sv_all.x > 0.0 else a
	else:
		last = b if sv_all.y > 0.0 else a
	_sprite("fence_%s_post" % st, last, z)

func _fences(ps: Node) -> void:
	var st: String = ps.fence_style()
	var r: Rect2 = ps.AREA
	var q := _quarters()
	# draw order back → front on screen
	var far := func(): _fence_run(st, r.position, Vector2(r.end.x, r.position.y))
	var west := func(): _fence_run(st, r.position, Vector2(r.position.x, ps.WALL_Y))
	var east := func(): _fence_run(st, Vector2(r.end.x, r.position.y), Vector2(r.end.x, ps.WALL_Y))
	if q == 0:
		far.call(); west.call(); east.call()
	else:
		east.call(); far.call(); west.call()
	# low divider: staff (container side) | guests — the bar top is the middle of it
	_fence_run(st, Vector2(r.position.x, ps.DIVIDER_Y), Vector2(r.position.x + 100.0, ps.DIVIDER_Y))
	_fence_run(st, Vector2(ps.DIVIDER_GAP.y, ps.DIVIDER_Y), Vector2(r.end.x, ps.DIVIDER_Y))

func _container(ps: Node) -> void:
	var st: String = ps.bar_style()
	var view := "front" if _quarters() == 0 else "side"
	_shell = null
	if _tex("container3_%s_shell_%s" % [st, view]) == null:
		st = "rustic"                    # a style not rendered yet borrows the rustic box
	if _tex("container3_%s_shell_%s" % [st, view]) == null:
		_sprite("container_%s_%s" % [st, view], ps.CONTAINER_C)      # art not rendered yet
		return
	var floor_key := "container3_%s_floor_%s" % [st, view]
	_sprite(floor_key, ps.CONTAINER_C)
	var marks := BayMarks.new()
	marks.name = "BayMarks"
	marks.area = self
	_art.add_child(marks)
	_shell = _sprite("container3_%s_shell_%s" % [st, view], ps.CONTAINER_C)
	# the rooftop reefer on the shell art: fan spins, readout faces the camera
	var sk := "container3_%s_shell_%s" % [st, view]
	if _shell and _meta.get(sk, {}).has("fan"):
		var rf := ReeferFx.new()
		rf.name = "ReeferFx"
		rf.fan = _anchor(sk, "fan") - _anchor(sk)
		var scr := "screen" if view == "front" else "screen_x"
		rf.screen = _anchor(sk, scr) - _anchor(sk)
		_shell.add_child(rf)
	if _shell:
		_shell.modulate.a = _shell_a
	var tags := BayMarks.new()
	tags.name = "BayTags"
	tags.area = self
	tags.tags = true
	tags.z_index = 6                 # over the kegs + pallets; only shown while inside
	tags.visible = not contents_hidden()
	_art.add_child(tags)

## The reefer unit alive (user 12-08: "a refrigerator on it so players can see it keeps
## cool"): the condenser fan spins under its guard, the blue readout shows the box
## temperature and a green RUN light blinks. Child of the container SHELL sprite, so it
## draws in that render's texture pixels (fan / screen points come from the Blender meta).
class ReeferFx extends Node2D:
	var fan := Vector2.ZERO
	var screen := Vector2.ZERO
	var _a := 0.0
	var _t := 0.0
	const R := 38.0                     # blade radius, texture px (0.36 m)
	func _process(d: float) -> void:
		_a = wrapf(_a + d * 9.0, 0.0, TAU)
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_circle(fan, R, Color(0.06, 0.07, 0.08))
		for k in 5:
			var a := _a + TAU * k / 5.0
			var tip := fan + Vector2.from_angle(a) * (R - 3.0)
			var side := fan + Vector2.from_angle(a + 0.55) * (R - 7.0)
			draw_colored_polygon(PackedVector2Array([fan, tip, side]), Color(0.62, 0.66, 0.70))
		draw_circle(fan, 5.0, Color(0.30, 0.32, 0.35))
		for k in 6:                     # the guard bars stay still over the blades
			var a := PI * k / 6.0
			var v := Vector2.from_angle(a) * R
			draw_line(fan - v, fan + v, Color(0.80, 0.82, 0.84, 0.75), 1.5)
		draw_arc(fan, R, 0.0, TAU, 32, Color(0.80, 0.82, 0.84), 2.5)
		# readout: box temperature + RUN light
		var tf: float = 36.0 + 0.6 * sin(_t * 0.4)
		var s := "%d°F" % int(round(tf))
		var f := ThemeDB.fallback_font
		var col := Color(0.62, 0.92, 1.0)
		draw_rect(Rect2(screen - Vector2(19, 10), Vector2(38, 20)), Color(0.04, 0.16, 0.26))
		draw_string(f, screen + Vector2(-19, 6), s, HORIZONTAL_ALIGNMENT_CENTER, 38, 16, col)
		var on: bool = fmod(_t, 1.2) < 0.8
		draw_circle(screen + Vector2(24, -6), 3.0, Color(0.3, 1.0, 0.4) if on else Color(0.1, 0.3, 0.12))

## The bay lines + tap numbers painted on the container floor (seen when its shell
## fades — the player walked in). Reads the live bay state from PatioKegBays.
class BayMarks extends Node2D:
	var area: Node = null
	var tags := false            # false = floor lines (under kegs); true = name tags (over them)
	func _process(_d: float) -> void:
		if tags and area != null:
			visible = not area.contents_hidden()
		queue_redraw()
	func _draw() -> void:
		var ps := get_node_or_null("/root/PatioState")
		if ps == null or area == null:
			return
		var yel := Color(0.95, 0.78, 0.18, 0.85)
		if not tags:
			for k in ps.BAYS:
				draw_rect((ps.bay_rect(k) as Rect2).grow(-4.0), yel, false, 2.0)
			# walking-aisle arrows toward the door
			var wy: float = (ps.AISLE.x + ps.AISLE.y) * 0.5
			var wc := Color(1, 1, 1, 0.35)
			for x in [1890.0, 1990.0, 2090.0, 2190.0]:
				draw_line(Vector2(x - 8, wy), Vector2(x + 8, wy), wc, 2.0)
				draw_line(Vector2(x + 8, wy), Vector2(x + 3, wy - 5), wc, 2.0)
				draw_line(Vector2(x + 8, wy), Vector2(x + 3, wy + 5), wc, 2.0)
			return
		var bays = area.get_node_or_null("KegBays")
		var q: int = area._quarters()
		var f := ThemeDB.fallback_font
		for k in ps.BAYS:
			var r: Rect2 = ps.bay_rect(k)
			var info: Dictionary = bays.bay_info(k) if bays else {}
			var tap_no: int = int(info.get("tap", 0))
			var txt := ("T%d" % tap_no) if tap_no > 0 else "no tap"
			var col := yel
			if str(info.get("beer", "")) != "":
				txt += "  %s %d/%d" % [str(info["beer"]), int(info.get("left", 0)), int(info.get("kegs", 0))]
				col = Color(0.5, 1.0, 0.55)
			elif int(info.get("backup_for_tap", 0)) > 0:
				txt += "  backup for T%d" % int(info["backup_for_tap"])
				col = Color(0.55, 0.85, 1.0)
			elif tap_no > 0 and int(info.get("kegs", 0)) == 0:
				txt += "  empty"
			# turned: at the bay's walkway edge (where you stand); closed: at its door end
			var at := Vector2(r.get_center().x, r.position.y + 15.0)
			if q % 2 == 1:
				at = Vector2(r.end.x - 18.0, r.get_center().y)
			var lines: PackedStringArray = txt.split("  ", false, 1)
			var fs := 9
			var w := 0.0
			for ln in lines:
				w = maxf(w, f.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
			var hgt := 11.0 * lines.size() + 3.0
			draw_set_transform(at, -float(q) * PI * 0.5, Vector2.ONE)
			draw_rect(Rect2(-w * 0.5 - 3.0, -hgt * 0.5, w + 6.0, hgt), Color(0, 0, 0, 0.62))
			for li in lines.size():
				var lw := f.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				draw_string(f, Vector2(-lw * 0.5, -hgt * 0.5 + 10.0 + 11.0 * li), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, yel if li == 0 else col)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Shell fade: see-through while the player is in (or at the door of) the container.
var _shell: Sprite2D = null
var _shell_a := 1.0

func player_in_container() -> bool:
	var ps := _ps()
	var pm := get_node_or_null("/root/PlayerMover")
	var pl = pm.get("player") if pm else null
	if ps == null or not (pl is Node2D) or not is_instance_valid(pl):
		return false
	var lp := to_local((pl as Node2D).global_position)
	var r: Rect2 = ps.container_rect()
	r.size.x += 40.0                       # standing in the open door counts
	return r.has_point(lp)

## True while the container is solid on screen: PatioKegBays hides what's inside.
func contents_hidden() -> bool:
	return _shell != null and _shell_a > 0.55

## The container bar's counter (user 12-07: "a bar top, with seats and the serving
## space"): the indoor bar art for this style, its stools, and the serving mat with its
## brace pipes at the east end (pints poured at the container taps wait there).
const BAR_DIR := "res://assets/taproom/bar/"
var _bar_meta: Dictionary = {}

func _bar_tex(key: String) -> Texture2D:
	var p := BAR_DIR + key + ".png"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

func _bar_anchor(key: String) -> Vector2:
	if _bar_meta.is_empty():
		var f := FileAccess.open(BAR_DIR + "bar_meta.json", FileAccess.READ)
		if f:
			var m = JSON.parse_string(f.get_as_text())
			if m is Dictionary:
				_bar_meta = m
	var a = _bar_meta.get(key, {}).get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO

func _bar_sprite(key: String, at: Vector2, z: int, flip := false) -> Sprite2D:
	var tex := _bar_tex(key)
	if tex == null:
		return null
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.scale = Vector2(ART, ART)
	s.offset = -_bar_anchor(key)
	if flip:
		s.flip_h = true
		s.offset.x = _bar_anchor(key).x - tex.get_width()
	s.position = at
	s.z_index = z
	_upright(s)
	_art.add_child(s)
	return s

func _bar(ps: Node) -> void:
	var st: String = ps.bar_style()
	var q := _quarters()
	var front: Vector2 = ps.BAR_C + Vector2(0.0, 15.0)          # floor point under its front
	var key := "bar_" + st
	if q % 2 == 1 and _bar_tex(key + "_side") != null:
		key += "_side"
	_bar_sprite(key, front, 1, q == 3)
	# stools: feet a little toward the guests from the seat (TaproomBarArt.STOOL_FLOOR_DY)
	var down := Vector2.DOWN.rotated(-float(q) * PI * 0.5)
	for x in ps.bar_seat_xs():
		_bar_sprite("stool_" + st, Vector2(float(x), ps.BAR_SEAT_Y + 1.0) + down * 23.0, 0)
	# serving mat + braces (front view only — like inside, there's no side art for it)
	if q == 0:
		var mkey := "station_mat_" + st
		if _bar_tex(mkey) == null:
			mkey = "station_mat"
		var bkey := "station_brace_" + st
		if _bar_tex(bkey) == null:
			bkey = "station_brace"
		var r: float = ps.bar_right()
		for k in ps.STATION_SLOTS:
			_bar_sprite(mkey, Vector2(r - 60.0 * (k + 0.5), front.y), 2)
		for bx in [ps.station_x0() + 3.0, r - 3.0]:
			_bar_sprite(bkey, Vector2(bx, front.y), 2)

func _tables(ps: Node) -> void:
	var st: String = ps.bar_style()
	var view := "h" if absf(_screen_vec(Vector2.RIGHT).x) > 0.5 else "v"
	var umb_layer := Node2D.new()
	umb_layer.name = "Umbrellas"
	umb_layer.z_index = 4                   # over the seated guests (z 2)
	for i in ps.TABLE_SLOTS.size():
		if not ps.tables[i]:
			continue
		var c: Vector2 = ps.TABLE_SLOTS[i]
		_sprite("table_%s_%s" % [st, view], c)
		if ps.umbrellas[i]:
			var u := _sprite("umbrella_" + st, c, 0, umb_layer)
			if u:
				u.modulate.a = 0.94
				_umbrellas.append({"spr": u, "c": c})
	_art.add_child(umb_layer)

func _heaters(ps: Node) -> void:
	var fin := "black" if ps.bar_style() in ["industrial", "modern", "deco"] else "ss"
	var glow_tex := _glow_tex()
	for i in ps.HEATER_SPOTS.size():
		if not ps.heaters[i]:
			continue
		var p: Vector2 = ps.HEATER_SPOTS[i]
		var s := _sprite("heater_" + fin, p, 3)
		if s == null:
			continue
		var g := Sprite2D.new()
		g.texture = glow_tex
		g.material = CanvasItemMaterial.new()
		(g.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		g.modulate = Color(1.0, 0.55, 0.2, 0.75)
		g.position = (_anchor("heater_" + fin, "glow") - _anchor("heater_" + fin))   # in the sprite's 2x px
		g.scale = Vector2(2.2, 2.6)
		s.add_child(g)
		_glows.append(g)
	_update_glows()

func _glow_tex() -> Texture2D:
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = gr
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 32
	t.height = 32
	return t

func _update_glows() -> void:
	var gm := get_node_or_null("/root/GameManager")
	var on: bool = gm != null and gm.has_method("is_taproom_mode") and gm.is_taproom_mode()
	for g in _glows:
		if is_instance_valid(g):
			(g as CanvasItem).visible = on

func _labels(ps: Node) -> void:
	var l := Label.new()
	l.text = "STAFF ONLY"
	l.add_theme_font_size_override("font_size", 9)
	l.add_theme_color_override("font_color", Color(0.95, 0.8, 0.3, 0.9))
	l.position = Vector2(ps.DIVIDER_GAP.y + 20.0, ps.DIVIDER_Y + 4.0)
	_art.add_child(l)

## Fence + furniture collision (the player only; guests walk set routes).
func _solids(ps: Node) -> void:
	var body := StaticBody2D.new()
	body.name = "PatioSolids"
	_art.add_child(body)
	var r: Rect2 = ps.AREA
	var t := 10.0
	var rects: Array = [
		Rect2(r.position.x - t, r.position.y - t, r.size.x + 2 * t, t),            # far fence
		Rect2(r.position.x - t, r.position.y, t, ps.WALL_Y - r.position.y),        # west fence
		Rect2(r.end.x, r.position.y, t, ps.WALL_Y - r.position.y),                 # east fence
		Rect2(r.position.x, ps.DIVIDER_Y - 4.0, ps.BAR_C.x - ps.BAR_HALF - r.position.x, 8.0),
		Rect2(ps.BAR_C.x - ps.BAR_HALF, ps.BAR_C.y - 15.0, ps.BAR_HALF * 2.0, 30.0),   # the bar top
		Rect2(ps.DIVIDER_GAP.y, ps.DIVIDER_Y - 4.0, r.end.x - ps.DIVIDER_GAP.y, 8.0),
	]
	# the walk-in container: front (tap) wall, back wall, closed west end — the east
	# end is its roll-up door, open
	var cr: Rect2 = ps.container_rect()
	var w: float = ps.CT_WALL
	rects.append(Rect2(cr.position.x, cr.end.y - w, cr.size.x, w))
	rects.append(Rect2(cr.position.x, cr.position.y, cr.size.x, w))
	rects.append(Rect2(cr.position.x, cr.position.y, w, cr.size.y))
	for i in ps.TABLE_SLOTS.size():
		if ps.tables[i]:
			var c: Vector2 = ps.TABLE_SLOTS[i]
			rects.append(Rect2(c.x - 50.0, c.y - 22.0, 100.0, 44.0))
	for i in ps.HEATER_SPOTS.size():
		if ps.heaters[i]:
			rects.append(Rect2(ps.HEATER_SPOTS[i] - Vector2(12, 10), Vector2(24, 20)))
	for rr in rects:
		var cs := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = (rr as Rect2).size
		cs.shape = sh
		cs.position = (rr as Rect2).get_center()
		body.add_child(cs)
	# patio tables are real taproom tables (lights, glass spots, bussing)
	for i in ps.TABLE_SLOTS.size():
		if not ps.tables[i]:
			continue
		var tb := PatioTable.new()
		tb.name = "PatioTable%d" % (i + 1)
		tb.slot = i
		tb.position = ps.TABLE_SLOTS[i]
		_art.add_child(tb)

func _process(_d: float) -> void:
	if _shell != null and is_instance_valid(_shell):
		_shell_a = move_toward(_shell_a, 0.16 if player_in_container() else 1.0, _d * 4.0)
		_shell.modulate.a = _shell_a
		# the container's own taps fade with it (they hang over the front lane)
		var ta: float = lerpf(0.3, 1.0, clampf((_shell_a - 0.16) / 0.84, 0.0, 1.0))
		for t in get_tree().get_nodes_in_group("tap_handles"):
			if t.get("bb_container") == true and t.get_parent() == get_parent():
				(t as CanvasItem).modulate.a = ta
	if _umbrellas.is_empty() and _glows.is_empty():
		return
	var pm := get_node_or_null("/root/PlayerMover")
	var pl = pm.get("player") if pm else null
	if pl is Node2D and is_instance_valid(pl):
		var lp := to_local((pl as Node2D).global_position)
		for u in _umbrellas:
			var s: Sprite2D = u["spr"]
			if is_instance_valid(s):
				var near: bool = lp.distance_to(u["c"]) < 95.0
				s.modulate.a = move_toward(s.modulate.a, 0.4 if near else 0.94, _d * 3.0)
	_glow_t += _d
	if _glow_t > 0.5:
		_glow_t = 0.0
		_update_glows()

var _glow_t := 0.0

# ── one-time setup ───────────────────────────────────────────────────────────
## Two starter taps on the container (they're normal added taps from then on).
func _seed_taps(main: Node) -> void:
	var ps := _ps()
	var fm := get_node_or_null("/root/FixtureMover")
	if ps == null or fm == null or ps.taps_seeded:
		return
	ps.taps_seeded = true
	var room := get_parent()
	for k in [0, 1]:
		var pos: Vector2 = ps.bay_tap_pos(k)
		var taken := false
		for t in fm.added_taps:
			if Vector2(float(t["x"]), float(t["y"])).distance_to(pos) < 10.0:
				taken = true
		if taken:
			continue
		var nm := TapLayout.next_tap_name(main)
		TapLayout.TapHandleTaproom_spawn(room, pos, nm, "south")
		fm.added_taps.append({"x": pos.x, "y": pos.y, "facing": "south", "name": nm})

## Glass storage + glass sink by the container (same stock as inside).
func _make_fixtures() -> void:
	var ps := _ps()
	if ps == null:
		return
	var room := get_parent()
	if room.get_node_or_null("PatioGlassStorage") == null:
		var gs := PatioFixture.new()
		gs.name = "PatioGlassStorage"
		gs.position = ps.STORAGE_POS
		gs.facing = ps.STORAGE_FACING      # shelves turned 90° (user 12-07): back to the west fence
		room.add_child(gs)
		var art := GlassStorageArt.new()
		art.name = "StorageArt"
		gs.add_child(art)
		gs.add_solid(Vector2(180, 40))
		gs.add_interact(load("res://scripts/taproom/patio_glass_interact.gd"), Vector2(190, 44), "GLASS STORAGE", "Glasses [E]")
	if room.get_node_or_null("PatioGlassSink") == null:
		var sk := PatioFixture.new()
		sk.name = "PatioGlassSink"
		sk.position = ps.SINK_POS
		room.add_child(sk)
		sk.add_sink_art()
		sk.add_solid(Vector2(88, 36))
		sk.add_interact(load("res://scripts/taproom/patio_sink_interact.gd"), Vector2(100, 44), "GLASS SINK", "Wash glasses [E]")

## The patio door: a gap in the building's east wall (world WallRight) at the door.
func _open_building_wall(main: Node) -> void:
	var ps := _ps()
	var wr := main.get_node_or_null("World/WallRight") as Node2D
	if wr == null or ps == null or wr.has_meta("patio_door"):
		return
	wr.set_meta("patio_door", true)
	var room := get_parent() as Node2D
	var gy0: float = room.to_global(Vector2(ps.DOOR_X0, 0)).y
	var gy1: float = room.to_global(Vector2(ps.DOOR_X1, 0)).y
	var lo := minf(gy0, gy1) - wr.global_position.y
	var hi := maxf(gy0, gy1) - wr.global_position.y
	var top := -598.0
	var bot := 598.0
	for c in wr.get_children():
		if c is CollisionShape2D:
			c.queue_free()
	var vis := wr.get_node_or_null("Visual") as ColorRect
	for seg in [[top, lo], [hi, bot]]:
		var cs := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = Vector2(8, float(seg[1]) - float(seg[0]))
		cs.shape = sh
		cs.position = Vector2(0, (float(seg[0]) + float(seg[1])) * 0.5)
		wr.add_child(cs)
		if vis:
			var r := ColorRect.new()
			r.color = vis.color
			r.position = Vector2(-4, float(seg[0]))
			r.size = Vector2(8, float(seg[1]) - float(seg[0]))
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wr.add_child(r)
	if vis:
		vis.visible = false

## Kegs set down in the container's open end stay cold (BeerKeg cooler_zones check).
func _make_keg_cooler(main: Node) -> void:
	var ps := _ps()
	var world := main.get_node_or_null("World")
	if ps == null or world == null or world.get_node_or_null("PatioKegCooler") != null:
		return
	var room := get_parent() as Node2D
	var kr: Rect2 = ps.KEG_COOLER
	var a: Vector2 = room.to_global(kr.position)
	var b: Vector2 = room.to_global(kr.end)
	var wr := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
	var area := Area2D.new()
	area.name = "PatioKegCooler"
	area.position = wr.get_center()
	area.collision_layer = 0
	area.collision_mask = 0
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var sh := RectangleShape2D.new()
	sh.size = wr.size
	cs.shape = sh
	area.add_child(cs)
	area.add_to_group("cooler_zones")
	world.add_child(area)

## The "to the patio" pallet drop pad on the brewery side of the patio door (user 12-07
## #3): set a pallet of kegs down on it and PatioKegBays opens the bay picker.
class DropPad extends Node2D:
	var area: Node = null
	func _draw() -> void:
		var ps := get_node_or_null("/root/PatioState")
		if ps == null or area == null:
			return
		var r: Rect2 = ps.PATIO_DROP
		var yel := Color(0.95, 0.78, 0.18, 0.9)
		draw_rect(r, Color(0.95, 0.78, 0.18, 0.10))
		# dashed border
		var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
		for i in 4:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var n := int(a.distance_to(b) / 10.0)
			for j in n:
				if j % 2 == 0:
					draw_line(a.lerp(b, float(j) / n), a.lerp(b, float(j + 1) / n), yel, 3.0)
		var q: int = area._quarters()
		var f := ThemeDB.fallback_font
		draw_set_transform(r.get_center(), -float(q) * PI * 0.5, Vector2.ONE)
		draw_string(f, Vector2(-50, -4), "TO PATIO", HORIZONTAL_ALIGNMENT_CENTER, 100, 13, yel)
		draw_string(f, Vector2(-50, 10), "set keg pallet here", HORIZONTAL_ALIGNMENT_CENTER, 100, 8, Color(0.9, 0.9, 0.9, 0.85))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
