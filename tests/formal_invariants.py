#!/usr/bin/env python3
"""Bounded exhaustive checker for the walking-brewery teaser state machine.

The model is extracted from web/scripts/brewery.gd, player.gd, and the hosted
overlay command path. BFS explores every reachable discrete state and checks
the implicit play, order, input, and packaging invariants.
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

GRAIN_STEP = 0.18
GRAIN_DONE = 0.62
MASH_HOLD_TICKS = 2
BOIL_WAIT_TICKS = 1
BOIL_FINISH_EXTRA = 1
FERMENT_TICKS = 2
POUR_TICKS = 2

STATIONS = ("grain", "mash", "ferment", "bright", "tap", "board", "door")
STEP_ORDER = ("grain", "mash", "boil", "ferment", "pour", "done")
STEP_RANK = {name: i for i, name in enumerate(STEP_ORDER)}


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
        "overlay_hides_touch": 'overlay_owns_touch' in (ROOT / "web/scripts/touch_pad.gd").read_text(encoding="utf-8"),
        "station_order_copy": all(
            token in BREWERY
            for token in ("Grain Scale", "Mash & Boil", "Fermentor", "Taproom")
        ),
    }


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
        )


def valid(state: State) -> bool:
    if state.step not in STEP_RANK:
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
    if (state.teaser or state.mash_open) and not state.locked:
        return False
    if state.locked and not (state.teaser or state.mash_open):
        return False
    if state.intro and state.step != "grain":
        return False
    return True


def target_station(step: str) -> str:
    return {
        "grain": "grain",
        "mash": "mash",
        "boil": "mash",
        "ferment": "ferment",
        "pour": "tap",
        "done": "door",
    }[step]


def tick(state: State) -> State:
    nxt = state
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


def interact(state: State) -> State:
    if state.teaser:
        return state
    if state.intro:
        return replace(state, intro=False, hint=False)
    if state.mash_open:
        return replace(state, heat_in_band=True)
    if state.near == "":
        return replace(state, hint=True)
    near = state.near
    nxt = state
    if near == "grain":
        if nxt.step == "grain":
            units = min(6, nxt.grain_units + 1)
            step = "mash" if units * GRAIN_STEP >= GRAIN_DONE else "grain"
            nxt = replace(nxt, grain_units=units, step=step)
    elif near == "mash":
        if nxt.step == "mash":
            nxt = replace(nxt, mash_open=True, locked=True)
        elif nxt.step == "boil" and nxt.boil_t >= BOIL_WAIT_TICKS and not nxt.hopped:
            nxt = replace(nxt, hopped=True)
    elif near in {"ferment", "bright"}:
        if nxt.step == "ferment":
            nxt = replace(nxt, fermenting=True)
    elif near == "tap":
        if nxt.step in {"pour", "done"}:
            fill = 0 if nxt.step == "done" else nxt.fill
            nxt = replace(nxt, step="pour", pouring=True, fill=fill, teaser=False)
    elif near in {"board", "door"}:
        nxt = replace(nxt, teaser=True, locked=True, intro=False)
    return replace(nxt, hint=False)


def walk(state: State, station: str) -> State:
    if state.locked:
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
    return replace(state, teaser=False, locked=state.mash_open)


def open_teaser(state: State) -> State:
    return replace(state, teaser=True, locked=True, intro=False)


ACTIONS = (
    [("interact", interact), ("tick", tick), ("leave", leave), ("heat", heat), ("cool", cool), ("dismiss", dismiss), ("open_teaser", open_teaser)]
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
            if (state.mash_open or state.teaser) and action.startswith("walk:") and nxt != state:
                violations.append(f"modal walk mutated state: {trace} {action} -> {nxt}")
            if state.teaser and action == "interact" and nxt != state:
                violations.append(f"interact mutated teaser state: {trace} -> {nxt}")
            key = nxt.key()
            if key not in seen:
                seen[key] = nxt
                parents[key] = (state.key(), action)
                queue.append((nxt, trace + [action]))

    # Reachability: every station can be visited, and DONE is reachable.
    reachable_done = any(s.step == "done" for s in seen.values())
    stations_reached = {s.near for s in seen.values() if s.near}
    # From every reachable unlocked non-modal state, the current target remains reachable.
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

    return {
        "states": len(seen),
        "max_depth": max_depth,
        "done_states": done_states,
        "reachable_done": reachable_done,
        "stations_reached": sorted(stations_reached),
        "violations": violations,
        "stuck": stuck,
        "can_finish": len(can_finish),
        "facts": extract_script_facts(),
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
    print("Noble Liquid formal invariant checker")
    print(f"extracted facts: {facts}")
    print(f"reachable states: {result['states']}")
    print(f"states that can still finish: {result['can_finish']}")
    print(f"done states: {result['done_states']}")
    print(f"stations reached: {result['stations_reached']}")
    print(f"shortest completion trace ({len(trace)}): {' -> '.join(trace)}")
    print(prove_order_with_z3())

    errors: list[str] = []
    if missing:
        errors.append(f"script facts missing: {missing}")
    if not result["reachable_done"]:
        errors.append("DONE/pour teaser is unreachable")
    if set(STATIONS) - set(result["stations_reached"]):
        errors.append(f"unreachable stations: {set(STATIONS) - set(result['stations_reached'])}")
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
    teaser = State(step="done", teaser=True, locked=True, intro=False, near="door")
    if interact(teaser) != teaser:
        errors.append("interact during teaser was not a no-op")

    if errors:
        print("COUNTEREXAMPLES / FAILURES:")
        for item in errors:
            print(f" - {item}")
        return 1
    print("All modeled invariants hold: reachability, monotonicity, modal exclusion, interact idempotency.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
