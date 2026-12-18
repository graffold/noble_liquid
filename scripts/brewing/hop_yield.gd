# hop_yield.gd
# ─────────────────────────────────────────────────────────────────────────────
# Calculates volume yield loss due to hop absorption.
#
# Hops act like sponges — they absorb beer and won't release it. The more hops
# used (especially dry hops sitting in the fermentor), the more liquid is lost.
# This is one of the key cost/flavor trade-offs the player must navigate:
#   - Light-hopped lager:  almost no loss (~96–98% yield)
#   - Standard IPA:        moderate loss (~92–94% yield)
#   - Heavy dry-hopped NEIPA: significant loss (~78–84% yield)
#
# TOTAL HOP LOAD = all hops across all additions (boil + whirlpool + dry hop)
# expressed as lb/bbl.
#
# The yield curve is based on real-world brewery data:
#   0.0 lb/bbl → ~98% yield (baseline kettle/fermentor loss only)
#   1.0 lb/bbl → ~96% yield
#   2.0 lb/bbl → ~92–94% yield
#   3.5 lb/bbl → ~86–90% yield
#   5.5 lb/bbl → ~78–84% yield
#   7.0+ lb/bbl → ~72% yield (floor — can't lose more than this practically)
#
# The model uses a smooth curve that interpolates between these data points.
# A small random variance (±2%) simulates real-world inconsistency.
# ─────────────────────────────────────────────────────────────────────────────
class_name HopYield


## The absorption rate: how many gallons of beer each pound of hops absorbs.
## Industry standard is roughly 0.0625 gal/oz or ~1 gallon per pound of hops,
## but this varies. We use a slightly increasing rate at higher loads because
## hop matter compresses less efficiently in large quantities.
const BASE_ABSORPTION_GAL_PER_LB := 0.96  # ~1 gal per lb baseline
const HIGH_LOAD_ABSORPTION_BONUS := 0.15  # extra absorption at heavy loads


## Calculate the total hop load in lb/bbl.
## total_hop_oz: all hops across all additions (boil, whirlpool, dry hop) in ounces
## brewhouse_size_bbl: the batch size in barrels
static func calculate_hop_load_lb_per_bbl(total_hop_oz: float, brewhouse_size_bbl: float) -> float:
	if brewhouse_size_bbl <= 0.0:
		return 0.0
	var total_lb := total_hop_oz / 16.0
	return total_lb / brewhouse_size_bbl


## Calculate the yield percentage (0.0 to 1.0) based on total hop load.
## Returns the fraction of beer that makes it through (e.g., 0.92 = 92% yield).
##
## hop_load_lb_per_bbl: total hops in lb per barrel (use calculate_hop_load_lb_per_bbl)
## include_variance: if true, adds ±2% random variance for realism
static func calculate_yield(hop_load_lb_per_bbl: float, include_variance: bool = true) -> float:
	# Clamp input to reasonable range
	var hop_load := clampf(hop_load_lb_per_bbl, 0.0, 10.0)

	# Piecewise linear interpolation through real-world data points.
	# Each point is [lb_per_bbl, yield_midpoint]
	var curve: Array = [
		[0.0, 0.98],   # No hops — just baseline fermentor loss
		[0.5, 0.97],   # Very light hopping
		[1.0, 0.96],   # Light (blonde, wheat)
		[1.5, 0.945],  # Moderate (pale ale)
		[2.0, 0.93],   # Standard IPA
		[2.5, 0.91],   # Heavy IPA
		[3.0, 0.89],   # Double IPA territory
		[3.5, 0.88],   # Heavy double IPA
		[4.0, 0.85],   # NEIPA
		[4.5, 0.83],   # Heavy NEIPA
		[5.0, 0.83],   # Very heavy
		[5.5, 0.81],   # Extreme
		[6.0, 0.77],   # Triple IPA territory
		[7.0, 0.74],   # Maximum practical
		[10.0, 0.72],  # Floor — diminishing returns past here
	]

	# Find the two surrounding data points and lerp between them
	var yield_pct := 0.98
	for i in range(curve.size() - 1):
		var p0: Array = curve[i]
		var p1: Array = curve[i + 1]
		if hop_load >= p0[0] and hop_load <= p1[0]:
			var t: float = (hop_load - float(p0[0])) / (float(p1[0]) - float(p0[0]))
			yield_pct = lerpf(float(p0[1]), float(p1[1]), t)
			break
		elif hop_load > p1[0] and i == curve.size() - 2:
			yield_pct = p1[1]  # past the end, use floor

	# Add random variance (±2%) to simulate real-world inconsistency
	if include_variance:
		var variance := randf_range(-0.02, 0.02)
		yield_pct += variance

	return clampf(yield_pct, 0.70, 0.99)


## Calculate the actual volume of beer lost to hop absorption.
## Returns the volume LOST in gallons.
##
## total_hop_oz: all hops in ounces
## brewhouse_size_bbl: batch size in barrels
static func calculate_volume_loss_gal(total_hop_oz: float, brewhouse_size_bbl: float) -> float:
	var batch_gal := brewhouse_size_bbl * 31.0  # 1 bbl = 31 gal
	var hop_load := calculate_hop_load_lb_per_bbl(total_hop_oz, brewhouse_size_bbl)
	var yield_pct := calculate_yield(hop_load, true)
	return batch_gal * (1.0 - yield_pct)


## Calculate the volume of beer that makes it to bright tank.
## Returns the surviving volume in gallons.
##
## total_hop_oz: all hops in ounces
## brewhouse_size_bbl: batch size in barrels
static func calculate_volume_to_bbt_gal(total_hop_oz: float, brewhouse_size_bbl: float) -> float:
	var batch_gal := brewhouse_size_bbl * 31.0
	var hop_load := calculate_hop_load_lb_per_bbl(total_hop_oz, brewhouse_size_bbl)
	var yield_pct := calculate_yield(hop_load, true)
	return batch_gal * yield_pct


## Convenience: get a human-readable summary of hop yield for UI display.
## Returns a Dictionary with useful info for tooltips / brew day summary.
static func get_yield_summary(total_hop_oz: float, dry_hop_oz: float, brewhouse_size_bbl: float) -> Dictionary:
	var hop_load := calculate_hop_load_lb_per_bbl(total_hop_oz, brewhouse_size_bbl)
	var yield_pct := calculate_yield(hop_load, false)  # no variance for display
	var batch_gal := brewhouse_size_bbl * 31.0
	var lost_gal := batch_gal * (1.0 - yield_pct)
	var surviving_gal := batch_gal * yield_pct

	return {
		"total_hop_oz": total_hop_oz,
		"dry_hop_oz": dry_hop_oz,
		"boil_hop_oz": total_hop_oz - dry_hop_oz,
		"hop_load_lb_per_bbl": snapped(hop_load, 0.01),
		"yield_percent": snapped(yield_pct * 100.0, 0.1),
		"volume_lost_gal": snapped(lost_gal, 0.1),
		"volume_to_bbt_gal": snapped(surviving_gal, 0.1),
		"batch_size_bbl": brewhouse_size_bbl,
	}
