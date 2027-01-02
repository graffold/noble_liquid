# pipe_pump.gd — a pump the player fits in a pipe, and what it does when a control panel runs it.
#
# The pumps are the cleaning pathway's (CipPump): any kind goes on any straight piece of pipe
# (ConnectablePart.pump), put on in plumbing mode. A program runs it ("pump_on") and it draws beer
# from the fermentor the open valves join to one side of it and pushes it wherever they let it
# go on the other: back into the same tank to take it round its hops, or to a drain.
#
# What stood in the pipe comes out first. Water in the tank thins the beer and air costs hop
# aroma, so a program runs it to the drain until the meter sees beer.
#
# Going round pulls more out of dry hops: FULL_TURNS times round gets what they have. Every pump
# chews the hops a little as well, a fan the most, and chewed hops taste grassy. How far it got
# is kept with the batch ("circ" in the tank's batch_data), and shows in its hop quality.
class_name PipePump

const PIPE_MOST := 50.0        # gal/min through this size of pipe, whatever the pump
const SLUG_GAL := 0.25
const FULL_TURNS := 10.0       # times round for all the hops have to give
const BEST := 20.0             # hop quality points for that, if every hop in it was a dry hop
## Times round before a pump's chewing shows, and points lost for each FULL_TURNS after that.
const GENTLE := {"centrifugal": 15.0, "lobe": 40.0, "diaphragm": 60.0}
const GRASSY := 40.0
const LOOK := 0.02             # game minutes at a time while something other than beer is on its way
const AIR_COST := 10.0         # points, for air in the beer
const LEAST_GAL := 1.0         # of water or air worth a line in the log

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

# ─── On the pipe ─────────────────────────────────────────────────────────────

static func all() -> Array[ConnectablePart]:
	return ControlPanel.parts().filter(func(p: ConnectablePart) -> bool: return p.pump != "")

static func find(id: int) -> ConnectablePart:
	for p in all():
		if p.part_id == id:
			return p
	return null

static func title(p: ConnectablePart) -> String:
	return ControlPanel.FILL_IN if p == null else "%s pump P%d" % [CipPump.KINDS[p.pump]["name"], p.part_id]

static func can_fit(p: ConnectablePart) -> bool:
	return PipeEditor.is_run_pipe(p) or p.part_key.begins_with("pipe_")

static func fit(p: ConnectablePart, kind: String) -> Dictionary:
	if not can_fit(p) or p.pump != "":
		return {"ok": false, "msg": "That doesn't go on there."}
	if not p.meters.is_empty():
		return {"ok": false, "msg": "There's a meter on that piece. Put the pump on another."}
	var k: Dictionary = CipPump.KINDS[kind]
	var em := _root().get_node("EconomyManager")
	if not _root().get_node("CraftingInventory").remove(k["item"]):
		if not em.can_afford(float(k["buy"])):
			return {"ok": false, "msg": "You can't afford that."}
		em.spend_money(float(k["buy"]))
	p.pump = kind
	show_on(p)
	return {"ok": true, "msg": "%s pump fitted. A control panel can run it." % k["name"]}

static func take_off(p: ConnectablePart) -> Dictionary:
	if p.pump == "":
		return {"ok": false, "msg": "There's none on there."}
	var k: Dictionary = CipPump.KINDS[p.pump]
	_root().get_node("CraftingInventory").add(k["item"])
	p.pump = ""
	show_on(p)
	return {"ok": true, "msg": "The pump is back on the shelf."}

## What each kind is like in a pipe.
static func words(kind: String) -> String:
	return "%d gal/min, %s" % [int(gpm(kind)), {"centrifugal": "fast, hard on hops", "lobe": "gentle on hops", "diaphragm": "slow and gentle"}[kind]]

static func gpm(kind: String) -> float:
	return minf(float(CipPump.KINDS[kind]["gpm"]), PIPE_MOST)

static func show_on(p: ConnectablePart) -> void:
	var old := p.get_node_or_null("Pump")
	if old != null:
		old.free()
	if p.pump == "":
		return
	var pic: Texture2D = load(HotWaterTankArt.DIR + "part_pump_%s.png" % p.pump)
	var s := Sprite2D.new()
	s.name = "Pump"
	s.texture = pic
	s.region_enabled = true
	s.region_rect = Rect2(pic.get_image().get_used_rect())
	s.scale = Vector2.ONE * PipeMeters.PIC_SCALE
	s.z_index = 1
	p.add_child(s)
	s.global_rotation = 0.0

# ─── Running ─────────────────────────────────────────────────────────────────

static func start(s: Dictionary, id: int) -> void:
	var on: Dictionary = s["run"].get_or_add("pumps", {})
	if not on.has(str(id)):
		on[str(id)] = {"tank": "", "side": 0, "acc": {}, "round": 0.0, "water": 0.0, "air": 0.0, "lost": 0.0, "close": true}

## The program has to look more often while the pipe runs to a drain or still has water in it: a
## valve that turns half a minute late is gallons of beer.
static func slice(s: Dictionary, usual: float) -> float:
	return LOOK if (s["run"].get("pumps", {}) as Dictionary).values().any(func(r: Dictionary) -> bool: return r["close"]) else usual

static func flow(s: Dictionary, minutes: float) -> void:
	for id: String in s["run"].get("pumps", {}):
		_run(s, s["run"]["pumps"][id], find(int(id)), minutes)

## What one side of the pump is joined to, like PanelFilter._trace().
static func _side(pump: ConnectablePart, port: int) -> Dictionary:
	var out := {"from": {pump: null}, "order": [], "ends": [], "open": []}
	var next: Variant = pump.ports[port].get("connected_to_part")
	if is_instance_valid(next) and next is ConnectablePart:
		if next.allows_flow() and not HardPipe.being_cleaned(next):
			out["from"][next] = null
			out["order"].append(next)
			PanelFilter.follow(out, null)
		return out
	# the pump's own piece is the end of the line: what's plugged straight into it
	var ends := PanelYeast._hose_ends(pump)
	if HardPipe.tank_on(pump) != null:
		ends.append(HardPipe.tank_on(pump))
	for e in ends:
		if e is ConnectablePart:
			if e.allows_flow() and not HardPipe.being_cleaned(e):
				out["from"][e] = null
				out["order"].append(e)
				PanelFilter.follow(out, null)
		else:
			out["ends"].append([e, null])
	if ends.is_empty() and not (pump.get_meta("capped_ports", []) as Array).has(port):
		out["open"].append(null)
	return out

static func _run(s: Dictionary, r: Dictionary, pump: ConnectablePart, minutes: float) -> void:
	r["close"] = false
	if pump == null:
		ControlPanel.note(s, "A pump in this program isn't there any more.")
		return
	var name := title(pump)
	if HardPipe.being_cleaned(pump):
		ControlPanel.note(s, "%s stood still: its pipe is being washed." % name)
		return
	var sides := [_side(pump, 0), _side(pump, 1)]
	if sides[0]["order"].any(func(p: ConnectablePart) -> bool: return sides[1]["order"].has(p)):
		ControlPanel.note(s, "%s only pushed beer round its own pipe. Shut the valve that joins its two sides." % name)
		return
	# it draws from the side with beer and no open end, and keeps to that side
	var draw := -1
	for i: int in [int(r["side"]), 1 - int(r["side"])]:
		if not PanelFilter.sources(sides[i]).is_empty() and (draw < 0 or sides[draw]["open"].size() > sides[i]["open"].size()):
			draw = i
	if draw < 0:
		ControlPanel.note(s, "%s had no beer to draw. Open the way from a fermentor." % name)
		return
	r["side"] = draw
	var into: Dictionary = sides[draw]
	var away: Dictionary = sides[1 - draw]
	var from: Array = PanelFilter.sources(into)[0]
	var tank: FermentorTank = from[0]
	var exits := _exits(s, away, tank)
	if exits.is_empty():
		ControlPanel.note(s, "%s pushed with every way out shut." % name)
		return
	var line: Array[ConnectablePart] = PanelFilter._line(into, from[1])
	line.append(pump)
	var wet := PanelFilter._wet(away, exits)
	var key := ControlPanel._tank_key(tank)
	if r["tank"] != key:
		_settle(s, r, pump)
		r["tank"] = key
		if (line + wet).any(func(p: ConnectablePart) -> bool: return HardPipe.is_dirty(p)):
			ControlPanel.note(s, "The beer went through dirty pipe and may have picked something up.")
			tank._catch_from_pipe()
	for p: ConnectablePart in line + wet:
		if p.welded:
			p.soil = true
			p.clean_at = 0.0
	var gal := minf(gpm(pump.pump) * minutes, tank.current_bbl * 31.0)
	var held := tank.current_bbl * 31.0
	var back := _push(r, line, away, wet, exits, tank, gal)
	PipeMeters.flowed(_parts(line + wet), gal)
	if not into["open"].is_empty():
		var out := minf(gal, tank.current_bbl * 31.0)
		r["lost"] = float(r["lost"]) + out
		tank.current_bbl -= out / 31.0
		ControlPanel.note(s, "The pipe into %s was open at another end, and beer ran out there." % name)
	if back > 0.0:
		_round(s, r, tank, back / maxf(held, 1.0), pump.pump)
	if tank.current_bbl * 31.0 < 0.5:
		tank.current_bbl = 0.0
		tank.state = FermentorTank.FermentorState.CLEANING
		tank.batch_data["fermentation_phase"] = "Transferred"
		ControlPanel.note(s, "%s ran empty. All its beer is gone." % HeaderRouter.display_name(tank))
	tank.batch_data["current_bbl"] = tank.current_bbl

static func _parts(list: Array) -> Array[ConnectablePart]:
	var out: Array[ConnectablePart] = []
	out.assign(list)
	return out

## The ways out of the pump: [[the tank itself, or null for the drain or the floor, by which part]].
static func _exits(s: Dictionary, away: Dictionary, tank: FermentorTank) -> Array:
	var out: Array = away["open"].map(func(p: ConnectablePart) -> Array: return [null, p])
	for e: Array in away["ends"]:
		if e[0] == tank:
			if PanelFilter.own_valve_open(tank):
				out.append(e)
		elif e[0].has_method("beer_fill_fraction"):
			if e[0].beer_fill_fraction() > 0.0:
				ControlPanel.note(s, "%s holds beer, which pushed back." % HeaderRouter.display_name(e[0]))
			else:
				out.append([null, e[1]])       # an empty tank: it's no use to anyone there
	return out

## `gal` of beer leaves the tank, and as much of what was in the pipe comes out at the exits.
## Returns how much beer came back into the tank.
static func _push(r: Dictionary, line: Array[ConnectablePart], away: Dictionary, wet: Array, exits: Array, tank: FermentorTank, gal: float) -> float:
	var beer := PipeMeters.fluid("beer", tank.current_temp_f, tank.cloudiness())
	var back := 0.0
	var home := gal * exits.filter(func(e: Array) -> bool: return e[0] != null).size() / exits.size()
	if (line + wet).all(func(p: ConnectablePart) -> bool: return p.holds.get("what", "") == "beer"):
		PipeMeters.fill(_parts(line + wet), beer)          # beer all the way: nothing to follow
		r["lost"] = float(r["lost"]) + gal - home
		tank.current_bbl -= (gal - home) / 31.0
		r["close"] = home < gal
		return home
	r["close"] = true
	var todo := gal
	while todo > 0.0001:
		var g := minf(SLUG_GAL, todo)
		todo -= g
		tank.current_bbl -= g / 31.0
		for e: Array in exits:
			var part: ConnectablePart = e[1] if e[1] != null else line[-1]
			var what: String = part.holds.get("what", "")
			var share := g / exits.size()
			if e[0] == null:
				r["lost"] = float(r["lost"]) + (share if what == "beer" else 0.0)
			elif what == "":
				r["air"] = float(r["air"]) + share
			else:
				tank.current_bbl += share / 31.0
				if what == "beer":
					back += share
				else:
					r["water"] = float(r["water"]) + share
		for p: ConnectablePart in wet:
			var before: ConnectablePart = away["from"][p]
			_pass_on(r, p, before.holds if before != null else line[-1].holds, g)
		for i in range(line.size() - 1, -1, -1):
			_pass_on(r, line[i], line[i - 1].holds if i > 0 else beer, g)
	return back

static func _pass_on(r: Dictionary, p: ConnectablePart, what: Dictionary, gal: float) -> void:
	var id := str(p.part_id)
	var room := maxf(p.flow_volume_gal(), 0.01)
	var got := float(r["acc"].get(id, 0.0)) + gal
	if got >= room:
		got = fmod(got, room)
		p.holds = what.duplicate()
	r["acc"][id] = got

## The tank's beer went `turns` times round through a pump of this kind.
static func _round(s: Dictionary, r: Dictionary, tank: FermentorTank, turns: float, kind: String) -> void:
	r["round"] = float(r["round"]) + turns
	if PanelYeast.settled(tank) and not tank.yeast_already_harvested:
		ControlPanel.note(s, "The yeast in %s was stirred up again and has to settle afresh. Harvest it first." % HeaderRouter.display_name(tank))
		tank.cold_crash_days = 0
		tank.conditioning_days = 0
		if tank.state == FermentorTank.FermentorState.READY:
			tank.state = FermentorTank.FermentorState.CONDITIONING
			tank.batch_data["status"] = "Conditioning"
			tank.batch_data["fermentation_phase"] = "Cold Mature"
	if tank.dry_hop_oz <= 0.0:
		return
	var c := _circ(tank)
	c["turns"] = float(c["turns"]) + turns
	c["chewed"] = float(c["chewed"]) + turns / float(GENTLE[kind])
	_score(tank)

static func _circ(tank: FermentorTank) -> Dictionary:
	return tank.batch_data.get_or_add("circ", {"turns": 0.0, "chewed": 0.0, "air": false, "given": 0.0})

## Hop quality points for how far a batch's hops have been taken round.
static func points(turns: float, chewed: float, air: bool) -> float:
	return BEST * minf(turns / FULL_TURNS, 1.0) - GRASSY * clampf(chewed - 1.0, 0.0, 1.0) - (AIR_COST if air else 0.0)

static func _score(tank: FermentorTank) -> void:
	var c := _circ(tank)
	var now := points(c["turns"], c["chewed"], c["air"]) * clampf(tank.dry_hop_oz / maxf(tank.total_hop_oz, 0.01), 0.0, 1.0)
	tank.batch_data["hop_quality"] = float(tank.batch_data.get("hop_quality", MaltQuality.PURCHASED)) + now - float(c["given"])
	c["given"] = now

## The pump is off (id 0 = every pump this panel runs). The log says what it did.
static func stop(s: Dictionary, id := 0) -> void:
	var on: Dictionary = s["run"].get("pumps", {})
	for k: String in on.keys():
		if id == 0 or k == str(id):
			_settle(s, on[k], find(int(k)))
			on.erase(k)

static func _settle(s: Dictionary, r: Dictionary, pump: ConnectablePart) -> void:
	var tank := ControlPanel.meter_on(r["tank"]) as FermentorTank if r["tank"] != "" else null
	if tank != null and not tank.batch_data.is_empty():
		var name := HeaderRouter.display_name(tank)
		if float(r["round"]) >= 0.05:
			ControlPanel.note(s, "The beer in %s went round %.1f times." % [name, r["round"]])
			if float(r["water"]) > 0.0:
				var thin := 1.0 - float(r["water"]) / maxf(tank.current_bbl * 31.0, float(r["water"]))
				tank.actual_abv *= thin
				if float(r["water"]) >= LEAST_GAL:
					ControlPanel.note(s, "%.1f gal of water from the pipe went in with it, so the beer is thinner. Send it to the drain until the beer comes." % r["water"])
			if tank.dry_hop_oz <= 0.0:
				ControlPanel.note(s, "There were no dry hops in %s, so it did nothing for the aroma." % name)
			else:
				var c := _circ(tank)
				if float(r["air"]) >= LEAST_GAL:
					c["air"] = true
					_score(tank)
					ControlPanel.note(s, "Air from the empty pipe went into the beer and cost it some aroma. Send it to the drain until the beer comes.")
				if float(c["chewed"]) > 1.0:
					ControlPanel.note(s, "The hops were chewed up by the pump, and it tastes grassy. Stop sooner, or use a gentler pump.")
				elif float(c["turns"]) < FULL_TURNS - 0.5:
					ControlPanel.note(s, "The hops have more to give. About %d times round gets it all." % int(FULL_TURNS))
				else:
					ControlPanel.note(s, "The hops have given all they had.")
	if float(r["lost"]) >= 0.1:
		ControlPanel.note(s, "%.1f gal of beer was lost." % r["lost"])
	r.merge({"tank": "", "acc": {}, "round": 0.0, "water": 0.0, "air": 0.0, "lost": 0.0}, true)

# ─── The hops ────────────────────────────────────────────────────────────────

## The weighed hops waiting for a tank's beer go in.
static func add_hops(s: Dictionary, ref: String) -> void:
	var tank := ControlPanel.meter_on(ref) as FermentorTank
	if tank == null:
		return
	var name := HeaderRouter.display_name(tank)
	var early := tank.is_in_biotrans_window()
	if not early and not tank.can_post_harvest_dry_hop():
		ControlPanel.note(s, "%s can't take dry hops now. %s" % [name, "It has had its hops." if tank.post_harvest_dry_hop_oz > 0.0 else "Harvest the yeast first."])
		return
	var wb := _root().get_node("WeighedBatches")
	if (wb.dry_hop_lots_for(tank.recipe_name) as Array).is_empty():
		ControlPanel.note(s, "No dry hops were weighed out for %s. Do that at the hop scale first." % tank.recipe_name)
		return
	var hands: FermentorInteraction = tank.find_children("*", "FermentorInteraction", false, false)[0]
	var lot: Dictionary = wb.take_dry_hop_lot(tank.recipe_name, 0)
	var oz := hands.put_in_hops(lot, early)
	ControlPanel.note(s, "%.1f lb of dry hops went into %s." % [oz / 16.0, name])
	if oz < float(lot.get("total_oz", 0.0)) - 0.01:
		ControlPanel.note(s, "That was all there was in stock, out of %.1f lb." % (float(lot["total_oz"]) / 16.0))
