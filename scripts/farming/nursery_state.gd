# nursery_state.gd — Autoload "NurseryState".
#
# The hop BREEDING GROUND's brain (the room is scenes/hop_nursery.tscn, sited by
# the forest for pollination isolation). Holds a small number of NURSERY SLOTS,
# each growing ONE seedling from a cross while the player evaluates it. Crossing
# is XX cone plant × XY pollen donor (Dr. Aris Thorne's diploid model). Parents =
# the built-in landraces + male siblings + any cultivar the player has RELEASED.
# Seedlings mature over a few days, then can be culled or released (named +
# logo'd via the livery editor) as a new variety. XY males can bank pollen.
#
# Saved via SaveSystem key "nursery". Seedling maturity is derived from day-stamps
# (TimeManager.total_day_count) so it doesn't rely on the day_changed signal.
extends Node

signal changed

const BASE_SLOT_COUNT: int = 4
## Absolute cap on breeding-bench slots (base 4 + nursery-skill bonuses).
const MAX_SLOT_COUNT: int = 6
## ⚠ TEST VALUE — seedlings mature in 3 days. Real target ~2 seasons. Revert.
const BASE_MATURE_DAYS: int = 3

# ── Rhizome propagation ──────────────────────────────────────────────────────
# You never BUY a hop you bred — you propagate it. Releasing a cultivar hands you
# a starter set of rhizomes, and every harvest of one of your own plants yields
# up to 2 more (scaled by how well it was grown). Commercial landraces yield
# none — those are protected varieties you keep buying from the supplier.
const RELEASE_RHIZOMES: int = 2
const MAX_RHIZOMES_PER_HARVEST: int = 2
## Bred-cultivar ids use this prefix, which is how we tell them from landraces
## (landrace keys are the HopDatabase display name, e.g. "Citra").
const BRED_PREFIX: String = "cv_"

# cultivar id -> rhizomes on hand
var rhizomes: Dictionary = {}

# slots[i] = a Cultivar seedling, or null if the slot is empty.
var slots: Array = []
# Cultivars the player has released to production (usable as parents + plantable).
var released_cultivars: Array = []
## (12-02) Wild hop vines you took cuttings of in the forest (ForestLife): parents only.
var wild_cultivars: Array = []
## XY pollen lots banked from male plants: [{id, name, genome}]
var pollen_bank: Array = []
var _next_id: int = 1
var _landrace_cache: Array = []
var _male_cache: Array = []

func _ready() -> void:
	if slots.is_empty():
		slots.resize(MAX_SLOT_COUNT)   # fills with null; slot_count() gates how many are usable

# ── Time / skill helpers ─────────────────────────────────────────────────────
func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0
	return int(tm.total_day_count())

func _hk() -> Node:
	return get_node_or_null("/root/HopKnowledge")

func _skill_luck() -> float:
	var hk = _hk()
	if hk == null:
		return 0.0
	return clampf(float(hk.overall) / 100.0, 0.0, 1.0)

## Usable breeding slots right now — base plus whatever nursery skill has
## unlocked, capped at MAX_SLOT_COUNT.
func slot_count() -> int:
	var hk = _hk()
	var bonus: int = hk.nursery_extra_slots() if hk else 0
	return mini(MAX_SLOT_COUNT, BASE_SLOT_COUNT + bonus)

## Days a seedling takes to mature, shortened by nursery skill.
func mature_days() -> int:
	var hk = _hk()
	var mult: float = hk.nursery_maturity_multiplier() if hk else 1.0
	return maxi(1, int(round(float(BASE_MATURE_DAYS) * mult)))

# ── Breeding stock (parents you can cross) ───────────────────────────────────
func landrace_stock() -> Array:
	if _landrace_cache.is_empty():
		for h in HopDatabase.all_hops():
			_landrace_cache.append(Cultivar.from_landrace(h))
	return _landrace_cache

func male_stock() -> Array:
	if _male_cache.is_empty():
		for h in HopDatabase.all_hops():
			_male_cache.append(Cultivar.male_from_landrace(h))
	return _male_cache

## All cultivars usable as parents: landraces + males + released + wild.
func available_parents() -> Array:
	var out: Array = []
	out.append_array(landrace_stock())
	out.append_array(male_stock())
	out.append_array(released_cultivars)
	out.append_array(wild_cultivars)
	return out

func available_mothers() -> Array:
	var out: Array = []
	for cv in available_parents():
		cv.ensure_genome()
		if cv.karyotype == "XX":
			out.append(cv)
	return out

func available_fathers() -> Array:
	var out: Array = []
	for cv in available_parents():
		cv.ensure_genome()
		if cv.karyotype == "XY":
			out.append(cv)
	return out

func get_cultivar_by_id(cid: String) -> Cultivar:
	for cv in available_parents():
		if cv.id == cid:
			return cv
	for cv in slots:
		if cv != null and cv.id == cid:
			return cv
	for lot in pollen_bank:
		if String(lot.get("id", "")) == cid:
			var dummy := Cultivar.new()
			dummy.id = cid
			dummy.working_name = String(lot.get("name", cid))
			dummy.karyotype = "XY"
			dummy.sex = "male"
			dummy.genome = HopGenome.genome_from_dict(lot.get("genome", {}))
			dummy.genome["banked"] = true
			return dummy
	return null

# ── Slots ────────────────────────────────────────────────────────────────────
func free_slot() -> int:
	for i in range(slot_count()):
		if slots[i] == null:
			return i
	return -1

func can_cross() -> bool:
	return free_slot() >= 0

func occupied_count() -> int:
	var n: int = 0
	for cv in slots:
		if cv != null:
			n += 1
	return n

func slot_days_growing(i: int) -> int:
	if not _valid(i) or slots[i] == null:
		return 0
	return slots[i].days_growing(_today())

func slot_is_mature(i: int) -> bool:
	return slot_days_growing(i) >= mature_days()

func _valid(i: int) -> bool:
	return i >= 0 and i < slots.size()

# ── Actions ──────────────────────────────────────────────────────────────────
## Cross two parents (by id) into the first free slot. Returns slot index or -1.
func cross(a_id: String, b_id: String) -> int:
	var slot: int = free_slot()
	if slot < 0:
		return -1
	var a := get_cultivar_by_id(a_id)
	var b := get_cultivar_by_id(b_id)
	if a == null or b == null:
		return -1
	a.ensure_genome()
	b.ensure_genome()
	# XX cone mother × XY pollen father. Swap if the player picked them backwards.
	if a.karyotype != "XX" and b.karyotype == "XX":
		var tmp := a
		a = b
		b = tmp
	if a.karyotype != "XX" or b.karyotype != "XY":
		return -1
	var seedling := Cultivar.cross(a, b, _skill_luck())
	seedling.id = "cv_%d" % _next_id
	_next_id += 1
	seedling.day_planted = _today()
	_apply_fruit_boosts(seedling)
	slots[slot] = seedling
	var hk := _hk()
	if hk:
		hk.add_nursery_xp(hk.XP_PER_CROSS)
	changed.emit()
	return slot

func _apply_fruit_boosts(cv: Cultivar) -> void:
	if cv == null:
		return
	cv.ensure_genome()
	# each fruit gives according to its growth stage right now (trees peak in
	# full bloom, bushes before any fruit shows) — the cross locks it in
	var plants: Array = FruitCoculture.growing_plants()
	var result: Dictionary = FruitCoculture.apply_boosts(cv.spider_axes, plants)
	cv.spider_axes = result.get("axes", cv.spider_axes)
	cv.boost_notes = result.get("notes", [])
	cv.boost_axes = result.get("boosts", {})

## Bank pollen from an XY male (live plant). Returns the bank id or "".
func bank_pollen(male_id: String) -> String:
	var male := get_cultivar_by_id(male_id)
	if male == null:
		return ""
	male.ensure_genome()
	if male.karyotype != "XY":
		return ""
	var lot_id := "pollen_%s" % male.id
	for lot in pollen_bank:
		if String(lot.get("id", "")) == lot_id:
			return lot_id
	pollen_bank.append({
		"id": lot_id,
		"name": "%s pollen" % male.display_name(),
		"genome": HopGenome.bank_pollen(male.genome),
	})
	changed.emit()
	return lot_id

func cull(i: int) -> void:
	if _valid(i) and slots[i] != null:
		slots[i] = null
		var hk := _hk()
		if hk:
			hk.add_nursery_xp(hk.XP_PER_CULL)
		changed.emit()

func rename_seedling(i: int, new_name: String) -> void:
	if _valid(i) and slots[i] != null and new_name.strip_edges() != "":
		slots[i].working_name = new_name.strip_edges()
		changed.emit()

## Release a matured seedling to production. Returns the cultivar (for the livery
## editor / final naming) or null if it can't be released yet.
func release(i: int, final_name: String = "", logo: Dictionary = {}) -> Cultivar:
	if not _valid(i) or slots[i] == null or not slot_is_mature(i):
		return null
	var cv: Cultivar = slots[i]
	cv.released   = true
	cv.stabilized = true
	if final_name.strip_edges() != "":
		cv.final_name = final_name.strip_edges()
	elif cv.final_name == "":
		cv.final_name = cv.working_name
	if not logo.is_empty():
		cv.logo = logo
	released_cultivars.append(cv)
	slots[i] = null
	# You leave the nursery with rootstock, not a receipt — this is your hop now.
	add_rhizomes(cv.id, RELEASE_RHIZOMES)
	var hk := _hk()
	if hk:
		hk.add_nursery_xp(hk.XP_PER_RELEASE_BASE + _release_quality(cv) * hk.XP_PER_RELEASE_QUALITY)
	# Breeding and releasing a working variety is what teaches you to TEACH hop
	# breeding — bridges into the staff-side "plant_breeding" skill (mentor_only,
	# see LearningSystem/StationDatabase's "nursery" station) so you can eventually
	# hand this off to an employee via StaffRoster.instruct().
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		if not ls.is_unlocked("plant_breeding"):
			ls.raise_ceiling("plant_breeding", "mentor")
		var target: float = hk.nursery_xp if hk else 0.0
		var have: float = ls.skill("plant_breeding")
		if have < target:
			ls.grant("plant_breeding", target - have)
	changed.emit()
	return cv

## How good this cultivar's genetics turned out (0..1) — the average of its
## agronomic genes normalized to their own range. Feeds the nursery-XP bonus on
## release, so breeding toward real peaks pays off more than releasing anything
## that matures.
func _release_quality(cv: Cultivar) -> float:
	var total: float = 0.0
	var n: int = 0
	for k in Cultivar.GENE_KEYS:
		var rng: Array = Cultivar.GENE_RANGES[k]
		var span: float = float(rng[1]) - float(rng[0])
		if span <= 0.0:
			continue
		var norm: float = clampf((cv.gene_geno(k) - float(rng[0])) / span, 0.0, 1.0)
		total += norm
		n += 1
	return total / float(maxi(1, n))

# ── Rhizomes & hop-key resolution ────────────────────────────────────────────
# A "hop key" is either a landrace display name ("Citra") or a bred cultivar id
# ("cv_3"). The farm stores one of these on each trellis cell, and everything
# downstream (season math, planting cost, harvest banking) resolves through here.

func is_bred_key(key: String) -> bool:
	return key.begins_with(BRED_PREFIX)

func released_by_id(cid: String) -> Cultivar:
	for cv in released_cultivars:
		if cv.id == cid:
			return cv
	return null

## Returns a HopDatabase.Hop for a landrace key, or a Cultivar for a bred key.
## Both expose ideal_season / hardiness / aroma, so either can be handed to the
## HopDatabase season & aroma helpers.
func resolve_hop(key: String):
	if is_bred_key(key):
		return released_by_id(key)
	return HopDatabase.get_hop_by_display(key)

## Player-facing name for a hop key (Hop.display_name is a field, Cultivar's is
## a method, so callers go through this instead of duck-typing the name).
func hop_label(key: String) -> String:
	if is_bred_key(key):
		var cv := released_by_id(key)
		return cv.display_name() if cv else key
	return key

func rhizome_count(cid: String) -> int:
	return int(rhizomes.get(cid, 0))

func add_rhizomes(cid: String, n: int) -> void:
	if cid == "" or n <= 0:
		return
	rhizomes[cid] = rhizome_count(cid) + n
	changed.emit()

## Spend one rhizome to plant. Returns false (and plants nothing) if you're out.
func spend_rhizome(cid: String) -> bool:
	if rhizome_count(cid) <= 0:
		return false
	rhizomes[cid] = rhizome_count(cid) - 1
	changed.emit()
	return true

## Rhizomes gained from harvesting one of your own plants — up to
## MAX_RHIZOMES_PER_HARVEST, scaled by how well the plant was grown (0–100).
static func rhizomes_from_harvest(grow_quality: float) -> int:
	if grow_quality >= 70.0:
		return MAX_RHIZOMES_PER_HARVEST
	if grow_quality >= 40.0:
		return 1
	return 0

# ── Day roll ─────────────────────────────────────────────────────────────────
## Driven by end_day_hud's sleep path (TimeManager.day_changed isn't emitted
## there), same as FarmState / MaltHouseState. Announces seedlings that matured
## overnight so the player doesn't have to walk out to the nursery to find out.
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var newly: Array = []
	for i in range(slots.size()):
		var cv: Cultivar = slots[i]
		if cv == null or cv.matured_announced:
			continue
		if slot_is_mature(i):
			cv.matured_announced = true
			newly.append(cv.display_name())
	if newly.is_empty():
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		if newly.size() == 1:
			gm.show_toast("Hop nursery: %s matured — ready to evaluate." % newly[0])
		else:
			gm.show_toast("Hop nursery: %d seedlings matured — ready to evaluate." % newly.size())
	changed.emit()

# ── Save / load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var slot_dicts: Array = []
	for cv in slots:
		slot_dicts.append(null if cv == null else cv.to_dict())
	var rel_dicts: Array = []
	for cv in released_cultivars:
		rel_dicts.append(cv.to_dict())
	return { "slots": slot_dicts, "released": rel_dicts, "next_id": _next_id,
		"rhizomes": rhizomes.duplicate(), "wild": wild_cultivars.map(func(c): return c.to_dict()),
		"pollen_bank": pollen_bank.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	slots.clear()
	slots.resize(MAX_SLOT_COUNT)
	var slot_dicts: Array = data.get("slots", [])
	for i in range(mini(slot_dicts.size(), MAX_SLOT_COUNT)):
		var sd = slot_dicts[i]
		slots[i] = null if sd == null else Cultivar.from_dict(sd as Dictionary)
	released_cultivars.clear()
	for rd in data.get("released", []):
		released_cultivars.append(Cultivar.from_dict(rd as Dictionary))
	_next_id = int(data.get("next_id", 1))
	rhizomes = (data.get("rhizomes", {}) as Dictionary).duplicate()
	wild_cultivars.clear()
	for wd in data.get("wild", []):
		wild_cultivars.append(Cultivar.from_dict(wd as Dictionary))
	pollen_bank = (data.get("pollen_bank", []) as Array).duplicate(true)
	changed.emit()

## (12-02) A cutting off a wild forest vine (ForestLife.take_cutting): a new parent.
func add_wild(cv: Cultivar) -> void:
	for w in wild_cultivars:
		if w.id == cv.id:
			return
	cv.ensure_genome()
	wild_cultivars.append(cv)
	changed.emit()
