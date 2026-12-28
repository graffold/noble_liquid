# Liquid Bliss: Sour Souring Review + Blending Design (2026-12-07)

## 1. Sour stays in sour (BUILT 12-07)

- **Forklift gate:** a forklift-only gate sits across the Sour Warehouse door, on physics layer 10 like the cave bridge gate. You walk out; the warehouse forklift and the barrel racks never leave. Driving at the door shows a toast explaining why.
- **Sour oak:** a barrel that has held sour beer is marked `sour_oak` forever, and draining it doesn't clear the mark. The rack menu says "Sour oak — these barrels stay in the Sour Warehouse for good".
- **Only bottles leave:** sour beer goes out sealed, off the warehouse's own bottling line. The brewery's packaging lines can't reach a foeder or barrel.
- **Real-world reason:** Brettanomyces, Lactobacillus and Pediococcus soak deep into oak, past where sanitizer reaches. Breweries keep sour barrels, hoses, pumps and often whole buildings apart from clean beer ("once sour, always sour").
- **Spirits:** spirit barrels at 40–60 % ABV can't carry live bugs, so the cave cellar is fine. A used spirit barrel CAN come *into* the Sour Warehouse (bourbon-barrel sours are classic), but it never goes back out.

## 2. How souring really works, and why it takes so long

Spontaneous and mixed-culture beer isn't one fermentation. It's a **relay**: each group of microbes can only take over once the one before has changed the beer for it.

| Phase | Real timing (lambic / foeder) | Who | What it does to the beer |
|---|---|---|---|
| Coolship night | 1 night, **cold season only** (Oct–Apr) | air + room microbes | Wort cools to ~20 °C and gets inoculated. Warm nights let too many bacteria win, so brewers simply stop brewing in summer. |
| Enteric phase | days 1 – ~3 weeks | Enterobacter, Klebsiella, wild Kloeckera | Celery / cooked-veg / cabbage notes, slight sulfur. Dies off once pH falls and alcohol appears. |
| Main ferment | weeks 1 – 6 | Saccharomyces | Eats the simple sugars, makes the alcohol. Barrels foam out the bung (blow-off). |
| Acidification | months 2 – 8 | Pediococcus (main), Lactobacillus | Lactic acid builds slowly at cellar temperatures. Pedio also makes the beer **"sick" / ropy** (slimy exopolysaccharides), usually in the first warm summer. |
| Brett phase | months 8 – 24+ | Brettanomyces | Slowly eats the dextrins the brewer's yeast couldn't and **breaks down the rope**. Makes barnyard, horse-blanket, leather and fruity esters, and lays a **pellicle** (a skin that shields the beer from air). |
| Oxygen creep | all along, faster with time | Acetobacter | Air through the wood → acetic acid (vinegar) + ethyl acetate. The pellicle, a full barrel and a damp cellar hold it back. |

**Why it takes so long:**
1. Every phase waits on the one before it (pH, alcohol, food).
2. Brett and Pedio are slow growers, slower still in a cool cellar.
3. The sick stage can only be waited out.
4. Every barrel turns out different, so brewers taste each one and **blend**. Classic gueuze is 1-, 2- and 3-year-old lambic blended together.
5. A bad call (too much air, too warm, bottled while sick) can't be undone; it can only be blended away.

### What the game models today (`SourTimeline`)
- Coolship 1 night (2 if warm, vinegar from the 3rd night), then the stages waking → wild ferment → souring → sick → funk → mature → old.
- Temperature speeds the clock; oxygen at the barrel's spot drives funk, vinegar and the angels' share.
- Bottling while sick costs quality.

### Gaps against the real process
- **Too fast.** The foeder is "ready" at 16 weeks; real foeder beers take 1–2 years and lambic 1–3 years.
- **No enteric phase.** The first weeks should carry veg / celery notes that fade. Bottling too early tastes of them.
- **Sick should be tied to warmth.** Pedio's rope comes on in the first warm months, not on a fixed day.
- **No pellicle.** A pellicle should cut the barrel's oxygen while it's intact; it would also make a good visual when you sample.
- **No residual sugar.** Gueuze depends on young lambic still holding sugar, which carbonates the bottle. Nothing tracks it.

### Retune (game year = 364 days) — BUILT 12-07
| | Now | Proposed |
|---|---|---|
| Enteric (veg notes fade) | — | days 1–20 |
| Sick window | 56–98 | starts with the first warm stretch after ~2 months, lasts ~6–10 weeks |
| Foeder "ready" | 112 d | 168 d (6 mo) to drink straight; great at 1 year |
| Barrel "young" (blend stock, still has sugar) | — | 1 year |
| Barrel "mature" | 168 d | 1.5 – 2 years |
| Barrel "old" (complex, sharp, little sugar) | 560 d | 2 – 3 years |

**Blending is how the player lives with the long wait.** Young stock sells sooner if it's blended with a little old stock, and old stock is too sharp to sell straight.

## 3. Blending design — Sour Blending Tank BUILT 12-07 (`scripts/brewing/sour_blend_tank.gd`); liquor Blending Vat BUILT 12-28 (`scripts/cave/spirit_blend.gd`), with no resting time (user 12-28); brewery Blend Tank not built yet

### Blend tanks: one per "world", never shared
| Tank | Where | Blends |
|---|---|---|
| **Sour Blending Tank** (stainless, jacketed) | Sour Warehouse | foeders + sour barrels → the sour bottler |
| **Brewery Blend Tank** (a BBT fitted as a blender) | Brewery | finished clean batches from FVs / BBTs |
| **Marrying Vat** (oak, small) | Cave cellar / still | aged spirit barrels + jars → vatted spirit |

### The flow
1. **Bench trial (the taste part).** Pick sources and drag sliders for each share. Each draws a small sample, costing a few pints and some minutes. The **flavor spider chart** shows the blend:
   - Every note is volume-weighted across the sources.
   - Faults like vinegar dilute.
   - Sourness is shown as its own spoke.
   - Your Flavor Knowledge sets how sharp the preview is: a novice sees a blurry chart and broad words ("sharp, funky"), a master sees exact numbers.
   - An NPC teacher (see npc-teacher-assignments) can teach blending.
2. **Commit.** Hose each source to the blend tank and pump the chosen gallons in. Volumes are real: barrels empty and foeders drop.
3. **Marry** for a few days, then package from the blend tank.

### Blend math
- **Notes:** weighted average of every source's flavor (cave notes, oak, sour notes, recipe flavor).
- **Faults dilute:** blending can rescue a vinegary barrel, but only into a bigger, cleaner blend.
- **Sugar → carbonation:** each source's residual sugar is weighted. Young stock in the blend gives natural bottle carbonation (gueuze needs some young); none gives a flat beer.
- **Complexity bonus:** more distinct notes above threshold from different ages and spots score better. One dominant note with no backbone doesn't.
- **Blend age:** the youngest component is what counts on the label (real rule), and it sets which stage penalties apply.
- **Score:** the finished flavor runs through BeerQualityCalculator like any sour at packaging, with style targets:
  - **Gueuze-style:** young + 2 yr + 3 yr.
  - **Flanders red:** old foeder + young.
  - **"Sour of the house":** anything goes.

### Liquor (the Marrying Vat)
- Proof and oak are weighted by volume.
- Stars are a weighted blend, plus a bonus for mixing ages or barrel sizes.
- Marrying takes ~7 days in the vat. Without it you get a "rough" blend for the first week.
- This fits the cave cellar's existing star / oak / musty rules: a musty barrel can be blended down, but it still counts.

### Clean beer (the Brewery Blend Tank)
- Blend two finished batches of the **same family**, to fix an over-hopped batch or stretch a short one.
- Same notes math. No sour notes are allowed, so a sour batch can never reach this tank.

### Open questions for the user
1. Retune the souring to the realistic timeline above, or keep it short?
2. Which blend tank first? Recommendation: **Sour Blending Tank**, since sours need it most.
3. Should blends be savable as a "house blend" recipe (shares by age / spot) the player can repeat?


## 4. Changes after review (user, 12-07)
- **No "Past it" stage.** After the peak (young → mature) the beer is "Old". It slips slowly (up to −6 % over two more years) but **never more than one quality grade** below its peak (`SourTimeline.old_mult`, `one_grade_floor`, `packaged_score`).
- **Spider charts for blending.** Every beer in the bench trial has its own note spider chart on the same spokes (the strongest notes across the beers), lined up in a row. The big chart overlays this taste, the last taste and the picked parts. A table says which beer to pour more of to raise or lower each note.
- **Marrying → settling, 2 days.** Real gueuze blenders bottle within a day or two of blending. A tank rest (days, up to ~2 weeks at some American sour breweries) lets barrel sediment drop, mixes the blend evenly, and lets the young beer's sugar start working again (which scavenges the oxygen picked up while pumping). Bottled before it settles: ×0.97. Weeks-long "marrying" is a spirits practice (the liquor Marrying Vat). The real long wait for gueuze is **bottle conditioning** (months), not built.
- **Scores, live.** The blend chart moves as the shares change: every note is the volume-weighted average of the beers (75 % of a beer with Tart 2.0 + 25 % of one with Tart 8.0 = Tart 3.5). Scores are 0–10 and print on each spoke. A table shows how each score adds up (score × share for each beer). Tasting still costs a pint and is what tells you how it drinks: bonuses, fizz, sick, bottling quality.

## 5. Bottle conditioning (BUILT 12-07)
Gueuze-style blends are bottled **still**; the young beer's leftover sugar ferments in the sealed bottle and makes the fizz, while Brett keeps adding a little funk.
- Every pallet bottled from the Blending Tank conditions in the Sour Warehouse: ~6 months of "effective" time. The warehouse temperature (it follows the weather a little) sets the pace, which comes to about 7 months in practice. The pallet label counts down ("Conditioning 70% · ~47 d").
- The blend's sugar at bottling decides the result: just right → full quality; no sugar → **flat** (×0.9, the blend needed young beer); too much → **gushers** (8 % of the cases blow in the racks, the rest ×0.92).
- **Sealed Bottles hatch** (left of the door): set a pallet of finished cases in it and it goes to the brewery, next to the empty-bottle pallet. Bottles still conditioning are refused. This is also the first way sour bottles leave the warehouse at all; bottled cases are now saved with the warehouse.
