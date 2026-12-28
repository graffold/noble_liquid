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

## Play

On a Mac, [Homebrew](https://brew.sh/) is the easy way to install and update. If you do not have it yet, install Homebrew first, then:

```bash
brew tap graffold/noble-liquid https://github.com/graffold/noble_liquid
brew install --cask noble-liquid
```

Later, update with:

```bash
brew update && brew upgrade --cask noble-liquid
```

One command also installs the app and opens it. The game is the whole install.

```bash
curl -fsSL https://raw.githubusercontent.com/graffold/noble_liquid/main/install.sh | bash
```

On a Mac the curl installer lands in `~/Applications` and opens. On Linux the command is `noble-liquid`. On Windows, run that in Git Bash and it prints the path to `NobleLiquid.exe`.

Keyboard and a controller both work. Walk with WASD or the left stick. **E** or **A** uses whatever you are standing at. New Game drops you on the brewery floor at dawn.

`curl` and Homebrew always install the latest [GitHub release](https://github.com/graffold/noble_liquid/releases/latest). After a desktop build is installed, open **Settings** on the title screen or pause menu and turn on **Auto-update** if you want later releases fetched on launch.

On a Mac, first launch of an unsigned or ad-hoc signed build can show Gatekeeper's "Apple could not verify" dialog. The curl installer and the Homebrew cask strip the quarantine flag after install. Fully silent first launch needs Apple Developer ID signing and notarization; the secret names and setup steps are in [docs/macos-signing.md](docs/macos-signing.md).

## Pour a pint

[noble.graffold.com](https://noble.graffold.com) is a short walkable brewery teaser for a phone or a laptop. Walk the floor, weigh the grain, hold the mash, add hops, and pour the pint. The full brewery stays here.

The page is built from [`web/`](web/). `./web/export_web.sh` rebuilds it on Linux or macOS, and `npx wrangler deploy` from `web/` publishes it. Titles use Zilla Slab; HUD and buttons use Outfit.

## Change the brewery

Open this folder in [Godot 4.6](https://godotengine.org/) and press Play. The title screen is the main scene. That editor is for changing the game. Playing it is the app above.

## License

Copyright Tipsy Waffles Games.

You can fork this, change it, and pass the fork along, as long as nobody is selling it or using it to make money. Hobby projects, study, schools, and charities are fine. A paid build, a store page, or a commercial game that copies this code or art is not.

The legal text is the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0), in [LICENSE](LICENSE).

Fonts in `assets/fonts/` stay under the SIL Open Font License. Godot itself is MIT, and is not part of this grant.
