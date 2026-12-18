# brewhouse_skid.gd — the frame, pump, control panel and pipes that join a small
# brewhouse's vessels (user 12-14: keep the old 5 BBL rig's layout in the new
# style). One Blender render (assets/tanks/bh_<size>_skid, the vessels cut out of
# it) drawn over the two vessel renders; painted with the rest of the brewhouse.
# Node origin = the rig's floor line, centre.
class_name BrewhouseSkid
extends Node2D

var _rig: TankArtRig = null
var _player: Node2D = null

func setup(key: String, paint: Dictionary) -> void:
	var m: Dictionary = TankArtRig.meta_all().get(key, {})
	_rig = TankArtRig.new()
	_rig.setup(self, key, float(m.get("foot_m", 1.0)) * TankArtRig.GAME_PXM, 0.0, TankPaint.normalized(paint))

func set_brewhouse_paint(p: Dictionary) -> void:
	if _rig:
		_rig.set_paint(TankPaint.normalized(p))

## Where the rendered pump sits (local) — the clickable wort pump parks here.
func pump_local() -> Vector2:
	return _rig.outlet_local() if _rig else Vector2.ZERO

func _process(delta: float) -> void:
	if _rig == null or _rig.art == null:
		return
	if _player == null or not is_instance_valid(_player):
		var scene := get_tree().current_scene
		_player = (scene.find_child("Player", true, false) as Node2D) if scene else null
	var behind := _player != null and _player.global_position.y + 28.0 < global_position.y
	_rig.art.z_index = 1 if behind else 0
	_rig.tick(delta, _player, behind, 0.0, Color.BLACK, 0.0)
