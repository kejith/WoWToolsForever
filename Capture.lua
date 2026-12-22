-- Automated in-game screenshot capture for documentation and release previews (/wtf capture).
-- Cycles through the tabs with lists (Shopping, Crafting) plus the Prices graph, triggers Screenshot() in PNG format,
-- and records exact normalized frame coordinates + local wall-clock timestamps into
-- WoWToolsForever_Account.captureManifest so scripts/screenshots.py can crop and collect them.
local _, ns = ...
local L = ns.L

local Capture = {}
ns.Capture = Capture

local SETTLE_DELAY = 0.30   -- wait for layout, icons & chart textures to render
local MIN_SHOT_GAP = 1.25   -- WoWScrnShot_MMDDYY_HHMMSS.png has 1-second filename granularity
local EVENT_TIMEOUT = 4.0   -- fallback if SCREENSHOT_SUCCEEDED/FAILED never fires

local state = nil

local function say(key, ...)
    local text = L[key] or key
    if select("#", ...) > 0 then text = text:format(...) end
    print("|cffffd100WoW Tools Forever:|r " .. text)
end

local function getCVar(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, val = pcall(C_CVar.GetCVar, name)
        if ok then return val end
    end
    if GetCVar then
        local ok, val = pcall(GetCVar, name)
        if ok then return val end
    end
    return nil
end

local function setCVar(name, value)
    if C_CVar and C_CVar.SetCVar then
        pcall(C_CVar.SetCVar, name, value)
    elseif SetCVar then
        pcall(SetCVar, name, value)
    end
end

local function nowClock()
    return (GetTime and GetTime()) or 0
end

local function nowWall()
    return (date and date("%Y-%m-%d %H:%M:%S")) or ""
end

local function nowEpoch()
    return (time and time()) or 0
end

local function screenSize()
    if GetPhysicalScreenSize then
        local ok, w, h = pcall(GetPhysicalScreenSize)
        if ok and w and h then return w, h end
    end
    return 0, 0
end

local function captureBox(target)
    if not target then return nil end
    local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 0
    local uiH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 0
    local uiScale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    local screenW = uiW * uiScale
    local screenH = uiH * uiScale
    if screenW <= 0 or screenH <= 0 then return nil end

    local fScale = (target.GetEffectiveScale and target:GetEffectiveScale()) or uiScale
    local left = target.GetLeft and target:GetLeft()
    local bottom = target.GetBottom and target:GetBottom()
    local width = target.GetWidth and target:GetWidth()
    local height = target.GetHeight and target:GetHeight()
    if not (left and bottom and width and height) or width <= 0 or height <= 0 then
        return nil
    end

    return {
        x0 = (left * fScale) / screenW,
        x1 = ((left + width) * fScale) / screenW,
        y0 = (bottom * fScale) / screenH,
        y1 = ((bottom + height) * fScale) / screenH,
        left = left, bottom = bottom, width = width, height = height,
        scale = fScale, uiScale = uiScale,
    }
end

local function sanitizeName(key)
    local s = tostring(key or "view"):lower():gsub("[^a-z0-9]+", "-"):gsub("^-+", ""):gsub("-+$", "")
    return s ~= "" and s or "view"
end

local function restore(s)
    if s.prevFormat ~= nil then
        setCVar("screenshotFormat", s.prevFormat)
    end
    if ns.listsCapture and ns.listsCapture.restore then
        ns.listsCapture.restore(s.prevShown, s.prevTab)
    end
end

local function finish(cancelled)
    local s = state
    if not s then return end
    state = nil
    restore(s)
    if type(WoWToolsForever_Account) ~= "table" then
        WoWToolsForever_Account = {}
    end
    s.manifest.finished = nowWall()
    s.manifest.finishedEpoch = nowEpoch()
    s.manifest.cancelled = cancelled and true or nil
    WoWToolsForever_Account.captureManifest = s.manifest
    if cancelled then
        say("captureCancelled")
    else
        say("captureDone", s.succeeded, #s.views)
    end
end

local step

local function onShotFinished(ok)
    local s = state
    if not s or not s.awaiting then return end
    s.awaiting = false
    s.token = s.token + 1
    local entry = s.currentEntry
    if entry then
        entry.after = nowWall()
        entry.afterEpoch = nowEpoch()
        entry.ok = ok and true or false
        if ok then s.succeeded = s.succeeded + 1 end
        s.manifest.shots[#s.manifest.shots + 1] = entry
        s.currentEntry = nil
    end
    s.index = s.index + 1
    if s.index > #s.views then
        finish(false)
    else
        step()
    end
end

local function showView(view)
    local api = ns.listsCapture
    if not api then return nil end
    if view.kind == "history" then
        return api.showHistoryTab(view.item)
    end
    return api.showTab(view.key)
end

step = function()
    local s = state
    if not s then return end
    local view = s.views[s.index]
    if not view then
        finish(false)
        return
    end
    local target = showView(view)
    local elapsed = nowClock() - s.lastShotAt
    local delay = SETTLE_DELAY
    if s.lastShotAt > 0 and elapsed < MIN_SHOT_GAP then
        delay = math.max(delay, MIN_SHOT_GAP - elapsed)
    end
    local myToken = s.token + 1
    s.token = myToken

    C_Timer.After(delay, function()
        if not state or state ~= s or s.token ~= myToken then return end
        s.lastShotAt = nowClock()
        s.awaiting = true
        s.currentEntry = {
            name = view.name,
            before = nowWall(),
            beforeEpoch = nowEpoch(),
            box = captureBox(target),
        }
        if type(Screenshot) == "function" then
            pcall(Screenshot)
        else
            onShotFinished(false)
            return
        end
        local waitToken = s.token
        C_Timer.After(EVENT_TIMEOUT, function()
            if state == s and s.awaiting and s.token == waitToken then
                onShotFinished(false)
            end
        end)
    end)
end

local function buildViews(arg)
    local api = ns.listsCapture
    if not api then return {} end
    local available = api.tabKeys() or {}
    local wantFilter = {}
    local hasFilter = false
    for word in (arg or ""):gmatch("%S+") do
        wantFilter[word:lower()] = true
        hasFilter = true
    end

    local views = {}
    for _, key in ipairs(available) do
        local name = sanitizeName(key)
        if not hasFilter or wantFilter[key:lower()] or wantFilter[name] then
            views[#views + 1] = { kind = "list", key = key, name = "list-" .. name }
        end
    end
    if ns.history and (not hasFilter or wantFilter["prices"] or wantFilter["history"] or wantFilter["price"] or wantFilter["price-history"]) then
        local itemArg = tonumber(arg)
        views[#views + 1] = { kind = "history", name = "price-history", item = itemArg }
    end
    return views
end

function Capture.IsRunning()
    return state ~= nil
end

function Capture.Stop()
    if state then finish(true) end
end

function Capture.Start(arg)
    local trimmed = strtrim and strtrim(arg or "") or (arg or ""):match("^%s*(.-)%s*$")
    local lower = trimmed:lower()
    if lower == "stop" or lower == "cancel" then
        if state then finish(true) else say("captureIdle") end
        return
    end
    if state then
        say("captureRunning")
        return
    end
    if type(Screenshot) ~= "function" then
        say("captureUnavailable")
        return
    end
    local views = buildViews(trimmed)
    if #views == 0 then
        say("captureNothing")
        return
    end

    local physW, physH = screenSize()
    local prevFormat = getCVar("screenshotFormat")
    if prevFormat and prevFormat:lower() ~= "png" then
        setCVar("screenshotFormat", "png")
    end

    local api = ns.listsCapture
    state = {
        views = views,
        index = 1,
        succeeded = 0,
        lastShotAt = 0,
        awaiting = false,
        token = 0,
        prevFormat = prevFormat,
        prevShown = api and api.isShown() or false,
        prevTab = api and api.getTab() or nil,
        manifest = {
            addon = "WoWToolsForever",
            version = ns.version or "",
            locale = GetLocale and GetLocale() or "enUS",
            started = nowWall(),
            startedEpoch = nowEpoch(),
            screenW = physW,
            screenH = physH,
            shots = {},
        },
    }

    say("captureStart", #views)
    step()
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        pcall(events.RegisterEvent, events, event)
    end
end
events:SetScript("OnEvent", function(_, event)
    if event == "SCREENSHOT_SUCCEEDED" then
        onShotFinished(true)
    elseif event == "SCREENSHOT_FAILED" then
        onShotFinished(false)
    end
end)

if ns.commands then
    ns.commands.capture = Capture.Start
end
