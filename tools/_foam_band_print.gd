# tools/_foam_band_print.gd — prints the head bands (oz of foam) the pour grader uses per
# glass, from the inch targets in PourMinigame. headless: godot --headless -s res://tools/_foam_band_print.gd
extends SceneTree
func _init() -> void:
	for key in ["shaker_pint", "nonic_pint", "pilsner_glass", "tulip_glass", "dimple_mug", "weizen_glass"]:
		if not GlassProfiles.has_profile(key):
			print(key, ": no profile"); continue
		var h: float = GlassProfiles.h_cm(key)
		var cap := 16.0
		var f := func(inch: float) -> float:
			return cap * (1.0 - GlassProfiles.volume_at_height(key, clampf(1.0 - inch * 2.54 / h, 0.0, 1.0)))
		print("%-14s h %.1f cm | flat <%.2f oz | perfect %.2f–%.2f oz | foamy ≥%.2f oz  (per 16 oz cap)" % [
			key, h, f.call(0.15), f.call(0.4), f.call(1.25), f.call(2.0)])
	quit()
