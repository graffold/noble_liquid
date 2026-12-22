# fest_gate.gd — the arch over your drive (outside.tscn) on the day YOU host a FEST.
# Walk under it to join the festival on your lot. Hidden on every other day.
class_name FestGate
extends BreweryVenue

const HALF := 135.0
@export var indoors := false      # the one inside your brewery: only up when the FEST is in your taproom
var _arch: Node2D = null
var _key := ""
var _wait := 0.0

func _ready() -> void:
	z_index = 7                    # you walk in under it
	entry = HomeBrewery.entry()
	_begin()
	var area := Area2D.new()
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(HALF * 2.0 - 30.0, 26.0)
	cs.shape = rs
	area.add_child(cs)
	area.position = Vector2(0, -8)
	area.body_entered.connect(_on_body)
	add_child(area)
	refresh()

## Inside the brewery: the arch into your taproom, where the tables were.
static func ensure_indoors(main: Node) -> void:
	var g := FestGate.new()
	g.name = "FestGateIndoors"
	g.indoors = true
	g.position = Vector2(1330, 640)
	main.get_node("World").add_child(g)

func is_open() -> bool:
	return _arch != null

func refresh() -> void:
	var t: Dictionary = get_node("/root/FestDay").hosted_today()
	var key := str(t.get("fest", ""))
	if indoors and not get_node("/root/FestDay").in_your_taproom():
		key = ""
	if not indoors and key != "":                 # keep clear of rooms built out over the drive
		position.y = maxf(900.0, FestVenues.front_y() + 170.0)
	if key == _key and (key != "") == is_open():
		return
	_key = key
	if _arch:
		_arch.queue_free()
		_arch = null
	if indoors:
		_clear_tables(key != "")
	if key == "":
		return
	_arch = _gate_arch(Vector2.ZERO, key)
	_label("⬆ To your FEST", Vector2(0, 14), 20, Color(1.0, 0.88, 0.5), _arch)

## Tables and chairs are put away for the day, and come back tomorrow.
func _clear_tables(away: bool) -> void:
	var room := get_node_or_null("../Taproom")
	if room == null:
		return
	for n in room.get_children():
		if n is StaticBody2D and String(n.name).begins_with("Table"):
			n.visible = not away
			for c in n.get_children():
				if c is CollisionShape2D:
					c.set_deferred("disabled", away)
		elif String(n.name).begins_with("TableSlot") or n.name == "SeatingTitle":
			n.visible = not away
	var art := room.find_child("TaproomBarArt", true, false)
	if art == null:
		art = get_tree().current_scene.find_child("TaproomBarArt", true, false) if get_tree().current_scene else null
	if art and art.has_method("show_tables"):
		art.show_tables(not away)

func _process(delta: float) -> void:        # the day can turn while you're out here
	_wait -= delta
	if _wait <= 0.0:
		_wait = 1.0
		refresh()

func _on_body(body: Node) -> void:
	if is_open() and body.is_in_group("player"):
		get_node("/root/FestMorning").go_home_fest()
