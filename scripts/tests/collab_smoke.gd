# collab_smoke.gd — headless smoke test for brewer relations + collaboration.
#   godot --headless -s scripts/tests/collab_smoke.gd
extends SceneTree

const BrewerRelations = preload("res://scripts/progression/brewer_relations.gd")
const CollaborationState = preload("res://scripts/progression/collaboration_state.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var rel = root.get_node_or_null("BrewerRelations")
	var collab = root.get_node_or_null("CollaborationState")
	var ls = root.get_node_or_null("LearningSystem")
	var learned = root.get_node_or_null("LearnedStyles")
	var em = root.get_node_or_null("EconomyManager")
	if rel == null or collab == null or ls == null:
		push_error("autoloads missing")
		quit(1)
		return
	if em: em.money = 100000.0

	print("=== 1. NPC specialties parsed from best_beers ===")
	for name in NpcSpecialty.collab_brewers():
		var spec := NpcSpecialty.for_npc(name)
		var fams := []
		for f in spec.families:
			fams.append("%s→%d" % [f, int(spec.ceiling_for(f))])
		print("  %-18s %s" % [name, ", ".join(fams)])

	print("\n=== 2. Ron is the day-1 friend ===")
	print("  Ron rapport %.0f, tier %s, is_friend %s" %
		[rel.get_rapport("Taproom Ron"), BrewerRelations.tier_label(rel.get_tier("Taproom Ron")),
		 rel.is_friend("Taproom Ron")])

	print("\n=== 3. The favor mechanic: give / sell / trade ===")
	var ii = root.get_node_or_null("IngredientInventory")
	# Force a favor so the test is deterministic.
	rel._spawn_favor()
	if rel.all_favors().is_empty():
		print("  (no brewers to request from?)")
	else:
		var req: Dictionary = rel.all_favors()[0]
		var npc: String = req["npc_name"]
		var item: Dictionary = req["item"]
		print("  %s needs %d %s — %s. Sell price $%d." %
			[npc, int(req["qty"]), item["display"], req["reason"], int(req["sell_price"])])
		# Make sure we have the item to give.
		if ii and str(item["inv"]) == "ingredient":
			ii.set(str(item["var"]), 999.0)
		var before_r: float = rel.get_rapport(npc)
		var before_m: float = em.money if em else 0.0
		# SELL: money up, rapport barely moves.
		var sres: Dictionary = rel.resolve_favor(npc, "sell")
		print("  SELL → earned $%d, rapport %+.0f (gouging barely helps)" %
			[int(sres.get("earned", 0)), rel.get_rapport(npc) - before_r])
		print("        money %+.0f" % (em.money - before_m))

		# Another favor, GIVE it.
		rel._spawn_favor()
		if not rel.all_favors().is_empty():
			var r2: Dictionary = rel.all_favors()[0]
			var n2: String = r2["npc_name"]
			var it2: Dictionary = r2["item"]
			if ii and str(it2["inv"]) == "ingredient":
				ii.set(str(it2["var"]), 999.0)
			var br2: float = rel.get_rapport(n2)
			rel.resolve_favor(n2, "give")
			print("  GIVE → rapport %+.0f (goodwill)" % (rel.get_rapport(n2) - br2))

	print("\n=== 4. Collab is gated on Friend ===")
	# Pick a brewer and drop them below friend.
	var target := "Hipster Warwick"
	rel.rapport[target] = 20.0
	print("  %s at Acquaintance → can_collab: %s" % [target, collab.can_collab(target)])
	rel.rapport[target] = 70.0
	print("  %s at Friend → can_collab: %s" % [target, collab.can_collab(target)])

	print("\n=== 5. Style constrained to what they brew ===")
	var wspec := NpcSpecialty.for_npc(target)
	print("  %s families: %s" % [target, str(wspec.families)])
	var sig: String = wspec.families[0]
	var styles: Array = collab.styles_in_family(sig)
	print("  styles offered in %s: %s..." % [sig, str(styles.slice(0, 4))])

	print("\n=== 6. Run a collab — learning payoff + ceiling rule ===")
	var skills := NpcSpecialty.skills_for_family(sig)
	print("  before: " + _skill_str(ls, skills))
	var style: String = styles[0] if not styles.is_empty() else "American IPA"
	var res: Dictionary = collab.run_collab(target, CollaborationState.Mode.THEY_COME, sig, style)
	print("  run ok: %s  unlocked: %s" % [res.get("ok"), str(res.get("unlocked", []))])
	print("  after:  " + _skill_str(ls, skills))
	print("  learned style '%s': %s" % [style, learned.is_learned(style) if learned else "?"])
	print("  ceilings capped at NPC mastery (%d):" % int(wspec.ceiling_for(sig)))
	for sk in skills:
		print("    %-18s ceiling %d" % [sk, int(ls.ceiling(sk))])

	print("\n=== 7. Co-branded beer + rapport bump ===")
	print("  collab beers: %d" % collab.collab_beers.size())
	if not collab.collab_beers.is_empty():
		var cb: Dictionary = collab.collab_beers[0]
		print("  brand: '%s' — %s (%s)" % [cb["brand"], cb["style"], cb["family"]])
	print("  strain access to %s: %s" % [target, collab.has_strain_access(target)])
	print("  rapport after collab: %.0f" % rel.get_rapport(target))

	print("\n=== 8. Ceiling rule — a dabbler can't unlock a capability ===")
	# Find a brewer whose signature is a family with a mentor_only skill.
	# farmhouse → wild_fermentation (mentor_only). Brad's signature.
	var brad := "Brad"
	if brad in NpcSpecialty.collab_brewers():
		var bspec := NpcSpecialty.for_npc(brad)
		rel.rapport[brad] = 90.0
		var bsig: String = bspec.families[0]
		print("  Brad signature %s (ceiling %d), teaches %s" %
			[bsig, int(bspec.ceiling_for(bsig)), str(NpcSpecialty.skills_for_family(bsig))])
		var wf_before: bool = ls.is_unlocked("wild_fermentation")
		var bstyle: Array = collab.styles_in_family(bsig)
		if not bstyle.is_empty():
			var bres: Dictionary = collab.run_collab(brad, CollaborationState.Mode.THEY_COME, bsig, bstyle[0])
			print("  wild_fermentation unlocked: %s → %s (master teaches the capability)" %
				[wf_before, ls.is_unlocked("wild_fermentation")])

	print("\n=== 9. Save round-trip ===")
	var snap_r: Dictionary = rel.get_save_data()
	var snap_c: Dictionary = collab.get_save_data()
	rel.load_save_data(snap_r)
	collab.load_save_data(snap_c)
	print("  rapport entries %d, collab beers %d, favors %d" %
		[rel.rapport.size(), collab.collab_beers.size(), rel.favor_requests.size()])

	print("\nOK")
	quit(0)


func _skill_str(ls, skills: Array) -> String:
	var parts := []
	for sk in skills:
		parts.append("%s=%.0f/%d" % [sk, ls.skill(sk), int(ls.ceiling(sk))])
	return ", ".join(parts)
