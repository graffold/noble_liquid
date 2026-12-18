# Road Visibility Bot

How much of the road / lot surface actually shows (the rest is lost to z-fighting with the ground).
Targets: chase 99.5%, far 99.0%, mid 99.0%, aerial 98.0%. 416 camera views.

| | settings + visibility |
|---|---|
| before | near 0.50 far 4000 drop 0.01 decal 0.00 road 0.06 -> chase 100.00% far 100.00% mid 100.00% aerial 99.88% OK |
| after | near 0.50 far 4000 drop 0.01 decal 0.00 road 0.06 -> chase 100.00% far 100.00% mid 100.00% aerial 99.88% OK |

**Result: PASS — roads stay visible**

## Worst views before

- 97.1%  aerial  road (-17, -429)
- 98.2%  aerial  road (195, -365)
- 100.0%  aerial  road (-103, -173)
- 100.0%  aerial  road (-86, -219)
- 100.0%  aerial  road (-164, 425)
- 100.0%  aerial  lot (479, 105)

## Worst views after

- 97.1%  aerial  road (-17, -429)
- 98.2%  aerial  road (195, -365)
- 100.0%  aerial  road (-103, -173)
- 100.0%  aerial  road (-86, -219)
- 100.0%  aerial  road (-164, 425)
- 100.0%  aerial  lot (479, 105)

## Every setting tried

- near 0.50 far 4000 drop 0.01 decal 0.00 road 0.06 -> chase 100.00% far 100.00% mid 100.00% aerial 99.88% OK

Worst-view images (green = ground, magenta = road that shows): bot_reports/road_vis/before_*.png, after_*.png