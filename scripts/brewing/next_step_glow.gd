# next_step_glow.gd
# A pulsing gold glow on a tank whose NEXT step is due (user 12-13: "the tank glow
# when it's time for a new step") — diacetyl clean → cool it, yeast ready → harvest,
# harvested → cold crash, beer ready → filter. Same gold as WorldPickHighlight so
# "gold = look here" reads the same everywhere.
# FermentorInteraction calls NextStepGlow.set_on(tank, due) from its label tick.
extends Node2D
class_name NextStepGlow

const GOLD := Color(1.0, 0.82, 0.30)
## (user 12-13 follow-up: "flashing way too fast — a calm cozy game; a calm glow fading in
## and out slowly") one slow breath every BREATH_SECS, eased so it lingers at the soft
## end, and it fades in from nothing when a step comes due instead of popping on.
const BREATH_SECS := 4.5
const FADE_IN_SECS := 1.5

var _t: float = 0.0
var _tank: Node2D

static func set_on(tank: Node2D, on: bool) -> void:
	var g = tank.get_node_or_null("NextStepGlow") as NextStepGlow
	if not on:
		if g:
			g.queue_free()
		return
	if g == null:
		g = NextStepGlow.new()
		g.name = "NextStepGlow"
		g._tank = tank
		g.z_index = 2
		tank.add_child(g)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if _tank == null or not is_instance_valid(_tank):
		return
	# The tank's drawn art in world space → this node's local space.
	var wr: Rect2 = WorldPickHighlight.world_rect(_tank)
	var inv := get_global_transform().affine_inverse()
	var r := Rect2(inv * wr.position, inv.basis_xform(wr.size)).abs()
	# 0..1, starts dim, eased (smoothstep) so it drifts rather than blinks
	var s: float = 0.5 - 0.5 * cos(_t * TAU / BREATH_SECS)
	var pulse: float = s * s * (3.0 - 2.0 * s)
	var fade_in: float = clampf(_t / FADE_IN_SECS, 0.0, 1.0)
	var k: float = (0.35 + 0.65 * pulse) * fade_in       # never fully off — a steady soft presence
	# soft outer halo, wide and faint
	for i in 5:
		draw_rect(r.grow(2.0 + 3.5 * i), Color(GOLD, (0.12 - 0.022 * i) * k), false, 3.5)
	draw_rect(r, Color(GOLD, 0.07 * k), true)
	draw_rect(r.grow(1.0), Color(GOLD, 0.32 * k), false, 2.0)
