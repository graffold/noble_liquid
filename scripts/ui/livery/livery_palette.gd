# livery_palette.gd
# A single shared library of saved "brand" colors for the whole game.
#
# The player builds this palette up wherever they pick a color — designing the
# brewery logo, or choosing a beer's brand color on the recipe page — and the
# SAME swatches appear everywhere. That's what lets a brewery color be reused as
# a recipe's brand color and vice-versa. Stored on GameManager.livery_palette
# (HTML hex, most-recent first) so it persists across sessions via the save file.
#
# Call LiveryPalette.setup_picker(some_ColorPickerButton) on any picker to give
# it the screen eyedropper plus this saved-swatch palette.
class_name LiveryPalette
extends RefCounted

const MAX_COLORS := 48

## New-game saved swatches: the original six, a normal ROYGBIV rainbow, then
## house / livery colours the game already uses (DESIGN.md, starter brands,
## logo presets, default brand / wax / lid). HTML hex with alpha.
const STARTER_COLORS := [
	"ffffffff", "000000ff", "d4a832ff", "8b1e1eff", "1e5f8bff", "2e7d32ff",
	"ff0000ff", "ff7f00ff", "ffff00ff", "00aa00ff", "0055ffff", "4b0082ff", "8b00ffff",
	"ffa914ff", "f2cf7eff", "fbf5f0ff", "2f5f78ff", "1b3342ff",
	"335757ff", "8c1a1fff", "b5652cff", "8b5a3cff", "ccccd1ff",
]


static func starter_colors() -> Array:
	return STARTER_COLORS.duplicate()


## Keep every colour already in `pal` (player customs and originals) and append
## any starter swatch that is missing. Used when an older save is upgraded.
static func merge_starters(pal: Array) -> Array:
	var out: Array = []
	for c in pal:
		var hexs := str(c).strip_edges().trim_prefix("#").to_lower()
		if hexs.length() == 6:
			hexs += "ff"
		if hexs != "" and not out.has(hexs):
			out.append(hexs)
	for s in STARTER_COLORS:
		var hexs := str(s)
		if not out.has(hexs):
			out.append(hexs)
	return out

# Returns the GameManager autoload (untyped on purpose: GameManager has no
# class_name, so we access its `livery_palette` property dynamically — a typed
# `Node` return would make `gm.livery_palette` a compile error and unregister
# this whole class).
static func _gm() -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("GameManager")
	return null

static func get_colors() -> Array:
	var gm = _gm()
	if gm == null:
		return starter_colors()
	var pal: Array = gm.livery_palette
	return pal

# Adds a color to the saved palette (most-recent first, deduped, capped). A
# color already saved moves back to the front. Returns true if newly added.
static func remember(c: Color) -> bool:
	var gm = _gm()
	if gm == null:
		return false
	var hexs := c.to_html()
	var pal: Array = gm.livery_palette
	var existed := pal.has(hexs)
	pal.erase(hexs)
	pal.insert(0, hexs)
	gm.livery_palette = pal
	if existed:
		return false
	while pal.size() > MAX_COLORS:
		pal.remove_at(pal.size() - 1)
	gm.livery_palette = pal
	return true

static func forget(c: Color) -> void:
	var gm = _gm()
	if gm == null:
		return
	var pal: Array = gm.livery_palette
	pal.erase(c.to_html())
	gm.livery_palette = pal

# Enables the eyedropper + saved-swatch palette on a ColorPickerButton, seeds it
# from the persisted palette, and keeps that palette updated as the player saves
# or removes swatches (or simply settles on a color).
static func setup_picker(cpb: ColorPickerButton) -> void:
	var cp := cpb.get_picker()
	configure(cp)
	cpb.popup_closed.connect(func():
		if remember(cpb.color):
			cp.add_preset(cpb.color)
	)

## Configures a bare ColorPicker (eyedropper + saved-swatch presets), for use in
## a custom color dialog rather than a ColorPickerButton popup.
static func configure(cp: ColorPicker) -> void:
	cp.presets_visible = true     # the saved-swatch row
	cp.sampler_visible = true     # the screen eyedropper
	cp.can_add_swatches = true
	for hexs in get_colors():
		cp.add_preset(Color.from_string(str(hexs), Color.WHITE))
	# "Recent Colors" is only ever filled by ColorPickerButton, so a bare picker
	# showed it empty. Seed it from the saved palette (oldest first, since each
	# add goes to the front) when this session hasn't recorded any yet.
	if cp.get_recent_presets().is_empty():
		var pal := get_colors()
		for i in range(pal.size() - 1, -1, -1):
			cp.add_recent_preset(Color.from_string(str(pal[i]), Color.WHITE))
	cp.preset_added.connect(func(c: Color): remember(c))
	cp.preset_removed.connect(func(c: Color): forget(c))
