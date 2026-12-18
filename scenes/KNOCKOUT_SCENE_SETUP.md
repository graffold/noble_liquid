# Knockout Mini-Game — Scene Setup Guide (v2)

How to build the knockout mini-game overlay and connect it to
`knockout_minigame.gd`. This mini-game runs as a `CanvasLayer` overlay
(same pattern as the mash-in game) — the UI is built entirely in code,
so no `.tscn` is strictly needed.

---

## Overview

The boil and whirlpool are done. Now hot wort (~200°F) must be cooled
to the yeast's pitching temperature before entering the fermentor. The
wort flows through a plate heat exchanger with two coolant inputs:

- **Pump (large, orange knob)** — Controls wort throughput (scroll wheel)
- **Cold Water Valve (medium, blue wheel)** — Base cooling (multi-turn)
- **Glycol Ball Valve (small, cyan handle)** — Extra cooling at 28°F, 45° quarter-turn

The glycol is a **ball valve** — only 45° of rotation from fully closed to
fully open. This makes it easy to slam open but very hard to fine-tune,
which adds a skill challenge (especially for lagers that need precise glycol).

---

## Game Phases

### 1. PUSH-OUT (new!)
The hose between the boil kettle and FV starts full of water. The player
must push that water out with wort before good beer enters the fermentor.

- **Sight glass** shows color transition: clear water → SRM-colored wort
- If player has a **T-fitting + drain** on the pathway, they can divert
  water to the drain (no dilution impact)
- Without T/drain, water goes straight to FV, diluting gravity/ABV/IBUs
- Hose volume is calculated from the actual dragged hose path length × 1.5" diameter

### 2. PRIMING (5 seconds)
Heat exchanger stabilizes. No scoring yet. Player dials in valves.

### 3. SCORING (10–25 seconds, based on pump speed)
Temperature accuracy is measured. Faster pump = shorter scoring window.
Player holds the target pitch temperature while managing cold water drift.

### 4. COMPLETE
Results shown with grade, penalties, dilution info, and yeast status.

---

## Yeast Pitching

### Packets (pre-KO)
If the player selected a pitchable packet as their yeast source, it's
used before KO starts. The mini-game shows "Packet pitched (pre-KO)" status.

### Yeast Kegs (during KO)
If pitching from a harvested yeast keg:
- A **yeast keg progress bar** appears in the left column
- A **"Pitch Yeast" button** becomes active during PRIMING and SCORING
- Pitching takes **3 seconds** — keg volume visually drains
- Best strategy: pitch when output temp matches target pitch temp
- The temperature at pitch time is recorded for quality scoring

---

## KO Duration (Dynamic)

Duration is no longer fixed. It's based on volume and pump speed:
- At **max pump** (100%, 5 gpm): scoring lasts ~10 sec
- At **min viable pump** (20%, 1 gpm): scoring lasts ~25 sec
- Total game time includes push-out + 5 sec priming + scoring

This means faster pump speed = shorter game but less margin for error
(temp must stabilize quickly). Slower pump = longer game but easier to
maintain temperature.

---

## Scene Tree (auto-built by script)

```
KnockoutMinigame (CanvasLayer)           ← attach knockout_minigame.gd
├── Background (ColorRect)               ← dim overlay
└── Panel (PanelContainer)
    └── OuterVBox
        ├── Title ("KNOCKOUT")
        ├── Subtitle
        ├── Columns (HBoxContainer)
        │   ├── LeftCol — brew info, sight glass, pathway, yeast
        │   │   ├── RecipeLabel / StyleLabel / YeastLabel
        │   │   ├── TargetTempLabel / MinFlowLabel
        │   │   ├── SightGlassRect + SightGlassLabel
        │   │   ├── PathwaySection (VisualValveManager pipeline diagram)
        │   │   │   ├── PipelineHeader + Hint
        │   │   │   ├── ScrollContainer → VisualValveManager (clickable valves)
        │   │   │   └── PathwayStatusLabel (flow direction)
        │   │   ├── YeastSection (status, keg bar, pitch button)
        │   │   └── Hints (cold water temp, glycol temp)
        │   ├── CenterCol — gauges
        │   │   ├── WortFlowHeader + GaugeBar + Readout + Status
        │   │   ├── WortOutputTempHeader + GaugeBar + Readout + Status
        │   │   ├── TransferBar + TransferLabel
        │   │   ├── PhaseTimerLabel
        │   │   └── AccuracyLabel (hidden until done)
        │   └── RightCol — controls
        │       ├── PumpWheel (large, orange, multi-turn)
        │       ├── ColdWaterWheel (medium, blue, multi-turn)
        │       └── GlycolBallValve (small, cyan, 45° handle)
        ├── InstructionLabel
        └── ButtonRow
            ├── StartButton
            └── CloseButton
```

---

## How to Call It

From your brew-day controller (e.g. when the brew reaches KNOCKOUT step):

```gdscript
# Create the mini-game
var ko_game = KnockoutMinigame.new()
get_tree().root.add_child(ko_game)

# Get recipe and pathway data
var recipe: Dictionary = bm.active_recipe
var yeast_name = recipe.get("yeast_name", "Pacific Hoppy")
var style_name = recipe.get("style", "American IPA")
var recipe_name = recipe.get("name", "")
var wort_srm = str(recipe.get("est_srm", "8")).to_float()
var boil_bbl = recipe.get("bbl", 5.0)

# Analyze the full pathway from boil kettle (BFS graph walk)
var pathway_info = _analyze_ko_pathway(boil_kettle)

# Get yeast source info
var yeast_source = recipe.get("yeast_source_type", "packet")
var yeast_keg = _find_connected_yeast_keg()  # YeastKeg on FV pathway

# Build config
var config = {
    "yeast_name": yeast_name,
    "style_name": style_name,
    "recipe_name": recipe_name,
    "boil_volume_bbl": boil_bbl,
    "wort_srm": wort_srm,
    "hose_path_points": pathway_info["hose_path_points"],
    "has_t_drain": pathway_info["has_drain"],
    "yeast_source_type": yeast_source,
    "yeast_keg": yeast_keg,
    "packet_pitched": (yeast_source == "packet"),
    # Pathway data for VisualValveManager pipeline diagram
    "pathway_mode": pathway_info["all_parts"].size() > 0,
    "pathway_parts": pathway_info["all_parts"],
    "pathway_valve_parts": pathway_info["valve_parts"],
    "vessel_valve_node": pathway_info["vessel_valve"],
    "drain_part": pathway_info["drain_part"],
    "has_sight_glass": pathway_info["has_sight_glass"],
}

ko_game.start(config)

# Listen for completion — now receives a Dictionary
ko_game.knockout_complete.connect(_on_knockout_done)

func _on_knockout_done(result: Dictionary) -> void:
    var overall = result["overall"]
    var actual_ko_temp = result["actual_ko_temp"]
    var dilution_ratio = result["dilution_ratio"]
    var water_gal = result["water_to_fv_gal"]
    
    # Store KO data on the recipe
    bm.active_recipe["knockout_temp_f"] = actual_ko_temp
    bm.active_recipe["ko_dilution_ratio"] = dilution_ratio
    bm.active_recipe["ko_water_to_fv_gal"] = water_gal
    bm.active_recipe["ko_yeast_pitched"] = result["yeast_pitched"]
    bm.active_recipe["ko_pitch_temp"] = result["pitch_temp_actual"]
    
    # Apply dilution to gravity/ABV/IBU
    # OG_actual = OG_recipe × dilution_ratio
    # IBU_actual = IBU_recipe × dilution_ratio
    if dilution_ratio < 1.0:
        var og = bm.active_recipe.get("og", 1.050)
        bm.active_recipe["og"] = 1.0 + (og - 1.0) * dilution_ratio
        var ibu = bm.active_recipe.get("ibu", 40.0)
        bm.active_recipe["ibu"] = ibu * dilution_ratio
    
    # Proceed to transfer into fermentor...
```

---

## Controls Reference

| Control | Type | Range | Feel |
|---------|------|-------|------|
| Pump | Scroll wheel (4 turns) | 0–5 gpm | Linear, responsive |
| Cold Water | Scroll wheel (3 turns) | 0–8 gpm | Linear, responsive |
| Glycol | Ball valve handle (45°) | 0–3 gpm | Sensitive! 1.5° per tick |

### Ball Valve Behavior
The glycol ball valve only rotates 45° total. Each scroll tick moves it 1.5°,
meaning it takes about 30 scroll ticks to go from closed to fully open.
This makes it:
- **Easy to slam open** (a few quick scrolls gets you to 50%+)
- **Hard to fine-tune** (each tick changes flow significantly)
- Perfect for the lager difficulty curve where glycol precision matters

---

## Water Push-Out Math

```
Hose diameter: 1.5 inches (all tri-clamp connections)
Hose length: calculated from HoseGround.path_points (px ÷ 12 = feet)

Volume = π × (0.75 in)² × (length_ft × 12 in) ÷ 231 in³/gal

Example: 15 ft hose
  = π × 0.5625 × 180 ÷ 231
  = 318 ÷ 231
  = 1.37 gallons of water

On a 5 BBL (155 gal) batch, 1.37 gal = 0.88% dilution
  → OG drops from 1.050 to ~1.0496
  → ABV drops from 5.0% to ~4.96%
  → IBU drops from 40 to ~39.6

On shorter hoses (5 ft): only 0.46 gal = negligible
On longer hoses (30 ft): 2.75 gal = 1.77% dilution — noticeable!
```

### T-Drain Strategy
If the player built a T-fitting and drain on their KO pathway:
- They can divert the initial water-filled flow to the drain
- Switch to FV once the sight glass shows wort color
- Result: **zero dilution** regardless of hose length
- This rewards players who invest in better piping!

---

## Heat Exchanger Physics

Same model as v1 but with pump instead of wort valve:

| Source | Temperature | Max Flow |
|--------|------------|----------|
| Wort (from boil) | 200°F | 5.0 gpm (pump) |
| Cold Water (ground supply) | ~55°F (drifts ±2°F) | 8.0 gpm |
| Glycol (chiller loop) | 28°F (stable) | 3.0 gpm |

### Cooling Math (unchanged)
```
avg_coolant_temp = (cold_flow × cold_temp + glycol_flow × glycol_temp) / total_coolant
coolant_ratio = total_coolant_flow / wort_flow
effectiveness = 1 - exp(-coolant_ratio × 0.7)    # capped at 0.97
wort_out_temp = 200 - effectiveness × (200 - avg_coolant_temp)
```

---

## Scoring

**Temperature is the game.** Flow just needs to stay above minimum.

| Metric | Perfect | Good | Failing |
|--------|---------|------|---------|
| Temperature | ±2°F | ±5°F | ±12°F+ |
| Wort Flow | Above 1.0 gpm | — | Below 1.0 gpm (stalling) |

**Overall = Temperature Accuracy - Stall Penalty**

Stall penalty: 4% per second spent below 1.0 gpm during scoring.

### Additional Quality Factors (applied by BrewhouseManager):
- **Water dilution**: reduces OG and IBU proportionally
- **Yeast not pitched**: quality penalty in fermentation
- **Yeast pitched at wrong temp**: stress penalty (off by >3°F)

---

## Signal Change (v2)

The `knockout_complete` signal now emits a **Dictionary** instead of
positional float arguments:

```gdscript
# OLD (v1):
signal knockout_complete(temp_accuracy: float, flow_accuracy: float, overall: float, actual_ko_temp: float)

# NEW (v2):
signal knockout_complete(result: Dictionary)
# result keys:
#   temp_accuracy: float
#   overall: float
#   actual_ko_temp: float
#   water_to_fv_gal: float
#   water_to_drain_gal: float
#   dilution_ratio: float
#   hose_length_ft: float
#   hose_volume_gal: float
#   yeast_pitched: bool
#   pitch_temp_actual: float
#   yeast_source_type: String
#   total_wort_transferred_gal: float
#   stall_seconds: float
```

A `start_legacy()` method is provided for backward compatibility with the
old positional-argument `start()` call.

---

## Brew Day Position

```
[Weigh Grain] → [Weigh Hops] → [Mash In] → [Mash Rest] → [Lauter] → [Heat] → [Boil] → [Whirlpool] → [KNOCKOUT] → [Transfer to FMT]
                                                                                                         ↑ YOU ARE HERE
```
