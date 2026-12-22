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
   `scripts/tests/bottle_release_smoke.gd`. People stand in a plain straight line and
   wait forever.
2. Belt barriers + people walking the player's line
3. Patience, serving station, tours
4. Moving belts mid-day + sign + pallet swap
5. Recap and hype
