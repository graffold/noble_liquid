# water_spring.gd — a spring found along a trail (TrailState.SPRINGS[water]).
# Walk up + E: what water it is; lay a pipe back to the brewery's Water Station
# (WaterState.connect_source()); then put a PUMP on it (battery or solar) —
# the pump has to be running when the Water Station fills from this water.
# Battery pumps: switch on/off here (or on the computer's timer), swap a flat
# battery. Solar pumps run themselves off their battery bank.
extends ForestMenuNode

const Sprites := preload("res://scripts/forest/forest_water_sprites.gd")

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
		if not ts.spring_linked(water):
			var plan: Dictionary = ts.plan_path_to_spring(water)
			body.add_child(_lbl("First it needs a path. The pipe runs along it.", 13, Color(0.85, 0.8, 0.7)))
			if plan.has("pts") and not plan.pts.is_empty():
				body.add_child(_btn("Build the path from the brewery (%s · %s)" % [Trails.path_cost_text(plan), Trails.minutes_text(plan.minutes)],
						func(): _do(ts.build_path(plan), "Path built. Now lay the pipe."), str(plan.why) != ""))
			if str(plan.why) != "":
				body.add_child(_lbl(str(plan.why), 11, Color(0.9, 0.55, 0.45)))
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
	var running: bool = ts.pump_running(water)
	var charge: float = ts.pump_charge(water)
	var bars := clampi(ceili(charge / 25.0), 0, 4)
	if str(p.kind) == "solar":
		Sprites.draw(self, "solar_panel", Vector2(-168, -26))
		Sprites.draw(self, "bank_%d" % bars, Vector2(-152, 22))
	else:
		Sprites.draw(self, "battery_%d" % bars, Vector2(-144, 14))
	var lit := running and fmod(_blink, 2.0) < 1.4
	Sprites.draw(self, "pump_flat" if charge <= 0.0 else ("pump_on" if lit else "pump_off"), Vector2(-100, 12))
