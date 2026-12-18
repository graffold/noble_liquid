# xp_system.gd — Autoload singleton. Add as "XPSystem"
#
# RETIRED as a gameplay driver (kept only so old saves still load cleanly).
# Nothing calls add_xp() anymore, so `level` never moves past 1. Taproom
# customer demand and session targets now read BreweryReputation.overall
# instead (see customer_base.gd / customer_spawner.gd) — it already measures
# "how established is this brewery" properly (style match, pour, glass,
# freshness) instead of this system's cruder brew-quality/sale-rating signal.
#
extends Node

signal level_up(new_level: int)
signal xp_gained(amount: float, source: String)

var xp: float      = 0.0
var level: int     = 1
var xp_to_next: float = 100.0

const XP_SCALE: float = 1.5

func add_xp(amount: float, source: String = "") -> void:
	xp += amount
	xp_gained.emit(amount, source)
	while xp >= xp_to_next:
		xp -= xp_to_next
		level += 1
		xp_to_next = round(xp_to_next * XP_SCALE)
		level_up.emit(level)
		print("[XPSystem] Level up! Now level %d" % level)

func xp_for_brew(quality_score: float) -> float:
	return quality_score * 0.5

func xp_for_sale(rating: float) -> float:
	return rating * 2.0

func progress_percent() -> float:
	return xp / xp_to_next

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "xp": xp, "level": level, "xp_to_next": xp_to_next }

func load_save_data(data: Dictionary) -> void:
	xp        = data.get("xp", 0.0)
	level     = int(data.get("level", 1))
	xp_to_next = int(data.get("xp_to_next", 100))
