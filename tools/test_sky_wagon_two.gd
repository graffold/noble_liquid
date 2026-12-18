extends SceneTree
# Headless check for the Sky-Wagon's TWO-PALLET loading:
#   godot --headless -s res://tools/test_sky_wagon_two.gd
# Loads the car with ONE pallet (should sit in the single spot, z 1.45) and with TWO (slot 0 slides forward to
# z 1.09, slot 1 goes in behind at z 2.31 and hangs out the back), and reports the green load markers, where the
# drawn cargo actually lands, the max load and the handling balance for each.

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")
const BRANDS := preload("res://scripts/data/beer_brand_database.gd")

var _vans : Array = []
var _frame := 0

func _pallet():
	var s = load("res://scripts/logistics/pallet_stack.gd").new()
	var ids := []
	for b in BRANDS.all():
		ids.append(b.id)
	var n := 0
	for layer in 2:
		var cargo := "can_case_full" if layer == 0 else "bottle_case_full"
		for p in s.layer_pattern(cargo, layer):
			s.add_dropped(cargo, p["pos"], "up", p["rot"], ids[n % ids.size()])
			n += 1
	return s

func _initialize() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var vt = VDB.find("Sky-Wagon")
	print("[TEST] Sky-Wagon slots=", vt.pallet_slots, " capacity/pallet=", vt.capacity, " max load=", vt.capacity * vt.pallet_slots,
		" single z=", vt.pallet_view_z, " two z=", vt.pallet_view_zs)
	for count in [1, 2, 3]:
		var dv = DeliveryVehicle.new("Sky-Wagon")
		var loads : Array = []
		for i in count:
			var p = _pallet()
			loads.append(p)
			dv.add_pallet(p)                     # a 3rd pallet must be refused (only 2 slots)
		var van = DeliveryVan3D.new()
		van.vehicle = dv
		van.position = Vector3(count * 6.0, 0.3, 0)
		root3d.add_child(van)
		_vans.append([count, van, dv, [], loads])

func _process(_d: float) -> bool:
	_frame += 1
	if _frame == 2:                           # van is built now: draw every carried pallet in its slot
		for e in _vans:
			var van = e[1]; var dv = e[2]; var loads : Array = e[4]
			for i in mini(loads.size(), dv.slots()):
				var before : int = van._body.get_child_count()
				van.render_cargo(loads[i], {}, i)
				e[3].append(van._body.get_child(before))
	if _frame == 4:
		for e in _vans:
			var count : int = e[0]; var van = e[1]; var dv = e[2]
			var marks : Array = []
			for m in van._load_markers:
				if m.visible:
					marks.append(snappedf(m.position.z, 0.01))
			var h = dv.final_handling()
			print("[TEST] packed ", count, " → carried ", dv.pallets.size(), " | green markers z=", marks,
				" | load ", snappedf(dv.total_load_lb(), 1), " lb / max ", dv.spec().capacity * dv.slots(),
				" (ratio ", snappedf(h["load_ratio"], 0.01), ") | balance ", snappedf(h["balance"], 0.001), " | grip ", snappedf(h["grip"], 0.01))
			# where the drawn cargo boxes actually sit (body-local Z range per cargo holder)
			var spans : Array = []
			for c in e[3]:
				var lo := 1e9; var hi := -1e9
				for k in c.get_children():
					lo = minf(lo, k.position.z); hi = maxf(hi, k.position.z)
				spans.append("%.2f..%.2f" % [lo, hi])
			print("[TEST]    cargo holders (z of box centres): ", spans)
	if _frame == 6:
		print("[TEST] DONE")
		quit()
	return false
