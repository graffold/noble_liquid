# glassblowing_skill.gd — Autoload "GlassblowingSkill".
#
# The player's glassblowing know-how — mirrors HopKnowledge (overall + per-item
# score). Earned by attempting the glass blowing minigame; widens the "good"
# scoring window as it grows, so a skilled blower wastes less molten glass on
# harder shapes. Furnace TIER (see GlassStationState) gates which shapes are
# even attemptable; this skill only affects success/quality within a tier.
extends Node

signal changed

const MAX := 100.0
const XP_PER_ATTEMPT := 4.0            # base XP per minigame attempt
const BASE_TOLERANCE := 0.12           # +/- window at zero skill (harder to land)
const MAX_TOLERANCE := 0.32            # +/- window at mastery (much more forgiving)

var overall: float = 0.0
var type_xp: Dictionary = {}           # glass_var -> 0..100

## Personal-best hand-blown score per glass type (0..1). A type is "unlocked"
## for auto-production (see GlassAutoShapeState) once it has an entry here —
## only non-cracked attempts ever set/raise this.
var best_score: Dictionary = {}        # glass_var -> 0..1

## The SHAPE of the player's best hand-blown attempt per glass type, so blown
## glasses can carry their real outline + volume into the pour. Updated in
## lockstep with best_score (only when a non-cracked attempt sets a new best).
##   blown_design[var] = { widths:[...], heights:[...], volume_oz: float }
var blown_design: Dictionary = {}      # glass_var -> Dictionary

## Brewery-logo etch settings per glass type. Chosen at the end of the blowing
## minigame and remembered per type. Each entry:
##   { mode: "none"|"embossed", outline: float(px, unused now), ox: float, oy: float }
## mode "embossed" = the player's vinyl logo raised in the clear glass (GlassRelief);
## old saves' "colored" / "embedded" read back as "embossed". Was: "embedded" = white
## outline-only of every vinyl/word (etched look); ox/oy = drag offset on glass.
var etch_settings: Dictionary = {}     # glass_var -> Dictionary

const DEFAULT_ETCH := {"mode": "embossed", "outline": 3.0, "ox": 0.0, "oy": 0.0}

## Colorant dip settings per glass type. Chosen right before shaping starts
## (the "Dip & Roll" picker) and remembered per type, same as etch_settings.
##   colorant_settings[var] = { metal: String, pattern: String }
## metal "" / "none" = clear glass, today's unchanged behavior; pattern is one
## of "speckle"/"streak"/"feather" and is meaningless when metal is empty.
var colorant_settings: Dictionary = {}   # glass_var -> Dictionary

func set_colorant(glass_var: String, metal: String, pattern: String) -> void:
	colorant_settings[glass_var] = {"metal": metal, "pattern": pattern}
	changed.emit()

## The stored colorant settings for a glass type (a fresh copy), or clear/none
## if the type has never been dipped.
func get_colorant(glass_var: String) -> Dictionary:
	var d = colorant_settings.get(glass_var, null)
	if d == null:
		return {"metal": "", "pattern": ""}
	return {"metal": str(d.get("metal", "")), "pattern": str(d.get("pattern", ""))}

func type_knowledge(glass_var: String) -> float:
	return float(type_xp.get(glass_var, 0.0))

## The stored etch settings for a glass type (a fresh copy), or the default
## (embossed, centred) if the type has never been set.
func get_etch(glass_var: String) -> Dictionary:
	var d = etch_settings.get(glass_var, null)
	if d == null:
		return DEFAULT_ETCH.duplicate()
	return {
		"mode":    GlassRelief.normalize_mode(str(d.get("mode", "embossed"))),
		"outline": float(d.get("outline", 3.0)),
		"ox":      float(d.get("ox", 0.0)),
		"oy":      float(d.get("oy", 0.0)),
	}

func set_etch(glass_var: String, mode: String, outline: float, ox: float, oy: float) -> void:
	etch_settings[glass_var] = {"mode": mode, "outline": outline, "ox": ox, "oy": oy}
	changed.emit()

## Is a logo etched on this glass type? Defaults to TRUE (mode "embossed") so a
## player who designed a logo gets it by default the first time.
func is_etched(glass_var: String) -> bool:
	return str(get_etch(glass_var).get("mode", "embossed")) != "none"

## True once the player has successfully hand-blown this glass type at least
## once (a cracked attempt does not count).
func is_unlocked(glass_var: String) -> bool:
	return best_score.has(glass_var)

func best_score_for(glass_var: String) -> float:
	return float(best_score.get(glass_var, 0.0))

## The stored best-attempt shape for a glass type ({widths, heights, volume_oz}),
## or {} if the player has never blown this type.
func blown_design_for(glass_var: String) -> Dictionary:
	return (blown_design.get(glass_var, {}) as Dictionary)

## Record the outcome of one minigame attempt. XP is earned either way (you
## learn from a crack too); the personal-best record only ever rises, and
## only from a non-cracked attempt — auto-production always uses this record.
## When a non-cracked attempt matches or beats the best, its SHAPE (`design` =
## {widths, heights, volume_oz}) is stored too, so blown glasses carry the best
## outline/volume.
func record_attempt(glass_var: String, score: float, cracked: bool, difficulty_tier: int = 1, design: Dictionary = {}) -> void:
	add_craft_xp(glass_var, difficulty_tier)
	if not cracked:
		var prev := best_score_for(glass_var)
		var s := clampf(score, 0.0, 1.0)
		if not design.is_empty() and (not best_score.has(glass_var) or s >= prev):
			blown_design[glass_var] = {
				"widths":    (design.get("widths", []) as Array).duplicate(),
				"heights":   (design.get("heights", []) as Array).duplicate(),
				"volume_oz": float(design.get("volume_oz", 16.0)),
				"has_foot":  bool(design.get("has_foot", false)),
			}
		best_score[glass_var] = maxf(prev, s)
		changed.emit()

## Scoring tolerance (fraction) for the minigame's timing/shaping windows.
## Widens from BASE to MAX as overall skill grows; harder tiers still score on
## a tighter absolute window (applied by the minigame itself), this just makes
## the player more consistent within whatever tier they're attempting.
func success_tolerance() -> float:
	var t := clampf(overall / MAX, 0.0, 1.0)
	return lerpf(BASE_TOLERANCE, MAX_TOLERANCE, t)

## Called once per minigame attempt (success OR failure — you learn either way).
## `difficulty_tier` (1-3) weights XP so harder shapes teach faster.
func add_craft_xp(glass_var: String, difficulty_tier: int = 1) -> void:
	if glass_var == "":
		return
	var gain := XP_PER_ATTEMPT * float(max(1, difficulty_tier))
	type_xp[glass_var] = minf(MAX, type_knowledge(glass_var) + gain)
	overall = minf(MAX, overall + gain * 0.3)
	changed.emit()

## 1-5 star rating for a minigame result score (0..1), reusing the same star
## banding convention as MaltQuality (round(q/20) on a 0-100 scale) so glass
## quality reads consistently with malt/hop quality elsewhere.
static func star_count(score: float) -> int:
	return MaltQuality.star_count(clampf(score, 0.0, 1.0) * 100.0)

static func stars(score: float) -> String:
	return MaltQuality.stars(clampf(score, 0.0, 1.0) * 100.0)

func get_save_data() -> Dictionary:
	return {
		"overall": overall,
		"type_xp": type_xp.duplicate(),
		"best_score": best_score.duplicate(),
		"etch_settings": etch_settings.duplicate(true),
		"blown_design": blown_design.duplicate(true),
		"colorant_settings": colorant_settings.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	overall = float(data.get("overall", 0.0))
	type_xp = (data.get("type_xp", {}) as Dictionary).duplicate()
	best_score = (data.get("best_score", {}) as Dictionary).duplicate()
	etch_settings = (data.get("etch_settings", {}) as Dictionary).duplicate(true)
	blown_design = (data.get("blown_design", {}) as Dictionary).duplicate(true)
	colorant_settings = (data.get("colorant_settings", {}) as Dictionary).duplicate(true)
	# Migrate the old bool-only `etched_logo` flag from earlier saves.
	if etch_settings.is_empty() and data.has("etched_logo"):
		for k in (data["etched_logo"] as Dictionary):
			var on := bool(data["etched_logo"][k])
			etch_settings[k] = {"mode": "embossed" if on else "none", "outline": 3.0, "ox": 0.0, "oy": 0.0}
	changed.emit()
