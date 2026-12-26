-- Sets HDR subtitle brightness from how bright the current frame is.
-- Visible lines fade smoothly as the scene changes; new lines start at the right level.

local DIM, BRIGHT = 10, 100             -- subtitle brightness in nits
local DARK_SCENE, LIGHT_SCENE = 10, 30  -- average frame level, 0-255
local STEP = 32                         -- sample every 32nd pixel in each direction
local INTERVAL = 0.25                   -- seconds between measurements
local TICK = 0.05                       -- seconds between fade steps
local FADE = 1.0                        -- seconds for a full DIM to BRIGHT fade
local DEADBAND = 0.3                   -- ignore changes smaller than this (15%)

local function average_level(frame)
    local data, total, count = frame.data, 0, 0
    for y = 0, frame.h - 1, STEP do
        for x = 0, frame.w - 1, STEP do
            local i = y * frame.stride + x * 4 + 1
            local b, g, r = data:byte(i, i + 2)
            total = total + 0.0593 * b + 0.6780 * g + 0.2627 * r
            count = count + 1
        end
    end
    return total / count
end

local function brightness(level)
    local t = (level - DARK_SCENE) / (LIGHT_SCENE - DARK_SCENE)
    t = math.min(math.max(t, 0), 1)
    return DIM * (BRIGHT / DIM) ^ t
end

local current, target = BRIGHT, BRIGHT
local applied, busy, level = nil, false, nil

local function apply()
    local value = math.floor(current + 0.5)
    if value == applied then return end
    applied = value
    mp.set_property("sub-hdr-peak", tostring(value))
    mp.set_property("image-subs-hdr-peak", tostring(value))
end

local function measure()
    if busy then return end
    busy = true
    mp.command_native_async({name = "screenshot-raw", flags = "video"}, function(ok, frame)
        busy = false
        if not ok or not frame then return end
        level = average_level(frame)
        local wanted = brightness(level)
        -- small flickers in the picture don't move the target
        if math.abs(wanted / target - 1) > DEADBAND or wanted == DIM or wanted == BRIGHT then
            target = wanted
        end
    end)
end

-- equal ratios per step, which looks more even than equal nits
local step = (BRIGHT / DIM) ^ (TICK / FADE)

local function fade()
    if mp.get_property_number("sub-start") == nil then
        current = target -- nothing visible, so jump straight there
    elseif current < target then
        current = math.min(current * step, target)
    else
        current = math.max(current / step, target)
    end
    apply()
end

mp.add_periodic_timer(INTERVAL, function()
    if not mp.get_property_bool("pause") then measure() end
end)
mp.add_periodic_timer(TICK, fade)

-- Ctrl+b shows the current reading, for tuning
mp.add_key_binding("Ctrl+b", "show-sub-brightness", function()
    mp.osd_message(level and string.format("frame level: %.0f, subtitles: %d nits (target %.0f)",
        level, applied or current, target) or "no measurement yet", 3)
end)
