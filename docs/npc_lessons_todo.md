# NPC Lessons — what's left to build

Status as of 2026-10-19. The lesson ENGINE and the first lesson are built:

- Engine: `scripts/lessons/lesson_runner.gd` (autoload `LessonRunner`)
- Lesson list: `scripts/lessons/lesson_database.gd`
- **Template to copy:** `scripts/lessons/lessons/brad_yeast_harvest.gd`
- Tests: `scripts/tests/yeast_lesson_smoke.gd`, `ron_lesson_smoke.gd`, `week1_lessons_smoke.gd`, `week2_lessons_smoke.gd`

Engine features added for the week-1 lessons (see `lesson_runner.gd` header):
header gates `after` / `min_day` / `min_hour` / `friday` / `taproom_open`
(trigger `"day"`); task `count` ("serve 3 guests"); events `taproom_opened`,
`taproom_closed`, `pint_poured`, `pour_dumped`, `customer_served`,
`customer_walked_out`, `keg_tapped`, `tank_read_taken` (game code calls
`LessonRunner.notify()`); polls `taproom_open`, `hops_watered`,
`quick_grow_applied`; graders `pour`, `shift`, `tank_read`; scheduled texts
can unlock `notebook` entries.
Yeast vents (12-21) added: header `if` gate (any condition, incl. `cs:<method>`), `guests` (co-teachers who don't count as a first meeting), quiz choices may carry a `delta`, poll `vents_on`, event `yeast_cavern_piped`.
Week 2 added: gate `days_after` (N days after the `after` lesson finished),
trigger `tank_ready`, `co_teachers` + a per-step `"npc"` (a second speaker
with their own standing), polls `scene:<name>`, `gained:<item>` and
`more:<counter>` (cave digs/beams/caverns, trees felled, staff, social
posts), `bbt_has_beer`, `biotrans_dry_hop`, `charring_started`; conds
`pick:<lesson>:<ask>=<choice>`; events `carbonation_done`, `keg_filled`,
`job_posted`, `staff_hired`, `plan_changed`, `social_posted`; grader `carb`.
An unknown `if` condition now logs a warning (it used to pass silently).

**Blocked:** #3 Dash (car + deliveries) needs systems that don't exist yet:
owning a car (Crystal Oasis always spawns the Velvet Bubble) and a delivery
drop-off that sells beer and records a contact. #11/#18 (4BBL) also need
uneven-load driving.

Every lesson = one data file with a header (npc, trigger, first_meeting) and steps:
`say` · `ask` (personality/taste, no wrong answer, reveals a trait) · `quiz` (facts,
wrong answers corrected in-voice) · `questions` (optional "Ask about…") · `task`
(waits for a game event or poll; can have live commentary + hints; `optional`
tasks don't block) · `graded` · `reward` · `schedule` (NPC text N days later,
can carry its own task) · `action`. Any step can have `"if"`.

Rules: blank slate (players learn each NPC's personality through lessons), facts
are quizzes and taste is an ask, an NPC's opinion is labeled as their opinion,
basics are taught at any standing but mastery needs friendship.

Design notes (in the old project's Claude memory): `npc-teacher-assignments`,
`story-act1-opening`, `lesson-brad-yeast-harvest`, `yeast-harvest-pitching-rules`,
`brewer-first-meetings`, `brewery-backstory-and-failure`, `town-map-and-boroughs`.

---

## Week 1

| # | Day | Teacher | Lesson | Status |
|---|---|---|---|---|
| 1 | Mon D1 | **Ron** | Brewing tutorial: collab part 2 (always a hoppy pale), recipe creation, pick the part-1 style (= starter kegs + cases), how learning works (ask / school / research, notebook, skill trees). Ends at the OG's hop yard: names Otis, mentions Dash's spare cars | ✅ BUILT (`ron_brewing_tutorial.gd`; script is a draft for review) |
| 2 | Tue D2 morning | **Ron** (note/text) | Take a gravity reading, tank reads basics | ✅ BUILT (Day 2 text in `ron_brewing_tutorial.gd`: task = open Tank Reads; notebook `tank_reads`) |
| 3 | Tue D2 | **Dash** | Go to Crystal Oasis, pick a car (AWD All Purpose / FWD Zeta-GRM / RWD Velvet Bubble — his castoffs), pallet loading, first deliveries → contacts + first money | TODO |
| 4 | Tue D2 evening | **Ron** | First taproom shift: pouring, reading customers (style + sweetness), ratings + tips, glassware/dishwasher, closing; clear the OG's leftovers (stale stout tap, "back in 20 min" sign) | ✅ BUILT (`ron_first_taproom_shift.gd`, draft script. The stale stout is dialogue + an optional "tap a keg" task; the dishwasher isn't covered) |
| 5 | Wed D3 morning | **Ron** (note/text) | Biotransformation window — LESSON ONLY, no hops yet ("next batch") | ✅ BUILT (text sent at the end of Ron's shift; unlocks notebook `biotrans_dry_hop`) |
| 6 | Wed D3 | **Otis** (first meeting at your trellis) | Farming: hop-yard care, watering (hops drink 1.5×), ripeness curve (best pick = 2 days ripe), weather forecast. Choice: Quick-Grow vs wait. Feed Co-op run (Quick-Grow + barley seed) | ✅ BUILT (`otis_hop_yard.gd`, draft script. No Feed Co-op run: there's no shop. The watering task skips itself if no hops are growing) |
| 7 | Wed–Fri | no NPC (game events) | Keg runs dry → keg swap (D3); bars re-order (D4); spill → hold-Q cleaning (D4); D-rest starts (D4) / confirm D-rest → yeast cool (D5); hot dry day → watering from the creek (D5) | TODO |
| 8 | Fri D5 evening | **Liz** (first meeting as a customer) | Watches you do everything alone at the Friday rush, plants hiring for week 2 | ✅ BUILT (`liz_friday_rush.gd`, draft script. Needs a Friday + taproom open; sends a Tuesday reminder text) |
| 9 | Sat D6 | no NPC | Ripeness check; biggest taproom night | TODO |
| 10 | Sun D7 morning | **Brad** | Yeast harvest, cell count, gravity, split pitching, early vs late hops (+ Monday text) | ✅ BUILT |
| 11 | Sun D7 afternoon | **Dash** | First 4BBL race (time attack, random 4 BBL mix of 1/2 + 1/6 kegs and cases). Sundays are race day | TODO |

## Week 2

| # | Day | Teacher | Lesson | Status |
|---|---|---|---|---|
| 12 | Mon D8 | Brad (text) | Pitch the harvested yeast (graded) | ✅ BUILT |
| 13 | Tue D9 | **Liz** | Hiring, staff, weekly planner, staff automation tabs | ✅ BUILT (`liz_hiring.gd`, draft. She comes to you Tuesday instead of you going to her; automation tabs are left to each building's teacher; text 2 days later asks you to hire) |
| 14 | Wed D10 | **Ron** | Bright tank, carbonation, kegs vs cases — keg the collab; Brewers tab, relationships, collabs. Batch 2 biotrans dry hop with leftover wet hops (keep 7 days) | ✅ BUILT (`ron_bright_tank.gd`, draft. Triggers when a fermentor reads READY from Day 10; graded carbonation; optional biotrans task if batch 2 is in a tank) |
| 15 | Thu D11 | **Brad + Theo** | First cave trip. Brad: wild yeast caverns, flavor notes, ore spots. Theo: starter beams, dig 15 min / rubble 90 min, gas deeper = pass out + lose the day, "be out by taproom time" | ✅ BUILT (`brad_theo_cave.gd`, draft. Brad leads; Theo speaks his own steps and gets his own standing; optional "find a cavern" task) |
| 16 | Fri D12 | **Misty** | Forest: chop oak, tap rubber, forage, charring pit overnight (soda ash), watershed / creek | ✅ BUILT (`misty_forest.gd`, draft. Misty needed an appearance, added to `NpcAppearances` along with Theo) |
| 17 | Sat D13 | **Warwick** (first meeting, filming the collab release) | Social media basics; reacts to your early/late hop "camp" (flag `brad_yeast_harvest:hop_camp`) | ✅ BUILT (`warwick_release.gd`, draft. Saturday 3 days after kegging, taproom open; task = make a social post) |
| 18 | Sun D14 | Dash | 4BBL (weekly) | TODO |

## Weeks 3–4 (cave + crafting chain)

| # | When | Teacher | Lesson | Status |
|---|---|---|---|---|
| 19 | W3 early | **Silas** | Wood bench: oak → planks → beams (Theo's beams ran out), gaskets/insulation | TODO |
| 20 | W3 | no NPC | Deeper cave solo: limestone, iron, nickel, clay | TODO |
| 21 | W3 late | **Ember** (Co-op Gallery, Vista Point) | Glass blowing: heat/shape minigame, hand-blow once → auto-production; trigger = the OG's mismatched glasses keep breaking | TODO |
| 22 | W4 | **Jax** (Fabrication Yard, Clonewood) | Metal shop: stainless bar → pipe/valves/taps, fire bricks for Ember's furnace, buying equipment / expansion / pipe builder | TODO |
| 23 | After the first cavern is found (moved up from W4) | **Brad + Wren** (Wren is a guest, not her first meeting) | The OG's yeast vents: Brad was the OG's yeast buddy, Wren drew the vent plans with him. Coolship/foeder/barrel/packaging pickup, blending with percent valves, keeping wild away from clean beer. Tasks: pipe a cavern (cavern prompt: Shortest path / Walk it), turn the vents on, take them to the coolship (what it is, its flavor, why it's a cold-night job, and how cave air lets it run in summer). Wren asks WHEN to brew a coolship collab. Unlocks `wild_fermentation` + notebook `cave_yeast_vents` | ✅ BUILT (`brad_wren_yeast_vents.gd`, draft script; design: `Cave_Yeast_Pipework_Design.md`. Floor messes / environmental infection not covered) |
| 23b | When the player picked: tomorrow / a week / the first cold night | **Wren** (guest, still not her first meeting) | Coolship collab brew day: brew → Outside Transfer Panel → coolship (Receive Batch) → one night → rack to a foeder. The batch is tagged `collab_with: Wren` | ✅ BUILT (`wren_coolship_collab.gd`, draft script; test `coolship_collab_smoke.gd`. Not yet a co-branded taproom beer) |
| 24 | ~D21 if gifted | **Brad** (text → collab) | Mixed-culture collab at Odd Chirping. The invite text is BUILT; the collab lesson isn't | Invite ✅ / lesson TODO |

## Later (weeks 3–6+, unscheduled)

| # | Teacher | Lesson |
|---|---|---|
| 25 | **Gus** (comes to you) | First meeting (housewarming six-pack) + flagship (any style); malting / malt house / flaking / silos after your first grain harvest; lagers (21-day timeline) |
| 26 | **Leslie** (on turf, Clonewood) | First meeting (the inflated-friendliness tell, palate 70+ sees through); tank CIP / infection; Supplies tab (chemicals + CO2); filtering; tap accounts / not running dry |
| 27 | **Thuban** (on turf, The Heights) | First meeting (sticky fork); taproom atmosphere; can/label livery; enzymes/additives ("shortcuts") |
| 28 | **Wren** (on turf, Vista Point) | Palate / judging / to-style; QA lab; strain → style (Yeast Lab); bottle releases; wild ales / coolship |
| 29 | **Dr. Aris Thorne** | Hop breeding — trigger: crop disease or a wild hop |
| 30 | **Clara** | Rare ingredients / adjuncts; buying them (shop not built) |
| 31 | **Theo** (later) | Auctions / used gear |
| 32 | **Dash** (later) | Pricing, margins, books / P&L |
| 33 | **Otis** (later) | Barrel aging; County Fair contest (first medal); buying local farm stock |
| 34 | **Ron** (later) | Contests; Brew Town USA summit |
| 35 | **Liz** (later) | Excise tax; paid boosts / PR; the "one who knows" thread |
| 36 | **Warwick** (later) | Hop pelletizing (whole cone vs T90) + hop extract |

## Must-have: buying ingredients (malt, hops, yeast)

| # | When | Teacher | Lesson | Status |
|---|---|---|---|---|
| 37 | Early (week 1–2), triggered when the starting stock runs low | TBD — ideas: **Otis** for local farm malt + hops, **Clara** for rare ingredients/adjuncts, **Brad** already points to the yeast lab on Day 7, **Wren** later for strain → style | How to buy malt, hops and yeast: where each comes from, delivery lead time (order before brew day), price vs quality, matching yeast strain to style | TODO — the ingredient shop itself is NOT built (no way to buy malt, hops or yeast packets yet; only the QA lab Yeast Bank sells $90 lab cultures). Idea: start with only a few aging packets the OG left in the fridge, so running out is the reason to learn |

---

## Open decisions
- **Blank slate vs existing seeds:** Ron 58 / Liz 25 / Leslie 40 starting standings and the sticky Otis/Thuban forks are still in `BrewerRelations` / `FirstMeetings`. Keep Ron as a seeded friend or zero everyone?
- **Old first meetings:** as each brewer gets a lesson, set `first_meeting: true` on it so it replaces their `FirstMeetings` scene (Brad done).
- **Trades NPC homes:** Ember = Co-op Gallery (proposed); Theo / Misty / Silas visit the homestead?
- **Yeast Lab shop:** mail-order strains with delivery lead time (the QA lab Yeast Bank already sells cultures for $90).

## Code still needed for the week-1 plan
- Biotrans window is only 1 day for ales (D-rest flips on ferment day 3) — fix before batch 2.
- Hop grow times are on TEST values (3/3 in `farm_plot.gd`) → 20 grow / 12 regrow.
- Seed the OG's hop yard as established, 5 of 12 regrow days in (Quick-Grow → best pick Day 7).
- Starter kegs: Ron's style pick now restyles the 8 untouched starter kegs (`KegStorageManager.restyle_starter_kegs`). Still TODO: the part-1 CASES (no physical case stock is given yet).
- Check the player starts with harvest parts (sight glass, T-fitting, 2 butterfly valves, drain hose).
- Waste-out keg-full auto-stop (design says past the cream it's beer).
- Lessons can't resume after save/reload mid-lesson (restarts on next talk).
- Playthrough harness `scripts/tests/week1_playthrough.gd` runs Ron Day 1 → Day 2 text → Ron shift → Day 3 text → Otis → Liz on the real brewery scene (tasks done with the game's own calls; Brad's harvest skipped, it needs the waste-out minigame). PASS 2026-10-19. `lesson_screenshots.gd` (windowed) saves dialogue/choice/tracker/bark screenshots. Still not hand-played by a person; week 2 not yet in the harness.
- Fixed by the playthrough: runner used group "fermentors" (tanks are in "fermentor_tanks", so Brad's harvest trigger + tank checks never saw a tank); `min_day` compared raw calendar days (game starts March 1 = day 57) → now `LessonRunner.game_day()`; talking to the TestOtis/TestLiz/TestBrad placeholders in `main.tscn` early played the old FirstMeetings and burned their lessons → NPCs whose lesson isn't ready now just say "catch you another day".
- Unrelated pre-existing: `centrifuge_interaction`, `cross_flow_interaction`, `de_filter_interaction`, `brewhouse_menu`, `parts_connection_menu` also look for group "fermentors", which no tank joins.
