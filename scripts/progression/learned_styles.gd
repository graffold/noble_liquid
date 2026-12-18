# learned_styles.gd — Autoload singleton. Register as "LearnedStyles".
# Tracks which beer styles the player has "learned" (unlocked).
# If a style is learned, the Recipe page auto-fills ABV/IBU/Yeast hints.
# If NOT learned, those fields stay blank so the player has to experiment.
extends Node

signal style_learned(style_name: String)

# Default set of styles the player already knows at game start.
# You can shrink this to make the early game more exploratory.
const DEFAULT_KNOWN: Array[String] = [
	"American Pale Ale",
	"American IPA",
	"Blonde Ale",
]

var _learned: Dictionary = {}   # style_name -> true

func _ready() -> void:
	for s in DEFAULT_KNOWN:
		_learned[s] = true

func is_learned(style_name: String) -> bool:
	return _learned.get(style_name, false)

func learn(style_name: String) -> void:
	if not _learned.get(style_name, false):
		_learned[style_name] = true
		style_learned.emit(style_name)
		print("[LearnedStyles] Learned: ", style_name)

func get_all_learned() -> Array:
	return _learned.keys()

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "learned": _learned.duplicate() }

func load_save_data(data: Dictionary) -> void:
	_learned = data.get("learned", {})
