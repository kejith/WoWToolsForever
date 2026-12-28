# /// script
# requires-python = ">=3.11"
# dependencies = ["lupa>=2.0"]
# ///
"""Tests for WoWToolsForever without the game: the addon runs in Lua against a stubbed WoW API.

    uv run tests/test_addon.py

The stubs cover what the scenarios need. Everything else is missing on purpose: the addon has to cope
with API it does not find, the way it does on a client that lacks a function.
"""

import os
import re

from lupa.lua51 import LuaRuntime as Lua51Runtime
from lupa.lua54 import LuaRuntime, lua_type

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
NAME = "WoWToolsForever"


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as f:
        return f.read()


def toc():
    """Fields and file list of the .toc."""
    fields, files = {}, []
    for line in read(f"{NAME}.toc").splitlines():
        line = line.strip()
        m = re.match(r"##\s*([^:]+):\s*(.*)$", line)
        if m:
            fields[m.group(1)] = m.group(2)
        elif line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return fields, files


def lua_to_py(x):
    if lua_type(x) != "table":
        return x
    keys = list(x.keys())
    if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
        return [lua_to_py(x[k]) for k in sorted(keys)]
    return {k: lua_to_py(x[k]) for k in keys}


# A level 46 warlock in Orgrimmar with a hat, a backpack, a bank bag, two quests, one reputation and
# Alchemy. Time only moves through advance(), which also runs the timers that came due.
STUBS = r"""
now, clock, locale, combat, money, favor = 1000, 1763400000, "enUS", false, 50000, 7
timers, printed, counts = {}, {}, {}
frames, postCalls, reloaded, modified = {}, {}, false, false

function print(...) printed[#printed + 1] = table.concat({...}, " ") end
function GetTime() return now end
function time() return clock + math.floor(now) end
date = os.date
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function GetLocale() return locale end
function GetBuildInfo() return "1.60.1", "70938", "Nov 1 2026", 16001 end
function GetMoney() return money end
function InCombatLockdown() return combat end
function UnitAffectingCombat() return combat end
SlashCmdList = {}

C_Timer = {
  -- Never in the same frame, like the client; a frame takes 10 ms.
  After = function(delay, fn) timers[#timers + 1] = { at = now + math.max(delay, 0.01), fn = fn } end,
  NewTicker = function(delay, fn)
    local t = { at = now + delay, fn = fn, every = delay, Cancel = function(self) self.cancelled = true end }
    timers[#timers + 1] = t
    return t
  end,
}
function advance(seconds)
  local target = now + seconds
  while true do
    local best
    for i, t in ipairs(timers) do
      if not t.cancelled and t.at <= target and (not best or t.at < timers[best].at) then best = i end
    end
    if not best then break end
    local t = timers[best]
    now = t.at
    if t.every then t.at = t.at + t.every else table.remove(timers, best) end
    t.fn()
  end
  now = target
end

-- Widgets: frames, font strings and textures share one stub. It keeps what the tests look at (shown,
-- text, scripts, events, slider value, check state) and answers every other widget method with nothing.
local function nothing() end
local widgetMeta = { __index = function(_, key)
  if type(key) == "string" and key:match("^%u") then return nothing end
end }
function widget(kind, name, parent, template)
  local w = { kind = kind, name = name, parent = parent, template = template, shown = true,
              scripts = {}, hooks = {}, events = {}, points = {} }
  function w:Show()
    if not self.shown then
      self.shown = true
      if self.scripts.OnShow then self.scripts.OnShow(self) end
    end
  end
  function w:Hide()
    if self.shown then
      self.shown = false
      if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
  end
  function w:SetShown(on) if on then self:Show() else self:Hide() end end
  function w:IsShown() return self.shown end
  function w:SetText(text) self.text = text end
  function w:GetText() return self.text end
  function w:GetTextWidth() return #(self.text or "") * 7 end
  function w:SetSize(width, height) self.width, self.height = width, height end
  function w:SetWidth(width) self.width = width end
  function w:GetWidth() return self.width end
  function w:GetHeight() return self.height end
  function w:SetScript(what, fn) self.scripts[what] = fn end
  function w:GetScript(what) return self.scripts[what] end
  function w:HookScript(what, fn) self.hooks[what] = fn end
  function w:RegisterEvent(event) self.events[event] = true end
  function w:UnregisterEvent(event) self.events[event] = nil end
  function w:CreateFontString() return widget("FontString", nil, self) end
  function w:CreateTexture() return widget("Texture", nil, self) end
  function w:CreateLine() return widget("Line", nil, self) end
  function w:SetTexture(texture) self.texture = texture end
  function w:SetChecked(on) self.checked = on end
  function w:GetChecked() return self.checked end
  function w:SetEnabled(on) self.enabled = on end
  function w:IsEnabled() return self.enabled ~= false end
  function w:ClearAllPoints() self.points = {} end
  function w:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function w:GetNumPoints() return #self.points end
  function w:GetPoint() if self.points[1] then return "TOPLEFT", UIParent, "TOPLEFT", 300, -200 end end
  function w:SetMinMaxValues(low, high) self.low, self.high = low, high end
  function w:SetValue(value)
    value = math.max(self.low or 0, math.min(self.high or 0, value))
    if value ~= self.value then
      self.value = value
      if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, value) end
    end
  end
  function w:GetValue() return self.value end
  function w:LockHighlight() self.locked = true end
  function w:UnlockHighlight() self.locked = false end
  function w:Click(button)
    if self.scripts.OnClick and self:IsEnabled() then self.scripts.OnClick(self, button or "LeftButton") end
  end
  if template == "UICheckButtonTemplate" then w.Text = widget("FontString", nil, w) end
  -- What the Blizzard templates bring along, as far as the addon looks at it.
  if template == "ButtonFrameTemplate" then
    function w:SetTitle(title) self.titleText = title end
    function w:SetPortraitToAsset(texture) self.portrait = texture end
    w.Inset, w.CloseButton = widget("Frame", nil, w, "InsetFrameTemplate"), widget("Button", nil, w)
  elseif template == "PanelTabButtonTemplate" then
    for _, key in ipairs({ "Text", "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive" }) do
      w[key] = widget("Texture", nil, w)
    end
  elseif template == "UIPanelScrollBarTemplate" then
    w.ScrollUpButton, w.ScrollDownButton = widget("Button", nil, w), widget("Button", nil, w)
  end
  return setmetatable(w, widgetMeta)
end
-- Blizzard's tab functions: they paint a tab as selected or not, and size it to its text.
function PanelTemplates_SelectTab(tab) tab.painted = "selected" end
function PanelTemplates_DeselectTab(tab) tab.painted = "deselected" end
function PanelTemplates_TabResize(tab, padding, absoluteSize, minWidth, maxWidth)
  local width = #(tab.text or "") * 7 + 20 + (padding or 0)
  if maxWidth and width > maxWidth then width = maxWidth elseif minWidth and width < minWidth then width = minWidth end
  tab:SetWidth(width)
end
function CreateFrame(kind, name, parent, template)
  local f = widget(kind, name, parent, template)
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
-- Events reach every frame that registered for them, in the order the frames were created.
function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
UIParent, UISpecialFrames = widget("Frame", "UIParent"), {}
Minimap = widget("Frame", "Minimap", UIParent)
Minimap.width, Minimap.height = 140, 140
function Minimap:GetCenter() return 1000, 700 end
function Minimap:GetEffectiveScale() return 1 end
shiftDown = false
function IsShiftKeyDown() return shiftDown end

-- Tooltips keep their lines; showing an item runs the hooks addons registered for item tooltips.
local function tooltipStub(name)
  local t = widget("GameTooltip", name)
  t.lines = {}
  function t:SetOwner() self.lines = {} end
  function t:SetText(text) self.lines = { text } end
  function t:AddLine(text) self.lines[#self.lines + 1] = text end
  function t:AddDoubleLine(left, right) self.lines[#self.lines + 1] = left .. ": " .. right end
  function t:GetItem() if self.item and items[self.item] then return items[self.item].name, link(self.item) end end
  function t:SetItemByID(id)
    self.item = id
    self.lines = { items[id] and items[id].name or "?" }
    for _, fn in ipairs(postCalls) do fn(self, { id = id, type = 0 }) end
    if self.hooks.OnTooltipSetItem then self.hooks.OnTooltipSetItem(self) end
  end
  return t
end
GameTooltip, ItemRefTooltip, OtherTooltip = tooltipStub("GameTooltip"), tooltipStub("ItemRefTooltip"), tooltipStub("OtherTooltip")
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postCalls[#postCalls + 1] = fn end }

ITEM_QUALITY_COLORS = {}
for quality, hex in pairs({ [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee" }) do
  ITEM_QUALITY_COLORS[quality] = { r = quality / 10, g = 1, b = 1, hex = "|cff" .. hex }
end
function GetMoneyString(copper)
  return ("%dg %ds %dc"):format(copper // 10000, copper // 100 % 100, copper % 100)
end
function IsModifiedClick() return modified end
linked = {}
function HandleModifiedItemClick(itemLink) linked[#linked + 1] = itemLink end
function hooksecurefunc(t, name, fn)
  local original = t[name]
  t[name] = function(...) local r = original(...) fn(...) return r end
end
ChatFrameUtil = { InsertLink = function() return false end }
function GetCursorPosition() return cursorX or 0, cursorY or 0 end

-- The auction house and Auctionator's API for other addons. Shopping lists live in `shopping`, as they
-- do in Auctionator's SavedVariables: they survive a /reload.
AuctionHouseFrame = { shown = false, searched = {}, SearchBar = {} }
function AuctionHouseFrame:IsShown() return self.shown end
function AuctionHouseFrame:SetSearchText(text) self.text = text return true end
function AuctionHouseFrame.SearchBar:StartSearch() table.insert(AuctionHouseFrame.searched, AuctionHouseFrame.text) end
AuctionatorTabs_Shopping = {}
shopping, created, searches = {}, 0, {}

C_AddOns = { GetAddOnMetadata = function() return VERSION end }
C_UI = { Reload = function() reloaded = true end }

-- Character
function UnitName(unit) if unit == "npc" then return "Vendor Bob" end return "Tester", "Smith" end
function UnitClass() return "Warlock", "WARLOCK" end
function UnitRace() return "Orc", "Orc" end
function GetGuildInfo() return nil end
function UnitLevel() return 46 end
function UnitFactionGroup() return "Horde" end
function UnitSex() return 2 end
function UnitXP() return 100 end
function UnitXPMax() return 1000 end
function GetXPExhaustion() return nil end
function GetRealZoneText() return "Orgrimmar" end
function GetSubZoneText() return "" end
function UnitIsDeadOrGhost() return false end
function UnitStat(_, i) return i * 10, i * 10 + 1 end
function UnitHealthMax() return 2000 end
function UnitPowerMax() return 3000 end
function UnitPowerType() return 0, "MANA" end
function GetSpellHitModifier() return 5 end
function GetSpellCritChanceFromStat() return 0.02 end
function GetManaRegen() return 3.5, 1.25 end
function GetManaRegenFromSpirit() return 2.5, 0.75 end
function UnitSpellHaste() return 2 end
C_UnitAuras = { GetAuraDataByIndex = function(unit, i, filter)
  assert(unit == "player" and filter == "HELPFUL")
  return ({ { spellId = 1243, name = "Power Word: Fortitude" }, { spellId = 588, name = "Inner Fire" } })[i]
end }
MANA_PER_INTELLECT = 15
C_Map = {
  GetBestMapForUnit = function() return 1454 end,
  GetMapInfo = function() return { name = "Orgrimmar" } end,
  GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.254 end } end,
}
-- The spellbook: a class page, a general page and a guild page; one spell is only a "future"
-- (level-gated, not learned) entry, one is passive.
C_SpellBook = {
  IsSpellKnown = function(id) return id == 1456 end,
  GetNumSpellBookSkillLines = function() return 3 end,
  GetSpellBookSkillLineInfo = function(i)
    if i == 1 then return { name = "General", itemIndexOffset = 0, numSpellBookItems = 2 } end
    if i == 2 then return { name = "Affliction", itemIndexOffset = 2, numSpellBookItems = 3 } end
    return { name = "Guild", itemIndexOffset = 5, numSpellBookItems = 1, isGuild = true }
  end,
  GetSpellBookItemInfo = function(slot, bank)
    local book = {
      { spellID = 6603, itemType = 1, name = "Attack", subName = "" },
      { spellID = 1454, itemType = 1, name = "Life Tap", subName = "Rank 1" },
      { spellID = 686, itemType = 1, name = "Shadow Bolt", subName = "Rank 3" },
      { spellID = 695, itemType = 2, name = "Shadow Bolt", subName = "Rank 4" },
      { spellID = 132, itemType = 1, name = "Inner Armor", subName = "Passive", isPassive = true },
      { spellID = 99999, itemType = 1, name = "Guild Banner", subName = "" },
    }
    return book[slot]
  end,
}
-- Shadow Bolt costs mana, Life Tap health (power type -2), the passive spell nothing.
C_Spell = {
  GetSpellDescription = function() return "Converts 310 health into 310 mana." end,
  GetSpellName = function(id) return "Spell " .. id end,
  GetSpellPowerCost = function(id)
    if id == 686 then return { { type = 3, cost = 0 }, { type = 0, cost = 148 } } end
    if id == 1454 then return { { type = -2, cost = 310 } } end
    return {}
  end,
  GetSpellInfo = function(id) return { spellID = id, castTime = id == 686 and 2500 or 0 } end,
}
function GetSpellBaseCooldown(id) return id == 1454 and 1500 or 0, 1500 end

-- Items: loaded = false means the client has not received the item from the server yet.
items = {
  [1001] = { name = "Hat of Testing", equipLoc = "INVTYPE_HEAD", classID = 4, loaded = true },
  [1002] = { name = "Staff of Waiting", equipLoc = "INVTYPE_2HWEAPON", classID = 2, sub = 10, loaded = false },
  [1003] = { name = "Old Boots", equipLoc = "INVTYPE_FEET", classID = 4, sub = 2, loaded = true },
  [2447] = { name = "Peacebloom", equipLoc = "", classID = 7, sub = 9, loaded = true },
  [118] = { name = "Minor Healing Potion", equipLoc = "", classID = 0, loaded = true },
  [284583] = { name = "Coin Pouch", equipLoc = "", classID = 15, loaded = true },
  [3000] = { name = "Late Leaf", equipLoc = "", classID = 7, loaded = false, noName = true },
}
local function itemID(x) return type(x) == "number" and x or tonumber(x:match("item:(%d+)")) end
function link(id) return "|cff1eff00|Hitem:" .. id .. "::::::::46:::::|h[" .. items[id].name .. "]|h|r" end
C_Item = {
  GetItemInfo = function(x)
    local id = itemID(x)
    local it = items[id]
    if not it or not it.loaded then return nil end
    return it.name, link(id), 2, 40, 35, "Armor", "Cloth", 1, it.equipLoc, 134400, 100, it.classID, 1, 2
  end,
  GetItemInfoInstant = function(id)
    local it = items[id]
    if it then return id, "Armor", "Cloth", it.equipLoc, 134400, it.classID, it.sub or 1 end
  end,
  GetItemStats = function() return { ITEM_MOD_INTELLECT_SHORT = 10, nested = {} } end,
  GetItemNameByID = function(id) return items[id] and not items[id].noName and items[id].name or nil end,
  GetItemCount = function(id) return counts[id] or 0 end,
  RequestLoadItemDataByID = function(id) if items[id] then items[id].loaded = true end end,
  GetItemIconByID = function(id) return items[id] and 130000 + id or nil end,
}
local function tooltip(id)
  return { lines = {
    { leftText = items[id].name, leftColor = { r = 0.12, g = 1, b = 0 } },
    { leftText = "Head", rightText = "Cloth", leftColor = { r = 1, g = 1, b = 1 } },
    { leftText = "+10 Intellect", leftColor = { r = 1, g = 1, b = 1 } },
    { leftText = "" },
    { leftText = "Equip: Improves your chance to hit by 1%.", leftColor = { r = 0, g = 1, b = 0 } },
  } }
end
-- A bag slot's tooltip also says how the item is bound; the bank's own container (-1) has no bag
-- tooltip, there the link's tooltip serves.
C_TooltipInfo = {
  GetInventoryItem = function(_, slot) return tooltip(1001) end,
  GetItemByID = function(id) return tooltip(id) end,
  GetBagItem = function(bag, slot)
    local s = containers[bag] and containers[bag].slots[slot]
    if not s or bag < 0 then return nil end
    local tip = tooltip(s[1])
    table.insert(tip.lines, 2, { leftText = "Binds when equipped", leftColor = { r = 1, g = 1, b = 1 } })
    return tip
  end,
  GetHyperlink = function(itemLink) return tooltip(tonumber(itemLink:match("item:(%d+)"))) end,
  GetTraitEntry = function(entryID, rank)
    return { lines = { { leftText = ("Increases healing by %d%%."):format(rank * 2), leftColor = { r = 1, g = 0.82, b = 0 } } } }
  end,
}
function GetInventoryItemLink(_, slot) if slot == 1 then return link(1001) end end
function GetInventoryItemID(_, slot) if slot == 1 then return 1001 end end
function GetInventoryItemDurability(slot) return 30, 40 end

Enum = { BagIndex = { Backpack = 0, Bag_1 = 1, Bank = -1, BankBag_1 = 5, AccountBankTab_1 = 13 },
         TooltipDataType = { Item = 0 },
         ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Armor = 4, Projectile = 6, Tradegoods = 7, Recipe = 9,
                       Quiver = 11, Questitem = 12, Miscellaneous = 15 },
         ItemWeaponSubclass = { Axe1H = 0, Axe2H = 1, Staff = 10, Generic = 14, Dagger = 15, Fishingpole = 20 },
         ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Shield = 6 },
         ItemContainerSubclass = { Bag = 0, Soul = 1, Herb = 2 } }
-- The names the client gives to item classes, subclasses and slots, and the auction house's category names.
local classNames = { [0] = "Consumable", [1] = "Container", [2] = "Weapon", [4] = "Armor", [7] = "Trade Goods", [9] = "Recipe",
                     [12] = "Quest", [15] = "Miscellaneous" }
local subClassNames = { [2] = { [1] = "Axes", [10] = "Staves", [14] = "Miscellaneous", [15] = "Daggers", [20] = "Fishing Poles" },
                        [4] = { [0] = "Miscellaneous", [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shields" },
                        [7] = { [7] = "Metal & Stone", [9] = "Herb" } }
local slotNames = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands" }
C_Item.GetItemClassInfo = function(class) return classNames[class] end
C_Item.GetItemSubClassInfo = function(class, sub) return subClassNames[class] and subClassNames[class][sub] end
C_Item.GetItemInventorySlotInfo = function(slot) return slotNames[slot] end
AUCTION_CATEGORY_WEAPONS, AUCTION_CATEGORY_ARMOR, AUCTION_CATEGORY_TRADE_GOODS = "Weapons", "Armor", "Trade Goods"
AUCTION_CATEGORY_MISCELLANEOUS, AUCTION_CATEGORY_QUEST_ITEMS = "Miscellaneous", "Quest Items"
AUCTION_SUBCATEGORY_ONE_HANDED, AUCTION_SUBCATEGORY_TWO_HANDED, AUCTION_SUBCATEGORY_CLOAK = "One-Handed", "Two-Handed", "Cloak"
-- The menu the category button opens: entries[i] = { text, fn, entries }.
local function description()
  local d = { entries = {} }
  function d:CreateButton(text, fn)
    local e = description()
    e.text, e.fn = text, fn
    self.entries[#self.entries + 1] = e
    return e
  end
  return d
end
MenuUtil = { CreateContextMenu = function(owner, generator) lastMenu = description(); generator(owner, lastMenu) end }
function pickMenu(...)
  local node = lastMenu
  for _, text in ipairs({ ... }) do
    local found
    for _, e in ipairs(node.entries) do if e.text == text then found = e end end
    assert(found, "no menu entry " .. text)
    node = found
  end
  node.fn()
end
containers = {
  [0] = { name = "Backpack", size = 16, slots = { [1] = { 2447, 20 }, [2] = { 284583, 1 }, [4] = { 1003, 1 } } },
  [-1] = { name = "Bank", size = 24, slots = { [2] = { 1001, 1 } } },
  [5] = { name = "Bank Bag", size = 8, slots = { [3] = { 118, 5 } } },
  [13] = { name = "Account Bank", size = 8, slots = { [1] = { 118, 99 } } },
}
C_Container = {
  GetContainerNumSlots = function(bag) return containers[bag] and containers[bag].size or 0 end,
  GetContainerItemInfo = function(bag, slot)
    local s = containers[bag] and containers[bag].slots[slot]
    if s then return { itemID = s[1], hyperlink = link(s[1]), stackCount = s[2], isBound = false } end
  end,
  GetBagName = function(bag) return containers[bag].name end,
  GetContainerNumFreeSlots = function(bag) return 3 end,
}

-- Quests, reputation, skills, talents, currency
local log = {
  { isHeader = true, title = "Durotar" },
  { questID = 11, title = "First Quest", level = 5 },
  { questID = 12, title = "Second Quest", level = 6, suggestedGroup = 2 },
  { questID = 13, title = "Hidden", isHidden = true },
}
C_QuestLog = {
  GetNumQuestLogEntries = function() return #log end,
  GetInfo = function(i) return log[i] end,
  IsComplete = function(id) return id == 12 end,
  GetQuestObjectives = function(id) return { { text = "Boars slain: 3/8", finished = false, numFulfilled = 3, numRequired = 8 } } end,
  GetAllCompletedQuestIDs = function() return { 5, 3 } end,
}
function GetQuestLogQuestText(i) return "Description " .. i, "Objective " .. i end
C_Reputation = {
  GetNumFactions = function() return 2 end,
  GetFactionDataByIndex = function(i)
    if i == 1 then return { isHeader = true, name = "Horde" } end
    return { factionID = 76, name = "Orgrimmar", reaction = 5, currentStanding = 4000,
             currentReactionThreshold = 3000, nextReactionThreshold = 9000 }
  end,
}
FACTION_STANDING_LABEL5 = "Friendly"
function GetProfessions() return 1 end
function GetProfessionInfo() return "Alchemy", 0, 150, 225, 0, 0, 171, 0 end
-- One class tree with two nodes: a talent with 3 of 5 points and one without points.
C_ClassTalents = { GetActiveConfigID = function() return 7 end }
C_Traits = {
  GetConfigIDByTreeID = function() return nil end,
  GetConfigInfo = function() return { treeIDs = { 900 } } end,
  GetTreeCurrencyInfo = function() return { { spent = 3, quantity = 1 } } end,
  GetGroupDisplayInfoByTreeID = function() return { { groupID = 31, displayName = "Holy" } } end,
  GetGroupCurrencyInfo = function() return { { traitNodeGroupID = 31, currencyInfos = { { spent = 3 } } } } end,
  GetTreeNodes = function() return { 501, 502 } end,
  GetNodeInfo = function(_, nodeID)
    return { activeRank = nodeID == 501 and 3 or 0, maxRanks = 5, entryIDs = { nodeID + 100 }, groupIDs = { 31 } }
  end,
  GetEntryInfo = function(_, entryID) return { definitionID = entryID + 100 } end,
  GetDefinitionInfo = function(definitionID) return { spellID = 14898 } end,
}
C_CurrencyInfo = { GetCurrencyInfo = function() return { name = "Merchant's Favor", quantity = favor } end }

-- Profession window and merchant
C_TradeSkillUI = {
  GetChildProfessionInfo = function()
    return { professionID = 2485, parentProfessionID = 171, parentProfessionName = "Alchemy",
             professionName = "Classic Alchemy", skillLevel = 150, maxSkillLevel = 225, skillModifier = 0 }
  end,
  GetBaseProfessionInfo = function() return { professionID = 171, professionName = "Alchemy" } end,
  GetAllRecipeIDs = function() return { 2330, 2331, 2332 } end,
  GetRecipeInfo = function(id)
    if id == 2332 then return { name = "Gathering", isGatheringRecipe = true } end
    return { name = "Recipe " .. id, learned = id == 2330, relativeDifficulty = 2, numSkillUps = 1, categoryID = 9 }
  end,
  GetRecipeSchematic = function()
    return { outputItemID = 118, quantityMin = 1, quantityMax = 2, reagentSlotSchematics = {
      { reagents = { { itemID = 2447 } }, quantityRequired = 2, reagentType = 1, required = true } } }
  end,
  GetRecipeSourceText = function() return "Trainer" end,
}
local stock = {
  { id = 3371, price = 100, stackCount = 5, numAvailable = -1 },
  { id = 9300, price = 9000, stackCount = 1, numAvailable = 1 },
  { id = 8000, price = 50, stackCount = 1, numAvailable = -1, hasExtendedCost = true },
}
function GetMerchantNumItems() return #stock end
function GetMerchantItemID(i) return stock[i].id end
C_MerchantFrame = { GetItemInfo = function(i) return stock[i] end }

-- Auctionator: 1001 and 1002 were seen today, 1003 a month ago, 2447 is not equippable and has a price
-- history of three scan days (the lowest price of day 97 was 350, its highest minimum 420). The client
-- does not know the name of 3000 yet.
local day0 = clock - 86400 * 100
Auctionator = { Constants = { SCAN_DAY_0 = day0 }, Database = { db = {
  ["1001"] = { h = { ["100"] = 5 } }, ["1002"] = { h = { ["100"] = 5 } },
  ["1003"] = { h = { ["70"] = 5 } }, ["g:1:2"] = { h = { ["100"] = 5 } }, version = 2,
  ["2447"] = { m = 360, h = { ["95"] = 300, ["97"] = 420, ["100"] = 380 }, l = { ["97"] = 350 },
               a = { ["95"] = 40, ["97"] = 12, ["100"] = 25 } },
  ["3000"] = { m = 7, h = { ["99"] = 7 } },
} } }
local function checked(caller, term)
  assert(type(caller) == "string" and caller ~= "", "caller ID")
  assert(type(term.searchString) == "string", "searchString")
  for _, value in pairs(term) do
    assert(type(value) ~= "string" or not (value:find("[;^]") or value:find('^".*"$')), "bad search term")
  end
  return term
end
Auctionator.API = { v1 = {
  ConvertToSearchString = function(caller, term)
    checked(caller, term)
    return ('"%s";%s;%s'):format(term.searchString, term.categoryKey or "", tostring(term.quantity or ""))
  end,
  CreateShoppingList = function(caller, name, strings)
    assert(type(caller) == "string" and type(name) == "string" and type(strings) == "table")
    shopping[name] = strings
    created = created + 1
  end,
  MultiSearchAdvanced = function(caller, terms)
    local names = {}
    for i, term in ipairs(terms) do
      checked(caller, term)
      names[i] = term.searchString .. (term.quantity and (" x" .. term.quantity) or "") .. (term.isExact and "" or " ~")
    end
    searches[#searches + 1] = names
  end,
} }
Auctionator.Shopping = { ListManager = {
  GetIndexForName = function(_, name) return shopping[name] and 1 or nil end,
  Delete = function(_, name) shopping[name] = nil end,
} }
"""


def new_runtime(locale="enUS"):
    lua = LuaRuntime(register_eval=False)
    lua.execute(STUBS)
    lua.globals().locale = locale
    lua.globals().VERSION = toc()[0]["Version"]
    return lua


def load_addon(lua, request=None, enter=True, data=None, sync_history=None):
    """Runs the files of the .toc like the client does on login or /reload: in order, sharing one table.
    `request`, `data` and `sync_history` are what the desktop app wrote into AppRequest.lua, AppData.lua and SyncHistory.lua."""
    load = lua.eval("function(src, name) return assert(load(src, name)) end")
    lua.execute("timers, frames, postCalls = {}, {}, {}")
    ns = lua.table()
    for name in toc()[1]:
        if name == "AppRequest.lua":
            lua.execute(f"WoWToolsForever_AppRequest = {request or 'nil'}")
        elif name == "AppData.lua":
            lua.execute(f"WoWToolsForever_AppData = {data or 'nil'}")
        elif name == "SyncHistory.lua":
            lua.execute(f"WoWToolsForever_SyncHistory = {sync_history or 'nil'}")
        else:
            load(read(name), name)(NAME, ns)
    lua.execute('fire("ADDON_LOADED", "WoWToolsForever")')
    if enter:
        lua.execute('fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD", true, false); advance(4)')
    return ns


def char(lua):
    return lua_to_py(lua.globals().WoWToolsForever_Char)


def account(lua):
    return lua_to_py(lua.globals().WoWToolsForever_Account)


def printed(lua):
    out = lua_to_py(lua.globals().printed)
    return out if isinstance(out, list) else []


def test_snapshot():
    lua = new_runtime()
    load_addon(lua)
    c = char(lua)
    assert c["errors"] == {}, c["errors"]
    assert c["schema"] == 1 and c["addon"]["version"] == toc()[0]["Version"]
    assert c["client"] == {"version": "1.60.1", "build": 70938, "interface": 16001, "locale": "enUS"}
    who = c["character"]
    assert (who["name"], who["surname"], who["level"], who["classFile"], who["money"]) == ("Tester", "Smith", 46, "WARLOCK", 50000)
    assert who["map"] == {"id": 1454, "name": "Orgrimmar", "x": 50, "y": 25.4} and "subzone" not in who
    stats = who["stats"]
    assert stats["intellect"] == 41 and stats["spellHit"] == 5 and stats["critFromIntellect"] == 2
    assert stats["lifeTap"] == {"id": 1456, "text": "Converts 310 health into 310 mana."}
    assert stats["manaRegen"] == {"base": 3.5, "casting": 1.25, "spirit": 2.5, "spiritCasting": 0.75}
    assert stats["spellHaste"] == 2
    assert who["buffs"] == [{"id": 1243, "name": "Power Word: Fortitude"}, {"id": 588, "name": "Inner Fire"}]
    assert "meleeCrit" not in stats  # GetCritChance does not exist here; a missing function is not an error

    hat = c["equipment"][0]
    assert hat["id"] == 1001 and hat["slot"] == 1 and hat["durability"] == [30, 40] and hat["equipLoc"] == "INVTYPE_HEAD"
    assert hat["stats"] == {"ITEM_MOD_INTELLECT_SHORT": 10}
    # Line 1 (the name) and empty lines are dropped; a right column is joined with " | ".
    assert hat["tooltip"] == ["Head | Cloth", "+10 Intellect", "Equip: Improves your chance to hit by 1%."]
    assert hat["tipColors"] == ["ffffff", "ffffff", "00ff00"]

    bag = c["bags"][0]
    assert bag["id"] == 0 and bag["size"] == 16
    assert [(i["id"], i["count"]) for i in bag["items"]] == [(2447, 20), (284583, 1), (1003, 1)]
    # Gear in a bag carries what the app needs to rate it; anything else stays a plain record.
    herb, boots = bag["items"][0], bag["items"][2]
    assert (herb["classID"], herb["bind"]) == (7, 2) and "stats" not in herb and "tooltip" not in herb
    assert (boots["equipLoc"], boots["classID"], boots["subclassID"], boots["bind"]) == ("INVTYPE_FEET", 4, 1, 2)
    assert boots["stats"] == {"ITEM_MOD_INTELLECT_SHORT": 10} and "bound" not in boots
    assert boots["tooltip"][:2] == ["Binds when equipped", "Head | Cloth"] and len(boots["tipColors"]) == len(boots["tooltip"])
    assert "bank" not in c  # only readable while the bank is open
    assert [q["id"] for q in c["quests"]] == [11, 12] and c["quests"][0]["category"] == "Durotar"
    assert c["quests"][1]["complete"] is True and c["quests"][1]["suggestedGroup"] == 2
    assert c["quests"][0]["objectives"][0]["have"] == 3 and c["quests"][0]["description"] == "Description 2"
    assert c["completedQuests"] == [3, 5]
    rep = c["reputation"][0]
    assert (rep["id"], rep["category"], rep["standing"], rep["value"], rep["max"]) == (76, "Horde", "Friendly", 4000, 9000)
    assert c["skills"]["professions"][0] == {"name": "Alchemy", "rank": 150, "max": 225, "skillLine": 171}
    assert c["currencies"] == {3402: {"name": "Merchant's Favor", "quantity": 7}}

    book = c["spellbook"]
    assert book["count"] == 4 and set(book["spells"]) == {6603, 1454, 686, 132}
    assert book["spells"][686] == {"name": "Shadow Bolt", "rank": "Rank 3", "cost": 148, "castTime": 2500,
                                   "text": "Converts 310 health into 310 mana."}
    # A cost that is not mana names its power type; an instant spell has cast time 0.
    tap = book["spells"][1454]
    assert (tap["cost"], tap["costType"], tap["castTime"], tap["cooldown"]) == (310, -2, 0, 1500)
    assert book["spells"][132]["passive"] is True and "cost" not in book["spells"][132]

    # Talents: only nodes with points, with the tooltip of the learned rank.
    tree = c["talents"]["class"][0]
    assert (tree["spent"], tree["unspent"]) == (3, 1) and tree["groups"] == [{"id": 31, "name": "Holy", "spent": 3}]
    assert tree["talents"] == [{"name": "Spell 14898", "spellID": 14898, "rank": 3, "maxRank": 5, "group": "Holy",
                                "text": "Converts 310 health into 310 mana.", "tip": ["Increases healing by 6%."]}]
    assert 695 not in book["spells"], "a future (level-gated) spell is not learned"
    assert 99999 not in book["spells"], "the guild page is not the character's book"
    print("ok test_snapshot")


def test_physical_and_pet_stats():
    lua = new_runtime()
    lua.execute(r"""
        function UnitClass() return "Warrior", "WARRIOR" end
        function UnitPowerType() return 1, "RAGE" end
        function UnitPowerMax() return 100 end
        function UnitAttackPower(unit)
          if unit == "pet" then return 120, 10, 0 end
          return 400, 50, -10
        end
        function UnitRangedAttackPower() return 250, 20, 0 end
        function GetCritChance() return 18.5 end
        function GetRangedCritChance() return 12.25 end
        function GetHitModifier() return 6 end
        function GetDodgeChance() return 8.4 end
        function GetParryChance() return 5.2 end
        function GetBlockChance() return 6.0 end
        function GetShieldBlock() return 48 end
        function UnitDefenseSkill() return 300, 15 end
        function UnitAttackSpeed(unit)
          if unit == "pet" then return 2.0 end
          return 2.6, 1.8
        end
        function UnitDamage(unit)
          if unit == "pet" then return 30, 45 end
          return 120, 180, 60, 95
        end
        function UnitRangedDamage() return 2.9, 80, 140 end
        function GetMeleeHaste() return 15 end
        function GetRangedHaste() return 10 end
        function IsDualWielding() return true end
        function GetCritChanceFromAgility() return 6.2 end
        function GetShapeshiftForm() return 2 end
        function GetShapeshiftFormInfo(i) return 132341, true, true, 71 end
        function UnitExists(unit) return unit == "pet" end
        function UnitName(unit) if unit == "pet" then return "Fang" end return "Grom", "Ironjaw" end
        function UnitCreatureFamily() return "Wolf" end
        function UnitLevel(unit) return unit == "pet" and 45 or 46 end
        function UnitHealthMax(unit) return unit == "pet" and 1400 or 2600 end
        function GetOffhandHitModifier() return 9 end
        function GetExpertise() return 5.5, 4.0 end
        function GetArmorPenetration() return 250 end
        function GetSpellPenetration() return 20 end
        function GetOverrideSpellPowerByAP() return 30 end
        function GetOverrideAPBySpellPower() return 0 end
    """)
    load_addon(lua)
    c = char(lua)
    assert c["errors"] == {}, c["errors"]
    who = c["character"]
    assert who["classFile"] == "WARRIOR"
    st = who["stats"]
    assert st["powerType"] == "RAGE" and st["powerMax"] == 100
    assert st["attackPower"] == 440 and st["rangedAttackPower"] == 270
    assert st["meleeCrit"] == 18.5 and st["rangedCrit"] == 12.25 and st["meleeHit"] == 6
    assert st["offhandHit"] == 3 and st["expertise"] == 5.5 and st["offhandExpertise"] == 4.0
    assert st["armorPen"] == 250 and st["spellPen"] == 20 and st["overrideSpByAp"] == 30
    assert st["defense"] == 315 and st["blockValue"] == 48 and st["parry"] == 5.2 and st["block"] == 6.0
    assert st["meleeSpeed"] == 2.6 and st["offhandSpeed"] == 1.8
    assert st["meleeDamage"] == {"min": 120, "max": 180}
    assert st["offhandDamage"] == {"min": 60, "max": 95}
    assert st["rangedSpeed"] == 2.9 and st["rangedDamage"] == {"min": 80, "max": 140}
    assert st["meleeHaste"] == 15 and st["rangedHaste"] == 10 and st["dualWield"] is True
    assert st["critFromAgility"] == 6.2
    assert st["form"] == {"index": 2, "spellID": 71, "name": "Spell 71"}
    assert who["pet"] == {
        "name": "Fang", "family": "Wolf", "level": 45, "healthMax": 1400,
        "attackPower": 130, "speed": 2.0, "damage": {"min": 30, "max": 45},
    }
    print("ok test_physical_and_pet_stats")


def test_stats_in_an_instance():
    lua = new_runtime()
    load_addon(lua)
    before = char(lua)
    outside = before["character"]
    assert outside["statsUpdated"] == before["updated"] and "statsKept" not in outside
    # In a dungeon the client answers with secret values for the stats and the auras; the snapshot keeps
    # the stats and buffs of the last one taken outside and everything else is new.
    lua.execute('''
        local secret = {}
        function issecretvalue(v) return v == secret end
        local function hidden() return secret, secret end
        saved = { UnitStat, UnitArmor, GetSpellBonusDamage, GetSpellCritChance, GetSpellBonusHealing, GetManaRegen,
                  C_UnitAuras.GetAuraDataByIndex }
        UnitStat, UnitArmor, GetSpellBonusDamage, GetSpellCritChance, GetSpellBonusHealing, GetManaRegen =
            hidden, hidden, hidden, hidden, hidden, hidden
        C_UnitAuras.GetAuraDataByIndex = function() return { spellId = secret, name = secret } end
        money = 70000; fire("PLAYER_MONEY"); advance(3)''')
    c = char(lua)
    inside = c["character"]
    assert c["updated"] > before["updated"] and inside["money"] == 70000 and c["errors"] == {}
    assert inside["stats"] == outside["stats"] and inside["stats"]["intellect"] == 41
    assert inside["buffs"] == outside["buffs"]
    assert inside["statsKept"] is True and inside["statsUpdated"] == before["updated"]
    # A second snapshot in there keeps them as well, with the time they were read.
    lua.execute('money = 80000; fire("PLAYER_MONEY"); advance(3)')
    again = char(lua)["character"]
    assert again["money"] == 80000 and again["stats"] == outside["stats"] and again["statsUpdated"] == before["updated"]
    # Outside again the stats are read anew.
    lua.execute('''UnitStat, UnitArmor, GetSpellBonusDamage, GetSpellCritChance, GetSpellBonusHealing, GetManaRegen,
            C_UnitAuras.GetAuraDataByIndex = table.unpack(saved)
        function UnitStat(_, i) return i * 20, i * 20 + 1 end
        fire("PLAYER_MONEY"); advance(3)''')
    c = char(lua)
    assert c["character"]["stats"]["intellect"] == 81 and "statsKept" not in c["character"]
    assert c["character"]["statsUpdated"] == c["updated"] > before["updated"]

    # A character that was never seen outside has nothing to keep: the stats stay as they come.
    lua = new_runtime()
    lua.execute('''
        local secret = {}
        function issecretvalue(v) return v == secret end
        function UnitStat() return secret, secret end''')
    load_addon(lua)
    fresh = char(lua)["character"]
    assert "intellect" not in fresh["stats"] and "statsKept" not in fresh and "statsUpdated" not in fresh
    print("ok test_stats_in_an_instance")


def test_combat_and_bank():
    lua = new_runtime()
    load_addon(lua)
    first = char(lua)["updated"]
    # In combat values are unreliable: the snapshot waits for the end of the fight.
    lua.execute('combat, money = true, 60000; fire("PLAYER_MONEY"); advance(10)')
    assert char(lua)["updated"] == first and char(lua)["character"]["money"] == 50000
    lua.execute('combat = false; fire("PLAYER_REGEN_ENABLED"); advance(3)')
    assert char(lua)["updated"] > first and char(lua)["character"]["money"] == 60000

    # The bank: every character bank container, never the account bank.
    lua.execute('fire("BANKFRAME_OPENED"); advance(3)')
    bank = char(lua)["bank"]
    assert [b["id"] for b in bank["containers"]] == [-1, 5] and bank["containers"][1]["items"][0]["id"] == 118
    # Gear in the bank's own container has no bag tooltip: the link's tooltip serves.
    hat = bank["containers"][0]["items"][0]
    assert hat["id"] == 1001 and hat["stats"] == {"ITEM_MOD_INTELLECT_SHORT": 10}
    assert hat["tooltip"] == ["Head | Cloth", "+10 Intellect", "Equip: Improves your chance to hit by 1%."]
    # A failing section keeps its old data and reports the error.
    lua.execute('C_QuestLog.GetNumQuestLogEntries = function() error("boom") end; fire("QUEST_LOG_UPDATE"); advance(3)')
    c = char(lua)
    assert "boom" in c["errors"]["quests"] and len(c["quests"]) == 2
    print("ok test_combat_and_bank")


SECTIONS = ["character", "currencies", "equipment", "bags", "quests", "completedQuests", "reputation", "skills",
            "talents", "spellbook"]


def reread(lua, event, wait=3):
    """Fires the event and tells which sections were read again after it (a read makes a new table)."""
    before = {key: lua.globals().WoWToolsForever_Char[key] for key in SECTIONS}
    lua.execute(f"fire({event}); advance({wait})")
    same = lua.eval("rawequal")
    return {key for key in SECTIONS if not same(before[key], lua.globals().WoWToolsForever_Char[key])}


def test_refresh_reads_what_changed():
    lua = new_runtime()
    load_addon(lua)
    always = {"character", "currencies"}
    # Texts asked for the first time may come late: those sections are read a second time, then no more.
    assert reread(lua, "'PLAYER_MONEY'") == always | {"equipment", "bags", "talents", "spellbook"}
    for event, sections in {
        "'PLAYER_MONEY'": set(),
        "'PLAYER_XP_UPDATE', 'player'": set(),
        "'ZONE_CHANGED'": set(),
        "'ZONE_CHANGED_NEW_AREA'": set(),
        "'PLAYER_GUILD_UPDATE', 'player'": set(),
        "'UPDATE_SHAPESHIFT_FORM'": set(),
        "'BAG_UPDATE_DELAYED'": {"bags"},
        "'PLAYER_EQUIPMENT_CHANGED', 1, false": {"equipment", "bags", "skills"},
        # The same gear: only its durability is looked at (test_unchanged_items_are_not_read_again).
        "'UNIT_INVENTORY_CHANGED', 'player'": set(),
        "'UPDATE_INVENTORY_DURABILITY'": set(),
        "'QUEST_LOG_UPDATE'": {"quests", "completedQuests"},
        "'QUEST_TURNED_IN', 11, 0, 0": {"quests", "completedQuests"},
        "'UPDATE_FACTION'": {"reputation"},
        "'SKILL_LINES_CHANGED'": {"skills"},
        "'SPELLS_CHANGED'": {"spellbook", "skills"},
        "'LEARNED_SPELL_IN_SKILL_LINE', 686, 1, false": {"spellbook", "skills", "equipment", "bags"},
        "'TRAIT_CONFIG_UPDATED', 7": {"talents", "spellbook"},
        "'TRAIT_TREE_CURRENCY_INFO_UPDATED', 900": {"talents"},
        "'ACTIVE_COMBAT_CONFIG_CHANGED', 7": {"talents", "spellbook"},
        "'CURRENCY_DISPLAY_UPDATE', 3402, 7, 1": {"talents"},
        "'PLAYER_LEVEL_UP', 47": set(SECTIONS),
        "'PLAYER_ENTERING_WORLD', false, false": set(SECTIONS),
        "'BANKFRAME_OPENED'": {"bags"},
    }.items():
        assert reread(lua, event) == always | sections, event
    lua.execute("fire('BANKFRAME_CLOSED')")
    # Somebody else's gear is none of our business.
    assert reread(lua, "'UNIT_INVENTORY_CHANGED', 'party1'") == set()
    # Auras only touch the character, some seconds later.
    assert reread(lua, "'UNIT_AURA', 'player'", 25) == {"character"}
    # Events of one burst add up, also over a fight.
    lua.execute("combat = true; fire('QUEST_LOG_UPDATE'); fire('SKILL_LINES_CHANGED')")
    assert reread(lua, "'PLAYER_MONEY'") == set()
    lua.execute("combat = false")
    assert reread(lua, "'PLAYER_REGEN_ENABLED'") == always | {"quests", "completedQuests", "skills"}
    # The cast times of the spellbook belong to the spell haste next to them.
    lua.execute("function UnitSpellHaste() return 5 end")
    assert reread(lua, "'PLAYER_MONEY'") == always | {"spellbook"}
    assert reread(lua, "'PLAYER_MONEY'") == always
    # An item the client has not loaded, and a section that failed, are tried again with the next refresh.
    lua.execute("containers[0].slots[5] = { 1002, 1 }")
    assert reread(lua, "'BAG_UPDATE_DELAYED'") == always | {"bags"}
    assert reread(lua, "'PLAYER_MONEY'") == always | {"bags"}
    lua.execute("items[1002].loaded = true")
    reread(lua, "'PLAYER_MONEY'")
    assert char(lua)["bags"][0]["items"][-1]["quality"] == 2
    assert reread(lua, "'PLAYER_MONEY'") == always
    lua.execute("questInfo = C_QuestLog.GetInfo; C_QuestLog.GetInfo = function() error('boom') end")
    assert "quests" not in reread(lua, "'QUEST_LOG_UPDATE'") and "boom" in char(lua)["errors"]["quests"]
    lua.execute("C_QuestLog.GetInfo = questInfo")
    assert "quests" in reread(lua, "'PLAYER_MONEY'") and char(lua)["errors"] == {}
    print("ok test_refresh_reads_what_changed")


# Counts the tooltips read from the client, and lets the hat and the boots show their durability.
TOOLTIP_READS = r"""
worn, reads = { 30, 40 }, { gear = 0, bags = 0 }
function GetInventoryItemDurability(slot) if slot == 1 then return worn[1], worn[2] end end
local gear, bag = C_TooltipInfo.GetInventoryItem, C_TooltipInfo.GetBagItem
C_TooltipInfo.GetInventoryItem = function(...)
  reads.gear = reads.gear + 1
  local tip = gear(...)
  if not noLine then table.insert(tip.lines, { leftText = ("Haltbarkeit %d / %d"):format(worn[1], worn[2]) }) end
  return tip
end
C_TooltipInfo.GetBagItem = function(...) reads.bags = reads.bags + 1 return bag(...) end
bagDurability = 20
C_Container.GetContainerItemDurability = function(bag, slot)
  if containers[bag].slots[slot][1] == 1003 then return bagDurability, 20 end
end
function readsOf(event, ...)
  reads.gear, reads.bags = 0, 0
  fire(event, ...)
  advance(3)
  return reads.gear, reads.bags
end
"""


def test_unchanged_items_are_not_read_again():
    lua = new_runtime()
    lua.execute(TOOLTIP_READS)
    load_addon(lua)
    lua.execute("readsOf('PLAYER_MONEY')")  # the second read of texts that may have come late
    reads = lambda event: tuple(lua.eval(f"{{ readsOf({event}) }}").values())
    hat = lambda: char(lua)["equipment"][0]
    backpack = lambda: {i["slot"]: i for i in char(lua)["bags"][0]["items"]}

    # Wear changes the number and the line of the tooltip, without a look at the tooltip.
    lua.execute("worn[1] = 29")
    assert reads("'UPDATE_INVENTORY_DURABILITY'") == (0, 0)
    assert hat()["durability"] == [29, 40] and hat()["tooltip"][-1] == "Haltbarkeit 29 / 40", hat()
    assert reads("'UNIT_INVENTORY_CHANGED', 'player'") == (0, 0)
    # Broken gear looks different, and so does repaired gear; other events read it as before.
    for event, value in (("'UPDATE_INVENTORY_DURABILITY'", 0), ("'UPDATE_INVENTORY_DURABILITY'", 40),
                         ("'LEARNED_SPELL_IN_SKILL_LINE', 686, 1, false", 40)):
        lua.execute(f"worn[1] = {value}")
        assert reads(event)[0] == 1 and hat()["durability"] == [value, 40], (event, value)
    # An oil on the weapon and other gear are read, and the new gear once more because its text may be late.
    lua.execute("function GetWeaponEnchantInfo() return true, 1200000, 0, 2628 end")
    assert reads("'UNIT_INVENTORY_CHANGED', 'player'")[0] == 1
    lua.execute("""function GetInventoryItemLink(_, slot) if slot == 1 then return link(1003) end end""")
    assert [reads("'UNIT_INVENTORY_CHANGED', 'player'")[0] for _ in range(3)] == [1, 1, 0]
    # A tooltip without that line is read again instead of keeping a wrong number.
    lua.execute("noLine = true")
    assert reads("'LEARNED_SPELL_IN_SKILL_LINE', 686, 1, false")[0] == 1
    lua.execute("worn[1] = 39")
    assert reads("'UPDATE_INVENTORY_DURABILITY'")[0] == 1 and hat()["durability"] == [39, 40]

    # Bags: a changed stack or an item moved to another slot reads no tooltip.
    before = backpack()[4]
    assert reads("'BAG_UPDATE_DELAYED'") == (0, 0)
    lua.execute("local s = containers[0].slots; s[1][2] = 21; s[9], s[4] = s[4], nil")
    assert reads("'BAG_UPDATE_DELAYED'") == (0, 0)
    bag = backpack()
    assert bag[1]["count"] == 21 and 4 not in bag and bag[9] == {**before, "slot": 9}, bag
    # A new item is read, and once more with the next refresh; the boots beside it are not.
    lua.execute("containers[0].slots[5] = { 1001, 1 }")
    assert [reads(e)[1] for e in ("'BAG_UPDATE_DELAYED'", "'PLAYER_MONEY'", "'PLAYER_MONEY'")] == [1, 1, 0]
    # Two of the same item, worn boots, and everything after a level up.
    lua.execute("containers[0].slots[6] = { 1001, 1 }")
    assert reads("'BAG_UPDATE_DELAYED'")[1] == 0 and backpack()[6]["tooltip"] == backpack()[5]["tooltip"]
    lua.execute("bagDurability = 19")
    assert reads("'BAG_UPDATE_DELAYED'")[1] == 1
    assert reads("'PLAYER_LEVEL_UP', 47") == (1, 3)
    # A requirement in red may be met any time, so such an item is read every time.
    lua.execute("""
        local plain = C_TooltipInfo.GetBagItem
        C_TooltipInfo.GetBagItem = function(bag, slot)
          local tip = plain(bag, slot)
          if slot == 9 then table.insert(tip.lines, { leftText = "Requires Swords", leftColor = { r = 1, g = 0.125, b = 0.125 } }) end
          return tip
        end
        bagDurability = 18""")
    assert [reads("'BAG_UPDATE_DELAYED'")[1] for _ in range(3)] == [1, 1, 1]
    # A check that comes with a full read does not weaken it.
    lua.execute("fire('PLAYER_EQUIPMENT_CHANGED', 1, false)")
    assert reads("'BAG_UPDATE_DELAYED'") == (1, 3)
    print("ok test_unchanged_items_are_not_read_again")


def test_refresh_reads_one_section_per_frame():
    lua = new_runtime()
    lua.execute("""
        sections = {} -- which sections were read at which time
        local function note(where, name, key)
          local fn = where[name]
          where[name] = function(...) sections[#sections + 1] = { key, GetTime() } return fn(...) end
        end
        note(_G, "GetXPExhaustion", "character")
        note(_G, "GetInventoryItemDurability", "equipment")
        note(C_Container, "GetBagName", "bags")
        note(C_QuestLog, "GetAllCompletedQuestIDs", "completedQuests")
        note(C_SpellBook, "GetNumSpellBookSkillLines", "spellbook")""")
    load_addon(lua)

    def frames():
        out = {}
        for key, at in lua_to_py(lua.globals().sections):
            out.setdefault(round(at, 3), set()).add(key)
        lua.execute("sections = {}")
        return list(out.values())

    everything = {"character", "equipment", "bags", "completedQuests", "spellbook"}
    first = frames()
    assert all(len(f) == 1 for f in first) and set().union(*first) == everything, first
    # A fight that starts in between stops it; the rest follows after the fight.
    lua.execute("fire('PLAYER_LEVEL_UP', 47); advance(2.005)")
    lua.execute("combat = true; advance(5)")
    began = frames()
    assert began == [{"character"}], began
    lua.execute("combat = false; fire('PLAYER_REGEN_ENABLED'); advance(3)")
    assert set().union(*frames()) == everything
    # An event for a section that was just read is not lost.
    lua.execute("fire('PLAYER_LEVEL_UP', 47); advance(2.035); fire('BAG_UPDATE_DELAYED'); advance(3)")
    assert [f for f in frames() if f == {"character"}] == [{"character"}] * 2
    # A sync reads everything at once: the UI reloads right after it.
    lua.execute("fire('PLAYER_LEVEL_UP', 47); advance(2.005); sections = {}")
    slash(lua, "sync")
    assert frames() == [everything]
    lua.execute("advance(5)")
    assert frames() == []
    print("ok test_refresh_reads_one_section_per_frame")


def test_long_lists_take_several_frames():
    lua = new_runtime()
    ns = load_addon(lua)
    lua.globals().spread = ns.spread
    # Without a clock 500 items a frame, with one as many as fit into 2 ms; the order stays.
    lua.execute("""
        list, seen, doneAt = {}, {}, nil
        for i = 1, 1200 do list[i] = i end
        function run(now)
          seen, doneAt = {}, nil
          spread("test", list, function(i) seen[#seen + 1] = i end, function() doneAt = #seen end, now)
        end
        run()""")
    assert lua.eval("#seen") == 500 and lua.eval("doneAt") is None
    lua.execute("advance(1)")
    assert lua.eval("doneAt") == 1200 and lua.eval("seen[1200]") == 1200
    lua.execute("run(true)")
    assert lua.eval("doneAt") == 1200
    lua.execute("list = {} run()")
    assert lua.eval("doneAt") == 0

    # A big scan: both consumers find every item, and a visit to the auction house that ends twice reads it once.
    lua = new_runtime()
    lua.execute("""
        local entry = Auctionator.Database.db["1001"]
        for id = 10001, 11700 do
          items[id] = { name = "Trinket " .. id, equipLoc = "INVTYPE_TRINKET", classID = 4, loaded = true }
          Auctionator.Database.db[tostring(id)] = entry
        end""")
    lua.globals().ns = load_addon(lua, data=app_data())
    slash(lua, "price trinket")
    h = history_panel(lua)
    lua.execute("advance(1)")
    assert h.status.text.startswith("1700 "), h.status.text
    slash(lua, "price 10001")
    labels = lambda: [h.plot.labels["items"][i].text for i in range(1, h.plot.labels.used + 1)]
    shown = labels()
    lua.execute("""
        started = {}
        local spread = ns.spread
        ns.spread = function(label, ...) started[#started + 1] = label return spread(label, ...) end
        items[11701] = { name = "Trinket 11701", equipLoc = "INVTYPE_TRINKET", classID = 4, loaded = true }
        Auctionator.Database.db["11701"] = { m = 5, h = { ["108"] = 5 } }
        fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_CLOSED"); advance(60)""")
    # The plot of an item without a price today goes on to the new scan day, which the list finds late.
    late = labels()
    slash(lua, "price 10001")
    assert late == labels() and late != shown, (shown, late)
    slash(lua, "price trinket")
    assert h.status.text.startswith("1701 "), h.status.text
    assert sorted(lua_to_py(lua.globals().started)) == ["history.index", "itemRun"]
    export = lua_to_py(lua.globals().WoWToolsForever_Items)
    assert export["lastRun"]["total"] == 1703 and 11701 in export["items"], export["lastRun"]
    print("ok test_long_lists_take_several_frames")


def test_performance_log():
    import importlib.util
    import tempfile

    # A clock that only moves while the addon works: reading the bags takes 6 ms, the quests 3 ms.
    cost = """
        ms, native = 0, 40
        function debugprofilestop() return ms end
        local bags, quests = C_Container.GetContainerNumSlots, C_QuestLog.GetNumQuestLogEntries
        C_Container.GetContainerNumSlots = function(bag) if bag == 0 then ms = ms + 6 end return bags(bag) end
        C_QuestLog.GetNumQuestLogEntries = function() ms = ms + 3 return quests() end
        Enum.AddOnProfilerMetric = { CountTimeOver1Ms = 5, CountTimeOver5Ms = 6, CountTimeOver10Ms = 7 }
        C_AddOnProfiler = { GetAddOnMetric = function(name, metric)
          assert(name == "WoWToolsForever")
          return metric == 6 and native or 0
        end }"""

    # Off: nothing is recorded, not even after a reload.
    lua = new_runtime()
    lua.execute(cost)
    load_addon(lua)
    lua.execute("fire('BAG_UPDATE_DELAYED'); advance(3); fire('PLAYER_LOGOUT')")
    assert "perf" not in account(lua)

    # On: from now on, and again after the next login.
    slash(lua, "perf on")
    lua.execute("fire('BAG_UPDATE_DELAYED'); fire('QUEST_LOG_UPDATE'); native = 42; advance(3); fire('BAG_UPDATE_DELAYED'); advance(3)")
    lua.execute("fire('PLAYER_LOGOUT')")
    s = account(lua)["perf"]["sessions"][0]
    assert s["labels"]["bags"] == {"n": 2, "sum": 12, "max": 6, "over1": 2, "over5": 2, "over10": 0}, s["labels"]
    assert s["labels"]["refresh"]["sum"] == 15 and s["labels"]["quests"]["sum"] == 3
    assert s["labels"]["export.BAG_UPDATE_DELAYED"]["n"] == 2
    # A frame counts once, however deep its measurements are nested.
    assert s["frames"]["sum"] == 15 and s["frames"]["max"] == 6 and s["frames"]["over5"] == 2, s["frames"]
    assert [f["what"] for f in s["slow"]] == ["refresh 6.0 (bags 6.0)"] * 2, s["slow"]
    assert s["native"] == {"over1": 0, "over5": 2, "over10": 0} and s["secs"] == 6

    # Several measurements next to each other in one frame add up; one that fails does not disturb the rest.
    ns = load_addon(lua)
    assert len(account(lua)["perf"]["sessions"]) == 2
    slash(lua, "perf reset")
    lua.globals().perf = ns.perf
    lua.execute("""
        local function work(n) return function(...) ms = ms + n return ... end end
        advance(1)
        a, b, c = perf.run("one", work(4), 1, nil, 3)
        failed = not pcall(perf.run, "bad", function() perf.run("inner", work(2)) error("boom") end)
        perf.run("two", work(1))
        fire("PLAYER_LOGOUT")""")
    assert lua.eval("a == 1 and b == nil and c == 3 and failed")
    s = account(lua)["perf"]["sessions"][0]
    assert s["slow"][0]["what"] == "one 4.0, inner 2.0, two 1.0" and s["frames"]["n"] == 1 and "bad" not in s["labels"], s

    # Limits: five sessions, 200 slow frames.
    lua.execute("for _ = 1, 250 do advance(1) perf.run('slow', function() ms = ms + 7 end) end")
    for _ in range(6):
        load_addon(lua)
    sessions = account(lua)["perf"]["sessions"]
    assert len(sessions) == 5
    slash(lua, "perf reset")
    ns = load_addon(lua)
    lua.globals().perf = ns.perf
    lua.execute("for _ = 1, 250 do advance(1) perf.run('slow', function() ms = ms + 7 end) end fire('PLAYER_LOGOUT')")
    s = account(lua)["perf"]["sessions"][0]
    assert len(s["slow"]) == 200 and s["labels"]["slow"]["n"] == 250

    # The chat report, and the script that reads the saved file.
    lua.execute("printed = {}")
    slash(lua, "perf")
    out = printed(lua)
    assert "performance log is on" in out[0] and "251 frames over 5 ms" in out[1] and "slow: 250x, average 7.00 ms" in out[2], out
    spec = importlib.util.spec_from_file_location("perf_report", os.path.join(ROOT, "scripts", "perf_report.py"))
    script = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(script)
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "WoWToolsForever.lua")
        with open(path, "w", encoding="utf-8") as f:
            f.write("""WoWToolsForever_Account = { perf = { on = true, sessions = { { started = 1, secs = 60, build = 1,
                labels = { bags = { n = 1, sum = 6, max = 6, over1 = 1, over5 = 1, over10 = 0 } },
                frames = { n = 1, sum = 6, max = 6, over1 = 1, over5 = 1, over10 = 0 },
                slow = { { t = 2, ms = 6, what = "bags 6.0" } } } } } }""")
        saved = script.load(path)
        assert saved[0]["labels"]["bags"]["sum"] == 6
        script.show(saved[0], 5)

    # Turning it off keeps what was measured and records nothing more.
    slash(lua, "perf off")
    lua.execute("perf.run('later', function() ms = ms + 7 end); fire('PLAYER_LOGOUT')")
    saved = account(lua)["perf"]
    assert "on" not in saved and "later" not in saved["sessions"][0]["labels"]
    # A client without the clock says so instead of recording nothing in silence.
    lua = new_runtime()
    load_addon(lua)
    slash(lua, "perf on")
    assert "no clock" in printed(lua)[-1] and "on" not in account(lua).get("perf", {})
    print("ok test_performance_log")


def test_partial_refreshes_equal_a_full_snapshot():
    lua = new_runtime()
    load_addon(lua)
    before = char(lua)
    # The addon writes nothing at logout, so what the last events left is what lands on the disk.
    lua.execute("""
        money = 77777; fire("PLAYER_MONEY")
        function UnitXP() return 555 end
        fire("PLAYER_XP_UPDATE", "player"); advance(3)
        function GetRealZoneText() return "Durotar" end
        function GetSubZoneText() return "Razor Hill" end
        fire("ZONE_CHANGED"); advance(3)
        containers[0].slots[7] = { 1001, 1 }; fire("BAG_UPDATE_DELAYED"); advance(3)
        function GetInventoryItemDurability() return 12, 40 end
        fire("UPDATE_INVENTORY_DURABILITY"); advance(3)
        C_QuestLog.IsComplete = function() return true end
        C_QuestLog.GetAllCompletedQuestIDs = function() return { 5, 3, 11 } end
        fire("QUEST_TURNED_IN", 11, 0, 0); fire("QUEST_LOG_UPDATE"); advance(3)
        local faction = C_Reputation.GetFactionDataByIndex
        C_Reputation.GetFactionDataByIndex = function(i)
          local d = faction(i)
          if not d.isHeader then d.currentStanding = 4250 end
          return d
        end
        fire("UPDATE_FACTION"); advance(3)
        function GetProfessionInfo() return "Alchemy", 0, 151, 225, 0, 0, 171, 0 end
        fire("SKILL_LINES_CHANGED"); advance(3)
        local node = C_Traits.GetNodeInfo
        C_Traits.GetNodeInfo = function(config, id)
          local n = node(config, id)
          n.activeRank = 4
          return n
        end
        fire("TRAIT_CONFIG_UPDATED", 7); advance(3)
        favor = 12; fire("CURRENCY_DISPLAY_UPDATE", 3402, 12, 5); advance(3)
        function UnitLevel() return 47 end
        C_Spell.GetSpellDescription = function() return "Converts 400 health into 400 mana." end
        fire("PLAYER_LEVEL_UP", 47); advance(3)
        fire("PLAYER_LOGOUT")""")
    partial = char(lua)
    lua.eval("SlashCmdList.WOWTOOLSFOREVER")("sync")
    full = char(lua)
    assert lua.globals().reloaded
    for c in (partial, full):  # when it was read, not what
        c.pop("updated")
        c["spellbook"].pop("updated")
        c["character"].pop("statsUpdated")
    assert partial == full
    for key in SECTIONS:
        assert full[key] != before[key], f"{key} did not change, so the test proves nothing"
    # A sync reads everything, whether an event announced the change or not.
    lua.execute("function GetProfessionInfo() return 'Alchemy', 0, 160, 225, 0, 0, 171, 0 end")
    lua.eval("SlashCmdList.WOWTOOLSFOREVER")("sync")
    assert char(lua)["skills"]["professions"][0]["rank"] == 160
    print("ok test_partial_refreshes_equal_a_full_snapshot")


# A reputation list that behaves like the client's: collapsed headers hide what is below them, nested ones
# remember their state, and every toggle fires UPDATE_FACTION, at once or (lateEcho) a moment later.
FACTIONS = r"""
tree = {
  { name = "Classic", isHeader = true, collapsed = true },
  { name = "Horde", isHeader = true, isChild = true, collapsed = true, under = { 1 } },
  { name = "Orgrimmar", factionID = 76, value = 4000, under = { 1, 2 } },
  { name = "Booty Bay", factionID = 21, value = 10, under = { 1 } },
  { name = "Guild", isHeader = true, collapsed = false },
  { name = "Testers", factionID = 1168, value = 1, under = { 5 } },
  { name = "Inactive", isHeader = true, collapsed = true },
  { name = "Ratchet", factionID = 470, value = 5, under = { 7 } },
}
toggles, lateEcho = 0, false
local function visible()
  local out = {}
  for _, f in ipairs(tree) do
    local hidden = false
    for _, i in ipairs(f.under or {}) do hidden = hidden or tree[i].collapsed end
    if not hidden then out[#out + 1] = f end
  end
  return out
end
local function data(f)
  return f and { name = f.name, factionID = f.factionID or 0, isHeader = f.isHeader or false, isChild = f.isChild or false,
                 isCollapsed = f.collapsed or false, isHeaderWithRep = false, reaction = 5, currentStanding = f.value or 0,
                 currentReactionThreshold = 0, nextReactionThreshold = 9000 }
end
local function toggle(index, collapsed)
  local f = visible()[index]
  assert(f.isHeader, "not a header")
  f.collapsed, toggles = collapsed, toggles + 1
  if lateEcho then C_Timer.After(0.1, function() fire("UPDATE_FACTION") end) else fire("UPDATE_FACTION") end
end
C_Reputation = {
  GetNumFactions = function() return #visible() end,
  GetFactionDataByIndex = function(i) return data(visible()[i]) end,
  GetFactionDataByID = function(id) for _, f in ipairs(tree) do if f.factionID == id then return data(f) end end end,
  ExpandFactionHeader = function(i) toggle(i, false) end,
  CollapseFactionHeader = function(i) toggle(i, true) end,
}
function collapsedNames()
  local out = {}
  for _, f in ipairs(tree) do if f.collapsed then out[#out + 1] = f.name end end
  return table.concat(out, ",")
end
ReputationFrame = widget("Frame", "ReputationFrame")
ReputationFrame.shown = false
function ReputationFrame:IsVisible() return self.shown end
"""


def test_reputation_leaves_the_panel_alone():
    def values(lua):
        return {f["name"]: f["value"] for f in char(lua)["reputation"]}

    all_factions = {"Orgrimmar": 4000, "Booty Bay": 10, "Testers": 1, "Ratchet": 5}
    for late in ("false", "true"):
        lua = new_runtime()
        lua.execute(FACTIONS)
        lua.execute(f"lateEcho = {late}")
        load_addon(lua)
        g = lua.globals()
        # Everything is read, and the headers are as the player left them.
        assert values(lua) == all_factions and g.collapsedNames() == "Classic,Horde,Inactive"
        assert char(lua)["reputation"][0]["category"] == "Classic / Horde"
        assert g.toggles == 6, g.toggles
        # The events this caused start no refresh, neither at once nor late.
        lua.execute("advance(60)")
        assert g.toggles == 6 and char(lua)["updated"] <= lua.eval("time()") - 50, late
        # Other events do not touch the list (after a late echo it is read once more, to be safe).
        lua.execute("fire('BAG_UPDATE_DELAYED'); advance(3)")
        assert g.toggles == (12 if late == "true" else 6)
        # A real change is read.
        lua.execute("tree[3].value = 4100; advance(5); fire('UPDATE_FACTION'); advance(3)")
        assert values(lua) == {**all_factions, "Orgrimmar": 4100} and g.collapsedNames() == "Classic,Horde,Inactive"

    # While the panel is open nothing is toggled; known factions are still up to date, a new one follows later.
    lua = new_runtime()
    lua.execute(FACTIONS)
    load_addon(lua)
    g = lua.globals()
    lua.execute("""ReputationFrame.shown, toggles = true, 0
        tree[3].value, tree[6].value = 4200, 2
        tree[9] = { name = "Everlook", factionID = 577, value = 3, under = { 7 } }
        fire("UPDATE_FACTION"); advance(3)""")
    assert g.toggles == 0 and values(lua) == {**all_factions, "Orgrimmar": 4200, "Testers": 2}
    assert [f["name"] for f in char(lua)["reputation"]] == ["Orgrimmar", "Booty Bay", "Testers", "Ratchet"]
    assert char(lua)["reputation"][0]["category"] == "Classic / Horde"
    lua.execute("ReputationFrame.shown = false; fire('PLAYER_MONEY'); advance(3)")
    assert values(lua)["Everlook"] == 3 and g.collapsedNames() == "Classic,Horde,Inactive"
    # A sync reads all of it even with the panel open: the UI reloads right after.
    lua.execute("ReputationFrame.shown, tree[9].name = true, 'Everlook 2'")
    lua.eval("SlashCmdList.WOWTOOLSFOREVER")("sync")
    assert "Everlook 2" in values(lua) and g.collapsedNames() == "Classic,Horde,Inactive"

    # An error on the way: the headers are collapsed again, and the old list stays.
    lua.execute("""ReputationFrame.shown = false
        local read = C_Reputation.GetFactionDataByIndex
        broken = true
        C_Reputation.GetFactionDataByIndex = function(i)
          local d = read(i)
          if broken and d.name == "Ratchet" then broken = false error("boom") end
          return d
        end
        advance(5); fire("UPDATE_FACTION"); advance(3)""")
    assert "boom" in char(lua)["errors"]["reputation"] and "Ratchet" in values(lua)
    assert g.collapsedNames() == "Classic,Horde,Inactive"
    print("ok test_reputation_leaves_the_panel_alone")


def test_payouts():
    lua = new_runtime()
    lua.execute("counts[284583] = 1; counts[248766] = 2")
    load_addon(lua)
    # Handing in a writ: the quest event and the new pouch arrive within seconds, in any order.
    lua.execute('counts[284583] = 2; fire("BAG_UPDATE_DELAYED"); advance(1); fire("QUEST_TURNED_IN", 94212, 0, 0)')
    # Opening a pouch: the pouch leaves the bags, the coins arrive.
    lua.execute('advance(10); money = money + 3000; fire("PLAYER_MONEY"); advance(1)')
    lua.execute('counts[284583] = 1; fire("BAG_UPDATE_DELAYED")')
    lua.execute('advance(10); counts[284583] = 0; fire("BAG_UPDATE_DELAYED"); money = money + 4000; fire("PLAYER_MONEY")')
    # Handing in a sealed crate pays Merchant's Favor.
    lua.execute('advance(10); counts[248766] = 1; fire("BAG_UPDATE_DELAYED"); fire("CURRENCY_DISPLAY_UPDATE", 3402, 17, 10)')
    # Too far apart: money that arrives 8 seconds after a pouch left is something else.
    lua.execute('advance(10); counts[284583] = 1; fire("BAG_UPDATE_DELAYED"); advance(1)')
    lua.execute('counts[284583] = 0; fire("BAG_UPDATE_DELAYED"); advance(8); money = money + 99; fire("PLAYER_MONEY")')
    p = account(lua)["payouts"]
    assert p["writQuests"][94212]["pouch"] == 284583 and p["writQuests"][94212]["n"] == 1
    pouch = p["pouches"][284583]
    assert (pouch["n"], pouch["sum"], pouch["min"], pouch["max"], pouch["last"]) == (2, 7000, 3000, 4000, 4000), pouch
    assert p["crates"][248766]["n"] == 1 and p["crates"][248766]["sum"] == 10
    print("ok test_payouts")


def test_recipes_and_vendor():
    lua = new_runtime()
    load_addon(lua)
    lua.execute('fire("TRADE_SKILL_SHOW"); fire("TRADE_SKILL_LIST_UPDATE"); advance(2)')
    alchemy = char(lua)["recipes"][171]  # keyed by the base skill line, not the expansion's child profession
    assert (alchemy["name"], alchemy["professionID"], alchemy["rank"], alchemy["learned"]) == ("Alchemy", 2485, 150, 1)
    assert sorted(alchemy["recipes"]) == [2330, 2331]  # the gathering entry is not a recipe
    known, unknown = alchemy["recipes"][2330], alchemy["recipes"][2331]
    assert known["learned"] is True and "source" not in known and known["output"] == 118 and known["qtyMax"] == 2
    assert known["reagents"] == [{"id": 2447, "count": 2, "type": 1}]
    assert "learned" not in unknown and unknown["source"] == "Trainer"
    assert alchemy["names"] == {2447: "Peacebloom", 118: "Minor Healing Potion"}
    # A linked or guild profession window is someone else's and must not overwrite the own recipes.
    lua.execute('C_TradeSkillUI.IsTradeSkillLinked = function() return true end')
    lua.execute('C_TradeSkillUI.GetAllRecipeIDs = function() return { 1 } end; fire("TRADE_SKILL_SHOW"); advance(2)')
    assert sorted(char(lua)["recipes"][171]["recipes"]) == [2330, 2331]

    lua.execute('fire("MERCHANT_SHOW")')
    vendor = account(lua)["vendor"]
    assert vendor[3371]["price"] == 20 and vendor[3371]["npc"] == "Vendor Bob" and "limited" not in vendor[3371]
    assert vendor[9300]["limited"] is True and 8000 not in vendor  # sold for another currency
    print("ok test_recipes_and_vendor")


def test_item_export():
    lua = new_runtime()
    load_addon(lua)
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("items")
    lua.execute("advance(2)")
    store = lua_to_py(lua.globals().WoWToolsForever_Items)
    # Equippable items of the last scan days; 1002 arrives from the server one tick after it was requested.
    assert sorted(store["items"]) == [1001, 1002] and store["count"] == 2 and store["missing"] in ([], {})
    assert (store["build"], store["locale"], store["source"]) == (70938, "enUS", "auctionator")
    hat = store["items"][1001]
    assert hat["name"] == "Hat of Testing" and hat["classID"] == 4 and hat["tooltip"][0] == "Head | Cloth"
    assert any("2 new items read, 2 in the export" in p for p in printed(lua)), printed(lua)

    # Closing the auction house exports only what is new, and stays quiet when there is nothing.
    lua.execute('printed = {}; fire("AUCTION_HOUSE_CLOSED"); advance(3)')
    assert printed(lua) == [] and lua_to_py(lua.globals().WoWToolsForever_Items)["lastRun"]["new"] == 0
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("auto off")
    assert account(lua)["autoItems"] is False and "is off" in printed(lua)[-1]

    # Another client language: names and tooltips would be mixed, so the export starts over.
    lua.execute('locale = "deDE"')
    load_addon(lua)
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("status")
    store = lua_to_py(lua.globals().WoWToolsForever_Items)
    assert store["locale"] == "deDE" and store["items"] in ([], {})
    # An export from before 1.6 has no locale and is kept.
    lua.execute("WoWToolsForever_Items = { build = 70938, items = { [1001] = { name = 'Hut' } } }")
    load_addon(lua)
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("status")
    store = lua_to_py(lua.globals().WoWToolsForever_Items)
    assert store["locale"] == "deDE" and 1001 in store["items"]
    print("ok test_item_export")


def filler_items(lua):
    """Forty scanned items "Filler 00".."Filler 39", more than the price list shows at once."""
    lua.execute("""for i = 0, 39 do
                     items[7000 + i] = { name = ("Filler %02d"):format(i), equipLoc = "", classID = 7, loaded = true }
                     Auctionator.Database.db[tostring(7000 + i)] = { m = 100 + i, h = { ["100"] = 100 + i } }
                   end""")


def test_price_search_keeps_the_place():
    lua = new_runtime()
    filler_items(lua)
    load_addon(lua, data=app_data())
    slash(lua, "price")
    w, h = window(lua), history_panel(lua)
    type_in(lua, "filler")
    h.scripts.OnMouseWheel(h, -5)
    scrolled = results(lua)
    assert "Filler 00" not in scrolled[0], scrolled[0]
    # The same search again (names arrived, a scan was stored) leaves the list where it is.
    lua.execute("fire('AUCTION_HOUSE_CLOSED')")
    assert results(lua) == scrolled, results(lua)[0]
    # Another search starts at the top.
    type_in(lua, "filler 1")
    assert "Filler 10" in results(lua)[0], results(lua)[0]
    print("ok test_price_search_keeps_the_place")


def test_price_search_enter_opens_a_result():
    lua = new_runtime()
    filler_items(lua)
    load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    type_in(lua, "filler 07")
    assert "Filler 07" in h.title.text
    # The item on screen is no longer in the list: Enter opens the first result, not the old one again.
    type_in(lua, "filler 2")
    assert "Filler 07" in h.title.text
    h.box.scripts.OnEnterPressed(h.box)
    assert "Filler 20" in h.title.text, h.title.text
    print("ok test_price_search_enter_opens_a_result")


def test_list_filter_ignores_case_of_umlauts():
    lua = new_runtime("deDE")
    lua.execute("items[1003] = nil")
    load_addon(lua, data=app_data().replace("Old Boots", "\u00c4rmel des Magiers"))
    slash(lua, "show")
    w = window(lua)
    w.filterBox.SetText(w.filterBox, "\u00e4rmel")
    w.filterBox.scripts.OnTextChanged(w.filterBox, True)
    assert [r for r in visible(lua) if r[0] == "item" and "\u00c4rmel" in r[1]], visible(lua)
    print("ok test_list_filter_ignores_case_of_umlauts")


def test_search_ignores_case_of_cyrillic():
    lua = new_runtime("ruRU")
    lua.execute("""items[1003] = nil
                   items[7100] = { name = "\u0401\u0436 \u0420\u044b\u0446\u0430\u0440\u044f", equipLoc = "", classID = 7, loaded = true }
                   Auctionator.Database.db["7100"] = { m = 5, h = { ["100"] = 5 } }""")
    load_addon(lua, data=app_data().replace("Old Boots", "\u041f\u043b\u0430\u0449 \u042f\u0433\u0435\u0440\u044f"))
    slash(lua, "show")
    w = window(lua)
    for typed in ("\u043f\u043b\u0430\u0449", "\u044f\u0433\u0435\u0440\u044f", "\u042f\u0413\u0415\u0420\u042f"):
        w.filterBox.SetText(w.filterBox, typed)
        w.filterBox.scripts.OnTextChanged(w.filterBox, True)
        assert [r for r in visible(lua) if r[0] == "item" and "\u042f\u0433\u0435\u0440\u044f" in r[1]], (typed, visible(lua))
    slash(lua, "price")
    for typed in ("\u0451\u0436 \u0440\u044b\u0446", "\u0401\u0416 \u0420\u042b\u0426"):
        type_in(lua, typed)
        assert len(results(lua)) == 1 and "\u0420\u044b\u0446\u0430\u0440\u044f" in results(lua)[0], (typed, results(lua))
    print("ok test_search_ignores_case_of_cyrillic")


def test_price_sort_uses_the_newest_price():
    lua = new_runtime()
    lua.execute("""for i = 1, 4 do
                     items[7200 + i] = { name = "Sorted " .. i, equipLoc = "", classID = 7, loaded = true }
                   end
                   local db = Auctionator.Database.db
                   db["7201"] = { m = 300, h = { ["100"] = 999 } }
                   -- No last price: the lowest of the newest day counts.
                   db["7202"] = { h = { ["99"] = 50, ["100"] = 250 }, l = { ["100"] = 200 } }
                   db["7203"] = { m = 0, h = { ["100"] = 100 } }
                   -- A newer synced scan beats the local price.
                   db["7204"] = { m = 900, h = { ["100"] = 900 } }
                   sync = { day0 = Auctionator.Constants.SCAN_DAY_0, lastDay = 101, items = { [7204] = "150|101,150,150,1" } }""")
    load_addon(lua, data=app_data(), sync_history="sync")
    slash(lua, "price")
    h = history_panel(lua)
    type_in(lua, "sorted")
    click(h.sortBtn)
    names = [r.split("|cff1eff00")[-1].split("|")[0] for r in results(lua)]
    assert names == ["Sorted 3", "Sorted 4", "Sorted 2", "Sorted 1"], names
    print("ok test_price_sort_uses_the_newest_price")


def test_arrow_keys_move_through_the_price_results():
    lua = new_runtime()
    filler_items(lua)
    load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    type_in(lua, "filler")
    h.box.scripts.OnArrowPressed(h.box, "DOWN")
    assert "Filler 00" in h.title.text, h.title.text
    h.box.scripts.OnArrowPressed(h.box, "UP")
    assert "Filler 39" in h.title.text and "Filler 39" in results(lua)[-1], h.title.text
    h.box.scripts.OnArrowPressed(h.box, "LEFT")
    assert "Filler 39" in h.title.text
    print("ok test_arrow_keys_move_through_the_price_results")


def test_automatic_item_run_is_quiet_until_it_has_news():
    lua = new_runtime()
    load_addon(lua)
    # 1004 is equippable and listed, but the server never sends it: every scan tries it again.
    lua.execute("""items[1004] = { name = "Ghost Ring", equipLoc = "INVTYPE_FINGER", classID = 4, noName = true }
                   C_Item.GetItemInfo = (function(get) return function(id) if id == 1004 then return nil end return get(id) end end)(C_Item.GetItemInfo)
                   Auctionator.Database.db["1004"] = Auctionator.Database.db["1001"]""")
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("items")
    lua.execute("advance(20)")
    lua.execute('printed = {}; fire("AUCTION_HOUSE_CLOSED"); advance(2); fire("AUCTION_HOUSE_CLOSED"); advance(20)')
    assert printed(lua) == [], printed(lua)
    print("ok test_automatic_item_run_is_quiet_until_it_has_news")


def test_price_compared_with_the_average():
    lua = new_runtime()
    lua.execute("""items[7001] = { name = "Cheap Herb", equipLoc = "", classID = 7, loaded = true }
                   items[7002] = { name = "Dear Herb", equipLoc = "", classID = 7, loaded = true }
                   items[7003] = { name = "Steady Herb", equipLoc = "", classID = 7, loaded = true }
                   items[7004] = { name = "Young Herb", equipLoc = "", classID = 7, loaded = true }
                   local function scans(last, ...)
                     local h = {}
                     for i, price in ipairs({ ... }) do h[tostring(97 + i)] = price end
                     return { m = last, h = h }
                   end
                   local db = Auctionator.Database.db
                   db["7001"] = scans(70, 110, 120, 70)
                   db["7002"] = scans(150, 100, 80, 150)
                   db["7003"] = scans(102, 100, 98, 102)
                   db["7004"] = scans(50, 100, 50)""")
    load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    for name, expected in (("cheap herb", "30% below avg."), ("dear herb", "36% above avg."),
                           ("steady herb", "average price")):
        type_in(lua, name)
        assert expected in h.summary.text, (name, h.summary.text)
    # Two days say nothing about what is usual.
    type_in(lua, "young herb")
    assert "avg" not in h.summary.text and "average" not in h.summary.text, h.summary.text
    print("ok test_price_compared_with_the_average")


def test_app_requests():
    lua = new_runtime()
    load_addon(lua, '{ id = 5, action = "sync" }')
    assert account(lua)["lastRequest"]["id"] == 5 and account(lua)["lastRequest"]["action"] == "sync"
    done = account(lua)["lastRequest"]["done"]
    # The same id never runs twice.
    lua.execute("advance(100)")
    load_addon(lua, '{ id = 5, action = "sync" }')
    assert account(lua)["lastRequest"]["done"] == done
    # The item export reports back once it has finished.
    load_addon(lua, '{ id = 6, action = "items", full = true }')
    lua.execute("advance(5)")
    last = account(lua)["lastRequest"]
    assert (last["id"], last["action"], last["new"]) == (6, "items", 2), last
    load_addon(lua, '{ id = 7, action = "explode" }')
    assert account(lua)["lastRequest"]["error"] == "unknown action"
    # /wtf sync takes a snapshot and reloads.
    lua.globals().SlashCmdList.WOWTOOLSFOREVER("sync")
    assert lua.globals().reloaded is True
    print("ok test_app_requests")


# What the desktop app writes into AppData.lua: three lists for Tester, one for another character.
def app_data(hash_="h1", writ_shop="true", extra=""):
    many = "".join(f'{{ id = {5000 + i}, name = "Filler {i}", price = {i} }}, ' for i in range(30))  # Filler 0 costs nothing
    return f"""{{ version = 1, generated = 1763400500, hash = "{hash_}", locale = "enUS", scanDate = "2026-11-18", chars = {{
      Tester = {{ level = 46,
        lists = {{
          {{ key = "upgrades", title = "AH upgrades", note = "Budget {{m:150000}}", sections = {{
            {{ title = "Best package", note = "+12.5 points for {{m:90000}}", rows = {{
              {{ id = 1001, name = "Sent Hat Name", q = 2, info = "Head +12.5", price = 90000, shop = true }},
              {{ id = 1002, name = "Staff of Waiting", q = 3, info = "Staff +3.0", price = 12345, shop = true }} }} }},
            {{ title = "Head", note = "now: Old Hat", rows = {{
              {{ id = 1001, name = "Sent Hat Name", q = 2, info = "+12.5", price = 90000 }},
              "junk", {{ name = "no id" }},
              {{ id = 1003, name = "Old Boots", info = "+1.0", price = 100 }} }} }},
            "not a section" }} }},
          {{ key = "writs", title = "Writs", sections = {{ {{ title = "Journeyman", rows = {{
              {{ id = 264012, name = "Writ: Elixir || Wisdom", q = 1, info = "net {{m:-500}}", price = 5000, shop = {writ_shop} }},
              {{ id = 2447, name = "Friedensblume", n = 20, price = 400, shop = {writ_shop}, sub = true }},
              {{ id = 7777, name = "Bad;Name", shop = {writ_shop} }},
              {many} }} }} }} }},
          {{ key = "look", title = "Nothing to buy", sections = {{ {{ title = "Potions", rows = {{
              {{ id = 118, name = "Minor Healing Potion" }} }} }} }} }},
          {{ key = "broken", sections = "x" }}, 5,
        }},
        tips = {{ [1001] = {{ "Upgrade for Head: +12.5 points ({{m:90000}})", "Part of the best package", 7 }}, [118] = "x" }},
        vendor = {{ [9300] = "Teaches Elixir: profit {{m:3000}} per craft", [3371] = false }},
      }},
      Other = {{ lists = {{ {{ key = "x", title = "Not mine", sections = {{}} }} }} }},
      {extra}
    }} }}"""


def editable_data(hash_="e1", upg_cfg="", cons_cfg=""):
    """Both lists the player can edit, and one that is not."""
    return f"""{{ version = 1, generated = 1763400500, hash = "{hash_}", locale = "enUS", scanDate = "2026-11-18", chars = {{
      Tester = {{ level = 46,
        lists = {{
          {{ key = "upgrades", title = "AH upgrades", note = "Budget {{m:150000}}", {upg_cfg} sections = {{
            {{ title = "Best package", rows = {{
              {{ id = 1001, name = "Sent Hat Name", q = 2, price = 90000, shop = true }},
              {{ id = 1002, name = "Staff of Waiting", q = 3, price = 12345, shop = true }} }} }},
            {{ title = "Head", rows = {{
              {{ id = 1001, name = "Sent Hat Name", q = 2, price = 90000 }},
              {{ id = 1003, name = "Old Boots", price = 100 }} }} }} }} }},
          {{ key = "consumables", title = "Consumables", note = "Level 46", {cons_cfg} sections = {{
            {{ title = "Fight set", rows = {{
              {{ id = 13454, name = "Greater Arcane Elixir", q = 1, price = 45000, shop = true }} }} }},
            {{ title = "Healing potions", rows = {{
              {{ id = 3928, name = "Superior Healing Potion", q = 1, price = 2500, shop = true }},
              {{ id = 1710, name = "Greater Healing Potion", q = 1, price = 900 }} }} }} }} }},
          {{ key = "writs", title = "Writs", sections = {{
            {{ title = "Journeyman", rows = {{
              {{ id = 2447, name = "Friedensblume", n = 20, price = 400, shop = true }} }} }} }} }},
        }},
        tips = {{}}, vendor = {{}},
      }}
    }} }}"""


def window(lua):
    return lua.globals().WoWToolsForeverListFrame


def visible(lua):
    """The rows on screen: ("list", title, note), ("head", title, note) for a section of the list, or
    ("item", name, info, price)."""
    out = []
    for line in lua_to_py_list(window(lua).rows):
        if not line.shown:
            continue
        if line.head.shown:
            out.append(("list" if line.accent.shown else "head", line.head.text, line.note.text))
        else:
            out.append(("item", line.name.text, line.info.text, line.price.text))
    return out


def lua_to_py_list(table):
    return [table[i] for i in range(1, len(table) + 1)]


def last_point(w):
    """The last SetPoint of a widget, as a 1-based Lua table (point, relative frame, relative point, x, y)."""
    return w.points[len(w.points)]


def tabs(lua):
    """The tabs on screen: (title, selected). The selected one shows the gold underline bar."""
    out = []
    for t in lua_to_py_list(window(lua).tabs):
        if t.shown:
            assert bool(t.bar.shown) == bool(t.selected), (t.text, t.selected, t.bar.shown)
            out.append((t.text, bool(t.selected)))
    return out


def slash(lua, text):
    lua.globals().SlashCmdList.WOWTOOLSFOREVER(text)


def click(widget):
    widget.Click(widget)


SHOPPING, CRAFTING, PRICES = 1, 2, 3  # the tabs, in w.tabs


def row_of(lua, name):
    """The row on screen that shows the item."""
    found = [line for line in lua_to_py_list(window(lua).rows)
             if line.shown and not line.head.shown and line.name.text.endswith(name)]
    assert len(found) == 1, (name, visible(lua))
    return found[0]


def tooltip_of(lua, widget):
    widget.scripts.OnEnter(widget)
    return lua_to_py(lua.globals().GameTooltip.lines)


def open_ah(lua):
    lua.execute("AuctionHouseFrame.shown = true; fire('AUCTION_HOUSE_SHOW')")


def close_ah(lua):
    lua.execute("AuctionHouseFrame.shown = false; fire('AUCTION_HOUSE_CLOSED')")


def test_lists_window():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    assert window(lua) is None, "the window is built when it is first needed"
    assert account(lua)["appData"] == {"generated": 1763400500, "hash": "h1", "loaded": lua.eval("time()") - 4}
    slash(lua, "show")
    w = window(lua)
    assert w.shown and "WoWToolsForeverListFrame" in lua_to_py(lua.globals().UISpecialFrames)
    # Modern dark stone panel: title bar with coin logo and close button, top underline tabs, filter strip.
    assert w.title.text == "WoW Tools Forever" and "Media\\Icon" in w.logo.texture and w.close.shown
    assert tabs(lua) == [("Shopping", True), ("Crafting", False), ("Prices", False)]
    assert w.strip.shown and w.empty.text == ""
    c = w.cols
    assert c.shown and [c.item.text, c.amount.text, c.info.text, c.price.text] == ["Item", "Amount", "Gain / info", "Price"]
    # What is on the shopping list comes first, each item once; the candidates follow in their sections.
    assert visible(lua) == [
        ("list", "AH upgrades", "Budget 15g 0s 0c"),
        # The game's name wins over the one the app sent; the gold bar and the check mark the shopping list.
        ("item", "Hat of Testing", "Head +12.5", "9g 0s 0c"),
        ("item", "Staff of Waiting", "Staff +3.0", "1g 23s 45c"),
        ("head", "Head", "now: Old Hat"),
        ("item", "Old Boots", "+1.0", "0g 1s 0c"),
    ], visible(lua)
    assert w.count.text == "3 items, 2 on the shopping list"
    assert w.rows[2].icon.texture == 131001 and not w.slider.shown
    # Icons get a crisp 1px quality border from uncommon on; shopping rows get a left gold accent bar;
    # every other row of a section a stripe; headers get a card background and search button, no highlight.
    hat, staff, boots = w.rows[2], w.rows[3], w.rows[5]
    assert hat.icon.border.shown and staff.icon.border.shown and not boots.icon.border.shown
    assert hat.shopBar.shown and staff.shopBar.shown and not boots.shopBar.shown
    assert not hat.stripe.shown and staff.stripe.shown and not boots.stripe.shown
    head = w.rows[1]
    assert head.search.shown and head.headBg.shown and not head.hl.shown and not head.icon.shown and hat.hl.shown
    assert not head.searchAH.shown and not head.historyBtn.shown and not head.shopCheck.shown

    # Crafting holds every other list, also one with a key this version does not know.
    click(w.tabs[CRAFTING])
    assert tabs(lua) == [("Shopping", False), ("Crafting", True), ("Prices", False)]
    assert account(lua)["ui"]["tab"] == "crafting"
    rows = visible(lua)
    assert len(rows) == 16 and rows[:2] == [("list", "Writs", ""), ("head", "Journeyman", "")]
    assert w.slider.shown and w.slider.high == 38 - 16
    # An item the client does not know keeps the name the app sent, with its escaped "|".
    assert rows[2] == ("item", "Writ: Elixir || Wisdom", "net -0g 5s 0c", "0g 50s 0c")
    assert rows[3][1] == "Peacebloom" and w.rows[4].count.text == "x20" and w.rows[3].count.text == ""
    indent = lambda line: last_point(line.icon)[4]
    assert (indent(w.rows[3]), indent(w.rows[4])) == (8, 26), "sub rows are indented"
    assert not w.rows[3].branchV.shown and w.rows[4].branchV.shown and w.rows[4].branchH.shown
    assert w.count.text == "34 items, 3 on the shopping list"
    # More rows than fit: scrolling by wheel and by the slim slider.
    w.scripts.OnMouseWheel(w, -1)
    assert visible(lua)[2] == ("item", "Filler 0", "", "") and w.slider.value == 3
    w.slider.SetValue(w.slider, 22)
    end = [("item", "Filler 29", "", "0g 0s 29c"), ("list", "Nothing to buy", ""), ("head", "Potions", ""),
           ("item", "Minor Healing Potion", "", "")]
    assert visible(lua)[-4:] == end and len(visible(lua)) == 16
    w.scripts.OnMouseWheel(w, -5)
    assert visible(lua)[-4:] == end, "scrolling stops at the end"
    w.scripts.OnMouseWheel(w, 50)
    assert visible(lua)[0] == ("list", "Writs", "")

    # The tab is remembered, also over a /reload.
    slash(lua, "show")
    assert not w.shown
    load_addon(lua, data=app_data())
    slash(lua, "show")
    assert tabs(lua)[1] == ("Crafting", True)

    # The tabs sit in a horizontal top strip, left to right.
    w = window(lua)
    row = lua_to_py_list(w.tabs)
    xs = [last_point(t)[4] for t in row]
    assert xs == sorted(xs) and all(last_point(t)[5] == -36 for t in row), xs
    assert all(64 <= t.width <= w.maxTabWidth for t in row)
    assert tooltip_of(lua, row[1]) == ["Crafting", "Writs, Nothing to buy"]

    # Close button hides the window; dragging saves the position.
    click(w.close)
    assert not w.shown
    slash(lua, "show")
    w.scripts.OnDragStop(w)
    assert account(lua)["ui"]["point"] == ["TOPLEFT", "TOPLEFT", 300, -200]
    slash(lua, "status")
    assert any("lists from the app: 3, computed" in line for line in printed(lua)), printed(lua)
    print("ok test_lists_window")


def test_slash_toggles_the_window():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    before = len(printed(lua))
    slash(lua, "")
    assert window(lua).shown
    slash(lua, "  ")
    assert not window(lua).shown and len(printed(lua)) == before, "no help text in the chat"
    slash(lua, "help")
    out = printed(lua)[before:]
    assert not window(lua).shown and len(out) == 15 and out[0].split("|r ")[1].startswith("/wtf - open or close"), out
    slash(lua, "nonsense")
    assert len(printed(lua)) == before + 30, "an unknown command shows the help"
    print("ok test_slash_toggles_the_window")


def test_saved_tab_of_older_versions():
    # Up to 2.7.0 every list was a tab of its own.
    for old, new in (("upgrades", "shopping"), ("consumables", "shopping"), ("writs", "crafting"), ("recipes", "crafting"),
                     ("history", "prices"), ("prices", "prices"), (None, "shopping")):
        lua = new_runtime()
        lua.execute("WoWToolsForever_Account = { ui = { tab = %s } }" % (f'"{old}"' if old else "nil"))
        load_addon(lua, data=app_data())
        slash(lua, "")
        assert account(lua)["ui"]["tab"] == new, (old, account(lua)["ui"]["tab"])
        assert [t.key for t in lua_to_py_list(window(lua).tabs) if t.selected] == [new]
    print("ok test_saved_tab_of_older_versions")


def test_title_bar():
    lua = new_runtime()
    lua.execute("""Settings = { RegisterCanvasLayoutCategory = function(panel, name)
                       settingsPanel = panel
                       return { GetID = function() return 77 end }
                     end,
                     RegisterAddOnCategory = function() end,
                     OpenToCategory = function(id) opened = (opened or 0) + 1; openedID = id end }""")
    load_addon(lua, data=app_data())
    # The age of the data: generated is 1763400500, the clock of the stubs starts at 1763401000.
    ages = []
    for moved in (0, 3 * 3600, 23 * 3600, 60 * 3600):
        lua.execute(f"clock = 1763400000 + {moved}")
        slash(lua, "show")
        w = window(lua)
        ages.append((w.age.label.text, bool(w.age.old)))
        slash(lua, "show")
    assert ages == [("Data 8 min old", False), ("Data 3 h old", False), ("Data 23 h old", False), ("Data 2 days old", True)], ages
    slash(lua, "show")
    tip = tooltip_of(lua, w.age)
    assert tip[0].startswith("AH scan 2026-11-18, computed 2025-11-") and tip[1].startswith("Older than a day"), tip

    # The gear, /wtf settings and the launchers open the settings, but not in combat.
    click(w.gear)
    assert lua.globals().opened == 1 and lua.globals().openedID == 77
    slash(lua, "settings")
    assert lua.globals().opened == 2
    lua.execute("combat = true")
    click(w.gear)
    assert lua.globals().opened == 2 and printed(lua)[-1].endswith("cannot be opened in combat.")
    lua.execute("combat = false")

    # The sync button says that it reloads, and does.
    assert "reloads UI" in w.sync.text and lua.globals().reloaded is False
    click(w.sync)
    assert lua.globals().reloaded is True
    # Without data there is no age.
    lua = new_runtime()
    load_addon(lua, data="nil")
    slash(lua, "")
    assert not window(lua).age.shown and window(lua).sync.shown
    # Without the settings API the gear says where to look.
    click(window(lua).gear)
    assert "could not be opened" in printed(lua)[-1]
    print("ok test_title_bar")


def test_settings_panel():
    """The check box for the auction house writes the setting everything else reads."""
    lua = new_runtime()
    lua.execute("""WoWToolsForever_Account = { ui = { autoOpen = false } }
                   Settings = { RegisterCanvasLayoutCategory = function(panel) settingsPanel = panel; return { ID = 5 } end,
                                RegisterAddOnCategory = function() end }""")
    load_addon(lua, data=app_data())
    checks = [f for f in lua_to_py_list(lua.globals().frames) if f.template == "UICheckButtonTemplate"]
    ah = [c for c in checks if c.Text.text == "Open with the auction house"]
    assert len(checks) == 4 and len(ah) == 1
    panel = lua.globals().settingsPanel
    panel.scripts.OnShow(panel)
    assert ah[0].checked is True and "autoOpen" not in account(lua)["ui"], "the stray key of older versions goes"
    ah[0].checked = False
    click(ah[0])
    assert account(lua)["ui"]["ah"] is False and "autoOpen" not in account(lua)["ui"]
    open_ah(lua)
    assert window(lua) is None, "the window stays closed"
    slash(lua, "ah on")
    panel.scripts.OnShow(panel)
    assert ah[0].checked is True
    open_ah(lua)
    assert window(lua).shown
    print("ok test_settings_panel")


def resize(w, width, height):
    """What the game does while the size grip is dragged: a new size, then OnSizeChanged."""
    w.SetSize(w, width, height)
    w.scripts.OnSizeChanged(w, width, height)


def test_lists_window_resize():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    # 16 rows of 24 inside the dark inset body (98px header + 44px footer + 20px column headers + 8px row padding).
    assert (w.width, w.height) == (860, 554) and len(lua_to_py_list(w.rows)) == 16
    info = w.rows[1].info.width
    assert info == w.cols.info.width and info > 150
    click(w.tabs[CRAFTING])
    assert len(visible(lua)) == 16 and w.slider.high == 38 - 16

    # Larger: more rows (made when needed), a wider info column, fewer to scroll, wider tabs.
    grip = w.grip
    grip.scripts.OnMouseDown(grip, "LeftButton")
    resize(w, 960, 702)
    grip.scripts.OnMouseUp(grip, "LeftButton")
    assert account(lua)["ui"]["size"] == [960, 702]
    assert len(visible(lua)) == 22 and w.slider.high == 38 - 22 and w.rows[1].info.width == info + 50

    # The price history uses the room: wider result list, more result rows, larger chart card.
    # Panel area: 960 - 20 = 940 wide, 702 - 117 = 585 high (no strip below the tabs).
    slash(lua, "price Peacebloom")
    h = history_panel(lua)
    assert h.list.width == 286 and h.rows[1].width == 286 - 14 and len(lua_to_py_list(h.rows)) == 22
    assert h.frame.width == 940 - 296 and h.frame.height == 585 - 94
    assert h.plot.width == (940 - 296) - 68 - 16 and h.plot.height == (585 - 94) - 50
    assert h.plot.lines.used == 2 and h.plot.textures["items"][1].width == h.plot.width
    resize(w, 760, 534)
    assert h.plot.width == (740 - 246) - 68 - 16 and h.plot.height == (417 - 94) - 50
    assert len([line for line in lua_to_py_list(h.rows) if line.shown]) <= 15
    resize(w, 960, 702)

    # The size survives a /reload; a right-click on the grip goes back to the default size.
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    assert (w.width, w.height) == (960, 702) and len(visible(lua)) == 0, "the prices tab is open"
    click(w.tabs[CRAFTING])
    assert len(visible(lua)) == 22
    w.grip.Click(w.grip, "RightButton")
    assert (w.width, w.height) == (860, 554) and len(visible(lua)) == 16 and "size" not in account(lua)["ui"]
    assert not any(line.shown for line in lua_to_py_list(w.rows)[16:])

    # A broken size in the settings is clamped to the bounds.
    lua.execute("WoWToolsForever_Account.ui.size = { 5000, 10 }")
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    assert (w.width, w.height) == (1600, 420) and len(lua_to_py_list(w.rows)) == 10
    assert char(lua)["errors"] == {}

    # A size saved by an older version, below today's minimum, grows to it. There everything still fits, in
    # both languages. The stubs measure 7 per byte, a bit more than the game's small font needs.
    for locale in ("enUS", "deDE"):
        lua = new_runtime(locale)
        lua.execute("WoWToolsForever_Account = { ui = { size = { 640, 420 } } }")
        load_addon(lua, data=editable_data())
        slash(lua, "show")
        w = window(lua)
        assert (w.width, w.height) == (740, 420)
        right_edge = last_point(w.tabs[PRICES])[4] + w.tabs[PRICES].width
        assert right_edge <= 740 - 10, (locale, right_edge)
        assert w.nameWidth >= 130 and w.rows[1].info.width >= 150, (locale, w.nameWidth, w.rows[1].info.width)
        click(row_of(lua, "Old Boots").shopCheck)
        assert w.syncNotice.shown and w.resetShop.shown
        width = lambda text: len(text) * 7
        title_bar = 41 + width(w.title.text) + 12 + w.age.width + 12 + w.sync.width + 6 + w.gear.width + 6 + w.close.width + 6
        strip = 12 + w.filterBox.width + 6 + w.shopOnlyBtn.width + 10 + w.syncNotice.width + 14
        footer = 14 + width(w.count.text) + 10 + w.resetShop.width + 8 + w.buy.width + 24
        assert max(title_bar, strip, footer) <= 740, (locale, title_bar, strip, footer)
    print("ok test_lists_window_resize")


def test_lists_search():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    # With the auction house closed the search buttons are off and say why; the click on the row tells it too.
    hat = w.rows[2]
    assert hat.searchAH.shown and hat.searchAH.icon.shown and tooltip_of(lua, hat.searchAH)[0] == "Search AH"
    for button in (hat.searchAH, w.rows[1].search, w.rows[4].search, w.buy):
        assert button.enabled is False and "The auction house is closed" in tooltip_of(lua, button)[1], tooltip_of(lua, button)
    click(hat.searchAH)
    click(hat)
    assert printed(lua)[-1].endswith("open the auction house first.") and not lua_to_py(lua.globals().searches)

    open_ah(lua)
    assert hat.searchAH.enabled and w.buy.enabled and len(tooltip_of(lua, w.buy)) == 2
    click(hat.searchAH)
    click(hat)
    click(w.rows[1].search)   # the shopping list of the upgrades
    click(w.rows[4].search)   # the section "Head": what is not on the shopping list yet
    click(w.buy)
    click(w.tabs[CRAFTING])
    click(w.rows[2].search)   # a section searches all of its items; at most 60, a name Auctionator cannot take is left out
    click(w.buy)
    searches = lua_to_py(lua.globals().searches)
    assert searches[:5] == [["Hat of Testing"], ["Hat of Testing"], ["Hat of Testing", "Staff of Waiting"], ["Old Boots"],
                            ["Hat of Testing", "Staff of Waiting"]], searches
    assert len(searches[5]) == 32 and searches[6] == ["Writ: Elixir | Wisdom", "Peacebloom x20"], searches
    assert not row_of(lua, "Bad;Name").searchAH.shown and row_of(lua, "Filler 1").searchAH.shown

    # Shift-click hands the game a link: the client puts it into the chat or the auction house search.
    lua.execute("modified = true")
    click(w.rows[3])
    click(w.rows[4])
    lua.execute("modified = false")
    links = lua_to_py(lua.globals().linked)
    assert "|Hitem:264012:" in links[0] and "[Writ: Elixir | Wisdom]" in links[0] and links[0].startswith("|cffffffff")
    assert links[1] == lua.eval("link(2447)") and len(lua_to_py(lua.globals().searches)) == 7

    # The tooltip of a row: the item, what the list and its section say about it, and how to use the row.
    click(w.tabs[SHOPPING])
    tip = tooltip_of(lua, w.rows[2])
    assert tip[0] == "Hat of Testing" and "Head +12.5" in tip and "On the shopping list" in tip, tip
    assert "Best package: +12.5 points for 9g 0s 0c" in tip, tip
    assert "Upgrade for Head: +12.5 points (9g 0s 0c)" in tip and tip[-1].startswith("Click: search")

    # The price history of a row: by its button, or by a right-click.
    for open_history in (lambda: click(row_of(lua, "Old Boots").historyBtn),
                         lambda: w.rows[5].Click(w.rows[5], "RightButton")):
        click(w.tabs[SHOPPING])
        open_history()
        assert w.tabs[PRICES].selected and history_panel(lua).title.text.endswith("Old Boots|r")
    click(w.tabs[SHOPPING])
    assert tooltip_of(lua, w.rows[2].historyBtn)[0] == "Price history"

    # Closing the auction house turns the buttons off again.
    close_ah(lua)
    assert w.rows[2].searchAH.enabled is False and w.buy.enabled is False
    # Its frame may close only after the event.
    open_ah(lua)
    lua.execute("fire('AUCTION_HOUSE_CLOSED'); AuctionHouseFrame.shown = false")
    assert w.buy.enabled is True
    lua.execute("advance(1)")
    assert w.buy.enabled is False

    # Without Auctionator one item goes into Blizzard's search bar; several cannot be searched.
    open_ah(lua)
    lua.execute("Auctionator.API = nil")
    click(w.rows[2].searchAH)
    assert lua_to_py(lua.globals().AuctionHouseFrame.searched) == ["Hat of Testing"]
    click(w.buy)
    assert printed(lua)[-1].endswith("needs Auctionator.") and len(lua_to_py(lua.globals().searches)) == 7

    # Nothing on the shopping list: "Search all" is off and says so. More than 60 items: the chat says so.
    lua = new_runtime()
    load_addon(lua, data=app_data(writ_shop="false"))
    open_ah(lua)
    w = window(lua)
    click(w.tabs[CRAFTING])
    assert w.buy.enabled is False and tooltip_of(lua, w.buy)[1] == "Nothing is on the shopping list."
    many = "".join(f'{{ id = {5000 + i}, name = "Filler {i}", shop = true }}, ' for i in range(70))
    lua = new_runtime()
    load_addon(lua, data='{ hash = "m", chars = { Tester = { lists = { { key = "writs", title = "Writs", sections = '
                         '{ { title = "T", rows = { ' + many + '} } } } } } } }')
    open_ah(lua)
    click(window(lua).tabs[CRAFTING])
    click(window(lua).buy)
    assert len(lua_to_py(lua.globals().searches)[0]) == 60 and printed(lua)[-1].endswith("searching the first 60 of 70 items.")
    print("ok test_lists_search")


def test_lists_open_with_the_auction_house():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    open_ah(lua)
    w = window(lua)
    assert w.shown
    lua.execute("AuctionHouseFrame.shown = false; fire('AUCTION_HOUSE_CLOSED')")
    assert not w.shown, "what opened with the auction house closes with it"
    slash(lua, "show")
    lua.execute("fire('AUCTION_HOUSE_SHOW'); fire('AUCTION_HOUSE_CLOSED')")
    assert w.shown, "a window the player opened stays"
    w.Hide(w)
    slash(lua, "ah off")
    assert account(lua)["ui"]["ah"] is False
    lua.execute("fire('AUCTION_HOUSE_SHOW')")
    assert not w.shown
    slash(lua, "ah on")
    assert printed(lua)[-1].endswith("is on (/wtf ah on|off)")
    lua.execute("fire('AUCTION_HOUSE_SHOW')")
    assert w.shown
    print("ok test_lists_open_with_the_auction_house")


def test_shopping_lists():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    assert not lua_to_py(lua.globals().shopping), "Auctionator gets time to load its lists first"
    lua.execute("advance(2)")
    lists = lua_to_py(lua.globals().shopping)
    assert lists == {
        "WoW Tools Forever: AH upgrades": ['"Hat of Testing";;', '"Staff of Waiting";;'],
        "WoW Tools Forever: Writs": ['"Writ: Elixir | Wisdom";;', '"Peacebloom";;20'],
    }, lists
    assert printed(lua)[-1].endswith("2 Auctionator shopping lists updated.")
    assert account(lua)["ui"]["synced"] == "h1:Tester"

    # The same file after a /reload: the lists are left alone, also what the player changed in them.
    load_addon(lua, data=app_data())
    lua.execute("advance(2)")
    assert lua.globals().created == 2
    # New data without anything to buy for the writs: that list goes, the other is written again.
    load_addon(lua, data=app_data("h2", writ_shop="false"))
    lua.execute("advance(2)")
    assert list(lua_to_py(lua.globals().shopping)) == ["WoW Tools Forever: AH upgrades"] and lua.globals().created == 3

    slash(lua, "lists off")
    assert not lua_to_py(lua.globals().shopping) and printed(lua)[-1].endswith("are off (/wtf lists on|off)")
    load_addon(lua, data=app_data("h3"))
    lua.execute("advance(2)")
    assert not lua_to_py(lua.globals().shopping)
    slash(lua, "lists on")
    assert len(lua_to_py(lua.globals().shopping)) == 2

    # Not while the auction house is open (Auctionator would start searching), but when it closes.
    lua = new_runtime()
    lua.execute("AuctionHouseFrame.shown = true")
    load_addon(lua, data=app_data())
    lua.execute("advance(2)")
    assert not lua_to_py(lua.globals().shopping)
    lua.execute("AuctionHouseFrame.shown = false; fire('AUCTION_HOUSE_CLOSED')")
    assert len(lua_to_py(lua.globals().shopping)) == 2

    # Without Auctionator's API nothing happens and nothing is remembered as done.
    lua = new_runtime()
    lua.execute("Auctionator.API = nil")
    load_addon(lua, data=app_data())
    lua.execute("advance(2)")
    assert "synced" not in account(lua)["ui"]
    print("ok test_shopping_lists")


def test_tooltip_lines_and_vendor_hints():
    lua = new_runtime()
    load_addon(lua, data=app_data())

    def tip(name, item):
        lua.execute(f"{name}:SetItemByID({item})")
        return lua_to_py(lua.globals()[name].lines)

    assert tip("GameTooltip", 1001) == ["Hat of Testing", "Upgrade for Head: +12.5 points (9g 0s 0c)",
                                        "Part of the best package"]
    assert len(tip("ItemRefTooltip", 1001)) == 3
    assert tip("OtherTooltip", 1001) == ["Hat of Testing"], "only the item tooltips of the game"
    assert tip("GameTooltip", 1003) == ["Old Boots"] and tip("GameTooltip", 118) == ["Minor Healing Potion"]
    slash(lua, "tips off")
    assert tip("GameTooltip", 1001) == ["Hat of Testing"]
    slash(lua, "tips on")
    assert len(tip("GameTooltip", 1001)) == 3

    # A merchant who sells an item the app has a note for: one chat line, not again on every visit.
    lua.execute("fire('MERCHANT_SHOW')")
    hints = [line for line in printed(lua) if "Teaches Elixir" in line]
    assert len(hints) == 1 and "|Hitem:9300:" in hints[0] and hints[0].endswith("profit 0g 30s 0c per craft"), hints
    lua.execute("advance(60); fire('MERCHANT_SHOW')")
    assert len([line for line in printed(lua) if "Teaches Elixir" in line]) == 1
    lua.execute("advance(300); fire('MERCHANT_SHOW')")
    assert len([line for line in printed(lua) if "Teaches Elixir" in line]) == 2

    # A client without the tooltip data API: the hook on the tooltip itself.
    lua = new_runtime()
    lua.execute("TooltipDataProcessor = nil")
    load_addon(lua, data=app_data())
    assert len(tip("GameTooltip", 1001)) == 3 and tip("GameTooltip", 1003) == ["Old Boots"]
    print("ok test_tooltip_lines_and_vendor_hints")


def test_lists_without_or_with_bad_data():
    # Nothing sent yet, data for someone else only, and files that are not what the addon expects.
    cases = {
        "nil": "No lists for Tester yet",
        '{ chars = { Other = { lists = {} } } }': "No lists for Tester yet",
        '"text"': "No lists for Tester yet",
        '{ chars = 5 }': "No lists for Tester yet",
        '{ generated = "x", hash = 5, chars = { Tester = { lists = "x", tips = 5, vendor = true } } }': "No lists for Tester yet",
        '{ chars = { Tester = { lists = { { title = "T", sections = { { rows = "x" }, { title = 5, rows = { {} } } } } }, '
        'tips = { [1001] = 5 }, vendor = { [9300] = {} } } } }': "",
    }
    for data, empty in cases.items():
        lua = new_runtime()
        load_addon(lua, data=data)
        lua.execute("advance(10); AuctionHouseFrame.shown = true; fire('AUCTION_HOUSE_SHOW'); fire('MERCHANT_SHOW')")
        lua.execute("GameTooltip:SetItemByID(1001)")
        assert lua_to_py(lua.globals().GameTooltip.lines) == ["Hat of Testing"], data
        if empty:
            assert window(lua) is None, f"no window with the auction house without lists: {data}"
            slash(lua, "show")
        w = window(lua)
        assert w.shown and len(tabs(lua)) == 3, data
        assert w.empty.text.startswith(empty or "The app has sent nothing for this tab"), (data, w.empty.text)
        assert w.emptySyncBtn.shown == bool(empty) and not w.cols.shown, data
        for tab in lua_to_py_list(w.tabs):
            click(tab)
            click(w.buy)
        for cmd in ("lists on", "lists off", "tips", "ah", "status"):
            slash(lua, cmd)
        assert char(lua)["errors"] == {} and not lua_to_py(lua.globals().shopping), data
    lua = new_runtime()
    load_addon(lua, data="nil")
    assert "appData" not in account(lua), "nothing loaded, nothing to report to the app"
    print("ok test_lists_without_or_with_bad_data")


def history_panel(lua):
    return window(lua).history


def type_in(lua, text):
    box = history_panel(lua).box
    box.SetText(box, text)
    box.scripts.OnTextChanged(box, True)


def results(lua):
    return [line.name.text for line in lua_to_py_list(history_panel(lua).rows) if line.shown]


def day_text(lua, day, fmt="%m/%d"):
    return lua.eval(f"os.date('{fmt}', Auctionator.Constants.SCAN_DAY_0 + {day} * 86400 + 43200)")


def test_price_history():
    lua = new_runtime()
    # 6000 is not in the client's files (no name without the server), but the item export has it; 6001 the
    # server never names.
    lua.execute("""items[6000] = { name = "Robe of Export", equipLoc = "", classID = 4, noName = true }
                   items[6001] = { name = "Nameless", equipLoc = "", classID = 7, noName = true }
                   Auctionator.Database.db["6000"] = { m = 900, h = { ["100"] = 900 } }
                   Auctionator.Database.db["6001"] = { m = 10, h = { ["100"] = 10 } }
                   WoWToolsForever_Items = { build = 70938, locale = "enUS", items = { [6000] = { name = "Robe of Export", quality = 3 } } }
                   requested = {}
                   local request = C_Item.RequestLoadItemDataByID
                   C_Item.RequestLoadItemDataByID = function(id) requested[id] = (requested[id] or 0) + 1; request(id) end""")
    load_addon(lua, data=app_data())
    slash(lua, "price")
    w = window(lua)
    h = history_panel(lua)
    assert w.shown and h.shown and tabs(lua) == [("Shopping", False), ("Crafting", False), ("Prices", True)]
    assert not w.strip.shown and not w.body.shown  # no filter here: the prices use the room
    tip = tooltip_of(lua, h.help)
    assert len(tip) == 7 and tip[1].startswith("Line:") and "weekly reset" in tip[4] and "no /reload" in tip[6], tip
    assert not w.buy.shown and not w.count.shown and not w.filterBox.shown and not w.shopOnlyBtn.shown
    assert visible(lua) == [] and account(lua)["ui"]["tab"] == "prices"
    assert h.status.text == "type at least two letters" and h.plot.empty.text.startswith("Search for an item")
    assert h.placeholder.shown and not h.clearBtn.shown and not h.searchBtn.shown
    # Nothing viewed yet: no empty boxes around the hint, the chart card has the whole column.
    assert not h.headerCard.shown and not h.footCard.shown
    whole = h.frame.height

    # Any case; one hit opens itself.
    type_in(lua, "PEACE")
    assert not h.placeholder.shown and h.clearBtn.shown and h.searchBtn.shown
    assert results(lua) == ["|cff1eff00Peacebloom|r"], results(lua)
    assert h.status.text == "1 items · loading 2 names from the server", h.status.text
    assert h.title.text == "|cff1eff00Peacebloom|r" and h.item.shown
    assert h.summary.text == f"Last seen {day_text(lua, 100)} at 0g 3s 60c  ·  |cffff60605% above avg.|r", h.summary.text
    assert h.headerCard.shown and h.footCard.shown and h.frame.height == whole - 58 - 36
    stats = h.change.text
    assert stats.startswith("3 scan days: lowest 3") and stats.endswith("change +27%"), stats
    plot = h.plot
    assert not plot.empty.shown and len(lua_to_py_list(plot.days)) == 3
    assert plot.lines.used == 2, "a line between each two scan days"
    labels = [plot.labels["items"][i].text for i in range(1, plot.labels.used + 1)]
    # Four prices on the axis, the weekdays, then the first, the last and (without a reset) the middle date.
    names = "Su Mo Tu We Th Fr Sa".split()
    assert labels[4:10] == [names[int(day_text(lua, day, "%w"))] for day in range(95, 101)], labels
    assert labels[10:] == [day_text(lua, 95), day_text(lua, 100), day_text(lua, 97)], labels
    assert "|cffffd700g|r" not in "".join(labels[:4]) and "|cffc7c7cfs|r" in labels[3], labels

    # The mouse over day 97: lowest and highest minimum price and the offers of that day.
    lua.execute(f"cursorX = 100 + 2.5 * {plot.width} / 6")
    plot.GetLeft = lua.eval("function() return 100 end")
    plot.scripts.OnEnter(plot)
    plot.scripts.OnUpdate(plot)
    tip = lua_to_py(lua.globals().GameTooltip.lines)
    assert tip[0] == names[int(day_text(lua, 97, "%w"))] + ", " + day_text(lua, 97, "%Y-%m-%d"), tip
    assert tip[1:] == ["Lowest price: 0g 3s 50c", "Highest minimum price: 0g 4s 20c", "Offers: 12"], tip
    assert plot.marker.shown and plot.hoverDot.shown
    plot.scripts.OnLeave(plot)
    assert not plot.marker.shown and not plot.hoverDot.shown

    # Every word must be in the name; shorter names first.
    type_in(lua, "of t")
    assert results(lua) == ["|cff1eff00Hat of Testing|r", "|cff0070ddRobe of Export|r", "|cff1eff00Staff of Waiting|r"], results(lua)
    assert h.status.text.startswith("3 items")
    click(h.rows[3])
    assert h.title.text.endswith("Staff of Waiting|r") and h.rows[3].selected and not h.rows[1].selected
    assert h.rows[3].sel.shown and h.rows[3].selBar.shown and not h.rows[1].sel.shown and h.rows[2].stripe.shown and not h.rows[3].stripe.shown
    assert h.item.icon.texture == 131002 and h.item.icon.border.shown, "uncommon and better get a border"
    assert h.change.text.startswith("1 scan days") and h.change.text.endswith("change ±0%"), h.change.text
    type_in(lua, "#2447")
    assert h.title.text == "|cff1eff00Peacebloom|r"
    type_in(lua, lua.eval("link(1001)"))
    assert h.title.text.endswith("Hat of Testing|r") and results(lua) == [h.title.text]
    type_in(lua, "99999")
    assert results(lua) == [] and h.status.text == "0 items"

    # An empty box lists what was looked at, newest first; it is kept over a /reload.
    type_in(lua, "")
    assert h.status.text == "recently viewed" and len(results(lua)) == 3 and "Hat of Testing" in results(lua)[0]
    assert account(lua)["ui"]["historyRecent"] == [1001, 2447, 1002], account(lua)["ui"]["historyRecent"]

    # The name from the item export (above with the export's quality) is there at once: the loader does not
    # ask the server for it, only opening the item does.
    type_in(lua, "robe")
    assert results(lua) == ["|cff1eff00Robe of Export|r"] and h.title.text.endswith("Robe of Export|r"), results(lua)
    asked = lambda: {i: lua_to_py(lua.globals().requested).get(i) for i in (3000, 6000, 6001)}
    assert asked() == {3000: 1, 6000: 1, 6001: 1}, asked()
    # Unanswered requests are sent again; after three the item counts as without a name, found by its ID.
    lua.execute("advance(9)")
    assert asked() == {3000: 1, 6000: 1, 6001: 1}
    lua.execute("advance(25)")
    assert asked() == {3000: 3, 6000: 1, 6001: 3}, asked()
    lua.execute("advance(10)")
    type_in(lua, "robe")
    assert h.status.text == "1 items · 2 items without a name: search by ID", h.status.text
    type_in(lua, "6001")
    assert len(results(lua)) == 1 and results(lua)[0].endswith("#6001|r") and h.title.text.endswith("#6001|r"), results(lua)

    # A name the client sends later is found once it arrives.
    type_in(lua, "leaf")
    assert results(lua) == []
    lua.execute("items[3000].noName = nil; fire('GET_ITEM_INFO_RECEIVED', 3000, true); advance(1)")
    assert len(results(lua)) == 1 and "Late Leaf" in results(lua)[0], results(lua)

    # A new scan: new items for the search.
    lua.execute("""items[4000] = { name = "Fresh Fish", equipLoc = "", classID = 7, loaded = true }
                   Auctionator.Database.db["4000"] = { m = 50, h = { ["100"] = 50 } }
                   fire('AUCTION_HOUSE_CLOSED'); advance(2)""")
    type_in(lua, "fish")
    assert len(results(lua)) == 1 and h.summary.text.endswith("at 0g 0s 50c")

    # Shift-click on an item while the search box has the focus.
    h.box.HasFocus = lua.eval("function() return true end")
    lua.execute("ChatFrameUtil.InsertLink(link(2447))")
    assert h.box.text == "Peacebloom" and h.title.text == "|cff1eff00Peacebloom|r"
    h.box.HasFocus = lua.eval("function() return false end")
    lua.execute("ChatFrameUtil.InsertLink(link(1001))")
    assert h.box.text == "Peacebloom" and h.title.text == "|cff1eff00Peacebloom|r"

    # Shift-click on a result links it; the icon searches the item in the auction house.
    lua.execute("modified = true")
    click(h.rows[1])
    lua.execute("modified = false")
    assert lua_to_py(lua.globals().linked)[-1] == lua.eval("link(2447)")
    lua.execute("AuctionHouseFrame.shown = true")
    click(h.item)
    assert lua_to_py(lua.globals().searches)[-1] == ["Peacebloom"]
    click(h.searchBtn)
    assert lua_to_py(lua.globals().searches)[-1] == ["Peacebloom"] and len(lua_to_py(lua.globals().searches)) == 2
    click(h.clearBtn)
    assert h.box.text == "" and h.placeholder.shown and not h.clearBtn.shown

    # A list tab brings the rows back; right-click on a row of a list opens its history.
    click(w.tabs[CRAFTING])
    assert not h.shown and w.buy.shown and w.body.shown
    w.scripts.OnMouseWheel(w, -50)
    potion = row_of(lua, "Minor Healing Potion")
    potion.Click(potion, "RightButton")
    assert h.shown and h.title.text.endswith("Minor Healing Potion|r")
    assert h.plot.empty.text == "Auctionator has no prices for this item." and h.change.text == ""
    assert h.plot.labels.used == 0
    w.scripts.OnMouseWheel(w, -1)

    # The tab is remembered; the command keeps the case of the name.
    slash(lua, "show")
    load_addon(lua, data=app_data())
    slash(lua, "price Peacebloom")
    h = history_panel(lua)
    assert window(lua).tabs[PRICES].selected and h.box.text == "Peacebloom" and h.title.text == "|cff1eff00Peacebloom|r"
    slash(lua, "price 1001")
    assert h.title.text.endswith("Hat of Testing|r")
    slash(lua, "ah ON")
    assert printed(lua)[-1].endswith("is on (/wtf ah on|off)")
    assert char(lua)["errors"] == {}
    print("ok test_price_history")


def test_price_history_weeks():
    """The rhythm of the week: reset lines, shaded weekends and as many weekday names as there is room for."""
    def chart(days, locale="enUS", reset=True):
        # Day 100 is Wednesday 2025-11-19, scanned at 18:00; the reset is on Wednesdays at 05:00.
        lua = new_runtime(locale)
        lua.execute(f"""
            clock, now = os.time({{ year = 2025, month = 11, day = 19, hour = 18 }}), 0
            Auctionator.Constants.SCAN_DAY_0 = os.time({{ year = 2025, month = 11, day = 19 - 100, hour = 0, isdst = false }})
            local h, l = {{}}, {{}}
            for day = 101 - {days}, 100 do h[tostring(day)], l[tostring(day)] = 400, 300 end
            Auctionator.Database.db["2447"] = {{ m = 300, h = h, l = l }}
            CALENDAR_WEEKDAY_NAMES = {{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }}
            C_DateAndTime = {{ GetSecondsUntilWeeklyReset = function()
              return {"os.time({ year = 2025, month = 11, day = 26, hour = 5 }) - time() - 1" if reset else "nil"}
            end }}""")
        load_addon(lua, data=app_data())
        slash(lua, "price Peacebloom")
        assert char(lua)["errors"] == {}
        plot = history_panel(lua).plot
        used = lambda pool: [pool["items"][i] for i in range(1, pool.used + 1)]
        labels = [(w.text, w.points[1][4]) for w in used(plot.labels)][4:]
        full = [t for t in used(plot.textures) if t.height == plot.height]
        slot = plot.width / days
        shaded = [(round(t.points[1][4] / slot, 2), round(t.width / slot, 2)) for t in full if t.width > 1]
        lines = [round(t.points[1][4] / slot, 2) for t in full if t.width == 1]
        weekdays = [(text, round(x / slot - 0.5)) for text, x in labels if len(text) == 2]
        dates = [text for text, x in labels if len(text) > 2]
        return lua, plot, shaded, lines, weekdays, dates

    # Two weeks, Thursday to Wednesday: every day has its name, both resets a line at 05:00 of their Wednesday.
    lua, plot, shaded, lines, weekdays, dates = chart(14)
    assert shaded == [(2, 2), (9, 2)], shaded
    at = 5 / 24
    assert lines[:2] == [round(13 + at, 2), round(6 + at, 2)] and len(lines) == 4, lines  # and the guides at both ends
    assert [name for name, _ in weekdays] == "Th Fr Sa Su Mo Tu We".split() * 2, weekdays
    assert dates == ["11/06", "11/19", "11/12"], dates
    # Hovering a reset day names it and tells when the reset was.
    plot.GetLeft = lua.eval("function() return 0 end")
    for day, reset in ((6, True), (7, False)):
        lua.execute(f"cursorX = {(day + 0.5) * plot.width / 14}")
        plot.scripts.OnEnter(plot)
        plot.scripts.OnUpdate(plot)
        tip = lua_to_py(lua.globals().GameTooltip.lines)
        assert tip[0] == ("Wednesday, 2025-11-12" if reset else "Thursday, 2025-11-13"), tip
        assert ("Weekly reset: 05:00" in tip) == reset, tip

    # A chart that starts on a Sunday or ends on a Saturday shades the half weekend.
    assert chart(11)[2] == [(0, 1), (6, 2)]

    # Less room per day: fewer names, never without the day of the reset; German names in German.
    _, _, _, lines, weekdays, dates = chart(46, "deDE")
    assert len(lines) == 7 + 2 and {name for name, _ in weekdays} == {"Mi", "Fr", "So"}, weekdays
    assert dates[0] == "05.10." and dates[1] == "19.11." and "12.11." in dates[2:], dates
    assert {name for name, _ in chart(70)[4]} == {"We", "Su"}
    assert {name for name, _ in chart(100)[4]} == {"We"}

    # A client that does not tell the reset: no lines, the names count from Monday, one date in the middle.
    _, _, shaded, lines, weekdays, dates = chart(46, reset=False)
    assert len(shaded) == 7 and len(lines) == 2 and {name for name, _ in weekdays} == {"Mo", "We", "Fr"}, (shaded, weekdays)
    assert len(dates) == 3
    print("ok test_price_history_weeks")


def test_prices_open_with_the_item_viewed_last():
    lua = new_runtime()
    load_addon(lua, data=app_data())
    slash(lua, "price Peacebloom")
    slash(lua, "price Old Boots")
    load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    assert "Old Boots" in h.title.text and h.headerCard.shown and h.footCard.shown, h.title.text
    print("ok test_prices_open_with_the_item_viewed_last")


def test_price_history_categories():
    lua = new_runtime()
    ns = load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    assert h.categoryBtn.shown and h.categoryBtn.text == "All categories"

    # The menu is the auction house's category list, three levels deep, in the client's words.
    click(h.categoryBtn)
    top = [e.text for e in lua_to_py_list(lua.globals().lastMenu.entries)]
    assert top[:3] == ["All categories", "Weapons", "Armor"] and "Trade Goods" in top and "Quest Items" in top, top
    assert "Container" not in top and "Recipe" not in top, "categories the client has no subclasses for are left out"
    armor = lua.globals().lastMenu.entries[3]
    assert [e.text for e in lua_to_py_list(armor.entries)] == ["All Armor", "Plate", "Mail", "Leather", "Cloth", "Miscellaneous"]
    assert [e.text for e in lua_to_py_list(armor.entries[6].entries)] == ["All Miscellaneous", "Cloak", "Shields"]
    lua.execute('pickMenu("Armor", "Cloth", "Head")')
    assert h.categoryBtn.text == "Armor > Cloth > Head" and results(lua) == ["|cff1eff00Hat of Testing|r"], results(lua)

    # A category alone lists its items by name; a parent category holds the items of its children.
    lua.execute('pickMenu("Armor", "All Armor")')
    assert h.categoryBtn.text == "Armor" and results(lua) == ["|cff1eff00Hat of Testing|r", "|cff1eff00Old Boots|r"], results(lua)
    assert h.status.text.startswith("2 items"), h.status.text
    lua.execute('pickMenu("Armor", "Leather", "Feet")')
    assert results(lua) == ["|cff1eff00Old Boots|r"]
    lua.execute('pickMenu("Armor", "Leather", "Head")')
    assert results(lua) == [] and h.status.text.startswith("0 items"), h.status.text
    lua.execute('pickMenu("Weapons", "Two-Handed", "Staves")')
    assert results(lua) == ["|cff1eff00Staff of Waiting|r"]
    lua.execute('pickMenu("Trade Goods", "Herb")')
    assert results(lua) == ["|cff1eff00Peacebloom|r"], "3000 has no name yet"

    # With a name, both must fit. One letter is no name: the category lists everything.
    lua.execute('pickMenu("Armor", "All Armor")')
    type_in(lua, "boots")
    assert results(lua) == ["|cff1eff00Old Boots|r"]
    type_in(lua, "peace")
    assert results(lua) == []
    type_in(lua, "h")
    assert len(results(lua)) == 2
    # An item ID or link does not care for the category.
    type_in(lua, "2447")
    assert results(lua) == ["|cff1eff00Peacebloom|r"]
    type_in(lua, "")

    # Back to all categories: the menu entry and the right-click.
    assert h.categoryBtn.text == "Armor"
    lua.execute('pickMenu("All categories")')
    assert h.categoryBtn.text == "All categories" and ns.history.category() is None
    lua.execute('pickMenu("Armor")')
    h.categoryBtn.scripts.OnClick(h.categoryBtn, "RightButton")
    assert h.categoryBtn.text == "All categories" and ns.history.category() is None

    # Opening an item or a search from elsewhere drops the category.
    lua.execute('pickMenu("Weapons")')
    slash(lua, "price Peacebloom")
    assert h.categoryBtn.text == "All categories" and results(lua) == ["|cff1eff00Peacebloom|r"]
    lua.execute('pickMenu("Armor")')
    slash(lua, "price 1001")
    assert h.categoryBtn.text == "All categories" and h.title.text.endswith("Hat of Testing|r")
    assert char(lua)["errors"] == {}

    # Every row shows the last scanned price; the sort button goes by name, cheapest first, dearest first.
    lua = new_runtime()
    lua.execute("""items[6100] = { name = "Zed Robe", equipLoc = "INVTYPE_CHEST", classID = 4, loaded = true }
                   Auctionator.Database.db["1003"].m = 900
                   Auctionator.Database.db["6100"] = { h = { ["100"] = 0 } }""")
    ns = load_addon(lua, data=app_data())
    slash(lua, "price")
    h = history_panel(lua)
    click(h.categoryBtn)
    lua.execute('pickMenu("Armor", "All Armor")')
    rows = lambda: [(line.name.text[10:-2], line.price.text) for line in lua_to_py_list(h.rows) if line.shown]
    five, nine = "5|cffeda55fc|r", "9|cffc7c7cfs|r"
    assert h.sortBtn.text == "Name" and rows() == [("Hat of Testing", five), ("Old Boots", nine), ("Zed Robe", "")], rows()
    click(h.sortBtn)
    assert h.sortBtn.text == "Price: low" and account(lua)["ui"]["historySort"] == "low"
    assert [name for name, _ in rows()] == ["Hat of Testing", "Old Boots", "Zed Robe"], rows()
    click(h.sortBtn)
    assert h.sortBtn.text == "Price: high"
    assert [name for name, _ in rows()] == ["Old Boots", "Hat of Testing", "Zed Robe"], "no price: last either way"
    # The order holds for a typed name and survives a /reload; a third click is back to the name.
    type_in(lua, "t o")
    assert [name for name, _ in rows()] == ["Old Boots", "Hat of Testing"], rows()
    load_addon(lua, data=app_data())
    slash(lua, "price")
    # Recently viewed items are not sorted: the button is off and says why until there is a search.
    sort = history_panel(lua).sortBtn
    assert sort.text == "Price: high" and sort.enabled is False and "order you viewed" in tooltip_of(lua, sort)[1]
    type_in(lua, "t o")
    assert sort.enabled is True
    click(sort)
    assert sort.text == "Name"
    assert char(lua)["errors"] == {}

    lua = new_runtime("deDE")
    load_addon(lua, data=app_data())
    slash(lua, "price")
    assert history_panel(lua).categoryBtn.text == "Alle Kategorien" and history_panel(lua).sortBtn.text == "Name"
    click(history_panel(lua).categoryBtn)
    lua.execute('pickMenu("Armor", "Alle: Armor")')
    print("ok test_price_history_categories")


def test_price_history_without_auctionator_or_lists():
    lua = new_runtime()
    lua.execute("Auctionator = nil")
    load_addon(lua, data="nil")
    slash(lua, "show")
    w = window(lua)
    assert w.empty.text.startswith("No lists for Tester yet") and w.emptyHistoryBtn.shown
    click(w.tabs[PRICES])
    h = history_panel(lua)
    assert h.plot.empty.text.startswith("Auctionator price data not found") and not w.body.shown
    type_in(lua, "peace")
    assert results(lua) == [] and h.status.text == ""
    assert char(lua)["errors"] == {}

    lua = new_runtime("deDE")
    load_addon(lua, data=app_data())
    slash(lua, "price Ärger")  # nothing, but the umlaut is lowered without an error
    h = history_panel(lua)
    assert window(lua).tabs[PRICES].text == "Preise" and h.status.text == "0 Items · lade 1 Namen vom Server", h.status.text
    type_in(lua, "peace")
    assert h.change.text.startswith("3 Scantage: niedrigster"), h.change.text
    assert h.summary.text == f"Zuletzt gesehen am {day_text(lua, 100, '%d.%m.')} für 0g 3s 60c  ·  |cffff60605% über Schnitt|r", h.summary.text
    print("ok test_price_history_without_auctionator_or_lists")


def test_lists_in_german():
    lua = new_runtime("deDE")
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    assert w.buy.text == "Alles im AH suchen" and w.sync.text == "Abgleichen (lädt neu)"
    assert [t[0] for t in tabs(lua)] == ["Einkaufen", "Herstellen", "Preise"]
    assert visible(lua)[0][1] == "AH upgrades", "list titles come from the app"
    assert tooltip_of(lua, w.rows[2].searchAH)[0] == "Im AH suchen" and w.count.text == "3 Items, 2 auf der Einkaufsliste"
    assert [w.cols.item.text, w.cols.amount.text, w.cols.info.text, w.cols.price.text] == ["Item", "Menge", "Gewinn / Info", "Preis"]
    # The magnifier of a section explains itself on hover.
    assert tooltip_of(lua, w.rows[4].search) == [
        "Suchen", "Das Auktionshaus ist geschlossen. Öffne es zuerst bei einem Auktionator.",
        "Sucht alle Items dieses Abschnitts im Auktionshaus. Braucht Auctionator."]
    assert w.age.label.text == "Daten 8 Min. alt"
    assert tooltip_of(lua, w.age)[0].startswith("AH-Scan 2026-11-18, berechnet ")
    lua.execute("clock = clock + 3 * 3600")
    slash(lua, "show")
    slash(lua, "show")
    assert w.age.label.text == "Daten 3 Std. alt"
    lua.execute("advance(2)")
    assert printed(lua)[-1].endswith("2 Auctionator-Einkaufslisten aktualisiert.")
    print("ok test_lists_in_german")


def test_minimap_button():
    lua = new_runtime()
    # LibStub as in the client: a table with a __call metamethod.
    lua.execute("""Settings = { RegisterCanvasLayoutCategory = function() return { GetID = function() return 77 end } end,
                                RegisterAddOnCategory = function() end,
                                OpenToCategory = function() opened = (opened or 0) + 1 end }
                   local broker = { NewDataObject = function(_, name, object) dataObject = object; return object end }
                   LibStub = setmetatable({ GetLibrary = function(_, name) return name == "LibDataBroker-1.1" and broker or nil end },
                                          { __call = function(self, ...) return self:GetLibrary(...) end })""")
    load_addon(lua, data=app_data())
    # Slash command is /wtf only; /wowmcp is removed.
    assert lua.globals().SLASH_WOWTOOLSFOREVER1 == "/wtf"
    assert lua.globals().SLASH_WOWMCP1 is None
    assert lua.globals().SlashCmdList.WOWMCP is None

    btn = lua.globals().WoWToolsForeverMinimapButton
    assert btn is not None and btn.shown
    assert "Media\\Icon" in btn.icon.texture

    # Tooltip shows title and click hints.
    btn.scripts.OnEnter(btn)
    tip = lua_to_py(lua.globals().GameTooltip.lines)
    assert tip[0].startswith("WoW Tools Forever"), tip
    assert any("Left-click" in l for l in tip) and any("Right-click: settings" in l for l in tip) and not any("reload" in l for l in tip), tip
    btn.scripts.OnLeave(btn)

    # Left-click toggles the lists window.
    btn.Click(btn, "LeftButton")
    assert window(lua).shown
    btn.Click(btn, "LeftButton")
    assert not window(lua).shown

    # Right-click opens the settings, also with Shift: nothing here reloads the UI.
    btn.Click(btn, "RightButton")
    lua.execute("shiftDown = true")
    btn.Click(btn, "RightButton")
    lua.execute("shiftDown = false")
    assert lua.globals().opened == 2 and not window(lua).shown and lua.globals().reloaded is False

    # The LibDataBroker launcher and the Addon Compartment do the same.
    broker = lua.globals().dataObject
    assert broker.type == "launcher" and "Media\\Icon" in broker.icon
    for press in (lambda b: broker.OnClick(None, b), lambda b: lua.globals().WoWToolsForever_OnAddonCompartmentClick(None, b)):
        opened = lua.globals().opened
        press("LeftButton")
        assert window(lua).shown
        press("LeftButton")
        press("RightButton")
        assert not window(lua).shown and lua.globals().opened == opened + 1
    lua.globals().WoWToolsForever_OnAddonCompartmentEnter(None, None)
    assert "Right-click: settings" in lua_to_py(lua.globals().GameTooltip.lines)

    # Dragging around the minimap updates saved angle.
    lua.execute("cursorX = 1100; cursorY = 700")  # directly east -> 0 deg
    btn.scripts.OnDragStart(btn)
    btn.scripts.OnUpdate(btn)
    btn.scripts.OnDragStop(btn)
    assert abs(account(lua)["ui"]["minimapAngle"] - 0) < 0.01, account(lua)["ui"]

    # /wtf minimap off|on hides and shows the button and persists in SavedVariables.
    slash(lua, "minimap off")
    assert not btn.shown and account(lua)["ui"]["minimap"] is False
    assert printed(lua)[-1].endswith("is off (/wtf minimap on|off)")
    slash(lua, "minimap on")
    assert btn.shown and account(lua)["ui"]["minimap"] is True
    assert printed(lua)[-1].endswith("is on (/wtf minimap on|off)")
    print("ok test_minimap_button")

def test_locales():
    # A translation may only use keys that exist in English, with the same placeholders.
    texts = {}
    for locale in ("enUS", "deDE", "frFR"):
        lua = new_runtime(locale)
        texts[locale] = lua_to_py(load_addon(lua, enter=False).L)
    assert texts["frFR"] == texts["enUS"], "an unknown locale falls back to English"
    assert texts["deDE"].keys() == texts["enUS"].keys()
    for key, text in texts["enUS"].items():
        assert re.findall(r"%\.?\d*[dsf]", text) == re.findall(r"%\.?\d*[dsf]", texts["deDE"][key]), key
    # Every text the code asks for exists.
    code = "".join(read(f) for f in toc()[1] if f.endswith(".lua") and f != "Locales.lua")
    used = (set(re.findall(r"\bL\.(\w+)", code)) | set(re.findall(r'say\("(\w+)"', code))
            | set(re.findall(r'"(help\w+|\w+State)"', code)))
    assert used and used <= set(texts["enUS"]), used - set(texts["enUS"])
    assert set(texts["enUS"]) <= used, f"unused texts: {set(texts['enUS']) - used}"

    lua = new_runtime("deDE")
    load_addon(lua)
    lua.execute("counts[284583] = 1; fire('BAG_UPDATE_DELAYED'); counts[284583] = 0; fire('BAG_UPDATE_DELAYED')")
    lua.execute("money = money + 3350; fire('PLAYER_MONEY')")
    for cmd in ("status", "help", "auto on", "items"):
        lua.globals().SlashCmdList.WOWTOOLSFOREVER(cmd)
    out = "\n".join(printed(lua))
    assert "Charakter zuletzt eingelesen" in out and "Bank: nie gescannt" in out and "ist an (/wtf auto on|off)" in out, out
    assert "Münzbeutel 284583: 1x geöffnet, Schnitt 33.50s" in out, out
    assert "lese 2 neue Items" in out and "/wtf sync - Charakter jetzt einlesen und /reload" in out, out
    assert "/wtf - Fenster öffnen oder schließen" in out and "Listen der App: keine" in out, out
    print("ok test_locales")


def test_price_history_sync():
    # 1. Merges synced history (older days + overlapping day) with Auctionator's local database.
    lua = new_runtime()
    lua.execute('function GetRealmName() return "PvP" end')
    sync = '''{
        version = 1, market = "eu/pvp/horde", realm = "PvP", faction = "Horde",
        day0 = 1577836800, lastDay = 102, maxDays = 180,
        items = {
            [2447] = "390|50,200,250,30;100,320,450,55;102,390,,40",
            [7777] = "1200|101,1100,1300,12;102,1200,,15",
        },
    }'''
    load_addon(lua, data=app_data(), sync_history=sync)
    slash(lua, "price 2447")
    h = history_panel(lua)
    days = lua_to_py(h.plot.days)
    # Local had days 95, 97, 100; sync adds 50 and 102, and widens day 100 low/high/offers.
    day_nums = [d["day"] for d in days]
    assert day_nums == [50, 95, 97, 100, 102], day_nums
    day100 = [d for d in days if d["day"] == 100][0]
    assert day100["low"] == 320 and day100["high"] == 450 and day100["offers"] == 55, day100
    assert "3s 90c" in h.summary.text, h.summary.text

    # 2. Works even completely without Auctionator installed.
    lua = new_runtime()
    lua.execute('Auctionator = nil; function GetRealmName() return "PvP" end')
    load_addon(lua, data="nil", sync_history=sync)
    slash(lua, "price 7777")
    h = history_panel(lua)
    days = lua_to_py(h.plot.days)
    assert [d["day"] for d in days] == [101, 102], days
    assert "12s 0c" in h.summary.text, h.summary.text

    # 3. Ignored when faction or realm does not match the logged-in character.
    lua = new_runtime()
    lua.execute('Auctionator = nil; function GetRealmName() return "PvP" end; function UnitFactionGroup() return "Alliance" end')
    load_addon(lua, data="nil", sync_history=sync)
    slash(lua, "price 7777")
    h = history_panel(lua)
    assert h.plot.days is None, "Horde sync data must not load on an Alliance character"
    print("ok test_price_history_sync")


def test_enchants_export():
    lua = new_runtime()
    lua.execute(
        '''
        local origGetLink = GetInventoryItemLink
        function GetInventoryItemLink(unit, slot)
            if slot == 1 then
                return "|cff0070dd|Hitem:4000:2504:0:0:0:0:0:0|h[Shadow Hat]|h|r"
            end
            return origGetLink(unit, slot)
        end
        function GetWeaponEnchantInfo()
            return true, 1200000, 0, 2628, true, 600000, 5, 7
        end
        '''
    )
    load_addon(lua)
    snap = lua_to_py(lua.globals().WoWToolsForever_Char)
    hat = [e for e in snap["equipment"] if e["slot"] == 1][0]
    assert hat["enchantId"] == 2504, hat
    we = snap["character"]["weaponEnchants"]
    assert we["mainHand"]["id"] == 2628 and we["mainHand"]["remainingSec"] == 1200, we
    assert we["offHand"]["id"] == 7 and we["offHand"]["charges"] == 5 and we["offHand"]["remainingSec"] == 600, we
    print("ok test_enchants_export")


def test_capture():
    """Automated /wtf capture cycles list tabs + price history, sets/restores PNG format, and records boxes."""
    lua = new_runtime()
    lua.execute("""
      cvars = { screenshotFormat = "jpeg" }
      C_CVar = {
        GetCVar = function(k) return cvars[k] end,
        SetCVar = function(k, v) cvars[k] = v end,
      }
      function GetPhysicalScreenSize() return 2560, 1440 end
      UIParent.GetWidth = function() return 1920 end
      UIParent.GetHeight = function() return 1080 end
      UIParent.GetEffectiveScale = function() return 1.0 end
      shotCount = 0
      function Screenshot()
        shotCount = shotCount + 1
        now = now + 2
        fire("SCREENSHOT_SUCCEEDED")
      end
    """)
    load_addon(lua, data=app_data())
    slash(lua, "capture")
    assert lua.globals().cvars["screenshotFormat"] == "png"
    lua.execute("advance(30)")
    assert lua.globals().cvars["screenshotFormat"] == "jpeg"
    manifest = lua_to_py(lua.globals().WoWToolsForever_Account["captureManifest"])
    assert manifest["addon"] == "WoWToolsForever"
    assert manifest["screenW"] == 2560 and manifest["screenH"] == 1440
    names = [s["name"] for s in manifest["shots"]]
    assert names == ["list-shopping", "list-crafting", "price-history"], names
    assert all(s["ok"] is True for s in manifest["shots"])
    print("ok test_capture")


def test_shopping_list_editing_and_sync():
    lua = new_runtime()
    load_addon(lua, data=editable_data())
    lua.execute("advance(2)")
    slash(lua, "show")
    w = window(lua)
    def names():  # "* " in front of what is on the shopping list
        lines = [line for line in lua_to_py_list(window(lua).rows) if line.shown]
        return [(entry[0], ("* " if entry[0] == "item" and line.shopBar.shown else "") + entry[1])
                for line, entry in zip(lines, visible(lua))]

    assert names() == [
        ("list", "AH upgrades"), ("item", "* Hat of Testing"), ("item", "* Staff of Waiting"),
        ("head", "Head"), ("item", "Old Boots"),
        ("list", "Consumables"), ("item", "* Greater Arcane Elixir"), ("item", "* Superior Healing Potion"),
        ("head", "Healing potions"), ("item", "Greater Healing Potion")], names()

    # Upgrades: shopping checkboxes shown, quantity controls hidden, reset hidden in auto mode.
    hat = row_of(lua, "Hat of Testing")
    assert hat.shopCheck.shown and hat.shopCheck.checked and not hat.qtyPlus.shown and not hat.qtyMinus.shown
    assert not w.resetShop.shown
    # Toggle off Hat (1001) and toggle on Old Boots (1003): switches upgrades to custom mode and updates Auctionator.
    click(hat.shopCheck)
    click(row_of(lua, "Old Boots").shopCheck)
    assert w.resetShop.shown
    saved_upg = account(lua)["shopping"]["Tester"]["upgrades"]
    assert saved_upg["mode"] == "custom" and saved_upg["items"] == {1002: 1, 1003: 1}, saved_upg
    assert "consumables" not in account(lua)["shopping"]["Tester"], "only the list of the row changes"
    assert lua_to_py(lua.globals().shopping)["WoW Tools Forever: AH upgrades"] == [
        '"Staff of Waiting";;', '"Old Boots";;'
    ], lua_to_py(lua.globals().shopping)
    # The rows changed their places: on the list above, off it back in its sections.
    assert names()[:7] == [
        ("list", "AH upgrades"), ("item", "* Staff of Waiting"), ("item", "* Old Boots"),
        ("head", "Best package"), ("item", "Hat of Testing"), ("head", "Head"), ("item", "Hat of Testing")], names()

    # Consumables: checkboxes and +/- quantity controls shown on active shopping rows.
    elixir = row_of(lua, "Greater Arcane Elixir")
    assert elixir.shopCheck.shown and elixir.shopCheck.checked
    assert elixir.qtyPlus.shown and elixir.qtyMinus.shown and elixir.count.text == "x1"
    # Increase Greater Arcane Elixir qty by +1, then +5 via Shift, then add Greater Healing Potion.
    click(elixir.qtyPlus)
    lua.execute("function IsShiftKeyDown() return true end")
    click(elixir.qtyPlus)
    lua.execute("IsShiftKeyDown = nil")
    assert elixir.count.text == "x7"
    click(row_of(lua, "Greater Healing Potion").shopCheck)
    saved_cons = account(lua)["shopping"]["Tester"]["consumables"]
    assert saved_cons["mode"] == "custom" and saved_cons["items"] == {13454: 7, 3928: 1, 1710: 1}, saved_cons
    assert account(lua)["shopping"]["Tester"]["upgrades"] == saved_upg
    assert lua_to_py(lua.globals().shopping)["WoW Tools Forever: Consumables"] == [
        '"Greater Arcane Elixir";;7', '"Superior Healing Potion";;', '"Greater Healing Potion";;'
    ], lua_to_py(lua.globals().shopping)

    # Search all uses the live custom quantities of both lists.
    open_ah(lua)
    click(w.buy)
    assert lua_to_py(lua.globals().searches) == [
        ["Staff of Waiting", "Old Boots", "Greater Arcane Elixir x7", "Superior Healing Potion", "Greater Healing Potion"]
    ], lua_to_py(lua.globals().searches)
    close_ah(lua)

    # Both lists are changed: "Reset list" asks which one, and only that one goes back.
    assert tooltip_of(lua, w.resetShop)[1:3] == ["AH upgrades", "Consumables"]
    click(w.resetShop)
    lua.globals().pickMenu("AH upgrades")
    shopping = account(lua)["shopping"]["Tester"]
    assert shopping["upgrades"]["mode"] == "auto" and shopping["upgrades"]["updated"] > saved_upg["updated"], shopping
    assert "items" not in shopping["upgrades"] and shopping["consumables"] == saved_cons and w.resetShop.shown

    # Crafting is not editable: shopping checkboxes stay hidden, no reset.
    click(w.tabs[CRAFTING])
    assert not row_of(lua, "Peacebloom").shopCheck.shown and not w.resetShop.shown

    # App sends an OLDER shopConfig: addon keeps its newer local edits.
    older_ts = saved_cons["updated"] - 100
    load_addon(lua, data=editable_data(
        "e2", cons_cfg=f'shopConfig = {{ mode = "custom", updated = {older_ts}, items = {{ [3928] = 2 }} }},'
    ))
    lua.execute("advance(2)")
    assert account(lua)["shopping"]["Tester"]["consumables"]["items"] == {13454: 7, 3928: 1, 1710: 1}

    # App sends a NEWER shopConfig: addon adopts app's shopping list and updates Auctionator.
    newer_ts = saved_cons["updated"] + 50
    load_addon(lua, data=editable_data(
        "e3", cons_cfg=f'shopConfig = {{ mode = "custom", updated = {newer_ts}, items = {{ [3928] = 15 }} }},'
    ))
    lua.execute("advance(2)")
    adopted = account(lua)["shopping"]["Tester"]["consumables"]
    assert adopted["mode"] == "custom" and adopted["updated"] == newer_ts and adopted["items"] == {3928: 15}, adopted
    assert lua_to_py(lua.globals().shopping)["WoW Tools Forever: Consumables"] == [
        '"Superior Healing Potion";;15'
    ], lua_to_py(lua.globals().shopping)

    # Reset button in-game switches back to auto with a newer timestamp (so App picks up the reset).
    slash(lua, "show")
    w = window(lua)
    click(w.tabs[SHOPPING])
    assert w.resetShop.shown
    click(w.resetShop)
    reset_cons = account(lua)["shopping"]["Tester"]["consumables"]
    assert reset_cons["mode"] == "auto" and reset_cons["updated"] > newer_ts, reset_cons
    assert not w.resetShop.shown
    assert lua_to_py(lua.globals().shopping)["WoW Tools Forever: Consumables"] == [
        '"Greater Arcane Elixir";;', '"Superior Healing Potion";;'
    ], lua_to_py(lua.globals().shopping)
    print("ok test_shopping_list_editing_and_sync")


def test_edits_keep_the_place():
    """An edit moves the row to or from the top; the rows the player looks at stay under the mouse."""
    rows = "".join(f'{{ id = {5000 + i}, name = "Filler {i}", price = {i + 1} }}, ' for i in range(40))
    data = f"""{{ hash = "p", chars = {{ Tester = {{ lists = {{ {{ key = "consumables", title = "Consumables", sections = {{
        {{ title = "Potions", rows = {{ {rows} }} }} }} }} }} }} }} }}"""
    lua = new_runtime()
    load_addon(lua, data=data)
    slash(lua, "show")
    w = window(lua)
    w.slider.SetValue(w.slider, 10)
    before = [r[1] for r in visible(lua)]
    click(w.rows[4].shopCheck)
    after = [r[1] for r in visible(lua)]
    assert after[:3] == before[:3] and after[3:15] == before[4:16], (before, after)
    # The first row on the screen is the one that goes.
    click(w.rows[1].shopCheck)
    assert [r[1] for r in visible(lua)][:14] == after[1:15]
    # A quantity does not move anything.
    w.slider.SetValue(w.slider, 1)
    before = visible(lua)
    click(w.rows[1].qtyPlus)
    assert visible(lua) == before and w.rows[1].count.text == "x2"
    print("ok test_edits_keep_the_place")


def test_unsynced_notice():
    """The notice is there from an edit until the next /reload, whatever mode the lists are in."""
    lua = new_runtime()
    load_addon(lua, data=editable_data())
    slash(lua, "show")
    assert not window(lua).syncNotice.shown
    # Several edits within a second push the stamp ahead of the clock.
    for _ in range(9):
        click(row_of(lua, "Greater Arcane Elixir").qtyPlus)
    w = window(lua)
    assert w.syncNotice.shown and account(lua)["shopping"]["Tester"]["consumables"]["updated"] > lua.eval("time()")
    for tab in (CRAFTING, PRICES):
        click(w.tabs[tab])
        assert w.syncNotice.shown, "it is about all lists, so it stays on every tab"
    assert w.syncNotice.scripts.OnClick is None, "text that reloads the UI has to say so: that is the sync button"
    assert lua.globals().reloaded is False
    click(w.sync)
    assert lua.globals().reloaded is True

    # After the /reload the edits are on disk: no notice, although the list is still the player's own.
    load_addon(lua, data=editable_data())
    slash(lua, "show")
    click(window(lua).tabs[SHOPPING])
    w = window(lua)
    assert not w.syncNotice.shown and w.resetShop.shown

    # A reset has to reach the app too.
    click(w.resetShop)
    assert w.syncNotice.shown and not w.resetShop.shown
    load_addon(lua, data=editable_data())
    slash(lua, "show")
    assert not window(lua).syncNotice.shown and not window(lua).resetShop.shown

    # What the app sent is no edit, even with a stamp from the future.
    future = lua.eval("time()") + 5000
    load_addon(lua, data=editable_data("e2", upg_cfg=f'shopConfig = {{ mode = "custom", updated = {future}, items = {{ [1003] = 1 }} }},'))
    slash(lua, "show")
    w = window(lua)
    assert not w.syncNotice.shown and w.resetShop.shown
    click(row_of(lua, "Old Boots").shopCheck)
    assert w.syncNotice.shown
    print("ok test_unsynced_notice")


def test_lists_filter_sync_notice_and_empty_actions():
    # 1. With app data: inline filterBox, shopping-only toggle, and filterNoMatch empty state.
    lua = new_runtime()
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    assert w.filterBox.shown and w.shopOnlyBtn.shown
    assert not w.emptySyncBtn.shown and not w.emptyHistoryBtn.shown
    assert not w.syncNotice.shown

    all_rows = visible(lua)
    assert any(r[0] == "item" and "Hat of Testing" in r[1] for r in all_rows), all_rows
    assert any(r[0] == "item" and "Old Boots" in r[1] for r in all_rows), all_rows

    # Type into filterBox: narrows to matching row + its section header only.
    w.filterBox.SetText(w.filterBox, "Boots")
    if w.filterBox.scripts.OnTextChanged:
        w.filterBox.scripts.OnTextChanged(w.filterBox, True)
    filtered = visible(lua)
    items = [r for r in filtered if r[0] == "item"]
    assert len(items) == 1 and "Old Boots" in items[0][1], filtered
    assert w.empty.text == ""

    # Non-matching query displays filterNoMatch empty state.
    w.filterBox.SetText(w.filterBox, "NoSuchItemXYZ")
    if w.filterBox.scripts.OnTextChanged:
        w.filterBox.scripts.OnTextChanged(w.filterBox, True)
    assert visible(lua) == []
    assert "No items match" in w.empty.text, w.empty.text

    # Clear filter and enable Shopping only toggle.
    w.filterBox.SetText(w.filterBox, "")
    if w.filterBox.scripts.OnTextChanged:
        w.filterBox.scripts.OnTextChanged(w.filterBox, True)
    click(w.shopOnlyBtn)
    shop_items = [r for r in visible(lua) if r[0] == "item"]
    assert len(shop_items) >= 1 and all(line.shopBar.shown for line in lua_to_py_list(w.rows) if line.shown and not line.head.shown), shop_items
    assert not any("Old Boots" in r[1] for r in shop_items), shop_items

    # The toggle is remembered per tab, also over a /reload.
    click(w.tabs[CRAFTING])
    assert any("Filler" in r[1] for r in visible(lua))
    load_addon(lua, data=app_data())
    slash(lua, "show")
    w = window(lua)
    click(w.tabs[SHOPPING])
    assert account(lua)["ui"]["shopOnly"] == {"shopping": True} and "Old Boots" not in str(visible(lua))
    click(w.shopOnlyBtn)
    assert "Old Boots" in str(visible(lua)) and w.count.text == "3 items, 2 on the shopping list"
    # Nothing on the list: the empty view says how to see the candidates.
    click(row_of(lua, "Hat of Testing").shopCheck)
    click(row_of(lua, "Staff of Waiting").shopCheck)
    click(w.shopOnlyBtn)
    assert visible(lua) == [] and "Turn off" in w.empty.text and w.shopOnlyBtn.shown

    # A slot's gain keeps its slot when the row moves to the shopping list.
    lua_edit = new_runtime()
    load_addon(lua_edit, data="""{
      version = 1, generated = 1763500000, hash = "ed1", scanDate = "2026-11-18",
      chars = { Tester = { lists = {
        { key = "upgrades", title = "AH upgrades", note = "Budget", editable = true, sections = {
          { title = "Head", rows = {
            { id = 1001, name = "Sent Hat Name", q = 3, price = 40000, shop = true },
            { id = 1003, name = "Old Boots", q = 2, info = "+1.0", price = 15000 },
          } },
        } },
      } } },
    }""")
    slash(lua_edit, "show")
    we = window(lua_edit)
    click(row_of(lua_edit, "Old Boots").shopCheck)
    assert ("item", "Old Boots", "Head +1.0", "1g 50s 0c") in visible(lua_edit), visible(lua_edit)
    assert we.resetShop.shown

    # 2. Without app data: empty-state action buttons are shown and Open Price History works.
    lua_empty = new_runtime()
    load_addon(lua_empty, data="nil")
    slash(lua_empty, "show")
    w0 = window(lua_empty)
    assert w0.emptySyncBtn.shown and w0.emptyHistoryBtn.shown
    assert not w0.filterBox.shown and not w0.shopOnlyBtn.shown
    click(w0.emptyHistoryBtn)
    assert w0.tabs[PRICES].bar.shown and not w0.emptySyncBtn.shown and not w0.emptyHistoryBtn.shown
    print("ok test_lists_filter_sync_notice_and_empty_actions")


def test_lua51_syntax():
    """The game runs Lua 5.1: it has neither the operators of 5.4 nor its room for upvalues (60 per function)."""
    loadstring = Lua51Runtime().globals().loadstring
    assert isinstance(loadstring("return 7 // 2"), tuple), "the check must reject newer syntax"
    for name in os.listdir(ROOT):
        if name.endswith(".lua"):
            chunk = loadstring(read(name), "@" + name)
            assert not isinstance(chunk, tuple), chunk
    print("ok test_lua51_syntax")


def test_toc():
    fields, files = toc()
    assert fields["Interface"] == "16001" and re.fullmatch(r"\d+\.\d+\.\d+", fields["Version"]), fields
    # The data files come first, the texts before the code, and the window after the export.
    order = ["AppRequest.lua", "AppData.lua", "SyncHistory.lua", "Locales.lua", f"{NAME}.lua", "Lists.lua", "History.lua", "Minimap.lua"]
    assert [f for f in files if f in order] == order and "WoWToolsForever_Account" in fields["SavedVariables"], files
    for name in files:
        assert os.path.isfile(os.path.join(ROOT, name)), f"{name} is listed in the .toc but missing"
    for name in os.listdir(ROOT):
        if name.endswith((".lua", ".xml")):
            assert name in files, f"{name} is not listed in the .toc"
    print("ok test_toc")


if __name__ == "__main__":
    test_snapshot()
    test_physical_and_pet_stats()
    test_stats_in_an_instance()
    test_combat_and_bank()
    test_refresh_reads_what_changed()
    test_unchanged_items_are_not_read_again()
    test_refresh_reads_one_section_per_frame()
    test_long_lists_take_several_frames()
    test_performance_log()
    test_partial_refreshes_equal_a_full_snapshot()
    test_reputation_leaves_the_panel_alone()
    test_payouts()
    test_recipes_and_vendor()
    test_item_export()
    test_app_requests()
    test_lists_window()
    test_slash_toggles_the_window()
    test_saved_tab_of_older_versions()
    test_title_bar()
    test_settings_panel()
    test_lists_window_resize()
    test_lists_search()
    test_lists_filter_sync_notice_and_empty_actions()
    test_lists_open_with_the_auction_house()
    test_shopping_lists()
    test_shopping_list_editing_and_sync()
    test_edits_keep_the_place()
    test_unsynced_notice()
    test_tooltip_lines_and_vendor_hints()
    test_lists_without_or_with_bad_data()
    test_price_history()
    test_price_history_weeks()
    test_prices_open_with_the_item_viewed_last()
    test_price_history_categories()
    test_price_history_without_auctionator_or_lists()
    test_price_history_sync()
    test_lists_in_german()
    test_minimap_button()
    test_locales()
    test_enchants_export()
    test_capture()
    test_price_search_keeps_the_place()
    test_price_search_enter_opens_a_result()
    test_list_filter_ignores_case_of_umlauts()
    test_search_ignores_case_of_cyrillic()
    test_price_sort_uses_the_newest_price()
    test_arrow_keys_move_through_the_price_results()
    test_automatic_item_run_is_quiet_until_it_has_news()
    test_price_compared_with_the_average()
    test_lua51_syntax()
    test_toc()
