# pallet_pack_overlay.gd — the 3D pallet packer (PalletStackView) over a driving scene.
#
# The packer builds its own little world (deck, camera, lights), so it runs in a
# SubViewport with its own World3D on top of the drive, with the game paused.
# Used by the delivery route (DeliveryRouteDriver): pack today's truck by hand
# before you drive, and re-pack after a drop-off.
#
#   open(pallets, available, …)   pallets = the car's PalletStacks (edited in place;
#                                 empty = start fresh), available = loose beer
#                                 { beer name: { cargo_var: n } } you can still place
#   finished(pallets, leftover, moved, brands)   leftover = beer not put on a pallet;
#                                 moved = how many pieces were placed or moved,
#                                 brands = colours/logos for van.render_cargo
#   cancelled                     the pallets are put back exactly as they were
class_name PalletPackOverlay
extends CanvasLayer

signal finished(pallets: Array, leftover: Dictionary, moved: int, brands: Dictionary)
signal cancelled
signal tutorial_done          # the how-to guide was read (or skipped)

var _view: PalletStackView = null
var _before: Dictionary = {}      # Item -> [pos, z, orient, side_rot90] when the packer opened
var _saved: Array = []            # each pallet's to_dict(), to undo on cancel
var _pallets: Array = []
var _pushed: bool = false

func open(pallets: Array, available: Dictionary, vehicle_name: String, slots: int,
		title: String, drive_text: String, brand_colors: Dictionary = {}, order_totals: Dictionary = {},
		extra: Dictionary = {}) -> void:
	layer = 60   # above outside-map HUDs (watershed buttons sit at 55)
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()   # a menu: turns on the pad cursor, B = Cancel
	_pushed = true
	_pallets = pallets
	for p in pallets:
		_saved.append(p.to_dict())
		for it in p.items:
			_before[it] = [it.pos, it.z, it.orient, it.side_rot90]
	var box := SubViewportContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.stretch = true
	add_child(box)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.size = Vector2i(get_viewport().get_visible_rect().size)
	box.add_child(sv)
	_view = PalletStackView.new()
	_view.setup(available)
	_view.only_available_brands = true
	_view.brand_colors = brand_colors
	_view.order_totals = order_totals          # checklist of what the tickets need, counting down
	# extra: tickets = per-ticket order list, beer_changer = 🔁 swap a ticket's beer, tutorial = open the guide
	_view.order_tickets = extra.get("tickets", [])
	if extra.has("beer_changer"):
		_view.beer_changer = extra["beer_changer"]
	_view.show_tutorial = bool(extra.get("tutorial", false))
	_view.tutorial_done.connect(func(): tutorial_done.emit())
	_view.title_text = title
	_view.drive_text = drive_text
	_view.vehicle_name = vehicle_name
	_view.max_pallets = maxi(1, slots)
	if not pallets.is_empty():
		_view._pallets = pallets.slice(0, pallets.size() - 1)   # earlier pallets are already strapped down
		_view.stack = pallets[pallets.size() - 1]                # the last (or only) one is open to re-pack
	_view.loaded_truck.connect(_on_loaded)
	_view.cancelled.connect(_on_cancel)
	sv.add_child(_view)

## Brand colours / logos the packer used (for drawing the cargo on the car).
func brand_map() -> Dictionary:
	return _view.brand_map() if _view != null and is_instance_valid(_view) else {}

func _unhandled_input(e: InputEvent) -> void:
	# Esc / B: put back / remove a piece / put the pick down — only then cancel the packer
	if e.is_action_pressed("ui_cancel") and _view != null and is_instance_valid(_view) and _view.pad_cancel():
		get_viewport().set_input_as_handled()
		return
	# keep Esc / Start away from the driving scene's pause menu while packing
	if e.is_action_pressed("pause") or e.is_action_pressed("gps_phone"):
		get_viewport().set_input_as_handled()

func _on_loaded(pallets: Array) -> void:
	var moved := 0
	for p in pallets:
		for it in p.items:
			var was = _before.get(it)
			if was == null or (it.pos as Vector2).distance_to(was[0]) > 0.5 or absf(it.z - float(was[1])) > 0.5 \
					or it.orient != was[2] or it.side_rot90 != was[3]:
				moved += 1
	var leftover := {}
	for brand in _view.available:
		for cv in _view.available[brand]:
			var n: int = int(_view.available[brand][cv])
			if n > 0:
				if not leftover.has(brand):
					leftover[brand] = {}
				leftover[brand][cv] = n
	var bm := brand_map()
	_close()
	finished.emit(pallets, leftover, moved, bm)

func _on_cancel() -> void:
	for i in _pallets.size():
		_pallets[i].from_dict(_saved[i])
	_close()
	cancelled.emit()

func _close() -> void:
	if _pushed:
		_pushed = false
		var ms = get_node_or_null("/root/MenuStack")
		if ms: ms.pop()
	get_tree().paused = false
	queue_free()

func _exit_tree() -> void:
	if _pushed:
		_pushed = false
		var ms = get_node_or_null("/root/MenuStack")
		if ms: ms.pop()
