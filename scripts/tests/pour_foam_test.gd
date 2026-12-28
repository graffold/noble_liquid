extends SceneTree
# Pour foam physics: where the stream lands decides the head.
#   as tilted as the glass allows → stream runs down the wall → thin foam layer
#   upright the whole way          → stream plunges, swirl builds → big head
# Plus: the upright swirl keeps whipping foam for a moment after the tap closes,
# stop + restart adds head, and TILT SPILL: a tilted glass only holds what fits
# below its low lip — past that, foam then beer flows out and is counted as waste.
var fails := 0

func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _new_mg() -> Node:
	var mg = load("res://scripts/taproom/pour_minigame.gd").new()
	current_scene.add_child(mg)
	await process_frame
	await process_frame
	mg.start("Test Pale", Color(0.95, 0.7, 0.2), 9999.0, 5,
		[{"var": "shaker_pint", "name": "Shaker Pint", "count": 5}])
	await process_frame
	await process_frame
	mg.set_process(false)          # we step it by hand with a fixed dt
	mg._armed = true
	return mg

## The steepest tilt (deg) at which the glass still holds what's in it plus a
## small margin — how a good bartender keeps the glass tilted without spilling.
func _safe_tilt(mg: Node) -> float:
	var need: float = mg._total_oz() + 0.6
	for deg in range(45, -1, -1):
		mg._draw.tilt_deg = float(deg)
		if mg._cap_oz * mg._draw.held_fraction() >= need:
			return float(deg)
	return 0.0

## Pour holding [E]; tilt_fn(mg) -> tilt degrees. Stops at `stop_oz` total.
func _pour(mg: Node, tilt_fn: Callable, stop_oz: float, max_sec: float = 20.0) -> void:
	Input.action_press("interact")
	var dt := 1.0 / 60.0
	for i in range(int(60 * max_sec)):
		mg._tilt_deg = tilt_fn.call(mg)
		mg._process(dt)
		if mg._total_oz() >= stop_oz:
			break
	Input.action_release("interact")
	mg._process(dt)

func _init() -> void:
	await process_frame
	var s := Node.new(); root.add_child(s); current_scene = s

	# ── tilt spill geometry ─────────────────────────────────────────────────
	var mg = await _new_mg()
	mg._draw.tilt_deg = 0.0
	var held0: float = mg._draw.held_fraction()
	mg._draw.tilt_deg = 45.0
	var held45: float = mg._draw.held_fraction()
	print("glass holds: upright %.2f  at 45° %.2f" % [held0, held45])
	_ok("upright glass holds all of it", held0 > 0.99)
	_ok("at 45° the glass only holds part of it (%.2f)" % held45, held45 > 0.25 and held45 < 0.8)
	mg.queue_free(); await process_frame

	# ── gentle (max safe tilt) vs upright ───────────────────────────────────
	mg = await _new_mg()
	await _pour(mg, _safe_tilt, 15.2)
	var head_tilted: float = mg._foam_oz
	var spill_gentle: float = mg._spilled_oz
	print("as tilted as allowed: beer %.2f  head %.2f  spilled %.2f" % [mg._liquid_oz, mg._foam_oz, mg._spilled_oz])
	_ok("careful tilted pour spills nothing (%.2f oz)" % spill_gentle, spill_gentle < 0.05)
	mg.queue_free(); await process_frame

	mg = await _new_mg()
	await _pour(mg, func(_m): return 0.0, 15.2)
	var head_upright: float = mg._foam_oz
	var churn_at_stop: float = mg._churn
	print("upright the whole way: beer %.2f  head %.2f  churn %.2f" % [mg._liquid_oz, mg._foam_oz, mg._churn])
	var f0: float = mg._foam_oz
	for i in range(12):
		mg._process(1.0 / 60.0)
	print("  0.2 s after closing: head %.2f  churn %.2f" % [mg._foam_oz, mg._churn])
	_ok("upright plunge built a swirl (churn %.2f)" % churn_at_stop, churn_at_stop > 0.5)
	_ok("swirl keeps making foam after the tap closes", mg._foam_oz > f0)
	mg.queue_free(); await process_frame

	_ok("down the side = thin foam layer (%.2f oz) > 0" % head_tilted, head_tilted > 0.15 and head_tilted < 2.5)
	_ok("upright plunge = much more foam (%.2f vs %.2f)" % [head_upright, head_tilted], head_upright > head_tilted * 2.5)

	# ── pouring past the spill line at a fixed 45° runs it out of the glass ──
	mg = await _new_mg()
	await _pour(mg, func(_m): return 45.0, 99.0, 9.0)
	var held_now: float = mg._held_oz()
	var in_glass: float = mg._total_oz()
	print("45° the whole time: in glass %.2f (holds %.2f)  spilled %.2f (beer %.2f foam %.2f)" % [
		in_glass, held_now, mg._spilled_oz, mg._spilled_beer_oz, mg._spilled_foam_oz])
	_ok("tilted glass never holds more than its lip allows", in_glass <= held_now + 0.25)   # ~1 frame of pour running over the lip
	_ok("pouring past the spill line spills (%.2f oz)" % mg._spilled_oz, mg._spilled_oz > 2.0)
	_ok("spill split adds up", absf(mg._spilled_beer_oz + mg._spilled_foam_oz - mg._spilled_oz) < 0.01)
	_ok("an over-the-lip spill grades as overpour", mg._grade() == "overpour")
	mg.queue_free(); await process_frame

	# ── tilting a FULL glass dumps foam first, then beer; dump counts waste ──
	mg = await _new_mg()
	await _pour(mg, _safe_tilt, 15.0)   # a good, mostly-beer pint
	var beer_before: float = mg._liquid_oz
	var foam_before: float = mg._foam_oz
	mg._tilt_deg = 45.0
	for i in range(60):
		mg._process(1.0 / 60.0)
	print("tilted a full glass: beer %.2f -> %.2f  foam %.2f -> %.2f  spilled %.2f (beer %.2f foam %.2f)" % [
		beer_before, mg._liquid_oz, foam_before, mg._foam_oz, mg._spilled_oz, mg._spilled_beer_oz, mg._spilled_foam_oz])
	_ok("tilting a full glass spills (%.2f oz)" % mg._spilled_oz, mg._spilled_oz > 3.0)
	_ok("the foam on top goes first", mg._spilled_foam_oz > 0.0 and mg._foam_oz < foam_before)
	_ok("then the beer itself pours out", mg._spilled_beer_oz > 0.0 and mg._liquid_oz < beer_before)
	var expect_waste: float = mg._spilled_oz + mg._total_oz()
	mg._dump()
	_ok("dump counts spill + glass as waste (%.2f vs %.2f)" % [mg._session_waste_oz, expect_waste],
		absf(mg._session_waste_oz - expect_waste) < 0.01)
	_ok("fresh glass after dump starts with no spill", mg._spilled_oz == 0.0)
	mg.queue_free(); await process_frame

	# ── stopping keeps the beer, but each stop + restart adds head ──────────
	var heads: Array = []
	for stops in [0, 1, 2]:
		var m2 = await _new_mg()
		await _pour_with_stops(m2, stops, 15.2)
		heads.append(m2._foam_oz)
		print("  %d stop(s): beer %.2f  head %.2f  spilled %.2f" % [stops, m2._liquid_oz, m2._foam_oz, m2._spilled_oz])
		m2.queue_free(); await process_frame
	_ok("one stop + restart adds head (%.2f -> %.2f)" % [heads[0], heads[1]], heads[1] > heads[0] + 0.6)
	_ok("a second stop adds even more (%.2f -> %.2f)" % [heads[1], heads[2]], heads[2] - heads[1] > heads[1] - heads[0] - 0.05)

	# ── hard seltzer: fizz up, gone in seconds, and graded on a full glass ───
	mg = await _new_mg()
	mg.set_beer_style("American Wheat")
	await _pour(mg, func(_m): return 0.0, 12.0)
	var wheat0: float = mg._foam_oz
	for i in range(180):
		mg._process(1.0 / 60.0)
	_ok("a wheat beer still has its head after 3 s (%.2f of %.2f oz)" % [mg._foam_oz, wheat0], mg._foam_oz > wheat0 * 0.5)
	mg.queue_free(); await process_frame
	mg = await _new_mg()
	mg.set_beer_style("Hard Seltzer")
	await _pour(mg, func(_m): return 0.0, 15.2)
	var fizz: float = mg._foam_oz
	_ok("seltzer does fizz up while it pours (%.2f oz)" % fizz, fizz > 0.3)
	_ok("served mid-fizz it's a short pour (%s)" % mg._grade(), mg._grade() == "underpour")
	for i in range(240):
		mg._process(1.0 / 60.0)
	_ok("the fizz is all but gone in 4 s (%.2f oz)" % mg._foam_oz, mg._foam_oz < 0.15)
	await _pour(mg, func(_m): return 0.0, 15.9)
	for i in range(240):
		mg._process(1.0 / 60.0)
	print("topped up: seltzer %.2f  head %.2f  spilled %.2f" % [mg._liquid_oz, mg._foam_oz, mg._spilled_oz])
	_ok("topped up, a full glass with no head is a perfect pour (%s)" % mg._grade(), mg._grade() == "perfect")
	var served := {}
	mg.pour_complete.connect(func(r): served.merge(r, true))
	mg._serve()
	_ok("no foam and no lacing on the bar", served["pour_tag"] == "perfect" and served["look"]["foam_oz"] < 0.01 and served["look"]["foam_peak_vf"] == 0.0)
	mg.queue_free(); await process_frame

	print("=== pour foam: %d fail(s)" % fails)
	quit(fails)

## Careful pour (max safe tilt, straighten fully at 80%) that stops `stops` times for 0.75 s.
func _pour_with_stops(mg: Node, stops: int, stop_oz: float) -> void:
	var dt := 1.0 / 60.0
	var stop_at: Array = []
	for s in range(stops):
		stop_at.append(stop_oz * (0.3 + 0.5 * float(s + 1) / float(stops + 1)))
	var si := 0
	var held := true
	var paused := 0
	Input.action_press("interact")
	for i in range(60 * 30):
		var total: float = mg._total_oz()
		mg._tilt_deg = maxf(0.0, mg._tilt_deg - 70.0 * dt) if total >= stop_oz * 0.80 else _safe_tilt(mg)
		if held and si < stop_at.size() and total >= float(stop_at[si]):
			held = false
			Input.action_release("interact")
			paused = 0
		if not held:
			paused += 1
			if paused >= 45:
				held = true
				si += 1
				Input.action_press("interact")
		mg._process(dt)
		if mg._total_oz() >= stop_oz:
			break
	Input.action_release("interact")
	mg._process(dt)
