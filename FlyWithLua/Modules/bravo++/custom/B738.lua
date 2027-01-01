local log = require("bravo++.log")
local stepper = require("bravo++.stepper")
local util = require("bravo++.util")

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
	log.debug("The current aircraft is not the b738. The lua script will not be loaded.")
	return
else
	log.info("Loading custom B738 file...")
end

--------------------------------------
---- MCP Vertical Speed (VS) dial
---- (vvi_dial_fpm is a 2-element array; [0] = pilot side)
--------------------------------------

local vs_step = stepper.make("sim/cockpit2/autopilot/vvi_dial_fpm", 100.0, -5000, 5000, "VS dial")

function handle_vs_up()
	vs_step(1)
end

create_command(
	"FlyWithLua/Bravo++/b738/vs_up",
	"Handle increase in MCP vertical speed",
	"handle_vs_up()", -- Call Lua function when pressed
	"",
	""
)

function handle_vs_down()
	vs_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/vs_down",
	"Handle decrease in MCP vertical speed",
	"handle_vs_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Cabin temperature (CONT cab zone rheostat) - SYS_3 pos 1 knob
---- NOTE: writability of this rheostat is UNVERIFIED in DataRefTool.
---- (All steppers below use the shared bravo++.stepper module.)
--------------------------------------

local cabin_temp_step = stepper.make("laminar/B738/air/cont_cab_temp/rheostat", 0.1, 0.0, 1.0, "Cabin temp")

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

local fwd_cab_temp_step = stepper.make("laminar/B738/air/fwd_cab_temp/rheostat", 0.1, 0.0, 1.0, "Fwd cab temp")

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

local aft_cab_temp_step = stepper.make("laminar/B738/air/aft_cab_temp/rheostat", 0.1, 0.0, 1.0, "Aft cab temp")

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

local landing_alt_step = stepper.make("laminar/B738/pressurization/knobs/landing_alt", 500, -1000, 20000, "Landing alt")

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
---- Decision height (EFIS MIN knob, inner ring) - CPT and F/O PFD
----
---- The Zibo dh_pilot_up/dn and dh_copilot_up/dn command datarefs lose
---- clicks on fast Bravo twists: writes that land in the same sim frame
---- coalesce and the aircraft samples a command at most once per frame,
---- so a quick half-twist barely moves the DH. These steppers write the
---- DH value dataref directly instead - deterministic, one click = one
---- step, 10x boost on rapid presses - the same pattern as the C90B
---- decision-height stepper and the Cessna heading-bug steppers.
----
---- laminar/B738/pfd/dh_pilot (and dh_copilot) is created by the Zibo's
---- bundled xlua glaresheild script with a write handler that clamps the
---- value (radio DH 0..999 ft, baro minimums -1000..15000 ft) and the
---- PFD display reads it, so direct writes are honoured. The clamp range
---- below is the union of both minimums modes; the aircraft handler
---- remains authoritative for the mode-specific limits.
--------------------------------------

local dh_pilot_step =
	stepper.make("laminar/B738/pfd/dh_pilot", 1.0, -1000, 15000, "Decision height CPT", { boost_factor = 10 })
local dh_copilot_step =
	stepper.make("laminar/B738/pfd/dh_copilot", 1.0, -1000, 15000, "Decision height F/O", { boost_factor = 10 })

function handle_dh_pilot_up()
	dh_pilot_step(1)
end

function handle_dh_pilot_down()
	dh_pilot_step(-1)
end

function handle_dh_copilot_up()
	dh_copilot_step(1)
end

function handle_dh_copilot_down()
	dh_copilot_step(-1)
end

create_command(
	"FlyWithLua/Bravo++/b738/dh_pilot_up",
	"EFIS: increase captain decision height (MIN knob, inner ring)",
	"handle_dh_pilot_up()", -- Call Lua function when pressed
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/dh_pilot_down",
	"EFIS: decrease captain decision height (MIN knob, inner ring)",
	"handle_dh_pilot_down()", -- Call Lua function when pressed
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/dh_copilot_up",
	"EFIS: increase first officer decision height (MIN knob, inner ring)",
	"handle_dh_copilot_up()", -- Call Lua function when pressed
	"",
	""
)

create_command(
	"FlyWithLua/Bravo++/b738/dh_copilot_down",
	"EFIS: decrease first officer decision height (MIN knob, inner ring)",
	"handle_dh_copilot_down()", -- Call Lua function when pressed
	"",
	""
)

--------------------------------------
---- Audio volumes - RADIO MIC page knob channels
----
---- The Zibo exposes the receiver volumes as writable datarefs only
---- (there are no volume commands). All five live under
---- laminar/B738/comm/; the range is 0..1 and one knob tick is 1/20
---- of the range (0.05). The knob channel popup picks the active
---- volume (VHF1, VHF2, NAV1, NAV2, MKR); see the b738.cfg RADIO
---- *_VS_CHn_* keys.
---- NOTE: fo_audio_vol_* / obs_audio_vol_* (FO / observer panel knob
---- positions) exist but are intentionally unused: both MIC pages
---- drive the captain-side volumes.
--------------------------------------

local volume_defs = {
	{ name = "com1", label = "VHF1" },
	{ name = "com2", label = "VHF2" },
	{ name = "nav1", label = "NAV1" },
	{ name = "nav2", label = "NAV2" },
	{ name = "mark", label = "MKR" },
}

local volume_steps = {}

function handle_audio_volume(name, direction)
	local step = volume_steps[name]
	if step then
		step(direction)
	else
		log.warning("Audio volume: unknown volume '" .. tostring(name) .. "'")
	end
end

for _, def in ipairs(volume_defs) do
	volume_steps[def.name] =
		stepper.make("laminar/B738/comm/audio_vol_" .. def.name, 0.05, 0.0, 1.0, def.label .. " volume")

	create_command(
		"FlyWithLua/Bravo++/b738/audio_vol_" .. def.name .. "_up",
		"RADIO: increase " .. def.label .. " audio volume",
		"handle_audio_volume('" .. def.name .. "', 1)",
		"",
		""
	)
	create_command(
		"FlyWithLua/Bravo++/b738/audio_vol_" .. def.name .. "_down",
		"RADIO: decrease " .. def.label .. " audio volume",
		"handle_audio_volume('" .. def.name .. "', -1)",
		"",
		""
	)
end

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
	log.debug("Battery toggle: fired command " .. cmd)
	return true
end

function handle_battery_toggle()
	if battery_state == nil then
		-- First press: read initial state from the position dataref
		-- (battery_pos IS a registered dataref - the LED reads it fine)
		local pos = dataref_table("laminar/B738/electric/battery_pos")
		battery_state = ((tonumber(pos[0]) or 0) > 0) and 1 or 0
		log.debug("Battery toggle: initial state = " .. (battery_state == 1 and "ON" or "OFF"))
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
	log.debug("Battery toggle: local state now " .. (battery_state == 1 and "ON" or "OFF"))
end

create_command(
	"FlyWithLua/Bravo++/b738/battery_toggle",
	"SYS: toggle b738 battery master switch (local state + up/dn commands)",
	"handle_battery_toggle()",
	"",
	""
)

--------------------------------------
---- Rocker switches: state-aware parking brake & fuel cutoff
--------------------------------------
---- The Bravo rocker switches are state devices: flipping to UP should
---- always END in the up state, and flipping to DOWN should always END
---- in the down state, no matter what state the control was in before.
---- The old wiring fired sim/flight_controls/brakes_toggle_max in both
---- directions for the parking brake - a blind toggle that flips the
---- brake the wrong way when it is already in the target state.
---- Approach: read the state dataref fresh on every flip and fire the
---- corresponding set/release command only when the state does not
---- already match the rocker direction.
----
---- State datarefs (semantics verified against the Zibo cockpit .obj
---- animations, FMOD sound conditions and the zibomod xlua scripts):
----   laminar/B738/parking_brake_pos      0 = released, 1 = set
----   laminar/B738/engine/mixture_ratio1  0 = cutoff,  1 = idle
----   laminar/B738/engine/mixture_ratio2  0 = cutoff,  1 = idle
----
---- Commands:
----   sim/flight_controls/brakes_toggle_max - the proven parking-brake
----   toggle. The absolute-looking brakes_max / brakes_regular are HOLD
----   commands per X-Plane Commands.txt ("Hold brakes maximum/regular"),
----   so the toggle is fired conditionally on the state instead.
----   laminar/B738/engine/mixtureN_idle / _cutoff (B738_Commands.txt)
--------------------------------------

local function read_b738_dataref(name)
	local dr = dataref_table(name)
	if dr == nil then
		return nil
	end
	return tonumber(dr[0])
end

local function fire_b738_command(cmd, what)
	local ok, err = pcall(command_once, cmd)
	if not ok then
		log.warning(what .. ": command_once failed for " .. cmd .. ": " .. tostring(err))
		return false
	end
	log.debug(what .. ": fired command " .. cmd)
	return true
end

---- Rocker 1: parking brake. UP = set, DOWN = release.
---- brakes_toggle_max is the only set/release mechanism for the Zibo
---- parking brake, so it is fired conditionally: only when the current
---- state does not already match the rocker direction.
function handle_park_brake_set()
	local pos = read_b738_dataref("laminar/B738/parking_brake_pos")
	if pos == nil then
		log.warning("Park brake set: cannot read laminar/B738/parking_brake_pos")
		return
	end
	if pos > 0 then
		log.debug("Park brake set: already set, no action")
		return
	end
	fire_b738_command("sim/flight_controls/brakes_toggle_max", "Park brake set")
end

function handle_park_brake_release()
	local pos = read_b738_dataref("laminar/B738/parking_brake_pos")
	if pos == nil then
		log.warning("Park brake release: cannot read laminar/B738/parking_brake_pos")
		return
	end
	if pos == 0 then
		log.debug("Park brake release: already released, no action")
		return
	end
	fire_b738_command("sim/flight_controls/brakes_toggle_max", "Park brake release")
end

create_command(
	"FlyWithLua/Bravo++/b738/park_brake_set",
	"SYS: b738 parking brake set (state-aware rocker)",
	"handle_park_brake_set()",
	"",
	""
)
create_command(
	"FlyWithLua/Bravo++/b738/park_brake_release",
	"SYS: b738 parking brake release (state-aware rocker)",
	"handle_park_brake_release()",
	"",
	""
)

---- Rockers 3/4: fuel cutoff levers (mixture). UP = idle (run), DOWN = cutoff.
function handle_mixture_set(engine, direction)
	-- engine: 1 or 2; direction: "up" (to idle) or "down" (to cutoff)
	local ratio = read_b738_dataref("laminar/B738/engine/mixture_ratio" .. engine)
	if ratio == nil then
		log.warning("Mixture " .. engine .. ": cannot read laminar/B738/engine/mixture_ratio" .. engine)
		return
	end
	local at_idle = ratio > 0.5
	if direction == "up" then
		if at_idle then
			log.debug("Mixture " .. engine .. ": already at idle, no action")
			return
		end
		fire_b738_command("laminar/B738/engine/mixture" .. engine .. "_idle", "Mixture " .. engine .. " up")
	else
		if not at_idle then
			log.debug("Mixture " .. engine .. ": already at cutoff, no action")
			return
		end
		fire_b738_command("laminar/B738/engine/mixture" .. engine .. "_cutoff", "Mixture " .. engine .. " down")
	end
end

for _, engine in ipairs({ 1, 2 }) do
	for _, dir in ipairs({ "up", "down" }) do
		create_command(
			"FlyWithLua/Bravo++/b738/mixture" .. engine .. "_" .. dir,
			"SYS: b738 mixture " .. engine .. " " .. dir .. " (state-aware rocker)",
			"handle_mixture_set(" .. engine .. ", '" .. dir .. "')",
			"",
			""
		)
	end
end

--------------------------------------
---- Thrust reverser: hold-to-activate (Bravo reverse levers)
--------------------------------------
---- The Bravo reverse levers appear in X-Plane joystick settings as
---- held buttons (buttons 8/9 with the Boeing throttle set): reverse
---- must be deployed while the button is held and stowed on release.
---- No existing command does this on the Zibo: B738_Commands.txt
---- registers no reverse command at all, and the stock
---- sim/engines/thrust_reverse_hold_1/2 do not engage the Zibo engine
---- model (the Zibo overrides the stock reverse path).
---- The Zibo-native control surface is the writable dataref
---- laminar/B738/flt_ctrls/reverse_lever1 / _2 / _12, which drives the
---- draggable 3D reverse levers (b738_cockpit.obj, ATTR_manip_drag_rotate
---- + ANIM_rotate over 120 deg). Writing 1.0/0.0 is equivalent to
---- dragging the lever, so the Zibo's own interlocks (reverse lever
---- ignored while the forward throttle is above idle) and the engine
---- model apply exactly as they do for a mouse drag.
---- Buttons arrive as FlyWithLua commands with begin/end phases:
---- begin deploys (1.0), end stows (0.0).
---- Dataref lookups go through util.safe_dataref_lookup (XPLMFindDataRef
---- guard first) - writing to a non-dataref name via dataref_table
---- crashes XPLMGetDataRefTypes (cf. battery section above).
--------------------------------------

local reverse_lever_defs = {
	["1"] = "laminar/B738/flt_ctrls/reverse_lever1",
	["2"] = "laminar/B738/flt_ctrls/reverse_lever2",
	["both"] = "laminar/B738/flt_ctrls/reverse_lever12",
}

local reverse_lever_cache = {} -- key -> dataref_table | false (not found)

local function reverse_get_lever(what)
	if reverse_lever_cache[what] == nil then
		local name = reverse_lever_defs[what]
		local dr = util.safe_dataref_lookup(name)
		if dr == nil then
			reverse_lever_cache[what] = false
			return nil
		end
		reverse_lever_cache[what] = dr
	end
	if reverse_lever_cache[what] == false then
		return nil
	end
	return reverse_lever_cache[what]
end

local function reverse_set_lever(what, value)
	if reverse_lever_defs[what] == nil then
		log.warning("Reverse " .. what .. ": unknown engine selector")
		return
	end
	local dr = reverse_get_lever(what)
	if dr == nil then
		log.warning("Reverse " .. what .. ": cannot access " .. reverse_lever_defs[what])
		return
	end
	dr[0] = value
	log.debug("Reverse " .. what .. ": " .. reverse_lever_defs[what] .. " = " .. value)
end

function handle_reverse_deploy(what)
	reverse_set_lever(what, 1.0)
end

function handle_reverse_stow(what)
	reverse_set_lever(what, 0.0)
end

for _, what in ipairs({ "1", "2", "both" }) do
	create_command(
		"FlyWithLua/Bravo++/b738/reverse_hold_" .. what,
		"THRUST: b738 reverse " .. what .. " (hold to deploy, release to stow)",
		"handle_reverse_deploy('" .. what .. "')",
		"",
		"handle_reverse_stow('" .. what .. "')"
	)
end
