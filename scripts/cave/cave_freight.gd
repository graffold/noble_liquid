# cave_freight.gd — Autoload "CaveFreight": the cave's Band 3 cold storage
# (user 11-30, design: memory band3-cold-storage-design).
#
#   Manganese Ore (Band 3 only) → Manganese Steel → upgrade the BRIDGE so a
#   forklift can cross → build the FREIGHT LIFT at the cave mouth → clear
#   squares on Band 3 floors (1 cleared square = 1 pallet bay, pallets stack 3)
#   → DRIVE pallets from the brewery, out the front door, over the bridge, into
#   the cave and onto the Freight Lift; it sends them down to a gallery. Bring
#   them back up the same way.
#
# Galleries are naturally cold: no cooling units, kegs don't lose quality, and
# finished cases age at half speed (like a fully cooled walk-in). No upkeep.
#
# This node also hands the forklift from scene to scene: the brewery keeps its
# own Forklift1 (hidden while it's away); outside + in the cave a travelling
# forklift (travel_forklift.gd) is spawned. The pallet on the forks travels as
# plain save data (its Pallet + its kegs' BeerKeg save dicts) and is rebuilt as
# real nodes when it comes back into the brewery.
extends Node

signal changed

const BRIDGE_COST := {"manganese_steel": 12, "beam": 20}
const BRIDGE_MINUTES := 600.0       # a full day of work
const FREIGHT_COST := {"manganese_steel": 8, "steel_sheet": 6}
const FREIGHT_MINUTES := 240.0
const SEND_MINUTES := 20.0          # each trip down or up the Freight Lift
const PER_BAY := 3                  # pallets stacked on one cleared square
const GATE_LAYER := 512             # physics layer 10 — only forklifts hit the old bridge's gate

const BREWERY := "res://scenes/main.tscn"
const OUTSIDE := "res://scenes/outside.tscn"
const CAVE := "res://scenes/cave.tscn"

## Where the forklift lands when it drives into a scene: [position, rotation]
## (rotation 0 = facing north/up, PI/2 = east, PI = south, -PI/2 = west).
const ARRIVE := {
	"brewery":        [Vector2(1000, 1110), 0.0],          # just inside the front door
	"outside_front":  [Vector2(1100, 525), PI],            # out of the brewery's front door
	"outside_cave":   [Vector2(4100, 725), -PI / 2.0],     # out of the cave, on the bridge
	"cave":           [Vector2(1720, 2108), PI / 2.0],     # into the cave mouth
}

var bridge_upgraded: bool = false
var freight_lift_built: bool = false
var forklift_at: String = "brewery"     # "brewery" | "outside" | "cave"
var forklift_pos: Vector2 = Vector2.ZERO   # parked spot in that scene (outside / cave)
var forklift_rot: float = 0.0
var carried: Dictionary = {}            # the pallet on the forks: {pallet, kegs, label}
var stored: Dictionary = {}             # row (int) -> Array of payloads in that floor's gallery

var _arriving: String = ""              # set while a drive between scenes is under way
var _forklift: Node = null              # the forklift node in the current scene
var _vis_pallet: Node = null            # the carried pallet's node in outside/cave
var _cooldown: float = 0.0              # ignore door triggers just after arriving
var forklift_at_lift: bool = false      # (cave) the forklift is on the Freight Lift
var player_at_lift: bool = false        # (cave) the walking player is at the Freight Lift
var _arrival_fl: Node = null            # the forklift that just drove in — keep the player in it

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # bookkeeping (parked spot, door cooldown) even behind a menu
	get_tree().node_added.connect(_on_node_added)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(_on_day_changed)

func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _forklift and is_instance_valid(_forklift) and forklift_at != "brewery" and _forklift.name == "TravelForklift":
		forklift_pos = _forklift.global_position
		forklift_rot = _forklift.rotation

# ─── Costs / building ────────────────────────────────────────────────────────
func _inv():
	return get_node_or_null("/root/CraftingInventory")

func cost_missing(cost: Dictionary) -> String:
	var inv = _inv()
	for item in cost:
		var have: int = int(inv.get_count(String(item))) if inv else 0
		if have < int(cost[item]):
			return "Need %d %s (you have %d)." % [int(cost[item]), String(item).replace("_", " "), have]
	return ""

func cost_text(cost: Dictionary) -> String:
	var parts: Array = []
	for item in cost:
		parts.append("%d %s" % [int(cost[item]), String(item).replace("_", " ")])
	return ", ".join(parts)

func _pay(cost: Dictionary, minutes: float) -> void:
	var inv = _inv()
	for item in cost:
		inv.remove(String(item), int(cost[item]))
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(minutes)

func upgrade_bridge() -> String:
	if bridge_upgraded:
		return "The bridge is already steel."
	var why := cost_missing(BRIDGE_COST)
	if why != "":
		return why
	_pay(BRIDGE_COST, BRIDGE_MINUTES)
	bridge_upgraded = true
	changed.emit()
	_refresh_bridge()
	return ""

func build_freight_lift() -> String:
	if freight_lift_built:
		return "The Freight Lift is already built."
	var why := cost_missing(FREIGHT_COST)
	if why != "":
		return why
	_pay(FREIGHT_COST, FREIGHT_MINUTES)
	freight_lift_built = true
	changed.emit()
	return ""

# ─── Galleries ───────────────────────────────────────────────────────────────
func _cs():
	return get_node_or_null("/root/CaveState")

## Band 3 floors you can store on: the band is open and you've stood on the floor.
func gallery_rows() -> Array:
	var cs = _cs()
	var out: Array = []
	if cs == null or cs.current_unlocked_level() < 3:
		return out
	for row in range(cs.band_first_row(3), cs.band_last_row(3) + 1):
		if row <= cs.deepest_row():
			out.append(row)
	return out

## The cleared squares on a floor that serve as pallet bays (player-dug, open),
## in a stable order — 1 square = 1 bay.
func bay_cells(row: int) -> Array:
	var cs = _cs()
	var out: Array = []
	if cs == null:
		return out
	for k in cs._modified.keys():
		if k.y == row and cs._is_player_dug(k.x, k.y, k.z):
			out.append(k)
	out.sort_custom(func(a, b): return a.z < b.z or (a.z == b.z and a.x < b.x))
	return out

func capacity(row: int) -> int:
	return bay_cells(row).size() * PER_BAY

func stored_on(row: int) -> Array:
	return stored.get(row, [])

func free_slots(row: int) -> int:
	return capacity(row) - stored_on(row).size()

func total_stored() -> int:
	var n := 0
	for r in stored:
		n += (stored[r] as Array).size()
	return n

## Send the pallet on the forks down to `row`'s gallery.
func send_down(row: int) -> String:
	if not freight_lift_built:
		return "Build the Freight Lift first."
	if carried.is_empty():
		return "There's no pallet on the forks."
	if not gallery_rows().has(row):
		return "That floor isn't open for storage."
	if free_slots(row) <= 0:
		return "No room on %s — clear more squares there (1 square = %d pallets)." % [_cs().floor_name(row), PER_BAY]
	var r: Array = stored.get(row, [])
	r.append(carried)
	stored[row] = r
	carried = {}
	_spend(SEND_MINUTES)
	if _vis_pallet and is_instance_valid(_vis_pallet):
		if _forklift and is_instance_valid(_forklift):
			_forklift.carried_pallet = null
			if _forklift.has_method("_restore_carry_z"):
				_forklift._restore_carry_z()
		_vis_pallet.queue_free()
	_vis_pallet = null
	changed.emit()
	return ""

## Bring pallet `i` of `row`'s gallery up onto the forks.
func bring_up(row: int, i: int) -> String:
	if not freight_lift_built:
		return "Build the Freight Lift first."
	if not carried.is_empty():
		return "The forks are full — send that pallet down or take it out first."
	var r: Array = stored.get(row, [])
	if i < 0 or i >= r.size():
		return "Nothing there."
	carried = r[i]
	r.remove_at(i)
	if r.is_empty():
		stored.erase(row)
	else:
		stored[row] = r
	_spend(SEND_MINUTES)
	if _forklift and is_instance_valid(_forklift):
		_attach_visual(_forklift)
	changed.emit()
	return ""

static func payload_label(p: Dictionary) -> String:
	var pd: Dictionary = p.get("pallet", {})
	var cv := String(pd.get("cargo_var", ""))
	var qty := int(pd.get("cargo_qty", 0))
	if cv == "" or qty <= 0:
		return "Empty pallet"
	var ct = PalletCargoDatabase.find(cv)
	var name: String = ct.display_name if ct else cv.replace("_", " ")
	var unit: String = ct.unit_label if ct else ""
	var beer := ""
	var bd = pd.get("packaged_beer_data", null)
	if bd is Dictionary and String(bd.get("recipe_name", "")) != "":
		beer = " — " + String(bd.get("recipe_name", ""))
	elif not (p.get("kegs", []) as Array).is_empty():
		var names := {}
		for k in p.get("kegs", []):
			var rn := String((k.get("batch_data", {}) as Dictionary).get("recipe_name", ""))
			if rn != "":
				names[rn] = true
		if not names.is_empty():
			beer = " — " + ", ".join(names.keys())
	return "%d %s (%s)%s" % [qty, unit, name, beer]

func _spend(m: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(m)

## Cold galleries: finished cases age at half speed; kegs don't lose anything.
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	for r in stored:
		for p in stored[r]:
			var pd: Dictionary = p.get("pallet", {})
			var bd = pd.get("packaged_beer_data", null)
			if bd is Dictionary:
				var carry: float = float(bd.get("age_carry", 0.0)) + 0.5
				var whole: int = int(floor(carry))
				bd["days_since_packaged"] = int(bd.get("days_since_packaged", 0)) + whole
				bd["age_carry"] = carry - whole
				if bd.has("total_score"):
					bd["total_score"] = BeerQualityCalculator.aged(float(bd["total_score"]), bd, float(bd["days_since_packaged"]))

# ─── Scene hand-off ──────────────────────────────────────────────────────────
func _on_node_added(n: Node) -> void:
	if n.get_parent() != get_tree().root or n == self:
		return
	var path := String(n.scene_file_path)
	if path in [BREWERY, OUTSIDE, CAVE]:
		_setup_scene.call_deferred(n, path)

func _setup_scene(scene: Node, path: String) -> void:
	# wait for PlayerMover to find + place the player
	for i in 4:
		await get_tree().process_frame
	if not is_instance_valid(scene):
		return
	_forklift = null
	_vis_pallet = null
	forklift_at_lift = false
	player_at_lift = false
	match path:
		BREWERY:
			_setup_brewery(scene)
		OUTSIDE:
			_setup_outside(scene)
		CAVE:
			_setup_cave(scene)
	_arriving = ""

func _pm():
	return get_node_or_null("/root/PlayerMover")

func _connect_door(door: Node, cb: Callable) -> void:
	if door and door is Area2D and not door.body_entered.is_connected(cb):
		door.body_entered.connect(cb)

func _is_driven_forklift(body: Node) -> bool:
	return body != null and body == _forklift and bool(body.get("is_driving"))

# Brewery ────────────────────────────────────────────────────────────────────
func _setup_brewery(scene: Node) -> void:
	var fl: Node = scene.find_child("Forklift1", true, false)
	_connect_door(scene.find_child("DoorToOutside", true, false), _on_brewery_door)
	_build_elevator_node(scene)
	if fl == null:
		return
	_forklift = fl
	if _arriving == "brewery":
		forklift_at = "brewery"
		_enable(fl, true)
		fl.global_position = ARRIVE["brewery"][0]
		fl.rotation = ARRIVE["brewery"][1]
		_cooldown = 1.5
		_arrival_fl = fl
		var pm = _pm()
		if pm and pm.get("player"):
			pm._enter_forklift(fl)
		if not carried.is_empty():
			await _rebuild_in_brewery(scene, fl, carried)
			carried = {}
		changed.emit()
	elif forklift_at != "brewery":
		_enable(fl, false)   # it's parked outside or in the cave

func _enable(fl: Node, on: bool) -> void:
	fl.visible = on
	fl.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if on:
		if fl.has_meta("_cf_layer"):
			fl.collision_layer = int(fl.get_meta("_cf_layer"))
			fl.collision_mask = int(fl.get_meta("_cf_mask"))
	else:
		if not fl.has_meta("_cf_layer"):
			fl.set_meta("_cf_layer", fl.collision_layer)
			fl.set_meta("_cf_mask", fl.collision_mask)
		fl.collision_layer = 0
		fl.collision_mask = 0

func _on_brewery_door(body: Node) -> void:
	if _cooldown > 0.0 or not _is_driven_forklift(body):
		return
	# pack the pallet on the forks (and its kegs) up as data, then drive out
	var pal = body.get("carried_pallet")
	if pal != null and is_instance_valid(pal):
		carried = _pack(pal)
		for keg in (pal.get("cargo_nodes") as Array):
			if is_instance_valid(keg):
				keg.queue_free()
		body.carried_pallet = null
		if body.has_method("_restore_carry_z"):
			body._restore_carry_z()
		pal.queue_free()
	_drive_to("outside", OUTSIDE, ARRIVE["outside_front"][0], "outside_front")

func _pack(pal: Node) -> Dictionary:
	var pd: Dictionary = pal.get_save_data()
	pd.erase("stacked_on")
	var kegs: Array = []
	for keg in (pal.get("cargo_nodes") as Array):
		if is_instance_valid(keg) and keg.has_method("get_save_data"):
			kegs.append(keg.get_save_data())
	var p := {"pallet": pd, "kegs": kegs}
	p["label"] = payload_label(p)
	return p

func _rebuild_in_brewery(scene: Node, fl: Node, p: Dictionary) -> void:
	var pd: Dictionary = (p.get("pallet", {}) as Dictionary).duplicate(true)
	pd.erase("stacked_on")
	var pal := Pallet.new()
	var nm := String(pd.get("name", ""))
	if nm == "" or nm in ["HalfBBLPallet", "SixtelPallet", "EmptyCansPallet", "EmptyBottlesPallet"] or scene.find_child(nm, true, false) != null:
		nm = "CavePallet_%d" % (Time.get_ticks_msec() % 1000000)
	pal.name = nm
	pd["name"] = nm
	pal.custom_pallet_width = float(pd.get("custom_width", 0.0))
	pal.custom_pallet_depth = float(pd.get("custom_depth", 0.0))
	scene.add_child(pal)
	pal.load_save_data(pd)
	var ksm = get_tree().get_first_node_in_group("keg_storage_manager")
	var made: Array = []
	for kd in p.get("kegs", []):
		if ksm == null:
			break
		var kid := int(kd.get("keg_id", -1))
		if kid < 0:
			continue
		# the brewery may have handed this id to a fresh home keg while it was away
		if _keg_id_taken(kid):
			kid = int(ksm.get("_next_keg_id"))
			kd = (kd as Dictionary).duplicate(true)
			kd["keg_id"] = kid
		ksm.reserve_keg_id(kid)
		var keg = ksm.create_keg_for_restore(int(kd.get("keg_size", 0)), kid)
		made.append([keg, kd])
	if not made.is_empty():
		await get_tree().process_frame
	for m in made:
		var keg = m[0]
		var kd: Dictionary = (m[1] as Dictionary).duplicate(true)
		kd["pallet_name"] = nm
		keg.load_save_data(kd)
		keg.home_pallet = pal
		keg.pallet_offset = Vector2(float(kd.get("pallet_off_x", 0.0)), float(kd.get("pallet_off_y", 0.0)))
		keg.set_meta("on_pallet", true)
		pal.cargo_nodes.append(keg)
	if is_instance_valid(fl):
		fl._attach(pal)

# Outside ────────────────────────────────────────────────────────────────────
func _setup_outside(scene: Node) -> void:
	_connect_door(scene.find_child("DoorToInside", true, false), _on_outside_brewery_door)
	var cave_bldg: Node = scene.find_child("Cave", true, false)
	if cave_bldg:
		_connect_door(cave_bldg.find_child("Entrance", false, false), _on_outside_cave_door)
	_build_bridge_site(scene)
	if forklift_at == "outside" or _arriving.begins_with("outside"):
		var spot: Vector2 = forklift_pos
		var rot: float = forklift_rot
		if _arriving != "":
			spot = ARRIVE[_arriving][0]
			rot = ARRIVE[_arriving][1]
		forklift_at = "outside"
		_spawn_travel_forklift(scene, spot, rot, _arriving != "")

func _on_outside_brewery_door(body: Node) -> void:
	if _cooldown > 0.0 or not _is_driven_forklift(body):
		return
	_drive_to("brewery", BREWERY, Vector2(1000, 1150), "brewery")

func _on_outside_cave_door(body: Node) -> void:
	if _cooldown > 0.0 or not _is_driven_forklift(body):
		return
	_drive_to("cave", CAVE, ARRIVE["cave"][0], "cave")

# Cave ───────────────────────────────────────────────────────────────────────
func _setup_cave(scene: Node) -> void:
	_connect_door(scene.find_child("ExitDoor", true, false), _on_cave_exit)
	_build_freight_lift_node(scene)
	if forklift_at == "cave" or _arriving == "cave":
		var spot: Vector2 = forklift_pos
		var rot: float = forklift_rot
		if _arriving == "cave":
			spot = ARRIVE["cave"][0]
			rot = ARRIVE["cave"][1]
		forklift_at = "cave"
		_spawn_travel_forklift(scene, spot, rot, _arriving == "cave")

func _on_cave_exit(body: Node) -> void:
	if _cooldown > 0.0 or not _is_driven_forklift(body):
		return
	_drive_to("outside", OUTSIDE, ARRIVE["outside_cave"][0], "outside_cave")

# Shared ─────────────────────────────────────────────────────────────────────
func _world_of(scene: Node) -> Node:
	var w: Node = scene.get_node_or_null("World")
	return w if w else scene

func _spawn_travel_forklift(scene: Node, pos: Vector2, rot: float, mount_now: bool) -> void:
	var fl := CharacterBody2D.new()
	fl.name = "TravelForklift"
	fl.set_script(load("res://scripts/cave/travel_forklift.gd"))
	fl.add_to_group("entry_floor_only")
	_world_of(scene).add_child(fl)
	fl.global_position = pos
	fl.rotation = rot
	fl.collision_mask = fl.collision_mask | GATE_LAYER
	_forklift = fl
	_cooldown = 1.5
	_arrival_fl = fl if mount_now else null
	if not carried.is_empty():
		_attach_visual(fl)
	if mount_now:
		var pm = _pm()
		if pm and pm.get("player"):
			pm.player.global_position = pos
			pm._enter_forklift(fl)

## A stand-in Pallet node for the pallet on the forks (outside / in the cave).
func _attach_visual(fl: Node) -> void:
	if carried.is_empty():
		return
	var pd: Dictionary = (carried.get("pallet", {}) as Dictionary).duplicate(true)
	pd.erase("stacked_on")
	var pal := Pallet.new()
	pal.name = "FreightPallet"
	pal.custom_pallet_width = float(pd.get("custom_width", 0.0))
	pal.custom_pallet_depth = float(pd.get("custom_depth", 0.0))
	pal.add_to_group("entry_floor_only")
	fl.get_parent().add_child(pal)
	pal.load_save_data(pd)
	pal.remove_from_group("pallets")   # not a brewery pallet — keep it out of brewery scans
	pal.set_label_text(String(carried.get("label", payload_label(carried))))
	_vis_pallet = pal
	fl._attach(pal)

func _drive_to(where: String, scene_path: String, spawn: Vector2, arrive_key: String) -> void:
	var pm = _pm()
	if pm == null:
		return
	_arriving = arrive_key
	if where != "brewery":
		forklift_at = where
	# the player is inside the forklift — PlayerMover resets to WALKING on the new
	# scene; we mount them again on arrival
	pm.go_to(scene_path, spawn, true)

# ─── The bridge (outside) ────────────────────────────────────────────────────
var _bridge_gate: StaticBody2D = null
var _bridge_art: Node2D = null

func _build_bridge_site(scene: Node) -> void:
	var world := _world_of(scene)
	var bridge: ColorRect = world.get_node_or_null("Bridge")
	if bridge == null:
		return
	# a gate across the middle that only forklifts bump into (old wooden bridge)
	_bridge_gate = StaticBody2D.new()
	_bridge_gate.name = "BridgeForkliftGate"
	_bridge_gate.collision_layer = GATE_LAYER
	_bridge_gate.collision_mask = 0
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(12, bridge.size.y)
	col.shape = sh
	_bridge_gate.add_child(col)
	_bridge_gate.position = bridge.position + Vector2(bridge.size.x * 0.4, bridge.size.y / 2.0)
	world.add_child(_bridge_gate)
	var warn := Area2D.new()
	warn.name = "BridgeWarn"
	var wcol := CollisionShape2D.new()
	var wsh := RectangleShape2D.new()
	wsh.size = Vector2(60, bridge.size.y)
	wcol.shape = wsh
	warn.add_child(wcol)
	warn.position = _bridge_gate.position
	warn.body_entered.connect(func(b):
		if not bridge_upgraded and b == _forklift:
			var gm = get_node_or_null("/root/GameManager")
			if gm:
				gm.show_toast("The old wooden bridge won't hold a forklift — upgrade it with Manganese Steel (walk up to the bridge, E).", 3.5))
	world.add_child(warn)
	# where the walking player upgrades it
	var site := Area2D.new()
	site.name = "BridgeSite"
	site.set_script(load("res://scripts/cave/bridge_site.gd"))
	var scol := CollisionShape2D.new()
	var ssh := RectangleShape2D.new()
	ssh.size = bridge.size + Vector2(40, 40)
	scol.shape = ssh
	site.add_child(scol)
	site.position = bridge.position + bridge.size / 2.0
	world.add_child(site)
	_bridge_art = Node2D.new()
	_bridge_art.name = "SteelBridgeArt"
	_bridge_art.set_script(load("res://scripts/cave/steel_bridge_art.gd"))
	_bridge_art.set("rect", Rect2(bridge.position, bridge.size))
	world.add_child(_bridge_art)
	_refresh_bridge()

func _refresh_bridge() -> void:
	if _bridge_gate and is_instance_valid(_bridge_gate):
		var c: CollisionShape2D = _bridge_gate.get_child(0)
		c.set_deferred("disabled", bridge_upgraded)
	if _bridge_art and is_instance_valid(_bridge_art):
		_bridge_art.visible = bridge_upgraded

# ─── The Freight Lift (cave mouth) ───────────────────────────────────────────
func _build_freight_lift_node(scene: Node) -> void:
	var cs = _cs()
	var ctrl = scene
	if cs == null or not ctrl.has_method("uv_to_world_center"):
		return
	var a: Vector3i = cs.freight_lift_cells()[0]
	var b: Vector3i = cs.freight_lift_cells()[cs.freight_lift_cells().size() - 1]
	var pa: Vector2 = ctrl.uv_to_world_center(ctrl._uv_of(a))
	var pb: Vector2 = ctrl.uv_to_world_center(ctrl._uv_of(b))
	var area := Area2D.new()
	area.name = "FreightLift"
	area.set_script(load("res://scripts/cave/freight_lift_node.gd"))
	area.add_to_group("entry_floor_only")
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = (pa - pb).abs() + Vector2(64, 64)
	col.shape = sh
	area.add_child(col)
	area.position = (pa + pb) / 2.0
	_world_of(scene).add_child(area)

# ─── The cave elevator in the cooler (user 12-02) ────────────────────────────
# Band 3 is under the whole farm, so a shaft from the cold box drops straight
# into it: the late shortcut. Needs you to have dug into Band 3 from the cave,
# plus Manganese Steel. Same galleries, same 1 square = PER_BAY pallets.
const ELEVATOR_COST := {"manganese_steel": 10, "steel_frame": 4, "beam": 12}
const ELEVATOR_MINUTES := 480.0
var elevator_built: bool = false
var forklift_at_elevator: bool = false   # the brewery forklift is on it

## (user 12-08) The cooler shows nothing of the elevator — no site, no prompt — until
## the player has found Band 3 for themselves (or built it). The secret stays a secret.
func elevator_revealed() -> bool:
	if elevator_built:
		return true
	var cs = _cs()
	return cs != null and cs.current_unlocked_level() >= 3 and cs.deepest_row() >= cs.band_first_row(3)

func elevator_block_reason() -> String:
	if elevator_built:
		return "Already built."
	var cs = _cs()
	if cs == null or cs.current_unlocked_level() < 3 or cs.deepest_row() < cs.band_first_row(3):
		return "Dig down into the Flooded Galleries (Band 3) from the cave first — that's where the shaft comes out."
	return cost_missing(ELEVATOR_COST)

func build_elevator() -> String:
	var why := elevator_block_reason()
	if why != "":
		return why
	_pay(ELEVATOR_COST, ELEVATOR_MINUTES)
	elevator_built = true
	changed.emit()
	return ""

## The brewery forklift's pallet goes down the elevator to `row`'s gallery.
func elevator_send(row: int) -> String:
	if not elevator_built:
		return "Build the elevator first."
	var fl = _forklift
	if fl == null or not is_instance_valid(fl) or not forklift_at_elevator:
		return "Drive the forklift onto the elevator."
	var pal = fl.get("carried_pallet")
	if pal == null or not is_instance_valid(pal):
		return "There's no pallet on the forks."
	if not gallery_rows().has(row):
		return "That floor isn't open for storage."
	if free_slots(row) <= 0:
		return "No room on %s — clear more squares there (1 square = %d pallets)." % [_cs().floor_name(row), PER_BAY]
	var p := _pack(pal)
	for keg in (pal.get("cargo_nodes") as Array):
		if is_instance_valid(keg):
			keg.queue_free()
	fl.carried_pallet = null
	if fl.has_method("_restore_carry_z"):
		fl._restore_carry_z()
	pal.queue_free()
	var r: Array = stored.get(row, [])
	r.append(p)
	stored[row] = r
	_spend(SEND_MINUTES)
	changed.emit()
	return ""

## Pallet `i` of `row`'s gallery comes up the elevator onto the empty forks.
func elevator_bring(row: int, i: int) -> String:
	if not elevator_built:
		return "Build the elevator first."
	var fl = _forklift
	if fl == null or not is_instance_valid(fl) or not forklift_at_elevator:
		return "Drive the forklift onto the elevator."
	if fl.get("carried_pallet") != null:
		return "The forks are full — set that pallet down first."
	var r: Array = stored.get(row, [])
	if i < 0 or i >= r.size():
		return "Nothing there."
	var p: Dictionary = r[i]
	r.remove_at(i)
	if r.is_empty():
		stored.erase(row)
	else:
		stored[row] = r
	_spend(SEND_MINUTES)
	_rebuild_in_brewery(get_tree().current_scene, fl, p)
	changed.emit()
	return ""

func _build_elevator_node(scene: Node) -> void:
	if scene.find_child("CaveElevator", true, false) != null:
		return
	var sg = get_node_or_null("/root/SiteGrid")
	var at := Vector2.ZERO
	if sg and (sg.cold_rect as Array).size() == 4:
		at = Vector2(float(sg.cold_rect[0]) + float(sg.cold_rect[2]) - 95.0, float(sg.cold_rect[1]) + 95.0)   # NE corner
	else:
		var cold = scene.get_node_or_null("World/ColdStorage")
		if cold == null:
			return
		at = cold.global_position + Vector2(200, 95)
	var a := Area2D.new()
	a.name = "CaveElevator"
	a.set_script(load("res://scripts/cave/cooler_elevator_node.gd"))
	(_world_of(scene)).add_child(a)
	a.global_position = at

func open_elevator_menu() -> void:
	var scene = get_tree().current_scene
	if scene == null or scene.find_child("FreightMenu", false, false) != null:
		return
	var m := FreightMenu.new()
	m.name = "FreightMenu"
	m.mode = "elevator"
	scene.add_child(m)

func open_freight_menu() -> void:
	var scene = get_tree().current_scene
	if scene == null or scene.find_child("FreightMenu", false, false) != null:
		return
	var m := FreightMenu.new()
	m.name = "FreightMenu"
	scene.add_child(m)

func open_bridge_menu() -> void:
	var scene = get_tree().current_scene
	if scene == null or scene.find_child("FreightMenu", false, false) != null:
		return
	var m := FreightMenu.new()
	m.name = "FreightMenu"
	m.mode = "bridge"
	scene.add_child(m)

# ─── Save / load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var st := {}
	for r in stored:
		st[str(r)] = (stored[r] as Array).duplicate(true)
	return {
		"bridge": bridge_upgraded, "freight": freight_lift_built, "elevator": elevator_built,
		"forklift_at": forklift_at, "fx": forklift_pos.x, "fy": forklift_pos.y, "fr": forklift_rot,
		"carried": carried.duplicate(true), "stored": st,
	}

func load_save_data(d: Dictionary) -> void:
	bridge_upgraded = bool(d.get("bridge", false))
	freight_lift_built = bool(d.get("freight", false))
	elevator_built = bool(d.get("elevator", false))
	forklift_at = String(d.get("forklift_at", "brewery"))
	forklift_pos = Vector2(float(d.get("fx", 0.0)), float(d.get("fy", 0.0)))
	forklift_rot = float(d.get("fr", 0.0))
	carried = (d.get("carried", {}) as Dictionary).duplicate(true)
	stored.clear()
	var st: Dictionary = d.get("stored", {})
	for k in st:
		stored[int(k)] = (st[k] as Array).duplicate(true)
	_arriving = ""
	changed.emit()

func reset() -> void:
	load_save_data({})

func _keg_id_taken(kid: int) -> bool:
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if int(k.get("keg_id")) == kid and not k.is_queued_for_deletion():
			return true
	return false

## The player climbed out on purpose (PlayerMover._exit_forklift): stop the
## arrival re-mount below, or it pulls them straight back into the seat when
## anything new joins the scene in the first moments after arriving.
func player_climbed_out() -> void:
	_arrival_fl = null

## PlayerMover calls this when it has (re)found the player in a new scene. Its
## setup can run AFTER we've put the player in the forklift that just drove in
## (and more than once) — it resets them to walking with a fresh camera. So for
## the first moments after arriving, put them straight back in the driver's seat.
func on_player_ready() -> void:
	var fl := _arrival_fl
	if fl == null or not is_instance_valid(fl) or _cooldown <= 0.0:
		return
	var pm = _pm()
	if pm == null or pm.get("player") == null:
		return
	if pm.get("active_forklift") == fl and fl.get_viewport().get_camera_2d() != null \
			and fl.get_viewport().get_camera_2d().get_parent() == fl:
		return
	for c in fl.get_children():
		if c is Camera2D:
			c.queue_free()
	fl.set("is_driving", false)
	fl.set("_player_ref", null)
	pm.player.global_position = fl.global_position
	pm._enter_forklift(fl)
