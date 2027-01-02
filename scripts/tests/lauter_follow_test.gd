# lauter_follow_test.gd — breweries know if you follow them on Lauter (SocialFeed).
# Checks: following most of them upsets nobody; unfollowing stings once, and not if you
# change your mind the same day; the only one left out gets a night, then posts about it
# and likes you less, again weekly; following them ends it; it all survives a save.
# Run:  Godot --headless --path . -s res://scripts/tests/lauter_follow_test.gd
extends SceneTree

var fail := 0
var sf
var br
var day := 50

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[FOLLOW] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _night() -> Array:
	day += 1
	return sf._follow_gossip(day)

func _snubs() -> int:
	return sf.feed.filter(func(p): return str(p.get("kind", "")) == "snub").size()

func _run() -> void:
	for i in 3:
		await process_frame
	sf = root.get_node("/root/SocialFeed")
	br = root.get_node("/root/BrewerRelations")
	sf.reset()
	sf.ensure_ready()
	var open: Array = sf._open_breweries()
	var id := ""
	for b: Dictionary in open:      # one whose brewer has no sticky first impression
		if not br.is_sticky(str(b["brewer"])) and id == "":
			id = str(b["id"])
	var who: String = sf._brewer_name(id)
	var other := ""
	for b: Dictionary in open:
		if str(b["id"]) != id and other == "":
			other = str(b["id"])
	for b: Dictionary in open:
		if not str(b["id"]) in [id, other]:
			sf.toggle_follow_brewery(str(b["id"]))
	_check(sf.left_out() == "", "two left out: nobody's singled out")
	_check(_night().is_empty() and _snubs() == 0, "and nobody minds")

	sf.toggle_follow_brewery(other)
	_check(sf.left_out() == id, "follow the rest: one left out")
	_check("every brewery but" in sf.follow_news(other), "and you're told")
	var was: float = br.get_rapport(who)
	var fb := _night()
	_check(fb.size() == 1 and is_equal_approx(br.get_rapport(who), was) and not sf.is_snubbed(id), "a first night costs nothing")
	fb = _night()
	_check(_snubs() == 1 and sf.is_snubbed(id), "the second night they post about it")
	_check(is_equal_approx(br.get_rapport(who), was - sf.SNUB_STING), "and like you less (%.1f -> %.1f)" % [was, br.get_rapport(who)])
	var post: Dictionary = sf.feed.back()
	_check(bool(post.get("about_you", false)) and not "{" in str(post["text"]), "the post is about you: " + str(post["text"]))
	sf._comment_round(post)
	_check((post["comments"] as Array).size() == 3, "and the town comments")
	for i in 6:
		_night()
	_check(_snubs() == 1, "not every night")
	_night()
	_check(_snubs() == 2 and is_equal_approx(br.get_rapport(who), was - sf.SNUB_STING - sf.SNUB_WEEKLY), "but again after a week")

	var saved = JSON.parse_string(JSON.stringify(sf.get_save_data()))
	sf.load_save_data(saved)
	_check(sf.is_snubbed(id) and sf.left_out() == id, "a save remembers it")

	was = br.get_rapport(who)
	sf.toggle_follow_brewery(id)
	_check(sf.follow_news(id).begins_with(who), "follow them and they have something to say: " + sf.follow_news(id))
	_night()
	_check(not sf.is_snubbed(id) and sf.left_out() == "" and br.get_rapport(who) > was, "and that ends it")

	was = br.get_rapport(who)
	sf.toggle_follow_brewery(id)
	sf.toggle_follow_brewery(id)
	_check(_night().is_empty() and is_equal_approx(br.get_rapport(who), was), "changing your mind the same day costs nothing")
	sf.toggle_follow_brewery(id)
	sf.toggle_follow_brewery(other)
	_night()
	_check(is_equal_approx(br.get_rapport(who), was - sf.UNFOLLOW_STING), "unfollowing stings")
	_night()
	_check(is_equal_approx(br.get_rapport(who), was - sf.UNFOLLOW_STING), "once")
	print("[FOLLOW] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
