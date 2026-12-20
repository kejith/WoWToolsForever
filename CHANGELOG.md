# Changelog

All notable changes to WoW Tools Forever will be documented in this file.

## [Unreleased]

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
