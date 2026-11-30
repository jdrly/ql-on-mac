# Artwork in this repository that is not under its licence

The code here is under the LGPL ([`LICENSE`](LICENSE)). The files below are not. They are
Quake Live's own artwork, the property of id Software LLC (Bethesda Softworks publishes the
game), and are here only because QL on Mac's window shows the game it starts. Nothing in this
repository grants any right to them. Quake Live is a trademark of id Software LLC.

| File | What it is | Where it came from |
|---|---|---|
| `docs/design-assets/ql-steam-library-hero.jpg` | Steam's library picture for Quake Live (app 282440), 1920 by 620. The launcher's header shows a crop of it. | `https://shared.steamstatic.com/store_item_assets/steam/apps/282440/library_hero.jpg`, fetched 2026-11-24, unchanged |
| `docs/design-assets/ql-steam-logo.png` | Steam's library logo for Quake Live, 640 by 161. The wordmark in the launcher's header. | `https://shared.steamstatic.com/store_item_assets/steam/apps/282440/logo.png`, fetched 2026-11-24, unchanged |

[`app/build.zsh`](app/build.zsh) copies the two into the app. `docs/images/app.png` is a picture
of the app's window and so shows a crop of the first and the second.

QL on Mac is unofficial. It is not made, endorsed or supported by id Software or Bethesda.
