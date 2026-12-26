"""A made-up mage with the lists the desktop app would send, and three weeks of made-up auction house scans.

Nothing here comes from a real account: names, gains and prices are invented, the items are the game's. The texts have the
form the app writes (sim/tools/ingame in wow-tools-forever). A fixed seed keeps the pictures the same from one run to the
next.
"""
import calendar
import math
import random
import sys

import paint
from simclient import SimClient

sys.path.insert(0, str(paint.ROOT / "tests"))
from test_addon import load_addon, new_runtime  # noqa: E402

HERO = "Mirelle"
NOW = calendar.timegm((2026, 12, 20, 19, 30, 0))  # a Sunday evening
RESET = calendar.timegm((2026, 12, 22, 15, 0, 0))  # the next weekly reset
DAYS = 21  # what Auctionator keeps by default
LAST = 100  # number of the newest scan day
CLOTH, JEWEL, POTION, ELIXIR, OTHER, FOOD = (4, 1), (4, 0), (0, 1), (0, 2), (0, 8), (0, 5)
LEATHER, HERB, STONE, SPIRIT = (7, 6), (7, 9), (7, 7), (7, 12)

# id: name, quality, (class, subclass), icon (FileDataID), usual price in copper
ITEMS = {
    4036: ("Silver-thread Cuffs", 2, CLOTH, 132606, 1270),
    4999: ("Azora's Will", 2, JEWEL, 132518, 3690),
    4320: ("Spidersilk Boots", 3, CLOTH, 132539, 13900),
    5180: ("Necklace of Harmony", 2, JEWEL, 133279, 18200),
    13084: ("Kaleidoscope Chain", 3, JEWEL, 133282, 45200),
    14412: ("Stonecloth Epaulets", 2, CLOTH, 135034, 2500),
    7728: ("Beguiler Robes", 3, CLOTH, 132666, 34100),
    2800: ("Black Velvet Robes", 3, CLOTH, 132689, 9400),
    4720: ("Nightsky Sash", 2, CLOTH, 132492, 3390),
    1996: ("Voodoo Band", 2, JEWEL, 133357, 4900),
    3827: ("Mana Potion", 1, POTION, 134852, 1760),
    250342: ("Lesser Arcane Elixir", 1, ELIXIR, 134729, 850),
    20744: ("Minor Wizard Oil", 1, OTHER, 134711, 300),
    2290: ("Scroll of Intellect II", 1, (0, 4), 134937, 120),
    250934: ("Spellblasting Potion", 1, POTION, 463921, 800),
    250353: ("Elixir of Lesser Intellect", 1, ELIXIR, 134823, 400),
    1710: ("Greater Healing Potion", 1, POTION, 134832, 620),
    929: ("Healing Potion", 1, POTION, 134831, 210),
    3385: ("Lesser Mana Potion", 1, POTION, 134851, 360),
    4791: ("Enchanted Water", 1, FOOD, 134797, 140),
    1205: ("Melon Juice", 1, FOOD, 132796, 53),
    264029: ("Craftsman's Writ: Ornate Spyglass", 1, OTHER, 134327, 3000),
    5507: ("Ornate Spyglass", 1, (0, 14), 134440, 2500),
    264023: ("Craftsman's Writ: Silver Skeleton Key", 1, OTHER, 134327, 6250),
    15869: ("Silver Skeleton Key", 2, OTHER, 134237, 850),
    264090: ("Craftsman's Writ: Mechanical Repair Kit", 1, OTHER, 134327, 5440),
    11590: ("Mechanical Repair Kit", 1, (0, 14), 132997, 3050),
    264075: ("Craftsman's Writ: Solid Sharpening Stone", 1, OTHER, 134327, 9050),
    7964: ("Solid Sharpening Stone", 1, OTHER, 135251, 230),
    248693: ("Waylaid Crate: Expert Textiles", 1, OTHER, 236994, 1390),
    4234: ("Heavy Leather", 1, LEATHER, 134256, 220),
    248685: ("Waylaid Crate: Apprentice Curiosities", 1, OTHER, 236994, 980),
    10939: ("Greater Magic Essence", 2, SPIRIT, 132866, 400),
    2459: ("Swiftness Potion", 1, POTION, 134875, 2350),
    2555: ("Recipe: Swiftness Potion", 2, (9, 6), 134942, 9800),
    3372: ("Leaded Vial", 1, (7, 11), 134865, 40),
    2447: ("Peacebloom", 1, HERB, 133939, 110),
    765: ("Silverleaf", 1, HERB, 134190, 95),
    785: ("Mageroyal", 1, HERB, 133436, 310),
    2450: ("Briarthorn", 1, HERB, 134412, 420),
    2453: ("Bruiseweed", 1, HERB, 134181, 270),
    3355: ("Wild Steelbloom", 1, HERB, 133938, 540),
    3356: ("Kingsblood", 1, HERB, 134183, 690),
    3357: ("Liferoot", 1, HERB, 134413, 880),
    3358: ("Khadgar's Whisker", 1, HERB, 134188, 1150),
    3818: ("Fadeleaf", 1, HERB, 134193, 960),
    3819: ("Wintersbite", 1, HERB, 133940, 740),
    3820: ("Stranglekelp", 1, HERB, 134191, 460),
    3821: ("Goldthorn", 1, HERB, 134196, 1420),
    3369: ("Grave Moss", 1, HERB, 133849, 1980),
    4625: ("Firebloom", 1, HERB, 134200, 1240),
    8831: ("Purple Lotus", 1, HERB, 134198, 2650),
    13464: ("Golden Sansam", 1, HERB, 134221, 3100),
}
# The game's own lines of the tooltips shown: left, right, color of the left side.
TOOLTIPS = {
    7728: [("Binds when equipped", None, "1, 1, 1"), ("Chest", "Cloth", "1, 1, 1"), ("50 Armor", None, "1, 1, 1"), ("+12 Intellect", None, "1, 1, 1"),
           ("+8 Spirit", None, "1, 1, 1"), ("Requires Level 29", None, "1, 1, 1"), ("Equip: Increases spell power by 9.", None, "0, 1, 0")],
}


def m(copper):
    return f"{{m:{copper}}}"


def row(item, info="", n=None, shop=False, sub=False, price=None):
    return {"id": item, "name": ITEMS[item][0], "q": ITEMS[item][1], "n": n, "info": info, "price": price or ITEMS[item][4], "shop": shop or None, "sub": sub or None}


def section(title, note, *rows):
    return {"title": title, "note": note, "rows": list(rows)}


def lists():
    upgrades = [
        section("Best package for the budget", f"+14.9 DPS for {m(52960)}", row(4036, "Wrist +2.7", shop=True), row(4999, "Finger +2.2", shop=True),
                row(4320, "Feet +3.1", shop=True), row(7728, "Chest +6.9", shop=True)),
        section("Neck", "empty", row(5180, "+3.2 · from level 31"), row(13084, "+3.6 · from level 30")),
        section("Shoulder", "now: Magician's Mantle", row(14412, "+1.9 · from level 31")),
        section("Chest", "now: Robes of Arugal", row(7728, "+6.9"), row(2800, "+2.7")),
        section("Waist", "now: Belt of Arugal", row(4720, "+1.8")),
        section("Finger", "now: Lavishly Jeweled Ring", row(1996, "+3.6 · from level 32"), row(4999, "+2.2")),
    ]
    consumables = [
        section("Fight set", "+16.5 DPS", row(3827, "4 in bags · restores 455–585 mana", 10, True), row(250342, "+15 spell power (30 min)", 2, True),
                row(20744, "+8 spell power, +8 healing (30 min)", shop=True), row(2290, "+8 Intellect (30 min)", 3, True),
                row(250934, "+16 spell power (30 sec)")),
        section("Healing potions", "", row(1710, "restores 455–585 health", 5, True), row(929, "restores 280–360 health")),
        section("Drinks", "", row(4791, "1345 mana in 27 sec", 20, True), row(1205, "835 mana in 24 sec")),
    ]
    writs = [
        section("Journeyman (75 reputation)", "", row(264029, f"net {m(2200)} · {m(29)} per reputation", shop=True), row(5507, "Engineering", shop=True, sub=True),
                row(264023, f"net {m(3030)} · {m(40)} per reputation"), row(15869, "Blacksmithing", sub=True)),
        section("Expert (125 reputation)", "", row(264090, f"net {m(1490)} · {m(12)} per reputation", shop=True), row(11590, "Engineering", shop=True, sub=True),
                row(264075, f"net {m(2280)} · {m(18)} per reputation"), row(7964, "Blacksmithing", sub=True)),
    ]
    crates = [
        section("Cheapest Merchant's Favor", "", row(248693, f"{m(303)} per favor", shop=True), row(4234, "", 20, True, True, 4400),
                row(248685, f"{m(340)} per favor", shop=True), row(10939, "", 4, True, True, 1600)),
    ]
    recipes = [
        section("Alchemy: best crafts", "", row(3827, f"profit {m(540)}"), row(3820, "", sub=True), row(3356, "", sub=True), row(3372, "vendor", sub=True)),
        section("Alchemy: worth getting", "profit per craft", row(2555, f"profit {m(1210)} · paid off after 8.1 crafts")),
    ]
    return [
        {"key": "upgrades", "title": "AH upgrades", "note": f"Budget {m(60000)} · combat model: 96.4 DPS now", "sections": upgrades},
        {"key": "writs", "title": "Writs", "note": "", "sections": writs},
        {"key": "crates", "title": "Trade crates", "note": "Merchant's Favor: 145", "sections": crates},
        {"key": "recipes", "title": "Professions", "note": "", "sections": recipes},
        {"key": "consumables", "title": "Consumables", "note": "Level 29", "sections": consumables},
    ]


TIPS = {
    7728: [f"Upgrade for Chest: +6.9 DPS, no. 1 in the AH scan ({m(34100)})", "Part of the best package for your budget"],
    3356: [f"Reagent for Mana Potion: profit {m(540)} per craft"],
    4234: ["Fills Waylaid Crate: Expert Textiles: 20x"],
    11590: [f"For a writ (Expert): hand in 1x, net {m(1490)}"],
}
VENDOR = {2555: f"Teaches Swiftness Potion: profit {m(1210)} per craft, paid off after 8.1 crafts"}


def scans():
    """Auctionator's price database: h and l are the highest and lowest minimum price of a day, a the offers."""
    r = random.Random(5)
    out = {}
    for item, (*_, price) in ITEMS.items():
        high, low, offers = {}, {}, {}
        drift = r.uniform(-0.012, 0.012)
        for back in range(DAYS - 1, -1, -1):
            day = LAST - back
            weekday = (6 - back) % 7  # 0 is Monday; today is a Sunday
            # Dearer up to the reset on Tuesday, cheap on the weekend when everybody gathers.
            week = 0.17 * math.cos((weekday - 1) / 7 * 2 * math.pi)
            value = price * (1 + week + drift * (DAYS / 2 - back) + r.uniform(-0.05, 0.05))
            low[str(day)] = round(value)
            high[str(day)] = round(value * r.choice([1, 1.04, 1.09, 1.13]))
            offers[str(day)] = round(48 * (1 - 1.6 * week) * r.uniform(0.85, 1.15))
        out[str(item)] = {"m": low[str(LAST)], "h": high, "l": low, "a": offers}
    return out


def lua(value):
    if isinstance(value, dict):
        return "{" + ", ".join(f"[{lua(k)}] = {lua(v)}" for k, v in value.items() if v is not None) + "}"
    if isinstance(value, list):
        return "{" + ", ".join(map(lua, value)) + "}"
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'
    return str(value)


def appdata():
    char = {"level": 29, "lists": lists(), "tips": TIPS, "vendor": VENDOR}
    return lua({"version": 1, "generated": NOW - 1500, "hash": "store", "locale": "enUS", "scanDate": "2026-12-20", "chars": {HERO: char}})


SETUP = f"""
clock, now = {NOW - 1000}, 1000
fire = Sim.Fire
function UnitName(unit) return unit == "npc" and "Vendor" or "{HERO}" end
C_DateAndTime = {{ GetSecondsUntilWeeklyReset = function() return {RESET} - time() end }}
WoWToolsForever_Account = {{ ui = {{ point = {{ "CENTER", "CENTER", 0, 0 }} }} }}
SCENE = {{}}
{"".join(f'SCENE[{i}] = {{ name = {lua(name)}, q = {q}, class = {c}, sub = {s}, icon = {icon}, price = {price} }}' + chr(10) for i, (name, q, (c, s), icon, price) in ITEMS.items())}
ITEM_QUALITY_COLORS = {{}}
for q, c in pairs({{ [0] = {{ 0.62, 0.62, 0.62 }}, {{ 1, 1, 1 }}, {{ 0.12, 1, 0 }}, {{ 0, 0.44, 0.87 }}, {{ 0.64, 0.21, 0.93 }} }}) do
    ITEM_QUALITY_COLORS[q] = {{ r = c[1], g = c[2], b = c[3], hex = ("|cff%02x%02x%02x"):format(c[1] * 255 // 1, c[2] * 255 // 1, c[3] * 255 // 1) }}
end
function link(id) return ("%s|Hitem:%d::::::::29:::::|h[%s]|h|r"):format(ITEM_QUALITY_COLORS[SCENE[id].q].hex, id, SCENE[id].name) end
C_Item.GetItemInfo = function(x)
    local id = tonumber(x) or tonumber(x:match("item:(%d+)"))
    local i = SCENE[id]
    if i then return i.name, link(id), i.q, 30, 25, "", "", 20, "", i.icon, 10, i.class, i.sub, 2 end
end
C_Item.GetItemInfoInstant = function(id) local i = SCENE[id] if i then return id, "", "", "", i.icon, i.class, i.sub end end
C_Item.GetItemNameByID = function(id) return SCENE[id] and SCENE[id].name end
C_Item.GetItemIconByID = function(id) return SCENE[id] and SCENE[id].icon end
C_Item.GetItemQualityByID = function(id) return SCENE[id] and SCENE[id].q end
local function coin(n, name) return n .. "|TInterface\\\\MoneyFrame\\\\UI-" .. name .. "Icon:0:0:2:0|t" end
function GetMoneyString(c)
    local g, s, k = c // 10000, c // 100 % 100, c % 100
    local out = {{}}
    if g > 0 then out[#out + 1] = coin(g, "Gold") end
    if s > 0 then out[#out + 1] = coin(s, "Silver") end
    if k > 0 or #out == 0 then out[#out + 1] = coin(k, "Copper") end
    return table.concat(out, " ")
end
Auctionator.Constants.SCAN_DAY_0 = {NOW - NOW % 86400 - LAST * 86400}
Auctionator.Database.db = {lua(scans())}
TIPLINES = {lua({i: [{"left": left, "right": right, "color": color} for left, right, color in lines] for i, lines in TOOLTIPS.items()})}
local function setItem(tip, id)
    local c = ITEM_QUALITY_COLORS[SCENE[id].q]
    tip:SetText(SCENE[id].name, c.r, c.g, c.b)
    for _, line in ipairs(TIPLINES[id] or {{}}) do
        local r, g, b = line.color:match("(.+), (.+), (.+)")
        r, g, b = tonumber(r), tonumber(g), tonumber(b)
        if line.right then tip:AddDoubleLine(line.left, line.right, r, g, b, 1, 1, 1) else tip:AddLine(line.left, r, g, b) end
    end
    for _, fn in ipairs(postCalls) do fn(tip, {{ id = id, type = 0 }}) end
end
GameTooltip.SetItemByID, ItemRefTooltip.SetItemByID = setItem, setItem
"""


class Tools(SimClient):
    def __init__(self):
        super().__init__(new_runtime("enUS"), lambda runtime: load_addon(runtime, data=appdata()), SETUP)
        # At the auctioneer: the search buttons work.
        self.run("AuctionHouseFrame.shown = true; advance(10)")

    def tab(self, key):
        self.run(f'NS.listsCapture.showTab("{key}"); advance(1); Sim.Settle()')

    def window(self, x, y, scale, width=None, height=None):
        if width:
            self.run(f"WoWToolsForeverListFrame:SetSize({width}, {height}); Sim.Settle()")
        self.place("WoWToolsForeverListFrame", x, y, scale)

    def tooltip(self, item, x, y, scale, name="GameTooltip"):
        self.run(f"{name}:SetOwner(UIParent, 'ANCHOR_RIGHT'); {name}:SetItemByID({item}); {name}:Show()")
        self.place(name, x, y, scale)
