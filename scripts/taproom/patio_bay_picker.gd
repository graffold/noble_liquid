extends CanvasLayer
class_name PatioBayPicker
## "Where does this pallet go?" (user 12-07 #3). Opens when a pallet of kegs is set
## down on the patio drop pad. Shows the walk-in container from above — the real floor
## art, the 8 bays with their tap numbers, what's in each — and the player scrolls the
## highlight through the bays (arrows / D-pad / mouse wheel, or click), then sends the
## pallet there (E / Enter / A) or leaves it on the pad (Esc / B).
## A bay already pouring the SAME beer takes it as a BACKUP: the pallet parks in a
## free bay and rolls in when that tap's beer runs dry (PatioKegBays.bay_choice).

var bays: PatioKegBays = null
var pallet: Node2D = null
var _sel := 0
var _view: Control = null
var _t := 0.0

static func open(kb: PatioKegBays, p: Node2D) -> PatioBayPicker:
	var pk := PatioBayPicker.new()
	pk.bays = kb
	pk.pallet = p
	pk.name = "PatioBayPicker"
	var sc := kb.get_tree().current_scene
	(sc if sc else kb.get_tree().root).add_child(pk)
	return pk

func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms := get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_view = PickerView.new()
	_view.picker = self
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_view)
	_sel = _default_bay()

func _process(d: float) -> void:
	_t += d
	if _view:
		_view.queue_redraw()

func _default_bay() -> int:
	var best := -1
	for k in PatioState.BAYS:
		var c: Dictionary = bays.bay_choice(k, pallet)
		if not bool(c.get("ok", false)):
			continue
		# an empty bay with a tap first, then a backup spot, then a spare bay
		var score := 3 if int(c.get("backup_for", -1)) < 0 and int(bays.bay_info(k).get("tap", 0)) > 0 \
				else (2 if int(c.get("backup_for", -1)) >= 0 else 1)
		if best < 0 or score > int(_score_of(best)):
			best = k
	return maxi(best, 0)

func _score_of(k: int) -> int:
	var c: Dictionary = bays.bay_choice(k, pallet)
	if not bool(c.get("ok", false)):
		return 0
	if int(c.get("backup_for", -1)) >= 0:
		return 2
	return 3 if int(bays.bay_info(k).get("tap", 0)) > 0 else 1

func _input(e: InputEvent) -> void:
	# one row of bays (the single reefer container, 12-08): left / right walk it
	var col := _sel
	var moved := true
	if e.is_action_pressed("ui_left"):
		col = maxi(col - 1, 0)
	elif e.is_action_pressed("ui_right"):
		col = mini(col + 1, PatioState.BAYS - 1)
	elif e.is_action_pressed("ui_up") or e.is_action_pressed("ui_down"):
		get_viewport().set_input_as_handled()
		return
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var step := 1 if (e as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		_sel = posmod(_sel + step, PatioState.BAYS)
		get_viewport().set_input_as_handled()
		return
	elif e.is_action_pressed("ui_accept") or e.is_action_pressed("interact"):
		confirm()
		get_viewport().set_input_as_handled()
		return
	elif e.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	else:
		moved = false
	if moved:
		_sel = col
		get_viewport().set_input_as_handled()

func select(k: int) -> void:
	_sel = clampi(k, 0, PatioState.BAYS - 1)

func confirm() -> bool:
	var c: Dictionary = bays.bay_choice(_sel, pallet)
	if not bool(c.get("ok", false)):
		var gm := get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast(str(c.get("text", "Can't go there")), 2.0)
		return false
	bays.send_pallet(pallet, c)
	close()
	return true

func close() -> void:
	var ms := get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

## The drawing (a Control so it gets mouse clicks).
class PickerView extends Control:
	var picker: PatioBayPicker = null
	var _floor: Texture2D = null
	var _anchor := Vector2.ZERO
	var _s := 1.9
	var _o := Vector2.ZERO

	func _ready() -> void:
		var st := "rustic"
		var gm := get_node_or_null("/root/GameManager")
		if gm:
			st = str(gm.bar_style)
		var key := "container3_%s_floor_front" % st
		var p := PatioArea.DIR + key + ".png"
		if not ResourceLoader.exists(p):
			key = "container3_rustic_floor_front"
			p = PatioArea.DIR + key + ".png"
		if ResourceLoader.exists(p):
			_floor = load(p)
			var f := FileAccess.open(PatioArea.DIR + "patio_meta.json", FileAccess.READ)
			if f:
				var m = JSON.parse_string(f.get_as_text())
				if m is Dictionary:
					var a = m.get(key, {}).get("anchor", [0, 0])
					_anchor = Vector2(float(a[0]), float(a[1]))

	func _to_screen(room_p: Vector2) -> Vector2:
		var cr: Rect2 = PatioState.container_rect()
		return _o + (room_p - cr.position) * _s

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
				and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			for k in PatioState.BAYS:
				var r: Rect2 = PatioState.bay_rect(k)
				if Rect2(_to_screen(r.position), r.size * _s).has_point((e as InputEventMouseButton).position):
					if k == picker._sel:
						picker.confirm()
					else:
						picker.select(k)
					accept_event()
					return

	func _draw() -> void:
		if picker == null or picker.bays == null or not is_instance_valid(picker.pallet):
			return
		var ps := PatioState
		var kb := picker.bays
		var f := ThemeDB.fallback_font
		var vs := size
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0.03, 0.03, 0.04, 0.86))
		var cr: Rect2 = ps.container_rect()
		_s = minf(1.9, (vs.x - 120.0) / cr.size.x)
		_o = Vector2((vs.x - cr.size.x * _s) * 0.5, 96.0)
		# title
		var beer := kb.pallet_beer(picker.pallet)
		var kegs := kb.pallet_kegs(picker.pallet)
		var full := kegs.filter(func(k): return PatioKegBays._pints(k) > 0.01).size()
		var title := "SEND PALLET OUTSIDE  —  %s  (%d keg%s, %d with beer)" % [beer if beer != "" else "kegs", kegs.size(), "" if kegs.size() == 1 else "s", full]
		draw_string(f, Vector2(0, 46), title, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, Color(0.98, 0.86, 0.45))
		draw_string(f, Vector2(0, 72), "Pick a bay in the walk-in container", HORIZONTAL_ALIGNMENT_CENTER, vs.x, 13, Color(0.8, 0.8, 0.8))
		# container: walls, floor art, door end
		var body := Rect2(_o, cr.size * _s)
		draw_rect(body.grow(4.0), Color(0.45, 0.13, 0.10))
		if _floor:
			var tl := _to_screen(ps.CONTAINER_C) - _anchor * (_s * 0.5)
			draw_texture_rect(_floor, Rect2(tl, _floor.get_size() * (_s * 0.5)), false)
		else:
			draw_rect(Rect2(_to_screen(ps.INTERIOR.position), ps.INTERIOR.size * _s), Color(0.24, 0.17, 0.11))
		var door_x: float = _to_screen(Vector2(cr.end.x, 0)).x
		draw_string(f, Vector2(door_x + 10.0, body.get_center().y), "DOOR", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.85, 0.85))
		draw_string(f, Vector2(door_x + 10.0, body.get_center().y + 15.0), "(roll-up)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.6, 0.6, 0.6))
		# what's in each bay right now
		for p in kb.pallets_in_container():
			var pr := _pallet_rect(p)
			draw_rect(Rect2(_to_screen(pr.position), pr.size * _s), Color(0.55, 0.40, 0.24, 0.95))
		for k in kb.kegs_in_container():
			_draw_keg(kb, k, _to_screen(kb.room_pos(k)))
		# bays
		var pulse := 0.5 + 0.5 * sin(picker._t * 6.0)
		var choice: Dictionary = kb.bay_choice(picker._sel, picker.pallet)
		for k in ps.BAYS:
			var r: Rect2 = ps.bay_rect(k)
			var sr := Rect2(_to_screen(r.position), r.size * _s).grow(-5.0)
			var c: Dictionary = kb.bay_choice(k, picker.pallet)
			var ok := bool(c.get("ok", false))
			var col := Color(0.95, 0.78, 0.18, 0.8) if ok else Color(0.55, 0.55, 0.55, 0.55)
			if k == picker._sel:
				draw_rect(sr, Color(0.3, 0.85, 1.0, 0.16 + 0.12 * pulse))
				draw_rect(sr, Color(0.3, 0.85, 1.0, 0.75 + 0.25 * pulse), false, 4.0)
			else:
				draw_rect(sr, col, false, 2.0)
			var info: Dictionary = kb.bay_info(k)
			var tap_no := int(info.get("tap", 0))
			var head := ("T%d" % tap_no) if tap_no > 0 else "spare (no tap)"
			var sub := str(info.get("beer", ""))
			if sub != "":
				sub += "  %d/%d" % [int(info.get("left", 0)), int(info.get("kegs", 0))]
			elif int(info.get("backup_for_tap", 0)) > 0:
				sub = "backup for T%d" % int(info["backup_for_tap"])
			elif int(info.get("kegs", 0)) > 0:
				sub = "%d keg%s" % [int(info["kegs"]), "" if int(info["kegs"]) == 1 else "s"]
			else:
				sub = "empty"
			var ty: float = sr.position.y + 22.0
			draw_rect(Rect2(sr.position.x + 6.0, ty - 14.0, sr.size.x - 12.0, 32.0), Color(0, 0, 0, 0.55))
			draw_string(f, Vector2(sr.position.x, ty), head, HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 14, Color(0.98, 0.86, 0.45))
			draw_string(f, Vector2(sr.position.x, ty + 14.0), sub, HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 11, Color(0.6, 1.0, 0.65) if str(info.get("beer", "")) != "" else Color(0.85, 0.85, 0.85))
		# where it would land: a ghost pallet in the destination bay
		if bool(choice.get("ok", false)):
			var dest: int = int(choice["dest"])
			var dr: Rect2 = ps.bay_rect(dest)
			var gw: float = float(picker.pallet.get("custom_pallet_width")) if float(picker.pallet.get("custom_pallet_width")) > 0.0 else 64.0
			var g := Rect2(_to_screen(dr.get_center() - Vector2(gw, 90.0) * 0.5), Vector2(gw, 90.0) * _s)
			draw_rect(g, Color(0.4, 0.95, 0.5, 0.18 + 0.15 * pulse))
			draw_rect(g, Color(0.4, 0.95, 0.5, 0.9), false, 2.0)
			if dest != picker._sel:
				draw_line(Rect2(_to_screen(ps.bay_rect(picker._sel).position), ps.bay_rect(picker._sel).size * _s).get_center(), g.get_center(), Color(0.4, 0.95, 0.5, 0.8), 3.0)
		# the tap wall along the front
		var fy: float = _to_screen(Vector2(0, ps.CONTAINER_FRONT_Y)).y
		for k in ps.BAYS:
			var tp: Vector2 = _to_screen(ps.bay_tap_pos(k))
			var info: Dictionary = kb.bay_info(k)
			if int(info.get("tap", 0)) <= 0:
				draw_rect(Rect2(tp.x - 5.0, fy + 2.0, 10.0, 6.0), Color(0.3, 0.3, 0.3))
				continue
			draw_rect(Rect2(tp.x - 6.0, fy + 2.0, 12.0, 26.0), Color(0.85, 0.6, 0.2) if str(info.get("beer", "")) != "" else Color(0.5, 0.5, 0.5))
			draw_string(f, Vector2(tp.x - 20.0, fy + 44.0), "T%d" % int(info["tap"]), HORIZONTAL_ALIGNMENT_CENTER, 40, 12, Color(0.9, 0.9, 0.9))
		# what happens + controls
		var iy: float = fy + 74.0
		draw_rect(Rect2(vs.x * 0.5 - 430.0, iy - 22.0, 860.0, 64.0), Color(0, 0, 0, 0.6))
		draw_string(f, Vector2(0, iy), str(choice.get("text", "")), HORIZONTAL_ALIGNMENT_CENTER, vs.x, 16,
				Color(0.6, 1.0, 0.65) if bool(choice.get("ok", false)) else Color(1.0, 0.55, 0.45))
		draw_string(f, Vector2(0, iy + 28.0), "[Arrows / D-pad / wheel] pick bay     [E / Enter / A] send it     [Esc / B] leave it on the pad",
				HORIZONTAL_ALIGNMENT_CENTER, vs.x, 12, Color(0.75, 0.75, 0.75))

	func _pallet_rect(p: Node2D) -> Rect2:
		var w: float = float(p.get("custom_pallet_width")) if float(p.get("custom_pallet_width")) > 0.0 else 64.0
		var d: float = float(p.get("custom_pallet_depth")) if float(p.get("custom_pallet_depth")) > 0.0 else 90.0
		var c: Vector2 = picker.bays.room_pos(p)
		return Rect2(c - Vector2(w, d) * 0.5, Vector2(w, d))

	func _draw_keg(_kb: PatioKegBays, k: Node2D, at: Vector2) -> void:
		var has := PatioKegBays._pints(k) > 0.01
		var r := 9.0 * _s * 0.6
		draw_circle(at, r, Color(0.78, 0.80, 0.82) if has else Color(0.32, 0.33, 0.35))
		draw_arc(at, r, 0, TAU, 20, Color(0.25, 0.75, 0.35) if has else Color(0.2, 0.2, 0.2), 2.0)
