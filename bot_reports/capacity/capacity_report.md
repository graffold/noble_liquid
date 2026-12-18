# Capacity Bot report

Generated 2026-11-24T12:29:25 by `tools/capacity_bot.gd`.

**Assumptions** (no hard rule in the game yet): brewhouse turns/day = vessel count; FV cycle 11 days (10-day ale + 1 day CIP); BBT cycle 2 days; packaging runs 8 h/day on both lines; an FV is filled with whole same-day batches to >= 80 %; horizontals stack to the 20 ft ceiling. Placement uses the game's own VesselMoveManager rule + a walk-access rule (every tank / brewhouse / line reachable, BBT keg zones clear).

## Stage A — no expansion

| Brewhouse | Best FV | FVs | BBTs | BH | FV | BBT | Pack | **Capacity bbl/day** | bbl/week | Limit |
|---|---|---|---|---|---|---|---|---|---|---|
| 5 BBL | normal 5 (x1) | 22 | 4 x 5 | 10 | 10 | 10 | 64 | **10** | 70 | brewhouse |
| 15 BBL | normal 30 (x1) | 11 | 2 x 30 | 30 | 30 | 30 | 64 | **30** | 210 | brewhouse |
| 30 BBL | normal 100 (x1) | 11 | 2 x 100 | 90 | 90 | 90 | 110 | **90** | 630 | brewhouse |
| 50 BBL | normal 100 (x1) | 13 | 3 x 100 | 200 | 118 | 150 | 110 | **110** | 772 | packaging (lines below top tier) |
| 100 BBL | normal 250 (x1) | 7 | 2 x 250 | 400 | 127 | 200 | 110 | **110** | 772 | packaging (lines below top tier) |
| 250 BBL | normal 250 (x1) | 5 | 1 x 250 | 1250 | 114 | 125 | 110 | **110** | 772 | packaging (lines below top tier) |

### 5 BBL brewhouse  ![](A_005bbl.png)
- moved fixtures out of the way: WaterStation
- packaging lines capped at tier 0 (6-Head Bottling Monoblock / 4-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 5 (fill 5, x1) + BBT 5 | 10.0 | brewhouse |
| stubby 5 (fill 5, x1) + BBT 5 | 10.0 | brewhouse |
| horizontal 5 (fill 5, x5) + BBT 5 | 10.0 | brewhouse |

### 15 BBL brewhouse  ![](A_015bbl.png)
- moved fixtures out of the way: WaterStation
- packaging lines capped at tier 0 (6-Head Bottling Monoblock / 4-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 15 (fill 15, x1) + BBT 15 | 30.0 | brewhouse |
| normal 30 (fill 30, x1) + BBT 30 | 30.0 | brewhouse |
| stubby 15 (fill 15, x1) + BBT 15 | 30.0 | brewhouse |
| stubby 30 (fill 30, x1) + BBT 30 | 30.0 | brewhouse |
| horizontal 15 (fill 15, x4) + BBT 15 | 30.0 | brewhouse |
| horizontal 30 (fill 30, x4) + BBT 30 | 30.0 | brewhouse |

### 30 BBL brewhouse  ![](A_030bbl.png)
- moved fixtures out of the way: WaterStation, HeatExchanger
- packaging lines capped at tier 1 (12-Head Bottling Line / 6-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 30 (fill 30, x1) + BBT 30 | 68.2 | fermentors (floor space) |
| normal 100 (fill 90, x1) + BBT 100 | 90.0 | brewhouse |
| stubby 30 (fill 30, x1) + BBT 30 | 73.6 | fermentors (floor space) |
| stubby 100 (fill 90, x1) + BBT 100 | 90.0 | brewhouse |
| horizontal 30 (fill 30, x4) + BBT 30 | 90.0 | brewhouse |
| horizontal 60 (fill 60, x3) + BBT 100 | 90.0 | brewhouse |

### 50 BBL brewhouse  ![](A_050bbl.png)
- moved fixtures out of the way: WaterStation
- packaging lines capped at tier 1 (12-Head Bottling Line / 6-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 50 (fill 50, x1) + BBT 50 | 22.7 | fermentors (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 27.3 | fermentors (floor space) |
| stubby 50 (fill 50, x1) + BBT 50 | 27.3 | fermentors (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 36.4 | fermentors (floor space) |
| horizontal 60 (fill 50, x3) + BBT 50 | 54.5 | fermentors (floor space) |
| horizontal 120 (fill 100, x3) + BBT 100 | 0.0 | bright tanks (floor space) |
| normal 50 (fill 50, x1) + BBT 50 | 22.7 | fermentors (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 27.3 | fermentors (floor space) |
| stubby 50 (fill 50, x1) + BBT 50 | 27.3 | fermentors (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 36.4 | fermentors (floor space) |
| horizontal 60 (fill 50, x3) + BBT 50 | 40.9 | fermentors (floor space) |
| horizontal 120 (fill 100, x3) + BBT 100 | 0.0 | bright tanks (floor space) |
| normal 50 (fill 50, x1) + BBT 50 | 90.9 | fermentors (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 110.3 | packaging (lines below top tier) |
| stubby 50 (fill 50, x1) + BBT 50 | 100.0 | bright tanks (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 110.3 | packaging (lines below top tier) |
| horizontal 60 (fill 50, x3) + BBT 50 | 110.3 | packaging (lines below top tier) |
| horizontal 120 (fill 100, x3) + BBT 100 | 110.3 | packaging (lines below top tier) |

### 100 BBL brewhouse  ![](A_100bbl.png)
- moved fixtures out of the way: WaterStation, HeatExchanger, GrainScale
- packaging lines capped at tier 1 (12-Head Bottling Line / 6-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| horizontal 120 (fill 100, x3) + BBT 100 | 0.0 | bright tanks (floor space) |
| horizontal 240 (fill 200, x2) + BBT 250 | 0.0 | fermentors (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| horizontal 120 (fill 100, x3) + BBT 100 | 0.0 | bright tanks (floor space) |
| horizontal 240 (fill 200, x2) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 100 (fill 100, x1) + BBT 100 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 200, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| horizontal 120 (fill 100, x3) + BBT 100 | 0.0 | bright tanks (floor space) |
| horizontal 240 (fill 200, x2) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 100 (fill 100, x1) + BBT 100 | 110.3 | packaging (lines below top tier) |
| normal 250 (fill 200, x1) + BBT 250 | 110.3 | packaging (lines below top tier) |
| stubby 100 (fill 100, x1) + BBT 100 | 110.3 | packaging (lines below top tier) |
| stubby 250 (fill 200, x1) + BBT 250 | 110.3 | packaging (lines below top tier) |
| horizontal 120 (fill 100, x3) + BBT 100 | 110.3 | packaging (lines below top tier) |
| horizontal 240 (fill 200, x2) + BBT 250 | 110.3 | packaging (lines below top tier) |

### 250 BBL brewhouse  ![](A_250bbl.png)
- moved fixtures out of the way: WaterStation, HeatExchanger, GrainScale
- packaging lines capped at tier 1 (12-Head Bottling Line / 6-Head Can Line)

| FV option | capacity bbl/day | limit |
|---|---|---|
| normal 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| stubby 250 (fill 250, x1) + BBT 250 | 0.0 | bright tanks (floor space) |
| normal 250 (fill 250, x1) + BBT 250 | 110.3 | packaging (lines below top tier) |
| stubby 250 (fill 250, x1) + BBT 250 | 110.3 | packaging (lines below top tier) |

## Stage B — brewery over the whole property

Every yard + farm square the game lets the brewery claim (SiteGrid.can_claim_square), leaving only the bus stop free, so the front door ends up inside the brewery (the game has no rule for entrances yet). ![](B_max_footprint_outside.png)

- 626 squares, build cost about $237880
- Outdoor things the brewery now sits on: Paved, BusStopLbl, SiloYard, Farm, Parking, LoadingDock, MaltHouse, Pelletizer, Forest, Nursery, DeliveryVan

| Brewhouse | Expansion needed | Squares | Capacity bbl/day | bbl/week | Limit | Shot |
|---|---|---|---|---|---|---|
| 5 BBL | none | 0 | 10 | 70 | brewhouse | A_005bbl.png |
| 15 BBL | none | 0 | 30 | 210 | brewhouse | A_015bbl.png |
| 30 BBL | none | 0 | 90 | 630 | brewhouse | A_030bbl.png |
| 50 BBL | whole property, 3 packaging lines | 626 | 200 | 1400 | brewhouse | B_050bbl_max_footprint.png |
| 100 BBL | whole property, 3 packaging lines | 626 | 400 | 2800 | brewhouse | B_100bbl_max_footprint.png |
| 250 BBL | whole property, 3 packaging lines | 626 | 1248 | 8739 | packaging | B_250bbl_max_footprint.png |

## Stage C — outdoor tank farm, packaging lines under the roof tanks

Both lines at the top tier the brewhouse allows, moved into the tank-farm cellar (cones hang overhead, no collision). The game cannot move a line into the cellar yet; this stage models that rule. Run twice: on the Stage B expanded brewery, and on the ORIGINAL floor (expansion un-claimed) where the farm tanks replace the expansion.

| Brewhouse | Brewery floor | Cellar modules (for lines) | Farm FVs | Farm BBTs | Indoor FVs / BBTs | FV | BBT | Pack | **Capacity bbl/day** | bbl/week | Limit | Shots |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 100 BBL | original | 6 (6) | 4 x 250 | 1 x 250 | 18 / 3 | 400 | 400 | 392 | **392** | 2744 | packaging (top-tier lines) | C_100bbl_original_brewery.png, C_100bbl_original_cellar.png |
| 250 BBL | original | 9 (9) | 6 x 1000 | 1 x 1000 | 13 / 3 | 841 | 875 | 813 | **813** | 5690 | packaging (top-tier lines) | C_250bbl_original_brewery.png, C_250bbl_original_cellar.png |

## Bugs found
- **expansion_epoxy**: Expansion squares bought with EPOXY floor never count as epoxy for tanks: VesselMoveManager._footprint_on_epoxy reads SiteGrid.ifloor_is_epoxy, which only knows cells inside the original room (set_ifloor_surface rejects anything outside). 22 squares were rejected by the tank epoxy check (tanks cannot stand there).

## Placement rejects (game rule, first facing)
- off floor: 371502
- overlaps 'FV901' (group) rect [P: 62
- overlaps 'FV904' (group) rect [P: 211
- overlaps 'FV905' (group) rect [P: 494
- overlaps 'FV906' (group) rect [P: 364
- overlaps 'FV907' (group) rect [P: 190
- overlaps 'BBT902' (group) rect [P: 103
- overlaps 'HeatExchanger' (group) rect [P: 17848
- overlaps 'GrainScale' (group) rect [P: 9571
- overlaps 'FV909' (group) rect [P: 112
- overlaps 'WaterStation' (group) rect [P: 10417
- overlaps 'FV910' (group) rect [P: 168
- overlaps 'FV911' (group) rect [P: 74
- overlaps 'FV912' (group) rect [P: 54
- overlaps 'FV913' (group) rect [P: 77
- overlaps 'FV914' (group) rect [P: 32
- overlaps 'BBT908' (group) rect [P: 211
- overlaps 'FV916' (group) rect [P: 165
- overlaps 'FV917' (group) rect [P: 30
- overlaps 'FV918' (group) rect [P: 45
- overlaps 'BBT915' (group) rect [P: 42
- overlaps 'FV919' (group) rect [P: 15
- overlaps 'FV922' (group) rect [P: 18
- in cold box [P: 15416
- overlaps 'FV927' (group) rect [P: 100
- overlaps 'FV929' (group) rect [P: 36
- overlaps 'FV931' (group) rect [P: 32
- overlaps 'FV935' (group) rect [P: 83
- overlaps 'FV936' (group) rect [P: 167
- overlaps 'FV937' (group) rect [P: 52
- overlaps 'FV938' (group) rect [P: 108
- overlaps 'BBT934' (group) rect [P: 2
- overlaps 'FV940' (group) rect [P: 49
- overlaps 'FV942' (group) rect [P: 50
- overlaps 'FV943' (group) rect [P: 117
- overlaps 'FV944' (group) rect [P: 19
- overlaps 'FV945' (group) rect [P: 18
- overlaps 'FV946' (group) rect [P: 42
- overlaps 'FV948' (group) rect [P: 3
- overlaps 'BBT941' (group) rect [P: 42
- overlaps 'FV953' (group) rect [P: 1
- overlaps 'FV955' (group) rect [P: 1
- overlaps 'FV957' (group) rect [P: 1
- overlaps 'FV982' (group) rect [P: 62
- overlaps 'FV985' (group) rect [P: 211
- overlaps 'FV986' (group) rect [P: 494
- overlaps 'FV987' (group) rect [P: 364
- overlaps 'FV988' (group) rect [P: 190
- overlaps 'BBT983' (group) rect [P: 103
- overlaps 'FV990' (group) rect [P: 112
- overlaps 'FV991' (group) rect [P: 168
- overlaps 'FV992' (group) rect [P: 74
- overlaps 'FV993' (group) rect [P: 54
- overlaps 'FV994' (group) rect [P: 77
- overlaps 'FV995' (group) rect [P: 32
- overlaps 'BBT989' (group) rect [P: 211
- overlaps 'FV997' (group) rect [P: 165
- overlaps 'FV998' (group) rect [P: 30
- overlaps 'FV999' (group) rect [P: 45
- overlaps 'BBT996' (group) rect [P: 42
- overlaps 'FV1000' (group) rect [P: 15
- overlaps 'FV1003' (group) rect [P: 18
- overlaps '@StaticBody2D@879' (group) rect [P: 92
- overlaps 'BBT1009' (group) rect [P: 860
- overlaps 'FV1008' (group) rect [P: 272
- overlaps 'FV1010' (group) rect [P: 1833
- overlaps 'FV1011' (group) rect [P: 1615
- overlaps 'FV1012' (group) rect [P: 441
- overlaps 'FV1013' (group) rect [P: 567
- overlaps 'BBT1015' (group) rect [P: 379
- overlaps 'FV1014' (group) rect [P: 994
- overlaps 'FV1016' (group) rect [P: 124
- overlaps 'FV1017' (group) rect [P: 633
- overlaps 'FV1018' (group) rect [P: 70
- overlaps 'FV1019' (group) rect [P: 678
- overlaps 'FV1020' (group) rect [P: 236
- overlaps 'FV1021' (group) rect [P: 272
- overlaps 'FV1024' (group) rect [P: 488
- overlaps 'FV1023' (group) rect [P: 52
- overlaps 'CipPump' (group) rect [P: 6412
- overlaps 'BBT1022' (group) rect [P: 27
- overlaps 'FV1025' (group) rect [P: 73
- overlaps 'FV1026' (group) rect [P: 85
- overlaps 'BBT1028' (group) rect [P: 77
- overlaps 'FV1027' (group) rect [P: 90
- overlaps 'FV1029' (group) rect [P: 48
- overlaps 'DEFilter1' (group) rect [P: 7083
- overlaps 'FV1030' (group) rect [P: 60
- overlaps 'FV1031' (group) rect [P: 4
- overlaps 'BBT1035' (group) rect [P: 824
- overlaps 'FV1034' (group) rect [P: 971
- overlaps 'FV1036' (group) rect [P: 1644
- overlaps 'FV1037' (group) rect [P: 766
- overlaps '@StaticBody2D@877' (group) rect [P: 96
- overlaps 'FV1038' (group) rect [P: 126
- overlaps 'FV1039' (group) rect [P: 72
- overlaps 'BBT1041' (group) rect [P: 81
- overlaps 'FV1040' (group) rect [P: 52
- overlaps 'FV1042' (group) rect [P: 50
- overlaps 'FV1043' (group) rect [P: 50
- overlaps 'FV1044' (group) rect [P: 30
- overlaps 'FV1045' (group) rect [P: 40
- overlaps 'FV1047' (group) rect [P: 116
- overlaps 'FV1049' (group) rect [P: 171
- overlaps 'BBT1048' (group) rect [P: 71
- overlaps 'FV1050' (group) rect [P: 105
- overlaps 'FV1051' (group) rect [P: 180
- overlaps 'FV1052' (group) rect [P: 170
- overlaps 'BBT1054' (group) rect [P: 161
- overlaps 'FV1053' (group) rect [P: 300
- overlaps 'FV1055' (group) rect [P: 153
- overlaps 'FV1056' (group) rect [P: 75
- overlaps 'FV1058' (group) rect [P: 142
- overlaps 'FV1059' (group) rect [P: 100
- overlaps 'FV1060' (group) rect [P: 19
- overlaps 'FV1057' (group) rect [P: 42
- overlaps 'BBT1061' (group) rect [P: 78
- overlaps 'FV1062' (group) rect [P: 59
- overlaps 'FV1063' (group) rect [P: 218
- overlaps 'FV1064' (group) rect [P: 72
- overlaps 'FV1065' (group) rect [P: 35
- overlaps 'FV1066' (group) rect [P: 12
- overlaps 'FV1073' (group) rect [P: 200
- overlaps 'FV1075' (group) rect [P: 252
- overlaps 'BBT1074' (group) rect [P: 237
- overlaps 'FV1076' (group) rect [P: 76
- overlaps 'FV1077' (group) rect [P: 355
- overlaps 'FV1078' (group) rect [P: 92
- overlaps 'FV1079' (group) rect [P: 65
- overlaps 'FV1086' (group) rect [P: 1
- overlaps 'FV1088' (group) rect [P: 1
- overlaps 'BBT1087' (group) rect [P: 153
- overlaps 'BBT1089' (group) rect [P: 150
- overlaps 'FV1092' (group) rect [P: 3
- overlaps 'BBT1091' (group) rect [P: 2
- overlaps 'FV1114' (group) rect [P: 8
- overlaps 'BBT1115' (group) rect [P: 98
- overlaps 'FV1116' (group) rect [P: 130
- overlaps 'BBT1129' (group) rect [P: 824
- overlaps 'FV1128' (group) rect [P: 971
- overlaps 'FV1130' (group) rect [P: 1644
- overlaps 'FV1131' (group) rect [P: 766
- overlaps 'FV1132' (group) rect [P: 126
- overlaps 'FV1133' (group) rect [P: 72
- overlaps 'BBT1135' (group) rect [P: 81
- overlaps 'FV1134' (group) rect [P: 52
- overlaps 'FV1136' (group) rect [P: 50
- overlaps 'FV1137' (group) rect [P: 50
- overlaps 'FV1138' (group) rect [P: 30
- overlaps 'FV1139' (group) rect [P: 40
- overlaps 'BH_lauter_tun_1' (group) rect [P: 14274
- overlaps 'BH_boil_kettle_2' (group) rect [P: 8480
- overlaps 'BBT1142' (group) rect [P: 852
- overlaps 'FV1141' (group) rect [P: 1225
- overlaps 'FV1143' (group) rect [P: 4111
- overlaps 'FV1144' (group) rect [P: 1830
- overlaps 'BH_mash_tun_0' (group) rect [P: 2597
- overlaps 'FV1145' (group) rect [P: 1100
- overlaps 'BBT1148' (group) rect [P: 391
- overlaps 'FV1146' (group) rect [P: 696
- overlaps 'FV1147' (group) rect [P: 816
- overlaps 'FV1149' (group) rect [P: 1520
- overlaps 'FV1150' (group) rect [P: 1570
- overlaps 'FV1151' (group) rect [P: 511
- overlaps 'FV1152' (group) rect [P: 1378
- overlaps 'FV1153' (group) rect [P: 806
- overlaps 'FV1154' (group) rect [P: 1493
- overlaps 'BBT1155' (group) rect [P: 432
- overlaps 'FV1156' (group) rect [P: 132
- overlaps 'FV1157' (group) rect [P: 898
- overlaps 'FV1158' (group) rect [P: 956
- overlaps 'FV1159' (group) rect [P: 288
- overlaps 'FV1162' (group) rect [P: 564
- overlaps 'FV1163' (group) rect [P: 282
- overlaps 'FV1160' (group) rect [P: 165
- overlaps 'BBT1161' (group) rect [P: 15
- overlaps 'FV1164' (group) rect [P: 162
- overlaps 'FV1165' (group) rect [P: 288
- overlaps 'FV1166' (group) rect [P: 69
- overlaps 'FV1167' (group) rect [P: 6
- overlaps 'BBT1168' (group) rect [P: 52
- overlaps 'BBT1174' (group) rect [P: 1296
- overlaps 'FV1173' (group) rect [P: 1750
- overlaps 'FV1175' (group) rect [P: 541
- overlaps 'FV1176' (group) rect [P: 690
- overlaps 'FV1177' (group) rect [P: 993
- overlaps 'FV1178' (group) rect [P: 372
- overlaps 'FV1179' (group) rect [P: 429
- overlaps 'BBT1180' (group) rect [P: 364
- overlaps 'FV1181' (group) rect [P: 222
- overlaps 'FV1182' (group) rect [P: 45
- overlaps 'FV1183' (group) rect [P: 5
- overlaps 'SwingPanelA' (group) rect [P: 475
- overlaps 'FV1186' (group) rect [P: 140
- overlaps 'FV1188' (group) rect [P: 84
- overlaps 'FV1189' (group) rect [P: 29
- overlaps 'FV1190' (group) rect [P: 186
- overlaps 'FV1191' (group) rect [P: 243
- overlaps 'FV1192' (group) rect [P: 43
- overlaps 'BBT1193' (group) rect [P: 35
- overlaps 'FV1194' (group) rect [P: 48
- overlaps 'FV1195' (group) rect [P: 167
- overlaps 'FV1196' (group) rect [P: 229
- overlaps 'FV1197' (group) rect [P: 79
- overlaps 'FV1199' (group) rect [P: 121
- overlaps 'FV1198' (group) rect [P: 67
- overlaps 'FV1201' (group) rect [P: 103
- overlaps 'FV1202' (group) rect [P: 72
- overlaps 'FV1203' (group) rect [P: 226
- overlaps 'BBT1200' (group) rect [P: 121
- overlaps 'FV1204' (group) rect [P: 75
- overlaps 'FV1205' (group) rect [P: 56
- overlaps 'FV1207' (group) rect [P: 77
- overlaps 'FV1208' (group) rect [P: 244
- overlaps 'BBT1206' (group) rect [P: 100
- overlaps 'FV1209' (group) rect [P: 464
- overlaps 'FV1210' (group) rect [P: 153
- overlaps 'FV1212' (group) rect [P: 17
- overlaps 'BBT1213' (group) rect [P: 58
- overlaps 'FV1214' (group) rect [P: 322
- overlaps 'FV1220' (group) rect [P: 188
- overlaps 'FV1223' (group) rect [P: 137
- overlaps 'BBT1221' (group) rect [P: 35
- overlaps 'FV1224' (group) rect [P: 306
- overlaps 'FV1225' (group) rect [P: 139
- overlaps 'FV1226' (group) rect [P: 254
- overlaps 'FV1228' (group) rect [P: 266
- overlaps 'FV1229' (group) rect [P: 106
- overlaps 'FV1230' (group) rect [P: 102
- overlaps 'FV1233' (group) rect [P: 5
- overlaps 'BBT1234' (group) rect [P: 100
- overlaps 'FV1235' (group) rect [P: 164
- overlaps 'FV1237' (group) rect [P: 143
- overlaps 'FV1239' (group) rect [P: 5
- overlaps 'BBT1236' (group) rect [P: 35
- overlaps 'FV1240' (group) rect [P: 52
- overlaps 'BBT1238' (group) rect [P: 41
- overlaps 'FV1242' (group) rect [P: 10
- overlaps 'FV1244' (group) rect [P: 156
- overlaps 'BBT1241' (group) rect [P: 62
- overlaps 'BBT1243' (group) rect [P: 74
- overlaps 'FV1246' (group) rect [P: 5
- overlaps 'BBT1245' (group) rect [P: 1
- overlaps 'FV1277' (group) rect [P: 249
- overlaps 'BBT1276' (group) rect [P: 66
- overlaps 'BBT1278' (group) rect [P: 72
- overlaps 'FV1279' (group) rect [P: 396
- overlaps 'FV1280' (group) rect [P: 39
- overlaps 'BBT1297' (group) rect [P: 1296
- overlaps 'FV1296' (group) rect [P: 1750
- overlaps 'FV1298' (group) rect [P: 541
- overlaps 'FV1299' (group) rect [P: 690
- overlaps 'FV1300' (group) rect [P: 993
- overlaps 'FV1301' (group) rect [P: 372
- overlaps 'FV1302' (group) rect [P: 429
- overlaps 'BBT1303' (group) rect [P: 364
- overlaps 'FV1304' (group) rect [P: 222
- overlaps 'FV1305' (group) rect [P: 45
- overlaps 'FV1306' (group) rect [P: 5
- overlaps '@StaticBody2D@1690' (group) rect [P: 1024
- overlaps 'BBT1310' (group) rect [P: 32
- overlaps 'FV1309' (group) rect [P: 168
- overlaps 'FV1311' (group) rect [P: 424
- overlaps '@StaticBody2D@1692' (group) rect [P: 7300
- overlaps '@StaticBody2D@1694' (group) rect [P: 396
- overlaps 'BH_whirlpool_3' (group) rect [P: 2867
- overlaps 'FV1312' (group) rect [P: 190
- overlaps 'FV1313' (group) rect [P: 112
- overlaps 'FV1314' (group) rect [P: 16
- overlaps 'BBT1318' (group) rect [P: 234
- overlaps 'FV1319' (group) rect [P: 50
- overlaps 'FV1323' (group) rect [P: 438
- overlaps 'BBT1324' (group) rect [P: 430
- overlaps 'FV1327' (group) rect [P: 16
- overlaps 'FV1328' (group) rect [P: 8
- overlaps 'FV1333' (group) rect [P: 60
- overlaps 'FV1340' (group) rect [P: 144
- overlaps 'FV1342' (group) rect [P: 65
- overlaps 'FV1344' (group) rect [P: 54
- overlaps 'FV1357' (group) rect [P: 104
- overlaps 'BBT1366' (group) rect [P: 32
- overlaps 'FV1365' (group) rect [P: 408
- overlaps 'FV1367' (group) rect [P: 424
- overlaps 'FV1368' (group) rect [P: 190
- overlaps 'FV1369' (group) rect [P: 112
- overlaps 'FV1370' (group) rect [P: 16
- overlaps 'BBT1374' (group) rect [P: 234
- overlaps 'FV1373' (group) rect [P: 120
- overlaps 'FV1375' (group) rect [P: 50
- overlaps 'FV1379' (group) rect [P: 443
- overlaps 'BBT1380' (group) rect [P: 410
- overlaps 'FV1383' (group) rect [P: 16
- overlaps 'FV1384' (group) rect [P: 8
- overlaps 'FV1389' (group) rect [P: 226
- overlaps 'FV1396' (group) rect [P: 128
- overlaps 'FV1398' (group) rect [P: 37
- overlaps 'FV1400' (group) rect [P: 21
- overlaps 'FV1410' (group) rect [P: 205
- overlaps 'FV1412' (group) rect [P: 6
- overlaps 'BBT1422' (group) rect [P: 112
- overlaps 'FV1421' (group) rect [P: 1327
- overlaps 'FV1423' (group) rect [P: 2607
- overlaps 'FV1424' (group) rect [P: 1591
- overlaps 'FV1425' (group) rect [P: 593
- overlaps 'FV1426' (group) rect [P: 1636
- overlaps 'FV1427' (group) rect [P: 2520
- overlaps 'BBT1428' (group) rect [P: 430
- overlaps 'FV1429' (group) rect [P: 868
- overlaps 'FV1430' (group) rect [P: 552
- overlaps 'FV1432' (group) rect [P: 1556
- overlaps 'FV1431' (group) rect [P: 609
- overlaps 'FV1433' (group) rect [P: 686
- overlaps 'BBT1434' (group) rect [P: 410
- overlaps 'FV1435' (group) rect [P: 500
- overlaps 'FV1436' (group) rect [P: 1041
- overlaps 'FV1437' (group) rect [P: 630
- overlaps 'FV1439' (group) rect [P: 338
- overlaps 'FV1442' (group) rect [P: 91
- overlaps 'FV1443' (group) rect [P: 44
- overlaps 'FV1444' (group) rect [P: 12
- overlaps 'BBT1448' (group) rect [P: 1584
- overlaps 'FV1447' (group) rect [P: 2152
- overlaps 'FV1449' (group) rect [P: 881
- overlaps 'FV1450' (group) rect [P: 470
- overlaps 'FV1451' (group) rect [P: 1315
- overlaps 'FV1452' (group) rect [P: 470
- overlaps 'FV1453' (group) rect [P: 579
- overlaps 'BBT1454' (group) rect [P: 486
- overlaps 'FV1455' (group) rect [P: 472
- overlaps 'FV1456' (group) rect [P: 169
- overlaps 'FV1457' (group) rect [P: 7
- overlaps 'FV1458' (group) rect [P: 409
- overlaps 'BBT1460' (group) rect [P: 37
- overlaps 'FV1463' (group) rect [P: 138
- overlaps 'BBT1464' (group) rect [P: 190
- overlaps 'FV1465' (group) rect [P: 309
- overlaps 'FV1466' (group) rect [P: 408
- overlaps 'FV1467' (group) rect [P: 86
- overlaps 'FV1468' (group) rect [P: 74
- overlaps 'FV1471' (group) rect [P: 138
- overlaps 'FV1472' (group) rect [P: 345
- overlaps 'FV1473' (group) rect [P: 29
- overlaps 'BBT1470' (group) rect [P: 9
- overlaps 'FV1475' (group) rect [P: 211
- overlaps 'FV1477' (group) rect [P: 140
- overlaps 'FV1478' (group) rect [P: 218
- overlaps 'FV1479' (group) rect [P: 136
- overlaps 'BBT1476' (group) rect [P: 360
- overlaps 'FV1480' (group) rect [P: 75
- overlaps 'FV1481' (group) rect [P: 53
- overlaps 'BBT1483' (group) rect [P: 104
- overlaps 'FV1485' (group) rect [P: 124
- overlaps 'FV1486' (group) rect [P: 1
- overlaps 'FV1491' (group) rect [P: 254
- overlaps 'BBT1492' (group) rect [P: 152
- overlaps 'FV1494' (group) rect [P: 1201
- overlaps 'FV1495' (group) rect [P: 90
- overlaps 'FV1496' (group) rect [P: 329
- overlaps 'FV1497' (group) rect [P: 189
- overlaps 'FV1499' (group) rect [P: 250
- overlaps 'BBT1498' (group) rect [P: 36
- overlaps 'FV1501' (group) rect [P: 90
- overlaps 'FV1502' (group) rect [P: 27
- overlaps 'FV1503' (group) rect [P: 49
- overlaps 'FV1507' (group) rect [P: 208
- overlaps 'FV1509' (group) rect [P: 120
- overlaps 'FV1511' (group) rect [P: 30
- overlaps 'FV1512' (group) rect [P: 256
- overlaps 'BBT1510' (group) rect [P: 195
- overlaps 'FV1514' (group) rect [P: 121
- overlaps 'FV1515' (group) rect [P: 83
- overlaps 'FV1517' (group) rect [P: 36
- overlaps 'BBT1513' (group) rect [P: 82
- overlaps 'BBT1516' (group) rect [P: 2
- overlaps 'FV1539' (group) rect [P: 98
- overlaps 'FV1541' (group) rect [P: 171
- overlaps 'FV1543' (group) rect [P: 23
- overlaps 'BBT1540' (group) rect [P: 40
- overlaps 'FV1544' (group) rect [P: 283
- overlaps 'BBT1542' (group) rect [P: 48
- overlaps 'BBT1545' (group) rect [P: 4
- overlaps 'BBT1558' (group) rect [P: 1584
- overlaps 'FV1557' (group) rect [P: 2152
- overlaps 'FV1559' (group) rect [P: 881
- overlaps 'FV1560' (group) rect [P: 470
- overlaps 'FV1561' (group) rect [P: 1315
- overlaps 'FV1562' (group) rect [P: 470
- overlaps 'FV1563' (group) rect [P: 579
- overlaps 'BBT1564' (group) rect [P: 486
- overlaps 'FV1565' (group) rect [P: 472
- overlaps 'FV1566' (group) rect [P: 169
- overlaps 'FV1567' (group) rect [P: 7
- overlaps 'FV1568' (group) rect [P: 409
- overlaps 'BBT1570' (group) rect [P: 37
- overlaps '@StaticBody2D@2494' (group) rect [P: 1770
- overlaps 'FV1573' (group) rect [P: 120
- overlaps 'FV1575' (group) rect [P: 12
- overlaps 'FV1576' (group) rect [P: 50
- overlaps 'FV1582' (group) rect [P: 113
- overlaps 'FV1586' (group) rect [P: 31
- overlaps 'FV1597' (group) rect [P: 120
- overlaps 'FV1599' (group) rect [P: 12
- overlaps 'FV1600' (group) rect [P: 50
- overlaps 'FV1606' (group) rect [P: 253
- overlaps 'FV1611' (group) rect [P: 39
- overlaps 'FV1614' (group) rect [P: 16
- overlaps 'FV1619' (group) rect [P: 8
- overlaps 'FV1623' (group) rect [P: 120
- overlaps 'FV1625' (group) rect [P: 12
- overlaps 'FV1626' (group) rect [P: 50
- overlaps 'FV1632' (group) rect [P: 253
- overlaps 'FV1637' (group) rect [P: 39
- overlaps 'FV1640' (group) rect [P: 16
- overlaps 'FV1645' (group) rect [P: 8
- overlaps 'FV1649' (group) rect [P: 1861
- overlaps 'FV1651' (group) rect [P: 125
- overlaps 'BBT1650' (group) rect [P: 252
- overlaps 'FV1652' (group) rect [P: 1547
- overlaps 'FV1653' (group) rect [P: 1131
- overlaps 'FV1654' (group) rect [P: 1405
- overlaps 'FV1655' (group) rect [P: 974
- overlaps 'BBT1656' (group) rect [P: 442
- overlaps 'FV1657' (group) rect [P: 460
- overlaps 'FV1658' (group) rect [P: 78
- overlaps 'FV1660' (group) rect [P: 86
- overlaps 'FV1661' (group) rect [P: 5
- overlaps 'FV1659' (group) rect [P: 12
- overlaps 'FV1665' (group) rect [P: 1372
- overlaps 'BBT1666' (group) rect [P: 317
- overlaps 'FV1667' (group) rect [P: 268
- overlaps 'FV1668' (group) rect [P: 48
- overlaps 'FV1669' (group) rect [P: 291
- overlaps 'FV1670' (group) rect [P: 104
- overlaps 'FV1671' (group) rect [P: 38
- overlaps 'FV1676' (group) rect [P: 581
- overlaps 'FV1677' (group) rect [P: 209
- overlaps 'BBT1675' (group) rect [P: 33
- overlaps 'FV1678' (group) rect [P: 207
- overlaps 'FV1679' (group) rect [P: 81
- overlaps 'FV1680' (group) rect [P: 146
- overlaps 'FV1682' (group) rect [P: 202
- overlaps 'BBT1681' (group) rect [P: 97
- overlaps 'FV1683' (group) rect [P: 20
- overlaps 'FV1684' (group) rect [P: 96
- overlaps 'FV1685' (group) rect [P: 30
- overlaps 'FV1686' (group) rect [P: 1
- overlaps 'FV1690' (group) rect [P: 198
- overlaps 'FV1692' (group) rect [P: 77
- overlaps 'BBT1691' (group) rect [P: 77
- overlaps 'FV1693' (group) rect [P: 17
- overlaps 'FV1694' (group) rect [P: 99
- overlaps 'FV1695' (group) rect [P: 23
- overlaps 'FV1699' (group) rect [P: 20
- overlaps 'FV1701' (group) rect [P: 189
- overlaps 'BBT1700' (group) rect [P: 198
- overlaps 'BBT1702' (group) rect [P: 52
- overlaps 'FV1703' (group) rect [P: 555
- overlaps 'FV1717' (group) rect [P: 297
- overlaps 'BBT1718' (group) rect [P: 2
- overlaps 'FV1719' (group) rect [P: 83
- overlaps 'FV1720' (group) rect [P: 36
- overlaps 'FV1727' (group) rect [P: 1372
- overlaps 'BBT1728' (group) rect [P: 317
- overlaps 'FV1729' (group) rect [P: 268
- overlaps 'FV1730' (group) rect [P: 48
- overlaps 'FV1731' (group) rect [P: 291
- overlaps 'FV1732' (group) rect [P: 104
- overlaps 'FV1733' (group) rect [P: 38
- overlaps '@StaticBody2D@3179' (group) rect [P: 46
- overlaps '@StaticBody2D@3181' (group) rect [P: 102
- overlaps 'FV1739' (group) rect [P: 28
- overlaps 'BH_boil_kettle_3' (group) rect [P: 8064
- overlaps 'BH_whirlpool_4' (group) rect [P: 3115
- overlaps 'FV1745' (group) rect [P: 28
- overlaps 'FV1751' (group) rect [P: 30
- overlaps 'FV1757' (group) rect [P: 30
- overlaps 'FV1763' (group) rect [P: 30
- overlaps 'BH_holding_vessel_2' (group) rect [P: 6190
- overlaps 'FV1766' (group) rect [P: 780
- overlaps 'BBT1767' (group) rect [P: 441
- overlaps 'FV1768' (group) rect [P: 282
- overlaps 'FV1769' (group) rect [P: 48
- overlaps 'FV1770' (group) rect [P: 9
- overlaps 'FV1774' (group) rect [P: 156
- overlaps 'FV1775' (group) rect [P: 192
- overlaps 'FV1778' (group) rect [P: 780
- overlaps 'BBT1779' (group) rect [P: 441
- overlaps 'FV1780' (group) rect [P: 282
- overlaps 'FV1781' (group) rect [P: 48
- overlaps 'FV1782' (group) rect [P: 9
- overlaps 'BBT1785' (group) rect [P: 642
- overlaps 'BBT1791' (group) rect [P: 130
- overlaps 'BBT1797' (group) rect [P: 160
- overlaps 'FV1784' (group) rect [P: 1931
- overlaps 'FV1786' (group) rect [P: 1613
- overlaps 'FV1787' (group) rect [P: 166
- overlaps 'FV1788' (group) rect [P: 904
- overlaps 'FV1789' (group) rect [P: 442
- overlaps 'FV1790' (group) rect [P: 295
- overlaps 'FV1792' (group) rect [P: 400
- overlaps 'FV1793' (group) rect [P: 1068
- overlaps 'FV1794' (group) rect [P: 1086
- overlaps 'FV1795' (group) rect [P: 1104
- overlaps 'FV1796' (group) rect [P: 842
- overlaps 'FV1798' (group) rect [P: 1350
- overlaps 'FV1799' (group) rect [P: 719
- overlaps 'FV1800' (group) rect [P: 1152
- overlaps 'FV1801' (group) rect [P: 390
- overlaps 'FV1802' (group) rect [P: 330
- overlaps 'BBT1804' (group) rect [P: 69
- overlaps 'FV1803' (group) rect [P: 188
- overlaps 'BBT1810' (group) rect [P: 70
- overlaps 'FV1805' (group) rect [P: 732
- overlaps 'BBT1817' (group) rect [P: 75
- overlaps 'FV1806' (group) rect [P: 516
- overlaps 'FV1807' (group) rect [P: 287
- overlaps 'FV1808' (group) rect [P: 158
- overlaps 'FV1809' (group) rect [P: 380
- overlaps 'FV1811' (group) rect [P: 607
- overlaps 'FV1812' (group) rect [P: 759
- overlaps 'FV1813' (group) rect [P: 534
- overlaps 'FV1814' (group) rect [P: 534
- overlaps 'FV1815' (group) rect [P: 534
- overlaps 'FV1816' (group) rect [P: 94
- overlaps 'FV1818' (group) rect [P: 837
- overlaps 'FV1819' (group) rect [P: 522
- overlaps 'FV1820' (group) rect [P: 182
- overlaps 'FV1821' (group) rect [P: 144
- overlaps 'BBT1837' (group) rect [P: 195
- overlaps 'BBT1843' (group) rect [P: 68
- overlaps 'FV1836' (group) rect [P: 559
- overlaps 'FV1838' (group) rect [P: 497
- overlaps 'FV1839' (group) rect [P: 525
- overlaps 'FV1840' (group) rect [P: 553
- overlaps 'FV1841' (group) rect [P: 581
- overlaps 'FV1842' (group) rect [P: 369
- overlaps 'FV1844' (group) rect [P: 878
- overlaps 'FV1845' (group) rect [P: 602
- overlaps 'FV1846' (group) rect [P: 602
- overlaps 'FV1847' (group) rect [P: 602
- overlaps 'FV1848' (group) rect [P: 602
- overlaps 'BBT1849' (group) rect [P: 12
- overlaps 'FV1850' (group) rect [P: 35
- overlaps 'FV1865' (group) rect [P: 78
- overlaps 'FV1866' (group) rect [P: 112
- overlaps 'FV1867' (group) rect [P: 140
- overlaps 'FV1868' (group) rect [P: 96
- overlaps 'FV1870' (group) rect [P: 269
- overlaps 'FV1871' (group) rect [P: 200
- overlaps 'FV1872' (group) rect [P: 228
- overlaps 'FV1873' (group) rect [P: 256
- overlaps 'FV1874' (group) rect [P: 160
- overlaps 'BBT1863' (group) rect [P: 128
- overlaps 'BBT1869' (group) rect [P: 105
- overlaps 'FV1862' (group) rect [P: 55
- overlaps 'FV1877' (group) rect [P: 42
- overlaps 'FV1878' (group) rect [P: 10
- overlaps 'FV1879' (group) rect [P: 134
- overlaps 'FV1880' (group) rect [P: 154
- overlaps 'FV1881' (group) rect [P: 182
- overlaps 'FV1883' (group) rect [P: 102
- overlaps 'FV1884' (group) rect [P: 388
- overlaps 'FV1885' (group) rect [P: 242
- overlaps 'FV1886' (group) rect [P: 270
- overlaps 'FV1887' (group) rect [P: 42
- overlaps 'BBT1882' (group) rect [P: 132
- overlaps 'FV1889' (group) rect [P: 109
- overlaps 'FV1890' (group) rect [P: 126
- overlaps 'FV1891' (group) rect [P: 84
- overlaps 'FV1892' (group) rect [P: 22
- overlaps 'BBT1888' (group) rect [P: 8
- overlaps 'FV1893' (group) rect [P: 52
- overlaps 'FV1894' (group) rect [P: 56
- overlaps 'FV1896' (group) rect [P: 28
- overlaps 'FV1897' (group) rect [P: 77
- overlaps 'FV1898' (group) rect [P: 90
- overlaps 'FV1899' (group) rect [P: 105
- overlaps 'FV1900' (group) rect [P: 105
- overlaps 'FV1901' (group) rect [P: 105
- overlaps 'BBT1895' (group) rect [P: 90
- overlaps 'FV1903' (group) rect [P: 186
- overlaps 'FV1904' (group) rect [P: 105
- overlaps 'FV1905' (group) rect [P: 15
- overlaps 'BBT1902' (group) rect [P: 66
- overlaps 'FV1906' (group) rect [P: 14
- overlaps 'FV1907' (group) rect [P: 8
- overlaps 'FV1916' (group) rect [P: 180
- overlaps 'FV1917' (group) rect [P: 216
- overlaps 'FV1918' (group) rect [P: 252
- overlaps 'FV1919' (group) rect [P: 288
- overlaps 'FV1920' (group) rect [P: 124
- overlaps 'FV1922' (group) rect [P: 650
- overlaps 'FV1923' (group) rect [P: 107
- overlaps 'FV1914' (group) rect [P: 188
- overlaps 'BBT1921' (group) rect [P: 72
- overlaps 'BBT1915' (group) rect [P: 119
- overlaps 'FV1924' (group) rect [P: 282
- overlaps 'BBT1927' (group) rect [P: 30
- overlaps 'FV1925' (group) rect [P: 66
- overlaps 'FV1926' (group) rect [P: 63
- overlaps 'FV1928' (group) rect [P: 63
- overlaps 'FV1929' (group) rect [P: 63
- overlaps 'FV1930' (group) rect [P: 63
- overlaps 'FV1931' (group) rect [P: 63
- overlaps 'FV1932' (group) rect [P: 112
- overlaps 'FV1933' (group) rect [P: 31
- overlaps 'FV1935' (group) rect [P: 7
- overlaps 'FV1940' (group) rect [P: 63
- overlaps 'FV1944' (group) rect [P: 145
- overlaps 'FV1945' (group) rect [P: 14
- overlaps 'FV1947' (group) rect [P: 151
- overlaps 'FV1948' (group) rect [P: 11
- overlaps 'BBT1941' (group) rect [P: 11
- overlaps 'BBT1949' (group) rect [P: 53
- overlaps 'BBT1943' (group) rect [P: 1
- overlaps 'BBT1946' (group) rect [P: 10
- overlaps 'FV1950' (group) rect [P: 59
- overlaps 'FV1951' (group) rect [P: 132
- overlaps 'FV1953' (group) rect [P: 61
- overlaps 'FV1954' (group) rect [P: 50
- overlaps 'BBT1952' (group) rect [P: 10
- overlaps 'FV1956' (group) rect [P: 12
- overlaps 'FV1997' (group) rect [P: 79
- overlaps 'FV1995' (group) rect [P: 3
- overlaps 'FV1998' (group) rect [P: 6
- overlaps 'FV2000' (group) rect [P: 90
- overlaps 'BBT1996' (group) rect [P: 2
- overlaps 'FV2001' (group) rect [P: 1
- overlaps 'BBT1999' (group) rect [P: 1
- overlaps 'BBT2022' (group) rect [P: 195
- overlaps 'BBT2028' (group) rect [P: 68
- overlaps 'FV2021' (group) rect [P: 559
- overlaps 'FV2023' (group) rect [P: 497
- overlaps 'FV2024' (group) rect [P: 525
- overlaps 'FV2025' (group) rect [P: 553
- overlaps 'FV2026' (group) rect [P: 581
- overlaps 'FV2027' (group) rect [P: 369
- overlaps 'FV2029' (group) rect [P: 878
- overlaps 'FV2030' (group) rect [P: 602
- overlaps 'FV2031' (group) rect [P: 602
- overlaps 'FV2032' (group) rect [P: 602
- overlaps 'FV2033' (group) rect [P: 602
- overlaps 'BBT2034' (group) rect [P: 12
- overlaps 'FV2035' (group) rect [P: 35
- overlaps '@StaticBody2D@6020' (group) rect [P: 1253
- overlaps '@StaticBody2D@6022' (group) rect [P: 277
- overlaps 'BBT2048' (group) rect [P: 840
- overlaps 'BBT2054' (group) rect [P: 172
- overlaps '@StaticBody2D@6024' (group) rect [P: 1031
- overlaps '@StaticBody2D@6018' (group) rect [P: 798
- overlaps 'FV2047' (group) rect [P: 1834
- overlaps 'FV2049' (group) rect [P: 382
- overlaps 'FV2050' (group) rect [P: 446
- overlaps 'FV2051' (group) rect [P: 1302
- overlaps 'FV2052' (group) rect [P: 1330
- overlaps 'FV2053' (group) rect [P: 836
- overlaps 'FV2055' (group) rect [P: 1751
- overlaps 'FV2056' (group) rect [P: 675
- overlaps 'FV2057' (group) rect [P: 729
- overlaps 'FV2058' (group) rect [P: 1435
- overlaps 'FV2059' (group) rect [P: 1463
- overlaps 'BBT2060' (group) rect [P: 283
- overlaps 'FV2061' (group) rect [P: 768
- overlaps 'FV2062' (group) rect [P: 197
- overlaps 'BBT2067' (group) rect [P: 98
- overlaps 'FV2063' (group) rect [P: 870
- overlaps 'BBT2073' (group) rect [P: 106
- overlaps 'FV2065' (group) rect [P: 155
- overlaps 'FV2064' (group) rect [P: 881
- overlaps 'FV2066' (group) rect [P: 243
- overlaps 'FV2068' (group) rect [P: 996
- overlaps 'FV2069' (group) rect [P: 436
- overlaps 'FV2070' (group) rect [P: 466
- overlaps 'FV2071' (group) rect [P: 122
- overlaps 'FV2072' (group) rect [P: 533
- overlaps 'FV2074' (group) rect [P: 1262
- overlaps 'FV2075' (group) rect [P: 822
- overlaps 'FV2076' (group) rect [P: 722
- overlaps 'FV2077' (group) rect [P: 131
- overlaps 'FV2078' (group) rect [P: 392
- overlaps 'FV2079' (group) rect [P: 136
- overlaps 'BBT2080' (group) rect [P: 321
- overlaps 'FV2081' (group) rect [P: 164
- overlaps 'BBT2087' (group) rect [P: 36
- overlaps 'FV2082' (group) rect [P: 192
- overlaps 'FV2083' (group) rect [P: 192
- overlaps 'BBT2093' (group) rect [P: 252
- overlaps 'FV2084' (group) rect [P: 187
- overlaps 'FV2085' (group) rect [P: 287
- overlaps 'FV2086' (group) rect [P: 189
- overlaps 'FV2088' (group) rect [P: 338
- overlaps 'FV2089' (group) rect [P: 14
- overlaps 'FV2090' (group) rect [P: 14
- overlaps 'FV2091' (group) rect [P: 98
- overlaps 'FV2092' (group) rect [P: 158
- overlaps 'SwingPanelB' (group) rect [P: 827
- overlaps 'FV2094' (group) rect [P: 26
- overlaps 'BBT2100' (group) rect [P: 108
- overlaps 'BBT2106' (group) rect [P: 132
- overlaps 'FV2099' (group) rect [P: 168
- overlaps 'FV2101' (group) rect [P: 608
- overlaps 'FV2102' (group) rect [P: 605
- overlaps 'FV2103' (group) rect [P: 460
- overlaps 'FV2104' (group) rect [P: 498
- overlaps 'FV2105' (group) rect [P: 469
- overlaps 'FV2107' (group) rect [P: 1111
- overlaps 'FV2108' (group) rect [P: 732
- overlaps 'FV2109' (group) rect [P: 764
- overlaps 'FV2110' (group) rect [P: 297
- overlaps 'FV2111' (group) rect [P: 74
- overlaps 'FV2127' (group) rect [P: 369
- overlaps 'FV2128' (group) rect [P: 405
- overlaps 'FV2129' (group) rect [P: 441
- overlaps 'FV2130' (group) rect [P: 477
- overlaps 'FV2131' (group) rect [P: 137
- overlaps 'FV2133' (group) rect [P: 963
- overlaps 'FV2134' (group) rect [P: 149
- overlaps 'FV2125' (group) rect [P: 184
- overlaps 'BBT2126' (group) rect [P: 201
- overlaps 'BBT2132' (group) rect [P: 67
- overlaps 'FV2135' (group) rect [P: 221
- overlaps 'BBT2138' (group) rect [P: 40
- overlaps 'FV2136' (group) rect [P: 288
- overlaps 'FV2137' (group) rect [P: 324
- overlaps 'FV2139' (group) rect [P: 360
- overlaps 'FV2140' (group) rect [P: 396
- overlaps 'FV2141' (group) rect [P: 304
- overlaps 'FV2142' (group) rect [P: 692
- overlaps 'FV2143' (group) rect [P: 96
- overlaps 'FV2144' (group) rect [P: 525
- overlaps 'FV2146' (group) rect [P: 34
- overlaps 'FV2147' (group) rect [P: 207
- overlaps 'BBT2145' (group) rect [P: 28
- overlaps 'FV2148' (group) rect [P: 18
- overlaps 'FV2149' (group) rect [P: 116
- overlaps 'FV2150' (group) rect [P: 180
- overlaps 'FV2152' (group) rect [P: 216
- overlaps 'FV2153' (group) rect [P: 252
- overlaps 'FV2154' (group) rect [P: 288
- overlaps 'FV2155' (group) rect [P: 324
- overlaps 'FV2156' (group) rect [P: 668
- overlaps 'FV2157' (group) rect [P: 52
- overlaps 'FV2159' (group) rect [P: 503
- overlaps 'FV2160' (group) rect [P: 218
- overlaps 'BBT2158' (group) rect [P: 95
- overlaps 'FV2161' (group) rect [P: 98
- overlaps 'FV2162' (group) rect [P: 99
- overlaps 'FV2163' (group) rect [P: 99
- overlaps 'FV2164' (group) rect [P: 99
- overlaps 'FV2166' (group) rect [P: 99
- overlaps 'FV2167' (group) rect [P: 99
- overlaps 'FV2168' (group) rect [P: 99
- overlaps 'FV2169' (group) rect [P: 33
- overlaps 'BBT2165' (group) rect [P: 80
- overlaps 'FV2170' (group) rect [P: 42
- overlaps 'FV2172' (group) rect [P: 85
- overlaps 'FV2173' (group) rect [P: 10
- overlaps 'BBT2171' (group) rect [P: 14
- overlaps 'FV2177' (group) rect [P: 58
- overlaps 'FV2179' (group) rect [P: 190
- overlaps 'FV2180' (group) rect [P: 174
- overlaps 'FV2181' (group) rect [P: 198
- overlaps 'FV2182' (group) rect [P: 206
- overlaps 'FV2183' (group) rect [P: 74
- overlaps 'BBT2178' (group) rect [P: 17
- overlaps 'BBT2184' (group) rect [P: 36
- overlaps 'FV2186' (group) rect [P: 58
- overlaps 'FV2187' (group) rect [P: 204
- overlaps 'FV2188' (group) rect [P: 176
- overlaps 'FV2189' (group) rect [P: 20
- overlaps 'FV2191' (group) rect [P: 274
- overlaps 'FV2192' (group) rect [P: 106
- overlaps 'FV2193' (group) rect [P: 147
- overlaps 'FV2194' (group) rect [P: 99
- overlaps 'BBT2190' (group) rect [P: 9
- overlaps 'FV2207' (group) rect [P: 199
- overlaps 'FV2203' (group) rect [P: 30
- overlaps 'FV2205' (group) rect [P: 42
- overlaps 'FV2208' (group) rect [P: 12
- overlaps 'BBT2206' (group) rect [P: 1
- overlaps 'FV2213' (group) rect [P: 238
- overlaps 'FV2214' (group) rect [P: 47
- overlaps 'BBT2209' (group) rect [P: 24
- overlaps 'FV2210' (group) rect [P: 171
- overlaps 'FV2211' (group) rect [P: 166
- overlaps 'FV2217' (group) rect [P: 2
- overlaps 'FV2219' (group) rect [P: 13
- overlaps 'FV2220' (group) rect [P: 15
- overlaps 'FV2216' (group) rect [P: 27
- overlaps 'BBT2212' (group) rect [P: 20
- overlaps 'FV2222' (group) rect [P: 1
- overlaps 'FV2224' (group) rect [P: 14
- overlaps 'FV2258' (group) rect [P: 197
- overlaps 'FV2256' (group) rect [P: 8
- overlaps 'FV2259' (group) rect [P: 12
- overlaps 'FV2261' (group) rect [P: 176
- overlaps 'FV2262' (group) rect [P: 11
- overlaps 'BBT2257' (group) rect [P: 10
- overlaps 'FV2263' (group) rect [P: 217
- overlaps 'FV2265' (group) rect [P: 9
- overlaps 'BBT2260' (group) rect [P: 13
- overlaps 'BBT2264' (group) rect [P: 3
- overlaps 'FV2266' (group) rect [P: 90
- overlaps 'FV2267' (group) rect [P: 1
- overlaps 'BBT2283' (group) rect [P: 108
- overlaps 'BBT2289' (group) rect [P: 132
- overlaps 'FV2282' (group) rect [P: 168
- overlaps 'FV2284' (group) rect [P: 608
- overlaps 'FV2285' (group) rect [P: 605
- overlaps 'FV2286' (group) rect [P: 460
- overlaps 'FV2287' (group) rect [P: 498
- overlaps 'FV2288' (group) rect [P: 469
- overlaps 'FV2290' (group) rect [P: 1111
- overlaps 'FV2291' (group) rect [P: 732
- overlaps 'FV2292' (group) rect [P: 764
- overlaps 'FV2293' (group) rect [P: 297
- overlaps 'FV2294' (group) rect [P: 74
- overlaps 'BBT2309' (group) rect [P: 369
- overlaps 'BBT2315' (group) rect [P: 518
- overlaps 'FV2308' (group) rect [P: 571
- overlaps 'FV2310' (group) rect [P: 1776
- overlaps 'FV2311' (group) rect [P: 1776
- overlaps 'FV2312' (group) rect [P: 1776
- overlaps 'FV2313' (group) rect [P: 1776
- overlaps 'FV2314' (group) rect [P: 1776
- overlaps 'FV2316' (group) rect [P: 3330
- overlaps 'FV2317' (group) rect [P: 1710
- overlaps 'FV2318' (group) rect [P: 1542
- overlaps 'FV2319' (group) rect [P: 597
- overlaps 'BBT2322' (group) rect [P: 284
- overlaps 'FV2320' (group) rect [P: 973
- overlaps 'FV2321' (group) rect [P: 944
- overlaps 'FV2323' (group) rect [P: 445
- overlaps 'FV2324' (group) rect [P: 1020
- overlaps 'FV2325' (group) rect [P: 178
- overlaps 'FV2326' (group) rect [P: 530
- overlaps 'BBT2328' (group) rect [P: 710
- overlaps 'FV2327' (group) rect [P: 1853
- overlaps 'FV2329' (group) rect [P: 1388
- overlaps 'FV2330' (group) rect [P: 911
- overlaps 'FV2331' (group) rect [P: 556
- overlaps 'CanLine3' (group) rect [P: 2442
- overlaps 'FV2332' (group) rect [P: 1310
- overlaps 'FV2333' (group) rect [P: 1078
- overlaps 'FV2335' (group) rect [P: 484
- overlaps 'FV2336' (group) rect [P: 1134
- overlaps 'BBT2334' (group) rect [P: 176
- overlaps 'FV2338' (group) rect [P: 1322
- overlaps 'FV2339' (group) rect [P: 458
- overlaps 'FV2340' (group) rect [P: 280
- overlaps 'BBT2341' (group) rect [P: 231
- : 6934
- overlaps 'FV2342' (group) rect [P: 692
- overlaps 'FV2343' (group) rect [P: 207
- overlaps 'BBT2347' (group) rect [P: 244
- overlaps 'FV2344' (group) rect [P: 910
- overlaps 'FV2345' (group) rect [P: 407
- overlaps 'FV2346' (group) rect [P: 344
- overlaps 'FV2348' (group) rect [P: 424
- overlaps 'FV2349' (group) rect [P: 432
- overlaps 'FV2350' (group) rect [P: 432
- overlaps 'FV2351' (group) rect [P: 162
- overlaps 'FV2352' (group) rect [P: 516
- overlaps 'FV2353' (group) rect [P: 160
- overlaps 'FV2355' (group) rect [P: 496
- overlaps 'FV2356' (group) rect [P: 147
- overlaps 'FV2357' (group) rect [P: 126
- overlaps 'FV2358' (group) rect [P: 72
- overlaps 'FV2359' (group) rect [P: 18
- overlaps 'FV2361' (group) rect [P: 48
- overlaps 'FV2362' (group) rect [P: 30
- overlaps 'FV2367' (group) rect [P: 42
- overlaps 'FV2369' (group) rect [P: 158
- overlaps 'FV2370' (group) rect [P: 152
- overlaps 'FV2371' (group) rect [P: 196
- overlaps 'FV2372' (group) rect [P: 240
- overlaps 'FV2373' (group) rect [P: 89
- overlaps 'BBT2368' (group) rect [P: 17
- overlaps 'BBT2374' (group) rect [P: 46
- overlaps 'FV2375' (group) rect [P: 86
- overlaps 'FV2382' (group) rect [P: 234
- overlaps 'BBT2381' (group) rect [P: 6
- overlaps 'FV2384' (group) rect [P: 15
- overlaps 'FV2383' (group) rect [P: 18
- overlaps 'FV2385' (group) rect [P: 132
- overlaps 'FV2386' (group) rect [P: 53
- overlaps 'FV2388' (group) rect [P: 382
- overlaps 'BBT2387' (group) rect [P: 9
- overlaps 'FV2390' (group) rect [P: 69
- overlaps 'FV2391' (group) rect [P: 102
- overlaps 'FV2392' (group) rect [P: 22
- overlaps 'FV2394' (group) rect [P: 26
- overlaps 'FV2395' (group) rect [P: 87
- overlaps 'FV2396' (group) rect [P: 114
- overlaps 'FV2397' (group) rect [P: 91
- overlaps 'FV2398' (group) rect [P: 690
- overlaps 'FV2399' (group) rect [P: 32
- overlaps 'FV2401' (group) rect [P: 56
- overlaps 'BBT2400' (group) rect [P: 63
- overlaps 'FV2405' (group) rect [P: 56
- overlaps 'BBT2406' (group) rect [P: 30
- overlaps 'FV2407' (group) rect [P: 122
- overlaps 'FV2408' (group) rect [P: 55
- overlaps 'FV2409' (group) rect [P: 99
- overlaps 'FV2410' (group) rect [P: 13
- overlaps 'FV2411' (group) rect [P: 164
- overlaps 'FV2412' (group) rect [P: 246
- overlaps 'FV2414' (group) rect [P: 316
- overlaps 'FV2420' (group) rect [P: 177
- overlaps 'FV2421' (group) rect [P: 80
- overlaps 'BBT2419' (group) rect [P: 24
- overlaps 'FV2423' (group) rect [P: 32
- overlaps 'FV2424' (group) rect [P: 76
- overlaps 'FV2425' (group) rect [P: 16
- overlaps 'FV2427' (group) rect [P: 16
- overlaps 'FV2428' (group) rect [P: 10
- overlaps 'BBT2432' (group) rect [P: 441
- overlaps 'BBT2438' (group) rect [P: 474
- overlaps 'FV2431' (group) rect [P: 659
- overlaps 'FV2433' (group) rect [P: 1944
- overlaps 'FV2434' (group) rect [P: 1976
- overlaps 'FV2435' (group) rect [P: 1742
- overlaps 'FV2436' (group) rect [P: 640
- overlaps 'FV2437' (group) rect [P: 652
- overlaps 'FV2439' (group) rect [P: 3442
- overlaps 'FV2440' (group) rect [P: 2068
- overlaps 'FV2441' (group) rect [P: 2100
- overlaps 'FV2442' (group) rect [P: 798
- overlaps 'BBT2445' (group) rect [P: 1707
- overlaps 'FV2443' (group) rect [P: 412
- overlaps 'FV2446' (group) rect [P: 2042
- overlaps 'FV2444' (group) rect [P: 1020
- overlaps 'FV2447' (group) rect [P: 921
- overlaps 'FV2448' (group) rect [P: 1448
- overlaps 'FV2449' (group) rect [P: 1480
- overlaps 'FV2450' (group) rect [P: 1106
- overlaps 'BBT2451' (group) rect [P: 426
- overlaps 'FV2452' (group) rect [P: 1599
- overlaps 'FV2453' (group) rect [P: 1156
- overlaps 'FV2454' (group) rect [P: 748
- overlaps 'FV2455' (group) rect [P: 640
- overlaps 'FV2456' (group) rect [P: 175
- overlaps 'FV2458' (group) rect [P: 1597
- overlaps 'FV2459' (group) rect [P: 583
- overlaps 'BBT2457' (group) rect [P: 621
- overlaps 'BBT2464' (group) rect [P: 246
- overlaps 'FV2460' (group) rect [P: 865
- overlaps 'FV2461' (group) rect [P: 1174
- overlaps 'FV2462' (group) rect [P: 1008
- overlaps 'FV2463' (group) rect [P: 1040
- overlaps 'FV2465' (group) rect [P: 848
- overlaps 'FV2466' (group) rect [P: 336
- overlaps 'FV2467' (group) rect [P: 336
- overlaps 'FV2468' (group) rect [P: 176
- overlaps 'FV2469' (group) rect [P: 301
- overlaps 'BBT2470' (group) rect [P: 255
- overlaps 'FV2471' (group) rect [P: 199
- overlaps 'FV2472' (group) rect [P: 586
- overlaps 'FV2473' (group) rect [P: 336
- overlaps 'FV2474' (group) rect [P: 84
- overlaps 'FV2475' (group) rect [P: 248
- overlaps 'FV2476' (group) rect [P: 473
- overlaps 'BBT2477' (group) rect [P: 93
- overlaps 'FV2478' (group) rect [P: 260
- overlaps 'FV2479' (group) rect [P: 492
- overlaps 'FV2480' (group) rect [P: 496
- overlaps 'FV2481' (group) rect [P: 73
- overlaps 'FV2482' (group) rect [P: 9
- overlaps 'BBT2483' (group) rect [P: 78
- overlaps 'FV2485' (group) rect [P: 285
- overlaps 'FV2486' (group) rect [P: 261
- overlaps 'FV2487' (group) rect [P: 184
- overlaps 'FV2488' (group) rect [P: 30
- overlaps 'FV2489' (group) rect [P: 211
- overlaps 'BBT2490' (group) rect [P: 10
- overlaps 'FV2491' (group) rect [P: 45
- overlaps 'FV2492' (group) rect [P: 24
- overlaps 'FV2493' (group) rect [P: 6
- overlaps 'FV2496' (group) rect [P: 42
- overlaps 'FV2498' (group) rect [P: 158
- overlaps 'FV2499' (group) rect [P: 152
- overlaps 'FV2500' (group) rect [P: 196
- overlaps 'FV2501' (group) rect [P: 240
- overlaps 'FV2502' (group) rect [P: 89
- overlaps 'BBT2497' (group) rect [P: 17
- overlaps 'BBT2503' (group) rect [P: 46
- overlaps 'FV2504' (group) rect [P: 86
- overlaps 'FV2505' (group) rect [P: 276
- overlaps 'FV2506' (group) rect [P: 212
- overlaps 'FV2507' (group) rect [P: 256
- overlaps 'FV2508' (group) rect [P: 300
- overlaps 'FV2509' (group) rect [P: 176
- overlaps 'FV2511' (group) rect [P: 171
- overlaps 'BBT2510' (group) rect [P: 8
- overlaps 'FV2513' (group) rect [P: 15
- overlaps 'FV2512' (group) rect [P: 18
- overlaps 'FV2514' (group) rect [P: 55
- overlaps 'FV2515' (group) rect [P: 121
- overlaps 'FV2517' (group) rect [P: 165
- overlaps 'FV2518' (group) rect [P: 209
- overlaps 'FV2519' (group) rect [P: 209
- overlaps 'FV2520' (group) rect [P: 125
- overlaps 'FV2521' (group) rect [P: 29
- overlaps 'BBT2516' (group) rect [P: 123
- overlaps 'FV2523' (group) rect [P: 334
- overlaps 'BBT2522' (group) rect [P: 87
- overlaps 'FV2524' (group) rect [P: 2
- overlaps 'FV2525' (group) rect [P: 54
- overlaps 'FV2526' (group) rect [P: 88
- overlaps 'FV2527' (group) rect [P: 132
- overlaps 'FV2528' (group) rect [P: 16
- overlaps 'FV2530' (group) rect [P: 132
- overlaps 'FV2531' (group) rect [P: 171
- overlaps 'FV2532' (group) rect [P: 30
- overlaps 'FV2533' (group) rect [P: 32
- overlaps 'FV2534' (group) rect [P: 32
- overlaps 'FV2536' (group) rect [P: 89
- overlaps 'FV2537' (group) rect [P: 88
- overlaps 'FV2538' (group) rect [P: 132
- overlaps 'FV2539' (group) rect [P: 48
- overlaps 'FV2540' (group) rect [P: 741
- overlaps 'FV2541' (group) rect [P: 357
- overlaps 'FV2545' (group) rect [P: 54
- overlaps 'FV2546' (group) rect [P: 88
- overlaps 'FV2547' (group) rect [P: 36
- overlaps 'FV2549' (group) rect [P: 136
- overlaps 'FV2550' (group) rect [P: 136
- overlaps 'FV2551' (group) rect [P: 81
- overlaps 'BBT2548' (group) rect [P: 16
- overlaps 'FV2552' (group) rect [P: 165
- overlaps 'FV2553' (group) rect [P: 165
- overlaps 'FV2554' (group) rect [P: 29
- overlaps 'BBT2555' (group) rect [P: 8
- overlaps 'BBT2562' (group) rect [P: 270
- overlaps 'BBT2568' (group) rect [P: 284
- overlaps 'FV2561' (group) rect [P: 488
- overlaps 'FV2563' (group) rect [P: 1184
- overlaps 'FV2564' (group) rect [P: 1216
- overlaps 'FV2565' (group) rect [P: 1115
- overlaps 'FV2566' (group) rect [P: 564
- overlaps 'FV2567' (group) rect [P: 500
- overlaps 'FV2569' (group) rect [P: 2131
- overlaps 'FV2570' (group) rect [P: 1308
- overlaps 'FV2571' (group) rect [P: 1340
- overlaps 'FV2572' (group) rect [P: 513
- overlaps 'BBT2575' (group) rect [P: 776
- overlaps 'FV2573' (group) rect [P: 203
- overlaps 'FV2576' (group) rect [P: 1092
- overlaps 'FV2574' (group) rect [P: 488
- overlaps 'FV2577' (group) rect [P: 427
- overlaps 'FV2578' (group) rect [P: 688
- overlaps 'FV2579' (group) rect [P: 720
- overlaps 'FV2580' (group) rect [P: 612
- overlaps 'BBT2581' (group) rect [P: 369
- overlaps 'FV2582' (group) rect [P: 839
- overlaps 'FV2583' (group) rect [P: 776
- overlaps 'FV2584' (group) rect [P: 748
- overlaps 'FV2585' (group) rect [P: 412
- overlaps 'FV2586' (group) rect [P: 80
- overlaps 'FV2588' (group) rect [P: 248
- overlaps 'FV2589' (group) rect [P: 100
- overlaps 'BBT2587' (group) rect [P: 91
- overlaps 'BBT2594' (group) rect [P: 34
- overlaps 'FV2590' (group) rect [P: 94
- overlaps 'FV2591' (group) rect [P: 169
- overlaps 'FV2592' (group) rect [P: 112
- overlaps 'FV2593' (group) rect [P: 112
- overlaps 'FV2595' (group) rect [P: 112
- overlaps 'FV2596' (group) rect [P: 32
- overlaps 'FV2597' (group) rect [P: 32
- overlaps 'FV2598' (group) rect [P: 32
- overlaps 'FV2599' (group) rect [P: 112
- overlaps 'BBT2600' (group) rect [P: 42
- overlaps 'FV2601' (group) rect [P: 48
- overlaps 'FV2604' (group) rect [P: 42
- overlaps 'FV2606' (group) rect [P: 158
- overlaps 'FV2607' (group) rect [P: 152
- overlaps 'FV2608' (group) rect [P: 196
- overlaps 'FV2609' (group) rect [P: 240
- overlaps 'FV2610' (group) rect [P: 89
- overlaps 'BBT2605' (group) rect [P: 17
- overlaps 'BBT2611' (group) rect [P: 46
- overlaps 'FV2612' (group) rect [P: 86
- overlaps 'FV2613' (group) rect [P: 276
- overlaps 'FV2614' (group) rect [P: 212
- overlaps 'FV2615' (group) rect [P: 256
- overlaps 'FV2616' (group) rect [P: 300
- overlaps 'FV2617' (group) rect [P: 176
- overlaps 'FV2619' (group) rect [P: 171
- overlaps 'BBT2618' (group) rect [P: 8
- overlaps 'FV2621' (group) rect [P: 15
- overlaps 'FV2620' (group) rect [P: 18
- overlaps 'FV2622' (group) rect [P: 55
- overlaps 'FV2623' (group) rect [P: 121
- overlaps 'FV2625' (group) rect [P: 165
- overlaps 'FV2626' (group) rect [P: 209
- overlaps 'FV2627' (group) rect [P: 209
- overlaps 'FV2628' (group) rect [P: 125
- overlaps 'FV2629' (group) rect [P: 29
- overlaps 'BBT2624' (group) rect [P: 123
- overlaps 'FV2631' (group) rect [P: 106
- overlaps 'BBT2630' (group) rect [P: 87
- overlaps 'FV2632' (group) rect [P: 2
- overlaps 'FV2633' (group) rect [P: 44
- overlaps 'FV2634' (group) rect [P: 88
- overlaps 'FV2635' (group) rect [P: 132
- overlaps 'FV2636' (group) rect [P: 12
- overlaps 'FV2638' (group) rect [P: 18
- overlaps 'FV2639' (group) rect [P: 65
- overlaps 'FV2640' (group) rect [P: 10
- overlaps 'BBT2648' (group) rect [P: 108
- overlaps 'BBT2654' (group) rect [P: 104
- overlaps 'FV2647' (group) rect [P: 326
- overlaps 'FV2649' (group) rect [P: 464
- overlaps 'FV2650' (group) rect [P: 496
- overlaps 'FV2651' (group) rect [P: 521
- overlaps 'FV2652' (group) rect [P: 492
- overlaps 'FV2653' (group) rect [P: 356
- overlaps 'FV2655' (group) rect [P: 885
- overlaps 'FV2656' (group) rect [P: 552
- overlaps 'FV2657' (group) rect [P: 552
- overlaps 'FV2658' (group) rect [P: 207
- overlaps 'FV2669' (group) rect [P: 42
- overlaps 'FV2671' (group) rect [P: 158
- overlaps 'FV2672' (group) rect [P: 152
- overlaps 'FV2673' (group) rect [P: 196
- overlaps 'FV2674' (group) rect [P: 240
- overlaps 'FV2675' (group) rect [P: 89
- overlaps 'BBT2670' (group) rect [P: 17
- overlaps 'BBT2676' (group) rect [P: 46
- overlaps 'FV2677' (group) rect [P: 86
- overlaps 'FV2678' (group) rect [P: 276
- overlaps 'FV2679' (group) rect [P: 176
- overlaps 'FV2680' (group) rect [P: 176
- overlaps 'FV2681' (group) rect [P: 176
- overlaps 'FV2682' (group) rect [P: 86
- overlaps 'FV2684' (group) rect [P: 63
- overlaps 'FV2702' (group) rect [P: 42
- overlaps 'FV2704' (group) rect [P: 158
- overlaps 'FV2705' (group) rect [P: 132
- overlaps 'FV2706' (group) rect [P: 132
- overlaps 'FV2707' (group) rect [P: 132
- overlaps 'FV2708' (group) rect [P: 42
- overlaps 'BBT2703' (group) rect [P: 17
- overlaps 'BBT2709' (group) rect [P: 12
- overlaps 'BBT2734' (group) rect [P: 441
- overlaps 'BBT2740' (group) rect [P: 474
- overlaps 'FV2733' (group) rect [P: 659
- overlaps 'FV2735' (group) rect [P: 1944
- overlaps 'FV2736' (group) rect [P: 1976
- overlaps 'FV2737' (group) rect [P: 1742
- overlaps 'FV2738' (group) rect [P: 640
- overlaps 'FV2739' (group) rect [P: 652
- overlaps 'FV2741' (group) rect [P: 3442
- overlaps 'FV2742' (group) rect [P: 2068
- overlaps 'FV2743' (group) rect [P: 2100
- overlaps 'FV2744' (group) rect [P: 798
- overlaps 'BBT2747' (group) rect [P: 1707
- overlaps 'FV2745' (group) rect [P: 412
- overlaps 'FV2748' (group) rect [P: 2042
- overlaps 'FV2746' (group) rect [P: 1020
- overlaps 'FV2749' (group) rect [P: 921
- overlaps 'FV2750' (group) rect [P: 1448
- overlaps 'FV2751' (group) rect [P: 1480
- overlaps 'FV2752' (group) rect [P: 1106
- overlaps 'BBT2753' (group) rect [P: 426
- overlaps 'FV2754' (group) rect [P: 1599
- overlaps 'FV2755' (group) rect [P: 1156
- overlaps 'FV2756' (group) rect [P: 748
- overlaps 'FV2757' (group) rect [P: 640
- overlaps 'FV2758' (group) rect [P: 175
- overlaps 'FV2760' (group) rect [P: 1597
- overlaps 'FV2761' (group) rect [P: 583
- overlaps 'BBT2759' (group) rect [P: 621
- overlaps 'BBT2766' (group) rect [P: 246
- overlaps 'FV2762' (group) rect [P: 865
- overlaps 'FV2763' (group) rect [P: 1174
- overlaps 'FV2764' (group) rect [P: 1008
- overlaps 'FV2765' (group) rect [P: 1040
- overlaps 'FV2767' (group) rect [P: 848
- overlaps 'FV2768' (group) rect [P: 336
- overlaps 'FV2769' (group) rect [P: 336
- overlaps 'FV2770' (group) rect [P: 176
- overlaps 'FV2771' (group) rect [P: 301
- overlaps 'BBT2772' (group) rect [P: 255
- overlaps 'FV2773' (group) rect [P: 199
- overlaps 'FV2774' (group) rect [P: 586
- overlaps 'FV2775' (group) rect [P: 336
- overlaps 'FV2776' (group) rect [P: 84
- overlaps 'FV2777' (group) rect [P: 248
- overlaps 'FV2778' (group) rect [P: 473
- overlaps 'BBT2779' (group) rect [P: 93
- overlaps 'FV2780' (group) rect [P: 260
- overlaps 'FV2781' (group) rect [P: 492
- overlaps 'FV2782' (group) rect [P: 496
- overlaps 'FV2783' (group) rect [P: 73
- overlaps 'FV2784' (group) rect [P: 9
- overlaps 'BBT2785' (group) rect [P: 78
- overlaps 'FV2787' (group) rect [P: 285
- overlaps 'FV2788' (group) rect [P: 261
- overlaps 'FV2789' (group) rect [P: 184
- overlaps 'FV2790' (group) rect [P: 30
- overlaps 'FV2791' (group) rect [P: 211
- overlaps 'BBT2792' (group) rect [P: 10
- overlaps 'FV2793' (group) rect [P: 45
- overlaps 'FV2794' (group) rect [P: 24
- overlaps 'FV2795' (group) rect [P: 6
- overlaps '@StaticBody2D@8659' (group) rect [P: 2491
- overlaps 'BBT2799' (group) rect [P: 338
- overlaps 'FV2798' (group) rect [P: 1783
- overlaps '@StaticBody2D@8657' (group) rect [P: 351
- overlaps 'FV2800' (group) rect [P: 499
- overlaps 'FV2802' (group) rect [P: 853
- overlaps 'FV2803' (group) rect [P: 136
- overlaps 'FV2804' (group) rect [P: 1820
- overlaps 'FV2806' (group) rect [P: 117
- overlaps 'FV2801' (group) rect [P: 224
- overlaps 'FV2807' (group) rect [P: 82
- overlaps 'FV2808' (group) rect [P: 702
- overlaps 'BBT2805' (group) rect [P: 52
- overlaps 'FV2809' (group) rect [P: 683
- overlaps 'FV2810' (group) rect [P: 705
- overlaps 'BBT2811' (group) rect [P: 298
- overlaps 'FV2812' (group) rect [P: 307
- overlaps 'FV2813' (group) rect [P: 224
- overlaps 'FV2814' (group) rect [P: 105
- overlaps 'FV2815' (group) rect [P: 40
- overlaps 'FV2818' (group) rect [P: 2322
- overlaps 'BBT2819' (group) rect [P: 784
- overlaps 'FV2820' (group) rect [P: 467
- overlaps 'FV2821' (group) rect [P: 120
- overlaps 'FV2822' (group) rect [P: 938
- overlaps 'FV2823' (group) rect [P: 561
- overlaps 'FV2824' (group) rect [P: 383
- overlaps 'BBT2825' (group) rect [P: 584
- overlaps 'FV2826' (group) rect [P: 273
- overlaps 'FV2827' (group) rect [P: 332
- overlaps 'FV2828' (group) rect [P: 60
- overlaps 'FV2829' (group) rect [P: 160
- overlaps 'FV2830' (group) rect [P: 12
- overlaps 'FV2835' (group) rect [P: 294
- overlaps 'FV2837' (group) rect [P: 321
- overlaps 'FV2838' (group) rect [P: 214
- overlaps 'BBT2836' (group) rect [P: 136
- overlaps 'FV2839' (group) rect [P: 20
- overlaps 'FV2840' (group) rect [P: 699
- overlaps 'FV2841' (group) rect [P: 578
- overlaps 'FV2843' (group) rect [P: 204
- overlaps 'BBT2842' (group) rect [P: 6
- overlaps 'FV2844' (group) rect [P: 100
- overlaps 'FV2845' (group) rect [P: 290
- overlaps 'FV2846' (group) rect [P: 445
- overlaps 'FV2847' (group) rect [P: 34
- overlaps 'BBT2848' (group) rect [P: 72
- overlaps 'FV2850' (group) rect [P: 255
- overlaps 'FV2851' (group) rect [P: 744
- overlaps 'FV2852' (group) rect [P: 630
- overlaps 'FV2853' (group) rect [P: 119
- overlaps 'FV2861' (group) rect [P: 203
- overlaps 'FV2863' (group) rect [P: 118
- overlaps 'BBT2862' (group) rect [P: 96
- overlaps 'FV2864' (group) rect [P: 18
- overlaps 'FV2865' (group) rect [P: 110
- overlaps 'FV2866' (group) rect [P: 44
- overlaps 'FV2869' (group) rect [P: 118
- overlaps 'BBT2868' (group) rect [P: 98
- overlaps 'FV2870' (group) rect [P: 274
- overlaps 'FV2871' (group) rect [P: 80
- overlaps 'FV2872' (group) rect [P: 264
- overlaps 'FV2873' (group) rect [P: 306
- overlaps 'FV2879' (group) rect [P: 378
- overlaps 'BBT2880' (group) rect [P: 88
- overlaps 'FV2881' (group) rect [P: 823
- overlaps 'BBT2882' (group) rect [P: 274
- overlaps 'FV2883' (group) rect [P: 326
- overlaps 'FV2884' (group) rect [P: 454
- overlaps 'FV2886' (group) rect [P: 406
- overlaps 'FV2887' (group) rect [P: 42
- overlaps 'BBT2885' (group) rect [P: 44
- overlaps 'BBT2888' (group) rect [P: 234
- overlaps 'FV2889' (group) rect [P: 277
- overlaps 'FV2890' (group) rect [P: 246
- overlaps 'BBT2891' (group) rect [P: 22
- overlaps 'FV2892' (group) rect [P: 176
- overlaps 'FV2893' (group) rect [P: 2
- overlaps 'FV2920' (group) rect [P: 411
- overlaps 'BBT2921' (group) rect [P: 5
- overlaps 'FV2922' (group) rect [P: 463
- overlaps 'FV2923' (group) rect [P: 129
- overlaps 'BBT2924' (group) rect [P: 6
- overlaps 'FV2925' (group) rect [P: 794
- overlaps 'FV2926' (group) rect [P: 974
- overlaps 'FV2927' (group) rect [P: 256
- overlaps 'FV2929' (group) rect [P: 68
- overlaps 'FV2930' (group) rect [P: 68
- overlaps 'FV2931' (group) rect [P: 10
- overlaps 'FV2943' (group) rect [P: 411
- overlaps 'BBT2944' (group) rect [P: 5
- overlaps 'FV2945' (group) rect [P: 463
- overlaps 'FV2946' (group) rect [P: 129
- overlaps 'BBT2947' (group) rect [P: 6
- overlaps 'FV2948' (group) rect [P: 794
- overlaps 'FV2949' (group) rect [P: 974
- overlaps 'FV2950' (group) rect [P: 256
- overlaps 'FV2952' (group) rect [P: 68
- overlaps 'FV2953' (group) rect [P: 68
- overlaps 'FV2954' (group) rect [P: 10
- overlaps 'FV2966' (group) rect [P: 1998
- overlaps 'BBT2967' (group) rect [P: 1174
- overlaps 'FV2968' (group) rect [P: 2690
- overlaps 'FV2969' (group) rect [P: 954
- overlaps 'FV2970' (group) rect [P: 353
- overlaps 'BBT2973' (group) rect [P: 707
- overlaps 'FV2971' (group) rect [P: 1077
- overlaps 'FV2972' (group) rect [P: 897
- overlaps 'FV2974' (group) rect [P: 822
- overlaps 'FV2975' (group) rect [P: 192
- overlaps 'FV2976' (group) rect [P: 356
- overlaps 'FV2977' (group) rect [P: 12
- overlaps 'FV2983' (group) rect [P: 52
- overlaps 'FV2985' (group) rect [P: 136
- overlaps 'BBT2984' (group) rect [P: 84
- overlaps 'FV2986' (group) rect [P: 539
- overlaps 'FV2987' (group) rect [P: 276
- overlaps 'FV2988' (group) rect [P: 51
- overlaps 'FV2989' (group) rect [P: 43
- overlaps 'BBT2990' (group) rect [P: 105
- overlaps 'FV2992' (group) rect [P: 315
- overlaps 'FV2993' (group) rect [P: 89
- overlaps 'FV2994' (group) rect [P: 8
- overlaps 'FV2995' (group) rect [P: 43
- overlaps 'FV3001' (group) rect [P: 52
- overlaps 'FV3003' (group) rect [P: 136
- overlaps 'BBT3002' (group) rect [P: 84
- overlaps 'FV3004' (group) rect [P: 539
- overlaps 'FV3005' (group) rect [P: 276
- overlaps 'FV3006' (group) rect [P: 51
- overlaps 'FV3007' (group) rect [P: 43
- overlaps 'BBT3008' (group) rect [P: 105
- overlaps 'FV3010' (group) rect [P: 315
- overlaps 'FV3011' (group) rect [P: 89
- overlaps 'FV3012' (group) rect [P: 8
- overlaps 'FV3013' (group) rect [P: 43

## Log
```
Movable fixtures on the floor: ["CipPump", "WaterStation", "HeatExchanger", "DEFilter1", "SwingPanelA", "SwingPanelB", "GrainScale"]
Lines: [&"Bottler", &"CanLine"]  brewhouse: 5  bounds: [P: (30.0, 30.0), S: (1055.0, 1150.0)]
  BH 5  lines<=t0 +0 can  normal 5 BBL (fill 5, x1 high) + BBT 5 -> 10.0 bbl/day  [brewhouse]
  BH 5  lines<=t0 +0 can  stubby 5 BBL (fill 5, x1 high) + BBT 5 -> 10.0 bbl/day  [brewhouse]
  BH 5  lines<=t0 +0 can  horizontal 5 BBL (fill 5, x5 high) + BBT 5 -> 10.0 bbl/day  [brewhouse]
shot A_005bbl.png
  BH 15  lines<=t0 +0 can  normal 15 BBL (fill 15, x1 high) + BBT 15 -> 30.0 bbl/day  [brewhouse]
  BH 15  lines<=t0 +0 can  normal 30 BBL (fill 30, x1 high) + BBT 30 -> 30.0 bbl/day  [brewhouse]
  BH 15  lines<=t0 +0 can  stubby 15 BBL (fill 15, x1 high) + BBT 15 -> 30.0 bbl/day  [brewhouse]
  BH 15  lines<=t0 +0 can  stubby 30 BBL (fill 30, x1 high) + BBT 30 -> 30.0 bbl/day  [brewhouse]
  BH 15  lines<=t0 +0 can  horizontal 15 BBL (fill 15, x4 high) + BBT 15 -> 30.0 bbl/day  [brewhouse]
  BH 15  lines<=t0 +0 can  horizontal 30 BBL (fill 30, x4 high) + BBT 30 -> 30.0 bbl/day  [brewhouse]
shot A_015bbl.png
  BH 30  lines<=t1 +0 can  normal 30 BBL (fill 30, x1 high) + BBT 30 -> 68.2 bbl/day  [fermentors (floor space)]
  BH 30  lines<=t1 +0 can  normal 100 BBL (fill 90, x1 high) + BBT 100 -> 90.0 bbl/day  [brewhouse]
  BH 30  lines<=t1 +0 can  stubby 30 BBL (fill 30, x1 high) + BBT 30 -> 73.6 bbl/day  [fermentors (floor space)]
  BH 30  lines<=t1 +0 can  stubby 100 BBL (fill 90, x1 high) + BBT 100 -> 90.0 bbl/day  [brewhouse]
  BH 30  lines<=t1 +0 can  horizontal 30 BBL (fill 30, x4 high) + BBT 30 -> 90.0 bbl/day  [brewhouse]
  BH 30  lines<=t1 +0 can  horizontal 60 BBL (fill 60, x3 high) + BBT 100 -> 90.0 bbl/day  [brewhouse]
shot A_030bbl.png
  BH 50  lines<=t2 +0 can  normal 50 BBL (fill 50, x1 high) + BBT 50 -> 22.7 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 27.3 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  stubby 50 BBL (fill 50, x1 high) + BBT 50 -> 27.3 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 36.4 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  horizontal 60 BBL (fill 50, x3 high) + BBT 50 -> 54.5 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 50  lines<=t2 +0 can  normal 50 BBL (fill 50, x1 high) + BBT 50 -> 22.7 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 27.3 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  stubby 50 BBL (fill 50, x1 high) + BBT 50 -> 27.3 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 36.4 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  horizontal 60 BBL (fill 50, x3 high) + BBT 50 -> 40.9 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t2 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 50  lines<=t1 +0 can  normal 50 BBL (fill 50, x1 high) + BBT 50 -> 90.9 bbl/day  [fermentors (floor space)]
  BH 50  lines<=t1 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 50  lines<=t1 +0 can  stubby 50 BBL (fill 50, x1 high) + BBT 50 -> 100.0 bbl/day  [bright tanks (floor space)]
  BH 50  lines<=t1 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 50  lines<=t1 +0 can  horizontal 60 BBL (fill 50, x3 high) + BBT 50 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 50  lines<=t1 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
shot A_050bbl.png
  BH 100  lines<=t3 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  normal 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  stubby 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  horizontal 240 BBL (fill 200, x2 high) + BBT 250 -> 0.0 bbl/day  [fermentors (floor space)]
  BH 100  lines<=t3 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  normal 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  stubby 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t3 +0 can  horizontal 240 BBL (fill 200, x2 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  normal 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  stubby 250 BBL (fill 200, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t2 +0 can  horizontal 240 BBL (fill 200, x2 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 100  lines<=t1 +0 can  normal 100 BBL (fill 100, x1 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 100  lines<=t1 +0 can  normal 250 BBL (fill 200, x1 high) + BBT 250 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 100  lines<=t1 +0 can  stubby 100 BBL (fill 100, x1 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 100  lines<=t1 +0 can  stubby 250 BBL (fill 200, x1 high) + BBT 250 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 100  lines<=t1 +0 can  horizontal 120 BBL (fill 100, x3 high) + BBT 100 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 100  lines<=t1 +0 can  horizontal 240 BBL (fill 200, x2 high) + BBT 250 -> 110.3 bbl/day  [packaging (lines below top tier)]
shot A_100bbl.png
  BH 250  lines<=t4 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t4 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t4 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t4 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t4 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t4 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t3 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t3 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t2 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t2 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 0.0 bbl/day  [bright tanks (floor space)]
  BH 250  lines<=t1 +0 can  normal 250 BBL (fill 250, x1 high) + BBT 250 -> 110.3 bbl/day  [packaging (lines below top tier)]
  BH 250  lines<=t1 +0 can  stubby 250 BBL (fill 250, x1 high) + BBT 250 -> 110.3 bbl/day  [packaging (lines below top tier)]
shot A_250bbl.png
Claimed 626 squares over the property ($237880 at $380 each)
Floor bounds now [P: (-160.0, -60.0), S: (3840.0, 2240.0)] (626 expansion squares)
MAX FOOTPRINT: 626 squares claimed, floor bounds [P: (-160.0, -60.0), S: (3840.0, 2240.0)]
BH 5: floor is not the limit (brewhouse) — no expansion needed
BH 15: floor is not the limit (brewhouse) — no expansion needed
BH 30: floor is not the limit (brewhouse) — no expansion needed
shot B_050bbl_max_footprint.png
BH 50 on max footprint: 200.0 / 188.7 bbl/day [brewhouse]
shot B_100bbl_max_footprint.png
BH 100 on max footprint: 400.0 / 391.9 bbl/day [brewhouse]
shot B_250bbl_max_footprint.png
BH 250 on max footprint: 1248.4 / 812.9 bbl/day [packaging]
shot C_100bbl_original_brewery.png
BH 100 original floor (lines in cellar): FV 327 / BBT 300 bbl/day
shot C_250bbl_original_brewery.png
BH 250 original floor (lines in cellar): FV 295 / BBT 375 bbl/day
shot C_100bbl_original_cellar.png
BH 100 (original floor) tank farm: 6 modules, 4 FV 250 + 1 BBT 250 -> 392 bbl/day [packaging (top-tier lines)]
shot C_250bbl_original_cellar.png
BH 250 (original floor) tank farm: 9 modules, 6 FV 1000 + 1 BBT 1000 -> 813 bbl/day [packaging (top-tier lines)]
shot B_max_footprint_outside.png
outside: covered ["Paved", "BusStopLbl", "SiloYard", "Farm", "Parking", "LoadingDock", "MaltHouse", "Pelletizer", "Forest", "Nursery", "DeliveryVan"]
```