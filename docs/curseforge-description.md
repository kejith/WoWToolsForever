![WoW Tools Forever](https://raw.githubusercontent.com/kejith/WoWToolsForever/main/docs/store/banner.jpg)

**WoW Tools Forever shows what an item cost over the last weeks, what to buy at the auction house and what is worth crafting.** The price history works on its own with Auctionator. The lists come from the free [desktop app](https://github.com/kejith/wow-tools-forever), which computes them for your character.

## Price history

Search any item Auctionator has scanned by name, ID or link, or browse the categories of the auction house, and see its lowest price, price range and number of offers per day, and whether the last price is below or above the average. The graph marks every weekly reset, shades the weekends and names the weekdays, so you can spot prices that follow the week.

![The price history of an herb](https://raw.githubusercontent.com/kejith/WoWToolsForever/main/docs/store/1-prices.jpg)

No desktop app and no `/reload` needed. For an item Auctionator has not scanned, a current price from TradeSkillMaster, RECrystallize, Oribos Exchange and other price addons is shown if you have one of them.

## Shopping lists

- Auction house upgrades for your budget, by slot, with the gain for your character
- Consumables for your next fight, with the amount to buy
- Tick what you want, change amounts, search one item or all of them at once
- The same lists are kept as shopping lists in Auctionator

![Upgrades on the shopping list](https://raw.githubusercontent.com/kejith/WoWToolsForever/main/docs/store/2-shopping.jpg)

## Crafting

Writs by cost per reputation, the cheapest trade crates for Merchant's Favor, and the profit of your recipes with their reagents.

![Writs and trade crates](https://raw.githubusercontent.com/kejith/WoWToolsForever/main/docs/store/3-crafting.jpg)

## In tooltips and at merchants

![Tooltip lines and the hint in the chat](https://raw.githubusercontent.com/kejith/WoWToolsForever/main/docs/store/4-tooltips.jpg)

## With the desktop app

1. Install the [desktop app](https://github.com/kejith/wow-tools-forever/releases/latest) (Windows). It installs and updates this addon as well.
2. In the game, open your bank and each profession window once, scan the auction house with Auctionator and press **Sync (reloads UI)**.
3. The app computes your lists. Press **Sync** once more to load them.

The addon saves your character for the app: equipment, bags, bank, quests, reputation, skills, talents, spells and recipes. The game writes this to a file on your computer when the interface reloads or you log out; addons cannot send anything over the internet.

## Good to know

- `/wtf` opens the window, `/wtf price Kingsblood` goes straight to an item, `/wtf help` lists the rest
- The window can open together with the auction house (can be turned off)
- For WoW: Forever, on every client language; the addon's own texts are in English and German
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator) is optional, but the price history reads its scans, and searching several items at once needs it
- Found a bug? Please report it on [GitHub](https://github.com/kejith/WoWToolsForever/issues)

*The pictures are rendered from the addon's own interface code, with a made-up character and made-up prices.*
