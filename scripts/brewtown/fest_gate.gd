# fest_gate.gd — the arch over your drive (outside.tscn) on the day YOU host a FEST.
# Walk under it to join the festival on your lot. Hidden on every other day.
class_name FestGate
extends BreweryVenue

const HALF := 135.0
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

func is_open() -> bool:
	return _arch != null

func refresh() -> void:
	var t: Dictionary = get_node("/root/FestDay").hosted_today()
	var key := str(t.get("fest", ""))
	if key == _key and (key != "") == is_open():
		return
	_key = key
	if _arch:
		_arch.queue_free()
		_arch = null
	if key == "":
		return
	_arch = _gate_arch(Vector2.ZERO, key)
	_label("⬆ To your FEST", Vector2(0, 14), 20, Color(1.0, 0.88, 0.5), _arch)

func _process(delta: float) -> void:        # the day can turn while you're out here
	_wait -= delta
	if _wait <= 0.0:
		_wait = 1.0
		refresh()

func _on_body(body: Node) -> void:
	if is_open() and body.is_in_group("player"):
		get_node("/root/FestMorning").go_home_fest()
