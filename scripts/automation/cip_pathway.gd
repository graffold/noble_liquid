# cip_pathway.gd — a cleaning pathway: the outlet from the cleaning tanks to the vessel being
# cleaned, and the return back. Plain Dictionary state, like the tanks'.
#
# A pathway does ONE job at a time: a clean, or one caustic / acid tank going round and round
# through the bypass, which joins the outlet to the return. The conductivity meter sits on
# the return, so it reads a tank that's circulating, and sees caustic coming back from a
# clean. Tanks say which pathway they're piped to (state "path"). TankAutomation shares
# the pathways out. The pump cart is still there as a pathway of its own, with no bypass
# and no return.
class_name CipPathway

const COUNT := 3
const PARTS := {
	"bypass": {"name": "Bypass and valve", "item": "bypass_valve", "buy": 200},
	"meter": {"name": "Conductivity meter", "item": "conductivity_meter", "buy": 240},
}

static func new_state(number: int, factory: bool) -> Dictionary:
	return {"pathway": number, "factory": factory, "bypass": factory, "meter": factory}

static func is_path(s: Dictionary) -> bool:
	return s.has("pathway")

## What to look at next ("" = it has everything).
static func hint(s: Dictionary) -> String:
	if not s["bypass"]:
		return "With a bypass, a caustic or acid tank on this pathway can go round on its own and mix."
	if not s["meter"]:
		return "The bypass mixes, but nothing reads the strength. A meter on the return does, and it sees caustic coming back from a clean."
	return ""
