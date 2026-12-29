# beer_barrels.gd — barrel-aging a stout, in the cave or on a rack in the brewery (user 12-28).
#
# Rack a Barrel-Aged Stout straight off its fermenter into 53-gal barrels, once it's done
# fermenting (the bright tank only comes after the barrels, user 12-28). They wait by the
# cellar door (CaveCellarState.beer_waiting) until you rack them somewhere in the cave (beer_racks),
# on the same racks the spirits use, or on a brewery rack (BeerRack). The spot does the rest, with the cave's own air (CaveAging):
#   • WOOD    how much the temperature swings there. Near an opening the beer takes oak fast, deep in
#             the rock it hardly takes any.
#   • TIME    beer needs months in the barrel to come together, whatever the spot.
#   • AIR     a damp spot tastes of the cave (wipe the barrel heads), a dry draft lets in too much air.
# Take a barrel down and it waits by the door again: rack it somewhere better, or pour it into an
# empty bright tank to carbonate and package. Barrels of one brew go in together, so a woody one can
# be softened with a mild one. SourFinish scores the result.
#
# Used barrels go first: one that held a spirit does a stout good (BarrelWood). New ones come next, and
# ones that held beer last.
#
# A barrel: { batch, gal, days, felt, damp, dry, musty, wood } + { start_day, last_wiped } on a rack.
# days / felt / damp / dry / musty are what it has been through on earlier racks.
class_name BeerBarrels

const SIZE := 53
const PINTS_PER_GAL := 8.0
const FILL_MIN := 10.0            # game minutes to fill one
const MIN_GAL := 13.0             # a quarter full, like the spirits
const OAK_SCALE_F := 140.0        # °F of felt swing that pulls 63% of the oak (beer gives up sooner than spirit)
const NOTES := {"wood": 0.45, "vanilla": 0.3, "coconut": 0.15, "caramel": 0.15}      # at full oak

static func can_age(style: String) -> bool:
	return style == SourFinish.BARREL_STOUT

# ── Filling ──────────────────────────────────────────────────────────────────

## Why this fermenter's beer can't go in barrels ("" = it can).
static func fill_block_reason(cc, tank) -> String:
	if not tank.done_fermenting():
		return "It's still fermenting. Rack it into barrels once it's done and you've started cooling it."
	if tank.rackable_gal() < MIN_GAL:
		return "A barrel needs at least %d gallons." % int(MIN_GAL)
	if cc.barrels_on_hand(SIZE) <= 0:
		return "You need an empty 53-gal barrel (wood bench)."
	return ""

## How many barrels this tank would fill with the ones you have.
static func fill_count(cc, tank) -> int:
	var gal: float = tank.rackable_gal()
	var n := int(gal / SIZE)
	if gal - n * SIZE >= MIN_GAL:
		n += 1
	return mini(n, cc.barrels_on_hand(SIZE))

## The barrels the next `n` fills would take, best for a stout first: a place in used_barrels, or -1 for a new one.
static func next_barrels(cc, n: int) -> Array:
	var spirit: Array = []
	var beer: Array = []
	for i in cc.used_barrels.size():
		var u: Dictionary = cc.used_barrels[i]
		if int(u.size_gal) == SIZE:
			(spirit if BarrelWood.is_spirit(u) else beer).append(i)
	for l in [spirit, beer]:      # the fewer times it's been filled, the better
		l.sort_custom(func(a, b): return BarrelWood.fills(cc.used_barrels[a]) < BarrelWood.fills(cc.used_barrels[b]))
	var fresh: Array = []
	fresh.resize(cc.new_barrels(SIZE))
	fresh.fill(-1)
	return (spirit + fresh + beer).slice(0, n)

## "2 that held bourbon, 1 new"
static func next_text(cc, n: int) -> String:
	var by := {}
	for i in next_barrels(cc, n):
		var t := BarrelWood.text({} if i < 0 else cc.used_barrels[i])
		by[t] = int(by.get(t, 0)) + 1
	return ", ".join(PackedStringArray(by.keys().map(func(t): return "%d %s%s" % [by[t], "" if t == "new" else "that ", t])))

## Put the beer in the barrels the player filled (BarrelFillMinigame): `gals` in each, `lost_gal`
## foamed away on the floor. The rest stays in the tank. Returns how many.
static func fill_from(cc, tank, gals: Array, lost_gal: float = 0.0) -> int:
	if gals.is_empty() and lost_gal <= 0.0 or fill_block_reason(cc, tank) != "":
		return 0
	var total: float = gals.reduce(func(a, b): return a + b, 0.0)
	var beer: Dictionary = tank.rack_off(minf(total + lost_gal, tank.rackable_gal()))
	var picks := next_barrels(cc, gals.size())
	var woods := picks.map(func(i): return {} if i < 0 else cc.used_barrels[i])
	for i in picks.size():
		if picks[i] < 0:
			cc._take_barrel(SIZE)
		cc.beer_waiting.append({"batch": beer.duplicate(true), "gal": float(gals[i]),
				"days": 0, "felt": 0.0, "damp": 0.0, "dry": 0.0, "musty": false, "wood": woods[i]})
	picks.sort()
	picks.reverse()      # last first, so the others keep their place
	for i in picks:
		if i >= 0:
			cc.used_barrels.remove_at(i)
	cc._spend(FILL_MIN * gals.size())
	cc.changed.emit()
	return gals.size()

# ── On the rack ──────────────────────────────────────────────────────────────

static func rack_block_reason(cc, c: Vector3i) -> String:
	if CaveAging.is_brewery_cell(c):
		return "This rack is full." if cc.beer_racks.has(CaveAging.key(c)) else ""
	if not cc._hollow(c):
		return "Stand in the open cave to set a rack."
	var cs = cc.get_node_or_null("/root/CaveState")
	if cs and cs.has_method("barrels_reach_row") and not cs.barrels_reach_row(c.y):
		return "You can't haul a barrel up the ladder. The OG's lift needs a barrel cage first."
	if cc.slots_free(c) < int(CaveAging.SIZES[SIZE].slots):
		return "This rack is full. A 53-gal barrel needs it all."
	return ""

static func rack_it(cc, c: Vector3i, i: int) -> String:
	if i < 0 or i >= cc.beer_waiting.size():
		return "No barrel there."
	var why := rack_block_reason(cc, c)
	if why != "":
		return why
	var b: Dictionary = cc.beer_waiting.pop_at(i)
	b["start_day"] = cc._today()
	b["last_wiped"] = cc._today()
	cc.beer_racks[CaveAging.key(c)] = [b]
	cc._spend(20.0)
	cc.changed.emit()
	return ""

## A barrel as it is today, with its time on this rack counted in.
static func now(cc, b: Dictionary, c: Vector3i) -> Dictionary:
	var out := b.duplicate()
	if not b.has("start_day"):
		return out
	var days := maxi(0, cc._today() - int(b.start_day))
	var exposure: float = cc.swing_exposure(c)
	var hum: String = cc.humidity(c)
	out["days"] = int(b.days) + days
	out["felt"] = float(b.felt) + (cc._outdoor_swing(int(b.start_day)) * exposure + CaveAging.STILL_CAVE_SWING_F * days) * CaveAging.size_mult(SIZE) * BarrelWood.oak_speed(b.get("wood", {}))
	out["damp"] = float(b.damp) + (float(days) if hum == "damp" else 0.0)
	out["dry"] = float(b.dry) + (float(days) if hum == "dry" else 0.0)
	out["musty"] = bool(b.musty) or (hum == "damp" and cc._today() - int(b.last_wiped) > CaveAging.MOLD_DAYS)
	out["gal"] = float(b.gal) * (1.0 - CaveAging.angels_share(days, hum, exposure, clampf(float(b.gal) / SIZE, 0.0, 1.0), SIZE, BarrelWood.fills(b.get("wood", {})) > 0))
	return out

static func oak(b: Dictionary) -> float:
	return 1.0 - exp(-float(b.felt) / OAK_SCALE_F)

## -1 = damp all along (or moldy), +1 = dry all along.
static func air(b: Dictionary) -> float:
	return -1.0 if bool(b.musty) else (float(b.dry) - float(b.damp)) / maxf(float(b.days), 1.0)

## What SourFinish scores a barrel (or several, by volume) on, merged into the beer.
static func batch_of(barrels: Array) -> Dictionary:
	var gal := 0.0
	var sums := {"oak_days": 0.0, "oak": 0.0, "oak_air": 0.0, "oak_spirit": 0.0}
	var last := {}
	for b in barrels:
		var g := float(b.gal)
		gal += g
		sums["oak_days"] += float(b.days) * g
		sums["oak"] += oak(b) * g
		sums["oak_air"] += air(b) * g
		var wood: Dictionary = b.get("wood", {})
		sums["oak_spirit"] += (clampf(int(b.days) / BarrelWood.CARRY_DAYS, 0.0, 1.0) if BarrelWood.is_spirit(wood) else 0.0) * g
		var from_wood := BarrelWood.carried(wood, int(b.days))
		for k in from_wood:
			last[k] = float(last.get(k, 0.0)) + float(from_wood[k]) * g
	var d: Dictionary = (barrels[0].batch as Dictionary).duplicate(true)
	for k in sums:
		d[k] = sums[k] / maxf(gal, 0.01)
	var notes := {}
	for k in NOTES:
		notes[k] = float(NOTES[k]) * float(d["oak"])
	for k in last:
		last[k] /= maxf(gal, 0.01)
	d["flavor_profile"] = FlavorProfile.merged(d.get("flavor_profile", {}), [notes, last])
	d["barrel_aged"] = true
	d["conditioning_days"] = int(d.get("conditioning_days", 0)) + int(d["oak_days"])      # it drops clear in there
	d["current_bbl"] = gal / 31.0
	return d

## What a sample tells you: "it's still young, it could take more wood".
static func taste(b: Dictionary) -> String:
	return SourFinish.barrel_taste(SourFinish.check(batch_of([b])))

## "Old Bear: 52 gal, 40 days in the barrel, oak 31%"
static func line(b: Dictionary) -> String:
	var wood: Dictionary = b.get("wood", {})
	return "%s: %.0f gal, %d days in the barrel%s, oak %d%%%s" % [str(b.batch.get("recipe_name", "Beer")), float(b.gal), int(b.days),
			" (%s)" % BarrelWood.text(wood) if BarrelWood.fills(wood) > 0 else "", int(round(oak(b) * 100.0)), ", musty" if bool(b.musty) else ""]

## The waiting barrels to choose from, one row for those that are the same: [{ i, text }].
static func waiting_rows(cc) -> Array:
	var out: Array = []
	var seen := {}
	for i in cc.beer_waiting.size():
		var w: Dictionary = cc.beer_waiting[i]
		var t := "Rack a barrel of %s here (%.0f gal, %s)" % [str(w.batch.get("recipe_name", "Beer")), float(w.gal),
				"%d days so far" % int(w.days) if int(w.days) > 0 else "fresh"]
		if not seen.has(t):
			seen[t] = true
			out.append({"i": i, "text": t})
	return out

## The spot is about to change: write down what the barrel got from it so far.
static func settle(cc, c: Vector3i) -> void:
	var r: Array = cc.beer_racks.get(CaveAging.key(c), [])
	if r.is_empty():
		return
	r[0] = now(cc, r[0], c)
	r[0]["start_day"] = cc._today()

## Take a barrel off its rack: it waits by the cellar door, as it is.
static func take_down(cc, c: Vector3i) -> String:
	var r: Array = cc.beer_racks.get(CaveAging.key(c), [])
	if r.is_empty():
		return "No beer barrel here."
	var b := now(cc, r[0], c)
	b.erase("start_day")
	b.erase("last_wiped")
	cc.beer_racks.erase(CaveAging.key(c))
	cc.beer_waiting.append(b)
	cc._spend(20.0)
	cc.changed.emit()
	return ""

# ── Back to a bright tank ────────────────────────────────────────────────────

## The waiting barrels that have been on a rack, one group per brew: [{ name, picks: [index], gal }].
static func aged_groups(cc) -> Array:
	var by := {}
	for i in cc.beer_waiting.size():
		var b: Dictionary = cc.beer_waiting[i]
		if int(b.days) <= 0:
			continue
		var id := "%s|%s" % [b.batch.get("brew_id", -1), b.batch.get("recipe_name", "")]
		var g: Dictionary = by.get_or_add(id, {"name": str(b.batch.get("recipe_name", "Beer")), "picks": [], "gal": 0.0})
		g.picks.append(i)
		g.gal += float(b.gal)
	return by.values()

## Pour these barrels into an empty bright tank, as many whole ones as fit. Returns how many.
static func pour_into(cc, tank, picks: Array) -> int:
	if not tank.can_take_filter_run({}):
		return 0
	var room: float = tank.capacity_bbl * 31.0 + 0.5
	var used: Array = []
	var gal := 0.0
	for i in picks:
		var g := float(cc.beer_waiting[i].gal)
		if gal + g <= room:
			used.append(i)
			gal += g
	if used.is_empty():
		return 0
	var barrels := used.map(func(i): return cc.beer_waiting[i])
	tank.receive_barrels(batch_of(barrels), gal * PINTS_PER_GAL)
	var bl = cc.get_node_or_null("/root/BrewLog")
	if bl:
		bl.get_batch(int(barrels[0].batch.get("brew_id", -1))).merge({"status": "Conditioning", "fermentation_phase": "Transferred to BBT", "current_vessel": "BT #%d" % tank.tank_id}, true)
	used.reverse()      # last first, so the others keep their place
	for i in used:
		var b: Dictionary = cc.beer_waiting[i]
		cc._keep_used(SIZE, BarrelWood.after(b.get("wood", {}), "stout", "beer", b.batch.get("flavor_profile", {})))
		cc.beer_waiting.remove_at(i)
	cc.changed.emit()
	return used.size()
