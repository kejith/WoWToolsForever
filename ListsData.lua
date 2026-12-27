-- WoW Tools Forever lists data & Auctionator sync helpers (loaded before ListsUI.lua and Lists.lua).
local _, ns = ...
local L = ns.L

local CALLER = "WoWToolsForever"            -- caller ID for Auctionator's API
local LIST_PREFIX = "WoW Tools Forever: "     -- Auctionator shopping lists this addon owns
local MAGNIFIER = "common-search-magnifyingglass"
local MAX_SEARCH = 60              -- items in one Auctionator search
local QUESTION_MARK = 134400       -- icon for items the client does not know

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------

local function say(key, ...)
    print("|cffffd100WoW Tools Forever:|r " .. L[key]:format(...))
end

local function unpackOk(ok, ...)
    if ok then return ... end
end

local function try(fn, ...)
    if type(fn) ~= "function" then return end
    return unpackOk(pcall(fn, ...))
end

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function num(v)
    if type(v) == "number" and not isSecret(v) then return v end
end

local function str(v)
    if type(v) == "string" and not isSecret(v) and v ~= "" then return v end
end

-- Lua 5.1 in the client lowers only ASCII; the accented Latin letters (U+00C0 to U+00DE, without the
-- multiplication sign) and the Cyrillic ones (U+0400 to U+042F) are lowered by hand.
local function lower(text)
    text = text:lower():gsub("\195([\128-\158])", function(byte)
        if byte ~= "\151" then return "\195" .. string.char(byte:byte() + 32) end
    end)
    return (text:gsub("\208([\128-\175])", function(byte)
        local b = byte:byte()
        if b < 144 then return "\209" .. string.char(b + 16) end
        if b < 160 then return "\208" .. string.char(b + 32) end
        return "\209" .. string.char(b - 32)
    end))
end

-- The account-wide SavedVariables; they exist once the addon has loaded.
local function settings()
    if type(WoWToolsForever_Account) ~= "table" then WoWToolsForever_Account = {} end
    local account = WoWToolsForever_Account
    if type(account.ui) ~= "table" then account.ui = {} end
    local ui = account.ui
    if ui.tips == nil then ui.tips = true end     -- lines in item tooltips
    if ui.lists == nil then ui.lists = true end   -- Auctionator shopping lists
    if ui.ah == nil then ui.ah = true end         -- open the window with the auction house
    if ui.minimap == nil then ui.minimap = true end -- show the minimap icon
    ui.autoOpen = nil -- up to 2.7.0 the settings panel wrote the switch for the auction house here, unread
    return ui
end

-- The data of the character that is logged in, and the whole file.
local function charData()
    local data = WoWToolsForever_AppData
    if type(data) ~= "table" or type(data.chars) ~= "table" then return nil, nil end
    local name = str(UnitName("player"))
    local own = name and data.chars[name]
    if type(own) ~= "table" then return nil, data end
    return own, data
end

local function listsOf(own)
    local out = {}
    if own and type(own.lists) == "table" then
        for _, list in ipairs(own.lists) do
            if type(list) == "table" and type(list.sections) == "table" and str(list.title) then
                out[#out + 1] = list
            end
        end
    end
    return out
end

local function rowsOf(section)
    local out = {}
    if type(section) == "table" and type(section.rows) == "table" then
        for _, row in ipairs(section.rows) do
            if type(row) == "table" and num(row.id) then out[#out + 1] = row end
        end
    end
    return out
end

local function coins(copper)
    copper = tonumber(copper) or 0
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    if type(GetMoneyString) == "function" then return sign .. GetMoneyString(copper, true) end
    return ("%s%dg %ds %dc"):format(sign, math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- Text from the app with its money placeholders turned into coins.
local function expand(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("{m:(%-?%d+)}", coins))
end

local function gameName(row)
    return str(try(C_Item and C_Item.GetItemNameByID, row.id))
end

-- The name as the game spells it, for searching and links. The app doubles "|" in the names it sends, so
-- a name cannot start an escape code when it is displayed.
local function plainName(row)
    local sent = type(row.name) == "string" and row.name:gsub("||", "|") or nil
    return gameName(row) or str(sent)
end

-- The name for display: the game's, else the one the app sent (escaped), else the item ID.
local function shownName(row)
    return gameName(row) or str(row.name) or tostring(row.id)
end

local function qualityColor(row)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[num(row.q) or 1]
    if color then return color.r, color.g, color.b, color.hex end
    return 1, 1, 1, "|cffffffff"
end

local function itemLink(row)
    local _, link = try(C_Item and C_Item.GetItemInfo, row.id)
    if str(link) then return link end
    local _, _, _, hex = qualityColor(row)
    return ("%s|Hitem:%d::::::::::::|h[%s]|h|r"):format(hex or "|cffffffff", row.id, plainName(row) or tostring(row.id))
end

local function quantity(row)
    local n = num(row.n)
    if n and n > 1 then return math.ceil(n) end
end

---------------------------------------------------------------------------------------------------
-- Configurable shopping lists (Consumables & AH upgrades), synced with AppData.lua & SavedVariables
---------------------------------------------------------------------------------------------------

local MAX_SHOP_QTY = 999

local function isEditableList(list)
    return type(list) == "table" and (list.key == "upgrades" or list.key == "consumables")
end

local function hasQtyList(list)
    return type(list) == "table" and list.key == "consumables"
end

local function playerName()
    return str(UnitName("player"))
end

local function shoppingStore(create)
    local name = playerName()
    if not name then return nil end
    if type(WoWToolsForever_Account) ~= "table" then
        if not create then return nil end
        WoWToolsForever_Account = {}
    end
    if type(WoWToolsForever_Account.shopping) ~= "table" then
        if not create then return nil end
        WoWToolsForever_Account.shopping = {}
    end
    local store = WoWToolsForever_Account.shopping
    if type(store[name]) ~= "table" then
        if not create then return nil end
        store[name] = {}
    end
    return store[name]
end

local function getSavedShop(listKey)
    local perChar = shoppingStore(false)
    local cfg = perChar and perChar[listKey]
    if type(cfg) == "table" then return cfg end
end

local function nextShopTimestamp(cfg)
    local now = num(try(time)) or 0
    local prev = (type(cfg) == "table" and num(cfg.updated)) or 0
    return math.max(now, prev + 1)
end

local function copyShopItems(src, allowQty)
    local out = {}
    if type(src) == "table" then
        for rawId, rawQty in pairs(src) do
            local id = tonumber(rawId)
            local qty = num(rawQty)
            if id and id > 0 and qty and qty > 0 then
                out[id] = allowQty and math.min(MAX_SHOP_QTY, math.max(1, math.floor(qty + 0.5))) or 1
            end
        end
    end
    return out
end

-- The `updated` stamps the app can already know, by list key: what the SavedVariables held when the game loaded
-- them (they were on disk then), or what came from the app itself. An edit gets a newer stamp and stays
-- unsynced until the next /reload writes it and this file starts over.
local knownStamps = {}

local function markShoppingSynced()
    knownStamps = {}
    for key, cfg in pairs(shoppingStore(false) or {}) do
        if type(cfg) == "table" then knownStamps[key] = num(cfg.updated) end
    end
end

local function hasUnsyncedShopping()
    for key, cfg in pairs(shoppingStore(false) or {}) do
        if type(cfg) == "table" and num(cfg.updated) ~= knownStamps[key] then return true end
    end
    return false
end

-- Merges app-sent shopConfig from AppData.lua into SavedVariables whenever the app's timestamp is newer.
local function reconcileShoppingConfigs()
    local own = charData()
    if not own then return end
    local changed = false
    for _, list in ipairs(listsOf(own)) do
        if isEditableList(list) and type(list.shopConfig) == "table" then
            local appCfg = list.shopConfig
            local appUpd = num(appCfg.updated) or 0
            local localCfg = getSavedShop(list.key)
            local localUpd = (localCfg and num(localCfg.updated)) or 0
            if appUpd > localUpd then
                local perChar = shoppingStore(true)
                if perChar then
                    local mode = appCfg.mode == "custom" and "custom" or "auto"
                    local nextCfg = { mode = mode, updated = appUpd }
                    if mode == "custom" then
                        nextCfg.items = copyShopItems(appCfg.items, hasQtyList(list))
                    end
                    perChar[list.key] = nextCfg
                    knownStamps[list.key] = appUpd
                    changed = true
                end
            end
        end
    end
    if changed then
        settings().synced = nil
    end
end

local function effectiveShop(list, row)
    if not row then return false, nil end
    if isEditableList(list) then
        local cfg = getSavedShop(list.key)
        if cfg and cfg.mode == "custom" then
            local q = type(cfg.items) == "table" and num(cfg.items[row.id]) or nil
            if q and q > 0 then
                local qty = hasQtyList(list) and math.min(MAX_SHOP_QTY, math.max(1, math.ceil(q))) or 1
                return true, qty > 1 and qty or nil
            end
            return false, nil
        end
    end
    return row.shop and true or false, quantity(row)
end

local function shopRowsFor(list)
    local rows = {}
    for _, section in ipairs(list and list.sections or {}) do
        for _, row in ipairs(rowsOf(section)) do
            local on, qty = effectiveShop(list, row)
            if on then
                if qty ~= quantity(row) then
                    rows[#rows + 1] = { id = row.id, name = row.name, q = row.q, n = qty, info = row.info, price = row.price, shop = true }
                else
                    rows[#rows + 1] = row
                end
            end
        end
    end
    return rows
end

local function shoppingRevision()
    local perChar = shoppingStore(false)
    if not perChar then return "" end
    local u = num(perChar.upgrades and perChar.upgrades.updated) or 0
    local c = num(perChar.consumables and perChar.consumables.updated) or 0
    if u == 0 and c == 0 then return "" end
    return tostring(u) .. ":" .. tostring(c)
end

local function ensureCustomShop(list)
    local perChar = shoppingStore(true)
    if not perChar then return nil end
    local cfg = perChar[list.key]
    if type(cfg) ~= "table" or cfg.mode ~= "custom" then
        local items = {}
        local allowQty = hasQtyList(list)
        for _, section in ipairs(list.sections) do
            for _, row in ipairs(rowsOf(section)) do
                if row.shop and num(row.id) then
                    items[row.id] = (allowQty and quantity(row)) or 1
                end
            end
        end
        cfg = { mode = "custom", items = items, updated = nextShopTimestamp(cfg) }
        perChar[list.key] = cfg
    elseif type(cfg.items) ~= "table" then
        cfg.items = {}
    end
    return cfg
end

local function qtyStep()
    if type(IsControlKeyDown) == "function" and try(IsControlKeyDown) then return 10 end
    if type(IsShiftKeyDown) == "function" and try(IsShiftKeyDown) then return 5 end
    return 1
end

---------------------------------------------------------------------------------------------------
-- Auction house: searching, and the shopping lists in Auctionator
---------------------------------------------------------------------------------------------------

local function ahOpen()
    return (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()) or false
end

local function auctionator()
    return type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1 or nil
end

-- Auctionator rejects terms with its own separators.
local function searchName(row)
    local name = plainName(row)
    if name and not name:find("[;^]") and not name:find('^".*"$') then return name end
end

-- The search terms of these rows, at most MAX_SEARCH, and how many there would be without the limit.
local function searchTerms(rows)
    local terms, seen, total = {}, {}, 0
    for _, row in ipairs(rows) do
        local name = searchName(row)
        if name and not seen[name] then
            seen[name] = true
            total = total + 1
            if total <= MAX_SEARCH then
                terms[total] = { searchString = name, isExact = true, quantity = quantity(row) }
            end
        end
    end
    return terms, total
end

-- Blizzard's own search bar takes one text.
local function blizzardSearch(name)
    local ah = AuctionHouseFrame
    if not (ah and ah.SetSearchText) then return false end
    local ok, shown = pcall(ah.SetSearchText, ah, name)
    if not (ok and shown) then return false end
    local bar = ah.SearchBar
    if bar and bar.StartSearch then pcall(bar.StartSearch, bar) end
    return true
end

-- Searches the items of these rows in the auction house: all at once in Auctionator's shopping tab,
-- a single one also without Auctionator.
local function searchRows(rows)
    if not ahOpen() then
        say("needAH")
        return false
    end
    local terms, total = searchTerms(rows)
    if #terms == 0 then return false end
    local api = auctionator()
    if api and api.MultiSearchAdvanced and AuctionatorTabs_Shopping then
        if pcall(api.MultiSearchAdvanced, CALLER, terms) then
            if total > #terms then say("searchCapped", #terms, total) end
            return true
        end
    end
    if #terms == 1 and blizzardSearch(terms[1].searchString) then return true end
    if #terms > 1 then say("needAuctionator") else say("searchFailed") end
    return false
end

local function listManager()
    local shopping = type(Auctionator) == "table" and Auctionator.Shopping
    local manager = type(shopping) == "table" and shopping.ListManager
    if type(manager) == "table" and manager.GetIndexForName and manager.Delete then return manager end
end

local function deleteShoppingList(name)
    local manager = listManager()
    if manager and try(manager.GetIndexForName, manager, name) then
        pcall(manager.Delete, manager, name)
    end
end

local function removeShoppingLists()
    local ui = settings()
    for name in pairs(type(ui.listNames) == "table" and ui.listNames or {}) do
        deleteShoppingList(name)
    end
    ui.listNames, ui.synced = nil, nil
end

-- Writes the rows marked `shop` into Auctionator shopping lists, one per list, once per data file,
-- character and shopping-list revision. Lists that no longer have anything to buy are removed.
local function syncShoppingLists()
    local ui = settings()
    local own, data = charData()
    local api = auctionator()
    if not (ui.lists and own and api and api.CreateShoppingList and api.ConvertToSearchString and listManager()) then
        return
    end
    if ahOpen() then return end -- creating a list there starts a search; AUCTION_HOUSE_CLOSED tries again
    reconcileShoppingConfigs()
    local rev = shoppingRevision()
    local key = tostring(data.hash or data.generated) .. ":" .. tostring(UnitName("player")) .. (rev ~= "" and (":" .. rev) or "")
    if ui.synced == key then return end
    local made, count = {}, 0
    for _, list in ipairs(listsOf(own)) do
        local rows = shopRowsFor(list)
        local strings = {}
        for _, term in ipairs((searchTerms(rows))) do
            term.categoryKey = ""
            local text = try(api.ConvertToSearchString, CALLER, term)
            if str(text) then strings[#strings + 1] = text end
        end
        local name = LIST_PREFIX .. list.title
        if #strings > 0 and pcall(api.CreateShoppingList, CALLER, name, strings) then
            made[name] = true
            count = count + 1
        end
    end
    for name in pairs(type(ui.listNames) == "table" and ui.listNames or {}) do
        if not made[name] then deleteShoppingList(name) end
    end
    ui.listNames, ui.synced = made, key
    if count > 0 then say("listsSynced", count) end
end


ns._listsData = {
    MAGNIFIER = MAGNIFIER, QUESTION_MARK = QUESTION_MARK,
    say = say, try = try, num = num, str = str, lower = lower, settings = settings, charData = charData,
    listsOf = listsOf, rowsOf = rowsOf, coins = coins, expand = expand,
    shownName = shownName, qualityColor = qualityColor, itemLink = itemLink, quantity = quantity,
    MAX_SHOP_QTY = MAX_SHOP_QTY, isEditableList = isEditableList, hasQtyList = hasQtyList,
    shoppingStore = shoppingStore, getSavedShop = getSavedShop, nextShopTimestamp = nextShopTimestamp,
    reconcileShoppingConfigs = reconcileShoppingConfigs, effectiveShop = effectiveShop,
    shopRowsFor = shopRowsFor, ensureCustomShop = ensureCustomShop, qtyStep = qtyStep,
    markShoppingSynced = markShoppingSynced, hasUnsyncedShopping = hasUnsyncedShopping,
    ahOpen = ahOpen, searchName = searchName,
    searchRows = searchRows, removeShoppingLists = removeShoppingLists, syncShoppingLists = syncShoppingLists,
}
