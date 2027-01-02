# packaging_line.gd
# Attach to Bottler / Can Line StaticBody2D nodes.
#
# Responsibilities:
#   • Spawns an input TankValve so hoses from a BBT can connect
#   • Owns a CanningRun instance that manages the actual canning logic
#   • Opens a menu (E key or click) to:
#       - Select which BBT to pull from
#       - Start / Stop the line
#       - Run CIP
#       - Toggle operator auto-mode
#   • Detects nearby pallets via slot Area2Ds (INPUT = empties, OUTPUT = cases)
#   • Displays a HUD alert when the output pallet is full or empties run out
#   • Drives itself via _process() — converts real delta to game seconds automatically
extends StaticBody2D
class_name PackagingLine

signal valve_clicked(valve)

# ── Config ────────────────────────────────────────────────────────────────────
@export var line_name: String = "Packaging Line"
## CAN_LINE = 0, BOTTLER = 1  (matches CanningRun.LineType)
@export_enum("Can Line", "Bottler") var line_type_export: int = 0
## When true, this bottler runs the 12×750ml format (sour-warehouse bottler):
## takes empty 750ml bottles, outputs 750ml cases.
@export var bottle_750ml: bool = false

# ── Internal nodes ────────────────────────────────────────────────────────────
var _valve: TankValve = null
var _area: Area2D     = null
var _player_inside: bool = false
## "left" or "right" — which side of the machine the inlet valve sits on
var _valve_side: String = "left"

# ── Canning session ───────────────────────────────────────────────────────────
var _run: CanningRun = null

# ── ACTIVE pallets (the ones the run is drawing empties from / packing cases onto)
var _input_pallet: Pallet  = null   # empties
var _output_pallet: Pallet = null   # finished goods

# ── Load / unload pads ────────────────────────────────────────────────────────
# One dict per pad: {is_output: bool, offset: Vector2, pallet: Pallet,
#                    marker: PalletSlotMarker, zone: Area2D}
# Empties pads (north) first, then cases pads (south). Seated pallets beyond the
# active one are STAGED: the run rolls onto them by itself (CanningRun reserves).
var _slots: Array = []

# ── Auto pallet cell (50 BBL tiers +, see PackagingLineSpec) ─────────────────
# Conveyor lane positions: {is_output, offset, pallet, marker}. Infeed lane (north,
# outer row) holds staged pallets of empties; outfeed lane (south, outer row) holds
# full cases pallets the machine pushed off the pads.
var _lanes: Array = []
## Bare pallets recycled by the depalletizer, waiting in the dispenser.
var _magazine: int = 0
## The line stopped because it ran out of pallets — restart it once automation
## has fed it again.
var _auto_paused: bool = false
var _auto_cd: float = 0.0
var _pallets_bought: int = 0

# First marker each side (alerts refresh these; old single-slot callers).
var _input_marker:  PalletSlotMarker = null
var _output_marker: PalletSlotMarker = null

# ── HUD alert node (created lazily) ──────────────────────────────────────────
var _hud_alert: CanvasLayer = null

# ── Upgrade tier (PackagingLineSpec) ─────────────────────────────────────────
## 0 = starter (15 BBL scale). Brewery lines only — the 750ml sour bottler is a
## fixed machine and keeps its old look/speed.
var tier: int = 0
var _art: PackagingLineArt = null
var _col_shape: RectangleShape2D = null
var _area_shape: RectangleShape2D = null
var _brand_refresh: float = 0.0

# ── A line the player laid out (LineSim runs it, OwnLineArt draws it) ─────────
## {} = the ready-made machine. Otherwise this node is only the filler, and the unload
## table, belts, labeler and packing table stand where the player put them.
var own: Dictionary = {}
## A layout the player hasn't finished, to pick up again (OwnLineBuilder).
var unfinished: Dictionary = {}
var drafting := false            # being laid out right now: nothing to bump into, no pallets
var _pieces: Array[Node] = []

func is_own() -> bool:
	return not own.is_empty()

## Can the player lay this line out themselves? The small ones, while they stand still.
func can_build() -> bool:
	return is_tiered() and tier == 0

## Show `layout` as this line ({} = the ready-made machine), finished or not.
func show_own(layout: Dictionary) -> void:
	own = layout
	_send_runners_home()
	_apply_tier_geometry()

## The layout is finished (or taken apart): run it and remember it.
func keep_own(layout: Dictionary) -> void:
	show_own(layout)
	if is_own():
		_hire(own_art().sim)
	else:
		_run.use_sim(null)
	_store_tier_state()

func _hire(sim: LineSim) -> void:
	sim.wants_trip = _wants_trip
	sim.start_trip = _start_trip
	_run.use_sim(sim)

## Back to the ready-made machine, and all the money back. It's a good bit longer than the
## filler was: if it doesn't fit where it stands, the player puts it somewhere else.
func take_apart() -> void:
	OwnLineBuilder.settle({"belts": [], "levels": {}, "paid": own.get("paid", 0)}, get_node("/root/EconomyManager"))
	keep_own({})
	var here := Rect2(global_position + reserved_rect().position, reserved_rect().size)
	var vmm := get_node("/root/VesselMoveManager")
	if not vmm.brewery_bounds().encloses(here) or ReleaseLine.obstacles(get_tree(), self).any(func(r: Rect2) -> bool: return r.intersects(here)):
		vmm.start_move(self)

# ── Out of order when a new game starts (LineRepair) ──────────────────────────
var broken: Dictionary = {}      # {} = it works
var _crate_art: Node2D = null

func is_broken() -> bool:
	return not broken.is_empty()

func set_broken(how: Dictionary) -> void:
	broken = how
	if _run != null:
		_run.out_of_order = is_broken()
	_store_tier_state()
	_show_broken()

func fixed(id: String) -> void:
	broken["left"].erase(id)
	_store_tier_state()

## The sign and OG's crate in front of it.
func _show_broken() -> void:
	if _crate_art != null:
		_crate_art.queue_free()
		_crate_art = null
	if _art != null:
		_art.modulate = Color(0.72, 0.68, 0.64) if is_broken() else Color.WHITE
	if not is_broken():
		return
	_crate_art = Node2D.new()
	_crate_art.name = "OutOfOrder"
	_crate_art.z_index = 2
	add_child(_crate_art)
	for it: Array in [["crate", Vector2(14, 8)], ["sign", Vector2(66, 6)]]:
		var s := Sprite2D.new()
		s.texture = load("res://assets/brewery/line_repair/%s.png" % it[0])
		s.scale = Vector2.ONE * 0.5
		s.position = Vector2(0, _half_size().y) + it[1]
		_crate_art.add_child(s)

# People taking pallets to and from it (LineSim.JOBS "empties" and "cases").
var _runners: Array = []
const AIR_SPOILS := 0.2          # what beer loses with air in every bottle
var trip_problem := {}           # why the last one couldn't go, by job

## The pallet place at one end of the line, or null.
func slot_at(is_output: bool) -> Variant:
	for s: Dictionary in _slots:
		if s.is_output == is_output:
			return s
	return null

func _wants_trip(what: String) -> bool:
	var s: Variant = slot_at(what == "cases")
	if s == null or _run == null or not _run.is_running or _runners.any(func(r: PalletRunner) -> bool: return r.trip == what):
		return false
	if what == "empties":
		return not own["live"]["dry"] and (s.pallet == null or s.pallet.is_empty())
	return s.pallet == null or s.pallet.is_full()

func _start_trip(what: String, who: int) -> bool:
	if Time.get_ticks_msec() < int(trip_problem.get(what + "_again", 0)):
		return false
	if what == "samples":
		return _send_runner(what, who, "filler", "There's no way through to the lab.")
	if LineStock.TRIPS.has(what):
		return _send_runner(what, who, LineStock.TRIPS[what], "")
	var s: Dictionary = slot_at(what == "cases")
	if what == "empties" and s.pallet != null:         # the bare one goes on the pile for cases
		var bare: Pallet = s.pallet
		_release_slot(s)
		bare.queue_free()
		_magazine += 1
	if what == "cases" and s.pallet == null:           # nothing to take away: just put one down
		_set_out_pallet()
		return false
	if what == "empties":
		return _send_runner(what, who, "unload", "There are no more pallets of empty %s in the brewery. Order some." % _run.sim.thing())
	return _send_runner(what, who, "packer", "The cold room is full, or there's no way through to it, so the full pallet stays here.")

func _send_runner(what: String, who: int, from: String, no_go: String) -> bool:
	var r := PalletRunner.send(self, what, who, global_position + _run.sim.stand(from))
	if r == null:
		if no_go != "":
			trip_problem[what] = no_go
		trip_problem[what + "_again"] = Time.get_ticks_msec() + 3000
		return false
	trip_problem.erase(what)
	_runners.append(r)
	return true

func runner_back(r: PalletRunner) -> void:
	_runners.erase(r)
	if r.trip == "cases" and slot_at(true) != null and slot_at(true).pallet == null:
		_set_out_pallet()
	if _run.sim != null and r.person < _run.sim.people():
		_run.sim.back(r.person, r.trip)
	r.queue_free()

func _set_out_pallet() -> void:
	var s: Dictionary = slot_at(true)
	var p: Variant = _dispense_pallet(global_position + s.offset)
	if p != null:
		_seat(s, p)
		_sync_pallets_to_run()

func _send_runners_home() -> void:
	for r: PalletRunner in _runners:
		r.queue_free()
	_runners.clear()
	if own.has("live"):
		for p: Dictionary in own["live"].get("people", []):
			p["away"] = ""
			p["gone"] = 0.0

func own_art() -> OwnLineArt:
	return _art as OwnLineArt

## Solid machines and the floor the belts and pallets take, so nothing gets put on them.
## Belts can be walked under.
func _build_pieces() -> void:
	for n in _pieces:
		n.queue_free()
	_pieces.clear()
	if drafting or not is_own():
		return
	for f: Array in OwnLineArt.floor_of(own, _out_pad_offsets().size()):
		var r: Rect2 = f[1]
		var b := OwnLinePiece.new()
		b.size = r.size
		b.position = r.get_center()
		b.solid = f[0] in ["unload", "labeler", "packer", "table"]
		b.set_meta("what", f[0])
		add_child(b)
		_pieces.append(b)


func is_tiered() -> bool:
	return not bottle_750ml


# ─────────────────────────────────────────────────────────────────────────────
# Lifecycle
# ─────────────────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("packaging_lines")
	if is_tiered():
		_restore_tier_state()
		_apply_tier_geometry()
		_show_broken()
	_spawn_input_valve()
	_create_proximity_area()
	_create_pallet_slots()
	_init_run()
	# Self-restore position from the save cache. The sour-warehouse bottler has no
	# root script to drive SaveSystem.load_scene_data(), so it pulls its own state.
	# Matches by node name; brewery lines (not cached here) get {} and no-op.
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("get_pending_packaging_line_data") and not is_tiered():
		var d: Dictionary = ss.get_pending_packaging_line_data(name)
		if not d.is_empty():
			load_save_data(d)
	if is_tiered():
		# Bring in the owned auto forklifts (once per scene; the call is idempotent).
		_spawn_fleet.call_deferred()
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and vmm.has_signal("vessel_moved") and is_tiered():
		vmm.vessel_moved.connect(func(n):
			if n == self:
				_store_tier_state())


func _spawn_fleet() -> void:
	if is_inside_tree():
		AutoForklift.ensure_fleet(get_tree())


func _init_run() -> void:
	_run = CanningRun.new()
	_run.line_type = line_type_export
	_run.is_750ml = bottle_750ml
	_run.out_of_order = is_broken()
	if is_tiered():
		_run.cases_per_minute = PackagingLineSpec.cases_per_minute(line_type_export, tier)
	if is_own():
		_send_runners_home()
		_hire(own_art().sim)
	_run.pallet_full.connect(_on_pallet_full)
	_run.empties_empty.connect(_on_empties_empty)
	_run.bbt_empty.connect(_on_bbt_empty)
	_run.needs_cip.connect(_on_needs_cip)
	# every case actually packed joins the end-of-line queue the packer / robot loads
	_run.case_produced.connect(func(_total: int) -> void:
		if _art != null:
			_art.on_case_produced())


# ─── Tiers: footprint, art, persistence, upgrade ─────────────────────────────

## Key into FixtureMover.packaging_lines — scene + node name, so a same-named
## line in another scene never picks up this one's tier.
func _tier_key() -> String:
	# `owner` is the scene root this line was saved in (set even during the first
	# _ready, when current_scene may not be assigned yet).
	var scene: Node = owner
	if scene == null and is_inside_tree():
		scene = get_tree().current_scene
	var sf: String = scene.scene_file_path.get_file() if scene else ""
	return "%s:%s" % [sf, name]


func _restore_tier_state() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm == null or not ("packaging_lines" in fm):
		return
	var d = fm.packaging_lines.get(_tier_key(), {})
	if not (d is Dictionary) or d.is_empty():
		return
	tier = clampi(int(d.get("tier", 0)), 0, PackagingLineSpec.tier_count(line_type_export) - 1)
	_magazine = int(d.get("magazine", 0))
	if d.has("x") and d.has("y"):
		global_position = Vector2(float(d["x"]), float(d["y"]))
	_valve_side = str(d.get("valve_side", _valve_side))
	if tier == 0:
		own = d.get("own", {})
	broken = d.get("broken", {})


func _store_tier_state() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm == null or not ("packaging_lines" in fm):
		return
	fm.packaging_lines[_tier_key()] = {
		"tier": tier, "x": global_position.x, "y": global_position.y, "valve_side": _valve_side,
		"magazine": _magazine,
	}
	if is_own():
		fm.packaging_lines[_tier_key()]["own"] = own     # the line itself, so a save has it as it is now
	if is_broken():
		fm.packaging_lines[_tier_key()]["broken"] = broken


## Machine half-size in px for the current tier (the sour bottler keeps 170×100).
func _half_size() -> Vector2:
	if not is_tiered():
		return Vector2(85, 50)
	if is_own():
		return OwnLineArt.filler_box(own, OwnLineArt.half_filler(line_type_export)).size * 0.5
	return PackagingLineSpec.size_px(line_type_export, tier) * 0.5


## Empties pads on the NORTH side along the infeed (left) end; cases pads on the
## SOUTH side along the discharge (right) end — product flows left → right.
## The 750ml sour bottler keeps its original single pad each side, centred.
func _in_pad_offsets() -> Array:
	if not is_tiered():
		return [Vector2(0, -100)]
	if is_own():
		return [] if drafting else OwnLineArt.in_pads_of(own)
	return PackagingLineSpec.in_pad_offsets(_half_size(), PackagingLineSpec.pad_counts(line_type_export, tier).x)


func _out_pad_offsets() -> Array:
	if not is_tiered():
		return [Vector2(0, 100)]
	if is_own():
		return [] if drafting else OwnLineArt.out_pads_of(own, OwnLineArt.CASE_PADS)
	return PackagingLineSpec.out_pad_offsets(_half_size(), PackagingLineSpec.pad_counts(line_type_export, tier).y)


## First pad each side (kept for callers / tests that think in one slot each).
func _input_slot_offset() -> Vector2:
	return _in_pad_offsets()[0]


func _output_slot_offset() -> Vector2:
	return _out_pad_offsets()[0]


## The floor this line reserves: machine body + both pad strips. VesselMoveManager
## uses it so nothing gets dropped onto the load / unload pads (and the line itself
## can't be placed with its pads on top of other equipment).
func reserved_rect() -> Rect2:
	if not is_tiered():
		return Rect2(-85, -150, 170, 300)   # 750ml sour bottler: original pads north + south
	if is_own():
		return Rect2(-_half_size(), _half_size() * 2.0)    # the rest is _pieces
	var pc := PackagingLineSpec.pad_counts(line_type_export, tier)
	return PackagingLineSpec.reserved_rect(_half_size(), is_automated(), pc.y, pc.x)


func is_automated() -> bool:
	return is_tiered() and PackagingLineSpec.is_automated(line_type_export, tier)


func _in_lane_offsets() -> Array:
	if not is_automated():
		return []
	return PackagingLineSpec.in_lane_offsets(_half_size(), PackagingLineSpec.lane_counts(line_type_export, tier).x,
		PackagingLineSpec.pad_counts(line_type_export, tier).x)


func _out_lane_offsets() -> Array:
	if not is_automated():
		return []
	return PackagingLineSpec.out_lane_offsets(_half_size(), PackagingLineSpec.lane_counts(line_type_export, tier).y,
		PackagingLineSpec.pad_counts(line_type_export, tier).y)


## Resize Visual / Col / label / interact area to the tier footprint and (re)build
## the animated art. Safe to call again after an upgrade.
func _apply_tier_geometry() -> void:
	var h := _half_size()
	var visual = get_node_or_null("Visual") as ColorRect
	if visual:
		visual.position = -h
		visual.size = h * 2.0
		visual.color.a = 0.0   # the art draws the machine; the rect stays for clicks/valve
	var col = get_node_or_null("Col") as CollisionShape2D
	if col:
		# The scene shares one RectangleShape2D between both lines — give each its own.
		if _col_shape == null:
			_col_shape = RectangleShape2D.new()
		_col_shape.size = h * 2.0
		col.shape = _col_shape
		col.position = Vector2.ZERO
	var lbl = get_node_or_null("Label") as Label
	if lbl:
		# On the floor strip in FRONT of the machine (the tall machine art would hide
		# a label above it; the pads own the strips beyond the footprint).
		var spec := PackagingLineSpec.get_tier(line_type_export, tier)
		lbl.text = "%s · %d-head" % [line_name, int(spec["heads"])]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.offset_left = -h.x + 4.0
		lbl.offset_right = h.x
		lbl.offset_top = h.y - 16.0
		lbl.offset_bottom = h.y - 2.0
		lbl.z_index = 2
	if _area_shape:
		_area_shape.size = h * 2.0 + Vector2(30, 40)
	if _art != null and (_art is OwnLineArt) != is_own():
		remove_child(_art)
		_art.queue_free()
		_art = null
	if _art == null:
		_art = OwnLineArt.new() if is_own() else PackagingLineArt.new()
		_art.name = "LineArt"
		add_child(_art)
		_brand_refresh = 0.0
	_art.setup(line_type_export, tier)
	if is_own():
		if lbl:
			lbl.text = line_name
		(_art as OwnLineArt).show_line(line_type_export, LineSim.new(own, line_type_export == PackagingLineSpec.BOTTLE))
	_build_pieces()
	if _valve and is_instance_valid(_valve):
		_valve.position = Vector2(_get_valve_x(visual), _valve_y())
	_art.in_pads = _in_pad_offsets()
	_art.out_pads = _out_pad_offsets()
	_art.in_lane = _in_lane_offsets()
	_art.out_lane = _out_lane_offsets()
	# Pads follow the new machine (more pads at bigger tiers) — only once they exist;
	# the first build happens in _ready via _create_pallet_slots().
	if _run != null:
		_rebuild_pallet_slots()


## Can this line be upgraded to `new_tier` right now? "" = yes, else the reason.
func upgrade_block_reason(new_tier: int) -> String:
	if not is_tiered():
		return "This bottler can't be upgraded."
	if _run and _run.is_running:
		return "Stop the %s before upgrading it." % line_name
	if is_own():
		return "You laid out the %s yourself. Take it apart first to swap in a bigger one." % line_name
	if new_tier <= tier or new_tier >= PackagingLineSpec.tier_count(line_type_export):
		return "No upgrade available."
	return ""


## Swap in the new machine. Pallets in the slots get re-seated at the new ends.
func apply_upgrade(new_tier: int) -> void:
	tier = clampi(new_tier, 0, PackagingLineSpec.tier_count(line_type_export) - 1)
	set_broken({})                 # a new machine; the old one goes, whatever was wrong with it
	_apply_tier_geometry()
	if _run:
		_run.cases_per_minute = PackagingLineSpec.cases_per_minute(line_type_export, tier)
	_store_tier_state()
	print("[PackagingLine] %s upgraded to tier %d (%s)." % [line_name, tier,
		PackagingLineSpec.get_tier(line_type_export, tier)["name"]])


## Owned tiers {CAN: int, BOTTLE: int} from the brewery lines in the tree, falling
## back to the saved FixtureMover state when the brewery scene isn't loaded.
static func owned_tiers(tree: SceneTree) -> Dictionary:
	var out := {PackagingLineSpec.CAN: 0, PackagingLineSpec.BOTTLE: 0}
	var found := false
	for pl in tree.get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and pl.is_tiered():
			out[pl.line_type_export] = maxi(int(out[pl.line_type_export]), pl.tier)
			found = true
	if not found:
		var fm = tree.root.get_node_or_null("FixtureMover")
		if fm and "packaging_lines" in fm:
			for k in fm.packaging_lines:
				var d = fm.packaging_lines[k]
				var lt := PackagingLineSpec.CAN if str(k).ends_with(":CanLine") else PackagingLineSpec.BOTTLE
				if d is Dictionary:
					out[lt] = maxi(int(out[lt]), int(d.get("tier", 0)))
	return out


func _update_art_state(delta: float) -> void:
	if _art == null:
		return
	_art.running = _run != null and _run.is_running
	_brand_refresh -= delta
	if _brand_refresh <= 0.0:
		_brand_refresh = 1.0
		var hex := _resolve_brand_hex(_output_pallet)
		if hex != "" and Color.html_is_valid(hex):
			_art.brand_color = Color.html(hex)
			_art.queue_redraw()
		var d := _current_beer_design(hex)
		if not d.is_empty():
			_art.set_beer_design(d)


## The livery design of the beer being packed (RecipeLibrary recipe "livery"), so the
## belt shows that beer's real can / bottle. No design yet → its brand colour, with
## the lid / crown in the brand colour too. {} when no beer is known.
func _current_beer_design(brand_hex: String) -> Dictionary:
	var rname := ""
	if _run != null and _run.bbt != null and is_instance_valid(_run.bbt) and _run.bbt.has_method("pkg_batch"):
		var b = _run.bbt.pkg_batch()
		if b is Dictionary:
			rname = str(b.get("recipe_name", ""))
	if rname == "" and _output_pallet != null and _output_pallet.has_meta("packaged_beer_data"):
		var bd = _output_pallet.get_meta("packaged_beer_data")
		if bd is Dictionary:
			rname = str(bd.get("recipe_name", ""))
	if rname != "":
		var lib = get_node_or_null("/root/RecipeLibrary")
		if lib and lib.has_method("get_all_recipes"):
			for r in lib.get_all_recipes():
				if r is Dictionary and str(r.get("name", "")) == rname:
					var liv = r.get("livery", {})
					if liv is Dictionary and not liv.is_empty():
						return liv
					break
	if brand_hex == "" or not Color.html_is_valid(brand_hex):
		return {}
	return {"container": LiveryDesign.ContainerType.BOTTLE if line_type_export == 1 else LiveryDesign.ContainerType.CAN_12,
		"base_color": brand_hex, "lid_color": brand_hex, "crown_color": brand_hex, "elements": []}


# ─── Save / Load (position so a moved line reloads where the player left it) ───
func get_save_data() -> Dictionary:
	return {
		"name": name,
		"position_x": global_position.x,
		"position_y": global_position.y,
		"valve_side": _valve_side,
	}

func load_save_data(data: Dictionary) -> void:
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(float(data["position_x"]), float(data["position_y"]))
	_valve_side = str(data.get("valve_side", _valve_side))
	var visual = get_node_or_null("Visual") as ColorRect
	if _valve and is_instance_valid(_valve):
		_valve.position = Vector2(_get_valve_x(visual), _valve_y())


# ─────────────────────────────────────────────────────────────────────────────
# Simulation tick — drives canning run in real time
# TimeManager: 900 real seconds = 1 game day = 86 400 game seconds.
# So 1 real second @ time_scale 1.0 → 96 game seconds.
# ─────────────────────────────────────────────────────────────────────────────

const _REAL_S_PER_GAME_DAY : float = 900.0
const _GAME_S_PER_DAY       : float = 86400.0   # 24 × 3600

func _process(delta: float) -> void:
	_update_art_state(delta)
	if is_own():
		_teach(delta)
	elif is_broken() and _guide == null:
		_add_guide()
	if _run == null or not _run.is_running:
		return
	var tm := get_node_or_null("/root/TimeManager")
	var scale : float = tm.time_scale if tm else 1.0
	var game_delta : float = delta * scale * (_GAME_S_PER_DAY / _REAL_S_PER_GAME_DAY)
	_run.tick_second(game_delta)


var _guide: LineGuide = null
var _teach_t := 0.0

func _add_guide() -> void:
	_guide = LineGuide.new()
	_guide.line = self
	add_child(_guide)

## Tips for someone's first line, and a word when a goal is met (LineLesson).
func _teach(delta: float) -> void:
	_teach_t -= delta
	if _teach_t > 0.0 or drafting:
		return
	_teach_t = 1.0
	if _guide == null and LineLesson.tips_on(get_tree()) and not LineLesson.is_done(own, "run"):
		_add_guide()
	if not _run.is_running or _run.sim == null:
		return
	for id: String in LineLesson.watch(_run.sim):
		if id == "run":
			LineLesson.set_tips(get_tree(), false)
			_show_alert("Your line works! Want it better? Choose Set up your line, then What next?", true)
		else:
			_show_alert("Goal reached: %s." % LineLesson.goal(id)["name"], true)


## Legacy entry-point kept in case external code calls it directly.
func tick_second(delta: float = 1.0) -> void:
	if _run:
		_run.tick_second(delta)


# ─────────────────────────────────────────────────────────────────────────────
# Valve (hose connection)
# ─────────────────────────────────────────────────────────────────────────────

func _spawn_input_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "InputValve"
	_valve.valve_id = "bottom_drain"
	_valve.valve_size = 14.0
	var visual = get_node_or_null("Visual") as ColorRect
	_valve.valve_offset = Vector2(_get_valve_x(visual), _valve_y())
	add_child.call_deferred(_valve)
	_valve.valve_clicked.connect(_on_valve_clicked)


## Returns the X offset for the inlet valve based on _valve_side ("left" or "right").
func _get_valve_x(visual: ColorRect) -> float:
	if _valve_side == "right":
		return (visual.position.x + visual.size.x) if visual else 85.0
	else:
		return visual.position.x if visual else -85.0


## In line with the belt, or in front of it where the player's own belts join the filler.
func _valve_y() -> float:
	return 34.0 if is_own() else 0.0


## Flip the inlet valve to the opposite side of the machine.
## Sets the moved-today flag so the line can't run until tomorrow (same rule as Move Line).
func _flip_inlet_valve() -> void:
	_valve_side = "right" if _valve_side == "left" else "left"
	var visual = get_node_or_null("Visual") as ColorRect
	if _valve and is_instance_valid(_valve):
		_valve.position = Vector2(_get_valve_x(visual), _valve_y())
	# Use the same day-lock as moving the line
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm:
		if line_type_export == 0:
			vmm.can_line_moved_today = true
		else:
			vmm.bottle_line_moved_today = true
	if is_tiered():
		_store_tier_state()
	print("[PackagingLine] Inlet valve moved to %s side — line locked until tomorrow." % _valve_side)


# ─────────────────────────────────────────────────────────────────────────────
# Proximity / interaction area
# ─────────────────────────────────────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "PackagingInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = _half_size() * 2.0 + Vector2(30, 40)   # 200×140 for the old 170×100 body
	_area_shape = shape
	col.shape = shape
	_area.add_child(col)
	add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, line_name)
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)


# ─────────────────────────────────────────────────────────────────────────────
# Load / unload pads
# ─────────────────────────────────────────────────────────────────────────────
# A forklift drops a pallet of EMPTIES on a north pad and an EMPTY pallet on a
# south pad; the run draws empties from one and stacks cases onto the other.
# Bigger lines have several pads each side. Extra seated pallets are STAGED: when
# the active empties pallet runs dry or the active cases pallet fills, the run
# rolls straight onto the next staged one (CanningRun reserves) while the forklift
# swaps the spent pallet out — so a fast line doesn't stop every few minutes.

func _create_pallet_slots() -> void:
	var in_name := "Empty Cans In" if line_type_export == 0 else "Empty Bottles In"
	var in_offs := _in_pad_offsets()
	var out_offs := _out_pad_offsets()
	for i in in_offs.size():
		var lbl := in_name if in_offs.size() == 1 else "%s %d" % [in_name, i + 1]
		_slots.append(_make_slot(false, in_offs[i], lbl, Color(0.35, 0.65, 1.0)))
	for i in out_offs.size():
		var lbl := "Empty Pallet" if out_offs.size() == 1 else "Empty Pallet %d" % (i + 1)
		_slots.append(_make_slot(true, out_offs[i], lbl, Color(0.45, 0.85, 0.35)))
	_input_marker = _slots[0].marker if not in_offs.is_empty() else null
	_output_marker = _slots[in_offs.size()].marker if not out_offs.is_empty() else null
	# Auto pallet cell conveyors (outer rows)
	for o in _in_lane_offsets():
		_lanes.append(_make_lane(false, o))
	for o in _out_lane_offsets():
		_lanes.append(_make_lane(true, o))


func _make_lane(is_output: bool, offset: Vector2) -> Dictionary:
	var marker := PalletSlotMarker.new()
	marker.label_text = "Full out" if is_output else "Empties in"
	marker.tint = Color(0.95, 0.55, 0.30) if is_output else Color(0.95, 0.75, 0.25)
	marker.arrow_dir_override = 1   # infeed rides DOWN onto the pad, outfeed DOWN away from it
	marker.position = offset
	marker.z_index = 1 if is_output else 0
	add_child.call_deferred(marker)
	return {"is_output": is_output, "offset": offset, "pallet": null, "marker": marker}


## Free every pad's marker + zone and build the pads for the current tier. Seated
## pallets stay where they are on the floor; any that overlap a new pad snap back in.
func _rebuild_pallet_slots() -> void:
	for s in _slots:
		if s.pallet != null and is_instance_valid(s.pallet) and s.is_output and _run and _run.bbt:
			_stamp_beer_data(s.pallet)
		if s.marker and is_instance_valid(s.marker):
			s.marker.queue_free()
		if s.zone and is_instance_valid(s.zone):
			s.zone.queue_free()
	_slots.clear()
	for l in _lanes:
		if l.marker and is_instance_valid(l.marker):
			l.marker.queue_free()
	_lanes.clear()
	_input_pallet = null
	_output_pallet = null
	_create_pallet_slots()
	_sync_pallets_to_run()


func _make_slot(is_output: bool, offset: Vector2, label: String, tint: Color) -> Dictionary:
	# Marker added directly to PackagingLine (not inside the Area2D) so it always draws.
	var marker := PalletSlotMarker.new()
	marker.label_text = label
	marker.tint = tint
	marker.arrow_dir_override = 1   # empties in at the START pads, cases onto empty pallets at the END pads
	marker.position = offset
	# North pads sit BEHIND the machine: the machine art (z 1) must draw over them.
	marker.z_index = 1 if is_output else 0
	add_child.call_deferred(marker)
	var slot := {"is_output": is_output, "offset": offset, "pallet": null, "marker": marker, "zone": null}
	slot.zone = _make_detection_zone(slot)
	return slot


## Area2D that detects when a Pallet body enters/exits the pad.
## collision_mask = 1 because Pallet (AnimatableBody2D) is on layer 1 by default.
func _make_detection_zone(slot: Dictionary) -> Area2D:
	var zone := Area2D.new()
	zone.name            = "OutputSlot" if slot.is_output else "InputSlot"
	zone.position        = slot.offset
	zone.collision_layer = 0
	zone.collision_mask  = 1   # layer 1 = where AnimatableBody2D (Pallet) lives

	var col   := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(PackagingLineSpec.PAD_W, PackagingLineSpec.PAD_D)   # pallet 64×90 + margin
	col.shape  = shape
	zone.add_child(col)
	add_child.call_deferred(zone)

	zone.body_entered.connect(func(body: Node2D):
		if body is Pallet:
			if slot.pallet == body or _seated_slot(body) != null:
				return
			# Only a pallet set down at least ~half on the pad seats (same rule as the
			# per-frame snap); just brushing the zone must not yank it onto the pad.
			if body.is_being_moved or _overlap_at(body, global_position + slot.offset) < SNAP_OVERLAP_THRESHOLD:
				return
			# Cargo-type gate: a wrong pallet must NOT seat here. Tell the player
			# exactly what this pad needs and what they actually brought.
			if not _pallet_fits_slot(body, slot.is_output):
				_show_wrong_pallet_note(body, slot.is_output)
				return
			if slot.pallet != null and is_instance_valid(slot.pallet):
				return   # pad already taken
			slot.pallet = body
			if slot.marker:
				slot.marker.set_occupied(true)
			if slot.is_output:
				_attach_cases_view(body)
			_sync_pallets_to_run()
			print("[PackagingLine] %s occupied: %s" % [zone.name, body.cargo_summary()])
	)
	zone.body_exited.connect(func(body: Node2D):
		if body is Pallet and slot.pallet == body:
			# Physics can report an exit while the node still sits on the pad (a body
			# that was just placed by code). Only a real move-off releases the pad.
			if not body.is_being_moved \
					and _overlap_at(body, global_position + slot.offset) >= SNAP_OVERLAP_THRESHOLD:
				return
			_release_slot(slot)
	)
	return zone


## A seated pallet left its pad (forklift pickup / zone exit).
func _release_slot(slot: Dictionary) -> void:
	var p = slot.pallet
	if p != null and is_instance_valid(p) and slot.is_output:
		if _run and _run.bbt:
			_stamp_beer_data(p)   # cases leave carrying their beer's history
		_detach_cases_view(p)
	slot.pallet = null
	if slot.marker:
		slot.marker.set_occupied(false)
	_sync_pallets_to_run()


## The pad a pallet is seated on, or null.
func _seated_slot(pallet) -> Variant:
	for s in _slots:
		if s.pallet == pallet:
			return s
	return null


## Seated pallets on one side, in pad order (left → right for empties,
## right → left for cases — the order the line uses them).
func _seated(is_output: bool) -> Array:
	var out: Array = []
	for s in _slots:
		if s.is_output == is_output and s.pallet != null and is_instance_valid(s.pallet):
			out.append(s.pallet)
	return out


## Pick the ACTIVE empties / cases pallets and hand every other usable seated
## pallet to the run as a staged reserve. Keeps the run's current pallet while it
## is still seated and usable so it never flips mid-pallet.
func _sync_pallets_to_run() -> void:
	var ins := _seated(false).filter(func(p): return not p.is_empty())
	var outs := _seated(true).filter(func(p): return not p.is_full())
	var act_in = null
	var act_out = null
	if _run != null and _run.input_pallet in ins:
		act_in = _run.input_pallet
	elif not ins.is_empty():
		act_in = ins[0]
	if _run != null and _run.output_pallet in outs:
		act_out = _run.output_pallet
	elif not outs.is_empty():
		act_out = outs[0]
	_input_pallet = act_in
	_output_pallet = act_out
	if _run == null:
		return
	_run.input_pallet  = act_in
	_run.output_pallet = act_out
	_run.reserve_input_pallets  = ins.filter(func(p): return p != act_in)
	_run.reserve_output_pallets = outs.filter(func(p): return p != act_out)


# ─────────────────────────────────────────────────────────────────────────────
# Pallet auto-snap  (≥ 45 % overlap → seat perfectly in slot)
#
# WHY group-scan instead of Area2D.get_overlapping_bodies():
#   The forklift re-enables pallet collision via set_deferred(), which fires
#   AFTER _physics_process.  That means body_entered hasn't fired yet when we
#   check, so get_overlapping_bodies() always returns empty on the drop frame.
#   Scanning the "pallets" group with direct rect math has no timing dependency.
# ─────────────────────────────────────────────────────────────────────────────

const SNAP_OVERLAP_THRESHOLD : float = 0.45
const SNAP_ZONE_W             : float = 72.0   # same size as the old Area2D shape
const SNAP_ZONE_D             : float = 96.0

func _physics_process(delta: float) -> void:
	for s in _slots:
		_try_snap_slot(s)
	if not _lanes.is_empty():
		_automate(delta)
	# The run may have rolled onto a staged pallet this tick — mirror it.
	if _run != null and (_run.input_pallet != _input_pallet or _run.output_pallet != _output_pallet):
		_sync_pallets_to_run()
	_refresh_cases_brand_color()


# ─────────────────────────────────────────────────────────────────────────────
# Auto pallet cell (50 BBL tiers and up)
# ─────────────────────────────────────────────────────────────────────────────
# Each step is one machine action; actions are spaced AUTO_STEP_S apart so the
# player can see pallets move (and nothing loops in a single frame).
const AUTO_STEP_S := 0.35

func _automate(delta: float) -> void:
	# Lane bookkeeping every frame: keep seated pallets put, notice forklift pickups,
	# and accept pallets the forklift drops on the lanes (or that reload there).
	for l in _lanes:
		_tend_lane(l)
	_auto_cd -= delta
	if _auto_cd > 0.0:
		return
	if _auto_step():
		_auto_cd = AUTO_STEP_S
		_sync_pallets_to_run()
	# Restart a line that stopped for want of pallets, once it has them again.
	if _auto_paused and _run != null and not _run.is_running:
		_sync_pallets_to_run()
		if _input_pallet != null and _output_pallet != null:
			if _run.start() == "":
				_auto_paused = false
				print("[PackagingLine] %s auto-restarted — pallets fed." % line_name)


## Do ONE automation action, in priority order. Returns true if it did something.
func _auto_step() -> bool:
	# 1. Outfeed: a full cases pallet rides off its pad onto the outfeed conveyor.
	for s in _slots:
		if not s.is_output or not _pallet_ok(s.pallet):
			continue
		if not s.pallet.is_full():
			continue
		var lane = _free_lane(true)
		if lane == null:
			break   # outfeed backed up — the forklift has to clear it
		var p = s.pallet
		_release_slot(s)   # stamps the beer onto the cases
		_put_on_lane(lane, p)
		return true
	# 2. Depalletizer: an empties pallet that's been emptied → bare pallet into the dispenser.
	for s in _slots:
		if s.is_output or not _pallet_ok(s.pallet):
			continue
		if not s.pallet.is_empty():
			continue
		var p = s.pallet
		_release_slot(s)
		p.queue_free()
		_magazine += 1
		_store_tier_state()
		return true
	# 3. Infeed: feed the next staged pallet of empties onto a free empties pad.
	for s in _slots:
		if s.is_output or s.pallet != null:
			continue
		for l in _lanes:
			if l.is_output or not _pallet_ok(l.pallet):
				continue
			var p = l.pallet
			_clear_lane(l)
			_seat(s, p)
			return true
		break
	# 4. Dispenser: a fresh empty pallet onto every free cases pad.
	for s in _slots:
		if not s.is_output or s.pallet != null:
			continue
		var p = _dispense_pallet(global_position + s.offset)
		if p == null:
			break
		_seat(s, p)
		return true
	return false


func _pallet_ok(p) -> bool:
	return p != null and is_instance_valid(p) and not p.is_being_moved


func _free_lane(is_output: bool) -> Variant:
	for l in _lanes:
		if l.is_output == is_output and l.pallet == null:
			return l
	return null


func _put_on_lane(l: Dictionary, p) -> void:
	l.pallet = p
	p.sync_to_physics = false
	p.global_position = global_position + l.offset
	p.rotation = 0.0
	if l.marker:
		l.marker.set_occupied(true)


func _clear_lane(l: Dictionary) -> void:
	l.pallet = null
	if l.marker:
		l.marker.set_occupied(false)


## Machine-place a pallet on a pad (no overlap scan needed).
func _seat(s: Dictionary, p) -> void:
	p.sync_to_physics = false
	p.global_position = global_position + s.offset
	p.rotation = 0.0
	s.pallet = p
	if s.marker:
		s.marker.set_occupied(true)
	if s.is_output:
		_attach_cases_view(p)


## A bare pallet for a cases pad: recycled from the depalletizer, else bought.
func _dispense_pallet(at: Vector2) -> Variant:
	if _magazine > 0:
		_magazine -= 1
		_store_tier_state()
	else:
		var em = get_node_or_null("/root/EconomyManager")
		if em != null:
			if not em.can_afford(PackagingLineSpec.PALLET_COST):
				return null
			em.spend_money(PackagingLineSpec.PALLET_COST)
		_pallets_bought += 1
	var p := Pallet.new()
	p.name = "AutoPallet_%d_%d" % [Time.get_ticks_usec(), randi() % 10000]
	var host: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
	host.add_child(p)
	p.global_position = at   # straight onto its pad — never visible at the scene origin
	p.sync_to_physics = false
	return p


## Keep a lane pallet in place; free the spot when the forklift takes it; accept a
## pallet the forklift drops there (right cargo only).
func _tend_lane(l: Dictionary) -> void:
	var snap_pos: Vector2 = global_position + l.offset
	var cur = l.pallet
	if cur != null:
		if not is_instance_valid(cur) or cur.is_being_moved:
			_clear_lane(l)
		elif cur.global_position.distance_to(snap_pos) > 0.5:
			cur.sync_to_physics = false
			cur.global_position = snap_pos
		return
	for node in get_tree().get_nodes_in_group("pallets"):
		var pallet := node as Pallet
		if pallet == null or pallet.is_being_moved or _seated_slot(pallet) != null or _on_lane(pallet):
			continue
		if _overlap_at(pallet, snap_pos) < SNAP_OVERLAP_THRESHOLD:
			continue
		if l.is_output:
			# Outfeed only takes finished cases of this line's type (e.g. after a reload).
			if pallet.is_empty() or pallet.cargo_var != (_run.expected_case_var() if _run else ""):
				continue
		elif not _pallet_fits_slot(pallet, false):
			continue
		_put_on_lane(l, pallet)
		break


func _on_lane(pallet) -> bool:
	for l in _lanes:
		if l.pallet == pallet:
			return true
	return false


## Automation status for the line menu ("" on manual lines).
func automation_status() -> String:
	if _lanes.is_empty():
		return ""
	var in_n := 0
	var in_cap := 0
	var out_n := 0
	var out_cap := 0
	for l in _lanes:
		if l.is_output:
			out_cap += 1
			out_n += 1 if l.pallet != null else 0
		else:
			in_cap += 1
			in_n += 1 if l.pallet != null else 0
	var txt := "Auto pallet cell: infeed %d/%d staged · outfeed %d/%d full · dispenser %d recycled pallets" % [
		in_n, in_cap, out_n, out_cap, _magazine]
	var agvs := get_tree().get_nodes_in_group("auto_forklifts")
	if agvs.is_empty():
		txt += "\nNo auto forklift — buy one (Equipment → Packaging Lines) to run pallets to the cooler and fetch empties."
	else:
		for a in agvs:
			txt += "\n%s: %s" % [a.name, a.status_text]
	return txt


## Keep the cases-on-pallet visual tinted to the beer's brand color. Done every
## frame because the output pallet is often placed BEFORE the BBT is connected,
## so the color must be picked up as soon as the brand color becomes available.
func _refresh_cases_brand_color() -> void:
	for p in _seated(true):
		_refresh_pallet_cases(p)


func _refresh_pallet_cases(pallet: Pallet) -> void:
	# Only once the pallet actually holds finished cases (the Pallet adds the view).
	if pallet.is_empty():
		return
	var view = pallet.get_node_or_null("CaseLoadView")
	if view == null:
		return
	var hex := _resolve_brand_hex(pallet)
	if hex == "":
		return
	# Hand the view the beer being packed (brand colour + recipe → logo).
	var rname := ""
	var style := ""
	if _run != null and _run.bbt != null and _run.bbt.has_method("pkg_batch"):
		var b = _run.bbt.pkg_batch()
		if b is Dictionary:
			rname = str(b.get("recipe_name", ""))
			style = str(b.get("target_style", ""))
	if rname == "" and pallet.has_meta("packaged_beer_data"):
		var bd = pallet.get_meta("packaged_beer_data")
		if bd is Dictionary:
			rname = str(bd.get("recipe_name", ""))
			style = str(bd.get("target_style", ""))
	var want := {"recipe_name": rname, "label_color": hex, "target_style": style}
	if view.batch != want:
		view.batch = want
		view.queue_redraw()


## Resolves the beer's brand color (HTML hex) from the most reliable source:
## the live BBT batch_data, the pallet's stamped packaged_beer_data, or — as a
## last resort — by looking the recipe up by name in RecipeLibrary. Returns "".
func _resolve_brand_hex(pallet: Pallet) -> String:
	var lc := ""
	var rname := ""
	if _run != null and _run.bbt != null and _run.bbt.has_method("pkg_batch"):
		var b = _run.bbt.pkg_batch()
		if b is Dictionary:
			lc = str(b.get("label_color", ""))
			rname = str(b.get("recipe_name", ""))
	if lc == "" and pallet != null and pallet.has_meta("packaged_beer_data"):
		var bd = pallet.get_meta("packaged_beer_data")
		if bd is Dictionary:
			lc = str(bd.get("label_color", ""))
			if rname == "":
				rname = str(bd.get("recipe_name", ""))
	if lc == "" and rname != "":
		lc = _brand_color_from_recipe(rname)
	# Last resort: scan bright tanks (prefer the one currently serving) for a
	# stored brand color. Covers cases where _run.bbt isn't the expected node.
	if lc == "":
		for bt in get_tree().get_nodes_in_group("bright_tanks"):
			if not is_instance_valid(bt) or not (bt.batch_data is Dictionary):
				continue
			var l := str(bt.batch_data.get("label_color", ""))
			if l == "":
				var rn := str(bt.batch_data.get("recipe_name", ""))
				if rn != "":
					l = _brand_color_from_recipe(rn)
			if l != "":
				lc = l
				if bt.get("state") == BrightTank.BrightTankState.SERVING:
					break   # serving tank is the best match — stop here
	return lc


## Look up a recipe's brand color (HTML hex) by recipe name from RecipeLibrary.
## Returns "" if not found.
func _brand_color_from_recipe(recipe_name: String) -> String:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or not lib.has_method("get_all_recipes"):
		return ""
	for r in lib.get_all_recipes():
		if r is Dictionary and str(r.get("name", "")) == recipe_name:
			return str(r.get("label_color", ""))
	return ""


## Called every physics frame for one pad.
## Handles: snap-in, keep-seated, and detect-pickup.
func _try_snap_slot(slot: Dictionary) -> void:
	var snap_pos : Vector2 = global_position + slot.offset
	var current = slot.pallet
	var marker: PalletSlotMarker = slot.marker
	var is_output: bool = slot.is_output

	# ── Pallet already seated on this pad ─────────────────────────────────
	if current != null and is_instance_valid(current):
		if current.is_being_moved:
			_release_slot(slot)   # forklift just picked it up
		else:
			# Already seated — keep it perfectly centred
			if current.global_position.distance_to(snap_pos) > 0.5 or absf(current.rotation) > 0.01:
				current.sync_to_physics = false
				current.global_position = snap_pos
				current.rotation        = 0.0
		return
	if current != null:
		slot.pallet = null   # freed elsewhere

	# ── Scan all pallets for one overlapping this pad ─────────────────────
	for node in get_tree().get_nodes_in_group("pallets"):
		var pallet := node as Pallet
		if pallet == null:
			continue
		if pallet.is_being_moved:
			if slot.get("warned") == pallet:
				slot["warned"] = null   # picked up again: warn on the next wrong drop
			continue
		if _seated_slot(pallet) != null:
			continue   # already on another pad of this line
		if _overlap_at(pallet, snap_pos) < SNAP_OVERLAP_THRESHOLD:
			continue
		# Cargo-type gate: wrong cargo = no snap. Say why, once per drop.
		if not _pallet_fits_slot(pallet, is_output):
			if slot.get("warned") != pallet:
				slot["warned"] = pallet
				_show_wrong_pallet_note(pallet, is_output)
			continue

		# Snap it in
		pallet.sync_to_physics = false
		pallet.global_position = snap_pos
		pallet.rotation        = 0.0
		slot.pallet = pallet
		if marker:
			marker.set_occupied(true)
		if is_output:
			_attach_cases_view(pallet)
		_sync_pallets_to_run()
		print("[PackagingLine] %s: snapped %s → %s pad" % [name, pallet.name, "cases" if is_output else "empties"])
		break   # only one pallet per pad


## Returns true if this pallet is allowed to snap into the given slot.
##   Input slot  → must carry the correct empties type for this line.
##                 (empty_cans_bulk for can line, empty_bottles_bulk for bottler)
##                 Blank pallets and wrong-type empties are rejected.
##   Output slot → must be a blank pallet (ready to receive cases) OR already
##                 carry the matching case cargo (partial pallet being returned).
func _pallet_fits_slot(pallet: Pallet, is_output: bool) -> bool:
	if is_output:
		# Accept: completely empty pallet (will collect cases)
		if pallet.is_empty():
			return true
		# Accept: partial pallet of the right finished-case type
		var ok_case := _run.expected_case_var() if _run else "bottle_cases_full"
		return pallet.cargo_var == ok_case
	else:
		# Input slot: must have the correct empties cargo — nothing else
		if pallet.is_empty():
			return false   # blank pallet has no empties
		var ok_empty := _run.expected_empties_var() if _run else "empty_bottles_bulk"
		return pallet.cargo_var == ok_empty


## The kind of cargo a slot expects, in plain words (for the player note).
func _slot_expected_label(is_output: bool) -> String:
	if is_output:
		return "an empty pallet (to collect finished cases)"
	return "a pallet of empty cans" if line_type_export == 0 else "a pallet of empty bottles"

## Short name of the slot for the note header.
func _slot_name(is_output: bool) -> String:
	if is_output:
		return "Empty Pallet (end)"
	return "Empty Cans In" if line_type_export == 0 else "Empty Bottles In"

## Toast shown when the player drops the wrong pallet on a slot. Names the exact
## pallet type the slot needs and what they actually brought, so it's never vague.
func _show_wrong_pallet_note(pallet: Pallet, is_output: bool) -> void:
	var carrying: String = pallet.cargo_summary()
	_show_alert("⚠  Wrong pallet for %s (%s)\nThis slot needs %s.\nYou brought: %s" % [
		line_name, _slot_name(is_output), _slot_expected_label(is_output), carrying])

## Fraction of the pallet's area that overlaps a slot zone rectangle.
func _overlap_at(pallet: Pallet, zone_center: Vector2) -> float:
	var pw  : float = pallet._pw()
	var pd  : float = pallet._pd()
	var pr  := Rect2(pallet.global_position - Vector2(pw, pd) * 0.5, Vector2(pw, pd))
	var zr  := Rect2(zone_center - Vector2(SNAP_ZONE_W, SNAP_ZONE_D) * 0.5,
					 Vector2(SNAP_ZONE_W, SNAP_ZONE_D))
	if not pr.intersects(zr):
		return 0.0
	var inter := pr.intersection(zr)
	return (inter.size.x * inter.size.y) / (pw * pd)


# ─────────────────────────────────────────────────────────────────────────────
# Input events
# ─────────────────────────────────────────────────────────────────────────────

func _on_valve_clicked(_v) -> void:
	if not _any_menu_open():
		_open_menu()

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _any_menu_open():
			_open_menu()

func _input(event: InputEvent) -> void:
	# PERFORMANCE: skip the expensive menu scan on non-click events (mouse motion etc.)
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_click_on_visual(event.position):
			_open_menu()
			get_viewport().set_input_as_handled()
		elif _is_click_on_piece(event.position):
			OwnLineMenu.open(self)
			get_viewport().set_input_as_handled()

## Called by VesselInteractionManager when this node wins the E-key contest.
func interact_from_manager() -> void:
	if not _any_menu_open():
		_open_menu()


# ─────────────────────────────────────────────────────────────────────────────
# Main Menu
# ─────────────────────────────────────────────────────────────────────────────

func _open_menu() -> void:
	if GameManager.block_brewing_if_taproom():
		return   # canning/bottling locked while the taproom is open
	if _any_menu_open():
		return
	if is_broken():
		LineRepairMenu.open(self)
		return

	var status = _run.get_status() if _run else {}

	var layer := CanvasLayer.new()
	layer.name = "PackagingLineMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# ── Background dim ──
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	# ── Panel ──
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 500)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -200
	panel.offset_top    = -250
	panel.offset_right  =  200
	panel.offset_bottom =  250
	# The rows outgrow 500 px; grown only downward that pushed Close off the bottom. Stay centred.
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# ── Title ──
	var title := Label.new()
	title.text = line_name
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_add_separator(vbox)

	# ── Status rows ──
	_add_status_label(vbox, "Hose",
		"Connected" if (_valve and _valve.port_connected) else "Not connected",
		_valve and _valve.port_connected)

	var bbt_label = "—"
	if _run and _run.bbt:
		bbt_label = "%s  (%.0f pints)" % [_run.source_display(), _run.source_pints()]
	_add_status_label(vbox, "Source", bbt_label, _run != null and _run.bbt != null)

	_sync_pallets_to_run()
	var n_in_pads := _in_pad_offsets().size()
	var n_out_pads := _out_pad_offsets().size()
	var in_staged := (_run.reserve_input_pallets.size() if _run else 0)
	var out_staged := (_run.reserve_output_pallets.size() if _run else 0)
	var in_label = _input_pallet.cargo_summary() if _input_pallet else "No empties on a pad"
	if in_staged > 0:
		in_label += "  (+%d staged)" % in_staged
	var in_slot_name := "Empty Cans In" if line_type_export == 0 else "Empty Bottles In"
	if n_in_pads > 1:
		in_slot_name += " (%d pads)" % n_in_pads
	_add_status_label(vbox, in_slot_name, in_label,
		_input_pallet != null and not _input_pallet.is_empty())

	var out_label = _output_pallet.cargo_summary() if _output_pallet else "No empty pallet on a pad"
	if out_staged > 0:
		out_label += "  (+%d staged)" % out_staged
	_add_status_label(vbox, "Case pallets at end (%d pads)" % n_out_pads if n_out_pads > 1 else "Case pallet at end", out_label, _output_pallet != null)

	if status.get("needs_cip", false):
		var cip_warn := Label.new()
		cip_warn.text = "⚠  CIP required before next run"
		cip_warn.add_theme_color_override("font_color", Color(0.9, 0.6, 0.1))
		cip_warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(cip_warn)

	# Show a warning if this line was moved today
	var vmm2 = get_node_or_null("/root/VesselMoveManager")
	var _moved_today := false
	if vmm2:
		if line_type_export == 0 and vmm2.can_line_moved_today:
			_moved_today = true
		elif line_type_export == 1 and vmm2.bottle_line_moved_today:
			_moved_today = true
	if _moved_today:
		var mv_warn := Label.new()
		mv_warn.text = "⚠  Line moved today — resumes tomorrow"
		mv_warn.add_theme_color_override("font_color", Color(0.9, 0.5, 0.2))
		mv_warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(mv_warn)

	var speed_lbl := Label.new()
	var base_speed: float = status.get("cases_per_minute", 1.0)
	var eff_speed: float = status.get("effective_cases_per_minute", base_speed)
	if is_own():
		var sim := _run.sim
		speed_lbl.text = "Your own line: %.1f %s / min lately. Slowest: %s" % [sim.per_minute(sim.live["rate"]), sim.thing(), str(LineSim.NAMES[sim.slowest()]).to_lower()]
	elif eff_speed > base_speed + 0.01:
		speed_lbl.text = "Speed: %.2f cases / min (base %.1f + Packaging skills)" % [eff_speed, base_speed]
	else:
		speed_lbl.text = "Speed: %.1f cases / min" % base_speed
	speed_lbl.add_theme_font_size_override("font_size", 11)
	speed_lbl.add_theme_color_override("font_color", Color(0.65, 0.60, 0.50))
	speed_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(speed_lbl)

	if automation_status() != "":
		var auto_lbl := Label.new()
		auto_lbl.text = automation_status()
		auto_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		auto_lbl.add_theme_font_size_override("font_size", 11)
		auto_lbl.add_theme_color_override("font_color", Color(0.95, 0.70, 0.35))
		auto_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(auto_lbl)

	var break_chance: float = status.get("break_chance", 0.0)
	var oz_lost: float = status.get("oz_lost", 0.0)
	if break_chance > 0.0:
		var break_lbl := Label.new()
		break_lbl.text = "Breakage: %.2f%% per unit — %.0f oz of beer lost this run" % [break_chance * 100.0, oz_lost]
		break_lbl.add_theme_font_size_override("font_size", 11)
		break_lbl.add_theme_color_override("font_color", Color(0.65, 0.60, 0.50))
		break_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(break_lbl)

	_build_mentor_row(vbox, layer)

	_add_separator(vbox)

	# ── Source Selector ──
	# Auto-detect happens at Start time, but player can override with a specific BBT.
	var bbt_btn := Button.new()
	var _hose_bbt = _find_hose_bbt()
	if _hose_bbt != null and (_run == null or _run.bbt == null):
		var src_name: String = _hose_bbt.pkg_display() if _hose_bbt.has_method("pkg_display") else _hose_bbt.name
		bbt_btn.text = "Source: %s (via hose)" % src_name
	else:
		bbt_btn.text = "Change BBT Source"
	bbt_btn.custom_minimum_size = Vector2(0, 38)
	bbt_btn.pressed.connect(func():
		_close_menu(layer)
		_open_bbt_selector()
	)
	vbox.add_child(bbt_btn)

	# ── Hose attach / detach ──
	var attach_btn := Button.new()
	attach_btn.text = "Attach Hose"
	attach_btn.disabled = (_valve != null and _valve.port_connected)
	attach_btn.custom_minimum_size = Vector2(0, 38)
	attach_btn.pressed.connect(func():
		_close_menu(layer)
		_attach_hose()
	)
	vbox.add_child(attach_btn)

	var detach_btn := Button.new()
	detach_btn.text = "Detach Hose"
	detach_btn.disabled = (_valve == null or not _valve.port_connected)
	detach_btn.custom_minimum_size = Vector2(0, 38)
	detach_btn.pressed.connect(func():
		_close_menu(layer)
		_detach_hose()
	)
	vbox.add_child(detach_btn)

	_add_separator(vbox)

	# ── Start / Stop ──
	var is_running: bool = status.get("is_running", false)
	var start_btn := Button.new()
	start_btn.text = "⏹  Stop Line" if is_running else "▶  Start Line"
	start_btn.custom_minimum_size = Vector2(0, 44)
	start_btn.pressed.connect(func():
		_close_menu(layer)
		if is_running:
			_auto_paused = false   # a deliberate stop — automation must not restart it
			_run.stop("Player stopped.")
		else:
			_try_start()
	)
	vbox.add_child(start_btn)

	# ── Move Line ──
	var vmm = get_node_or_null("/root/VesselMoveManager")
	var move_btn := Button.new()
	move_btn.text = "Move Line"
	move_btn.disabled = is_running or vmm == null or is_own()
	move_btn.tooltip_text = "Stop the line before moving" if is_running else "Reposition this machine"
	move_btn.custom_minimum_size = Vector2(0, 38)
	move_btn.pressed.connect(func():
		_close_menu(layer)
		if vmm:
			vmm.start_move(self)
	)
	if can_build():
		var pair := HBoxContainer.new()
		vbox.add_child(pair)
		var own_btn := Button.new()
		own_btn.text = "Set up your line" if is_own() else ("Finish your own line" if not unfinished.is_empty() else "Lay out your own line")
		own_btn.disabled = is_running and not is_own()
		own_btn.tooltip_text = "Stop the line first" if own_btn.disabled else "Belts, railings and machines, where you want them"
		own_btn.pressed.connect(func():
			_close_menu(layer)
			if is_own():
				OwnLineMenu.open(self)
			else:
				OwnLineBuilder.start(self)
		)
		for b: Button in [move_btn, own_btn]:
			b.custom_minimum_size = Vector2(0, 38)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pair.add_child(b)
	else:
		vbox.add_child(move_btn)

	# ── Move Inlet Valve ──
	var next_side := "right" if _valve_side == "left" else "left"
	var valve_btn := Button.new()
	valve_btn.text = "Move Inlet Valve → %s side" % next_side.capitalize()
	valve_btn.disabled = is_running
	valve_btn.tooltip_text = "Stop the line before moving the inlet" if is_running \
		else "Moves the hose port to the %s side (line offline today)" % next_side
	valve_btn.custom_minimum_size = Vector2(0, 38)
	valve_btn.pressed.connect(func():
		_close_menu(layer)
		_flip_inlet_valve()
	)
	vbox.add_child(valve_btn)

	# ── CIP ──
	var cip_btn := Button.new()
	cip_btn.text = "Run CIP"
	cip_btn.disabled = is_running
	cip_btn.tooltip_text = "Stop the line before running CIP" if is_running else "Clean the packaging line"
	cip_btn.custom_minimum_size = Vector2(0, 38)
	cip_btn.pressed.connect(func():
		_close_menu(layer)
		_run_cip()
	)
	vbox.add_child(cip_btn)

	# ── Operator indicator ──
	var has_op: bool = status.get("has_operator", false)
	var op_lbl := Label.new()
	op_lbl.text = "Auto Mode: ON  (Packaging Operator assigned)" if has_op \
			else "Auto Mode: OFF  (No Packaging Operator)"
	op_lbl.add_theme_font_size_override("font_size", 11)
	op_lbl.add_theme_color_override("font_color",
		Color(0.4, 0.9, 0.4) if has_op else Color(0.55, 0.55, 0.55))
	op_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(op_lbl)

	_add_separator(vbox)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


func _close_menu(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()


# ─────────────────────────────────────────────────────────────────────────────
# BBT Selector popup
# ─────────────────────────────────────────────────────────────────────────────

func _open_bbt_selector() -> void:
	# Collect every beer source present in this scene (BBTs in the brewery; foeders
	# and barrel racks in the sour warehouse).
	var sources: Array = []
	for grp in ["bright_tanks", "foeders", "barrel_pallets", "sour_blend_tanks"]:
		for s in get_tree().get_nodes_in_group(grp):
			if s.has_method("pkg_ready"):
				sources.append(s)
	if sources.is_empty():
		_show_alert("No beer sources found here.")
		return

	var layer := CanvasLayer.new()
	layer.name = "BBTSelectorMenu"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = WorldPickHighlight.BACKDROP   # see the tanks you pick from (user 12-08)
	bg.set_meta("pad_modal", true)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	var panel_h = 80 + sources.size() * 50
	panel.custom_minimum_size = Vector2(360, panel_h)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -180
	panel.offset_top    = -panel_h / 2
	panel.offset_right  =  180
	panel.offset_bottom =  panel_h / 2
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Select Beer Source"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var pick_btns: Array = []
	var pick_srcs: Array = []
	var pick_names: Array = []
	for src in sources:
		var btn := Button.new()
		var ready: bool = src.pkg_ready()
		btn.text = "%s  (%.0f pints)%s" % [src.pkg_display(), src.pkg_pints(),
			"" if ready else "  — not ready"]
		btn.disabled = not ready
		btn.custom_minimum_size = Vector2(0, 40)
		var chosen = src
		btn.pressed.connect(func():
			_run.bbt = chosen
			_close_menu(layer)
			print("[PackagingLine] Source set to %s" % chosen.pkg_display())
		)
		vbox.add_child(btn)
		pick_btns.append(btn)
		pick_srcs.append(src)
		pick_names.append(src.pkg_display())

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(cancel)

	get_tree().current_scene.add_child(layer)
	# Menu moves off the tanks; the highlighted source glows in the room.
	WorldPickHighlight.attach(layer, panel, pick_srcs, pick_btns, pick_names)


# ─────────────────────────────────────────────────────────────────────────────
# Line actions
# ─────────────────────────────────────────────────────────────────────────────

func _try_start() -> void:
	if is_broken():
		_show_alert("The %s is broken. OG's parts are in the crate beside it." % line_name)
		return
	_sync_pallets_to_run()
	_auto_detect_bbt()   # fill in _run.bbt from the connected hose if not already set
	# SKU lineup: only beers in the packaged lineup can be canned / bottled (kegs are never limited)
	var sku = get_node_or_null("/root/SkuLineup")
	if sku and _run.bbt != null and is_instance_valid(_run.bbt) and _run.bbt.has_method("pkg_batch"):
		var bd = _run.bbt.pkg_batch()
		var beer: String = str(bd.get("recipe_name", "")) if bd is Dictionary else ""
		var claim: Dictionary = sku.claim_for_packaging(beer)
		if not bool(claim["ok"]):
			_show_alert(str(claim["note"]))
			return
		if str(claim["note"]) != "":
			_show_alert(str(claim["note"]), true)
	var err = _run.start()
	if err != "":
		_show_alert("Can't start: %s" % err)
	else:
		print("[PackagingLine] %s running." % line_name)


## Returns the first beer SOURCE connected to this machine via hose, or null.
## Searches bright tanks (brewery), then foeders and barrel racks (sour warehouse).
func _find_hose_bbt() -> Node:
	var hs = get_node_or_null("/root/HoseSystem")
	if hs == null:
		return null
	for grp in ["bright_tanks", "foeders", "barrel_pallets", "sour_blend_tanks"]:
		for src in get_tree().get_nodes_in_group(grp):
			if src.has_method("pkg_ready") and hs.are_connected(self, src):
				return src
	return null


## Walks the HoseSystem graph from this machine to find a connected beer source.
## Skips the manual "Select Source" step when there is only one path.
func _auto_detect_bbt() -> void:
	if _run == null:
		return
	if _run.bbt != null and is_instance_valid(_run.bbt):
		return   # already chosen — respect the player's explicit selection
	var found := _find_hose_bbt()
	if found:
		_run.bbt = found
		var disp: String = found.pkg_display() if found.has_method("pkg_display") else found.name
		print("[PackagingLine] Auto-detected source via hose: %s" % disp)


func _run_cip() -> void:
	# TODO: hook into cip_popup.gd for a timed mini-game
	if _run:
		_run.do_cip()
	_show_alert("CIP complete — line is clean.", true)


func _attach_hose() -> void:
	if _valve:
		_valve.attach_hose(null)
		print("[PackagingLine] Hose attached to '%s'" % line_name)


func _detach_hose() -> void:
	if _valve:
		_valve.detach_hose()
		print("[PackagingLine] Hose detached from '%s'" % line_name)


# ─────────────────────────────────────────────────────────────────────────────
# CanningRun signal handlers → HUD alerts
# ─────────────────────────────────────────────────────────────────────────────

func _on_pallet_full(_ltype: String) -> void:
	# The run either rolls onto a staged pallet or stops — check after it decides.
	_after_pallet_full.call_deferred()


func _after_pallet_full() -> void:
	_sync_pallets_to_run()
	if _run != null and _run.is_running:
		if not is_automated():   # the auto cell handles it quietly
			_show_alert("📦  A cases pallet is full on %s — line rolled onto the next pallet.\nForklift the full one out." % line_name, true)
	elif is_automated():
		_auto_paused = true
		_show_alert("📦  %s paused — the full-pallet outfeed is backed up.\nForklift full pallets off the outfeed conveyor; it restarts by itself." % line_name)
	else:
		_show_alert("📦  Output pallet full on %s!\nForklift it out and drop a fresh empty pallet." % line_name)

func _on_empties_empty() -> void:
	if is_automated():
		_auto_paused = true
		# The depalletizer may just be swapping pallets — only nag if nothing is staged.
		_after_empties_empty.call_deferred()
		return
	_show_alert("🥫  Out of empties on %s!\nBring a fresh pallet of cans/bottles to the input slot." % line_name)

func _after_empties_empty() -> void:
	for l in _lanes:
		if not l.is_output and l.pallet != null:
			return   # a staged pallet is on its way in
	_show_alert("🥫  %s paused — no empties left on the pads or the infeed conveyor.\nStage more pallets of empties on the infeed; it restarts by itself." % line_name)


func _on_bbt_empty() -> void:
	_show_alert("🍺  BBT ran dry on %s!\nSwitch to a different BBT or wait for the next batch." % line_name)

func _on_needs_cip() -> void:
	_show_alert("🧹  %s needs CIP after %d pallets.\nOpen the menu → Run CIP." % [line_name, CanningRun.RUNS_BEFORE_CIP])


# ─────────────────────────────────────────────────────────────────────────────
# HUD alert (auto-dismissing toast — 5 sec)
# ─────────────────────────────────────────────────────────────────────────────

func _show_alert(msg: String, is_good: bool = false) -> void:
	if _hud_alert != null and is_instance_valid(_hud_alert):
		_hud_alert.queue_free()

	_hud_alert = CanvasLayer.new()
	_hud_alert.name = "PackagingAlert"
	_hud_alert.layer = 95

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 70)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.0
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.0
	panel.offset_left   = -170
	panel.offset_top    = 20
	panel.offset_right  = 170
	panel.offset_bottom = 110
	_hud_alert.add_child(panel)

	var lbl := Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color",
		Color(0.4, 0.9, 0.4) if is_good else Color(0.95, 0.85, 0.4))
	panel.add_child(lbl)

	var host: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	host.add_child(_hud_alert)

	get_tree().create_timer(5.0).timeout.connect(func():
		if is_instance_valid(_hud_alert):
			_hud_alert.queue_free()
			_hud_alert = null
	)


# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────

## Packaging skill (packaging_do) row: shows the player's current standing
## and, if this line has an operator who knows more than the player does,
## a button to have that employee mentor them (LearningSystem.mentor()).
func _build_mentor_row(vbox: VBoxContainer, layer: CanvasLayer) -> void:
	var player_skill: float = LearningSystem.skill("packaging_do", LearningSystem.PLAYER)
	var xp_lbl := Label.new()
	xp_lbl.text = "Your Packaging skill: %.0f (%s)" % [player_skill, LearningSystem.tier_label("packaging_do", LearningSystem.PLAYER)]
	xp_lbl.add_theme_font_size_override("font_size", 11)
	xp_lbl.add_theme_color_override("font_color", Color(0.65, 0.60, 0.50))
	xp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(xp_lbl)

	var operator = _run.operator_employee if _run else null
	if operator == null or not is_instance_valid(operator):
		return
	var teacher_skill: float = LearningSystem.skill("packaging_do", operator.id)
	if teacher_skill <= player_skill + 1.0:
		return

	var mentor_btn := Button.new()
	mentor_btn.text = "📖  Have %s mentor you in Packaging" % operator.employee_name
	mentor_btn.tooltip_text = "They're at %.0f — you can't out-learn your teacher, so this brings you up to what they know." % teacher_skill
	mentor_btn.pressed.connect(func():
		_close_menu(layer)
		var result := LearningSystem.mentor("packaging_do", operator.id, LearningSystem.PLAYER)
		if bool(result.get("ok", false)):
			_show_alert("📖  %s taught you Packaging — you're now at %.0f." % [operator.employee_name, float(result.get("new_value", 0.0))], true)
	)
	vbox.add_child(mentor_btn)


func _add_separator(vbox: VBoxContainer) -> void:
	vbox.add_child(HSeparator.new())


func _add_status_label(vbox: VBoxContainer, field: String, value: String, ok: bool) -> void:
	var hbox := HBoxContainer.new()
	var fl := Label.new()
	fl.text = field + ":"
	fl.custom_minimum_size = Vector2(140, 0)
	fl.add_theme_font_size_override("font_size", 12)
	fl.add_theme_color_override("font_color", Color(0.65, 0.60, 0.50))
	hbox.add_child(fl)
	var vl := Label.new()
	vl.text = value
	vl.add_theme_font_size_override("font_size", 12)
	vl.add_theme_color_override("font_color",
		Color(0.4, 0.85, 0.4) if ok else Color(0.8, 0.5, 0.35))
	hbox.add_child(vl)
	vbox.add_child(hbox)


## Stamps the BBT's beer data onto a finished output pallet so the pallet
## carries the full brew history (recipe, scores, ABV, dates, etc.) with it.
func _stamp_beer_data(pallet: Pallet) -> void:
	if pallet == null or _run == null or _run.bbt == null:
		return
	var bbt  = _run.bbt
	var tm   = get_node_or_null("/root/TimeManager")
	var date_str: String = tm.formatted_date() if tm and tm.has_method("formatted_date") else ""

	# Collect quality scores if available. Object.get() returns null for sources
	# without a quality_result (foeders / barrel racks), so this is crash-safe.
	var score     := 0.0
	var grade_str := ""
	var qr = bbt.get("quality_result")
	if qr != null:
		score     = qr.total_score
		grade_str = qr.grade

	# Merge the source's batch_data (via the uniform pkg_batch interface) + the
	# freshly-added packaging fields.
	var data : Dictionary = {}
	var batch = bbt.pkg_batch() if bbt.has_method("pkg_batch") else null
	if batch is Dictionary:
		data.merge(batch)

	# Final bake of cave-derived wild-yeast notes — sealed packaged beer stops
	# absorbing from here on, so this is the last time cave_notes() gets
	# called for this batch (foeder/barrel racks expose it; a live source
	# with no such method just keeps whatever was already merged above, if
	# anything).
	if bbt.has_method("pkg_cave_notes"):
		data["cave_notes_prior"] = bbt.pkg_cave_notes()   # barrel rack: the barrel actually drawn
	elif bbt.has_method("cave_notes"):
		data["cave_notes_prior"] = bbt.cave_notes()
	# …plus a last light touch of whatever air is blowing on bottling day.
	var al = get_node_or_null("/root/CaveAirline")
	if al and data.has("cave_notes_prior"):
		data["cave_notes_prior"] = al.packaging_notes(data["cave_notes_prior"])

	# Sour Warehouse beer: what it picked up there (cave air, barrel oak) becomes
	# part of the packaged beer's flavor. The recipe's own flavor is kept aside.
	# + the souring itself (tart, funk, vinegar — SourTimeline, by the beer's age).
	if data.has("cave_notes_prior") or data.has("barrel_notes") or data.has("sour_notes"):
		var recipe_flavor: Dictionary = data.get("flavor_profile", {})
		data["recipe_flavor_profile"] = recipe_flavor
		data["flavor_profile"] = FlavorProfile.merged(recipe_flavor,
			[data.get("cave_notes_prior", {}), data.get("barrel_notes", {}), data.get("sour_notes", {})])

	# Foeders / barrel racks keep no quality_result — score the sour here, on
	# its finished flavor, so cave air and barrel oak count toward quality.
	var fk = get_node_or_null("/root/FlavorKnowledge")
	if qr == null and not data.is_empty():
		SourFinish.fill_facts(data)
		var fb = BeerQualityCalculator.batch_from_data(data)
		if fk:
			fb.mastery_bridges = fk.bridge_set()
		var sr = BeerQualityCalculator.score(fb)
		score     = sr.total_score
		grade_str = sr.grade
		# Bottled too young, or while the beer is "sick" (ropy): it shows.
		if data.has("sour_age") or data.has("blend_score_mult"):
			# its stage (sick / too young / too old), bottle carbonation from the
			# leftover sugar, and a blend's own multiplier — SourTimeline.package_mult
			# Gueuze-style blends get their fizz IN THE BOTTLE (BottleConditioning):
			# no carbonation verdict at bottling — it's decided by the conditioning.
			var pm_data: Dictionary = data
			if bool(data.get("blended", false)):
				pm_data = data.duplicate()
				pm_data.erase("residual_sugar")
			var pm: Dictionary = SourTimeline.package_mult(pm_data)
			var mult: float = float(pm.mult)
			if absf(mult - 1.0) > 0.001:
				score = SourTimeline.packaged_score(score, pm)
				grade_str = BeerQualityCalculator._grade_from_score(score)
				data["sour_quality_mult"] = mult
				var gm = get_node_or_null("/root/GameManager")
				if gm and gm.has_method("show_toast") and not _run.has_meta("sour_warned"):
					_run.set_meta("sour_warned", true)
					gm.show_toast("Sour bottled: %s (quality x%.2f)." % [", ".join(pm.reasons), mult], 4.0)
		BeerQualityCalculator.stamp(data, sr)
		if data.has("sour_age") and not _run.has_meta("finish_noted"):
			_run.set_meta("finish_noted", true)
			_note_sour(data, score)
		print("[PackagingLine] Scored sour at packaging: %s" % sr)
		if bool(data.get("blended", false)) and not data.has("conditioning"):
			var tmc = get_node_or_null("/root/TimeManager")
			BottleConditioning.start(data, tmc.total_day_count() if tmc else 0, score)
			var gmc = get_node_or_null("/root/GameManager")
			if gmc and gmc.has_method("show_toast") and not _run.has_meta("cond_told"):
				_run.set_meta("cond_told", true)
				gmc.show_toast("Bottled still — the young beer's sugar will carbonate it in the bottle. Leave the cases ~%d days to condition." % BottleConditioning.DAYS, 5.0)

	# The brewer learns from what actually went into the package — once per run.
	if fk and not _run.has_meta("flavor_recorded") and not data.get("flavor_profile", {}).is_empty():
		_run.set_meta("flavor_recorded", true)
		var prof := FlavorProfile.from_dict(data["flavor_profile"])
		var appeal = FlavorAppealCalculator.evaluate(prof, 0.0, fk.bridge_set())
		fk.record_brew(prof, appeal.coherence >= 0.75)

	# Missed by the purge, or not closed on foam: there is air in them, and the beer suffers for it.
	var air := _run.sim.air_share() if _run.sim != null else 0.0
	if air > 0.02:
		score *= 1.0 - AIR_SPOILS * air
		grade_str = BeerQualityCalculator._grade_from_score(score)
		data["air_share"] = air

	data["packaged_date"]   = date_str
	data["packaging_line"]  = line_name
	data["package_type"]    = "can" if line_type_export == 0 else "bottle"
	data["cases_count"]     = pallet.cargo_qty
	data["days_since_packaged"] = 0
	data["total_score"]     = score
	data["grade"]           = grade_str

	pallet.set_meta("packaged_beer_data", data)
	print("[PackagingLine] Stamped beer data onto %s (%s cases, score=%.1f %s)" % [
		pallet.name, pallet.cargo_qty, score, grade_str])


## A sour's first bottling: how it turned out goes in the brew log, and what would have helped
## most on screen.
func _note_sour(data: Dictionary, score: float) -> void:
	var clue := SourFinish.clue(SourFinish.check(data))
	var bl = get_node_or_null("/root/BrewLog")
	if bl:
		var entry: Dictionary = bl.get_batch(int(data.get("brew_id", -1)))
		entry.merge({"status": "Bottled", "current_vessel": "Cases"}, true)
		bl.note_first_taste(int(data.get("brew_id", -1)), score, float(data.get("actual_srm", 0.0)), {"clue": clue})
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast") and clue != "":
		gm.show_toast("First taste of %s: %s" % [str(data.get("recipe_name", data.get("name", "your sour"))), clue], 5.0)

## The finished cases are drawn by the pallet itself (CaseLoadView — the delivery
## van's cardboard cases, stacked), which stays with the pallet wherever it goes.
## Here we only clear the retired flat brick overlay if an old pallet still has one,
## and push the beer being packed onto the view straight away.
func _attach_cases_view(pallet: Pallet) -> void:
	if pallet == null:
		return
	var old = pallet.get_node_or_null("CasesStackView")
	if old:
		old.queue_free()
	_refresh_cases_brand_color()

## Nothing to remove when the pallet leaves — its cases keep showing.
func _detach_cases_view(pallet: Pallet) -> void:
	if pallet == null:
		return
	var v = pallet.get_node_or_null("CasesStackView")
	if v:
		v.queue_free()

# ─────────────────────────────────────────────────────────────────────────────
# Cases-on-pallet visual  (TOP-DOWN view)
# ─────────────────────────────────────────────────────────────────────────────
# We look straight DOWN at the pallet surface (PW × PD).
# Each physical layer of cases covers the entire pallet face — only the TOP
# layer is visible from above.  Cases appear one at a time as they come off the
# line.  When the layer fills (10 cases), the next layer begins with the brick
# pattern rotated 90°, which changes the colour (COL_A ↔ COL_B) so the player
# can see the transition.
#
# Overlapping-brick layout for 10 cases (2+3 / 3+2 pinwheel):
#
#   Even layer                     Odd layer
#   ┌────────┬──────────────────┐  ┌──────────────────┬────────┐
#   │ port·0 │ land·0           │  │ land·0           │ port·0 │
#   ├────────┤ · · · · · · · ·  │  │ · · · · · · · ·  ├────────┤
#   │ port·1 │ land·1           │  │ land·1           │ port·1 │
#   │        │ · · · · · · · ·  │  │ · · · · · · · ·  │        │
#   │        │ land·2           │  │ land·2           │        │
#   ├────────┴──────────────────┤  ├──────────────────┴────────┤
#   │ land·0     │ port·0       │  │ port·0   │ land·0         │
#   │ · · · · ·  ├──────────────│  │──────────┤ · · · · · · ·  │
#   │ land·1     │ port·1       │  │ port·1   │ land·1         │
#   │ · · · · ·  └──────────────│  │──────────┘ · · · · · · ·  │
#   │ land·2                    │  │            land·2          │
#   └───────────────────────────┘  └───────────────────────────┘
#   port = 40 % of PW wide   (~22 px)  — the "portrait" column
#   land = 60 % of PW wide   (~34 px)  — the "landscape" column
#   Vertical divider alternates between north/south halves → seams never align

class _CasesStackView extends Node2D:
	const PW : float = 56.0
	const PD : float = 82.0

	# Warm cardboard colours — distinct from the metallic/glass empties palette
	const COL_EDGE := Color(0.40, 0.24, 0.07, 1.0)   # dark-brown box border
	const COL_TAPE := Color(0.55, 0.78, 0.88, 0.60)  # light-blue tape / seam line
	const COL_BAR  := Color(0.35, 0.65, 0.30, 0.85)  # stack-height progress bar
	# Default cardboard colours used when no brand color is set
	const COL_A_DEFAULT := Color(0.92, 0.81, 0.56, 1.0)
	const COL_B_DEFAULT := Color(0.80, 0.65, 0.38, 1.0)

	var is_can_line  : bool  = false
	var brand_color  : Color = Color(-1, -1, -1, -1)  # sentinel = no brand color set
	var _last_qty    : int   = -1

	func _ready() -> void:
		z_index = 2

	func _process(_delta: float) -> void:
		var pal = get_parent()
		if pal == null:
			return
		var qty := int(pal.cargo_qty) if "cargo_qty" in pal else 0
		if qty != _last_qty:
			_last_qty = qty
			queue_redraw()

	func _draw() -> void:
		var pal = get_parent()
		if pal == null:
			return
		var qty := int(pal.cargo_qty) if "cargo_qty" in pal else 0
		if qty <= 0:
			return

		var total_cases : int = 100 if is_can_line else 50

		# Only the top layer is visible from above; every completed layer beneath
		# it is completely hidden.  Show which layer we are and how many are filled.
		var cur_layer : int  = (qty - 1) / 10       # 0-based layer index
		var in_cur    : int  = qty - cur_layer * 10  # 1..10 cases visible on top

		var is_even : bool  = (cur_layer % 2 == 0)
		# Use brand color tinted slightly lighter/darker per layer, or plain cardboard
		var fill_c: Color
		if brand_color.r >= 0.0:
			# Use the brand color directly so the cases unmistakably read as the
			# beer's brand color. Only a per-layer light/dark shift for depth.
			fill_c = brand_color.lightened(0.10) if is_even else brand_color.darkened(0.12)
		else:
			fill_c = COL_A_DEFAULT if is_even else COL_B_DEFAULT

		var rects := _build_rects(is_even)
		var gap   : float = 0.8

		for i in range(in_cur):
			var r     : Rect2 = rects[i]
			var inner := Rect2(r.position + Vector2(gap, gap),
							   r.size     - Vector2(gap * 2.0, gap * 2.0))
			if inner.size.x < 0.5 or inner.size.y < 0.5:
				continue
			draw_rect(r, COL_EDGE)
			draw_rect(inner, fill_c)
			# Horizontal tape seam across the upper third of each box face
			if inner.size.y >= 4.0:
				var ty := inner.position.y + inner.size.y * 0.38
				draw_line(Vector2(inner.position.x + 0.5, ty),
						  Vector2(inner.position.x + inner.size.x - 0.5, ty),
						  COL_TAPE, 0.5)

		# Stack-height progress bar on the west edge of the pallet
		var progress := clampf(float(qty) / float(total_cases), 0.0, 1.0)
		if progress > 0.0:
			draw_rect(Rect2(-PW * 0.5 - 5.0, PD * 0.5 - PD * progress, 3.0, PD * progress),
					  COL_BAR)


	# Returns 10 Rect2 positions for a single top-down overlapping-brick layer.
	# The pallet origin is at its centre; y increases downward (south).
	func _build_rects(is_even: bool) -> Array:
		var rects  : Array = []
		var h_half : float = PD * 0.5    # north half / south half  (~41 px each)
		var w_n    : float = PW * 0.40   # narrow (portrait) column (~22 px)
		var w_w    : float = PW * 0.60   # wide  (landscape) column (~34 px)
		var lx     : float = -PW * 0.5  # left edge of pallet

		if is_even:
			# North half — left column: 2 portrait cases (stacked vertically)
			for k in range(2):
				rects.append(Rect2(lx,       -h_half + k * (h_half * 0.5),  w_n, h_half * 0.5))
			# North half — right column: 3 landscape cases (stacked vertically)
			for k in range(3):
				rects.append(Rect2(lx + w_n, -h_half + k * (h_half / 3.0),  w_w, h_half / 3.0))
			# South half — left column: 3 landscape cases
			for k in range(3):
				rects.append(Rect2(lx,                k * (h_half / 3.0),   w_w, h_half / 3.0))
			# South half — right column: 2 portrait cases
			for k in range(2):
				rects.append(Rect2(lx + w_w,          k * (h_half * 0.5),   w_n, h_half * 0.5))
		else:
			# Odd layer: swap narrow/wide sides so the seams interlock with even layers
			# North half — left column: 3 landscape cases
			for k in range(3):
				rects.append(Rect2(lx,       -h_half + k * (h_half / 3.0),  w_w, h_half / 3.0))
			# North half — right column: 2 portrait cases
			for k in range(2):
				rects.append(Rect2(lx + w_w, -h_half + k * (h_half * 0.5),  w_n, h_half * 0.5))
			# South half — left column: 2 portrait cases
			for k in range(2):
				rects.append(Rect2(lx,                k * (h_half * 0.5),   w_n, h_half * 0.5))
			# South half — right column: 3 landscape cases
			for k in range(3):
				rects.append(Rect2(lx + w_n,          k * (h_half / 3.0),   w_w, h_half / 3.0))

		return rects


## One of the machines or belts of a line the player laid out.
func _is_click_on_piece(viewport_pos: Vector2) -> bool:
	var at: Vector2 = get_canvas_transform().affine_inverse() * viewport_pos - global_position
	return _pieces.any(func(p: Node) -> bool: return p.get_meta("what") != "pad" and Rect2(p.position - p.size * 0.5, p.size).has_point(at + Vector2(0, OwnLineArt.BELT * 0.5)))


func _is_click_on_visual(viewport_pos: Vector2) -> bool:
	var visual = get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = get_canvas_transform().affine_inverse() * viewport_pos
	return Rect2(global_position + visual.position, visual.size).has_point(world_pos)


func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for menu_name in ["PackagingLineMenu", "BBTSelectorMenu", "PackagingAlert",
					   "BrightTankMenu", "FermentorMenu", "CipPopup", "BbtCipPopup",
					   "TankReadsPopup", "VesselMenu", "BrewhouseMenu", "LauterFlowPanel",
					   "ComputerMenu", "GlassStorageMenu", "RecipeCreation", "GrainOutMinigame",
					   "HoseValvePicker", "BbtHoseValvePicker", "BadConnectionWarning",
					   "DEFilterMenu", "CentrifugeMenu", "CrossFlowMenu"]:
		var node = scene.find_child(menu_name, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false
