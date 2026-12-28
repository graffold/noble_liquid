# moonshine_drop.gd — the hollow stump by the road out where Hollis picks up jars overnight
# (Area2D, spawned by forest_scene_controller.gd at MoonshineState.DROP_POS). Built on his menu.
#
# Just a stump until he trusts you. Any day: leave up to DROP_MAX jars, and the money's here in the
# morning. It pays better than he does in person, but the trip gets you noticed.
extends "res://scripts/forest/moonshine_buyer.gd"

const ART := "res://assets/forest/stills/%s.png"

var _pics: Dictionary = {}               # kept, or a drawn picture goes white once it's let go

func _group() -> String:
	return "moonshine_drop"

func _title() -> String:
	return "The hollow stump"

func _prompt() -> String:
	return "Check the hollow stump"

func _line() -> String:
	return "Hollis empties it overnight and leaves the money."

func is_here() -> bool:
	var ms = _ms()
	return ms != null and ms.hollis_trusts()

## The stump's always there; you can only use it once he's told you about it.
func _sync() -> void:
	monitoring = is_here()

func _ready() -> void:
	super()
	var ms = _ms()
	if ms:
		ms.changed.connect(func():
			_sync()
			queue_redraw())

func _process(_d: float) -> void:
	pass

func _draw() -> void:
	var ms = _ms()
	var what := "stump"
	if ms and not ms.drop.is_empty():
		what = "stump_jars"
	elif ms and ms.drop_cash > 0.0:
		what = "stump_cash"
	var tex: Texture2D = _pics.get_or_add(what, load(ART % what))
	draw_texture_rect(tex, Rect2(tex.get_size() * -0.25, tex.get_size() * 0.5), false)

func interact_from_manager() -> void:
	var ms = _ms()
	var got: float = ms.take_drop_cash() if is_here() else 0.0
	super()
	if got > 0.0 and _msg:
		_msg.text = "There's $%d in the coffee tin." % int(got)

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var ms = _ms()
	var room: int = ms.drop_room()
	if not ms.drop.is_empty():
		_body.add_child(_lbl("%d jars waiting. $%d by morning." % [int(ms.drop.n), int(ms.drop.pay)], 14, Color(0.95, 0.8, 0.5)))
	else:
		_body.add_child(_lbl("Leaving jars adds %d suspicion%s." % [int(ms.drop_suspicion()),
				"" if ms.is_night() else ", or %d after dark" % int(Moonshine.SUS_DROP_NIGHT)], 12, Color(1.0, 0.75, 0.55)))
	_body.add_child(_lbl("Room for %d more jar%s." % [room, "" if room == 1 else "s"], 12, Color(0.7, 0.7, 0.65)))
	var entries: Array = ms.jar_entries()
	for e in entries:
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		var l := Label.new()
		l.text = "%s %d★ × %d   ($%d each)" % [e.name, int(e.star), int(e.n), int(ms.drop_price(int(e.star), str(e.style)))]
		l.custom_minimum_size = Vector2(250, 0)
		h.add_child(l)
		for n in [1, int(e.n)]:
			var b := Button.new()
			b.text = "Leave 1" if n == 1 else "Leave all"
			b.disabled = room <= 0
			b.pressed.connect(func():
				_msg.text = ms.leave_jars(str(e.style), int(e.star), n)
				_refresh())
			h.add_child(b)
			if int(e.n) == 1:
				break
		_body.add_child(h)
	if entries.is_empty():
		_body.add_child(_lbl("You've got no jars on you.", 13, Color(0.8, 0.75, 0.65)))
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)
