extends CharacterBody2D

var speed = 150.0

## Speed multiplier — other scripts set this to slow the player down.
## 1.0 = normal, 0.65 = dragging a hose, 0.75 = pushing pallet jack, etc.
var speed_modifier: float = 1.0

## True when the player is dragging a hose between vessels.
var is_dragging_hose: bool = false

## True when the player is carrying a taproom keg.
var is_carrying_keg: bool = false
## Reference to the keg currently being carried.
var carried_keg: Node = null

## A single case the player has grabbed off a pallet to sell to-go. Empty = none.
## { beer_name, style, label_color, quality, days_since_packaged, package_type, price_per_can }
var carried_case: Dictionary = {}
var _cases_view: CarriedCases = null   # draws the cases in his arms
const CASE_GRAB_DISTANCE: float = 80.0
const CASE_SELL_DISTANCE: float = 80.0

func _ready():
	add_to_group("player")   # required by tap handles, tap slots, and keg proximity checks
	_ensure_brewer_sprite()
	_cases_view = CarriedCases.new()
	add_child(_cases_view)
	print("PLAYER READY!")

## Most scenes define the Player inline with a placeholder ColorRect "Visual".
## Swap in the real brewer AnimatedSprite2D + animator at runtime so every scene
## gets the sprite from one place. Self-guards so the shared scenes/player.tscn
## (which already ships an AnimatedSprite2D "Visual") is never doubled up.
func _ensure_brewer_sprite() -> void:
	# Rebuild the sprite live if the player finishes/changes their look (character
	# creator). Connected once per player; freed automatically with the node.
	var pl := get_node_or_null("/root/PlayerLook")
	if pl and pl.has_signal("changed") and not pl.changed.is_connected(_on_look_changed):
		pl.changed.connect(_on_look_changed)

	var vis := get_node_or_null("Visual")
	if vis is AnimatedSprite2D:
		_apply_look_frames(vis)   # shared player.tscn: override baked frames if a look exists
		return
	if get_node_or_null("BrewerSprite") != null:
		return   # already swapped in a previous _ready (scene re-entry safety)
	var frames := load("res://art/player/player_frames.tres")
	if frames == null:
		return   # art missing — leave the placeholder rather than error
	# Hide the placeholder rect so the blue box never shows behind the brewer art.
	# Scenes name it "Visual"; a few (e.g. taproom) name it "Body" — hide either.
	if vis != null:
		vis.visible = false
	else:
		for c in get_children():
			if c is ColorRect:
				c.visible = false
				break
	var spr := AnimatedSprite2D.new()
	spr.name = "BrewerSprite"
	spr.sprite_frames = frames
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.scale = Vector2(3, 3)
	spr.offset = Vector2(0, -2)
	spr.set_script(load("res://scripts/player/player_animator.gd"))
	add_child(spr)
	_apply_look_frames(spr)   # swap in the created brewer if the player made one
	spr.animation = &"idle_s"
	spr.play(&"idle_s")

## Swap `spr`'s frames for the player's created look, if they built one. The
## created cell is 24 wide → scale 2 keeps the same on-screen width as the 16-wide
## hand-authored art at scale 3, and SPRITE_OFFSET puts the feet back on the origin.
## Leaves the existing art untouched when there's no custom look or the build fails.
func _apply_look_frames(spr: AnimatedSprite2D) -> void:
	if spr == null:
		return
	var pl := get_node_or_null("/root/PlayerLook")
	if pl == null or not pl.get("customized"):
		return
	var look = pl.get("appearance")
	if look == null:
		return
	var frames: SpriteFrames = BrewerLookFrames.build(look)
	if frames == null or frames.get_animation_names().is_empty():
		return   # keep whatever art was there rather than blanking the player
	spr.sprite_frames = frames
	spr.centered = true
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.offset = CharacterBuilder.SPRITE_OFFSET
	spr.scale = Vector2(2, 2)

func _on_look_changed() -> void:
	var spr := get_node_or_null("BrewerSprite")
	if not (spr is AnimatedSprite2D):
		spr = get_node_or_null("Visual")
	if spr is AnimatedSprite2D:
		_apply_look_frames(spr)

## How close the player must be to a tap slot for a carried keg to snap onto it.
const TAP_SNAP_DISTANCE: float = 80.0

## Pressing [E] while carrying a keg snaps it onto the nearest empty tap.
## This is a DISTANCE scan (like the brewery keg coupler), so it does not depend
## on the tap's InteractZone Area2D firing — which is what made attaching unreliable.
func _unhandled_input(event: InputEvent) -> void:
	# Click the case stack on a pallet you're at → grab / set down a case (user 12-18).
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not is_carrying_keg:
		var pm = get_node_or_null("/root/PlayerMover")
		if (pm == null or int(pm.get("mode")) == 0) and _case_click(get_global_mouse_position()):
			get_viewport().set_input_as_handled()
		return
	if not event.is_action_pressed("interact"):
		return

	# Carrying a keg → snap onto a nearby tap, else just put it down here.
	if is_carrying_keg and carried_keg != null:
		var best_slot: Node = null
		var best_dist: float = TAP_SNAP_DISTANCE
		for slot in get_tree().get_nodes_in_group("tap_slot"):
			if slot.get("connected_keg") != null:
				continue
			var d: float = global_position.distance_to(slot.global_position)
			if d < best_dist:
				best_dist = d
				best_slot = slot
		if best_slot and best_slot.has_method("connect_keg_from_player") and best_slot.connect_keg_from_player(self):
			get_viewport().set_input_as_handled()
			print("[Player] Keg snapped onto tap (dist %.0f)" % best_dist)
			return
		# No tap in range → PUT THE KEG DOWN right here (this is the reliable drop).
		if carried_keg.has_method("putdown"):
			carried_keg.putdown()          # BeerKeg (brewery/taproom)
		elif has_method("drop_keg"):
			drop_keg(false)                # keg_item carried via the player
		get_viewport().set_input_as_handled()
		return

	# Cases work everywhere now (user 12-17: "I can't grab the beer cases at all"):
	# grab one off a case pallet, carry it, set it on another pallet / the Comp
	# Entry square. The VesselInteractionManager usually gets E first and calls
	# do_case_action() itself; this is the fallback when nothing else is near.
	if do_case_action():
		get_viewport().set_input_as_handled()

# ── Carrying cases (brewery cold room, taproom, anywhere) ────────────────────
const CASE_VARS := ["can_cases_full", "bottle_cases_full", "bottle750_cases_full"]
## Reach to a pallet, measured to its EDGE (user 12-18: "I was touching the
## pallet the case was on" but couldn't grab — reach used to be to the centre).
const CASE_REACH: float = 34.0

static func _pallet_busy(p: Node) -> bool:
	return bool(p.get("is_being_moved"))      # on the forks / a jack right now

## Pallet-local point → how far `pt` (world) is from the pallet's deck edge (0 = on it).
static func _pallet_edge_dist(p: Node2D, pt: Vector2) -> float:
	var local: Vector2 = (pt - p.global_position).rotated(-p.rotation)
	var half := Vector2(float(p.call("_pw")), float(p.call("_pd"))) * 0.5 if p.has_method("_pw") else Vector2(32, 45)
	var dx: float = maxf(absf(local.x) - half.x, 0.0)
	var dy: float = maxf(absf(local.y) - half.y, 0.0)
	return Vector2(dx, dy).length()

## Where a pallet's CASES sit, in the world: the back of the deck on a pallet that
## also carries kegs (kegs ride the front), else the middle.
static func _case_stack_point(p: Node2D) -> Vector2:
	var back := 0.0
	var nodes = p.get("cargo_nodes")
	if nodes is Array and not (nodes as Array).is_empty():
		back = -float(p.call("_pd")) * 0.25 if p.has_method("_pd") else -22.0
	return p.global_position + Vector2(0, back).rotated(p.rotation)

## The full-case pallet a grab would take from (nearest within reach), or null.
func _case_grab_target() -> Node:
	var best: Node = null
	var best_d := CASE_REACH
	for p in get_tree().get_nodes_in_group("pallets"):
		if not is_instance_valid(p) or not (p is Node2D):
			continue
		if not CASE_VARS.has(str(p.get("cargo_var"))) or int(p.get("cargo_qty")) <= 0:
			continue
		if _pallet_busy(p):
			continue
		var d: float = _pallet_edge_dist(p as Node2D, global_position)
		if d <= best_d:
			best_d = d
			best = p
	return best

## Can the carried case go on pallet `p`? "" = yes, else why not ("-" = not a
## pallet for cases at all).
func _case_fits(p: Node, c: Dictionary = carried_case) -> String:
	if p is BarrelPallet or not p.has_method("load_cargo"):
		return "-"
	var cv: String = str(c.get("cargo_var", ""))
	var beer: String = str(c.get("beer_name", ""))
	var pcv: String = str(p.get("cargo_var"))
	var qty: int = int(p.get("cargo_qty"))
	if qty <= 0 and (pcv == "" or CASE_VARS.has(pcv)):
		return ""                                   # empty deck (kegs riding it are fine)
	if not CASE_VARS.has(pcv):
		return "-"                                  # a keg / empties pallet
	var pd: Dictionary = p.get_meta("packaged_beer_data") if p.has_meta("packaged_beer_data") else {}
	var on_it: String = str(pd.get("recipe_name", "?"))
	if on_it != beer:
		return "That pallet holds %s — one beer's cases per pallet." % on_it
	if pcv != cv:
		return "That pallet holds %s cases — not %s." % [_case_package_type(pcv), _case_package_type(cv)]
	var ct = PalletCargoDatabase.find(cv)
	if ct != null and qty >= int(ct.max_per_pallet):
		return "That pallet is full."
	return ""

## Where the carried case would go: { pallet, dist } (same beer + package with
## room, or an empty deck), { comp, dist } (the gold Comp Entry square with no
## pallet on it → a little entry pallet is made), { blocked: why, dist } (the
## pallet you're at won't take it), or {}.
func _case_put_target() -> Dictionary:
	if carried_case.is_empty():
		return {}
	var best: Dictionary = {}
	var best_d := CASE_REACH
	var blocked: Dictionary = {}
	for p in get_tree().get_nodes_in_group("pallets"):
		if not is_instance_valid(p) or not (p is Node2D) or _pallet_busy(p):
			continue
		var d: float = _pallet_edge_dist(p as Node2D, global_position)
		if d > CASE_REACH:
			continue
		var why := _case_fits(p)
		if why == "":
			if d <= best_d:
				best_d = d
				best = { "pallet": p, "dist": d }
		elif why != "-" and (blocked.is_empty() or d < float(blocked["dist"])):
			blocked = { "blocked": why, "dist": d }
	if not best.is_empty():
		return best
	for z in get_tree().get_nodes_in_group("competition_entry_zone"):
		if not (z is Node2D):
			continue
		var zn := z as Node2D
		var zr := Rect2(zn.global_position - CompetitionEntryZone.SIZE * 0.5, CompetitionEntryZone.SIZE)
		var dz: float = Vector2(maxf(maxf(zr.position.x - global_position.x, global_position.x - zr.end.x), 0.0),
				maxf(maxf(zr.position.y - global_position.y, global_position.y - zr.end.y), 0.0)).length()
		if dz > CASE_REACH:
			continue
		for p in get_tree().get_nodes_in_group("pallets"):
			if is_instance_valid(p) and p is Node2D and zr.has_point((p as Node2D).global_position):
				# a pallet is already on the square and won't take this case
				return { "blocked": _case_fits(p) if _case_fits(p) not in ["", "-"] else "Something's already on the Comp Entry.", "dist": dz }
		return { "comp": z, "dist": dz }
	return blocked

## How far the case action (grab, or put the carried case down) is — INF if none.
## VesselInteractionManager compares this to the nearest tank / keg so whichever
## the player is really standing at answers E.
func case_action_distance() -> float:
	if not carried_case.is_empty():
		var t := _case_put_target()
		return float(t.get("dist", INF)) if not t.is_empty() else INF
	var g := _case_pallet()
	return _pallet_edge_dist(g as Node2D, global_position) if g != null else INF

## Where the case action happens (the case stack / the drop spot) — on a pallet
## carrying kegs AND cases, the VIM gives E to whichever of the two is nearer.
func case_action_point() -> Vector2:
	if not carried_case.is_empty():
		var t := _case_put_target()
		if t.has("pallet"):
			return _case_stack_point(t["pallet"] as Node2D)
		if t.has("comp"):
			return (t["comp"] as Node2D).global_position
		return global_position
	var g := _case_pallet()
	return _case_stack_point(g as Node2D) if g != null else global_position

## E with cases: sell the carried case to a waiting customer (taproom), else set
## it down on a pallet / the Comp Entry; empty-handed → grab one. True = handled.
func do_case_action() -> bool:
	if not carried_case.is_empty():
		var gm = get_node_or_null("/root/GameManager")
		if gm != null and gm.is_taproom_mode() and _try_sell_case():
			return true
		return _try_put_case()
	var g := _case_grab_target()
	var back := _trail_put_target()
	if (g == null and back.is_empty()) or not _knows_a_taproom() or (g != null and g.has_method("is_conditioning") and g.is_conditioning()):
		return _try_grab_case()
	var m := CasePickupMenu.new()   # move it, or take it to the trail?
	m.player = self
	m.grab = g
	if not back.is_empty():
		m.put = back.case
		m.put_on = back.pallet
	add_child(m)
	m.open_menu()
	return true

# ── Cases for the trail (TrailState.carried) ─────────────────────────────────

func _knows_a_taproom() -> bool:
	var ts = get_node_or_null("/root/TrailState")
	return ts != null and ts.knows_a_taproom()

## The pallet E / a click answers for, empty-handed or carrying trail cases.
func _case_pallet() -> Node:
	var g := _case_grab_target()
	return g if g != null else _trail_put_target().get("pallet")

## The nearest pallet in reach that takes back a trail case: {pallet, case} or {}.
func _trail_put_target() -> Dictionary:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null or not ts.knows_a_taproom() or ts.carried.is_empty():
		return {}
	var best := {}
	var best_d := CASE_REACH
	for p in get_tree().get_nodes_in_group("pallets"):
		if not (p is Node2D) or _pallet_busy(p):
			continue
		var d: float = _pallet_edge_dist(p as Node2D, global_position)
		if d > best_d:
			continue
		for c in ts.carried_list():
			if int(c.cans) < Trails.CANS_PER_CASE or (int(p.get("cargo_qty")) <= 0 and c.bd.is_empty()):
				continue
			if _case_fits(p, _trail_case(c)) == "":
				best_d = d
				best = {"pallet": p, "case": c}
				break
	return best

static func _trail_case(c: Dictionary) -> Dictionary:
	return {"cargo_var": "bottle_cases_full" if c.pkg == "bottle" else "can_cases_full", "beer_name": c.beer, "beer_data": c.bd}

func take_case_to_trail(p: Node) -> void:
	var ts = get_node("/root/TrailState")
	if p.has_method("finish_conditioning"):
		p.finish_conditioning()
	if int(p.get("cargo_qty")) <= 0:
		return
	var bd: Dictionary = (p.get_meta("packaged_beer_data", {}) as Dictionary).duplicate(true)
	var beer := str(bd.get("recipe_name", "Beer"))
	var err: String = ts.pack(beer, 1, float(bd.get("total_score", 70.0)), _case_package_type(str(p.get("cargo_var"))), bd)
	if err == "":
		p.take_case()
		err = "Got a case of %s for the trail. Take it out the forest door." % beer
	GameManager.show_toast(err, 2.5)

func put_back_trail_case(c: Dictionary, p: Node) -> void:
	if get_node("/root/TrailState").unpack_case(c.key):
		_load_case(p, _trail_case(c))
		GameManager.show_toast("Put the case of %s back (%d there now)." % [c.beer, int(p.get("cargo_qty"))], 2.0)

## One case onto a pallet that takes it (_case_fits).
func _load_case(pal: Node, c: Dictionary) -> bool:
	if int(pal.get("cargo_qty")) <= 0:
		var bd: Dictionary = (c.get("beer_data", {}) as Dictionary).duplicate(true)
		bd["cases_count"] = 0
		pal.set_meta("packaged_beer_data", bd)
	if int(pal.load_cargo(str(c.get("cargo_var", "can_cases_full")), 1)) <= 0:
		return false
	var pd: Dictionary = pal.get_meta("packaged_beer_data")
	pd["cases_count"] = int(pal.get("cargo_qty"))
	pal.set_meta("packaged_beer_data", pd)
	if pal.has_method("_refresh_label"):
		pal._refresh_label()
	return true

func _try_put_case() -> bool:
	var t := _case_put_target()
	if t.is_empty():
		return false
	if t.has("blocked"):
		GameManager.show_toast(str(t["blocked"]), 2.5)
		return true
	var pal: Node = t.get("pallet")
	var where := "the pallet"
	if pal == null and t.has("comp"):
		# The Comp Entry square: a fest pallet holds the case so the judges read it —
		# and any keg already standing on the square gets loaded onto it (it was
		# being buried under the new pallet — user 12-18 "the keg was gone").
		var zone: Node2D = t["comp"]
		var np := Pallet.new()
		np.name = "CompEntryPallet_%d" % (Time.get_ticks_msec() % 1000000)
		get_tree().current_scene.add_child(np)
		np.global_position = zone.global_position
		pal = np
		where = "the Comp Entry"
		# It appears where you stand — don't trap the player inside it (user 12-18:
		# "my guy cannot move"). Not solid to you until you step off.
		_ghost_pallet(np)
		var zr := Rect2(zone.global_position - CompetitionEntryZone.SIZE * 0.5 - Vector2(16, 24),
				CompetitionEntryZone.SIZE + Vector2(32, 48))
		for k in get_tree().get_nodes_in_group("beer_kegs"):
			if is_instance_valid(k) and k.has_method("ride_pallet") and k.get("home_pallet") == null \
					and not bool(k.get("is_being_carried")) and not bool(k.get("is_on_tap")) \
					and zr.has_point((k as Node2D).global_position):
				if k.ride_pallet(np, zone.global_position):
					_ghost_pallet(k, np)
	if pal == null or not _load_case(pal, carried_case):
		return false
	GameManager.show_toast("Set the case of %s on %s (%d there now)." % [carried_case.get("beer_name", "beer"), where, int(pal.get("cargo_qty"))], 2.0)
	_clear_carried_case()
	return true

## Mouse: clicking the case stack on a pallet in reach grabs a case; carrying one,
## clicking a pallet / the Comp Entry sets it down. A click on a keg is left alone
## (the keg's own menu answers it).
func _case_click(world_pt: Vector2) -> bool:
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if is_instance_valid(k) and (k as Node2D).global_position.distance_to(world_pt) < 14.0:
			return false
	if case_action_distance() == INF:
		return false
	var t_pt: Vector2 = case_action_point()
	var hit := false
	if not carried_case.is_empty():
		var t := _case_put_target()
		if t.has("pallet"):
			hit = _pallet_edge_dist(t["pallet"] as Node2D, world_pt) <= 2.0
		elif t.has("comp"):
			var zn := t["comp"] as Node2D
			hit = Rect2(zn.global_position - CompetitionEntryZone.SIZE * 0.5, CompetitionEntryZone.SIZE).has_point(world_pt)
		else:
			hit = t_pt.distance_to(world_pt) < 40.0
	else:
		var g := _case_pallet()
		hit = g != null and _pallet_edge_dist(g as Node2D, world_pt) <= 2.0
	return hit and do_case_action()

## Grab a single case from the nearest pallet of finished cases. Returns true on success.
func _try_grab_case() -> bool:
	var best: Node = _case_grab_target()
	if best == null:
		return false
	if best.has_method("is_conditioning") and best.is_conditioning():
		var bdc: Dictionary = best.get_meta("packaged_beer_data")
		GameManager.show_toast("Not yet — still in the bottle: %s" % BottleConditioning.short_line(bdc, TimeManager.total_day_count()), 3.0)
		return true
	if best.has_method("finish_conditioning"):
		best.finish_conditioning()

	var case_cargo := str(best.cargo_var)   # capture before we possibly empty it
	var bd: Dictionary = (best.get_meta("packaged_beer_data") as Dictionary).duplicate(true) \
			if best.has_meta("packaged_beer_data") else {}
	best.take_case()

	carried_case = {
		"cargo_var":           case_cargo,
		"beer_data":           bd,
		"beer_name":           str(bd.get("recipe_name", "Beer")),
		"style":               str(bd.get("target_style", bd.get("style", ""))),
		"label_color":         str(bd.get("label_color", "")),
		"quality":             float(bd.get("total_score", 60.0)),
		"days_since_packaged": int(bd.get("days_since_packaged", 0)),
		"package_type":        _case_package_type(case_cargo),
		"price_per_can":       float(bd.get("price_per_can", 3.0)),
		"units_per_case":      24 if case_cargo == "can_cases_full" else 12,
	}
	_cases_view.queue_redraw()
	var gm2 = get_node_or_null("/root/GameManager")
	var hint: String = "sell it to a customer, or E by a pallet to set it down" if gm2 != null and gm2.is_taproom_mode() \
			else "E by a pallet (same beer, an empty one, or the Comp Entry) to set it down"
	GameManager.show_toast("Grabbed a case of %s — %s." % [carried_case["beer_name"], hint], 2.5)
	return true

## Hand the carried case to a nearby customer waiting for a to-go case.
func _try_sell_case() -> bool:
	for c in get_tree().get_nodes_in_group("customers"):
		if not is_instance_valid(c):
			continue
		if not (c.has_method("wants_togo_case") and c.wants_togo_case()):
			continue
		if global_position.distance_to(c.global_position) > CASE_SELL_DISTANCE:
			continue
		if c.accept_togo_case(str(carried_case.get("style", ""))):
			# Case revenue = price × units in the case, 20% to-go discount.
			var units: float = float(carried_case.get("units_per_case", 24))
			var revenue: float = float(carried_case.get("price_per_can", 3.0)) * units * 0.80
			var em = get_node_or_null("/root/EconomyManager")
			if em and em.has_method("add_money"):
				em.add_money(revenue)
			GameManager.show_toast("Sold a case to-go! +$%.2f" % revenue)
			_clear_carried_case()
			return true
	return false

## Human-readable package type from a finished-case cargo_var.
func _case_package_type(case_cargo: String) -> String:
	match case_cargo:
		"can_cases_full":      return "can"
		"bottle750_cases_full":return "750ml bottle"
		_:                     return "bottle"

func _clear_carried_case() -> void:
	carried_case = {}
	_cases_view.queue_redraw()

# ── Keg carry (used by TapSlot and KegStorage in taproom) ────────────────────

## Pick up a keg node and attach it to the player visually.
## Removes keg from its current parent and re-parents under the player.
func pick_up_keg(keg: Node) -> void:
	if is_carrying_keg:
		return   # already holding something
	is_carrying_keg = true
	carried_keg = keg
	set_meta("carried_keg", keg)
	# Re-parent to player so keg follows movement
	var old_parent := keg.get_parent()
	if old_parent:
		old_parent.remove_child(keg)
	add_child(keg)
	keg.position = Vector2(18, -10)   # sits slightly to the right and up from center
	if keg.has_method("set_slotted"):
		keg.set_slotted(false)         # make keg visible when carried
	speed_modifier = 0.80              # slightly slower while carrying
	print("[Player] Picked up keg: %s" % keg.get("beer_name"))

## Release the currently carried keg onto the scene floor.
## toss=false → drops at player's feet. Called by TapSlot when connecting.
func drop_keg(toss: bool = false) -> void:
	if carried_keg == null:
		return
	var keg := carried_keg
	carried_keg = null
	is_carrying_keg = false
	if has_meta("carried_keg"):
		remove_meta("carried_keg")
	speed_modifier = 1.0
	# Re-parent back to the scene
	remove_child(keg)
	var scene_root := get_tree().current_scene
	if scene_root:
		scene_root.add_child(keg)
		keg.global_position = global_position + Vector2(0, 32)
	print("[Player] Dropped keg.")

func _physics_process(_delta):
	# If PlayerMover autoload exists, it handles movement — skip this fallback
	var mover = get_node_or_null("/root/PlayerMover")
	if mover != null:
		return

	# Fallback movement (only runs if PlayerMover autoload is missing)
	var dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = dir * speed * speed_modifier
	move_and_slide()

# ── A pallet that just appeared under you is see-through to you (user 12-18) ──
# The fest pallet spawns on the Comp Entry square — usually right where the
# player is standing — and its solid body pinned them in place ("my guy cannot
# move"). Until the player steps clear of it, they don't collide with it, nor
# with the kegs loaded onto it.
var _ghost: Array = []      # [{body, pallet, ticks}]

func _ghost_pallet(body: Node, pallet: Node = null) -> void:
	if body == null or not (body is PhysicsBody2D):
		return
	add_collision_exception_with(body as PhysicsBody2D)
	_ghost.append({ "body": body, "pallet": pallet if pallet != null else body, "ticks": 0 })
	if not get_tree().physics_frame.is_connected(_tick_ghost):
		get_tree().physics_frame.connect(_tick_ghost)

func _tick_ghost() -> void:
	for g in _ghost.duplicate():
		var body = g["body"]
		var pal = g["pallet"]
		if not is_instance_valid(body) or not is_instance_valid(pal) or not is_inside_tree():
			_ghost.erase(g)
			continue
		g["ticks"] = int(g["ticks"]) + 1
		# a few ticks first: a pallet made this frame reads (0,0) until physics catches up
		if int(g["ticks"]) > 3 and _pallet_edge_dist(pal as Node2D, global_position) > 14.0:
			remove_collision_exception_with(body as PhysicsBody2D)
			_ghost.erase(g)
	if _ghost.is_empty() and get_tree().physics_frame.is_connected(_tick_ghost):
		get_tree().physics_frame.disconnect(_tick_ghost)
