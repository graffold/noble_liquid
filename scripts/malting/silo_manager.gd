# silo_manager.gd — Autoload "SiloManager".
#
# Grain silos store finished malt in bulk (one grain type per silo). A silo is
# filled from the malt house, by a supplier delivery, or by tipping bags in, and is drained by
# brewing — when you weigh out a recipe, any malt that's sitting in a silo can be
# "pulled" instantly at 100% accuracy instead of moving 50 lb bags on the scale.
#
# Rules (locked w/ user):
#  - One grain type per silo. The type is set when the silo is first filled and
#    CANNOT be changed until the silo drains to 0 lbs (no manual dumping) — at
#    which point grain_var clears and the silo is reassignable.
#  - Capacities: small 50k, medium 100k, large 150k lbs.
#  - Players buy/build as many silos as they want.
#
# This autoload is the single source of truth for silo contents and is saved via
# SaveSystem key "silos". The visual silos outside (silo_yard.gd) and the brewer's
# desk inventory tab both read from here; the weigh-grain mini-game pulls from here.
extends Node

signal changed

const CAPACITY := { "small": 50000.0, "medium": 100000.0, "large": 150000.0 }
const SIZE_NAME := { "small": "Small Silo", "medium": "Medium Silo", "large": "Large Silo" }
const SIZE_COST := { "small": 3000.0, "medium": 6000.0, "large": 10000.0 }
const SIZE_ORDER: Array = ["small", "medium", "large"]

# Each silo: { id, size, grain_var, lbs, layers }. `layers` is an ORDERED FIFO
# list of { lbs, quality } — fill adds a layer on top, brewing drains from the
# bottom (oldest first). So 350 lbs of 4★ poured onto 500 lbs of 3★ comes back out
# as 3★ until that's gone, then 4★. `lbs` is the cached total.
var silos: Array = []
var _next_id: int = 1

func _ready() -> void:
	# Brand-new game (no save yet) starts with one small silo (the existing
	# Silo 1 outside). load_save_data() replaces this for a loaded game.
	if silos.is_empty():
		_add("small")

# ─── Creation / building ─────────────────────────────────────────────────────
func _add(size: String) -> int:
	if not CAPACITY.has(size):
		size = "small"
	var id := _next_id
	_next_id += 1
	silos.append({ "id": id, "size": size, "grain_var": "", "lbs": 0.0, "layers": [] })
	changed.emit()
	return id

## Buy + build a new silo. Charges money via EconomyManager. Returns the new
## silo id, or -1 if the size is invalid or the player can't afford it.
func build_silo(size: String) -> int:
	if not CAPACITY.has(size):
		return -1
	var cost := float(SIZE_COST.get(size, 0.0))
	var em = get_node_or_null("/root/EconomyManager")
	if em:
		if not em.can_afford(cost):
			return -1
		em.spend_money(cost)
	return _add(size)

# ─── Lookups ─────────────────────────────────────────────────────────────────
func get_silo(id: int) -> Dictionary:
	for s in silos:
		if int(s["id"]) == id:
			return s
	return {}

func capacity_of(silo: Dictionary) -> float:
	return float(CAPACITY.get(silo.get("size", "small"), 0.0))

func room_in(id: int) -> float:
	var s := get_silo(id)
	if s.is_empty():
		return 0.0
	return maxf(0.0, capacity_of(s) - float(s["lbs"]))

func display_name_for(id: int) -> String:
	var s := get_silo(id)
	if s.is_empty():
		return "Silo"
	return "%s #%d" % [SIZE_NAME.get(s["size"], "Silo"), id]

## Display name of the malt a grain_var refers to (via GrainDatabase).
static func grain_display(grain_var: String) -> String:
	if grain_var == "":
		return "Empty"
	for g in GrainDatabase.all_grains():
		if g.inventory_var == grain_var:
			return g.display_name
	return grain_var

## Silos currently holding >0 lbs of a grain.
func silos_with_grain(grain_var: String) -> Array:
	var out: Array = []
	for s in silos:
		if String(s["grain_var"]) == grain_var and float(s["lbs"]) > 0.0:
			out.append(s)
	return out

## Total lbs of a grain across every silo.
func total_lbs_of(grain_var: String) -> float:
	var t := 0.0
	for s in silos:
		if String(s["grain_var"]) == grain_var:
			t += float(s["lbs"])
	return t

## Silos that can RECEIVE this grain: empty ones, or ones already holding it
## that still have room.
func silos_accepting(grain_var: String) -> Array:
	var out: Array = []
	for s in silos:
		var gv := String(s["grain_var"])
		if (gv == "" or gv == grain_var) and (capacity_of(s) - float(s["lbs"])) > 0.1:
			out.append(s)
	return out

# ─── Fill / drain ────────────────────────────────────────────────────────────
## Put grain into a silo. Assigns the type if the silo is empty; rejects a
## mismatched type. Returns lbs ACCEPTED (caller bags any overflow).
func fill(id: int, grain_var: String, lbs: float, quality: float = MaltQuality.PURCHASED, homegrown: bool = true) -> float:
	var s := get_silo(id)
	if s.is_empty() or lbs <= 0.0 or grain_var == "":
		return 0.0
	var gv := String(s["grain_var"])
	if gv != "" and gv != grain_var:
		return 0.0
	var accept := minf(lbs, capacity_of(s) - float(s["lbs"]))
	if accept <= 0.0:
		return 0.0
	s["grain_var"] = grain_var
	var layers: Array = s["layers"]
	# Merge into the top layer if it's the same star band, else stack a new layer.
	if not layers.is_empty() and bool(layers[-1].get("home", true)) == homegrown and MaltQuality.star_count(float(layers[-1]["quality"])) == MaltQuality.star_count(quality):
		var last: Dictionary = layers[-1]
		last["quality"] = MaltQuality.blend(float(last["quality"]), float(last["lbs"]), quality, accept)
		last["lbs"] = float(last["lbs"]) + accept
	else:
		layers.append({ "lbs": accept, "quality": quality, "home": homegrown })
	s["lbs"] = float(s["lbs"]) + accept
	changed.emit()
	return accept

## Would this silo take the grain (empty, or already holding it with room left)?
func takes(id: int, grain_var: String) -> bool:
	return silos_accepting(grain_var).any(func(s): return int(s["id"]) == id)

## Is the next grain out from your own malt house?
func next_homegrown(id: int) -> bool:
	var layers: Array = get_silo(id).get("layers", [])
	return not layers.is_empty() and bool(layers[0].get("home", true))

## Quality of the NEXT grain out (bottom/oldest FIFO layer).
func next_quality(id: int) -> float:
	var s := get_silo(id)
	if s.is_empty():
		return MaltQuality.PURCHASED
	var layers: Array = s.get("layers", [])
	return float(layers[0]["quality"]) if not layers.is_empty() else MaltQuality.PURCHASED

## Lbs-weighted average quality across all layers.
func avg_quality(id: int) -> float:
	var s := get_silo(id)
	if s.is_empty():
		return MaltQuality.PURCHASED
	var tot := 0.0
	var qsum := 0.0
	for l in s.get("layers", []):
		tot += float(l["lbs"])
		qsum += float(l["lbs"]) * float(l["quality"])
	return (qsum / tot) if tot > 0.0 else MaltQuality.PURCHASED

## Star bands { "5": lbs, … } aggregated across layers (order-independent view).
func bands_of(id: int) -> Dictionary:
	var s := get_silo(id)
	var out: Dictionary = {}
	if s.is_empty():
		return out
	for l in s.get("layers", []):
		var sk := str(MaltQuality.star_count(float(l["quality"])))
		out[sk] = float(out.get(sk, 0.0)) + float(l["lbs"])
	return out

## Pull up to `lbs` of a grain, preferring `preferred_id` first then any other
## silo holding the same grain (the auto-fallback the user asked for). Emptied
## silos clear their type. Returns total lbs pulled (may be < lbs if silos run dry).
func pull_grain(grain_var: String, lbs: float, preferred_id: int = -1) -> float:
	if lbs <= 0.0 or grain_var == "":
		return 0.0
	var order: Array = []
	if preferred_id >= 0:
		var p := get_silo(preferred_id)
		if not p.is_empty() and String(p["grain_var"]) == grain_var and float(p["lbs"]) > 0.0:
			order.append(p)
	for s in silos_with_grain(grain_var):
		if not order.has(s):
			order.append(s)

	var pulled := 0.0
	for s in order:
		if pulled >= lbs:
			break
		pulled += _drain_silo(s, lbs - pulled)
	if pulled > 0.0:
		changed.emit()
	return pulled

## Drain up to `want` lbs from a silo, bottom (oldest) layer first. Clears the
## silo's type when it empties. Returns lbs drained.
func _drain_silo(s: Dictionary, want: float) -> float:
	if want <= 0.0:
		return 0.0
	var layers: Array = s.get("layers", [])
	var drained := 0.0
	while (want - drained) > 0.001 and not layers.is_empty():
		var front: Dictionary = layers[0]
		var fl := float(front["lbs"])
		var take := minf(fl, want - drained)
		front["lbs"] = fl - take
		drained += take
		if float(front["lbs"]) <= 0.001:
			layers.pop_front()
	s["lbs"] = maxf(0.0, float(s["lbs"]) - drained)
	if float(s["lbs"]) <= 0.001 or layers.is_empty():
		s["lbs"] = 0.0
		s["layers"] = []
		s["grain_var"] = ""   # drained → reassignable
	return drained

# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "silos": silos.duplicate(true), "next_id": _next_id }

func load_save_data(data: Dictionary) -> void:
	silos = (data.get("silos", []) as Array).duplicate(true)
	_next_id = int(data.get("next_id", 1))
	if _next_id < 1:
		_next_id = 1
	# Migrate pre-layers saves: synthesize a single layer from lbs + old quality.
	for s in silos:
		if not (s is Dictionary):
			continue
		if not s.has("layers") or (s.get("layers", []) as Array).is_empty():
			var lbs := float(s.get("lbs", 0.0))
			if lbs > 0.0:
				s["layers"] = [ { "lbs": lbs, "quality": float(s.get("quality", MaltQuality.PURCHASED)) } ]
			else:
				s["layers"] = []
	changed.emit()
