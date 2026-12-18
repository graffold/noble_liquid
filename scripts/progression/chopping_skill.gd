# chopping_skill.gd — Autoload "ChoppingSkill".
#
# The player's felling know-how — mirrors GlassblowingSkill/HopKnowledge
# (overall + per-species XP, widening a "good" window with practice). Earned
# by swinging the Chop Swing HUD (scripts/forest/chop_swing_hud.gd); widens
# the sweet zone as it grows, so a practiced woodcutter has an easier time
# landing Perfect swings on the same tree species.
extends Node

signal changed

const MAX := 100.0
const XP_PER_SWING := 3.0            # base XP per resolved swing (miss included — you learn either way)
## Additive widening on top of a tree's own species-specific base sweet-zone
## width (TreeNode.sweet_zone_width — oak narrower/tougher, cork wider/softer)
## — practice makes EVERY species a bit more forgiving, it doesn't erase the
## difference between them.
const MAX_TOLERANCE_BONUS := 0.08

var overall: float = 0.0
var species_xp: Dictionary = {}      # species_label -> 0..100

## Best swing tag ever landed per species ("good" or "perfect") — "miss"
## never overwrites a prior best. Used only for a light "new personal best"
## flourish, not for any mechanical gate.
var best_tag: Dictionary = {}        # species_label -> "good" | "perfect"

func species_knowledge(species: String) -> float:
	return float(species_xp.get(species, 0.0))

## Additive bonus (0..MAX_TOLERANCE_BONUS) added on top of whichever tree's
## own base sweet-zone width — grows with overall skill, same lerp shape as
## GlassblowingSkill.success_tolerance(), just additive instead of absolute
## so per-species difficulty never gets erased by practice.
func sweet_zone_bonus() -> float:
	var t := clampf(overall / MAX, 0.0, 1.0)
	return lerpf(0.0, MAX_TOLERANCE_BONUS, t)

## Called once per resolved swing (miss included — you learn from a whiff too).
func record_attempt(species: String, tag: String) -> void:
	if species == "":
		return
	species_xp[species] = minf(MAX, species_knowledge(species) + XP_PER_SWING)
	overall = minf(MAX, overall + XP_PER_SWING * 0.3)
	if tag == "perfect":
		best_tag[species] = "perfect"
	elif tag == "good" and String(best_tag.get(species, "")) != "perfect":
		best_tag[species] = "good"
	changed.emit()

## A light star-rating flourish for a species' best-ever swing, reusing the
## SAME MaltQuality star convention every other quality system in this game
## already shares (glass, malt, hops) — not a new scale.
func best_stars(species: String) -> String:
	match String(best_tag.get(species, "")):
		"perfect": return MaltQuality.stars(MaltQuality.quality_for_star(5))
		"good":    return MaltQuality.stars(MaltQuality.quality_for_star(3))
		_:         return ""

func get_save_data() -> Dictionary:
	return {
		"overall": overall,
		"species_xp": species_xp.duplicate(),
		"best_tag": best_tag.duplicate(),
	}

func load_save_data(data: Dictionary) -> void:
	overall = float(data.get("overall", 0.0))
	species_xp = (data.get("species_xp", {}) as Dictionary).duplicate()
	best_tag = (data.get("best_tag", {}) as Dictionary).duplicate()
	changed.emit()
