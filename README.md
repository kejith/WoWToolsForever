# WoW Tools Forever

[![CI](https://github.com/kejith/WoWToolsForever/actions/workflows/ci.yml/badge.svg)](https://github.com/kejith/WoWToolsForever/actions/workflows/ci.yml)

Export and companion addon for World of Warcraft: Forever (interface 16001). It writes character data into its SavedVariables so that programs outside the game can read it: the desktop app and the MCP server from [wow-tools-forever](https://github.com/kejith/wow-tools-forever). It also shows what the desktop app computed inside the game: lists for the auction house, lines in item tooltips, hints at merchants, a draggable minimap icon, and the price history of any item Auctionator has scanned.

Addons have no file or network I/O. The data reaches the disk only when the game writes the SavedVariables, which is on `/reload` or logout.

The addon works on every client language. Its chat messages are English or German, following the client. The exported data (item names, tooltips, zone names) is in the language of the client, and `client.locale` says which one.

## Installation

Pick one of these ways, so two updaters do not overwrite each other:

- **CurseForge app:** install [the addon's CurseForge project](https://www.curseforge.com/wow/addons/wow-tools-forever) into World of Warcraft: Forever.
- **WowUp**, if your version of it knows World of Warcraft: Forever: the CurseForge edition finds the addon in its search; otherwise use "Get Addons" > "Install from URL" with `https://github.com/kejith/WoWToolsForever`, which takes the GitHub releases.
- **Desktop app:** [WoW Tools Forever](https://github.com/kejith/wow-tools-forever) installs and updates the addon with one click (page "Setup").
- **By hand:** unpack the zip of the [latest release](https://github.com/kejith/WoWToolsForever/releases/latest) into `World of Warcraft\_forever_\Interface\AddOns`, so that the folder `WoWToolsForever` sits there.

Then type `/reload` in the game, open your bank once and open each profession window once.

Auctionator is optional. The item export needs it, because it reads the items from the Auctionator scans of the last 4 days. The lists use it to search several items at once and to keep shopping lists, the price history reads its scans.

## Commands

| Command | Effect |
| --- | --- |
| `/wtf` | open or close the window (also `/wtf show`) |
| `/wtf help` | list the commands in the chat |
| `/wtf sync` | take a snapshot and `/reload`, so app and server see current data |
| `/wtf items [full]` | read stats and tooltips of the equippable auction house items (only new ones, with `full` all of them), then `/reload` |
| `/wtf auto on\|off` | run the item export when the auction house closes (default: on) |
| `/wtf status` | last snapshot, bank scan, item export, recipes, requests, lists from the app, export errors |
| `/wtf price [name]` | the Prices tab, searching for the name, item ID or link if one is given |
| `/wtf lists on\|off` | keep Auctionator shopping lists `WoW Tools Forever: <list>` with what the lists say to buy (default: on) |
| `/wtf tips on\|off` | lines from the app in item tooltips (default: on) |
| `/wtf ah on\|off` | open the lists together with the auction house (default: on) |
| `/wtf minimap on\|off` | show or hide the minimap icon (default: on) |
| `/wtf perf [on\|off\|reset]` | performance log: how long each part of the addon takes (default: off) |
| `/wtf settings` | open the addon's page in the game's options |

## Minimap icon

A draggable button around the minimap gives quick access without typing commands:

- **Left-click**: open or close the WoW Tools Forever window
- **Right-click**: open the settings (not in combat, the client does not allow it)
- **Drag**: move the icon around the minimap (position is saved across sessions)

The Addon Compartment entry and the LibDataBroker launcher take the same clicks.

Toggle visibility with `/wtf minimap on|off`.

## Lists from the app

The desktop app computes AH upgrades, writs, trade crates, profession recipes and consumables from the exported data. It writes the result into `AppData.lua` in the addon folder, and the game reads that file on the next `/reload`. So new data needs two reloads: one that saves the scan for the app, and one that loads what the app made of it.

- **Window** (`/wtf`, minimap left-click, Addon Compartment, LDB, the settings, or together with the auction house): a dark stone panel matching the desktop app, with three tabs.
  - **Shopping** holds the lists you can edit, AH upgrades and consumables, one section each. What is on the shopping list comes first (gold bar on the left), the other candidates follow below, by slot or kind. The check box puts an item on the list or takes it off, `-` and `+` set the amount of consumables. "Shopping only" hides the candidates; the toggle is remembered.
  - **Crafting** holds writs, trade crates and professions, one section each, and any list a newer app sends that this version does not know.
  - **Prices** is the [price history](#price-history).
  - Column headers name the item, the amount, the gain or other info, and the price. The filter box narrows the tab down by name, info or item ID.
  - Every row ends with two icons: the magnifier searches the item in the auction house, the chart opens its price history. "Search" on a header searches that section, "Search all in AH" everything on the shopping lists of the tab. Searching several items at once needs Auctionator, and at most 60 go into one search. While the auction house is closed these buttons are off, and their tooltips say so.
  - Shortcuts: click a row to search it, right-click it for its price history, shift-click it to link it into the chat or into the search box of the auction house.
  - The title bar shows how old the data is (amber from one day on; the times are in the tooltip), **Sync (reloads UI)** (the same as `/wtf sync`), a gear for the settings and the close button. No other control in the window reloads the UI, except the same button in the empty view.
  - "List changes not synced" appears after you edited or reset a shopping list and goes away with the next `/reload`, which writes the change to the disk for the app.
  - The footer shows the number of items and, once you have changed a shopping list, "Reset list": back to the automatic recommendations. If both lists are changed, it asks which one.
  - Drag the corner grip in the bottom right to resize the window: more rows, wider name and info columns, a wider price history graph. Right-click the grip for the default size. Position, size and the open tab are kept. Escape closes it.
- **Auctionator shopping lists** `WoW Tools Forever: <list>` hold the marked items of each list, with the amount to buy. They are written once per data file and character, a few seconds after login, and removed when a list has nothing to buy any more. What you change in them stays until the app sends new data.
- **Tooltips**: items the lists know get light blue lines, for example "Upgrade for Chest: +12.5 points, no. 1 in the AH scan", "Reagent for Mana Potion: profit 12s per craft" or "For a writ (Journeyman): hand in 4x".
- **Merchants**: when a merchant sells a recipe the app found worth learning, the addon says so in the chat.

The data is per character, by first name. Texts in the file are in the language of the client.

```lua
WoWToolsForever_AppData = { version = 1, generated = 1763400500, hash = "f3d15650d5a9a092", locale = "enUS", scanDate = "2026-11-18",
  chars = { Tester = {
    lists = { { key = "upgrades", title = "AH upgrades", note = "Budget {m:150000}", sections = {
      { title = "Chest", note = "now: Old Robe", rows = {
        { id = 9001, name = "Robe of Tests", q = 2, info = "+12.5", price = 90000, shop = true } } } } } },
    tips = { [9001] = { "Upgrade for Chest: +12.5 points, no. 1 in the AH scan ({m:90000})" } },
    vendor = { [7001] = "Teaches Elixir of Gain: profit {m:3000} per craft" },
  } } }
```

A row is `{id, name, q (quality), n (amount), info, price (copper), shop (to buy), sub (indented)}`. Money inside a text is written `{m:<copper>}` and shown as coins. The addon reports what it loaded in `WoWToolsForever_Account.appData = {generated, hash, loaded}`.

## Price history

The last tab of the window, "Prices", works without the app and without a `/reload`: it reads Auctionator's price database (and displays a live multi-source fallback quote from TradeSkillMaster, RECrystallize, Oribos Exchange, The Undermine Journal, Aux, AuctionDB, Auctioneer, AuctionLite, or `GetAuctionBuyout` when Auctionator has no scan history for an item).

- **Layout**: the search box (with Up/Down arrow keyboard navigation) and the results on the left, on the right the item (icon, name, last price), the graph in an inset of its own and the statistics below it.
- **Search** by name (every word must be in the name, any case), item ID (`2447` or `#2447`) or item link. Shift-click an item into the search box, as in the profession window. An empty box lists the items you looked at last.
- **Category** button under the search box: opens the auction house's category list as a menu (Weapons > Two-Handed > Staves, Armor > Cloth > Head, Trade Goods, Consumables, ...), in the client's own words. A category alone lists its items by name, with a name typed in only the items of that category that match it (up to 500 results). Right-click the button, or pick "All categories", to lift the limit; an item ID or link ignores the category.
- **Last price and sort order**: every result shows the last scanned price. The button next to the category picker switches the order between name (best match first), cheapest first and most expensive first, by that price; items without a price come last. The choice is kept.
- **Graph** per scan day, on a faint grid with the prices on the left and the weekdays and dates below: a line through the lowest price, a band from the lowest to the highest minimum price of the day (Auctionator notes both when it scans more than once a day) and bars for the number of offers. The time axis runs to the newest scan day of the whole database, so an item that vanished from the auction house ends early. Hover a day for its weekday and numbers.
- **Weeks** in the graph, to spot prices that follow the week: a red vertical line at every weekly reset (at its time of day on your clock, asked from the client), Saturdays and Sundays shaded, and the weekdays below, the day of the reset brighter than the others. When the days get too narrow for all seven names, three, two or one per week are left, always with the day of the reset. The dates are those of the first and last day and of the resets between them.
- Next to the last price, from three scan days on: how far it is below (green) or above (red) the average of the daily lowest prices, or "average price" when it differs by less than 5 %.
- Below the graph: the last price seen, and over the scan days the lowest, highest and average lowest price and the change from the first to the last day.
- Click the icon to search the item in the auction house, shift-click it to link it.

Auctionator keeps 21 days by default (its option "price history days"). The names are read the first time the tab opens, a few hundred per frame: from the client, else from the item export (`WoWToolsForever_Items`). Many Forever items, most of them equipment, are not in the client's files, so the client knows their names only after asking the server; the export has them at once. Names neither knows are asked from the server 40 at a time, every unanswered item up to three times, 10 seconds apart; the status line below the results says how many are still loading and how many stayed without a name. Those are still found by their item ID.

## What is exported

| Variable | File | Content |
| --- | --- | --- |
| `WoWToolsForever_Char` | per character, `WTF\Account\<account>\<realm>\<name>\SavedVariables\WoWToolsForever.lua` | `character` (level, gold, zone, stats; mana regeneration of the character sheet, spell haste and active buffs), `equipment` with tooltips, `bags`, `bank` (armor and weapons in bags and bank carry their stats and tooltip like equipped gear, every item its class, subclass and binding), `quests`, `completedQuests`, `reputation`, `skills`, `talents` (with description and tooltip of the learned rank), `spellbook` (every learned spell with rank line, description, cost, cast time and cooldown; future level-gated spells, guild and off-spec pages are left out), `currencies`, `recipes` per profession, `errors`, `client` (`version`, `build`, `interface`, `locale`), `addon.version`, `updated` |
| `WoWToolsForever_Items` | account, `WTF\Account\<account>\SavedVariables\WoWToolsForever.lua` | item export: `items[id] = {name, quality, ilvl, reqLevel, equipLoc, classID, subclassID, bind, stats, tooltip, tipColors}`, incremental per client build and language (`build`, `locale`) |
| `WoWToolsForever_Account` | account, same file | `autoItems`, `lastRequest`, `vendor[itemID]` (vendor prices in copper), `payouts` (measured content of coin pouches, Merchant's Favor per trade crate), `appData` (which `AppData.lua` the game loaded), `ui` (settings, position, size of the list window and minimap icon), `perf` (performance log of the last five sessions, only after `/wtf perf on`) |

Limits:

- The bank can only be read while it is open and keeps that state until the next visit.
- Recipes are read while your own profession window is open, vendor prices when you talk to a merchant.
- Everything is read at login, at a level up and by `/wtf sync`. In between, an event refreshes only the sections it affects (a bag change the bags, a learned spell the spellbook, ...), and always the character and the currencies. `updated` is the time of the last refresh. Nothing is read at logout: the client has already cleared the character by then.
- Nothing is read in combat; the refresh follows when the fight ends.
- In a dungeon or a raid the client keeps the character's stats secret (attributes, spell power, crit, the buffs). A snapshot taken there keeps the stats and buffs of the last snapshot taken outside: `character.statsKept` is `true` then, and `character.statsUpdated` says when the stats were read. A character that was never saved outside has no stats until it is.
- Factions below collapsed reputation categories cannot be listed, so the addon expands these categories for the moment of reading and collapses them again. While the reputation panel is open it leaves them alone; a faction you discover in a collapsed category meanwhile is exported after the panel is closed.
- The item export starts over when the client build or the client language changes.

## Requests from outside

The app puts a request into `AppRequest.lua` in the addon folder. The game reads the file on the next `/reload`, the addon runs every `id` once and writes the result to `WoWToolsForever_Account.lastRequest`.

```lua
WoWToolsForever_AppRequest = { id = 1, action = "items", full = false }
```

`action` is `items` or `sync`.

## Development

`tests/test_addon.py` runs the addon in Lua 5.4 against a stubbed WoW API (snapshot, combat, bank, payouts, recipes, vendor prices, item export, requests, the list window with search, its three tabs, shopping lists, settings, tooltip lines and vendor hints, minimap button, both languages, the `.toc`) and compiles every file with Lua 5.1, the version of the game:

```bash
just check-fast   # or: uv run tests/test_addon.py
```

The game has its own API, so a change still needs a look in the game. The widget stubs answer every method they do not know with nothing, so they cannot tell whether a frame looks right.

The window uses a custom dark stone theme (1px pixel-aligned borders, flat underline tabs, flat buttons, thin scrollbars, cropped icons with 1px quality frames) without relying on Blizzard panel templates. The magnifier atlas (`common-search-magnifyingglass`) is looked up via `C_Texture.GetAtlasInfo` first and falls back to an icon texture.

`WoWToolsForever.lua` is the export, `Lists.lua` the window, tooltips and shopping lists, `History.lua` the Prices tab, and `Minimap.lua` the minimap icon.

`Perf.lua` finds out what makes the addon slow. Turn it on with `/wtf perf on`, play, `/reload`, then run `just perf-report`: calls, average and longest time per part, and what the slow frames were busy with. The frame counts stand next to those of the game's own profiler, so unmeasured work shows. New background work belongs into `perf.run`, `perf.wrap` or `perf.events`. Work on a long list goes through `ns.spread` (`Spread.lua`), which gives each frame about 2 ms of it.

Texts live in `Locales.lua`. English is the default; a language only lists what it translates. To add a language, add a block for its `GetLocale()` code.

## Releases

Releases are automatic. Raise `## Version:` in `WoWToolsForever.toc`, add a matching `## [<version>] - YYYY-MM-DD` section to `CHANGELOG.md`, and push to `main`:

1. The CI workflow runs the tests and builds the zip.
2. If the version has no tag yet, CI creates the tag `v<version>` and starts the release workflow.
3. The release workflow extracts that version's section from `CHANGELOG.md` (or uses the optional `workflow_dispatch` `changelog` input, falling back to git commits if omitted), builds `WoWToolsForever-v<version>.zip` with the [BigWigs packager](https://github.com/BigWigsMods/packager), checks it, and publishes it with the Markdown changelog to GitHub Releases, CurseForge, and Wago.

A tag pushed by hand (`git tag v<version> && git push origin v<version>`) starts the same release workflow. The tag must match the version in the `.toc`. `.pkgmeta` lists what stays out of the zip.

### The CurseForge page

CurseForge has no interface for the description and the pictures of a project, so they are updated by hand from this repository. `just store` paints the pictures in `docs/store` with the addon's own interface code (it needs a local export of the game's art), `docs/curseforge-description.md` is the text, and `just store-status` lists what changed since the last release. The routine for a release is in [docs/curseforge.md](docs/curseforge.md).

### CurseForge and Wago

The release workflow also uploads to CurseForge and Wago Addons as soon as both the project id and the API token are present. Until then these uploads are skipped.

| Site | One-time setup | Line in `WoWToolsForever.toc` | Repository secret |
| --- | --- | --- | --- |
| [CurseForge](https://www.curseforge.com/project/create) | create the project for World of Warcraft, pick a license, wait for approval | `## X-Curse-Project-ID: <id>` (the "Project ID" on the project page) | `CF_API_TOKEN` from <https://authors.curseforge.com/#/settings/api-tokens> |
| [Wago Addons](https://addons.wago.io/developers) | create the project | `## X-Wago-ID: <id>` | `WAGO_API_TOKEN` from <https://addons.wago.io/account/apikeys> |

Set a secret with `gh secret set CF_API_TOKEN --repo kejith/WoWToolsForever`. The packager marks the upload as compatible with WoW: Forever from the interface number in the `.toc`. WoWInterface has no category for WoW: Forever.

## License

Licensed under the [GNU General Public License v3.0](LICENSE).
