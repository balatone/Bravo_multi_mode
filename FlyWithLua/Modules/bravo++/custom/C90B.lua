local log = require("bravo++.log")
local stepper = require("bravo++.stepper")

-- **************************************************************
-- Custom dataref commands for the Laminar King Air C90B
--
-- **************************************************************

if log.LOG_LEVEL == nil then
	log.LOG_LEVEL = log.LOG_DEBUG
end

local aircraft_name = string.sub(AIRCRAFT_FILENAME, 1, string.len(AIRCRAFT_FILENAME) - 4)

if aircraft_name ~= "C90B" then
	log.debug("The current aircraft is not the C90B. The lua script will not be loaded.")
	return
else
	log.info("Loading custom C90B file...")
end
--------------------------------------
---- Cabin pressure
--------------------------------------

local cabin_pressure_step =
	stepper.make("sim/cockpit2/pressurization/actuators/cabin_altitude_ft", 120.0, -1000, 10000, "Cabin pressure")

function handle_cabin_pressure_up()
	cabin_pressure_step(1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_pressure_up_handler",
	"Handle increase in cabin pressure",
	"handle_cabin_pressure_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_cabin_pressure_down()
	cabin_pressure_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_pressure_down_handler",
	"Handle decrease in cabin pressure",
	"handle_cabin_pressure_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Cabin pressure rate
--------------------------------------

local cabin_pressure_rate_step =
	stepper.make("sim/cockpit2/pressurization/actuators/cabin_vvi_fpm", 150.0, 250, 2500, "Cabin pressure rate")

function handle_cabin_pressure_rate_up()
	cabin_pressure_rate_step(1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_pressure_rate_up_handler",
	"Handle increase in cabin pressure rate",
	"handle_cabin_pressure_rate_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_cabin_pressure_rate_down()
	cabin_pressure_rate_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_pressure_rate_down_handler",
	"Handle decrease in cabin pressure rate",
	"handle_cabin_pressure_rate_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Decision height
---- (boost_factor 10: rapid presses step 10 ft instead of 1 ft)
--------------------------------------

local decision_height_step = stepper.make(
	"sim/cockpit2/gauges/actuators/radio_altimeter_bug_ft_pilot",
	1.0,
	0,
	10000,
	"Decision height",
	{ boost_factor = 10 }
)

function handle_decision_height_up()
	decision_height_step(1)
end

create_command(
	"FlyWithLua/Bravo++/c90/decision_height_up_handler",
	"Handle increase in decision height",
	"handle_decision_height_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_decision_height_down()
	decision_height_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/c90/decision_height_down_handler",
	"Handle decrease in decision height",
	"handle_decision_height_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Cabin temperature
---- (slower debounce 0.2 s, boost_factor 2: the dial is coarse)
--------------------------------------

local cabin_temperature_step = stepper.make(
	"laminar/c90/airCon/dial/cabin_temp",
	0.01,
	0,
	1,
	"Cabin temperature",
	{ debounce_delay = 0.2, boost_factor = 2 }
)

function handle_cabin_temperature_up()
	cabin_temperature_step(1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_temperature_up_handler",
	"Handle increase in cabin temperature",
	"handle_cabin_temperature_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_cabin_temperature_down()
	cabin_temperature_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/c90/cabin_temperature_down_handler",
	"Handle decrease in cabin temperature",
	"handle_cabin_temperature_down()", -- Call Lua function when pressed
	"",
	""
)
