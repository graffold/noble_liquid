# transfer_panel.gd
# The "Outside Transfer Panel" in the brewery — a HOSE ENDPOINT. Run a hose from
# the boil kettle (or whirlpool) outlet to this panel's inlet valve. While that
# hose is connected, the next knockout routes its batch to the Sour Warehouse
# coolship instead of an in-house fermentor (see BrewhouseManager._finish_brew
# + SourTransfer). Disconnect the hose to brew normally again.
#
# Attach to a Node2D placed in the brewery. It creates its own InletValve
# (TankValve) so HoseDrag can connect to it, and joins the "transfer_panels"
# group so HoseDrag and BrewhouseManager can find it.
extends Node2D
class_name TransferPanel

var inlet_valve: TankValve
var _status: Label
var _was_connected: bool = false

func _ready() -> void:
	add_to_group("transfer_panels")

	inlet_valve = TankValve.new()
	inlet_valve.plain_box = true
	inlet_valve.name = "InletValve"
	inlet_valve.valve_id = "transfer_inlet"
	inlet_valve.valve_size = 16.0
	inlet_valve.valve_offset = Vector2(0, 0)
	add_child(inlet_valve)

	_status = Label.new()
	_status.position = Vector2(-90, 22)
	_status.custom_minimum_size = Vector2(180, 0)
	_status.add_theme_font_size_override("font_size", 9)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_status)

	_refresh(true)

func _process(_delta: float) -> void:
	_refresh(false)

## True when a hose links this panel directly to the boil kettle or whirlpool.
func is_connected_to_brewhouse() -> bool:
	var panel_self := self
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var so = hose.get("source_owner")
		var to = hose.get("target_owner")
		if so != panel_self and to != panel_self:
			continue
		var other = to if so == panel_self else so
		if other is Vessel and "vessel_key" in other and other.vessel_key in ["boil_kettle", "whirlpool"]:
			return true
	return false

func _refresh(force: bool) -> void:
	if _status == null:
		return
	var connected := is_connected_to_brewhouse()
	if not force and connected == _was_connected:
		return
	_was_connected = connected
	if connected:
		_status.text = "▶ HOSED — knockout routes to Sour"
		_status.add_theme_color_override("font_color", Color(0.9, 0.5, 0.9))
	else:
		_status.text = "Hose BK/whirlpool here to route to Sour"
		_status.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
