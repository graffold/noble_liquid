# Renders the bottling / canning line tiers (PackagingLineArt) to PNGs for review.
# Needs a window (not --headless):
#   Godot --path . -s res://tools/_packaging_lines_shot.gd -- out=<dir>/
# Writes: pkg_bottling_tiers.png, pkg_canning_tiers.png, pkg_closeup.png
extends SceneTree

var OUT := "user://"
var _f := 0
var _stage: Node2D = null
var _arts: Array = []
var _vp: SubViewport = null
const W := 1800
const H := 3000
var _used_h := H
const BRAND := Color(0.20, 0.55, 0.85)   # sample brand colour (printed cans, cases)
const HEAD := 50.0   # room above a cell for the tall machine art
const FLOOR := Color(0.27, 0.33, 0.34)   # roughly the brewery's teal-grey epoxy


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)


func _clear() -> void:
	if _stage:
		_stage.queue_free()
	_arts.clear()
	if _vp == null:
		# Offscreen viewport: not clamped to the monitor like the window is.
		_vp = SubViewport.new()
		_vp.size = Vector2i(W, H)
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(_vp)
	_stage = Node2D.new()
	_vp.add_child(_stage)
	var bg := ColorRect.new()
	bg.color = FLOOR
	bg.size = Vector2(4000, 4000)
	bg.position = Vector2(-1000, -1000)
	bg.z_index = -10
	_stage.add_child(bg)
	# 1-tile floor grid so the footprint reads in tiles (50 px)
	var grid := Node2D.new()
	grid.z_index = -9
	grid.draw.connect(func():
		for x in range(0, W, 50):
			grid.draw_line(Vector2(x, 0), Vector2(x, H), Color(1, 1, 1, 0.05), 1.0)
		for y in range(0, H, 50):
			grid.draw_line(Vector2(0, y), Vector2(W, y), Color(1, 1, 1, 0.05), 1.0))
	_stage.add_child(grid)


func _label(text: String, pos: Vector2, size := 18) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 4)
	_stage.add_child(l)


## One line cell: machine art + its load / unload pads, with real Pallet nodes on
## them (a full pallet of empties on the first empties pad, a half-built pallet of
## cases on the first cases pad, empty pallets staged on the rest).
func _add_art(lt: int, tier: int, pos: Vector2, scl := 1.0) -> void:
	var cell := Node2D.new()
	cell.position = pos
	cell.scale = Vector2(scl, scl)
	_stage.add_child(cell)
	var art := PackagingLineArt.new()
	art.setup(lt, tier)
	art.brand_color = BRAND
	art.running = true
	art.demo_cases_per_s = 1.3   # preview only: fake production so the packer / robot work
	# sample beer livery: navy gloss can + GOLD lid; amber bottle, navy label, RED crown
	var d := {"container": LiveryDesign.ContainerType.CAN_12, "finish": LiveryDesign.Finish.GLOSS, "glass": LiveryDesign.GlassColor.BROWN,
		"base_color": "#1f3f8f", "lid_color": "#d8b23a", "crown_color": "#c0392b", "elements": [LiveryDesign.new_text("HOPPY MOON", 34.0)]}
	art.set_beer_design(d)
	var half := PackagingLineSpec.size_px(lt, tier) * 0.5
	var pc := PackagingLineSpec.pad_counts(lt, tier)
	art.in_pads = PackagingLineSpec.in_pad_offsets(half, pc.x)
	art.out_pads = PackagingLineSpec.out_pad_offsets(half, pc.y)
	var lc := PackagingLineSpec.lane_counts(lt, tier)
	art.in_lane = PackagingLineSpec.in_lane_offsets(half, lc.x, pc.x)
	art.out_lane = PackagingLineSpec.out_lane_offsets(half, lc.y, pc.y)
	cell.add_child(art)
	_arts.append(art)
	var PalletScript = load("res://scripts/logistics/pallet.gd")
	var case_var := "can_cases_full" if lt == PackagingLineSpec.CAN else "bottle_cases_full"
	var empties_var := "empty_cans_bulk" if lt == PackagingLineSpec.CAN else "empty_bottles_bulk"
	# Auto cell conveyors: staged empties on the infeed, full pallets riding the outfeed
	for i in art.in_lane.size():
		var m := PalletSlotMarker.new()
		m.label_text = "Empties in"
		m.tint = Color(0.95, 0.75, 0.25)
		m.arrow_dir_override = 1
		m.position = art.in_lane[i]
		m.z_index = 1
		cell.add_child(m)
		if i == 0:
			var p = PalletScript.new()
			cell.add_child(p)
			p.position = art.in_lane[i]
			p.z_index = 2
			p.load_cargo(empties_var, 99999)
			m.set_occupied(true)
	for i in art.out_lane.size():
		var m := PalletSlotMarker.new()
		m.label_text = "Full out"
		m.tint = Color(0.95, 0.55, 0.30)
		m.arrow_dir_override = 1
		m.position = art.out_lane[i]
		m.z_index = 1
		cell.add_child(m)
		if i <= 1:
			var p = PalletScript.new()
			cell.add_child(p)
			p.position = art.out_lane[i]
			p.z_index = 2
			p.load_cargo(case_var, 99999)
			m.set_occupied(true)
	var in_name := "Empty Cans In" if lt == PackagingLineSpec.CAN else "Empty Bottles In"
	for i in art.in_pads.size():
		var m := PalletSlotMarker.new()
		m.label_text = in_name
		m.tint = Color(0.35, 0.65, 1.0)
		m.arrow_dir_override = 1
		m.position = art.in_pads[i]
		m.z_index = 1
		cell.add_child(m)
		if i == 0:
			var p = PalletScript.new()
			cell.add_child(p)
			p.position = art.in_pads[i]
			p.z_index = 2
			p.load_cargo("empty_cans_bulk" if lt == PackagingLineSpec.CAN else "empty_bottles_bulk", 99999)
			m.set_occupied(true)
	for i in art.out_pads.size():
		var m := PalletSlotMarker.new()
		m.label_text = "Empty Pallet"
		m.tint = Color(0.45, 0.85, 0.35)
		m.arrow_dir_override = 1
		m.position = art.out_pads[i]
		m.z_index = 1
		cell.add_child(m)
		if i <= 1:
			var p = PalletScript.new()
			cell.add_child(p)
			p.position = art.out_pads[i]
			p.z_index = 2
			if i == 0:
				p.load_cargo("can_cases_full" if lt == PackagingLineSpec.CAN else "bottle_cases_full", 23)
			m.set_occupied(true)


## Height of a cell incl. both pad strips.
func _cell_left(lt: int, tier: int) -> float:
	return PackagingLineSpec.reserved_rect(PackagingLineSpec.size_px(lt, tier) * 0.5, PackagingLineSpec.is_automated(lt, tier), PackagingLineSpec.pad_counts(lt, tier).y, PackagingLineSpec.pad_counts(lt, tier).x).position.x


func _cell_top(lt: int, tier: int) -> float:
	return -PackagingLineSpec.reserved_rect(PackagingLineSpec.size_px(lt, tier) * 0.5, PackagingLineSpec.is_automated(lt, tier), PackagingLineSpec.pad_counts(lt, tier).y, PackagingLineSpec.pad_counts(lt, tier).x).position.y


func _cell_h(lt: int, tier: int) -> float:
	return PackagingLineSpec.reserved_rect(PackagingLineSpec.size_px(lt, tier) * 0.5, PackagingLineSpec.is_automated(lt, tier), PackagingLineSpec.pad_counts(lt, tier).y, PackagingLineSpec.pad_counts(lt, tier).x).size.y


func _tier_sheet(lt: int) -> void:
	_clear()
	var kind := "BOTTLING" if lt == PackagingLineSpec.BOTTLE else "CANNING"
	_label("%s LINE — 5 upgrade tiers with their pallet pads, same scale (1 grid square = 1 tile = 3 ft)" % kind, Vector2(30, 14), 22)
	_label("Blue = pallet of empties in · Green = empty pallet that fills with cases · 50 BBL+: amber rollers = empties infeed conveyor, orange rollers = full-pallet outfeed conveyor (auto pallet cell)", Vector2(30, 46), 16)
	var y := 90.0
	for i in PackagingLineSpec.tier_count(lt):
		var t := PackagingLineSpec.get_tier(lt, i)
		var sz := PackagingLineSpec.size_px(lt, i)
		var pc := PackagingLineSpec.pad_counts(lt, i)
		var ch := _cell_h(lt, i)
		_label("%d BBL brewhouse  ·  %s  ·  %d %s/min  ·  machine %.1f × %.1f tiles  ·  %d empties pad%s, %d cases pad%s  ·  a cases pallet fills in %d game min" % [
			int(t["bbl"]), t["name"], int(t["units_per_min"]),
			"cans" if lt == PackagingLineSpec.CAN else "bottles", sz.x / 50.0, sz.y / 50.0,
			pc.x, "" if pc.x == 1 else "s", pc.y, "" if pc.y == 1 else "s",
			int(round(PackagingLineSpec.minutes_per_output_pallet(lt, i)))] + ("  ·  AUTO CELL" if PackagingLineSpec.is_automated(lt, i) else "  ·  manual"), Vector2(30, y))
		y += 30.0 + HEAD
		_add_art(lt, i, Vector2(40.0 - _cell_left(lt, i), y + _cell_top(lt, i)))
		y += ch + 24.0
	_used_h = int(y)


func _closeup() -> void:
	_clear()
	_label("Starter cells up close (2x) — the load / unload pads are part of the line", Vector2(30, 14), 22)
	var b := PackagingLineSpec.size_px(PackagingLineSpec.BOTTLE, 0)
	var bh := _cell_h(PackagingLineSpec.BOTTLE, 0) * 2.0 + HEAD * 2.0
	_label("6-Head Bottling Monoblock: empties pallet in (start) → turntable → monoblock → labeler → pack table → packer → cases pallets (end)", Vector2(30, 56))
	_add_art(PackagingLineSpec.BOTTLE, 0, Vector2(60 - _cell_left(PackagingLineSpec.BOTTLE, 0) * 2.0, 90 + HEAD * 2.0 + _cell_top(PackagingLineSpec.BOTTLE, 0) * 2.0), 2.0)
	var c := PackagingLineSpec.size_px(PackagingLineSpec.CAN, 0)
	var cy := 90 + bh + 60
	_label("4-Head Can Line: pre-printed cans in (start) → infeed table → rinser → filler → seamer → pack table → packer → cases pallet (end)", Vector2(30, cy - 34))
	var chh := _cell_h(PackagingLineSpec.CAN, 0) * 2.0
	_add_art(PackagingLineSpec.CAN, 0, Vector2(60 - _cell_left(PackagingLineSpec.CAN, 0) * 2.0, cy + HEAD * 2.0 + _cell_top(PackagingLineSpec.CAN, 0) * 2.0), 2.0)
	_used_h = int(cy + chh + HEAD * 2.0 + 20)


func _hide_hud() -> void:
	# Autoload HUDs (clock etc.) draw over everything — hide them for the shot.
	for c in root.get_children():
		if c != _stage:
			for cl in c.find_children("*", "CanvasLayer", true, false):
				cl.visible = false
			if c is CanvasLayer:
				c.visible = false


func _shot(fname: String) -> void:
	_hide_hud()
	var img := _vp.get_texture().get_image()
	img = img.get_region(Rect2i(0, 0, W, mini(H, _used_h)))
	img.save_png(OUT + fname)
	print("[shot] ", OUT + fname)


func _process(_dt: float) -> bool:
	_f += 1
	match _f:
		1: _tier_sheet(PackagingLineSpec.BOTTLE)
		60: _shot("pkg_bottling_tiers.png")
		61: _tier_sheet(PackagingLineSpec.CAN)
		120: _shot("pkg_canning_tiers.png")
		121: _closeup()
		180:
			_shot("pkg_closeup.png")
			return true
	return false
