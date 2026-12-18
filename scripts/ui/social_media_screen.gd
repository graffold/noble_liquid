# social_media_screen.gd — root of the Marketing screen (a CanvasLayer).
# Launched from the Brewer's Desk computer's Marketing tab, following the same
# pattern as staff_screen.gd (a code-built CanvasLayer that emits `closed`).
#
# Three columns:
#   LEFT   — pick a post type (grouped by category).
#   MIDDLE — pick the target borough, and (if the post needs a picture) stage the
#            shot: choose a subject + a backdrop. Backdrop drives photo quality.
#   RIGHT  — projected reach / followers / awareness / hype + time cost, a promise
#            warning when relevant, and the Post button.
#
# All numbers come from SocialMediaState — this screen never does the math itself.
extends CanvasLayer

signal closed

# (12-17) Lauter look, palette "Hop Garden": these read on the light background.
const LS = preload("res://scripts/ui/lauter_style.gd")
const LAUTER_SPLASH = preload("res://scripts/ui/lauter_splash.gd")
const COL_HEADER := Color("4E7A2E")
const COL_DIM    := Color("6C7A58")
const COL_GOOD   := Color("3F8A3A")
const COL_WARN   := Color("B9741C")
const COL_BAD    := Color("B8453A")

## POST TYPES: these three need a future day picked (the day their traffic
## bump lands), not just a borough. Style Spotlight applies same-day instead.
const TARGET_DAY_POST_IDS := ["weekend_event_post", "borough_spotlight", "viral_campaign"]

const FEED_SCREEN := preload("res://scripts/ui/social_feed_screen.gd")

var _sm                                     # SocialMediaState
var _post_id: String = ""
var _borough: String = "the_heights"
var _subject: String = ""
var _backdrop: String = "plain"

var borough_option: OptionButton
var subject_box: VBoxContainer
var subject_option: OptionButton
var backdrop_box: VBoxContainer
var backdrop_option: OptionButton
var proj_label: RichTextLabel
var promise_label: Label
var post_button: Button
var post_title_label: Label
var post_blurb_label: Label
var taplist_box: VBoxContainer
var taplist_count_label: Label
var day_box: VBoxContainer
var day_spin: SpinBox
var schedule_box: VBoxContainer
var schedule_spin: SpinBox
var schedule_button: Button
var history_list: VBoxContainer

const PHOTO_EDITOR := preload("res://scripts/ui/post_photo_editor.gd")
var photo_box: VBoxContainer
var photo_thumb: PostPhotoView
var photo_hint: Label
var _photo: Dictionary = {}        # the staged shot for a beer post (PostPhoto), {} if none
var _shot_photo: Dictionary = {}   # a camera-roll photo for teaser / brew day / we grew this
var photo_edit_btn: Button
var roll_btn: Button
var shoot_btn: Button
const AUTO_CAPTIONS := ["Something's brewing…", "Brew day.", "We grew this.", "Malted it ourselves.",
	"Out on deliveries.", "Down in the cave.", "Into the woods.", ""]
const SHOT_CAPTIONS := {
	"teaser": "Something's brewing…", "brew_day": "Brew day.", "farm_to_glass": "We grew this.",
}

var _beer_entries: Array = []      # available beers behind the single-beer picker
var _subject_entry: Dictionary = {}# the chosen single beer (name/source/ready/quality)
var _taplist: Array = []           # selected beer entries for a tap-list post


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 90
	_sm = get_node_or_null("/root/SocialMediaState")
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()
	# Default to the first post so the screen isn't empty.
	if _sm and not _sm.available_posts().is_empty():
		_select_post(_sm.available_posts()[0]["id"])
	_refresh_history()
	# The short "opening the app" screen plays on top while this one is ready underneath.
	add_child(LAUTER_SPLASH.new())


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	LS.backdrop(bg)   # sage with hop-green bubbles: Lauter has its own look

	var frame := PanelContainer.new()
	frame.anchor_right = 1.0
	frame.anchor_bottom = 1.0
	frame.offset_left = 40; frame.offset_top = 30
	frame.offset_right = -40; frame.offset_bottom = -30
	frame.theme = LS.build_theme()
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)

	# ── Header ──
	var header := HBoxContainer.new()
	var top_bar := LS.top_bar()   # hop-green bar so the pint's foam stands out
	root.add_child(top_bar)
	top_bar.add_child(header)
	header.add_child(LS.brand())   # typing pint + "lauter" plate + tagline
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var followers_lbl := Label.new()
	followers_lbl.text = _followers_summary()
	followers_lbl.add_theme_font_size_override("font_size", 12)
	followers_lbl.add_theme_color_override("font_color", LS.TOP_SUB)
	header.add_child(followers_lbl)
	# The living FEED (SocialFeed) — rival posts, fans, nitpickers, messages.
	var feed_btn := Button.new()
	var sfeed = get_node_or_null("/root/SocialFeed")
	var nits: int = sfeed.open_nits().size() if sfeed and sfeed.has_method("open_nits") else 0
	feed_btn.text = "📱  Feed" + ("  ⚠%d" % nits if nits > 0 else "")
	feed_btn.pressed.connect(_open_feed)
	header.add_child(feed_btn)
	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.pressed.connect(_on_close)
	header.add_child(close_btn)

	# Keep the header pieces their natural height, centred in the green bar.
	for c in header.get_children():
		(c as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	root.add_child(HSeparator.new())

	# ── Three columns ──
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	root.add_child(cols)

	# LEFT — post types
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 4)
	cols.add_child(left)
	var left_title := Label.new()
	left_title.text = "What kind of post?"
	left_title.add_theme_font_size_override("font_size", 15)
	left_title.add_theme_color_override("font_color", COL_HEADER)
	LS.heading(left_title, 19, COL_HEADER)
	left.add_child(left_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)

	if _sm:
		var last_cat := ""
		for p in _sm.available_posts():
			if p["cat"] != last_cat:
				last_cat = p["cat"]
				var cat_lbl := Label.new()
				cat_lbl.text = "— %s —" % last_cat
				cat_lbl.add_theme_font_size_override("font_size", 11)
				cat_lbl.add_theme_color_override("font_color", COL_DIM)
				list.add_child(cat_lbl)
			var btn := Button.new()
			btn.text = p["label"]
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.custom_minimum_size = Vector2(0, 30)
			var pid: String = p["id"]
			btn.pressed.connect(func(): _select_post(pid))
			list.add_child(btn)

	# MIDDLE — target + photo composer
	var mid := VBoxContainer.new()
	mid.custom_minimum_size = Vector2(320, 0)
	mid.add_theme_constant_override("separation", 8)
	cols.add_child(mid)

	post_title_label = Label.new()
	post_title_label.add_theme_font_size_override("font_size", 17)
	post_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mid.add_child(post_title_label)
	post_blurb_label = Label.new()
	post_blurb_label.add_theme_font_size_override("font_size", 12)
	post_blurb_label.add_theme_color_override("font_color", COL_DIM)
	post_blurb_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mid.add_child(post_blurb_label)

	mid.add_child(HSeparator.new())

	var target_lbl := Label.new()
	target_lbl.text = "Where are you marketing it?"
	target_lbl.add_theme_font_size_override("font_size", 13)
	mid.add_child(target_lbl)
	borough_option = OptionButton.new()
	if _sm:
		for i in _sm.BOROUGHS.size():
			var bid: String = _sm.BOROUGHS[i]
			borough_option.add_item(_sm.borough_name(bid), i)
	borough_option.item_selected.connect(_on_borough_selected)
	mid.add_child(borough_option)
	# default selection = the_heights (index 1)
	borough_option.select(1)

	# Photo composer (shown only when the post needs a picture)
	subject_box = VBoxContainer.new()
	subject_box.add_theme_constant_override("separation", 4)
	mid.add_child(subject_box)
	var subj_lbl := Label.new()
	subj_lbl.text = "📷 Add a picture — subject:"
	subj_lbl.add_theme_font_size_override("font_size", 13)
	subject_box.add_child(subj_lbl)
	subject_option = OptionButton.new()
	subject_option.item_selected.connect(_on_subject_selected)
	subject_box.add_child(subject_option)

	backdrop_box = VBoxContainer.new()
	backdrop_box.add_theme_constant_override("separation", 4)
	mid.add_child(backdrop_box)
	var back_lbl := Label.new()
	back_lbl.text = "Backdrop (better backdrop = better shot, more time):"
	back_lbl.add_theme_font_size_override("font_size", 13)
	back_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	backdrop_box.add_child(back_lbl)
	backdrop_option = OptionButton.new()
	if _sm:
		for i in _sm.BACKDROPS.size():
			if _sm.spot_locked(str(_sm.BACKDROPS[i]["id"])):
				continue          # a Heights spot you have not driven past yet
			backdrop_option.add_item(_sm.BACKDROPS[i]["label"])
			backdrop_option.set_item_metadata(backdrop_option.item_count - 1, str(_sm.BACKDROPS[i]["id"]))
	backdrop_option.item_selected.connect(_on_backdrop_selected)
	backdrop_box.add_child(backdrop_option)
	if _sm and _sm.spots_hint() != "":
		var spot_lbl := Label.new()
		spot_lbl.text = _sm.spots_hint()
		spot_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		spot_lbl.add_theme_font_size_override("font_size", 12)
		spot_lbl.add_theme_color_override("font_color", Color("8A6A2E"))
		backdrop_box.add_child(spot_lbl)

	# The photo itself — a live preview of the post + the Photo Studio button.
	photo_box = VBoxContainer.new()
	photo_box.add_theme_constant_override("separation", 4)
	photo_box.visible = false
	mid.add_child(photo_box)
	var thumb_row := HBoxContainer.new()
	thumb_row.add_theme_constant_override("separation", 8)
	photo_box.add_child(thumb_row)
	photo_thumb = PostPhotoView.new()
	photo_thumb.set_render_px(400)
	photo_thumb.custom_minimum_size = Vector2(190, 190)
	photo_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_row.add_child(photo_thumb)
	var thumb_side := VBoxContainer.new()
	thumb_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	thumb_row.add_child(thumb_side)
	var edit_btn := Button.new()
	edit_btn.text = "🎨  Edit photo…"
	edit_btn.custom_minimum_size = Vector2(0, 40)
	edit_btn.pressed.connect(_open_photo_editor)
	thumb_side.add_child(edit_btn)
	photo_edit_btn = edit_btn
	roll_btn = Button.new()
	roll_btn.text = "🖼  Camera roll…"
	roll_btn.custom_minimum_size = Vector2(0, 34)
	roll_btn.pressed.connect(_open_camera_roll)
	thumb_side.add_child(roll_btn)
	shoot_btn = Button.new()
	shoot_btn.text = "📸  Shoot it now"
	shoot_btn.custom_minimum_size = Vector2(0, 34)
	shoot_btn.pressed.connect(_shoot_now)
	thumb_side.add_child(shoot_btn)
	photo_hint = Label.new()
	photo_hint.add_theme_font_size_override("font_size", 11)
	photo_hint.add_theme_color_override("font_color", COL_DIM)
	photo_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	thumb_side.add_child(photo_hint)

	# Tap-list multi-select (shown only for the "Come and get it" post)
	taplist_box = VBoxContainer.new()
	taplist_box.add_theme_constant_override("separation", 4)
	taplist_box.visible = false
	mid.add_child(taplist_box)

	# Target-day picker (Weekend Event Post / Borough Spotlight / Viral Campaign —
	# these hype a specific future day, not "today").
	day_box = VBoxContainer.new()
	day_box.add_theme_constant_override("separation", 4)
	day_box.visible = false
	mid.add_child(day_box)
	var day_lbl := Label.new()
	day_lbl.text = "Which day (days from now)?"
	day_lbl.add_theme_font_size_override("font_size", 13)
	day_box.add_child(day_lbl)
	day_spin = SpinBox.new()
	day_spin.min_value = 1
	day_spin.max_value = 21
	day_spin.value = 3
	day_box.add_child(day_spin)

	# RIGHT — projection + post
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	var right_title := Label.new()
	right_title.text = "Projected impact"
	right_title.add_theme_font_size_override("font_size", 15)
	right_title.add_theme_color_override("font_color", COL_HEADER)
	LS.heading(right_title, 19, COL_HEADER)
	right.add_child(right_title)

	proj_label = RichTextLabel.new()
	proj_label.bbcode_enabled = true
	proj_label.fit_content = true
	proj_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	proj_label.custom_minimum_size = Vector2(240, 0)
	right.add_child(proj_label)

	promise_label = Label.new()
	promise_label.add_theme_font_size_override("font_size", 12)
	promise_label.add_theme_color_override("font_color", COL_WARN)
	promise_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(promise_label)

	# BATCH SCHEDULING: queue this post for a future day instead of posting
	# now. Only shown once the branch is unlocked (see _select_post).
	schedule_box = VBoxContainer.new()
	schedule_box.add_theme_constant_override("separation", 4)
	schedule_box.visible = false
	right.add_child(schedule_box)
	var sched_lbl := Label.new()
	sched_lbl.text = "...or queue it for later:"
	sched_lbl.add_theme_font_size_override("font_size", 12)
	sched_lbl.add_theme_color_override("font_color", COL_DIM)
	schedule_box.add_child(sched_lbl)
	schedule_spin = SpinBox.new()
	schedule_spin.min_value = 1
	schedule_spin.max_value = 7
	schedule_spin.value = 1
	schedule_box.add_child(schedule_spin)
	schedule_button = Button.new()
	schedule_button.text = "📅  Schedule it"
	schedule_button.pressed.connect(_on_schedule)
	schedule_box.add_child(schedule_button)

	post_button = Button.new()
	post_button.text = "▶  Post it"
	post_button.custom_minimum_size = Vector2(0, 44)
	post_button.pressed.connect(_on_post)
	right.add_child(post_button)

	# Post-performance report: what your last few posts actually did — reach,
	# whether they landed big, and (once their impact day passes) how many
	# extra guests showed up and that day's taproom sales.
	right.add_child(HSeparator.new())
	var history_title := Label.new()
	history_title.text = "Recent posts"
	history_title.add_theme_font_size_override("font_size", 13)
	history_title.add_theme_color_override("font_color", COL_HEADER)
	LS.heading(history_title, 16, COL_HEADER)
	right.add_child(history_title)
	var history_scroll := ScrollContainer.new()
	history_scroll.custom_minimum_size = Vector2(0, 150)
	right.add_child(history_scroll)
	history_list = VBoxContainer.new()
	history_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_list.add_theme_constant_override("separation", 4)
	history_scroll.add_child(history_list)


# ── Selection handlers ────────────────────────────────────────────────────────
func _select_post(post_id: String) -> void:
	_post_id = post_id
	var post: Dictionary = _sm.get_post(post_id) if _sm else {}
	if post.is_empty():
		return
	post_title_label.text = post["label"]
	post_blurb_label.text = post["blurb"]

	# Show/hide the right composer for this post's picture kind.
	var pic: String = post.get("picture", "none")
	var single: bool = pic == "beer" or pic == "ingredient"
	subject_box.visible = single
	backdrop_box.visible = single
	taplist_box.visible = pic == "tap_list"
	day_box.visible = post_id in TARGET_DAY_POST_IDS
	if single:
		_populate_subjects(pic)
	elif pic == "tap_list":
		_populate_taplist()
	_sync_photo()

	# BATCH SCHEDULING: only offer queueing once the branch is unlocked.
	var max_days: int = _sm.max_schedule_days() if _sm else 0
	schedule_box.visible = max_days > 0
	if max_days > 0:
		schedule_spin.max_value = max_days
		schedule_spin.value = mini(int(schedule_spin.value), max_days)

	_rebuild_projection()


## The single-beer / ingredient picker. Beers are pulled LIVE from the three
## pools (kegs, bright tanks, fermenters) with a source + ready/promise tag.
func _populate_subjects(picture_kind: String) -> void:
	subject_option.clear()
	_beer_entries = []
	_subject_entry = {}
	if picture_kind == "beer":
		_beer_entries = _sm.available_beers() if _sm else []
		if _beer_entries.is_empty():
			subject_option.add_item("(no beer on hand yet)", 0)
			_subject = ""
			return
		for i in _beer_entries.size():
			subject_option.add_item(_beer_label(_beer_entries[i]), i)
		subject_option.select(0)
		_subject_entry = _beer_entries[0]
		_subject = str(_subject_entry.get("name", ""))
	else: # ingredient — static for now (TODO: pull from harvest/inventory)
		var opts := ["Fresh hops", "Cave yeast", "Local honey", "Specialty malt"]
		for i in opts.size():
			subject_option.add_item(opts[i], i)
		subject_option.select(0)
		_subject = opts[0]


## The tap-list checklist — pick up to (tap count) beers to declare on draft.
func _populate_taplist() -> void:
	for c in taplist_box.get_children():
		c.queue_free()
	_taplist = []
	var cap: int = _sm.tap_count() if _sm else 4
	var head := Label.new()
	head.text = "What's on draft? — up to %d taps" % cap
	head.add_theme_font_size_override("font_size", 13)
	taplist_box.add_child(head)
	taplist_count_label = Label.new()
	taplist_count_label.add_theme_font_size_override("font_size", 11)
	taplist_count_label.add_theme_color_override("font_color", COL_DIM)
	taplist_box.add_child(taplist_count_label)

	var beers: Array = _sm.available_beers() if _sm else []
	if beers.is_empty():
		var none := Label.new()
		none.text = "(no beer on hand — brew or keg something first)"
		none.add_theme_color_override("font_color", COL_DIM)
		none.add_theme_font_size_override("font_size", 12)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		taplist_box.add_child(none)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 150)
	taplist_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for e in beers:
		if str(e.get("source", "")) in ["can", "bottle"]:
			continue   # packaged beer isn't draft
		var cb := CheckBox.new()
		cb.text = _beer_label(e)
		var entry: Dictionary = e
		cb.toggled.connect(func(on: bool): _on_taplist_toggle(on, entry, cb, cap))
		list.add_child(cb)
	_update_taplist_count(cap)


func _on_taplist_toggle(on: bool, entry: Dictionary, cb: CheckBox, cap: int) -> void:
	if on:
		if _taplist.size() >= cap:
			cb.set_pressed_no_signal(false)   # enforce the tap cap
			return
		_taplist.append(entry)
	else:
		_taplist.erase(entry)
	_update_taplist_count(cap)
	_rebuild_projection()


func _update_taplist_count(cap: int) -> void:
	if taplist_count_label == null:
		return
	var promises: int = 0
	for e in _taplist:
		if not e.get("ready", true):
			promises += 1
	var s := "%d / %d taps used" % [_taplist.size(), cap]
	if promises > 0:
		s += "  ·  %d still fermenting (a promise)" % promises
	taplist_count_label.text = s


func _beer_label(e: Dictionary) -> String:
	var src: String = {"keg": "keg", "bbt": "BBT", "fv": "FV", "can": "cans", "bottle": "bottles"}.get(e.get("source", ""), "")
	var tag: String = "ready" if e.get("ready", false) else "promise"
	var nm: String = str(e.get("name", "Beer"))
	var stl: String = str(e.get("style", ""))
	var base: String = nm if stl == "" else "%s (%s)" % [nm, stl]
	return "%s — %s · %s" % [base, src, tag]


func _on_borough_selected(index: int) -> void:
	if _sm and index >= 0 and index < _sm.BOROUGHS.size():
		_borough = _sm.BOROUGHS[index]
	_rebuild_projection()


func _on_subject_selected(index: int) -> void:
	if not _beer_entries.is_empty() and index >= 0 and index < _beer_entries.size():
		_subject_entry = _beer_entries[index]
		_subject = str(_subject_entry.get("name", ""))
	else:
		_subject = subject_option.get_item_text(index)
		_subject_entry = {}
	_sync_photo()
	_rebuild_projection()


func _on_backdrop_selected(index: int) -> void:
	if _sm and index >= 0 and index < backdrop_option.item_count:
		_backdrop = str(backdrop_option.get_item_metadata(index))
	if not _photo.is_empty():
		if PostPhoto.is_shot(_photo):
			# picking a ready-made place takes the beer off your own photo
			var tm = get_node_or_null("/root/TimeManager")
			_photo = PostPhoto.to_place(_photo, _backdrop, int(tm.get("hour")) if tm else 12)
		_photo["backdrop"] = _backdrop
		PostPhoto.set_on_surface(_photo)
	_sync_photo()
	_rebuild_projection()


# ── The photo (beer posts) ────────────────────────────────────────────────────
## Keeps the staged photo in step with the picked beer + place, and shows it.
func _sync_photo() -> void:
	if photo_box == null or _sm == null:
		return
	var post: Dictionary = _sm.get_post(_post_id)
	if _is_shot_post():
		_sync_shot_photo()
		return
	roll_btn.visible = false
	shoot_btn.visible = false
	photo_thumb.visible = true
	photo_edit_btn.disabled = false
	var want: bool = str(post.get("picture", "none")) == "beer" and not _subject_entry.is_empty()
	photo_box.visible = want
	if not want:
		return
	var nm: String = str(_subject_entry.get("name", ""))
	var info: Dictionary = PostPhoto.beer_info(nm, str(_subject_entry.get("style", "")))
	if str(_subject_entry.get("source", "")) in ["can", "bottle"]:
		info["packaged"] = true
	if _photo.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var hour: int = int(tm.get("hour")) if tm else 12
		_photo = PostPhoto.new_photo(info, _backdrop, hour)
	elif str((_photo.get("beer", {}) as Dictionary).get("name", "")) != nm:
		PostPhoto.set_beer(_photo, info)
	_photo["backdrop"] = _backdrop
	photo_thumb.set_photo(_photo)
	var sc: Dictionary = _sm.photo_score(_photo)
	var worst: String = ""
	for n in sc["notes"]:
		if not bool(n["good"]):
			worst = str(n["text"])
			break
	if PostPhoto.is_shot(_photo):
		photo_hint.text = "Photo quality %d%%  ·  📷 %s%s" % [int(round(float(sc["score"]) * 100.0)),
			str((_photo.get("shot", {}) as Dictionary).get("label", "your photo")),
			("\n✘ " + worst) if worst != "" else "\nYour beer, in your own photo."]
		return
	photo_hint.text = "Photo quality %d%%  ·  %s at %s.%s" % [
		int(round(float(sc["score"]) * 100.0)),
		str(PostPhoto.TIMES[str(_photo.get("time", "noon"))]["label"]),
		str(PostPhoto.BACKDROPS[str(_photo["backdrop"])]["label"]).to_lower(),
		("\n✘ " + worst) if worst != "" else "\nPlace the beer, set the light, add a caption."]


func _open_photo_editor() -> void:
	var shot_post: bool = _is_shot_post()
	var cur: Dictionary = _shot_photo if shot_post else _photo
	if cur.is_empty():
		return
	var ed: CanvasLayer = PHOTO_EDITOR.new()
	ed.setup(cur, _sm, _sm.borough_name(_borough) if _sm else "")
	ed.done.connect(func(p: Dictionary):
		if shot_post:
			_shot_photo = p
		else:
			_photo = p
			_backdrop = str(p.get("backdrop", _backdrop))
			if _sm:
				for i in backdrop_option.item_count:
					if str(backdrop_option.get_item_metadata(i)) == _backdrop:
						backdrop_option.select(i)
		_sync_photo()
		_rebuild_projection())
	add_child(ed)


# ── Camera-roll photos (teaser / brew day / we grew this) ─────────────────────
func _post_tags() -> Array:
	if _sm == null or _post_id == "":
		return []
	return _sm.get_post(_post_id).get("shot_tags", [])

func _is_shot_post() -> bool:
	return not _post_tags().is_empty()

func _shot_fits(p: Dictionary) -> bool:
	if p.is_empty() or not FileAccess.file_exists(str((p.get("shot", {}) as Dictionary).get("path", ""))):
		return false
	for t in (p.get("shot", {}) as Dictionary).get("tags", []):
		if t in _post_tags():
			return true
	return false

func _use_shot(shot: Dictionary) -> void:
	var cap: String = str(SHOT_CAPTIONS.get(_post_id, ""))
	if _post_id == "farm_to_glass" and "malt" in shot.get("tags", []):
		cap = "Malted it ourselves."
	if _post_id == "out_there":
		var tg: Array = shot.get("tags", [])
		cap = "Out on deliveries." if "road" in tg else ("Down in the cave." if ("cave" in tg or "cellar" in tg) else "Into the woods.")
	var keep: Dictionary = (_shot_photo.get("caption", {}) as Dictionary).duplicate()
	var old: Dictionary = _shot_photo
	_shot_photo = PostPhoto.new_shot_photo(shot, cap)
	if not old.is_empty() and PostPhoto.has_beer(old):
		_shot_photo = PostPhoto.to_shot(old, shot)     # the beer you staged comes along
		keep = (old.get("caption", {}) as Dictionary).duplicate()
		if str(keep.get("text", "")) in AUTO_CAPTIONS:
			(_shot_photo["caption"] as Dictionary)["text"] = cap
	if not keep.is_empty() and not (str(keep.get("text", "")) in AUTO_CAPTIONS):
		_shot_photo["caption"] = keep      # the player's own words survive a photo swap

func _sync_shot_photo() -> void:
	photo_box.visible = true
	roll_btn.visible = true
	shoot_btn.visible = _can_shoot_here()
	if not _shot_fits(_shot_photo):
		var shots: Array = _sm.shots_with_tags(_post_tags())
		_shot_photo = {}
		if not shots.is_empty():
			_use_shot(shots[0])
	var has: bool = not _shot_photo.is_empty()
	photo_thumb.visible = has
	photo_edit_btn.disabled = not has
	var where: String = "the brewery" if _post_tags().has("brewery") else ("the road, the woods or the cave" if _post_tags().has("road") else "the farm, the malt house or the hop works")
	if not has:
		photo_hint.text = "No photo of %s yet — press K there (or Pause → Camera) and snap. “Camera roll…” shows how.%s Posting without a photo works, but it travels less." % [
			where, "  Or shoot it right now ↑" if shoot_btn.visible else ""]
		return
	photo_thumb.set_photo(_shot_photo)
	var sc: Dictionary = _sm.photo_score(_shot_photo)
	var worst: String = ""
	for n in sc["notes"]:
		if not bool(n["good"]):
			worst = str(n["text"])
			break
	photo_hint.text = "Photo quality %d%%  ·  📷 %s%s" % [int(round(float(sc["score"]) * 100.0)),
		str((_shot_photo["shot"] as Dictionary).get("label", "")), ("\n✘ " + worst) if worst != "" else ""]

## The Marketing computer is in the brewery: brewery shots can be taken on the spot.
func _can_shoot_here() -> bool:
	if not PhotoCamera.available(get_tree()):
		return false
	var p: String = get_tree().current_scene.scene_file_path
	return p.ends_with("main.tscn") and _post_tags().has("brewery")

func _shoot_now() -> void:
	visible = false
	var cam := PhotoCamera.open(get_tree())
	var tags: Array = _post_tags()
	cam.shot_taken.connect(func(s: Dictionary):
		for t in s.get("tags", []):
			if t in tags:
				_use_shot(s)
				break)
	cam.closed.connect(func():
		visible = true
		_sync_photo()
		_rebuild_projection())

func _open_camera_roll() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	var bg := ColorRect.new()
	bg.color = Color(LS.BG, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)
	var box := VBoxContainer.new()
	box.theme = LS.build_theme()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 60; box.offset_right = -60; box.offset_top = 40; box.offset_bottom = -40
	box.add_theme_constant_override("separation", 10)
	layer.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var t := Label.new()
	t.text = "🖼  CAMERA ROLL — photos for this post"
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", COL_HEADER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := Button.new()
	close.text = "X  Close"
	head.add_child(close)
	var done := func():
		if ms: ms.pop()
		layer.queue_free()
	close.pressed.connect(done)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var shots: Array = _sm.shots_with_tags(_post_tags())
	if shots.is_empty():
		grid.columns = 1
		grid.add_child(PhotoCamera.how_to_label())
		close.text = "Close"
		close.call_deferred("grab_focus")
	for s in shots:
		var b := Button.new()
		b.custom_minimum_size = Vector2(190, 214)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.icon = PostPhoto.photo_texture({ "kind": "shot", "shot": s })
		b.text = str(s.get("label", "Photo")).left(26)
		b.add_theme_font_size_override("font_size", 11)
		b.tooltip_text = "%s  ·  day %d" % [str(s.get("label", "")), int(s.get("day", 0))]
		var shot: Dictionary = s
		b.pressed.connect(func():
			_use_shot(shot)
			done.call()
			_sync_photo()
			_rebuild_projection())
		grid.add_child(b)
	if not shots.is_empty():
		(grid.get_child(0) as Control).call_deferred("grab_focus")


## Photo quality for the post going out: the staged shot's score for beer posts,
## a camera-roll photo's score for teaser / brew day / we grew this, else the old
## place-only estimate.
func _quality(pic: String) -> float:
	if _is_shot_post():
		return float(_sm.photo_score(_shot_photo)["score"]) if not _shot_photo.is_empty() else 0.30
	if pic == "beer" and not _photo.is_empty() and photo_box != null and photo_box.visible:
		return float(_sm.photo_score(_photo)["score"])
	return _sm.photo_quality(pic, _backdrop)

## The photo going out with the post — its taproom wall / tap board frozen as it is now
## (TaproomBackdrop.freeze), so the post never changes when the wall does.
func _photo_for(pic: String) -> Dictionary:
	var ph: Dictionary = _photo_raw(pic)
	TaproomBackdrop.freeze(ph)
	return ph

func _photo_raw(pic: String) -> Dictionary:
	if _is_shot_post():
		return _shot_photo.duplicate(true)
	if pic == "beer" and not _photo.is_empty() and photo_box != null and photo_box.visible:
		return _photo.duplicate(true)
	return {}


# ── Projection panel ──────────────────────────────────────────────────────────
func _rebuild_projection() -> void:
	if _sm == null or _post_id == "":
		return
	var post: Dictionary = _sm.get_post(_post_id)
	var pic: String = post.get("picture", "none")
	var quality: float = _quality(pic)
	var cq: Dictionary = _content_readout(pic)
	var in_h: bool = PostPhoto.in_heights(_photo_raw(pic))
	var proj: Dictionary = _sm.project_post(_post_id, _borough, quality, cq["quality"], cq["count"], in_h)
	if proj.is_empty():
		return

	var extra: int = _sm.backdrop_minutes(_backdrop) if backdrop_box.visible else 0
	var total_min: int = int(proj["minutes"]) + extra
	var fit_txt: String = "[color=#77dd88]fits this borough (×%.2f)[/color]" % proj["fit"] \
		if proj["fit"] > 1.0 else "[color=#999988]neutral fit[/color]"

	var lines: Array = []
	lines.append("[b]Reach:[/b] ~%d people" % int(round(proj["reach"])))
	lines.append("%s" % fit_txt)
	if in_h:
		lines.append("[color=#e0b060]📍 Shot in the Heights — %s[/color]" % ("locals know the spot (×%.2f)" % _sm.HEIGHTS_LOCAL if _borough == "the_heights" else "%d%% of it lands in the Heights too" % int(_sm.HEIGHTS_SPILL * 100.0)))
	if pic != "none":
		lines.append("[b]Photo quality:[/b] %d%%" % int(round(quality * 100.0)))
	if float(proj.get("content", 1.0)) != 1.0:
		lines.append("[color=#c8a86a]Content ×%.2f[/color]" % proj["content"])
	lines.append("")
	lines.append("[b]+%.1f[/b] followers  (%s)" % [proj["followers"], _sm.borough_name(_borough)])
	lines.append("[b]+%.1f[/b] awareness" % proj["awareness"])
	if proj["hype"] > 0.05:
		lines.append("[b]+%.1f[/b] hype" % proj["hype"])
	lines.append("")
	lines.append("[color=#ccaa66]Costs %d min of your day[/color]" % total_min)
	proj_label.text = "\n".join(lines)

	# Promise warning — for promise posts and for tap lists that include FV beer.
	if pic == "tap_list" and cq["promises"] > 0:
		promise_label.text = "⚠ %d listed beer%s still fermenting — a promise to have it on draft by tomorrow. Riskier, but it pours dead-fresh. Miss it and cred + followers drop, more the wider you reached." % [
			cq["promises"], "" if cq["promises"] == 1 else "s"]
	elif post.get("promise", false):
		var fv_note: String = "  (still in the tank — riskier, but it'll pour dead-fresh)" if not _subject_entry.get("ready", true) and not _subject_entry.is_empty() else ""
		promise_label.text = "⚠ PROMISE: you're telling %s %s.%s Miss the deadline and cred + followers drop, more the wider you reached." % [
			_sm.borough_name(_borough), post.get("claim", ""), fv_note]
	else:
		promise_label.text = ""


## Reads the content the player has loaded into the post → { quality, count, promises }.
func _content_readout(pic: String) -> Dictionary:
	var q: float = -1.0
	var count: int = 1
	var promises: int = 0
	if pic == "tap_list":
		count = maxi(1, _taplist.size())
		var qsum: float = 0.0
		var qn: int = 0
		for e in _taplist:
			if float(e.get("quality", -1.0)) >= 0.0:
				qsum += float(e["quality"]); qn += 1
			if not e.get("ready", true):
				promises += 1
		if qn > 0:
			q = qsum / qn
	elif pic == "beer" and not _subject_entry.is_empty():
		if float(_subject_entry.get("quality", -1.0)) >= 0.0:
			q = float(_subject_entry["quality"])
	return { "quality": q, "count": count, "promises": promises }


func _followers_summary() -> String:
	if _sm == null:
		return ""
	var parts: Array = []
	for b in _sm.BOROUGHS:
		parts.append("%s %d" % [_sm.borough_name(b).split(" ")[0], int(_sm.followers.get(b, 0.0))])
	return "Followers — " + "  ".join(parts)


# ── Post ──────────────────────────────────────────────────────────────────────
## Style Spotlight targets a STYLE (matched against what's on tap), every
## other "beer" picture post targets a beer NAME (matched against a recipe).
func _post_subject(pic: String) -> String:
	if pic == "beer":
		if _post_id == "style_spotlight":
			return str(_subject_entry.get("style", ""))
		return str(_subject_entry.get("name", _subject))
	if pic == "ingredient":
		return _subject
	return ""

func _on_post() -> void:
	if _sm == null or _post_id == "":
		return
	var post: Dictionary = _sm.get_post(_post_id)
	var pic: String = post.get("picture", "none")
	var quality: float = _quality(pic)
	var extra: int = _sm.backdrop_minutes(_backdrop) if backdrop_box.visible else 0
	var cq: Dictionary = _content_readout(pic)
	var subject: String = _post_subject(pic)
	var beers_arg: Array = _taplist.duplicate() if pic == "tap_list" else []
	var target_day: int = -1
	if _post_id in TARGET_DAY_POST_IDS:
		target_day = _sm.current_day() + int(day_spin.value)
	var report: Dictionary = _sm.make_post(
			_post_id, _borough, quality, extra, subject, cq["quality"], beers_arg, target_day, _photo_for(pic))
	if report.is_empty():
		return
	# After a tap-list post the pools change (auto-tap etc.); rebuild it.
	if pic == "tap_list":
		_populate_taplist()
	_toast("Posted to %s — %d min spent." % [_sm.borough_name(_borough), int(report["minutes"])])
	# Refresh the header + projection to show the new follower totals.
	_refresh_followers_header()
	_rebuild_projection()
	_refresh_history()

## BATCH SCHEDULING: queue this post instead of publishing it right now —
## the time's spent today, but the post (and its effects) land on the picked day.
func _on_schedule() -> void:
	if _sm == null or _post_id == "":
		return
	var post: Dictionary = _sm.get_post(_post_id)
	var pic: String = post.get("picture", "none")
	var quality: float = _quality(pic)
	var cq: Dictionary = _content_readout(pic)
	var subject: String = _post_subject(pic)
	var beers_arg: Array = _taplist.duplicate() if pic == "tap_list" else []
	var target_day: int = -1
	if _post_id in TARGET_DAY_POST_IDS:
		target_day = _sm.current_day() + int(day_spin.value)
	var day: int = _sm.current_day() + int(schedule_spin.value)
	var result: Dictionary = _sm.schedule_post(
			_post_id, _borough, day, quality, subject, cq["quality"], beers_arg, target_day, _photo_for(pic))
	if not result.get("ok", false):
		_toast(str(result.get("reason", "couldn't schedule that")))
		return
	var n: int = int(schedule_spin.value)
	_toast("Queued — goes out in %d day%s." % [n, "" if n == 1 else "s"])
	_rebuild_projection()
	_refresh_history()


func _refresh_followers_header() -> void:
	# Header label is the 3rd child of the header row; simplest is a full walk.
	for node in _all_labels(self):
		if node.text.begins_with("Followers —"):
			node.text = _followers_summary()
			return


func _all_labels(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Label:
			out.append(c)
		out.append_array(_all_labels(c))
	return out


func _toast(msg: String) -> void:
	var t := Label.new()
	t.text = msg
	t.add_theme_font_size_override("font_size", 14)
	t.add_theme_color_override("font_color", COL_GOOD)
	t.position = Vector2(60, 70)
	add_child(t)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(t, "modulate:a", 0.0, 0.6)
	tw.tween_callback(t.queue_free)


## Post-performance report — the last 5 posts (newest first): reach, whether
## QUALITY landed big, and — once their impact day's nightly rollup has run —
## how many extra guests they drew and that day's overall taproom sales.
func _refresh_history() -> void:
	if history_list == null:
		return
	for c in history_list.get_children():
		c.queue_free()
	if _sm == null:
		return
	var entries: Array = _sm.post_history.duplicate()
	entries.reverse()
	var shown: int = mini(5, entries.size())
	if shown == 0:
		var none := Label.new()
		none.text = "(nothing posted yet)"
		none.add_theme_font_size_override("font_size", 12)
		none.add_theme_color_override("font_color", COL_DIM)
		history_list.add_child(none)
		return
	for i in shown:
		history_list.add_child(_build_history_row(entries[i]))


func _build_history_row(e: Dictionary) -> Control:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 1)

	var head := Label.new()
	var post_label: String = str(e.get("label", e.get("post_id", "Post")))
	var borough_txt: String = _sm.borough_name(str(e.get("borough", "")))
	head.text = "%s → %s" % [post_label, borough_txt]
	head.add_theme_font_size_override("font_size", 12)
	row.add_child(head)

	var detail := Label.new()
	detail.add_theme_font_size_override("font_size", 11)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var reach_txt: String = "~%d reach" % int(round(float(e.get("reach", 0.0))))
	if e.get("above_average", false):
		reach_txt += "  🎉 landed big"

	var result = e.get("result")
	if result == null:
		detail.text = "%s  ·  landing day %d..." % [reach_txt, int(e.get("impact_day", -1))]
		detail.add_theme_color_override("font_color", COL_DIM)
	else:
		var extra: int = int(result.get("extra_customers", 0))
		var revenue: float = float(result.get("revenue", 0.0))
		detail.text = "%s  ·  +%d guests that day  ·  $%.0f taproom sales" % [reach_txt, extra, revenue]
		detail.add_theme_color_override("font_color", COL_GOOD if extra > 0 else COL_DIM)
	row.add_child(detail)

	row.add_child(HSeparator.new())
	# The photo that went out with it (beer posts staged in the Photo Studio).
	var ph = e.get("photo")
	if ph is Dictionary and not (ph as Dictionary).is_empty():
		var wrap := HBoxContainer.new()
		wrap.add_theme_constant_override("separation", 8)
		var th := PostPhotoView.new()
		th.set_render_px(200)
		th.custom_minimum_size = Vector2(64, 64)
		th.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		th.mouse_filter = Control.MOUSE_FILTER_IGNORE
		th.set_photo((ph as Dictionary).duplicate(true))
		wrap.add_child(th)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wrap.add_child(row)
		return wrap
	return row


func _open_feed() -> void:
	var fs: CanvasLayer = FEED_SCREEN.new()
	add_child(fs)


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()
