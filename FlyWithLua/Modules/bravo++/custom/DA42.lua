local log = require("bravo++.log")
local stepper = require("bravo++.stepper")

-- **************************************************************
-- Custom dataref commands for the Aerobask DA42 and DA62
--
-- **************************************************************

if log.LOG_LEVEL == nil then
	log.LOG_LEVEL = log.LOG_DEBUG
end

local aircraft_name = string.sub(AIRCRAFT_FILENAME, 1, string.len(AIRCRAFT_FILENAME) - 4)

if aircraft_name ~= "DA42" and aircraft_name ~= "DA62" then
	log.debug("The current aircraft is not the DA42 or DA62. The lua script will not be loaded.")
	return
else
	log.info("Loading custom DA42/62 file...")
end
--------------------------------------
---- Rudder trim
--------------------------------------

local rudder_trim_step = stepper.make("sim/cockpit2/controls/rudder_trim", 0.05, -1, 1, "Rudder trim")

function handle_rudder_trim_right()
	rudder_trim_step(1)
end

create_command(
	"FlyWithLua/Bravo++/da42/handle_rudder_trim_right",
	"Handle rudder trim right",
	"handle_rudder_trim_right()",
	"",
	""
)

function handle_rudder_trim_left()
	rudder_trim_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/da42/handle_rudder_trim_left",
	"Handle rudder trim left",
	"handle_rudder_trim_left()",
	"",
	""
)
