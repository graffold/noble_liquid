# yeast_blend.gd — text helpers for a yeast-vents blend ({note_key: share}).
# Lives apart from the CaveAirline autoload so any script (tests included) can
# call them statically.
class_name YeastBlend
extends RefCounted

static func note_display(key: String) -> String:
	if FlavorDatabase.has_note(key):
		return FlavorDatabase.get_note(key).display
	return key.capitalize()

## "25% White Grape · 75% Citrus" (biggest share last, like the design's
## example reads), or just "Citrus" for a single note.
static func blend_text(mix: Dictionary) -> String:
	if mix.is_empty():
		return "nothing"
	if mix.size() == 1:
		return note_display(String(mix.keys()[0]))
	var keys: Array = mix.keys()
	keys.sort_custom(func(a, b): return float(mix[a]) < float(mix[b]))
	var parts: Array = []
	for k in keys:
		parts.append("%d%% %s" % [int(round(float(mix[k]) * 100.0)), note_display(String(k))])
	return " · ".join(parts)
