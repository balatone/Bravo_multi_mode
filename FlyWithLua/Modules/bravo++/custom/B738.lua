local log = require("bravo++.log")

-- **************************************************************
-- Custom dataref commands for the Zibo 737-800 (b738.acf)
--
-- The Zibo mod has no command for the MCP vertical-speed (VS) dial,
-- and the standard sim/autopilot/vspeed_up/down commands do not
-- exist. The autopilot reads its VS setpoint from
-- sim/cockpit2/autopilot/vvi_dial_fpm (2-element array: [0]=pilot,
-- [1]=copilot). These commands drive the pilot's VS dial.
--
-- **************************************************************

if log.LOG_LEVEL == nil then
	log.LOG_LEVEL = log.LOG_DEBUG
end

local aircraft_name = string.sub(AIRCRAFT_FILENAME, 1, string.len(AIRCRAFT_FILENAME) - 4)

if aircraft_name ~= "b738" then
	log.info("The current aircraft is not the b738. The lua script will not be loaded.")
	return
else
	log.info("Loading custom B738 file...")
end

--------------------------------------
---- MCP Vertical Speed (VS) dial
--------------------------------------

local vs_last_click_time = 0
local vs_debounce_delay = 0.04 -- Time in seconds
local vs_dataref = dataref_table("sim/cockpit2/autopilot/vvi_dial_fpm")
local vs_min = -5000
local vs_max = 5000
local increment = 100.0
local boost_factor = 1

function handle_vs_up()
	local current_time = os.clock()
	local diff = current_time - vs_last_click_time

	log.debug("VS dial up")
	local current_value = tonumber(vs_dataref[0]) or 0
	local new_value = current_value
	log.debug("Time since last call: " .. diff)
	if diff < vs_debounce_delay then
		new_value = current_value + increment * boost_factor
		log.debug("Boosting VS dial up")
	else
		new_value = current_value + increment
	end
	if new_value > vs_max then
		new_value = vs_max
	end
	vs_dataref[0] = new_value
	log.debug("New VS dial value: " .. new_value)
	vs_last_click_time = current_time
end

create_command(
	"FlyWithLua/Bravo++/b738/vs_up",
	"Handle increase in MCP vertical speed",
	"handle_vs_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_vs_down()
	local current_time = os.clock()
	local diff = current_time - vs_last_click_time

	log.debug("VS dial down")
	local current_value = tonumber(vs_dataref[0]) or 0
	local new_value = current_value
	log.debug("Time since last call: " .. diff)
	if diff < vs_debounce_delay then
		new_value = current_value - increment * boost_factor
		log.debug("Boosting VS dial down")
	else
		new_value = current_value - increment
	end
	if new_value < vs_min then
		new_value = vs_min
	end
	vs_dataref[0] = new_value
	log.debug("New VS dial value: " .. new_value)
	vs_last_click_time = current_time
end

create_command(
	"FlyWithLua/Bravo++/b738/vs_down",
	"Handle decrease in MCP vertical speed",
	"handle_vs_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Generic knob stepper
----
---- Zibo has no commands for the cabin temperature rheostats or the
---- pressurization landing-altitude knob, so these are driven by
---- stepping the underlying datarefs directly.
--------------------------------------

local function make_stepper(dataref_name, increment, min_value, max_value, log_name)
	local dr = dataref_table(dataref_name)
	local last_click_time = 0

	local function step(direction)
		if dr == nil then
			log.warning(log_name .. ": dataref " .. dataref_name .. " not found - command disabled")
			return
		end
		local current_time = os.clock()
		local diff = current_time - last_click_time
		local current_value = tonumber(dr[0]) or 0
		local delta = increment
		if diff < vs_debounce_delay then
			delta = increment * boost_factor
		end
		local new_value = current_value + direction * delta
		if new_value > max_value then new_value = max_value end
		if new_value < min_value then new_value = min_value end
		dr[0] = new_value
		log.debug(log_name .. " new value: " .. new_value)
		last_click_time = current_time
	end

	return step
end

--------------------------------------
---- Cabin temperature (CONT cab zone rheostat) - SYS_3 pos 1 knob
---- NOTE: writability of this rheostat is UNVERIFIED in DataRefTool.
--------------------------------------

local cabin_temp_step = make_stepper("laminar/B738/air/cont_cab_temp/rheostat", 0.1, 0.0, 1.0, "Cabin temp")

function handle_cabin_temp_up()
	cabin_temp_step(1)
end

function handle_cabin_temp_down()
	cabin_temp_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/cabin_temp_up",
	"SYS: increase cabin temperature (CONT cab rheostat)",
	"handle_cabin_temp_up()",
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/cabin_temp_down",
	"SYS: decrease cabin temperature (CONT cab rheostat)",
	"handle_cabin_temp_down()",
	"",
	""
)

--------------------------------------
---- Pressurization landing altitude - SYS_3 pos 3 knob
--------------------------------------

local landing_alt_step = make_stepper("laminar/B738/pressurization/knobs/landing_alt", 500, -1000, 20000, "Landing alt")

function handle_landing_alt_up()
	landing_alt_step(1)
end

function handle_landing_alt_down()
	landing_alt_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/landing_alt_up",
	"SYS: increase pressurization landing altitude",
	"handle_landing_alt_up()",
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/landing_alt_down",
	"SYS: decrease pressurization landing altitude",
	"handle_landing_alt_down()",
	"",
	""
)
