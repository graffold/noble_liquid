# _pkg_fake_source.gd — a bottomless beer source for packaging_tiers_smoke.gd.
# Implements the pkg_* interface CanningRun pulls from (like a BrightTank).
extends Node

var pints := 100000.0

func pkg_ready() -> bool:
	return pints > 0.0

func pkg_pints() -> float:
	return pints

func pkg_draw_pints(p: float) -> float:
	var d := minf(p, pints)
	pints -= d
	return d

func pkg_display() -> String:
	return "Test BBT"

func pkg_batch() -> Dictionary:
	return {"recipe_name": "Test Pale", "label_color": "#3388dd"}
