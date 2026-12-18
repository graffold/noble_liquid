# brewer_visit_spawner.gd — drop into a scene to have the next un-met come-to-you
# brewer show up at this node's position. One visitor at a time; once you talk to
# them (their first meeting fires, marking them met), the next one arrives on your
# next visit to this scene. See BrewerVisits / FirstMeetings / NpcAppearances.
#
# Lesson visitors (LessonRunner) jump the queue the moment their lesson is ready
# — checked every few seconds, so e.g. Brad turns up the morning your tank's
# harvest goes Optimal even if you never left the brewery — and brewers whose
# first meeting IS a lesson never arrive early through the normal queue.
extends Node2D
class_name BrewerVisitSpawner

## Wander a little away from the exact spawn point so they don't stand on a door.
@export var spawn_jitter: float = 24.0

const LESSON_CHECK_SECONDS := 5.0

var _visitor: Node = null
var _lesson_check: float = 0.0

func _ready() -> void:
	var lr = get_node_or_null("/root/LessonRunner")
	var due: String = lr.visitor_due() if lr else ""
	if due != "":
		_spawn(due)
		return
	var rel = get_node_or_null("/root/BrewerRelations")
	var who := BrewerVisits.next_unmet(rel, lr.gated_visitors() if lr else [])
	if who == "":
		return
	_spawn(who)

func _process(delta: float) -> void:
	_lesson_check -= delta
	if _lesson_check > 0.0:
		return
	_lesson_check = LESSON_CHECK_SECONDS
	var lr = get_node_or_null("/root/LessonRunner")
	if lr == null:
		return
	var due: String = lr.visitor_due()
	if due == "":
		return
	if _visitor and is_instance_valid(_visitor):
		if NpcAppearances.canonical(String(_visitor.npc_name)) == due:
			return
		_visitor.queue_free()
	_spawn(due)

func _spawn(who: String) -> void:
	var pos := global_position + Vector2(
		randf_range(-spawn_jitter, spawn_jitter),
		randf_range(-spawn_jitter, spawn_jitter))
	_visitor = NpcAppearances.spawn(who, self, pos)
