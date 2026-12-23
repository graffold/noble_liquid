# floor_inventory.gd — Autoload singleton. Register as "FloorInventory".
#
# Tracks both *placed* items (on the floor in the world) and *in-storage*
# items (owned but not yet placed). Use is simple: add / place / remove.
# See FloorItemsDatabase for the full catalogue.
extends Node

signal changed

## Dictionary shaped as:
##   counts[inventory_var] = { "placed": int, "storage": int }
var counts: Dictionary = {}

## Dirty glassware waiting at the dishwasher: dirty_glasses[glass_var] = int.
## A glass leaves `storage` when poured into, becomes dirty when the customer is
## done, and returns to `storage` when washed.
var dirty_glasses: Dictionary = {}

## Which staging rack each dirty glass should wash back to:
##   dirty_area[area_id][glass_var] = int   ("" = it came from the cabinet)
## Kept in step with dirty_glasses so washed glasses return to their OG rack.
var dirty_area: Dictionary = {}
## Glasses currently "out" (poured from a rack, not yet dirty), by origin rack:
##   glass_out_area[glass_var][area_id] = int
var glass_out_area: Dictionary = {}

## Bar glass staging rack: glass_staging[area_id][glass_var] = int. The player
## stocks it from the main cabinet; all taps pour from it. ONE rack ("area1")
## feeds all 4 taps. Kept here (not on the node) so it saves with inventory.
var glass_staging: Dictionary = {}

func _ready() -> void:
	for it in FloorItemsDatabase.all_items():
		if not counts.has(it.inventory_var):
			counts[it.inventory_var] = {"placed": 0, "storage": 0}

	# Starting-brewery defaults (from "2 worldbuilding" — 5 BBL, 4 FMTs, 2 BBTs)
	_set_placed("fmt_5", 4)
	_set_placed("bbt_5", 2)
	# Starting glassware — three types so the player chooses + stocks (per design):
	#   Shaker Pint + Nonic Pint  → STACKABLE (pack many per rack)
	#   Pilsner Glass             → shaped/non-stackable (takes more rack space)
	# All of it starts in the Glass Storage cabinet — taps pour straight from storage
	_set_storage("shaker_pint",   40)   # (the old bar staging rack is gone — all in the cabinet)
	_set_storage("nonic_pint",    24)
	_set_storage("pilsner_glass", 18)
	_set_storage("table",       4)
	_set_storage("bar_stool",   10)
	_set_storage("tap_handle",  4)
	# Brewery equipment — scale and staging area come with the starter brewery,
	# placed to the right of the brewhouse. Malt silo is a later upgrade.
	_set_placed("grain_scale",       1)
	_set_placed("malt_staging_area", 1)
	_set_placed("hop_scale",         1)
	_set_placed("hop_staging_area",  1)
	# Logistics — starter brewery comes with a few pallets and a jack
	_set_storage("pallet",           6)
	_set_placed("pallet_jack",       1)

func _set_placed(inv_var: String, n: int) -> void:
	if counts.has(inv_var): counts[inv_var]["placed"] = n

func _set_storage(inv_var: String, n: int) -> void:
	if counts.has(inv_var): counts[inv_var]["storage"] = n

func placed(inv_var: String) -> int:
	return counts.get(inv_var, {}).get("placed", 0)

func in_storage(inv_var: String) -> int:
	return counts.get(inv_var, {}).get("storage", 0)

func total(inv_var: String) -> int:
	return placed(inv_var) + in_storage(inv_var)

func add_to_storage(inv_var: String, n: int = 1) -> void:
	if not counts.has(inv_var): counts[inv_var] = {"placed": 0, "storage": 0}
	counts[inv_var]["storage"] += n
	changed.emit()

func place_one(inv_var: String) -> bool:
	if in_storage(inv_var) <= 0: return false
	counts[inv_var]["storage"] -= 1
	counts[inv_var]["placed"]  += 1
	changed.emit()
	return true

func remove_one(inv_var: String) -> bool:
	if placed(inv_var) <= 0: return false
	counts[inv_var]["placed"]  -= 1
	counts[inv_var]["storage"] += 1
	changed.emit()
	return true

# ─── Glassware: clean ↔ dirty cycle ──────────────────────────────────────────

## Take ONE clean glass of this type out of storage (poured into / served).
## Returns false if none are clean. The glass is "in use" until soiled.
func take_clean_glass(glass_var: String) -> bool:
	if in_storage(glass_var) <= 0:
		return false
	counts[glass_var]["storage"] -= 1
	changed.emit()
	return true

## A used glass goes to the dirty pile at the dishwasher, tagged with the rack it
## was poured from so washing can return it there.
func soil_glass(glass_var: String, n: int = 1) -> void:
	if glass_var == "" or n <= 0:
		return
	dirty_glasses[glass_var] = int(dirty_glasses.get(glass_var, 0)) + n
	for _i in n:
		var area_id := _pop_glass_origin(glass_var)   # "" if it came from the cabinet
		var da: Dictionary = dirty_area.get(area_id, {})
		da[glass_var] = int(da.get(glass_var, 0)) + 1
		dirty_area[area_id] = da
	changed.emit()

## Records that a glass was poured FROM a rack (so it can wash back there).
func _push_glass_origin(area_id: String, glass_var: String) -> void:
	var m: Dictionary = glass_out_area.get(glass_var, {})
	m[area_id] = int(m.get(area_id, 0)) + 1
	glass_out_area[glass_var] = m

## Claims one "out" glass of this type, returning the rack it came from ("" none).
func _pop_glass_origin(glass_var: String) -> String:
	var m: Dictionary = glass_out_area.get(glass_var, {})
	for a in m.keys():
		if int(m[a]) > 0:
			m[a] = int(m[a]) - 1
			glass_out_area[glass_var] = m
			return String(a)
	return ""

func dirty_glass_count(glass_var: String) -> int:
	return int(dirty_glasses.get(glass_var, 0))

func total_dirty_glasses() -> int:
	var t := 0
	for k in dirty_glasses:
		t += int(dirty_glasses[k])
	return t

## List of dirty glass types for the dishwasher UI: [{var, display_name, count}].
func dirty_glass_list() -> Array:
	var out: Array = []
	for k in dirty_glasses:
		var c := int(dirty_glasses[k])
		if c <= 0:
			continue
		out.append({"var": k, "display_name": _glass_display_name(k), "count": c})
	return out

## Wash every dirty glass. Each one returns to the SAME staging rack it was poured
## from (serve-ready); if that rack is full — or the glass came from the cabinet —
## it goes back to the cabinet. Returns how many were cleaned.
func clean_all_glasses() -> int:
	var cleaned := 0
	for area_id in dirty_area.keys():
		var gmap: Dictionary = dirty_area[area_id]
		for gv in gmap.keys():
			var c := int(gmap[gv])
			if c <= 0:
				continue
			cleaned += c
			var remaining := c
			# Return to the original rack first (unless it came from the cabinet).
			if String(area_id) != "":
				var put := mini(remaining, staging_room_for(String(area_id), String(gv)))
				if put > 0:
					var s := staging_stock(String(area_id))
					s[gv] = int(s.get(gv, 0)) + put
					remaining -= put
			# Overflow (or cabinet-origin) → back into the cabinet.
			if remaining > 0:
				if not counts.has(gv):
					counts[gv] = {"placed": 0, "storage": 0}
				counts[gv]["storage"] += remaining
	dirty_area = {}
	dirty_glasses = {}
	if cleaned > 0:
		changed.emit()
	return cleaned

## Hand-blown glasses are stored under a namespaced key "blown:<var>" so they
## flow through the (string-keyed) staging / dirty / count systems unchanged
## while staying a DISTINCT stock from default/purchased glasses. These helpers
## resolve the underlying glass type for display, footprint, and matching.
const BLOWN_PREFIX := "blown:"

static func is_blown(glass_var: String) -> bool:
	return glass_var.begins_with(BLOWN_PREFIX)

static func base_glass_var(glass_var: String) -> String:
	return glass_var.trim_prefix(BLOWN_PREFIX) if glass_var.begins_with(BLOWN_PREFIX) else glass_var

func _glass_display_name(glass_var: String) -> String:
	var base := base_glass_var(glass_var)
	for it in FloorItemsDatabase.all_items():
		if it.inventory_var == base:
			return (it.display_name + " (yours)") if is_blown(glass_var) else it.display_name
	return glass_var

# ─── Bar glass staging (one area per two taps) ───────────────────────────────

func staging_stock(area_id: String) -> Dictionary:
	if not glass_staging.has(area_id):
		glass_staging[area_id] = {}
	return glass_staging[area_id]

func staging_count(area_id: String, glass_var: String) -> int:
	return int(staging_stock(area_id).get(glass_var, 0))

func staging_total(area_id: String) -> int:
	var t := 0
	for k in staging_stock(area_id):
		t += int(staging_stock(area_id)[k])
	return t

# ─── Staging rack footprint capacity ─────────────────────────────────────────
# A bar staging rack only has so much room. Stackable glasses nest (0.25 units
# each), shaped glasses take a full unit — so stocking stackable glassware fits
# far more pours per rack. stock_to_staging() enforces this cap.
const STAGING_FOOTPRINT_CAP: float = 24.0   # one rack now feeds all 4 taps

## Footprint capacity of one staging rack (method form for dynamic callers).
func staging_footprint_cap() -> float:
	return STAGING_FOOTPRINT_CAP

## Rack space currently used by glasses staged at this area.
func staging_used_footprint(area_id: String) -> float:
	var u := 0.0
	var s := staging_stock(area_id)
	for k in s:
		u += float(int(s[k])) * FloorItemsDatabase.footprint(base_glass_var(k))
	return u

## Rack space still free at this area (>= 0).
func staging_free_footprint(area_id: String) -> float:
	return maxf(0.0, STAGING_FOOTPRINT_CAP - staging_used_footprint(area_id))

## How many MORE of this glass type fit in the area's remaining rack space.
func staging_room_for(area_id: String, glass_var: String) -> int:
	var fp := FloorItemsDatabase.footprint(base_glass_var(glass_var))
	if fp <= 0.0:
		return 9999
	return int(floor(staging_free_footprint(area_id) / fp))

## Glasses staged at this area, as [{var, name, count}] — what a pour can use.
func staging_options(area_id: String) -> Array:
	var out: Array = []
	var s := staging_stock(area_id)
	for k in s:
		var c := int(s[k])
		if c > 0:
			out.append({"var": k, "name": _glass_display_name(k), "count": c})
	return out

## Take one staged glass (poured into). Returns false if that type is empty here.
func staging_take(area_id: String, glass_var: String) -> bool:
	var s := staging_stock(area_id)
	if int(s.get(glass_var, 0)) <= 0:
		return false
	s[glass_var] = int(s[glass_var]) - 1
	_push_glass_origin(area_id, glass_var)   # remember the rack for wash-back
	changed.emit()
	return true

## Move clean glasses from the cabinet into a staging area. Capped by both the
## cabinet stock AND the area's remaining rack footprint. Returns # moved.
func stock_to_staging(area_id: String, glass_var: String, n: int = 1) -> int:
	var moved := mini(n, mini(in_storage(glass_var), staging_room_for(area_id, glass_var)))
	if moved <= 0:
		return 0
	counts[glass_var]["storage"] -= moved
	var s := staging_stock(area_id)
	s[glass_var] = int(s.get(glass_var, 0)) + moved
	changed.emit()
	return moved

## Move staged glasses directly from one rack to another (capped by the source
## stock AND the destination rack's remaining footprint). Returns # moved.
func move_staging(from_area: String, to_area: String, glass_var: String, n: int = 1) -> int:
	if from_area == to_area:
		return 0
	var from_s := staging_stock(from_area)
	var have := int(from_s.get(glass_var, 0))
	var moved := mini(n, mini(have, staging_room_for(to_area, glass_var)))
	if moved <= 0:
		return 0
	from_s[glass_var] = have - moved
	var to_s := staging_stock(to_area)
	to_s[glass_var] = int(to_s.get(glass_var, 0)) + moved
	changed.emit()
	return moved

## Move staged glasses back to the cabinet. Returns # moved.
func unstock_from_staging(area_id: String, glass_var: String, n: int = 1) -> int:
	var s := staging_stock(area_id)
	var moved := mini(n, int(s.get(glass_var, 0)))
	if moved <= 0:
		return 0
	s[glass_var] = int(s[glass_var]) - moved
	add_to_storage(glass_var, moved)   # emits changed
	return moved

# ─── Used glasses out on the floor (taproom bus-tub loop) ───────────────────
# A customer's finished (or abandoned) glass is LEFT where they drank it — on the
# bar or their table — until the player walks over and picks it up (E). Carried
# glasses go into the glass sink (dishwasher) — only then are they "dirty glasses"
# that Wash All cleans. Each entry keeps the pint it held (PintGlassView look) +
# how much beer is still in it, so a disliked beer shows as a half-full glass.
signal glasses_changed
const CARRY_MAX: int = 6
## { "pint": <PintGlassView.to_save dict>, "x", "y", "frac" }
var loose_glasses: Array = []
## { "pint": ..., "frac" }
var carried_glasses: Array = []
## Runtime-only look (with Colors + logo texture) per loose/carried entry id.
var _live_pints: Dictionary = {}
var _next_glass_id: int = 1

func leave_glass(pint: Dictionary, pos: Vector2, frac: float) -> void:
	var id := _next_glass_id
	_next_glass_id += 1
	_live_pints[id] = pint
	loose_glasses.append({"id": id, "pint": PintGlassView.to_save(pint), "x": pos.x, "y": pos.y,
		"frac": clampf(frac, 0.0, 1.0), "age": 0.0})
	glasses_changed.emit()

## GRACE: a left glass only starts to hurt the taproom's reputation after it has sat
## this long (taproom-open seconds; LooseGlassesView ages them).
const GLASS_GRACE_SEC: float = 120.0

func age_loose_glasses(dt: float) -> void:
	for e in loose_glasses:
		e["age"] = float(e.get("age", 0.0)) + dt

## Glasses left out past their grace time.
func neglected_glass_count() -> int:
	var n := 0
	for e in loose_glasses:
		if float(e.get("age", 0.0)) >= GLASS_GRACE_SEC:
			n += 1
	return n

## The pint to DRAW for an entry (the live one with its logo when we still have it).
func glass_pint(entry: Dictionary) -> Dictionary:
	var id := int(entry.get("id", 0))
	if _live_pints.has(id):
		return _live_pints[id]
	return PintGlassView.from_save(entry.get("pint", {}))

## Pick up every loose glass within `radius` of `pos`, up to the carry limit.
## Returns how many were picked up (0 if hands are full or none in reach).
func pick_up_glasses_near(pos: Vector2, radius: float) -> int:
	var got := 0
	for i in range(loose_glasses.size() - 1, -1, -1):
		if carried_glasses.size() >= CARRY_MAX:
			break
		var e: Dictionary = loose_glasses[i]
		if Vector2(float(e["x"]), float(e["y"])).distance_to(pos) <= radius:
			carried_glasses.append({"id": e.get("id", 0), "pint": e["pint"], "frac": e["frac"]})
			loose_glasses.remove_at(i)
			got += 1
	if got > 0:
		glasses_changed.emit()
	return got

func nearest_loose_glass(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var bd := INF
	for e in loose_glasses:
		var d := Vector2(float(e["x"]), float(e["y"])).distance_to(pos)
		if d < bd:
			bd = d
			best = e
	return best

## Tip the carried glasses into the glass sink: leftover beer is dumped, each glass
## joins the dirty pile (washed later with Wash All). Returns {glasses, beer_oz}.
func sink_carried_glasses() -> Dictionary:
	var n := 0
	var oz := 0.0
	for e in carried_glasses:
		var p: Dictionary = e.get("pint", {})
		var look: Dictionary = p.get("look", {}) if p.get("look") is Dictionary else {}
		oz += float(look.get("liquid_oz", 14.0)) * float(e.get("frac", 0.0))
		soil_glass(str(p.get("glass_id", "shaker_pint")))
		_live_pints.erase(int(e.get("id", 0)))
		n += 1
	carried_glasses.clear()
	if n > 0:
		glasses_changed.emit()
		changed.emit()
	return {"glasses": n, "beer_oz": oz}

## A hired bartender collects every empty and washes the lot. Returns glasses washed.
func staff_tidy_glasses() -> int:
	for e in loose_glasses:
		soil_glass(str((e.get("pint", {}) as Dictionary).get("glass_id", "shaker_pint")))
		_live_pints.erase(int(e.get("id", 0)))
	loose_glasses.clear()
	glasses_changed.emit()
	return clean_all_glasses()

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"counts": counts.duplicate(true),
		"dirty_glasses": dirty_glasses.duplicate(true),
		"dirty_area": dirty_area.duplicate(true),
		"glass_out_area": glass_out_area.duplicate(true),
		"glass_staging": glass_staging.duplicate(true),
		"loose_glasses": loose_glasses.duplicate(true),
		"carried_glasses": carried_glasses.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	var saved = data.get("counts", {})
	for key in saved:
		counts[key] = saved[key]
	dirty_glasses = (data.get("dirty_glasses", {}) as Dictionary).duplicate(true)
	loose_glasses = (data.get("loose_glasses", []) as Array).duplicate(true)
	carried_glasses = (data.get("carried_glasses", []) as Array).duplicate(true)
	_live_pints.clear()
	for e in loose_glasses + carried_glasses:
		_next_glass_id = maxi(_next_glass_id, int(e.get("id", 0)) + 1)
	glasses_changed.emit()
	glass_out_area = (data.get("glass_out_area", {}) as Dictionary).duplicate(true)
	if data.has("dirty_area"):
		dirty_area = (data.get("dirty_area", {}) as Dictionary).duplicate(true)
	else:
		# Older save: no origin recorded — send existing dirty glasses to the cabinet.
		dirty_area = {}
		if not dirty_glasses.is_empty():
			dirty_area[""] = dirty_glasses.duplicate(true)
	if data.has("glass_staging"):
		glass_staging = (data.get("glass_staging", {}) as Dictionary).duplicate(true)
	# Staging is retired — glasses now pour straight from storage. Fold any
	# previously-staged glasses back into the cabinet so they're not stranded.
	if not glass_staging.is_empty():
		for area_id in glass_staging.keys():
			var s: Dictionary = glass_staging[area_id]
			for gv in s.keys():
				var c := int(s[gv])
				if c > 0:
					add_to_storage(String(gv), c)
		glass_staging = {}


# ─── Seating / Glassware Rule ────────────────────────────────────────────────
# DESIGN RULE: every seat in the taproom needs AT LEAST 2 pint glasses on
# hand. Whenever the player adds a table, bench, stool, or chair, they
# should also add pint-glass storage so the ratio stays ≥ 2.0.
# Pint glass = Shaker Pint or Nonic Pint (the two baseline "pint" types).

const GLASSES_PER_SEAT: int = 2

## How many seats each piece of furniture provides.
const SEATS_PER_ITEM: Dictionary = {
	# New distinct types
	"table_4top":       4,   # standard 4-top table (chairs separate)
	"chair_dining":     1,
	"table_hightop":    4,   # high-top — typically 2–4 stools
	"booth_2":          4,   # 2-seat per side = 4 total
	"booth_4":          6,   # large corner booth
	"bar_counter_seat": 1,
	# Legacy / generic
	"table":     4,
	"bench":     2,
	"stool":     1,
	"chair":     1,
	"bar_stool": 1,
	# Outdoor seating (Construction skill tree)
	"fire_pit":             4,   # gather-round-the-fire bench seating
	"outdoor_picnic_table": 6,
}

## Total seats currently placed in the brewery / taproom.
func count_seats() -> int:
	var total_count = 0
	for key in SEATS_PER_ITEM.keys():
		total_count += placed(key) * SEATS_PER_ITEM[key]
	return total_count

## Total pint glasses OWNED (placed + in storage + dirty). Shaker and Nonic
## count. Dirty/in-use glasses are still owned — they just need a wash — so the
## seating rule stays stable as glasses cycle through the dishwasher.
func count_pint_glasses() -> int:
	var total_count = 0
	# Both default AND hand-blown ("blown:") pint glasses count toward the rule.
	var pint_keys := ["shaker_pint", "nonic_pint", "blown:shaker_pint", "blown:nonic_pint"]
	for key in pint_keys:
		total_count += placed(key) + in_storage(key) + dirty_glass_count(key)
	# Glasses staged at the bar are owned too.
	for area in glass_staging:
		for key in pint_keys:
			total_count += int(glass_staging[area].get(key, 0))
	return total_count

## Minimum pint glasses required for the current seat count.
func required_pint_glasses() -> int:
	return count_seats() * GLASSES_PER_SEAT

## Positive = short this many glasses. Zero or negative = all good.
func pint_glass_shortage() -> int:
	return max(0, required_pint_glasses() - count_pint_glasses())

## Human-readable rule status for UIs.
func rule_status_text() -> String:
	var seats = count_seats()
	var have  = count_pint_glasses()
	var need  = required_pint_glasses()
	if seats == 0:
		return "No seats placed yet. Remember: every seat needs 2 pint glasses in storage."
	if have >= need:
		return "✓ %d seats / %d pint glasses (need %d — OK)" % [seats, have, need]
	return "⚠  Short by %d pint glasses — %d seats require %d, have %d." % [need - have, seats, need, have]

## Returns true if the player can legally add another seating item of the
## given type without violating the 2-glasses-per-seat rule. Used by future
## furniture-placement UI to block placement with a warning.
func can_place_seating(inv_var: String) -> bool:
	if not SEATS_PER_ITEM.has(inv_var):
		return true   # not a seating item — always OK
	var new_seats = count_seats() + SEATS_PER_ITEM[inv_var]
	return count_pint_glasses() >= new_seats * GLASSES_PER_SEAT
