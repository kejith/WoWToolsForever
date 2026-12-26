# CurseForge project page

Texts and pictures of the project page. CurseForge has no interface for them, so they are updated by hand; the releases
themselves are uploaded by `release.yml`.

| Field | Value |
| --- | --- |
| Project | WoW Tools Forever (ID 1834120) |
| Summary | Auctionator price history for WoW: Forever, plus upgrade, consumable, writ and recipe lists from the free WoW Tools Forever desktop app. |
| License | GNU General Public License version 3 (GPLv3) |
| Logo | `logo.png` |
| Game version | World of Warcraft: Forever (Interface 16001) |

## Description and pictures

The text is in `curseforge-description.md`, the banner and the pictures are in `store/`. `just store` renews them,
`just store-status` says what changed since the last release.

1. **Images tab:** upload `1-prices.jpg` to `4-tooltips.jpg`.
2. **Description:** switch the editor to Markdown and paste the text. Its pictures come from this repository (branch
   `main`), so they are up to date after every push without touching the page.
3. If CurseForge does not show pictures from outside, replace the address of each one with that of the uploaded picture
   (open it in the Images tab, copy the image address). Upload `banner.jpg` there as well in that case.

## With every release

1. Before it: `just store`, look at every renewed picture, and adapt `curseforge-description.md` when a function was added,
   changed or removed. Pictures and text belong to the commit of the release.
2. After it: `just store-status`, then say what changed, which pictures to replace on CurseForge by file name (or that all
   stay), and whether the description changed; if so, with its whole text, ready to paste.

A new window or function that a player should see gets a picture of its own in `scripts/store_images.py`.

## What the pictures need

`scripts/store_images.py` runs the addon in a simulated client. The client is shared by the author's addons and lives in
wow-tools-forever, in `scripts/addon_kit/store/`: `layout.lua` places the frames, `paint.py` draws them.
`scripts/kit.py` finds it in the checkout `../wow`, or in the one that `WOW_TOOLS_DIR` names. `scripts/store/scene.py`
of this repository holds made-up lists and three weeks of made-up prices. A method of the game that `layout.lua` does
not know stops the run with its name, as does a missing texture. The simulation is not the game: rendering and input
still need a look in the client. After a change to the shared files run `just store` in Scoopify and in WoWToolsForever.

The font and the art of the game are not part of this repository. Export them from your own installation into
`build/gameart/` of the main checkout (ignored by git; worktrees use it too):

- `FRIZQT__.TTF`, the font of the game
- `icons/<FileDataID>.png` for the items the pictures use
- `icons/ui-goldicon.png`, `icons/ui-silvericon.png` and `icons/ui-coppericon.png` from `interface/moneyframe`
- the other textures in the folders of the game, for example `interface/buttons/ui-checkbox-up.png`

Any tool that turns the BLP files of the client into PNG files will do. On the author's machine the folder can be refilled
from the export of Ravenpost (`build/gameart` there), the icon cache of wow-tools-forever (`scripts/cache/icons`, named by
FileDataID) and the texture export of the `wow` MCP server, which writes the folders of the game; an icon exported that way
is renamed to `icons/<FileDataID>.png`. The script names whatever is still missing.
