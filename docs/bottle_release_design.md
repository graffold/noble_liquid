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
- **Opening the taproom starts the release.** (No pallet behind the table yet? People line
  up anyway, and sales start once there is one.)
- People buy **from what's on the table**, a few seconds each, so the line lasts most of the
  shift. The player's job is quick trips between two spots, both one press of E: put out a
  **case of bottles** (once the table's half empty), and pour a **tray of pints** at the
  serving station. **Belts that lead right up to the station** sell many more pints (75% of
  offers) than a station people just walk by (10%). An empty table holds everybody up; an empty tray gives no patience.
- The table is stocked **straight off the pallet**. The next pallet only comes in once the
  whole pallet has sold.
- Near the end the player **counts** bottles left against people in line. (The game
  doesn't show the count for them.) Anyone who misses out goes home.
- With the **"line ends here" sign** up, late arrivals go to the taproom instead.
- The player **stays on the brewery side** until the release is over: the taproom is roped
  off, so the view never turns. (The walk-in cooler stays open for kegs.)
- **The taproom gets staff first.** A bartender (or, without one, the best of whoever's
  hired) pours pints, washes glasses and changes empty kegs. Anyone else can give **tours**
  or keep the **serving station** poured, one job each. So with one person hired, neither is
  possible. With nobody hired, a **temp** has the taproom, slower, and keeps half the money.
- A recipe can be marked **"Bottle release"** and/or **"Coolship"**. Ordinary or low-ABV beers
  get a friendly "but you do you" note, never a block.
- 22oz bottles can have a **dipped wax top** in any colour. 12oz bottles can't.
- Bottles, or cans as **4-packs / 6-packs**. Cans are harder to hype.
- Can also be held in the **sour warehouse**, where the line is more likely to go outside.
- Also in: per-person limit, price choice, a test walk before opening, a second table
  when busy, small moments (line cutter, brewer friends, collectors trading), saved
  layouts, and a recap that sets the next release's hype.

## Trying it out
New Game → Detailed → **Test Release** (under the save slots; nothing is saved): today is a release day with the
table, two small pallets, a keg and an employee ready (`scripts/core/test_setup.gd`).

## Pace (measured with a stand-in player who restocks in time, 4-minute shift)
About 25 people: 12-14 in line for 2 minutes, 3 cases and 8 trays to put out, average wait
1:20. At full hype, about 43 people: 20-24 in line, 7 cases, 9 trays. With no serving station
or tour, 3-7 people give up instead of 1-2; never restocking loses most of the line.

## Build order
1. **Done** — pallet + folding table selling real beer. `folding_table.gd`,
   `release_day.gd`, `release_guest.gd` in `scripts/taproom/`; test in
   `scripts/tests/bottle_release_smoke.gd`.
2. **Done** — belt barriers + people walking the player's line. `release_line.gd`; test
   in `scripts/tests/release_line_smoke.gd`. Clicks lay corners back from the table; line
   that doesn't fit the belts trails to the front door, and past that people wait outside
   (shown at the door). Test walk included.
3. **Done** — patience, serving station, tours. `release_station.gd` (needs a full keg
   beside it; drinks come out of that keg), `release_guide.gd` (an employee picked in the
   table's menu), shared base `release_fixture.gd`; test in
   `scripts/tests/release_patience_smoke.gd`. Patience in line runs from 60 s (flippers)
   to 150 s (whales); each perk tops it up once per person. Waiting outside wears it out
   40% faster. Belts within reach of a brewhouse vessel stop brewing on the day.
   Comfort items aren't in yet.
4. **Done** — moving belts mid-day, the sign, pallet swaps. All from the table's menu while
   selling; test in `scripts/tests/release_midday_smoke.gd`.
   - Belts: the line stays put until the player finishes, then walks over. Less room than
     people → the back waits outside again. Pallets put down in the way are walked round.
   - Sign (`release_sign.gd`): the player clicks the last person who'll get a bottle.
     Everyone behind, and anyone later, has a pint in the taproom (flippers go home).
     The table shows the exact bottles left in the open case; the game never totals it.
   - Pallets: the next one is used only when this one is empty. If an order can't be
     filled and there's more beer in the building, the player is told to fetch it.
5. **Done** — recap and hype. `release_hype.gd` (the rules), `release_recap.gd` (the card);
   test in `scripts/tests/release_recap_smoke.gd`.
   - Hype is one lasting number, 0–100, starting at 25 (the usual crowd). 0 brings ×0.75
     people, 100 brings ×1.75; social media hype adds up to 30% of the usual crowd on top.
   - A good release earns up to about 26 (cans earn 65%). A bad one loses at most 20.
     Booking one and never opening costs 15. It drifts back to 25 by half a point a day.
   - The recap lists every reason with its points, and gives one tip for next time.
   - Last time's line can go back up from the table's menu ("Use last time's line").

## Still to come
Comfort items for people waiting outside (shade, heaters, music), a second table, small
moments (line cutter, brewer friends, collectors trading), releases in the sour warehouse.
