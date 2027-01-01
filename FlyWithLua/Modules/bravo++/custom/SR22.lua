local log = require("bravo++.log")
local stepper = require("bravo++.stepper")

-- **************************************************************
-- Custom dataref commands for the Laminar Cirrus SR22
--
-- **************************************************************

if log.LOG_LEVEL == nil then
	log.LOG_LEVEL = log.LOG_DEBUG
end

local aircraft_name = string.sub(AIRCRAFT_FILENAME, 1, string.len(AIRCRAFT_FILENAME) - 4)

if aircraft_name ~= "Cirrus SR22" then
	log.debug("The current aircraft is not the SR22. The lua script will not be loaded.")
	return
else
	log.info("Loading custom SR22 file...")
end
--------------------------------------
---- Cabin heat
--------------------------------------

local cabin_heat_step = stepper.make("laminar/sr22/temp_control", 0.075, 0.0, 1.0, "Cabin heat")

function handle_cabin_heat_up()
	cabin_heat_step(1)
end

create_command(
	"FlyWithLua/Bravo++/sr22/cabin_heat_up_handler",
	"Handle increase in cabin heat",
	"handle_cabin_heat_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_cabin_heat_down()
	cabin_heat_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/sr22/cabin_heat_down_handler",
	"Handle decrease in cabin heat",
	"handle_cabin_heat_down()", -- Call Lua function when pressed
	"",
	""
)
