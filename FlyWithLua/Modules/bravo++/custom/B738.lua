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
		if new_value > max_value then
			new_value = max_value
		end
		if new_value < min_value then
			new_value = min_value
		end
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
---- Forward / Aft cabin temperature (zone rheostats) - SYS_3 pos 1 knob
---- NOTE: writability of these rheostats is UNVERIFIED in DataRefTool.
--------------------------------------

local fwd_cab_temp_step = make_stepper("laminar/B738/air/fwd_cab_temp/rheostat", 0.1, 0.0, 1.0, "Fwd cab temp")

function handle_fwd_cab_temp_up()
	fwd_cab_temp_step(1)
end

function handle_fwd_cab_temp_down()
	fwd_cab_temp_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/fwd_cab_temp_up",
	"SYS: increase forward cabin temperature (FWD cab rheostat)",
	"handle_fwd_cab_temp_up()",
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/fwd_cab_temp_down",
	"SYS: decrease forward cabin temperature (FWD cab rheostat)",
	"handle_fwd_cab_temp_down()",
	"",
	""
)

local aft_cab_temp_step = make_stepper("laminar/B738/air/aft_cab_temp/rheostat", 0.1, 0.0, 1.0, "Aft cab temp")

function handle_aft_cab_temp_up()
	aft_cab_temp_step(1)
end

function handle_aft_cab_temp_down()
	aft_cab_temp_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/aft_cab_temp_up",
	"SYS: increase aft cabin temperature (AFT cab rheostat)",
	"handle_aft_cab_temp_up()",
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/aft_cab_temp_down",
	"SYS: decrease aft cabin temperature (AFT cab rheostat)",
	"handle_aft_cab_temp_down()",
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

--------------------------------------
---- Battery master switch toggle - SYS_1 ELEC slot 1
--------------------------------------
---- The Zibo battery switch is a simple ON/OFF switch. switch/battery_up
---- and switch/battery_dn are NOT registered datarefs (writing to them
---- via dataref_table crashes XPLMGetDataRefTypes) - they are commands,
---- executed the same way bravo++ dispatches every other binding
---- (FlyWithLua command_once, cf. dispatch.lua _trigger_button_command).
---- Approach (per user): maintain the switch state locally, initialized
---- once from laminar/B738/electric/battery_pos, and toggle by firing
---- the switch/battery_up|_dn commands.
---- Long press is handled separately in the config
---- (button_switch_cover02 opens/closes the guard cover).
--------------------------------------

local battery_state = nil -- 1 = ON, 0 = OFF; nil = not yet initialized

local function battery_fire_command(direction)
	-- direction: "up" (to ON) or "dn" (to OFF)
	local cmd = "laminar/B738/switch/battery_" .. direction
	local ok, err = pcall(command_once, cmd)
	if not ok then
		log.warning("Battery toggle: command_once failed for " .. cmd .. ": " .. tostring(err))
		return false
	end
	log.info("Battery toggle: fired command " .. cmd)
	return true
end

function handle_battery_toggle()
	if battery_state == nil then
		-- First press: read initial state from the position dataref
		-- (battery_pos IS a registered dataref - the LED reads it fine)
		local pos = dataref_table("laminar/B738/electric/battery_pos")
		battery_state = ((tonumber(pos[0]) or 0) > 0) and 1 or 0
		log.info("Battery toggle: initial state = " .. (battery_state == 1 and "ON" or "OFF"))
	end

	if battery_state == 1 then
		if battery_fire_command("dn") then
			battery_state = 0
		end
	else
		if battery_fire_command("up") then
			battery_state = 1
		end
	end
	log.info("Battery toggle: local state now " .. (battery_state == 1 and "ON" or "OFF"))
end

create_command(
	"FlyWithLua/Bravo++/b738/battery_toggle",
	"SYS: toggle b738 battery master switch (local state + up/dn commands)",
	"handle_battery_toggle()",
	"",
	""
)
