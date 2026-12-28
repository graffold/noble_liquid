# The valley: where everything is

![The valley map](valley_map.png)

The reference for where each place sits when we build a new borough, road or sign.
Forest and farmyard are drawn at one scale from the game's own data; the boroughs
are schematic (not to scale).

## Rules

1. The brewery is on a farm in Maple Meadows. The forest is north-east, the mountain and cave are east.
2. A forest trail comes out where its borough is. The exits live in `scripts/forest/trail_state.gd`.
3. The Heights is the city, in the middle of the other boroughs. Clonewood is its suburb, on the outer side.
4. The forest is the shared middle: a trail runs from it to all five boroughs.

## Each place

| Place | Leaves the forest | What it is | Why it goes there |
|---|---|---|---|
| Maple Meadows | west, Farm trail | farms, fairgrounds, saisons | flat, open land; home |
| Vista Point | north, Ridge trail | quiet, artisans, strong and wild beer | the National ridge; Wren's coolship needs ridge air |
| The Heights | east, Bluff singletrack | college, bars, brewery row, hoppy beer | beside the forest's "Bluff and crag" corner |
| Clonewood | east, Old rail trail | same-again houses, factories, lager | past the city, on the freight line |
| Crystal Oasis | south, Lakeshore promenade | money, sours, fine dining | the lake: harbour south, country club on the high north side |
| Riverfront Commons | none | the old macro brewery | on the river between the city and the lake; not a sixth borough |

## Driving from the brewery

Two roads make a loop round the forest: Lake Road + Valley Road (south), and
Ridge Road + Skyline Road (north). They meet in The Heights. Nearest to farthest:
Maple Meadows, Crystal Oasis, Vista Point, The Heights, Clonewood.

## New on this map (not in the game yet)

The road names, the river's path after it leaves the forest, the freight line, the lake's
shape, and the exact spot of each rival brewery (Neon Bee and Single Cell Sharks use their
real Heights 2.0 positions).

## Changing it

Edit the layout at the top of `tools/valley_map.py`, then run
`python tools/valley_map.py --png`. `tests/test_valley_map.py` checks the rules above.
