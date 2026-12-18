# Capacity Bot — how many BBL can this brewery make?
#
# Packs fermentors (FVs) + bright tanks (BBTs) onto the brewery floor using the
# GAME'S OWN placement rule (VesselMoveManager._is_placement_valid: on the floor,
# not in the cold box, on epoxy, not overlapping anything) plus a walk-access rule
# the game doesn't enforce yet (every tank, the brewhouse and the packaging lines
# must be reachable on foot, and every BBT's welded keg zone must be clear).
#
#   Stage A — NO expansion: each brewhouse size (5/15/30/50/100/250), every legal
#             FV size + form, best layout kept + screenshotted.
#   Stage B — EXPANSION: claim brewery squares (west strip, then north rows) until
#             the tanks stop being the limit, screenshot each step.
#
# Throughput per day = min(brewhouse, FVs, BBTs, packaging):
#   brewhouse = turns/day x size  (turns = vessel count: brew N overlapped batches)
#   FVs       = sum(fill) / FV_CYCLE_DAYS   (ale: 3 ferment + 2 d-rest + 2 cool + 3 mature + 1 CIP)
#   BBTs      = sum(fill) / BBT_CYCLE_DAYS  (carb soak + package + CIP)
#   packaging = (can + bottle line units/min) x PACK_HOURS x 12 oz  (lines at the
#               highest tier the brewhouse allows, if they FIT on the floor)
#
# NEEDS A WINDOW (screenshots). Run from the project dir:
#   Godot --path . -s res://tools/capacity_bot.gd -- [quick] [only=5,50] [no_expand]
# Output: bot_reports/capacity/capacity_report.md + *.png
extends SceneTree

# ── Tunables (assumptions — the game has no hard number for these yet) ──────────
const FV_CYCLE_DAYS := 11.0     # fermentor_tank.gd ale timeline 10 d + 1 d CIP/turnaround
const BBT_CYCLE_DAYS := 2.0     # carbonate + package + CIP
const PACK_HOURS := 8.0         # one packaging shift a day
const MIN_FILL := 0.8           # an FV must be >= 80 % full with whole brewhouse batches
const PLAYER_R := 14.0          # player is 28 px wide
var GRID := 10.0                 # scan + walk grid (px) — 20 on huge floors
const CEILING_FT := 20.0
const BH_SIZES := [5, 15, 30, 50, 100, 250]
const FV_SIZES := [5, 15, 30, 50, 100, 250]          # indoor catalog (>250 = outdoor/roof, unbuilt)
const HZ_SIZES := [5, 15, 30, 60, 120, 240]
const BBT_SIZES := [5, 15, 30, 50, 100, 250, 500]

var OUT_DIR := ""
var QUICK := false
var ONLY: Array = []
var DO_EXPAND := true

var _main: Node = null
var _world: Node2D = null
var _brewery: Node2D = null
var _vmm: Node = null
var _sg: Node = null
var _bb: Node = null
var _site: Node2D = null
var _lines: Array = []          # PackagingLine nodes
var _base_lines: Array = []     # the scene's own Bottler + CanLine
var _extra: Array = []          # extra can lines the bot added (user rule: run several lines)
var _want_extra := 0
var ALLOW_EXTRA := true
const MAX_EXTRA_LINES := 8
var _drawer: Node2D = null
var _hud_label: Label = null
var _hud_layer: CanvasLayer = null

# Per-layout state
var _bounds := Rect2()
var _fixed: Array = []          # Rect2 feet of everything that isn't one of our tanks
var _placed: Array = []         # {node, kind, size, fill, levels, feet, zone, form}
var _access_objs: Array = []    # {name, rect} that must stay reachable
var _blocked_static := PackedByteArray()
var _gw := 0
var _gh := 0
var _next_id := 900
var _log: PackedStringArray = []
var _bugs: Dictionary = {}
var VF = null
var DO_FARM := true
var _lines_in_cellar := false   # Stage C: both lines live under the tank farm
var _start_pt := Vector2.INF     # walk-BFS start; INF = the brewery's south door
var _labels: Array = []          # extra overlay labels [pos, text, color]
var _walk_room := true            # main scene: the whole original room (incl. taproom) is walkable
const ROOM_INT := Rect2(20, 20, 1980, 1180)
var _fixtures: Array = []       # {node, home} movable fixtures the bot may shuffle

func _is_kps(n: Node) -> bool:
	var s = n.get_script()
	return s != null and String(s.resource_path).ends_with("keg_pallet_station.gd")

# ═════════════════════════════════════════════════════════════════════════════
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "quick": QUICK = true
		elif a == "no_expand": DO_EXPAND = false
		elif a == "no_farm": DO_FARM = false
		elif a == "no_extra_lines": ALLOW_EXTRA = false
		elif a.begins_with("only="):
			for s in a.substr(5).split(","):
				ONLY.append(int(s))
	OUT_DIR = ProjectSettings.globalize_path("res://bot_reports/capacity/")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	root.size = Vector2i(1600, 1000)
	DisplayServer.window_set_size(Vector2i(1600, 1000))
	change_scene_to_file("res://scenes/main.tscn")
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _say(s: String) -> void:
	print("[capacity] " + s)
	_log.append(s)

# ═════════════════════════════════════════════════════════════════════════════
func _run() -> void:
	await _frames(40)
	VF = load("res://scripts/brewing/vessel_factory.gd")
	_main = current_scene
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	var ms = root.get_node_or_null("MenuStack")
	if ms: ms._depth = 0
	paused = false
	var tm = root.get_node_or_null("TimeManager")
	if tm: tm._running = false
	_world = _main.get_node("World") as Node2D
	_brewery = _main.get_node("World/Brewery") as Node2D
	_vmm = root.get_node("VesselMoveManager")
	_sg = root.get_node_or_null("SiteGrid")
	_bb = _world.get_node_or_null("BreweryBuild")
	_site = _brewery.get_node_or_null("BrewhouseSite") as Node2D
	for n in get_nodes_in_group("packaging_lines"):
		if n.has_method("is_tiered") and n.is_tiered() and _brewery.is_ancestor_of(n):
			_lines.append(n)
	_base_lines = _lines.duplicate()
	await _frames(5)
	_setup_view()
	_clear_starter_tanks()
	await _frames(3)
	# Movable floor fixtures (filters, water station, heat exchanger, CIP cart, grain
	# scale…) — the bot may move them out of the way like a player would.
	var seen := {}
	var cands: Array = []
	for g in ["movable_fixtures", "filters"]:
		cands.append_array(get_nodes_in_group(g))
	for sp in get_nodes_in_group("swing_panels"):
		if not String(sp.name).to_lower().contains("outside"):   # the outside panel is wall-only
			cands.append(sp)
	var gs = _main.find_child("GrainScale", true, false)
	if gs: cands.append(gs)
	for n in cands:
		if seen.has(n) or not (n is Node2D): continue
		seen[n] = true
		var r: Rect2 = _vmm._object_floor_rect(n)
		if r.size == Vector2.ZERO or not r.intersects(_vmm.FLOOR_BOUNDS): continue
		_fixtures.append({"node": n, "home": (n as Node2D).global_position})
	_say("Movable fixtures on the floor: %s" % str(_fixtures.map(func(f): return String(f.node.name))))
	_say("Lines: %s  brewhouse: %s  bounds: %s" % [
		str(_lines.map(func(l): return l.name)), str(_site.size_bbl if _site else -1), str(_vmm.brewery_bounds())])

	var results: Array = []
	var sizes: Array = BH_SIZES if ONLY.is_empty() else ONLY
	# ── Stage A: no expansion ──
	for bh in sizes:
		var r: Dictionary = await _best_layout_for(bh, "A")
		results.append(r)
	# ── Stage B: expansion ──
	var exp_results: Array = []
	if DO_EXPAND:
		exp_results = await _expansion_stage(sizes, results)
	# ── Stage C: outdoor tank farm, packaging lines under the roof tanks ──
	var farm_results: Array = []
	if DO_FARM:
		farm_results = await _stage_c(sizes)
	if DO_EXPAND and not _max_claims.is_empty():
		await _outside_shot()
	_write_report(results, exp_results, farm_results)
	_say("DONE -> " + OUT_DIR)
	quit(0)

# ═════════════════════════════════════════════════════════════════════════════
# Scene prep
func _setup_view() -> void:
	for c in root.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false
	var pl = _main.find_child("Player", true, false)
	if pl:
		pl.visible = false
		pl.global_position = Vector2(-4000, -4000)
	if is_instance_valid(_brewery):
		for c in _brewery.get_children():
			var nm := String(c.name)
			if nm.begins_with("FVSlot") or nm.begins_with("BBTSlot") or nm == "FVTitle" or nm == "BBTTitle":
				(c as CanvasItem).visible = false
	_drawer = Node2D.new()
	_drawer.name = "CapacityBotDrawer"
	_drawer.z_index = 4000
	_drawer.z_as_relative = false
	_drawer.draw.connect(_draw_overlay)
	_world.add_child(_drawer)
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 120
	_main.add_child(_hud_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.position = Vector2(8, 8)
	bg.size = Vector2(560, 150)
	bg.name = "BG"
	_hud_layer.add_child(bg)
	_hud_label = Label.new()
	_hud_label.position = Vector2(18, 14)
	_hud_label.add_theme_font_size_override("font_size", 17)
	_hud_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_hud_layer.add_child(_hud_label)

func _clear_starter_tanks() -> void:
	for g in ["fermentor_tanks", "bright_tanks"]:
		for t in get_nodes_in_group(g):
			t.remove_from_group(g)
			t.queue_free()
	for n in _main.find_children("*", "", true, false):
		if _is_kps(n):
			n.queue_free()

func _clear_our_tanks() -> void:
	for p in _placed:
		var n = p.node
		if is_instance_valid(n):
			for g in ["fermentor_tanks", "bright_tanks"]:
				if n.is_in_group(g): n.remove_from_group(g)
			n.queue_free()
		for u in p.get("uppers", []):
			if is_instance_valid(u):
				u.remove_from_group("fermentor_tanks")
				u.queue_free()
	_placed.clear()
	for n in _main.find_children("*", "", true, false):
		if _is_kps(n):
			n.queue_free()

# ═════════════════════════════════════════════════════════════════════════════
# Throughput model
func _turns(bh: int) -> int:
	return BrewhouseLayout.count_for_size(bh)

func _fv_options(bh: int) -> Array:
	var out: Array = []
	var cap := bh * 4
	var t := _turns(bh)
	for form in ["normal", "stubby", "horizontal"]:
		var sizes: Array = HZ_SIZES if form == "horizontal" else FV_SIZES
		for s in sizes:
			if s > cap: continue
			var k := int(floor(float(s) / float(bh) + 0.0001))
			if k < 1 or k > t: continue
			var fill := float(k * bh)
			if fill / float(s) < MIN_FILL: continue
			var levels := 1
			if form == "horizontal":
				var dia: float = VF._horiz_geo(s).dia
				levels = clampi(int(floor(CEILING_FT / (dia + 1.0))), 1, 5)
			out.append({"form": form, "size": s, "fill": fill, "batches": k, "levels": levels,
				"bbt": _bbt_for(fill, cap)})
	if QUICK:
		# biggest fill per form only
		var best := {}
		for o in out:
			if not best.has(o.form) or o.fill > best[o.form].fill:
				best[o.form] = o
		out = best.values()
	return out

func _bbt_for(fill: float, cap: int) -> int:
	for s in BBT_SIZES:
		if float(s) >= fill and s <= maxi(cap, 5):
			return s
	return -1

func _pack_rate_bbl_day() -> float:
	var upm := 0.0
	for l in _lines:
		upm += float(PackagingLineSpec.get_tier(l.line_type_export, l.tier)["units_per_min"])
	return upm * 60.0 * PACK_HOURS * 12.0 / (31.0 * 128.0)

## Packaging rate if both lines were at the top tier this brewhouse allows.
func _pack_rate_ideal(bh: int) -> float:
	var upm := 0.0
	for l in _lines:
		var t := PackagingLineSpec.max_tier_for_brewhouse(l.line_type_export, bh)
		upm += float(PackagingLineSpec.get_tier(l.line_type_export, t)["units_per_min"])
	return upm * 60.0 * PACK_HOURS * 12.0 / (31.0 * 128.0)

func _rates(bh: int) -> Dictionary:
	var fv := 0.0
	var bbt := 0.0
	var fv_vol := 0.0
	var bbt_vol := 0.0
	var n_fv := 0
	var n_bbt := 0
	for p in _placed:
		if p.kind == "fv":
			fv += p.fill * p.levels / FV_CYCLE_DAYS
			fv_vol += p.size * p.levels
			n_fv += p.levels
		else:
			bbt += p.fill / BBT_CYCLE_DAYS
			bbt_vol += p.size
			n_bbt += 1
	var bhr := float(_turns(bh) * bh)
	var pk := _pack_rate_bbl_day()
	var cap := minf(minf(bhr, pk), minf(fv, bbt))
	var pk_ideal := _pack_rate_ideal(bh)
	var ceil_rate := minf(bhr, pk)
	var lim := "packaging" if pk < bhr else "brewhouse"
	if lim == "packaging" and pk < pk_ideal - 0.05:
		lim = "packaging (lines below top tier)"
	if minf(fv, bbt) < ceil_rate - 0.05:
		lim = "fermentors (floor space)" if fv <= bbt else "bright tanks (floor space)"
	return {"bh": bhr, "pack": pk, "pack_ideal": pk_ideal, "fv": fv, "bbt": bbt, "cap": cap, "limit": lim,
		"fv_vol": fv_vol, "bbt_vol": bbt_vol, "n_fv": n_fv, "n_bbt": n_bbt}

# ═════════════════════════════════════════════════════════════════════════════
# Brewhouse + packaging setup
func _setup_equipment(bh: int, tier_cap: int = 99) -> Dictionary:
	var notes: Array = []
	# Reset to the scene's two lines, then add the extra can lines this pass wants.
	for e in _extra:
		if is_instance_valid(e): e.queue_free()
	_extra.clear()
	_lines = _base_lines.duplicate()
	if _want_extra > 0 and not _lines_in_cellar:
		var can_src = null
		for l in _base_lines:
			if l.line_type_export == PackagingLineSpec.CAN: can_src = l
		if can_src != null:
			for i in _want_extra:
				var d: Node2D = can_src.duplicate()
				d.name = "CanLine%d" % (i + 2)
				d.global_position = Vector2(-9000, -3000 - i * 1500)
				_brewery.add_child(d)
				_extra.append(d)
				_lines.append(d)
			await _frames(3)
	for i in _fixtures.size():
		(_fixtures[i].node as Node2D).global_position = Vector2(-14000 - i * 400, -14000)
	_site.rebuild(bh)
	await _frames(4)
	_vmm._floor_bounds = _vmm.brewery_bounds()
	# Brewhouse goes to the NORTH end (first free spot scanning from the top), so the
	# south side by the door stays open for the packaging lines.
	_site.global_position = Vector2(-20000, -20000)
	await _frames(1)
	var p = _find_spot(_site)
	if p == null:
		notes.append("brewhouse %d BBL does NOT fit anywhere on the floor" % bh)
	else:
		_site.global_position = p
	await _frames(2)
	# Park both lines off the floor, then lay them down biggest-first from the south
	# wall up (packaging lives by the door / loading side).
	for i in _lines.size():
		_lines[i].global_position = Vector2(-9000, -9000 + i * 2000)
	await _frames(1)
	var order: Array = _lines.duplicate()
	if _lines_in_cellar:
		# Lines live under the tank farm: top tier, off the brewery floor.
		for l in _lines:
			l.apply_upgrade(PackagingLineSpec.max_tier_for_brewhouse(l.line_type_export, bh))
		order.clear()
		notes.append("both packaging lines moved under the outdoor tank farm (cellar)")
	order.sort_custom(func(a, b):
		var ta := PackagingLineSpec.max_tier_for_brewhouse(a.line_type_export, bh)
		var tb := PackagingLineSpec.max_tier_for_brewhouse(b.line_type_export, bh)
		return PackagingLineSpec.size_px(a.line_type_export, ta).x > PackagingLineSpec.size_px(b.line_type_export, tb).x)
	for l in order:
		var want := mini(tier_cap, PackagingLineSpec.max_tier_for_brewhouse(l.line_type_export, bh))
		var got := -1
		for tier in range(want, -1, -1):
			l.apply_upgrade(tier)
			await _frames(2)
			var p2 = _find_spot(l, true)
			if p2 != null:
				l.global_position = p2
				await _frames(1)
				got = tier
				break
		if l in _extra and got < want:
			# An extra line only earns its keep at full tier — drop it if it doesn't fit.
			notes.append("extra %s does not fit at tier %d — left out" % [l.name, want])
			_lines.erase(l)
			_extra.erase(l)
			l.queue_free()
			continue
		if got < 0:
			notes.append("%s does NOT fit on the floor at any tier" % l.name)
		elif got < want:
			notes.append("%s: tier %d (%s) does NOT fit, capped at tier %d (%s)" % [l.name, want,
				PackagingLineSpec.get_tier(l.line_type_export, want)["name"], got,
				PackagingLineSpec.get_tier(l.line_type_export, got)["name"]])
	# Put the fixtures back — at home if that spot is still free, else the nearest free spot.
	var moved: Array = []
	for f in _fixtures:
		var n: Node2D = f.node
		var home: Vector2 = f.home
		if _valid_at(n, home):
			n.global_position = home
			continue
		var p3 = _find_near(n, home)
		if p3 == null:
			notes.append("%s has NO room left on the floor (left out)" % n.name)
		else:
			n.global_position = p3
			moved.append(String(n.name))
	if not moved.is_empty():
		notes.append("moved fixtures out of the way: %s" % ", ".join(moved))
	await _frames(1)
	return {"notes": notes}

func _find_near(node: Node2D, home: Vector2):
	var b: Rect2 = _vmm._floor_bounds
	var r := 20.0
	while r < 1600.0:
		var steps := int(r / 20.0)
		for i in range(-steps, steps + 1):
			for pt in [Vector2(i * 20.0, -r), Vector2(i * 20.0, r), Vector2(-r, i * 20.0), Vector2(r, i * 20.0)]:
				var p: Vector2 = home + pt
				if b.has_point(p) and _valid_at(node, p):
					return p
		r += 20.0
	return null

func _valid_at(node: Node2D, pos: Vector2) -> bool:
	_vmm._moving_vessel = node
	var ok: bool = _vmm._is_placement_valid(pos)
	if ok and not _fm.is_empty():
		var rect: Rect2
		if node.has_method("reserved_rect"):
			var rr: Rect2 = node.reserved_rect()
			rect = Rect2(pos + rr.position, rr.size)
		else:
			var vis = _vmm._find_visual(node)
			var sz: Vector2 = vis.size if vis != null else Vector2(40, 40)
			rect = Rect2(pos - sz * 0.5, sz)
		ok = _rect_on_floor(rect)
	_vmm._moving_vessel = null
	return ok

func _find_spot(node: Node2D, bottom_up: bool = false):
	var b: Rect2 = _vmm._floor_bounds
	var y := b.end.y if bottom_up else b.position.y
	while (y > b.position.y) if bottom_up else (y < b.end.y):
		var x := b.position.x
		while x < b.end.x:
			if _valid_at(node, Vector2(x, y)):
				return Vector2(x, y)
			x += 20.0
		y += -20.0 if bottom_up else 20.0
	return null

# ═════════════════════════════════════════════════════════════════════════════
# Layout search
func _best_layout_for(bh: int, stage: String) -> Dictionary:
	var s: Dictionary = await _search(bh, true)
	var shot: String = ("A_%03dbbl.png" % bh) if stage == "A" else stage
	await _screenshot(shot, "No expansion — %d BBL brewhouse" % bh, bh, s.opt, s.rates, s.notes)
	return {"bh": bh, "best": {"opt": s.opt, "rates": s.rates}, "rates": s.rates, "tried": s.tried,
		"notes": s.notes, "shot": shot, "bounds": _bounds}

## Full search for one brewhouse on the current floor: every packaging tier cap
## (bigger lines eat tank floor) x every legal FV option. Leaves the WINNER laid out.
func _search(bh: int, verbose: bool) -> Dictionary:
	var top := 0
	for l in _base_lines:
		top = maxi(top, PackagingLineSpec.max_tier_for_brewhouse(l.line_type_export, bh))
	# Extra can lines (user rule: you can run several lines at once). Try the number
	# that would lift packaging up to the brewhouse first, then fewer if the floor
	# can't hold them AND the tanks they need.
	var can_t := PackagingLineSpec.max_tier_for_brewhouse(PackagingLineSpec.CAN, bh)
	var one_can := float(PackagingLineSpec.get_tier(PackagingLineSpec.CAN, can_t)["units_per_min"]) \
		* 60.0 * PACK_HOURS * 12.0 / (31.0 * 128.0)
	var base_ideal := 0.0
	for l in _base_lines:
		var tt := PackagingLineSpec.max_tier_for_brewhouse(l.line_type_export, bh)
		base_ideal += float(PackagingLineSpec.get_tier(l.line_type_export, tt)["units_per_min"]) \
			* 60.0 * PACK_HOURS * 12.0 / (31.0 * 128.0)
	var bhr := float(_turns(bh) * bh)
	var need := 0
	if ALLOW_EXTRA and not _lines_in_cellar and bhr > base_ideal:
		need = mini(MAX_EXTRA_LINES, int(ceil((bhr - base_ideal) / one_can - 0.001)))
	var pack_fit := 0.0
	var best := {}
	var tried: Array = []
	for n_extra in range(need, -1, -1):
		_want_extra = n_extra
		# With extra lines only the top tier makes sense; with none, also try smaller lines.
		var lowest: int = top if (n_extra > 0 or _lines_in_cellar) else 0
		for cap_t in range(top, lowest - 1, -1):
			_clear_our_tanks()
			await _frames(2)
			var eq: Dictionary = await _setup_equipment(bh, cap_t)
			if cap_t == top: pack_fit = maxf(pack_fit, _pack_rate_bbl_day())
			var opts: Array = _fv_options(bh)
			var done_cap := false
			for opt in opts:
				var r: Dictionary = await _pack(bh, opt)
				tried.append({"opt": opt, "rates": r, "tier": cap_t, "extra": _extra.size()})
				if verbose:
					_say("  BH %d  lines<=t%d +%d can  %s %d BBL (fill %d, x%d high) + BBT %d -> %.1f bbl/day  [%s]" % [
						bh, cap_t, _extra.size(), opt.form, opt.size, int(opt.fill), opt.levels, opt.bbt, r.cap, r.limit])
				if best.is_empty() or r.cap > best.rates.cap + 0.01 \
						or (absf(r.cap - best.rates.cap) < 0.01 and r.n_fv + r.n_bbt < best.rates.n_fv + best.rates.n_bbt):
					best = {"opt": opt, "rates": r, "tier": cap_t, "extra": n_extra}
			if not best.is_empty() and best.tier == cap_t and best.extra == n_extra \
					and not String(best.rates.limit).contains("floor space"):
				break
		# Hit the brewhouse ceiling — fewer lines can only do worse.
		if not best.is_empty() and best.rates.cap >= bhr - 0.05:
			break
	_want_extra = best.extra
	return await _relayout_best(bh, best, tried, pack_fit)

## Lay the search winner out again (equipment + tanks) so the screenshot shows it.
func _relayout_best(bh: int, best: Dictionary, tried: Array, pack_fit: float) -> Dictionary:
	_clear_our_tanks()
	await _frames(2)
	var eq2: Dictionary = await _setup_equipment(bh, best.tier)
	var r2: Dictionary = await _pack(bh, best.opt)
	var notes: Array = eq2.notes.duplicate()
	if _base_lines.size() > 1:
		notes.append("packaging lines capped at tier %d (%s / %s)" % [best.tier,
			PackagingLineSpec.get_tier(_base_lines[0].line_type_export, _base_lines[0].tier)["name"],
			PackagingLineSpec.get_tier(_base_lines[1].line_type_export, _base_lines[1].tier)["name"]])
	if not _extra.is_empty():
		notes.append("%d EXTRA can line(s) added (%s) — %d lines total" % [_extra.size(),
			PackagingLineSpec.get_tier(PackagingLineSpec.CAN, _extra[0].tier)["name"], _lines.size()])
	return {"opt": best.opt, "rates": r2, "notes": notes, "tried": tried, "tier": best.tier,
		"pack_fit": pack_fit, "extra": _extra.size()}

func _pack(bh: int, opt: Dictionary) -> Dictionary:
	_clear_our_tanks()
	await _frames(2)
	_vmm._floor_bounds = _vmm.brewery_bounds()
	_bounds = _vmm._floor_bounds
	_collect_fixed()
	var target := minf(float(_turns(bh) * bh), _pack_rate_bbl_day())
	var fv_full := false
	var bbt_full := false
	var guard := 0
	while guard < 400:
		guard += 1
		var r := _rates(bh)
		if minf(r.fv, r.bbt) >= target - 0.001:
			break
		var want_fv: bool = r.fv <= r.bbt
		if want_fv and fv_full: want_fv = false
		if not want_fv and bbt_full: want_fv = true
		if fv_full and bbt_full:
			break
		var ok: bool = await _place_one(bh, opt, want_fv)
		if not ok:
			if want_fv: fv_full = true
			else: bbt_full = true
	_finish_stacks()
	await _frames(2)
	return _rates(bh)

func _collect_fixed() -> void:
	_fixed.clear()
	_access_objs.clear()
	var groups := ["vessels", "packaging_lines", "movable_fixtures", "filters", "swing_panels"]
	var seen := {}
	for g in groups:
		for n in get_nodes_in_group(g):
			if not is_instance_valid(n) or seen.has(n): continue
			seen[n] = true
			if n.is_in_group("fermentor_tanks") or n.is_in_group("bright_tanks"): continue
			var r: Rect2 = _vmm._object_floor_rect(n)
			if r.size == Vector2.ZERO: continue
			if not r.intersects(_bounds.grow(200)): continue
			_fixed.append(r)
	var gs = _main.find_child("GrainScale", true, false)
	if gs:
		var r2: Rect2 = _vmm._object_floor_rect(gs)
		if r2.size != Vector2.ZERO: _fixed.append(r2)
	# cold box
	if _sg:
		var cr: Array = _sg.cold_rect
		_fixed.append(Rect2(cr[0], cr[1], cr[2], cr[3]))
	# Things the player must still be able to walk to.
	if _site:
		var fp := BrewhouseLayout.footprint_floor_size(_site.size_bbl)
		_access_objs.append({"name": "brewhouse", "rect": Rect2(_site.global_position - fp * 0.5, fp)})
	for l in _lines:
		if not _lines_in_cellar:
			_access_objs.append({"name": String(l.name), "rect": _vmm._object_floor_rect(l)})
	_build_static_grid()

# ── walk grid ────────────────────────────────────────────────────────────────
func _build_static_grid() -> void:
	GRID = 10.0 if _bounds.get_area() < 2.5e6 else 20.0
	_gw = int(ceil(_bounds.size.x / GRID))
	_gh = int(ceil(_bounds.size.y / GRID))
	_blocked_static = PackedByteArray()
	_blocked_static.resize(_gw * _gh)
	_blocked_static.fill(0)
	for r in _fixed:
		_mark(_blocked_static, r.grow(PLAYER_R))
	# walls: anything inside the bounds that is NOT floor (expansion holes) — the
	# bounds are a union rect, so mask cells whose centre is off every floor piece.
	if not _fm.is_empty():
		for gy in _gh:
			for gx in _gw:
				var wc := _bounds.position + Vector2((gx + 0.5) * GRID, (gy + 0.5) * GRID)
				if not _on_floor(wc) and not (_walk_room and ROOM_INT.has_point(wc)):
					_blocked_static[gy * _gw + gx] = 1

var _floor_pieces: Array = []   # Rect2 floor pieces (expansion); empty = whole bounds

## Raster of the real floor (FM px cells) — built from _floor_pieces so on-floor tests
## stay cheap on a property-sized brewery. Empty = no mask (whole bounds is floor).
const FM := 20.0
var _fm := PackedByteArray()
var _fm_org := Vector2.ZERO
var _fm_w := 0
var _fm_h := 0

func _rebuild_floor_mask() -> void:
	_fm = PackedByteArray()
	if _floor_pieces.is_empty():
		return
	var u: Rect2 = _floor_pieces[0]
	for p in _floor_pieces: u = u.merge(p)
	_fm_org = u.position
	_fm_w = int(ceil(u.size.x / FM))
	_fm_h = int(ceil(u.size.y / FM))
	_fm.resize(_fm_w * _fm_h)
	_fm.fill(0)
	for p in _floor_pieces:
		var x0 := int(floor((p.position.x - _fm_org.x) / FM))
		var y0 := int(floor((p.position.y - _fm_org.y) / FM))
		var x1 := int(ceil((p.end.x - _fm_org.x) / FM))
		var y1 := int(ceil((p.end.y - _fm_org.y) / FM))
		for gy in range(maxi(y0, 0), mini(y1, _fm_h)):
			for gx in range(maxi(x0, 0), mini(x1, _fm_w)):
				var c := _fm_org + Vector2((gx + 0.5) * FM, (gy + 0.5) * FM)
				if p.grow(1.0).has_point(c): _fm[gy * _fm_w + gx] = 1

func _on_floor(p: Vector2) -> bool:
	if _fm.is_empty(): return true
	var gx := int(floor((p.x - _fm_org.x) / FM))
	var gy := int(floor((p.y - _fm_org.y) / FM))
	if gx < 0 or gy < 0 or gx >= _fm_w or gy >= _fm_h: return false
	return _fm[gy * _fm_w + gx] == 1

func _rect_on_floor(r: Rect2) -> bool:
	if _fm.is_empty(): return true
	var x0 := int(floor((r.position.x - _fm_org.x) / FM))
	var y0 := int(floor((r.position.y - _fm_org.y) / FM))
	var x1 := int(ceil((r.end.x - _fm_org.x) / FM))
	var y1 := int(ceil((r.end.y - _fm_org.y) / FM))
	if x0 < 0 or y0 < 0 or x1 > _fm_w or y1 > _fm_h: return false
	for gy in range(y0, y1):
		for gx in range(x0, x1):
			if _fm[gy * _fm_w + gx] == 0: return false
	return true

func _mark(arr: PackedByteArray, r: Rect2) -> void:
	var x0 := clampi(int(floor((r.position.x - _bounds.position.x) / GRID)), 0, _gw)
	var y0 := clampi(int(floor((r.position.y - _bounds.position.y) / GRID)), 0, _gh)
	var x1 := clampi(int(ceil((r.end.x - _bounds.position.x) / GRID)), 0, _gw)
	var y1 := clampi(int(ceil((r.end.y - _bounds.position.y) / GRID)), 0, _gh)
	for gy in range(y0, y1):
		for gx in range(x0, x1):
			arr[gy * _gw + gx] = 1

func _reach(extra: Array) -> PackedByteArray:
	var blk := _blocked_static.duplicate()
	for p in _placed:
		_mark(blk, (p.feet as Rect2).grow(PLAYER_R))
	for r in extra:
		_mark(blk, (r as Rect2).grow(PLAYER_R))
	var seen := PackedByteArray()
	seen.resize(_gw * _gh)
	seen.fill(0)
	# Start: the brewery's south door (x 950..1050), else the nearest free cell to it.
	var start := Vector2(1000, minf(1170.0, _bounds.end.y - 20)) if _start_pt == Vector2.INF else _start_pt
	var sx := clampi(int((start.x - _bounds.position.x) / GRID), 0, _gw - 1)
	var sy := clampi(int((start.y - _bounds.position.y) / GRID), 0, _gh - 1)
	var found := false
	for rad in range(0, 40):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var x := sx + dx
				var y := sy + dy
				if x < 0 or y < 0 or x >= _gw or y >= _gh: continue
				if blk[y * _gw + x] == 0:
					sx = x; sy = y; found = true
					break
			if found: break
		if found: break
	if not found:
		return seen
	var q := PackedInt32Array([sy * _gw + sx])
	seen[sy * _gw + sx] = 1
	var head := 0
	while head < q.size():
		var i: int = q[head]
		head += 1
		var x := i % _gw
		var y := i / _gw
		if x > 0 and seen[i - 1] == 0 and blk[i - 1] == 0: seen[i - 1] = 1; q.append(i - 1)
		if x < _gw - 1 and seen[i + 1] == 0 and blk[i + 1] == 0: seen[i + 1] = 1; q.append(i + 1)
		if y > 0 and seen[i - _gw] == 0 and blk[i - _gw] == 0: seen[i - _gw] = 1; q.append(i - _gw)
		if y < _gh - 1 and seen[i + _gw] == 0 and blk[i + _gw] == 0: seen[i + _gw] = 1; q.append(i + _gw)
	return seen

func _touches_reach(seen: PackedByteArray, r: Rect2) -> bool:
	var x0 := clampi(int(floor((r.position.x - _bounds.position.x) / GRID)), 0, _gw)
	var y0 := clampi(int(floor((r.position.y - _bounds.position.y) / GRID)), 0, _gh)
	var x1 := clampi(int(ceil((r.end.x - _bounds.position.x) / GRID)), 0, _gw)
	var y1 := clampi(int(ceil((r.end.y - _bounds.position.y) / GRID)), 0, _gh)
	for gy in range(y0, y1):
		for gx in range(x0, x1):
			if seen[gy * _gw + gx] == 1:
				return true
	return false

func _all_reachable(seen: PackedByteArray, cand_ring: Rect2, cand_zone: Rect2) -> bool:
	if cand_ring.size != Vector2.ZERO and not _touches_reach(seen, cand_ring): return false
	if cand_zone.size != Vector2.ZERO and not _touches_reach(seen, cand_zone): return false
	for p in _placed:
		if not _touches_reach(seen, (p.feet as Rect2).grow(PLAYER_R + GRID * 1.5)): return false
		if (p.zone as Rect2).size != Vector2.ZERO and not _touches_reach(seen, p.zone): return false
	for a in _access_objs:
		if not _touches_reach(seen, (a.rect as Rect2).grow(PLAYER_R + GRID * 1.5)): return false
	return true

# ── place one tank ───────────────────────────────────────────────────────────
func _place_one(bh: int, opt: Dictionary, is_fv: bool) -> bool:
	var node: Node2D
	_next_id += 1
	if is_fv:
		var dims: Dictionary = VF.horizontal_dims(opt.size) if opt.form == "horizontal" \
			else VF.fermentor_dims(opt.size, opt.form)
		node = VF.create_fermentor(_next_id, float(opt.size), Vector2(-6000, -6000), dims)
	else:
		if opt.bbt < 0: return false
		node = VF.create_bright_tank(_next_id, float(opt.bbt), Vector2(-6000, -6000))
	_brewery.add_child(node)
	await _frames(1)
	var col := node.get_node_or_null("Col") as CollisionShape2D
	var feet_sz := Vector2(50, 50)
	var feet_off := Vector2.ZERO
	if col and col.shape is RectangleShape2D:
		feet_sz = (col.shape as RectangleShape2D).size
		feet_off = col.position
	var dirs: Array = ["south"] if is_fv else ["south", "north", "east", "west"]
	var y := _bounds.position.y
	while y + feet_sz.y <= _bounds.end.y:
		var x := _bounds.position.x
		while x + feet_sz.x <= _bounds.end.x:
			var feet := Rect2(Vector2(x, y), feet_sz)
			if _fast_ok(feet.grow(_vmm.PLACEMENT_MARGIN)):
				var pos: Vector2 = feet.position + feet_sz * 0.5 - feet_off
				for d in dirs:
					var zone := Rect2()
					if not is_fv:
						node.set("front_dir", d)
						var off: Vector2 = _vmm._front_offset_for(node, d)
						var horiz: bool = d == "south" or d == "north"
						var zs: Vector2 = Vector2(_vmm._KEG_ZONE_LONG, _vmm._KEG_ZONE_SHORT) if horiz \
							else Vector2(_vmm._KEG_ZONE_SHORT, _vmm._KEG_ZONE_LONG)
						zone = Rect2(pos + off - zs * 0.5, zs)
						if not _bounds.encloses(zone) or not _fast_ok(zone) or zone.intersects(feet):
							continue
					if not _valid_at(node, pos):
						if d == dirs[0]: _note_reject()
						break
					var seen := _reach([feet])
					if not _all_reachable(seen, feet.grow(PLAYER_R + GRID * 1.5), zone):
						continue
					node.global_position = pos
					_placed.append({"node": node, "kind": "fv" if is_fv else "bbt",
						"size": float(opt.size if is_fv else opt.bbt), "fill": float(opt.fill),
						"levels": int(opt.levels) if is_fv else 1, "feet": feet, "zone": zone,
						"form": String(opt.form) if is_fv else "bbt", "uppers": []})
					return true
			x += GRID
		y += GRID
	node.remove_from_group("fermentor_tanks")
	node.remove_from_group("bright_tanks")
	node.queue_free()
	return false

func _fast_ok(r: Rect2) -> bool:
	if not _bounds.encloses(r.grow(-_vmm.PLACEMENT_MARGIN)) and not _bounds.encloses(r):
		return false
	for f in _fixed:
		if r.intersects(f): return false
	for p in _placed:
		if r.intersects(p.feet) or r.intersects(p.zone): return false
	if not _rect_on_floor(r.grow(-8.0)):
		return false
	return true

var _reject_counts := {}
func _note_reject() -> void:
	var why := String(_vmm._reject_reason)
	var key := why.split(":")[0]
	_reject_counts[key] = int(_reject_counts.get(key, 0)) + 1

## Horizontal FVs stack to the ceiling — spawn the upper tanks now (after packing, so
## their raised Col rects never take part in the floor search).
func _finish_stacks() -> void:
	for p in _placed:
		if p.kind != "fv" or p.form != "horizontal" or p.levels <= 1: continue
		var base = p.node
		var below = base
		for i in range(1, p.levels):
			_next_id += 1
			var u = VF.create_fermentor(_next_id, p.size, base.global_position,
				VF.horizontal_dims(int(p.size)))
			_brewery.add_child(u)
			u.set_stack_below(below)
			below = u
			p.uppers.append(u)
		base.restack_from_base.call_deferred()

# ═════════════════════════════════════════════════════════════════════════════
# Stage B — expansion
func _expansion_stage(sizes: Array, stage_a: Array) -> Array:
	var out: Array = []
	if _sg == null or not _sg.has_method("claim_square"):
		_say("No SiteGrid.claim_square — skipping expansion")
		return out
	var n := _claim_max()
	await _frames(3)
	_apply_expansion_floor()
	await _frames(3)
	_max_claims = (_sg.room_squares.get("brewery", {}) as Dictionary).duplicate(true)
	var fb: Rect2 = _vmm.brewery_bounds()
	_say("MAX FOOTPRINT: %d squares claimed, floor bounds %s" % [n, str(fb)])
	for a in stage_a:
		var bh: int = a.bh
		var r: Dictionary = a.rates
		var target := minf(r.bh, r.pack_ideal)
		if r.cap >= target - 0.01:
			_say("BH %d: floor is not the limit (%s) — no expansion needed" % [bh, r.limit])
			out.append({"bh": bh, "needed": "none", "rates": r, "shot": a.shot, "squares": 0})
			continue
		var res: Dictionary = await _search(bh, false)
		var shot := "B_%03dbbl_max_footprint.png" % bh
		await _screenshot(shot, "Brewery over the WHOLE property (%d squares) — %d BBL brewhouse" % [n, bh],
			bh, res.opt, res.rates, res.notes)
		_say("BH %d on max footprint: %.1f / %.1f bbl/day [%s]" % [bh, res.rates.cap, target, res.rates.limit])
		out.append({"bh": bh, "needed": "whole property, %d packaging lines" % _lines.size(), "rates": res.rates, "shot": shot,
			"squares": n, "opt": res.opt, "notes": res.notes})
	return out

func _best_layout_quiet(bh: int) -> Dictionary:
	return await _search(bh, false)

## The yard the player owns (outside.tscn): grass x60..4060, y-900..1400 — street on
## the west (x<80, no-build) and south (y1400), creek on the east (x4040). The game's
## only claim rules are SiteGrid.can_claim_square (adjacent, not the street, not
## another building's core, interior contiguity), so the brewery may swallow the farm.
const PROPERTY := Rect2(100, -900, 3940, 2300)
## Kept free so the player can still walk in: the bus stop + a 2-square lane from the
## south street to the brewery's front door (outside door_gap x1050..1150).
const KEEP_FREE := [Rect2(60, 500, 80, 100)]   # bus stop (where the player arrives)
const SQUARE_COST := 150.0 + 110.0 + 120.0   # build + cinderblock wall + epoxy floor
var _max_claims: Dictionary = {}

func _claim_max() -> int:
	var total := 0
	_sg.set_block_signals(true)   # each claim would rebuild every wall + floor
	var grew := true
	while grew:
		grew = false
		for cy in range(int(PROPERTY.position.y / 100.0), int(PROPERTY.end.y / 100.0)):
			for cx in range(int(PROPERTY.position.x / 100.0), int(PROPERTY.end.x / 100.0)):
				var c := Vector2i(cx, cy)
				var r: Rect2 = _sg.out_cell_rect(c)
				if not PROPERTY.encloses(r): continue
				var keep := false
				for k in KEEP_FREE:
					if (k as Rect2).intersects(r.grow(-1.0)): keep = true
				if keep: continue
				if _sg.can_claim_square("brewery", c) and _sg.claim_square("brewery", c, "cinderblock", "epoxy"):
					total += 1
					grew = true
	_sg.set_block_signals(false)
	_sg.changed.emit()
	# Corner check: squares east of the room AND south of it map 80 px off their
	# neighbours (interior_rect 1980x1180 vs outside base 2000x1200), so the
	# contiguity rule rejects them.
	var corner := Vector2i(23, 4)
	if not _sg.is_claimed_square("brewery", corner) and _sg.is_claimed_square("brewery", Vector2i(23, 3)) and _sg.is_claimed_square("brewery", Vector2i(22, 4)):
		var a: Rect2 = _sg.interior_cell_rect("brewery", corner)
		var b2: Rect2 = _sg.interior_cell_rect("brewery", Vector2i(23, 3))
		_bugs["corner_claims"] = "The SE corner of the yard (east of the building AND south of it) can never be claimed: ExpansionDefs brewery interior_rect is 1980x1180 but outside_base is 2000x1200, so SiteGrid.interior_cell_rect puts square (23,4) at %s while its neighbour (23,3) is at %s (80 px apart, not 100) and _interior_edge_adjacent rejects it." % [str(a), str(b2)]
	_say("Claimed %d squares over the property ($%d at $%d each)" % [total, int(total * SQUARE_COST), int(SQUARE_COST)])
	return total

## Epoxy floor on expansion squares: the Build-Mode epoxy tool only works INSIDE the
## original room (set_ifloor_surface refuses cells outside it), so a tank can never
## pass _footprint_on_epoxy on an expansion square. The bot TESTS that first, records
## it as a bug, then writes the epoxy straight into SiteGrid so it can keep going.
func _apply_expansion_floor() -> void:
	if _bb and _bb.has_method("_sync_bounds"):
		_bb._sync_bounds()
	_floor_pieces.clear()
	_rebuild_floor_mask()
	var ir: Rect2 = ExpansionDefs.interior_rect("brewery")
	var core := Rect2(20, 20, 1065, 1180)
	_floor_pieces.append(core)
	var cells: Array = _sg.claimed_squares("brewery")
	var bad := 0
	for cell in cells:
		var r: Rect2 = _sg.interior_cell_rect("brewery", cell)
		_floor_pieces.append(r)
		if not _vmm._footprint_on_epoxy(_sg, r.grow(-4.0)):
			bad += 1
	if bad > 0:
		_bugs["expansion_epoxy"] = "Expansion squares bought with EPOXY floor never count as epoxy for tanks: " \
			+ "VesselMoveManager._footprint_on_epoxy reads SiteGrid.ifloor_is_epoxy, which only knows " \
			+ "cells inside the original room (set_ifloor_surface rejects anything outside). %d squares " % bad \
			+ "were rejected by the tank epoxy check (tanks cannot stand there)."
	_rebuild_floor_mask()
	if _bb and _bb.has_method("_sync_bounds"):
		_bb._sync_bounds()
	_say("Floor bounds now %s (%d expansion squares)" % [str(_vmm.brewery_bounds()), cells.size()])

# ═════════════════════════════════════════════════════════════════════════════
# Stage C — outdoor tank farm (roof tanks, cones hang into a walk-under cellar)
# with BOTH packaging lines moved under the roof tanks. The game can't move a
# line into the cellar yet — this stage models that rule (user design).
const FARM_SIZES := [250, 500, 1000]   # CellarSlots.SIZES
const FARM_MIN_BH := 100               # TankFarm.MIN_BREWHOUSE_BBL

func _stage_c(sizes: Array) -> Array:
	var out: Array = []
	var bhs: Array = sizes.filter(func(b): return int(b) >= FARM_MIN_BH)
	if bhs.is_empty():
		return out
	# 1) Brewery floor with the lines gone (they live in the cellar now).
	_lines_in_cellar = true
	# Two variants: the brewery as Stage B left it (expanded), then the ORIGINAL
	# floor (expansion squares un-claimed) — the farm tanks replace the expansion.
	var variants: Array = ["original"]   # Stage B already covers the max-footprint brewery
	for variant in variants:
		if variant == "original" and _sg != null and _sg.claimed_squares("brewery").size() > 0:
			_sg.room_squares["brewery"] = {}
			_sg.changed.emit()
			await _frames(3)
			if _bb and _bb.has_method("_sync_bounds"):
				_bb._sync_bounds()
			_vmm.brewery_bounds_override = Rect2()
			_floor_pieces.clear()
			_rebuild_floor_mask()
			await _frames(2)
		for bh in bhs:
			var s: Dictionary = await _search(bh, false)
			var shot := "C_%03dbbl_%s_brewery.png" % [bh, variant]
			await _screenshot(shot, "Brewery (%s floor), packaging moved under the tank farm — %d BBL" % [variant, bh],
				bh, s.opt, s.rates, s.notes)
			out.append({"bh": bh, "variant": variant, "indoor": s.rates, "opt": s.opt, "notes": s.notes, "shot_brewery": shot})
			_say("BH %d %s floor (lines in cellar): FV %.0f / BBT %.0f bbl/day" % [bh, variant, s.rates.fv, s.rates.bbt])
	# 2) The cellar: carry copies of the two real lines over.
	var dups: Array = []
	for l in _lines:
		var d: Node2D = l.duplicate()
		dups.append(d)
	_clear_our_tanks()
	_walk_room = false
	change_scene_to_file("res://scenes/tank_farm_cellar.tscn")
	await _frames(20)
	_main = current_scene
	_world = _main.get_node("World") as Node2D
	_brewery = null
	_placed.clear()
	_fixed.clear()
	_access_objs.clear()
	_floor_pieces.clear()
	_rebuild_floor_mask()
	_setup_view()
	var ci: Node = _main.find_child("CellarInterior", true, false)
	for d in dups:
		d.global_position = Vector2(-9000, -9000)
		_world.add_child(d)
	await _frames(5)
	var CS = load("res://scripts/brewing/cellar_slots.gd")
	var farm_order: Array = out.duplicate()
	farm_order.sort_custom(func(a, b): return int(a.bh) < int(b.bh))   # lines only ever upgrade
	for o in farm_order:
		await _farm_for(o, ci, CS, dups)
	return out

func _farm_fv_fill(bh: int, size: int) -> float:
	var k := int(floor(float(size) / float(bh) + 0.0001))
	if k < 1 or k > _turns(bh) or float(k * bh) / float(size) < MIN_FILL:
		return 0.0
	return float(k * bh)

func _farm_for(o: Dictionary, ci: Node, CS, dups: Array) -> void:
	var bh: int = o.bh
	var ind: Dictionary = o.indoor
	var upm := 0.0
	for d in dups:
		var t := PackagingLineSpec.max_tier_for_brewhouse(d.line_type_export, bh)
		d.apply_upgrade(t)
		upm += float(PackagingLineSpec.get_tier(d.line_type_export, t)["units_per_min"])
	await _frames(2)
	var pack := upm * 60.0 * PACK_HOURS * 12.0 / (31.0 * 128.0)
	var bhr := float(_turns(bh) * bh)
	var target := minf(bhr, pack)
	# Biggest legal farm FV (whole same-day batches), BBT that holds one FV transfer.
	var fv_size := 0
	var fill := 0.0
	for s in FARM_SIZES:
		var f := _farm_fv_fill(bh, s)
		if f > 0.0:
			fv_size = s
			fill = f
	var bbt_size := 0
	for s in FARM_SIZES:
		if float(s) >= fill and bbt_size == 0:
			bbt_size = s
	var fv_def := maxf(0.0, target - ind.fv)
	var bbt_def := maxf(0.0, target - ind.bbt)
	var n_fv := int(ceil(fv_def * FV_CYCLE_DAYS / fill - 0.0001)) if fill > 0.0 else 0
	var n_bbt := int(ceil(bbt_def * BBT_CYCLE_DAYS / fill - 0.0001)) if fill > 0.0 else 0
	var need_slots := n_fv + n_bbt
	# Smallest module block that fits BOTH lines with a walkway from the brewery door.
	var best_mods: Array = []
	var line_pos: Array = []
	for area in range(1, 25):
		for w in range(1, area + 1):
			if area % w != 0: continue
			var h := area / w
			var mods: Array = []
			for y in h:
				for x in w:
					mods.append(Vector2i(x, y))
			var lp: Array = _cellar_lines_fit(mods, dups)
			if not lp.is_empty():
				best_mods = mods
				line_pos = lp
				break
		if not best_mods.is_empty(): break
	var notes: Array = []
	if best_mods.is_empty():
		notes.append("lines do NOT fit in any cellar up to 24 modules")
		return
	var line_mods := best_mods.size()
	# More modules (extra rows south) if the tanks need more slots.
	var w0: int = 0
	var h0: int = 0
	for m in best_mods:
		w0 = maxi(w0, m.x + 1)
		h0 = maxi(h0, m.y + 1)
	while best_mods.size() * 6 < need_slots:
		for x in w0:
			best_mods.append(Vector2i(x, h0))
		h0 += 1
	# Fill the slots.
	CS.types.clear()
	CS.sizes.clear()
	CS.ids.clear()
	var slots: Array = []
	for m in best_mods:
		for i in 6:
			slots.append([m, i])
	# BBTs get the slots whose keg pallet zone (welded ~100 px south of the tank)
	# stays clear of the lines; FVs take what is left (their cones just hang).
	var line_rects: Array = []
	for i in dups.size():
		var lr: Rect2 = dups[i].reserved_rect()
		line_rects.append(Rect2(line_pos[i] + lr.position, lr.size))
	var clear_slots: Array = []
	var other_slots: Array = []
	for sl in slots:
		var cp: Vector2 = CellarLayout.cone_positions(sl[0])[sl[1]]
		var zone := Rect2(cp + Vector2(-70, 40), Vector2(140, 130))
		var hit := false
		for lr2 in line_rects:
			if zone.intersects(lr2): hit = true
		(other_slots if hit else clear_slots).append(sl)
	for i in n_bbt:
		var sl2: Array = clear_slots.pop_front() if not clear_slots.is_empty() else other_slots.pop_front()
		CS.buy(sl2[0], sl2[1], "bbt", bbt_size)
	var rest: Array = clear_slots + other_slots
	for i in n_fv:
		var sl3: Array = rest.pop_front()
		CS.buy(sl3[0], sl3[1], "fv", fv_size)
	for n in _main.find_children("*", "", true, false):
		if _is_kps(n): n.queue_free()
	var typed: Array[Vector2i] = []
	for m in best_mods: typed.append(m)
	ci.modules = typed
	ci.door_module = Vector2i(0, 0)
	ci.rebuild()
	await _frames(4)
	for i in dups.size():
		(dups[i] as Node2D).global_position = line_pos[i]
	await _frames(3)
	# Copied lines carry the original's pad markers too — hide anything outside the footprint.
	for i in dups.size():
		var fr: Rect2 = dups[i].reserved_rect()
		fr = Rect2(line_pos[i] + fr.position, fr.size).grow(12.0)
		for c in dups[i].find_children("*", "", true, false):
			var gp = null
			if c is Node2D: gp = (c as Node2D).global_position
			elif c is Control: gp = (c as Control).get_global_rect().get_center()
			if gp != null and not fr.has_point(gp) and c.get("visible") != null:
				c.set("visible", false)
	# Rates
	var farm_fv := float(n_fv) * fill / FV_CYCLE_DAYS
	var farm_bbt := float(n_bbt) * fill / BBT_CYCLE_DAYS
	var fv_tot: float = ind.fv + farm_fv
	var bbt_tot: float = ind.bbt + farm_bbt
	var cap := minf(target, minf(fv_tot, bbt_tot))
	var lim := "packaging (top-tier lines)" if pack < bhr else "brewhouse"
	var r := {"bh": bhr, "pack": pack, "fv": fv_tot, "bbt": bbt_tot, "cap": cap, "limit": lim}
	# Overlay: cellar bounds, lines, tank labels.
	_bounds = CellarLayout.bounds(best_mods)
	_placed.clear()
	_fixed.clear()
	_access_objs.clear()
	for i in dups.size():
		var rr: Rect2 = dups[i].reserved_rect()
		var nm := "Bottler" if dups[i].line_type_export == PackagingLineSpec.BOTTLE else "Can line"
		var tier_name: String = PackagingLineSpec.get_tier(dups[i].line_type_export, dups[i].tier)["name"]
		_access_objs.append({"name": "%s — %s" % [nm, tier_name], "rect": Rect2(line_pos[i] + rr.position, rr.size)})
	_labels.clear()
	for m in best_mods:
		var ps: Array = CellarLayout.cone_positions(m)
		for i in 6:
			var t := String(CS.get_type(m, i))
			if t == "fv":
				_labels.append([ps[i], "FV %d" % fv_size, Color(0.3, 1.0, 0.4)])
			elif t == "bbt":
				_labels.append([ps[i], "BBT %d" % bbt_size, Color(0.35, 0.7, 1.0)])
	var shot := "C_%03dbbl_%s_cellar.png" % [bh, o.variant]
	var txt := "Tank-farm cellar under the roof tanks — %d BBL brewhouse, %s brewery floor\n" % [bh, o.variant] \
		+ "%d modules (%d for the lines) | farm: %d x FV %d (fill %d) + %d x BBT %d | indoor FVs %d, BBTs %d\n" % [
			best_mods.size(), line_mods, n_fv, fv_size, int(fill), n_bbt, bbt_size, ind.n_fv, ind.n_bbt] \
		+ "Brewhouse %.0f | FVs %.0f | BBTs %.0f | Packaging %.0f   bbl/day\n" % [bhr, fv_tot, bbt_tot, pack] \
		+ "CAPACITY %.0f bbl/day = %.0f bbl/week   limit: %s" % [cap, cap * 7.0, lim]
	await _shot(shot, txt)
	_labels.clear()
	o["farm"] = {"modules": best_mods.size(), "line_modules": line_mods, "n_fv": n_fv, "fv_size": fv_size,
		"fill": fill, "n_bbt": n_bbt, "bbt_size": bbt_size, "rates": r, "shot": shot, "notes": notes}
	_say("BH %d (%s floor) tank farm: %d modules, %d FV %d + %d BBT %d -> %.0f bbl/day [%s]" % [
		bh, o.variant, best_mods.size(), n_fv, fv_size, n_bbt, bbt_size, cap, lim])

## Try to lay both lines inside a cellar of these modules: inside the walls, clear
## of the brewery door, not overlapping, each reachable from the door. Returns the
## line positions, or [] if they don't fit. Cones hang overhead — not obstacles.
func _cellar_lines_fit(mods: Array, dups: Array) -> Array:
	var b: Rect2 = CellarLayout.bounds(mods).grow(-12.0)
	var r0: Rect2 = CellarLayout.module_rect(Vector2i(0, 0))
	var door := Rect2(r0.get_center().x - 90.0, r0.position.y, 180.0, 70.0)   # north door to the brewery
	var order: Array = range(dups.size())
	order.sort_custom(func(a, c): return dups[a].reserved_rect().size.x > dups[c].reserved_rect().size.x)
	var placed_r: Array = []
	var pos: Array = []
	pos.resize(dups.size())
	_bounds = b
	_floor_pieces = mods.map(func(m): return CellarLayout.module_rect(m))
	_rebuild_floor_mask()
	_start_pt = Vector2(r0.get_center().x, r0.position.y + 30.0)
	_placed.clear()
	_access_objs.clear()
	for idx in order:
		var rr: Rect2 = dups[idx].reserved_rect()
		var found := false
		var y := b.position.y - rr.position.y
		while not found and y + rr.end.y <= b.end.y:
			var x := b.position.x - rr.position.x
			while x + rr.end.x <= b.end.x:
				var cand := Rect2(Vector2(x, y) + rr.position, rr.size)
				var ok := not cand.intersects(door)
				for pr in placed_r:
					if ok and cand.grow(6.0).intersects(pr): ok = false
				if ok:
					_fixed = placed_r.duplicate()
					_fixed.append(cand)
					_build_static_grid()
					var seen := _reach([])
					var all_ok := true
					for fr in _fixed:
						if not _touches_reach(seen, (fr as Rect2).grow(PLAYER_R + GRID * 1.5)):
							all_ok = false
					if all_ok:
						placed_r.append(cand)
						pos[idx] = Vector2(x, y)
						found = true
						break
				x += 20.0
			y += 20.0
		if not found:
			_start_pt = Vector2.INF
			_floor_pieces.clear()
			_rebuild_floor_mask()
			return []
	_start_pt = Vector2.INF
	_floor_pieces.clear()
	_rebuild_floor_mask()
	return pos

# ═════════════════════════════════════════════════════════════════════════════
# Outside view of the max footprint: what the brewery swallowed.
var _outside_info: Dictionary = {}

func _outside_shot() -> void:
	_sg.room_squares["brewery"] = _max_claims.duplicate(true)
	_sg.changed.emit()
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(30)
	_main = current_scene
	_world = _main.get_node("World") as Node2D
	_brewery = null
	_placed.clear()
	_access_objs.clear()
	_labels.clear()
	_floor_pieces.clear()
	_rebuild_floor_mask()
	_setup_view()
	var cells: Array = _sg.claimed_squares("brewery")
	_fixed.clear()
	for c in cells:
		_fixed.append(_sg.out_cell_rect(c))
	# Outdoor things now under the brewery.
	var covered: Array = []
	for n in _world.get_children():
		var p = null
		if n is Control: p = (n as Control).get_global_rect().get_center()
		elif n is Node2D:
			p = (n as Node2D).global_position
			for ch in n.get_children():
				if ch is ColorRect:   # e.g. Farm's FarmFloor — the plot, not the node origin
					p = (ch as ColorRect).get_global_rect().get_center()
					break
		if p == null: continue
		for r in _fixed:
			if (r as Rect2).has_point(p):
				var nm := String(n.name)
				if not (nm in ["Grass", "Player", "WatershedView", "WatershedEditor", "Building"]):
					covered.append(nm)
				break
	_outside_info = {"squares": cells.size(), "covered": covered}
	var roof := Rect2(300, -800, 2000, 1200)
	_access_objs.append({"name": "original brewery", "rect": roof})
	_bounds = PROPERTY.merge(roof)
	var txt := "Max brewery footprint — outside view\n" \
		+ "%d extra squares (orange) over the yard + farm   build cost ~$%d\n" % [cells.size(), int(cells.size() * SQUARE_COST)] \
		+ "Left free: the bus stop only (the front door ends up inside the brewery)\n" \
		+ "Covered: %s" % (", ".join(covered) if not covered.is_empty() else "nothing")
	await _shot("B_max_footprint_outside.png", txt)
	_say("outside: covered %s" % str(covered))

# ═════════════════════════════════════════════════════════════════════════════
# Screenshots + report
func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var cam := _drawer.get_viewport().get_camera_2d()
	var s: float = 1.0 / (cam.zoom.x if cam else 1.0)
	var fs := int(clampf(12.0 * s, 10.0, 64.0))
	_drawer.draw_rect(_bounds, Color(1, 1, 1, 0.9), false, 2.0 * s)
	for f in _fixed:
		_drawer.draw_rect(f, Color(1.0, 0.55, 0.1, 0.25), true)
	for a in _access_objs:
		_drawer.draw_rect(a.rect, Color(1.0, 0.55, 0.1, 0.9), false, 2.0 * s)
		_drawer.draw_string(font, (a.rect as Rect2).position + Vector2(2, fs), a.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.8, 0.4))
	for p in _placed:
		var col := Color(0.3, 1.0, 0.4) if p.kind == "fv" else Color(0.35, 0.7, 1.0)
		_drawer.draw_rect(p.feet, Color(col, 0.35), true)
		_drawer.draw_rect(p.feet, col, false, 2.0 * s)
		if (p.zone as Rect2).size != Vector2.ZERO:
			_drawer.draw_rect(p.zone, Color(1, 0.9, 0.2, 0.25), true)
			_drawer.draw_rect(p.zone, Color(1, 0.9, 0.2), false, 1.5 * s)
		var txt := "%s %d" % ["FV" if p.kind == "fv" else "BBT", int(p.size)]
		if p.levels > 1: txt += " x%d" % p.levels
		_drawer.draw_string(font, (p.feet as Rect2).get_center() + Vector2(-fs * 1.4, fs * 0.4), txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))
	for lb in _labels:
		var c: Color = lb[2]
		_drawer.draw_circle(lb[0], 8.0 * s, c)
		_drawer.draw_string(font, (lb[0] as Vector2) + Vector2(-fs * 2.0, fs * 1.6), String(lb[1]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)

func _screenshot(file: String, title: String, bh: int, opt: Dictionary, r: Dictionary, notes: Array) -> void:
	var txt := "%s\nFV: %d x %s %d BBL (fill %d = %d batch%s%s)   BBT: %d x %d BBL\n" % [
		title, r.n_fv, opt.form, opt.size, int(opt.fill), opt.batches, "" if opt.batches == 1 else "es",
		(", stacked x%d" % opt.levels) if opt.levels > 1 else "", r.n_bbt, opt.bbt] \
		+ "Brewhouse %.0f | FVs %.0f | BBTs %.0f | Packaging %.0f (%d lines)   bbl/day\n" % [r.bh, r.fv, r.bbt, r.pack, _lines.size()] \
		+ "CAPACITY %.0f bbl/day = %.0f bbl/week   limit: %s" % [r.cap, r.cap * 7.0, r.limit]
	await _shot(file, txt)

func _shot(file: String, txt: String) -> void:
	var view := _bounds.grow(40)
	var cam := Camera2D.new()
	_world.add_child(cam)
	var vs := root.get_visible_rect().size
	var z := minf((vs.x) / view.size.x, (vs.y - 150.0) / view.size.y) * 0.97
	cam.zoom = Vector2(z, z)
	cam.global_position = view.get_center() - Vector2(0, 75.0 / z)
	cam.make_current()
	_hud_label.text = txt
	_drawer.queue_redraw()
	await _frames(8)
	var img := root.get_texture().get_image()
	img.save_png(OUT_DIR + file)
	_say("shot " + file)
	cam.queue_free()
	await _frames(1)

func _write_report(a: Array, b: Array, c: Array = []) -> void:
	var md := PackedStringArray()
	md.append("# Capacity Bot report")
	md.append("")
	md.append("Generated %s by `tools/capacity_bot.gd`." % Time.get_datetime_string_from_system())
	md.append("")
	md.append("**Assumptions** (no hard rule in the game yet): brewhouse turns/day = vessel count; FV cycle %.0f days (10-day ale + 1 day CIP); BBT cycle %.0f days; packaging runs %.0f h/day on both lines; an FV is filled with whole same-day batches to >= %d %%; horizontals stack to the %.0f ft ceiling. Placement uses the game's own VesselMoveManager rule + a walk-access rule (every tank / brewhouse / line reachable, BBT keg zones clear)." % [
		FV_CYCLE_DAYS, BBT_CYCLE_DAYS, PACK_HOURS, int(MIN_FILL * 100), CEILING_FT])
	md.append("")
	md.append("## Stage A — no expansion")
	md.append("")
	md.append("| Brewhouse | Best FV | FVs | BBTs | BH | FV | BBT | Pack | **Capacity bbl/day** | bbl/week | Limit |")
	md.append("|---|---|---|---|---|---|---|---|---|---|---|")
	for x in a:
		var o: Dictionary = x.best.opt
		var r: Dictionary = x.rates
		md.append("| %d BBL | %s %d (x%d) | %d | %d x %d | %.0f | %.0f | %.0f | %.0f | **%.0f** | %.0f | %s |" % [
			x.bh, o.form, o.size, o.levels, r.n_fv, r.n_bbt, o.bbt, r.bh, r.fv, r.bbt, r.pack, r.cap, r.cap * 7.0, r.limit])
	md.append("")
	for x in a:
		md.append("### %d BBL brewhouse  ![](%s)" % [x.bh, x.shot])
		for n in x.notes: md.append("- %s" % n)
		md.append("")
		md.append("| FV option | capacity bbl/day | limit |")
		md.append("|---|---|---|")
		for t in x.tried:
			md.append("| %s %d (fill %d, x%d) + BBT %d | %.1f | %s |" % [t.opt.form, t.opt.size, int(t.opt.fill), t.opt.levels, t.opt.bbt, t.rates.cap, t.rates.limit])
		md.append("")
	if not b.is_empty():
		md.append("## Stage B — brewery over the whole property")
		md.append("")
		md.append("Every yard + farm square the game lets the brewery claim (SiteGrid.can_claim_square), leaving only the bus stop free, so the front door ends up inside the brewery (the game has no rule for entrances yet). ![](B_max_footprint_outside.png)")
		if not _outside_info.is_empty():
			md.append("")
			md.append("- %d squares, build cost about $%d" % [_outside_info.squares, int(_outside_info.squares * SQUARE_COST)])
			md.append("- Outdoor things the brewery now sits on: %s" % ", ".join(_outside_info.covered))
		md.append("")
		md.append("| Brewhouse | Expansion needed | Squares | Capacity bbl/day | bbl/week | Limit | Shot |")
		md.append("|---|---|---|---|---|---|---|")
		for x in b:
			md.append("| %d BBL | %s | %d | %.0f | %.0f | %s | %s |" % [x.bh, x.needed, x.squares, x.rates.cap, x.rates.cap * 7.0, x.rates.limit, x.shot])
		md.append("")
	if not c.is_empty():
		md.append("## Stage C — outdoor tank farm, packaging lines under the roof tanks")
		md.append("")
		md.append("Both lines at the top tier the brewhouse allows, moved into the tank-farm cellar (cones hang overhead, no collision). The game cannot move a line into the cellar yet; this stage models that rule. Run twice: on the Stage B expanded brewery, and on the ORIGINAL floor (expansion un-claimed) where the farm tanks replace the expansion.")
		md.append("")
		md.append("| Brewhouse | Brewery floor | Cellar modules (for lines) | Farm FVs | Farm BBTs | Indoor FVs / BBTs | FV | BBT | Pack | **Capacity bbl/day** | bbl/week | Limit | Shots |")
		md.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
		for x in c:
			if not x.has("farm"): continue
			var fm: Dictionary = x.farm
			var rr: Dictionary = fm.rates
			md.append("| %d BBL | %s | %d (%d) | %d x %d | %d x %d | %d / %d | %.0f | %.0f | %.0f | **%.0f** | %.0f | %s | %s, %s |" % [x.bh, x.variant, fm.modules, fm.line_modules, fm.n_fv, fm.fv_size, fm.n_bbt, fm.bbt_size, x.indoor.n_fv, x.indoor.n_bbt, rr.fv, rr.bbt, rr.pack, rr.cap, rr.cap * 7.0, rr.limit, x.shot_brewery, fm.shot])
		md.append("")
	if not _bugs.is_empty():
		md.append("## Bugs found")
		for k in _bugs: md.append("- **%s**: %s" % [k, _bugs[k]])
		md.append("")
	md.append("## Placement rejects (game rule, first facing)")
	for k in _reject_counts: md.append("- %s: %d" % [k, _reject_counts[k]])
	md.append("")
	md.append("## Log")
	md.append("```")
	md.append_array(_log)
	md.append("```")
	var f := FileAccess.open(OUT_DIR + "capacity_report.md", FileAccess.WRITE)
	f.store_string("\n".join(md))
	f.close()
