#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["lupa>=2.0", "pillow", "numpy"]
# ///
"""Paints the banner and the pictures for the project page into docs/store.

    uv run scripts/store_images.py            renew the pictures that look different now
    uv run scripts/store_images.py --check    only say which ones would change

The interface is the addon's own code running in a simulated client (scripts/store), with a made-up character and made-up
prices. Icons and the font of the game come from a local export in build/gameart: see docs/curseforge.md. Scenery and
banner are original.
"""
import pathlib
import sys

from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent / "store"))
import gallery  # noqa: E402
import paint  # noqa: E402
from scene import Tools  # noqa: E402

WINDOW = "WoWToolsForeverListFrame"
WIDTH, HEIGHT, SCALE = 960, 520, 1.2
LEFT, TOP = (gallery.UNITS[0] - WIDTH * SCALE) / 2, 116


def banner():
    lines = ["Price history, shopping lists and upgrades", "at the auction house of WoW: Forever"]
    return gallery.banner("WOW TOOLS FOREVER", lines, Image.open(paint.ROOT / "logo.png"), 37, (0.9, 0.38, 0.22), size=74)


def prices():
    t = Tools()
    t.tab("prices")
    t.run("""
        for _, node in ipairs(NS.categories.tree()) do
            for _, sub in ipairs(node.children) do
                if sub.name == "Herb" then NS.history.setCategory(sub) end
            end
        end
        assert(NS.history.category(), "no category for herbs")
        for _, line in ipairs(WoWToolsForeverListFrame.history.rows) do
            if line.id == 3356 then line:Click() end
        end
    """)
    t.window(LEFT, TOP, SCALE, WIDTH, HEIGHT)
    return gallery.picture("What is it worth, and when?", "The price history of everything Auctionator has scanned, with weekends and weekly resets", 19, (0.93, 0.3, 0.1), [t])


def shopping():
    t = Tools()
    t.tab("shopping")
    t.run("WoWToolsForeverListFrame.shopOnlyBtn:Click()")  # both lists fit without the other candidates
    t.window(LEFT, TOP, SCALE, WIDTH, HEIGHT)
    return gallery.picture("Your shopping list at the auction house", "Upgrades for your budget and consumables, computed by the free desktop app. One click searches them all", 7, (0.07, 0.7, 0.1), [t])


def crafting():
    t = Tools()
    t.tab("crafting")
    t.window(LEFT, TOP, SCALE, WIDTH, HEIGHT)
    return gallery.picture("What is worth crafting", "Writs by cost per reputation, the cheapest trade crates and the profit of your recipes", 43, (0.93, 0.62, 0.1), [t])


def tooltips():
    t, more = Tools(), Tools()
    t.tooltip(7728, 170, 150, 1.6)
    t.tooltip(3356, 740, 150, 1.6, "ItemRefTooltip")
    more.tooltip(4234, 740, 270, 1.6)
    more.tooltip(11590, 740, 366, 1.6, "ItemRefTooltip")
    # The hint in the chat when a merchant sells a recipe worth learning.
    t.run("""
        printed = {}
        function GetMerchantNumItems() return 1 end
        function GetMerchantItemID() return 2555 end
        fire("MERCHANT_SHOW")
        assert(#printed == 1, "no hint at the merchant")
        local chat = CreateFrame("Frame", "Chat", UIParent)
        chat:SetSize(640, 58)
        local back = chat:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(0, 0, 0, 0.55)
        local line = chat:CreateFontString(nil, "ARTWORK", "ChatFontNormal")
        line:SetPoint("LEFT", 12, 0)
        line:SetWidth(616)
        line:SetJustifyH("LEFT")
        line:SetText(printed[1])
    """)
    t.place("Chat", 171, 590, 1.6)
    return gallery.picture("The answer is in the tooltip", "Upgrades, reagents, writs and crates in every item tooltip, and a hint when a merchant sells a good recipe", 31, (0.92, 0.6, 0.11), [t, more])


if __name__ == "__main__":
    gallery.main({"banner": banner, "1-prices": prices, "2-shopping": shopping, "3-crafting": crafting, "4-tooltips": tooltips})
