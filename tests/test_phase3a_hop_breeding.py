"""Phase 3A: XX×XY hop breeding, spider graph, fruit co-cultivation, breeding art."""

from __future__ import annotations

import math
import random
import re
from pathlib import Path

from helpers import ROOT, read

AXES = (
    "citrus",
    "tropical",
    "berry_stonefruit",
    "floral",
    "herbal_spicy",
    "pine_resin",
    "dank",
)
LOCI = AXES + ("aa", "yield_vigor")
X_FLAVOR_MIN = -10
X_FLAVOR_MAX = 10
FRUIT_BOOST = 2.5   # spider points at a plant's peak (fruit_coculture.gd BOOST)
F1_VIGOR = 1.12

ASSET_DIR = ROOT / "assets" / "hop_breeding"
SCENE_DIR = ROOT / "scenes" / "hop_breeding"


# ── Reference diploid engine (mirrors scripts/farming/hop_genome.gd) ──────────


def allele(value: float, dominant: bool) -> dict:
    return {"value": float(value), "dominant": bool(dominant)}


def phenotype(pair: list[dict]) -> float:
    a, b = pair
    if a["dominant"] and not b["dominant"]:
        return float(a["value"])
    if b["dominant"] and not a["dominant"]:
        return float(b["value"])
    return (float(a["value"]) + float(b["value"])) / 2.0


def karyotype_sex(karyotype: str) -> str:
    if karyotype == "XX":
        return "female"
    if karyotype == "XY":
        return "male"
    raise ValueError(f"invalid hop karyotype: {karyotype}")


def inherit_pair(mother: list[dict], father: list[dict], rng: random.Random) -> list[dict]:
    return [dict(rng.choice(mother)), dict(rng.choice(father))]


def inherit_sex(rng: random.Random) -> str:
    # Mother (XX) always gives X; father (XY) gives X or Y with equal odds.
    return "XX" if rng.choice(("X", "Y")) == "X" else "XY"


def clamp_axis(value: float) -> float:
    return max(0.0, min(10.0, float(value)))


def clamp_x_flavor(value: float) -> int:
    return int(max(X_FLAVOR_MIN, min(X_FLAVOR_MAX, round(value))))


def x_flavor_from_axes(axes: dict[str, float]) -> int:
    return clamp_x_flavor(float(axes["citrus"]) - float(axes["dank"]))


def apply_fruit_boosts(axes: dict[str, float], fruits: list[str]) -> tuple[dict[str, float], list[str]]:
    boosted = {k: float(v) for k, v in axes.items()}
    notes: list[str] = []
    mapping = fruit_axis_map()
    seen: set[str] = set()
    for fruit in fruits:
        axis = mapping.get(fruit)
        if axis is None or fruit in seen:
            continue
        seen.add(fruit)
        added = boosted[axis] - float(axes[axis])
        give = min(FRUIT_BOOST, FRUIT_BOOST - added)   # at most +2.5 per spoke in total
        if give <= 0:
            continue
        boosted[axis] = clamp_axis(boosted.get(axis, 0.0) + give)
        notes.append(boost_note(fruit, axis, give))
    return boosted, notes


def fruit_axis_map() -> dict[str, str]:
    return {
        "orange": "citrus",
        "lemon": "citrus",
        "strawberry": "berry_stonefruit",
        "blackberry": "berry_stonefruit",
        "black_raspberry": "berry_stonefruit",
        "blueberry": "berry_stonefruit",
        "cherry": "berry_stonefruit",
        "peach": "berry_stonefruit",
        "apricot": "berry_stonefruit",
        "plum": "berry_stonefruit",
        "mango": "tropical",
        "pineapple": "tropical",
        "banana": "tropical",
        "papaya": "tropical",
        "passion_fruit": "tropical",
        "guava": "tropical",
    }


def fruit_label(fruit: str) -> str:
    labels = {
        "orange": "Orange Tree",
        "lemon": "Lemon Tree",
        "strawberry": "Strawberry Bed",
        "blackberry": "Blackberry Cane",
        "black_raspberry": "Black Raspberry Cane",
        "blueberry": "Blueberry Bush",
        "cherry": "Cherry Tree",
        "peach": "Peach Tree",
        "apricot": "Apricot Tree",
        "plum": "Plum Tree",
        "mango": "Mango Tree",
        "pineapple": "Pineapple Plant",
        "banana": "Banana Plant",
        "papaya": "Papaya Tree",
        "passion_fruit": "Passion Fruit Vine",
        "guava": "Guava Tree",
    }
    return labels.get(fruit, fruit.replace("_", " ").title())


def axis_label(axis: str) -> str:
    return {
        "citrus": "Citrus",
        "tropical": "Tropical",
        "berry_stonefruit": "Berry/Stonefruit",
        "floral": "Floral",
        "herbal_spicy": "Herbal/Spicy",
        "pine_resin": "Pine/Resin",
        "dank": "Dank",
        "aa": "AA%",
        "yield_vigor": "Yield/Vigor",
    }[axis]


def boost_note(fruit: str, axis: str, points: float = FRUIT_BOOST) -> str:
    return f"+{points:.1f} {axis_label(axis)} ({fruit_label(fruit)} in Breeding House)"


def make_genome(karyotype: str, loci: dict[str, list[dict]], landrace: bool = True, name: str = "") -> dict:
    return {
        "karyotype": karyotype,
        "sex": karyotype_sex(karyotype),
        "loci": loci,
        "landrace": landrace,
        "name": name,
    }


def homozygous(value: float, dominant: bool) -> list[dict]:
    return [allele(value, dominant), allele(value, dominant)]


def express(genome: dict) -> dict[str, float]:
    return {locus: phenotype(genome["loci"][locus]) for locus in LOCI}


def cross(mother: dict, father: dict, rng: random.Random, fruits: list[str] | None = None) -> dict:
    if mother["karyotype"] != "XX":
        raise ValueError("mother must be XX")
    if father["karyotype"] != "XY":
        raise ValueError("father must be XY (or banked XY pollen)")
    loci = {locus: inherit_pair(mother["loci"][locus], father["loci"][locus], rng) for locus in LOCI}
    karyotype = inherit_sex(rng)
    child = make_genome(karyotype, loci, landrace=False, name="F1")
    if mother.get("landrace") and father.get("landrace") and mother.get("name") != father.get("name"):
        pair = child["loci"]["yield_vigor"]
        child["loci"]["yield_vigor"] = [
            allele(clamp_axis(pair[0]["value"] * F1_VIGOR), pair[0]["dominant"]),
            allele(clamp_axis(pair[1]["value"] * F1_VIGOR), pair[1]["dominant"]),
        ]
    axes = {axis: express(child)[axis] for axis in AXES}
    boosted, notes = apply_fruit_boosts(axes, fruits or [])
    child["axes"] = boosted
    child["boost_notes"] = notes
    child["aa"] = express(child)["aa"]
    child["x_flavor"] = x_flavor_from_axes(boosted)
    return child


def bank_pollen(male: dict) -> dict:
    if male["karyotype"] != "XY":
        raise ValueError("only XY males bank pollen")
    banked = {
        "karyotype": "XY",
        "sex": "male",
        "loci": {k: [dict(a) for a in v] for k, v in male["loci"].items()},
        "landrace": male.get("landrace", False),
        "name": male.get("name", ""),
        "banked": True,
    }
    return banked


# ── GDScript / asset helpers ─────────────────────────────────────────────────


def _idaho_gem_x_flavor() -> int:
    src = read("scripts/data/hop_database.gd")
    match = re.search(r'_make\("Idaho Gem".*?,\s*(-?\d+)\s*,\s*"Stonefruit"', src)
    assert match, "Idaho Gem row missing from hop table"
    return int(match.group(1))


def _all_hop_x_flavors() -> list[int]:
    src = read("scripts/data/hop_database.gd")
    return [int(n) for n in re.findall(r'_make\("[^"]+".*?,\s*(-?\d+)\s*,\s*"', src)]


# ── Tests ────────────────────────────────────────────────────────────────────


def test_xx_xy_mendelian_inheritance_and_sex_determination() -> None:
    citrus_dom = homozygous(9.0, True)
    citrus_rec = homozygous(2.0, False)
    mother_loci = {locus: homozygous(5.0, True) for locus in LOCI}
    father_loci = {locus: homozygous(5.0, True) for locus in LOCI}
    mother_loci["citrus"] = citrus_dom
    father_loci["citrus"] = citrus_rec
    mother = make_genome("XX", mother_loci, name="Citra")
    father = make_genome("XY", father_loci, name="Male Donor")

    rng = random.Random(7)
    kids = [cross(mother, father, rng) for _ in range(80)]

    for kid in kids:
        pair = kid["loci"]["citrus"]
        assert pair[0]["value"] == 9.0 and pair[0]["dominant"] is True
        assert pair[1]["value"] == 2.0 and pair[1]["dominant"] is False
        assert phenotype(pair) == 9.0
        assert kid["karyotype"] in ("XX", "XY")
        assert kid["sex"] == karyotype_sex(kid["karyotype"])

    sexes = {kid["karyotype"] for kid in kids}
    assert sexes == {"XX", "XY"}
    females = sum(1 for kid in kids if kid["karyotype"] == "XX")
    assert 20 <= females <= 60

    pollen = bank_pollen(father)
    banked_kids = [cross(mother, pollen, random.Random(11 + i)) for i in range(20)]
    assert all(kid["loci"]["citrus"][1]["value"] == 2.0 for kid in banked_kids)

    f1 = cross(mother, father, random.Random(3))
    mid = 5.0
    assert phenotype(f1["loci"]["yield_vigor"]) == clamp_axis(mid * F1_VIGOR)

    genome_src = read("scripts/farming/hop_genome.gd")
    assert "XX" in genome_src and "XY" in genome_src
    assert "func inherit_sex" in genome_src or "static func inherit_sex" in genome_src
    assert "bank_pollen" in genome_src
    assert "Dr. Aris Thorne" in genome_src or "Aris Thorne" in read("scripts/farming/nursery_bench.gd")
    cultivar_src = read("scripts/farming/cultivar.gd")
    assert "karyotype" in cultivar_src
    nursery_src = read("scripts/farming/nursery_state.gd")
    assert "pollen" in nursery_src.lower()
    assert "HopGenome" in nursery_src or "hop_genome" in nursery_src


def test_spider_graph_axis_bounds_and_aa_xflavor() -> None:
    chart = read("scripts/ui/hop_spider_chart.gd")
    for axis in AXES:
        assert axis in chart
    assert "aa" in chart.lower() or "AA%" in chart
    assert "x_flavor" in chart or "X-Flavor" in chart

    profile = read("scripts/farming/hop_flavor_profile.gd")
    for axis in AXES:
        assert axis in profile
    assert "x_flavor" in profile
    assert "alpha" in profile or "aa" in profile

    axes = {axis: 12.5 for axis in AXES}
    clamped = {axis: clamp_axis(v) for axis, v in axes.items()}
    assert all(0.0 <= v <= 10.0 for v in clamped.values())
    assert x_flavor_from_axes({"citrus": 10.0, "dank": 0.0, **{a: 0.0 for a in AXES if a not in ("citrus", "dank")}}) == 10
    assert x_flavor_from_axes({"citrus": 0.0, "dank": 10.0, **{a: 0.0 for a in AXES if a not in ("citrus", "dank")}}) == -10
    assert clamp_x_flavor(20) == 10
    assert clamp_x_flavor(-20) == -10

    idaho = _idaho_gem_x_flavor()
    assert X_FLAVOR_MIN <= idaho <= X_FLAVOR_MAX
    assert idaho != 20
    flavors = _all_hop_x_flavors()
    assert flavors, "hop table x_flavor values missing"
    assert all(X_FLAVOR_MIN <= v <= X_FLAVOR_MAX for v in flavors)

    hop_db = read("scripts/data/hop_database.gd")
    assert "clampi" in hop_db or "clamp" in hop_db

    bench = read("scripts/farming/nursery_bench.gd")
    assert "HopSpiderChart" in bench or "hop_spider_chart" in bench
    assert "X-Flavor" in bench or "x_flavor" in bench
    assert "AA%" in bench or "aa_pct" in bench or "alpha" in bench


def test_fruit_cocultivation_boost_and_ui_notes() -> None:
    axes = {axis: 6.0 for axis in AXES}
    boosted, notes = apply_fruit_boosts(axes, ["orange"])
    assert math.isclose(boosted["citrus"], 6.0 + 2.5)
    assert boosted["tropical"] == 6.0
    assert notes == ["+2.5 Citrus (Orange Tree in Breeding House)"]

    boosted2, notes2 = apply_fruit_boosts(axes, ["peach", "mango", "orange"])
    assert math.isclose(boosted2["berry_stonefruit"], 6.0 + 2.5)
    assert math.isclose(boosted2["tropical"], 6.0 + 2.5)
    assert math.isclose(boosted2["citrus"], 6.0 + 2.5)

    both, _ = apply_fruit_boosts(axes, ["orange", "lemon"])
    assert math.isclose(both["citrus"], 6.0 + 2.5)     # +2.5 is the most a spoke gets
    assert any("Peach Tree" in n and "Berry/Stonefruit" in n for n in notes2)
    assert any("Mango Tree" in n and "Tropical" in n for n in notes2)

    high = {axis: 9.5 for axis in AXES}
    capped, _ = apply_fruit_boosts(high, ["lemon"])
    assert capped["citrus"] == 10.0

    fruit_src = read("scripts/farming/fruit_coculture.gd")
    assert "orange" in fruit_src
    assert "Breeding House" in fruit_src
    assert "const BOOST: float = 2.5" in fruit_src
    assert "GreenhouseState" in fruit_src or "greenhouse" in fruit_src.lower()

    bench = read("scripts/farming/nursery_bench.gd")
    assert "boost" in bench.lower()
    nursery = read("scripts/farming/nursery_state.gd")
    assert "FruitCoculture" in nursery or "fruit_coculture" in nursery

    mother_loci = {locus: homozygous(6.0, True) for locus in LOCI}
    father_loci = {locus: homozygous(6.0, True) for locus in LOCI}
    kid = cross(
        make_genome("XX", mother_loci, name="Citra"),
        make_genome("XY", father_loci, name="Donor"),
        random.Random(1),
        fruits=["orange"],
    )
    assert kid["boost_notes"] == ["+2.5 Citrus (Orange Tree in Breeding House)"]
    assert kid["axes"]["citrus"] > 6.0


def test_breeding_bench_raised_bed_and_crop_stage_assets() -> None:
    bench_glb = ASSET_DIR / "breeding_bench.glb"
    bed_glb = ASSET_DIR / "raised_hop_bed.glb"
    stages = {
        "seedling": ASSET_DIR / "hop_stage_seedling.glb",
        "climbing": ASSET_DIR / "hop_stage_climbing_bine.glb",
        "flowering": ASSET_DIR / "hop_stage_flowering.glb",
        "mature": ASSET_DIR / "hop_stage_mature_cones.glb",
    }
    for path in (bench_glb, bed_glb, *stages.values()):
        assert path.is_file(), f"missing {path.relative_to(ROOT)}"
        assert path.stat().st_size > 200, f"too small: {path.name}"
        header = path.read_bytes()[:4]
        assert header == b"glTF", f"{path.name} is not a GLB"

    bench_scene = SCENE_DIR / "breeding_bench.tscn"
    bed_scene = SCENE_DIR / "raised_hop_bed.tscn"
    crop_scene = SCENE_DIR / "hop_crop_stages.tscn"
    for path in (bench_scene, bed_scene, crop_scene):
        assert path.is_file(), f"missing {path.relative_to(ROOT)}"
        text = path.read_text(encoding="utf-8")
        assert "PackedScene" in text or "glb" in text.lower() or "MeshInstance3D" in text or "Node3D" in text

    crop_text = crop_scene.read_text(encoding="utf-8")
    for token in ("seedling", "climbing", "flowering", "mature"):
        assert token in crop_text.lower()

    generator = ROOT / "tools" / "blender" / "build_hop_breeding_assets.py"
    assert generator.is_file()
    gen_src = generator.read_text(encoding="utf-8")
    assert "breeding_bench" in gen_src
    assert "raised_hop_bed" in gen_src
    assert "seedling" in gen_src

    nursery = read("scenes/hop_nursery.tscn")
    assert "breeding_bench" in nursery or "BreedingBench" in nursery
    assert "raised_hop_bed" in nursery or "RaisedHopBed" in nursery or "hop_crop_stages" in nursery

    art = read("scripts/farming/hop_breeding_art.gd")
    assert "seedling" in art
    assert "climbing" in art
    assert "flowering" in art
    assert "mature" in art
