# farm_grid.gd
# The interactive view over FarmState's FREE-PLACED tiles. One of these sits in
# outside.tscn at the farm origin (World/Farm/FarmGrid, position == FarmState.ORIGIN),
# so a tile at grid (col,row) draws at local (col*CELL, row*CELL). It:
#   • draws every converted tile (soil / till / crop / trellis / ready highlight),
#   • highlights the tile the player is standing on and registers it for E-interact,
#   • waters all growing tiles within range while [Q] is held (area hose).
#
# Tiles can be anywhere the player converted ground (watershed_editor's Farmland
# tool), so interaction is driven by the player's world position, not a fixed grid.
extends Area2D
class_name FarmGrid

## Spray radius (px) for hold-Q area watering.
const SPRAY_RANGE: float = 270.0   # scaled with the 28→50 px tiles so it reaches the same plots

var _cell: float = 50.0
var _hovered: int = -1        # FarmState index under the player, or -1
var _registered: bool = false

var _prompt_layer: CanvasLayer
var _prompt_label: Label

const CROP_COLORS := {
	FarmPlot.CropType.BARLEY:        Color(0.85, 0.72, 0.30),
	FarmPlot.CropType.WHEAT:         Color(0.90, 0.82, 0.45),
	FarmPlot.CropType.RYE:           Color(0.70, 0.62, 0.38),
	FarmPlot.CropType.OATS:          Color(0.82, 0.78, 0.55),
	FarmPlot.CropType.CORN:          Color(0.90, 0.78, 0.20),
	FarmPlot.CropType.WINTER_BARLEY: Color(0.75, 0.78, 0.62),
	FarmPlot.CropType.HOPS:          Color(0.35, 0.62, 0.28),
	FarmPlot.CropType.SUGAR_BEET:    Color(0.62, 0.20, 0.38),
}


func _ready() -> void:
	# Draw above sibling ColorRects (FarmFloor, HillArea) so tiles placed on the
	# hill aren't hidden behind them.
	z_index = 1
	var fs = get_node_or_null("/root/FarmState")
	if fs:
		_cell = fs.CELL_PX
		if not fs.cells_changed.is_connected(_on_cells_changed):
			fs.cells_changed.connect(_on_cells_changed)
	# Redraw when the brewery footprint grows (a building can cover a farm tile).
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_signal("changed") and not sg.changed.is_connected(_on_cells_changed):
		sg.changed.connect(_on_cells_changed)
	_build_prompt()
	_update_field()
	queue_redraw()


func _on_cells_changed() -> void:
	_update_field()
	queue_redraw()


# ─── Field shader (soil + crops, per pixel) ─────────────────────────────────
const FIELD_SHADER := preload("res://shaders/farm_field.gdshader")
var _field: ColorRect
var _field_img: Image
var _field_tex: ImageTexture

## Packs every tile into a tiny data texture for shaders/farm_field.gdshader:
## R crop/15, G growth 0..1, B flags (1 tilled, 2 watered, 4 trellis, 8 ready), A tile.
func _update_field() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	if _field == null:
		_field = ColorRect.new()
		_field.name = "FieldShader"
		_field.show_behind_parent = true          # hover/blocked overlays draw on top
		_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		mat.shader = FIELD_SHADER
		_field.material = mat
		add_child(_field)
	var n: int = fs.cell_count()
	if n == 0:
		_field.visible = false
		return
	_field.visible = true
	var mn := Vector2i(1 << 20, 1 << 20); var mx := Vector2i(-(1 << 20), -(1 << 20))
	for i in n:
		var cr: Vector2i = fs.col_row(i)
		mn = Vector2i(mini(mn.x, cr.x), mini(mn.y, cr.y)); mx = Vector2i(maxi(mx.x, cr.x), maxi(mx.y, cr.y))
	var dim := mx - mn + Vector2i.ONE
	if _field_img == null or _field_img.get_size() != dim:
		_field_img = Image.create(dim.x, dim.y, false, Image.FORMAT_RGBA8)
		_field_tex = null
	_field_img.fill(Color(0, 0, 0, 0))
	for i in n:
		var c: Dictionary = fs.get_cell(i)
		if c.is_empty():
			continue
		var cr: Vector2i = fs.col_row(i)
		var crop := 0
		var frac := 0.0
		var ready := false
		if c.state == FarmPlot.PlotState.PLANTED or c.state == FarmPlot.PlotState.GROWING or c.state == FarmPlot.PlotState.HARVESTABLE:
			crop = int(c.crop_type)
			ready = c.state == FarmPlot.PlotState.HARVESTABLE
			var total: int = fs.days_remaining(i) + int(c.days_growing)
			frac = 1.0 if ready else clampf(float(c.days_growing) / maxf(1.0, float(total)), 0.08, 1.0)
		var flags := 0
		if c.tilled: flags |= 1
		if c.watered_today: flags |= 2
		if c.has_trellis: flags |= 4
		if ready: flags |= 8
		_field_img.set_pixelv(cr - mn, Color(float(crop) / 15.0, frac, float(flags) / 255.0, 1.0))
	if _field_tex == null:
		_field_tex = ImageTexture.create_from_image(_field_img)
	else:
		_field_tex.update(_field_img)
	# one extra tile row above so tall crops can lean into the tile behind them
	var origin := Vector2(mn.x, mn.y - 1) * _cell
	var size := Vector2(dim.x, dim.y + 1) * _cell
	_field.position = origin
	_field.size = size
	var m := _field.material as ShaderMaterial
	m.set_shader_parameter("data_tex", _field_tex)
	m.set_shader_parameter("grid_min", Vector2(mn))
	m.set_shader_parameter("grid_dim", Vector2(dim))
	m.set_shader_parameter("tile_px", _cell)
	m.set_shader_parameter("rect_origin", origin)
	m.set_shader_parameter("rect_size", size)
	m.set_shader_parameter("world_offset", global_position)


# ─── Interaction (E opens the player's tile) ─────────────────────────────────
func interact_from_manager() -> void:
	if _hovered >= 0:
		_open_menu(_hovered)

## The grid has no proximity shape (it works per tile), so it tells the
## interaction manager itself: in reach = standing on a farm tile.
func player_in_reach(_player: Node2D) -> bool:
	return _hovered >= 0

## Edge-distance target for the interaction manager: the tile underfoot.
func interaction_rect() -> Rect2:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null or _hovered < 0:
		return Rect2()
	return fs.tile_world_rect(_hovered)

func _open_menu(index: int) -> void:
	if _cell_blocked(index):
		return   # a building now covers this tile — not farmable
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("FarmCellMenu", true, false) != null:
		return
	var menu := FarmCellMenu.new()
	menu.cell_index = index
	scene.add_child(menu)

## True if this tile sits under the (expanded) brewery/warehouse footprint.
func _cell_blocked(index: int) -> bool:
	var fs = get_node_or_null("/root/FarmState")
	var sg = get_node_or_null("/root/SiteGrid")
	if fs == null or sg == null or not sg.has_method("outside_building_blocks"):
		return false
	return sg.outside_building_blocks(fs.tile_world_rect(index))


# ─── Per-frame: hover + registration + watering ──────────────────────────────
func _process(_delta: float) -> void:
	var fs = get_node_or_null("/root/FarmState")
	var player := _find_player()
	if fs == null or player == null:
		_set_registered(false)
		_hovered = -1
		_hide_prompt()
		return

	# Q is the forklift dismount key — skip while driving.
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.has_method("is_in_forklift") and mover.is_in_forklift():
		_hovered = -1
		_set_registered(false)
		_hide_prompt()
		return

	# Tile under the player.
	var cell: Vector2i = fs.cell_at_world(player.global_position)
	var idx: int = fs.index_at(cell.x, cell.y)
	if idx != _hovered:
		_hovered = idx
		queue_redraw()
	_set_registered(idx >= 0)

	# Growing tiles within the spray radius that still need water today.
	var thirsty: Array = []
	for i in range(fs.cell_count()):
		var c: Dictionary = fs.get_cell(i)
		var growing: bool = c.state == FarmPlot.PlotState.PLANTED or c.state == FarmPlot.PlotState.GROWING
		if growing and not c.watered_today and not _cell_blocked(i):
			if fs.tile_world_rect(i).get_center().distance_to(player.global_position) <= SPRAY_RANGE:
				thirsty.append(i)

	if thirsty.is_empty():
		_hide_prompt()
		return
	_show_prompt(thirsty.size())
	if Input.is_action_pressed("alt_action"):
		for i in thirsty:
			fs.water(i)

func _set_registered(on: bool) -> void:
	if on == _registered:
		return
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim == null:
		return
	if on and vim.has_method("register"):
		vim.register(self, self, "Farm")
	elif not on and vim.has_method("unregister"):
		vim.unregister(self)
	_registered = on


# ─── Rendering ───────────────────────────────────────────────────────────────
func _tile_local_rect(fs, index: int) -> Rect2:
	var cr: Vector2i = fs.col_row(index)
	return Rect2(float(cr.x) * _cell, float(cr.y) * _cell, _cell, _cell)

func _draw() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	# Soil + crops are painted per pixel by the FieldShader child (farm_field.gdshader);
	# _draw_cell() is the old flat fallback, kept for reference but no longer called.
	# Tiles a building now covers — paint them as building, not soil.
	for i in range(fs.cell_count()):
		if _cell_blocked(i):
			var br := _tile_local_rect(fs, i)
			draw_rect(br, Color(0.30, 0.25, 0.20, 0.94))
			draw_rect(br, Color(0, 0, 0, 0.30), false, 1.0)
	# Hover highlight.
	if _hovered >= 0:
		draw_rect(_tile_local_rect(fs, _hovered), Color(1, 1, 1, 0.9), false, 2.0)

func _draw_cell(fs, index: int) -> void:
	var c: Dictionary = fs.get_cell(index)
	if c.is_empty():
		return
	var r := _tile_local_rect(fs, index)
	_draw_soil(r, c, index)

	# Trellis: two weathered posts, a top wire and twine strings for the bines.
	if c.has_trellis:
		var post := Color(0.42, 0.32, 0.20)
		draw_rect(Rect2(r.position + Vector2(2, 0), Vector2(2.5, _cell)), post)
		draw_rect(Rect2(r.position + Vector2(_cell - 4.5, 0), Vector2(2.5, _cell)), post)
		draw_line(r.position + Vector2(2, 1), r.position + Vector2(_cell - 2, 1), Color(0.25, 0.25, 0.25), 1.0)
		for tx in [_cell * 0.36, _cell * 0.64]:
			draw_line(r.position + Vector2(tx, 1), r.position + Vector2(tx, _cell - 1), Color(0.78, 0.70, 0.52, 0.8), 0.8)

	# Crop.
	if c.state == FarmPlot.PlotState.PLANTED or c.state == FarmPlot.PlotState.GROWING or c.state == FarmPlot.PlotState.HARVESTABLE:
		var crop := int(c.crop_type)
		var ready: bool = c.state == FarmPlot.PlotState.HARVESTABLE
		var total: int = fs.days_remaining(index) + int(c.days_growing)
		var frac: float = 1.0 if ready else clampf(float(c.days_growing) / maxf(1.0, float(total)), 0.08, 1.0)
		_draw_crop(r, crop, frac, ready, index)
		if ready:
			# soft golden "ready" corners + a couple of glints instead of a hard box
			var g := Color(1.0, 0.88, 0.35, 0.95)
			var k := _cell * 0.28
			for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				var p: Vector2 = r.position + corner * _cell
				var sx := 1.0 if corner.x == 0 else -1.0
				var sy := 1.0 if corner.y == 0 else -1.0
				draw_line(p, p + Vector2(sx * k, 0), g, 1.6)
				draw_line(p, p + Vector2(0, sy * k), g, 1.6)
			draw_circle(r.position + Vector2(_cell * 0.78, _cell * 0.22), 1.3, Color(1, 1, 0.8, 0.9))

# ─── Crop + soil art ─────────────────────────────────────────────────────────
## Deterministic per-tile jitter so neighbouring tiles don't look stamped.
func _jit(index: int, k: int) -> float:
	return fposmod(sin(float(index) * 12.9898 + float(k) * 78.233) * 43758.5453, 1.0)

func _draw_soil(r: Rect2, c: Dictionary, index: int) -> void:
	if not c.tilled:
		draw_rect(r, Color(0.36, 0.31, 0.20))                           # trampled, grassy dirt
		for k in 6:
			var p := r.position + Vector2(_jit(index, k) * _cell, _jit(index, k + 9) * _cell)
			draw_rect(Rect2(p, Vector2(2, 1.5)), Color(0.30, 0.42, 0.20, 0.8))   # grass tufts
		draw_rect(r, Color(0, 0, 0, 0.18), false, 1.0)
		return
	var wet: bool = c.watered_today
	var base := Color(0.26, 0.17, 0.09) if wet else Color(0.42, 0.30, 0.17)
	draw_rect(r, base)
	# furrow rows: dark trough + light ridge, three per tile
	for k in 3:
		var y := r.position.y + _cell * (0.2 + 0.3 * k)
		draw_rect(Rect2(r.position.x, y, _cell, 2.5), base.darkened(0.35))
		draw_rect(Rect2(r.position.x, y + 2.5, _cell, 1.5), base.lightened(0.18))
	if wet:
		draw_rect(r, Color(0.5, 0.6, 0.7, 0.10))                          # damp sheen
	draw_rect(r, Color(0, 0, 0, 0.22), false, 1.0)

func _grain_colors(crop: int, ripe: float) -> Array:
	var young := Color(0.42, 0.66, 0.28)
	var gold := Color(0.86, 0.72, 0.32)
	match crop:
		FarmPlot.CropType.WHEAT: gold = Color(0.90, 0.78, 0.42)
		FarmPlot.CropType.RYE: gold = Color(0.72, 0.62, 0.40)
		FarmPlot.CropType.OATS: gold = Color(0.84, 0.80, 0.56)
		FarmPlot.CropType.WINTER_BARLEY:
			young = Color(0.40, 0.58, 0.46)
			gold = Color(0.78, 0.76, 0.56)
	var stem := young.lerp(gold.darkened(0.1), ripe)
	var head := young.lightened(0.1).lerp(gold, ripe)
	return [stem, head]

func _draw_crop(r: Rect2, crop: int, frac: float, ready: bool, index: int) -> void:
	var o := r.position
	var C := _cell
	# Sprouts first, whatever the crop (hops start up the twine instead).
	if frac < 0.22 and crop != FarmPlot.CropType.HOPS:
		var sprout := Color(0.48, 0.74, 0.32)
		for k in 3:
			for j in 2:
				var p := o + Vector2(C * (0.25 + 0.5 * j) + (_jit(index, k * 2 + j) - 0.5) * 3.0, C * (0.2 + 0.3 * k) + 1.0)
				draw_line(p, p + Vector2(-1.5, -2.5), sprout, 1.0)
				draw_line(p, p + Vector2(1.5, -2.5), sprout, 1.0)
		return
	var ripe := smoothstep(0.62, 1.0, frac)
	match crop:
		FarmPlot.CropType.CORN:
			var stalk := Color(0.36, 0.60, 0.26).lerp(Color(0.62, 0.58, 0.30), ripe)
			for j in 2:
				var x := o.x + C * (0.3 + 0.4 * j)
				var top := o.y + C - C * (0.25 + 0.72 * frac)
				draw_line(Vector2(x, o.y + C), Vector2(x, top), stalk, 2.0)
				for k in 3:
					var y := lerpf(o.y + C - 3.0, top + 3.0, (k + 0.5) / 3.0)
					var s := -1.0 if (k + j) % 2 == 0 else 1.0
					draw_line(Vector2(x, y), Vector2(x + s * C * 0.28, y - C * 0.12), stalk.lightened(0.1), 1.6)
				if frac > 0.7:
					draw_line(Vector2(x, top), Vector2(x - 2.5, top - 3.0), Color(0.86, 0.74, 0.40), 1.0)
					draw_line(Vector2(x, top), Vector2(x + 2.5, top - 3.0), Color(0.86, 0.74, 0.40), 1.0)
				if frac > 0.55:
					draw_circle(Vector2(x + 2.0, lerpf(o.y + C, top, 0.45)), 1.8, Color(0.62, 0.74, 0.36).lerp(Color(0.95, 0.82, 0.30), ripe))
		FarmPlot.CropType.HOPS:
			var leaf := Color(0.30, 0.58, 0.24)
			var cone := Color(0.66, 0.84, 0.42) if not ready else Color(0.78, 0.88, 0.50)
			for tx in [C * 0.36, C * 0.64]:
				var x: float = o.x + tx
				var top := o.y + C - C * clampf(frac * 1.05, 0.1, 0.97)
				var y := o.y + C - 2.0
				var k := 0
				while y > top:
					var s := -1.0 if k % 2 == 0 else 1.0
					draw_circle(Vector2(x + s * 2.0, y), 2.0, leaf)
					draw_circle(Vector2(x + s * 3.2, y - 1.5), 1.3, leaf.darkened(0.15))
					if frac > 0.55 and k % 2 == 1:
						draw_circle(Vector2(x - s * 1.6, y + 1.0), 1.4, cone)
					y -= 4.0
					k += 1
		FarmPlot.CropType.SUGAR_BEET:
			var leaf := Color(0.30, 0.56, 0.26)
			var center := o + Vector2(C * 0.5, C * 0.58)
			var n := 5 + int(frac * 3.0)
			for k in n:
				var a := TAU * float(k) / float(n) + _jit(index, k)
				var tip := center + Vector2(cos(a), sin(a) * 0.7) * C * (0.18 + 0.24 * frac)
				draw_line(center, tip, leaf.lightened(0.1 * (k % 2)), 3.0)
				draw_circle(tip, 2.0, leaf)
			if frac > 0.45:
				draw_circle(center, 2.0 + 2.0 * frac, Color(0.56, 0.18, 0.34))
				draw_circle(center + Vector2(-0.8, -0.8), 0.9 + frac, Color(0.72, 0.30, 0.46))
		_:
			# Grains: rows of stalks that turn from green to gold, with heads by type.
			var cols: Array = _grain_colors(crop, ripe)
			var stem: Color = cols[0]
			var head: Color = cols[1]
			var h := C * (0.22 + 0.62 * frac) * (1.15 if crop == FarmPlot.CropType.RYE else 1.0)
			for k in 5:
				var x := o.x + C * (0.12 + 0.19 * k) + (_jit(index, k) - 0.5) * 2.0
				var base_y := o.y + C - 1.0
				var lean := (_jit(index, k + 5) - 0.5) * 3.0 + ripe * 1.5
				var tip := Vector2(x + lean, base_y - h * (0.88 + 0.12 * _jit(index, k + 11)))
				draw_line(Vector2(x, base_y), tip, stem, 1.1)
				draw_line(Vector2(x, base_y - h * 0.35), Vector2(x - 2.5, base_y - h * 0.5), stem.darkened(0.1), 1.0)
				if frac < 0.45:
					continue
				match crop:
					FarmPlot.CropType.WHEAT:
						draw_rect(Rect2(tip + Vector2(-1.5, -1.0), Vector2(3.0, 5.0)), head)
					FarmPlot.CropType.RYE:
						draw_rect(Rect2(tip + Vector2(-0.8, -1.0), Vector2(1.6, 6.0)), head)
						draw_line(tip + Vector2(0, -1), tip + Vector2(0.5, -5), head.lightened(0.2), 0.8)
					FarmPlot.CropType.OATS:
						for d in 3:
							draw_circle(tip + Vector2((d - 1) * 2.2, 1.0 + d * 1.6), 1.1, head)
					_:
						draw_rect(Rect2(tip + Vector2(-1.1, -1.0), Vector2(2.2, 4.5)), head)
						draw_line(tip + Vector2(-0.5, -1), tip + Vector2(-2.0, -5), head.lightened(0.25), 0.8)
						draw_line(tip + Vector2(0.5, -1), tip + Vector2(2.0, -5), head.lightened(0.25), 0.8)


# ─── Prompt UI ───────────────────────────────────────────────────────────────
func _build_prompt() -> void:
	_prompt_layer = CanvasLayer.new()
	_prompt_layer.layer = 60
	add_child(_prompt_layer)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 1.0;  panel.anchor_bottom = 1.0
	panel.offset_left = -160; panel.offset_right = 160
	panel.offset_top = -70;   panel.offset_bottom = -38
	_prompt_layer.add_child(panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 14)
	_prompt_label.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0))
	panel.add_child(_prompt_label)
	_prompt_layer.visible = false

func _show_prompt(count: int) -> void:
	if _prompt_label:
		_prompt_label.text = "Hold [Q / X] to water — %d plot%s in range" % [count, "" if count == 1 else "s"]
		_prompt_layer.visible = true

func _hide_prompt() -> void:
	if _prompt_layer:
		_prompt_layer.visible = false

func _find_player() -> Node2D:
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.get("player") != null and is_instance_valid(mover.player):
		return mover.player as Node2D
	var p = get_tree().get_first_node_in_group("player")
	return p as Node2D if p is Node2D else null
