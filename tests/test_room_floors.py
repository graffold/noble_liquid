"""Room floors and the QA lab's Blender art: every file the rooms ask for exists, the
lab's art nodes point at sprites in its meta file, and the carboy has every fill level."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_rooms_lay_their_floors() -> None:
    want = {
        "scripts/brewing/qa_lab_scene.gd": ["lab_octagon_dot"],
        "scripts/malting/malt_house_scene.gd": ["malt_quarry"],
        "scripts/malting/pelletizer_scene.gd": ["pel_terrazzo", "hop_medallion"],
    }
    for script, names in want.items():
        src = _text(script)
        assert "RoomFloor.lay(" in src, script
        for n in names:
            assert f'"{n}"' in src, (script, n)
            assert (ROOT / "assets/floors" / f"{n}.png").exists(), n


def test_floor_tiles_are_square_400px() -> None:
    import struct
    for n in ("lab_octagon_dot", "malt_quarry", "pel_terrazzo"):
        head = (ROOT / "assets/floors" / f"{n}.png").read_bytes()[:24]
        w, h = struct.unpack(">II", head[16:24])
        assert (w, h) == (400, 400), (n, w, h)


def test_lab_art_matches_its_meta() -> None:
    meta = json.loads(_text("assets/qa_lab/qa_lab_meta.json"))
    scene = _text("scenes/qa_lab.tscn")
    kinds = re.findall(r'kind = "([a-z_]+)"\nart_dir = "qa_lab"', scene)
    assert sorted(kinds) == ["microscope", "stir_bench", "yeast_bank"]
    for k in kinds:
        assert k in meta and "frames" not in meta[k], k
        assert (ROOT / "assets/qa_lab" / f"{k}.png").exists(), k
    levels = meta["wort"]["levels"]
    for lv in range(levels + 1):
        assert (ROOT / "assets/qa_lab" / f"wort_{lv}.png").exists(), lv


def test_blender_scripts_are_in_the_repo() -> None:
    for rel in ("tools/blender/build_room_floors.py", "tools/blender/build_lab_equipment.py"):
        src = _text(rel)
        assert "import bpy" in src, rel
    assert 'PICKS = ["lab_octagon_dot", "malt_quarry", "pel_terrazzo"]' in _text("tools/blender/build_room_floors.py")


def test_clock_reads_on_any_floor() -> None:
    src = _text("scripts/ui/end_day_hud.gd")
    assert '_clock_label.add_theme_constant_override("outline_size"' in src
