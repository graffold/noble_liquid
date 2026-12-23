# qa_lab_scene.gd — root controller for qa_lab.tscn.
# Two live readouts, both driven off the YeastPropagation autoload:
#   • a top banner for the active propagation culture (stage / progress / ready)
#   • the Starter Wort carboy fill + label (how much reserved wort is in the lab)
# Purely display — all logic lives in the autoload.
# Art: white octagon-and-dot floor (RoomFloor) and Blender sprites from assets/qa_lab/
# (tools/blender/build_lab_equipment.py); the carboy has one sprite per fill level.
extends Node2D

# The reserve shown as a "full" carboy (gal). Purely cosmetic scaling.
const WORT_FULL_GAL: float = 60.0
const ART_DIR := "res://assets/qa_lab/"

var _banner: Label = null
var _wort_spr: Sprite2D = null
var _wort_levels: int = 8
var _wort_shown: int = -1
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

	RoomFloor.lay(get_node_or_null("World"), "lab_octagon_dot")
	_build_wort_art()
	_wort_lbl = get_node_or_null("World/WortReserve/WortLbl") as Label
	_bench_glow = get_node_or_null("World/StirBench/Glow") as ColorRect

func _process(_delta: float) -> void:
	_update_wort()
	_update_banner()
	if _bench_glow:
		var yp = get_node_or_null("/root/YeastPropagation")
		_bench_glow.visible = yp != null and yp.is_busy()

## The carboy sprite replaces the placeholder rects; its frame is picked by fill level.
func _build_wort_art() -> void:
	var holder := get_node_or_null("World/WortReserve") as Node2D
	var f := FileAccess.open(ART_DIR + "qa_lab_meta.json", FileAccess.READ)
	if holder == null or f == null:
		return
	var meta = JSON.parse_string(f.get_as_text())
	if not (meta is Dictionary) or not meta.has("wort"):
		return
	var m: Dictionary = meta["wort"]
	_wort_levels = int(m.get("levels", 8))
	for ch in holder.get_children():
		if ch is ColorRect:
			(ch as CanvasItem).visible = false
	_wort_spr = Sprite2D.new()
	_wort_spr.name = "Art"
	_wort_spr.centered = false
	_wort_spr.scale = Vector2(0.5, 0.5)                       # rendered at 2x
	_wort_spr.position = -Vector2(m.anchor[0], m.anchor[1]) * 0.5
	_wort_spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	holder.add_child(_wort_spr)
	_set_wort_level(0)

func _set_wort_level(level: int) -> void:
	if _wort_spr == null or level == _wort_shown:
		return
	var p := ART_DIR + "wort_%d.png" % level
	if ResourceLoader.exists(p):
		_wort_spr.texture = load(p)
		_wort_shown = level

## The Starter Wort carboy — fills with the reserve, labels the gallons. Updates
## even with no active culture (you can bank wort before starting one).
func _update_wort() -> void:
	var yp = get_node_or_null("/root/YeastPropagation")
	if yp == null:
		return
	var gal: float = float(yp.wort_reserve_gal)
	if _wort_lbl:
		_wort_lbl.text = "Starter Wort: empty" if gal < 0.5 else "Starter Wort: %d gal" % int(round(gal))
	var frac: float = clampf(gal / WORT_FULL_GAL, 0.0, 1.0)
	var level := 0 if gal < 0.5 else clampi(int(ceil(frac * _wort_levels)), 1, _wort_levels)
	_set_wort_level(level)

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
