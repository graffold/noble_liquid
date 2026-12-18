# Weigh Grain Mini-Game — Scene Setup Guide

How to build the `weigh_grain_minigame.tscn` scene in the Godot editor
and connect it to `weigh_grain_minigame.gd`.

---

## Scene Tree

```
WeighGrainMinigame (Control)          ← attach weigh_grain_minigame.gd
├── Background (ColorRect)            ← semi-transparent overlay
├── PhaseLabel (Label)                ← "BASE MALT — Move Bags" / "SPECIALTY MALT — Weigh"
├── GrainNameLabel (Label)            ← shows "American 2-Row", "C-60", etc.
├── InstructionLabel (Label)          ← tells the player what to do right now
├── BagsLabel (Label)                 ← "Bags: 2 / 4 moved"
├── ScaleBar (ProgressBar)            ← the rising bar when pouring grain
├── TargetLabel (Label)               ← "Target: 12.5 lbs"
├── WeightLabel (Label)               ← "8.3 lbs" (live weight in bucket)
├── BucketLabel (Label)               ← "Bucket (30 lb max)"
└── DumpButton (Button)               ← "Dump into Mill" (visible after filling)
```

## Node Details

| Node              | Type         | Notes                                                   |
|-------------------|--------------|---------------------------------------------------------|
| WeighGrainMinigame| Control      | Full-screen overlay. Starts `visible = false`.          |
| Background        | ColorRect    | Color `#00000099`. Anchors: full-rect.                  |
| PhaseLabel        | Label        | Top-center. Large font. Shows current phase.            |
| GrainNameLabel    | Label        | Below phase label. Shows which grain you're weighing.   |
| InstructionLabel  | Label        | Center. Tells player "Hold [interact]..." or "Press..." |
| BagsLabel         | Label        | Visible during bag phase. Shows bag count.              |
| ScaleBar          | ProgressBar  | Center. Min=0, Max set in code. Shows pour fill.        |
| TargetLabel       | Label        | Above scale bar. Shows the weight target for this fill. |
| WeightLabel       | Label        | Below scale bar. Live reading "XX.X lbs".               |
| BucketLabel       | Label        | Below weight. Shows bucket capacity info.               |
| DumpButton        | Button       | Bottom-center. Text = "Dump into Mill". Hidden by default.|

## How to Connect

1. Create a new scene: `weigh_grain_minigame.tscn`
2. Root node = `Control`, rename to `WeighGrainMinigame`
3. Attach `scripts/brewing/weigh_grain_minigame.gd`
4. Add child nodes matching the names above
5. The script finds them via `$NodeName` in `@onready` — names must match exactly
6. `DumpButton` auto-connects its `pressed` signal in `_ready()`

## How to Call It

From your brewhouse flow (e.g., `brewhouse_manager.gd` or a brew-day controller):

```gdscript
# Get the recipe the player selected
var recipe: BeerRecipe = RecipeLibrary.get_selected()

# Check if player has a malt silo (from BrewhouseLoadout or an upgrade flag)
var has_silo = false  # set true if player bought the silo upgrade

# Start the mini-game
$WeighGrainMinigame.start(recipe.grain_bill, has_silo)

# Listen for completion
$WeighGrainMinigame.all_grain_weighed.connect(_on_grain_weighed)

func _on_grain_weighed(avg_accuracy: float) -> void:
    print("Grain weighed! Average accuracy: %.0f%%" % (avg_accuracy * 100))
    # Feed avg_accuracy into the brew's process quality score
    # Then proceed to mash phase...
```

## Gameplay Flow Example

**Recipe: American IPA — 120 lbs 2-Row, 8 lbs C-60, 2 lbs Victory**

### Step 1: American 2-Row (120 lbs, BASE)
- No silo → bags phase
- full bags = floor(120 / 50) = **2 bags** (100 lbs)
- remainder = 120 - 100 = **20 lbs** to weigh
- Player presses [interact] twice to move 2 bags → mill
- Scale phase: target = 20 lbs (fits in one bucket)
- Player holds [interact], scale rises... releases at ~20 lbs
- "19.8 lbs — PERFECT! Press [interact] to dump into mill"
- Player presses [interact] → grain goes to mill → 2-Row done

### Step 2: C-60 (8 lbs, CRYSTAL / specialty)
- full bags = floor(8 / 50) = **0 bags**
- remainder = **8 lbs** → straight to scale
- Player holds to pour... releases at ~8 lbs
- Dump into mill → C-60 done

### Step 3: Victory Malt (2 lbs, SPECIALTY)
- 0 bags, 2 lbs to weigh → scale
- Quick pour, dump → done

### Step 4: Multi-Bucket Example
If a recipe called for 75 lbs of a specialty (unusual but possible):
- bags = 1 (50 lbs), remainder = 25 lbs → one bucket fill
But if remainder was 45 lbs:
- First bucket fill: target 30 lbs (bucket max), pour and dump
- Second bucket fill: target 15 lbs, pour and dump → done

### All Done
`all_grain_weighed` signal fires with the average accuracy.
Proceed to mash step!

---

## Floor Placement — Scale & Staging Area

These go in the **main brewery scene** (not the mini-game overlay).
Place them to the **right of the brewhouse**.

### Grain Scale (floor object)

```
GrainScale (Area2D)                  ← attach grain_scale_interaction.gd
├── Sprite2D                         ← scale artwork (platform scale)
├── CollisionShape2D                 ← interaction area (slightly larger than sprite)
└── InteractLabel (Label)            ← "Press E to weigh" (show when player is near)
```

- Place to the right of the brewhouse
- The player walks up, presses E or clicks, picks a recipe, and starts weighing
- Also accessible from the Brewhouse Menu ("Weigh Out Malt" button) and the Computer ("Weigh Out Malt" tab)

### Malt Staging Area (floor object)

```
MaltStagingArea (Area2D)             ← attach malt_staging_interaction.gd
├── Sprite2D                         ← pallet + stacked 50 lb bags artwork
├── CollisionShape2D                 ← interaction area
└── InteractLabel (Label)            ← "Press E to inspect bags"
```

- Place directly to the right of the Grain Scale
- Shows the player how many 50 lb bags of each grain they have in stock
- During the weighing mini-game, bags visually come from here

### Malt Silo (upgrade — replaces bag-moving for base malt)

```
MaltSilo (Area2D)                    ← no special interaction script needed
├── Sprite2D                         ← tall silo artwork
├── CollisionShape2D
└── InteractLabel (Label)            ← "Malt Silo — base malt auto-dispenses"
```

- Late-game upgrade placed near the staging area
- When placed, the WeighGrainMinigame skips the bag-moving phase for BASE malts
- Specialty malts still require manual weighing (they don't go in a silo)

### Recommended Layout (top-down view)

```
 ┌──────────────┐
 │              │
 │  BREWHOUSE   │   [SCALE]  [STAGING AREA]  [SILO if owned]
 │              │
 └──────────────┘
                      ↑ player walks here to weigh
```

## Three Ways to Start the Mini-Game

| Method | Where | What Happens |
|--------|-------|-------------|
| **Grain Scale** (floor) | Walk to scale, press E | Pick recipe → weigh |
| **Brewhouse Menu** | Click brewhouse → "Weigh Out Malt" | Pick recipe → weigh (requires scale placed) |
| **Computer** | Desk → "Weigh Out Malt" tab | Pick recipe → weigh (requires scale placed) |

All three paths end up launching the same `WeighGrainMinigame` with the selected recipe's grain bill.
