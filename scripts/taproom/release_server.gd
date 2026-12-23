# release_server.gd — a staff member on the serving station: they stand at the cart and
# pour another tray whenever it runs low, so the player doesn't have to.
extends Node2D
class_name ReleaseServer

const POUR_SECS := 3.0

var day: ReleaseDay = null
var emp: Employee = null
var _pour := POUR_SECS

func setup(e: Employee) -> void:
	emp = e
	get_parent().move_child(self, 0)          # drawn before the cart: they stand behind it
	add_child(ReleaseGuide.body_for(e))
	add_child(ReleaseGuide.name_tag(e.employee_name))
	_process(0.0)

func _process(delta: float) -> void:
	var st = get_tree().get_first_node_in_group("release_station")
	if day == null or not is_instance_valid(day) or not day.selling or st == null:
		queue_free()
		return
	global_position = st.global_position + Vector2(-21, -44)     # beside the taps
	global_rotation = 0.0
	if st.tray * 2 > st.TRAY_MAX:
		return
	_pour -= delta
	if _pour <= 0.0:
		_pour = POUR_SECS
		st.fill_tray()
