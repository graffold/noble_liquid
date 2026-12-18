# menu_stack.gd — Autoload singleton. Register as "MenuStack".
#
# Pauses the game while any menu is open so that WASD (which also maps to
# player movement) doesn't move the player while you're navigating a menu.
#
# A counter tracks nested menus — the tree only unpauses when the last menu
# pops. Each menu should call MenuStack.push() on open and MenuStack.pop()
# on close.
#
# Helper: focus_first_control(root) walks the tree and grabs focus on the
# first focusable control, so WASD navigation works immediately without
# clicking anything.
extends Node

var _depth: int = 0

func _ready() -> void:
	# This autoload itself must keep running while the tree is paused,
	# otherwise push/pop wouldn't work once we pause.
	process_mode = Node.PROCESS_MODE_ALWAYS

func push() -> void:
	_depth += 1
	get_tree().paused = true

func pop() -> void:
	_depth = max(0, _depth - 1)
	if _depth == 0:
		get_tree().paused = false

## Returns true when at least one menu is open (depth > 0).
func is_open() -> bool:
	return _depth > 0

## Call AFTER the menu's UI has been built. Walks the tree and focuses
## the first focusable Control that isn't a close/X button.
func focus_first_control(root: Node) -> void:
	var target = _find_focus_target(root)
	if target != null:
		target.call_deferred("grab_focus")

func _find_focus_target(n: Node) -> Control:
	# Prefer something that isn't literally labeled "X" or "X  Close".
	var fallback: Control = null
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_front()
		for c in cur.get_children():
			# Don't dig into hidden branches (e.g. the other pages of a TabContainer).
			if (c is CanvasItem or c is CanvasLayer) and not c.visible:
				continue
			stack.append(c)
			if c is Control and c.focus_mode == Control.FOCUS_ALL \
					and not (c is BaseButton and c.disabled):
				var txt: String = ""
				if "text" in c:
					txt = String(c.text)
				# Skip close buttons — grab something more useful first.
				if txt.begins_with("X") or txt.to_lower().find("close") >= 0:
					if fallback == null: fallback = c
					continue
				return c
	return fallback
