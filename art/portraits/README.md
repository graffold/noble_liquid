# Portrait busts

Drop faceted portrait PNGs here. The dialogue system (`PortraitDialogue`) loads them
automatically by filename — no code change needed. Until a file exists, that character
shows a placeholder bust (accent-tinted panel + initials).

## Filename rule
`res://art/portraits/<slug>.png`, where `<slug>` = the character's display name,
lowercased, with every run of non-letters/digits collapsed to a single `_`.

Variants (facial hair, etc.): `res://art/portraits/<slug>_<variant>.png`.

Recommended size: square, ~336×336 (2× the 168px in-game frame) so it stays crisp.
Transparent or faceted-green background both work.

## Current cast (from npc_directory.gd)
| Character            | File                       |
|---------------------|----------------------------|
| Player (MC)         | `player.png`               |
| Taproom Ron         | `taproom_ron.png`          |
| Taproom Liz         | `taproom_liz.png`          |
| Farmer Otis         | `farmer_otis.png`          |
| Brad                | `brad.png`                 |
| Hipster Warwick     | `hipster_warwick.png`      |
| Hipster Thuban      | `hipster_thuban.png`       |
| Leslie              | `leslie.png`               |
| Theo                | `theo.png`                 |
| Shopkeeper Clara    | `shopkeeper_clara.png`     |
| Dr. Aris Thorne     | `dr_aris_thorne.png`       |
| Moss 'Misty' Rivers | `moss_misty_rivers.png`    |
| Silas 'Chip' Oakwell| `silas_chip_oakwell.png`   |
| Ember 'Flare' Vane  | `ember_flare_vane.png`     |
| Jax 'Anvil' Sterling| `jax_anvil_sterling.png`   |

## MC variants (the four reference busts)
`player_mustache.png`, `player_beard.png`, `player_clean.png`, `player_bald.png`
— pass the variant name to `PortraitDialogue.say("player", lines, "", "beard")`, or set
an NPC's `portrait_variant` export.
