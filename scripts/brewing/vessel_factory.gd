# vessel_factory.gd
# Static helper class that creates FermentorTank and BrightTank nodes at runtime.
# Used when the player buys a new vessel or when loading dynamically-spawned
# vessels from a save file.
#
# Each created vessel mirrors the structure of the hand-placed tanks in main.tscn:
#   StaticBody2D (FermentorTank / BrightTank script)
#     ├─ Visual (ColorRect)
#     ├─ Col (CollisionShape2D)
#     ├─ Label
#     └─ FermentorInteraction / BrightTankInteraction (Node)
class_name VesselFactory

# ─── Fermentor Tank ─────────────────────────────────────────────────────

## Create a new FermentorTank node ready to add to the scene tree.
## Returns the StaticBody2D node. Caller must add_child() it.
static func create_fermentor(tank_id: int, capacity_bbl: float, pos: Vector2, dims: Dictionary = {}) -> StaticBody2D:
	# Load the script
	var fmt_script = load("res://scripts/brewing/fermentor_tank.gd")

	var tank := StaticBody2D.new()
	tank.set_script(fmt_script)
	tank.name = "FV%d" % tank_id
	tank.position = pos
	tank.set("tank_id", tank_id)
	tank.set("capacity_bbl", capacity_bbl)
	tank.set("is_clean", true)
	# Size/shape (footprint + silhouette) — falls back to the 5 bbl defaults if omitted.
	var d := dims if not dims.is_empty() else fermentor_dims(int(capacity_bbl), "normal")
	tank.set("footprint_tiles", d.get("footprint_tiles", 1.0))
	tank.set("height_ft", d.get("height_ft", 8.0))
	tank.set("cone_drop_ft", d.get("cone_drop_ft", 2.5))
	tank.set("orientation", d.get("orientation", "vertical"))
	tank.set("tank_form", d.get("tank_form", "normal"))
	tank.add_to_group("fermentor_tanks")
	tank.set_meta("is_dynamic", true)

	# Visual — size scales with capacity
	var visual_size := _get_fv_visual_size(capacity_bbl)
	var visual := ColorRect.new()
	visual.name = "Visual"
	visual.offset_left = -visual_size.x / 2.0
	visual.offset_top = -visual_size.y / 2.0
	visual.offset_right = visual_size.x / 2.0
	visual.offset_bottom = visual_size.y / 2.0
	visual.color = Color(0.55, 0.58, 0.62, 1.0)
	tank.add_child(visual)

	# Collision shape
	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = visual_size
	col.shape = shape
	tank.add_child(col)

	# Label
	var label := Label.new()
	label.name = "Label"
	label.offset_left = -35.0
	label.offset_top = visual_size.y / 2.0 + 2.0
	label.offset_right = 35.0
	label.offset_bottom = visual_size.y / 2.0 + 20.0
	label.add_theme_font_size_override("font_size", 12)
	label.text = "FV %d" % tank_id
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tank.add_child(label)

	# Interaction script
	var interaction_script = load("res://scripts/brewing/fermentor_interaction.gd")
	var interaction := Node.new()
	interaction.name = "FermentorInteraction"
	interaction.set_script(interaction_script)
	tank.add_child(interaction)

	return tank

# ─── Bright Tank ────────────────────────────────────────────────────────

## Create a new BrightTank node ready to add to the scene tree.
static func create_bright_tank(tank_id: int, capacity_bbl: float, pos: Vector2, dims: Dictionary = {}) -> StaticBody2D:
	var bbt_script = load("res://scripts/brewing/bright_tank.gd")

	var tank := StaticBody2D.new()
	tank.set_script(bbt_script)
	tank.name = "BBT%d" % tank_id
	tank.position = pos
	tank.set("tank_id", tank_id)
	tank.set("capacity_bbl", capacity_bbl)
	tank.set("is_clean", true)
	var d := dims if not dims.is_empty() else bright_tank_dims(int(capacity_bbl))
	tank.set("footprint_tiles", d.get("footprint_tiles", 1.2))
	tank.set("height_ft", d.get("height_ft", 6.5))
	tank.set("cone_drop_ft", d.get("cone_drop_ft", 0.4))
	tank.add_to_group("bright_tanks")
	tank.set_meta("is_dynamic", true)

	# Visual — slightly wider than FV, same height scaling
	var visual_size := _get_bbt_visual_size(capacity_bbl)
	var visual := ColorRect.new()
	visual.name = "Visual"
	visual.offset_left = -visual_size.x / 2.0
	visual.offset_top = -visual_size.y / 2.0
	visual.offset_right = visual_size.x / 2.0
	visual.offset_bottom = visual_size.y / 2.0
	visual.color = Color(0.55, 0.50, 0.42, 1.0)  # slightly warmer tone for BBT
	tank.add_child(visual)

	# Collision shape
	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = visual_size
	col.shape = shape
	tank.add_child(col)

	# Label
	var label := Label.new()
	label.name = "Label"
	label.offset_left = -35.0
	label.offset_top = visual_size.y / 2.0 + 2.0
	label.offset_right = 35.0
	label.offset_bottom = visual_size.y / 2.0 + 20.0
	label.add_theme_font_size_override("font_size", 12)
	label.text = "BBT %d" % tank_id
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tank.add_child(label)

	# Interaction script
	var interaction_script = load("res://scripts/brewing/bright_tank_interaction.gd")
	var interaction := Node.new()
	interaction.name = "BrightTankInteraction"
	interaction.set_script(interaction_script)
	tank.add_child(interaction)

	return tank

# ─── CO2 Tank ───────────────────────────────────────────────────────────

## Create a new Co2Tank node ready to add to the scene tree. There's only ever
## one — computer_menu.gd guards against buying a second.
static func create_co2_tank(pos: Vector2) -> StaticBody2D:
	var tank_script = load("res://scripts/brewing/co2_tank.gd")

	var tank := StaticBody2D.new()
	tank.set_script(tank_script)
	tank.name = "Co2Tank"
	tank.position = pos
	tank.set_meta("is_dynamic", true)

	# Tall, narrow bulk-gas-cylinder silhouette.
	var visual_size := Vector2(40.0, 90.0)
	var visual := ColorRect.new()
	visual.name = "Visual"
	visual.offset_left = -visual_size.x / 2.0
	visual.offset_top = -visual_size.y / 2.0
	visual.offset_right = visual_size.x / 2.0
	visual.offset_bottom = visual_size.y / 2.0
	visual.color = Color(0.75, 0.78, 0.80, 1.0)   # pale galvanized-steel gray
	tank.add_child(visual)

	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = visual_size
	col.shape = shape
	tank.add_child(col)

	var label := Label.new()
	label.name = "Label"
	label.offset_left = -45.0
	label.offset_top = visual_size.y / 2.0 + 2.0
	label.offset_right = 45.0
	label.offset_bottom = visual_size.y / 2.0 + 32.0
	label.add_theme_font_size_override("font_size", 11)
	label.text = "CO2 Tank"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tank.add_child(label)

	var interaction_script = load("res://scripts/brewing/co2_tank_interaction.gd")
	var interaction := Node.new()
	interaction.name = "Co2TankInteraction"
	interaction.set_script(interaction_script)
	tank.add_child(interaction)

	return tank

static func get_co2_tank_catalog() -> Array:
	return [{
		"type": "co2_tank",
		"label": "Bulk CO2 Tank (500 lb)",
		"price": 8_000.0,
		"description": "A bulk liquid-CO2 tank for the yard — holds 500 lb. " +
			"Order deliveries to keep it topped up, or let the CO2 Recovery system feed it.",
		"available": true,
	}]

# ─── Size Helpers ───────────────────────────────────────────────────────

## Visual size for a fermentor based on capacity.
## Uses footprint grid from the design doc (1 grid unit = 32px).
## 5→2x2, 15→2x2, 50→2x2, 100→3x3, 250→3x3, 400→3x4, 500→3x4, 1000→4x4, 2000→4x5
static func _get_fv_visual_size(capacity_bbl: float) -> Vector2:
	var bbl := int(capacity_bbl)
	match bbl:
		5:               return Vector2(50.0, 80.0)    # matches scene FVs
		15, 30:          return Vector2(60.0, 90.0)    # 2x2 slightly larger
		50:              return Vector2(70.0, 100.0)   # 2x2 bigger
		100, 250:        return Vector2(96.0, 96.0)    # 3x3
		400, 500:        return Vector2(96.0, 128.0)   # 3x4
		1000:            return Vector2(128.0, 128.0)  # 4x4
		2000:            return Vector2(128.0, 160.0)  # 4x5
		_:               return Vector2(50.0, 80.0)    # default matches 5BBL

## Visual size for a bright tank based on capacity.
## Uses footprint grid from the design doc (1 grid unit = 32px).
## 5→2x2, 15→2x2, 50→2x2, 100→3x3, 250→3x3, 500→3x4, 1000→4x4, 2000→4x5
static func _get_bbt_visual_size(capacity_bbl: float) -> Vector2:
	var bbl := int(capacity_bbl)
	match bbl:
		5:               return Vector2(60.0, 80.0)    # matches scene BBTs
		15, 30:          return Vector2(70.0, 90.0)    # 2x2 slightly larger
		50:              return Vector2(80.0, 100.0)   # 2x2 bigger
		100, 250:        return Vector2(96.0, 96.0)    # 3x3
		500:             return Vector2(96.0, 128.0)   # 3x4
		1000:            return Vector2(128.0, 128.0)  # 4x4
		2000:            return Vector2(128.0, 160.0)  # 4x5
		_:               return Vector2(60.0, 80.0)    # default matches 5BBL

# ─── ID Generation ──────────────────────────────────────────────────────

## Find the next available tank_id for a fermentor.
static func next_fermentor_id(tree: SceneTree) -> int:
	var max_id: int = 0
	for fmt in tree.get_nodes_in_group("fermentor_tanks"):
		if fmt.has_method("get_save_data") and fmt.tank_id > max_id:
			max_id = fmt.tank_id
	return max_id + 1

## Find the next available tank_id for a bright tank.
static func next_bright_tank_id(tree: SceneTree) -> int:
	var max_id: int = 0
	for bbt in tree.get_nodes_in_group("bright_tanks"):
		if bbt.has_method("get_save_data") and bbt.tank_id > max_id:
			max_id = bbt.tank_id
	return max_id + 1

# ─── Equipment Catalog ──────────────────────────────────────────────────
# Returns the list of vessels available for purchase.
# Each entry: { type, capacity_bbl, label, price, description }

# ─── Vessel geometry (feet) ─────────────────────────────────────────────
# Real-ish cylindroconical dimensions per size (LB_Fermentor_Sizing_Spec.md §2).
## TALL, SLIM unitanks (user 12-11: "the 100 BBL should look almost twice as tall
## as the 50, instead of being fatter" — then "100 and 250 can be wider and less
## tall"). Heights are worked out from real volume (bbl × 31 gal + ~22% headspace)
## by the Blender art's own proportions (art work/fermentor 3d unitank_height):
## upright cone = 2.2 × shell radius, STUBBY = 1.45 × ø with a BIG 2.8 × radius
## cone (so it never reads as a bright tank). `h` = full height dome→feet (normal),
## `hs` = the stubby's height, `cone`/`cones` = their cone drops (ft). Replaces the
## 08-22 "fit under a 20 ft ceiling → big tanks get fatter" table (kept as
## _fv_geo_legacy for old saves and the bright tanks, which still use it).
const STUBBY_WIDTH := 1.45
static func _fv_geo(bbl: int) -> Dictionary:
	match bbl:
		5:    return {"dia": 3.0, "h": 8.1,  "cone": 3.0, "hs": 9.7,  "cones": 5.6}
		15:   return {"dia": 3.6, "h": 13.2, "cone": 3.6, "hs": 11.0, "cones": 6.7}
		30:   return {"dia": 4.2, "h": 17.8, "cone": 4.3, "hs": 13.8, "cones": 7.8}
		50:   return {"dia": 4.8, "h": 21.9, "cone": 4.9, "hs": 16.4, "cones": 9.0}
		100:  return {"dia": 5.8, "h": 28.8, "cone": 5.9, "hs": 20.7, "cones": 10.8}
		250:  return {"dia": 9.0, "h": 32.3, "cone": 9.1, "hs": 25.7, "cones": 16.8}   # wider + shorter (user 12-11)
		400:  return {"dia": 10.4, "h": 38.1, "cone": 10.5, "hs": 29.9, "cones": 19.4}
		500:  return {"dia": 11.0, "h": 41.9, "cone": 11.1, "hs": 32.3, "cones": 20.5}
		1000: return {"dia": 16.4, "h": 18.5, "cone": 6.5, "hs": 12.6, "cones": 6.5}   # giant → wide, roof-mounted
		2000: return {"dia": 21.6, "h": 18.5, "cone": 7.5, "hs": 12.6, "cones": 7.5}
		_:    return {"dia": 3.0, "h": 8.1,  "cone": 3.0, "hs": 9.7,  "cones": 5.6}

## The 08-22 table (fat, ≤ ~18.5 ft). Bright tanks still size from it, and a tank
## saved with these dims is brought up to the new table on load.
static func _fv_geo_legacy(bbl: int) -> Dictionary:
	match bbl:
		5:    return {"dia": 3.0,  "h": 8.0,  "cone": 2.5}
		15:   return {"dia": 4.0,  "h": 11.0, "cone": 3.5}
		30:   return {"dia": 4.9,  "h": 13.0, "cone": 3.8}
		50:   return {"dia": 5.7,  "h": 14.5, "cone": 4.2}
		100:  return {"dia": 7.2,  "h": 16.0, "cone": 4.6}
		250:  return {"dia": 8.8,  "h": 16.8, "cone": 4.8}
		400:  return {"dia": 11.4, "h": 18.0, "cone": 5.5}
		500:  return {"dia": 12.1, "h": 18.3, "cone": 5.8}
		1000: return {"dia": 16.4, "h": 18.5, "cone": 6.5}
		2000: return {"dia": 21.6, "h": 18.5, "cone": 7.5}
		_:    return {"dia": 3.0,  "h": 8.0,  "cone": 2.5}

## A vertical FV saved with the OLD catalog dims (exact old footprint for its size
## + form) → the new tall dims; {} when it isn't one (custom/starter tanks keep theirs).
static func upgraded_fv_dims(bbl: float, form: String, footprint_tiles: float) -> Dictionary:
	var b := int(round(bbl))
	if not (b in [15, 30, 50, 100, 250, 400, 500]):
		return {}
	var old := _fv_geo_legacy(b)
	var old_tiles: float = (old.dia * (1.3 if form == "stubby" else 1.0)) / 3.0   # the old stubby was ×1.3
	if absf(old_tiles - footprint_tiles) > 0.01:
		return {}
	return fermentor_dims(b, form)

## Horizontal lager tank dimensions (spec §4): diameter + length, in feet.
static func _horiz_geo(bbl: int) -> Dictionary:
	match bbl:
		5:   return {"dia": 2.5, "length": 6.0}
		15:  return {"dia": 3.3, "length": 8.0}
		30:  return {"dia": 4.0, "length": 10.0}
		60:  return {"dia": 4.5, "length": 13.0}
		120: return {"dia": 5.5, "length": 16.0}
		240: return {"dia": 7.0, "length": 20.0}
		_:   return {"dia": 4.0, "length": 10.0}

## Dims dict consumed by create_fermentor(). form = "normal" | "stubby".
## Stubby = same volume, 1.45× diameter, its own (shorter) height `hs` + big cone.
static func fermentor_dims(bbl: int, form: String) -> Dictionary:
	var g := _fv_geo(bbl)
	if form == "stubby":
		return {"footprint_tiles": (g.dia * STUBBY_WIDTH) / 3.0, "height_ft": g.hs,
			"cone_drop_ft": g.cones, "orientation": "vertical", "tank_form": "stubby"}
	return {"footprint_tiles": g.dia / 3.0, "height_ft": g.h,
		"cone_drop_ft": g.cone, "orientation": "vertical", "tank_form": "normal"}

## Dims for a horizontal lager tank — footprint_tiles = LENGTH, height_ft = diameter.
static func horizontal_dims(bbl: int) -> Dictionary:
	var g := _horiz_geo(bbl)
	return {"footprint_tiles": g.length / 3.0, "height_ft": g.dia, "cone_drop_ft": 0.0,
		"orientation": "horizontal", "tank_form": "horizontal"}

## Bright tanks: a bit wider, shorter, near-flat bottom.
## Bright tanks (12-14, the FVs' house style): ~1.1× the FV diameter, a shallow
## dished bottom, height from the volume — mirrors build_bbt_brewhouse.py BBT_D /
## bbt_height. Past 250 BBL: the 250 scaled by the cube root of the volume.
static func _bbt_geo(bbl: int) -> Dictionary:
	match bbl:
		5:   return {"dia": 3.3, "h": 5.7}
		15:  return {"dia": 3.95, "h": 9.7}
		30:  return {"dia": 4.6, "h": 13.3}
		50:  return {"dia": 5.3, "h": 16.2}
		100: return {"dia": 6.4, "h": 21.5}
		250: return {"dia": 9.9, "h": 23.2}
	var f := pow(maxf(float(bbl), 1.0) / 250.0, 1.0 / 3.0)
	return {"dia": 9.9 * f, "h": 23.2 * f}

static func bright_tank_dims(bbl: int) -> Dictionary:
	var g := _bbt_geo(bbl)
	return {"footprint_tiles": g.dia / 3.0, "height_ft": g.h, "cone_drop_ft": g.dia * 0.193}

## A BBT saved with the OLD catalog footprint grows into the new one (12-14).
static func upgraded_bbt_dims(bbl: float, footprint_tiles: float) -> Dictionary:
	var b := int(round(bbl))
	var old := _fv_geo_legacy(b)
	if absf((old.dia * 1.08) / 3.0 - footprint_tiles) > 0.01:
		return {}
	return bright_tank_dims(b)

static func get_fermentor_catalog(brewhouse_bbl: int) -> Array:
	var max_bbl = brewhouse_bbl * 4
	var catalog: Array = []
	for size in [5, 15, 30, 50, 100, 250, 400, 500, 1000, 2000]:
		catalog.append(_gated_tank_item({
			"type": "fermentor",
			"capacity_bbl": float(size),
			"label": "%d BBL Fermentor" % size,
			"price": _fv_price(size),
			"description": "A %d-barrel fermentation vessel for primary fermentation." % size,
			"available": size <= max_bbl,
			"dims": fermentor_dims(size, "normal"),
		}, brewhouse_bbl))
	return catalog

## Stubby fermentors — same sizes, shorter + wider, +20% clarity (spec §3).
static func get_stubby_fermentor_catalog(brewhouse_bbl: int) -> Array:
	var max_bbl = brewhouse_bbl * 4
	var catalog: Array = []
	for size in [5, 15, 30, 50, 100, 250, 400, 500, 1000, 2000]:
		catalog.append(_gated_tank_item({
			"type": "fermentor",
			"capacity_bbl": float(size),
			"label": "%d BBL Stubby Fermentor" % size,
			"price": _fv_price(size) * 1.1,
			"description": "Shorter + wider %d-barrel FV. Fits low ceilings; clearer beer." % size,
			"available": size <= max_bbl,
			"dims": fermentor_dims(size, "stubby"),
		}, brewhouse_bbl))
	return catalog

## Horizontal lager tanks — full-function, shorter, clearest beer (spec §4).
static func get_horizontal_catalog(brewhouse_bbl: int) -> Array:
	var max_bbl = brewhouse_bbl * 4
	var catalog: Array = []
	for size in [5, 15, 30, 60, 120, 240]:
		catalog.append({
			"type": "fermentor",
			"capacity_bbl": float(size),
			"label": "%d BBL Horizontal Lager Tank" % size,
			"price": _fv_price(size) * 1.15,
			"description": "A lying %d-barrel lager tank — shallow, clearest beer." % size,
			"available": size <= max_bbl,
			"dims": horizontal_dims(size),
		})
	return catalog

static func get_bright_tank_catalog(brewhouse_bbl: int) -> Array:
	var max_bbl = brewhouse_bbl * 4
	var catalog: Array = []
	for size in [5, 15, 30, 50, 100, 250, 500, 1000, 2000]:
		catalog.append(_gated_tank_item({
			"type": "bright_tank",
			"capacity_bbl": float(size),
			"label": "%d BBL Bright Tank" % size,
			"price": _bbt_price(size),
			"description": "A %d-barrel bright tank for carbonation and serving." % size,
			"available": size <= max_bbl,
		}, brewhouse_bbl))
	return catalog

## Outdoor / roof tanks stay locked until the brewhouse can fill them.
static func _gated_tank_item(item: Dictionary, brewhouse_bbl: int) -> Dictionary:
	var size: int = int(item.get("capacity_bbl", 0))
	if TankFarm.is_outdoor_or_roof_tank(size):
		var req: int = TankFarm.required_brewhouse_bbl(size)
		item["required_bbl"] = req
		item["outdoor_roof"] = true
		item["lock_tooltip"] = "Needs a %d BBL brewhouse to fill this %d BBL outdoor/roof tank" % [req, size]
		if brewhouse_bbl < req:
			item["available"] = false
		item["description"] = String(item.get("description", "")) + " Outdoor/roof tank — needs a reinforced pad or tank roof."
	return item

## Pricing: base cost scales with vessel size.
## Larger vessels get a per-BBL discount (economy of scale).
static func _fv_price(bbl: int) -> float:
	match bbl:
		5:    return 5_000.0
		15:   return 12_000.0
		30:   return 20_000.0
		50:   return 30_000.0
		100:  return 55_000.0
		250:  return 120_000.0
		400:  return 180_000.0
		500:  return 210_000.0
		1000: return 380_000.0
		2000: return 700_000.0
		_:    return 1000.0 + bbl * 800.0

static func _bbt_price(bbl: int) -> float:
	match bbl:
		5:    return 6_000.0
		15:   return 14_000.0
		30:   return 24_000.0
		50:   return 36_000.0
		100:  return 65_000.0
		250:  return 140_000.0
		500:  return 250_000.0
		1000: return 450_000.0
		2000: return 820_000.0
		_:    return 1200.0 + bbl * 900.0
