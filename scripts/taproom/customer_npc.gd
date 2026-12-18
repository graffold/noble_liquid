# customer_npc.gd
extends CharacterBody2D
class_name CustomerNPC

enum CustomerState { ENTERING, WAITING, ORDERING, DRINKING, LEAVING, SATISFIED, ANGRY }

@export var borough: int = 3  # VISTA_POINT
@export var walk_speed: float = 60.0

signal customer_rated(npc: CustomerNPC, rating: float, tip: float)
signal customer_left(npc: CustomerNPC)

var state: int = CustomerState.ENTERING
var beer_style_preference: String = ""
var sweetness_preference: float   = 0.5
var patience: float   = 120.0
var _patience_timer: float = 0.0
var current_beer_quality: float = 0.0
var current_body_score: float   = 0.5
var rating_given: float = 0.0
var tip_given: float    = 0.0

func _ready() -> void:
	_randomize_preferences()

func _randomize_preferences() -> void:
	match borough:
		1: sweetness_preference = randf_range(0.10, 0.40)  # THE_HEIGHTS
		2: sweetness_preference = randf_range(0.40, 0.80)  # CLONEWOOD
		0: sweetness_preference = randf_range(0.30, 0.70)  # MAPLE_MEADOWS
		3: sweetness_preference = randf_range(0.10, 0.90)  # VISTA_POINT
		4: sweetness_preference = randf_range(0.20, 0.50)  # CRYSTAL_OASIS

func _process(delta: float) -> void:
	if state == CustomerState.WAITING:
		_patience_timer += delta
		if _patience_timer >= patience:
			_leave_angry()

func serve_beer(quality_score: float, body_sc: float) -> void:
	current_beer_quality = quality_score
	current_body_score   = body_sc
	state = CustomerState.DRINKING
	_patience_timer = 0.0
	# Wait then rate
	var timer = get_tree().create_timer(randf_range(30.0, 60.0))
	await timer.timeout
	if is_instance_valid(self):
		_calculate_rating()

func _calculate_rating() -> void:
	var rating = current_beer_quality / 100.0 * 8.0
	var sweetness_diff = abs(current_body_score - sweetness_preference)
	if sweetness_diff < 0.1:
		rating += 1.5
	elif sweetness_diff < 0.25:
		rating += 0.75
	var style = BeerStyleDatabase.get_style(beer_style_preference)
	if style:
		var pop = style.popularity_for_borough(borough)
		rating += (pop / 10.0) * 1.5
	rating = clamp(rating, 0.0, 10.0)
	rating_given = rating
	tip_given    = _calculate_tip(rating)
	state = CustomerState.LEAVING
	customer_rated.emit(self, rating_given, tip_given)
	var timer2 = get_tree().create_timer(5.0)
	await timer2.timeout
	if is_instance_valid(self):
		customer_left.emit(self)
		queue_free()

func _calculate_tip(rating: float) -> float:
	if rating >= 9.0: return randf_range(3.0, 6.0)
	if rating >= 7.0: return randf_range(1.0, 3.0)
	if rating >= 5.0: return randf_range(0.0, 1.0)
	return 0.0

func _leave_angry() -> void:
	state = CustomerState.ANGRY
	customer_rated.emit(self, 1.0, 0.0)
	customer_left.emit(self)
	queue_free()
