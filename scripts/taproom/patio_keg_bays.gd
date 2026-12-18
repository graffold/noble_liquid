extends Node
class_name PatioKegBays
## The walk-in keg container's tap bays (user 12-07 #2). Lives under PatioArea, so
## positions are ROOM-LOCAL (PatioState has the layout).
##
## Each of the 8 floor bays feeds ONE tap on the container's front wall (bay k → the
## k-th tap from the west). Set down a single keg or push in a whole pallet of kegs:
## the bay taps a keg IN PLACE (it stays on its pallet — no hand-off to the tap), and
## when that keg kicks it moves on to the next keg of the SAME beer in the bay, so a
## pallet of one beer keeps that beer on tap until every keg of it is empty. A mixed
## pallet pours beer by beer (most kegs first). Take a keg or the pallet out of the
## bay and the tap lets go of it.
##
## Bay kegs are NOT flagged is_on_tap (you can still pick them up; save/load leaves
## them on their pallet) — they carry meta "patio_bay" (which bay) and the poured one
## "bay_feed". Also hides what's inside while the container shell is solid on screen.

const TICK := 0.15
var _t := 0.0
var _info: Array = []
var _hidden: Dictionary = {}          # nodes WE hid → true

func _ps() -> Node:
	return get_node_or_null("/root/PatioState")

func _area() -> Node2D:
	return get_parent() as Node2D

## Live state of one bay for the floor marks: {tap, beer, kegs, left}.
func bay_info(k: int) -> Dictionary:
	return _info[k] if k >= 0 and k < _info.size() else {}

func _process(d: float) -> void:
	_t += d
	if _t < TICK:
		return
	_t = 0.0
	tick()

func tick() -> void:
	var ps := _ps()
	var area := _area()
	if ps == null or area == null:
		return
	if int(ps.layout_v) < int(ps.LAYOUT_V):
		_migrate_layout(ps)
	var by_bay: Array = []
	for _k in ps.BAYS:
		by_bay.append([])
	var hide: bool = area.has_method("contents_hidden") and area.contents_hidden()
	var want_hidden := {}
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if not (k is Node2D) or not is_instance_valid(k) or k.is_queued_for_deletion():
			continue
		var lp: Vector2 = area.to_local((k as Node2D).global_position)
		var moving := _keg_moving(k)
		var b: int = -1 if moving else int(ps.bay_at(lp))
		if b >= 0:
			k.set_meta("patio_bay", b)
			(by_bay[b] as Array).append(k)
		elif k.has_meta("patio_bay"):
			k.remove_meta("patio_bay")
		if hide and not moving and ps.in_container(lp):
			want_hidden[k] = true
	if hide:
		for p in get_tree().get_nodes_in_group("pallets"):
			if p is Node2D and is_instance_valid(p) and not bool(p.get("is_being_moved")) \
					and p.get("carried_by") == null and ps.in_container(area.to_local((p as Node2D).global_position)):
				want_hidden[p] = true
	_apply_hidden(want_hidden)

	var taps := _container_taps(ps, area)
	_taps = taps
	_check_drop(ps, area)
	if _run_backups(ps, by_bay, taps):
		return                       # things moved: re-read the bays next tick
	_info = []
	for k in ps.BAYS:
		var tap = taps.get(k)
		var slot = tap.get("tap_slot") if tap != null else null
		var kegs: Array = by_bay[k]
		if slot != null and int(ps.bay_backup[k]) < 0:
			_feed_bay(ps, k, tap, slot, kegs)
		_info.append(_describe(k, tap, slot, kegs))

# ── feeding ──────────────────────────────────────────────────────────────────
func _feed_bay(ps: Node, k: int, tap: Node, slot: Node, kegs: Array) -> void:
	var cur = slot.get("connected_keg")
	if cur != null and not is_instance_valid(cur):
		slot.set("connected_keg", null)
		cur = null
	if cur != null and not (cur as Node).has_meta("bay_feed"):
		return                       # a keg hooked up by hand (older saves): leave it
	if cur != null and not kegs.has(cur):
		_unfeed(slot, cur)           # the keg (or its pallet) left the bay
		cur = null
	if bool(slot.get("is_pouring")) or bool(tap.get("_is_pouring")):
		return
	if cur != null and _pints(cur) > 0.01:
		ps.bay_beer[k] = _beer(cur)
		return
	var nxt = _pick(ps, k, kegs, cur)
	if nxt == null:
		return                       # nothing left: the kicked keg stays on (tap reads empty)
	if cur != null:
		_unfeed(slot, cur)
	(nxt as Node).set_meta("bay_feed", k)
	ps.bay_beer[k] = _beer(nxt)
	slot.feed_from_bay(nxt)

func _unfeed(slot: Node, keg: Node) -> void:
	if is_instance_valid(keg) and keg.has_meta("bay_feed"):
		keg.remove_meta("bay_feed")
	slot.release_bay_keg()

## Next keg to pour: the bay's beer first (finish part-drawn kegs before full ones),
## else the beer with the most kegs in the bay.
func _pick(ps: Node, k: int, kegs: Array, exclude) -> Node:
	var cands: Array = []
	for kg in kegs:
		if kg == exclude or _pints(kg) <= 0.01 or bool(kg.get("is_on_tap")):
			continue
		if kg.has_meta("bay_feed") and int(kg.get_meta("bay_feed")) != k:
			continue
		cands.append(kg)
	if cands.is_empty():
		return null
	var want: String = str(ps.bay_beer[k])
	var same: Array = cands.filter(func(x): return _beer(x) == want)
	if same.is_empty():
		var count := {}
		for kg in cands:
			count[_beer(kg)] = int(count.get(_beer(kg), 0)) + 1
		var best := ""
		for b in count:
			if best == "" or int(count[b]) > int(count[best]):
				best = b
		same = cands.filter(func(x): return _beer(x) == best)
	var pick: Node = same[0]
	for kg in same:
		if _pints(kg) < _pints(pick):
			pick = kg
	return pick

func _describe(k: int, tap: Node, slot: Node, kegs: Array) -> Dictionary:
	var out := {"tap": 0, "beer": "", "kegs": 0, "left": 0}
	if tap != null and tap.has_method("_bb_tap_number"):
		out["tap"] = int(tap._bb_tap_number())
	var bf: int = int(_ps().bay_backup[k])
	if bf >= 0 and _taps.has(bf):
		out["backup_for_tap"] = int(_taps[bf]._bb_tap_number())
	var cur = slot.get("connected_keg") if slot != null else null
	if cur == null or not is_instance_valid(cur) or not (cur as Node).has_meta("bay_feed"):
		out["kegs"] = kegs.size()
		return out
	var beer := _beer(cur)
	out["beer"] = beer
	for kg in kegs:
		if _beer(kg) == beer:
			out["kegs"] = int(out["kegs"]) + 1
			if _pints(kg) > 0.01:
				out["left"] = int(out["left"]) + 1
	return out

# ── helpers ──────────────────────────────────────────────────────────────────
func _container_taps(ps: Node, area: Node2D) -> Dictionary:
	var out := {}
	var room := area.get_parent()
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if t is Node2D and t.get_parent() == room:
			var b: int = int(ps.bay_for_tap((t as Node2D).position))
			if b >= 0:
				out[b] = t
	return out

func _keg_moving(k: Node) -> bool:
	if bool(k.get("is_being_carried")):
		return true
	var hp = k.get("home_pallet")
	return hp != null and is_instance_valid(hp) and (bool(hp.get("is_being_moved")) or hp.get("carried_by") != null)

static func _pints(k) -> float:
	var v = k.get("pints_in_keg") if k != null and is_instance_valid(k) else null
	return float(v) if v != null else 0.0

static func _beer(k) -> String:
	if k == null or not is_instance_valid(k):
		return ""
	var bd = k.get("batch_data")
	if bd is Dictionary and bd.has("recipe_name"):
		return str(bd["recipe_name"])
	return str(k.get("beer_name")) if k.get("beer_name") != null else ""

## Hide the container's contents while it's solid on screen; show them again when it
## fades (player inside) or when they leave. Only ever un-hides what it hid itself.
func _apply_hidden(want: Dictionary) -> void:
	for n in _hidden.keys():
		if not is_instance_valid(n):
			_hidden.erase(n)
		elif not want.has(n):
			(n as CanvasItem).visible = true
			_hidden.erase(n)
	for n in want:
		if not _hidden.has(n) and (n as CanvasItem).visible:
			(n as CanvasItem).visible = false
			_hidden[n] = true

func _exit_tree() -> void:
	_apply_hidden({})

# ── pallets: the drop pad, the bay picker, backups (user 12-07 #3) ─────────────
var _taps: Dictionary = {}            # bay → tap node (last tick)
var _asked: Dictionary = {}           # pallets on the pad the picker already asked about
var _picker: PatioBayPicker = null

func room_pos(n: Node2D) -> Vector2:
	return _area().to_local(n.global_position)

func _pallet_moving(p: Node) -> bool:
	return bool(p.get("is_being_moved")) or p.get("carried_by") != null

func pallet_kegs(p: Node) -> Array:
	var out: Array = []
	var cn = p.get("cargo_nodes")
	if cn is Array:
		for it in cn:
			if is_instance_valid(it) and it.is_in_group("beer_kegs"):
				out.append(it)
	return out

## The beer a pallet carries (most kegs WITH beer; else most kegs).
func pallet_beer(p: Node) -> String:
	return _main_beer(pallet_kegs(p))

func _main_beer(kegs: Array) -> String:
	var count := {}
	for live in [true, false]:
		for kg in kegs:
			if live and _pints(kg) <= 0.01:
				continue
			count[_beer(kg)] = int(count.get(_beer(kg), 0)) + 1
		if not count.is_empty():
			break
	var best := ""
	for b in count:
		if best == "" or int(count[b]) > int(count[best]):
			best = b
	return best

func kegs_in_container() -> Array:
	var ps := _ps()
	var out: Array = []
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if k is Node2D and is_instance_valid(k) and not _keg_moving(k) and ps.in_container(room_pos(k)):
			out.append(k)
	return out

func pallets_in_container() -> Array:
	var ps := _ps()
	var out: Array = []
	for p in get_tree().get_nodes_in_group("pallets"):
		if p is Node2D and is_instance_valid(p) and not _pallet_moving(p) and ps.in_container(room_pos(p)):
			out.append(p)
	return out

func _kegs_in(k: int) -> Array:
	var r: Rect2 = _ps().bay_rect(k)
	return kegs_in_container().filter(func(x): return r.has_point(room_pos(x)))

func _pallets_in(k: int) -> Array:
	var r: Rect2 = _ps().bay_rect(k)
	return pallets_in_container().filter(func(x): return r.has_point(room_pos(x)))

func _bay_busy(k: int) -> bool:
	return not _kegs_in(k).is_empty() or not _pallets_in(k).is_empty()

## The beer a bay is about: what its tap pours, else its kegs' main beer.
func _bay_beer_now(k: int) -> String:
	var b := str(bay_info(k).get("beer", ""))
	return b if b != "" else _main_beer(_kegs_in(k).filter(func(x): return _pints(x) > 0.01))

func _bay_name(k: int) -> String:
	var t := int(bay_info(k).get("tap", 0))
	return ("bay T%d" % t) if t > 0 else "spare bay %d" % (k + 1)

## Free bay to park a backup for tap-bay t: bays without a tap first, then nearest.
func _backup_spot(t: int) -> int:
	var ps := _ps()
	var best := -1
	var best_score := INF
	for k in ps.BAYS:
		if k == t or _bay_busy(k) or int(ps.bay_backup[k]) >= 0:
			continue
		var score: float = (ps.bay_rect(k) as Rect2).get_center().distance_to((ps.bay_rect(t) as Rect2).get_center())
		if int(bay_info(k).get("tap", 0)) > 0:
			score += 10000.0
		if score < best_score:
			best_score = score
			best = k
	return best

## What picking bay k for pallet p would do: {ok, dest, backup_for, text}.
func bay_choice(k: int, p: Node) -> Dictionary:
	var beer := pallet_beer(p)
	var tap_no := int(bay_info(k).get("tap", 0))
	if int(_ps().bay_backup[k]) >= 0:
		return {"ok": false, "text": "A backup pallet is parked here (for T%d)." % int(bay_info(k).get("backup_for_tap", 0))}
	if _bay_busy(k):
		var bb := _bay_beer_now(k)
		if bb != "" and bb == beer:
			if tap_no <= 0:
				return {"ok": false, "text": "%s waits here with no tap — back up the bay of the tap that pours it." % bb}
			var spot := _backup_spot(k)
			if spot < 0:
				return {"ok": false, "text": "No free bay to park a backup for T%d." % tap_no}
			return {"ok": true, "dest": spot, "backup_for": k,
					"text": "BACKUP for T%d (%s): parks in %s, rolls onto T%d when it runs dry." % [tap_no, bb, _bay_name(spot), tap_no]}
		return {"ok": false, "text": "Taken — %s is in this bay." % (bb if bb != "" else "empty kegs")}
	if tap_no > 0:
		return {"ok": true, "dest": k, "backup_for": -1, "text": "Goes on T%d — %s pours from this bay." % [tap_no, beer]}
	return {"ok": true, "dest": k, "backup_for": -1, "text": "No tap on this bay yet — the pallet waits here, cold."}

## Move pallet p (and its kegs) into the picked bay.
func send_pallet(p: Node2D, choice: Dictionary) -> void:
	var ps := _ps()
	var dest: int = int(choice.get("dest", -1))
	if dest < 0 or not is_instance_valid(p):
		return
	_place_pallet(p, (ps.bay_rect(dest) as Rect2).get_center())
	var bf: int = int(choice.get("backup_for", -1))
	ps.bay_backup[dest] = bf
	_asked.erase(p)
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		var where := _bay_name(dest)
		if bf >= 0:
			where += " (backup for T%d)" % int(bay_info(bf).get("tap", 0))
		gm.show_toast("Pallet of %s moved out to the container: %s." % [pallet_beer(p), where], 2.5)
	tick()

## Set a pallet down (square, rotation 0 like after a load) with its kegs on it.
func _place_pallet(p: Node2D, room_c: Vector2) -> void:
	var c: Vector2 = _area().to_global(room_c)
	var old: Vector2 = p.global_position
	p.rotation = 0.0
	p.global_position = c
	var cn = p.get("cargo_nodes")
	if cn is Array:
		for it in cn:
			if not is_instance_valid(it) or not (it is Node2D):
				continue
			var off = it.get("pallet_offset")
			if off is Vector2:
				(it as Node2D).global_position = c + off
				(it as Node2D).rotation = 0.0
			else:
				(it as Node2D).global_position += c - old
	var up = p.get("stacked_above")
	if up != null and is_instance_valid(up):
		_place_pallet(up, room_c)

## Backups: when tap-bay t has no keg of its beer left, the backup parked in bay x
## swaps places with it (the empties go to x, to be collected). True if anything moved.
func _run_backups(ps: Node, by_bay: Array, taps: Dictionary) -> bool:
	for x in ps.BAYS:
		var t: int = int(ps.bay_backup[x])
		if t < 0:
			continue
		var xk: Array = by_bay[x]
		var live: Array = xk.filter(func(kg): return _pints(kg) > 0.01)
		if live.is_empty() or t == x:
			ps.bay_backup[x] = -1            # used up or taken away
			continue
		var bk_beer := _main_beer(live)
		var tk: Array = by_bay[t]
		var same_left: bool = tk.any(func(kg): return _beer(kg) == bk_beer and _pints(kg) > 0.01)
		var any_left: bool = tk.any(func(kg): return _pints(kg) > 0.01)
		if same_left or (any_left and str(ps.bay_beer[t]) != bk_beer):
			continue
		var tap = taps.get(t)
		var slot = tap.get("tap_slot") if tap != null else null
		if slot != null and (bool(slot.get("is_pouring")) or bool(tap.get("_is_pouring"))):
			continue
		_swap_bays(t, x)
		ps.bay_backup[x] = -1
		ps.bay_beer[t] = bk_beer
		var gm := get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("Backup pallet of %s rolled onto %s." % [bk_beer, _bay_name(t)], 2.5)
		return true
	return false

func _swap_bays(a: int, b: int) -> void:
	var ps := _ps()
	var ca: Vector2 = (ps.bay_rect(a) as Rect2).get_center()
	var cb: Vector2 = (ps.bay_rect(b) as Rect2).get_center()
	var load_a := _bay_load(a)
	var load_b := _bay_load(b)
	_shift_load(load_a, ca, cb)
	_shift_load(load_b, cb, ca)

## Everything in a bay: its pallets (with their kegs) + loose kegs.
func _bay_load(k: int) -> Dictionary:
	var pals := _pallets_in(k)
	var loose: Array = []
	for kg in _kegs_in(k):
		var hp = kg.get("home_pallet")
		if hp == null or not is_instance_valid(hp) or not pals.has(hp):
			loose.append(kg)
	return {"pallets": pals, "loose": loose}

func _shift_load(ld: Dictionary, from_c: Vector2, to_c: Vector2) -> void:
	for p in ld["pallets"]:
		_place_pallet(p, to_c + (room_pos(p) - from_c))
	var d: Vector2 = _area().to_global(to_c) - _area().to_global(from_c)
	for kg in ld["loose"]:
		(kg as Node2D).global_position += d

## A pallet of kegs set down on the drop pad → ask which bay (once per placement).
func _check_drop(ps: Node, area: Node2D) -> void:
	if is_instance_valid(_picker):
		return
	var ms := get_node_or_null("/root/MenuStack")
	for p in _asked.keys():
		if not is_instance_valid(p) or _pallet_moving(p) or not ps.PATIO_DROP.has_point(area.to_local(p.global_position)):
			_asked.erase(p)
	for p in get_tree().get_nodes_in_group("pallets"):
		if not (p is Node2D) or not is_instance_valid(p) or _asked.has(p) or _pallet_moving(p):
			continue
		if not ps.PATIO_DROP.has_point(area.to_local((p as Node2D).global_position)):
			continue
		if pallet_kegs(p).is_empty() or (ms and ms.is_open()):
			continue
		_asked[p] = true
		_picker = PatioBayPicker.open(self, p)
		return

## (12-08) The double-wide (2 lanes x 4) became ONE reefer container (1 x 4). Whatever
## sat in the old box moves once: pallets into the new bays west→east (the rest park
## in the yard by the roll-up door), loose kegs line up in the cold aisle.
func _migrate_layout(ps: Node) -> void:
	var old: Rect2 = ps.OLD2_INTERIOR
	var pallets: Array = []
	for p in get_tree().get_nodes_in_group("pallets"):
		if p is Node2D and is_instance_valid(p) and not _pallet_moving(p) and p.get("stacked_on") == null \
				and old.has_point(room_pos(p)):
			pallets.append(p)
	pallets.sort_custom(func(a, b): return room_pos(a).x < room_pos(b).x)
	var placed := 0
	for i in pallets.size():
		var c: Vector2
		if i < int(ps.BAYS):
			c = (ps.bay_rect(i) as Rect2).get_center()
		else:
			var j := i - int(ps.BAYS)
			c = Vector2(2310.0 + 80.0 * (j % 2), -820.0 + 110.0 * int(j / 2.0))
		_place_pallet(pallets[i], c)
		placed += 1
	var loose := 0
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if not (k is Node2D) or not is_instance_valid(k) or _keg_moving(k):
			continue
		var hp = k.get("home_pallet")
		if hp != null and is_instance_valid(hp):
			continue
		var lp := room_pos(k)
		if old.has_point(lp):
			var at := Vector2(1866.0 + 28.0 * (loose % 14), -746.0 + 26.0 * int(loose / 14.0))
			(k as Node2D).global_position = _area().to_global(at)
			loose += 1
	ps.layout_v = ps.LAYOUT_V
	for b in ps.BAYS:
		ps.bay_beer[b] = ""
		ps.bay_backup[b] = -1
	print("[PatioKegBays] moved the old container into the reefer box: %d pallet(s), %d loose keg(s)" % [placed, loose])
