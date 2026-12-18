# GRAIN OUT MINI-GAME — Scene Setup Guide

## Overview

After lautering, the mash tun contains spent grain that must be removed before the next brew. For smaller brewhouses (5 BBL, 15 BBL), the player opens the **mash side man way door** and uses a **garden rake** to pull grain out into containers. The mash tun's internal rakes continue rotating, creating a timing challenge.

**Script:** `scripts/brewing/grain_out_minigame.gd`  
**Class:** `GrainOutMinigame` (extends CanvasLayer)  
**Launched from:** `vessel_interaction.gd` → "Grain Out (Open Man Way)" button on mash tun

---

## How It Works

### Phase 1: Open Man Way
- Player clicks "Open Man Way" (or presses E)
- The mash side man way door swings open on the side of the vessel
- This reveals the spent grain inside

### Phase 2: Rake Timing Mini-Game
- The **mash tun rakes** rotate continuously on a ~3.2 second cycle
- A progress bar shows the rake position — the **danger zone** is when the rake arm passes the man way opening (~22% of the cycle)
- The player **holds [E]** to insert the garden rake and accumulate grain
  - Quick tap (~0.15s) = ~2 lbs
  - Medium hold (~0.6s) = ~6 lbs
  - Full hold (~1.5s) = ~12-14 lbs (auto-retracts at 1.8s)
- **Release [E]** pulls the rake out with whatever grain was gathered
- **If the mash tun rake sweeps past while the garden rake is inside → STUCK!**
- When stuck, the player must **mash [E] repeatedly** (8 times) to wiggle the rake free
- After freeing, player can continue raking

### Passive Grain
- While the mash tun rakes are running, they push grain past the open man way
- Each rake rotation, ~2 lbs of grain passively falls into the container
- This means raking is faster, but the job will eventually finish even passively (slowly)

### Timing Design
- **Quick tap between passes:** Safe, but only ~2 lbs per pull
- **Long hold for big haul:** Risky — the longer you hold, the more chance the rakes catch you
- The safe window is ~2.5 seconds per cycle. A full 1.8s hold is tight.
- Cooldown between pulls is 0.25 seconds

### Phase 3: Container Management
When the current container fills up, the player must swap it:

| Container | Capacity | Notes |
|-----------|----------|-------|
| 55 Gal Drum (cut top) | 105 lbs | 4 per pallet, need forklift/pallet jack to move pallet |
| 275 Gal Tote (cut top) | 525 lbs | Single unit on pallet, forklift/pallet jack |
| Self-Dumping Hopper | 4,000 lbs | Can hold multiple batches, forklift only |

- **Drums:** When 4 drums fill a pallet, the whole pallet must be swapped
- All containers require a **forklift** or **pallet jack** to move
- The container type is auto-detected from the player's placed floor items

---

## UI Layout (Code-Built)

The minigame builds its UI in code (no .tscn needed). Layout:

```
┌─────────────────────────────────────┐
│           GRAIN OUT                  │
│   Man way OPEN — rake the grain out! │
│                                      │
│  Mash Tun: [████████░░░] 45/120 lbs │
│  Container: [██░░░░░░░] 35/105 lbs  │
│        55 Gal Drum (1/4 on pallet)  │
│                                      │
│  ──── Mash Tun Rakes ────           │
│  [████████░░░░░░░░░░░░] ← cycle bar │
│  !! DANGER — Rake at man way !!     │
│  Rakes: RUNNING                      │
│                                      │
│  Hold [E] to pull — longer = more!   │
│  STUCK? Mash [E] to free! [||||....] │
│                                      │
│  [Hold [E] to Rake] [Turn Off Rakes]│
│              [Cancel]                │
└─────────────────────────────────────┘
```

---

## Integration Points

### Triggered By
`vessel_interaction.gd` → `_get_available_actions()` → when vessel has `SPENT_GRAIN` and brewhouse is ≤ 15 BBL

### On Completion
- `grain_out_complete` signal fires with result dictionary
- `vessel_interaction.gd` calls `vessel.clear_contents()` and `bm.clear_vessel()`
- Mash tun is now empty and ready for the next brew

### Container Detection
`_detect_grain_container()` in `vessel_interaction.gd` checks the player's inventory/placed items:
1. Self-Dumping Hopper (best — 4000 lbs)
2. 275 Gal Tote (mid — 525 lbs)
3. 55 Gal Drums (default — 105 lbs each, 4 per pallet)

### Floor Items
Three new items in `floor_items_database.gd` under LOGISTICS category:
- `drum_55gal` — 55 Gal Drum (cut top)
- `tote_275gal` — 275 Gal Tote (cut top)
- `hopper_self_dump` — Self-Dumping Hopper

---

## Spent Grain Weight Calculation

Spent grain weighs approximately **1.5x the dry grain weight** (due to absorbed water).

Example for a 5 BBL brew with 100 lbs dry grain:
- Spent grain = 100 × 1.5 = **150 lbs**
- Using 55 gal drums (105 lbs each): needs 2 drums
- Using 275 gal tote (525 lbs): less than half full
- Using hopper (4000 lbs): barely anything

---

## Constants (Tuning Reference)

| Constant | Value | Purpose |
|----------|-------|---------|
| `GRAIN_PER_SECOND` | 8.0 | Lbs/sec while holding E |
| `MIN_PULL_LBS` | 1.5 | Minimum grain from quickest tap |
| `MAX_PULL_LBS` | 14.0 | Cap from longest hold |
| `MAX_HOLD_SECONDS` | 1.8 | Auto-retract after this long |
| `PASSIVE_GRAIN_PER_CYCLE` | 2.0 | Grain that falls out per rake pass |
| `RAKE_CYCLE_SECONDS` | 3.2 | Full rotation of mash tun rakes |
| `DANGER_WINDOW_FRACTION` | 0.22 | Fraction of cycle that's dangerous |
| `PULL_COOLDOWN` | 0.25 | Delay between pulls (seconds) |
| `STUCK_MASH_COUNT` | 8 | E presses needed to free a stuck rake |

### Timing Math
- Safe window = (1.0 - 0.22) × 3.2 = **2.5 seconds** safe
- Quick tap (~0.15s) = ~2 lbs — very safe, easy to fit many in the window
- Medium hold (~0.6s) = ~6 lbs — comfortable, 2 mediums per window is doable
- Full hold (~1.5s) = ~12+ lbs — tight! Barely fits in the safe window
- Max hold (1.8s) auto-retracts — nearly guaranteed to get stuck if timed wrong
- The danger zone is centered at cycle position 0.5

---

## Scoring

The result dictionary includes:
- `stuck_count` — how many times the garden rake got stuck
- `containers_used` — total containers filled
- `container_type` — which container was used
- `total_grain_lbs` — total grain removed

Grade display:
- 0 stuck = "Clean run — no stuck rakes!" (green)
- 1-2 stuck = "Good job" (yellow)
- 3+ stuck = "Rough going" (orange/red)

---

## For Larger Brewhouses (50+ BBL)

Larger systems use an automated grain-out auger. In `vessel_interaction.gd`, brewhouses > 15 BBL get a simple "Grain Out (Auger)" button that clears the vessel instantly. The mini-game is only for the hands-on small brewery experience.

---

## Future Enhancements

- [ ] Visual scene with animated mash tun rakes and garden rake sprite
- [ ] Forklift/pallet jack interaction to physically move containers
- [ ] Spent grain selling/disposal mechanic (farmer pickup, compost, animal feed)
- [ ] Grain-out auger mini-game for medium brewhouses (50 BBL)
- [ ] XP rewards for clean grain-out runs (Brewing XP)
