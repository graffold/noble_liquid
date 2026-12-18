# keg_storage_manager.gd — Spawns beer keg pallets AND packaging pallets near Keg/Can/Bottle Storage.
# Attach to the KegsStorage node. On _ready(), creates:
#   - 1 Pallet of 8× 1/2 BBL kegs  (3-2-3 column layout)
#   - 1 Pallet of 20× 1/6 BBL kegs (4 cols × 5 rows)
#   - 1 Pallet of empty cans        (7 800 cans, 10 layers)
#   - 1 Pallet of empty bottles     (2 280 bottles, 5 layers)
#
# All 4 pallets sit in a single row against the south brewery wall.
# Left → right order: Cans | 1/6 BBL | 1/2 BBL | Bottles
# (Right → left as requested: Bottles, 1/2 BBL, 1/6 BBL, Cans)
extends Node

## Pallet offsets from KegsStorage center — single row, 90 px apart.
## KegsStorage is positioned at the south wall (y ≈ 1155) by main.tscn.
const CANS_PALLET_OFFSET        := Vector2(-135, 0)   # leftmost  (west)
const SIXTEL_PALLET_OFFSET      := Vector2( -45, 0)
const HALF_BBL_PALLET_OFFSET    := Vector2(  45, 0)
const BOTTLES_PALLET_OFFSET     := Vector2( 135, 0)   # rightmost (east)

## Top-down circle diameters (what you see looking down at the keg)
const HALF_BBL_TOP_DIAM: float = 14.0
const SIXTEL_TOP_DIAM: float   = 9.0
const TOP_PAD: float           = 1.5

## Side-view keg sizes (matches BeerKeg constants)
const SIXTEL_W: float  = 14.0
const SIXTEL_H: float  = 28.0
const HALF_W: float    = 28.0
const HALF_H: float    = 28.0

var _half_bbl_kegs: Array = []
var _sixtel_kegs: Array   = []
var _next_keg_id: int     = 1

## References to the actual Pallet nodes so other systems can find them.
var half_bbl_pallet: Pallet = null
var sixtel_pallet: Pallet   = null
var cans_pallet: Pallet     = null
var bottles_pallet: Pallet  = null

## Last known base position of the KegsStorage anchor — used by group-move
## to calculate which pallets are still "at home" vs moved away by the player.
var _last_base_pos: Vector2 = Vector2.ZERO

## A pallet is considered "moved away" (spawn point vacant) once it's more
## than this many pixels from its spawn position.
const SPAWN_THRESHOLD: float = 150.0


var _fresh_game: bool = false   # a brand-new game (read before main_scene clears the flag)

func _ready() -> void:
	add_to_group("keg_storage_manager")
	var gm = get_node_or_null("/root/GameManager")
	_fresh_game = gm != null and bool(gm.get("is_new_game"))
	call_deferred("_spawn_pallets")
	call_deferred("_spawn_cooler_zone")
	call_deferred("_spawn_competition_zone")
	call_deferred("_setup_interaction")
	call_deferred("_connect_move_signal")
	call_deferred("_connect_time_signals")


## Fixed "Competition Entry" spot in the COLD STORAGE room (top-left corner):
## drop a full keg or case here and it's your entry for the next CUP/FEST.
func _spawn_competition_zone() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	if get_tree().get_first_node_in_group("competition_entry_zone") != null:
		return   # already spawned
	var zone := CompetitionEntryZone.new()
	zone.name = "CompetitionEntryZone"
	zone.add_to_group("view_upright_labels")   # its labels read upright in the turned view
	var sg = get_node_or_null("/root/SiteGrid")
	var cold = scene.get_node_or_null("World/ColdStorage")
	var floor_rect = cold.get_node_or_null("CSFloor") if cold else null
	scene.add_child(zone)   # a floor decal (z −1, see CompetitionEntryZone._ready)

	# Anchor to the cold box's NORTH-WEST corner (the live SiteGrid footprint, so it
	# follows the room's current shape); hops + hop scale live in the SW corner.
	if sg != null and sg.cold_rect.size() == 4:
		zone.global_position = Vector2(float(sg.cold_rect[0]), float(sg.cold_rect[1])) + Vector2(50, 50)
	elif floor_rect:
		zone.global_position = floor_rect.global_position + Vector2(48, 50)
	else:
		# Fallback near the keg storage if the cold-storage room isn't present.
		var sn = get_parent()
		zone.global_position = (sn.global_position if sn else Vector2.ZERO) + Vector2(235, 0)
	print("[KegStorageManager] Competition entry zone at %s" % zone.global_position)


## Create a cooler zone Area2D covering the keg storage area.
func _spawn_cooler_zone() -> void:
	var storage_node = get_parent()
	if storage_node == null:
		return
	var cooler := Area2D.new()
	cooler.name = "CoolerZone"
	cooler.add_to_group("cooler_zones")
	cooler.collision_layer = 0
	cooler.collision_mask  = 0
	var col := CollisionShape2D.new()
	col.name = "CollisionShape2D"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(200, 120)
	col.shape  = shape
	cooler.add_child(col)
	storage_node.add_child(cooler)

	var hint := ColorRect.new()
	hint.name         = "CoolerHint"
	hint.color        = Color(0.15, 0.25, 0.35, 0.3)
	hint.size         = Vector2(200, 120)
	hint.position     = Vector2(-100, -60)
	hint.z_index      = -2
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	storage_node.add_child(hint)
	print("[KegStorageManager] Cooler zone created")


func _spawn_pallets() -> void:
	var storage_node = get_parent()
	if storage_node == null:
		push_warning("[KegStorageManager] No parent node found")
		return

	var base_pos: Vector2 = storage_node.global_position
	_last_base_pos = base_pos   # record initial spawn origin

	# ────────────────────────────────────────────────────────────────────────
	# Keg pallets — packed tight like a real 48"×40" pallet, every keg the SAME
	# upright toon keg (the delivery van's keg, seen from the production-view
	# angle). Layout = _keg_slots(): 1/2 BBL 3-2-3 staggered, 1/6 BBL 5 × 4.
	# ────────────────────────────────────────────────────────────────────────
	half_bbl_pallet = _respawn_half_bbl_pallet(base_pos + HALF_BBL_PALLET_OFFSET)
	for keg in half_bbl_pallet.cargo_nodes:
		_half_bbl_kegs.append(keg)
	sixtel_pallet = _respawn_sixtel_pallet(base_pos + SIXTEL_PALLET_OFFSET)
	for keg in sixtel_pallet.cargo_nodes:
		_sixtel_kegs.append(keg)

	# ────────────────────────────────────────────────────────────────────────
	# Empty Cans Pallet  — 7 800 cans, 10 layers visual
	# ────────────────────────────────────────────────────────────────────────
	cans_pallet = _spawn_pallet_node(base_pos + CANS_PALLET_OFFSET, "EmptyCansPallet")
	cans_pallet.load_cargo("empty_cans_bulk", 7800)

	# ────────────────────────────────────────────────────────────────────────
	# Empty Bottles Pallet — 2 280 bottles, 5 layers visual
	# ────────────────────────────────────────────────────────────────────────
	bottles_pallet = _spawn_pallet_node(base_pos + BOTTLES_PALLET_OFFSET, "EmptyBottlesPallet")
	bottles_pallet.load_cargo("empty_bottles_bulk", 2280)

	# STARTER STOCK (user 12-11): the 8 kegs here stay EMPTY (this is the empty-keg
	# area). A new game gets its two house beers — Pale Never Fails + Saison Tonight —
	# as kegs + half pallets of cans / bottles in the COLD ROOM instead (StarterBrands).
	# Only on a fresh game: on a load, SaveSystem restores whatever is left of it.
	if _fresh_game:
		StarterBrands.stock_new_brewery(self)

	print("[KegStorageManager] Spawned %d half-BBL kegs, %d sixtel kegs, + can & bottle pallets" % [
		_half_bbl_kegs.size(), _sixtel_kegs.size()])


## Fill the 8 starter half-BBL kegs: kegs 0-3 = Pale Ale, 4-7 = Blonde. Color and
## rating are hand-picked here (test convenience). Both are FULL 1/2 BBL kegs.
func _fill_starter_kegs() -> void:
	if _half_bbl_kegs.size() < 8:
		return
	var tm = get_node_or_null("/root/TimeManager")
	var fdate: String = tm.formatted_date() if tm and tm.has_method("formatted_date") else ""

	# Pale Ale — amber-gold, 4★ (rating 82).
	var pale := {
		"recipe_name":  "Pale Ale",
		"target_style": "pale_ale",     # hoppy family
		"label_color":  "d9822b",       # deep amber-gold
		"actual_abv":   5.5,
		"actual_ibu":   40.0,
	}
	# Blonde — pale straw, 4★ (rating 76).
	var blonde := {
		"recipe_name":  "Blonde Ale",
		"target_style": "blonde",       # crisp family
		"label_color":  "f2d16b",       # light straw gold
		"actual_abv":   4.7,
		"actual_ibu":   18.0,
	}
	for i in 8:
		var keg = _half_bbl_kegs[i]
		if not is_instance_valid(keg):
			continue
		if i < 4:
			keg.fill_with_beer(pale, 999.0, fdate, 82.0, 85.0, true)
		else:
			keg.fill_with_beer(blonde, 999.0, fdate, 76.0, 80.0, true)
	for i in 8:
		if is_instance_valid(_half_bbl_kegs[i]):
			_half_bbl_kegs[i].batch_data["starter"] = true
	print("[KegStorageManager] Starter stock: 4× Pale Ale + 4× Blonde (full 1/2 BBL kegs)")


## Ron's part-1 collab beer (the style the player picks in his Day 1 lesson).
## Rating / quality / TTB per style, same scale as the test fill above.
const STARTER_STYLES := {
	"pale_ale": {"recipe_name": "Collab Pale Ale", "target_style": "pale_ale",
		"label_color": "d9822b", "actual_abv": 5.5, "actual_ibu": 40.0, "quality": 82.0, "ttb": 85.0},
	"blonde":   {"recipe_name": "Collab Blonde Ale", "target_style": "blonde",
		"label_color": "f2d16b", "actual_abv": 4.7, "actual_ibu": 18.0, "quality": 80.0, "ttb": 82.0},
	"porter":   {"recipe_name": "Collab Porter", "target_style": "porter",
		"label_color": "3b2316", "actual_abv": 5.8, "actual_ibu": 30.0, "quality": 82.0, "ttb": 84.0},
}

## Swap every untouched starter keg (still full, never poured) to `style_id`.
## Returns how many kegs changed.
func restyle_starter_kegs(style_id: String) -> int:
	if not STARTER_STYLES.has(style_id):
		return 0
	var def: Dictionary = STARTER_STYLES[style_id]
	var bd := {"recipe_name": def["recipe_name"], "target_style": def["target_style"],
		"label_color": def["label_color"], "actual_abv": def["actual_abv"],
		"actual_ibu": def["actual_ibu"], "starter": true}
	var n := 0
	for keg in _half_bbl_kegs:
		if not is_instance_valid(keg) or keg.state != BeerKeg.KegState.FULL:
			continue
		if not keg.batch_data.get("starter", false):
			continue
		if keg.pints_in_keg < keg.get_capacity_pints() - 0.5:
			continue
		keg.batch_data = bd.duplicate(true)
		keg.quality_score = float(def["quality"])
		keg.true_to_brand = float(def["ttb"])
		keg._update_visual()
		n += 1
	print("[KegStorageManager] Starter stock restyled: %d× %s" % [n, def["recipe_name"]])
	return n


# ─── Spawn real Pallet (AnimatableBody2D) ──────────────────────────────────

func _spawn_pallet_node(pos: Vector2, pallet_name: String,
		pallet_w: float = 0.0, pallet_d: float = 0.0) -> Pallet:
	var p      = Pallet.new()
	p.name     = pallet_name
	p.z_index  = 0           # same z as kegs; pallet is added first so it renders behind them
	# Set custom size BEFORE add_child so _ready() builds the right collision/visual.
	if pallet_w > 0.0:
		p.custom_pallet_width = pallet_w
	if pallet_d > 0.0:
		p.custom_pallet_depth = pallet_d
	get_tree().current_scene.add_child(p)
	p.global_position = pos
	return p


# ─── Keg Creation ──────────────────────────────────────────────────────────

func _create_beer_keg(keg_size: int, pos: Vector2, top_view: bool) -> BeerKeg:
	var keg         := BeerKeg.new()
	keg.keg_id      = _next_keg_id
	keg.keg_size    = keg_size
	keg.is_clean    = true
	keg.name        = "BeerKeg_%d" % _next_keg_id
	_next_keg_id   += 1
	keg.global_position = pos

	# collision footprint while on the pallet = the keg's real diameter at art scale
	var half_k: bool = keg_size == BeerKeg.KegSize.HALF_BBL
	var diam: float = minf((16.125 if half_k else 9.25) * BeerKeg.ART_PX_PER_IN, Pallet.PALLET_WIDTH / (3.0 if half_k else 5.0))
	keg.set_meta("on_pallet",     true)
	keg.set_meta("top_diam",      diam)
	keg.set_meta("show_top_view", top_view)

	if top_view:
		var tv         := _KegTopView.new()
		tv.name        = "KegTopView"
		tv.keg_ref     = keg
		tv.top_diameter = diam
		keg.add_child(tv)

	var interaction         := BeerKegInteraction.new()
	interaction.name        = "BeerKegInteraction"
	keg.add_child(interaction)

	get_tree().current_scene.add_child(keg)

	if top_view:
		keg.call_deferred("_hide_visual_for_pallet")

	return keg


## A keg that was saved but doesn't exist in a freshly loaded scene (it was
## spawned later — e.g. a test save or a respawned pallet). Recreated with its
## saved id so SaveSystem._restore_kegs can apply its state.
func create_keg_for_restore(keg_size: int, keg_id: int) -> BeerKeg:
	var keg := _create_beer_keg(keg_size, Vector2.ZERO, false)
	keg.keg_id = keg_id
	keg.name = "BeerKeg_%d" % keg_id
	_next_keg_id = maxi(_next_keg_id, keg_id + 1)
	return keg

## Make sure new kegs never reuse a restored keg's id.
func reserve_keg_id(keg_id: int) -> void:
	_next_keg_id = maxi(_next_keg_id, keg_id + 1)

# ─── Player Interaction (E-key / click on KegsStorage) ─────────────────────

var _player_nearby: bool = false
var _menu_open: bool = false

## Spawn a proximity Area2D on the storage node so the player can interact.
func _setup_interaction() -> void:
	var storage = get_parent()
	if storage == null:
		return

	var area := Area2D.new()
	area.name = "StorageInteractArea"
	area.collision_layer = 0
	area.collision_mask  = 1   # player layer

	var col   := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(340, 110)   # spans all 4 pallets
	col.shape  = shape
	area.add_child(col)
	storage.add_child(area)

	area.body_entered.connect(func(body):
		if body is CharacterBody2D:
			_player_nearby = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, storage, "Keg / Can / Bottle Storage")
	)
	area.body_exited.connect(func(body):
		if body is CharacterBody2D:
			_player_nearby = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)

## Called by VesselInteractionManager on E-key.
func interact_from_manager() -> void:
	if not _menu_open:
		_open_storage_menu()


func _open_storage_menu() -> void:
	if _menu_open:
		return
	_menu_open = true

	var layer := CanvasLayer.new()
	layer.name = "StorageGroupMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 220)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -180
	panel.offset_top    = -110
	panel.offset_right  =  180
	panel.offset_bottom =  110
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Keg / Can / Bottle Storage"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "Move all 4 pallets together, or use the\nforklift to move each one individually."
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.65, 0.60, 0.50))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	vbox.add_child(HSeparator.new())

	var vmm = get_node_or_null("/root/VesselMoveManager")
	var move_btn := Button.new()
	move_btn.text = "Move All Storage"
	move_btn.disabled = vmm == null
	move_btn.custom_minimum_size = Vector2(0, 44)
	move_btn.tooltip_text = "Drag the whole storage group to a new spot"
	move_btn.pressed.connect(func():
		_close_storage_menu(layer)
		if vmm:
			vmm.start_move(get_parent())
	)
	vbox.add_child(move_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_storage_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


func _close_storage_menu(layer: CanvasLayer) -> void:
	_menu_open = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()


# ─── Group move: reposition pallets when the anchor (KegsStorage) moves ────

## Connect to VesselMoveManager.vessel_moved so all 4 pallets follow the anchor.
func _connect_move_signal() -> void:
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and vmm.has_signal("vessel_moved"):
		vmm.vessel_moved.connect(_on_anchor_moved)


func _on_anchor_moved(vessel: Node2D) -> void:
	## When the player uses "Move All Storage", only drag pallets that are
	## still at their spawn points. Pallets already in use (moved away by
	## forklift) are left wherever the player put them — they'll respawn
	## at the new spawn point on the next hour tick.
	if vessel != get_parent():
		return
	var new_base: Vector2 = vessel.global_position
	_move_pallet_if_home(half_bbl_pallet, HALF_BBL_PALLET_OFFSET, new_base)
	_move_pallet_if_home(sixtel_pallet,   SIXTEL_PALLET_OFFSET,   new_base)
	_move_pallet_if_home(cans_pallet,     CANS_PALLET_OFFSET,     new_base)
	_move_pallet_if_home(bottles_pallet,  BOTTLES_PALLET_OFFSET,  new_base)
	_last_base_pos = new_base
	print("[KegStorageManager] Group moved to %s" % new_base)


## Move a pallet to new_base + offset ONLY if it hasn't been moved away
## from its old spawn point by the player.
func _move_pallet_if_home(pal: Pallet, offset: Vector2, new_base: Vector2) -> void:
	if not is_instance_valid(pal):
		return
	var old_spawn := _last_base_pos + offset
	if pal.global_position.distance_to(old_spawn) < SPAWN_THRESHOLD:
		pal.global_position = new_base + offset


# ─── Spawn-point respawn system ─────────────────────────────────────────────

## Connect to TimeManager so we can respawn vacant pallets automatically.
func _connect_time_signals() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	if tm.has_signal("hour_changed"):
		tm.hour_changed.connect(_on_hour_changed)
	if tm.has_signal("day_changed"):
		tm.day_changed.connect(_on_day_changed)


func _on_hour_changed(_hour: int) -> void:
	_check_and_respawn()


func _on_day_changed(_day: int, _month: int, _year: int) -> void:
	_check_and_respawn()


## For each of the 4 pallet slots: if the pallet has been moved away from its
## spawn point (or destroyed), spawn a fresh replacement at the spawn point.
## The moved pallet stays wherever the player left it.
func _check_and_respawn() -> void:
	var storage = get_parent()
	if storage == null:
		return
	var base: Vector2 = storage.global_position

	# Cans
	cans_pallet = _try_respawn(
		cans_pallet,
		base + CANS_PALLET_OFFSET,
		"EmptyCansPallet",
		"empty_cans_bulk", 7800,
		func(_p: Pallet): pass   # the pallet attaches its own empties view
	)

	# Bottles
	bottles_pallet = _try_respawn(
		bottles_pallet,
		base + BOTTLES_PALLET_OFFSET,
		"EmptyBottlesPallet",
		"empty_bottles_bulk", 2280,
		func(_p: Pallet): pass   # the pallet attaches its own empties view
	)

	# Half-BBL keg pallet — respawn with fresh kegs so cargo_nodes is populated
	var half_spawn := base + HALF_BBL_PALLET_OFFSET
	if not is_instance_valid(half_bbl_pallet) \
			or half_bbl_pallet.global_position.distance_to(half_spawn) >= SPAWN_THRESHOLD:
		half_bbl_pallet = _respawn_half_bbl_pallet(half_spawn)

	# Sixtel keg pallet — respawn with fresh kegs
	var six_spawn := base + SIXTEL_PALLET_OFFSET
	if not is_instance_valid(sixtel_pallet) \
			or sixtel_pallet.global_position.distance_to(six_spawn) >= SPAWN_THRESHOLD:
		sixtel_pallet = _respawn_sixtel_pallet(six_spawn)


## Keg slot centres (pallet-local, BACK row first so front kegs draw on top).
## Kegs are packed edge to edge like a real 48" × 40" pallet:
##   1/2 BBL (16 1/8")  3-2-3 staggered rows   = 8
##   1/6 BBL (9 1/4")   5 across × 4 deep      = 20
## Across: the 64 px deck = 48" (BeerKeg.ART_PX_PER_IN). Deep: rows spread over the
## 90 px deck so each keg's footprint stays on it. Each position is the keg's BASE;
## its upright art rises from there (production-view angle, like the FV sprites).
static func _keg_slots(keg_size: int) -> Array:
	var pw: float = Pallet.PALLET_WIDTH
	var pd: float = Pallet.PALLET_DEPTH
	var half: bool = keg_size == BeerKeg.KegSize.HALF_BBL
	var dia_in: float = 16.125 if half else 9.25
	var rows: Array
	if half:
		var d: float = minf(dia_in * BeerKeg.ART_PX_PER_IN, pw / 3.0)
		rows = [[-d, 0.0, d], [-d * 0.5, d * 0.5], [-d, 0.0, d]]
	else:
		var d6: float = minf(dia_in * BeerKeg.ART_PX_PER_IN, pw / 5.0)
		var r6: Array = [-2.0 * d6, -d6, 0.0, d6, 2.0 * d6]
		rows = [r6, r6, r6, r6]
	var foot_d: float = dia_in * pd / 40.0           # keg footprint, deck-depth scale
	var pitch: float = (pd - foot_d) / float(rows.size() - 1)
	var out: Array = []
	for ri in rows.size():
		var y: float = -pd * 0.5 + foot_d * 0.5 + ri * pitch
		for x in rows[ri]:
			out.append(Vector2(float(x), y))
	return out


## Spawn a keg pallet at `pos` with a fresh BeerKeg in every slot.
func _build_keg_pallet(pos: Vector2, pallet_name: String, cargo_var: String, keg_size: int) -> Pallet:
	var slots: Array = _keg_slots(keg_size)
	var pal := _spawn_pallet_node(pos, pallet_name)
	pal.load_cargo(cargo_var, slots.size())
	# keg tops rise above the deck's back edge and would hide the "N kegs" label — put it under the front edge
	var lbl := pal.get_node_or_null("PalletLabel") as Label
	if lbl != null:
		lbl.position.y = Pallet.PALLET_DEPTH * 0.5 + 3.0
	for off in slots:
		var keg := _create_beer_keg(keg_size, pos + (off as Vector2), false)
		keg.home_pallet   = pal
		keg.pallet_offset = off
		pal.cargo_nodes.append(keg)
	print("[KegStorageManager] Spawned %s with %d kegs at %s" % [pallet_name, slots.size(), pos])
	return pal


## Spawn a fresh Half-BBL keg pallet with all 8 BeerKeg nodes wired up.
func _respawn_half_bbl_pallet(half_pos: Vector2) -> Pallet:
	return _build_keg_pallet(half_pos, "HalfBBLPallet", "kegs_half_empty", BeerKeg.KegSize.HALF_BBL)


## Spawn a fresh Sixtel keg pallet with all 20 BeerKeg nodes wired up.
func _respawn_sixtel_pallet(six_pos: Vector2) -> Pallet:
	return _build_keg_pallet(six_pos, "SixtelPallet", "kegs_sixth_empty", BeerKeg.KegSize.SIXTEL)


## Checks whether a pallet is still at its spawn point.
## If it has been moved away or is invalid, spawns a fresh one and returns it.
## Otherwise returns the existing pallet unchanged.
func _try_respawn(current: Pallet, spawn_pos: Vector2,
				  pallet_name: String, cargo_var: String, cargo_qty: int,
				  setup_fn: Callable) -> Pallet:

	# Still at home — nothing to do
	if is_instance_valid(current) \
			and current.global_position.distance_to(spawn_pos) < SPAWN_THRESHOLD:
		return current

	# Spawn point is vacant — create a fresh pallet
	var new_pal := _spawn_pallet_node(spawn_pos, pallet_name)
	new_pal.load_cargo(cargo_var, cargo_qty)
	if setup_fn.is_valid():
		setup_fn.call(new_pal)

	print("[KegStorageManager] Respawned %s at %s" % [pallet_name, spawn_pos])
	return new_pal

# ─── Inner class: draws a top-down keg circle ──────────────────────────────

class _KegTopView extends Node2D:
	const KEG_ART := preload("res://scripts/brewing/keg_art_baker.gd")
	var keg_ref: Node    = null
	var top_diameter: float = 10.0

	func _ready() -> void:
		z_index = 1

	func _draw() -> void:
		if keg_ref == null or not is_instance_valid(keg_ref):
			return
		if keg_ref.is_being_carried:
			return
		if not keg_ref.has_meta("on_pallet") or not keg_ref.get_meta("on_pallet"):
			return

		var radius := top_diameter / 2.0
		# The delivery van's toon keg seen from above (baked once per brand colour).
		if keg_ref.has_method("keg_art_look"):
			var look: Dictionary = keg_ref.keg_art_look()
			var half: bool = keg_ref.get("keg_size") == BeerKeg.KegSize.HALF_BBL
			var tex: Texture2D = KEG_ART.request(half, true, look["brand"])
			if tex != null:
				texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				draw_texture_rect(tex, Rect2(-radius, -radius, top_diameter, top_diameter), false, look["mod"])
				return
		# When full, tint the top surface to the beer brand's label color.
		var is_full: bool = keg_ref.get("state") == BeerKeg.KegState.FULL
		var top_col: Color
		if is_full:
			var lc_str: String = ""
			var bd = keg_ref.get("batch_data")
			if bd is Dictionary:
				lc_str = bd.get("label_color", "")
			top_col = Color(lc_str) if lc_str != "" else Color(0.62, 0.62, 0.65, 1.0)
		else:
			top_col = Color(0.62, 0.62, 0.65, 1.0)   # steel gray (empty)

		draw_circle(Vector2.ZERO, radius,       Color(0.52, 0.52, 0.55, 1.0))  # keg rim (always steel)
		draw_circle(Vector2.ZERO, radius - 1.5, top_col)                        # top surface
		var valve_r: float = maxf(2.0, radius * 0.3)
		draw_circle(Vector2.ZERO, valve_r,                   Color(0.35, 0.35, 0.38, 1.0))  # Sanke valve
		draw_circle(Vector2.ZERO, maxf(1.0, valve_r * 0.5), Color(0.75, 0.2, 0.15, 1.0))   # red cap

	func _process(_delta: float) -> void:
		if keg_ref == null or not is_instance_valid(keg_ref):
			return
		if keg_ref.is_being_carried:
			if visible:
				visible = false
		else:
			if not visible:
				visible = true
			queue_redraw()
