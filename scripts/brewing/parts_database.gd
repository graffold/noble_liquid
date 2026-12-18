# parts_database.gd — Static database of connectable brewing parts
# All parts use 1.5" tri-clamp connections (same as butterfly valves & brew hoses).
# Parts connect to each other, to vessel valves, and to brew hoses to form pathways.
#
# Part types:
#   T-Fitting     — 3 ports (splits/merges flow)
#   Sight Glass   — 2 ports (inline, lets player see what's flowing)
#   Elbow 90°     — 2 ports (turns the pathway 90 degrees)
#   Keg Coupler   — 1 port  (end of line, connects to a keg)
#   Butterfly Valve — 2 ports (inline, open/close to control flow)
#   Brew Hose     — 2 ports (flexible connection between parts)
#
# Every part is 1.5" and can connect to any other 1.5" port.
extends Node
class_name PartsDatabase

enum PartType {
	T_FITTING,
	CROSS_FITTING,
	SIGHT_GLASS,
	ELBOW_90,
	KEG_COUPLER,
	BUTTERFLY_VALVE,
	BREW_HOSE,
	DRAIN_HOSE,
	PIPE_3FT,
	PIPE_6FT,
	PIPE_9FT,
	MANIFOLD_4,
	BARREL_BULLDOG,
}

class PartDef:
	var display_name: String = ""
	var part_type: int = PartType.T_FITTING
	var inventory_key: String = ""       # Key used in PartsInventory
	var port_count: int = 2              # How many connection ports
	var port_labels: Array = []          # Human-readable name for each port
	var size_inches: float = 1.5         # Connection size (all 1.5" for now)
	var buy_price: int = 0               # Cost to buy from supplier
	var craft_recipe: Dictionary = {}    # { crafting_inv_key: amount } to craft one
	var description: String = ""
	var is_end_of_line: bool = false     # True for keg couplers, drain hoses (terminal part)
	var can_open_close: bool = false     # True for valves (player toggles flow)
	var shows_flow: bool = false         # True for sight glasses (visual feedback)
	var is_elevated: bool = false        # True for elbows going up (transparency)
	var is_drain: bool = false           # True for drain hose (connects to floor drain)
	var is_barrel_bulldog: bool = false  # True for the barrel transfer bulldog (fills AND empties a barrel)
	var bore_inches: float = 1.5         # Internal diameter (all 1.5" tri-clamp for now)
	var length_ft: float = 0.5           # Flow length through the part — drives dead-leg
	                                     # (beer-loss) volume. Pipes = their real length;
	                                     # fittings = a short nominal internal passage.

	## Internal liquid volume in US gallons (π·r²·length ÷ 231 in³/gal).
	## Summed over a network's dead-leg parts = beer lost filling that line.
	func volume_gal() -> float:
		var r: float = bore_inches * 0.5
		var len_in: float = length_ft * 12.0
		return (PI * r * r * len_in) / 231.0

static var _parts: Array = []

static func _make(p_name: String, type: int, key: String, ports: int,
		labels: Array, price: int, recipe: Dictionary,
		desc: String = "") -> PartDef:
	var p = PartDef.new()
	p.display_name = p_name
	p.part_type = type
	p.inventory_key = key
	p.port_count = ports
	p.port_labels = labels
	p.buy_price = price
	p.craft_recipe = recipe
	p.description = desc

	# Set flags based on type
	match type:
		PartType.KEG_COUPLER:
			p.is_end_of_line = true
			p.length_ft = 0.3
		PartType.BARREL_BULLDOG:
			p.is_end_of_line = true
			p.is_barrel_bulldog = true
			p.length_ft = 0.4
		PartType.DRAIN_HOSE:
			p.is_end_of_line = true
			p.is_drain = true
			p.length_ft = 4.0
		PartType.BUTTERFLY_VALVE:
			p.can_open_close = true
		PartType.SIGHT_GLASS:
			p.shows_flow = true
		PartType.PIPE_3FT:
			p.length_ft = 3.0
		PartType.PIPE_6FT:
			p.length_ft = 6.0
		PartType.PIPE_9FT:
			p.length_ft = 9.0
		PartType.BREW_HOSE:
			p.length_ft = 5.0
		PartType.MANIFOLD_4:
			p.length_ft = 3.0
		# T_FITTING, CROSS_FITTING, ELBOW_90 keep the 0.5 ft nominal default.

	return p

static func _build() -> void:
	_parts = [
		# ── T-Fitting ─────────────────────────────────────────────
		_make(
			"Tee", PartType.T_FITTING,
			"t_fitting", 3,
			["Port A (straight)", "Port B (straight)", "Port C (branch)"],
			0, {
				"pipe": 3,
				"stainless_bar": 1,
				"gasket": 3,
			},
			"Three-way split/merge. Connect tanks, valves, kegs — any part to all 3 ends."
		),

		# ── Sight Glass ───────────────────────────────────────────
		_make(
			"Sight Glass", PartType.SIGHT_GLASS,
			"sight_glass_part", 2,
			["Inlet", "Outlet"],
			0, {
				"pipe": 1,
				"sight_glass": 1,      # From CraftingDatabase (glass part)
				"gasket": 2,
			},
			"Inline transparent section. See what's flowing — helpful for yeast harvesting and transfers."
		),

		# ── 90 Degree Elbow ───────────────────────────────────────
		_make(
			"Elbow", PartType.ELBOW_90,
			"elbow_90", 2,
			["Inlet", "Outlet"],
			0, {
				"pipe": 2,
				"gasket": 2,
			},
			"90-degree turn. Use two to go up-and-over so forklifts and players can walk under."
		),

		# ── Keg Coupler ───────────────────────────────────────────
		_make(
			"Keg Coupler", PartType.KEG_COUPLER,
			"keg_coupler", 1,
			["Line In"],
			0, {
				"pipe": 1,
				"keg_spear": 1,
				"spring": 1,
				"gasket": 1,
			},
			"End of the line. Connects to a keg for filling. Attaches to Sanke D-style kegs."
		),

		# ── Butterfly Valve ───────────────────────────────────────
		_make(
			"Valve", PartType.BUTTERFLY_VALVE,
			"butterfly_valve", 2,
			["Side A", "Side B"],
			0, {
				"valve": 1,            # From CraftingDatabase (metal part)
				"gasket": 2,
			},
			"Open or close to control flow. Use to direct beer through pathways or shut off waste."
		),

		# ── Brew Hose ─────────────────────────────────────────────
		_make(
			"Brew Hose", PartType.BREW_HOSE,
			"brew_hose", 2,
			["End A", "End B"],
			0, {
				"rubber_raw": 2,
				"gasket": 2,
			},
			"Flexible 1.5\" hose. Connects parts to each other or to vessel valves."
		),

		# ── Drain Hose ────────────────────────────────────────────
		_make(
			"Drain Hose", PartType.DRAIN_HOSE,
			"drain_hose", 1,
			["Inlet"],
			0, {
				"rubber_raw": 1,
				"gasket": 1,
			},
			"Connects to floor drain. Dump CIP chemicals, spent yeast, or bad beer."
		),

		# ── Cross Fitting ─────────────────────────────────────────
		_make(
			"Cross", PartType.CROSS_FITTING,
			"cross_fitting", 4,
			["Port A (north)", "Port B (east)", "Port C (south)", "Port D (west)"],
			0, {
				"pipe": 4,
				"stainless_bar": 2,
				"gasket": 4,
			},
			"Four-way split/merge. Like a T but with 4 exits — north, south, east, west."
		),

		# ── Pipe 3ft ──────────────────────────────────────────────
		_make(
			"Pipe 3 ft", PartType.PIPE_3FT,
			"pipe_3ft", 2,
			["End A", "End B"],
			0, {
				"pipe": 3,
				"gasket": 2,
			},
			"3-foot straight stainless pipe. Tri-clamp ends. Good for short runs between fittings."
		),

		# ── Pipe 6ft ──────────────────────────────────────────────
		_make(
			"Pipe 6 ft", PartType.PIPE_6FT,
			"pipe_6ft", 2,
			["End A", "End B"],
			0, {
				"pipe": 6,
				"gasket": 2,
			},
			"6-foot straight stainless pipe. Tri-clamp ends. Player-height — good for vertical runs."
		),

		# ── Pipe 9ft ──────────────────────────────────────────────
		_make(
			"Pipe 9 ft", PartType.PIPE_9FT,
			"pipe_9ft", 2,
			["End A", "End B"],
			0, {
				"pipe": 9,
				"gasket": 2,
			},
			"9-foot straight stainless pipe. Tri-clamp ends. Tall enough to route hoses overhead (player is 6ft)."
		),

		# ── Manifold 4-Outlet ─────────────────────────────────────
		_make(
			"Manifold", PartType.MANIFOLD_4,
			"manifold_4", 6,
			["Main Inlet", "Pass-Through", "Outlet 1", "Outlet 2", "Outlet 3", "Outlet 4"],
			0, {
				"pipe": 6,
				"stainless_bar": 2,
				"gasket": 6,
			},
			"3ft manifold with 4 branch outlets. Connect multiple tanks to one shared line."
		),

		# ── Barrel Transfer Bulldog ───────────────────────────────
		_make(
			"Bulldog", PartType.BARREL_BULLDOG,
			"barrel_bulldog", 1,
			["Line In/Out"],
			0, {
				"pipe": 1,
				"stainless_bar": 1,
				"gasket": 2,
				"spring": 1,
			},
			"Seals into a barrel bung to FILL or EMPTY it. Like a keg coupler, but works both ways — fill a barrel for aging, or pull the aged beer back out to a BBT."
		),

	]

# ─── Public API ───────────────────────────────────────────────────────────

static func all_parts() -> Array:
	if _parts.is_empty():
		_build()
	return _parts

static func get_part_by_key(key: String) -> PartDef:
	for p in all_parts():
		if p.inventory_key == key:
			return p
	return null

static func get_parts_by_type(type: int) -> Array:
	var out: Array = []
	for p in all_parts():
		if p.part_type == type:
			out.append(p)
	return out

static func part_type_label(type: int) -> String:
	match type:
		PartType.T_FITTING:       return "T-Fitting"
		PartType.CROSS_FITTING:   return "Cross Fitting"
		PartType.SIGHT_GLASS:     return "Sight Glass"
		PartType.ELBOW_90:        return "90 Elbow"
		PartType.KEG_COUPLER:     return "Keg Coupler"
		PartType.BUTTERFLY_VALVE: return "Butterfly Valve"
		PartType.BREW_HOSE:       return "Brew Hose"
		PartType.DRAIN_HOSE:      return "Drain Hose"
		PartType.PIPE_3FT:        return "Pipe 3ft"
		PartType.PIPE_6FT:        return "Pipe 6ft"
		PartType.PIPE_9FT:        return "Pipe 9ft"
		PartType.MANIFOLD_4:      return "Manifold 4-Out"
		PartType.BARREL_BULLDOG:  return "Barrel Bulldog"
	return "Part"

## Check if the player has all crafting materials to make one of this part.
static func can_craft(part_key: String, crafting_inv: Node) -> bool:
	var part = get_part_by_key(part_key)
	if part == null:
		return false
	for mat_key in part.craft_recipe:
		var needed: int = part.craft_recipe[mat_key]
		if crafting_inv.get_count(mat_key) < needed:
			return false
	return true

## Consume crafting materials and return true if successful.
static func craft_part(part_key: String, crafting_inv: Node, parts_inv: Node) -> bool:
	if not can_craft(part_key, crafting_inv):
		return false
	var part = get_part_by_key(part_key)
	# Consume materials
	for mat_key in part.craft_recipe:
		crafting_inv.remove(mat_key, part.craft_recipe[mat_key])
	# Add the part to parts inventory
	parts_inv.add(part_key)
	return true
