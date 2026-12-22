# Bottle release — agreed design

The plan for release days, as decided by the game's designer. Numbers are starting
points to tune. Bathrooms are cut from the game.

## The idea
The player builds the line themselves. They park a pallet of beer in the brewery,
put a **folding table** in front of it, then use **retractable belt barriers** to map
the path people wait in. What the line passes decides how long people stay patient.

- **Serving station** — most patience (+35%), and people drinking in line buy more.
- **Staff tours** — +25%.
- **Past the brewhouse** — +15%, but no brewing that day.
- **Out the front door** — −40%; comfort items (shade, heaters, music) win some back.

The path needs open floor, and can be changed during the day as it gets busier or quieter.

## Rules
- The table sells **straight off the pallet**. The next pallet only comes in once the
  whole pallet has sold.
- Near the end the player **counts** bottles left against people in line. (The game
  doesn't show the count for them.) Anyone who misses out goes home.
- With the **"line ends here" sign** up, late arrivals go to the taproom instead.
- Bottles, or cans as **4-packs / 6-packs**. Cans are harder to hype.
- Can also be held in the **sour warehouse**, where the line is more likely to go outside.
- Also in: per-person limit, price choice, a test walk before opening, a second table
  when busy, small moments (line cutter, brewer friends, collectors trading), saved
  layouts, and a recap that sets the next release's hype.

## Build order
1. **Done** — pallet + folding table selling real beer. `folding_table.gd`,
   `release_day.gd`, `release_guest.gd` in `scripts/taproom/`; test in
   `scripts/tests/bottle_release_smoke.gd`.
2. **Done** — belt barriers + people walking the player's line. `release_line.gd`; test
   in `scripts/tests/release_line_smoke.gd`. Clicks lay corners back from the table; line
   that doesn't fit the belts trails to the front door, and past that people wait outside
   (shown at the door). Test walk included. Belts can't change while selling yet.
3. **Done** — patience, serving station, tours. `release_station.gd` (needs a full keg
   beside it; drinks come out of that keg), `release_guide.gd` (an employee picked in the
   table's menu), shared base `release_fixture.gd`; test in
   `scripts/tests/release_patience_smoke.gd`. Patience in line runs from 60 s (flippers)
   to 150 s (whales); each perk tops it up once per person. Waiting outside wears it out
   40% faster. Belts within reach of a brewhouse vessel stop brewing on the day.
   Comfort items aren't in yet.
4. Moving belts mid-day + sign + pallet swap
5. Recap and hype
