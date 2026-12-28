# legal_taproom.gd — a secret taproom gone legal (user 12-24). Keep the spot clean, win
# enough people over, pay the fee, and the ranger writes a permit. It's one clearing at a
# time: a legal one is on the trail map (bigger crowds, a track to it, and the ranger never
# hauls the fridge), but nobody says "gone birding" about it any more. The others stay secret.
#
# Then build it up piece by piece (UPGRADES). Taps need the big solar panel, a keg sent out
# from the brewery computer, and somebody to pour: one of your staff who isn't on a team.
# Whoever's working also picks up the empties and sends the money home every night.
#
# All of it lives on the stop dict in TrailState.stops: permit, up, kegs, coming, worker,
# clean_days, banked. `ts` is TrailState.
class_name LegalTaproom
extends RefCounted

const PERMIT_PRICE := 500.0
const PERMIT_FANS := 60            # people who drank here and want to see the brewery
const PERMIT_CLEAN_DAYS := 7       # days in a row without litter
const CROWD := 1.5                 # on the map: more people than a secret spot gets
const KEGS_MAX := 2                # on tap or on the way
const PINT_PAY := 6.0              # a pint of good beer
const DRAFT_SHARE := 0.6           # how many go for the taps when they're pouring
const MESS_FINE := 150.0
const KEG_FULL := 2                # BeerKeg.KegState.FULL (naming BeerKeg here breaks startup: it needs autoloads newer than TrailState)

## Build each one from your own materials (`parts`, CraftingInventory) or buy it (`price`).
## `guests` = how much busier it makes the place. `needs` = build that first.
const UPGRADES := {
	"solar": {"name": "Big solar panel", "price": 600.0, "parts": {"small_solar_panel": 3, "portable_battery": 1, "pipe": 2}, "text": "Power for lights and taps. The fridge stays cold on grey days."},
	"tables": {"name": "Barrel tables", "price": 250.0, "parts": {"plank": 8, "iron_hoop": 4}, "guests": 0.25, "text": "Somewhere to put your beer down. More people stay."},
	"stone": {"name": "Stone floor", "price": 400.0, "parts": {"large_stone": 10, "gravel": 10}, "guests": 0.15, "text": "No more mud on your boots."},
	"lights": {"name": "Hipster string lights", "price": 200.0, "parts": {"beam": 2, "copper": 4, "glass_batch": 2}, "guests": 0.25, "needs": "solar", "text": "They come for the lights and stay for the beer."},
	"taps": {"name": "Tap bar", "price": 900.0, "parts": {"plank": 8, "iron_hoop": 4, "tap": 3, "pipe": 2}, "needs": "solar", "text": "Pour from kegs. Needs one of your staff to run it."},
}


static func is_legal(ts, spot: String) -> bool:
	return bool(ts.stops.get(spot, {}).get("permit", false))


static func has(ts, spot: String, id: String) -> bool:
	return bool((ts.stops.get(spot, {}).get("up", {}) as Dictionary).get(id, false))


# ── The permit ───────────────────────────────────────────────────────────────

## What the ranger wants to see: [{ok, text}].
static func permit_checks(ts, spot: String) -> Array:
	var s: Dictionary = ts.stop(spot)
	var fans := int(s.get("fans_total", 0))
	var clean := int(s.get("clean_days", 0))
	return [
		{"ok": int(s.get("trash_cans", 0)) > 0, "text": "A trash can"},
		{"ok": clean >= PERMIT_CLEAN_DAYS, "text": "%d clean days in a row (%d so far)" % [PERMIT_CLEAN_DAYS, mini(clean, PERMIT_CLEAN_DAYS)]},
		{"ok": fans >= PERMIT_FANS, "text": "%d guests who want to see the brewery (%d so far)" % [PERMIT_FANS, mini(fans, PERMIT_FANS)]},
	]


static func permit_block_reason(ts, spot: String) -> String:
	if not Trails.is_taproom(spot) or not ts.stops.has(spot):
		return "Set up the spot first."
	if is_legal(ts, spot):
		return "Already legal."
	if not permit_checks(ts, spot).all(func(c): return bool(c.ok)):
		return "The ranger isn't convinced yet."
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(PERMIT_PRICE):
		return "The permit costs $%d." % int(PERMIT_PRICE)
	return ""


static func get_permit(ts, spot: String) -> String:
	var why := permit_block_reason(ts, spot)
	if why != "":
		return why
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if econ:
		econ.spend_money(PERMIT_PRICE)
	var s: Dictionary = ts.stops[spot]
	s["permit"] = true
	s["up"] = {}
	s["kegs"] = []
	s["coming"] = []
	s["worker"] = ""
	ts._note("%s is legal now. It's on the trail map." % Trails.spot_name(spot))
	ts.changed.emit()
	return ""


# ── Building it up ───────────────────────────────────────────────────────────

## What a piece is made of: [{name, need, have}].
static func parts_of(ts, id: String) -> Array:
	var inv = ts.get_node_or_null("/root/CraftingInventory")
	var out: Array = []
	for k in UPGRADES[id].parts:
		var nm := str(k)
		for item in CraftingDatabase.all_items():
			if item.inventory_var == k:
				nm = item.display_name
		out.append({"name": nm, "need": int(UPGRADES[id].parts[k]), "have": int(inv.get_count(k)) if inv else 0})
	return out


## `made` = from your own materials, else bought.
static func build_block_reason(ts, spot: String, id: String, made: bool = false) -> String:
	if not is_legal(ts, spot):
		return "Get the permit first."
	if has(ts, spot, id):
		return "Already built."
	var u: Dictionary = UPGRADES[id]
	if u.has("needs") and not has(ts, spot, str(u.needs)):
		return "Needs the %s first." % str(UPGRADES[u.needs].name).to_lower()
	if made:
		return "" if parts_of(ts, id).all(func(p): return p.have >= p.need) else "Not enough materials yet."
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(float(u.price)):
		return "Costs $%d." % int(u.price)
	return ""


static func build(ts, spot: String, id: String, made: bool = false) -> String:
	var why := build_block_reason(ts, spot, id, made)
	if why != "":
		return why
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if made:
		for k in UPGRADES[id].parts:
			ts.get_node("/root/CraftingInventory").remove(k, int(UPGRADES[id].parts[k]))
	elif econ:
		econ.spend_money(float(UPGRADES[id].price))
	ts.stops[spot]["up"][id] = true
	ts.changed.emit()
	return ""


## How much busier a legal spot is than a secret one.
static func crowd(ts, spot: String) -> float:
	if not is_legal(ts, spot):
		return 1.0
	var m := 1.0
	for id in UPGRADES:
		if has(ts, spot, id):
			m += float(UPGRADES[id].get("guests", 0.0))
	return CROWD * m


# ── Who runs it ──────────────────────────────────────────────────────────────

## Whoever's posted here, or null. Joining a team or leaving the brewery ends the post.
static func worker(ts, spot: String) -> Employee:
	var eid := str(ts.stops.get(spot, {}).get("worker", ""))
	var sr = ts.get_node_or_null("/root/StaffRoster")
	if eid == "" or sr == null:
		return null
	var e: Employee = sr.get_employee(eid)
	return e if e != null and e.team_id == "" else null


## Is this person out in the woods today (so not behind the bar at the brewery)?
static func is_posted(ts, eid: String) -> bool:
	for spot in ts.stops:
		var e := worker(ts, str(spot))
		if e != null and e.id == eid:
			return true
	return false


## Staff who could take it: not on a team, not at another taproom.
static func free_staff(ts) -> Array:
	var sr = ts.get_node_or_null("/root/StaffRoster")
	return sr.unassigned().filter(func(e): return not is_posted(ts, e.id)) if sr else []


static func post_worker(ts, spot: String, eid: String) -> String:
	if not is_legal(ts, spot):
		return "Get the permit first."
	if eid != "" and not free_staff(ts).any(func(e): return e.id == eid):
		return "They're busy somewhere else."
	ts.stops[spot]["worker"] = eid
	ts.changed.emit()
	return ""


# ── Kegs ─────────────────────────────────────────────────────────────────────

## Full kegs in the brewery nobody's using: the fullest of each beer.
static func kegs_ready(tree: SceneTree) -> Array:
	var best: Dictionary = {}
	var st = tree.get_first_node_in_group("release_station")
	var taken = st.find_keg() if st else null
	for k in tree.get_nodes_in_group("beer_kegs"):
		if k != taken and not k.is_queued_for_deletion() and k.state == KEG_FULL and k.pints_in_keg >= 1.0 \
				and not k.is_being_carried and not k.is_on_tap and not k.has_meta("patio_bay"):
			var beer := str(k.batch_data.get("recipe_name", "Beer"))
			if not best.has(beer) or k.pints_in_keg > best[beer].pints_in_keg:
				best[beer] = k
	return best.values()


static func keg_block_reason(ts, spot: String) -> String:
	if not has(ts, spot, "taps"):
		return "No taps there yet."
	var s: Dictionary = ts.stops[spot]
	if (s.kegs as Array).size() + (s.coming as Array).size() >= KEGS_MAX:
		return "Room for %d kegs, and it has them." % KEGS_MAX
	return ""


## Send a keg out: it's on tap tomorrow. The empty stays home to be washed.
static func send_keg(ts, spot: String, keg) -> String:
	var why := keg_block_reason(ts, spot)
	if why != "":
		return why
	if keg == null or keg.state != KEG_FULL:
		return "That keg isn't full."
	ts.stops[spot]["coming"].append({"beer": str(keg.batch_data.get("recipe_name", "Beer")), "q": keg.quality_score, "pints": keg.pints_in_keg})
	keg.empty_keg()
	ts.changed.emit()
	return ""


static func pints_left(ts, spot: String) -> int:
	var n := 0.0
	for k in ts.stops.get(spot, {}).get("kegs", []):
		n += float(k.pints)
	return int(n)


# ── A day there (Trails.simulate_spot_day) ───────────────────────────────────

## Pour for up to `guests` people. Returns {poured, cash, fans, beers}.
static func pour(ts, spot: String, guests: int) -> Dictionary:
	var out := {"poured": 0, "cash": 0.0, "fans": 0.0, "beers": {}}
	var s: Dictionary = ts.stops[spot]
	if not is_legal(ts, spot):
		return out
	(s.kegs as Array).append_array(s.coming)
	s["coming"] = []
	if not has(ts, spot, "taps") or worker(ts, spot) == null:
		return out
	# with an empty fridge everybody asks for a pint
	var want: int = maxi(int(ceil(guests * DRAFT_SHARE)), guests - ts.fridge_cans(spot))
	for k in s.kegs:
		var n: int = mini(want - int(out.poured), int(k.pints))
		if n <= 0:
			continue
		k["pints"] = float(k.pints) - n
		out.poured = int(out.poured) + n
		out.cash = float(out.cash) + n * PINT_PAY * (0.5 + float(k.q) / 100.0) / 1.25
		out.fans = float(out.fans) + n * Trails.curious_share(float(k.q))
		out.beers[k.beer] = int(out.beers.get(k.beer, 0)) + n
	s["kegs"] = (s.kegs as Array).filter(func(k): return float(k.pints) >= 1.0)
	if int(out.poured) > 0 and (s.kegs as Array).is_empty():
		ts._note("The taps at %s ran dry." % Trails.spot_name(spot))
	return out


## Closing time: whoever's working cleans up and sends the money home.
static func close_up(ts, spot: String) -> void:
	var s: Dictionary = ts.stops[spot]
	s["banked"] = 0.0
	if not is_legal(ts, spot) or worker(ts, spot) == null:
		return
	s["litter"] = 0
	s["trash"] = 0
	s["banked"] = float(s.cash)
	s["cash"] = 0.0
	s.since["banked"] = float(s.since.get("banked", 0.0)) + float(s.banked)
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if econ and float(s.banked) > 0.0:
		econ.add_money(float(s.banked))


## The ranger drops by a legal spot: he only minds a mess.
static func ranger_checks(ts, spot: String) -> void:
	if int(ts.stops[spot].litter) <= Trails.LITTER_OK:
		return
	var econ = ts.get_node_or_null("/root/EconomyManager")
	if econ:
		econ.spend_money(MESS_FINE)
	var msg := "The ranger found litter at %s. Fined $%d." % [Trails.spot_name(spot), int(MESS_FINE)]
	ts._note(msg)
	ts._toast(msg)
