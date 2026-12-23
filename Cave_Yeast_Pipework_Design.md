# Cave Yeast Pipework: the OG's Yeast Vents + Auto-Laid Pipes + Blending Valves (2026-12-21)

Status: **BUILT 12-21.** Tests: `scripts/tests/yeast_vents_smoke.gd` (valves, blend math, auto layer, save/load) and `scripts/tests/yeast_vents_ui_smoke.gd` (the lesson, the cavern prompt, Walk it, and the click-a-pipe menu in the real cave scene). Screenshots: `tools/_yeast_vents_shot.gd`.

### Changes from the plan while building
- **Each cavern's valve sits at the cavern mouth** (the last square of its pipe, inside the cavern), not just past the T. That way every cavern can be balanced on its own, wherever later branches split off.
- **Brad + Wren come by the brewery** (like Brad + Theo did) rather than meeting you at the cave mouth: lesson visitors can only appear at the brewery today.
- **Route picking redone 12-21 (the click-waypoints picker felt messy).** The prompt now offers **Shortest path** or **Walk it**, and pipes are edited by clicking them in the walk-around cave. See "Choosing the route" and "Changing a pipe" below.
- **The piped floor tile is a worn tan now, not bright gold**, so the (thicker) pipe drawn on it stands out.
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
> Shortest path: 23 squares, joining your nearest yeast pipe (the T goes in free).
> Or walk the route yourself and the pipe follows you.
> You have 18 pipe.
> [Shortest path] [Walk it] [Not now]

"Not now" stays quiet for this cavern until the player re-enters it on a later day (or uses the pipe builder by hand).

### Where the pipe starts
- **No yeast pipework yet:** the route runs to the **cave entrance pocket** (the existing exhaust anchor).
- **Pipework already exists:** **Shortest path** joins the **closest existing yeast pipe** (or the entrance, if that's closer). **Walk it** joins wherever the player's walk reaches the network. Either way the game swaps that square for a **T** (or a **Cross** if it's already a T) automatically.
- The route must never touch the **Intake** network (that would short it). Those squares aren't offered.

### Choosing the route (Shortest path or Walk it, redone 12-21)
- **Shortest path** lays the shortest route through already-dug squares right away. Corners turn automatically (elbows).
- **Walk it**: start in the cavern. A **gold dotted trail** follows each square you step on (up and down floors too). **Walking back over the trail erases it.** Wandering inside the cavern restarts it from where you leave. Faint gold boxes mark every square you can join (yeast pipe or the cave entrance).
- Step off the trail (or onto a valve or a non-yeast pipe) and it waits: "step back onto the gold dots."
- Reaching a yeast pipe or the entrance pauses the game and asks:
  > **Lay pipe here?** 23 squares · You have 18 pipe. A T goes in here, on your yeast pipe (free).
  > [Lay pipe] [Keep walking] [Cancel]
- A HUD at the top shows the squares so far and a Cancel button. Code: `CaveState.plan_from_walk(cavern_id, trail)`, `cave_dig_controller.start_route_walk()` / `walk_step()`.

### Changing a pipe (click it, redone 12-21)
- Pipes are drawn **thicker with a dark outline**, joining square to square. T and Cross have a bigger hub. A valve is a wheel (green open, amber part-way, red shut) with its **%** above it.
- **Click any pipe square** (or stand on it and press **V**) for a menu: **Straight / Elbow / T / Cross / Valve** (with how many you have), plus the **% slider** on a valve.
- Choosing a **T, Cross or Elbow** that could face more than one way asks **which way the new opening faces** (→ East, ← West, ↑ North, ↓ South, Up a floor, Down a floor). It always keeps as many of the pipe's current joins as it can (`CaveState.swap_port_options`).
- Swaps use the normal fitting costs, and the old part goes back in the bag. A yeast line stays a yeast line.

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

## 4. The coolship, and coolshipping in summer (user 12-21)

### In the lesson
After the vents go on, Brad + Wren go with you to the Sour Warehouse. Wren shows the coolship: a wide, shallow pan; hot wort in at the end of brew day; open all night; it cools by itself while wild yeast and bacteria fall in from the air; rack to a foeder the next day. Brad explains the flavor: whatever's in the air is in the beer, and here that's your caverns. Wren covers the two ways to ruin it (3+ nights in the pan, or a warm night), the old cold-nights-only rule, and the OG's trick: the cave air keeps the warehouse cool enough to coolship in summer. A quiz checks why. Then she asks **when to brew a coolship collab**:
- **Tomorrow** (prove the cave air works, whatever the weather)
- **In a week** (let the vents fill the room first)
- **Wait for a properly cold night** (the old way; can be months in summer)

That sets up `wren_coolship_collab.gd`: brew → knock out to the warehouse → Receive Batch → one night → rack to a foeder. The batch is tagged `collab_with: "Wren"`.

### Cave air temperature by depth
- **Each floor has its own air temperature, colder the deeper you go** (`CaveState.floor_air_f`): 56°F on the Main Entrance Floor, 1°F colder each floor down (Lower Level 10 = 46°F), never below 33°F (reached at Lower Level 23). The upper floors are 3°F warmer each (59°F, 62°F).
- **Several caverns blowing at once:** the air's temperature is each cavern's floor temperature **weighted by its share of the flow** (`CaveState.blend_air_f`). E.g. 25% from a 56°F cavern + 75% from a 46°F cavern = 48.5°F.
- The airline remembers each segment's air temperature (`air_f`), like its mix and strength.

### How the vents cool the warehouse at night
- **Inside the Sour Warehouse it's the weather outside, unless cave air is being pumped in** (user 12-21). Then the room is pulled **65% of the way toward the vents' air temperature** at full strength (less when the line is turned down), day and night (`CaveAirline.warehouse_temp_f` / `warehouse_night_f`, `SourTimeline.warehouse_f`). That works both ways: cave air cools a hot room and warms a cold one. **The building never drops below freezing** (34°F floor, `CaveAirline.MIN_ROOM_F`), vents on or off.
- The old rule still applies on top: **62°F or below over the pan = a cold night** (1 night in the pan). Warmer = 2 nights and a little vinegar.
- So **shallow air** turns a 70°F summer night cold (≈61°F) but only takes the edge off an 80°F heat wave (≈64°F, a small hit). **Deep air** (Floor 20) beats even the heat wave (≈58°F).
- The coolship menu shows **"Tonight over the pan: 61°F (69°F outside, the cave air is cooling it). A cold night, good for the coolship."** The manifolds show the vents' air temperature.
- Everything in the warehouse uses this one room temperature: the coolship's nights, how fast barrels sour (plus each spot's own warmth: heat rises, sun walls; the cold patch by the intake only while the cave air blows), a foeder's warm-weather "sick" spell, and how fast bottles condition. (Before, the room only followed a third of the outside weather around 60–62°F.)

## 5. Pumping cold air in pulls oak (user 12-21)

Wood breathes: when the room warms, beer soaks into the staves; when it cools, it's pushed back out. That's already how barrels pull oak from the weather (`BarrelPallet`, felt swing → oak). Now the vents swing the room too:
- The room's climate is replayed day by day (`CaveAirline.room_climate_between`): its average temperature, the weather's day-to-day swings (a steady vent line damps them, since the room sits nearer the cave air), and the pump-ins.
- **A "pump-in"** is a day the vents change what they're doing: switched on or off, or a blend with a different air temperature or strength. Each one shifts the room by `(vent air − room) × 65% × strength` (`CaveAirline.room_shift_f`). Deeper, colder air shifts it harder (summer: shallow ≈ −10°F, Floor 30 ≈ −20°F). One per day at most, and a same-day on-and-off doesn't count. **A steady line doesn't swing the room.**
- **Foeders now pull oak too** (they're wood, just big and thick): a little from the weather, plus 80% of the vents' swings. Less wood than a barrel (`wood 0.35, toffee 0.1, coconut 0.05` at full extraction). The foeder's oak goes into the barrel (`oak_notes_prior`) and to packaging (`barrel_notes`).
- **Barrels** add the vents' swings (× how close they sit to the intake) to their weather swings. The daily day-to-night swing is now felt by spot too (top of a tall stack ≈ 2.6× a mid-floor barrel), so where you store a barrel matters more than before.
- Shown on the foeder ("Oak 60% · cave air swung it 20×") and in a barrel's sample panel.
- Example (test `cave_air_oak_smoke.gd`): same beer, 60 summer days. A steady line pulls 12% of the foeder's oak; pumping deep air in and out every 3 days pulls 60%.
- So the same beer is hard to repeat: the blend, the pump-ins, and every new coolship brew (a swing for everything already aging, plus that day's wild yeast) all leave a mark.

## 6. Coolship, foeder + blending tank sizes (user 12-21)

A coolship batch fills one foeder, so both come in the brewhouse sizes: **5 / 15 / 30 / 50 / 100 / 250 BBL** (`SourVesselSpec`). You start with a 5 BBL coolship and three 5 BBL foeders (old saves: 10 BBL, what the foeders were).
- **Building bigger:** at the computer, Equipment → Sour Warehouse, up to your largest brewhouse. The coolship is rebuilt in place (must be empty); a foeder upgrade rebuilds your smallest *empty* foeder. Works from the brewery (edits the saved warehouse) or with the warehouse loaded.
- **The blending tank** ("will need bigger blending tank"): starts at 15 BBL (465 gal), and comes in 30 / 50 / 100 / 250 BBL (31 gal per BBL), so a whole big foeder plus barrels can go in one blend. $18k / 30k / 60k / 140k; rebuilt in place, must be empty. Real size like the brewery's bright tanks: 15 BBL 3.95 × 9.7 ft, 30 BBL 4.6 × 13.3, 50 BBL 5.3 × 16.2, 100 BBL 6.4 × 21.5, 250 BBL 9.9 × 23.2 ft (wide × tall).
- **Fittings stay people-sized** (user 12-21: "manway doors stay the same size"): every foeder has the same ~18 × 13 in oval door and ~1 ft sight dome, and every blending tank the same top manway and agitator motor, whatever the vessel's size.
- **Fitting:** a vessel takes a batch up to 10% over its size. A batch too big for the coolship waits at the transfer panel (nothing lost) and the coolship says so; a foeder too small refuses the transfer.
- **Real sizes (ft)**, drawn with `tools/blender/build_sour_vessels.py` (one sprite set per size, house view, 1 ft = 16.7 px):

| BBL | Foeder (wide × tall) | Coolship pan (long × deep) |
|---|---|---|
| 5 | 3.0 × 4.0 | 6.5 × 3.2 |
| 15 | 4.2 × 5.5 | 11.3 × 5.5 |
| 30 | 5.2 × 7.0 | 16.0 × 7.8 |
| 50 | 6.0 × 8.5 | 20.6 × 10.0 |
| 100 | 7.6 × 10.5 | 29.2 × 14.2 |
| 250 | 10.2 × 14.0 | 46.2 × 22.4 |

  For scale: a 5 BBL FV is 3.0 × 8.1 ft, a 50 BBL FV 4.8 × 21.9 ft; the 5 BBL brewhouse kettle 2.3 × 6.5 ft. The old foeder sprite was ~5.6 × 8.5 ft (a ~50 BBL foeder) and the old coolship ~14 × 6 ft (~20 BBL).
- Foeders follow the original sprite's style: a shallow rim of broad stave tops just above the lid (the chime), throwing a thin shadow inside, light oak with thin dark seams, and a high, soft sun.
- **Room for the biggest:** the default layout gives the coolship the whole north-west corner under the louvres (louvres now x 150–900). The air intake moved to (1080, 230) and the foeder row to y 640 (x 290 / 500 / 710), the blend tank to (1060, 720) and the forklift's parking spot to (200, 800). The 250 BBL pan (770 × 373 px) fits there with three 250 BBL foeders below it and the 250 BBL blending tank beside them (test `sour_room_fit_smoke.gd`). A vessel rebuilt bigger slides to the nearest clear spot on the floor (`SourVesselSpec.find_spot`), only when its size changed, so your own layout isn't shuffled.

## Build order

1. Percent valves + blended airline (the core math, with save migration and tests).
2. Auto-layer: route finding, branch T, cost, partial/pending routes. (Walk it + click-a-pipe menu added 12-21.)
3. The cavern-entry prompt.
4. Brad + Wren lesson (script drafted for your review first, like the other lessons).

## Decided 12-21

- Player-facing name: **yeast vents**.
- Wren co-teaches as Brad's guest; it is **not** her first meeting.
