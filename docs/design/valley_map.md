# The valley: where everything is

![The valley map](valley_map.png)

The reference for where each place sits when we build a new borough, road or sign.
Forest and farmyard are drawn at one scale from the game's own data; the boroughs
are schematic (not to scale).

## Rules

1. The brewery is on a farm in Maple Meadows. The forest is north-east, the mountain and cave are east.
2. The Heights is the city, in the middle. Clonewood is its suburb, on the outer side.
3. The forest fills the north-east corner, not the middle. Its walkable part is a rectangle in the game; the map draws the wild woods round it too.
4. Every borough has a forest trail, leaving on that borough's side. The exits live in `scripts/forest/trail_state.gd`.
5. Only Clonewood is far from the brewery.

## Fixed, and free to change

The map says where things go, not the exact streets. Those change as each borough is built.

**Fixed** (agree on it together before moving any of these):

- which side of the valley each borough is on, and its neighbours
- the forest, the mountain, the lake and the brewery
- which side of the forest each trail leaves from

**Free to change:**

- every street inside a borough
- the exact path of the connecting roads (Ridge, Lake, City and Harbor Road, Broad Street)
- where a rival brewery sits inside its borough

**When you build or change a borough:**

- Start with where its roads enter and leave, and line those up with this map.
- The Heights' streets come from `assets/heights2/heights2.json`, and Crystal Oasis' from
  `WAYPOINTS` in `scripts/logistics/crystal_oasis.gd`. The other three have no streets in
  the game yet: hook theirs up in `tools/valley_map.py` when they do.
- Every borough's planned streets, shortcuts, jumps and landmarks are in `data/boroughs.json`, in metres. Build from those.
  A jump's `from` and `to` are ramp spots, the same as `ramps` in `heights2.json`, so `_build_ramps()` in `heights2.gd` can build them.
  `python tools/borough_maps.py` draws them for the game's Town Map; run it after any change there.
- The connecting roads are placed by hand (`ROADS` in the same file). If a borough's
  entrance moves, move its road too.
- Redraw the map in the same pull request (see "Changing it"). The Python tests fail
  until you do, so the map can't go out of date.

## Each place

| Place | Leaves the forest | What it is | Why it goes there |
|---|---|---|---|
| Maple Meadows | west, Farm trail | farms, fairgrounds, saisons | flat, open land; home |
| Vista Point | north, Ridge trail | quiet, artisans, strong and wild beer | the National ridge; Wren's coolship needs ridge air |
| The Heights | south, Bluff singletrack | college, bars, brewery row, hoppy beer | the middle of everything |
| Clonewood | south, Old rail trail | same-again houses, factories (the old macro brewery too), lager | past the city, on the freight line |
| Crystal Oasis | south, Lakeshore promenade | money, sours, fine dining | the lake: harbour south, country club on the high north side |

## Driving from the brewery

- Ridge Road: north to Vista Point.
- Lake Road: south-east to Crystal Oasis.
- City Road: off Lake Road, round the mountain's foot into The Heights. Broad Street carries on to Clonewood.
- Harbor Road: The Heights to Crystal Oasis, so those two make a loop.

## New on this map (not in the game yet)

The road names, Mill Creek's path after it leaves the forest, the woods past the walkable part, the freight line, the lake's
shape, and the exact spot of each rival brewery (Neon Bee and Single Cell Sharks use their
real Heights 2.0 positions).

## Changing it

Edit the layout at the top of `tools/valley_map.py`. Each borough is given a rough
heart there; the script grows it outward until it meets a neighbour, the woods, the
mountain or the lake, so borders shape themselves. The mountains, hills and groves
round the outside are scenery. Then run
`python tools/valley_map.py --png`. `tests/test_valley_map.py` checks the rules above.
