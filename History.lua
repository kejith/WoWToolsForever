-- WoW Tools Forever price history: a tab of the lists window that searches the items in Auctionator's price database
-- and draws how their price developed. Auctionator keeps per item and scan day the lowest (l) and the
-- highest (h) minimum buyout it saw and the most offers (a), plus the last minimum price (m); days count
-- from Auctionator.Constants.SCAN_DAY_0. Everything is read in the game: no app, no /reload needed.

local _, ns = ...
local L = ns.L
local U = ns.util -- helpers of Lists.lua
local C = ns.categories -- the auction house category tree (Categories.lua)
local lower = U.lower

local ROW_HEIGHT = 22
local MAX_RESULTS = 500
local INDEX_BATCH = 500             -- item names read per frame while the index is built
-- Names the client does not have are asked from the server a few at a time, as the item export does: a
-- flood of requests is not answered in full. An item that stays without a name is asked again a few times.
local NAME_BATCH = 40               -- name requests per tick
local NAME_TICK = 0.25              -- seconds
local NAME_RETRY = 10               -- seconds until an unanswered request is sent again
local NAME_TRIES = 3
local RECENT = 12                   -- items remembered as "recently viewed"
-- Two-column dark card layout: search input + result list with thin scrollbar on the left, item header
-- card, price chart card and statistics strip on the right.
local SEARCH_H, STATUS, CATEGORY_H = 26, 20, 20
local SORT_W = 78                -- the sort order button beside the category button
local LIST_TOP = SEARCH_H + 4 + CATEGORY_H + 4
local GAP, GAP_V = 10, 8
local HEADER, FOOT = 50, 28
local AXIS = 68                     -- room for the price labels inside the chart card
local PLOT_PAD_TOP, PLOT_PAD_BOTTOM, PLOT_PAD_RIGHT = 14, 36, 16 -- below: weekdays, then dates
local DEFAULT_W, DEFAULT_H = 740, 437 -- the panel at the window's default size
-- These follow the size of the window (layout); the values are those of the default size.
local resultRows, listWidth = 16, 236
local plotW, plotH = 410, 305
local OFFER_SHARE = 0.22            -- the offer bars use at most this share of the plot height
local DAY = 86400
local WEEK = 7 * DAY
local MIN_WEEK = 12                 -- a week narrower than this gets no reset line and no shaded weekend

local WEEKDAYS = {} -- short names, Sunday first
for name in L.historyWeekdays:gmatch("%S+") do WEEKDAYS[#WEEKDAYS + 1] = name end
-- The weekdays named below the chart, in days after the weekly reset: the first set with enough room
-- between two names (`gap` is the smallest distance in days).
local WEEKDAY_SETS = {
    { gap = 1, [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true },
    { gap = 2, [0] = true, [2] = true, [4] = true },
    { gap = 3, [0] = true, [4] = true },
    { gap = 7, [0] = true },
}

local panel
local results, offset, selected = {}, 0, nil
local searched -- what the result list answers (text, category, order), to keep its place when asked again
local category -- the auction house category the search is limited to (a node of ns.categories), or nil
local index = { names = {}, lower = {}, ids = {}, lastDay = nil, built = false, building = false, stale = false,
                waiting = {}, tries = {}, asked = {}, loading = false, unnamed = 0 }
local refreshQueued = false
local layout -- defined with the panel

---------------------------------------------------------------------------------------------------
-- Data: Auctionator's database and the name index
---------------------------------------------------------------------------------------------------

local function database()
    local db = type(Auctionator) == "table" and type(Auctionator.Database) == "table" and Auctionator.Database.db
    local constants = type(Auctionator) == "table" and Auctionator.Constants
    local day0 = type(constants) == "table" and U.num(constants.SCAN_DAY_0)
    if type(db) == "table" and day0 then return db, day0 end
end

-- Community-synced history written by the desktop app (SyncHistory.lua). Only used when realm and faction match.
local syncCache = {}
local function syncStore()
    local s = WoWToolsForever_SyncHistory
    if type(s) ~= "table" or type(s.items) ~= "table" then return nil end
    local realm = U.str(U.try(GetRealmName))
    local faction = U.str(U.try(UnitFactionGroup, "player"))
    if realm and U.str(s.realm) and realm:lower() ~= s.realm:lower() then return nil end
    if faction and U.str(s.faction) and faction:lower() ~= s.faction:lower() then return nil end
    return s
end

local function hasData()
    return database() ~= nil or syncStore() ~= nil
end

-- Live multi-source current price lookup (TSM, RECrystallize, OE, TUJ, Aux, Auctioneer, AuctionDB, AuctionLite, GetAuctionBuyout).
local function livePriceQuote(id)
    if not id then return nil, nil end
    local link = select(2, U.try(C_Item and C_Item.GetItemInfo, id)) or ("item:" .. tostring(id))
    local now = (time and time()) or 0
    local quotes = {}
    local function add(src, price, age, prio)
        if type(price) == "number" and price > 0 then
            local normAge = nil
            if type(age) == "number" and age >= 0 then
                normAge = (age > 1000000000 and now > 0) and math.max(0, now - age) or age
            end
            quotes[#quotes + 1] = { source = src, price = math.floor(price + 0.5), age = normAge, prio = prio }
        end
    end
    if type(Auctionator) == "table" and type(Auctionator.API) == "table" and type(Auctionator.API.v1) == "table" then
        local api = Auctionator.API.v1
        local p = U.num(U.try(api.GetAuctionPriceByItemID, "WoWToolsForever", id)) or U.num(U.try(api.GetAuctionPriceByItemLink, "WoWToolsForever", link))
        local days = U.num(U.try(api.GetAuctionAgeByItemID, "WoWToolsForever", id)) or U.num(U.try(api.GetAuctionAgeByItemLink, "WoWToolsForever", link))
        add("Auctionator", p, days and (days * DAY) or nil, 1)
    end
    if type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" then
        local itemStr = (TSM_API.ToItemString and U.str(U.try(TSM_API.ToItemString, link))) or ("i:" .. tostring(id))
        local p = U.num(U.try(TSM_API.GetCustomPriceValue, "DBRecent", itemStr))
            or U.num(U.try(TSM_API.GetCustomPriceValue, "DBMinBuyout", itemStr))
            or U.num(U.try(TSM_API.GetCustomPriceValue, "DBMarket", itemStr))
        add("TSM", p, nil, 2)
    end
    if type(RECrystallize_PriceCheck) == "function" then
        local ok, p, ts = pcall(RECrystallize_PriceCheck, link)
        if ok then add("RECrystallize", U.num(p), U.num(ts), 3) end
    end
    if type(OEMarketInfo) == "function" then
        local ok, info = pcall(OEMarketInfo, id)
        if ok and type(info) == "table" then add("Oribos Exchange", U.num(info.market or info.region), U.num(info.age), 4) end
    end
    if type(TUJMarketInfo) == "function" then
        local ok, info = pcall(TUJMarketInfo, id)
        if ok and type(info) == "table" then add("Undermine Journal", U.num(info.recent or info.market), U.num(info.age), 5) end
    end
    if type(_G.aux) == "table" and type(_G.aux.core) == "table" and type(_G.aux.core.history) == "table" then
        local fn = _G.aux.core.history.value or _G.aux.core.history.market_value
        if type(fn) == "function" then add("Aux", U.num(U.try(fn, tostring(id) .. ":0")), nil, 6) end
    end
    if type(AucAdvanced) == "table" and type(AucAdvanced.API) == "table" and type(AucAdvanced.API.GetMarketValue) == "function" then
        add("Auctioneer", U.num(U.try(AucAdvanced.API.GetMarketValue, link)), nil, 7)
    end
    if type(AuctionDB) == "table" and type(AuctionDB.AHGetAuctionInfoByLink) == "function" then
        local ok, info = pcall(AuctionDB.AHGetAuctionInfoByLink, AuctionDB, link)
        if ok and type(info) == "table" then add("AuctionDB", U.num(info.minBuyout or info.price), U.num(info.lastScan or info.seen), 8) end
    end
    if type(AuctionLite) == "table" and type(AuctionLite.GetAuctionValue) == "function" then
        add("AuctionLite", U.num(U.try(AuctionLite.GetAuctionValue, AuctionLite, link)), nil, 9)
    end
    if #quotes == 0 and type(GetAuctionBuyout) == "function" then
        add("GetAuctionBuyout", U.num(U.try(GetAuctionBuyout, link)), nil, 10)
    end
    if #quotes == 0 then return nil, nil end
    table.sort(quotes, function(a, b)
        local aa, ba = a.age or 999999999, b.age or 999999999
        if math.abs(aa - ba) >= 3600 then return aa < ba end
        return a.prio < b.prio
    end)
    return quotes[1].price, quotes[1].source
end

local function parseSyncItem(id)
    local s = syncStore()
    local raw = s and s.items[id]
    if type(raw) ~= "string" then return nil end
    local cached = syncCache[id]
    if cached and cached.raw == raw then return cached end
    local bar = raw:find("|", 1, true)
    local last = bar and tonumber(raw:sub(1, bar - 1)) or nil
    local body = bar and raw:sub(bar + 1) or raw
    local days, maxDay = {}, nil
    for part in body:gmatch("[^;]+") do
        local d, lo, hi, av = part:match("^(%d+),(%d+),(%d*),(%d*)$")
        local day, low = tonumber(d), tonumber(lo)
        if day and low and low > 0 then
            local high = tonumber(hi)
            if not high or high < low then high = low end
            local offers = tonumber(av)
            days[day] = { day = day, low = low, high = high, offers = offers }
            if not maxDay or day > maxDay then maxDay = day end
        end
    end
    cached = { raw = raw, m = last, days = days, maxDay = maxDay }
    syncCache[id] = cached
    return cached
end

local function dayZero() -- when scan day 0 began
    local _, day0 = database()
    if not day0 then
        local s = syncStore()
        day0 = s and U.num(s.day0)
    end
    return day0 or 0
end

local function dayTime(day)
    return dayZero() + day * DAY + DAY / 2 -- noon, so a change of daylight saving time cannot move the date
end

local function weekday(day) -- 0 is Sunday
    return tonumber(date("%w", dayTime(day)))
end

-- The weekly resets of the scan days first..final, newest first: {day, at, time}; `at` is the part of the
-- day that had passed (0-1, player's clock). The client tells only the next reset, the others are whole
-- weeks before it. Empty when the client does not tell.
local function weeklyResets(first, final)
    local left = U.num(U.try(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset))
    if not (left and left > 0 and left <= WEEK) then return {} end
    local now = U.num(U.try(GetServerTime)) or time()
    local reset = math.floor((now + left) / 60 + 0.5) * 60 -- the seconds left may be off by one
    local zero, out = dayZero(), {}
    while true do
        local clock = date("*t", reset)
        local passed = clock.hour * 3600 + clock.min * 60
        local day = math.floor((reset - passed + DAY / 2 - zero) / DAY) -- by the noon of its date, as dayTime
        if day < first then return out end
        if day <= final then out[#out + 1] = { day = day, at = passed / DAY, time = reset } end
        reset = reset - WEEK
    end
end

local function dayText(day)
    return date(L.historyDay, dayTime(day))
end

-- One item's history, oldest day first: {day, low, high, offers}. Merges local Auctionator data with SyncHistory.lua.
local function history(id)
    local byDay = {}
    local localLast, localMaxDay
    local db = database()
    local entry = db and db[tostring(id)]
    if type(entry) == "table" and type(entry.h) == "table" then
        local lows = type(entry.l) == "table" and entry.l or {}
        local offers = type(entry.a) == "table" and entry.a or {}
        for key, high in pairs(entry.h) do
            local day, top = tonumber(key), U.num(high)
            if day and top and top > 0 then
                local low = U.num(lows[key])
                byDay[day] = { day = day, low = (low and low > 0 and low <= top) and low or top, high = top,
                               offers = U.num(offers[key]) }
                if not localMaxDay or day > localMaxDay then localMaxDay = day end
            end
        end
        localLast = U.num(entry.m)
    end
    local synced = parseSyncItem(id)
    local syncLast, syncMaxDay
    if synced then
        syncLast, syncMaxDay = synced.m, synced.maxDay
        for day, sd in pairs(synced.days) do
            local cur = byDay[day]
            if cur then
                if sd.low < cur.low then cur.low = sd.low end
                if sd.high > cur.high then cur.high = sd.high end
                if sd.offers and (not cur.offers or sd.offers > cur.offers) then cur.offers = sd.offers end
            else
                byDay[day] = { day = sd.day, low = sd.low, high = sd.high, offers = sd.offers }
            end
        end
    end
    local out = {}
    for _, d in pairs(byDay) do out[#out + 1] = d end
    table.sort(out, function(a, b) return a.day < b.day end)
    local last = localLast
    if not last or (syncLast and syncMaxDay and (not localMaxDay or syncMaxDay > localMaxDay)) then
        last = syncLast or last
    end
    return out, last
end

-- The price history() returns as the last one, or else the lowest of its newest day, without building the
-- history: a search sorted by price asks this for every hit.
local function newestPrice(id)
    local db = database()
    local entry = db and db[tostring(id)]
    local localLast, localDay, localKey
    if type(entry) == "table" and type(entry.h) == "table" then
        for key, high in pairs(entry.h) do
            local day, top = tonumber(key), U.num(high)
            if day and top and top > 0 and (not localDay or day > localDay) then
                localDay, localKey = day, key
            end
        end
        localLast = U.num(entry.m)
    end
    local synced = parseSyncItem(id)
    local syncDay = synced and synced.maxDay
    local last = localLast
    if not last or (synced and synced.m and syncDay and (not localDay or syncDay > localDay)) then
        last = (synced and synced.m) or last
    end
    if last and last > 0 then return last end
    local day, low = localDay, nil
    if syncDay and (not day or syncDay > day) then day = syncDay end
    if localDay and localDay == day then
        local top = U.num(entry.h[localKey])
        low = type(entry.l) == "table" and U.num(entry.l[localKey])
        if not (low and low > 0 and low <= top) then low = top end
    end
    local sd = day and synced and synced.days[day]
    if sd and (not low or sd.low < low) then low = sd.low end
    return low
end

-- The last scanned price of an item, remembered until the next search.
local priceCache = {}
local function lastPrice(id)
    local price = priceCache[id]
    if price == nil then
        price = newestPrice(id) or false
        priceCache[id] = price
    end
    return price or nil
end

local SORT_MODES = { "name", "low", "high" } -- by name (best match first), cheapest first, dearest first
local function sortMode()
    local mode = U.settings().historySort
    for _, known in ipairs(SORT_MODES) do
        if mode == known then return mode end
    end
    return SORT_MODES[1]
end

local function setName(id, name)
    index.names[id], index.lower[id] = name, lower(name)
end

-- The item export of this addon (WoWToolsForever_Items) holds name and quality of the equipment seen in the auction
-- house. Many of these items are not in the client's files, so the client knows their names only after
-- asking the server; the export has them at once. Only an export in the client's language counts.
local function exported(id)
    local store = WoWToolsForever_Items
    if type(store) ~= "table" or type(store.items) ~= "table" or (store.locale and store.locale ~= GetLocale()) then
        return nil
    end
    local rec = store.items[id]
    return type(rec) == "table" and rec or nil
end

local function knownName(id)
    local rec = exported(id)
    return U.str(U.try(C_Item and C_Item.GetItemNameByID, id)) or (rec and U.str(rec.name))
end

local refreshSoon -- defined below, with the events
local draw -- defined below, the plot

-- Asks the server for the names still missing, NAME_BATCH per tick, and looks for the answers itself
-- (GET_ITEM_INFO_RECEIVED does not come for every request). Stops when every item has a name or was asked
-- NAME_TRIES times; index.unnamed counts the items left without one, which a search by ID still finds.
local function loadNames()
    if index.loading then return end
    index.loading = true
    local request = C_Item and C_Item.RequestLoadItemDataByID
    local function tick()
        local now = U.num(U.try(GetTime)) or 0
        local waiting, requested, found, gaveUp = {}, 0, false, 0
        for _, id in ipairs(index.waiting) do
            local name = not index.names[id] and knownName(id)
            if name then
                setName(id, name)
                found = true
            elseif not index.names[id] then
                local tries, asked = index.tries[id] or 0, index.asked[id]
                local due = not asked or now - asked >= NAME_RETRY
                if due and tries >= NAME_TRIES then
                    gaveUp = gaveUp + 1
                else
                    if due and requested < NAME_BATCH then
                        requested = requested + 1
                        index.tries[id], index.asked[id] = tries + 1, now
                        U.try(request, id)
                    end
                    waiting[#waiting + 1] = id
                end
            end
        end
        index.waiting = waiting
        if #waiting == 0 then
            index.loading = false
            index.unnamed = 0
            for _, id in ipairs(index.ids) do
                if not index.names[id] then index.unnamed = index.unnamed + 1 end
            end
            refreshSoon()
            return
        end
        if found then refreshSoon() end
        C_Timer.After(NAME_TICK, ns.perf.wrap("history.names", tick))
    end
    tick()
end

-- Lists the items of the database, then reads their names a few hundred per frame, from the client or the
-- item export. Names neither knows are asked from the server afterwards (loadNames). With `now` the list
-- is there when this returns, even if another build is under way.
local function buildIndex(now)
    local db = database()
    local sync = syncStore()
    if (not db and not sync) or (index.building and not now) then return end
    index.building, index.stale = true, false
    local run = {}
    index.run = run
    local seen, ids, lastDay = {}, {}, nil
    local function add(id)
        if not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local keys, own = {}, 0
    for key in pairs(db or {}) do keys[#keys + 1] = key end
    own = #keys
    if sync then
        local syncLast = U.num(sync.lastDay)
        if syncLast then lastDay = syncLast end
        for key in pairs(sync.items) do keys[#keys + 1] = key end
    end
    index.expected = #keys
    local at = 0
    local function list(key)
        at = at + 1
        local id = tonumber(key)
        if at > own then
            if id and type(sync.items[key]) == "string" then add(id) end
            return
        end
        local entry = db[key]
        if id and type(entry) == "table" and type(entry.h) == "table" then
            add(id)
            for day in pairs(entry.h) do
                day = tonumber(day)
                if day and (not lastDay or day > lastDay) then lastDay = day end
            end
        end
    end
    local position, missing = 0, {}
    local function step()
        if index.run ~= run then return end
        for _ = 1, INDEX_BATCH do
            position = position + 1
            local id = ids[position]
            if not id then
                index.built, index.building = true, false
                -- A load still running keeps its tries; it takes the new list on its next tick.
                index.waiting = missing
                if #missing > 0 then loadNames() else index.unnamed = 0 end
                if panel and panel:IsShown() then ns.history.search() end
                return
            end
            if not index.names[id] then
                local name = knownName(id)
                if name then setName(id, name) else missing[#missing + 1] = id end
            end
        end
        if panel and panel:IsShown() then panel.status:SetText(L.historyIndexing:format(position, #ids)) end
        C_Timer.After(0, ns.perf.wrap("history.index", step))
    end
    ns.spread("history.index", keys, list, function()
        if index.run ~= run then return end
        local before = index.lastDay
        index.ids, index.lastDay = ids, lastDay
        -- The plot ends with the last scan day.
        if lastDay ~= before and selected and panel and panel:IsShown() then draw(selected) end
        step()
    end, now)
end

local function ensureIndex()
    if (not index.built or index.stale) and not index.building then buildIndex() end
end

local function itemQuality(id)
    local quality = U.num(U.try(C_Item and C_Item.GetItemQualityByID, id))
    if not quality then quality = U.num(select(3, U.try(C_Item and C_Item.GetItemInfo, id))) end
    if not quality then
        local rec = exported(id)
        quality = rec and U.num(rec.quality)
    end
    return quality
end

-- What the search box asks for: an item ID, an item link, or words that must all be in the name, within the
-- category if one is chosen. A category alone lists its items by name.
local function find(text)
    text = strtrim(text or "")
    local id = tonumber(text:match("item:(%d+)") or text:match("^#?(%d+)$") or "")
    if id then
        local db, sync = database(), syncStore()
        local present = (db and db[tostring(id)]) or (sync and type(sync.items[id]) == "string")
        local found = present and { id } or {}
        return found, #found, true
    end
    local query = lower(text)
    if #query < 2 then
        if not category then return nil end
        query = ""
    end
    local words = {}
    for word in query:gmatch("%S+") do words[#words + 1] = word end
    local hits = {}
    for _, item in ipairs(index.ids) do
        local name = index.lower[item]
        if name and (not category or C.matches(category, item)) then
            local all = true
            for _, word in ipairs(words) do
                if not name:find(word, 1, true) then all = false break end
            end
            if all then
                hits[#hits + 1] = { id = item, rank = name == query and 0 or (name:sub(1, #query) == query and 1 or 2),
                                    name = name }
            end
        end
    end
    local byName = query == ""
    local mode = sortMode()
    if mode ~= "name" then
        for _, hit in ipairs(hits) do hit.price = lastPrice(hit.id) end
    end
    table.sort(hits, function(a, b)
        if mode ~= "name" and a.price ~= b.price then
            -- Items without a price come last either way.
            if not a.price then return false end
            if not b.price then return true end
            if mode == "low" then return a.price < b.price end
            return a.price > b.price
        end
        if mode == "name" and not byName and a.rank ~= b.rank then return a.rank < b.rank end
        if mode == "name" and not byName and #a.name ~= #b.name then return #a.name < #b.name end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    local out = {}
    for i = 1, math.min(#hits, MAX_RESULTS) do out[i] = hits[i].id end
    return out, #hits
end

local function recentList()
    local ui = U.settings()
    if type(ui.historyRecent) ~= "table" then ui.historyRecent = {} end
    return ui.historyRecent
end

local function remember(id)
    local recent = recentList()
    for i = #recent, 1, -1 do
        if recent[i] == id or type(recent[i]) ~= "number" then table.remove(recent, i) end
    end
    table.insert(recent, 1, id)
    while #recent > RECENT do table.remove(recent) end
end

---------------------------------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------------------------------

-- Short money for the axis: 123g, 12g 34s, 34s 20c, 20c.
local function shortCoins(copper)
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local G, S, C = "|cffffd700g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
    if g >= 100 then return g .. G end
    if g > 0 then return s > 0 and (g .. G .. " " .. s .. S) or (g .. G) end
    if s > 0 then return c > 0 and (s .. S .. " " .. c .. C) or (s .. S) end
    return c .. C
end

-- Whether the last price is a good one: compared with the average of the lowest prices of the scan days.
-- One or two days say nothing about that, and a few percent are the usual noise.
local TREND_DAYS, TREND_NOISE = 3, 5
local function againstAverage(price, average, days)
    if days < TREND_DAYS or not (average and average > 0) then return nil end
    local off = math.floor(math.abs(price - average) / average * 100 + 0.5)
    if off < TREND_NOISE then return L.historyUsual end
    if price < average then return "|cff40c040" .. L.historyBelow:format(off) .. "|r" end
    return "|cffff6060" .. L.historyAbove:format(off) .. "|r"
end

local function nameOf(id)
    return knownName(id) or index.names[id] or ("#" .. id)
end

local function colored(id)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[itemQuality(id) or 1]
    return (color and color.hex or "|cffffffff") .. nameOf(id) .. "|r"
end

local function percent(from, to)
    if not (from and to and from > 0) then return "" end
    local change = (to - from) / from * 100
    if math.abs(change) < 0.5 then return "\194\1770%" end
    return ("%s%d%%"):format(change > 0 and "+" or "", math.floor(change + (change > 0 and 0.5 or -0.5)))
end

---------------------------------------------------------------------------------------------------
-- The plot
---------------------------------------------------------------------------------------------------

-- Widgets are made once and reused; pools hand them out per drawing.
local function pool(make)
    local p = { items = {}, used = 0 }
    function p:get()
        self.used = self.used + 1
        local w = self.items[self.used]
        if not w then
            w = make()
            if not w then -- e.g. no lines on this client
                self.used = self.used - 1
                return nil
            end
            self.items[self.used] = w
        end
        w:Show()
        return w
    end
    function p:reset()
        for i = 1, #self.items do self.items[i]:Hide() end
        self.used = 0
    end
    return p
end

local function hline(plot, y, r, g, b, a)
    local t = plot.textures:get()
    t:SetColorTexture(r, g, b, a)
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
    t:SetSize(plotW, 1)
    return t
end

local function box(plot, x, y, w, h, r, g, b, a)
    local t = plot.textures:get()
    t:SetColorTexture(r, g, b, a)
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", x, y)
    t:SetSize(math.max(1, w), math.max(1, h))
    return t
end

local function segment(plot, x1, y1, x2, y2)
    local line = plot.lines:get()
    if not line then return end
    line:SetStartPoint("BOTTOMLEFT", plot, x1, y1)
    line:SetEndPoint("BOTTOMLEFT", plot, x2, y2)
end

local function label(plot, text, point, x, y, justify, color)
    local f = plot.labels:get()
    color = color or U.THEME.muted
    f:SetTextColor(color[1], color[2], color[3])
    f:ClearAllPoints()
    f:SetPoint(point, plot, "BOTTOMLEFT", x, y)
    f:SetJustifyH(justify or "CENTER")
    f:SetText(text)
    return f
end

local function textWidth(plot, text) -- of a label with this text
    plot.ruler:SetText(text)
    return U.textWidth(plot.ruler, plot.ruler) or #text * 7
end

-- Lower and upper end of the price axis, with some room around the prices.
local function priceRange(days)
    local lo, hi
    for _, d in ipairs(days) do
        lo = (not lo or d.low < lo) and d.low or lo
        hi = (not hi or d.high > hi) and d.high or hi
    end
    local pad = (hi - lo) * 0.12
    if pad == 0 then pad = math.max(1, hi * 0.1) end
    return math.max(0, lo - pad), hi + pad
end

-- Shades the weekends and marks the weekly resets, so that a rhythm of the week shows. Returns the resets.
local function drawWeeks(plot, first, final, slot)
    local resets = weeklyResets(first, final)
    if slot * 7 < MIN_WEEK then return resets end
    for day = first, final do
        local wday = weekday(day)
        if wday == 6 or (wday == 0 and day == first) then
            local length = (wday == 6 and day < final) and 2 or 1
            box(plot, (day - first) * slot, 0, length * slot, plotH, 0.95, 0.90, 0.80, 0.055)
        end
    end
    local c = U.THEME.weekReset
    for _, reset in ipairs(resets) do
        box(plot, (reset.day - first + reset.at) * slot, 0, 1, plotH, c[1], c[2], c[3], c[4])
    end
    return resets
end

-- The weekdays below the chart, as many as there is room for; the day of the reset stands out. Without a
-- known reset they count from Monday.
local function drawWeekdays(plot, first, final, slot, resets)
    local T = U.THEME
    local start = resets[1] and weekday(resets[1].day) or 1
    local room = 0
    for _, name in ipairs(WEEKDAYS) do room = math.max(room, textWidth(plot, name)) end
    for _, set in ipairs(WEEKDAY_SETS) do
        if set.gap * slot >= room + 4 then
            for day = first, final do
                local wday = weekday(day)
                local after = (wday - start) % 7
                if set[after] then
                    local color = (after == 0 and resets[1]) and T.text or T.muted
                    label(plot, WEEKDAYS[wday + 1], "TOP", (day - first + 0.5) * slot, -5, "CENTER", color)
                end
            end
            return
        end
    end
end

-- The days dated below the chart: the first, the last and the days of the weekly resets between them as far
-- as there is room, else one in the middle.
local function datedDays(plot, first, final, slot, resets)
    local dated = { first }
    if final == first then return dated end
    dated[2] = final
    local room = math.max(textWidth(plot, dayText(first)), textWidth(plot, dayText(final))) + 10
    local left, right = first, final
    for _, reset in ipairs(resets) do -- newest first
        if (right - reset.day) * slot >= room and (reset.day - left) * slot >= room then
            dated[#dated + 1] = reset.day
            right = reset.day
        end
    end
    if #dated == 2 and final - first >= 4 then dated[3] = math.floor((first + final) / 2) end
    return dated
end

draw = function(id)
    local plot = panel.plot
    plot.textures:reset()
    plot.lines:reset()
    plot.labels:reset()
    plot.marker:Hide()
    plot.hoverDot:Hide()
    plot.days, plot.resets = nil, nil
    local days, last = history(id)
    if #days == 0 then
        plot.empty:SetText(L.historyNoPrices)
        plot.empty:Show()
        return days, last
    end
    plot.empty:Hide()

    local first = days[1].day
    local final = math.max(days[#days].day, index.lastDay or days[#days].day)
    local span = math.max(1, final - first)
    local slot = plotW / (span + 1)
    local function x(day) return (day - first + 0.5) * slot end
    local lo, hi = priceRange(days)
    local function y(price) return (price - lo) / (hi - lo) * plotH end

    -- Subtle warm grid: four price steps on the left, the weeks, and vertical guides at the ends.
    for i = 0, 3 do
        local price = lo + (hi - lo) * i / 3
        hline(plot, y(price), 0.95, 0.90, 0.80, i == 0 and 0.22 or 0.06)
        label(plot, shortCoins(price), "RIGHT", -8, y(price), "RIGHT")
    end
    local resets = drawWeeks(plot, first, final, slot)
    for _, day in ipairs({ first, final }) do box(plot, x(day), 0, 1, plotH, 0.95, 0.90, 0.80, 0.045) end

    -- Offers as crisp steel-blue bars with a bright top cap, daily min-max range as a soft gold band,
    -- and the lowest price as a gold line with 5x5 nodes.
    local most = 0
    for _, d in ipairs(days) do most = math.max(most, d.offers or 0) end
    local width = math.max(3, math.min(16, slot * 0.6))
    local previous
    for _, d in ipairs(days) do
        local cx = x(d.day)
        if most > 0 and d.offers and d.offers > 0 then
            local bh = math.max(2, d.offers / most * plotH * OFFER_SHARE)
            box(plot, cx - width / 2, 1, width, bh, 0.26, 0.50, 0.82, 0.30)
            box(plot, cx - width / 2, bh, width, 1, 0.44, 0.72, 1.00, 0.70)
        end
        if d.high > d.low then
            box(plot, cx - width / 4, y(d.low), width / 2, y(d.high) - y(d.low), 1, 0.82, 0, 0.22)
        end
        box(plot, cx - 2.5, y(d.low) - 2.5, 5, 5, 1, 0.84, 0.14, 1)
        if previous then segment(plot, x(previous.day), y(previous.low), cx, y(d.low)) end
        previous = d
    end

    -- Below: the weekdays, then the dates.
    drawWeekdays(plot, first, final, slot, resets)
    for _, day in ipairs(datedDays(plot, first, final, slot, resets)) do
        label(plot, dayText(day), "TOP", x(day), -19)
    end

    plot.days, plot.resets, plot.first, plot.slot, plot.y = days, resets, first, slot, y
    return days, last
end

-- The day under the mouse: tooltip, gold vertical hairline and highlighted node.
local function hover(plot)
    if not plot.days then return end
    local left, scale = U.num(plot:GetLeft()), U.num(plot:GetEffectiveScale()) or 1
    local cx = U.num(select(1, U.try(GetCursorPosition)))
    if not (left and cx) then return end
    local slotIndex = math.floor((cx / scale - left) / plot.slot)
    local found
    for _, d in ipairs(plot.days) do
        if d.day - plot.first == slotIndex then found = d end
    end
    if found == plot.hovered then return end
    plot.hovered = found
    if not found then
        plot.marker:Hide()
        plot.hoverDot:Hide()
        if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(plot)) then
            GameTooltip:Hide()
        end
        return
    end
    local px = (found.day - plot.first + 0.5) * plot.slot
    plot.marker:ClearAllPoints()
    plot.marker:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", px, 0)
    plot.marker:SetSize(1, plotH)
    plot.marker:Show()
    plot.hoverDot:ClearAllPoints()
    plot.hoverDot:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", px - 3.5, plot.y(found.low) - 3.5)
    plot.hoverDot:Show()
    GameTooltip:SetOwner(plot, "ANCHOR_RIGHT")
    local wday = weekday(found.day) + 1
    local dayName = type(CALENDAR_WEEKDAY_NAMES) == "table" and U.str(CALENDAR_WEEKDAY_NAMES[wday]) or WEEKDAYS[wday]
    GameTooltip:SetText(dayName .. ", " .. date(L.historyDate, dayTime(found.day)))
    GameTooltip:AddDoubleLine(L.historyLowest, U.coins(found.low), 1, 0.82, 0, 1, 1, 1)
    if found.high > found.low then
        GameTooltip:AddDoubleLine(L.historyHighest, U.coins(found.high), 1, 0.82, 0, 1, 1, 1)
    end
    if found.offers then
        GameTooltip:AddDoubleLine(L.historyOffers, tostring(found.offers), 1, 0.82, 0, 1, 1, 1)
    end
    for _, reset in ipairs(plot.resets) do
        if reset.day == found.day then
            GameTooltip:AddDoubleLine(L.historyReset, date("%H:%M", reset.time), 1, 0.82, 0, 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------------------------------

local function markSelected(line)
    line.selected = line.id ~= nil and line.id == selected
    line.sel:SetShown(line.selected)
    line.selBar:SetShown(line.selected)
end

local function showItem(id)
    selected = id
    for _, line in ipairs(panel.rows) do markSelected(line) end
    if panel.hasItem ~= (id ~= nil) then -- without an item the chart card takes the room of the other two
        panel.hasItem = id ~= nil
        layout(panel.roomW, panel.roomH)
    end
    panel.headerCard:SetShown(id ~= nil)
    if not id then
        panel.footCard:Hide()
        panel.item:Hide()
        panel.searchBtn:Hide()
        panel.title:SetText("")
        panel.summary:SetText("")
        panel.change:SetText("")
        panel.plot.textures:reset()
        panel.plot.lines:reset()
        panel.plot.labels:reset()
        panel.plot.hoverDot:Hide()
        panel.plot.days = nil
        panel.plot.empty:SetText(hasData() and L.historyHint or L.noAuctionator)
        panel.plot.empty:Show()
        return
    end
    U.try(C_Item and C_Item.RequestLoadItemDataByID, id)
    remember(id)
    panel.item:Show()
    panel.searchBtn:Show()
    U.setIcon(panel.item.icon, U.num(U.try(C_Item and C_Item.GetItemIconByID, id)), itemQuality(id))
    panel.title:SetText(colored(id))
    local days, last = draw(id)
    panel.footCard:SetShown(#days > 0)
    local liveP, liveSrc = livePriceQuote(id)
    if #days == 0 then
        if liveP and liveSrc then
            panel.summary:SetText(liveSrc .. ": " .. U.coins(liveP))
        else
            panel.summary:SetText("")
        end
        panel.change:SetText("")
        return
    end
    local newest = days[#days]
    local sum, lowest, highest = 0, nil, nil
    for _, d in ipairs(days) do
        sum = sum + d.low
        lowest = (not lowest or d.low < lowest) and d.low or lowest
        highest = (not highest or d.low > highest) and d.low or highest
    end
    local sumTxt = L.historyLast:format(dayText(newest.day), U.coins(last or newest.low))
    local trend = againstAverage(last or newest.low, sum / #days, #days)
    if trend then sumTxt = sumTxt .. "  ·  " .. trend end
    if liveP and liveSrc and liveSrc ~= "Auctionator" then
        sumTxt = sumTxt .. "  ·  " .. liveSrc .. ": " .. U.coins(liveP)
    end
    panel.summary:SetText(sumTxt)
    panel.change:SetText(L.historyStats:format(#days, shortCoins(lowest), shortCoins(highest),
        shortCoins(sum / #days), percent(days[1].low, newest.low)))
end

local function maxOffset()
    return math.max(0, #results - resultRows)
end

local function refreshResults()
    offset = math.max(0, math.min(offset, maxOffset()))
    for i = 1, #panel.rows do
        local line = panel.rows[i]
        local id = i <= resultRows and results[offset + i] or nil
        line.id = id
        if id then
            U.setIcon(line.icon, U.num(U.try(C_Item and C_Item.GetItemIconByID, id)), itemQuality(id))
            line.name:SetText(colored(id))
            local price = lastPrice(id)
            line.price:SetText(price and shortCoins(price) or "")
            line.stripe:SetShown((offset + i) % 2 == 0)
            markSelected(line)
            line:Show()
        else
            line:Hide()
        end
    end
    if panel.slider then
        panel.slider.quiet = true
        panel.slider:SetMinMaxValues(0, maxOffset())
        panel.slider:SetValue(offset)
        panel.slider.quiet = false
        panel.slider:SetShown(maxOffset() > 0)
        U.updateThumb(panel.slider, resultRows, #results)
    end
end

-- Items a search by name cannot find yet: names still on their way, or never sent by the server.
local function nameNote()
    if #index.waiting > 0 then return " \194\183 " .. L.historyLoading:format(#index.waiting) end
    if index.unnamed > 0 then return " \194\183 " .. L.historyUnnamed:format(index.unnamed) end
    return ""
end

local function syncSearchBox()
    if not (panel and panel.box) then return end
    local empty = (panel.box:GetText() or "") == ""
    if panel.placeholder then panel.placeholder:SetShown(empty) end
    if panel.clearBtn then panel.clearBtn:SetShown(not empty) end
end

-- Fills the result list from the search box; an empty box lists the recently viewed items.
local function search()
    if not panel then return end
    syncSearchBox()
    ensureIndex()
    priceCache = {}
    local text = panel.box:GetText() or ""
    local found, total, byId = find(text)
    local note = byId and "" or nameNote()
    -- Names still loading or a new scan ask the same again: the list stays where the player scrolled it.
    local asked = text .. "\0" .. (category and C.path(category) or "") .. "\0" .. sortMode()
    if asked ~= searched then searched, offset = asked, 0 end
    if not hasData() then
        results = {}
        panel.status:SetText("")
    elseif found then
        results = found
        if index.building then
            panel.status:SetText(L.historyIndexing:format(0, index.expected or #index.ids))
        elseif total > #found then
            panel.status:SetText(L.historyMore:format(total, #found) .. note)
        else
            panel.status:SetText(L.historyHits:format(total) .. note)
        end
        if #found == 1 and found[1] ~= selected then showItem(found[1]) end
    else
        results = {}
        for _, id in ipairs(recentList()) do results[#results + 1] = id end
        panel.status:SetText(#results > 0 and L.historyRecent or L.historyTyping)
    end
    panel.sortBtn:SetEnabled(found ~= nil) -- recently viewed items stay in the order they were viewed
    refreshResults()
end

local function updateCategoryButton()
    if panel and panel.categoryBtn then panel.categoryBtn:SetText(category and C.path(category) or L.categoryAll) end
end

-- Limits the search to an auction house category (a node of ns.categories), or lifts the limit with nil.
local function setCategory(node)
    if category == node then return end
    category = node
    updateCategoryButton()
    search()
end

local function rowEnter(line)
    if not line.id then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, line.id) then GameTooltip:SetText(nameOf(line.id)) end
    local _, last = history(line.id)
    if last and last > 0 then GameTooltip:AddLine(L.historyLastPrice:format(U.coins(last)), 1, 1, 1) end
    GameTooltip:AddLine(L.historyRowHint, 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function rowClick(line)
    if not line.id then return end
    if IsModifiedClick and IsModifiedClick() then
        if HandleModifiedItemClick then HandleModifiedItemClick(U.itemLink({ id = line.id })) end
        return
    end
    showItem(line.id)
end

local function buildResultRow(index_)
    local line = CreateFrame("Button", nil, panel.list)
    line:SetSize(listWidth - 14, ROW_HEIGHT)
    line:SetPoint("TOPLEFT", panel.list, "TOPLEFT", 3, -3 - (index_ - 1) * ROW_HEIGHT)
    U.rowArt(line)
    line.icon = U.itemIcon(line, ROW_HEIGHT - 6)
    line.icon:SetPoint("LEFT", line, "LEFT", 6, 0)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.price = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.price:SetPoint("RIGHT", line, "RIGHT", -6, 0)
    line.price:SetJustifyH("RIGHT")
    line.name:SetPoint("LEFT", line.icon, "RIGHT", 7, 0)
    line.name:SetPoint("RIGHT", line.price, "LEFT", -6, 0)
    line.name:SetJustifyH("LEFT")
    line.name:SetWordWrap(false)
    line:SetScript("OnEnter", rowEnter)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    line:SetScript("OnClick", rowClick)
    return line
end

-- Fits the panel to its size (width and height of the room the window gives it): a wider result list
-- up to a point, as many result rows as fit, and the plot takes the rest.
layout = function(width, height)
    if not panel then return end
    width, height = U.num(width) or DEFAULT_W, U.num(height) or DEFAULT_H
    listWidth = math.floor(math.max(220, math.min(340, 236 + (width - DEFAULT_W) / 4)))
    local right = listWidth + GAP -- the left edge of the right column
    local rightW = math.max(240, width - right)
    local listH = math.max(ROW_HEIGHT + 6, height - LIST_TOP - STATUS)
    panel.roomW, panel.roomH = width, height
    local above, below = HEADER + GAP_V, FOOT + GAP_V
    if not selected then above, below = 0, 0 end
    local insetH = math.max(80 + PLOT_PAD_TOP + PLOT_PAD_BOTTOM, height - above - below)
    plotW = math.max(120, math.floor(rightW - AXIS - PLOT_PAD_RIGHT))
    plotH = math.max(80, math.floor(insetH - PLOT_PAD_TOP - PLOT_PAD_BOTTOM))
    resultRows = math.max(1, math.floor((listH - 6) / ROW_HEIGHT))

    panel.searchWrap:SetSize(listWidth, SEARCH_H)
    panel.categoryBtn:SetWidth(listWidth - SORT_W - 4)
    panel.sortBtn:ClearAllPoints()
    panel.sortBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", listWidth - SORT_W, -(SEARCH_H + 4))
    panel.list:SetSize(listWidth, listH)
    for i = #panel.rows + 1, resultRows do panel.rows[i] = buildResultRow(i) end
    for _, line in ipairs(panel.rows) do line:SetWidth(listWidth - 14) end
    panel.status:ClearAllPoints()
    panel.status:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -LIST_TOP - listH - 4)
    panel.status:SetWidth(listWidth)

    panel.headerCard:ClearAllPoints()
    panel.headerCard:SetPoint("TOPLEFT", panel, "TOPLEFT", right, 0)
    panel.headerCard:SetSize(rightW, HEADER)

    panel.frame:ClearAllPoints()
    panel.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", right, -above)
    panel.frame:SetSize(rightW, insetH)
    local plot = panel.plot
    plot:ClearAllPoints()
    plot:SetPoint("TOPLEFT", panel.frame, "TOPLEFT", AXIS, -PLOT_PAD_TOP)
    plot:SetSize(plotW, plotH)
    plot.empty:SetWidth(rightW - 40)

    panel.footCard:ClearAllPoints()
    panel.footCard:SetPoint("TOPLEFT", panel, "TOPLEFT", right, -(above + insetH + GAP_V))
    panel.footCard:SetSize(rightW, FOOT)
    refreshResults()
    if selected and panel:IsShown() then draw(selected) end
end

local function buildSearchBox()
    local T = U.THEME
    local wrap = CreateFrame("Frame", nil, panel)
    wrap:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    wrap:SetSize(listWidth, SEARCH_H)
    wrap:EnableMouse(true)
    wrap.box = U.frameBox(wrap, T.input, T.border)

    local glass = wrap:CreateTexture(nil, "ARTWORK")
    glass:SetSize(12, 12)
    glass:SetPoint("LEFT", wrap, "LEFT", 8, 0)
    if U.hasAtlas(U.MAGNIFIER) then
        glass:SetAtlas(U.MAGNIFIER)
    else
        glass:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
        glass:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    glass:SetVertexColor(T.muted[1], T.muted[2], T.muted[3], 0.9)

    local clear = CreateFrame("Button", nil, wrap)
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", wrap, "RIGHT", -4, 0)
    local clearText = clear:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    clearText:SetPoint("CENTER", clear, "CENTER", 0, 0)
    clearText:SetText("\195\151")
    clearText:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
    clear:SetScript("OnEnter", function() clearText:SetTextColor(T.gold[1], T.gold[2], T.gold[3]) end)
    clear:SetScript("OnLeave", function() clearText:SetTextColor(T.muted[1], T.muted[2], T.muted[3]) end)
    clear:Hide()

    local box = CreateFrame("EditBox", nil, wrap)
    box:SetPoint("TOPLEFT", wrap, "TOPLEFT", 26, -2)
    box:SetPoint("BOTTOMRIGHT", wrap, "BOTTOMRIGHT", -22, 2)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextColor(T.text[1], T.text[2], T.text[3])
    box:SetAutoFocus(false)

    local placeholder = wrap:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    placeholder:SetPoint("LEFT", box, "LEFT", 0, 0)
    placeholder:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    placeholder:SetJustifyH("LEFT")
    placeholder:SetWordWrap(false)
    placeholder:SetText(L.historySearch)
    placeholder:SetTextColor(T.dim[1], T.dim[2], T.dim[3])

    box:SetScript("OnEditFocusGained", function() wrap.box:setBorder(T.borderHi) end)
    box:SetScript("OnEditFocusLost", function() wrap.box:setBorder(T.border) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self)
        -- The item on screen stays if the search still lists it, else the first hit opens.
        local open = results[1]
        for _, id in ipairs(results) do
            if id == selected then open = id break end
        end
        if open then showItem(open) end
        self:ClearFocus()
    end)
    -- Up/Down arrow keyboard navigation through search results
    -- OnArrowPressed is the edit box's own script for the arrow keys (Blizzard's auto complete uses it).
    box:SetScript("OnArrowPressed", function(_, key)
        if (key ~= "DOWN" and key ~= "UP") or #results == 0 then return end
        local idx = 0
        for i, id in ipairs(results) do
            if id == selected then idx = i break end
        end
        if key == "DOWN" then
            idx = (idx % #results) + 1
        else
            idx = idx <= 1 and #results or (idx - 1)
        end
        if idx - 1 < offset then
            offset = idx - 1
            refreshResults()
        elseif idx > offset + resultRows then
            offset = idx - resultRows
            refreshResults()
        end
        showItem(results[idx])
    end)
    box:SetScript("OnTextChanged", function() search() end)
    wrap:SetScript("OnMouseDown", function() box:SetFocus() end)
    clear:SetScript("OnClick", function()
        box:SetText("")
        search()
    end)

    panel.searchWrap = wrap
    panel.placeholder = placeholder
    panel.clearBtn = clear
    panel.box = box
end

-- Entries of one menu level; a category with subcategories opens a submenu whose first entry picks the
-- whole category (an entry with a submenu may not be clickable itself).
local function fillCategoryMenu(menu, nodes)
    for _, node in ipairs(nodes) do
        local entry = menu:CreateButton(node.name, function() setCategory(node) end)
        if #node.children > 0 then
            entry:CreateButton(L.categoryAllOf:format(node.name), function() setCategory(node) end)
            fillCategoryMenu(entry, node.children)
        end
    end
end

local function sortLabel()
    return ({ name = L.sortName, low = L.sortPriceLow, high = L.sortPriceHigh })[sortMode()]
end

local function openCategoryMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
        root:CreateButton(L.categoryAll, function() setCategory(nil) end)
        fillCategoryMenu(root, C.tree())
    end)
end

-- The category picker under the search box: shows the chosen category, opens the auction house's category
-- list as a menu; a right-click goes back to all categories.
local function buildCategoryButton()
    local T = U.THEME
    local button = U.flatButton(panel, "ghost", { font = "GameFontHighlightSmall" })
    button:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -(SEARCH_H + 4))
    button:SetSize(listWidth - SORT_W - 4, CATEGORY_H)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", button, "LEFT", 8, 0)
    button.label:SetPoint("RIGHT", button, "RIGHT", -18, 0)
    button.label:SetJustifyH("LEFT")
    local arrow = button:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow") -- points to the right
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", button, "RIGHT", -4, 0)
    if arrow.SetRotation then arrow:SetRotation(-math.pi / 2) end
    button:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then setCategory(nil) else openCategoryMenu(self) end
    end)
    button.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.categoryTitle)
        GameTooltip:AddLine(L.categoryHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    button.onLeaveExtra = function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    panel.categoryBtn = button
    updateCategoryButton()

    -- The sort order next to it: a click goes on to the next one.
    local sort = U.flatButton(panel, "ghost", { font = "GameFontHighlightSmall" })
    sort:SetSize(SORT_W, CATEGORY_H)
    sort:SetText(sortLabel())
    sort:SetScript("OnClick", function(self)
        local current = sortMode()
        for i, mode in ipairs(SORT_MODES) do
            if mode == current then U.settings().historySort = SORT_MODES[i % #SORT_MODES + 1] break end
        end
        self:SetText(sortLabel())
        search()
    end)
    sort.onEnterExtra = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.sortTitle)
        if not self:IsEnabled() then GameTooltip:AddLine(L.sortRecentHint, 1, 0.78, 0.25, true) end
        GameTooltip:AddLine(L.sortHint, 1, 1, 1, true)
        GameTooltip:Show()
    end
    sort.onLeaveExtra = function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    panel.sortBtn = sort
end

local function build(parent, content)
    local T = U.THEME
    panel = CreateFrame("Frame", nil, parent)
    panel:SetPoint("TOPLEFT", parent, "TOPLEFT", content.left, content.top)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", content.right, content.bottom)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - (tonumber(delta) or 0) * 3
        refreshResults()
    end)
    panel:Hide()

    buildSearchBox()
    buildCategoryButton()

    -- Left column: dark result list card with a slim scrollbar.
    panel.list = CreateFrame("Frame", nil, panel)
    panel.list:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -LIST_TOP)
    panel.list.box = U.frameBox(panel.list, T.panel, T.borderSubtle)
    panel.rows = {}
    for i = 1, resultRows do panel.rows[i] = buildResultRow(i) end
    panel.slider = U.modernSlider(panel.list, 6, function(value)
        offset = math.floor((tonumber(value) or 0) + 0.5)
        refreshResults()
    end)
    panel.slider:SetPoint("TOPRIGHT", panel.list, "TOPRIGHT", -3, -3)
    panel.slider:SetPoint("BOTTOMRIGHT", panel.list, "BOTTOMRIGHT", -3, 3)

    panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.status:SetJustifyH("LEFT")
    panel.status:SetWordWrap(false)
    panel.status:SetTextColor(T.dim[1], T.dim[2], T.dim[3])

    -- Right column top: elevated item header card with icon, title, last seen and Search AH button.
    local headerCard = CreateFrame("Frame", nil, panel)
    headerCard.box = U.frameBox(headerCard, T.card, T.borderSubtle)
    panel.headerCard = headerCard

    local item = CreateFrame("Button", nil, headerCard)
    item:SetSize(34, 34)
    item:SetPoint("LEFT", headerCard, "LEFT", 9, 0)
    item.icon = U.itemIcon(item, 34)
    item.icon:SetPoint("TOPLEFT", item, "TOPLEFT")
    local itemHl = U.solid(item, "HIGHLIGHT", T.hover, 1)
    itemHl:SetAllPoints()
    item:SetScript("OnEnter", function(self)
        if not selected then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetItemByID, GameTooltip, selected)
        GameTooltip:AddLine(L.historyIconHint, 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    item:SetScript("OnLeave", function() GameTooltip:Hide() end)
    item:SetScript("OnClick", function()
        if not selected then return end
        if IsModifiedClick and IsModifiedClick() then
            if HandleModifiedItemClick then HandleModifiedItemClick(U.itemLink({ id = selected })) end
        else
            U.searchRows({ { id = selected } })
        end
    end)
    item:Hide()
    panel.item = item

    local searchBtn = U.flatButton(headerCard, "ghost", { icon = U.MAGNIFIER, iconSize = 11, font = "GameFontHighlightSmall" })
    searchBtn:SetText(L.searchAH)
    searchBtn:SetSize(U.fitButton(searchBtn, 92, 72, 11), 22)
    searchBtn:SetPoint("RIGHT", headerCard, "RIGHT", -10, 0)
    searchBtn:SetScript("OnClick", function()
        if selected then U.searchRows({ { id = selected } }) end
    end)
    searchBtn:Hide()
    panel.searchBtn = searchBtn

    panel.title = headerCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.title:SetPoint("TOPLEFT", item, "TOPRIGHT", 10, -1)
    panel.title:SetPoint("RIGHT", searchBtn, "LEFT", -10, 0)
    panel.title:SetJustifyH("LEFT")
    panel.title:SetWordWrap(false)
    panel.summary = headerCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.summary:SetPoint("TOPLEFT", item, "TOPRIGHT", 10, -20)
    panel.summary:SetPoint("RIGHT", searchBtn, "LEFT", -10, 0)
    panel.summary:SetJustifyH("LEFT")
    panel.summary:SetWordWrap(false)
    panel.summary:SetTextColor(T.muted[1], T.muted[2], T.muted[3])

    -- Right column middle: chart card.
    panel.frame = CreateFrame("Frame", nil, panel)
    panel.frame.box = U.frameBox(panel.frame, T.panel, T.borderSubtle)
    local plot = CreateFrame("Frame", nil, panel.frame)
    plot:EnableMouse(true)
    plot.textures = pool(function()
        local t = plot:CreateTexture(nil, "ARTWORK")
        return t
    end)
    plot.lines = pool(function()
        local line = U.try(plot.CreateLine, plot, nil, "OVERLAY")
        if not line then return nil end
        line:SetThickness(2)
        line:SetColorTexture(1, 0.82, 0.12, 0.95)
        return line
    end)
    plot.labels = pool(function()
        return plot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    end)
    plot.ruler = plot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- measures labels, never shown
    plot.ruler:Hide()
    plot.marker = plot:CreateTexture(nil, "OVERLAY")
    plot.marker:SetColorTexture(1, 0.85, 0.35, 0.55)
    plot.marker:Hide()
    plot.hoverDot = plot:CreateTexture(nil, "OVERLAY")
    plot.hoverDot:SetSize(7, 7)
    plot.hoverDot:SetColorTexture(1, 0.92, 0.45, 1)
    plot.hoverDot:Hide()
    plot.empty = plot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    plot.empty:SetPoint("CENTER", panel.frame, "CENTER", 0, 0)
    plot.empty:SetSpacing(4)
    plot.empty:SetTextColor(T.dim[1], T.dim[2], T.dim[3])
    local function clearPlotHover(self)
        self:SetScript("OnUpdate", nil)
        self.hovered = nil
        self.marker:Hide()
        self.hoverDot:Hide()
        if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then
            GameTooltip:Hide()
        end
    end
    plot:SetScript("OnEnter", function(self) self:SetScript("OnUpdate", hover) end)
    plot:SetScript("OnLeave", clearPlotHover)
    plot:SetScript("OnHide", clearPlotHover)
    panel.plot = plot

    -- Right column bottom: the statistics, and a "?" that explains the marks of the chart.
    local footCard = CreateFrame("Frame", nil, panel)
    footCard.box = U.frameBox(footCard, T.noteBar, T.borderSubtle)
    panel.footCard = footCard

    panel.change = footCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.change:SetPoint("LEFT", footCard, "LEFT", 10, 0)
    panel.change:SetPoint("RIGHT", footCard, "RIGHT", -28, 0)
    panel.change:SetJustifyH("LEFT")
    panel.change:SetWordWrap(false)
    panel.change:SetTextColor(T.text[1], T.text[2], T.text[3])
    local help = CreateFrame("Frame", nil, footCard)
    help:SetSize(20, 20)
    help:SetPoint("RIGHT", footCard, "RIGHT", -5, 0)
    help:EnableMouse(true)
    help.label = help:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    help.label:SetPoint("CENTER", help, "CENTER", 0, 0)
    help.label:SetText("?")
    help:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(L.priceHistory)
        for _, text in ipairs({ L.historyLegendLine, L.historyLegendBand, L.historyLegendBars, L.historyLegendReset,
                                L.historyLegendWeekend, L.historyNote }) do
            GameTooltip:AddLine(text, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    help:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    panel.help = help

    layout(DEFAULT_W, DEFAULT_H)
    return panel
end

---------------------------------------------------------------------------------------------------
-- What Lists.lua and the slash command use
---------------------------------------------------------------------------------------------------

ns.history = {
    build = build,
    layout = function(width, height) layout(width, height) end,
    search = search,
    setCategory = setCategory,
    category = function() return category end,
    show = function()
        panel:Show()
        search()
        showItem(selected or recentList()[1]) -- the item viewed last, so the tab does not open empty
    end,
    hide = function() if panel then panel:Hide() end end,
    -- Opens an item (by ID) or puts a text into the search box.
    open = function(what)
        -- An old category would hide what was asked for.
        setCategory(nil)
        if type(what) == "number" then
            -- An old search could pick another item by itself; the list shows the recently viewed.
            panel.box:SetText("")
            showItem(what)
            search()
        elseif type(what) == "string" and what ~= "" then
            panel.box:SetText(what)
            search()
        end
    end,
    -- Picks a named item with the richest multi-day history for automated screenshots (/wtf capture).
    pickSample = function()
        if selected then
            local days = history(selected)
            if #days > 0 then return selected end
        end
        if #index.ids == 0 then buildIndex(true) end
        local ids = {}
        for i, id in ipairs(index.ids) do ids[i] = id end
        table.sort(ids) -- the same pick every time
        local bestId, bestScore = nil, 0
        for i = 1, math.min(#ids, 600) do
            local id = ids[i]
            local days = history(id)
            if #days > 0 then
                local named = knownName(id) ~= nil and 1000 or 0
                local score = named + #days
                if score > bestScore then
                    bestId, bestScore = id, score
                    if named > 0 and #days >= 14 then break end
                end
            end
        end
        if bestId then
            setCategory(nil)
            panel.box:SetText("")
            showItem(bestId)
            search()
        end
        return bestId
    end,
}

-- A shift-click on an item while the search box has the focus puts the item into it, as the profession
-- window's search does. The game inserts links into its own boxes only; this runs after it.
local function linkInserted(text)
    if not (panel and panel:IsShown() and panel.box:HasFocus() and U.str(text)) then return end
    local id = tonumber(text:match("item:(%d+)"))
    if not id then return end
    setCategory(nil)
    panel.box:SetText(nameOf(id))
    panel.box:ClearFocus()
    showItem(id)
    search()
end

-- Names arrive in bursts; search again once for a burst.
refreshSoon = function()
    if not (panel and panel:IsShown()) or refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.5, function()
        refreshQueued = false
        if panel:IsShown() then ns.perf.run("history.search", search) end
    end)
end

-- Auctionator has stored a scan: new items for the index, new days for the plot. The event can come twice for
-- one visit, so it waits a moment.
local scanQueued = false
local function scanStored()
    scanQueued = false
    index.stale = true
    if panel and panel:IsShown() then
        search()
        if selected then showItem(selected) end
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "GET_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_CLOSED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        pcall(events.RegisterEvent, events, event)
    end
end
events:SetScript("OnEvent", ns.perf.events("history", function(_, event, id)
    if event == "PLAYER_LOGIN" then
        if hooksecurefunc then
            if type(ChatFrameUtil) == "table" and ChatFrameUtil.InsertLink then
                pcall(hooksecurefunc, ChatFrameUtil, "InsertLink", linkInserted)
            elseif ChatEdit_InsertLink then
                pcall(hooksecurefunc, "ChatEdit_InsertLink", linkInserted)
            end
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        id = U.num(id)
        local db, sync = database(), syncStore()
        local knownInSource = (db and type(db[tostring(id)]) == "table") or (sync and type(sync.items[id]) == "string")
        if not (id and knownInSource and index.lower[id] == nil) then return end
        local name = U.str(U.try(C_Item and C_Item.GetItemNameByID, id))
        if not name then return end
        setName(id, name)
        refreshSoon()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if scanQueued then return end
        scanQueued = true
        C_Timer.After(0.5, ns.perf.wrap("history.scan", scanStored))
    end
end))
