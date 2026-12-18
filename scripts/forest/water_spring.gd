# water_spring.gd — a spring found along a trail (TrailState.SPRINGS[water]).
# Walk up + E: what water it is; lay a pipe back to the brewery's Water Station
# (WaterState.connect_source()); then put a PUMP on it (battery or solar) —
# the pump has to be running when the Water Station fills from this water.
# Battery pumps: switch on/off here (or on the computer's timer), swap a flat
# battery. Solar pumps run themselves off their battery bank.
extends ForestMenuNode

var water: String = "round"
## (12-02) This spring is the cave's underground copy of a forest water
## (CaveState.FOREST_SPRINGS): piping goes up through the cave, and no solar
## pump (no sun underground).
var in_cave: bool = false
var _art: WaterSourceArt = null
var _blink: float = 0.0

func _ready() -> void:
	prompt = str(Trails.SPRINGS[water].name)
	zone_size = Vector2(150, 100)
	super._ready()
	_art = WaterSourceArt.new()
	_art.water = water
	_art.underground = in_cave
	add_child(_art)
	var ts = _ts()
	if ts:
		ts.changed.connect(_sync_art)
	_sync_art()

func _sync_art() -> void:
	var ts = _ts()
	if _art and ts:
		_art.piped = bool(ts.piped.get(water, false))
	queue_redraw()

func _process(delta: float) -> void:
	_blink += delta
	if fmod(_blink, 1.0) < delta:
		queue_redraw()   # pump light + battery drain refresh about once a second

func _title() -> String:
	return str(Trails.SPRINGS[water].name)

func _subtitle() -> String:
	return "%s — %s" % [Waters.water_name(water), str(Waters.TYPES[water].blurb)]

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	var sp: Dictionary = Trails.SPRINGS[water]
	var fst = get_node_or_null("/root/ForestState")
	if fst and fst.has_method("spring_cloudy_reason"):
		var cloudy: String = fst.spring_cloudy_reason(water)
		if cloudy != "":
			body.add_child(_lbl(cloudy + " Too many trees came down upstream. Leave the slopes to grow back.", 13, Color(0.85, 0.7, 0.45)))
	if not bool(ts.piped.get(water, false)):
		body.add_child(_lbl("Lay a pipe back to the brewery, then put a pump on it, and this water joins the Water Station's manifold.", 13, Color(0.85, 0.8, 0.7)))
		var why: String
		if in_cave:   # (12-02) the same water, underground: pipe it up through the cave
			var cp: Dictionary = Trails.CAVE_PIPE[water]
			why = ts.cave_pipe_block_reason(water)
			body.add_child(_btn("Lay the pipe up through the cave (%d ft of pipe · %d h)" % [int(cp.pipe), int(float(cp.minutes) / 60.0)],
					func(): _do(ts.lay_cave_pipe(water), "Piped up to the brewery. Now it needs a pump."), why != ""))
			if why != "":
				body.add_child(_lbl(why, 11, Color(0.9, 0.55, 0.45)))
			return
		why = ts.pipe_block_reason(water)
		body.add_child(_btn("Lay the pipe (%d ft of pipe · %d h)" % [int(sp.pipe), int(float(sp.minutes) / 60.0)],
				func(): _do(ts.lay_pipe(water), "Piped back to the brewery. Now it needs a pump."), why != ""))
		if why != "":
			body.add_child(_lbl(why, 11, Color(0.9, 0.55, 0.45)))
		return
	body.add_child(_lbl("✓ Piped to the brewery.", 13, Color(0.6, 0.9, 0.6)))
	if not ts.pumps.has(water):
		body.add_child(_lbl("It needs a pump to push the water there. The pump has to be running whenever the Water Station fills from this spring.", 12, Color(0.85, 0.8, 0.7)))
		for kind in (["battery"] if in_cave else ["battery", "solar"]):
			var k: String = kind
			var why2: String = ts.pump_block_reason(water, k)
			var desc: String = "drains its battery while on — switch it off when you're done" if k == "battery" \
					else "panel charges its bank daily, always ready, can charge spare batteries"
			var price_txt: String = ("free — pump kit (%d left)" % ts.pump_kits()) if (k == "battery" and ts.pump_kits() > 0) else "$%d" % int(Trails.PUMPS[k].price)
			body.add_child(_btn("%s — %s (%s)" % [Trails.PUMPS[k].name, price_txt, desc],
					func(): _do(ts.install_pump(water, k), "Pump installed."), why2 != ""))
		return
	var p: Dictionary = ts.pump(water)
	body.add_child(_lbl("Pump: " + ts.pump_status_text(water), 14, Color(0.9, 0.85, 0.7)))
	if str(p.kind) == "battery":
		var running: bool = ts.pump_running(water)
		body.add_child(_btn("Turn the pump OFF" if running and not bool(p.scheduled) else "Turn the pump ON",
				func(): _do(ts.set_pump_on(water, not (running and not bool(p.scheduled))), "Done."), bool(p.scheduled)))
		if bool(p.scheduled):
			body.add_child(_lbl("It's on the timer — change that on the brewery computer (Trails tab).", 11, Color(0.75, 0.72, 0.62)))
		var donor_note: String = "free from your solar bank" if ts._solar_donor() != "" else "$%d" % int(Trails.SWAP_PRICE)
		body.add_child(_btn("Swap in a charged battery (%s · %d min)" % [donor_note, int(Trails.SWAP_MINUTES)],
				func(): _do("", ts.swap_battery(water)), float(p.charge) >= 99.0))
		if not ts.has_timer:
			body.add_child(_lbl("Tip: the Pump Timer upgrade (brewery computer) switches it on and off for you.", 11, Color(0.7, 0.68, 0.6)))
	else:
		body.add_child(_lbl("Runs by itself whenever the Water Station fills. The panel tops the bank up every day — less on rainy days.", 12, Color(0.75, 0.72, 0.62)))

func _draw() -> void:
	var ts = _ts()
	if ts == null or not ts.pumps.has(water):
		return
	var p: Dictionary = ts.pump(water)
	var base := Vector2(-96, 8)
	var running: bool = ts.pump_running(water)
	var ch: float = ts.pump_charge(water) / 100.0
	draw_line(base + Vector2(18, 0), Vector2(-48, 4), Color(0.6, 0.62, 0.66), 4.0)   # intake hose into the water
	draw_rect(Rect2(base + Vector2(-14, -12), Vector2(30, 22)), Color(0.25, 0.42, 0.62))   # pump body
	draw_circle(base + Vector2(1, -1), 7.0, Color(0.55, 0.58, 0.62))
	var lit := running and fmod(_blink, 1.0) < 0.6
	draw_circle(base + Vector2(11, -8), 3.0, Color(0.3, 1.0, 0.4) if lit else (Color(0.25, 0.4, 0.28) if ch > 0.0 else Color(0.9, 0.2, 0.15)))
	if str(p.kind) == "solar":
		var pan := base + Vector2(-34, -52)
		draw_colored_polygon(PackedVector2Array([pan, pan + Vector2(46, -6), pan + Vector2(52, 22), pan + Vector2(6, 28)]), Color(0.12, 0.2, 0.42))
		for k in 3:
			draw_line(pan + Vector2(15 + k * 12, -2 - k * 1.5), pan + Vector2(19 + k * 12, 26 - k * 1.5), Color(0.5, 0.6, 0.8), 1.0)
		draw_line(pan + Vector2(3, 14), pan + Vector2(49, 8), Color(0.5, 0.6, 0.8), 1.0)
		draw_line(pan + Vector2(26, 25), base + Vector2(0, -12), Color(0.4, 0.4, 0.42), 2.0)   # post
		draw_rect(Rect2(base + Vector2(-34, -4), Vector2(16, 16)), Color(0.22, 0.22, 0.24))       # battery bank
		draw_rect(Rect2(base + Vector2(-32, 10 - 12 * ch), Vector2(12, 12 * ch)), Color(0.4, 0.85, 0.4))
	else:
		draw_rect(Rect2(base + Vector2(-34, -6), Vector2(16, 18)), Color(0.18, 0.18, 0.2))       # battery
		draw_rect(Rect2(base + Vector2(-29, -9), Vector2(6, 3)), Color(0.6, 0.6, 0.62))
		var col := Color(0.4, 0.85, 0.4) if ch > 0.3 else (Color(0.95, 0.75, 0.2) if ch > 0.0 else Color(0.85, 0.2, 0.15))
		draw_rect(Rect2(base + Vector2(-32, 10 - 14 * ch), Vector2(12, 14 * ch)), col)
