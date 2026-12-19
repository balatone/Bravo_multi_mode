-- ************************************************
-- Shared debounced/boosted dataref stepper
--
-- Extracted from the duplicated per-aircraft stepper
-- boilerplate in the custom/*.lua files. Each custom
-- file creates one stepper per control and binds its
-- up/down handlers to step(+1) / step(-1).
--
-- Behaviour (identical to the original inline code):
--   * rapid presses within `debounce_delay` seconds
--     multiply the increment by `boost_factor`;
--   * the result is clamped to [min_value, max_value];
--   * a missing dataref disables the command with a
--     warning instead of crashing.
-- ************************************************

local log = require("bravo++.log")

local stepper = {}

local DEFAULT_DEBOUNCE_DELAY = 0.04 -- Time in seconds
local DEFAULT_BOOST_FACTOR = 1

--- Create a stepper closure for one dataref element.
-- @param dataref_name Name of the dataref to step.
-- @param increment Step size for a single (non-boosted) press.
-- @param min_value Lower clamp.
-- @param max_value Upper clamp.
-- @param log_name Label used in log output.
-- @param options Optional table with:
--        index (dataref element to write, default 0),
--        debounce_delay (default 0.04),
--        boost_factor (default 1).
-- @return step(direction) function; direction is +1 or -1.
function stepper.make(dataref_name, increment, min_value, max_value, log_name, options)
	options = options or {}
	local index = options.index or 0
	local debounce_delay = options.debounce_delay or DEFAULT_DEBOUNCE_DELAY
	local boost_factor = options.boost_factor or DEFAULT_BOOST_FACTOR

	local dr = dataref_table(dataref_name)
	local last_click_time = 0

	local function step(direction)
		if dr == nil then
			log.warning(log_name .. ": dataref " .. dataref_name .. " not found - command disabled")
			return
		end
		local current_time = os.clock()
		local diff = current_time - last_click_time
		local current_value = tonumber(dr[index]) or 0
		local delta = increment
		if diff < debounce_delay then
			delta = increment * boost_factor
		end
		local new_value = current_value + direction * delta
		if new_value > max_value then
			new_value = max_value
		end
		if new_value < min_value then
			new_value = min_value
		end
		dr[index] = new_value
		log.debug(log_name .. " new value: " .. new_value)
		last_click_time = current_time
	end

	return step
end

return stepper
