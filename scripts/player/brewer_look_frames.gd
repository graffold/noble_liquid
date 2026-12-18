# brewer_look_frames.gd — bridges the character creator's runtime sprite to the
# existing PlayerAnimator naming contract (idle_s, walk_e, carry_keg_walk_n, …).
#
# The creator (CharacterBuilder) renders 3 art directions (down/up/side) in 4
# states (idle / walk / run / carry). PlayerAnimator (player_animator.gd) asks for
# 5 base directions (s/n/e/se/ne, with west mirrored via flip_h) across a range of
# encumbrance states. This repacks the creator's frames under every name the
# animator can request so direction + walk/idle always read correctly:
#
#   direction   s → down   n → up   e / se / ne → side
#   state       idle-ish → idle,  walking → walk,  run → run,
#               carry_keg_idle / carry_case_idle → carry
#
# Frame textures are shared (referenced, not re-rendered), so the repack is cheap.
# Poses the created sprite can't express (forklift seat, pallet-jack lean, hose
# drag) fall back to the matching walk/idle here — the created brewer only has the
# art the creator can composite.
extends RefCounted
class_name BrewerLookFrames

# PlayerAnimator base direction  ->  CharacterBuilder direction suffix.
const DIR_MAP := {"s": "down", "n": "up", "e": "side", "se": "side", "ne": "side"}

# PlayerAnimator state  ->  CharacterBuilder source state (idle | walk | run | carry).
const STATE_MAP := {
	"idle": "idle",
	"walk": "walk",
	"run": "run",
	"carry_keg_idle": "carry",
	"carry_keg_walk": "walk",
	"carry_case_idle": "carry",
	"carry_case_walk": "walk",
	"drag_hose_idle": "idle",
	"drag_hose_walk": "walk",
	"pallet_jack_idle": "idle",
	"pallet_jack_walk": "walk",
	"forklift": "idle",
}

# One-entry cache: the look only changes in the creator, so in-game every scene
# entry rebuilds the same frames — skip the recomposite when the look is unchanged.
static var _cache_key: String = ""
static var _cache: SpriteFrames = null


static func build(look: CharacterAppearance) -> SpriteFrames:
	if look == null:
		return null
	var key := JSON.stringify(look.to_dict())
	if _cache != null and key == _cache_key:
		return _cache

	var src := CharacterBuilder.build_frames(look)
	if src == null or src.get_animation_names().is_empty():
		return null

	var out := SpriteFrames.new()
	out.remove_animation("default")
	for state in STATE_MAP:
		var src_state: String = STATE_MAP[state]
		for adir in DIR_MAP:
			var src_name := "%s_%s" % [src_state, DIR_MAP[adir]]
			if not src.has_animation(src_name):
				continue
			_copy_anim(src, src_name, out, "%s_%s" % [state, adir])

	_cache_key = key
	_cache = out
	return out


static func _copy_anim(src: SpriteFrames, src_name: String, out: SpriteFrames, tgt: String) -> void:
	if out.has_animation(tgt):
		return
	out.add_animation(tgt)
	out.set_animation_speed(tgt, src.get_animation_speed(src_name))
	out.set_animation_loop(tgt, src.get_animation_loop(src_name))
	for i in src.get_frame_count(src_name):
		out.add_frame(tgt, src.get_frame_texture(src_name, i), src.get_frame_duration(src_name, i))
