# cip_pump.gd — the pumps a cleaning pathway or a dosing jug can have. Any of them goes in
# either place; they're just good at different things.
#   centrifugal  a fan in a housing: moves a lot, but can't measure. It needs a good depth of
#                water over its inlet, and dosing with it goes in by the gulp.
#   lobe         two lobes that turn together: a steady middling flow that doesn't mind a little
#                air, so a wash takes less water. Doses quickly, in small gulps.
#   diaphragm    pushes a set amount with every stroke: exact, down to a trickle, and slow.
class_name CipPump

# gpm = the most it moves. sump = share of the usual depth of water it needs under it.
# As a dosing pump, in ounces: gulp = the least it can put in at once, lo and hi = what its
# dial goes between (a minute), ease = as slow as it goes by itself near the target.
const KINDS := {
	"centrifugal": {"name": "Centrifugal", "item": "centrifugal_pump", "buy": 260, "gpm": 200.0, "sump": 1.0,
			"gulp": 64.0, "lo": 320.0, "hi": 800.0, "ease": 320.0},
	"lobe": {"name": "Lobe", "item": "lobe_pump", "buy": 420, "gpm": 30.0, "sump": 0.4,
			"gulp": 4.0, "lo": 20.0, "hi": 120.0, "ease": 8.0},
	"diaphragm": {"name": "Diaphragm", "item": "dosing_pump", "buy": 180, "gpm": 5.0, "sump": 0.4,
			"gulp": 0.0, "lo": 4.0, "hi": 40.0, "ease": 0.4},
}
const OWN := "centrifugal"       # what a pathway comes with, and keeps by it when another is fitted
const WEAK := 0.5                # under this share of the flow a spray ball wants, it only dribbles

## The pump a pathway has ({} = the pump cart, which has a centrifugal one).
static func of(path: Dictionary) -> Dictionary:
	return KINDS[path.get("pump", OWN)]

## How much of the flow a spray ball wants (gal/min) this pathway's pump gives it.
static func share(path: Dictionary, wants: float) -> float:
	return minf(1.0, float(of(path)["gpm"]) / maxf(wants, 0.1))

## What it's like on a pathway, and as a dosing pump.
static func on_path(kind: String) -> String:
	match kind:
		"lobe":
			return "Lobe pump: a steady 30 gal/min. It doesn't mind a little air, so a wash takes less water. Too slow for big tanks."
		"diaphragm":
			return "Diaphragm pump: exact but slow, 5 gal/min. A spray ball wants far more, so it only dribbles."
	return "Centrifugal pump: moves as much as any spray ball wants."

static func on_doser(kind: String) -> String:
	match kind:
		"lobe":
			return "Lobe pump: doses fast, 4 oz at a time. Quick for a full tank, easy to overshoot in a low one."
		"centrifugal":
			return "Centrifugal pump: moves a lot, but can't measure. Chemical goes in 64 oz at a time."
	return "Diaphragm pump: a set amount every stroke. Slow and exact."
