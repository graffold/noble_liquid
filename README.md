<p align="center">
  <img src="assets/branding/logo.svg" width="148" alt="A pint glass with a waffle pattern">
</p>

<h1 align="center">Noble Liquid</h1>

<p align="center">
  A cozy brewery, run by you.<br>
  Mash the grain, mind the fermentors, keg the batch, and open the taproom.
</p>

<p align="center">
  <img src="docs/images/brewery-floor.png" alt="The brewery floor at dawn: mash tun, fermentors, bright tanks, and the cold room">
</p>

Brew a beer the long way. Weigh the grain, run the mash and the boil, knock the wort into a fermentor, and come back when it is ready for the bright tank. Carbonate it, fill the kegs, and pour it for whoever walks in that night.

<p align="center">
  <img src="docs/images/knockout.png" width="49%" alt="Wort knocking out into a fermentor, with the heat exchanger on screen">
  <img src="docs/images/taproom.png" width="49%" alt="The taproom in the evening, taps open and the floor set for service">
</p>

<p align="center">
  <img src="docs/images/cellar.png" width="78%" alt="Four fermentors piped together on the cellar floor">
</p>

## A day at the brewery

- **The hot side.** Grain on the scale, mash, lauter, boil, hops, whirlpool, then knockout through the heat exchanger.
- **The cellar.** Fermentors, yeast, dry hop, a bright tank, carbonation, and a CIP when the tank is kicked.
- **Packaging.** Kegs fill from couplers on the tank. Bottles and cans run off the packaging lines.
- **The taproom.** Flip the sign, tap a keg, pour a pint, and keep the glasses coming.
- **Outside the walls.** A hop yard, a forest, a cave, and the people who show you how the place works.

Keyboard and a controller both work. Walk with WASD or the left stick. **E** or **A** uses whatever you are standing at.

## Install

Mac, Linux, or Windows (Git Bash):

```bash
curl -fsSL https://raw.githubusercontent.com/graffold/noble_liquid/main/install.sh | bash
```

That grabs the latest release. On a Mac the app lands in `~/Applications` and opens. On Linux the command is `noble-liquid`. On Windows the script prints the path to `NobleLiquid.exe`.

Homebrew on a Mac, after a `v0.1.0` build exists:

```bash
brew tap graffold/noble-liquid https://github.com/graffold/noble_liquid
brew install --cask noble-liquid
```

The tap is this repository. The first `brew install` works once the release workflow has published `NobleLiquid-macOS.zip`.

## Play it from source

You need [Godot 4.6](https://godotengine.org/).

1. Open this folder as a project.
2. Press Play. The title screen is the main scene.
3. New Game drops you on the brewery floor at dawn.

## License

Copyright Tipsy Waffles Games.

You can fork this, change it, and pass the fork along, as long as nobody is selling it or using it to make money. Hobby projects, study, schools, and charities are fine. A paid build, a store page, or a commercial game that copies this code or art is not.

The legal text is the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0), in [LICENSE](LICENSE).

Fonts in `assets/fonts/` stay under the SIL Open Font License. Godot itself is MIT, and is not part of this grant.
