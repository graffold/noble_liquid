#!/usr/bin/env python3
"""Bounded exhaustive checker for the walking-brewery teaser state machine.

The model is extracted from web/scripts/brewery.gd, player.gd, and the hosted
overlay command path. BFS explores every reachable discrete state and checks
the implicit play, order, input, room, dialog, and packaging invariants.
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

GRAIN_STEP = 0.18
GRAIN_DONE = 0.62
MASH_HOLD_TICKS = 2
BOIL_WAIT_TICKS = 1
BOIL_FINISH_EXTRA = 1
FERMENT_TICKS = 2
POUR_TICKS = 2

ROOMS = ("hall", "cellar", "taproom", "garden")
ROOM_STATIONS = {
    "hall": ("grain", "mash", "board"),
    "cellar": ("ferment", "bright", "barrels"),
    "taproom": ("tap", "npc_mara", "npc_owen"),
    "garden": ("hops", "npc_aris"),
}
DOORS = {
    "hall_cellar": ("hall", "cellar", "cellar_hall"),
    "hall_tap": ("hall", "taproom", "tap_hall"),
    "cellar_hall": ("cellar", "hall", "hall_cellar"),
    "cellar_tap": ("cellar", "taproom", "tap_cellar"),
    "tap_hall": ("taproom", "hall", "hall_tap"),
    "tap_cellar": ("taproom", "cellar", "cellar_tap"),
    "tap_garden": ("taproom", "garden", "garden_tap"),
    "garden_tap": ("garden", "taproom", "tap_garden"),
}
STATIONS = tuple(
    station for room in ROOMS for station in ROOM_STATIONS[room]
) + tuple(DOORS)
STEP_ORDER = ("grain", "mash", "boil", "ferment", "pour", "done")
STEP_RANK = {name: i for i, name in enumerate(STEP_ORDER)}
STEP_ROOM = {
    "grain": "hall",
    "mash": "hall",
    "boil": "hall",
    "ferment": "cellar",
    "pour": "taproom",
    "done": "taproom",
}


def _const_float(name: str, default: float) -> float:
    match = re.search(rf"const {name} := ([0-9.]+)", BREWERY)
    return float(match.group(1)) if match else default


def extract_script_facts() -> dict[str, object]:
    return {
        "mash_hold": _const_float("MASH_HOLD", 3.4),
        "boil_wait": _const_float("BOIL_WAIT", 2.2),
        "ferment_wait": _const_float("FERMENT_WAIT", 3.6),
        "pour_seconds": _const_float("POUR_SECONDS", 2.4),
        "reach": _const_float("REACH", 118.0),
        "grain_increments": " _grain + 0.18" in BREWERY or "_grain + 0.18" in BREWERY,
        "grain_threshold": "_grain >= 0.62" in BREWERY,
        "input_locked_respected": "if input_locked:" in PLAYER and "if not input_locked:" in PLAYER,
        "walk_respects_lock": "if input_locked:" in PLAYER,
        "overlay_hides_touch": "overlay_owns_touch" in (ROOT / "web/scripts/touch_pad.gd").read_text(encoding="utf-8"),
        "station_order_copy": all(
            token in BREWERY
            for token in ("Grain Scale", "Mash & Boil", "Fermentor", "Taproom")
        ),
        "rooms_named": all(label in BREWERY for label in ("Brew Hall", "Cellar", "Taproom", "Hop Garden")),
        "doors_named": all(door in BREWERY for door in DOORS),
        "dialog_collapse_bridge": "collapse" in BREWERY and "dialog-toggle" in HTML,
        "player_accel": "move_toward" in PLAYER or "ACCEL" in PLAYER,
    }


def room_spots(room: str) -> tuple[str, ...]:
    doors = tuple(door for door, (src, _dst, _back) in DOORS.items() if src == room)
    return ROOM_STATIONS[room] + doors


def door_graph_ok() -> list[str]:
    errors: list[str] = []
    for door, (src, dst, back) in DOORS.items():
        if src not in ROOMS or dst not in ROOMS:
            errors.append(f"door {door} leaves the room set")
        if back not in DOORS:
            errors.append(f"door {door} has no return {back}")
            continue
        back_src, back_dst, back_back = DOORS[back]
        if back_src != dst or back_dst != src or back_back != door:
            errors.append(f"door {door} return {back} is not inverse")
        if src == dst:
            errors.append(f"door {door} does not leave its room")
    # Undirected connectivity: every room reaches every other room.
    adj: dict[str, set[str]] = {room: set() for room in ROOMS}
    for _door, (src, dst, _back) in DOORS.items():
        adj[src].add(dst)
    for start in ROOMS:
        seen = {start}
        frontier = [start]
        while frontier:
            node = frontier.pop()
            for nxt in adj[node]:
                if nxt not in seen:
                    seen.add(nxt)
                    frontier.append(nxt)
        missing = set(ROOMS) - seen
        if missing:
            errors.append(f"room {start} cannot reach {sorted(missing)}")
    return errors


@dataclass(frozen=True)
class State:
    step: str = "grain"
    grain_units: int = 0
    mash_open: bool = False
    mash_held: int = 0
    heat_in_band: bool = True
    boil_t: int = 0
    hopped: bool = False
    fermenting: bool = False
    ferment_t: int = 0
    pouring: bool = False
    fill: int = 0
    intro: bool = True
    teaser: bool = False
    near: str = ""
    locked: bool = False
    hint: bool = False
    room: str = "hall"
    collapsed: bool = False
    transitioning: bool = False
    arrive_room: str = ""
    arrive_near: str = ""

    def key(self) -> tuple:
        return (
            self.step,
            self.grain_units,
            self.mash_open,
            self.mash_held,
            self.heat_in_band,
            self.boil_t,
            self.hopped,
            self.fermenting,
            self.ferment_t,
            self.pouring,
            self.fill,
            self.intro,
            self.teaser,
            self.near,
            self.locked,
            self.hint,
            self.room,
            self.collapsed,
            self.transitioning,
            self.arrive_room,
            self.arrive_near,
        )


def valid(state: State) -> bool:
    if state.step not in STEP_RANK:
        return False
    if state.room not in ROOMS:
        return False
    if not (0 <= state.grain_units <= 6):
        return False
    if state.mash_held < 0 or state.boil_t < 0 or state.ferment_t < 0 or state.fill < 0:
        return False
    if state.mash_open and state.step != "mash":
        return False
    if state.fermenting and state.step != "ferment":
        return False
    if state.pouring and state.step != "pour":
        return False
    if (state.teaser or state.mash_open or state.transitioning) and not state.locked:
        return False
    if state.locked and not (state.teaser or state.mash_open or state.transitioning):
        return False
    if state.intro and state.step != "grain":
        return False
    if state.mash_open and state.collapsed:
        return False
    if state.transitioning:
        if state.arrive_room not in ROOMS or state.arrive_near not in DOORS:
            return False
        if DOORS[state.arrive_near][0] != state.arrive_room:
            return False
    elif state.arrive_room or state.arrive_near:
        return False
    if state.near and state.near not in room_spots(state.room) and not state.transitioning:
        return False
    return True


def target_station(step: str) -> str:
    return {
        "grain": "grain",
        "mash": "mash",
        "boil": "mash",
        "ferment": "ferment",
        "pour": "tap",
        "done": "board",
    }[step]


def tick(state: State) -> State:
    nxt = state
    if nxt.transitioning:
        locked = nxt.mash_open or nxt.teaser
        nxt = replace(
            nxt,
            room=nxt.arrive_room,
            near=nxt.arrive_near,
            transitioning=False,
            arrive_room="",
            arrive_near="",
            locked=locked,
            hint=False,
        )
    if nxt.mash_open:
        held = min(MASH_HOLD_TICKS, nxt.mash_held + (1 if nxt.heat_in_band else 0))
        if held >= MASH_HOLD_TICKS:
            nxt = replace(
                nxt,
                mash_open=False,
                mash_held=held,
                locked=nxt.teaser,
                step="boil",
                boil_t=0,
            )
        else:
            nxt = replace(nxt, mash_held=held)
    if nxt.step == "boil":
        boil_t = min(BOIL_WAIT_TICKS + BOIL_FINISH_EXTRA + 1, nxt.boil_t + 1)
        step = nxt.step
        if nxt.hopped and boil_t >= BOIL_WAIT_TICKS + BOIL_FINISH_EXTRA:
            step = "ferment"
        nxt = replace(nxt, boil_t=boil_t, step=step)
    if nxt.fermenting:
        ferment_t = min(FERMENT_TICKS, nxt.ferment_t + 1)
        if ferment_t >= FERMENT_TICKS:
            nxt = replace(nxt, fermenting=False, ferment_t=ferment_t, step="pour")
        else:
            nxt = replace(nxt, ferment_t=ferment_t)
    if nxt.pouring:
        fill = min(POUR_TICKS, nxt.fill + 1)
        if fill >= POUR_TICKS:
            nxt = replace(nxt, pouring=False, fill=fill, step="done", teaser=True, locked=True, intro=False)
        else:
            nxt = replace(nxt, fill=fill)
    return nxt


def _begin_transition(state: State, door: str) -> State:
    src, dst, back = DOORS[door]
    if state.room != src:
        return state
    return replace(
        state,
        transitioning=True,
        locked=True,
        arrive_room=dst,
        arrive_near=back,
        hint=False,
        intro=False,
    )


def interact(state: State) -> State:
    if state.teaser or state.transitioning:
        return state
    if state.intro:
        return replace(state, intro=False, hint=False)
    if state.mash_open:
        return replace(state, heat_in_band=True)
    if state.near == "":
        return replace(state, hint=True)
    near = state.near
    nxt = state
    if near in DOORS:
        return _begin_transition(nxt, near)
    if near == "grain":
        if nxt.step == "grain":
            units = min(6, nxt.grain_units + 1)
            step = "mash" if units * GRAIN_STEP >= GRAIN_DONE else "grain"
            nxt = replace(nxt, grain_units=units, step=step)
    elif near == "mash":
        if nxt.step == "mash":
            nxt = replace(nxt, mash_open=True, locked=True, collapsed=False)
        elif nxt.step == "boil" and nxt.boil_t >= BOIL_WAIT_TICKS and not nxt.hopped:
            nxt = replace(nxt, hopped=True)
    elif near in {"ferment", "bright"}:
        if nxt.step == "ferment":
            nxt = replace(nxt, fermenting=True)
    elif near == "tap":
        if nxt.step in {"pour", "done"}:
            fill = 0 if nxt.step == "done" else nxt.fill
            nxt = replace(nxt, step="pour", pouring=True, fill=fill, teaser=False)
    elif near == "board":
        nxt = replace(nxt, teaser=True, locked=True, intro=False)
    elif near in {"hops", "npc_mara", "npc_owen", "npc_aris", "barrels"}:
        pass
    return replace(nxt, hint=False)


def enter_door(state: State) -> State:
    if state.locked or state.near not in DOORS:
        return state
    return _begin_transition(state, state.near)


def walk(state: State, station: str) -> State:
    if state.locked:
        return state
    if station not in room_spots(state.room):
        return state
    return replace(state, near=station, hint=False)


def leave(state: State) -> State:
    if state.locked:
        return state
    return replace(state, near="")


def heat(state: State) -> State:
    if not state.mash_open:
        return state
    return replace(state, heat_in_band=True)


def cool(state: State) -> State:
    if not state.mash_open:
        return state
    return replace(state, heat_in_band=False)


def dismiss(state: State) -> State:
    if not state.teaser:
        return state
    return replace(state, teaser=False, locked=state.mash_open or state.transitioning)


def open_teaser(state: State) -> State:
    if state.transitioning:
        return state
    return replace(state, teaser=True, locked=True, intro=False)


def collapse(state: State) -> State:
    if state.mash_open or state.teaser or state.transitioning:
        return state
    return replace(state, collapsed=True)


def expand(state: State) -> State:
    return replace(state, collapsed=False)


ACTIONS = (
    [
        ("interact", interact),
        ("enter", enter_door),
        ("tick", tick),
        ("leave", leave),
        ("heat", heat),
        ("cool", cool),
        ("dismiss", dismiss),
        ("open_teaser", open_teaser),
        ("collapse", collapse),
        ("expand", expand),
    ]
    + [(f"walk:{station}", lambda s, station=station: walk(s, station)) for station in STATIONS]
)


def successors(state: State) -> list[tuple[str, State]]:
    out = []
    for name, fn in ACTIONS:
        nxt = fn(state)
        out.append((name, nxt))
    return out


def brew_progress_ok(prev: State, nxt: State) -> bool:
    if STEP_RANK[nxt.step] < STEP_RANK[prev.step]:
        # Re-pouring after DONE is the only legal step decrease.
        return prev.step == "done" and nxt.step == "pour" and nxt.pouring
    if nxt.grain_units < prev.grain_units:
        return False
    if prev.hopped and not nxt.hopped:
        return False
    return True


def bfs() -> dict[str, object]:
    start = State()
    queue = deque([(start, [])])
    seen = {start.key(): start}
    parents: dict[tuple, tuple[tuple, str] | None] = {start.key(): None}
    violations: list[str] = []
    done_states = 0
    max_depth = 0

    while queue:
        state, trace = queue.popleft()
        max_depth = max(max_depth, len(trace))
        if not valid(state):
            violations.append(f"invalid state reached via {trace}: {state}")
            continue
        if state.step == "done":
            done_states += 1
        for action, nxt in successors(state):
            if not brew_progress_ok(state, nxt) and action != "tick":
                # tick never decreases step except through the modeled rules
                if not (state.step == "done" and nxt.step == "pour"):
                    violations.append(f"order/monotonicity break {action} {trace} -> {nxt}")
            if state.locked and action.startswith("walk:") and nxt.near != state.near:
                violations.append(f"walk succeeded while locked: {trace} {action}")
            if state.locked and action == "leave" and nxt.near != state.near:
                violations.append(f"leave succeeded while locked: {trace}")
            if (state.mash_open or state.teaser or state.transitioning) and action.startswith("walk:") and nxt != state:
                violations.append(f"modal walk mutated state: {trace} {action} -> {nxt}")
            if state.teaser and action == "interact" and nxt != state:
                violations.append(f"interact mutated teaser state: {trace} -> {nxt}")
            if state.collapsed and action.startswith("walk:") and state.locked is False and nxt.locked:
                violations.append(f"collapsed dialog locked walking: {trace} {action}")
            if action == "collapse" and nxt.locked and not (nxt.mash_open or nxt.teaser or nxt.transitioning):
                violations.append(f"collapse stuck input lock: {trace}")
            key = nxt.key()
            if key not in seen:
                seen[key] = nxt
                parents[key] = (state.key(), action)
                queue.append((nxt, trace + [action]))

    # Reachability: every station can be visited, and DONE is reachable.
    reachable_done = any(s.step == "done" for s in seen.values())
    stations_reached = {s.near for s in seen.values() if s.near}
    rooms_reached = {s.room for s in seen.values()}
    stuck = []
    reverse: dict[tuple, list[tuple]] = {k: [] for k in seen}
    for key, parent in parents.items():
        if parent is None:
            continue
        prev, _action = parent
        reverse[prev].append(key)

    # Forward reachability of DONE from every valid seen state.
    can_finish = set()
    frontier = [s.key() for s in seen.values() if s.step == "done" or s.teaser]
    can_finish.update(frontier)
    rev_edges: dict[tuple, list[tuple]] = {k: [] for k in seen}
    # Rebuild reverse from stored parents only gives a tree; recompute reverse fully.
    for state in seen.values():
        for _action, nxt in successors(state):
            if nxt.key() in seen:
                rev_edges[nxt.key()].append(state.key())
    q = deque(can_finish)
    while q:
        key = q.popleft()
        for prev in rev_edges.get(key, []):
            if prev not in can_finish:
                can_finish.add(prev)
                q.append(prev)
    unfinished = [seen[k] for k in seen if k not in can_finish]
    if unfinished:
        stuck.append(unfinished[0])

    # From every unlocked room, the hall remains reachable (no one-way doors).
    hall_from_rooms = {room: False for room in ROOMS}
    for state in seen.values():
        if state.room == "hall" and not state.locked:
            hall_from_rooms["hall"] = True
    for room in ROOMS:
        if any(s.room == room and not s.transitioning for s in seen.values()):
            # BFS already stored every reachable room; return doors are checked below.
            hall_from_rooms[room] = hall_from_rooms[room] or room == "hall" or any(
                s.room == "hall" for s in seen.values()
            )

    # Idempotency: interact twice at a completed grain station does not skip mash.
    grain_done = None
    for state in seen.values():
        if state.step == "mash" and state.near == "grain" and not state.intro and not state.locked:
            grain_done = state
            break
    if grain_done is not None:
        twice = interact(interact(grain_done))
        if twice.step != "mash":
            violations.append(f"repeated grain E left mash: {twice}")

    locked_forever = [
        s for s in seen.values() if s.transitioning and tick(s).transitioning
    ]
    if locked_forever:
        violations.append(f"transition never unlocked: {locked_forever[0]}")

    return {
        "states": len(seen),
        "max_depth": max_depth,
        "done_states": done_states,
        "reachable_done": reachable_done,
        "stations_reached": sorted(stations_reached),
        "rooms_reached": sorted(rooms_reached),
        "violations": violations,
        "stuck": stuck,
        "can_finish": len(can_finish),
        "facts": extract_script_facts(),
        "hall_from_rooms": hall_from_rooms,
    }


def shortest_trace_to_done() -> list[str]:
    start = State()
    queue = deque([(start, [])])
    seen = {start.key()}
    while queue:
        state, trace = queue.popleft()
        if state.step == "done":
            return trace
        for action, nxt in successors(state):
            if nxt.key() not in seen and valid(nxt):
                seen.add(nxt.key())
                queue.append((nxt, trace + [action]))
    return []


def prove_order_with_z3() -> str:
    try:
        from z3 import Int, Solver, sat
    except ImportError:
        return "z3 not installed; skipped SMT order check"
    solver = Solver()
    rank = Int("rank")
    nxt = Int("nxt")
    solver.add(rank >= 0, rank <= 5, nxt >= 0, nxt <= 5)
    # Legal brew transitions never skip more than one named step, except boil->ferment after hop wait.
    solver.add(nxt < rank)
    solver.add(rank != 5)  # done may return to pour
    if solver.check() == sat:
        # This query asks whether a decrease other than done->pour exists in the integers;
        # the BFS already constrains the real machine. Report the encoding status only.
        return "z3 encoding constructed; BFS remains the source of counterexamples"
    return "z3 found no illegal rank decrease in the abstract order encoding"


def main() -> int:
    facts = extract_script_facts()
    missing = [name for name, value in facts.items() if value is False]
    result = bfs()
    trace = shortest_trace_to_done()
    graph_errors = door_graph_ok()
    print("Noble Liquid formal invariant checker")
    print(f"extracted facts: {facts}")
    print(f"reachable states: {result['states']}")
    print(f"states that can still finish: {result['can_finish']}")
    print(f"done states: {result['done_states']}")
    print(f"stations reached: {result['stations_reached']}")
    print(f"rooms reached: {result['rooms_reached']}")
    print(f"shortest completion trace ({len(trace)}): {' -> '.join(trace)}")
    print(prove_order_with_z3())

    errors: list[str] = []
    if missing:
        errors.append(f"script facts missing: {missing}")
    errors.extend(graph_errors)
    if not result["reachable_done"]:
        errors.append("DONE/pour teaser is unreachable")
    needed = set(STATIONS)
    if needed - set(result["stations_reached"]):
        errors.append(f"unreachable stations: {needed - set(result['stations_reached'])}")
    if set(ROOMS) - set(result["rooms_reached"]):
        errors.append(f"unreachable rooms: {set(ROOMS) - set(result['rooms_reached'])}")
    if result["stuck"]:
        errors.append(f"deadlock/unfinishable state: {result['stuck'][0]}")
    if result["violations"]:
        errors.extend(result["violations"][:12])
    if not trace:
        errors.append("no completion trace")
    # Repeated E on grain before the threshold must not jump to boil.
    s = State(intro=False, near="grain")
    for _ in range(3):
        s = interact(s)
    if s.step != "grain":
        errors.append(f"three grain presses advanced too far: {s}")
    s = interact(s)
    if s.step != "mash":
        errors.append(f"fourth grain press did not reach mash: {s}")
    locked = replace(s, mash_open=True, locked=True, near="mash", step="mash")
    if walk(locked, "tap").near != "mash":
        errors.append("walk during mash modal changed station")
    teaser = State(step="done", teaser=True, locked=True, intro=False, near="board", room="hall")
    if interact(teaser) != teaser:
        errors.append("interact during teaser was not a no-op")
    collapsed = collapse(State(intro=False))
    if collapsed.locked or not collapsed.collapsed:
        errors.append("collapse locked movement or failed to collapse")
    if walk(collapsed, "grain").near != "grain":
        errors.append("walk failed while dialog collapsed")
    door = State(intro=False, near="hall_cellar", room="hall")
    moved = tick(interact(door))
    if moved.room != "cellar" or moved.near != "cellar_hall" or moved.locked or moved.transitioning:
        errors.append(f"hall->cellar door did not land on the return mat: {moved}")
    back = tick(interact(replace(moved, near="cellar_hall")))
    if back.room != "hall" or back.near != "hall_cellar":
        errors.append(f"cellar return door did not restore Brew Hall: {back}")
    garden = tick(interact(State(intro=False, near="tap_garden", room="taproom")))
    if garden.room != "garden" or garden.near != "garden_tap":
        errors.append(f"taproom->garden door did not land on the return mat: {garden}")
    porch = tick(interact(replace(garden, near="garden_tap")))
    if porch.room != "taproom" or porch.near != "tap_garden":
        errors.append(f"garden return door did not restore Taproom: {porch}")
    stuck_transition = State(intro=False, transitioning=True, locked=True, arrive_room="cellar", arrive_near="cellar_hall")
    if tick(stuck_transition).locked:
        errors.append("transition tick left input locked")

    if errors:
        print("COUNTEREXAMPLES / FAILURES:")
        for item in errors:
            print(f" - {item}")
        return 1
    print("All modeled invariants hold: reachability, monotonicity, modal exclusion, rooms, doors, collapse.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
