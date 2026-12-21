# Cave Yeast Pipework: the OG's Yeast Vents + Auto-Laid Pipes + Blending Valves (2026-12-21)

Status: **BUILT 12-21.** Tests: `scripts/tests/yeast_vents_smoke.gd` (valves, blend math, auto layer, save/load) and `scripts/tests/yeast_vents_ui_smoke.gd` (the lesson, the cavern prompt, the route picker and the valve slider in the real cave scene). Screenshots: `tools/_yeast_vents_shot.gd`.

### Changes from the plan while building
- **Each cavern's valve sits at the cavern mouth** (the last square of its pipe, inside the cavern), not just past the T. That way every cavern can be balanced on its own, wherever later branches split off.
- **Brad + Wren come by the brewery** (like Brad + Theo did) rather than meeting you at the cave mouth: lesson visitors can only appear at the brewery today.
- **The route picker's clickable squares** are every open, empty square a pipe can reach from your network: ones you dug and ones that were already open (the OG's haulage way, the cavern itself).
- **The manifolds' old "pick one cavern" list is gone.** They're On/Off plus a live readout of the blend. Tests and the brewery bot can still force a single note with `CaveAirline.activate(note, tier)`.

## What's already in the game (so we build on it, not over it)

- **Wild Yeast Caverns** are found by digging (`scripts/cave/cave_state.gd`, `check_discovery()`), and the toast fires in `cave_dig_controller._check_cavern_discovery()`.
- **The cave pipe builder** already has Straight, Elbow, T, Cross and Valve parts, explicit ports per cell, rotate-then-place, and **swap a part in place** (`_try_replace_pipe_part`, refunds the old part).
- **A cavern counts as "piped"** once an unbroken, valve-open chain reaches it from the entrance pocket (`is_cavern_piped()`, `piped_notes()`).
- **CaveAirline** (`scripts/brewing/cave_airline.gd`) carries the air to the Sour Warehouse. Today it blows **one** note at a time, picked at either manifold, and a cave battery powers it for 3 days.
- **Vessels** (coolship 1.0 > foeder 0.6 > barrel 0.3 > packaging) all ask `CaveAirline.compute_notes()`, which already splits a stage's pickup between several notes by how long each ran. That makes blending a natural extension.
- **Valves** are only open/closed (`set_valve_open`).
- `docs/npc_lessons_todo.md` already planned **lesson #23: Brad (return), cave airline → sour warehouse**.

## 1. The tutorial: Brad + Wren tell the story of the OG's vents

**Who:** Brad leads, Wren co-teaches (`co_teachers: ["Wren"]`; she already has an appearance in `npc_appearances.gd`). **Not a first meeting** (user 12-21): Wren is here as Brad's guest, so no `first_meeting` flag and no personality "ask" from her. Her proper first meeting stays at her own brewery later (lesson #28). Her quiz step can still give the small standing a co-teacher normally earns.

**New backstory:**
- **Brad** was the OG's wild-yeast buddy. They traded cultures, and Brad was the one who got the OG obsessed with the cave air. He tells the story, warmly and a bit sad.
- **Wren** helped the OG *design* the vent system. She's the coolship obsessive and explains how each vessel drinks the air. The OG never finished it. "He got the headers in and ran out of time."

**When:** the first time the player discovers a Wild Yeast Cavern (poll `more:caverns`, gate `after: brad_theo_cave`). Brad texts right away ("You found one?! Don't touch anything. I'm bringing someone."). The two meet you at the cave mouth, or the next morning at 7 if it's past taproom time.

**What it teaches (draft beats, the script gets written for your review):**
1. Brad: the OG's dream was his **yeast vents**: take the cave's yeasty air and fill the Sour Warehouse with it. The cave entrance manifold and the warehouse's Air Intake Manifold are his. The pipes between are what's missing.
2. Wren: what the air does in each vessel. The **coolship** drinks the most (one night does most of it), **foeders** slowly over a season, **barrels** a little, and **packaging day** gives a last light touch.
3. Wren (quiz): which vessel picks up the most cave air? (Coolship.)
4. Brad (ask, taste): "If you could only pipe one cavern, which flavor would you chase?" Reveals a trait, no wrong answer.
5. Wren: blending. Each branch gets a valve, and valves can be set to a **percent**, so you can build a 25% White Grape / 75% Citrus air on purpose. "The OG wanted to play it like a mixing desk."
6. Brad: keep wild away from clean beer (already part of the #23 plan).
7. **Task:** lay the OG's line to your cavern (uses the new prompt in section 2). Then turn the line on at a manifold.
8. Reward + `notebook` entry `cave_yeast_vents`. Unlocks `wild_fermentation` (as #23 planned).

**Name:** the whole system is called the **yeast vents** in dialogue and player-facing text (prompt, toasts, manifold labels, e.g. "Yeast Vents: 25% White Grape · 75% Citrus"). Code names (`CaveAirline`, manifolds) stay the same.

This **replaces lesson #23's slot** (moves it earlier, triggered by the first cavern instead of week 4).

## 2. Auto-laying pipe to a cavern

### The prompt
When the player **steps into a discovered Wild Yeast Cavern that isn't piped yet** (and the tutorial has been seen), a note pops up:

> **Wild Yeast Cavern: Citrus**
> Connect this cavern to the OG's yeast vents?
> Route: 23 squares · You have 18 pipe
> [Choose route] [Not now]

"Not now" stays quiet for this cavern until the player re-enters it on a later day (or uses the pipe builder by hand).

### Where the pipe starts
- **No yeast pipework yet:** the route runs to the **cave entrance pocket** (the existing exhaust anchor).
- **Pipework already exists:** the game suggests the **closest existing yeast pipe** as the branch point (highlighted). The player can **click any other existing pipe square** to branch from there instead. The game swaps that square for a **T** (or a **Cross** if it's already a T) automatically.
- The route must never touch the **Intake** network (that would short it). Those squares aren't offered.

### Choosing the route (click waypoints)
1. The game finds the **shortest route through already-dug squares** (pipe only goes in dug tunnels) and draws it as a ghost line.
2. **Every cleared square is clickable.** Clicking one adds it as a **waypoint**, and the route redraws to pass through it, still shortest between waypoints. Click a waypoint again to remove it.
3. Corners turn automatically (elbows). Where the route meets existing pipe, the T is placed automatically.
4. **[Lay pipe]** to confirm, **[Reset]** to clear waypoints, **[Cancel]**.

If there's only one possible route, the waypoint step is skipped and it shows just [Lay pipe] / [Cancel].

### Cost
- **1 pipe per square.** Corners (elbows) and the branch T/Cross are **free**.
- Pipe laid by the auto-layer can still be swapped by hand in the pipe builder later (the swap refunds the part's normal cost).

### Not enough pipe: lay partial, finish later
- Lays pipe **from the starting end** (the network/entrance side) as far as your pipe goes.
- The rest stays as a **ghost outline** (saved in the save file as a "pending route").
- The **next time you enter the cave with pipe**, it finishes laying automatically (toast: "Laid 5 more pipe toward Citrus: 0 squares left.").
- The cavern only counts as piped once the line reaches it.

## 3. Percent valves and blending

### The valve
- **Every cave valve becomes a percent valve** (0–100%, 5% steps). **0% = closed.**
- Old saves: open → 100%, closed → 0%.
- Click a valve in the pipe builder to get a **slider** with a live readout:
  > Warehouse gets: **25% White Grape · 75% Citrus**
- A branch built by the auto-layer gets a valve placed on its first square past the T (set to 100%), so every cavern can be balanced without extra work. This valve is **free**, like the fittings.

### The blend math (one shared line)
- Every piped cavern with flow > 0% blows at once.
- A cavern's **flow** = all the valve percentages on its path to the entrance, multiplied together. (A 50% valve on the main trunk halves everything behind it.)
- **Blend shares** = each cavern's flow ÷ the total flow. That's the "25% / 75%".
- **Line strength** = the total flow, capped at 100%. Shutting the trunk down to 40% makes the whole air weaker without changing the blend.
- Cave seasons still apply per note (a dormant cavern still contributes its share, just weakly).

### Code changes this needs
- `CaveAirline._log` segments go from `{note_key, tier, ...}` to `{mix: {note_key: share}, strength, ...}`. Old segments load as `{mix: {note_key: 1.0}, strength: 1.0}`.
- Any valve or pipe change while the line is on **closes the current segment and opens a new one** with the new mix (same battery, same as switching notes today).
- `exposure_between` / `weighted_exposure_between` count each segment's days × share × strength per note. `compute_notes` then works unchanged on top.
- `packaging_notes` uses the current mix.
- **Manifolds** (cave entrance + Air Intake Manifold) stop picking a single note. They become **On / Off + "Blowing: 25% White Grape · 75% Citrus"**, with a hint that the blend is set by the valves in the cave.
- `CaveAirFlow` motes get tinted by the blend (a mix of note colors).
- Update `sour_warehouse_smoke`, `cave_seasons_smoke` and the brewery bot's airline checks.

## Build order

1. Percent valves + blended airline (the core math, with save migration and tests).
2. Auto-layer: route finding, waypoints, branch T, cost, partial/pending routes.
3. The cavern-entry prompt.
4. Brad + Wren lesson (script drafted for your review first, like the other lessons).

## Decided 12-21

- Player-facing name: **yeast vents**.
- Wren co-teaches as Brad's guest; it is **not** her first meeting.
