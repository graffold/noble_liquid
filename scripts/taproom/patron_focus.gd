extends RefCounted
class_name PatronFocus
## Pure helpers for the taproom order dropdown: urgency sort, table badges,
## patience colour, and D-pad / bumper focus wrap. Kept free of scene nodes so
## the same rules can be checked from tests.

const DIM_ALPHA := 0.42
const FOCUS_NONE := -1

## Seconds of patience still left. Most urgent = smallest remaining.
static func remaining_patience(patience_timer: float, max_patience: float) -> float:
	return maxf(max_patience - patience_timer, 0.0)

## Sort key: remaining patience ascending (about to leave first), then order id.
static func urgency_less(a_remain: float, a_id: int, b_remain: float, b_id: int) -> bool:
	if not is_equal_approx(a_remain, b_remain):
		return a_remain < b_remain
	return a_id < b_id

## Sort an array of {remain, id, ...} dictionaries in place, most urgent first.
static func sort_by_urgency(rows: Array) -> Array:
	rows.sort_custom(func(a, b):
		return urgency_less(
			float(a.get("remain", 0.0)), int(a.get("id", 0)),
			float(b.get("remain", 0.0)), int(b.get("id", 0))))
	return rows

## Wrap a focused dropdown index. Empty list → -1. First press (index < 0)
## lands on the first row when stepping down, last row when stepping up.
static func wrap_index(index: int, count: int, delta: int) -> int:
	if count <= 0:
		return FOCUS_NONE
	if index < 0:
		return 0 if delta >= 0 else count - 1
	return posmod(index + delta, count)

## Shared table / bar badge. Tables are T1, T2…; bar stools are B1, B2…
static func table_badge(kind: String, index: int) -> String:
	var n: int = maxi(index, 0) + 1
	if kind == "bar":
		return "B%d" % n
	return "T%d" % n

## Slim patience bar colour from remaining fraction (1 = full / patient).
static func patience_bar_color(remain_frac: float) -> Color:
	var f: float = clampf(remain_frac, 0.0, 1.0)
	if f > 0.5:
		return Color(0.3, 0.85, 0.3)
	if f > 0.25:
		return Color(0.95, 0.8, 0.1)
	return Color(0.9, 0.2, 0.2)

## Distinct coaster tint so matching T1 badges read as the same table.
static func badge_color(badge: String) -> Color:
	var palette: Array = [
		Color(0.95, 0.78, 0.32),
		Color(0.45, 0.78, 0.92),
		Color(0.72, 0.55, 0.92),
		Color(0.55, 0.86, 0.52),
		Color(0.95, 0.55, 0.42),
		Color(0.92, 0.72, 0.55),
	]
	var h: int = 0
	for i in badge.length():
		h = (h * 33 + badge.unicode_at(i)) % palette.size()
	return palette[h]
