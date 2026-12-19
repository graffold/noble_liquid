# Web brewery teaser

The phone page at noble.graffold.com stays a small Godot export. The full brewery art stays in the GitHub repo.

## Play

The page opens on a compact brewery floor and taproom. Walk with WASD, arrows, a phone stick, or tap-to-walk. Station talk uses a large RPG dialog box. **E**, Space, Enter, the on-screen **E** button, or a tap on the dialog uses the station in front of you.

Brew a pint in four short walks:

1. Grain scale. Add grain until the scale sits in the band.
2. Brewhouse. Heat and cool to hold the mash, then add hops while the kettle boils.
3. Fermentor. Rest the batch in the cellar.
4. Taps. Pour the pint.

## Art and size

The page ships a lean, downscaled subset of the brewery floor, taproom, tanks, and brewer sprites. It does not ship Heights, campus, or 3D character packs. `index.pck` stays well under 15 MiB. The engine file stays under Cloudflare's 25 MB cap after brotli.

## After the pint

Finishing a pint, reading the chalkboard, or opening the exit door shows **Get the Full Game**. The card links to GitHub releases for Mac, Windows, and Linux, copies the `install.sh` command and the Homebrew cask, and shows Steam as coming soon. **Keep exploring** dismisses the card so the player can keep walking or pour another pint.

## Host

Same Worker, same domain. Do not deploy a build until the export sizes and browser boot have been checked.
