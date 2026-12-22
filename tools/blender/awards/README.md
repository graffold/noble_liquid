# CUP trophies and FEST medals

These scripts build the award art in Blender. Three designs (a, b, c) for each of the 5 CUPs and 13 FESTs.

- `fests.py`: the medals, one short function per design
- `cups.py`: the trophies, one short function per design
- `kit.py`: shared tools (metals, ribbons, lettering, hop cones, beer glasses)
- `build.py`: runs the designs and saves a `.glb` model plus a see-through `.png` picture

Results go to `art/awards_concepts/`. That folder has a `.gdignore`, so Godot skips it and the
candidates do not ship in the game until favourites are picked and moved into `assets/`.

    pip install bpy shapely scipy scikit-image fonttools pillow
    JOBS=4 python tools/blender/awards/build.py art/awards_concepts              # everything
    python tools/blender/awards/build.py art/awards_concepts irish_fest_a        # just one

Names match `LiveryAwardStamps.slug()`, for example `oktofest_a`.
Map outlines come from Natural Earth (public domain). Fonts are open licensed; see `fonts/*_LICENSE.txt`.

## The chosen designs, in the game

- `picks.py` holds the chosen letter for every award and renders them into `assets/awards/`
  (cups in gold, silver and bronze). `python picks.py irish_fest` redoes just one.
- `silhouettes.py` draws the simple one-colour versions for cans and bottles into
  `data/award_silhouettes.json`. Add a file name to also get a preview picture.
- After either one, open the project in Godot once so it imports the new files.
