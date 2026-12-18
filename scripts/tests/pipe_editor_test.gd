extends SceneTree
# PipeEditor (2026-11-25): cut a header pipe to put a part in, swap fittings,
# take parts out. Checks live in _pipe_editor_body.gd (loaded at run time).
func _init() -> void:
	await process_frame
	var body = load("res://scripts/tests/_pipe_editor_body.gd").new()
	var fails: int = await body.run(self)
	quit(1 if fails else 0)
