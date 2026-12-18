# pallet_stack_test.gd — harness for the 3D stacking view.
extends Node

func _ready() -> void:
	_open()

func _open() -> void:
	var v := PalletStackView.new()
	add_child(v)
	v.confirmed.connect(func(s):
		print("PALLET DONE  manifest=", s.manifest(), "  weight=", s.total_weight(), "  com=", s.center_of_mass()))
	v.loaded_truck.connect(func(pallets):
		print("LOAD TRUCK  pallets=", pallets.size())
		for i in pallets.size():
			print("  pallet %d: weight=%.0f  manifest=%s" % [i + 1, pallets[i].total_weight(), pallets[i].manifest()])
		call_deferred("_open"))     # (real game: hand these to the driving scene)
	v.cancelled.connect(func():
		print("CANCELLED")
		call_deferred("_open"))
