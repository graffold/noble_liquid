# taproom_manager.gd
extends Node
class_name TaproomManager

signal customer_arrived(customer: Node)
signal daily_summary(revenue: float, avg_rating: float, customers_served: int)

@export var max_customers: int = 10
@export var spawn_interval_sec: float = 45.0
@export var customer_scene: PackedScene

var active_customers: Array = []
var bright_tanks: Array     = []
var _spawn_timer: float     = 0.0
var _daily_revenue: float   = 0.0
var _daily_ratings: Array   = []
var _customers_served: int  = 0

func _process(delta: float) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or gm.current_state != gm.GameState.PLAYING:
		return
	_spawn_timer += delta
	if _spawn_timer >= spawn_interval_sec and active_customers.size() < max_customers:
		_spawn_timer = 0.0
		_spawn_customer()

func _spawn_customer() -> void:
	if not customer_scene:
		return
	var npc = customer_scene.instantiate()
	npc.borough = randi() % 5
	add_child(npc)
	active_customers.append(npc)
	if npc.has_signal("customer_rated"):
		npc.customer_rated.connect(_on_customer_rated)
	if npc.has_signal("customer_left"):
		npc.customer_left.connect(_on_customer_left)
	customer_arrived.emit(npc)

func _on_customer_rated(_npc: Node, rating: float, tip: float) -> void:
	_daily_ratings.append(rating)
	_daily_revenue += tip
	_customers_served += 1
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("add_money"):
		em.add_money(tip + 7.0)
		if em.has_method("note_taproom_income"):
			em.note_taproom_income(tip + 7.0)

func _on_customer_left(_npc: Node) -> void:
	active_customers.erase(_npc)

func tick_day() -> void:
	var avg_rating = 0.0
	if _daily_ratings.size() > 0:
		for r in _daily_ratings:
			avg_rating += r
		avg_rating /= _daily_ratings.size()
	daily_summary.emit(_daily_revenue, avg_rating, _customers_served)
	_daily_revenue    = 0.0
	_daily_ratings.clear()
	_customers_served = 0
