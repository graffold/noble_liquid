# filter_equipment_database.gd
# Equipment specs for every filter type at every brewhouse size.
#
# Three filter types (unlock progression):
#   DE Filter    — starter filter, most hands-on (like lautering)
#   Centrifuge   — mid-game upgrade, speed/clarity tradeoff
#   Cross Flow   — late-game premium, set-and-forget
#
# Beer loss on DE filter reset:
#   When pressure gets too high the player must stop, losing all beer
#   trapped in the filter body + the hose/pipe pathway. Calculated from:
#     filter_internal_volume_bbl + hose_pathway_volume_bbl
#
# Hose pathway volume math (brewer is 6 ft for scale reference):
#   Volume = π × r² × length (in³), then convert to BBL
#   1 BBL = 7,161 in³  (31 US gal × 231 in³/gal)
#   1" hose  → r=0.5"  → π×0.25 = 0.785 in² cross-section
#   1.5" hose → r=0.75" → π×0.5625 = 1.767 in² cross-section
#   2" hose  → r=1.0"  → π×1.0 = 3.142 in² cross-section
class_name FilterEquipmentDatabase

enum FilterType { NONE, DE_FILTER, CENTRIFUGE, CROSS_FLOW }

# ─── Filter Equipment Spec ─────────────────────────────────────────────────

class FilterSpec:
	var filter_type: int = FilterType.NONE
	var display_name: String = ""
	var brewhouse_bbl: int = 5          # which brewhouse size this spec is for
	var purchase_price: int = 0         # dollars to buy
	var is_unlocked_by_default: bool = false

	# ── Physical dimensions (affect beer loss) ──
	var filter_internal_volume_bbl: float = 0.0  # beer trapped inside the filter
	var hose_diameter_inches: float = 1.5        # pipe/hose connecting FV→filter→BBT
	var hose_length_ft: float = 10.0             # total length of hose pathway
	var hose_volume_bbl: float = 0.0             # calculated from diameter × length
	var total_beer_loss_bbl: float = 0.0         # internal + hose (lost on DE reset)

	# ── Performance ──
	var max_flow_bbl_per_hr: float = 5.0   # throughput at full speed
	var base_clarity_power: float = 0.6    # 0–1, how much haze it removes at default settings
	var flavor_loss: float = 0.05          # 0–1, how much flavor is stripped

	# ── DE Filter specific ──
	var max_pressure_psi: float = 30.0     # pressure limit before forced stop
	var de_dose_rate: float = 1.0          # lbs of DE per barrel (adjustable by player)
	var pressure_rise_per_bbl: float = 1.0 # how fast pressure builds per barrel filtered

	# ── Centrifuge specific ──
	var min_rpm: int = 3000                # slowest spin (max clarity)
	var max_rpm: int = 8000                # fastest spin (min clarity, max speed)

	# ── Description ──
	var description: String = ""

# ─── Volume Calculation ────────────────────────────────────────────────────

const BBL_TO_CUBIC_INCHES: float = 7161.0  # 31 gal × 231 in³/gal
const INCHES_PER_FOOT: float = 12.0

## Calculate hose pathway volume in BBL from diameter (inches) and length (feet).
static func calc_hose_volume_bbl(diameter_in: float, length_ft: float) -> float:
	var radius_in: float = diameter_in / 2.0
	var area_sq_in: float = PI * radius_in * radius_in
	var length_in: float = length_ft * INCHES_PER_FOOT
	var volume_cu_in: float = area_sq_in * length_in
	return volume_cu_in / BBL_TO_CUBIC_INCHES

# ─── Spec Builder ──────────────────────────────────────────────────────────

static var _all_specs: Array = []

static func _make_de(
	bh_bbl: int, price: int,
	internal_vol: float, hose_dia: float, hose_len: float,
	max_flow: float, max_psi: float, psi_per_bbl: float,
	desc: String
) -> FilterSpec:
	var s = FilterSpec.new()
	s.filter_type = FilterType.DE_FILTER
	s.display_name = "%d BBL DE Filter" % bh_bbl
	s.brewhouse_bbl = bh_bbl
	s.purchase_price = price
	s.is_unlocked_by_default = true  # starter filter
	s.filter_internal_volume_bbl = internal_vol
	s.hose_diameter_inches = hose_dia
	s.hose_length_ft = hose_len
	s.hose_volume_bbl = calc_hose_volume_bbl(hose_dia, hose_len)
	s.total_beer_loss_bbl = internal_vol + s.hose_volume_bbl
	s.max_flow_bbl_per_hr = max_flow
	s.base_clarity_power = 0.80  # DE filters are very effective when run well
	s.flavor_loss = 0.04
	s.max_pressure_psi = max_psi
	s.pressure_rise_per_bbl = psi_per_bbl
	s.description = desc
	return s

static func _make_centrifuge(
	bh_bbl: int, price: int,
	internal_vol: float, hose_dia: float, hose_len: float,
	max_flow: float,
	min_rpm: int, max_rpm: int,
	desc: String
) -> FilterSpec:
	var s = FilterSpec.new()
	s.filter_type = FilterType.CENTRIFUGE
	s.display_name = "%d BBL Centrifuge" % bh_bbl
	s.brewhouse_bbl = bh_bbl
	s.purchase_price = price
	s.is_unlocked_by_default = false  # mid-game unlock
	s.filter_internal_volume_bbl = internal_vol
	s.hose_diameter_inches = hose_dia
	s.hose_length_ft = hose_len
	s.hose_volume_bbl = calc_hose_volume_bbl(hose_dia, hose_len)
	s.total_beer_loss_bbl = internal_vol + s.hose_volume_bbl
	s.max_flow_bbl_per_hr = max_flow
	s.base_clarity_power = 0.70  # depends on RPM — this is the max (slow speed)
	s.flavor_loss = 0.02  # less flavor stripping than DE
	s.min_rpm = min_rpm
	s.max_rpm = max_rpm
	s.description = desc
	return s

static func _make_crossflow(
	bh_bbl: int, price: int,
	internal_vol: float, hose_dia: float, hose_len: float,
	max_flow: float,
	desc: String
) -> FilterSpec:
	var s = FilterSpec.new()
	s.filter_type = FilterType.CROSS_FLOW
	s.display_name = "%d BBL Cross Flow" % bh_bbl
	s.brewhouse_bbl = bh_bbl
	s.purchase_price = price
	s.is_unlocked_by_default = false  # late-game unlock
	s.filter_internal_volume_bbl = internal_vol
	s.hose_diameter_inches = hose_dia
	s.hose_length_ft = hose_len
	s.hose_volume_bbl = calc_hose_volume_bbl(hose_dia, hose_len)
	s.total_beer_loss_bbl = internal_vol + s.hose_volume_bbl
	s.max_flow_bbl_per_hr = max_flow
	s.base_clarity_power = 0.75  # consistent, reliable clarity
	s.flavor_loss = 0.01  # gentlest on flavor
	s.description = desc
	return s

static func _build() -> void:
	_all_specs = []

	# ════════════════════════════════════════════════════════════════════════
	# DE FILTERS — starter filter, unlocked by default
	# ════════════════════════════════════════════════════════════════════════
	# Beer loss = filter internal volume + hose volume
	# Hose lengths based on brewery footprint (brewer is 6 ft for scale):
	#   5 BBL brewery:  small space, ~8 ft of hose
	#   15 BBL:         ~12 ft
	#   50 BBL:         ~20 ft
	#   100 BBL:        ~30 ft
	#   250 BBL:        ~50 ft of piping
	#
	#                    bbl   price   int_vol  hose_dia hose_len  flow  max_psi psi/bbl
	_all_specs.append(_make_de(
		5,    5000,    0.40,    1.0,     8.0,    3.0,   30.0,    4.0,
		"Compact DE filter for nano/micro breweries. Hands-on but effective."))
	_all_specs.append(_make_de(
		15,   12000,   0.90,    1.5,     12.0,   8.0,   30.0,    1.5,
		"Standard DE filter. The workhorse of mid-size breweries."))
	_all_specs.append(_make_de(
		50,   35000,   2.50,    1.5,     20.0,   20.0,  30.0,    0.5,
		"Production DE filter. Handles big batches but demands attention."))
	_all_specs.append(_make_de(
		100,  70000,   5.00,    2.0,     30.0,   35.0,  30.0,    0.25,
		"Industrial DE filter. Serious throughput, serious beer at stake."))
	_all_specs.append(_make_de(
		250,  150000,  12.00,   2.0,     50.0,   60.0,  30.0,    0.10,
		"Massive DE filter. A pressure blowout here is very expensive."))

	# ════════════════════════════════════════════════════════════════════════
	# CENTRIFUGES — mid-game upgrade
	# ════════════════════════════════════════════════════════════════════════
	# Lower beer loss than DE (no cake to hold beer), but still has internals + hose.
	# Speed (RPM) controls clarity: slower = clearer, faster = hazier but quicker.
	#
	#                         bbl   price    int_vol  hose_dia hose_len  flow   min_rpm max_rpm
	_all_specs.append(_make_centrifuge(
		5,    15000,   0.15,    1.0,     8.0,    4.0,   3000,   7000,
		"Small disc-stack centrifuge. Dial the speed for the clarity you want."))
	_all_specs.append(_make_centrifuge(
		15,   35000,   0.30,    1.5,     12.0,   10.0,  3000,   7500,
		"Mid-size centrifuge. Good balance of speed and clarity control."))
	_all_specs.append(_make_centrifuge(
		50,   90000,   0.80,    1.5,     20.0,   25.0,  3000,   8000,
		"Production centrifuge. Handles volume with easy clarity adjustments."))
	_all_specs.append(_make_centrifuge(
		100,  180000,  1.50,    2.0,     30.0,   40.0,  3000,   8000,
		"Industrial centrifuge. Spin control at scale."))
	_all_specs.append(_make_centrifuge(
		250,  400000,  3.00,    2.0,     50.0,   70.0,  3000,   8000,
		"Massive centrifuge. Handles enormous batches with a twist of the dial."))

	# ════════════════════════════════════════════════════════════════════════
	# CROSS FLOW FILTERS — late-game premium, set-and-forget
	# ════════════════════════════════════════════════════════════════════════
	# Most expensive, but zero player interaction needed. Same speed as others.
	# Minimal beer loss (membranes are efficient). Gentlest on flavor.
	#
	#                          bbl   price     int_vol  hose_dia hose_len  flow
	_all_specs.append(_make_crossflow(
		5,    25000,   0.10,    1.0,     8.0,    3.5,
		"Compact cross flow. Hook it up and walk away. Premium nano luxury."))
	_all_specs.append(_make_crossflow(
		15,   60000,   0.20,    1.5,     12.0,   9.0,
		"Mid-size cross flow. Set it, forget it, serve brilliant beer."))
	_all_specs.append(_make_crossflow(
		50,   160000,  0.50,    1.5,     20.0,   22.0,
		"Production cross flow. Your brewers will thank you."))
	_all_specs.append(_make_crossflow(
		100,  320000,  1.00,    2.0,     30.0,   38.0,
		"Industrial cross flow. The dream filter for large operations."))
	_all_specs.append(_make_crossflow(
		250,  700000,  2.00,    2.0,     50.0,   65.0,
		"Flagship cross flow. Half a million dollars of hands-off perfection."))

# ─── Public Accessors ──────────────────────────────────────────────────────

static func all_specs() -> Array:
	if _all_specs.is_empty():
		_build()
	return _all_specs

## Get all filter specs for a given brewhouse size.
static func specs_for_brewhouse(bh_bbl: int) -> Array:
	var result = []
	for s in all_specs():
		if s.brewhouse_bbl == bh_bbl:
			result.append(s)
	return result

## Get a specific filter spec by type and brewhouse size.
static func get_spec(filter_type: int, bh_bbl: int) -> FilterSpec:
	for s in all_specs():
		if s.filter_type == filter_type and s.brewhouse_bbl == bh_bbl:
			return s
	return null

## Get all specs of a given filter type (all sizes).
static func specs_for_type(filter_type: int) -> Array:
	var result = []
	for s in all_specs():
		if s.filter_type == filter_type:
			result.append(s)
	return result

## Get the beer loss in BBL for a DE filter reset at a given brewhouse size.
## This is the beer trapped in the filter body + hose pathway when pressure blows.
static func de_reset_beer_loss(bh_bbl: int) -> float:
	var spec = get_spec(FilterType.DE_FILTER, bh_bbl)
	if spec == null:
		return 0.5  # fallback
	return spec.total_beer_loss_bbl

## Calculate centrifuge clarity power based on RPM.
## Returns 0.0–1.0 where slow RPM = max clarity, fast RPM = min clarity.
static func centrifuge_clarity_at_rpm(rpm: int, bh_bbl: int) -> float:
	var spec = get_spec(FilterType.CENTRIFUGE, bh_bbl)
	if spec == null:
		return 0.5
	# Linear interpolation: min_rpm → max clarity (0.85), max_rpm → min clarity (0.20)
	var rpm_range = float(spec.max_rpm - spec.min_rpm)
	if rpm_range <= 0:
		return 0.5
	var rpm_fraction = clamp(float(rpm - spec.min_rpm) / rpm_range, 0.0, 1.0)
	# Slow = 0.85 clarity power, Fast = 0.20 clarity power
	return lerp(0.85, 0.20, rpm_fraction)

## Calculate centrifuge flow rate based on RPM (faster spin = faster throughput).
static func centrifuge_flow_at_rpm(rpm: int, bh_bbl: int) -> float:
	var spec = get_spec(FilterType.CENTRIFUGE, bh_bbl)
	if spec == null:
		return 5.0
	var rpm_range = float(spec.max_rpm - spec.min_rpm)
	if rpm_range <= 0:
		return spec.max_flow_bbl_per_hr
	var rpm_fraction = clamp(float(rpm - spec.min_rpm) / rpm_range, 0.0, 1.0)
	# Slow = 40% flow, Fast = 100% flow
	return spec.max_flow_bbl_per_hr * lerp(0.40, 1.0, rpm_fraction)

## Get upgrade price info for display.
static func get_price_summary(bh_bbl: int) -> Dictionary:
	return {
		"de_filter": get_spec(FilterType.DE_FILTER, bh_bbl).purchase_price if get_spec(FilterType.DE_FILTER, bh_bbl) else 0,
		"centrifuge": get_spec(FilterType.CENTRIFUGE, bh_bbl).purchase_price if get_spec(FilterType.CENTRIFUGE, bh_bbl) else 0,
		"cross_flow": get_spec(FilterType.CROSS_FLOW, bh_bbl).purchase_price if get_spec(FilterType.CROSS_FLOW, bh_bbl) else 0,
	}
