# Liquid Bliss — MC Low-Poly-3D → Sprite Pipeline

Reference style: painterly **low-poly / faceted** (green rolled-sleeve shirt, brown apron with
hop pins, mustachioed brewer). The faceted look is produced by **flat-shaded low-poly 3D**, then
**rendered to 2D sprite sheets** — this is the only way to keep the facets consistent across 8
directions and every animation frame.

Tooling: **Blender** (model + rig + render) → PNG frames → Godot `SpriteFrames` on an
`AnimatedSprite2D`.

---

## 0. Character display size
The placeholder MC is 28×56 px. This style does **not** survive at 56 px tall. Target an in-game
display height of **~96–128 px**. Render on a generous canvas (e.g. 512×512, character ~400 px),
then scale the `AnimatedSprite2D` down in Godot. Re-check world scale / camera zoom once real art
lands.

## 1. Camera & projection
- **Orthographic** (no perspective distortion — sizes must match across turns).
- **Elevation ≈ 55°** from the ground (Stardew-ish ¾ view, not pure overhead).
- Camera **fixed**. Rotate the **model**, not the camera, so the light rig hits every direction
  identically.

## 2. 8 directions (author 5, mirror 3)
Yaw the model in 45° steps. Only render **S, SE, E, NE, N**; flip horizontally for SW, W, NW.

| Dir | Yaw | Source        |
|-----|-----|---------------|
| S   | 0°  | render        |
| SE  | 45° | render        |
| E   | 90° | render        |
| NE  | 135°| render        |
| N   | 180°| render        |
| SW  | —   | mirror SE     |
| W   | —   | mirror E      |
| NW  | —   | mirror NE     |

The runtime maps `PlayerMover.last_facing` (a Vector2) → one of 8 buckets, picks the base row, and
sets `flip_h` for the west-facing three. See `scripts/player/player_animator.gd`.

## 3. Blender setup
- **Model:** low-poly, triangulated, deliberately chunky planes.
- **Materials:** `Shade Flat` (this *is* the faceting) + a posterized/toon color ramp (~3–4 steps).
- **Lighting:** one warm key + one cool fill, **fixed**. Because only the model rotates, shading
  stays consistent across all 8 directions.
- **Background:** transparent (render RGBA PNG).
- **Rig:** animate once; the 8 directions come from camera yaw, not re-animation.

## 4. Animation set & frame budget
Carried items (keg / case / hose / jack) are **separate sprites** — MC frames are *posture only*
(empty hands shaped to hold the prop). Do not model props into the MC.

| Animation                    | Frames | Type      | Priority |
|------------------------------|--------|-----------|----------|
| idle                         | 4      | loop      | 1        |
| walk                         | 8      | loop      | 1        |
| run                          | 8      | loop      | 1        |
| carry_keg idle + walk        | 4 + 8  | loop      | 2        |
| drag_hose idle + walk        | 4 + 8  | loop      | 2        |
| pallet_jack idle + walk      | 4 + 8  | loop      | 2        |
| carry_case idle + walk       | 4 + 8  | loop      | 2        |
| interact / pick-up-set-down  | 4–6    | one-shot  | 3        |
| station: mash, grain-out, clean, water, mine, chop, glassblow | 4–8 ea | loop/one-shot | 3–4 |
| sleep, celebrate             | 2–6    | one-shot  | 4        |

Station actions usually only need 1–4 directions (player faces a fixed station).

## 5. Batch render (Blender Python)
```
for anim in animations:
    set_action(anim)
    for yaw in [0, 45, 90, 135, 180]:          # 5 unique
        model.rotation_z = radians(yaw)
        for f in range(anim.length):
            scene.frame_set(f)
            render -> f"mc_{anim}_{dir(yaw)}_{f:02}.png"
```
Naming: `mc_<anim>_<dir>_<frame>.png` (dir ∈ s, se, e, ne, n), e.g. `mc_walk_e_03.png`.

## 6. Post
- Downsample 512 → display size with a quality filter.
- Optional uniform canvas-grain overlay (same texture/position every frame — no crawl).
- Trim to a uniform per-direction frame box so the sprite doesn't jitter.

## 7. Packing into Godot
- Replace `World/Player/Visual` (`ColorRect`) with an **`AnimatedSprite2D` named `Visual`** carrying
  `scripts/player/player_animator.gd`.
- Build a `SpriteFrames` resource with one animation per **state × base-direction**, named
  `<state>_<dir>` where dir ∈ {s, se, e, ne, n}. West dirs reuse east frames via `flip_h`.
  - Plain locomotion: `idle_s`, `walk_e`, `run_n`, …
  - Encumbered: `carry_keg_walk_s`, `drag_hose_idle_e`, `pallet_jack_walk_n`, `carry_case_idle_se`, …
  - Forklift (seated pose, no walk/idle split): `forklift_s`, `forklift_e`, …
- Import: texture filter **nearest** (try first for crisp facets), mipmaps off.
- Add a soft blob-shadow sprite under the MC for grounding.

The animator **no-ops safely** until these animations exist, so the code can ship before the art.

## 8. Carried-item anchors (separate-prop bookkeeping)
Each carryable prop needs, per direction:
- an **anchor offset** (hand/hip position) — read it off a marker empty rendered at the hand, and
- a **z-flip** (prop behind body facing N, in front facing S).

`player_animator.gd` exposes `facing_to_dir(v)` so the keg/case anchor lookup can reuse the exact
same 8-way bucketing. The `player_controller.gd` single hardcoded keg offset (`Vector2(18,-10)`)
becomes an 8-entry lookup — TODO, next step after grey-box frames exist.

## 9. Milestones
1. **Grey-box:** blocky rig, render `walk` ×8, wire the animator. Proves the pipeline.
2. **Style pass:** materials/palette/lighting; re-render (no re-rig).
3. **Carry states + anchors.**
4. **Station actions, sleep, celebrate.**
