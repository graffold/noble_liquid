# trail_stop.gd — an off-grid spot along a trail (TrailState.SPOTS[spot]).
# Empty: a quiet spot where you could hide a solar fridge. Set up: the fridge,
# stump seats, trash cans, any litter on the ground, and the ranger's note once
# he knows about it. Walk up + E: set it up / do the rounds / add a trash can.
extends ForestMenuNode

var spot: String = "farm_creek"

func _ready() -> void:
	prompt = Trails.spot_name(spot)
	zone_size = Vector2(130, 110)
	super._ready()

func _title() -> String:
	return Trails.spot_name(spot)

func _subtitle() -> String:
	var sp: Dictionary = Trails.SPOTS[spot]
	var hid := "right by the trail — easy to find" if float(sp.exposure) >= 0.9 else "tucked off the trail — harder to find"
	return "%s · %s" % [Trails.trail_name(str(sp.trail)), hid]

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	var carried: int = ts.carried_cans()
	if not ts.stops.has(spot):
		body.add_child(_lbl("Hide a solar glass-door fridge here with a few stump seats. Beer's free — hikers leave money in the jar if they want. Cans only.", 13, Color(0.85, 0.8, 0.7)))
		var why: String = ts.setup_block_reason(spot)
		body.add_child(_btn("Set it up ($%d fridge + %d oak logs for stumps)" % [int(Trails.FRIDGE_PRICE), Trails.STUMP_SEATS],
				func(): _do(ts.setup_offgrid(spot), "Fridge hidden. Bring cans out to stock it."), why != ""))
		if why != "":
			body.add_child(_lbl(why, 11, Color(0.9, 0.55, 0.45)))
		if ts.setup_block_reason(spot, true) == "":
			body.add_child(_btn("Set it up with the solar fridge you made (+ %d oak logs)" % Trails.STUMP_SEATS,
					func(): _do(ts.setup_offgrid(spot, true), "Fridge hidden. Bring cans out to stock it.")))
		return
	var s: Dictionary = ts.stop(spot)
	var fridge: int = ts.fridge_cans(spot)
	var lines: Array = [
		"Fridge: %d / %d cans%s" % [fridge, Trails.FRIDGE_CANS, "  (running warm — cloudy days)" if bool(s.warm) else ""],
		"Cash jar: about $%d" % int(round(float(s.cash))),
		"Trash cans: %d (%d / %d full)" % [int(s.trash_cans), int(s.trash), int(s.trash_cans) * Trails.TRASH_CAN_HOLDS],
		"Cans on the ground: %d" % int(s.litter),
		"Yesterday: %d cans taken%s" % [int(s.last_served), (", %d hikers found it empty" % int(s.last_missed)) if int(s.last_missed) > 0 else ""],
	]
	body.add_child(_lbl("\n".join(lines), 13, Color(0.85, 0.8, 0.7)))
	if bool(s.ranger_known):
		body.add_child(_lbl("A ranger's note is tucked on the fridge: \"Keep it tidy.\" He checks in now and then.", 12, Color(0.95, 0.8, 0.5)))
	body.add_child(_btn("Do the rounds (restock %d cans you're carrying · jar · trash · litter · %d min)" % [mini(carried, Trails.FRIDGE_CANS - fridge), int(Trails.ROUNDS_MINUTES)],
			func():
				var r: Dictionary = ts.do_rounds(spot)
				_do("", HiddenTaproomStop.rounds_text(r))))
	if carried <= 0:
		body.add_child(_lbl("You're not carrying any cans — pack cases on the brewery computer (Trails tab).", 11, Color(0.75, 0.7, 0.6)))
	body.add_child(_btn("Add a trash can ($%d)" % int(Trails.TRASH_CAN_PRICE),
			func(): _do(ts.add_trash_can(spot), "Trash can set out."), int(s.trash_cans) >= Trails.MAX_TRASH_CANS))
	body.add_child(_btn("Take it down", func(): ts.take_down(spot); _do("", "Taken down.")))

func _draw() -> void:
	var ts = _ts()
	var s: Dictionary = ts.stop(spot) if ts else {}
	draw_texture_rect(HiddenTaproomSpot._earth(), Rect2(-80, -62, 160, 130), false)   # worn clearing
	if s.is_empty():
		ForestGround.art_load()
		var k := 0
		for v in [Vector2(-20, 8), Vector2(18, -6), Vector2(4, 22)]:     # a few rocks
			ForestGround._sprite(self, "rock_s_%d" % k, v)
			k += 1
		return
	# fridge
	var warm: bool = bool(s.get("warm", false))
	draw_rect(Rect2(-18, -52, 36, 54), Color(0.85, 0.86, 0.88))
	draw_rect(Rect2(-14, -48, 28, 44), Color(1.0, 0.75, 0.45, 0.8) if warm else Color(0.6, 0.85, 1.0, 0.85))
	var places := TaproomProps.beer_places(s.fridge, Trails.FRIDGE_CANS, 12)
	for i in places.size():
		var c := TaproomProps.beer_colors(places[i], s.fridge[places[i]])
		var at := Vector2(-11 + (i % 4) * 6, -44 + int(i / 4.0) * 13)
		draw_rect(Rect2(at, Vector2(4, 9)), c.body)
		draw_rect(Rect2(at, Vector2(4, 2)), c.lid)
	draw_rect(Rect2(-20, -60, 40, 6), Color(0.15, 0.2, 0.35))             # solar panel
	if bool(s.get("ranger_known", false)):
		draw_rect(Rect2(6, -40, 9, 11), Color(0.98, 0.92, 0.6))            # ranger's note
	# stump seats
	for v in [Vector2(-42, 26), Vector2(0, 38), Vector2(42, 24)]:
		draw_circle(v, 11.0, Color(0.45, 0.3, 0.16))
		draw_circle(v, 7.0, Color(0.62, 0.46, 0.28))
	# trash cans
	for i in int(s.get("trash_cans", 0)):
		var p := Vector2(34 + i * 15, -30)
		draw_rect(Rect2(p.x, p.y, 12, 18), Color(0.2, 0.42, 0.25))
		if ts.trash_room(spot) <= 0:
			draw_circle(p + Vector2(6, -2), 5.0, Color(0.7, 0.7, 0.72))    # overflowing
	# litter
	var r := RandomNumberGenerator.new()
	r.seed = hash(spot)
	for i in mini(int(s.get("litter", 0)), 30):
		var lp := Vector2(r.randf_range(-60, 60), r.randf_range(-20, 55))
		draw_rect(Rect2(lp.x, lp.y, 6, 4), Color(0.78, 0.78, 0.8))
