# pump_state.gd — Autoload "PumpState" (class_name Pumps).
#
# Wear + maintenance for EVERY pump in the game (user 11-17):
#   • "wort_pump"      — the kettle's wort pump (knockout / whirlpool). Can DEADHEAD.
#   • "cip_pump"       — the wheeled CIP pump cart. Can't deadhead: normal wear only.
#   • "de_filter_<id>" — the pump on each DE filter skid. A pressure blowout
#                        strains its seal like a deadhead.
#
# Each pump has two wear parts (0 = new … 100 = gone):
#   SEALS   — the pump's seals. Deadheading cooks them fast (heat + pressure).
#   GASKETS — the gaskets on the pump head's fittings. Wear slowly with use.
# NORMAL WEAR: every use (a brew's knockout, a CIP cycle, a filter run) wears both
# a little. DEADHEADING wears the seal much faster (and the gaskets a bit).
#   ≥ LEAK_AT seal → it LEAKS: a puddle on the floor under the pump after each use
#                    (the inspector will find it).
#   = 100 either   → the pump has FAILED: the CIP pump and DE filters won't run,
#                    the wort pump knocks out at half speed.
# MAINTENANCE (user 11-17): ONE job — "Replace seals and gaskets" — uses one
#   Seal & Gasket Kit (metal shop) and resets BOTH parts to new. The pump can't be
#   in use: a brewhouse pump (the wort pump) can't be serviced during ANY stage of
#   a brew day; the CIP pump not during a CIP; a filter pump not mid-run.
# Old saves: the wort pump's old pump_damage becomes seal wear.
class_name Pumps
extends Node

signal changed(pump_id: String)

const MAX_WEAR: float = 100.0
const LEAK_AT: float = 70.0
## Normal wear per use: [seal, gaskets]
const USE_WEAR: Dictionary = {
	"wort_pump": [2.0, 1.5],    # per brew (~50 brews to wear out a seal)
	"cip_pump":  [1.0, 0.75],   # per CIP phase (caustic, sani)
	"de_filter": [2.0, 1.5],    # per filter run
}
## Of every point of deadhead damage, this much also goes to the gaskets.
const DEADHEAD_GASKET_SHARE: float = 0.35
## A DE filter blowout jolts its pump's seal by this much.
const BLOWOUT_SEAL_HIT: float = 10.0

const KIT_ITEM: String = "seal_gasket_kit"
const KIT_NAME: String = "Seal & Gasket Kit"
const SERVICE_MINUTES: float = 60.0

## pump_id → { "seal": float, "gasket": float }
var pumps: Dictionary = {}

func _entry(id: String) -> Dictionary:
	if not pumps.has(id):
		pumps[id] = {"seal": 0.0, "gasket": 0.0}
	return pumps[id]

func has_pump(id: String) -> bool:
	return pumps.has(id)

func seal(id: String) -> float:
	return float((pumps.get(id, {}) as Dictionary).get("seal", 0.0))   # reading never creates an entry

func gasket(id: String) -> float:
	return float((pumps.get(id, {}) as Dictionary).get("gasket", 0.0))

## Overall damage 0–100 (the worse of the two parts).
func damage(id: String) -> float:
	return maxf(seal(id), gasket(id))

func is_leaking(id: String) -> bool:
	return seal(id) >= LEAK_AT

func is_failed(id: String) -> bool:
	return damage(id) >= MAX_WEAR

## Flow multiplier for a pump that still runs when failed (the wort pump).
func flow_mult(id: String) -> float:
	return 0.5 if is_failed(id) else 1.0

static func kind_of(id: String) -> String:
	return "de_filter" if id.begins_with("de_filter") else id

static func part_label(id: String) -> String:
	if id == "wort_pump":
		return "Wort pump"
	if id == "cip_pump":
		return "CIP pump"
	if id.begins_with("de_filter_"):
		return "DE filter #%s pump" % id.trim_prefix("de_filter_")
	return id

static func condition_text(wear: float) -> String:
	if wear >= MAX_WEAR: return "FAILED"
	if wear >= LEAK_AT: return "Leaking"
	if wear >= 40.0: return "Worn"
	if wear >= 15.0: return "Fair"
	return "Good"

func set_wear(id: String, seal_w: float, gasket_w: float) -> void:
	var e := _entry(id)
	e["seal"] = clampf(seal_w, 0.0, MAX_WEAR)
	e["gasket"] = clampf(gasket_w, 0.0, MAX_WEAR)
	changed.emit(id)

# ── Wear ──────────────────────────────────────────────────────────────────────

## Normal wear from one use (scale = how many uses). `at` = where to drip a leak.
func add_use_wear(id: String, uses: float = 1.0, at = null) -> void:
	var w: Array = USE_WEAR.get(kind_of(id), [1.0, 0.75])
	var e := _entry(id)
	e["seal"] = clampf(float(e.seal) + float(w[0]) * uses, 0.0, MAX_WEAR)
	e["gasket"] = clampf(float(e.gasket) + float(w[1]) * uses, 0.0, MAX_WEAR)
	changed.emit(id)
	if at is Vector2 and is_leaking(id):
		_drip(id, at)

## Deadhead damage (already scaled by the caller per frame). Mostly the seal.
func add_deadhead(id: String, amount: float) -> void:
	if amount <= 0.0:
		return
	var e := _entry(id)
	e["seal"] = clampf(float(e.seal) + amount, 0.0, MAX_WEAR)
	e["gasket"] = clampf(float(e.gasket) + amount * DEADHEAD_GASKET_SHARE, 0.0, MAX_WEAR)
	changed.emit(id)

func add_seal_hit(id: String, amount: float) -> void:
	var e := _entry(id)
	e["seal"] = clampf(float(e.seal) + amount, 0.0, MAX_WEAR)
	changed.emit(id)

## A leaking seal leaves a puddle under the pump after it runs.
func _drip(id: String, at: Vector2) -> void:
	var mm = get_node_or_null("/root/MessManager")
	if mm and mm.has_method("spawn"):
		mm.spawn(at + Vector2(randf_range(-10, 10), randf_range(12, 22)), 0, 0.15, 0.6,
				"%s leak" % part_label(id))

# ── Maintenance ───────────────────────────────────────────────────────────────

func _inv():
	return get_node_or_null("/root/CraftingInventory")

func kits_on_hand() -> int:
	var inv = _inv()
	return int(inv.get_count(KIT_ITEM)) if inv else 0

## Why the seals and gaskets can't be replaced right now ("" = they can).
## `in_use` is the pump's own "is it in use" check (see each pump's is_running()).
func can_service(id: String, in_use: bool = false) -> String:
	if in_use:
		return in_use_reason(id)
	if kits_on_hand() < 1:
		return "You need a %s (metal shop)." % KIT_NAME
	return ""

static func in_use_reason(id: String) -> String:
	if id == "wort_pump":
		return "The brewhouse is brewing. Service the pump when the brew day is done."
	if id == "cip_pump":
		return "The CIP pump is hooked to a tank. Finish or stop the CIP first."
	return "The pump is running. Wait until it's done."

## Replace the seals and gaskets: one kit, resets BOTH to new, takes game time.
## Returns "" on success or the reason it couldn't.
func service(id: String, in_use: bool = false) -> String:
	var why := can_service(id, in_use)
	if why != "":
		return why
	var inv = _inv()
	if inv:
		inv.remove(KIT_ITEM, 1)
	var e := _entry(id)
	e["seal"] = 0.0
	e["gasket"] = 0.0
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(SERVICE_MINUTES)
	var xp = get_node_or_null("/root/XPSystem")
	if xp and xp.has_method("add_xp"):
		xp.add_xp(8.0, "pump_maintenance")
	changed.emit(id)
	print("[Pumps] %s: replaced seals and gaskets." % part_label(id))
	return ""

# ── Save ──────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"pumps": pumps.duplicate(true)}

func load_save_data(data: Dictionary) -> void:
	pumps = {}
	var p = data.get("pumps", {})
	if p is Dictionary:
		for k in p:
			if p[k] is Dictionary:
				pumps[str(k)] = {"seal": float(p[k].get("seal", 0.0)), "gasket": float(p[k].get("gasket", 0.0))}
	changed.emit("")

func reset() -> void:
	pumps.clear()
	changed.emit("")
