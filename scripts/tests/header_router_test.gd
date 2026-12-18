extends SceneTree
# HeaderRouter (2026-11-25): pick tanks → one shared header, a T per tank,
# elbows only between rows, exact-length pipes, real tank-valve links.
# The checks live in _header_router_body.gd (loaded at run time).
func _init() -> void:
	await process_frame
	var body = load("res://scripts/tests/_header_router_body.gd").new()
	var fails: int = await body.run(self)
	quit(1 if fails else 0)
