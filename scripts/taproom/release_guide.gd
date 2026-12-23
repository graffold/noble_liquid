# release_guide.gd — a staff member showing the people in line around. They stroll
# down the line beside the belts, table to tail, telling the brewery's story; each
# person they pass waits happier (once). Then a breather, and round again.
extends Node2D
class_name ReleaseGuide

const SPEED := 70.0
const REST := 15.0
const LINES := ["Welcome to the brewery!", "This is where it all happens.", "We started with one tank…",
	"Smell that? Fresh malt.", "Ask me anything!"]

var day: ReleaseDay = null
var emp: Employee = null
var guide_name := ""
var d := 0.0
var _rest := 2.0
var _out := false
var _say: Label = null

## `emp` is an Employee; they look the same every time.
func setup(e: Employee) -> void:
	emp = e
	guide_name = emp.employee_name
	z_index = 2
	add_child(body_for(emp))
	_say = name_tag(guide_name)
	add_child(_say)

## What a member of staff looks like: the same every time (StaffBartender uses it too).
static func body_for(emp: Employee) -> Node2D:
	var rng := RandomNumberGenerator.new()
	rng.seed = emp.id.hash()
	var look := CharacterAppearance.new()
	var hair: Array = CharacterBuilder.hair_ids()
	if not hair.is_empty():
		look.hairstyle = str(hair[rng.randi() % hair.size()])
	look.hair_color = Color.from_hsv(rng.randf_range(0.03, 0.12), rng.randf_range(0.2, 0.7), rng.randf_range(0.2, 0.8))
	look.shirt_color = Color.from_hsv(rng.randf(), 0.45, 0.6)
	var frames := BrewerLookFrames.build(look)
	var spr := AnimatedSprite2D.new()
	if frames != null and not frames.get_animation_names().is_empty():
		spr.sprite_frames = frames
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.offset = CharacterBuilder.SPRITE_OFFSET
		spr.scale = Vector2(2, 2)
		spr.play(&"idle_s")
	return spr

static func name_tag(who: String) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(160, 14)
	l.position = Vector2(-80, -58)
	l.text = who
	return l

func _process(delta: float) -> void:
	if day == null or not is_instance_valid(day) or not day.selling:
		queue_free()
		return
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		rotation = float(tv.angle)
	if _rest > 0.0:
		_rest -= delta
		if _rest <= 0.0:
			d = 0.0
			_say.text = str(LINES.pick_random())
	elif not day.line.is_empty():
		d += SPEED * delta
		for g in day.line:
			if absf(g.line_d - d) < 24.0:
				g.boost("tour", ReleaseDay.TOUR_BOOST)
		if d > float(day.line[day.line.size() - 1].line_d) + 10.0:
			_rest = REST
			_say.text = guide_name
	var to: Vector2 = day.table.queue.beside(d)
	# Keep pace, but walk over (don't jump) when the belts move.
	global_position = to if not _out else global_position.move_toward(to, SPEED * 4.0 * delta)
	_out = true
