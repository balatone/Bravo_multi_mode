local log = require("bravo++.log")
local stepper = require("bravo++.stepper")

-- **************************************************************
-- Custom dataref commands for the Baron 58
--
-- **************************************************************

if log.LOG_LEVEL == nil then
	log.LOG_LEVEL = log.LOG_DEBUG
end

local aircraft_name = string.sub(AIRCRAFT_FILENAME, 1, string.len(AIRCRAFT_FILENAME) - 4)

if aircraft_name ~= "Baron_58" then
	log.debug("The current aircraft is not the Baron 58. The lua script will not be loaded.")
	return
else
	log.info("Loading custom B58 file...")
end
--------------------------------------
---- Rudder trim
--------------------------------------

local rudder_trim_step = stepper.make("sim/cockpit2/controls/rudder_trim", 0.05, -1, 1, "Rudder trim")

function handle_rudder_trim_right()
	rudder_trim_step(1)
end

create_command(
	"FlyWithLua/Bravo++/b58/handle_rudder_trim_right",
	"Handle rudder trim right",
	"handle_rudder_trim_right()",
	"",
	""
)

function handle_rudder_trim_left()
	rudder_trim_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b58/handle_rudder_trim_left",
	"Handle rudder trim left",
	"handle_rudder_trim_left()",
	"",
	""
)

--------------------------------------
---- Cowl flaps
---- NOTE: both flaps share sim/cockpit2/engine/actuators/cowl_flap_ratio
---- ([0] = left, [1] = right). The original inline code clamped the
---- flaps with inverted bounds (up clamped at min, down at max); the
---- shared stepper clamps both directions correctly.
--------------------------------------

local left_cowl_flap_step = stepper.make("sim/cockpit2/engine/actuators/cowl_flap_ratio", 0.05, 0, 1, "Left cowl flap")

function handle_left_cowl_up()
	left_cowl_flap_step(1)
end

create_command("FlyWithLua/Bravo++/b58/handle_left_cowl_up", "Handle left cowl up", "handle_left_cowl_up()", "", "")

function handle_left_cowl_down()
	left_cowl_flap_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b58/handle_left_cowl_down",
	"Handle left cowl down",
	"handle_left_cowl_down()",
	"",
	""
)

local right_cowl_flap_step =
	stepper.make("sim/cockpit2/engine/actuators/cowl_flap_ratio", 0.05, 0, 1, "Right cowl flap", { index = 1 })

function handle_right_cowl_up()
	right_cowl_flap_step(1)
end

create_command("FlyWithLua/Bravo++/b58/handle_right_cowl_up", "Handle right cowl up", "handle_right_cowl_up()", "", "")

function handle_right_cowl_down()
	right_cowl_flap_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b58/handle_right_cowl_down",
	"Handle right cowl down",
	"handle_right_cowl_down()",
	"",
	""
)
