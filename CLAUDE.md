# Noble Liquid — notes for Claude (and any other coding agent)

A cozy brewery sim in **Godot 4.6.2** (GDScript). Two people work on it through
GitHub: each change goes on its own branch and lands through a pull request.
This file is read automatically by Claude Code; keep it short and true.

## Ground rules

- **Never commit straight to `main`.** Branch, push, open a PR. Pull `main` first.
- **The repo is public.** No personal files, emails, contracts, or other people's
  brand art (reference photos stay out of git).
- Keep changes small and in the style of the code around them; no drive-by refactors.
- Line endings: Godot writes LF. Use `git config core.autocrlf false` on Windows,
  or a fresh import shows thousands of fake changes.
- `.ps1` files must stay **pure ASCII** (PowerShell 5.1 reads them as ANSI).

## Where things are

| Folder | What |
|---|---|
| `scenes/`, `scripts/<area>/` | the game: `brewing`, `taproom`, `cave`, `forest`, `farming`, `logistics`, `ui`, `core` (autoloads) … |
| `scripts/tests/` | GDScript tests: `*_test.gd` / `*_smoke.gd` are real tests; `_*.gd` are dev/screenshot tools |
| `tools/` | bots and pipelines (see below) |
| `tests/` | Python source-string + invariant tests (pytest) |
| `data/` | JSON game data (e.g. `livery_vinyls.json`; `boroughs.json` = streets + landmarks, redraw with `tools/borough_maps.py`; `heights_glass.json` = each Heights landmark's window glass) |
| `assets/` | rendered art the game loads |
| `docs/design/` | design references for menus, HUD and art (see "Design") |
| `DESIGN.md` | web/HUD design tokens (navy, brass, wood; Zilla Slab + Outfit) |

## Running and testing

Godot binary: `GODOT=<path to Godot 4.6.2 console build>`.

- Play: open the folder in Godot 4.6 and press Play (title screen is main).
- Fresh clone, or new `class_name`s after a pull: run `$GODOT --headless --path . --import` once before any test. `.godot/` is Godot's own cache and stays out of git.
- `project.godot`: keep the `[sections]` in alphabetical order, as Godot saves them, or Godot rewrites the file on every computer and blocks pulls.
- One test: `$GODOT --headless --path . --script res://scripts/tests/<name>.gd`
- **Health Bot, all tests:**
  - Windows: `powershell -ExecutionPolicy Bypass -File tools/health_check.ps1` (`-Quick`, `-Only name`)
  - Linux/macOS/CI: `GODOT=... bash tools/ci_godot_tests.sh [name-filter]`
  - A test fails on a non-zero exit, a timeout, **or any `SCRIPT ERROR` / `Parse Error` in its log**. Tests often exit 0 while a script fails to compile, so read the log, not just the exit code.
- Python: `python -m pytest tests -q`.
- CI (`.github/workflows/`): `ci.yml` = pytest; `godot-tests.yml` = Health Bot in headless Godot on every PR. Its report is on the run's Summary page, and logs are in the `health-logs` artifact.
- **Menu bot** (`tools/menu_vis_bot.gd`): every menu must fit on the 1280x720 screen. `GODOT=... bash tools/ci_menu_check.sh [only=name]`, or `health_check.ps1 -Menus`. `menu-check.yml` runs it on every PR; `.claude/agents/menu-fixer.md` says how to fix what it finds.
- **Delivery choices** (`tools/delivery_choices.py`): how many different ways there are to drive between any two stops in `data/boroughs.json`. Every Maple Meadows trip needs at least two (`tests/test_delivery_choices.py`).
- **Maple Meadows** (`scripts/logistics/maple_meadows.gd`) is built when it loads, straight from `data/boroughs.json` (roads, jumps, stops, `land`), so a change to the plan changes the Town Map and the drive together. Its hills are `land.hills` ([x, z, metres up, reach]): `FarmLand.settle()` shapes the ground last, so anything new goes through `land.stand/build/ribbon/sit` to land on it, and buildings and jumps ask for `land.level(...)` ground. Buildings come from `assets/maple_meadows/farm_kit.glb` (`tools/blender/build_farm_kit.py`). Daily delivery routes are listed in `DeliveryRoutes.DAILY_MAPS`; an account's `"map"` says which one it is on.
- Other bots: `tools/capacity_bot.gd`, `tools/road_vis_bot.gd`, `scripts/tests/brewery_bot.gd` (long playthrough).

### GDScript gotchas that have bitten us

- `var x := thing.call()`, where `thing` is untyped (e.g. from `get_node_or_null`), gives the error *Cannot infer the type*. Use `var x: bool = …` or wrap the call in a cast.
- The global `max()/min()/clamp()` with `:=` has the same problem. Use `maxf/minf/clampf` instead.
- A test script run with `-s` must `load()` game classes that touch autoloads **after** the first `await`. Don't name those classes at the top level.
- A `load()`+`can_instantiate()` check can return a cached script. It does not prove the file on disk parses; only a fresh run or the editor scan does.

## UI rules

- **Controller-only play must work everywhere.** New menus get pad support for free when they `MenuStack.push()` and have a Close/Back button (`scripts/core/pad_ui.gd`). New minigames or keys need a pad path too.
- Tanks share the floor through `scripts/brewing/tank_floor.gd` (south covers north, walkable gaps, reach). `scripts/tests/tank_layouts_test.gd` walks five planned floors and a messy one.
- The tanks are seen from further overhead as the brewery gets 50 and 100 BBL tanks (`scripts/brewing/tank_view.gd`; the player can pin a view in Settings). Only height is squeezed, in `tank_paint.gdshader`; the floor never moves. Anything seated on a tank picture goes through `TankView` (`side_px`, `body_px`, `seen_rect`). See all three with `tools/_tank_rows_shot.gd <dir> view=0|1|2`.
- Anything in the world that takes mouse clicks in `_input()` must check `MenuStack.pointer_over_ui()` first, or it reacts through menus drawn over it. Checked by `scripts/tests/click_through_test.gd` (the Click-through Bot) and `tests/test_click_through.py`.
- Colour picking always goes through `ColorSwatchButton` → `ColorDialog`, never `ColorPickerButton`.
- A menu that asks the player to pick something in the world must not cover what is being picked. Use `WorldPickHighlight.attach(...)`, which highlights the matching thing.

- The **legal distillery** (`scripts/distillery/`): `DistilleryState` extends the hidden still's `Moonshine`, so a change to mashing, stills or cuts changes both. What differs (grain on the books, gas, no suspicion, bottles, tax, customers) is overridden there. Nothing moves between the two. Its bottling line (`liquor_line.gd`) is drawn by the beer lines' `PackagingLineArt` as type `LIQUOR`, from `tools/blender/build_liquor_line.py`; `DistilleryState` does the bottling.

- **Player-built automation** (`scripts/automation/`): `LevelControl` is the whole rule (sensors, valve, control box, what goes wrong) on a plain Dictionary, saved as the fifth item of the tank's `FixtureMover.gear` entry. `TankAutomation` runs every tank on the game clock; the set-up menu runs the same tank while the game is paused. Tanks are `CellarGear` pieces (`CellarGear.TANKS`). The CIP's hot and cold fills and its rinse draw from the fullest hot or cold tank (`TankAutomation.water_tank()`), else the water line. `ChemTank` adds the chemical for caustic and acid tanks (what's mixed in and what still lies at the bottom, dosing, heat). A `CipPathway` is an outlet and a return that does one job at a time: a clean, or one tank going round through its bypass to mix. Its meters (conductivity, temperature, flow, turbidity) sit anywhere along either pipe, and `CipPathway.sees()` says what flows past a spot; ask `CipPathway.has_meter()` before using a reading. A pathway and a dosing jug each have a pump, any kind of `CipPump` (centrifugal for flow, diaphragm for exact doses, lobe in between); `cip_inputs["flow_share"]` is how much of the spray ball's flow it gives. `CipHeat` is the heat of a wash: the cold vessel takes heat out, the pathway's heater puts it back, and with a control box and a temperature meter the wash warms up first (`cip_inputs["heat"]`, worked out once at the start). `CipLines` joins a pathway to the vessels. It takes two lines, a supply (`"out"`, to the spray ball) and a return (`"back"`, from the cone), each by the brewery's hoses (carried over with `CipHoseDrag`) or hard pipe (`FixtureMover.cip_loops`; vessels piped together are a loop), and a loop carries one clean at a time. Each vessel has a valve on each line (`FixtureMover.cip_valves`): automatic ones open only for their own vessel's clean, the clean asks about hand ones that are wrong (`CipLines.valves_wrong()`), and started anyway it spills into the other vessels (`CipLines.spill()`). With no return a wash runs one way, down the drain (`cip_inputs["one_way"]`, `"times"` the water). `TankAutomation.share_out()` decides whose turn it is, and a clean's pathway is `cip_inputs["path"]` (0 = the pump cart). There is no limit on pathways or meters and no required part: `ChemTank.doses_blind()` doses with no meter, and `CellarGear.unpack()` turns a ready-made piece into a plain one when its first part comes off. Bad set-ups are allowed and explained by `LevelControl.hint()` / `ChemTank.hint()`, never refused. Art: `tools/blender/build_hot_water_tank.py`.

- **Welded pipe** (`scripts/brewing/hard_pipe.gd`, `HardPipe`): laid pipe the player welds in plumbing mode (`plumbing_mode.gd`). It can't come off for the sink (cut out, it's lost). Beer leaves it dirty (`soil`), and it's washed where it stands, by itself (`clean()`) or along with a tank's CIP (`cip_inputs["pipes"]`). `washed_by()` is how far a wash gets: only what lies between two ways out, the rest is a dead leg and stays dirty. Automatic valves (`auto`) open and shut when told to; `way()` / `open_way()` set the valves from one tank to another. Test: `hard_pipe_test.gd`.

- **Meters on pipes and tanks** (`scripts/automation/pipe_meters.gd`, `PipeMeters`): every pipe part remembers what stands in it (`ConnectablePart.holds`; `HardPipe.beer_through()` and the washes fill it) and a meter reads only that spot. `reading(on, type)` is the one place to ask for a number, for a part or a tank. Test: `pipe_meters_test.gd`.

- **Control panels and programs** (`scripts/automation/control_panel.gd`, `ControlPanel`): a `CellarGear` piece whose state holds programs, lists of step cards (`DO` on the card, then `UNTIL`), run on the game clock by `TankAutomation.run_panels()`. A new thing a card can do or wait for is a line in those tables and a `match` arm. Panels move only automatic valves and read only `PipeMeters`; they do exactly what the cards say, and `log` explains what went wrong. `panel_knockout.gd` (`PanelKnockout`) is a knockout without a player; it ends in `VesselInteraction.knockout_done()` like a hands-on one. `panel_yeast.gd` (`PanelYeast`) runs a tank's cone, layer by layer, down whatever way is open; layers and sums are `WasteOutMinigame`'s, and it ends in `FermentorInteraction.store_harvest()`. `panel_filter.gd` (`PanelFilter`) runs a filter from whatever fermentor is open to its inlet to wherever its outlet is open; the filters' own runs (`DEFilterRun` …) do the filtering, a minute at a time. `pipe_pump.gd` (`PipePump`) is a pump in a pipe (`ConnectablePart.pump`, a kind of `CipPump`, fitted in plumbing mode) and what it does when a program runs it: a tank round on itself through its dry hops, kept in the batch's `"circ"`. A card with `"always"` is a "whenever" card: not a step, it acts each time its wait comes true. Programs to start from are `ControlPanel.STARTERS`. Screen: `control_panel_menu.gd` (cards or ladder). Tests: `control_panel_test.gd`, `panel_yeast_test.gd`, `panel_filter_test.gd`, `pipe_pump_test.gd`.

- **Yeast prop tank** (`scripts/brewing/prop_tank.gd`, `PropTank`): a `CellarGear` piece (subclass) that pipe and hoses join like a fermentor (group `yeast_prop_tanks`, valve `FrontValve`). The rules are static functions on its state (growth, air, settling, `draw_off()`), run by `TankAutomation.grow_yeast()`; cell numbers come from the lab's `YeastPropModel`. Yeast goes in and out by program through `PanelYeast`, wort comes in through `PanelKnockout`; by hand it's `prop_tank_menu.gd`. Test: `prop_tank_test.gd`.

- **A bottling / canning line the player lays out** (the small Bottler and Can Line, `PackagingLine.own`): `scripts/brewing/line_sim.gd` (`LineSim`) is the whole line on a plain Dictionary (belts, machines, every container; one shown = one case), saved with the line. `CanningRun.sim` ties it to real pallets and beer. `own_line_builder.gd` is the click-to-lay tool (like `ReleaseLine`), `own_line_menu.gd` the set-up screen (the line pulled out straight by `OwnLineArt.straight()`, the filler's heads close up), `own_line_art.gd` draws it, `own_line_piece.gd` keeps its floor. The point of it is finding and moving the bottleneck, so check changes to its numbers with `scripts/tests/line_sim_test.gd`. The other half is people: hand jobs only move while someone stands there (`own["crew"]`, `own["jobs"]`, `LineSim._crew()`), so walking and shared jobs set the pace; `scripts/logistics/pallet_runner.gd` is someone off with a real pallet, or a sample for the lab. Each job has a ring (`LineSim.ring()`): the more constant the work, the closer its person has to stay; the shift lead (`own["lead"]`) has none. Machines run any way (`LineSim.turn_of()`); those running up or down the screen have `_v` pictures. What can be fitted is three tables: `LineSim.HEADS` (the filler's purge heads, fill heads and crowners), `LEVELS` (the other machines, labelers too) and `DROPS` (ways down from the pallet's top layer; see them all with `tools/_ways_down_shot.gd`). Art: `tools/blender/build_own_line.py`; see it with `tools/_own_line_shot.gd`. The packer's "Build your own" is a table of small parts (plates, stop rods, pushers, dividers, beams, counters, control boxes with when/do rules): `pack_cell.gd` (`PackCell`) is the logic on `own["cell"]`, `pack_cell_menu.gd` the screen, `tools/blender/build_pack_cell.py` the art, `scripts/tests/pack_cell_test.gd` the test. Tables that don't work are allowed; `PackCell.hint()` says why. Whether every bottle stands under its head is `head_align.gd` (`HeadAlign`, on `own["align"]`: gate, head spacing, railings, stand-still time, sensors, guides); `LineSim._lined_up()` stops the row before the heads come down, and a line with no `align` never misses. What moves the heads is `head_drive.gd` (`HeadDrive`, on `own["align"]["drive"]`: rows sharing a motor wait for each other, cappers need power, motors wear out; test `head_drive_test.gd`). When a cap comes down on foam is `HeadAlign.foam()`; how long a purged one can wait for beer is `HeadAlign.leaked()`, a full one for its cap `open_air()`. The other kind of filler is a ring that never stops: `ring_filler.gd` (`RingFiller`, on `own["ring"]`; `LineSim._filler()` hands over to it), seen in `ring_close_up.gd`, test `ring_filler_test.gd`, shots `ring`. Players see and set it in 3D in `filler_close_up.gd` (kit: `tools/blender/build_filler_kit.py`, test: `scripts/tests/head_align_test.gd`, shots: `tools/_own_line_shot.gd <dir> inside`). Teaching it: `line_lesson.gd` (`LineLesson`) has the simple layouts `OwnLineBuilder` outlines for a first line, the goals for improving it (ticked off by watching the real line) and the good and bad sides of every part; `line_guide.gd` is the card on the floor and `line_lesson_menu.gd` is "What next?". A new machine, way down, gate, sensor or motor needs its good and bad side in `LineLesson.PARTS`; `line_lesson_test.gd` checks that, and that following the tutorial gives a line that runs. What runs out is `line_stock.gd` (`LineStock`, on `own["live"]["stock"]`: crowns or lids, rolls of labels, the spare roller, who notices when and who fetches), test `line_stock_test.gd`, shots `supplies`. The forklift driver is `own["driver"]`, drawn by `OwnLineArt.draw_truck()`.

- **Supply rack** (`scripts/brewing/supply_rack.gd`, `SupplyRack`): boxes of crowns, lids and labels for the lines the player lays out, kept in `FixtureMover.supplies`. Bought by the box and there at once, red when low, auto-order per kind. `LineSim.has_supply` / `take_supply` are how a line draws on it. The racks are `CellarGear` pieces; `main_scene` sets out the first. Screen: `supply_rack_menu.gd`, art: `tools/blender/build_supply_rack.py`, test: `supply_rack_test.gd`. The ready-made machines don't use any of it.

- **Broken lines**: a new game from the title screen starts with both lines out of order (`GameManager.lines_start_broken`, `scripts/brewing/line_repair.gd`: faults, symptoms, OG's parts; kept as `PackagingLine.broken`). `line_repair_menu.gd` is the screen, `tools/blender/build_line_repair.py` the art, `scripts/tests/line_repair_test.gd` the test. Running `main.tscn` by itself, tests and older saves have working lines. The player can mend them any day; `line_guide.gd` and Ron only bring it up once beer is in a bright tank or about two days from it (`LineRepair.beer_due()`).

## Art pipeline

- New art is **rendered in Blender** and imported as images. Code-drawn shapes read as placeholder.
- House look: Cycles, Standard view, warm key + cool fill sun, grey-blue world, 30° ortho camera, toon-ish satin finishes, shadow catcher.
- Blender runs headless: `blender --background --factory-startup --python <script.py> -- <args>`.
- **Tank back views** (tanks facing north): `tools/tank_back_art.py` makes `<key>_back_*.png` from the front renders. Backs show only the CIP and blow-off pipes.
- **Malt storage** (`assets/brewery/malt_storage/`): `tools/blender/build_malt_storage.py` renders the pallets, bags, rack, bins, grain scale, weighing close-up and silos. `scripts/ingredients/malt_storage.gd` (`MaltStorage`) decides where malt stands (pallet rule, rack, sealed bins) and how old it is; `scripts/brewing/malt_storage_art.gd` draws that plan. Set-out pallets, racks and bins are `CellarGear` pieces (`malt_*`). See it with `tools/_malt_storage_shot.gd <dir>`.
- **Hop weighing** (`assets/brewery/hop_weighing/`): `tools/blender/build_hop_weighing.py` renders the table scale, hop bags, pellets and whole cones. `scripts/brewing/hop_scale_view.gd` draws them; up to 20 lb is the table scale, more uses the malt's floor scale (`weigh_back` / `weigh_front`), so moving that bucket moves the hops too. See it with `tools/_hop_weighing_shot.gd <dir>`.
- **The cave** (`assets/cave/`): `tools/blender/build_cave_ground.py` (ground tiles that repeat), `build_cave_props.py`, `build_cave_mouth.py` (outside), `build_yard_bridge.py`, `build_cave_tools.py`. In game `scripts/cave/cave_art.gd` draws the ground as one picture; the TileMapLayer under it is only collision. `scripts/exterior/cave_hill.gd` is the hill outside and `creek.gd` the creek and bridge. See it with `tools/_cave_{floors,props,mouth,back_exit}_shot.tscn`.
- **Clouds over the driving maps**: `tools/blender/build_clouds.py` renders `assets/maps/clouds.png`; `scripts/logistics/cozy_clouds.gd` hangs them. A new borough gets them with `add_child(CozyClouds.new())`. See them with `tools/_clouds_shot.gd`.
- **Livery vinyls** (logo / label shapes):
  1. `tools/blender/livery_silhouettes.py` draws each shape as a flat black silhouette PNG.
  2. `tools/livery_trace.gd` traces the PNGs, holes included, into `data/livery_vinyls.json`.
  3. `tools/_livery_vinyl_sheet.gd` shows them in game for review.

  Vessels are drawn side-on, in silhouette.

## Design

Menu, HUD and minigame mock-ups were made in Claude Design. Copies in
`docs/design/` (when present) are the reference for layout, colours and fonts.
If one disagrees with the running game, ask before changing either.
