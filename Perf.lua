-- Performance log (/wtf perf on|off|reset): how long the addon's own work takes, and what a slow frame was busy
-- with. The game's profiler only knows the total of an addon; this names the part.
--
-- Off by default, and then perf.run only calls the function. While it is on, each login or /reload records one
-- session into WoWToolsForever_Account.perf, which the client writes on /reload and logout:
--   labels[label] = { n, sum, max, over1, over5, over10 } (ms; a label includes the labels measured inside it)
--   frames = the same per frame with measured work, slow = the last frames over SLOW_MS with what they did
--   native = frames over 1, 5 and 10 ms as the game's own profiler counted them for this addon: if it counts
--            clearly more than `frames`, the time goes somewhere that is not measured here
-- scripts/perf_report.py prints it. Labels are fixed names and event names, never game data or names of players.
local ADDON_NAME, ns = ...

local perf = {}
ns.perf = perf

local MAX_SESSIONS = 5
local MAX_SLOW = 200
local SLOW_MS = 5
local MIN_NAMED_MS = 0.1 -- shorter parts are left out of the text of a slow frame
local REPORT_LINES = 8

local clock = debugprofilestop -- milliseconds with fractions
local session, startedAt, nativeBase
local frameAt        -- GetTime() of the frame being measured; it stands still within a frame
local finished = {}  -- outermost measurements of that frame: { id, label, ms, parts }
local lastID = 0

local function round(ms)
    return math.floor(ms * 1000 + 0.5) / 1000
end

local function newStat()
    return { n = 0, sum = 0, max = 0, over1 = 0, over5 = 0, over10 = 0 }
end

local function add(stat, ms)
    stat.n, stat.sum = stat.n + 1, stat.sum + ms
    if ms > stat.max then stat.max = ms end
    if ms > 1 then stat.over1 = stat.over1 + 1 end
    if ms > 5 then stat.over5 = stat.over5 + 1 end
    if ms > 10 then stat.over10 = stat.over10 + 1 end
end

-- "refresh 12.3 (quests 6.1, reputation 4.0), event.BAG_UPDATE_DELAYED 0.4", the longest first.
local function describe(list)
    table.sort(list, function(a, b) return a.ms > b.ms end)
    local out = {}
    for _, m in ipairs(list) do
        if m.ms < MIN_NAMED_MS then break end
        local parts = m.parts and describe(m.parts) or ""
        out[#out + 1] = ("%s %.1f"):format(m.label, m.ms) .. (parts ~= "" and " (" .. parts .. ")" or "")
    end
    return table.concat(out, ", ")
end

local function closeFrame()
    if #finished == 0 then return end
    local ms = 0
    for _, m in ipairs(finished) do ms = ms + m.ms end
    add(session.frames, ms)
    if ms > SLOW_MS then
        local slow = session.slow
        slow[#slow + 1] = { t = round(frameAt - startedAt), ms = round(ms), what = describe(finished) }
        if #slow > MAX_SLOW then table.remove(slow, 1) end
    end
    finished = {}
end

-- How many frames this addon took over 1, 5 and 10 ms since the game counts, or nil without the profiler.
local function nativeCounts()
    local profiler, metric = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
    if not (profiler and profiler.GetAddOnMetric and metric) then return nil end
    local out = {}
    for field, name in pairs({ over1 = "CountTimeOver1Ms", over5 = "CountTimeOver5Ms", over10 = "CountTimeOver10Ms" }) do
        local ok, n = pcall(profiler.GetAddOnMetric, ADDON_NAME, metric[name])
        if not ok or (issecretvalue and issecretvalue(n)) or type(n) ~= "number" then return nil end
        out[field] = n
    end
    return out
end

-- Brings the saved session up to date; the labels are always current.
local function flush()
    if not session then return end
    closeFrame()
    session.secs = round(GetTime() - startedAt)
    for _, stat in pairs(session.labels) do stat.sum, stat.max = round(stat.sum), round(stat.max) end
    session.frames.sum, session.frames.max = round(session.frames.sum), round(session.frames.max)
    local counts = nativeBase and nativeCounts()
    if counts then
        session.native = {}
        for field, n in pairs(counts) do session.native[field] = n - nativeBase[field] end
    end
end

local function store()
    local account = WoWToolsForever_Account
    if type(account.perf) ~= "table" then account.perf = {} end
    if type(account.perf.sessions) ~= "table" then account.perf.sessions = {} end
    return account.perf
end

local function start()
    if session or not clock then return end
    local _, build = GetBuildInfo()
    startedAt, frameAt, finished = GetTime(), nil, {}
    nativeBase = nativeCounts()
    session = {
        started = time(), secs = 0, build = tonumber(build),
        addon = C_AddOns and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or nil,
        labels = {}, frames = newStat(), slow = {},
    }
    local sessions = store().sessions
    table.insert(sessions, 1, session) -- the newest first
    for i = #sessions, MAX_SESSIONS + 1, -1 do sessions[i] = nil end
end

local function finish(owner, label, id, startedMs, ...)
    local ms = clock() - startedMs
    if owner == session then -- not when it was turned off or reset meanwhile
        local stat = session.labels[label]
        if not stat then
            stat = newStat()
            session.labels[label] = stat
        end
        add(stat, ms)
        -- What started after this one and is finished already ran inside it.
        local parts
        while finished[1] and finished[#finished].id > id do
            parts = parts or {}
            parts[#parts + 1] = table.remove(finished)
        end
        finished[#finished + 1] = { id = id, label = label, ms = ms, parts = parts }
    end
    return ...
end

-- Calls fn(...) and returns its results; its time counts for label. An error passes through unmeasured.
function perf.run(label, fn, ...)
    if not session then return fn(...) end
    local at = GetTime()
    if at ~= frameAt then
        closeFrame()
        frameAt = at
    end
    lastID = lastID + 1
    local owner, id, startedMs = session, lastID, clock()
    return finish(owner, label, id, startedMs, fn(...))
end

-- The function with its time counted for label.
function perf.wrap(label, fn)
    return function(...) return perf.run(label, fn, ...) end
end

-- An OnEvent handler with its time counted per event: "<prefix>.<EVENT>".
function perf.events(prefix, fn)
    return function(self, event, ...)
        if not session then return fn(self, event, ...) end
        return perf.run(prefix .. "." .. event, fn, self, event, ...)
    end
end

-- Called once the SavedVariables are there.
function perf.init()
    if type(WoWToolsForever_Account.perf) == "table" and WoWToolsForever_Account.perf.on then start() end
end

local logout = CreateFrame("Frame")
pcall(logout.RegisterEvent, logout, "PLAYER_LOGOUT") -- comes on /reload too
logout:SetScript("OnEvent", flush)

local function report()
    local L = ns.L
    flush()
    local s = store().sessions[1]
    if not s then return end
    print(L.perfFrames:format(s.secs / 60, s.frames.over5, s.frames.over10, s.native and s.native.over5 or "?"))
    local labels = {}
    for label in pairs(s.labels) do labels[#labels + 1] = label end
    table.sort(labels, function(a, b)
        local x, y = s.labels[a], s.labels[b]
        if x.sum ~= y.sum then return x.sum > y.sum end
        return a < b
    end)
    for i = 1, math.min(#labels, REPORT_LINES) do
        local stat = s.labels[labels[i]]
        print(L.perfLine:format(labels[i], stat.n, stat.sum / stat.n, stat.max, stat.over5))
    end
end

function perf.command(arg)
    local L, saved = ns.L, store()
    if arg == "on" then
        if not clock then
            print("|cffffd100WoW Tools Forever:|r " .. L.perfUnavailable)
            return
        end
        saved.on = true
        start()
    elseif arg == "off" then
        flush()
        saved.on, session = nil, nil
    elseif arg == "reset" then
        session, saved.sessions = nil, {}
        if saved.on then start() end
    end
    print("|cffffd100WoW Tools Forever:|r " .. L.perfState:format(saved.on and L.on or L.off))
    if arg ~= "on" and arg ~= "reset" then report() end
end
