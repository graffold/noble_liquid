extends Node
const NLS = preload("res://scripts/ui/nl_style.gd")
## Autoload "NLTheme": puts the Noble Liquid chalkboard look on every menu.
## (12-08) Fonts, colors, panels, buttons, tabs, lists and sliders all come from
## NLS.build_theme(). It's merged into Godot's default theme, so every
## Control in the game uses it — even ones built in code inside CanvasLayers —
## unless that Control sets its own override.

func _ready() -> void:
	var t := NLS.build_theme()
	var d := ThemeDB.get_default_theme()
	if d:
		d.merge_with(t)
	ThemeDB.fallback_font = NLS.ui_font()
	ThemeDB.fallback_font_size = 16
	get_tree().root.theme = t
