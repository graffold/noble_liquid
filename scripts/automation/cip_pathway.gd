# cip_pathway.gd — a cleaning pathway: the outlet from the cleaning tanks to the vessel being
# cleaned, and the return back. Plain Dictionary state, like the tanks'.
#
# A pathway does ONE job at a time: a clean, or one caustic / acid tank going round and round
# through the bypass, which joins the outlet to the return. Tanks say which pathway they're
# piped to (state "path"). TankAutomation shares the pathways out. The pump cart is still
# there as a pathway of its own, with no bypass and no return. CipLines is what joins a
# pathway to the vessels: its hoses, or hard pipe.
#
# Meters go anywhere along either pipe, and only see what flows past them:
#   skid side of the bypass    a tank going round, and cleans
#   far side of the bypass     cleans only
#   on the outlet / return     what goes out to a clean / what comes back from it
# So the skid side of the return sees the most.
class_name CipPathway

const COUNT := 3
const PARTS := {
	"bypass": {"name": "Bypass and valve", "item": "bypass_valve", "buy": 200},
	"heater": {"name": "Pipe heater", "item": "pipe_heater", "buy": 320},
	"box": {"name": "Control box", "item": "control_box", "buy": 150},
}
const METERS := {
	"conductivity": {"name": "Conductivity meter", "item": "conductivity_meter", "buy": 240, "pic": "part_return_meter"},
	"temperature": {"name": "Temperature meter", "item": "temperature_meter", "buy": 90, "pic": "part_temp_meter"},
	"flow": {"name": "Flow meter", "item": "flow_meter", "buy": 140, "pic": "part_flow_meter"},
	"turbidity": {"name": "Turbidity meter", "item": "turbidity_meter", "buy": 170, "pic": "part_turb_meter"},
}
const PIPES := {"out": "outlet", "back": "return"}
const MOST_METERS := 6
const BYPASS_AT := 0.76       # where the bypass joins, part of the way along the pipes

static func new_state(number: int, factory: bool) -> Dictionary:
	var s := {"pathway": number, "factory": factory, "hose_on": {"out": "", "back": ""}, "bypass": factory, "meters": [],
			"heater": factory, "box": factory, "heat_on": false, "wash_to": 150.0}
	if factory:
		s["meters"] = [new_meter("conductivity", "back", 0.30, true), new_meter("temperature", "back", 0.58, true),
				new_meter("flow", "out", 0.40, true)]
	return s

static func new_meter(type: String, pipe := "back", at := 0.30, factory := false) -> Dictionary:
	return {"type": type, "pipe": pipe, "at": at, "factory": factory, "seen": 0.0}

static func is_path(s: Dictionary) -> bool:
	return s.has("pathway")

## A pathway saved when its one meter was fixed to the return.
static func bring_up_to_date(s: Dictionary) -> void:
	if s.has("meters"):
		return
	s["meters"] = new_state(0, true)["meters"] if s["factory"] else ([new_meter("conductivity")] if s.get("meter", false) else [])
	s.erase("meter")

## What a meter can see: "round" (a tank on the bypass), "out" and "back" (a clean).
static func sees(m: Dictionary) -> Array[String]:
	var what: Array[String] = []
	what.append(m["pipe"])
	if float(m["at"]) < BYPASS_AT:
		what.append("round")
	return what

## `gal` gallons go past `what`: every flow meter that sees it adds them up ("seen").
static func flowed(s: Dictionary, what: String, gal: float) -> void:
	for m: Dictionary in s.get("meters", []):
		if m["type"] == "flow" and sees(m).has(what):
			m["seen"] = float(m.get("seen", 0.0)) + gal

## The pathway's first meter of `type` that sees `what` ({} = none does).
static func meter(s: Dictionary, type: String, what: String) -> Dictionary:
	for m: Dictionary in s.get("meters", []):
		if m["type"] == type and sees(m).has(what):
			return m
	return {}

static func has_meter(s: Dictionary, type: String, what: String) -> bool:
	return not meter(s, type, what).is_empty()

## What a meter is good for where it sits.
static func use_of(m: Dictionary) -> String:
	var see := sees(m)
	var round := see.has("round")
	var back := see.has("back")
	match m["type"]:
		"conductivity":
			if back:
				return "It reads a tank going round for dosing, and sees caustic coming back from a clean." if round else "It sees caustic coming back from a clean. It can't see a tank going round, because that turns off at the bypass."
			return "It reads a tank going round for dosing. It can't see what comes back from a clean." if round else "It only sees what goes out to a clean, so it can't dose a tank or catch caustic coming back."
		"temperature":
			var clean := " It also shows how hot a clean comes back, so a control box can warm it up first." if back else ""
			return ("It lets a tank's heater hold the heat you set." if round else "It can't see a tank going round, so it's no help to a heater.") + clean
		"flow":
			return "It counts what comes back from a clean. On the outlet it could stop a fill." if back else "It counts what goes out, so a fill stops at the right amount and the pump stops if a tank runs dry."
		"turbidity":
			return "It sees when the rinse water runs clear, so a rinse uses less." if back else "Water going out is always clear. On the return it can see when a rinse is done."
	return ""

## What to look at next ("" = it has what it needs).
static func hint(s: Dictionary) -> String:
	if not s["bypass"]:
		return "With a bypass, a caustic or acid tank on this pathway can go round on its own and mix."
	if not has_meter(s, "conductivity", "round"):
		return "The bypass mixes, but nothing reads the strength of a tank going round. That takes a conductivity meter on the skid side of the bypass."
	if s["heater"] and not CipHeat.is_watched(s):
		return "The pipe heater is only a switch, and left on it can get too hot. With a control box and a temperature meter on the return it holds the heat you set."
	if s["box"] and not s["heater"]:
		return "The control box can wait for a hot return, but a cold tank takes heat out of the water. A pipe heater puts it back."
	return ""
