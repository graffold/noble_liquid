# nh_route_driver.gd — DRIVE today's Heights 2.0 daily delivery route (heights2.tscn, also New Heights).
#
# Today's stops come from DeliveryRoutes (its NH_ACCOUNTS daily schedule: every
# weekday a few shops / restaurants, the best customers twice a week). Load the pallet
# at the car in the brewery parking lot first (beer leaves the cold room, then plan the
# route on the map), then drive here — the pallet rides on the van and each stop's
# beer comes off it (user 12-13: reuse the old pallet + route map). Then: every loaded stop gets a
# gold beacon at its curb, an arrow over the van points at the nearest one, and
# pulling up + stopping inside a beacon drops the order off (paid on the spot).
# Added by heights2.gd and new_heights.gd (`nh` = that scene: data.stops, _van, _ground_y).
extends Node

const DRD := preload("res://scripts/logistics/delivery_route_driver.gd")
const DoneCard := preload("res://scripts/ui/deliveries_done_card.gd")
const DROP_RADIUS: float = 9.0        # metres from the curb point
const STOP_SPEED: float = 3.0         # m/s — basically stopped
const UNLOAD_MINUTES: float = 15.0    # game time per drop-off (dolly + paperwork + chat)
const BEAM_H: float = 34.0
const COL_LOADED := Color(1.0, 0.78, 0.25)
const COL_PENDING := Color(0.6, 0.6, 0.65)
const COL_DONE := Color(0.35, 0.9, 0.45)

var nh: Node = null                   # new_heights.gd (data, _van, _ground_y)
var _curbs: Dictionary = {}           # stop name -> Vector3 drop-off point
var _beams: Dictionary = {}           # stop name -> MeshInstance3D beam
var _labels: Dictionary = {}          # stop name -> Label3D
var _arrow: Node3D = null
var _hud: Label = null
var _flash: String = ""
var _flash_t: float = 0.0
var _blocked: Dictionary = {}       # stop name -> true while parked there and the drop failed (no beer on board)
# the car's real load (packed at the car door): PalletStack per slot + loose pieces in the cab
var pallets: Array = []
var loose: Dictionary = {}
var _brand_map: Dictionary = {}

func _dr():
	return get_node_or_null("/root/DeliveryRoutes")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var dr = _dr()
	if dr and dr.has_method("ensure_nh_today"):
		dr.ensure_nh_today()
	for s in nh.data.get("stops", []):
		var p := Vector2(s["pos"][0], s["pos"][1])
		var o := Vector2(s["out"][0], s["out"][1])
		var at := p + o * 7.0                     # out on the street in front of the door
		_curbs[str(s["name"])] = Vector3(at.x, nh._ground_y(at.x, at.y), at.y)
	_build_markers()
	_build_arrow()
	if dr and not (dr.van_pallets as Array).is_empty():
		for d in dr.van_pallets:
			var ps := PalletStack.new()
			ps.from_dict(d)
			pallets.append(ps)
		loose = (dr.van_loose as Dictionary).duplicate(true)
		_apply_cargo.call_deferred()
	_build_hud()
	if dr and dr.has_signal("nh_message") and not dr.nh_message.is_connected(_on_nh_message):
		dr.nh_message.connect(_on_nh_message)
	if dr:
		var open: Array = today_stops().filter(func(s): return s["status"] in ["pending", "loaded"])
		var unloaded: int = open.filter(func(s): return s["status"] == "pending").size()
		if open.is_empty() and today_stops().is_empty():
			_say("No Heights deliveries today — %s is the day off." % DeliveryRoutes.DAY_NAMES[dr._today()], 6.0)
		elif unloaded > 0:
			_say("%d stop(s) aren't loaded yet — go back to the car in the brewery parking lot: Load the pallet + plan the route." % unloaded, 8.0)
		else:
			_say("Today's route: %d stop(s). Follow the arrow, pull up at the gold beacon and stop." % open.size(), 6.0)

## Today's New Heights stops (any status), in schedule order.
func today_stops() -> Array:
	var dr = _dr()
	if dr == null:
		return []
	return dr.todays_stops().filter(func(s): return DeliveryRoutes.is_nh(s))

func _stop_index(nm: String) -> int:
	var dr = _dr()
	var d: int = dr._today()
	for i in dr.stops.size():
		var s: Dictionary = dr.stops[i]
		if DeliveryRoutes.is_nh(s) and s["name"] == nm and int(s["day"]) == d and s["status"] == "loaded":
			return i
	return -1

# ── markers ──────────────────────────────────────────────────────────────────
func _build_markers() -> void:
	for s in today_stops():
		var nm: String = str(s["name"])
		if not _curbs.has(nm):
			continue
		var at: Vector3 = _curbs[nm]
		var beam := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 2.2
		cyl.bottom_radius = 2.2
		cyl.height = BEAM_H
		cyl.cap_top = false
		cyl.cap_bottom = false
		beam.mesh = cyl
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.position = at + Vector3(0, BEAM_H * 0.5, 0)
		add_child(beam)
		_beams[nm] = beam
		var ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = DROP_RADIUS - 0.6
		tor.outer_radius = DROP_RADIUS
		ring.mesh = tor
		ring.position = at + Vector3(0, 0.15, 0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.set_meta("ring", ring)
		add_child(ring)
		var l := Label3D.new()
		l.font_size = 72
		l.pixel_size = 0.022
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.outline_size = 14
		l.outline_modulate = Color(0, 0, 0, 0.9)
		l.position = at + Vector3(0, 13.0, 0)
		l.visibility_range_end = 900.0
		add_child(l)
		_labels[nm] = l
	_refresh_markers()

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c.r, c.g, c.b, 0.33)
	return m

func _refresh_markers() -> void:
	for s in today_stops():
		var nm: String = str(s["name"])
		if not _beams.has(nm):
			continue
		var c: Color = COL_DONE if s["status"] == "delivered" else (COL_LOADED if s["status"] == "loaded" else COL_PENDING)
		var beam: MeshInstance3D = _beams[nm]
		beam.material_override = _mat(c)
		beam.visible = s["status"] != "missed"
		var ring: MeshInstance3D = beam.get_meta("ring")
		var rm := _mat(c)
		rm.albedo_color.a = 0.8
		ring.material_override = rm
		ring.visible = s["status"] == "loaded"
		var l: Label3D = _labels[nm]
		l.modulate = c.lightened(0.2)
		l.text = "%s%s\n%s" % ["✔ " if s["status"] == "delivered" else "", nm, _order_text(s)]

static func _order_text(s: Dictionary) -> String:
	var items: Array = []
	if int(s["cases"]) > 0:
		var pk: String = {"can": " of cans", "bottle": " of bottles"}.get(str(s.get("pkg", "")), "")
		items.append("%d case%s%s" % [int(s["cases"]), "" if int(s["cases"]) == 1 else "s", pk])
	var bbl: float = float(s["bbl"])
	if bbl >= 0.45:
		items.append("%d half-barrel%s" % [int(round(bbl / 0.5)), "" if bbl < 0.9 else "s"])
	elif bbl > 0.05:
		items.append("1 sixtel")
	return "%s · %s" % [" + ".join(items), s["beer"]]

# ── arrow over the van ───────────────────────────────────────────────────────
func _build_arrow() -> void:
	_arrow = Node3D.new()
	add_child(_arrow)
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.9
	cm.height = 2.4
	cone.mesh = cm
	cone.rotation.x = -PI * 0.5           # +Y tip → -Z (look_at's forward)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = COL_LOADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.8
	cone.material_override = m
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arrow.add_child(cone)
	_arrow.visible = false

## The nearest loaded stop to `from` (or {}).
func _next_stop(from: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for s in today_stops():
		if s["status"] != "loaded" or not _curbs.has(s["name"]):
			continue
		var d: float = from.distance_to(_curbs[s["name"]])
		if d < best_d:
			best_d = d
			best = s
	return best

# ── HUD ──────────────────────────────────────────────────────────────────────
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hud = Label.new()
	_hud.anchor_left = 1.0
	_hud.anchor_right = 1.0
	_hud.offset_left = -470
	_hud.offset_right = -18
	_hud.offset_top = 18
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud.add_theme_font_size_override("font_size", 17)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud)

func _say(text: String, secs: float = 4.0) -> void:
	_flash = text
	_flash_t = secs

## A new Heights account opened (DeliveryRoutes.check_nh_unlocks) — show the message.
func _on_nh_message(text: String) -> void:
	_say(text, 10.0)

func _hud_text(van_pos: Vector3, nxt: Dictionary) -> String:
	var dr = _dr()
	var lines: Array = ["🚚 HEIGHTS DELIVERY ROUTE — %s" % DeliveryRoutes.DAY_NAMES[dr._today()] if dr else "🚚 HEIGHTS DELIVERY ROUTE"]
	var stops: Array = today_stops()
	if stops.is_empty():
		lines.append("No stops today.")
	for s in stops:
		var mark: String = {"delivered": "✔", "loaded": "▶" if s == nxt else "•", "pending": "○ (not loaded)",
			"missed": "✖"}.get(str(s["status"]), "•")
		var dist: String = ""
		if s["status"] == "loaded" and _curbs.has(s["name"]):
			dist = "  %d m" % int(van_pos.distance_to(_curbs[s["name"]]))
		lines.append("%s %s — %s%s" % [mark, s["name"], _order_text(s), dist])
	if dr:
		lines.append("Truck: " + dr.truck_summary())
	if _flash_t > 0.0 and _flash != "":
		lines.append("")
		lines.append(_flash)
	return "\n".join(lines)

# ── drop-offs ────────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	var van = nh.get("_van") if nh else null
	if van == null or not is_instance_valid(van):
		return
	_flash_t = maxf(0.0, _flash_t - delta)
	var vpos: Vector3 = (van as Node3D).global_position
	var nxt: Dictionary = _next_stop(vpos)
	if not nxt.is_empty():
		var target: Vector3 = _curbs[nxt["name"]]
		_arrow.visible = true
		_arrow.global_position = vpos + Vector3(0, 4.6, 0)
		var flat := Vector3(target.x, _arrow.global_position.y, target.z)
		if flat.distance_to(_arrow.global_position) > 0.5:
			_arrow.look_at(flat, Vector3.UP)
	else:
		_arrow.visible = false
	var vel: Vector3 = van.get("velocity") if van.get("velocity") != null else Vector3.ZERO
	var speed: float = Vector3(vel.x, 0, vel.z).length()
	if speed <= STOP_SPEED:
		for s in today_stops():
			if s["status"] != "loaded" or not _curbs.has(s["name"]):
				continue
			var c: Vector3 = _curbs[s["name"]]
			var inside: bool = Vector2(vpos.x - c.x, vpos.z - c.z).length() <= DROP_RADIUS
			if not inside:
				_blocked.erase(s["name"])
			elif not _blocked.has(s["name"]):
				_drop(str(s["name"]))
				break
	if _hud:
		_hud.text = _hud_text(vpos, nxt)

func _drop(nm: String) -> void:
	var dr = _dr()
	var idx: int = _stop_index(nm)
	if dr == null or idx < 0:
		return
	var tm = get_node_or_null("/root/TimeManager")
	var msgs0: int = dr.nh_messages.size()
	var r: Dictionary = _take_off_pallet(idx) if _pallet_mode() else dr.deliver_stop(idx)
	if bool(r.get("ok", false)):
		dr.stops[idx]["delivered_at"] = DeliveryRoutes._clock(float(tm.hour) if tm else 10.0)
		if tm and tm.has_method("spend_minutes"):
			tm.spend_minutes(UNLOAD_MINUTES)
		var left: int = today_stops().filter(func(s): return s["status"] == "loaded").size()
		var said: String = str(r["text"]) + ("" if left > 0 else "  —  Route done!")
		for i in range(msgs0, dr.nh_messages.size()):
			said += "\n" + str(dr.nh_messages[i]["text"])
		_say(said, 6.0 if dr.nh_messages.size() == msgs0 else 12.0)
		if left == 0:
			var card := DoneCard.open(self, DoneCard.summary(dr, true))
			if nh.has_method("_exit_to_outside"):
				card.head_back.connect(nh._exit_to_outside)
	else:
		_blocked[nm] = true
		_say(str(r.get("text", "")), 5.0)
	_refresh_markers()

# ── the pallet on the van ─────────────────────────────────────────────────────

## A real load packed at the car door, on a real car (else: the paper truck, as before).
func _pallet_mode() -> bool:
	var van = nh.get("_van") if nh else null
	return not pallets.is_empty() and van != null and is_instance_valid(van) and van.get("vehicle") != null

## Put the load on the van: its weight (handling) and the drawn cargo.
func _apply_cargo() -> void:
	var van = nh.get("_van") if nh else null
	if van == null or not is_instance_valid(van) or van.get("vehicle") == null:
		return
	var dr = _dr()
	if dr:
		dr.van_pallets = pallets.map(func(p): return p.to_dict())
		dr.van_loose = loose.duplicate(true)
	var dv = van.vehicle
	dv.pallets.clear()
	for p in pallets:
		dv.add_pallet(p)
	if van.has_method("refresh"):
		van.refresh()
	if _brand_map.is_empty():
		_brand_map = DRD.recipe_brand_map()
	if van.has_method("clear_cargo"):
		van.clear_cargo()
		for i in mini(pallets.size(), dv.slots()):
			van.render_cargo(pallets[i], _brand_map, i)

## Take this stop's order off the pallet (topmost pieces first; anything stacked on
## them costs DRD.DIG_MINUTES each) and get paid for what came off.
func _take_off_pallet(idx: int) -> Dictionary:
	var dr = _dr()
	var s: Dictionary = dr.stops[idx]
	dr.ensure_invoice(s)
	var beer: String = str(s["beer"])
	var taken := { "can_case_full": 0, "bottle_case_full": 0, "keg_half_full": 0, "keg_sixth_full": 0 }
	var dig := 0
	for l in s.get("invoice_lines", []):
		var cv: String = DeliveryRoutes.line_cargo(l)
		var need: int = int(l["qty"])
		while need > 0:
			var hit := _top_piece(beer, cv)
			if hit.is_empty():
				break
			dig += DRD._pieces_above(hit["stack"], hit["item"])
			hit["stack"].items.erase(hit["item"])
			hit["stack"]._resettle()
			taken[cv] = int(taken[cv]) + 1
			need -= 1
	var cases: int = int(taken["can_case_full"]) + int(taken["bottle_case_full"])
	var bbl: float = int(taken["keg_half_full"]) * VenueAccounts.HALF_BBL + int(taken["keg_sixth_full"]) * VenueAccounts.SIXTEL_BBL
	if cases == 0 and bbl < 0.01:
		var in_cab: bool = loose.has(beer)
		return { "ok": false, "text": ("%s's %s is loose in the cab, not on the pallet — re-pack at the car door next time." % [s["name"], beer]) if in_cab
			else "No %s on the pallet for %s." % [beer, s["name"]] }
	var tm = get_node_or_null("/root/TimeManager")
	if dig > 0 and tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(dig * DRD.DIG_MINUTES)
	var r: Dictionary = dr.deliver_stop(idx, cases, bbl)
	_apply_cargo()
	if dig > 0:
		r["text"] = str(r.get("text", "")) + "  (dug out from under %d piece(s): +%d min)" % [dig, int(dig * DRD.DIG_MINUTES)]
	return r

func _top_piece(beer: String, cv: String) -> Dictionary:
	var best := {}
	for p in pallets:
		for it in p.items:
			if it.brand_id == beer and it.cargo_var == cv and (best.is_empty() or it.z > best["item"].z):
				best = { "stack": p, "item": it }
	return best
