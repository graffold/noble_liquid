# Taproom Gameplay Setup

## What's New

The full pour-and-serve gameplay loop is now wired up:

1. **Customers walk in** through the door, sit at bar stools, and show a speech bubble for what beer they want
2. **Player pours** by standing near a tap handle and holding **[E]** — tilt with **← →** to control foam
3. **Player delivers** by walking to the waiting customer and pressing **[E]** — the nearest staged pint is delivered automatically
4. **Money flows**: pint price ($7) + tip (based on satisfaction) → EconomyManager

---

## One-Time Godot Setup

### 1. Add OrderManager as an Autoload

Go to **Project → Project Settings → Autoload**, click the folder icon and select:
```
res://scripts/taproom/order_manager.gd
```
Set the name to `OrderManager`. Click **Add**.

> If you skip this, `taproom_scene.gd` will add it dynamically when the scene loads — so it still works, but autoload is cleaner.

### 2. Wire GameManager to Load taproom.tscn

In `game_manager.gd`, make sure `enter_taproom()` does:
```gdscript
func enter_taproom() -> void:
    current_state = GameState.TAPROOM
    get_tree().change_scene_to_file("res://scenes/taproom.tscn")
```

### 3. Fix tap handle InteractZone direction

The tap handles in `tap_handle.tscn` have their `InteractZone` at `position = Vector2(0, 32)` (south of handle). In the taproom the player is **north** of the bar. Change the InteractZone to:
```
position = Vector2(0, -32)
```
This puts the interact zone on the player's side of the bar.

### 4. Add TapSlot nodes to the "tap_slot" group

Open `tap_handle.tscn`. Select the `TapSlot` node. In the Node panel → Groups tab, add it to the group: `tap_slot`

---

## Gameplay Flow (how it all connects)

```
GameManager.enter_taproom()
    → Loads taproom.tscn
    → taproom_scene.gd._ready()
        → OrderManager added to /root
        → CustomerSpawner.register_seats(seats, spawn_pos, exit_pos)
        → CustomerSpawner.on_taproom_opened()
            → Calculates session target (based on reputation, flagships, etc.)
            → Starts spawn timer

CustomerSpawner._process()
    → Spawns CustomerBase instance at SpawnPoint
    → Calls customer.setup(type, borough)
    → Calls customer.set_seat(seat_pos, exit_pos)

CustomerBase._process() [WALKING_IN state]
    → Walks toward seat_pos at 55 px/sec

CustomerBase._arrive_at_seat() [→ WAITING state]
    → Picks preferred beer style from home borough
    → Shows speech bubble: "🍺 Hazy IPA?"
    → Calls OrderManager.add_order(self, beer_style)
    → HUD updates with new order ticket

Player stands at tap, holds [E]
    → TapHandle._start_pour()  →  _process fills poured_oz
    → Player releases [E]
    → TapHandle._finish_pour() → scores pour ("perfect"/"underpour"/"overpour"/"flat")
    → TapHandle._stage_pre_pour() → calls OrderManager.stage_pint(name, style, quality)
    → HUD shows "Pints on bar: 1"
    → HUD ServeHint shows "Press [E] to serve!" if player is near a waiting customer

Player walks to customer, presses [E]
    → CustomerBase._input() → OrderManager.try_deliver_to(self)
    → OrderManager._best_pint_for(style) → matches pint to order
    → CustomerBase.receive_pint(style, glass_correct, quality)
        → Updates satisfaction (borough match, glass, pour quality)
        → Starts drink timer (15–45s based on satisfaction)
        → Considers to-go purchase
    → EconomyManager.add_money($7 + tip)
    → HUD updates

CustomerBase drink timer expires [→ LEAVING state]
    → Walks toward ExitPoint at 55 px/sec
    → Reaches exit → queue_free()
    → CustomerSpawner._on_customer_left() → seat freed for next customer
```

---

## Tuning Variables

| Variable | File | Default | Effect |
|---|---|---|---|
| `PINT_PRICE` | order_manager.gd | $7.00 | Base price per pint |
| `BASE_CUSTOMERS_4H` | customer_spawner.gd | 62 | Max customers per full session |
| `FIRST_REGULAR_MAX_SEC` | customer_spawner.gd | 600s | First regular within 10 min |
| `WALK_SPEED` | customer_base.gd | 55 px/s | Customer walk speed |
| `BASE_PATIENCE` | customer_base.gd | 90–420s | How long each type waits |
| `DELIVERY_RADIUS` | order_manager.gd | 80 px | How close to press [E] |
| Camera zoom | taproom.tscn Player/Camera | 2× | Zoom level in taproom |

---

## What's Still To Build

- **Keg connection**: Player carries a keg from storage, drops it under a tap handle → TapSlot detects it → beer connects
- **To-go cooler**: Visual + restocking UI for 6-packs/cases
- **Tables + chairs**: Players can seat walk-in guests at tables (via TaproomFurnitureManager)
- **Glass selection**: Right glass type bonus (mug, pint, tulip, snifter)
- **Daily close**: Returning to brewery (LeaveSign → confirm → change_scene back to main.tscn)
