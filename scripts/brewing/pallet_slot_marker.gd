# pallet_slot_marker.gd
# A Node2D that draws a visible floor marker for a pallet slot using _draw().
# Attach to (or instantiate as) a child of PackagingLine.
# Call set_occupied(true/false) when a pallet enters or leaves the slot.
extends Node2D
class_name PalletSlotMarker

## Text shown in the centre of the marker (e.g. "EMPTIES", "CASES").
var label_text: String = "SLOT"

## Base tint colour for border and fill.
var tint: Color = Color.WHITE

## Whether a pallet is currently sitting in this slot.
var occupied: bool = false

## 1 = arrow points down (south), -1 = up, 0 = old rule (down only for "EMPTIES").
## Packaging pads use 1: empties go DOWN into the line from the north pad, cases
## come DOWN out of the line onto the south pad.
var arrow_dir_override: int = 0

# Marker size matches the Pallet constants (64×90) plus a small margin.
const W: float = 72.0
const H: float = 96.0
const DASH: float = 14.0   # corner tick length
const LINE_W: float = 2.0  # line thickness


func _draw() -> void:
	var fill_a   := 0.30 if occupied else 0.12
	var border_a := 1.0  if occupied else 0.75

	var fill_col   := Color(tint.r, tint.g, tint.b, fill_a)
	var border_col := Color(tint.r, tint.g, tint.b, border_a)

	# ── Filled rectangle ─────────────────────────────────────────────────
	draw_rect(Rect2(-W * 0.5, -H * 0.5, W, H), fill_col)

	# ── Corner L-ticks (4 corners × 2 lines each) ────────────────────────
	var lx := -W * 0.5
	var rx :=  W * 0.5
	var ty := -H * 0.5
	var by :=  H * 0.5

	# top-left
	draw_line(Vector2(lx,          ty), Vector2(lx + DASH, ty),          border_col, LINE_W)
	draw_line(Vector2(lx,          ty), Vector2(lx,         ty + DASH),  border_col, LINE_W)
	# top-right
	draw_line(Vector2(rx,          ty), Vector2(rx - DASH, ty),          border_col, LINE_W)
	draw_line(Vector2(rx,          ty), Vector2(rx,         ty + DASH),  border_col, LINE_W)
	# bottom-left
	draw_line(Vector2(lx,          by), Vector2(lx + DASH, by),          border_col, LINE_W)
	draw_line(Vector2(lx,          by), Vector2(lx,         by - DASH),  border_col, LINE_W)
	# bottom-right
	draw_line(Vector2(rx,          by), Vector2(rx - DASH, by),          border_col, LINE_W)
	draw_line(Vector2(rx,          by), Vector2(rx,         by - DASH),  border_col, LINE_W)

	# ── Arrow indicating direction ────────────────────────────────────────
	# Points down (↓) for EMPTIES (input from above), up (↑) for CASES (output below).
	# Determined by whether label_text == "EMPTIES".
	var arrow_dir := 1 if label_text == "EMPTIES" else -1
	if arrow_dir_override != 0:
		arrow_dir = arrow_dir_override
	var ax := 0.0
	var ay := float(arrow_dir) * (H * 0.5 - 20.0)
	var arrow_col := Color(tint.r, tint.g, tint.b, border_a * 0.65)
	draw_line(Vector2(ax, ay - arrow_dir * 10), Vector2(ax, ay + arrow_dir * 10), arrow_col, LINE_W)
	draw_line(Vector2(ax, ay + arrow_dir * 10), Vector2(ax - 5, ay + arrow_dir * 4), arrow_col, LINE_W)
	draw_line(Vector2(ax, ay + arrow_dir * 10), Vector2(ax + 5, ay + arrow_dir * 4), arrow_col, LINE_W)

	# ── Label text ────────────────────────────────────────────────────────
	var font      := ThemeDB.fallback_font
	var font_size := 9
	var text_w    := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_col  := Color(tint.r, tint.g, tint.b, border_a)
	draw_string(font, Vector2(-text_w * 0.5, 5.0), label_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)


## Call this when a pallet enters or leaves the slot.
func set_occupied(val: bool) -> void:
	if occupied == val:
		return
	occupied = val
	queue_redraw()
