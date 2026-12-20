extends RefCounted
class_name TaproomCommentLogState
## Persistent taproom comment log: append delivered-beer reactions, then
## cross them off (strikethrough + muted) so a multi-pint rush stays readable.

var entries: Array = []   # [{id, who, text, crossed}]
var _seq: int = 0

func append_comment(who: String, text: String) -> int:
	_seq += 1
	entries.append({
		"id": _seq,
		"who": who,
		"text": text,
		"crossed": false,
	})
	return _seq

func cross_off(entry_id: int) -> bool:
	for e in entries:
		if int(e.get("id", 0)) == entry_id:
			e["crossed"] = true
			return true
	return false

func toggle_cross(entry_id: int) -> bool:
	for e in entries:
		if int(e.get("id", 0)) == entry_id:
			e["crossed"] = not bool(e.get("crossed", false))
			return bool(e["crossed"])
	return false

func unread_count() -> int:
	var n := 0
	for e in entries:
		if not bool(e.get("crossed", false)):
			n += 1
	return n

func clear() -> void:
	entries.clear()
	_seq = 0
