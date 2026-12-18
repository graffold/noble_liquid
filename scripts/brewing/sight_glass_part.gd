# sight_glass_part.gd — Sight Glass (inline transparent window)
# 2 ports (inline). Lets the player see what's flowing through the pathway.
# Helpful for yeast harvesting (see when dirty yeast stops and clean yeast starts)
# and for monitoring transfers.
#
# The glass section changes color based on what's flowing:
#   - Empty/clear:  pale blue tint
#   - Yeast (dirty): murky brown
#   - Yeast (clean): creamy white
#   - Beer:         amber
#   - CIP chemicals: bright green
extends ConnectablePart
class_name SightGlassPart

const GLASS_WIDTH: float = 15.0
const GLASS_HEIGHT: float = 9.0
const FRAME_WIDTH: float = 2.0

## Flow appearance — set by the flow system when liquid moves through
enum FlowType { EMPTY, YEAST_DIRTY, YEAST_CLEAN, BEER, CIP_CHEMICAL, WATER }
var current_flow: int = FlowType.EMPTY

const FLOW_COLORS: Dictionary = {
	FlowType.EMPTY:        Color(0.65, 0.78, 0.88, 0.4),   # pale blue (glass)
	FlowType.YEAST_DIRTY:  Color(0.50, 0.40, 0.25, 0.8),   # murky brown
	FlowType.YEAST_CLEAN:  Color(0.90, 0.85, 0.70, 0.8),   # creamy white
	FlowType.BEER:         Color(0.75, 0.55, 0.15, 0.8),   # amber
	FlowType.CIP_CHEMICAL: Color(0.30, 0.75, 0.35, 0.7),   # bright green
	FlowType.WATER:        Color(0.50, 0.70, 0.85, 0.5),   # clear blue
}

func _ready() -> void:
	part_key = "sight_glass_part"
	super._ready()

## 0 = horizontal run, 1 = upright (e.g. on a tank's drop pipe).
@export var orientation: int = 0

func _raw_port_positions() -> Array:
	var h: float = GLASS_WIDTH / 2.0 + FRAME_WIDTH + PORT_RADIUS
	if orientation == 1:
		return [Vector2(0, -h), Vector2(0, h)]
	return [
		Vector2(-h, 0),  # Inlet (left)
		Vector2(h, 0),   # Outlet (right)
	]

func _flat_rotation() -> float:
	return PI * 0.5 if orientation == 1 else 0.0

func _process(delta: float) -> void:
	super._process(delta)

	# Auto-detect flow from FlowVisualizer metadata
	if has_meta("flow_active") and get_meta("flow_active"):
		var fluid = get_meta("fluid_type") if has_meta("fluid_type") else ""
		match fluid:
			"beer":        set_flow(FlowType.BEER)
			"water":       set_flow(FlowType.WATER)
			"cip_caustic", "cip_acid", "cip_rinse":
				set_flow(FlowType.CIP_CHEMICAL)
			"yeast_dirty": set_flow(FlowType.YEAST_DIRTY)
			"yeast_clean": set_flow(FlowType.YEAST_CLEAN)
			_:
				if current_flow == FlowType.EMPTY:
					set_flow(FlowType.BEER)  # default to beer if type unknown
	elif has_meta("flow_active") and not get_meta("flow_active"):
		if current_flow != FlowType.EMPTY:
			clear_flow()

func _draw_part() -> void:
	var is_flow_active: bool = has_meta("flow_active") and get_meta("flow_active")

	# Left steel frame
	var left_frame = Rect2(
		-GLASS_WIDTH / 2.0 - FRAME_WIDTH, -GLASS_HEIGHT / 2.0,
		FRAME_WIDTH, GLASS_HEIGHT
	)
	draw_rect(left_frame, PART_COLOR, true)
	draw_rect(left_frame, PART_COLOR.darkened(0.3), false, 1.5)

	# Right steel frame
	var right_frame = Rect2(
		GLASS_WIDTH / 2.0, -GLASS_HEIGHT / 2.0,
		FRAME_WIDTH, GLASS_HEIGHT
	)
	draw_rect(right_frame, PART_COLOR, true)
	draw_rect(right_frame, PART_COLOR.darkened(0.3), false, 1.5)

	# Glass section (transparent window showing flow)
	var glass_rect = Rect2(
		-GLASS_WIDTH / 2.0, -GLASS_HEIGHT / 2.0,
		GLASS_WIDTH, GLASS_HEIGHT
	)
	var flow_col = FLOW_COLORS.get(current_flow, FLOW_COLORS[FlowType.EMPTY])
	draw_rect(glass_rect, flow_col, true)

	# Glass border — green when flow is active, blue otherwise
	var border_col = Color(0.30, 0.80, 0.45, 0.7) if is_flow_active else Color(0.75, 0.82, 0.90, 0.6)
	draw_rect(glass_rect, border_col, false, 2.0 if is_flow_active else 1.5)

	# Highlight reflection on glass
	var highlight_rect = Rect2(
		-GLASS_WIDTH / 2.0 + 3, -GLASS_HEIGHT / 2.0 + 2,
		GLASS_WIDTH - 6, 4
	)
	draw_rect(highlight_rect, Color(1.0, 1.0, 1.0, 0.15), true)

	# Label
	var label_col = Color(0.30, 0.80, 0.45, _current_alpha) if is_flow_active else Color(0.65, 0.78, 0.88, _current_alpha)
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		Vector2(-16, -GLASS_HEIGHT / 2.0 - 4), "Sight Glass",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, label_col)

## Set what's currently flowing through the sight glass.
func set_flow(flow_type: int) -> void:
	current_flow = flow_type
	queue_redraw()

## Clear the flow display.
func clear_flow() -> void:
	current_flow = FlowType.EMPTY
	queue_redraw()
