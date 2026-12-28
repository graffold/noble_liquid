# cuts_minigame.gd — run the still and make the CUTS while jarring (MoonshineState).
#
# The run comes off the still from left to right: HEADS (harsh, first off),
# HEARTS (the good stuff), TAILS (oily, last). A marker sweeps along the run;
# press A / E / Space to START keeping it, press again to STOP.
#   • keep more heads + tails  → MORE spirit, LOWER quality
#   • a tight cut on the hearts → less, top quality
#
# FOGGY (user 11-30): you don't SEE where the hearts are. You go by NOSE — what
# comes off the worm is described as it runs ("sharp, nail-polish", "clean and
# sweet", "wet cardboard"…). Near the change-overs the notes blur together
# (heads or hearts? hearts or tails?) and you have to decide. The fog narrows
# as you get a nose for it (runs made). After the run the bar shows where the
# hearts really were — that's how you learn.
# Live: how much you've kept so far, in gallons, and its rough proof.
# A recipe you've run before (or tested) has PENCIL MARKS where the notebook says
# the hearts start and end. Close, never exact: runs drift a little.
#   CutsMinigame.open(potential_quarts, mash_score, on_done, spirit_gal = -1, runs = 0, hearts_at = -1, noted_at = -1, extra = 0)
#   result = { start, end, hearts_start, hearts_end } or {} if cancelled.
class_name CutsMinigame
extends CanvasLayer

const RUN_SEC := 16.0
const REVEAL_SEC := 3.5
## How far either side of a change-over the notes blur (share of the run):
## green nose → seasoned nose.
const FOG_NEW := 0.12
const FOG_PRO := 0.03
const RUNS_TO_PRO := 10
const MARK_BLUR := 0.025          # half the width of a pencil mark
const NOTE_EVERY := 0.9          # seconds a nose note lasts

const HEADS_NOTES := ["sharp — nail-polish remover", "hot, solventy, stings the nose", "glue and green apple, harsh", "a headache in a jar"]
const HEARTS_NOTES := ["clean and sweet", "smooth, grain and a little fruit", "soft heat, rounds out on the tongue", "sweet corn, clean finish"]
const TAILS_NOTES := ["wet cardboard", "heavy, oily, cloudy at the edge", "flat and soapy", "wet dog, a greasy film"]
const FOG_HEADS_HEARTS := ["still a bit sharp… or is that fruit?", "the bite's going — mostly", "sweet under a little sting", "hard to say — getting cleaner?"]
const FOG_HEARTS_TAILS := ["sweet, but going flat?", "a little heavy… or just warm?", "fading — a hint of cardboard?", "still smooth… mostly"]

var potential: float = 0.0
var mash_score: float = 0.5
var spirit_gal: float = -1.0
var runs: int = 0
var hearts_at: float = -1.0      # where this recipe's hearts start, give or take (-1 = anywhere)
var extra: float = 0.0           # how much wider this still makes the hearts
var noted_at: float = -1.0       # where the notebook has them (-1 = no notes)
var on_done: Callable = Callable()
var hearts_start: float = 0.35
var hearts_end: float = 0.72
var pos: float = 0.0
var cut_start: float = -1.0
var cut_end: float = -1.0
var revealed: bool = false
var _done: bool = false
var _view: Control = null
var _info: Label = null
var _nose: Label = null
var _note: String = ""
var _note_t: float = 0.0
var _reveal_t: float = 0.0

static func open(potential_jars: float, score: float, done: Callable, spirit: float = -1.0, runs_made: int = 0, hearts: float = -1.0, noted: float = -1.0, wider: float = 0.0) -> CutsMinigame:
	var tree := Engine.get_main_loop() as SceneTree
	var m := CutsMinigame.new()
	m.name = "CutsMinigame"
	m.potential = potential_jars
	m.mash_score = score
	m.on_done = done
	m.spirit_gal = spirit if spirit > 0.0 else potential_jars * Moonshine.QUART_GAL
	m.runs = runs_made
	m.hearts_at = hearts
	m.noted_at = noted
	m.extra = wider
	tree.current_scene.add_child(m)
	return m

func fog() -> float:
	return lerpf(FOG_NEW, FOG_PRO, clampf(float(runs) / float(RUNS_TO_PRO), 0.0, 1.0))

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	# where the hearts fall this run: a cleaner mash widens them
	hearts_start = randf_range(0.22, 0.36)
	if hearts_at >= 0.0:
		hearts_start = hearts_at + randf_range(-Moonshine.HEADS_DRIFT, Moonshine.HEADS_DRIFT)
	hearts_end = hearts_start + Moonshine.hearts_width(mash_score) + extra
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(dim, true)   # 12-08 chalkboard look instead of a black screen
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -320; panel.offset_right = 320; panel.offset_top = -190; panel.offset_bottom = 190
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var t := Label.new()
	t.text = "Run the Still — Make Your Cuts"
	t.add_theme_font_size_override("font_size", 20)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.9, 0.75, 0.45))
	v.add_child(t)
	_nose = Label.new()
	_nose.add_theme_font_size_override("font_size", 17)
	_nose.add_theme_color_override("font_color", Color(0.95, 0.92, 0.8))
	_nose.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_nose.custom_minimum_size = Vector2(0, 26)
	v.add_child(_nose)
	_view = RunBar.new()
	_view.game = self
	_view.custom_minimum_size = Vector2(0, 110)
	v.add_child(_view)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 13)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info)
	_next_note()
	_update_info()

## What the nose says at the marker: true zone, unless you're inside the fog of
## a change-over — then the notes blur.
func zone_at(x: float) -> String:
	var f := fog()
	if absf(x - hearts_start) < f:
		return "fog_hh"
	if absf(x - hearts_end) < f:
		return "fog_ht"
	if x < hearts_start:
		return "heads"
	if x < hearts_end:
		return "hearts"
	return "tails"

func _next_note() -> void:
	var pool: Array = {"heads": HEADS_NOTES, "hearts": HEARTS_NOTES, "tails": TAILS_NOTES,
			"fog_hh": FOG_HEADS_HEARTS, "fog_ht": FOG_HEARTS_TAILS}[zone_at(pos)]
	_note = str(pool[randi() % pool.size()])
	_note_t = NOTE_EVERY
	if _nose:
		_nose.text = "The nose: \"%s\"" % _note

## Gallons + proof kept so far.
func kept_now() -> Dictionary:
	if cut_start < 0.0:
		return {"gal": 0.0, "proof": 0.0, "quarts": 0}
	return Moonshine.cut_volume(spirit_gal, cut_start, cut_end if cut_end >= 0.0 else pos)

func _update_info() -> void:
	if _info == null:
		return
	var off := Moonshine.cut_volume(spirit_gal, 0.0, pos)
	if revealed:
		var k := kept_now()
		_info.text = "There's where the hearts really were. You kept %.1f gal at ~%d proof (%d quarts).\nPress A / E to finish." % [float(k.gal), int(k.proof), int(k.quarts)]
	elif cut_start < 0.0:
		_info.text = "Off the still so far: %.1f gal of ~%.1f.  Not keeping yet — press A / E / Space when it smells right.\n%s" % [float(off.gal), spirit_gal,
				"The pencil marks are from your notes: about where the hearts start and end." if noted_at >= 0.0 else "More heads + tails = more spirit, worse spirit."]
	else:
		var k2 := kept_now()
		_info.text = "KEEPING: %.1f gal at ~%d proof (%d quarts) — press again to STOP when it turns." % [float(k2.gal), int(k2.proof), int(k2.quarts)]

func _process(delta: float) -> void:
	if revealed:
		_reveal_t -= delta
		if _reveal_t <= 0.0:
			_close_view()
		return
	if _done:
		return
	advance(delta)
	_note_t -= delta
	if _note_t <= 0.0:
		_next_note()
	_update_info()
	_view.queue_redraw()

## Move the run along (tests drive this directly).
func advance(delta: float) -> void:
	if _done:
		return
	pos = minf(pos + delta / RUN_SEC, 1.0)
	if pos >= 1.0:
		if cut_start >= 0.0 and cut_end < 0.0:
			cut_end = 1.0
		_finish()

## Press: start the cut, then stop it (then: done with the reveal).
func press() -> void:
	if revealed:
		_close_view()
		return
	if _done:
		return
	if cut_start < 0.0:
		cut_start = pos
	elif cut_end < 0.0:
		cut_end = pos
		_finish()
	_update_info()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and cut_start < 0.0 and not _done:
		get_viewport().set_input_as_handled()
		_done = true
		_report({})
		_close_view()
		return
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		press()

func _finish() -> void:
	if _done:
		return
	_done = true
	var res := {}
	if cut_start >= 0.0:
		res = {"start": cut_start, "end": maxf(cut_end, cut_start), "hearts_start": hearts_start, "hearts_end": hearts_end}
	_report(res)
	if res.is_empty():
		_close_view()
		return
	# show where the hearts really were (the run's already graded)
	revealed = true
	_reveal_t = REVEAL_SEC
	if _nose:
		_nose.text = "Heads ended at %d%% of the run, tails started at %d%%." % [int(hearts_start * 100.0), int(hearts_end * 100.0)]
	_update_info()
	if _view:
		_view.queue_redraw()

func _report(res: Dictionary) -> void:
	var cb := on_done
	on_done = Callable()
	if cb.is_valid():
		cb.call(res)

func _close_view() -> void:
	if is_queued_for_deletion():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

## The run bar: a plain copper gradient while it runs (no labels — use your
## nose); after the run it shows heads | hearts | tails.
class RunBar extends Control:
	var game = null
	func _draw() -> void:
		if game == null:
			return
		var f := ThemeDB.fallback_font
		var r := Rect2(20, 26, size.x - 40, 40)
		if game.revealed:
			var hx1: float = r.position.x + r.size.x * game.hearts_start
			var hx2: float = r.position.x + r.size.x * game.hearts_end
			draw_rect(Rect2(r.position.x, r.position.y, hx1 - r.position.x, r.size.y), Color(0.75, 0.25, 0.2))
			draw_rect(Rect2(hx1, r.position.y, hx2 - hx1, r.size.y), Color(0.25, 0.6, 0.7))
			draw_rect(Rect2(hx2, r.position.y, r.end.x - hx2, r.size.y), Color(0.75, 0.6, 0.2))
			draw_string(f, Vector2(r.position.x, r.position.y - 8), "HEADS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.6, 0.5))
			draw_string(f, Vector2((hx1 + hx2) * 0.5 - 25, r.position.y - 8), "HEARTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.6, 0.9, 1.0))
			draw_string(f, Vector2(r.end.x - 45, r.position.y - 8), "TAILS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.85, 0.5))
		else:
			# what's come off so far: clear → faintly cloudy; the rest still to come
			var done_x: float = r.position.x + r.size.x * game.pos
			for i in 24:
				var a: float = float(i) / 24.0
				var x0: float = r.position.x + r.size.x * a
				var w: float = r.size.x / 24.0 + 1.0
				var col := Color(0.55, 0.4, 0.25).lerp(Color(0.72, 0.58, 0.38), a)
				if x0 > done_x:
					col = col.darkened(0.55)
				draw_rect(Rect2(x0, r.position.y, w, r.size.y), col)
			draw_string(f, Vector2(r.position.x, r.position.y - 8), "first off the worm", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.8, 0.75, 0.65))
			draw_string(f, Vector2(r.end.x - 70, r.position.y - 8), "last drops", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.8, 0.75, 0.65))
		# the notebook's marks, for this recipe and this mash
		if game.noted_at >= 0.0:
			for m in [[game.noted_at, "start"], [game.noted_at + Moonshine.hearts_width(game.mash_score) + game.extra, "stop"]]:
				var mark: float = r.position.x + r.size.x * float(m[0])
				var half: float = r.size.x * MARK_BLUR
				draw_rect(Rect2(mark - half, r.position.y - 4, half * 2.0, r.size.y + 8), Color(1.0, 0.95, 0.7, 0.3))
				if not game.revealed:
					draw_string(f, Vector2(mark - 30, r.position.y - 8), str(m[1]), HORIZONTAL_ALIGNMENT_CENTER, 60, 12, Color(1.0, 0.95, 0.7))
		# what's been kept
		if game.cut_start >= 0.0:
			var a2: float = r.position.x + r.size.x * game.cut_start
			var e: float = game.cut_end if game.cut_end >= 0.0 else game.pos
			var b: float = r.position.x + r.size.x * e
			draw_rect(Rect2(a2, r.position.y + r.size.y + 6, b - a2, 10), Color(0.95, 0.95, 0.9))
			draw_string(f, Vector2(a2, r.position.y + r.size.y + 32), "kept", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.85, 0.8))
		# the run marker
		if not game.revealed:
			var mx: float = r.position.x + r.size.x * game.pos
			draw_line(Vector2(mx, r.position.y - 4), Vector2(mx, r.end.y + 4), Color.WHITE, 3.0)
		draw_rect(r, Color(0.9, 0.9, 0.85, 0.8), false, 1.5)
