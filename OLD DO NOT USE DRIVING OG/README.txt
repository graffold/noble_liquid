OLD DO NOT USE DRIVING OG
=========================
Frozen copies of the ORIGINAL driving model (before the 2026-09-30 realistic
0-60 / weight-placement / per-drivetrain drift rework).

  delivery_vehicle.OLD_DO_NOT_USE_DRIVING_OG.gd  -> was scripts/logistics/delivery_vehicle.gd
  delivery_van_3d.OLD_DO_NOT_USE_DRIVING_OG.gd   -> was scripts/logistics/delivery_van_3d.gd

The .gdignore in this folder keeps Godot from loading these (they reuse the
same class_names). Do not edit them.

To go back to the OG driving you do NOT need these files: flip
  const USE_OLD_DRIVING_OG := false   ->  true
at the top of scripts/logistics/delivery_vehicle.gd. These copies are only a
last-resort restore (copy them back over the live files and rename to .gd).
