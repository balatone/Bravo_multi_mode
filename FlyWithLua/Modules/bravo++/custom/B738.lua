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
