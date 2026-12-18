# forest_birds.gd — flocks of birds on the forest floor (living forest, step 2, 12-02).
#
# Little flocks of finches and jays sit about the open ground. Anyone walking close
# puts them up — they burst into the air away from whoever it was, then drift
# back a while later. That cuts both ways:
#   • a HIKER putting birds up near you is a warning: someone's coming that way;
#   • YOU putting birds up over the still's hollow tells anyone watching that
#     someone's down there (a little MoonshineState suspicion, once a day).
# Creep through tall grass or brambles and you can get much closer first.
# Art: Blender sprites (art work/forest trees 3d/build_forest_trees.py: bird_*),
# packaging-line house look.
class_name ForestBirds
extends Node2D

const FLOCKS := 36
const MIN_GAP := 420.0            # flocks this far apart at least
const TREE_GAP := 150.0           # … and out from under the tree crowns
const FLUSH_R := 150.0            # someone this close → up they go
const COVER_FLUSH_R := 80.0       # … unless you're creeping through tall grass / brambles
const WARN_R := 1100.0            # a hiker flushing birds this near you → a warning
const WARN_MIN_DIST := 260.0      # (not when the hiker's right on top of you anyway)
const WARN_COOLDOWN := 25.0       # seconds between warnings
const RETURN_SEC := 45.0          # flushed birds come back after this
const FLY_SEC := 2.4
const STILL_R := 650.0
const SUS_BIRDS := 1.0
const TEX_DIR := "res://assets/forest/trees/"

var flocks: Array = []            # {pos, kind, birds: [{off, face, ph}], state, t, away: Vector2, by_player}
var _sky: Node2D                  # flying birds draw on top of everything
var _warn_t: float = 0.0
var _sus_day: int = -1
var _tick: float = 0.0
var warnings: int = 0             # (tests) warnings given this visit
var flushed_by_player: int = 0

func setup(world: Node2D, seed_v: int) -> void:
	name = "ForestBirds"
	z_index = -1
	_sky = Node2D.new()
	_sky.name = "BirdSky"
	_sky.z_as_relative = false
	_sky.z_index = 40
	add_child(_sky)
	_sky.draw.connect(_draw_sky)
	TreeArt.art_load()
	var trunks: Array = []   # keep flocks out from under the canopies, where you'd never see them
	for n in world.get_children():
		if n is TreeNode:
			trunks.append((n as Node2D).position)
	_place(seed_v, trunks)
	world.add_child(self)

## Deterministic flock spots on open ground (not water, not special spots).
func _place(seed_v: int, trunks: Array = []) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 4417
	ForestGround.ensure_built()
	var tries := 0
	var spots: Array = []
	var near_still := Moonshine.STILL_POS + Vector2(-260, -170)
	spots.append(near_still)   # always some over the still's hollow
	while spots.size() < FLOCKS and tries < 3000:
		tries += 1
		var p := Vector2(rng.randf_range(200, 9500), rng.randf_range(200, 5700))
		var g: int = ForestGround.ground_at(p, false)
		if g == ForestGround.G.THICKET or g == ForestGround.G.MUD or ForestGround.is_special(p) or ForestGround.water_near(p, 90.0):
			continue
		var ok := true
		for q in trunks:
			if (q as Vector2).distance_to(p) < TREE_GAP:
				ok = false
				break
		for q in spots:
			if (q as Vector2).distance_to(p) < MIN_GAP:
				ok = false
				break
		if ok:
			spots.append(p)
	for p in spots:
		var kind: String = "jay" if rng.randf() < 0.35 else "finch"
		var birds: Array = []
		for i in rng.randi_range(4, 7):
			birds.append({"off": Vector2(rng.randf_range(-34, 34), rng.randf_range(-20, 20)),
					"face": 1.0 if rng.randf() < 0.5 else -1.0, "ph": rng.randf() * TAU,
					"spread": Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.5, 0.2))})
		flocks.append({"pos": p, "kind": kind, "birds": birds, "state": 0, "t": 0.0, "away": Vector2.UP, "by_player": false})

func _process(delta: float) -> void:
	_warn_t = maxf(_warn_t - delta, 0.0)
	for f in flocks:
		if int(f.state) == 1:
			f.t = float(f.t) + delta
			if float(f.t) > RETURN_SEC:
				f.state = 0
				f.t = 0.0
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.1
		_check_flush()
	queue_redraw()
	_sky.queue_redraw()

func _player() -> Node2D:
	var w := get_parent()
	return w.get_node_or_null("Player") as Node2D if w else null

func _check_flush() -> void:
	var pl := _player()
	var pp: Vector2 = pl.global_position if pl else Vector2.INF
	var pr := FLUSH_R
	if pl:
		var g: int = ForestGround.ground_at(pp)
		if g == ForestGround.G.TALL or g == ForestGround.G.THICKET:
			pr = COVER_FLUSH_R
	var hikers: Array = []
	for n in get_parent().get_children():
		if str(n.name).begins_with("Hiker_") and n is Node2D:
			hikers.append((n as Node2D).global_position)
	for f in flocks:
		if int(f.state) != 0:
			continue
		var fp: Vector2 = f.pos
		if pl and fp.distance_to(pp) < pr:
			flush(f, pp, true)
			continue
		for hp in hikers:
			if fp.distance_to(hp) < FLUSH_R:
				flush(f, hp, false)
				break

## Up they go, away from `from`.
func flush(f: Dictionary, from: Vector2, by_player: bool) -> void:
	f.state = 1
	f.t = 0.0
	var away: Vector2 = ((f.pos as Vector2) - from)
	f.away = away.normalized() if away.length() > 1.0 else Vector2.UP
	f.by_player = by_player
	var gm = get_node_or_null("/root/GameManager")
	var pl := _player()
	if by_player:
		flushed_by_player += 1
		if (f.pos as Vector2).distance_to(Moonshine.STILL_POS) < STILL_R:
			var ms = get_node_or_null("/root/MoonshineState")
			var tm = get_node_or_null("/root/TimeManager")
			var today: int = tm.total_day_count() if tm else 0
			if ms and ms.has_method("add_suspicion") and today != _sus_day:
				_sus_day = today
				ms.add_suspicion(SUS_BIRDS, "birds went up over the hollow")
				if gm:
					gm.show_toast("You put the birds up over the hollow. Anyone on the trail saw that.", 3.0)
	elif pl:
		var d: float = (f.pos as Vector2).distance_to(pl.global_position)
		if d < WARN_R and d > WARN_MIN_DIST and _warn_t <= 0.0:
			_warn_t = WARN_COOLDOWN
			warnings += 1
			if gm:
				gm.show_toast("Birds just went up to the %s. Someone's coming." % _dir_word((f.pos as Vector2) - pl.global_position), 3.0)

static func _dir_word(v: Vector2) -> String:
	var words := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var a := fposmod(v.angle(), TAU)
	return words[int(round(a / (TAU / 8.0))) % 8]

func _tex(key: String) -> Texture2D:
	return TreeArt._tex.get(key)

func _bird(ci: CanvasItem, key: String, at: Vector2, face: float, alpha: float = 1.0, s: float = 1.0) -> void:
	var t := _tex(key)
	if t == null:
		ci.draw_circle(at + Vector2(0, -5), 4.0 * s, Color(0.35, 0.25, 0.15, alpha))   # fallback dot
		return
	var m: Dictionary = TreeArt._meta[key]
	var an: Array = m.anchor
	var k := 0.5 * s
	var size := Vector2(float(m.w), float(m.h)) * k
	var ofs := Vector2(float(an[0]), float(an[1])) * k
	if face < 0.0:
		ci.draw_set_transform(at, 0.0, Vector2(-1, 1))
		ci.draw_texture_rect(t, Rect2(-ofs, size), false, Color(1, 1, 1, alpha))
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		ci.draw_texture_rect(t, Rect2(at - ofs, size), false, Color(1, 1, 1, alpha))

func _draw() -> void:   # perched birds, pecking about
	var now := Time.get_ticks_msec() / 1000.0
	for f in flocks:
		if int(f.state) == 1:
			var back: float = float(f.t) - (RETURN_SEC - 2.0)
			if back < 0.0:
				continue
		for b in f.birds:
			var hop := absf(sin(now * 2.2 + float(b.ph))) * 2.0 if fmod(now + float(b.ph), 3.0) < 0.6 else 0.0
			var a := 1.0
			if int(f.state) == 1:
				a = clampf((float(f.t) - (RETURN_SEC - 2.0)) / 2.0, 0.0, 1.0)
			_bird(self, "bird_%s_sit" % str(f.kind), (f.pos as Vector2) + (b.off as Vector2) + Vector2(0, -hop), float(b.face), a)

func _draw_sky() -> void:   # flushed birds, flying off
	var now := Time.get_ticks_msec() / 1000.0
	for f in flocks:
		if int(f.state) != 1 or float(f.t) > FLY_SEC:
			continue
		var t: float = f.t
		var away: Vector2 = f.away
		for b in f.birds:
			var dir := (away + (b.spread as Vector2)).normalized()
			var p: Vector2 = (f.pos as Vector2) + (b.off as Vector2) + dir * (220.0 * t + 60.0 * t * t) + Vector2(0, -70.0 * t)
			var frame := "up" if fmod(now * 11.0 + float(b.ph), 2.0) < 1.0 else "down"
			var a := clampf(1.0 - (t - FLY_SEC * 0.6) / (FLY_SEC * 0.4), 0.0, 1.0)
			_bird(_sky, "bird_%s_%s" % [str(f.kind), frame], p, 1.0 if dir.x >= 0.0 else -1.0, a, 1.0 + t * 0.25)
