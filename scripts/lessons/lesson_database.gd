# lesson_database.gd — every NPC lesson, by id. Each lesson lives in its own
# file under scripts/lessons/lessons/ (static func data() -> Dictionary) and is
# listed here. Format: see LessonRunner's header and [[lesson-brad-yeast-harvest]].
class_name LessonDatabase

const LESSONS := {
	"ron_brewing_tutorial": preload("res://scripts/lessons/lessons/ron_brewing_tutorial.gd"),
	"ron_first_taproom_shift": preload("res://scripts/lessons/lessons/ron_first_taproom_shift.gd"),
	"otis_hop_yard": preload("res://scripts/lessons/lessons/otis_hop_yard.gd"),
	"liz_friday_rush": preload("res://scripts/lessons/lessons/liz_friday_rush.gd"),
	"brad_yeast_harvest": preload("res://scripts/lessons/lessons/brad_yeast_harvest.gd"),
	"liz_hiring": preload("res://scripts/lessons/lessons/liz_hiring.gd"),
	"ron_bright_tank": preload("res://scripts/lessons/lessons/ron_bright_tank.gd"),
	"brad_theo_cave": preload("res://scripts/lessons/lessons/brad_theo_cave.gd"),
	"brad_wren_yeast_vents": preload("res://scripts/lessons/lessons/brad_wren_yeast_vents.gd"),
	"wren_coolship_collab": preload("res://scripts/lessons/lessons/wren_coolship_collab.gd"),
	"misty_forest": preload("res://scripts/lessons/lessons/misty_forest.gd"),
	"warwick_release": preload("res://scripts/lessons/lessons/warwick_release.gd"),
	"theo_mythical_still": preload("res://scripts/lessons/lessons/theo_mythical_still.gd"),
	"theo_still_howto": preload("res://scripts/lessons/lessons/theo_still_howto.gd"),
}

static var _cache: Dictionary = {}

static func ids() -> Array:
	return LESSONS.keys()

static func get_lesson(id: String) -> Dictionary:
	if not _cache.has(id):
		if not LESSONS.has(id):
			return {}
		_cache[id] = LESSONS[id].data()
	return _cache[id]
