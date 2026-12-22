# brewery_garden.gd — a brewery's beer garden: its own outdoor taproom, there every day.
# Umbrella tables in the house colour, the emblem sign at the gate, string lights, props
# that suit the place, and a few drinkers on days that aren't freezing.
#
# Local coordinates: (0,0) = the front door, y runs down to the gate at y = DEPTH.
class_name BreweryGarden
extends BreweryVenue

const DEPTH := 540.0
const LINES := ["Best garden in town.", "Same again?", "I could sit here all day.", "Is that a new one on tap?", "Cheers!", "Nice out here.",
	"My round!", "Smell that? They're mashing in.", "I walk past every day. Finally came in."]

var half_w := 420.0
var guests: Array = []
var _next := 4.0

func setup(e: Dictionary) -> void:
	entry = e
	half_w = clampf(490.0 + float(e.get("seats", 20)) * 1.6, 520.0, 720.0)

func _ready() -> void:
	_begin()
	_ground(Rect2(-half_w - 500, 12, half_w * 2.0 + 1000, DEPTH + 420.0))
	_paths([Rect2(-56, 12, 112, DEPTH + 60.0), Rect2(-half_w + 30, 300, half_w * 2.0 - 60, 84)])
	_hedge()
	_signpost(Vector2(-112, DEPTH + 6), true)
	_flag(Vector2(112, DEPTH + 6))
	_flag(Vector2(-92, 134))
	_flag(Vector2(92, 134))
	var tables: Array = []
	var cols := 2 if half_w < 710.0 else 3
	for c in cols:
		var x := 190.0 + c * ((half_w - 340.0) / maxf(1.0, cols - 1))
		tables.append([Vector2(-x, 240), "umbrella" if c % 2 == 0 else "picnic"])
		tables.append([Vector2(x, 240), "picnic" if c % 2 == 0 else "umbrella"])
	tables.append([Vector2(-half_w + 140, 490), "picnic"])
	tables.append([Vector2(half_w - 140, 490), "umbrella"])
	for t in tables:
		_prop(t[1], t[0], _accent(), Vector2(122, 56) if t[1] == "picnic" else Vector2(110, 50))
	_dressing(Vector2(230, 500))
	_prop("planter", Vector2(-half_w + 40, 80), Color.WHITE, Vector2(36, 16))
	_prop("planter", Vector2(half_w - 40, 80), Color.WHITE, Vector2(36, 16))
	for x in [-half_w + 30.0, half_w - 30.0, -230.0, 230.0]:
		_prop("pole", Vector2(x, 400), Color.WHITE, Vector2(16, 12))
	_wires([[Vector2(-half_w + 30, 272), Vector2(-230, 272)], [Vector2(-230, 272), Vector2(230, 272)], [Vector2(230, 272), Vector2(half_w - 30, 272)],
		[Vector2(-230, 272), Vector2(-40, 30)], [Vector2(230, 272), Vector2(40, 30)]])
	_light_pools([Vector2(-half_w * 0.5, 300), Vector2(half_w * 0.5, 300), Vector2(0, DEPTH - 40)], 3.0)
	if _cold():
		return
	_extras([Vector2(-245, 478)])
	if entry.get("id") == "odd_chirping":
		_extras([Vector2(half_w - 290, 470)])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var srm: Script = load("res://scripts/taproom/bar_pint_rail.gd")
	for t in tables:
		for side in [-1.0, 1.0]:
			var at: Vector2 = t[0] + Vector2(84.0 * side, -10)
			if rng.randf() < 0.3 + float(entry.get("seats", 20)) / 300.0 and guests.all(func(o): return o.position.distance_to(at) > 50.0):
				var g := _guest_node(FestTalk.new_guest(guests.size(), rng), _random_look(rng))
				g.position = at
				g.state = "drink"
				g.take_beer("the bar", "", srm._srm_to_color(rng.randf_range(3.0, 30.0)))
				g.fill = rng.randf_range(0.3, 1.0)
				g.face(Vector2(-side, 0))
				guests.append(g)

## A clipped hedge round the garden, open at the gate.
func _hedge() -> void:
	var h := Node2D.new()
	h.z_index = -14
	add_child(h)
	var snow := _cold()
	h.draw.connect(func():
		var green := Color("#4d6b35") if not snow else Color("#5f7355")
		for r in [Rect2(-half_w - 14, 14, 28, DEPTH), Rect2(half_w - 14, 14, 28, DEPTH), Rect2(-half_w - 14, DEPTH, half_w - 160, 28), Rect2(174, DEPTH, half_w - 160, 28)]:
			h.draw_rect(Rect2(r.position + Vector2(5, 7), r.size), Color(0, 0, 0, 0.22))
			h.draw_rect(r, green.darkened(0.25))
			h.draw_rect(Rect2(r.position, r.size - Vector2(0, 8)), green)
			var rng := RandomNumberGenerator.new()
			rng.seed = int(r.position.x) + 7
			for i in int(r.size.x * r.size.y / 90.0):
				h.draw_circle(r.position + Vector2(rng.randf() * r.size.x, rng.randf() * (r.size.y - 9.0)), rng.randf_range(2.0, 4.0),
					Color("#eef2f4") if snow and rng.randf() < 0.6 else green.lightened(rng.randf_range(0.0, 0.22))))
	_block(Rect2(-half_w - 14, 0, 28, DEPTH + 20))
	_block(Rect2(half_w - 14, 0, 28, DEPTH + 20))
	_block(Rect2(-half_w, DEPTH, half_w - 160, 28))
	_block(Rect2(160, DEPTH, half_w - 160, 28))
	_block(Rect2(-half_w, -8, half_w - 55, 16))
	_block(Rect2(55, -8, half_w - 55, 16))

func _process(delta: float) -> void:
	_update_lights()
	for g in guests:
		g.sip(delta / 60.0)
		if g.fill <= 0.0:
			g.fill = 1.0
	_next -= delta
	if _next <= 0.0 and not guests.is_empty():
		_next = randf_range(3.0, 7.0)
		guests[randi() % guests.size()].say(FestTalk.pick(LINES))
