# taster_smoke.gd — headless test for the Taster model, tasting XP and the
# tasting card (taster-judging-system, step 1).
#   godot --headless --path . -s scripts/tests/taster_smoke.gd
# Prints PASS/FAIL per check; the last line reads ALL PASS when it works.
extends SceneTree

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var ls = root.get_node_or_null("LearningSystem")
	var fk = root.get_node_or_null("FlavorKnowledge")
	var inv = root.get_node_or_null("IngredientInventory")
	if ls == null or fk == null or inv == null:
		push_error("autoloads missing")
		quit(1)
		return

	# A WC IPA-ish beer: six real notes, citrus on top.
	var ipa := _profile({"citrus": 1.0, "tropical": 0.8, "dank": 0.6, "pine": 0.4,
			"biscuit": 0.3, "stonefruit": 0.2})

	print("— 1. Palate → rank —")
	_eq("palate 0 → Casual", Taster.rank_for_skill(0.0), Taster.Rank.CASUAL)
	_eq("palate 25 → Enthusiast", Taster.rank_for_skill(25.0), Taster.Rank.ENTHUSIAST)
	_eq("palate 45 → Recognized", Taster.rank_for_skill(45.0), Taster.Rank.RECOGNIZED)
	_eq("palate 65 → Certified", Taster.rank_for_skill(65.0), Taster.Rank.CERTIFIED)
	_eq("palate 85 → Master", Taster.rank_for_skill(85.0), Taster.Rank.MASTER)
	_true("Palate is practicable (not mentor-locked)", ls.is_unlocked("palate"))

	print("\n— 2. Nose slots: experts catch more, never more than 4 —")
	var casual := _taster(Taster.Rank.CASUAL)
	var master := _taster(Taster.Rank.MASTER)
	var rc: Taster.TasteRead = casual.read(ipa)
	var rm: Taster.TasteRead = master.read(ipa)
	_true("casual names ≤ 2 notes (%d)" % rc.notes.size(), rc.notes.size() <= 2 and rc.notes.size() >= 1)
	_true("master names 3–4 notes (%d)" % rm.notes.size(), rm.notes.size() >= 3 and rm.notes.size() <= 4)
	_true("casual misses some real notes (%d)" % rc.missed, rc.missed > 0)
	_eq("strongest note comes first", str(rm.notes[0].key), "citrus")

	print("\n— 3. Word ladder —")
	_eq("casual, unknown note → spoke word", str(rc.notes[0].text), "Hoppy")
	var recog := _taster(Taster.Rank.RECOGNIZED)
	_eq("recognized, unknown note → family", str(recog.read(ipa).notes[0].text), "Something citrusy")
	var texts := {}
	var dup := false
	for r in rc.notes:
		dup = dup or texts.has(str(r.text).trim_suffix("?"))
		texts[str(r.text).trim_suffix("?")] = true
	_true("casual never says the same word twice", not dup)
	casual.library = {"citrus": true}
	_eq("casual who confirmed citrus → names it", str(casual.read(ipa).notes[0].text), "Citrus")
	casual.library = {}

	print("\n— 4. Fuzzy reads —")
	var faint := _profile({"mango": 0.15})
	var m_lib := _taster(Taster.Rank.MASTER)
	m_lib.library = {"mango": true}
	var fr: Taster.TasteRead = m_lib.read(faint, {"seed_key": "x"})
	_eq("master catches a faint mango", fr.notes.size(), 1)
	_true("…but it's fuzzy", fr.notes.size() == 1 and fr.notes[0].fuzzy)
	_true("…with a decoy: '%s'" % (fr.notes[0].text if fr.notes.size() else ""),
			fr.notes.size() == 1 and " or " in str(fr.notes[0].text))
	_eq("casual can't catch it at all", casual.read(faint).notes.size(), 0)
	var again: Taster.TasteRead = m_lib.read(faint, {"seed_key": "x"})
	_eq("same sample → same wording", str(again.notes[0].text), str(fr.notes[0].text))

	print("\n— 5. Faults —")
	var dia := {"faults": {"diacetyl": 0.3}}
	_eq("casual misses a little diacetyl", _faults(casual.read(ipa, dia)), 0)
	var rr: Taster.TasteRead = recog.read(ipa, dia)
	_eq("recognized catches it", _faults(rr), 1)
	_true("…and it's listed first", rr.notes[0].is_fault)
	_true("…named: '%s'" % rr.notes[0].text, "diacetyl" in str(rr.notes[0].text))
	_true("master names the cause", "diacetyl rest" in str(master.read(ipa, dia).notes[0].detail))
	var big := {"faults": {"diacetyl": 0.7}}
	var rcb: Taster.TasteRead = casual.read(ipa, big)
	_true("a blatant fault: casual says 'off'", rcb.notes[0].is_fault and "off" in str(rcb.notes[0].text))
	_true("…and it costs a good note a slot", rcb.notes.size() == 2 and not rcb.notes[1].is_fault)

	print("\n— 6. Tongue + traits —")
	var stout := _profile({"roast": 0.8, "chocolate": 0.6, "caramel": 0.5})
	var t_c: Taster.TasteRead = casual.read(stout, {"ibu": 40.0, "body_score": 0.7})
	var t_m: Taster.TasteRead = master.read(stout, {"ibu": 40.0, "body_score": 0.7})
	_eq("everyone tastes the same body", t_c.tongue.body, t_m.tongue.body)
	_eq("everyone tastes the same sweet", t_c.tongue.sweet, t_m.tongue.sweet)
	var sup := _taster(Taster.Rank.CASUAL)
	sup.bitter_sense = 1.4
	_true("a supertaster finds it more bitter", sup.read(stout, {"ibu": 40.0}).tongue.bitter > t_c.tongue.bitter)
	var blind := _taster(Taster.Rank.MASTER)
	blind.blind_spot = "citrus"
	var rb: Taster.TasteRead = blind.read(ipa)
	var has_citrus := false
	for r in rb.notes:
		if r.key == "citrus":
			has_citrus = true
	_true("a citrus blind spot never smells citrus", not has_citrus)
	_true("mouthfeel words: '%s'" % t_c.mouthfeel_text, t_c.mouthfeel_text != "")

	print("\n— 7. Tasting XP —")
	var before: float = ls.skill("palate")
	var r1: Dictionary = Tasting.taste(ipa, {"seed_key": "a"}, "brew_test_1")
	_true("first taste teaches (+%.2f)" % float(r1.xp), float(r1.xp) > 0.0)
	_true("palate went up", ls.skill("palate") > before)
	var r2: Dictionary = Tasting.taste(ipa, {"seed_key": "a"}, "brew_test_1")
	_true("same sample again: repeat", bool(r2.repeat))
	_eq("…and teaches nothing", float(r2.xp), 0.0)
	var fresh_xp: float = Tasting.lesson_xp(r1.read, _CountStub.new(0))
	var stale_xp: float = Tasting.lesson_xp(r1.read, _CountStub.new(30))
	_true("a note you've caught 30× teaches less (%.2f < %.2f)" % [stale_xp, fresh_xp], stale_xp < fresh_xp)
	for i in range(60):
		Tasting._grant(Tasting.XP_MAX_TASTE)   # the XP of 60 rich tastings
	_true("tasting alone stops at the practice ceiling 60 (%.1f)" % ls.skill("palate"),
			ls.skill("palate") <= 60.0 + 0.001)

	print("\n— 8. Confirm against a reference —")
	inv.set("cascade_oz", 352.0)
	var ref: Dictionary = Tasting.find_reference("citrus")
	_true("a hop on hand carries citrus: '%s'" % str(ref.get("label", "")), not ref.is_empty())
	_true("no reference for faults", not Tasting.can_confirm(rcb.notes[0]))
	var cres: Dictionary = Tasting.confirm("citrus")
	_true("confirm works: %s" % str(cres.msg), bool(cres.ok))
	_true("citrus is in the player's library now", Taster.for_player().knows_note("citrus"))
	var saved: Dictionary = fk.get_save_data()
	_true("library is saved", (saved.get("confirmed_notes", {}) as Dictionary).has("citrus"))

	print("\n— 9. The tasting card runs —")
	var scene := Node.new()
	root.add_child(scene)
	current_scene = scene
	var card = load("res://scripts/ui/tasting_card.gd").new()
	card.setup("FMT #1 — Test IPA", ipa,
			{"ibu": 60.0, "body_score": 0.3, "faults": {"diacetyl": 0.4}, "seed_key": "card"}, "card_sample")
	scene.add_child(card)
	for i in range(4):
		await process_frame
	_true("card built", card.get_child_count() > 0)
	card._on_compare("tropical")
	for i in range(3):
		await process_frame
	_true("compare rebuilt the card", is_instance_valid(card) and card.get_child_count() > 0)
	card._close()
	await process_frame

	print("\n%s  (%d passed, %d failed)" % ["ALL PASS" if _failed == 0 else "SOME FAILED", _passed, _failed])
	quit(0 if _failed == 0 else 1)


class _CountStub:
	var n := 0
	func _init(c: int) -> void:
		n = c
	func tasted_count(_k: String) -> int:
		return n


func _taster(r: int) -> Taster:
	var t := Taster.new()
	t.rank = r
	return t


func _profile(d: Dictionary) -> FlavorProfile:
	var p := FlavorProfile.new()
	for k in d.keys():
		p.add(str(k), float(d[k]))
	return p


func _faults(tr: Taster.TasteRead) -> int:
	var n := 0
	for r in tr.notes:
		if r.is_fault:
			n += 1
	return n


func _eq(label: String, got, want) -> void:
	if got == want:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s — got %s, want %s" % [label, str(got), str(want)])


func _true(label: String, ok: bool) -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s" % label)
