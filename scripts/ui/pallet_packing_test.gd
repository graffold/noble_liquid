# pallet_packing_test.gd — standalone harness to try the packing screen.
extends Node

func _ready() -> void:
	var scr := PalletPackingScreen.new()
	add_child(scr)
	scr.confirmed.connect(func(p):
		print("CONFIRMED  manifest=", p.manifest(), "  weight=", p.total_weight(),
			"  com=", p.center_of_mass())
		# reopen so you can keep testing
		call_deferred("_reopen"))
	scr.cancelled.connect(func():
		print("CANCELLED")
		call_deferred("_reopen"))

func _reopen() -> void:
	_ready()
