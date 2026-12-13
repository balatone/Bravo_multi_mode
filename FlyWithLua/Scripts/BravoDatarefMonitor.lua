-- BravoDatarefMonitor.lua
-- Samples a list of Zibo datarefs, reports registration status on load,
-- and appends every value change to <X-Plane root>/Output/DataRefMonitor.log.
-- Falls back to Log.txt (logMsg) if the file is unwritable.
--
-- FlyWithLua NG+ V2.8.14 notes (hard-won):
--   * There is NO global log() function in this build - use logMsg().
--   * dataref() with a single argument is invalid; use dataref_table()
--     (defined in Internals/FlyWithLua.ini) or XPLMFindDataRef directly.
--   * do_every_frame strings are evaluated in the GLOBAL environment,
--     so callbacks must be global and in call style "name()".
--   * The old loader reports any script error as the generic
--     "CopyDataRefsToLua() failed" and quarantines the file, so the
--     whole body is xpcall-wrapped and the real error goes to Log.txt.
--
-- Usage: reload scripts (Plugins > FlyWithLua > Reload scripts).
-- Then toggle switches in the sim; each registered dataref that changes
-- gets a line: <time> <name> <old> -> <new>.

local MONITOR_LIST = {
    -- Pending verification: seat belt LED
    "laminar/B738/toggle_switch/seatbelt_sign_pos",
    -- Pending verification: APU START LED (3-way position dataref)
    "laminar/B738/spring_toggle_switch/APU_start_pos",
    -- Pending verification: exterior light state LEDs (SYS_3 LTS)
    "laminar/B738/toggle_switch/logo_light",
    "laminar/B738/toggle_switch/wing_light",
    "laminar/B738/toggle_switch/wheel_light",
    "laminar/B738/toggle_switch/position_light_pos",
    "laminar/B738/toggle_switch/position_light_up",
    "laminar/B738/toggle_switch/position_light_strobe",
    "laminar/B738/strobe_cockpit",
    -- Pending verification: IFE/PAX seat LED
    "laminar/B738/toggle_switch/ife_pass_seat_pos",
    -- EMERGENCY EXIT cover (bound as long-hold command; check if it is
    -- also a registered dataref so we can watch its state)
    "laminar/B738/button_switch_cover09",
    "laminar/B738/button_switch/cover_position",
    -- Anti-ice state LEDs (moved to SYS_2 ICE)
    "laminar/B738/ice/wing_heat_pos",
    "laminar/B738/ice/eng1_heat_pos",
    "laminar/B738/ice/eng2_heat_pos",
    -- Controls: already flight-tested, prove the monitor works
    "laminar/B738/toggle_switch/taxi_light_brightness_pos",
    "laminar/B738/switch/land_lights_left_pos",
}

local SAMPLE_EVERY_FRAMES = 15  -- ~0.25 s at 60 fps

local monitors = {}   -- { name, tbl, value, ok }
local log_file = nil
local frame_count = 0

local function open_log()
    local candidates = {}
    if SYSTEM_DIRECTORY then
        table.insert(candidates, SYSTEM_DIRECTORY .. "/Output/DataRefMonitor.log")
    end
    table.insert(candidates, "Output/DataRefMonitor.log")
    for _, path in ipairs(candidates) do
        local ok = pcall(function()
            local f = io.open(path, "a")
            if f then
                log_file = f
            end
        end)
        if log_file then
            break
        end
        if not ok then
            log_file = false
        end
    end
    if not log_file then
        log_file = false
        logMsg("[BravoMonitor] Could not open DataRefMonitor.log - falling back to Log.txt")
    end
end

local function write_line(line)
    if log_file then
        log_file:write(line, "\n")
        log_file:flush()
    else
        logMsg("[BravoMonitor] " .. line)
    end
end

local function format_value(v)
    if v == nil then
        return "<nil>"
    end
    if type(v) == "number" then
        return string.format("%.4g", v)
    end
    return tostring(v)
end

-- Look up a dataref the Bravo++ way: XPLMFindDataRef first (cheap
-- registration check), then dataref_table for the magic table.
local function lookup_dataref(name)
    if XPLMFindDataRef == nil then
        return nil, "XPLMFindDataRef unavailable"
    end
    local ref = XPLMFindDataRef(name)
    if ref == nil then
        return nil, "not registered"
    end
    if dataref_table == nil then
        return nil, "dataref_table unavailable"
    end
    local ok, tbl = pcall(dataref_table, name)
    if not ok or tbl == nil then
        return nil, "dataref_table failed"
    end
    return tbl
end

local function read_value(tbl)
    -- Scalar datarefs: value at index [0] (same as Bravo++ LED logic).
    local v = tbl[0]
    if v == nil then
        -- Array or unusual: stringify the table itself so we at least
        -- see *something* change.
        return tostring(tbl)
    end
    return v
end

local function monitor_init()
    open_log()
    write_line(string.format("=== monitor start %s ===", os.date("%Y-%m-%d %H:%M:%S")))
    for _, name in ipairs(MONITOR_LIST) do
        local entry = { name = name, ok = false, tbl = nil, value = nil }
        local tbl, reason = lookup_dataref(name)
        if tbl ~= nil then
            entry.ok = true
            entry.tbl = tbl
            entry.value = read_value(tbl)
            write_line(string.format("REGISTERED     %-55s initial=%s", name, format_value(entry.value)))
        else
            write_line(string.format("NOT REGISTERED %-50s (%s)", name, reason or "?"))
            logMsg("[BravoMonitor] Dataref NOT registered: " .. name .. " (" .. tostring(reason) .. ")")
        end
        table.insert(monitors, entry)
    end
    logMsg("[BravoMonitor] Dataref monitor loaded - watching " .. #MONITOR_LIST .. " datarefs")
end

-- Must be GLOBAL: do_every_frame evaluates its string in the global
-- environment (same rule BravoMultiMode.lua documents).
function BravoDatarefMonitor_sample()
    frame_count = frame_count + 1
    if frame_count % SAMPLE_EVERY_FRAMES ~= 0 then
        return
    end
    for _, entry in ipairs(monitors) do
        if entry.ok then
            local ok, value = pcall(read_value, entry.tbl)
            if ok and value ~= entry.value then
                write_line(string.format(
                    "%s  %-55s %s -> %s",
                    os.date("%H:%M:%S"), entry.name,
                    format_value(entry.value), format_value(value)))
                entry.value = value
            end
        end
    end
end

-- Register the frame callback, then initialize under xpcall so that any
-- surprise error is reported with a real traceback instead of the
-- generic quarantine message.
local start_ok, start_err = xpcall(function()
    do_every_frame("BravoDatarefMonitor_sample()")
    monitor_init()
end, function(e)
    return debug.traceback(tostring(e), 2)
end)
if not start_ok then
    logMsg("[BravoMonitor] INIT FAILED: " .. tostring(start_err))
end