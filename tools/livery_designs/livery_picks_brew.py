"""Brewing and Lauter picks: game id, name, and the design that was chosen."""
import livery_r2 as R
import hop_restyle as H
import livery_lauter as LL  # registers the Lauter designs
from livery_brew import D

FINAL = [
    ("hop", "Hop", lambda: H.hop("hop")),
    ("hop_long", "Hop long", lambda: H.hop("hop_long")),
    ("barley", "Barley", D["barley"]["C"][0]),
    ("pint", "Pint", D["pint"]["C"][0]),
    ("pint_glass", "Pint glass", D["pint_glass"]["C"][0]),
    ("barrel", "Barrel (kept)", lambda: R.existing("barrel")),
    ("barrel_side", "Barrel, side (new)", D["barrel"]["C"][0]),
    ("cask", "Cask", D["cask"]["A"][0]),
    ("mash_paddle", "Mash paddle", D["mash_paddle"]["R2"][0]),
    ("fermentor_vertical", "Fermenter upright", D["fermentor_vertical"]["A2"][0]),
    ("fermentor_horizontal", "Fermenter lying", D["fermentor_horizontal"]["A2"][0]),
    ("brewhouse", "Brewhouse", D["brewhouse"]["B"][0]),
    ("tri_clamp", "Tri-clamp", D["tri_clamp"]["A"][0]),
    ("tri_clamp_open", "Tri-clamp open (new)", D["tri_clamp"]["O1"][0]),
    ("beer_mug", "Beer mug", D["beer_mug"]["C"][0]),
    ("beer_mug_dimpled", "Dimpled mug (new)", D["beer_mug"]["A"][0]),
    ("bottle", "Bottle", D["bottle"]["A"][0]),
    ("can", "Can, 12 oz", D["can"]["T2"][0]),
    ("tap_fountain", "Tap tower", D["tap_fountain"]["A"][0]),
    ("side_pull_tap", "Side-pull tap", D["side_pull_tap"]["A"][0]),
    ("bottle_opener", "Bottle opener", D["bottle_opener"]["H"][0]),
    ("bottle_cap", "Bottle cap", D["bottle_cap"]["H"][0]),
    ("bottle_cap_plain", "Plain cap (new)", D["bottle_cap"]["P"][0]),
    ("lauter_plate", "Lauter logo (new)", D["lauter_plate"]["C"][0]),
    ("lauter_plate_round", "Lauter round logo (new)", D["lauter_plate"]["B"][0]),
    ("lauter_pint", "Lauter pint (new)", D["lauter_pint"]["A"][0]),
]
