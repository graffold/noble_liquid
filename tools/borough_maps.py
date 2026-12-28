#!/usr/bin/env python3
"""Draws the maps the game's Town Map shows: assets/maps/<borough>.png, and the whole valley

    python tools/borough_maps.py                 # all of them (needs node + playwright)
    python tools/borough_maps.py vista_point     # just one

Everything comes from data/boroughs.json: move a street or a landmark there and run
this again. The Heights' streets and stops are read from the 3D map itself, and
Crystal Oasis' loop from its script, so those two always match what you drive.
Style and small pictures are shared with tools/valley_map.py.
tests/test_borough_maps.py fails while the pictures are out of date.
"""
import base64
import hashlib
import json
import math
import pathlib
import random
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import valley_map as vm  # noqa: E402

ROOT = vm.ROOT
DATA = ROOT / "data" / "boroughs.json"
OUT = ROOT / "assets" / "maps"
STAMP = OUT / "drawn_from.json"
W, H = 1600, 1000
NAVY, GOLD, CREAM, RED = "#1b3342", "#f2cf7e", "#fbf5f0", "#a83c2c"
GROUND = {"maple_meadows": "#dcc98a", "the_heights": "#c9b7a8", "clonewood": "#d2cdb6", "vista_point": "#b7b3a0", "crystal_oasis": "#b5dccb"}
SHADOW = '<ellipse cx="4" cy="1" rx="{}" ry="5" fill="#1b3342" opacity=".25"/>'

# Landmark pictures: feet at 0,0, about 60 wide and 60 tall.
ICONS = {
    "home": SHADOW.format(40) + '<path d="M-34 0v-27l12-17h26l12 17V0z" fill="#a83c2c"/><path d="M16 0v-27L4-44h14l14 17V0z" fill="#86301f"/><path d="M-20 0v-19h22V0M-20-19L2 0M2-19L-20 0" fill="none" stroke="#fbf5f0" stroke-width="3"/><path d="M36 0v-44q7-9 14 0V0z" fill="#c9ced0"/><path d="M-9-44v-18" stroke="#1b3342" stroke-width="2.5"/><path d="M-8-62l18 6-18 6z" fill="#f2cf7e"/>',
    "brewfarm": SHADOW.format(34) + '<path d="M-28 0v-22l9-13h20l9 13V0z" fill="#8b5a3c"/><path d="M-19 0v-15H1V0z" fill="#f2cf7e"/><path d="M14 0v-34q6-8 12 0V0zM29 0v-28q5-7 10 0V0z" fill="#c9ced0"/><path d="M22 0v-38q3 1 4 4V0zM35 0v-31q3 1 4 3V0z" fill="#98a2a6"/><path d="M-32-20l11-17h24l11 17-4 2-9-13h-20l-9 13z" fill="#5a3f2c"/>',
    "brewcity": SHADOW.format(34) + '<path d="M-30 0v-42h32V0z" fill="#3d5a6c"/><path d="M2 0v-30h28V0z" fill="#2b4352"/><path d="M-25-36h9v9h-9zM-12-36h9v9h-9z" fill="#f2cf7e"/><path d="M-26 0v-20h24V0z" fill="#a9d0e0"/><path d="M-21 0v-13q3-4 6 0V0zM-12 0v-13q3-4 6 0V0z" fill="#d98a4a"/><path d="M7-23h18v11H7z" fill="#f2cf7e"/><path d="M-22-42v-10h16v10z" fill="#d8623a"/>',
    "brewworks": SHADOW.format(40) + '<path d="M-36 0v-22l12-10v10l12-10v10l12-10V0z" fill="#9a6250"/><path d="M-30-14h8v6h-8zM-17-14h8v6h-8z" fill="#f2cf7e"/><path d="M4 0v-40q6-8 12 0V0zM19 0v-40q6-8 12 0V0z" fill="#c9ced0"/><path d="M12 0v-43q3 1 4 4V0zM27 0v-43q3 1 4 4V0z" fill="#98a2a6"/><path d="M-34-22v-20h7v14z" fill="#7a4a3c"/>',
    "brewhouse": SHADOW.format(32) + '<path d="M-26 0v-24L-6-42l20 18V0z" fill="#efe6d3"/><path d="M-31-22L-6-46l25 24-4 4L-6-39l-21 21z" fill="#7d3b2c"/><path d="M-21 0v-16h18V0z" fill="#8b5a3c"/><path d="M2-16h8v8H2z" fill="#f2cf7e"/><path d="M18 0v-27q6-8 12 0V0z" fill="#d98a4a"/><path d="M26 0v-31q3 1 4 4V0z" fill="#b56a30"/>',
    "brewabbey": SHADOW.format(34) + '<path d="M-10 0v-24h40V0z" fill="#d9c7a6"/><path d="M-13-22L0-34h22l11 12z" fill="#4e5f6b"/><path d="M-30 0v-40h20V0z" fill="#c9b48e"/><path d="M-33-40l13-20 13 20z" fill="#4e5f6b"/><path d="M-20-60v-9M-24-65h8" stroke="#1b3342" stroke-width="2"/><path d="M-23-24v-8q3-4 6 0v8zM-4 0v-11q4-5 8 0V0zM12 0v-11q4-5 8 0V0z" fill="#6b4a32"/>',
    "brewglass": SHADOW.format(36) + '<path d="M-32 0v-34h38V0z" fill="#fffaf0"/><path d="M-28-4v-26H2v26z" fill="#a9d0e0"/><path d="M-24-4v-17q4-5 8 0v17zM-13-4v-17q4-5 8 0v17z" fill="#d98a4a"/><path d="M6 0v-24h26V0z" fill="#efe6d3"/><path d="M-36-34h46v-5h-46zM6-24h30v-4H6z" fill="#3a8b95"/><path d="M14 0v-14h10V0z" fill="#3a8b95"/>',
    "pub": SHADOW.format(28) + '<path d="M-24 0v-26L-2-42l22 16V0z" fill="#efe0c0"/><path d="M-28-24L-2-46l26 22-4 4L-2-39l-22 19z" fill="#5a3f2c"/><path d="M-24-20h44M-14 0v-20M10 0v-20" stroke="#5a3f2c" stroke-width="3"/><path d="M-9 0v-14H5V0z" fill="#8b5a3c"/><path d="M22-34h14" stroke="#1b3342" stroke-width="2.5"/><path d="M25-31h9v13h-9z" fill="#e3a345"/><path d="M24-34h11v5H24z" fill="#fffaf0"/><path d="M34-29q6 3 0 8" fill="none" stroke="#e3a345" stroke-width="2.5"/>',
    "shop": SHADOW.format(28) + '<path d="M-24 0v-34h46V0z" fill="#d2b48c"/><path d="M-20 0v-16H2V0z" fill="#a9d0e0"/><path d="M8 0v-16h10V0z" fill="#6b4a32"/><path d="M-28-17l4-12h46l4 12z" fill="#fffaf0"/><path d="M-28-17l4-12h8l-2 12zM-9-17l1-12h7v12zM8-17l-1-12h7l3 12z" fill="#a83c2c"/><path d="M-26-34h50v-5h-50z" fill="#8b5a3c"/>',
    "market": SHADOW.format(30) + '<path d="M-26 0v-18M26 0v-18M0 0v-18" stroke="#6b4a32" stroke-width="4"/><path d="M-32-17l8-14h48l8 14z" fill="#fffaf0"/><path d="M-32-17l8-14h10l-4 14zM-5-17l1-14h9v14zM18-17l-3-14h9l8 14z" fill="#5f9a55"/><path d="M-22 0v-8h18v8zM4 0v-8h18v8z" fill="#8b5a3c"/><circle cx="-17" cy="-10" r="4" fill="#d8623a"/><circle cx="-9" cy="-10" r="4" fill="#e3b54a"/><circle cx="9" cy="-10" r="4" fill="#a83c2c"/><circle cx="17" cy="-10" r="4" fill="#8fae5a"/>',
    "church": SHADOW.format(26) + '<path d="M-6 0v-24h30V0z" fill="#fffaf0"/><path d="M-8-22L2-34h16l9 12z" fill="#4e5f6b"/><path d="M-22 0v-36h16V0z" fill="#f0e6d6"/><path d="M-24-36l10-26 10 26z" fill="#4e5f6b"/><path d="M-14-62v-10M-18-68h8" stroke="#1b3342" stroke-width="2"/><path d="M-17-20v-8q3-4 6 0v8zM1-6v-10q3-4 6 0v10zM12-6v-10q3-4 6 0v10z" fill="#5a63c0"/>',
    "campus": SHADOW.format(34) + '<path d="M-32 0v-24h64V0z" fill="#a5523f"/><path d="M-13 0v-28h26V0z" fill="#fbf5f0"/><path d="M-17-28L0-40l17 12z" fill="#fbf5f0" stroke="#7d3b2c" stroke-width="2"/><path d="M-9-2v-23M-3-2v-23M3-2v-23M9-2v-23" stroke="#c9b7a8" stroke-width="3"/><path d="M-27-18h8v9h-8zM19-18h8v9h-8z" fill="#f2cf7e"/><path d="M-4-40v-10h8v10z" fill="#a5523f"/><path d="M-6-50l6-9 6 9z" fill="#3a8b95"/>',
    "dome": SHADOW.format(26) + '<path d="M-20 0v-18h40V0z" fill="#a5523f"/><path d="M-22-18a22 22 0 0 1 44 0z" fill="#c9ced0"/><path d="M4-39l20-15 5 7-19 13z" fill="#5f7686"/><path d="M-5 0v-11H5V0z" fill="#fbf5f0"/>',
    "stadium": SHADOW.format(44) + '<ellipse cy="-15" rx="42" ry="20" fill="#8a9399"/><path d="M-42-15v9a42 20 0 0 0 84 0v-9z" fill="#667178"/><ellipse cy="-17" rx="35" ry="15" fill="#a83c2c"/><ellipse cy="-15" rx="24" ry="9" fill="#7fae67"/><path d="M0-24v18M-15-22v14M15-22v14" stroke="#fbf5f0" stroke-width="1.5"/><path d="M-38-22v-26M38-22v-26" stroke="#3a3a3a" stroke-width="3"/><path d="M-45-54h14v7h-14zM31-54h14v7H31z" fill="#f2cf7e"/>',
    "hall": SHADOW.format(30) + '<path d="M-26 0v-20h52V0z" fill="#fffaf0"/><path d="M-30-20L0-40l30 20z" fill="#5f7686"/><path d="M-6 0v-14H6V0z" fill="#a83c2c"/><path d="M-20-13h8v7h-8zM12-13h8v7h-8z" fill="#f2cf7e"/><circle cy="-26" r="4" fill="#f2cf7e"/>',
    "ferris": '<g transform="scale(1.7)"><use href="#ferris"/></g>',
    "cave": SHADOW.format(34) + '<path d="M-40 0l14-34 14 8L2-56l20 26 18 30z" fill="#8a9399"/><path d="M2-56l20 26 18 30H14z" fill="#667178"/><path d="M-14 0v-14q12-18 24 0V0z" fill="#1b2a33"/><path d="M-14 0v-14q12-18 24 0V0" fill="none" stroke="#8b5a3c" stroke-width="4"/>',
    "bridge": '<path d="M-36 2q36 14 72 0v10q-36 10-72 0z" fill="#4d93b3"/><path d="M-32 0v-22h64V0z" fill="#a83c2c"/><path d="M-37-20l8-14h58l8 14z" fill="#5a3f2c"/><path d="M-12 0v-13q12-10 24 0V0z" fill="#3a2d28"/><path d="M-26-16v12M-20-16v12M20-16v12M26-16v12" stroke="#7d2d20" stroke-width="2"/>',
    "sugar": SHADOW.format(28) + '<path d="M-24 0v-18L0-34l24 16V0z" fill="#8b5a3c"/><path d="M-28-16L0-37l28 21-3 4L0-31l-25 19z" fill="#5a3f2c"/><path d="M-6 0v-13H6V0z" fill="#f2cf7e"/><path d="M4-34q8-8 0-15t4-14" fill="none" stroke="#fbf5f0" stroke-width="5" stroke-linecap="round" opacity=".9"/>',
    "windmill": SHADOW.format(20) + '<path d="M-12 0l5-34H7l5 34z" fill="#efe0c0"/><path d="M-9-34q9-11 18 0z" fill="#7d3b2c"/><path d="M-4 0v-10h8V0z" fill="#6b4a32"/><g stroke="#6b4a32" stroke-width="2.5" fill="#fffaf0"><path d="M0-36l22-20 5 6L0-36zM0-36l20 22-6 5L0-36zM0-36l-22 20-5-6L0-36zM0-36l-20-22 6-5L0-36z"/></g>',
    "yard": SHADOW.format(38) + '<path d="M-34 0v-20h36V0z" fill="#5f7686"/><path d="M-34-20q18-13 36 0z" fill="#46596a"/><path d="M-26 0v-13h18V0z" fill="#d8623a"/><path d="M16 0v-52M8-52h30M16-52l-8 7M32-52v16" stroke="#e3a345" stroke-width="4" fill="none"/><path d="M26-36h12v6H26z" fill="#c9ced0"/><path d="M8-2h28M10-7h24" stroke="#98a2a6" stroke-width="4"/>',
    "grain": SHADOW.format(32) + '<path d="M-28 0v-38q8-10 16 0V0zM-10 0v-38q8-10 16 0V0zM8 0v-38q8-10 16 0V0z" fill="#e2d9c0"/><path d="M-17 0v-42q4 1 5 4V0zM1 0v-42q4 1 5 4V0zM19 0v-42q4 1 5 4V0z" fill="#b9ae90"/><path d="M-26-52h46v6h-46z" fill="#7d3b2c"/><path d="M24 0v-16h12V0z" fill="#9a6250"/>',
    "mall": SHADOW.format(44) + '<path d="M-42 0v-26h84V0z" fill="#efe6d3"/><path d="M-42-26h84v8h-84z" fill="#a83c2c"/><path d="M-14 0v-14h28V0z" fill="#a9d0e0"/><path d="M-9-34H6l4 11H-6z" fill="#f2cf7e" stroke="#1b3342" stroke-width="2"/><path d="M-13-37h4l1 4" fill="none" stroke="#1b3342" stroke-width="2"/><circle cx="-4" cy="-20" r="2.5" fill="#1b3342"/><circle cx="7" cy="-20" r="2.5" fill="#1b3342"/>',
    "cantower": SHADOW.format(18) + '<path d="M-12 0l4-32M12 0L8-32M-11-9L10-22M11-9L-10-22" stroke="#667178" stroke-width="3" fill="none"/><path d="M-14-32v-28h28v28q-14 7-28 0z" fill="#f4f1ea"/><path d="M-14-54q14 7 28 0v15q-14 7-28 0z" fill="#1f4fa0"/><ellipse cy="-60" rx="14" ry="5" fill="#c9ced0"/><circle cy="-43" r="5" fill="#f2cf7e"/>',
    "bowling": SHADOW.format(34) + '<path d="M-34 0v-22h52V0z" fill="#5a63a0"/><path d="M-34-22h52v6h-52z" fill="#f5b5a8"/><path d="M-14 0v-11h14V0z" fill="#f2cf7e"/><path d="M22 0q-6-14 2-25-3-12 4-14 7 2 4 14 8 11 2 25z" fill="#fffaf0" stroke="#c9ced0" stroke-width="1"/><path d="M24-27h9" stroke="#a83c2c" stroke-width="3"/>',
    "ball": '<path d="M0 4L-36-20Q0-58 36-20z" fill="#7fae67"/><path d="M0 4l-15-11L0-19l15 12z" fill="#c89a62"/><path d="M0-1l-8-6 8-6 8 6z" fill="#7fae67"/><path d="M0 4L-36-20M0 4l36-24" stroke="#fbf5f0" stroke-width="2"/><path d="M-36-20Q0-58 36-20" fill="none" stroke="#46596a" stroke-width="3"/>',
    "gallery": SHADOW.format(32) + '<path d="M-28 0v-28h56V0z" fill="#efe6d3"/><path d="M-32-28l14-13v13zM-14-28L0-41v13zM4-28l14-13v13z" fill="#4e5f6b"/><path d="M-23-4v-18h20v18z" fill="#a9d0e0"/><path d="M-20-6q-2-9 3-12 5 3 3 12z" fill="#d8623a"/><path d="M-11-6q-1-6 2-8 4 2 2 8z" fill="#7a5ac0"/><path d="M6 0v-18h14V0z" fill="#3a8b95"/>',
    "kiln": SHADOW.format(30) + '<path d="M-28 0v-18h24V0z" fill="#9a6250"/><path d="M-4 0v-20L6-46h10l10 26V0z" fill="#b8703f"/><path d="M12-46h4l10 26V0H16z" fill="#94552c"/><path d="M4-46h14v-6H4z" fill="#6b4a32"/><path d="M11-54q7-6 1-12" fill="none" stroke="#fbf5f0" stroke-width="5" stroke-linecap="round" opacity=".9"/><path d="M5 0v-11q6-7 12 0V0z" fill="#f2cf7e"/><path d="M-31-17l6-10h18l5 10z" fill="#5a3f2c"/>',
    "lookout": SHADOW.format(20) + '<path d="M-13 0l5-34M13 0L8-34M-12-7l21-14M12-7L-9-21" stroke="#6b4a32" stroke-width="3.5"/><path d="M-17-34h34v-11h-34z" fill="#8b5a3c"/><path d="M-13-45h26v-9h-26z" fill="#a9d0e0"/><path d="M-20-53L0-68l20 15z" fill="#4e5f6b"/>',
    "amphi": '<g fill="none" stroke-linecap="round"><path d="M-32-22a34 24 0 0 0 64 0" stroke="#8f938c" stroke-width="7"/><path d="M-22-23a23 16 0 0 0 44 0" stroke="#a9aca3" stroke-width="7"/><path d="M-12-24a12 8 0 0 0 24 0" stroke="#c6c8be" stroke-width="6"/></g><path d="M-14-26h28v-5h-28z" fill="#8b5a3c"/><path d="M-14-31q14-19 28 0z" fill="#fffaf0" stroke="#8b5a3c" stroke-width="2"/>',
    "fountain": '<ellipse cy="-4" rx="28" ry="12" fill="#c9ced0"/><ellipse cy="-6" rx="23" ry="9" fill="#4d93b3"/><path d="M-3-6v-20h6v20z" fill="#e6e2d6"/><ellipse cy="-25" rx="11" ry="4" fill="#e6e2d6"/><path d="M0-28q-3-18-15-8M0-28q3-18 15-8M0-28v-16" fill="none" stroke="#a9d0e0" stroke-width="3" stroke-linecap="round"/>',
    "club": SHADOW.format(38) + '<path d="M-36 0v-24h72V0z" fill="#fffaf0"/><path d="M-40-24h80l-8-12h-64z" fill="#2f6b58"/><path d="M-15-24L0-46l15 22z" fill="#fffaf0" stroke="#2f6b58" stroke-width="3"/><path d="M-11 0v-22M-4 0v-22M4 0v-22M11 0v-22" stroke="#d9cfb8" stroke-width="3"/><path d="M-30-17h9v10h-9zM21-17h9v10h-9z" fill="#d9a447"/>',
    "resort": SHADOW.format(34) + '<path d="M-30 0v-46h26V0zM-4 0v-34h34V0z" fill="#fffaf0"/><path d="M-32-46h30v-5h-30zM-4-34h36v-5H-4z" fill="#3a8b95"/><g fill="#a9d0e0"><path d="M-26-40h6v7h-6zM-15-40h6v7h-6zM-26-28h6v7h-6zM-15-28h6v7h-6zM-26-16h6v7h-6zM-15-16h6v7h-6zM2-28h7v7H2zM14-28h7v7h-7zM2-16h7v7H2zM14-16h7v7h-7z"/></g><path d="M34 0v-18" stroke="#6b4a32" stroke-width="3"/><path d="M34-18q-12-7-12 3 6-5 12-3 6-2 12 3 0-10-12-3z" fill="#5f9a55"/>',
    "marina": '<path d="M-38-3h76" stroke="#8b5a3c" stroke-width="7"/><path d="M-30-3v13M-10-3v13M10-3v13M30-3v13" stroke="#6b4a32" stroke-width="4"/><g transform="translate(-20 -7) scale(1.5)"><use href="#boat"/></g><g transform="translate(16 -7) scale(1.9)"><use href="#boat"/></g>',
    "garage": SHADOW.format(34) + '<path d="M-32 0v-26h64V0z" fill="#e6d9bf"/><path d="M-35-26h70v-7h-70z" fill="#22466a"/><path d="M-27 0v-18H-2V0zM3 0v-18h25V0z" fill="#46596a"/><path d="M-25-2v-7l4-6h13l4 6v7z" fill="#d8623a"/><path d="M5-2v-7l4-6h13l4 6v7z" fill="#f2cf7e"/><path d="M-20-9l2-4h7l2 4zM10-9l2-4h7l2 4z" fill="#a9d0e0"/>',
    "maze": '<path d="M-30-40h60V0h-60z" fill="#cfa03c"/><path d="M-26-36h52v32h-22M-26-36v32h12M-18-28h36v16h-26v-8h16M-18-28v16" fill="none" stroke="#5f8a3c" stroke-width="5"/>',
    "duck": SHADOW.format(26) + '<path d="M-26-14q4 14 22 14h8q16 0 16-15 0-7-8-8 6-12-5-16-14-3-14 10 0 9-7 11-6 1-12 4z" fill="#f2cf7e"/><path d="M16-33l14 5-13 4z" fill="#d8623a"/><circle cx="11" cy="-32" r="2.5" fill="#1b3342"/><path d="M-10-12q9 9 18 0" fill="none" stroke="#cfa03c" stroke-width="3"/>',
    "oval": '<ellipse cy="-14" rx="40" ry="18" fill="#a9744a"/><ellipse cy="-14" rx="22" ry="8" fill="#8fae5a"/><ellipse cy="-14" rx="31" ry="13" fill="none" stroke="#fbf5f0" stroke-width="2" stroke-dasharray="6 6"/>',
    "screen": SHADOW.format(32) + '<path d="M-22 0v-20M22 0v-20" stroke="#4a4038" stroke-width="4"/><path d="M-32-52h64v34h-64z" fill="#1b3342"/><path d="M-28-48h56v26h-56z" fill="#fbf5f0"/><path d="M-6-43l14 8-14 8z" fill="#a83c2c"/>',
    "carwash": SHADOW.format(32) + '<path d="M-30 0v-34h60V0z" fill="#3a8b95"/><path d="M-18 0v-22h36V0z" fill="#1b3342"/><path d="M-12-22v18M-4-22v18M4-22v18M12-22v18" stroke="#f5b5a8" stroke-width="5"/><g fill="#fbf5f0"><circle cx="-18" cy="-42" r="6"/><circle cx="-6" cy="-47" r="8"/><circle cx="9" cy="-43" r="6"/><circle cx="20" cy="-49" r="4"/></g>',
    "hill": SHADOW.format(40) + '<path d="M-42 0q16-8 24-30t18-18 18 22 24 26z" fill="#7a6a5c"/><path d="M0-48q10 2 18 22t24 26H12q4-24-12-48z" fill="#5f5147"/><path d="M-22-4q12-14 18-12t10-16" fill="none" stroke="#efe0b8" stroke-width="3" stroke-dasharray="5 4"/>',
    "balloon": SHADOW.format(12) + '<path d="M-7-14L-16-34M7-14l9-20" stroke="#4a4038" stroke-width="2"/><path d="M-22-46a22 22 0 0 1 44 0q0 12-14 22H-8q-14-10-14-22z" fill="#a83c2c"/><path d="M-9-24q-6-24 1-43h16q7 19 1 43z" fill="#f2cf7e"/><path d="M-7-14H7v12H-7z" fill="#8b5a3c"/>',
    "echo": SHADOW.format(26) + '<path d="M-30 0l8-34 10 4L-6-46 4-20 8 0z" fill="#8a9399"/><g fill="none" stroke="#d8623a" stroke-width="4" stroke-linecap="round"><path d="M12-30q6 7 0 14M20-37q12 14 0 28M28-44q18 21 0 42"/></g>',
    "soapbox": '<path d="M-34 4L34-14V4z" fill="#8fae5a"/><g transform="rotate(-15) translate(0 -10)"><path d="M-22 0v-10h30l12 6V0z" fill="#a83c2c"/><path d="M-10-10v-8h4v8z" fill="#4a4038"/><circle cx="-14" cy="2" r="6" fill="#1b3342"/><circle cx="12" cy="2" r="6" fill="#1b3342"/><circle cx="-1" cy="-16" r="6" fill="#d2b48c"/></g>',
    "flag": SHADOW.format(22) + '<path d="M-20 0v-52M20 0v-52" stroke="#4a4038" stroke-width="4"/><path d="M-22-54h44v18h-44z" fill="#fbf5f0"/><path d="M-22-54h9v9h-9zM-4-54h9v9h-9zM14-54h8v9h-8zM-13-45h9v9h-9zM5-45h9v9H5z" fill="#1b3342"/>',
    "beach": '<ellipse cy="-2" rx="32" ry="9" fill="#efe0b8"/><path d="M2-2l-6-42" stroke="#6b4a32" stroke-width="3"/><path d="M-32-30q8-24 28-20 22-2 28 14z" fill="#d8623a"/><path d="M-14-33q0-14 10-17 10 2 10 14z" fill="#fbf5f0"/>',
    "seaplane": '<path d="M-26 0h22M4 0h22" stroke="#6b4a32" stroke-width="5" stroke-linecap="round"/><path d="M-14 0v-12M14 0v-12" stroke="#4a4038" stroke-width="3"/><path d="M-34-26l8 4h42q12 1 12 7t-12 5h-34q-10-2-16-16z" fill="#fbf5f0"/><path d="M-12-26h30v-5h-30z" fill="#a83c2c"/><path d="M8-22h10l4 5H8z" fill="#a9d0e0"/><path d="M30-26v22" stroke="#4a4038" stroke-width="3"/>',
    "deck": SHADOW.format(30) + '<path d="M-28 0v-48h56V0z" fill="#c9ced0"/><path d="M-28-6h56M-28-20h56M-28-34h56" stroke="#46596a" stroke-width="7"/><path d="M-8-62H8v14H-8z" fill="#1f4fa0"/><path d="M-2-50v-9h3q4 1 0 5h-3" fill="none" stroke="#fbf5f0" stroke-width="2"/>',
    "bowl": '<ellipse cy="-12" rx="36" ry="17" fill="#c9ced0"/><ellipse cy="-10" rx="28" ry="11" fill="#667178"/><g transform="translate(4 -20) rotate(-20)"><path d="M-15 0h30" stroke="#d8623a" stroke-width="5" stroke-linecap="round"/><circle cx="-9" cy="5" r="3" fill="#1b3342"/><circle cx="9" cy="5" r="3" fill="#1b3342"/></g>',
    "piano": SHADOW.format(26) + '<path d="M-24 0v-40h48V0z" fill="#7a5ac0"/><path d="M-28-22h56v9h-56z" fill="#fbf5f0"/><path d="M-20-22v5M-12-22v5M-4-22v5M4-22v5M12-22v5M20-22v5" stroke="#1b3342" stroke-width="4"/><circle cx="-8" cy="-31" r="4" fill="#f2cf7e"/><circle cx="8" cy="-31" r="4" fill="#f5b5a8"/>',
    "jump": "",
    "golf": '<ellipse cy="-4" rx="36" ry="15" fill="#7fae67"/><ellipse cx="6" cy="-6" rx="19" ry="8" fill="#9ccb7d"/><ellipse cx="-22" cy="-2" rx="8" ry="4" fill="#efe0b8"/><path d="M8-6v-38" stroke="#fbf5f0" stroke-width="3"/><path d="M9-44l20 7-20 7z" fill="#a83c2c"/>',
    "lighthouse": SHADOW.format(18) + '<path d="M-11 0l4-42H7l4 42z" fill="#fffaf0"/><path d="M-10-10l1.3-11h17.4l1.3 11zM-8-31l1-9H7l1 9z" fill="#a83c2c"/><path d="M-6-42v-10H6v10z" fill="#f2cf7e"/><path d="M-9-51L0-61l9 10z" fill="#1b3342"/><path d="M8-48l24-7v14z" fill="#f2cf7e" opacity=".5"/>',
}
STOP_ICON = {"pub": ("bar", "pub"), "dive_bar": ("bar", "pub"), "craft_bar": ("bar", "pub"), "restaurant": ("shop", "shop"),
             "market": ("shop", "market"), "bottle_shop": ("shop", "shop")}
KIND_COLOR = {"home": RED, "brewery": "#a9601f", "bar": "#6a4a8f", "shop": "#2f6b58", "landmark": NAVY, "fun": "#b0346a", "jump": "#c2481a"}


def boroughs():
    return {k: v for k, v in json.loads(DATA.read_text(encoding="utf-8")).items() if not k.startswith("_")}


def rel(res):
    return ROOT / res.replace("res://", "")


def streets(b):
    """Every street of a borough, the 3D map's own ones included: [{name, kind, pts}]."""
    out = list(b["roads"])
    if "streets_from" in b:
        h = json.loads(rel(b["streets_from"]).read_text(encoding="utf-8"))
        named = {tuple(v): k for k, v in h["road_names"].items()}
        out = [dict(r, name="") if r["name"] in h["road_names"] else r for r in out]      # one name per street
        out += [{"name": named.get((kind, i), ""), "kind": kind, "pts": pts}
                for kind in ("local", "main") for i, pts in enumerate(h["roads"][kind])]
        out.append({"name": "", "kind": "main", "pts": h["ring"] + h["ring"][:1]})
    if "loop_from" in b:
        out.append({"name": "Moon Lit Path", "kind": "main", "pts": loop(b)})
    return out


def loop(b):
    t = rel(b["loop_from"]).read_text(encoding="utf-8")
    scale = float(re.search(r"SCALE_XZ : float = ([\d.]+)", t)[1])
    body = t[t.index("const WAYPOINTS"):t.index("const SCALE_XZ")]
    pts = [(float(x) * scale, float(z) * scale) for x, z in re.findall(r"Vector3\(([-\d. ]+),[-\d. ]+,([-\d. ]+)\)", body)]
    pts = vm.smooth(pts, True)
    return pts + pts[:1]


def stops(b):
    """The places on the 3D map that data/boroughs.json doesn't list itself."""
    if "streets_from" not in b:
        return []
    h = json.loads(rel(b["streets_from"]).read_text(encoding="utf-8"))
    named = re.search(r'"the_heights":\s*\{(.*?)\},\n\t"clonewood"', (ROOT / "scripts/sales/venue_accounts.gd").read_text(encoding="utf-8"), re.S)[1]
    kind = {n: k for k, body in re.findall(r'"(\w+)": \[(.*?)\]', named, re.S) for n in re.findall(r'"([^"]+)"', body)}
    have = {s["name"] for s in b["spots"]}
    out = [{"name": s["name"], "at": s["pos"], "area": s["area"], "kind": STOP_ICON.get(kind.get(s["name"]), ("landmark", "market"))[0],
            "icon": STOP_ICON.get(kind.get(s["name"]), ("landmark", "market"))[1]} for s in h["stops"] if s["name"] not in have]
    return out + [{"name": s["name"], "at": s["pos"], "area": s["area"], "kind": "home", "icon": "brewhouse"} for s in h["taprooms"]]


def line(r):
    """A street the way it's drawn: the suburb's Elms are straight, everything else bends softly."""
    return vm.smooth(r["pts"]) if len(r["pts"]) > 2 and ("Elm" not in r["name"] or "curve" in r) else r["pts"]


def to_valley(b, p):
    vx, vy, k = b["valley"]
    return vx + p[0] * k, vy + p[1] * k


def build_svg(bid):
    b = boroughs()[bid]
    rng = random.Random(bid)
    k = W / 2 / b["half"][0]
    cx, cz = b["center"]
    city = bid == "the_heights"

    def at(p):
        return W / 2 + (p[0] - cx) * k, H / 2 + (p[1] - cz) * k
    o = []
    add = o.append
    ways = [dict(r, pts=[at(p) for p in (r["pts"] if city and r["kind"] != "shortcut" else line(r))]) for r in streets(b)]
    lines = [r["pts"] for r in ways]
    rail = vm.smooth([at(p) for p in b["rail"]]) if "rail" in b else []
    spots = [dict(s, xy=at(s["at"])) for s in b["spots"] + stops(b)]
    jumps = [(j, at(j["from"]), at(j["to"])) for j in b["jumps"]]
    spots += [{"name": j["name"], "kind": "jump", "icon": "jump", "xy": ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2 + 6), "tall": abs(q[1] - p[1]) > 2 * abs(q[0] - p[0])} for j, p, q in jumps]
    small = .62 if city else 1.0
    busy = lines + ([rail] if rail else [])
    water, lake, mountain, forest, yard = [], [], [], [], []
    if bid == "maple_meadows":
        water = [vm.smooth([(-20, 90), (180, 72), (420, 48), (608, 30), (900, 34), (1160, 52), (1500, 20), (1620, 10)]),
                 vm.smooth([(1500, 20), (1490, 260), (1510, 560), (1480, 800), (1500, 1020)])]
        mountain = vm.smooth([(1530, 330), (1620, 260), (1700, 600), (1620, 960), (1540, 880), (1520, 600)], True)
        forest = [(1230, 90), (1640, 60), (1640, 400), (1500, 425), (1400, 400), (1385, 300), (1330, 215)]
        yard = [(1345, 440), (1486, 440), (1486, 612), (1350, 612)]       # the brewery's own ground: no road runs through it
    elif bid == "vista_point":
        forest = [(-40, 1040), (-40, 900), (240, 870), (500, 850), (800, 880), (1100, 850), (1400, 800), (1640, 700), (1640, 1040)]
    elif bid == "clonewood":
        water = [vm.smooth([(1000, -20), (1180, 45), (1380, 70), (1500, 130), (1640, 170)])]
        forest = [(-40, -40), (760, -40), (640, 60), (300, 80), (-40, 120)]
    elif bid == "crystal_oasis":
        y = at((0, 272))[1]
        lake = vm.smooth([(-60, y + 30), (200, y + 14), (420, y - 4), (800, y - 2), (1100, y), (1260, y + 40), (1480, y + 10), (1660, y - 20), (1660, 1100), (-60, 1100)], True)
        forest = [(480, -40), (900, -40), (860, 24), (700, 40), (540, 28)]
    if forest:
        forest = vm.smooth(forest, True)

    # the forest trails walk in from the edge
    trails = []
    for g in b["gates"]:
        if "trail" in g["road"] or "track" in g["road"] or "promenade" in g["road"]:
            a = at(g["at"])
            end = min((p for w in lines for p in w), key=lambda p: math.dist(p, a))
            trails.append(vm.smooth([at(p) for p in g["path"]] if "path" in g else [a, ((a[0] + end[0]) / 2 + 26, (a[1] + end[1]) / 2 + 10), end]))
    busy = busy + trails

    # ground
    base = GROUND[bid]
    add(f'<rect width="{W}" height="{H}" fill="{base}"/>')
    for _ in range(150):
        add(f'<ellipse cx="{rng.uniform(0, W):.0f}" cy="{rng.uniform(0, H):.0f}" rx="{rng.uniform(40, 120):.0f}" ry="{rng.uniform(10, 30):.0f}" fill="{rng.choice([CREAM, NAVY])}" opacity=".05"/>')

    def near(p, gap):
        return any(vm.line_dist(p, w) < gap for w in busy + water)

    def taken(p, gap):
        """On a landmark, or the words under it?"""
        for s in spots:
            x, y = s["xy"]
            wide = max(34 * small, len(s["name"]) * (4.2 if city else 5.6))
            if abs(p[0] - x) < wide + gap and y - 58 * small - gap < p[1] < y + 26 + gap:
                return True
        return p[0] < 440 and p[1] < 130 or p[0] < 340 and p[1] > 940 or p[0] > 1470 and p[1] > 860
    if bid == "maple_meadows":                       # the crooked patchwork of fields
        crop = ["#e3b54a", "#cfa03c", "#8fae5a", "#a9bf69", "#d8c06a", "#b98f4b"]

        def corner(i, j):
            x, y = i * 150 + (j % 2) * 40, j * 104
            return x + 42 * vm.wobble(x * .9, y), y + 34 * vm.wobble(y * 1.1 + 300, x * .6)
        for j in range(-1, 11):
            for i in range(-1, 12):
                q = [corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)]
                c = vm.centroid(q)

                def quarter(q, c, deep):
                    q2 = [(v[0] + (c[0] - v[0]) * .08, v[1] + (c[1] - v[1]) * .08) for v in q]
                    tests = q2 + [vm.centroid([q2[n], q2[n - 1]]) for n in range(4)] + [c]
                    if any(near(v, 17) or taken(v, 4) or vm.inside(v, mountain) or vm.inside(v, forest) or vm.inside(v, yard) for v in tests):
                        if deep < 2:
                            m = [vm.centroid([q[n], q[(n + 1) % 4]]) for n in range(4)]
                            for n in range(4):
                                q3 = [q[n], m[n], c, m[n - 1]]
                                quarter(q3, vm.centroid(q3), deep + 1)
                        return
                    add(f'<path d="{vm.d(q2, True)}" fill="{rng.choice(crop)}" stroke="#7d8f4e" stroke-opacity=".5" stroke-width="2.5" stroke-linejoin="round"/>')
                    n = (9, 5, 3)[deep]
                    for r in range(1, n):
                        u = r / n
                        a = [q2[0][e] + (q2[1][e] - q2[0][e]) * u for e in (0, 1)]
                        z = [q2[3][e] + (q2[2][e] - q2[3][e]) * u for e in (0, 1)]
                        add(f'<path d="{vm.d([a, z])}" stroke="#5c4a24" stroke-opacity=".25" stroke-width="3.5"/>')
                quarter(q, c, 0)
    if bid == "vista_point":                         # height lines round the ridge top
        for n in range(7):
            ring = [(800 + (690 - n * 88) * math.cos(a / 20 * math.pi) * (1 + .08 * vm.wobble(a * 60, n * 40)),
                     440 + (430 - n * 54) * math.sin(a / 20 * math.pi) * (1 + .1 * vm.wobble(n * 50, a * 55))) for a in range(40)]
            add(f'<path d="{vm.d(vm.smooth(ring, True, 4), True)}" fill="#fbf5f0" fill-opacity=".09" stroke="#8f8a74" stroke-opacity=".45" stroke-width="2"/>')
    if city:                                         # the park, the campus and the stadium ground
        for x0, z0, x1, z1, col in ((-640, -480, -290, -345, "#9a9283"), (-640, -325, -290, -160, "#9cbf6b"), (-180, -140, 300, 180, "#9cbf6b"), (322, -4, 640, 180, "#a9bf8b")):
            (ax, ay), (bx, by) = at((x0, z0)), at((x1, z1))
            add(f'<rect x="{ax:.0f}" y="{ay:.0f}" width="{bx-ax:.0f}" height="{by-ay:.0f}" rx="14" fill="{col}"/>')
        px, py = at((-560, -245))
        add(f'<ellipse cx="{px:.0f}" cy="{py:.0f}" rx="34" ry="22" fill="#4d93b3" stroke="#efe0b8" stroke-width="3"/>')
    if forest:
        add(f'<path d="{vm.d(forest, True)}" fill="#6f955c" stroke="#6f955c" stroke-width="24" stroke-opacity=".5"/>')
    if yard:                                         # the brewery yard, and the footbridge over to the cave
        add(f'<path d="{vm.d(yard, True)}" fill="#9cbf6b" stroke="#9cbf6b" stroke-width="16" stroke-linejoin="round"/>')
    if mountain:
        add(f'<path d="{vm.d(mountain, True)}" fill="#8f938c"/>')
    if lake:
        add(f'<path d="{vm.d(lake, True)}" fill="#4d93b3" stroke="#efe0b8" stroke-width="22"/><path d="{vm.d(lake, True)}" fill="#4d93b3" stroke="#7fb8cc" stroke-width="7"/>')
        for _ in range(26):
            x, y = rng.uniform(20, W - 60), rng.uniform(870, 985)
            if vm.inside((x, y), lake) and not taken((x, y), 20):
                add(f'<path d="M{x:.0f} {y:.0f}q12-7 23 0t23 0" fill="none" stroke="#a9d0e0" stroke-width="3"/>')
    for w in water:
        add(f'<path d="{vm.d(w)}" fill="none" stroke="#4d93b3" stroke-width="{22 if bid == "clonewood" else 13}" stroke-linecap="round" stroke-linejoin="round"/>')
    if yard:                                         # the footpath from the brewery, over the little bridge, to the cave
        add('<g fill="none" stroke-linecap="round"><path d="M1446 562L1534 546" stroke="#6b4a32" stroke-width="13"/><path d="M1446 562L1534 546" stroke="#d9a566" stroke-width="8"/></g>')

    # roads
    wide = {"main": 15, "local": 9} if city else {"main": 24, "local": 15}
    add('<g fill="none" stroke-linecap="round" stroke-linejoin="round">')
    for t in trails:
        add(f'<path d="{vm.d(t)}" stroke="{NAVY}" stroke-opacity=".7" stroke-width="12"/><path d="{vm.d(t)}" stroke="#fff4d2" stroke-width="7" stroke-dasharray="3 13"/>')
    rough = [r["pts"] for r in ways if r["kind"] == "shortcut"]
    ruts = 5 if city else 8
    for t in rough:                                 # a shortcut is a dirt track
        add(f'<path d="{vm.d(t)}" stroke="#6b4a32" stroke-width="{ruts + 4}"/><path d="{vm.d(t)}" stroke="#c08a55" stroke-width="{ruts}"/><path d="{vm.d(t)}" stroke="#6b4a32" stroke-width="1.6" stroke-dasharray="7 6"/>')
    for col, extra in (("#4a4038", 6), ("#f7ecd0", 0)):
        for r in sorted((r for r in ways if r["kind"] != "shortcut"), key=lambda r: r["kind"] != "local"):
            add(f'<path d="{vm.d(r["pts"])}" stroke="{col}" stroke-width="{wide[r["kind"]] + extra * (.7 if city else 1)}"/>')
    if rail:
        add(f'<path d="{vm.d(rail)}" stroke="#3a3a3a" stroke-width="4"/><path d="{vm.d(rail)}" stroke="#3a3a3a" stroke-width="17" stroke-dasharray="3 12" stroke-linecap="butt"/>')
    add("</g>")

    # scenery
    put = []

    def scatter(kinds, n, gap, apart, scale, where=None, jitter=.12):
        got = []
        for _ in range(n):
            p = (rng.uniform(0, W), rng.uniform(20, H))
            if where and not vm.inside(p, where) or not where and any(q and vm.inside(p, q) for q in (lake, mountain, forest)):
                continue
            if near(p, gap) or near((p[0], p[1] - 16), gap) or taken(p, 10) or taken((p[0], p[1] - 22 * scale), 4) or any(math.hypot(p[0] - x, (p[1] - y) * 1.3) < max(apart, q) for _k, x, y, _s, q in put):
                continue
            got.append((rng.choice(kinds), p[0], p[1], scale * rng.uniform(1 - jitter, 1 + jitter), apart))
            put.append(got[-1])

    def along(kinds, off, step, scale, only=None):
        """Buildings facing the street, both sides."""
        for r in ways:
            if r["kind"] == "shortcut" or only and r["name"] not in only:
                continue
            gone = 0.0
            for a, c in zip(r["pts"], r["pts"][1:]):
                n = math.dist(a, c)
                while n > 0 and gone < n:
                    u = gone / n
                    x, y = a[0] + (c[0] - a[0]) * u, a[1] + (c[1] - a[1]) * u
                    for s in (-1, 1):
                        p = (x - (c[1] - a[1]) / n * off * s, y + (c[0] - a[0]) / n * off * s + 8)
                        if (10 < p[0] < W - 10 and 40 < p[1] < H - 6 and not near(p, off * .62) and not near((p[0], p[1] - 14), off * .5) and not taken(p, 12)
                                and not any(q and vm.inside(p, q) for q in (lake, mountain, forest)) and all(math.hypot(p[0] - q[1], (p[1] - q[2]) * 1.3) > step * .86 for q in put)):
                            put.append((rng.choice(kinds), p[0], p[1], scale, step))
                    gone += step
                gone -= n
    if mountain:
        for x, y, s in ((1585, 400, 1.5), (1545, 520, 1.1), (1590, 660, 1.6), (1560, 790, 1.2), (1590, 900, 1.1)):
            put.append(("peak", x, y, s, 60))
    if forest:
        scatter(["pine", "pine", "oak", "maple"], 2600, 16, 27, 1.7, forest)
    if bid == "maple_meadows":
        scatter(["barn"], 50, 40, 190, 1.4)
        scatter(["oak", "maple"], 260, 24, 80, 1.7)
    elif bid == "vista_point":
        along(["cabin"], 40, 62, 1.6, {"Artisan Row", "Gallery Street", "Ridge Road", "Skyline Drive"})
        scatter(["cabin"], 60, 40, 110, 1.6)
        scatter(["pine", "pine", "pine", "rock"], 700, 24, 48, 1.8)
    elif bid == "clonewood":
        for _y in (0,):
            scatter(["factory"], 400, 46, 150, 1.5, [(0, 360), (560, 360), (700, 760), (560, 1010), (0, 1010)])
        along(["tract"], 34, 40, 1.8, {r["name"] for r in ways if "Elm" in r["name"]})
        along(["tract"], 72, 40, 1.8, {r["name"] for r in ways if "Elm" in r["name"]})
        scatter(["oak"], 260, 24, 62, 1.5)
    elif bid == "crystal_oasis":
        along(["villa"], 44, 66, 1.5)
        scatter(["villa"], 60, 40, 100, 1.5)
        scatter(["oak"], 330, 24, 46, 1.4)
    else:
        green = [[at(p) for p in q] for q in ([(-640, -325), (-290, -325), (-290, -160), (-640, -160)], [(-180, -140), (300, -140), (300, 180), (-180, 180)])]
        for g in green:
            scatter(["oak", "oak", "maple"], 420, 12, 30, 1.1, g)
        ring = next(r["pts"] for r in ways if r["pts"][0] == r["pts"][-1])
        for _ in range(5200):                       # blocks of buildings between the real streets, tallest downtown
            p = (rng.uniform(170, 1430), rng.uniform(30, 975))
            if (vm.inside(p, ring) and not near(p, 13) and not near((p[0] + 8, p[1] - 6), 11) and not taken(p, 5) and not any(vm.inside(p, g) for g in green)
                    and not (at((322, 0))[0] < p[0] and at((0, -4))[1] < p[1] < at((0, 180))[1]) and not (p[0] < at((-290, 0))[0] and p[1] < at((0, -160))[1])
                    and all(abs(p[0] - q[1]) > 21 or abs(p[1] - q[2]) > 19 for q in put)):
                put.append(("block", p[0], p[1], rng.uniform(20, 46) if p[1] < 350 else rng.uniform(13, 24), 0))
        scatter(["oak"], 500, 16, 34, 1.2)
    drawn = [(y, f'<use href="#{n}" transform="translate({x:.1f} {y:.1f}) scale({s:.2f})"/>') for n, x, y, s, _ in put if n != "block"]
    for n, x, y, h, _ in put:
        if n == "block":
            c = rng.choice([("#a5523f", "#7d3b2c"), ("#5f7686", "#46596a"), ("#d2b48c", "#a88a62"), ("#8b5a3c", "#694129"), ("#3d5a6c", "#2b4352")])
            drawn.append((y, f'<path d="M{x-8:.1f} {y:.1f}v{-h:.1f}h12v{h:.1f}z" fill="{c[0]}"/><path d="M{x+4:.1f} {y:.1f}v{-h:.1f}h5v{h:.1f}z" fill="{c[1]}"/>'))
    for s in spots:
        drawn.append((s["xy"][1], f'<g transform="translate({s["xy"][0]:.1f} {s["xy"][1]:.1f}) scale({small * 1.12:.2f})">{ICONS[s["icon"]]}</g>'))
    for _y, el in sorted(drawn):
        add(el)

    def hop(p, q, both):
        """A jump: a dotted leap from ramp to ramp."""
        up = 22 if city else 34
        n = math.dist(p, q)
        nx, ny = (q[1] - p[1]) / n, (p[0] - q[0]) / n          # square to the leap, up the page (or right, on a road that runs north)
        side = -1 if ny > .35 or ny > -.35 and nx < 0 else 1
        mid = ((p[0] + q[0]) / 2 + nx * up * side, (p[1] + q[1]) / 2 + ny * up * side)
        arc = f'M{p[0]:.1f} {p[1]:.1f}Q{mid[0]:.1f} {mid[1]:.1f} {q[0]:.1f} {q[1]:.1f}'
        big = .7 if city else 1
        add(f'<path d="{arc}" fill="none" stroke="{NAVY}" stroke-width="{8 * big}" stroke-linecap="round"/><path d="{arc}" fill="none" stroke="#ff9a3c" stroke-width="{4.5 * big}" stroke-dasharray="7 4"/>')
        for end in (q, p) if both else (q,):
            turn = math.degrees(math.atan2(end[1] - mid[1], end[0] - mid[0]))
            add(f'<path d="M9 0L-8-9v18z" transform="translate({end[0]:.1f} {end[1]:.1f}) rotate({turn:.0f}) scale({big})" fill="#ff9a3c" stroke="{NAVY}" stroke-width="2.5" stroke-linejoin="round"/>')
    for j, p, q in jumps:
        hop(p, q, j["both"])

    # words
    def text(x, y, s, size=20, cls="b", fill=NAVY, anchor="middle", halo=CREAM, hw=6):
        s = s.replace("&", "&amp;")
        add(f'<text x="{x:.0f}" y="{y:.0f}" class="{cls}" font-size="{size}" fill="{fill}" text-anchor="{anchor}" stroke="{halo}" stroke-width="{hw}" paint-order="stroke" stroke-linejoin="round">{s}</text>')
    named = set()
    for i, r in enumerate(ways):
        if not r["name"] or r["name"] in named:
            continue
        named.add(r["name"])
        size = 15 if city else 16 if r["kind"] == "shortcut" else 19
        pts = r["pts"] if r["pts"][-1][0] >= r["pts"][0][0] else r["pts"][::-1]
        inside = [p for p in pts if 0 <= p[0] <= W and 0 <= p[1] <= H]
        if len(pts) < 6:                            # cut long straight streets finer, to find a clear stretch
            inside = pts = [(a[0] + (c[0] - a[0]) * n / 40, a[1] + (c[1] - a[1]) * n / 40) for a, c in zip(pts, pts[1:]) for n in range(40)] + pts[-1:]
        run = [0.0]
        for a, c in zip(pts, pts[1:]):
            run.append(run[-1] + math.dist(a, c))
        half = len(r["name"]) * size * .27
        if run[-1] < half * 2.1 or not inside:
            continue

        def clear(m):
            here = [p for p, q in zip(pts, run) if abs(q - m) < half + 12]
            gap = min((abs(p[0] - s["xy"][0]) / 1.8 + abs(p[1] - s["xy"][1] + 10) for p in here for s in spots), default=0)
            cross = min((vm.line_dist(p, w["pts"]) for p in here for w in ways if w is not r), default=99)
            edge = min((min(p[0], W - p[0], p[1], H - p[1]) for p in here), default=0)
            bend = sum(math.dist(p, q) for p, q in zip(here, here[1:])) / max(1, math.dist(here[0], here[-1])) if here else 9
            cross -= 200 * (bend - 1)
            cross -= sum(200 for s in spots if s["kind"] == "jump" and any(math.dist(p, s["xy"]) < 40 * small for p in here))
            return min(gap, 90) + min(cross, 30) + min(edge, 40) * 2 - (999 if any(p[0] < 450 and p[1] < 140 or p[0] < 210 and 0 < p[1] - at(g["at"])[1] + 60 < 160 for p in here for g in b["gates"] if g["side"] == "W") else 0)
        m = max((q for q in run if half < q < run[-1] - half), key=clear, default=run[-1] / 2)
        i0, i1 = [min(range(len(run)), key=lambda n: abs(run[n] - q)) for q in (m - half, m + half)]
        if pts[i1][0] < pts[i0][0]:                 # this stretch runs right to left: turn the words round
            pts, m = pts[::-1], run[-1] - m
        add(f'<path id="r{i}" d="{vm.d(pts)}" fill="none"/><text class="b" font-size="{size}" fill="#5a4a3a" text-anchor="middle" dy="{size * .34:.1f}" stroke="#f7ecd0" stroke-width="4" paint-order="stroke"><textPath href="#r{i}" startOffset="{m:.0f}">{r["name"]}</textPath></text>')
    labels = []
    size = 14.5 if city else 20
    for s in sorted(spots, key=lambda s: s["kind"] == "landmark"):
        x, y = s["xy"]
        nm = s["name"].replace(" Brewing Co", "").replace(" Beer Co", "").replace(" Brewing", "").replace(" Brewhouse", "").replace(" Brewery", "") if s["kind"] == "brewery" else s["name"]
        w2 = len(nm) * size * .27 + 4
        tries = [(x, y + size + 3), (x, y - 62 * small), (x + w2 + 32 * small, y - 12), (x - w2 - 32 * small, y - 12), (x, y + size * 2 + 6), (x, y - 62 * small - size)]
        if s.get("tall"):                           # a jump on a road that runs north: words to one side
            tries = [(x + w2 + 26 * small, y + 4), (x - w2 - 14 * small, y + 4)]

        def score(p):
            hit = sum(max(0, min(p[0] + w2, q[0] + q[2]) - max(p[0] - w2, q[0] - q[2])) for q in labels if abs(p[1] - q[1]) < size * 1.05)
            on = sum(abs(p[0] - t["xy"][0]) < w2 + 22 * small and t["xy"][1] - 48 * small < p[1] < t["xy"][1] + size * .8 for t in spots if t is not s)
            off = p[0] - w2 < 8 or p[0] + w2 > W - 8 or p[1] > H - 8 or p[1] < 20
            return hit * 3 + on * 60 + off * 500 + tries.index(p) * 9
        p = min(tries, key=score)
        labels.append((p[0], p[1], w2))
        text(p[0], p[1], nm, size, "t" if s["kind"] in ("brewery", "home") else "b", KIND_COLOR[s["kind"]], hw=5)
    if bid == "clonewood":
        text(1450, 72, "Mill Creek", 19, fill="#1f5f7d")
    if bid == "crystal_oasis":
        text(480, 965, "The Lake", 34, "t", CREAM, halo="#2f6f8f")
    if bid == "maple_meadows":
        text(760, 60, "Mill Creek", 19, fill="#1f5f7d")
        text(1590, 322, "The Mountain", 22, "t", anchor="end")

    # the ways out
    for g in b["gates"]:
        x, y = at(g["at"])
        s = f'{g["road"]}: to {g["to"]}' if g["side"] in "NS" or "trail" in g["road"] else f'to {g["to"]}'
        w2 = len(s) * 4.7 + 26
        side = g["side"]
        px = min(max(x, w2 + 14), W - w2 - 14)
        if side == "W" and y < 200:
            y += 90                                  # clear of the title
        py = {"N": 24, "S": H - 24}.get(side, y - 36)
        if side in "NS" and px - w2 < 440 and py < 140:
            px = 452 + w2
        arrow = {"N": (0, -1), "S": (0, 1), "E": (1, 0), "W": (-1, 0)}[side]
        ax = px + (w2 - 14) * (arrow[0] or 1)
        add(f'<rect x="{px-w2:.0f}" y="{py-16:.0f}" width="{2*w2:.0f}" height="32" rx="16" fill="{NAVY}" stroke="{GOLD}" stroke-width="2.5"/>')
        turn = {"N": 0, "E": 90, "S": 180, "W": 270}[side]
        add(f'<path d="M0-7L7 6H-7z" transform="translate({ax:.0f} {py:.0f}) rotate({turn})" fill="{GOLD}"/>')
        text(px - 8 * (arrow[0] or 1), py + 6, s, 17, "b", CREAM, halo="none", hw=0)

    # what the marks mean
    add(f'<rect x="22" y="{H - 54}" width="310" height="38" rx="12" fill="{CREAM}" stroke="{NAVY}" stroke-width="2.5"/>')
    add(f'<path d="M40 {H - 35}h44" stroke="#6b4a32" stroke-width="12" stroke-linecap="round"/><path d="M40 {H - 35}h44" stroke="#c08a55" stroke-width="8" stroke-linecap="round"/><path d="M40 {H - 35}h44" stroke="#6b4a32" stroke-width="1.6" stroke-dasharray="7 6"/>')
    text(98, H - 29, "Shortcut", 18, anchor="start", halo="none", hw=0)
    hop((206, H - 28), (248, H - 28), True)
    text(266, H - 29, "Jump", 18, anchor="start", halo="none", hw=0)

    # title + compass
    add(f'<rect x="22" y="22" width="{max(330, len(b["tagline"]) * 10 + 48)}" height="100" rx="14" fill="{NAVY}" stroke="{GOLD}" stroke-width="4"/>')
    text(44, 74, b["name"], 44, "t", GOLD, "start", "none", 0)
    text(44, 104, b["tagline"], 20, "b", CREAM, "start", "none", 0)
    add(f'<g transform="translate(1540 930) scale(.7)"><circle r="62" fill="{CREAM}" stroke="{NAVY}" stroke-width="4"/><path d="M0-52L12 0H-12z" fill="{RED}"/><path d="M0 52L12 0H-12z" fill="{NAVY}"/><path d="M-52 0L0-9V9zM52 0L0-9V9z" fill="#8b5a3c"/></g>')
    text(1540, 882, "N", 22, "t")
    style = "<style>.t{font-family:'Zilla Slab',Rockwell,Georgia,serif;font-weight:700}.b{font-family:Outfit,'Trebuchet MS',Arial,sans-serif;font-weight:600}</style>"
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">{style}<defs>{vm.SYMBOLS}</defs>' + "\n".join(o) + "</svg>\n"


def stamp(bid):
    """A fingerprint of everything one picture is drawn from."""
    if bid == "valley":
        return hashlib.sha256(vm.OUT.read_text(encoding="utf-8").encode()).hexdigest()[:16]
    b = boroughs()[bid]
    made_of = [b, streets(b), stops(b), vm.SYMBOLS, pathlib.Path(__file__).read_text(encoding="utf-8")]
    return hashlib.sha256(json.dumps(made_of).encode()).hexdigest()[:16]


SHOT = """const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();
for(const [src,out,height] of JSON.parse(process.argv[1])){const p=await b.newPage({viewport:{width:%d,height}});
await p.goto('file://'+src);await p.evaluate(()=>document.fonts.ready);await p.screenshot({path:out})}await b.close()})()"""


def main(only):
    face = "".join(f"@font-face{{font-family:'{n}';src:url(data:font/ttf;base64,{base64.b64encode((ROOT / 'web/fonts' / f).read_bytes()).decode()});font-weight:{w}}}"
                   for n, f, w in (("Zilla Slab", "ZillaSlab-Bold.ttf", 700), ("Outfit", "Outfit.ttf", "100 900")))
    OUT.mkdir(parents=True, exist_ok=True)
    done = json.loads(STAMP.read_text()) if STAMP.exists() else {}
    jobs = []
    with tempfile.TemporaryDirectory() as tmp:
        for bid in ["valley", *boroughs()]:
            if only and bid not in only:
                continue
            svg = vm.OUT.read_text(encoding="utf-8") if bid == "valley" else build_svg(bid)
            done[bid] = stamp(bid)
            page = pathlib.Path(tmp) / f"{bid}.html"
            page.write_text(f"<style>{face}body{{margin:0}}svg{{display:block;width:{W}px;height:auto}}</style>{svg}", encoding="utf-8")
            jobs.append([str(page), str(OUT / f"{bid}.png"), round(W * vm.H / vm.W) if bid == "valley" else H])
        subprocess.run(["node", "-e", SHOT % W, json.dumps(jobs)], check=True)
    STAMP.write_text(json.dumps(done, indent="\t", sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    print("drew", ", ".join(pathlib.Path(j[1]).name for j in jobs))


if __name__ == "__main__":
    main(sys.argv[1:])
