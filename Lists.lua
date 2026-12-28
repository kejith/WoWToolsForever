-- WoW Tools Forever lists: shows what the desktop app computed (AH upgrades, writs, trade crates, recipes, consumables)
-- inside the game. Addons cannot read files, so the app writes the data as Lua into AppData.lua in this
-- folder and the client loads it on the next /reload. This file only displays it:
--
--   WoWToolsForever_AppData = { version, generated, hash, locale, scanDate, chars = { [<first name>] = {
--       lists  = { { key, title, note, sections = { { title, note, rows = { row, ... } } } } },
--       tips   = { [itemID] = { line, ... } },    lines added to the item's tooltip
--       vendor = { [itemID] = line },             printed when a merchant sells the item
--   } } }
--   row = { id, name, q (quality), n (count), info, price (copper), shop (on the shopping list), sub (indented) }
--
-- Money inside a text is written {m:<copper>} and becomes coins here. Rows marked `shop` also go into
-- Auctionator shopping lists called "WoW Tools Forever: <list title>". Nothing here touches the export in WoWToolsForever.lua.
--
-- The window has three tabs. Shopping holds the lists the player can edit (upgrades, consumables), each with
-- what is on its shopping list first and the other candidates below; Crafting holds every other list, also
-- one this version does not know; Prices is the price history of History.lua.


local _, ns = ...
local L = ns.L
local D = ns._listsData
local U = ns.util

local TITLE_H, TABS_H, NOTE_H = 36, 30, 26
local TOP, BOTTOM = TITLE_H + TABS_H + NOTE_H, 38
local PAD, ROW_PAD = 10, 4
local BODY_TOP, BODY_BOTTOM = TOP + 6, BOTTOM + 6
local COLS_H = 20 -- the column headers above the rows
local ROW_HEIGHT, ICON_SIZE, SUB_ICON_SIZE, INDENT = 24, 18, 16, 26
local PRICE_WIDTH, COUNT_WIDTH, AMOUNT_WIDTH, ACTION_WIDTH = 104, 38, 66, 22
local INFO_MIN, INFO_MAX = 150, 520
local ROW_INSET = 4 + 16 -- a row's distance to the left and the right edge of the body
local WIDTH = 860
local HEIGHT = BODY_TOP + ROW_PAD * 2 + COLS_H + 16 * ROW_HEIGHT + BODY_BOTTOM -- default size: 16 rows
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 740, 420, 1600, 1200
-- The room of the price history: it has no strip below the tabs, so it starts right under them.
local CONTENT = { left = PAD, top = -(TITLE_H + TABS_H + 7), right = -PAD, bottom = BODY_BOTTOM }
local TAB_MIN, TAB_MAX, TAB_GAP = 64, 168, 2
local LOGO = "Interface\\AddOns\\WoWToolsForever\\Media\\Icon"
local MAGNIFIER = D.MAGNIFIER
local GEAR_ATLAS, GEAR_TEX = "questlog-icon-setting", "Interface\\Buttons\\UI-OptionsButton"
local CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"
local SYNC_DELAY = 5
local VENDOR_QUIET = 300
local OLD_DATA = 86400 -- seconds until the age of the data gets the warning color
local WARN = { 1, 0.78, 0.25 }

local say, try, num, str, settings, charData = D.say, D.try, D.num, D.str, D.settings, D.charData
local lower = D.lower
local listsOf, rowsOf, coins, expand = D.listsOf, D.rowsOf, D.coins, D.expand
local shownName, qualityColor, itemLink, quantity = D.shownName, D.qualityColor, D.itemLink, D.quantity
local MAX_SHOP_QTY, isEditableList, hasQtyList = D.MAX_SHOP_QTY, D.isEditableList, D.hasQtyList
local shoppingStore, getSavedShop, nextShopTimestamp = D.shoppingStore, D.getSavedShop, D.nextShopTimestamp
local markShoppingSynced, hasUnsyncedShopping = D.markShoppingSynced, D.hasUnsyncedShopping
local reconcileShoppingConfigs, effectiveShop, shopRowsFor = D.reconcileShoppingConfigs, D.effectiveShop, D.shopRowsFor
local ensureCustomShop, qtyStep, searchRows = D.ensureCustomShop, D.qtyStep, D.searchRows
local ahOpen, searchName = D.ahOpen, D.searchName
local removeShoppingLists, syncShoppingLists = D.removeShoppingLists, D.syncShoppingLists

local THEME, textWidth, colorTex, solid, frameBox = U.THEME, U.textWidth, U.colorTex, U.solid, U.frameBox
local divider, flatButton, fitButton, rowArt, itemIcon = U.divider, U.flatButton, U.fitButton, U.rowArt, U.itemIcon
local setIcon, hideIcon, modernSlider, updateThumb, playTabSound = U.setIcon, U.hideIcon, U.modernSlider, U.updateThumb, U.playTabSound

---------------------------------------------------------------------------------------------------
-- Window: modern dark stone panel with top underline tabs, inset rows and the price history
---------------------------------------------------------------------------------------------------

local SHOPPING, CRAFTING, PRICES = "shopping", "crafting", "prices" -- settings().tab

local frame
-- What the rows show: {list = list} is the header of a list, {header = section, list, rows} the header of one
-- of its sections, {row = row, list} an item. An item of the shopping list also has its `section`, because
-- it is not shown below that one, and `info`, its text with the slot.
local entries = {}
local offset = 0        -- index of the first visible entry, minus one
local currentTab        -- the tab on screen
local shownLists = {}   -- its lists
local autoOpened = false
local visibleRows = 16  -- rows that fit the window's height
local filterText = ""   -- live search query for the current tab

local function tabOf(list)
    return isEditableList(list) and SHOPPING or CRAFTING
end

local function listsOfTab(key)
    local out = {}
    for _, list in ipairs(listsOf((charData()))) do
        if tabOf(list) == key then out[#out + 1] = list end
    end
    return out
end

-- The tab to open. Up to 2.7.0 every list was a tab of its own and its key was saved, or "history".
local function savedTab()
    local tab = settings().tab
    if tab == SHOPPING or tab == CRAFTING or tab == PRICES then return tab end
    if tab == "history" then return PRICES end
    if str(tab) then return tabOf({ key = tab }) end
    return SHOPPING
end

-- The "Shopping only" toggle, remembered per tab.
local function shopOnly()
    local saved = settings().shopOnly
    return type(saved) == "table" and saved[currentTab] == true
end

local function maxOffset()
    return math.max(0, #entries - visibleRows)
end

local function size()
    local w, h = num(try(frame.GetWidth, frame)), num(try(frame.GetHeight, frame))
    return w or WIDTH, h or HEIGHT
end

-- The rows of a list that are on its shopping list, each item once, and which item IDs those are.
local function shoppingRows(list)
    local out, ids = {}, {}
    for _, section in ipairs(list.sections) do
        for _, row in ipairs(rowsOf(section)) do
            if not ids[row.id] and effectiveShop(list, row) then
                ids[row.id] = true
                out[#out + 1] = { row = row, section = section }
            end
        end
    end
    return out, ids
end

local function rowsToBuy()
    local rows = {}
    for _, list in ipairs(shownLists) do
        for _, row in ipairs(shopRowsFor(list)) do rows[#rows + 1] = row end
    end
    return rows
end

-- A search button works only while the auction house is open; its tooltip gives the reason.
local function setSearchable(button, hasItems)
    button.reason = (not hasItems and L.nothingToBuy) or (not ahOpen() and L.ahClosedHint) or nil
    button:SetEnabled(button.reason == nil)
end

local function searchTooltip(button, title, hint, anchor)
    GameTooltip:SetOwner(button, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if button.reason then GameTooltip:AddLine(button.reason, WARN[1], WARN[2], WARN[3], true) end
    if hint then GameTooltip:AddLine(hint, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function hideTooltip(owner)
    if GameTooltip and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local ITEM_PARTS = { "name", "count", "info", "price", "stripe", "hl", "shopBar", "shopCheck", "qtyMinus", "qtyPlus",
                     "branchV", "branchH", "searchAH", "historyBtn" }
local HEAD_PARTS = { "headBg", "accent", "rule", "head", "note", "search" }

-- The header of a list (gold, with its note) or, a step below it, of one of its sections.
local function showHeader(line, entry)
    local section = entry.header
    local source = section or entry.list
    hideIcon(line.icon)
    for _, part in ipairs(ITEM_PARTS) do line[part]:Hide() end
    for _, part in ipairs(HEAD_PARTS) do line[part]:Show() end
    line.accent:SetShown(not section)
    colorTex(line.headBg, section and THEME.noteBar or THEME.card)
    local color = section and THEME.text or THEME.gold
    line.head:SetTextColor(color[1], color[2], color[3])
    line.head:ClearAllPoints()
    line.head:SetPoint("LEFT", line, "LEFT", section and 20 or 10, -1)
    line.head:SetText(str(source.title) or "")
    line.note:SetText(expand(source.note))
    local hasRows = #(section and entry.rows or shopRowsFor(entry.list)) > 0
    line.search:SetShown(hasRows)
    setSearchable(line.search, hasRows)
end

local function showItemRow(line, entry)
    local row, list = entry.row, entry.list
    local editable, canQty = isEditableList(list), hasQtyList(list)
    local r, g, b = qualityColor(row)
    local isShop, effQty = effectiveShop(list, row)
    local count = effQty or (not canQty and num(row.n) and row.n ~= 1 and row.n) or nil
    local showQtyControls = canQty and isShop
    for _, part in ipairs(HEAD_PARTS) do line[part]:Hide() end
    line.stripe:SetShown(entry.stripe)
    line.hl:Show()
    line.shopBar:SetShown(isShop)
    line.shopCheck:SetShown(editable)
    if editable then
        line.shopCheck:SetChecked(isShop)
    end
    local isSub = row.sub and true or false
    line.branchV:SetShown(isSub)
    line.branchH:SetShown(isSub)
    if isSub then
        local bx = editable and 26 or 12
        line.branchV:ClearAllPoints()
        line.branchV:SetPoint("TOPLEFT", line, "TOPLEFT", bx, 0)
        line.branchH:ClearAllPoints()
        line.branchH:SetPoint("LEFT", line, "LEFT", bx, 0)
    end
    local iconSize = isSub and SUB_ICON_SIZE or ICON_SIZE
    line.icon:SetSize(iconSize, iconSize)
    line.icon:ClearAllPoints()
    local iconLeft = isSub and (editable and 40 or INDENT) or (editable and 28 or 8)
    line.icon:SetPoint("LEFT", line, "LEFT", iconLeft, 0)
    setIcon(line.icon, num(try(C_Item and C_Item.GetItemIconByID, row.id)), num(row.q))
    line.name:SetText(shownName(row))
    line.name:SetTextColor(r, g, b)
    line.qtyMinus:SetShown(showQtyControls)
    line.qtyPlus:SetShown(showQtyControls)
    line.count:ClearAllPoints()
    line.name:ClearAllPoints()
    line.name:SetPoint("LEFT", line.icon, "RIGHT", 8, 0)
    if showQtyControls then
        line.count:SetPoint("RIGHT", line.qtyPlus, "LEFT", -2, 0)
        line.count:SetWidth(30)
        line.count:SetJustifyH("CENTER")
        line.count:SetText("x" .. tostring(effQty or 1))
        line.name:SetPoint("RIGHT", line.qtyMinus, "LEFT", -6, 0)
    else
        line.count:SetPoint("RIGHT", line.info, "LEFT", -8, 0)
        line.count:SetWidth(COUNT_WIDTH)
        line.count:SetJustifyH("RIGHT")
        line.count:SetText(count and ("x" .. count) or "")
        line.name:SetPoint("RIGHT", line.count, "LEFT", -6, 0)
    end
    line.info:SetText(entry.info or expand(row.info))
    line.price:SetText(num(row.price) and row.price > 0 and coins(row.price) or "")
    line.name:Show()
    line.count:Show()
    line.info:Show()
    line.price:Show()
    -- An item whose name is unknown, or one Auctionator cannot take, has nothing to search for.
    line.searchAH:SetShown(searchName(row) ~= nil)
    setSearchable(line.searchAH, true)
    line.historyBtn:SetShown(frame.history ~= nil)
end

local function refreshRows()
    if not frame then return end
    offset = math.max(0, math.min(offset, maxOffset()))
    for i = 1, #frame.rows do
        local line = frame.rows[i]
        local entry = i <= visibleRows and entries[offset + i] or nil
        line.entry = entry
        if not entry then
            line:Hide()
        else
            if entry.row then showItemRow(line, entry) else showHeader(line, entry) end
            line:Show()
        end
    end
    frame.cols:SetShown(#entries > 0)
    local slider = frame.slider
    slider.quiet = true
    slider:SetMinMaxValues(0, maxOffset())
    slider:SetValue(offset)
    slider.quiet = false
    slider:SetShown(maxOffset() > 0)
    updateThumb(slider, visibleRows, #entries)
end

local function scrollTo(value)
    offset = math.floor((tonumber(value) or 0) + 0.5)
    refreshRows()
end

-- "3 h" for the title bar.
local function ageText(seconds)
    if seconds < 3600 then return L.ageMinutes:format(math.max(1, math.floor(seconds / 60))) end
    if seconds < 2 * 86400 then return L.ageHours:format(math.floor(seconds / 3600)) end
    return L.ageDays:format(math.floor(seconds / 86400))
end

local function updateAge()
    local _, data = charData()
    local label = frame.age.label
    local generated = data and num(data.generated)
    local age = generated and math.max(0, (num(try(time)) or generated) - generated)
    frame.age.old = age ~= nil and age >= OLD_DATA
    label:SetText(age and L.dataAge:format(ageText(age)) or "")
    local color = frame.age.old and WARN or THEME.muted
    label:SetTextColor(color[1], color[2], color[3])
    frame.age:SetWidth(math.max(1, textWidth(label, label) or 90))
    frame.age:SetShown(age ~= nil)
end

-- The lists of the tab whose shopping list the player changed: what "Reset list" can take back.
local function customLists()
    local out = {}
    for _, list in ipairs(shownLists) do
        local cfg = isEditableList(list) and getSavedShop(list.key)
        if cfg and cfg.mode == "custom" then out[#out + 1] = list end
    end
    return out
end

local function updateFooter()
    if not frame then return end
    local inLists = currentTab ~= PRICES
    local items, buy, seen = 0, 0, {}
    for _, entry in ipairs(entries) do
        if entry.row then items = items + 1 end
    end
    local rows = rowsToBuy()
    for _, row in ipairs(rows) do
        if not seen[row.id] then
            seen[row.id] = true
            buy = buy + 1
        end
    end
    frame.buy:SetShown(inLists)
    setSearchable(frame.buy, #rows > 0)
    local canReset = inLists and #customLists() > 0
    frame.resetShop:SetShown(canReset)
    frame.count:SetText(L.entryCount:format(items, buy))
    frame.count:SetShown(inLists and #shownLists > 0)
    frame.count:ClearAllPoints()
    frame.count:SetPoint("LEFT", frame, "BOTTOMLEFT", 14, 19)
    frame.count:SetPoint("RIGHT", canReset and frame.resetShop or frame.buy, "LEFT", -10, 0)
    -- The Prices tab has no strip below the tabs, but room in the footer.
    frame.syncNotice:ClearAllPoints()
    if inLists then
        frame.syncNotice:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 3))
    else
        frame.syncNotice:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 9)
    end
    frame.syncNotice:SetShown(hasUnsyncedShopping())
    updateAge()
end

local function matchesFilter(list, row, info)
    if shopOnly() and not effectiveShop(list, row) then return false end
    if filterText == "" then return true end
    local q = lower(filterText)
    local nm = lower(shownName(row))
    if nm:find(q, 1, true) then return true end
    local inf = lower(info or expand(row.info))
    if inf:find(q, 1, true) then return true end
    if row.id and tostring(row.id) == q then return true end
    return false
end

-- A gain without its slot says little away from the slot's section: "+12.5" becomes "Head +12.5", the way
-- the app writes the rows of the best package.
local function shoppingInfo(list, item)
    local info = expand(item.row.info)
    if list.key == "upgrades" and info:find("^[+-]%d") and str(item.section.title) then
        return item.section.title .. " " .. info
    end
    return info
end

-- Appends the matching rows of a section below its header. `rows` is what the section holds.
local function addSection(list, section, rows)
    local matched = {}
    for _, row in ipairs(rows) do
        if matchesFilter(list, row) then matched[#matched + 1] = row end
    end
    if #matched == 0 then return end
    entries[#entries + 1] = { header = section, list = list, rows = rows }
    for n, row in ipairs(matched) do
        entries[#entries + 1] = { row = row, list = list, stripe = n % 2 == 0 }
    end
end

local function addList(list)
    entries[#entries + 1] = { list = list }
    local first = #entries
    local bought = {}
    if tabOf(list) == SHOPPING then
        local items
        items, bought = shoppingRows(list)
        for _, item in ipairs(items) do
            local info = shoppingInfo(list, item)
            if matchesFilter(list, item.row, info) then
                entries[#entries + 1] = { row = item.row, list = list, section = item.section, info = info,
                                          stripe = (#entries - first) % 2 == 1 }
            end
        end
    end
    for _, section in ipairs(list.sections) do
        local rows = {}
        for _, row in ipairs(rowsOf(section)) do
            if not bought[row.id] then rows[#rows + 1] = row end
        end
        addSection(list, section, rows)
    end
    if #entries == first then entries[first] = nil end -- nothing to show, no header either
end

local function updateEmptyText()
    local text = ""
    if #entries == 0 then
        if #listsOf((charData())) == 0 then
            text = L.noData:format(str(UnitName("player")) or "?")
        elseif #shownLists == 0 then
            text = L.noTabLists
        elseif filterText ~= "" then
            text = L.filterNoMatch
        elseif shopOnly() then
            text = L.shopOnlyEmpty
        else
            text = L.noTabLists
        end
    end
    frame.empty:SetText(text)
end

-- Builds the entries of the tab. After an edit `moved` is the ID of the item that changed its place: the rows
-- above it stay where they are on the screen and the next one moves up under the mouse.
local function rebuildEntries(moved)
    local old, top = entries, offset
    entries, offset = {}, 0
    for _, list in ipairs(shownLists) do addList(list) end
    if moved and top > 0 then
        local place = {}
        for i, entry in ipairs(entries) do place[entry.row or entry.header or entry.list] = i end
        for i = top + 1, #old do
            local entry = old[i]
            local at = place[entry.row or entry.header or entry.list]
            if at and not (entry.row and entry.row.id == moved) then
                offset = at - 1
                break
            end
        end
    end
    if frame then updateEmptyText() end
end

local function updateShopOnlyButton()
    if not (frame and frame.shopOnlyBtn) then return end
    local btn = frame.shopOnlyBtn
    if shopOnly() then
        btn.box:setBg(THEME.primary)
        btn.box:setBorder(THEME.gold)
        btn.label:SetTextColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    else
        btn.box:setBg(THEME.ghost)
        btn.box:setBorder(THEME.borderSubtle)
        btn.label:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
    end
end

-- The filter or the toggle changed: other entries, from the top.
local function refilter()
    rebuildEntries()
    updateFooter()
    refreshRows()
end

local function toggleShopOnly()
    local ui = settings()
    if type(ui.shopOnly) ~= "table" then ui.shopOnly = {} end
    ui.shopOnly[currentTab] = not shopOnly() or nil
    updateShopOnlyButton()
    refilter()
end

local function onShoppingEdited(moved)
    settings().synced = nil
    rebuildEntries(moved)
    updateFooter()
    refreshRows()
    pcall(syncShoppingLists)
end

local function toggleRowShop(list, row)
    if not (isEditableList(list) and row and num(row.id)) then return end
    local cfg = ensureCustomShop(list)
    if not cfg then return end
    if cfg.items[row.id] then
        cfg.items[row.id] = nil
    else
        cfg.items[row.id] = (hasQtyList(list) and quantity(row)) or 1
    end
    cfg.updated = nextShopTimestamp(cfg)
    onShoppingEdited(row.id)
end

local function adjustRowQty(list, row, delta)
    if not (hasQtyList(list) and row and num(row.id)) then return end
    local cfg = ensureCustomShop(list)
    if not cfg then return end
    local cur = num(cfg.items[row.id]) or 1
    cfg.items[row.id] = math.max(1, math.min(MAX_SHOP_QTY, cur + delta))
    cfg.updated = nextShopTimestamp(cfg)
    onShoppingEdited(0) -- nothing moves
end

local function resetListShop(list)
    if not isEditableList(list) then return end
    local perChar = shoppingStore(true)
    if not perChar then return end
    perChar[list.key] = { mode = "auto", updated = nextShopTimestamp(perChar[list.key]) }
    onShoppingEdited()
end

-- One changed list is reset at once; with two the player picks which.
local function resetClicked(button)
    local custom = customLists()
    if #custom > 1 and MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(button, function(_, root)
            for _, list in ipairs(custom) do
                root:CreateButton(list.title, function() resetListShop(list) end)
            end
        end)
    elseif custom[1] then
        resetListShop(custom[1])
    end
end

local function paintTab(tab)
    if tab.selected then
        colorTex(tab.bg, THEME.tabActive)
        tab.bg:Show()
        tab.bar:Show()
        tab.label:SetTextColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    elseif tab.hovered then
        colorTex(tab.bg, THEME.tabHover)
        tab.bg:Show()
        tab.bar:Hide()
        tab.label:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3])
    else
        tab.bg:Hide()
        tab.bar:Hide()
        tab.label:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
    end
end

local function clearFilter()
    filterText = ""
    frame.filterBox.quiet = true
    frame.filterBox:SetText("")
    frame.filterBox.quiet = false
    frame.filterPlaceholder:Show()
end

-- Switches to a tab. For the prices the list container hides and makes room for the panel of History.lua.
local function showTab(key)
    if key == PRICES and not frame.history then key = SHOPPING end
    if key ~= currentTab then clearFilter() end
    currentTab = key
    settings().tab = key
    local prices = key == PRICES
    shownLists = prices and {} or listsOfTab(key)
    for _, tab in ipairs(frame.tabs) do
        tab.selected = tab.key == key
        paintTab(tab)
    end
    rebuildEntries()
    frame.body:SetShown(not prices)
    frame.filterBox:SetShown(#shownLists > 0)
    frame.shopOnlyBtn:SetShown(#shownLists > 0)
    updateShopOnlyButton()
    frame.strip:SetShown(not prices)
    local noData = not prices and #listsOf((charData())) == 0
    frame.emptySyncBtn:SetShown(noData)
    frame.emptyHistoryBtn:SetShown(noData and frame.history ~= nil)
    updateFooter()
    refreshRows()
    if prices then
        ns.history.show()
    elseif ns.history then
        ns.history.hide()
    end
end

local function showItemHistory(row)
    if not frame.history then return end
    showTab(PRICES)
    ns.history.open(row.id)
end

-- Flat underline tabs along the top strip, sized to their label and bounded so they always fit one row.
local function layoutTabs()
    local shown = {}
    for _, tab in ipairs(frame.tabs) do
        if tab.key ~= PRICES or frame.history then shown[#shown + 1] = tab end
        tab:SetShown(tab.key ~= PRICES or frame.history ~= nil)
    end
    local avail = size() - 20 - TAB_GAP * (#shown - 1)
    local most = math.floor(math.max(TAB_MIN, math.min(TAB_MAX, avail / #shown)))
    frame.maxTabWidth = most
    local x = 10
    for _, tab in ipairs(shown) do
        local tw = math.floor(math.min(most, math.max(TAB_MIN, (textWidth(tab, tab.label) or 60) + 32)))
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -TITLE_H)
        tab:SetSize(tw, TABS_H)
        x = x + tw + TAB_GAP
    end
end

local function refreshWindow()
    if not frame then return end
    reconcileShoppingConfigs()
    showTab(savedTab())
end

local function rowEnter(line)
    local entry = line.entry
    local row = entry and entry.row
    if not row then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, row.id) then
        GameTooltip:SetText(shownName(row))
    end
    local info = entry.info or expand(row.info)
    if info ~= "" then GameTooltip:AddLine(info, 1, 1, 1, true) end
    -- An item of the shopping list stands apart from its section, so the tooltip has what that header says.
    local section = entry.section
    if section and str(section.title) then
        local note = expand(section.note)
        GameTooltip:AddLine(section.title .. (note ~= "" and (": " .. note) or ""), 0.76, 0.72, 0.66, true)
    end
    if effectiveShop(entry.list, row) then GameTooltip:AddLine(L.onShoppingList, 1, 0.82, 0, true) end
    GameTooltip:AddLine(L.rowHint, 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function rowClick(line, button)
    local entry = line.entry
    local row = entry and entry.row
    if not row then return end
    if button == "RightButton" then
        showItemHistory(row)
        return
    end
    if IsModifiedClick and IsModifiedClick() then
        -- Shift: link into the chat or into the auction house search, Ctrl: dressing room.
        if HandleModifiedItemClick then HandleModifiedItemClick(itemLink(row)) end
        return
    end
    searchRows({ row })
end

-- Compact ghost button on a header: searches every item of the section at once, or for a list those on its
-- shopping list.
local function buildSearchButton(line)
    local button = flatButton(line, "ghost", { icon = MAGNIFIER, iconSize = 11, font = "GameFontHighlightSmall" })
    button:SetText(L.search)
    button:SetSize(fitButton(button, 64, 40, 11), 18)
    button:SetPoint("RIGHT", line, "RIGHT", -6, -1)
    button:SetScript("OnClick", function()
        local entry = line.entry
        if entry then searchRows(entry.header and entry.rows or shopRowsFor(entry.list)) end
    end)
    button.onEnterExtra = function(self)
        local entry = line.entry
        searchTooltip(self, L.search, entry and entry.header and L.searchSectionHint or L.searchListHint)
    end
    button.onLeaveExtra = hideTooltip
    return button
end

-- The two icon buttons at the end of an item row: search it in the auction house, show its price history. They
-- have no label, so the name and the gain get the room; the tooltip says what they do.
local function buildRowButtons(line)
    local history = flatButton(line, "ghost")
    history:SetSize(ACTION_WIDTH, 18)
    history:SetPoint("RIGHT", line, "RIGHT", -6, 0)
    local bars = {}
    for i, height in ipairs({ 4, 7, 5, 10 }) do -- a small bar chart
        local bar = solid(history, "ARTWORK", THEME.count, 1)
        bar:SetSize(2, height)
        bar:SetPoint("BOTTOMLEFT", history, "BOTTOMLEFT", 2 + i * 3, 4)
        bars[i] = bar
    end
    history:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.row then showItemHistory(entry.row) end
    end)
    history.onEnterExtra = function(self)
        for _, bar in ipairs(bars) do colorTex(bar, THEME.gold) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.priceHistory)
        GameTooltip:AddLine(L.rowHistoryHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    history.onLeaveExtra = function(self)
        for _, bar in ipairs(bars) do colorTex(bar, THEME.count) end
        hideTooltip(self)
    end
    line.historyBtn = history

    local search = flatButton(line, "ghost", { icon = MAGNIFIER, iconSize = 11 })
    search:SetSize(ACTION_WIDTH, 18)
    search.icon:ClearAllPoints()
    search.icon:SetPoint("CENTER", search, "CENTER", 0, 0)
    search:SetPoint("RIGHT", history, "LEFT", -4, 0)
    search:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.row then searchRows({ entry.row }) end
    end)
    search.onEnterExtra = function(self) searchTooltip(self, L.searchAH, L.searchRowHint) end
    search.onLeaveExtra = hideTooltip
    line.searchAH = search
end

local function buildRow(parent, index)
    local line = CreateFrame("Button", nil, parent)
    line:SetHeight(ROW_HEIGHT)
    local y = -ROW_PAD - COLS_H - (index - 1) * ROW_HEIGHT
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, y)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, y)
    line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rowArt(line)

    -- Left gold indicator for items on the shopping list.
    line.shopBar = solid(line, "ARTWORK", THEME.gold, 2)
    line.shopBar:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -3)
    line.shopBar:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 3)
    line.shopBar:SetWidth(2)
    line.shopBar:Hide()

    -- Modern flat checkbox to toggle an item on/off the shopping list (editable lists only).
    local shopCheck = CreateFrame("CheckButton", nil, line)
    shopCheck:SetSize(14, 14)
    if shopCheck.SetHitRectInsets then shopCheck:SetHitRectInsets(-4, -4, -4, -4) end
    shopCheck:SetPoint("LEFT", line, "LEFT", 8, 0)
    shopCheck.box = frameBox(shopCheck, THEME.panel, THEME.border)
    local checkTex = shopCheck:CreateTexture(nil, "OVERLAY")
    checkTex:SetTexture(CHECK_TEX)
    checkTex:SetSize(16, 16)
    checkTex:SetPoint("CENTER", shopCheck, "CENTER", 0, 0)
    checkTex:SetVertexColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    shopCheck:SetCheckedTexture(checkTex)
    shopCheck:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.row then toggleRowShop(entry.list, entry.row) end
    end)
    shopCheck:SetScript("OnEnter", function(self)
        self.box:setBorder(THEME.borderHi)
        local entry = line.entry
        local isShop = entry and entry.row and effectiveShop(entry.list, entry.row) or false
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(isShop and L.onShoppingList or L.notOnShoppingList)
        GameTooltip:AddLine(isShop and L.shopCheckRemove or L.shopCheckAdd, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    shopCheck:SetScript("OnLeave", function(self)
        self.box:setBorder(THEME.border)
        hideTooltip(self)
    end)
    shopCheck:Hide()
    line.shopCheck = shopCheck

    -- Subtle L-shaped branch connecting sub-rows (reagents, crate bundles) to their parent item.
    line.branchV = solid(line, "ARTWORK", THEME.lineHi, 0)
    line.branchV:SetPoint("TOPLEFT", line, "TOPLEFT", 12, 0)
    line.branchV:SetSize(1, math.floor(ROW_HEIGHT / 2) + 1)
    line.branchV:Hide()
    line.branchH = solid(line, "ARTWORK", THEME.lineHi, 0)
    line.branchH:SetPoint("LEFT", line, "LEFT", 12, 0)
    line.branchH:SetSize(10, 1)
    line.branchH:Hide()

    line.icon = itemIcon(line, ICON_SIZE)
    line.icon:SetPoint("LEFT", line, "LEFT", 8, 0)

    buildRowButtons(line)
    line.price = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.price:SetPoint("RIGHT", line.searchAH, "LEFT", -10, 0)
    line.price:SetWidth(PRICE_WIDTH)
    line.price:SetJustifyH("RIGHT")

    line.info = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.info:SetPoint("RIGHT", line.price, "LEFT", -12, 0)
    line.info:SetWidth(INFO_MIN)
    line.info:SetJustifyH("LEFT")
    line.info:SetWordWrap(false)
    line.info:SetTextColor(0.76, 0.72, 0.66)

    -- Compact +/- quantity buttons for consumables on the shopping list.
    local qtyPlus = flatButton(line, "ghost", { font = "GameFontHighlightSmall" })
    qtyPlus:SetSize(16, 16)
    if qtyPlus.SetHitRectInsets then qtyPlus:SetHitRectInsets(-2, -2, -3, -3) end
    qtyPlus:SetPoint("RIGHT", line.info, "LEFT", -8, 0)
    qtyPlus:SetText("+")
    qtyPlus:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.row then adjustRowQty(entry.list, entry.row, qtyStep()) end
    end)
    qtyPlus.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.qtyHint, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
    qtyPlus.onLeaveExtra = hideTooltip
    qtyPlus:Hide()
    line.qtyPlus = qtyPlus

    line.count = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.count:SetPoint("RIGHT", line.info, "LEFT", -8, 0)
    line.count:SetWidth(COUNT_WIDTH)
    line.count:SetJustifyH("RIGHT")
    line.count:SetTextColor(THEME.count[1], THEME.count[2], THEME.count[3])

    local qtyMinus = flatButton(line, "ghost", { font = "GameFontHighlightSmall" })
    qtyMinus:SetSize(16, 16)
    if qtyMinus.SetHitRectInsets then qtyMinus:SetHitRectInsets(-2, -2, -3, -3) end
    qtyMinus:SetPoint("RIGHT", line.count, "LEFT", -2, 0)
    qtyMinus:SetText("-")
    qtyMinus:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.row then adjustRowQty(entry.list, entry.row, -qtyStep()) end
    end)
    qtyMinus.onEnterExtra = qtyPlus.onEnterExtra
    qtyMinus.onLeaveExtra = qtyPlus.onLeaveExtra
    qtyMinus:Hide()
    line.qtyMinus = qtyMinus

    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.name:SetPoint("LEFT", line.icon, "RIGHT", 8, 0)
    line.name:SetPoint("RIGHT", line.count, "LEFT", -6, 0)
    line.name:SetJustifyH("LEFT")
    line.name:SetWordWrap(false)

    -- Section header strip: elevated card surface, gold left accent, subtle bottom border and search button.
    line.headBg = solid(line, "BACKGROUND", THEME.card, -3)
    line.headBg:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -2)
    line.headBg:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, 0)
    line.accent = solid(line, "ARTWORK", THEME.goldSoft, 1)
    line.accent:SetPoint("TOPLEFT", line, "TOPLEFT", 0, -2)
    line.accent:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 0)
    line.accent:SetWidth(2)
    line.rule = solid(line, "ARTWORK", THEME.line, 1)
    line.rule:SetHeight(1)
    line.rule:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 0)
    line.rule:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, 0)

    line.search = buildSearchButton(line)
    line.head = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    line.head:SetPoint("LEFT", line, "LEFT", 10, -1)
    line.head:SetTextColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    line.note = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.note:SetPoint("LEFT", line.head, "RIGHT", 10, 0)
    line.note:SetPoint("RIGHT", line.search, "LEFT", -8, 0)
    line.note:SetJustifyH("LEFT")
    line.note:SetWordWrap(false)
    line.note:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])

    line:SetScript("OnEnter", rowEnter)
    line:SetScript("OnLeave", hideTooltip)
    line:SetScript("OnClick", rowClick)
    return line
end

-- What the numbers of the rows mean: headers over the columns, on the same anchors as in buildRow.
local function buildColumnHeaders(body)
    local cols = CreateFrame("Frame", nil, body)
    cols:SetHeight(COLS_H)
    cols:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -ROW_PAD)
    cols:SetPoint("TOPRIGHT", body, "TOPRIGHT", -16, -ROW_PAD)
    divider(cols, "BOTTOMLEFT", 0, 1, "BOTTOMRIGHT", 0, 1)
    local function column(text, justify)
        local label = cols:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetJustifyH(justify)
        label:SetWordWrap(false)
        label:SetText(text)
        label:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
        return label
    end
    cols.price = column(L.colPrice, "RIGHT")
    cols.price:SetWidth(PRICE_WIDTH)
    cols.info = column(L.colInfo, "LEFT")
    cols.info:SetPoint("RIGHT", cols.price, "LEFT", -12, 0)
    cols.amount = column(L.colAmount, "RIGHT")
    cols.amount:SetWidth(AMOUNT_WIDTH)
    cols.amount:SetPoint("RIGHT", cols.info, "LEFT", -8, 0)
    cols.item = column(L.colItem, "LEFT")
    cols.item:SetPoint("LEFT", cols, "LEFT", 8, 0)
    cols.item:SetPoint("RIGHT", cols.amount, "LEFT", -6, 0)
    return cols
end

local function place()
    local point = settings().point
    frame:ClearAllPoints()
    if type(point) == "table" and str(point[1]) and str(point[2]) and num(point[3]) and num(point[4]) then
        frame:SetPoint(point[1], UIParent, point[2], point[3], point[4])
    elseif AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 8, 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- Fits the content to the window's size: as many rows as there is room for, a wider info column, the
-- tabs, and the price history panel. Runs while the window is dragged larger or smaller.
local function layout()
    if not frame then return end
    local w, h = size()
    local bodyH = h - BODY_TOP - BODY_BOTTOM - COLS_H
    visibleRows = math.max(1, math.floor((bodyH - ROW_PAD * 2) / ROW_HEIGHT))
    for i = #frame.rows + 1, visibleRows do frame.rows[i] = buildRow(frame.body, i) end
    -- The name and the info share what the other columns leave: the buttons at the end, price, amount, and
    -- the check box and icon in front.
    local actions = 6 + ACTION_WIDTH + 4 + ACTION_WIDTH + 10
    local fixed = actions + PRICE_WIDTH + 12 + 8 + AMOUNT_WIDTH + 6 + 28 + ICON_SIZE + 8
    local free = w - 2 * PAD - ROW_INSET - fixed
    local info = math.floor(math.max(INFO_MIN, math.min(INFO_MAX, free * 0.5)))
    frame.nameWidth = free - info
    for _, line in ipairs(frame.rows) do line.info:SetWidth(info) end
    frame.cols.info:SetWidth(info)
    frame.cols.price:ClearAllPoints()
    frame.cols.price:SetPoint("RIGHT", frame.cols, "RIGHT", -actions, 0)
    frame.empty:SetWidth(w - 80)
    layoutTabs()
    if frame.history and ns.history.layout then
        ns.history.layout(w - CONTENT.left + CONTENT.right, h + CONTENT.top - CONTENT.bottom)
    end
    refreshRows()
end

local function clampSize(w, h)
    return math.floor(math.max(MIN_WIDTH, math.min(MAX_WIDTH, w)) + 0.5),
        math.floor(math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, h)) + 0.5)
end

-- Position and size go into the settings, so the window comes back as it was left.
local function savePlace()
    local point, _, relative, x, y = frame:GetPoint()
    if point then settings().point = { point, relative or point, x or 0, y or 0 } end
    local w, h = num(try(frame.GetWidth, frame)), num(try(frame.GetHeight, frame))
    if w and h then settings().size = { clampSize(w, h) } end
end

-- Crisp 6-dot triangular corner grip that lights up in gold on hover.
local function buildGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
    local dots = {}
    for _, pos in ipairs({ { 11, 3 }, { 7, 3 }, { 3, 3 }, { 11, 7 }, { 7, 7 }, { 11, 11 } }) do
        local dot = solid(grip, "ARTWORK", THEME.border, 1)
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMLEFT", grip, "BOTTOMLEFT", pos[1], pos[2])
        dots[#dots + 1] = dot
    end
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        -- Keep the top left corner where it is, whatever point the window is anchored by.
        local left, top = num(try(frame.GetLeft, frame)), num(try(frame.GetTop, frame))
        if left and top then
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
        frame.sizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        if not frame.sizing then return end
        frame.sizing = false
        frame:StopMovingOrSizing()
        savePlace()
        layout()
    end)
    -- Right-click: back to the default size.
    grip:SetScript("OnClick", function()
        frame:SetSize(WIDTH, HEIGHT)
        settings().size = nil
        layout()
    end)
    grip:SetScript("OnEnter", function(self)
        for _, dot in ipairs(dots) do colorTex(dot, THEME.gold) end
        if type(SetCursor) == "function" then pcall(SetCursor, "UI_RESIZE_CURSOR") end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.resizeHint, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        for _, dot in ipairs(dots) do colorTex(dot, THEME.border) end
        if type(SetCursor) == "function" then pcall(SetCursor, nil) end
        if GameTooltip and GameTooltip:IsOwned(grip) then GameTooltip:Hide() end
    end)
    grip:SetScript("OnHide", function()
        if frame.sizing then
            frame.sizing = false
            frame:StopMovingOrSizing()
        end
        for _, dot in ipairs(dots) do colorTex(dot, THEME.border) end
        if type(SetCursor) == "function" then pcall(SetCursor, nil) end
    end)
    return grip
end

local function buildTitleBar()
    local bar = solid(frame, "BACKGROUND", THEME.bar, -4)
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    bar:SetHeight(TITLE_H - 1)
    divider(frame, "TOPLEFT", 1, -TITLE_H, "TOPRIGHT", -1, -TITLE_H)

    local logo = itemIcon(frame, 20)
    logo:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -8)
    logo:SetTexture(LOGO)
    logo.border:SetVertexColor(THEME.borderHi[1], THEME.borderHi[2], THEME.borderHi[3])
    logo.border:Show()
    frame.logo = logo

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", logo, "RIGHT", 9, 0)
    title:SetText(L.windowTitle)
    title:SetTextColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    frame.title = title

    local close = CreateFrame("Button", nil, frame)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
    close.box = frameBox(close, THEME.ghost, THEME.borderSubtle)
    local xText = close:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    xText:SetPoint("CENTER", close, "CENTER", 0, 1)
    xText:SetText("\195\151")
    xText:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
    close:SetScript("OnEnter", function()
        close.box:setBg(THEME.closeHover)
        close.box:setBorder(THEME.primaryBorder)
        xText:SetTextColor(1, 1, 1)
    end)
    close:SetScript("OnLeave", function()
        close.box:setBg(THEME.ghost)
        close.box:setBorder(THEME.borderSubtle)
        xText:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
    end)
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.close = close

    -- The settings (also /wtf settings and a right-click on the minimap button).
    local gear = flatButton(frame, "ghost")
    gear:SetSize(24, 24)
    gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetSize(15, 16)
    gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
    if U.hasAtlas(GEAR_ATLAS) then gear.icon:SetAtlas(GEAR_ATLAS) else gear.icon:SetTexture(GEAR_TEX) end
    gear:SetScript("OnClick", function() ns.commands.settings() end)
    gear.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.settingsTitle)
        GameTooltip:AddLine(L.settingsHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    gear.onLeaveExtra = hideTooltip
    frame.gear = gear

    -- The one button of the window that reloads the UI, and it says so.
    local sync = flatButton(frame, "ghost", { font = "GameFontHighlightSmall" })
    sync:SetText(L.syncReloadBtn)
    sync:SetSize(math.max(110, (textWidth(sync, sync.label) or 100) + 20), 24)
    sync:SetPoint("RIGHT", gear, "LEFT", -6, 0)
    sync:SetScript("OnClick", function()
        if ns.sync then ns.sync() end
    end)
    sync.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.syncReloadBtn)
        GameTooltip:AddLine(L.syncHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    sync.onLeaveExtra = hideTooltip
    frame.sync = sync

    -- The age of the data in words; the tooltip has the times. Clicks go through to the window, to drag it.
    local age = CreateFrame("Frame", nil, frame)
    age:SetHeight(20)
    age:SetPoint("RIGHT", sync, "LEFT", -12, 0)
    age:EnableMouse(true)
    try(age.SetMouseClickEnabled, age, false)
    age.label = age:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    age.label:SetPoint("RIGHT", age, "RIGHT", 0, 0)
    age.label:SetWordWrap(false)
    age:SetScript("OnEnter", function(self)
        local _, data = charData()
        if not data then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L.windowSub:format(str(data.scanDate) or "?",
            num(data.generated) and date("%Y-%m-%d %H:%M", data.generated) or "?"))
        if self.old then GameTooltip:AddLine(L.dataOldHint, WARN[1], WARN[2], WARN[3], true) end
        GameTooltip:Show()
    end)
    age:SetScript("OnLeave", hideTooltip)
    age:Hide()
    frame.age = age
end

local function buildTopStrips()
    local tabBg = solid(frame, "BACKGROUND", THEME.tabs, -4)
    tabBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -TITLE_H - 1)
    tabBg:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -TITLE_H - 1)
    tabBg:SetHeight(TABS_H - 1)
    divider(frame, "TOPLEFT", 1, -(TITLE_H + TABS_H), "TOPRIGHT", -1, -(TITLE_H + TABS_H))

    local strip = CreateFrame("Frame", nil, frame)
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(TITLE_H + TABS_H + 1))
    strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -(TITLE_H + TABS_H + 1))
    strip:SetHeight(NOTE_H - 1)
    local stripBg = solid(strip, "BACKGROUND", THEME.noteBar, -4)
    stripBg:SetAllPoints()
    divider(strip, "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0)
    frame.strip = strip

    -- Compact inline filter box & "Shopping only" toggle on the left of the strip below the tabs.
    local filterBox = CreateFrame("EditBox", nil, strip)
    filterBox:SetSize(180, 18)
    filterBox:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -(TITLE_H + TABS_H + 4))
    filterBox:SetAutoFocus(false)
    filterBox:SetFontObject("GameFontHighlightSmall")
    if filterBox.SetTextInsets then filterBox:SetTextInsets(6, 6, 0, 0) end
    filterBox.box = frameBox(filterBox, THEME.panel, THEME.borderSubtle)
    local placeholder = filterBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    placeholder:SetPoint("LEFT", filterBox, "LEFT", 6, 0)
    placeholder:SetText(L.filterPlaceholder)
    placeholder:SetTextColor(THEME.dim[1], THEME.dim[2], THEME.dim[3])
    frame.filterPlaceholder = placeholder
    filterBox:SetScript("OnTextChanged", function(self)
        local txt = str(self:GetText()) or ""
        placeholder:SetShown(txt == "")
        if self.quiet then return end
        filterText = txt:match("^%s*(.-)%s*$") or ""
        refilter()
    end)
    filterBox:SetScript("OnEscapePressed", function(self)
        if (str(self:GetText()) or "") ~= "" then
            self:SetText("")
        end
        self:ClearFocus()
    end)
    filterBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    filterBox:SetScript("OnEditFocusGained", function(self) self.box:setBorder(THEME.borderHi) end)
    filterBox:SetScript("OnEditFocusLost", function(self) self.box:setBorder(THEME.borderSubtle) end)
    filterBox:Hide()
    frame.filterBox = filterBox

    local shopOnlyBtn = flatButton(strip, "ghost", { font = "GameFontHighlightSmall" })
    shopOnlyBtn:SetText(L.shopOnlyLabel)
    shopOnlyBtn:SetSize(math.max(88, (textWidth(shopOnlyBtn, shopOnlyBtn.label) or 74) + 16), 18)
    shopOnlyBtn:SetPoint("LEFT", filterBox, "RIGHT", 6, 0)
    shopOnlyBtn:SetScript("OnClick", toggleShopOnly)
    shopOnlyBtn.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.shopOnlyLabel)
        GameTooltip:AddLine(L.shopOnlyHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    shopOnlyBtn.onLeaveExtra = function(self)
        updateShopOnlyButton() -- the button has painted itself as if it were off
        hideTooltip(self)
    end
    shopOnlyBtn:Hide()
    frame.shopOnlyBtn = shopOnlyBtn

    -- Amber notice while the shopping lists hold changes the app cannot know yet (hasUnsyncedShopping).
    local syncNotice = CreateFrame("Frame", nil, frame)
    syncNotice:SetHeight(20)
    syncNotice:EnableMouse(true)
    try(syncNotice.SetMouseClickEnabled, syncNotice, false)
    syncNotice.label = syncNotice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    syncNotice.label:SetPoint("RIGHT", syncNotice, "RIGHT", 0, 0)
    syncNotice.label:SetText(L.syncPending)
    syncNotice.label:SetTextColor(WARN[1], WARN[2], WARN[3])
    syncNotice:SetWidth(math.max(80, textWidth(syncNotice.label, syncNotice.label) or 140))
    syncNotice:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.syncPending, 1, 0.82, 0)
        GameTooltip:AddLine(L.syncPendingHint, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    syncNotice:SetScript("OnLeave", hideTooltip)
    syncNotice:Hide()
    frame.syncNotice = syncNotice
end

local function buildBottomBar()
    local foot = solid(frame, "BACKGROUND", THEME.bar, -4)
    foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(BOTTOM - 1)
    divider(frame, "BOTTOMLEFT", 1, BOTTOM, "BOTTOMRIGHT", -1, BOTTOM)

    -- How many items the tab shows and how many are to buy.
    frame.count = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.count:SetJustifyH("LEFT")
    frame.count:SetWordWrap(false)
    frame.count:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])

    -- Primary action: crimson button with bronze-gold edge matching the desktop app.
    frame.buy = flatButton(frame, "primary", { font = "GameFontNormal" })
    frame.buy:SetText(L.searchAll)
    frame.buy:SetSize(math.max(140, (textWidth(frame.buy, frame.buy.label) or 150) + 32), 24)
    frame.buy:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 7) -- room for the corner grip
    frame.buy:SetScript("OnClick", function() searchRows(rowsToBuy()) end)
    frame.buy.onEnterExtra = function(self) searchTooltip(self, L.searchAll, L.searchAllHint, "ANCHOR_TOP") end
    frame.buy.onLeaveExtra = hideTooltip

    -- Secondary footer action: reset a customized shopping list back to automatic recommendations.
    local resetBtn = flatButton(frame, "ghost", { font = "GameFontHighlightSmall" })
    resetBtn:SetText(L.resetShopping)
    resetBtn:SetSize(math.max(92, (textWidth(resetBtn, resetBtn.label) or 80) + 22), 24)
    resetBtn:SetPoint("RIGHT", frame.buy, "LEFT", -8, 0)
    resetBtn:SetScript("OnClick", resetClicked)
    resetBtn.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.resetShopping)
        for _, list in ipairs(customLists()) do GameTooltip:AddLine(list.title, 1, 0.82, 0) end
        GameTooltip:AddLine(L.resetShoppingHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    resetBtn.onLeaveExtra = hideTooltip
    resetBtn:Hide()
    frame.resetShop = resetBtn
end

local function newTab(key, text)
    local tab = CreateFrame("Button", nil, frame)
    tab.key = key
    tab.bg = solid(tab, "BACKGROUND", THEME.tabActive, -2)
    tab.bg:SetAllPoints()
    tab.bg:Hide()
    tab.bar = solid(tab, "OVERLAY", THEME.gold, 2)
    tab.bar:SetHeight(2)
    tab.bar:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    tab.bar:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    tab.bar:Hide()
    tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tab.label:SetPoint("LEFT", tab, "LEFT", 8, 0)
    tab.label:SetPoint("RIGHT", tab, "RIGHT", -8, 0)
    tab.label:SetJustifyH("CENTER")
    tab.label:SetWordWrap(false)
    try(tab.SetFontString, tab, tab.label)
    tab:SetText(text)
    tab:SetScript("OnEnter", function(self)
        self.hovered = true
        paintTab(self)
        -- What is behind the tab: the titles of its lists.
        local titles = {}
        for _, list in ipairs(listsOfTab(key)) do titles[#titles + 1] = list.title end
        if key == PRICES then titles[1] = L.priceHistory end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 0.82, 0)
        if #titles > 0 then GameTooltip:AddLine(table.concat(titles, ", "), 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function(self)
        self.hovered = false
        paintTab(self)
        hideTooltip(self)
    end)
    tab:SetScript("OnClick", function()
        playTabSound()
        showTab(key)
    end)
    return tab
end

local function buildWindow()
    frame = CreateFrame("Frame", "WoWToolsForeverListFrame", UIParent)
    local saved = settings().size
    if type(saved) == "table" and num(saved[1]) and num(saved[2]) then
        frame:SetSize(clampSize(saved[1], saved[2]))
    else
        frame:SetSize(WIDTH, HEIGHT)
    end
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_WIDTH, MIN_HEIGHT)
        frame:SetMaxResize(MAX_WIDTH, MAX_HEIGHT)
    end
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:RegisterForDrag("LeftButton")
    frame:Hide()
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "WoWToolsForeverListFrame") end -- Escape closes it

    -- Opaque dark stone canvas with a 1px bronze frame and 1px black outer shadow.
    frame.outer = frameBox(frame, nil, THEME.outerShadow, -1)
    frame.box = frameBox(frame, THEME.bg, THEME.border, 0)

    buildTitleBar()
    buildTopStrips()

    frame.tabs = { newTab(SHOPPING, L.tabShopping), newTab(CRAFTING, L.tabCrafting), newTab(PRICES, L.tabPrices) }

    -- Dark inset body that holds the list rows and the thin scrollbar.
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -BODY_TOP)
    body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, BODY_BOTTOM)
    body.box = frameBox(body, THEME.panel, THEME.borderSubtle)
    frame.body = body

    if ns.history then frame.history = ns.history.build(frame, CONTENT) end

    frame.rows = {}
    frame.cols = buildColumnHeaders(body)
    frame.empty = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.empty:SetPoint("CENTER", body, "CENTER", 0, 16)
    frame.empty:SetSpacing(4)
    frame.empty:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])

    -- Empty-state action buttons when AppData.lua has no lists for this character yet.
    local emptySyncBtn = flatButton(body, "primary", { font = "GameFontNormal" })
    emptySyncBtn:SetText(L.syncReloadBtn)
    emptySyncBtn:SetSize(math.max(130, (textWidth(emptySyncBtn, emptySyncBtn.label) or 100) + 26), 24)
    emptySyncBtn:SetPoint("TOPRIGHT", frame.empty, "BOTTOM", -6, -14)
    emptySyncBtn:SetScript("OnClick", function()
        if ns.sync then ns.sync() end
    end)
    emptySyncBtn:Hide()
    frame.emptySyncBtn = emptySyncBtn

    local emptyHistoryBtn = flatButton(body, "ghost", { font = "GameFontNormal" })
    emptyHistoryBtn:SetText(L.openPriceHistory)
    emptyHistoryBtn:SetSize(math.max(140, (textWidth(emptyHistoryBtn, emptyHistoryBtn.label) or 110) + 26), 24)
    emptyHistoryBtn:SetPoint("TOPLEFT", frame.empty, "BOTTOM", 6, -14)
    emptyHistoryBtn:SetScript("OnClick", function() showTab(PRICES) end)
    emptyHistoryBtn:Hide()
    frame.emptyHistoryBtn = emptyHistoryBtn

    frame.slider = modernSlider(body, 8, scrollTo)
    frame.slider:SetPoint("TOPRIGHT", body, "TOPRIGHT", -4, -ROW_PAD - COLS_H)
    frame.slider:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -4, ROW_PAD)

    buildBottomBar()

    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePlace()
    end)
    frame:SetScript("OnSizeChanged", function() layout() end)
    frame.grip = buildGrip()
    layout()
    frame:SetScript("OnMouseWheel", function(_, delta)
        if currentTab ~= PRICES then scrollTo(offset - (tonumber(delta) or 0) * 3) end
    end)
    frame:SetScript("OnHide", function() autoOpened = false end)
end

local function showWindow()
    if not frame then buildWindow() end
    place()
    refreshWindow()
    frame:Show()
end

local function toggleWindow()
    if frame and frame:IsShown() then frame:Hide() else showWindow() end
end

-- /wtf price [name, ID or link]: the window on the prices tab.
local function openHistory(what)
    if not ns.history then return end
    if not (frame and frame:IsShown()) then showWindow() end
    showTab(PRICES)
    ns.history.open(tonumber(what) or what)
end

---------------------------------------------------------------------------------------------------
-- Tooltips and merchants
---------------------------------------------------------------------------------------------------

local function addTipLines(tooltip, id)
    if not (id and settings().tips) then return end
    local own = charData()
    local lines = own and type(own.tips) == "table" and own.tips[id]
    if type(lines) ~= "table" then return end
    for _, text in ipairs(lines) do
        if type(text) == "string" then tooltip:AddLine(expand(text), 0.4, 0.78, 1, true) end
    end
end

local function hookTooltips()
    local function wanted(tooltip)
        return tooltip == GameTooltip or tooltip == ItemRefTooltip
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if wanted(tooltip) and type(data) == "table" then pcall(ns.perf.run, "tooltip", addTipLines, tooltip, num(data.id)) end
        end)
        return
    end
    -- Clients before the tooltip data API.
    for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tooltip and tooltip.HookScript then
            pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self)
                local _, link = try(self.GetItem, self)
                local id = str(link) and tonumber(link:match("item:(%d+)"))
                pcall(addTipLines, self, id)
            end)
        end
    end
end

-- At a merchant: a chat line for each item on sale the app has a note for (recipes worth learning).
local hinted = {}

local function merchantHints()
    local own = charData()
    local vendor = own and type(own.vendor) == "table" and own.vendor
    if not vendor then return end
    local now = GetTime()
    for index = 1, num(try(GetMerchantNumItems)) or 0 do
        local id = num(try(GetMerchantItemID, index))
        local text = id and vendor[id]
        if type(text) == "string" and (hinted[id] or -VENDOR_QUIET) + VENDOR_QUIET <= now then
            hinted[id] = now
            print("|cffffd100WoW Tools Forever:|r " .. itemLink({ id = id }) .. " " .. expand(text))
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------

-- What the game has loaded, for the app: it reads this from the SavedVariables after the next /reload.
local function markLoaded()
    local data = WoWToolsForever_AppData
    if type(WoWToolsForever_Account) ~= "table" then return end
    if type(data) == "table" and type(data.chars) == "table" then
        WoWToolsForever_Account.appData = { generated = num(data.generated), hash = str(data.hash), loaded = time() }
    else
        WoWToolsForever_Account.appData = nil
    end
end

-- Asks the client for the items of the lists, so names, links and icons are there when the window opens.
local function preloadItems()
    local request = C_Item and C_Item.RequestLoadItemDataByID
    if type(request) ~= "function" then return end
    for _, list in ipairs(listsOf((charData()))) do
        for _, section in ipairs(list.sections) do
            for _, row in ipairs(rowsOf(section)) do pcall(request, row.id) end
        end
    end
end

-- The search buttons follow the auction house. Its frame may open or close only after the event, so look
-- again a moment later.
local function refreshSearchButtons()
    if not (frame and frame:IsShown()) then return end
    updateFooter()
    refreshRows()
end

local function auctionHouseChanged()
    refreshSearchButtons()
    C_Timer.After(0.1, ns.perf.wrap("lists.buttons", refreshSearchButtons))
end

local events = CreateFrame("Frame")
local started, refreshQueued = false, false

for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
                         "MERCHANT_SHOW", "GET_ITEM_INFO_RECEIVED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        pcall(events.RegisterEvent, events, event)
    end
end

events:SetScript("OnEvent", ns.perf.events("lists", function(_, event)
    if event == "PLAYER_LOGIN" then
        pcall(markLoaded)
        pcall(markShoppingSynced)
        pcall(reconcileShoppingConfigs)
        pcall(hookTooltips)
        pcall(preloadItems)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not started then
            started = true
            C_Timer.After(SYNC_DELAY, function() pcall(ns.perf.run, "lists.sync", syncShoppingLists) end)
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        if settings().ah and #listsOf((charData())) > 0 and not (frame and frame:IsShown()) then
            showWindow()
            autoOpened = true
        end
        auctionHouseChanged()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if autoOpened and frame then frame:Hide() end
        auctionHouseChanged()
        pcall(syncShoppingLists)
    elseif event == "MERCHANT_SHOW" then
        pcall(merchantHints)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- Names and links arrive late; redraw once for a burst of them.
        if frame and frame:IsShown() and not refreshQueued then
            refreshQueued = true
            C_Timer.After(0.3, function()
                refreshQueued = false
                if frame:IsShown() then ns.perf.run("lists.rows", refreshRows) end
            end)
        end
    end
end))

---------------------------------------------------------------------------------------------------
-- Slash commands (dispatched by WoWToolsForever.lua) and the status line
---------------------------------------------------------------------------------------------------

local function switch(key, stateText, arg, changed)
    local ui = settings()
    arg = type(arg) == "string" and arg:lower() or arg
    if arg == "on" or arg == "off" then
        ui[key] = arg == "on"
        if changed then changed(ui[key]) end
    end
    say(stateText, ui[key] and L.on or L.off)
end

ns.commands = {
    show = toggleWindow,
    price = openHistory,
    tips = function(arg) switch("tips", "tipsState", arg) end,
    ah = function(arg) switch("ah", "ahState", arg) end,
    lists = function(arg)
        switch("lists", "listsState", arg, function(on)
            if on then
                settings().synced = nil
                syncShoppingLists()
            else
                removeShoppingLists()
            end
        end)
    end,
    minimap = function(arg)
        switch("minimap", "minimapState", arg, function(on)
            if ns.minimap then ns.minimap.setShown(on) end
        end)
    end,
}

function ns.listStatus()
    local own, data = charData()
    local lists = listsOf(own)
    if #lists == 0 then
        print(L.statusNoLists)
    else
        print(L.statusLists:format(#lists, num(data.generated) and date("%Y-%m-%d %H:%M", data.generated) or "?"))
    end
end

-- Blizzard Addon Compartment callbacks (ensures click access even if minimap icon is hidden)
function WoWToolsForever_OnAddonCompartmentClick(_, button)
    if ns.minimap then ns.minimap.click(button) end
end

function WoWToolsForever_OnAddonCompartmentEnter(_, menuButton)
    if not (GameTooltip and ns.minimap) then return end
    GameTooltip:SetOwner(menuButton or UIParent, "ANCHOR_LEFT")
    ns.minimap.tooltip(GameTooltip)
    GameTooltip:Show()
end

function WoWToolsForever_OnAddonCompartmentLeave()
    if GameTooltip then GameTooltip:Hide() end
end

-- Blizzard Settings panel exposing all WoWToolsForever toggles & Sync action in GUI
local blizzPanelBuilt = false
local settingsCategory
local function buildBlizzardSettings()
    if blizzPanelBuilt then return end
    blizzPanelBuilt = true
    local p = CreateFrame("Frame")
    p.name = "WoW Tools Forever"

    local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(L.windowTitle)

    local checks = {}
    local y = -48
    local function addToggle(labelText, getFn, setFn, hint)
        local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", 16, y)
        if cb.Text then cb.Text:SetText(labelText) end
        cb:SetScript("OnClick", function(self)
            setFn(self:GetChecked() and true or false)
        end)
        if hint then
            cb:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(labelText)
                GameTooltip:AddLine(hint, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", hideTooltip)
        end
        checks[#checks + 1] = { cb = cb, get = getFn }
        y = y - 28
    end

    addToggle(L.autoOpen, function() return settings().ah end, function(v) settings().ah = v end, L.autoOpenHint)
    addToggle(L.setListsLabel, function() return settings().lists ~= false end, function(v)
        if ns.commands and ns.commands.lists then ns.commands.lists(v and "on" or "off") end
    end)
    addToggle(L.setTipsLabel, function() return settings().tips ~= false end, function(v)
        if ns.commands and ns.commands.tips then ns.commands.tips(v and "on" or "off") end
    end)
    addToggle(L.setMinimapLabel, function() return settings().minimap ~= false end, function(v)
        if ns.commands and ns.commands.minimap then ns.commands.minimap(v and "on" or "off") end
    end)

    local openBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    openBtn:SetSize(180, 24)
    openBtn:SetPoint("TOPLEFT", 16, y - 8)
    openBtn:SetText(L.windowTitle)
    openBtn:SetScript("OnClick", function()
        if ns.commands and ns.commands.show then ns.commands.show() end
    end)

    local syncBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    syncBtn:SetSize(200, 24)
    syncBtn:SetPoint("LEFT", openBtn, "RIGHT", 10, 0)
    syncBtn:SetText(L.syncReloadBtn)
    syncBtn:SetScript("OnClick", function()
        if ns.sync then ns.sync() end
    end)

    p:SetScript("OnShow", function()
        for _, item in ipairs(checks) do
            if item.cb.SetChecked then item.cb:SetChecked(item.get() and true or false) end
        end
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, p, p.name)
        if ok and cat then
            settingsCategory = cat
            pcall(Settings.RegisterAddOnCategory, cat)
        end
    elseif InterfaceOptions_AddCategory then
        pcall(InterfaceOptions_AddCategory, p)
    end
end
pcall(buildBlizzardSettings)

-- The client does not let an addon open its settings window in combat.
ns.commands.settings = function()
    if InCombatLockdown and InCombatLockdown() then
        say("settingsCombat")
        return
    end
    local id = settingsCategory and (try(settingsCategory.GetID, settingsCategory) or settingsCategory.ID)
    if not (id and Settings.OpenToCategory and pcall(Settings.OpenToCategory, id)) then say("settingsFailed") end
end

ns.listsCapture = {
    isShown = function() return frame ~= nil and frame:IsShown() or false end,
    getTab = function() return settings().tab end,
    -- The tabs that have lists.
    tabKeys = function()
        local out = {}
        for _, key in ipairs({ SHOPPING, CRAFTING }) do
            if #listsOfTab(key) > 0 then out[#out + 1] = key end
        end
        return out
    end,
    showTab = function(key)
        showWindow()
        showTab(key)
        return frame
    end,
    showHistoryTab = function(item)
        showWindow()
        showTab(PRICES)
        if ns.history then
            if item then
                ns.history.open(item)
            elseif ns.history.pickSample then
                ns.history.pickSample()
            end
        end
        return frame
    end,
    restore = function(wasShown, prevTab)
        if prevTab then settings().tab = prevTab end
        if wasShown then
            showWindow()
        elseif frame then
            frame:Hide()
        end
    end,
}
