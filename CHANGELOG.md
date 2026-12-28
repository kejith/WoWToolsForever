# Changelog

All notable changes to WoW Tools Forever will be documented in this file.

## [Unreleased]

## [2.11.0] - 2026-12-28

- Searching prices with thousands of hits no longer stutters when sorted by price: about five times less work per keystroke.
- The price search and the list filter ignore the case of Cyrillic names too.
- The arrow keys in the price search box use the edit box's own arrow key event.
- Fewer stutters after loot, quests and fights: the addon reads the character one part per frame instead of all of it in a single one. Items in the bags that did not change are not read again, and wear on the equipped gear only updates its durability.
- After a visit to the auction house the search for new items and the list of the price search are spread over several frames, and run once per visit instead of twice.
- New `/wtf perf on|off|reset`: a performance log that measures how long each part of the addon takes and what its slow frames were busy with. Off by default; `/wtf perf` shows the result.
- This version adds new files: if the game was running during the update, restart it instead of using `/reload`.

## [2.10.0] - 2026-12-26

- Read only what changed: picking up an item, a kill or a new zone no longer makes the addon read the whole character (every item tooltip, all spells, all talents) again. Login, a level up and `/wtf sync` still read everything, and the exported data is the same.
- Categories you collapsed in the reputation panel stay collapsed. The addon used to open all of them again and again.
- Fix the price search jumping back to the top of its results while item names are still loading or after a visit to the auction house.
- Fix Enter in the price search showing the previous item again instead of the first hit of the new search.
- Fix the filter of the lists missing names with a capital umlaut or accented letter ("ärmel" did not find "Ärmel").
- The automatic item export after closing the auction house only writes to the chat when it has read something; items the server never sends no longer announce a new run every time.
- The price history says how far the last price is below or above the average of its scan days, so a bargain shows at a glance.

## [2.9.0] - 2026-12-24

- Show the week in the price history graph, so weekly trends stand out: a line at every weekly reset, shaded weekends and the weekdays below the graph (fewer names when the days get narrow). The dates below are now those of the resets, and the tooltip of a day names its weekday and the time of the reset.

## [2.8.0] - 2026-12-22

- Redesign the window with three tabs instead of one per list: **Shopping** (AH upgrades and consumables, what is on the shopping list first), **Crafting** (writs, trade crates, professions) and **Prices** (the price history). The tab, position and size saved by an older version carry over; the window is at least 740 wide now.
- Add column headers, a search button and a price history button (icons with a tooltip) on every row, the number of items in the footer, and "Search all in AH". Search buttons are off while the auction house is closed and say why.
- Show the age of the data in the title bar, next to a "Sync (reloads UI)" button and a gear for the settings. No control reloads the UI without saying so any more: Shift+Right-click on the minimap icon is gone, and a right-click on it (or on the Addon Compartment entry) opens the settings.
- `/wtf` opens or closes the window, `/wtf help` lists the commands, `/wtf settings` opens the settings.
- "Shopping only" is remembered per tab. Editing a shopping list keeps the scroll position.
- Say so in the chat when a search has more than 60 items and only the first 60 are searched.
- Items on a shopping list no longer have a `*` in front of the name: the gold bar on the left and the check box already say it.
- The Prices tab has no strip below its tabs any more, so the chart is larger. What its lines and bars mean is behind a "?" next to the statistics. The tab opens with the item viewed last, and shows no empty boxes when there is none. The sort button is off for recently viewed items, which stay in the order they were viewed.
- Fix cut-off labels on the search buttons in German.
- Fix the settings checkbox "Open with the auction house", which had no effect.
- Fix the notice about unsynced list changes: it shows after an edit or a reset until the next `/reload`, instead of for as long as a list is customized.
- Fix the LibDataBroker launcher, which was never registered.

## [2.7.0] - 2026-12-20

- Add a category picker to the Price History search: browse items by the auction house's categories (Weapons, Armor by material and slot, Consumables, Trade Goods, ...) alone or combined with a name. The result list holds up to 500 items now, and one row less fits under the picker.
- Show the last scanned price in every Price History result and add a sort button: by name, cheapest first or most expensive first (items without a price come last; the choice is kept).

## [2.6.1] - 2026-12-15

- Export the defense skill through `UnitDefenseSkill`, so the desktop app can rate tanks with the real defense value.
- Refresh stats, buffs, pet and weapon enchants every 20 seconds while out of combat, so a `/reload` saves what is active now instead of what was active at the last full snapshot.

## [2.6.0] - 2026-12-12

- Add multi-source live auction house price fallback in Price History (TradeSkillMaster, RECrystallize, Oribos Exchange, The Undermine Journal, Aux, AuctionDB, Auctioneer, AuctionLite, `GetAuctionBuyout`) when Auctionator has no scan history.
- Add inline item filter box and "Shopping only" toggle to the Lists window, visible `/reload` sync notice for local shopping overrides, Up/Down arrow keyboard navigation in Price History search results, and direct empty-state action buttons (**Sync & Reload** and **Open Price History**).
- Add Blizzard Settings panel integration, Addon Compartment support, LibDataBroker (`LDB`) launcher, tab hover tooltips, and larger click hit-rects on checkboxes and `+/-` quantity controls.
- Fix sub-row tree connector alignment with shopping checkboxes, `OnHide` cleanup for resize grip and minimap drag, tooltip ownership guards, spyglass icon fallback, and pixel-snapped borders.
- Split `Lists.lua` into `ListsData.lua`, `ListsUI.lua`, and `Lists.lua` for maintainability.

## [2.5.0] - 2026-12-03

- Add in-game shopping list editing and desktop app sync for consumables and AH upgrades.
- Add `/wtf capture` command for automated in-game screenshots.

## [2.4.1] - 2026-11-30

- Enable automated CurseForge releases and exclude `docs/` from packaged archives.

## [2.4.0] - 2026-11-29

- Export expertise, offhand hit, armor/spell penetration, and AP/SP overrides.
