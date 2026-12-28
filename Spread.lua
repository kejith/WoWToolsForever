-- Spreads work over frames, so that a long list does not show up as a stutter.
local _, ns = ...

local SLICE_MS = 2       -- time one frame may take
local SLICE_ITEMS = 500  -- and the most items it does, also where the client has no clock
local CHECK_EVERY = 25   -- items between two looks at the clock

local clock = debugprofilestop -- milliseconds with fractions

-- Calls fn(item) for every item of the list, then done(). The first slice runs at once, so a short list is
-- finished when this returns; the others follow one per frame and count for `label` in the performance log.
-- With `now` everything runs at once.
function ns.spread(label, list, fn, done, now)
    local at, count = 0, #list
    local slice
    slice = function()
        local started = clock and clock()
        local last = now and count or math.min(count, at + SLICE_ITEMS)
        while at < last do
            at = at + 1
            fn(list[at])
            -- math.abs: another addon may set the clock back to zero.
            if started and not now and at % CHECK_EVERY == 0 and math.abs(clock() - started) >= SLICE_MS then break end
        end
        if at >= count then return done() end
        C_Timer.After(0, ns.perf.wrap(label, slice))
    end
    slice()
end
