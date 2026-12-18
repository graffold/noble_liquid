# tasting.gd
# ─────────────────────────────────────────────────────────────────────────────
# The PLAYER tasting a sample: the read (through their Taster), the Palate XP
# it teaches, and confirming a fuzzy note against a reference.
#
# XP rules (practice caps Palate at 60 — the ceiling rule does the rest):
#   • one lesson per SAMPLE per day — tasting the same tank twice teaches nothing
#   • each caught note teaches less the more often you've caught it before,
#     so variety (new styles, rival beers, raw ingredients) is what grows you
#   • confirming a note against a reference teaches the most and adds it to
#     your note library for good
# Used by the tasting card (scripts/ui/tasting_card.gd).
class_name Tasting

const TASTE_MINUTES := 5.0      # pouring and tasting a sample
const CONFIRM_MINUTES := 10.0   # rubbing the hop / chewing the grain side by side

const XP_BASE := 0.2            # any new sample
const XP_NOTE := 0.6            # a caught note, the first time
const XP_FAULT := 0.8           # a caught fault, the first time
const XP_REPEAT_FALLOFF := 0.15 # each earlier catch of that note divides by (1 + n×this)
const XP_FUZZY_SHARE := 0.5     # an unsure catch teaches half
const XP_MAX_TASTE := 2.0
const XP_CONFIRM := 1.0         # learning a note's name against a reference

## Minimum note weight for an ingredient to count as a reference for it.
const REF_MIN_WEIGHT := 0.25


## Taste a sample. sample_id names the thing tasted (e.g. "brew12") — XP is
## granted once per sample per day. Spends TASTE_MINUTES.
## Returns { read: Taster.TasteRead, xp: float, repeat: bool, taster: Taster }.
static func taste(profile: FlavorProfile, ctx: Dictionary, sample_id: String) -> Dictionary:
	var t := Taster.for_player()
	var tr: Taster.TasteRead = t.read(profile, ctx)
	var root := Taster._root()
	var tm = root.get_node_or_null("/root/TimeManager") if root else null
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(TASTE_MINUTES)
	var fk = root.get_node_or_null("/root/FlavorKnowledge") if root else null
	var day: int = int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0
	var repeat := false
	var xp := 0.0
	if fk:
		repeat = fk.sample_tasted_on(sample_id, day)
		if not repeat:
			xp = lesson_xp(tr, fk)
			for r in tr.notes:
				fk.note_tasted(_count_key(r))
			fk.mark_sample(sample_id, day)
	var gained := _grant(xp)
	return {"read": tr, "xp": gained, "repeat": repeat, "taster": t}


## XP a read is worth (before the Palate ceiling clamps it). `fk` supplies
## tasted_count(key); pure so tests can drive it with a stub.
static func lesson_xp(tr: Taster.TasteRead, fk) -> float:
	var xp := XP_BASE
	for r in tr.notes:
		var base: float = XP_FAULT if r.is_fault else XP_NOTE
		var n: int = int(fk.tasted_count(_count_key(r)))
		var v: float = base / (1.0 + float(n) * XP_REPEAT_FALLOFF)
		if r.fuzzy:
			v *= XP_FUZZY_SHARE
		xp += v
	return minf(xp, XP_MAX_TASTE)


static func _count_key(r) -> String:
	return ("fault:" + str(r.key)) if r.is_fault else str(r.key)


static func _grant(xp: float) -> float:
	if xp <= 0.0:
		return 0.0
	var root := Taster._root()
	var ls = root.get_node_or_null("/root/LearningSystem") if root else null
	if ls == null or not ls.has_method("add_practice"):
		return 0.0
	return float(ls.add_practice("palate", xp))


# ─────────────────────────────────────────────────────────────────────────────
# REFERENCES — something on hand that carries the note, to smell side by side
# ─────────────────────────────────────────────────────────────────────────────

## Can this read row be settled by a reference? Fuzzy rows, and rows the
## player can't name exactly yet. Faults have no reference until the
## off-flavor kit exists.
static func can_confirm(r) -> bool:
	if r.is_fault:
		return false
	return r.fuzzy or r.ring != Taster.Ring.NOTE


## The best reference on hand for a note: { label, kind ("hop"/"malt") }, or {}.
static func find_reference(note_key: String) -> Dictionary:
	var root := Taster._root()
	var inv = root.get_node_or_null("/root/IngredientInventory") if root else null
	if inv == null:
		return {}
	var best := {}
	var best_w := 0.0
	for h in HopDatabase.all_hops():
		if str(h.inventory_var) == "" or not _have(inv, str(h.inventory_var)):
			continue
		var w := _weight_of(FlavorAssignments.hop_notes(str(h.display_name)), note_key)
		if w >= REF_MIN_WEIGHT and w > best_w:
			best_w = w
			best = {"label": "Rub some %s" % h.display_name, "kind": "hop", "name": str(h.display_name)}
	for g in GrainDatabase.all_grains():
		if str(g.inventory_var) == "" or not _have(inv, str(g.inventory_var)):
			continue
		var w := _weight_of(FlavorAssignments.malt_notes(str(g.display_name)), note_key)
		if w >= REF_MIN_WEIGHT and w > best_w:
			best_w = w
			best = {"label": "Chew some %s" % g.display_name, "kind": "malt", "name": str(g.display_name)}
	return best


## What WOULD settle it, when nothing on hand does.
static func reference_hint(r) -> String:
	if r.is_fault:
		return "You'd need a reference sample of it to be sure."
	var key := str(r.key)
	var from_hop := false
	var from_malt := false
	for h in HopDatabase.all_hops():
		if _weight_of(FlavorAssignments.hop_notes(str(h.display_name)), key) >= REF_MIN_WEIGHT:
			from_hop = true
			break
	for g in GrainDatabase.all_grains():
		if _weight_of(FlavorAssignments.malt_notes(str(g.display_name)), key) >= REF_MIN_WEIGHT:
			from_malt = true
			break
	if from_hop and from_malt:
		return "Nothing on hand smells like it — a hop or malt with this note would settle it."
	if from_hop:
		return "Nothing on hand smells like it — a hop with this note would settle it."
	if from_malt:
		return "Nothing on hand smells like it — a malt with this note would settle it."
	return "Nothing on hand to compare it against."


## Compare a note against the reference on hand. Spends CONFIRM_MINUTES,
## adds the note to the library, teaches Palate. Returns { ok, msg, xp }.
static func confirm(note_key: String) -> Dictionary:
	var ref := find_reference(note_key)
	if ref.is_empty():
		return {"ok": false, "msg": "Nothing on hand to compare it against.", "xp": 0.0}
	var root := Taster._root()
	var tm = root.get_node_or_null("/root/TimeManager") if root else null
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(CONFIRM_MINUTES)
	var fk = root.get_node_or_null("/root/FlavorKnowledge") if root else null
	var first := false
	if fk and fk.has_method("confirm_note"):
		first = fk.confirm_note(note_key)
	var xp := _grant(XP_CONFIRM if first else XP_CONFIRM * 0.2)
	var word := Taster.note_word(note_key)
	var msg := "Side by side with the %s — it's %s." % [str(ref.name), word.to_lower()]
	if first:
		msg += " You'll know %s by name now." % word.to_lower()
	return {"ok": true, "msg": msg, "xp": xp}


static func _have(inv, var_name: String) -> bool:
	var v = inv.get(var_name)
	if v == null:
		return false
	return float(v) > 0.0


static func _weight_of(notes: Array, key: String) -> float:
	var w := 0.0
	for e in notes:
		if str(e.get("note", "")) == key:
			w = maxf(w, float(e.get("weight", 0.0)))
	return w
