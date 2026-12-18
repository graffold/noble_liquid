# mess_manager.gd — Autoload singleton ("MessManager").
#
# Spawns floor messes from brewing activities and runs the cleaning loop:
#   • Walk up to a mess and HOLD [Q] → it cleans over time (longer the more
#     solid / older it is). The tool (hose vs broom) is picked automatically.
#   • Messes dry out and cake each day (slower to clean).
#   • An organic mess left near an ACTIVE-FERMENTING fermentor has a daily chance
#     to infect that batch (off-flavor + quality hit). [Expanded later.]
extends Node

## How close (px) the player must be to a mess to clean it.
const CLEAN_RANGE: float  = 42.0
## How close a mess must be to a fermenting FV to risk infecting it.
const INFECT_RANGE: float = 130.0
## Hosing speed vs distance to the nearest drain: fast right on a drain, with a
## growing PENALTY the farther the mess is (water has to shove it a long way).
const DRAIN_NEAR_SPEED: float = 1.5     # multiplier on/at a drain
const DRAIN_FAR_SPEED: float  = 0.4     # multiplier once you're DRAIN_FAR_DIST away
const DRAIN_FAR_DIST: float   = 420.0   # px at which the penalty maxes out
## CellarCIP Messes skill tree: per-tier "clean up to X ft from a drain at
## full speed" distance, converted to the same px scale as DRAIN_FAR_DIST.
const MESSES_TIER_FT: Dictionary = {1: 5.0, 2: 10.0, 3: 20.0}
const PX_PER_FT: float = 12.0
## How fast (px/s) the water shoves the mess toward the nearest drain while hosing.
const PUSH_SPEED: float = 26.0

var _hosing: Node = null   # the mess currently being hosed (to clear its water FX)

## Persistent mess records so messes STAY across save/load + scene changes and are
## COUNTED (aged) on sleep. record_id -> record dict. Live mess nodes are a view
## of these; the records are the source of truth that survives.
var _saved_messes: Dictionary = {}
var _next_record_id: int = 1
var _last_scene_path: String = ""
var _growth_accum: float = 0.0   # throttles the live growth/record-refresh tick

var _prompt_layer: CanvasLayer = null
var _prompt_label: Label = null
var _mess_script = preload("res://scripts/cleaning/mess.gd")

func _ready() -> void:
	_build_prompt()
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed") and not tm.day_changed.is_connected(_on_day_changed):
		tm.day_changed.connect(_on_day_changed)

# ─── Spawning (called by mess sources) ───────────────────────────────────────

## Make a mess at a world position. kind: Mess.Kind.LIQUID / SOLID.
func spawn(world_pos: Vector2, kind: int, solidity: float, size: float,
		label: String, infectious: bool = true) -> Node:
	var m = _mess_script.new()
	m.add_to_group("messes")
	var parent := _mess_parent()
	parent.add_child(m)
	# Sit just above the floor (World's first child) but under equipment & player.
	if parent.get_child_count() > 1:
		parent.move_child(m, 1)
	m.global_position = world_pos + Vector2(randf_range(-8, 8), randf_range(-8, 8))
	m.setup(kind, solidity, size, label, infectious)
	# Tag + track it so it persists, ages, and grows from now on.
	m.building = _building_for_scene()
	m.spawn_total_hour = _now_hour()
	m.update_growth(_now_hour())
	m.record_id = _next_record_id
	_next_record_id += 1
	_saved_messes[m.record_id] = _record_from(m)
	return m

## Current game hour (total, absolute) — the clock growth is measured against.
func _now_hour() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0
	return tm.total_day_count() * 24 + tm.hour

## Snapshot a live mess into a persistable record. Stores the BASE size/solidity +
## spawn hour so growth is recomputed on restore; `building` is the mess's own tag
## (not the current scene) so it stays correct while a scene is tearing down.
func _record_from(m) -> Dictionary:
	return {
		"id": m.record_id,
		"building": String(m.building) if String(m.building) != "" else _building_for_scene(),
		"x": (m as Node2D).global_position.x,
		"y": (m as Node2D).global_position.y,
		"kind": m.kind,
		"base_size": m.base_size,
		"base_solidity": m.base_solidity,
		"spawn_total_hour": m.spawn_total_hour,
		"label": m.label,
		"infectious": m.infectious,
		"clean_progress": m.clean_progress,
	}

## Re-create a mess node from a saved record (no new record — reuses its id).
func _spawn_from_record(rec: Dictionary) -> void:
	var m = _mess_script.new()
	m.add_to_group("messes")
	var parent := _mess_parent()
	parent.add_child(m)
	if parent.get_child_count() > 1:
		parent.move_child(m, 1)
	m.global_position = Vector2(float(rec.get("x", 0.0)), float(rec.get("y", 0.0)))
	# Restore from BASE values; growth is recomputed from elapsed time below.
	m.setup(int(rec.get("kind", 0)), float(rec.get("base_solidity", rec.get("solidity", 0.3))),
		float(rec.get("base_size", rec.get("size", 1.0))),
		String(rec.get("label", "Spill")), bool(rec.get("infectious", true)))
	m.building = String(rec.get("building", _building_for_scene()))
	m.spawn_total_hour = int(rec.get("spawn_total_hour", _now_hour()))
	m.clean_progress = float(rec.get("clean_progress", 0.0))
	m.record_id = int(rec.get("id", -1))
	m.update_growth(_now_hour())   # reappears grown by however long it sat

## When the scene changes, re-spawn any saved messes that belong to the new scene's
## building and aren't already present. This is what makes messes "stay".
func _maybe_restore_messes() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	var path: String = scene.scene_file_path
	if path == _last_scene_path:
		return
	_last_scene_path = path
	if _saved_messes.is_empty():
		return
	var b: String = _building_for_scene()
	if b == "":
		return
	var live_ids: Dictionary = {}
	for m in get_tree().get_nodes_in_group("messes"):
		if is_instance_valid(m):
			live_ids[int(m.record_id)] = true
	for id in _saved_messes.keys():
		var rec: Dictionary = _saved_messes[id]
		if String(rec.get("building", "")) != b:
			continue
		if live_ids.has(int(id)):
			continue
		_spawn_from_record(rec)

func _mess_parent() -> Node:
	var scene = get_tree().current_scene
	if scene == null:
		return self
	var world = scene.get_node_or_null("World")
	return world if world != null else scene

# ─── Cleaning loop ───────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_maybe_restore_messes()
	# Grow live messes from elapsed game-time and keep their records fresh (so a
	# walk-away between buildings — no save — still preserves the latest state).
	_growth_accum += delta
	if _growth_accum >= 0.5:
		_growth_accum = 0.0
		var now_h: int = _now_hour()
		for m in get_tree().get_nodes_in_group("messes"):
			if is_instance_valid(m) and int(m.record_id) >= 0:
				m.update_growth(now_h)
				_saved_messes[int(m.record_id)] = _record_from(m)
	var messes := get_tree().get_nodes_in_group("messes")
	if messes.is_empty():
		_stop_hosing()
		_hide_prompt()
		return
	var player := _find_player()
	if player == null:
		_stop_hosing()
		_hide_prompt()
		return
	# Q is the vehicle dismount key while driving — don't clean then.
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.has_method("is_in_forklift") and mover.is_in_forklift():
		_stop_hosing()
		_hide_prompt()
		return

	# Nearest mess in reach.
	var best: Node = null
	var best_d: float = CLEAN_RANGE
	for m in messes:
		if not is_instance_valid(m):
			continue
		var d: float = player.global_position.distance_to((m as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = m
	if best == null:
		_stop_hosing()
		_hide_prompt()
		return

	var speed: float = _clean_speed_at((best as Node2D).global_position)
	_show_prompt(best, speed)
	if Input.is_action_pressed("alt_action"):
		_hose(best, delta, speed)
	else:
		_stop_hosing()

## Hose a mess: shove it toward the nearest drain (water push) while cleaning it.
func _hose(mess: Node, delta: float, speed: float) -> void:
	var mpos: Vector2 = (mess as Node2D).global_position
	var drain_pos: Vector2 = _nearest_drain(mpos)
	if _hosing != null and _hosing != mess and is_instance_valid(_hosing):
		_hosing.being_hosed = false
		_hosing.queue_redraw()
	_hosing = mess
	mess.being_hosed = true
	var to_drain: float = mpos.distance_to(drain_pos)
	mess.hose_dir = (drain_pos - mpos) / to_drain if to_drain > 1.0 else Vector2.ZERO
	if to_drain > 4.0:
		(mess as Node2D).global_position = mpos.move_toward(drain_pos, PUSH_SPEED * delta)
	if mess.apply_clean(delta * speed * _messes_speed_mult()):
		_saved_messes.erase(int(mess.record_id))   # cleaned for good — drop the record
		mess.record_id = -1                        # so the growth tick won't re-record it
		mess.queue_free()
		_hosing = null
		_hide_prompt()

## Stop hosing: clear the water FX on whatever we were hosing.
func _stop_hosing() -> void:
	if _hosing != null and is_instance_valid(_hosing):
		_hosing.being_hosed = false
		_hosing.queue_redraw()
	_hosing = null

func _building_for_scene() -> String:
	var scene = get_tree().current_scene
	return ExpansionDefs.building_for_scene(scene.scene_file_path) if scene else ""

## World pos of the nearest drain to `world_pos` (or itself if the scene has none).
func _nearest_drain(world_pos: Vector2) -> Vector2:
	var sg = get_node_or_null("/root/SiteGrid")
	var b: String = _building_for_scene()
	if sg == null or b == "" or not sg.has_method("nearest_idrain_pos"):
		return world_pos
	return sg.nearest_idrain_pos(b, world_pos)

## Hosing-speed multiplier: fast on a drain (DRAIN_NEAR_SPEED), penalized down to
## DRAIN_FAR_SPEED by DRAIN_FAR_DIST away. Only the current shell building's drains count.
func _clean_speed_at(world_pos: Vector2) -> float:
	var sg = get_node_or_null("/root/SiteGrid")
	var b: String = _building_for_scene()
	if sg == null or b == "" or not sg.has_method("nearest_idrain_dist"):
		return 1.0
	var dist: float = sg.nearest_idrain_dist(b, world_pos)
	# CellarCIP Messes skill tree: each tier extends the "close enough, full
	# speed" radius out from the drain (5/10/20 ft); the top tier drops the
	# drain requirement entirely ("clean spills anywhere").
	var _messes_tier: int = _highest_unlocked_tier("CellarCIP", "MESSES")
	if _messes_tier >= 4:
		return DRAIN_NEAR_SPEED
	var _free_ft: float = MESSES_TIER_FT.get(_messes_tier, 0.0)
	dist = maxf(0.0, dist - _free_ft * PX_PER_FT)
	return lerpf(DRAIN_NEAR_SPEED, DRAIN_FAR_SPEED, clampf(dist / DRAIN_FAR_DIST, 0.0, 1.0))

## CellarCIP Messes skill tree: the flat 5-20%-faster-to-mop part.
func _messes_speed_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect("CellarCIP", "MESSES", "percent", SkillTreeProgress.unlocked)
	return 1.0 + pct / 100.0

## Highest unlocked tier (1-4, 0 = none) in one tree+branch. Needed for
## CellarCIP Messes, whose per-tier text is a literal distance (5/10/20 ft,
## then "anywhere") rather than a percent -- max_effect() only reads percent
## nodes, so this walks the tree's own node list instead.
func _highest_unlocked_tier(tree_key: String, branch_name: String) -> int:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == branch_name.to_upper() \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return best

# ─── Daily aging + infection ─────────────────────────────────────────────────

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	# Age live messes AND keep their persistent records in sync (older = harder to
	# clean + more likely to infect a nearby fermentor).
	var now_h: int = _now_hour()
	for mess in get_tree().get_nodes_in_group("messes"):
		if is_instance_valid(mess):
			mess.update_growth(now_h)
			if int(mess.record_id) >= 0:
				_saved_messes[int(mess.record_id)] = _record_from(mess)
	_daily_fermentor_messes()
	_infection_pass()

## Active-fermenting fermentors blow off krausen/foam each day — a small, very
## infectious puddle appears around the FV that needs cleaning (or it'll foul the
## batch). How MUCH depends on how vigorous fermentation currently is (fresh
## high-krausen pitch = big mess; tailing off into D-Rest = little to none).
## Dry-hopped FVs make a bit more on top of that.
func _daily_fermentor_messes() -> void:
	for fv in get_tree().get_nodes_in_group("fermentor_tanks"):
		if not is_instance_valid(fv):
			continue
		var st = fv.get("state")
		if st == null or int(st) not in [1, 2]:   # 1 FERMENTING, 2 D_REST (residual)
			continue
		var activity: float = 0.6
		if fv.has_method("fermentation_activity"):
			activity = fv.fermentation_activity()
		if activity <= 0.05:
			continue   # fermentation has calmed down — nothing to blow off today
		var sz: float = lerpf(0.2, 1.2, activity) * randf_range(0.85, 1.15)
		if fv.get("dry_hop_oz") != null and float(fv.dry_hop_oz) > 0.0:
			sz += 0.4   # dry hops mean more blow-off around the FV
		var pos: Vector2 = (fv as Node2D).global_position + Vector2(randf_range(-30, 30), randf_range(28, 54))
		spawn(pos, Mess.Kind.LIQUID, 0.2, sz, "blow-off krausen", true)
		# High-krausen fermentors can blow off a second time in the same day.
		if activity > 0.75 and randf() < (activity - 0.75) * 2.0:
			var pos2: Vector2 = (fv as Node2D).global_position + Vector2(randf_range(-30, 30), randf_range(28, 54))
			spawn(pos2, Mess.Kind.LIQUID, 0.15, sz * 0.7, "krausen overflow", true)

func _infection_pass() -> void:
	var fvs := get_tree().get_nodes_in_group("fermentor_tanks")
	if fvs.is_empty():
		return
	for mess in get_tree().get_nodes_in_group("messes"):
		if not is_instance_valid(mess) or not mess.infectious:
			continue
		for fv in fvs:
			if not is_instance_valid(fv) or not _fv_active(fv):
				continue
			if (fv as Node2D).global_position.distance_to((mess as Node2D).global_position) > INFECT_RANGE:
				continue
			var chance: float = clampf(0.05 + mess.age_days * 0.08 + mess.solidity * 0.05, 0.0, 0.6)
			if randf() < chance:
				_contaminate(fv, mess)
			break   # a mess infects at most one nearby FV per day

func _fv_active(fv: Node) -> bool:
	# Active fermentation (blowing off foam): FERMENTING(1) or D_REST(2).
	var st = fv.get("state")
	return st != null and int(st) in [1, 2]

func _contaminate(fv: Node, mess: Node) -> void:
	var bd = fv.get("batch_data")
	if bd is Dictionary:
		bd["contamination"] = float(bd.get("contamination", 0.0)) + 0.1 + mess.solidity * 0.1
		var offs = bd.get("off_flavors", [])
		if not (offs is Array):
			offs = []
		offs.append("Contamination — dirty floor near the fermentor")
		bd["off_flavors"] = offs
	if fv.has_method("note_contamination"):
		fv.note_contamination(mess.label)
	print("[MessManager] %s infected %s — off-flavor logged." % [mess.label, fv.name])

# ─── Prompt UI ───────────────────────────────────────────────────────────────

func _build_prompt() -> void:
	_prompt_layer = CanvasLayer.new()
	_prompt_layer.layer = 60
	add_child(_prompt_layer)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 1.0;  panel.anchor_bottom = 1.0
	panel.offset_left = -290; panel.offset_right = 290
	panel.offset_top = -70;   panel.offset_bottom = -38
	_prompt_layer.add_child(panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 14)
	_prompt_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.7))
	panel.add_child(_prompt_label)
	_prompt_layer.visible = false

func _show_prompt(mess: Node, speed: float = 1.0) -> void:
	if _prompt_label == null:
		return
	# Tell the player WHY it's slow/fast: distance to the nearest drain.
	var note := ""
	if speed <= 0.85:
		note = "   ⟶ far from a drain, slower"
	elif speed >= 1.15:
		note = "   ⟶ right by a drain, fast"
	var pct: float = clampf(mess.clean_progress / mess.clean_time(), 0.0, 1.0)
	if pct > 0.0:
		_prompt_label.text = "Hold [Q / X] — hosing the %s…  %d%%%s" % [mess.label, int(pct * 100.0), note]
	else:
		_prompt_label.text = "Hold [Q / X] to hose the %s%s" % [mess.label, note]
	_prompt_layer.visible = true

func _hide_prompt() -> void:
	if _prompt_layer:
		_prompt_layer.visible = false

# ─── Helpers ─────────────────────────────────────────────────────────────────

func _find_player() -> Node2D:
	var p = get_tree().get_first_node_in_group("player")
	return p as Node2D if p is Node2D else null

# ─── Save / Load ─────────────────────────────────────────────────────────────
# Messes persist as records so they STAY across the sleep/save button and scene
# changes, and keep their aging. Live nodes are refreshed into their records here
# so positions/age/clean-progress are current at save time.
func get_save_data() -> Dictionary:
	for m in get_tree().get_nodes_in_group("messes"):
		if is_instance_valid(m) and int(m.record_id) >= 0:
			_saved_messes[int(m.record_id)] = _record_from(m)
	return {
		"messes": _saved_messes.values(),
		"next_id": _next_record_id,
	}

func load_save_data(data: Dictionary) -> void:
	_saved_messes.clear()
	var max_id: int = 0
	for rec in data.get("messes", []):
		if not (rec is Dictionary):
			continue
		var id: int = int(rec.get("id", 0))
		if id <= 0:
			continue
		_saved_messes[id] = rec
		max_id = max(max_id, id)
	_next_record_id = max(int(data.get("next_id", max_id + 1)), max_id + 1)
	# Force a restore into whatever scene is (or becomes) current.
	_last_scene_path = ""
