# cave_pipe_roles.gd — zoom bounds, role colors, and labels for cave pipes.
#
# Phase 3B: the pipe builder was zoomed too far out to tell yeast runs from
# airflow / CIP / transfer. Builder mode now dollies in much closer, and every
# pipe is color-coded with a legend badge.
class_name CavePipeRoles

const MAP_ZOOM_MIN := 0.6
const MAP_ZOOM_MAX := 5.0
## Builder camera can dolly much closer than the corner map so valves and
## junctions read as distinct parts.
const BUILDER_ZOOM_MIN := 0.12
const BUILDER_ZOOM_MAX := 5.0
const BUILDER_ZOOM_DEFAULT := 0.32
const ZOOM_SMOOTH := 10.0

const ROLE_YEAST := "yeast"
const ROLE_AIRFLOW := "airflow"
const ROLE_CIP := "cip"
const ROLE_TRANSFER := "transfer"
const ROLES := [ROLE_YEAST, ROLE_AIRFLOW, ROLE_CIP, ROLE_TRANSFER]

## Yeast = golden/amber, Airflow/Ventilation = cyan/sky, CIP = magenta/teal,
## Transfer/Outlet = copper/steel.
const COLOR_YEAST := Color(0.92, 0.72, 0.22)
const COLOR_AIRFLOW := Color(0.35, 0.78, 0.95)
const COLOR_CIP := Color(0.82, 0.28, 0.70)
const COLOR_CIP_TEAL := Color(0.22, 0.72, 0.68)
const COLOR_TRANSFER := Color(0.78, 0.48, 0.28)
const COLOR_BLOCKED := Color(0.8, 0.25, 0.2)

const LABEL_YEAST := "Yeast"
const LABEL_AIRFLOW := "Airflow / Ventilation"
const LABEL_CIP := "CIP"
const LABEL_TRANSFER := "Transfer / Outlet"

const LEGEND := [
	{"role": ROLE_YEAST, "label": LABEL_YEAST, "badge": "YEAST"},
	{"role": ROLE_AIRFLOW, "label": LABEL_AIRFLOW, "badge": "AIR"},
	{"role": ROLE_CIP, "label": LABEL_CIP, "badge": "CIP"},
	{"role": ROLE_TRANSFER, "label": LABEL_TRANSFER, "badge": "XFER"},
]


static func clamp_builder_zoom(distance: float) -> float:
	return clampf(distance, BUILDER_ZOOM_MIN, BUILDER_ZOOM_MAX)


static func clamp_map_zoom(distance: float) -> float:
	return clampf(distance, MAP_ZOOM_MIN, MAP_ZOOM_MAX)


static func color_for_role(role: String) -> Color:
	match role:
		ROLE_YEAST:
			return COLOR_YEAST
		ROLE_AIRFLOW:
			return COLOR_AIRFLOW
		ROLE_CIP:
			return COLOR_CIP
		ROLE_TRANSFER:
			return COLOR_TRANSFER
	return COLOR_TRANSFER


static func label_for_role(role: String) -> String:
	match role:
		ROLE_YEAST:
			return LABEL_YEAST
		ROLE_AIRFLOW:
			return LABEL_AIRFLOW
		ROLE_CIP:
			return LABEL_CIP
		ROLE_TRANSFER:
			return LABEL_TRANSFER
	return LABEL_TRANSFER


static func badge_for_role(role: String) -> String:
	for entry in LEGEND:
		if String(entry["role"]) == role:
			return String(entry["badge"])
	return "PIPE"


## Tagged CIP/transfer wins. Otherwise intake-only = airflow, exhaust = yeast,
## anything else is a transfer/outlet run.
static func classify_role(tagged: String, intake: bool, exhaust: bool) -> String:
	if tagged in ROLES:
		return tagged
	if intake and not exhaust:
		return ROLE_AIRFLOW
	if exhaust:
		return ROLE_YEAST
	return ROLE_TRANSFER


## `layer`: CaveState.LAYER_AIR ("air", the small pipes) or LAYER_VENT
## ("vent", the yeast vent ducts — always yeast).
static func role_for_cell(cs, cell: Vector3i, layer: String = "air") -> String:
	if cs == null:
		return ROLE_TRANSFER
	if layer == "vent":
		return ROLE_YEAST
	var tagged := ""
	if cs.has_method("pipe_role_at"):
		tagged = String(cs.pipe_role_at(cell.x, cell.y, cell.z))
	var intake := false
	var exhaust := false
	if cs.has_method("is_intake_cell"):
		intake = bool(cs.is_intake_cell(cell))
	if cs.has_method("is_exhaust_cell"):
		exhaust = bool(cs.is_exhaust_cell(cell))
	return classify_role(tagged, intake, exhaust)
