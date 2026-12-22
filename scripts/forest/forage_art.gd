# forage_art.gd — small top-down art for a forage spot (drawn in code).
# Herbs / yeast / potatoes: a leafy clump with the crop showing.
# Fruit patches (FruitDB, user 11-26): a TREE (trunk shadow + round canopy), a
# BUSH (bramble clump) or a low PLANT / FLOWER patch, in the fruit's colour.
# set_state(frac, blossom): frac = share of a full crop still on it (fruit dots
# thin out as you pick quarters; none out of season), blossom = white flowers
# the season before it fruits.
# Lives under the forage node's "Visual".
extends Node2D

var yield_var: String = "wild_herbs"
var seed_i: int = 0
var frac: float = 1.0
var blossom: bool = false
## wild volunteer sapling: "" (not one) / "alive" / "dead" (frost) / "dug"
var vol_state: String = ""
var _cue_t: float = 0.0
var _near := false
var _near_t: float = 0.0

func _ready() -> void:
	set_process(true)

func _process(delta: float) -> void:
	_cue_t += delta
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = randf_range(0.1, 0.2)   # spread out, so they don't all check on one frame
		var was := _near
		_near = PlantReadability.animates(self)
		if was and not _near:
			queue_redraw()   # settle back to the still look
	if _near:
		queue_redraw()

func set_volunteer(s: String) -> void:
	if s != vol_state:
		vol_state = s
		queue_redraw()

func set_state(f: float, b: bool) -> void:
	if not is_equal_approx(f, frac) or b != blossom:
		frac = f
		blossom = b
		queue_redraw()

func _rand(k: int) -> float:
	return float(abs(hash([seed_i, k])) % 1000) / 1000.0

func _draw() -> void:
	var host := get_parent()
	while host and not (host is ForageNode):
		host = host.get_parent()
	var dist := PlantReadability.dist_to_player(host as Node2D) if host is Node2D else INF
	var bounce := 0.0
	if dist <= PlantReadability.CLOSE_RANGE:
		bounce = -2.4 * (0.5 + 0.5 * sin(_cue_t * 5.0))
	draw_set_transform(Vector2(0, bounce), 0.0, Vector2.ONE)
	var fd: Dictionary = FruitDB.by_item(yield_var)
	if vol_state != "":
		_draw_sapling(fd)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		PlantReadability.draw_cues(self, dist, _cue_t, seed_i, bounce)
		return
	if not fd.is_empty() and str(fd.get("where", "")) != "legacy":
		_draw_fruit_plant(fd)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		PlantReadability.draw_cues(self, dist, _cue_t, seed_i, bounce)
		return
	draw_circle(Vector2(2, 4), 16.2, PlantReadability.OUTLINE)
	draw_circle(Vector2(2, 4), 15.0, Color(0, 0, 0, 0.22))
	var leaf := PlantReadability.pop_color(Color(0.2, 0.42, 0.16))
	for k in 6:
		var a := TAU * k / 6.0 + _rand(1)
		draw_circle(Vector2.from_angle(a) * 8.0, 8.0, leaf)
	draw_circle(Vector2.ZERO, 8.0, leaf.lightened(0.12))
	var dot := Color(0.85, 0.85, 0.5)
	var r := 3.0
	match yield_var:
		"wild_herbs": dot = Color(0.75, 0.9, 0.55)
		"foraged_fruit": dot = Color(0.55, 0.15, 0.55)
		"wild_yeast_culture": dot = Color(0.92, 0.88, 0.75); r = 3.5
		"potatoes": dot = Color(0.62, 0.48, 0.3); r = 4.5
	for k in 5:
		var a2 := TAU * _rand(10 + k)
		draw_circle(Vector2.from_angle(a2) * (3.0 + _rand(20 + k) * 8.0), r, dot)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	PlantReadability.draw_cues(self, dist, _cue_t, seed_i, bounce)

func _draw_fruit_plant(fd: Dictionary) -> void:
	var plant := str(fd.get("plant", "bush"))
	var col: Color = fd.get("color", Color.RED)
	var leaf := PlantReadability.pop_color(Color(0.19, 0.4, 0.16).lerp(Color(0.28, 0.36, 0.14), _rand(2)))
	var radius := 9.0
	var spread := 8.0
	var dots := 7
	var dot_r := 3.0
	match plant:
		"tree":
			draw_circle(Vector2(6, 10), 26.0, Color(0, 0, 0, 0.25))           # canopy shadow
			draw_rect(Rect2(-3, 8, 6, 12), Color(0.35, 0.24, 0.14))            # trunk
			radius = 13.0; spread = 13.0; dots = 12; dot_r = 3.4
			for k in 7:
				var a := TAU * k / 7.0 + _rand(1)
				draw_circle(Vector2.from_angle(a) * spread, radius, leaf.darkened(0.08 * (k % 2)))
			draw_circle(Vector2.ZERO, radius + 2.0, leaf.lightened(0.08))
		"bush":
			draw_circle(Vector2(3, 5), 18.0, Color(0, 0, 0, 0.22))
			for k in 8:
				var a := TAU * k / 8.0 + _rand(1)
				draw_circle(Vector2.from_angle(a) * 9.0, 8.5, leaf.darkened(0.06 * (k % 3)))
			draw_circle(Vector2.ZERO, 9.0, leaf.lightened(0.1))
			dots = 9
		_:   # plant / flower: low leaves
			draw_circle(Vector2(2, 3), 12.0, Color(0, 0, 0, 0.18))
			for k in 5:
				var a := TAU * k / 5.0 + _rand(1)
				var tip := Vector2.from_angle(a) * 12.0
				draw_line(Vector2.ZERO, tip, leaf.lightened(0.05), 5.0)
				draw_circle(tip, 4.0, leaf)
			if str(fd.item) == "rhubarb":
				for k in 4:
					draw_line(Vector2.ZERO, Vector2.from_angle(TAU * _rand(30 + k)) * 9.0, col, 2.5)
			radius = 6.0; spread = 7.0; dots = 6; dot_r = 2.8 if plant == "flower" else 2.6
	if blossom:
		for k in dots:
			var a := TAU * _rand(10 + k)
			var p := Vector2.from_angle(a) * (2.0 + _rand(20 + k) * spread)
			draw_circle(p, 2.4, Color(0.98, 0.95, 0.92))
			draw_circle(p, 0.9, Color(0.95, 0.85, 0.4))
		return
	var n := int(round(dots * clampf(frac, 0.0, 1.0)))
	if frac > 0.01:
		n = maxi(n, 1)
	for k in n:
		var a2 := TAU * _rand(10 + k)
		var p2 := Vector2.from_angle(a2) * (2.0 + _rand(20 + k) * spread)
		draw_circle(p2, dot_r, col)
		draw_circle(p2 + Vector2(-0.8, -0.8), dot_r * 0.35, col.lightened(0.45))

## A young wild tender plant: thin stem + a few leaves (fruit in summer);
## frost-killed = brown twigs; dug up = a hole of turned earth.
func _draw_sapling(fd: Dictionary) -> void:
	var col: Color = fd.get("color", Color.ORANGE)
	match vol_state:
		"dug":
			draw_circle(Vector2(0, 4), 9.0, Color(0.24, 0.16, 0.09))
			draw_circle(Vector2(0, 4), 6.0, Color(0.14, 0.09, 0.05))
			for k in 4:
				draw_circle(Vector2.from_angle(TAU * _rand(40 + k)) * 11.0 + Vector2(0, 4), 2.5, Color(0.3, 0.2, 0.12))
			return
		"dead":
			draw_line(Vector2(0, 10), Vector2(0, -10), Color(0.42, 0.3, 0.2), 2.0)
			for k in 4:
				var y := -8.0 + k * 4.0
				var s := -1.0 if k % 2 == 0 else 1.0
				draw_line(Vector2(0, y), Vector2(s * 8.0, y - 5.0), Color(0.45, 0.33, 0.22), 1.5)
			draw_circle(Vector2(-5, 8), 2.5, Color(0.45, 0.3, 0.15, 0.8))   # fallen brown leaf
			return
	draw_circle(Vector2(2, 8), 11.0, Color(0, 0, 0, 0.2))
	draw_line(Vector2(0, 10), Vector2(0, -6), Color(0.38, 0.27, 0.16), 2.5)
	var leaf := Color(0.28, 0.6, 0.22)
	if str(fd.get("item", "")) in ["bananas", "papayas"]:
		for k in 5:   # big paddle leaves
			var tip := Vector2.from_angle(-PI * 0.5 + (k - 2) * 0.6) * 14.0 + Vector2(0, -6)
			draw_line(Vector2(0, -6), tip, leaf, 5.0)
	else:
		for k in 7:
			draw_circle(Vector2.from_angle(TAU * k / 7.0 + _rand(1)) * 7.0 + Vector2(0, -6), 5.0, leaf.darkened(0.08 * (k % 2)))
	var n := int(round(4.0 * clampf(frac, 0.0, 1.0)))
	for k in n:
		draw_circle(Vector2.from_angle(TAU * _rand(10 + k)) * 6.0 + Vector2(0, -5), 3.0, col)
