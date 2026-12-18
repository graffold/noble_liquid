# qa_lab_scene.gd — root controller for qa_lab.tscn.
# Two live readouts, both driven off the YeastPropagation autoload:
#   • a top banner for the active propagation culture (stage / progress / ready)
#   • the Starter Wort carboy fill + label (how much reserved wort is in the lab)
# Purely display — all logic lives in the autoload.
extends Node2D

# The reserve shown as a "full" carboy (gal). Purely cosmetic scaling.
const WORT_FULL_GAL: float = 60.0
# Fill grows from the carboy's bottom (offset_bottom) up to its top.
const FILL_BOTTOM: float = 46.0
const FILL_HEIGHT: float = 90.0

var _banner: Label = null
var _wort_fill: ColorRect = null
var _wort_lbl: Label = null
var _bench_glow: ColorRect = null

func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.name = "QALabBanner"
	layer.layer = 40
	add_child(layer)

	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.7, 0.9, 0.9))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	lbl.anchor_top = 0.02
	lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(lbl)
	_banner = lbl

	_wort_fill = get_node_or_null("World/WortReserve/Fill") as ColorRect
	_wort_lbl = get_node_or_null("World/WortReserve/WortLbl") as Label
	_bench_glow = get_node_or_null("World/StirBench/Glow") as ColorRect

func _process(_delta: float) -> void:
	_update_wort()
	_update_banner()
	if _bench_glow:
		var yp = get_node_or_null("/root/YeastPropagation")
		_bench_glow.visible = yp != null and yp.is_busy()

## The Starter Wort carboy — fills with the reserve, labels the gallons. Updates
## even with no active culture (you can bank wort before starting one).
func _update_wort() -> void:
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null:
		return
	var gal: float = float(yp.wort_reserve_gal)
	if _wort_lbl:
		_wort_lbl.text = "Starter Wort: empty" if gal < 0.5 else "Starter Wort: %d gal" % int(round(gal))
	if _wort_fill:
		var frac: float = clampf(gal / WORT_FULL_GAL, 0.0, 1.0)
		_wort_fill.offset_top = FILL_BOTTOM - frac * FILL_HEIGHT
		_wort_fill.visible = gal >= 0.5

func _update_banner() -> void:
	if _banner == null:
		return
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null or not yp.is_busy():
		_banner.text = ""
		return
	var c: Dictionary = yp.culture
	var strain := String(c.get("strain", "?"))
	if yp.at_target():
		_banner.text = "%s — %s ✓ ready to withdraw" % [strain, yp.culture_stage_name()]
		_banner.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55))
	elif bool(c.get("wort_blocked", false)):
		_banner.text = "%s — waiting on wort for the prop tank (reserve some at knockout)" % strain
		_banner.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
	else:
		_banner.text = "%s — %s · %d%% to next step" % [
			strain, yp.culture_stage_name(), int(round(yp.step_progress() * 100.0))]
		_banner.add_theme_color_override("font_color", Color(0.7, 0.9, 0.9))
