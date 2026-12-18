# Mash-In Mini-Game — Scene Setup Guide

How to build the mash-in mini-game overlay and connect it to
`mash_in_minigame.gd`. This mini-game runs as a `CanvasLayer` overlay
(same pattern as the grain/hop weighing games) — the UI is built entirely
in code, so no `.tscn` is strictly needed.

---

## Overview

The player has already weighed and milled their grain (via the Weigh Grain
mini-game). Now they add water to the mash tun by controlling two valves:

- **Hot Water Valve (large, red)** — Controls overall flow rate. Source: 185°F
- **Cold Water Valve (small, blue)** — Fine-tunes temperature down. Source: 55°F

The two streams mix before entering the mash tun. The player must hold both
temperature and flow rate on-target while the tun fills up.

---

## Scene Tree (auto-built by script)

```
MashInMinigame (CanvasLayer)           ← attach mash_in_minigame.gd
├── Background (ColorRect)             ← dim overlay
└── Panel (PanelContainer)
    └── OuterVBox
        ├── Title ("MASH IN")
        ├── Subtitle
        ├── Columns (HBoxContainer)
        │   ├── LeftCol — brew info & targets
        │   │   ├── RecipeLabel
        │   │   ├── StyleLabel
        │   │   ├── TargetTempLabel
        │   │   ├── TargetFlowLabel
        │   │   ├── ThicknessLabel
        │   │   └── Hints
        │   ├── CenterCol — gauges
        │   │   ├── TempGaugeBar (ProgressBar)
        │   │   ├── TempReadout + TempStatus
        │   │   ├── FlowGaugeBar (ProgressBar)
        │   │   ├── FlowReadout + FlowStatus
        │   │   ├── FillBar (ProgressBar)
        │   │   ├── FillLabel
        │   │   └── AccuracyLabel (hidden until done)
        │   └── RightCol — valve sliders
        │       ├── HotValve (VSlider 0–100) + label + desc
        │       └── ColdValve (VSlider 0–100) + label + desc
        ├── InstructionLabel
        └── ButtonRow
            ├── StartButton
            └── CloseButton
```

Because the entire UI is generated in `_build_ui()`, you only need to
**instantiate the script as a CanvasLayer** — no manual node wiring.

---

## How to Call It

From your brew-day controller (e.g. after grain weighing completes):

```gdscript
# Create the mini-game
var mash_game = MashInMinigame.new()
get_tree().root.add_child(mash_game)

# Get recipe data
var recipe: BeerRecipe = RecipeLibrary.get_selected()

# Start with grain weight, style, and recipe name
mash_game.start(
    recipe.get_total_grain_lbs(),   # total grain in the mash
    recipe.style_target,             # e.g. "American IPA"
    recipe.recipe_name               # display name
)

# Listen for completion
mash_game.mash_in_complete.connect(_on_mash_in_done)

func _on_mash_in_done(temp_acc: float, flow_acc: float, overall: float) -> void:
    print("Mash-in done! Temp: %.0f%%  Flow: %.0f%%  Overall: %.0f%%" % [
        temp_acc * 100, flow_acc * 100, overall * 100
    ])
    # Feed overall into BeerQualityCalculator process score
    # Proceed to lauter/boil step...
```

### Overriding Targets

If the recipe has a custom mash temp (player tweaked it in recipe creation),
pass it as `override_temp`:

```gdscript
mash_game.start(
    recipe.get_total_grain_lbs(),
    recipe.style_target,
    recipe.recipe_name,
    recipe.mash_temp_f    # override with the recipe's custom mash temp
)
```

Similarly, if the player has upgraded equipment that changes mash thickness:

```gdscript
mash_game.start(grain_lbs, style, name, recipe.mash_temp_f, custom_thickness)
```

---

## Gameplay Flow Example

**Recipe: "Hazy Daze" — New England IPA — 310 lbs grain**

### Setup

- Style target mash temp: **154°F** (NEIPA needs fuller body)
- Mash thickness: **1.38 qt/lb**
- Target volume: 310 × 1.38 / 4 = **106.95 gallons**
- Target flow rate: calculated to fill in ~25 sec

### Step 1: Set Valves (READY phase)

Player sees the targets on the left. Hot valve at 0%, Cold valve at 0%.
The "Start Filling" button is visible.

Player drags the hot valve slider up to ~65%. The gauges don't move yet
(filling hasn't started). Player clicks **Start Filling**.

### Step 2: Filling (FILLING phase)

Water begins flowing. Gauges come alive:
- **Temp reads 185°F** — way too hot! (only hot valve open)
- **Flow reads 2.6 gal/min** — might be close to target

Player pulls the cold valve up to ~30%. Temperature drops toward 155°F.
Player fine-tunes cold valve to 28%... temp reads **154.2°F — PERFECT!**
Flow is now at 3.0 gal/min — checks the target... needs 2.8.
Backs hot valve down slightly to 62%. Flow drops to 2.82 — **PERFECT!**

The mash tun fill bar rises steadily. Player holds both valves steady.

### Step 3: Complete

Fill bar hits 100%. Mini-game ends automatically.

```
PERFECT!
Temp: 97%   Flow: 92%   Overall: 95%
```

Player clicks **Done**. Signal fires. Proceed to lauter.

---

## Mash Data Reference

Each beer style has a recommended mash temperature and mash thickness
stored in `BeerStyleDatabase._mash_data`. These values are based on
real-world brewing guidelines:

| Category | Temp Range | Thickness Range | Examples |
|----------|-----------|-----------------|----------|
| Bone dry | 148–149°F | 1.75–2.00 qt/lb | Light Lager, Saison, Berliner |
| Dry      | 149–151°F | 1.50–1.88 qt/lb | IPA, Pilsner, Kölsch, Tripel |
| Balanced | 152–153°F | 1.38–1.50 qt/lb | Wheat, Pale Ale, Hefeweizen |
| Full     | 154–155°F | 1.13–1.38 qt/lb | Amber, NEIPA, Porter, Stout |
| Sweet    | 156–158°F | 1.00–1.25 qt/lb | Pastry Stout, Milkshake IPA |

### Temperature effect on beer body:
- **148°F** → beta-amylase dominant → highly fermentable wort → dry beer
- **153°F** → balanced enzyme activity → moderate body
- **158°F** → alpha-amylase dominant → less fermentable → sweet, full body

### Thickness effect on mash character:
- **Thin (1.75+ qt/lb)** → more enzyme mobility → better conversion → drier
- **Medium (1.25–1.50)** → balanced — standard for most ales
- **Thick (1.00–1.25)** → less enzyme mobility → more body preserved

---

## Scoring Breakdown

| Metric | Perfect | Good | Failing |
|--------|---------|------|---------|
| Temperature | ±1°F | ±3°F | ±8°F+ |
| Flow Rate | ±0.2 gpm | ±0.5 gpm | ±1.5 gpm+ |

**Overall = 60% Temperature + 40% Flow Rate**

Grades:
- **95%+** = PERFECT! (green)
- **70–94%** = Good (yellow)
- **40–69%** = Needs work (orange)
- **Below 40%** = Poor mash-in (red)

---

## Brew Day Position

```
[Weigh Grain] → [Weigh Hops] → [MASH IN] → [MASH REST] → [LAUTER] → [Boil] → ...
                                  ↑ YOU ARE HERE
```

The mash-in mini-game sits at the MASH step. After it completes, the brew
enters MASH_REST (a timed wait while enzymes convert), then LAUTER (the
lautering minigame). Lautering requires the next vessel to be empty:
5/15 BBL → boil kettle, 50/100/250 BBL → holding vessel.

`BrewhouseManager.BrewStep` enum: MASH, MASH_REST, LAUTER, BOIL, WHIRLPOOL, KNOCKOUT, TRANSFER

---

## Floor Object — Mash Tun Valve Panel

In the main brewery scene, the mash-in is triggered from the brewhouse
interaction (same area as starting the brew). When the brew reaches the
MASH step, the player interacts with the brewhouse to begin mash-in.

```
Brewhouse (Area2D)
├── ...existing nodes...
└── (triggers MashInMinigame when current_step == BrewStep.MASH)
```

No separate floor object needed — the brewhouse interaction handles it.
