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
-- The window's last tab, the price history, lives in History.lua; this file switches to it.


local _, ns = ...
local L = ns.L
local D = ns._listsData
local U = ns.util

local TITLE_H, TABS_H, NOTE_H = 36, 30, 26
local TOP, BOTTOM = TITLE_H + TABS_H + NOTE_H, 38
local PAD, ROW_PAD = 10, 4
local BODY_TOP, BODY_BOTTOM = TOP + 6, BOTTOM + 6
local ROW_HEIGHT, ICON_SIZE, SUB_ICON_SIZE, INDENT = 24, 18, 16, 26
local PRICE_WIDTH, INFO_WIDTH, COUNT_WIDTH = 104, 250, 38
local WIDTH = 760
local HEIGHT = BODY_TOP + ROW_PAD * 2 + 16 * ROW_HEIGHT + BODY_BOTTOM -- default size: 16 rows
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 640, 420, 1600, 1200
local CONTENT = { left = PAD, top = -BODY_TOP, right = -PAD, bottom = BODY_BOTTOM }
local MAX_TABS = 6
local TAB_MIN, TAB_MAX, TAB_GAP = 64, 168, 2
local LOGO = "Interface\\AddOns\\WoWToolsForever\\Media\\Icon"
local MAGNIFIER = D.MAGNIFIER
local CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"
local SYNC_DELAY = 5
local VENDOR_QUIET = 300

local say, try, num, str, settings, charData = D.say, D.try, D.num, D.str, D.settings, D.charData
local listsOf, rowsOf, coins, expand = D.listsOf, D.rowsOf, D.coins, D.expand
local shownName, qualityColor, itemLink, quantity = D.shownName, D.qualityColor, D.itemLink, D.quantity
local MAX_SHOP_QTY, isEditableList, hasQtyList = D.MAX_SHOP_QTY, D.isEditableList, D.hasQtyList
local shoppingStore, getSavedShop, nextShopTimestamp = D.shoppingStore, D.getSavedShop, D.nextShopTimestamp
local reconcileShoppingConfigs, effectiveShop, shopRowsFor = D.reconcileShoppingConfigs, D.effectiveShop, D.shopRowsFor
local ensureCustomShop, qtyStep, searchRows = D.ensureCustomShop, D.qtyStep, D.searchRows
local removeShoppingLists, syncShoppingLists = D.removeShoppingLists, D.syncShoppingLists

local THEME, textWidth, colorTex, solid, frameBox = U.THEME, U.textWidth, U.colorTex, U.solid, U.frameBox
local divider, flatButton, rowArt, itemIcon = U.divider, U.flatButton, U.rowArt, U.itemIcon
local setIcon, hideIcon, modernSlider, updateThumb, playTabSound = U.setIcon, U.hideIcon, U.modernSlider, U.updateThumb, U.playTabSound

---------------------------------------------------------------------------------------------------
-- Window: modern dark stone panel with top underline tabs, inset rows and the price history
---------------------------------------------------------------------------------------------------

local frame
local entries = {}      -- what the rows show: {header = section} or {row = row}
local offset = 0        -- index of the first visible entry, minus one
local current           -- the list on screen
local historyMode = false -- the price history tab is on screen instead of a list
local autoOpened = false
local HISTORY = "history" -- settings().tab of the price history tab
local visibleRows = 16  -- rows that fit the window's height
local filterText = ""   -- live search query for current list
local shopOnly = false  -- toggle: show only shopping-list rows in current list

local function maxOffset()
    return math.max(0, #entries - visibleRows)
end

local function size()
    local w, h = num(try(frame.GetWidth, frame)), num(try(frame.GetHeight, frame))
    return w or WIDTH, h or HEIGHT
end

local function refreshRows()
    if not frame then return end
    offset = math.max(0, math.min(offset, maxOffset()))
    local editable = isEditableList(current)
    local canQty = hasQtyList(current)
    for i = 1, #frame.rows do
        local line = frame.rows[i]
        local entry = i <= visibleRows and entries[offset + i] or nil
        line.entry = entry
        if not entry then
            line:Hide()
        elseif entry.header then
            local section = entry.header
            hideIcon(line.icon)
            line.shopCheck:Hide()
            line.qtyMinus:Hide()
            line.qtyPlus:Hide()
            line.name:Hide()
            line.count:Hide()
            line.info:Hide()
            line.price:Hide()
            line.stripe:Hide()
            line.hl:Hide()
            line.shopBar:Hide()
            line.branchV:Hide()
            line.branchH:Hide()
            line.headBg:Show()
            line.accent:Show()
            line.rule:Show()
            line.head:SetText(str(section.title) or "")
            line.note:SetText(expand(section.note))
            line.head:Show()
            line.note:Show()
            line.search:SetShown(#rowsOf(section) > 0)
            line:Show()
        else
            local row = entry.row
            local r, g, b = qualityColor(row)
            local isShop, effQty = effectiveShop(current, row)
            local count = effQty or (not canQty and num(row.n) and row.n ~= 1 and row.n) or nil
            local showQtyControls = canQty and isShop
            line.headBg:Hide()
            line.accent:Hide()
            line.rule:Hide()
            line.head:Hide()
            line.note:Hide()
            line.search:Hide()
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
            line.name:SetText((isShop and "|cffffd100*|r " or "") .. shownName(row))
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
            line.info:SetText(expand(row.info))
            line.price:SetText(num(row.price) and row.price > 0 and coins(row.price) or "")
            line.name:Show()
            line.count:Show()
            line.info:Show()
            line.price:Show()
            line:Show()
        end
    end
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

local function shopRows(list)
    return shopRowsFor(list)
end

local function hasLocalShopOverrides()
    local perChar = shoppingStore(false)
    if type(perChar) ~= "table" then return false end
    for _, cfg in pairs(perChar) do
        if type(cfg) == "table" and cfg.mode == "custom" then return true end
    end
    return false
end

local function updateFooterShoppingButtons()
    if not frame then return end
    frame.buy:SetEnabled(#shopRows(current) > 0)
    local isCustom = false
    if frame.resetShop then
        local cfg = current and isEditableList(current) and getSavedShop(current.key) or nil
        isCustom = (cfg ~= nil and cfg.mode == "custom")
        frame.resetShop:SetShown(not historyMode and isCustom)
    end
    if frame.syncNotice then
        local showNotice = not historyMode and (isCustom or hasLocalShopOverrides())
        frame.syncNotice:ClearAllPoints()
        local anchor = (isCustom and frame.resetShop) or frame.buy
        frame.syncNotice:SetPoint("RIGHT", anchor, "LEFT", -10, 0)
        frame.syncNotice:SetShown(showNotice)
    end
end

local function matchesFilter(list, row)
    if shopOnly and not effectiveShop(list, row) then return false end
    if filterText == "" then return true end
    local q = filterText:lower()
    local nm = shownName(row):lower()
    if nm:find(q, 1, true) then return true end
    local inf = expand(row.info):lower()
    if inf:find(q, 1, true) then return true end
    if row.id and tostring(row.id) == q then return true end
    return false
end

local function rebuildEntries()
    entries, offset = {}, 0
    local totalRows = 0
    if current then
        for _, section in ipairs(current.sections) do
            if type(section) == "table" then
                local sectionRows = rowsOf(section)
                local matched = {}
                for _, row in ipairs(sectionRows) do
                    totalRows = totalRows + 1
                    if matchesFilter(current, row) then
                        matched[#matched + 1] = row
                    end
                end
                if #matched > 0 then
                    entries[#entries + 1] = { header = section }
                    for n, row in ipairs(matched) do
                        entries[#entries + 1] = { row = row, stripe = n % 2 == 0 }
                    end
                end
            end
        end
    end
    if frame and frame.empty then
        if current then
            if totalRows > 0 and #entries == 0 and (filterText ~= "" or shopOnly) then
                frame.empty:SetText(L.filterNoMatch)
            else
                frame.empty:SetText("")
            end
        end
    end
end

local function updateShopOnlyButton()
    if not (frame and frame.shopOnlyBtn) then return end
    local btn = frame.shopOnlyBtn
    if shopOnly then
        btn.box:setBg(THEME.primary)
        btn.box:setBorder(THEME.gold)
        btn.label:SetTextColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    else
        btn.box:setBg(THEME.ghost)
        btn.box:setBorder(THEME.borderSubtle)
        btn.label:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
    end
end

local function updateEmptyActions()
    if not frame then return end
    local showEmptyBtns = (not historyMode) and (current == nil)
    if frame.emptySyncBtn then frame.emptySyncBtn:SetShown(showEmptyBtns) end
    if frame.emptyHistoryBtn then frame.emptyHistoryBtn:SetShown(showEmptyBtns and frame.history ~= nil) end
end

local function onShoppingEdited()
    settings().synced = nil
    updateFooterShoppingButtons()
    if shopOnly then rebuildEntries() end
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
    onShoppingEdited()
end

local function adjustRowQty(list, row, delta)
    if not (hasQtyList(list) and row and num(row.id)) then return end
    local cfg = ensureCustomShop(list)
    if not cfg then return end
    local cur = num(cfg.items[row.id]) or 1
    cfg.items[row.id] = math.max(1, math.min(MAX_SHOP_QTY, cur + delta))
    cfg.updated = nextShopTimestamp(cfg)
    onShoppingEdited()
end

local function resetListShop(list)
    if not isEditableList(list) then return end
    local perChar = shoppingStore(true)
    if not perChar then return end
    perChar[list.key] = { mode = "auto", updated = nextShopTimestamp(perChar[list.key]) }
    onShoppingEdited()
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

local function markTab(tab, on)
    tab.selected = on and true or false
    paintTab(tab)
end

local function markTabs(chosen)
    for _, tab in ipairs(frame.tabs) do markTab(tab, tab.list ~= nil and tab == chosen) end
    markTab(frame.historyTab, frame.historyTab == chosen)
end

local function showList(list)
    if list ~= current then
        filterText = ""
        shopOnly = false
        if frame.filterBox then
            frame.filterBox.quiet = true
            frame.filterBox:SetText("")
            frame.filterBox.quiet = false
            if frame.filterPlaceholder then frame.filterPlaceholder:Show() end
        end
    end
    current, historyMode = list, false
    if ns.history then ns.history.hide() end
    frame.body:Show()
    frame.buy:Show()
    frame.empty:Show()
    local chosen
    if list then
        settings().tab = list.key
        for _, tab in ipairs(frame.tabs) do
            if tab.list == list then chosen = tab end
        end
    end
    rebuildEntries()
    markTabs(chosen)
    local hasList = list ~= nil
    if frame.filterBox then frame.filterBox:SetShown(hasList) end
    if frame.shopOnlyBtn then
        frame.shopOnlyBtn:SetShown(hasList)
        updateShopOnlyButton()
    end
    local noteText = list and expand(list.note) or ""
    local showHint = list and noteText == ""
    frame.note:ClearAllPoints()
    frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(TITLE_H + TABS_H + 7))
    if hasList and frame.shopOnlyBtn then
        frame.note:SetPoint("RIGHT", frame.shopOnlyBtn, "LEFT", -8, 0)
    else
        frame.note:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 7))
    end
    frame.note:SetText(noteText)
    frame.note:SetShown(not showHint)
    frame.hint:ClearAllPoints()
    frame.hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(TITLE_H + TABS_H + 7))
    if hasList and frame.shopOnlyBtn then
        frame.hint:SetPoint("RIGHT", frame.shopOnlyBtn, "LEFT", -8, 0)
    else
        frame.hint:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 7))
    end
    frame.hint:SetText(showHint and L.rowHint or "")
    frame.hint:SetShown(showHint and true or false)
    updateFooterShoppingButtons()
    updateEmptyActions()
    refreshRows()
end

-- The price history tab: the list container hides and makes room for the panel of History.lua.
local function showHistory()
    if not (ns.history and frame.history) then return end
    current, historyMode = nil, true
    settings().tab = HISTORY
    entries, offset = {}, 0
    refreshRows()
    markTabs(frame.historyTab)
    frame.body:Hide()
    if frame.filterBox then frame.filterBox:Hide() end
    if frame.shopOnlyBtn then frame.shopOnlyBtn:Hide() end
    frame.note:ClearAllPoints()
    frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(TITLE_H + TABS_H + 7))
    frame.note:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 7))
    frame.note:SetText(L.historyNote)
    frame.note:Show()
    frame.hint:SetText("")
    frame.hint:Hide()
    frame.buy:Hide()
    if frame.resetShop then frame.resetShop:Hide() end
    if frame.syncNotice then frame.syncNotice:Hide() end
    frame.empty:Hide()
    updateEmptyActions()
    ns.history.show()
end

-- Flat underline tabs along the top strip, sized to their label and bounded so they always fit one row.
local function layoutTabs()
    local listTabs = {}
    for _, tab in ipairs(frame.tabs) do
        if tab.list then listTabs[#listTabs + 1] = tab end
    end
    local shown = {}
    for _, tab in ipairs(listTabs) do shown[#shown + 1] = tab end
    local hasSep = #listTabs > 0 and frame.history ~= nil
    if frame.history then shown[#shown + 1] = frame.historyTab end

    local w = size()
    local sepRoom = hasSep and 13 or 0
    local avail = math.max(TAB_MIN, w - 20 - sepRoom - TAB_GAP * math.max(0, #shown - 1))
    local most = math.floor(math.max(TAB_MIN, math.min(TAB_MAX, avail / math.max(1, #shown))))
    frame.maxTabWidth = most

    local x = 10
    for i, tab in ipairs(shown) do
        if hasSep and tab == frame.historyTab then
            frame.tabSep:ClearAllPoints()
            frame.tabSep:SetPoint("TOPLEFT", frame, "TOPLEFT", x + 5, -(TITLE_H + 7))
            frame.tabSep:Show()
            x = x + 13
        end
        local tw = math.floor(math.min(most, math.max(TAB_MIN, (textWidth(tab, tab.label) or 60) + 24)))
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -TITLE_H)
        tab:SetSize(tw, TABS_H)
        x = x + tw + TAB_GAP
    end
    if not hasSep then frame.tabSep:Hide() end
end

local function refreshWindow()
    if not frame then return end
    reconcileShoppingConfigs()
    local ui = settings()
    local own, data = charData()
    local lists = listsOf(own)
    for i, tab in ipairs(frame.tabs) do
        local list = lists[i]
        tab.list = list
        if list then tab:SetText(list.title) end
        tab:SetShown(list ~= nil)
    end
    frame.historyTab:SetShown(frame.history ~= nil)
    layoutTabs()
    local chosen = lists[1]
    for _, list in ipairs(lists) do
        if list.key == ui.tab then chosen = list end
    end
    if data and (data.scanDate or data.generated) then
        frame.sub:SetText(L.windowSub:format(str(data.scanDate) or "?",
            num(data.generated) and date("%Y-%m-%d %H:%M", data.generated) or "?"))
    else
        frame.sub:SetText("")
    end
    frame.empty:SetText(chosen and "" or L.noData:format(str(UnitName("player")) or "?"))
    frame.auto:SetChecked(ui.ah)
    if ui.tab == HISTORY and frame.history then showHistory() else showList(chosen) end
end

local function rowEnter(line)
    local entry = line.entry
    local row = entry and entry.row
    if not row then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, row.id) then
        GameTooltip:SetText(shownName(row))
    end
    if str(row.info) then GameTooltip:AddLine(expand(row.info), 1, 1, 1, true) end
    local isShop = effectiveShop(current, row)
    if isShop then GameTooltip:AddLine(L.onShoppingList, 1, 0.82, 0, true) end
    GameTooltip:AddLine(L.rowHint, 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function rowClick(line, button)
    local entry = line.entry
    local row = entry and entry.row
    if not row then return end
    if button == "RightButton" then
        if frame.history then
            showHistory()
            ns.history.open(row.id)
        end
        return
    end
    if IsModifiedClick and IsModifiedClick() then
        -- Shift: link into the chat or into the auction house search, Ctrl: dressing room.
        if HandleModifiedItemClick then HandleModifiedItemClick(itemLink(row)) end
        return
    end
    searchRows({ row })
end

-- Compact ghost button on a section header: searches every item of the section at once.
local function buildSearchButton(line)
    local button = flatButton(line, "ghost", { icon = MAGNIFIER, iconSize = 11, font = "GameFontHighlightSmall" })
    button:SetText(L.search)
    local bw = math.max(64, (textWidth(button, button.label) or 40) + 28)
    button:SetSize(bw, 18)
    button:SetPoint("RIGHT", line, "RIGHT", -6, -1)
    button:SetScript("OnClick", function()
        local entry = line.entry
        if entry and entry.header then searchRows(rowsOf(entry.header)) end
    end)
    button.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.search)
        GameTooltip:AddLine(L.searchSectionHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    button.onLeaveExtra = function() GameTooltip:Hide() end
    return button
end

local function buildRow(parent, index)
    local line = CreateFrame("Button", nil, parent)
    line:SetHeight(ROW_HEIGHT)
    local y = -ROW_PAD - (index - 1) * ROW_HEIGHT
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
        if entry and entry.row then toggleRowShop(current, entry.row) end
    end)
    shopCheck:SetScript("OnEnter", function(self)
        self.box:setBorder(THEME.borderHi)
        local entry = line.entry
        local isShop = entry and entry.row and effectiveShop(current, entry.row) or false
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(isShop and L.onShoppingList or L.notOnShoppingList)
        GameTooltip:AddLine(isShop and L.shopCheckRemove or L.shopCheckAdd, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    shopCheck:SetScript("OnLeave", function(self)
        self.box:setBorder(THEME.border)
        GameTooltip:Hide()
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

    line.price = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.price:SetPoint("RIGHT", line, "RIGHT", -8, 0)
    line.price:SetWidth(PRICE_WIDTH)
    line.price:SetJustifyH("RIGHT")

    line.info = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.info:SetPoint("RIGHT", line.price, "LEFT", -12, 0)
    line.info:SetWidth(INFO_WIDTH)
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
        if entry and entry.row then adjustRowQty(current, entry.row, qtyStep()) end
    end)
    qtyPlus.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.qtyHint, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
    qtyPlus.onLeaveExtra = function() GameTooltip:Hide() end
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
        if entry and entry.row then adjustRowQty(current, entry.row, -qtyStep()) end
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
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    line:SetScript("OnClick", rowClick)
    return line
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
    local bodyH = h - BODY_TOP - BODY_BOTTOM
    visibleRows = math.max(1, math.floor((bodyH - ROW_PAD * 2) / ROW_HEIGHT))
    for i = #frame.rows + 1, visibleRows do frame.rows[i] = buildRow(frame.body, i) end
    local info = math.floor(math.max(180, math.min(520, INFO_WIDTH + (w - WIDTH) * 0.48)))
    for _, line in ipairs(frame.rows) do line.info:SetWidth(info) end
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

    -- Scan and computation timestamp on the right side of the title bar.
    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.sub:SetPoint("LEFT", title, "RIGHT", 12, 0)
    frame.sub:SetPoint("RIGHT", close, "LEFT", -10, 0)
    frame.sub:SetJustifyH("RIGHT")
    frame.sub:SetWordWrap(false)
    frame.sub:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
end

local function buildTopStrips()
    local tabBg = solid(frame, "BACKGROUND", THEME.tabs, -4)
    tabBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -TITLE_H - 1)
    tabBg:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -TITLE_H - 1)
    tabBg:SetHeight(TABS_H - 1)
    divider(frame, "TOPLEFT", 1, -(TITLE_H + TABS_H), "TOPRIGHT", -1, -(TITLE_H + TABS_H))

    local noteBg = solid(frame, "BACKGROUND", THEME.noteBar, -4)
    noteBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(TITLE_H + TABS_H + 1))
    noteBg:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -(TITLE_H + TABS_H + 1))
    noteBg:SetHeight(NOTE_H - 1)
    divider(frame, "TOPLEFT", 1, -TOP, "TOPRIGHT", -1, -TOP)

    frame.tabSep = solid(frame, "ARTWORK", THEME.lineHi, 1)
    frame.tabSep:SetSize(1, 16)
    frame.tabSep:Hide()

    -- Compact inline list filter box & "Shopping only" toggle on the right of the note strip.
    local filterBox = CreateFrame("EditBox", nil, frame)
    filterBox:SetSize(136, 18)
    filterBox:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -(TITLE_H + TABS_H + 4))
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
        rebuildEntries()
        refreshRows()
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

    local shopOnlyBtn = flatButton(frame, "ghost", { font = "GameFontHighlightSmall" })
    shopOnlyBtn:SetText(L.shopOnlyLabel)
    shopOnlyBtn:SetSize(math.max(88, (textWidth(shopOnlyBtn, shopOnlyBtn.label) or 74) + 16), 18)
    shopOnlyBtn:SetPoint("RIGHT", filterBox, "LEFT", -6, 0)
    shopOnlyBtn:SetScript("OnClick", function()
        shopOnly = not shopOnly
        updateShopOnlyButton()
        rebuildEntries()
        refreshRows()
    end)
    shopOnlyBtn.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.shopOnlyLabel)
        GameTooltip:AddLine(L.shopOnlyHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    shopOnlyBtn.onLeaveExtra = function()
        if GameTooltip and GameTooltip:IsOwned(shopOnlyBtn) then GameTooltip:Hide() end
    end
    shopOnlyBtn:Hide()
    frame.shopOnlyBtn = shopOnlyBtn

    frame.note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(TITLE_H + TABS_H + 7))
    frame.note:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 7))
    frame.note:SetJustifyH("LEFT")
    frame.note:SetWordWrap(false)
    frame.note:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3])

    frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -(TITLE_H + TABS_H + 7))
    frame.hint:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -(TITLE_H + TABS_H + 7))
    frame.hint:SetJustifyH("LEFT")
    frame.hint:SetWordWrap(false)
    frame.hint:SetTextColor(THEME.dim[1], THEME.dim[2], THEME.dim[3])
    frame.hint:Hide()
end

local function buildBottomBar()
    local foot = solid(frame, "BACKGROUND", THEME.bar, -4)
    foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    foot:SetHeight(BOTTOM - 1)
    divider(frame, "BOTTOMLEFT", 1, BOTTOM, "BOTTOMRIGHT", -1, BOTTOM)

    -- Modern flat checkbox with a gold checkmark.
    local auto = CreateFrame("CheckButton", nil, frame)
    auto:SetSize(16, 16)
    auto:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 11)
    auto.box = frameBox(auto, THEME.panel, THEME.border)
    local check = auto:CreateTexture(nil, "OVERLAY")
    check:SetTexture(CHECK_TEX)
    check:SetSize(18, 18)
    check:SetPoint("CENTER", auto, "CENTER", 0, 0)
    check:SetVertexColor(THEME.gold[1], THEME.gold[2], THEME.gold[3])
    auto:SetCheckedTexture(check)

    local label = auto:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", auto, "RIGHT", 7, 0)
    label:SetText(L.autoOpen)
    label:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3])
    auto.Text = label
    try(auto.SetHitRectInsets, auto, 0, -(textWidth(auto, label) or 160) - 10, -6, -6)

    auto:SetScript("OnClick", function(self) settings().ah = self:GetChecked() and true or false end)
    auto:SetScript("OnEnter", function(self)
        self.box:setBorder(THEME.borderHi)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.autoOpen)
        GameTooltip:AddLine(L.autoOpenHint, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    auto:SetScript("OnLeave", function(self)
        self.box:setBorder(THEME.border)
        GameTooltip:Hide()
    end)
    frame.auto = auto

    -- Primary action: crimson button with bronze-gold edge matching the desktop app.
    frame.buy = flatButton(frame, "primary", { font = "GameFontNormal" })
    frame.buy:SetText(L.searchList)
    frame.buy:SetSize(math.max(160, (textWidth(frame.buy, frame.buy.label) or 150) + 32), 24)
    frame.buy:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 7) -- room for the corner grip
    frame.buy:SetScript("OnClick", function() searchRows(shopRows(current)) end)
    frame.buy.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.searchList)
        GameTooltip:AddLine(L.searchListHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    frame.buy.onLeaveExtra = function() GameTooltip:Hide() end

    -- Secondary footer action: reset a customized shopping list back to automatic recommendations.
    local resetBtn = flatButton(frame, "ghost", { font = "GameFontHighlightSmall" })
    resetBtn:SetText(L.resetShopping)
    resetBtn:SetSize(math.max(92, (textWidth(resetBtn, resetBtn.label) or 80) + 22), 24)
    resetBtn:SetPoint("RIGHT", frame.buy, "LEFT", -8, 0)
    resetBtn:SetScript("OnClick", function() resetListShop(current) end)
    resetBtn.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.resetShopping)
        GameTooltip:AddLine(L.resetShoppingHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    resetBtn.onLeaveExtra = function() GameTooltip:Hide() end
    resetBtn:Hide()
    frame.resetShop = resetBtn

    -- Visible amber notice when local shopping-list overrides await /reload sync to the desktop app.
    local syncNotice = CreateFrame("Button", nil, frame)
    syncNotice:SetHeight(20)
    syncNotice:SetPoint("RIGHT", resetBtn, "LEFT", -10, 0)
    syncNotice.label = syncNotice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    syncNotice.label:SetPoint("RIGHT", syncNotice, "RIGHT", 0, 0)
    syncNotice.label:SetText(L.syncReloadPending)
    syncNotice.label:SetTextColor(1, 0.78, 0.25)
    syncNotice:SetWidth(math.max(120, (textWidth(syncNotice, syncNotice.label) or 140) + 6))
    syncNotice:SetScript("OnClick", function()
        if ns.sync then ns.sync() end
    end)
    syncNotice:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.syncReloadPending, 1, 0.82, 0)
        GameTooltip:AddLine(L.syncReloadPendingHint, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    syncNotice:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    syncNotice:Hide()
    frame.syncNotice = syncNotice
end

local function newTab(onClick)
    local tab = CreateFrame("Button", nil, frame)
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
    tab:SetScript("OnEnter", function(self)
        self.hovered = true
        paintTab(self)
        local txt = self.label and self.label.GetText and self.label:GetText()
        if txt and txt ~= "" and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(txt, 1, 0.82, 0)
            GameTooltip:Show()
        end
    end)
    tab:SetScript("OnLeave", function(self)
        self.hovered = false
        paintTab(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    tab:SetScript("OnClick", function(self)
        playTabSound()
        onClick(self)
    end)
    tab:Hide()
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

    frame.tabs = {}
    for i = 1, MAX_TABS do
        frame.tabs[i] = newTab(function(self) if self.list then showList(self.list) end end)
    end
    frame.historyTab = newTab(function() showHistory() end)
    frame.historyTab:SetText(L.historyTab)

    -- Dark inset body that holds the list rows and the thin scrollbar.
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -BODY_TOP)
    body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, BODY_BOTTOM)
    body.box = frameBox(body, THEME.panel, THEME.borderSubtle)
    frame.body = body

    if ns.history then frame.history = ns.history.build(frame, CONTENT) end

    frame.rows = {}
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
    emptyHistoryBtn:SetScript("OnClick", function() showHistory() end)
    emptyHistoryBtn:Hide()
    frame.emptyHistoryBtn = emptyHistoryBtn

    frame.slider = modernSlider(body, 8, scrollTo)
    frame.slider:SetPoint("TOPRIGHT", body, "TOPRIGHT", -4, -ROW_PAD)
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
        if not historyMode then scrollTo(offset - (tonumber(delta) or 0) * 3) end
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

-- /wtf price [name, ID or link]: the window on the price history tab.
local function openHistory(what)
    if not ns.history then return end
    if not (frame and frame:IsShown()) then showWindow() end
    showHistory()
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
            if wanted(tooltip) and type(data) == "table" then pcall(addTipLines, tooltip, num(data.id)) end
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

local events = CreateFrame("Frame")
local started, refreshQueued = false, false

for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
                         "MERCHANT_SHOW", "GET_ITEM_INFO_RECEIVED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        pcall(events.RegisterEvent, events, event)
    end
end

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        pcall(markLoaded)
        pcall(reconcileShoppingConfigs)
        pcall(hookTooltips)
        pcall(preloadItems)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not started then
            started = true
            C_Timer.After(SYNC_DELAY, function() pcall(syncShoppingLists) end)
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        if settings().ah and #listsOf((charData())) > 0 and not (frame and frame:IsShown()) then
            showWindow()
            autoOpened = true
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if autoOpened and frame then frame:Hide() end
        pcall(syncShoppingLists)
    elseif event == "MERCHANT_SHOW" then
        pcall(merchantHints)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- Names and links arrive late; redraw once for a burst of them.
        if frame and frame:IsShown() and not refreshQueued then
            refreshQueued = true
            C_Timer.After(0.3, function()
                refreshQueued = false
                if frame:IsShown() then refreshRows() end
            end)
        end
    end
end)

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
    if button == "RightButton" then
        if ns.commands and ns.commands.price then ns.commands.price("") end
    elseif ns.commands and ns.commands.show then
        ns.commands.show()
    end
end

function WoWToolsForever_OnAddonCompartmentEnter(_, menuButton)
    if not GameTooltip then return end
    GameTooltip:SetOwner(menuButton or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(L.windowTitle, 1, 0.82, 0)
    GameTooltip:AddLine(L.minimapLeft, 1, 1, 1)
    GameTooltip:AddLine(L.minimapRight, 1, 1, 1)
    GameTooltip:Show()
end

function WoWToolsForever_OnAddonCompartmentLeave()
    if GameTooltip then GameTooltip:Hide() end
end

-- Blizzard Settings panel exposing all WoWToolsForever toggles & Sync action in GUI
local blizzPanelBuilt = false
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
    local function addToggle(labelText, getFn, setFn)
        local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", 16, y)
        if cb.Text then cb.Text:SetText(labelText) end
        cb:SetScript("OnClick", function(self)
            setFn(self:GetChecked() and true or false)
        end)
        checks[#checks + 1] = { cb = cb, get = getFn }
        y = y - 28
    end

    addToggle(L.autoOpen, function() return settings().autoOpen ~= false end, function(v)
        settings().autoOpen = v
        if frame and frame.auto then frame.auto:SetChecked(v) end
    end)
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
    openBtn:SetSize(150, 24)
    openBtn:SetPoint("TOPLEFT", 16, y - 8)
    openBtn:SetText(L.windowTitle)
    openBtn:SetScript("OnClick", function()
        if ns.commands and ns.commands.show then ns.commands.show() end
    end)

    local syncBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    syncBtn:SetSize(150, 24)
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
        if ok and cat then pcall(Settings.RegisterAddOnCategory, cat) end
    elseif InterfaceOptions_AddCategory then
        pcall(InterfaceOptions_AddCategory, p)
    end
end
pcall(buildBlizzardSettings)

ns.listsCapture = {
    isShown = function() return frame ~= nil and frame:IsShown() or false end,
    getTab = function() return settings().tab end,
    listKeys = function()
        local out = {}
        for _, list in ipairs(listsOf((charData()))) do
            if list.key then out[#out + 1] = list.key end
        end
        return out
    end,
    showListByKey = function(key)
        showWindow()
        for _, list in ipairs(listsOf((charData()))) do
            if list.key == key then
                showList(list)
                break
            end
        end
        return frame
    end,
    showHistoryTab = function(item)
        showWindow()
        showHistory()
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
