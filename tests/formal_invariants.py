#!/usr/bin/env python3
"""Bounded exhaustive checker for the Noble Liquid vertical-slice state machine.

The model is extracted from web/scripts/brewery.gd, player.gd, and the hosted
overlay command path. BFS explores every reachable discrete state and checks
floor reachability, warp-door pairing, the Day → Night → Summary → Play Again
loop, input locks, dialog collapse, and the mobile CSS floor.
"""

from __future__ import annotations

import re
import sys
from collections import deque
from dataclasses import dataclass, replace
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BREWERY = (ROOT / "web/scripts/brewery.gd").read_text(encoding="utf-8")
PLAYER = (ROOT / "web/scripts/player.gd").read_text(encoding="utf-8")
HTML = (ROOT / "web/shell/noble.html").read_text(encoding="utf-8")

FLOORS = ("cellar", "taproom", "stage")
FLOOR_STATIONS = {
    "cellar": ("brew", "trap_keg", "keg_cellar"),
    "taproom": ("tap", "oven", "pizza", "doors", "trap_flour", "keg_taproom"),
    "stage": ("band", "sound", "trap_sandbag", "keg_stage"),
}
DOORS = {
    "brass_cellar": ("cellar", "stage", "brass_stage"),
    "brass_stage": ("stage", "cellar", "brass_cellar"),
    "crimson_tap": ("taproom", "stage", "crimson_booth"),
    "crimson_booth": ("stage", "taproom", "crimson_tap"),
}
STAIRS = {
    "stair_left": {"cellar": "taproom", "taproom": "stage", "stage": "taproom"},
    "stair_right": {"cellar": "taproom", "taproom": "cellar", "stage": "taproom"},
}
PHASES = ("day", "night", "summary")
MICROS = ("", "pour", "pizza", "sound", "mash")
BEER_PAY = 16
PIZZA_PAY = 5
SOUND_PAY = 5
PAIRING_MULT = 1.5


def extract_script_facts() -> dict[str, object]:
    sizes = [int(n) for n in re.findall(r"font-size:\s*(\d+)px", HTML)]
    return {
        "night_seconds": "NIGHT_SECONDS := 105.0" in BREWERY,
        "pour_seconds": "POUR_SECONDS := 2.4" in BREWERY,
        "floors_named": all(label in BREWERY for label in ("Cellar", "Taproom", "Stage")),
        "doors_named": all(door in BREWERY for door in DOORS),
        "stairs_named": "stair_left" in BREWERY and "stair_right" in BREWERY,
        "input_locked_respected": "input_locked" in PLAYER,
        "ladder_climb": "on_ladder" in PLAYER,
        "overlay_hides_touch": "overlay_owns_touch" in (ROOT / "web/scripts/touch_pad.gd").read_text(encoding="utf-8"),
        "dialog_collapse_bridge": "collapse" in BREWERY and "dialog-toggle" in HTML,
        "player_accel": "move_toward" in PLAYER or "ACCEL" in PLAYER,
        "css_floor": bool(sizes) and min(sizes) >= 18,
        "open_doors": "Open Doors" in BREWERY and 'id="open-doors"' in HTML,
        "play_again": "_play_again" in BREWERY and 'id="play-again"' in HTML,
        "building_sprite": "rooms/building.png" in BREWERY,
        "expand_stretch": 'window/stretch/aspect="expand"' in (ROOT / "web/project.godot").read_text(encoding="utf-8"),
        "nintendo_cluster": all(token in HTML for token in ('id="touch-a"', 'id="touch-b"', 'id="touch-1"', 'id="touch-2"', 'id="action-cluster"')),
        "overlay_refocus": "focusCanvas()" in HTML and "sendCmd({ secondary: true })" in HTML,
        "keyboard_wasd": all(token in (ROOT / "web/project.godot").read_text(encoding="utf-8") for token in ("physical_keycode\":65", "physical_keycode\":68", "physical_keycode\":87", "physical_keycode\":83")),
        "keyboard_actions": all(token in (ROOT / "web/project.godot").read_text(encoding="utf-8") for token in ("secondary={", "action_1={", "action_2={", "physical_keycode\":74", "physical_keycode\":75")),
        "keg_kick": "rolling_keg.gd" in BREWERY and "_kick_keg" in BREWERY and "secondary" in BREWERY,
        "brewing_first": "BEER_PAY := 16" in BREWERY and "PAIRING_MULT := 1.5" in BREWERY and "Mash Tun" in BREWERY,
        "door_badges": "★1 Brass" in BREWERY and "♦2 Crimson" in BREWERY,
        "ladder_grab": "LADDER_GRAB := 32.0" in BREWERY and "grab_ladder" in PLAYER,
        "ladder_land": "LADDER_LAND := 24.0" in BREWERY and "leave_ladder" in PLAYER,
        "walk_up_door": "_try_up_door" in BREWERY and "_try_walk_door" not in BREWERY,
        "pint_slide": "_slide_pint" in BREWERY and "holding_pint" in BREWERY,
        "mash_stir": "A/D STIR" in BREWERY and "_stir_mash" in BREWERY,
        "pour_tilt": "HOLD A + TAP B" in BREWERY and "_settle_foam" in BREWERY,
        "pizza_peel": "A/D PEEL" in BREWERY,
        "sound_seq": "_roll_sound_seq" in BREWERY and "_sound_prompt" in BREWERY,
        "play_prompt": 'id="play-prompt"' in HTML,
    }


def floor_spots(floor: str) -> tuple[str, ...]:
    doors = tuple(door for door, (src, _dst, _back) in DOORS.items() if src == floor)
    return FLOOR_STATIONS[floor] + doors + ("stair_left", "stair_right")


def door_graph_ok() -> list[str]:
    errors: list[str] = []
    for door, (src, dst, back) in DOORS.items():
        if src not in FLOORS or dst not in FLOORS:
            errors.append(f"door {door} leaves the floor set")
        if back not in DOORS:
            errors.append(f"door {door} has no return {back}")
            continue
        back_src, back_dst, back_back = DOORS[back]
        if back_src != dst or back_dst != src or back_back != door:
            errors.append(f"door {door} return {back} is not inverse")
        if src == dst:
            errors.append(f"door {door} does not leave its floor")
    adj: dict[str, set[str]] = {floor: set() for floor in FLOORS}
    for _door, (src, dst, _back) in DOORS.items():
        adj[src].add(dst)
    for floor in FLOORS:
        for stair in STAIRS.values():
            adj[floor].add(stair[floor])
    for start in FLOORS:
        seen = {start}
        frontier = [start]
        while frontier:
            node = frontier.pop()
            for nxt in adj[node]:
                if nxt not in seen:
                    seen.add(nxt)
                    frontier.append(nxt)
        missing = set(FLOORS) - seen
        if missing:
            errors.append(f"floor {start} cannot reach {sorted(missing)}")
    return errors


@dataclass(frozen=True)
class State:
    phase: str = "day"
    floor: str = "taproom"
    near: str = ""
    intro: bool = True
    teaser: bool = False
    locked: bool = False
    collapsed: bool = False
    transitioning: bool = False
    arrive_floor: str = ""
    arrive_near: str = ""
    picked_brew: bool = False
    picked_pizza: bool = False
    picked_band: bool = False
    micro: str = ""
    night_ticks: int = 0
    orders: int = 0
    keg_stock: int = 0
    pairing: bool = False
    rival_stunned: bool = False
    holding_pint: bool = False
    on_ladder: bool = False

    def key(self) -> tuple:
        return (
            self.phase,
            self.floor,
            self.near,
            self.intro,
            self.teaser,
            self.locked,
            self.collapsed,
            self.transitioning,
            self.arrive_floor,
            self.arrive_near,
            self.picked_brew,
            self.picked_pizza,
            self.picked_band,
            self.micro,
            self.night_ticks,
            self.orders,
            self.keg_stock,
            self.pairing,
            self.rival_stunned,
            self.holding_pint,
            self.on_ladder,
        )


def valid(state: State) -> bool:
    if state.phase not in PHASES or state.floor not in FLOORS:
        return False
    if state.micro not in MICROS:
        return False
    if state.night_ticks < 0 or state.night_ticks > 3 or state.orders < 0 or state.orders > 3:
        return False
    if state.keg_stock < 0 or state.keg_stock > 2:
        return False
    if (state.teaser or state.transitioning or state.micro or state.phase == "summary") and not state.locked:
        return False
    if state.locked and not (state.teaser or state.transitioning or state.micro or state.phase == "summary"):
        return False
    if state.micro and state.phase == "summary":
        return False
    if state.micro and state.micro != "mash" and state.phase != "night":
        return False
    if state.holding_pint and state.phase != "night":
        return False
    if state.holding_pint and state.micro and state.micro != "mash":
        return False
    if state.on_ladder and (state.teaser or state.transitioning or state.micro or state.phase == "summary"):
        return False
    if state.transitioning:
        if state.arrive_floor not in FLOORS or state.arrive_near not in DOORS:
            return False
        if DOORS[state.arrive_near][0] != state.arrive_floor:
            return False
    elif state.arrive_floor or state.arrive_near:
        return False
    if state.near and state.near not in floor_spots(state.floor) and not state.transitioning:
        return False
    return True


def _lock_for(state: State) -> bool:
    return state.teaser or state.transitioning or bool(state.micro) or state.phase == "summary"


def tick(state: State) -> State:
    nxt = state
    if nxt.transitioning:
        nxt = replace(
            nxt,
            floor=nxt.arrive_floor,
            near=nxt.arrive_near,
            transitioning=False,
            arrive_floor="",
            arrive_near="",
            locked=False,
        )
        nxt = replace(nxt, locked=_lock_for(nxt))
    if nxt.phase == "night" and not nxt.micro and not nxt.teaser:
        ticks = min(3, nxt.night_ticks + 1)
        if ticks >= 3:
            nxt = replace(nxt, phase="summary", night_ticks=ticks, locked=True, micro="", on_ladder=False, holding_pint=False)
        else:
            nxt = replace(nxt, night_ticks=ticks)
    return nxt


def _begin_transition(state: State, door: str) -> State:
    src, dst, back = DOORS[door]
    if state.floor != src:
        return state
    return replace(
        state,
        transitioning=True,
        locked=True,
        arrive_floor=dst,
        arrive_near=back,
        intro=False,
        on_ladder=False,
    )


def interact(state: State) -> State:
    if state.teaser or state.transitioning:
        return state
    if state.phase == "summary":
        return play_again(state)
    if state.micro:
        orders = min(3, state.orders + 1)
        keg = state.keg_stock
        pairing = state.pairing
        if state.micro == "mash":
            keg = min(2, keg + 1)
        elif state.micro == "pour":
            nxt = replace(state, micro="", holding_pint=True, orders=state.orders)
            return replace(nxt, locked=_lock_for(nxt))
        elif state.micro == "pizza":
            pairing = True
        nxt = replace(state, micro="", orders=orders, keg_stock=keg, pairing=pairing)
        return replace(nxt, locked=_lock_for(nxt))
    if state.intro:
        return replace(state, intro=False)
    if state.near == "":
        return state
    near = state.near
    if near in DOORS:
        return _begin_transition(state, near)
    if near in STAIRS:
        return replace(state, intro=False, on_ladder=True)
    nxt = replace(state, intro=False)
    if near == "brew" and nxt.phase in ("day", "night"):
        nxt = replace(nxt, picked_brew=True, micro="mash", locked=True, on_ladder=False)
    elif near == "pizza" and nxt.phase == "day":
        nxt = replace(nxt, picked_pizza=True)
    elif near == "band" and nxt.phase == "day":
        nxt = replace(nxt, picked_band=True)
    elif near == "doors" and nxt.phase == "day":
        nxt = replace(nxt, phase="night", night_ticks=0, picked_brew=True, picked_pizza=True, picked_band=True)
    elif near == "tap" and nxt.phase == "night":
        if nxt.holding_pint:
            return nxt
        nxt = replace(nxt, micro="pour", locked=True, on_ladder=False)
    elif near == "oven" and nxt.phase == "night":
        if nxt.holding_pint:
            return nxt
        nxt = replace(nxt, micro="pizza", locked=True, on_ladder=False)
    elif near == "sound" and nxt.phase == "night":
        if nxt.holding_pint:
            return nxt
        nxt = replace(nxt, micro="sound", locked=True, on_ladder=False)
    return nxt


def walk(state: State, station: str) -> State:
    if state.locked:
        return state
    if station not in floor_spots(state.floor):
        return state
    return replace(state, near=station, on_ladder=False)


CLIMB = {
    ("cellar", "up"): "taproom",
    ("taproom", "up"): "stage",
    ("taproom", "down"): "cellar",
    ("stage", "down"): "taproom",
}


def climb(state: State, direction: str) -> State:
    if state.locked:
        return state
    if state.near not in STAIRS and not state.on_ladder:
        return state
    dest = CLIMB.get((state.floor, direction))
    if not dest:
        return state
    return replace(state, floor=dest, on_ladder=False, near=state.near if state.near in STAIRS else "stair_left")


def enter_up(state: State) -> State:
    if state.teaser or state.transitioning or state.locked:
        return state
    if state.near in DOORS:
        return _begin_transition(state, state.near)
    return state


def leave(state: State) -> State:
    if state.locked:
        return state
    return replace(state, near="")


def dismiss(state: State) -> State:
    if not state.teaser:
        return state
    nxt = replace(state, teaser=False)
    return replace(nxt, locked=_lock_for(nxt))


def open_teaser(state: State) -> State:
    if state.transitioning or state.micro:
        return state
    return replace(state, teaser=True, locked=True, intro=False, on_ladder=False)


def collapse(state: State) -> State:
    if state.teaser or state.transitioning:
        return state
    return replace(state, collapsed=True)


def expand(state: State) -> State:
    return replace(state, collapsed=False)


def play_again(state: State) -> State:
    if state.phase != "summary":
        return state
    return State(phase="day", floor="taproom", intro=False, collapsed=False)


def open_doors(state: State) -> State:
    if state.phase != "day" or state.locked:
        return state
    return replace(state, phase="night", night_ticks=0, intro=False, picked_brew=True, picked_pizza=True, picked_band=True)


def secondary(state: State) -> State:
    if state.micro == "pour":
        return state
    if state.locked or state.phase != "night":
        return state
    if state.holding_pint:
        keg = max(0, state.keg_stock - 1)
        orders = min(3, state.orders + 1)
        return replace(state, holding_pint=False, keg_stock=keg, orders=orders)
    if state.near.startswith("trap_") or state.near.startswith("keg_"):
        return replace(state, rival_stunned=True)
    return state


def beer_payout(stars: int, pairing: bool, vibe_rush: bool) -> int:
    pay = BEER_PAY + stars * 4
    if pairing:
        pay = int(round(pay * PAIRING_MULT))
    if vibe_rush:
        pay += 8
    return pay


ACTIONS = (
    [
        ("interact", interact),
        ("secondary", secondary),
        ("enter_up", enter_up),
        ("climb_up", lambda s: climb(s, "up")),
        ("climb_down", lambda s: climb(s, "down")),
        ("tick", tick),
        ("leave", leave),
        ("dismiss", dismiss),
        ("open_teaser", open_teaser),
        ("collapse", collapse),
        ("expand", expand),
        ("play_again", play_again),
        ("open_doors", open_doors),
    ]
    + [(f"walk:{station}", lambda s, station=station: walk(s, station)) for station in sorted({spot for floor in FLOORS for spot in floor_spots(floor)})]
)


def successors(state: State) -> list[tuple[str, State]]:
    return [(name, fn(state)) for name, fn in ACTIONS]


def bfs() -> dict[str, object]:
    start = State()
    queue = deque([(start, [])])
    seen = {start.key(): start}
    violations: list[str] = []
    max_depth = 0

    while queue:
        state, trace = queue.popleft()
        max_depth = max(max_depth, len(trace))
        if not valid(state):
            violations.append(f"invalid state reached via {trace}: {state}")
            continue
        for action, nxt in successors(state):
            if state.locked and action.startswith("walk:") and nxt.near != state.near:
                violations.append(f"walk succeeded while locked: {trace} {action}")
            if state.locked and action == "leave" and nxt.near != state.near:
                violations.append(f"leave succeeded while locked: {trace}")
            if state.collapsed and action.startswith("walk:") and state.locked is False and nxt.locked:
                violations.append(f"collapsed dialog locked walking: {trace} {action}")
            if action == "collapse" and nxt.locked and not (nxt.teaser or nxt.transitioning or nxt.micro or nxt.phase == "summary"):
                violations.append(f"collapse stuck input lock: {trace}")
            key = nxt.key()
            if key not in seen:
                seen[key] = nxt
                queue.append((nxt, trace + [action]))

    floors_reached = {s.floor for s in seen.values()}
    stations_reached = {s.near for s in seen.values() if s.near}
    phases_reached = {s.phase for s in seen.values()}
    summary_states = [s for s in seen.values() if s.phase == "summary"]
    replay_ok = any(play_again(s).phase == "day" and not play_again(s).locked for s in summary_states)

    locked_forever = [s for s in seen.values() if s.transitioning and tick(s).transitioning]
    if locked_forever:
        violations.append(f"transition never unlocked: {locked_forever[0]}")

    stuck_micro = [s for s in seen.values() if s.micro and interact(s).micro]
    if stuck_micro:
        violations.append(f"micro-game did not release: {stuck_micro[0]}")

    return {
        "states": len(seen),
        "max_depth": max_depth,
        "floors_reached": sorted(floors_reached),
        "stations_reached": sorted(stations_reached),
        "phases_reached": sorted(phases_reached),
        "replay_ok": replay_ok,
        "violations": violations,
        "summary_states": len(summary_states),
    }


def shortest_trace_to_summary() -> list[str]:
    start = State()
    queue = deque([(start, [])])
    seen = {start.key()}
    while queue:
        state, trace = queue.popleft()
        if state.phase == "summary":
            return trace
        for action, nxt in successors(state):
            if nxt.key() not in seen and valid(nxt):
                seen.add(nxt.key())
                queue.append((nxt, trace + [action]))
    return []


def main() -> int:
    facts = extract_script_facts()
    missing = [name for name, value in facts.items() if value is False]
    result = bfs()
    trace = shortest_trace_to_summary()
    graph_errors = door_graph_ok()
    print("Noble Liquid formal invariant checker")
    print(f"extracted facts: {facts}")
    print(f"reachable states: {result['states']}")
    print(f"floors reached: {result['floors_reached']}")
    print(f"stations reached: {result['stations_reached']}")
    print(f"phases reached: {result['phases_reached']}")
    print(f"shortest summary trace ({len(trace)}): {' -> '.join(trace)}")

    errors: list[str] = []
    if missing:
        errors.append(f"script facts missing: {missing}")
    errors.extend(graph_errors)
    needed_floors = set(FLOORS)
    if needed_floors - set(result["floors_reached"]):
        errors.append(f"unreachable floors: {needed_floors - set(result['floors_reached'])}")
    needed_doors = set(DOORS)
    if needed_doors - set(result["stations_reached"]):
        errors.append(f"unreachable warp doors: {needed_doors - set(result['stations_reached'])}")
    if set(PHASES) - set(result["phases_reached"]):
        errors.append(f"unreachable phases: {set(PHASES) - set(result['phases_reached'])}")
    if not result["replay_ok"]:
        errors.append("Play Again did not return to an unlocked Day Prep")
    if result["violations"]:
        errors.extend(result["violations"][:12])
    if not trace:
        errors.append("no Day → Night → Summary trace")

    collapsed = collapse(State(intro=False))
    if collapsed.locked or not collapsed.collapsed:
        errors.append("collapse locked movement or failed to collapse")
    if walk(collapsed, "tap").near != "tap":
        errors.append("walk failed while dialog collapsed")
    door = State(intro=False, near="brass_cellar", floor="cellar")
    moved = tick(enter_up(door))
    if moved.floor != "stage" or moved.near != "brass_stage" or moved.locked or moved.transitioning:
        errors.append(f"Up at the brass cellar door did not warp: {moved}")
    moved = tick(interact(door))
    if moved.floor != "stage" or moved.near != "brass_stage" or moved.locked or moved.transitioning:
        errors.append(f"brass cellar door did not land on the return mat: {moved}")
    back = tick(interact(replace(moved, near="brass_stage")))
    if back.floor != "cellar" or back.near != "brass_cellar":
        errors.append(f"brass return door did not restore the cellar: {back}")
    crimson = State(intro=False, near="crimson_tap", floor="taproom")
    booth = tick(interact(crimson))
    if booth.floor != "stage" or booth.near != "crimson_booth":
        errors.append(f"crimson tap door did not land in the booth: {booth}")
    home = tick(interact(replace(booth, near="crimson_booth")))
    if home.floor != "taproom" or home.near != "crimson_tap":
        errors.append(f"crimson return door did not restore the taproom: {home}")
    night = open_doors(State(intro=False, floor="taproom", near="doors"))
    if night.phase != "night" or night.locked:
        errors.append(f"Open Doors did not start an unlocked night: {night}")
    summary = night
    for _ in range(3):
        summary = tick(summary)
    if summary.phase != "summary" or not summary.locked:
        errors.append(f"night ticks did not reach a locked summary: {summary}")
    again = play_again(summary)
    if again.phase != "day" or again.locked:
        errors.append(f"Play Again left a stuck lock: {again}")
    pouring = interact(replace(night, near="tap"))
    if pouring.micro != "pour" or not pouring.locked:
        errors.append(f"pour micro-game did not lock input: {pouring}")
    poured = interact(pouring)
    if poured.micro or poured.locked or not poured.holding_pint:
        errors.append(f"finishing the pour did not hand over a pint: {poured}")
    served = secondary(poured)
    if served.holding_pint or served.orders < 1:
        errors.append(f"B slide did not serve the pint: {served}")
    climbed = climb(walk(State(intro=False, floor="taproom"), "stair_left"), "up")
    if climbed.floor != "stage":
        errors.append(f"ladder climb from taproom did not reach the stage: {climbed}")
    down = climb(walk(State(intro=False, floor="stage"), "stair_left"), "down")
    if down.floor != "taproom":
        errors.append(f"ladder climb down from stage did not reach the taproom: {down}")
    teaser = open_teaser(State(intro=False))
    if interact(teaser) != teaser:
        errors.append("interact during teaser was not a no-op")
    mash = interact(State(intro=False, floor="cellar", near="brew"))
    if mash.micro != "mash" or not mash.locked:
        errors.append(f"day mash micro-game did not lock input: {mash}")
    charged = interact(mash)
    if charged.micro or charged.locked or charged.keg_stock < 1:
        errors.append(f"finishing mash did not charge a keg: {charged}")
    kicked = secondary(replace(night, near="keg_taproom", floor="taproom"))
    if not kicked.rival_stunned:
        errors.append(f"keg kick did not stun a rival: {kicked}")
    trapped = secondary(replace(night, near="trap_flour", floor="taproom"))
    if not trapped.rival_stunned:
        errors.append(f"drop-trap did not stun a rival: {trapped}")
    beer = beer_payout(2, False, False)
    pizza = PIZZA_PAY
    sound = SOUND_PAY
    if beer <= pizza or beer <= sound:
        errors.append(f"beer payout {beer} is not the hero score over pizza {pizza} / sound {sound}")
    paired = beer_payout(2, True, False)
    if paired < int(round(beer * PAIRING_MULT)):
        errors.append(f"pairing multiplier did not raise beer tips: {paired} vs {beer}")
    rushed = beer_payout(2, False, True)
    if rushed <= beer:
        errors.append(f"vibe rush did not bonus beer tips: {rushed} vs {beer}")
    html = HTML
    if "sendCmd({ secondary: true })" not in html or "focusCanvas()" not in html:
        errors.append("overlay B button does not send secondary and refocus the canvas")
    if "WASD climb/doors · A brew · B slide/kick · 1 · 2" not in html:
        errors.append("desktop key hints missing")
    if 'id="play-prompt"' not in html:
        errors.append("play prompt overlay missing")

    if errors:
        print("COUNTEREXAMPLES / FAILURES:")
        for item in errors:
            print(f" - {item}")
        return 1
    print("All modeled invariants hold: floors, warp doors, day/night loop, locks, collapse, CSS floor, Nintendo pad, keg stun, brewing-first pay.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
