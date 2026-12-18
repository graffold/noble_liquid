extends SceneTree
# Headless check: the packing screen lets you load at most TWO pallets at a time.
#   godot --headless -s res://tools/test_pack_two_max.gd
# Packs pallet 1 → "Confirm → New Pallet" (ok), packs pallet 2 → "New Pallet" is disabled + refused,
# then "Load Truck & Drive" sends exactly 2 pallets.

const PACKVIEW := preload("res://scripts/ui/pallet_stack_view.gd")

var _v = null
var _frame := 0
var _sent : Array = []

func _initialize() -> void:
	_v = PACKVIEW.new()
	get_root().add_child(_v)
	_v.loaded_truck.connect(func(p): _sent = p)

func _process(_d: float) -> bool:
	_frame += 1
	if _frame == 3:
		print("[TEST] max_pallets=", _v.max_pallets, " | start: label='", _v._pallet_lbl.text, "' new_btn.disabled=", _v._new_btn.disabled)
		_v._auto_layer("can_case_full")
		_v._confirm_new()
		print("[TEST] after pallet 1 → New: banked=", _v._pallets.size(), " | label='", _v._pallet_lbl.text, "' new_btn.disabled=", _v._new_btn.disabled)
		_v._auto_layer("can_case_full")
		_v._confirm_new()                                  # would make a 3rd → must be refused
		print("[TEST] try New on pallet 2: banked=", _v._pallets.size(), " | note='", _v._note, "'")
		_v._confirm_truck()
		print("[TEST] Load Truck & Drive sent ", _sent.size(), " pallets")
	if _frame == 5:
		print("[TEST] DONE")
		quit()
	return false
