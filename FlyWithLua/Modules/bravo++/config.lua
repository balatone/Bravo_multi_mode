-- ************************************************
-- Configuration module for Bravo++
-- Handles reading, key validation, and value validation.
-- ************************************************

local util = require("bravo++.util")
local log = require("bravo++.log")

local config = {}

-----------------------------------------------------
--- Constants (Internal to module)
-----------------------------------------------------

local annunciator_labels = {
	"MASTER_WARNING",
	"FIRE_WARNING",
	"OIL_LOW_PRESSURE",
	"FUEL_LOW_PRESSURE",
	"ANTI_ICE",
	"STARTER_ENGAGED",
	"APU",
	"MASTER_CAUTION",
	"VACUUM",
	"HYD_LOW_PRESSURE",
	"AUX_FUEL_PUMP",
	"PARKING_BRAKE",
	"VOLTS_LOW",
	"DOOR",
}

--- Ordered operator list: multi-char operators first so they are checked before single-char prefixes.
local OPERATOR_ORDER = { "!=", "<=", ">=", "<", ">", "=" }

--- Operator registry: maps operator strings to comparison functions.
local OPERATOR_MAP = {
	["!="] = function(v, t)
		return v ~= t
	end,
	["<="] = function(v, t)
		return v <= t
	end,
	[">="] = function(v, t)
		return v >= t
	end,
	["<"] = function(v, t)
		return v < t
	end,
	[">"] = function(v, t)
		return v > t
	end,
	["="] = function(v, t)
		return v == t
	end,
}

-----------------------------------------------------
--- Internal Helpers
-----------------------------------------------------

--- Validates a condition string during config parsing.
local function is_valid_condition(cond_str)
	local s = tostring(cond_str):gsub("%s", "")
	for _, op in ipairs(OPERATOR_ORDER) do
		if s:sub(1, #op) == op then
			local threshold = tonumber(s:sub(#op + 1))
			if threshold then
				return true
			end
		end
	end
	if tonumber(s) then
		return true
	end
	return false
end

--- Compiles a condition string into a callable table during initialization.
--- `context` is an optional string (e.g. config key name) included in error/warning logs.
--- Returns { op = function, threshold = number } or a fail-safe that always returns false.
local function compile_condition(cond_str, context)
	local s = tostring(cond_str):gsub("%s", "")

	-- Try operator+threshold forms using the ordered list (multi-char before single-char)
	for _, op in ipairs(OPERATOR_ORDER) do
		if s:sub(1, #op) == op then
			local threshold = tonumber(s:sub(#op + 1))
			if threshold then
				return { op = OPERATOR_MAP[op], threshold = threshold }
			end
		end
	end

	-- Bare number → equality check
	local bare = tonumber(s)
	if bare then
		return {
			op = function(v, t)
				return v == t
			end,
			threshold = bare,
		}
	end

	-- Invalid condition: fail-safe that always returns false
	local msg = "Invalid LED condition '" .. tostring(cond_str) .. "'"
	if context then
		msg = msg .. " (key: " .. context .. ")"
	end
	msg = msg .. ", defaulting to always OFF."
	log.warning(msg)
	return {
		op = function()
			return false
		end,
		threshold = 0,
	}
end

--- Returns true when the compiled condition is satisfied (LED should be ON).
--- `compiled_cond` is a table with { op = function, threshold = number }.
local function eval_condition(val, compiled_cond)
	return compiled_cond.op(val, compiled_cond.threshold)
end

-----------------------------------------------------
--- Public API
-----------------------------------------------------

--- Read a key=value config file into nav_bindings table.
--- Returns true if successful, false otherwise.
function config.read_file(path, nav_bindings)
	local cfg_file = io.open(path, "r")
	if cfg_file then
		for line in cfg_file:lines() do
			-- Skip comments/empty lines and parse key=value
			if not line:match("^%s*#") and line:match("=") then
				local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
				if key and value then
					value = util.trim(value)
					-- Remove surrounding quotes only if both present
					value = value:match('^"(.-)"$') or value
					nav_bindings[key] = value
				end
			end
		end
		cfg_file:close()
		return true
	else
		return false
	end
end

--- Validate that all config keys are recognized.
--- `context` must contain: { modes, default_selections, default_button_labels, up_down_modes, outer_inner_modes }
--- Returns true if valid, false otherwise.
function config.validate_keys(nav_bindings, context)
	local modes = context.modes
	local default_selections = context.default_selections
	local default_button_labels = context.default_button_labels
	local up_down_modes = context.up_down_modes
	local outer_inner_modes = context.outer_inner_modes

	local valid_keys_set = {}
	local function add_key(key)
		valid_keys_set[key] = true
	end

	local missing_required_keys = {} -- New table to track explicitly required keys
	local validation_failed = false -- Flag to indicate if any validation step fails

	-- **Step 1: Check for the presence and validity of the "MODES" key**
	-- 'modes' is a global variable populated from nav_bindings.MODES.
	-- If nav_bindings["MODES"] is nil or an empty string, 'modes' will be an empty table.
	if not nav_bindings["MODES"] or #modes == 0 then
		table.insert(missing_required_keys, "MODES")
		validation_failed = true
	end
	add_key("MODES") -- Mark 'MODES' as a valid key to prevent it from being flagged as 'invalid' if it exists.

	-- **Step 2: Whitelist <MODE>_SELECTOR_LABELS for each declared mode**
	-- Selector labels are optional: a mode that omits them falls back to the
	-- default selector ring in the map builder (mapbuilder.lua). So we only
	-- recognize the key as valid when it appears. The sole hard requirement
	-- on modes is a non-empty MODES (Step 1); a misspelled mode name is still
	-- caught by the invalid-key whitelist built from MODES below.
	if #modes > 0 then
		for _, mode in ipairs(modes) do
			add_key(mode .. "_SELECTOR_LABELS")
		end
	end

	-- Button Labels: MODE_SELECTION_BUTTON_LABELS
	add_key("KNOB_CHANNEL_TIMEOUT")
	-- Auto-view keys (see dispatch.lua "Public: Auto View")
	add_key("VIEW_RETURN")
	add_key("VIEW_SWITCH_DELAY")
	add_key("VIEW_RETURN_DELAY")
	add_key("VIEW_BUTTON_ACTIVITY")
	for _, mode in ipairs(modes) do
		add_key(mode .. "_VIEW")
		for _, selection in ipairs(default_selections) do
			add_key(mode .. "_" .. selection .. "_VIEW")
			add_key(mode .. "_" .. selection .. "_BUTTON_LABELS")
			add_key(mode .. "_" .. selection .. "_KNOB_LABELS")
			add_key(mode .. "_" .. selection .. "_CHANNEL_LABELS")
			for n = 1, 8 do
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_UP")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_DOWN")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_INNER_UP")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_INNER_DOWN")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_KNOB_LABELS")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_OUTER_RING_LABEL_DR")
				add_key(mode .. "_" .. selection .. "_CH" .. n .. "_INNER_RING_LABEL_DR")
			end
		end
	end

	-- Switch labels, actions and leds
	add_key("SWITCH_LABELS")
	for i = 1, 7 do
		add_key("SWITCH" .. i .. "_LED")
		add_key("SWITCH" .. i .. "_UP")
		add_key("SWITCH" .. i .. "_DOWN")
	end

	-- Button Actions and LEDs (including general mode-level and specific mode-selection combinations)
	for _, mode in ipairs(modes) do
		for _, button_label in ipairs(default_button_labels) do
			add_key(mode .. "_" .. button_label .. "_BUTTON")
			add_key(mode .. "_" .. button_label .. "_BUTTON_LED")
			for _, ud_mode in ipairs(up_down_modes) do
				add_key(mode .. "_" .. button_label .. "_" .. string.upper(ud_mode) .. "_BUTTON")
			end
			for _, selection in ipairs(default_selections) do
				add_key(mode .. "_" .. selection .. "_" .. button_label .. "_BUTTON")
				add_key(mode .. "_" .. selection .. "_" .. button_label .. "_BUTTON_LED")
				add_key(mode .. "_" .. selection .. "_" .. button_label .. "_BUTTON_LONG_CLICK")
				-- Channel-aware button commands (resolved against the active knob channel)
				for n = 1, 8 do
					add_key(mode .. "_" .. selection .. "_" .. button_label .. "_CH" .. n .. "_BUTTON")
				end
				for _, ud_mode in ipairs(up_down_modes) do
					add_key(
						mode .. "_" .. selection .. "_" .. button_label .. "_" .. string.upper(ud_mode) .. "_BUTTON"
					)
				end
			end
		end
	end

	-- Twist Knob Actions
	for _, mode in ipairs(modes) do
		for _, selection in ipairs(default_selections) do
			for _, ud_mode in ipairs(up_down_modes) do
				add_key(mode .. "_" .. selection .. "_" .. string.upper(ud_mode))
			end
			for _, oi_mode in ipairs(outer_inner_modes) do
				for _, ud_mode in ipairs(up_down_modes) do
					add_key(mode .. "_" .. selection .. "_" .. string.upper(oi_mode) .. "_" .. string.upper(ud_mode))
				end
			end
		end
	end

	-- Global LED Bindings (Annunciator and Gear)
	add_key("GEAR_DEPLOYMENT_LED")
	for _, label in ipairs(annunciator_labels) do
		add_key(label .. "_LED")
		for i = 1, 16 do
			add_key(label .. "_" .. tostring(i) .. "_LED")
		end
	end

	-- Manual Trim Configuration
	add_key("TRIM_INCREMENT")
	add_key("TRIM_BOOST")
	add_key("HDG_INCREMENT")
	add_key("HDG_BOOST")
	add_key("HDG_BOOST_WINDOW")
	add_key("LONG_CLICK_THRESHOLD")
	add_key("CONTINUOUS_PRESS_THRESHOLD")
	add_key("ROTARY_MIN_INTERVAL")
	add_key("ROTARY_DEDUPE_WINDOW")
	add_key("ROTARY_PRECISION_WINDOW")
	add_key("ROTARY_FAST_WINDOW")
	add_key("KNOB_PRECISION_SELECTIONS")

	-- **Step 3: Check for invalid (unrecognized) keys**
	-- This part identifies keys in the config file that are not defined as valid.
	local invalid_keys_found = {}
	for key, _ in pairs(nav_bindings) do
		if not valid_keys_set[key] then
			table.insert(invalid_keys_found, key)
			validation_failed = true
		end
	end

	-- **Step 4: Report validation results**
	if validation_failed then
		log.error("--- Configuration Keys Validation Failed ---")
		if #missing_required_keys > 0 then
			log.error("Found " .. #missing_required_keys .. " MISSING REQUIRED configuration keys:")
			for _, key in ipairs(missing_required_keys) do
				log.error(' Missing key: "' .. key .. '"')
			end
		end
		if #invalid_keys_found > 0 then
			log.error("Found " .. #invalid_keys_found .. " INVALID (unrecognized) configuration keys in config file:")
			for _, key in ipairs(invalid_keys_found) do
				log.error(' Invalid key: "' .. key .. '"')
			end
		end
		log.error("---------------------------------------------")
		return false -- Indicates validation failed
	else
		log.info("All configuration keys in bravo_multi-mode.cfg are valid.")
		return true -- Indicates validation passed
	end
end

--- Validate that all config values have correct structure and types.
--- `context` must contain: { two_param_led_keys } (the lookup table)
--- Returns true if valid, false otherwise.
function config.validate_values(nav_bindings, context)
	local two_param_led_keys = context.two_param_led_keys

	-- Set of declared <MODE>_<SELECTION> combinations, used to validate the
	-- tokens listed in KNOB_PRECISION_SELECTIONS.
	local declared_mode_selections = {}
	for _, mode in ipairs(context.modes or {}) do
		for _, selection in ipairs(context.default_selections or {}) do
			declared_mode_selections[mode .. "_" .. selection] = true
		end
	end

	local invalid_value_entries = {}
	log.info("Starting configuration value validation...")

	for key, value_string in pairs(nav_bindings) do
		if util.ends_with(key, "_SELECTOR_LABELS") then
			local values = util.create_table(value_string)
			if #values < 2 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of values for SELECTOR_LABELS. Expected at least 2, but found "
						.. #values
						.. ".",
				})
			end
		elseif util.ends_with(key, "_BUTTON_LABELS") then
			local values = util.create_table(value_string)
			if #values ~= 8 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of values for BUTTON_LABELS. Expected 8, but found " .. #values .. ".",
				})
			end
		elseif util.ends_with(key, "_KNOB_LABELS") then
			local values = util.create_table(value_string)
			if #values < 1 and #values > 2 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of values for BUTTON_LABELS. Expected 1 or 2, but found "
						.. #values
						.. ".",
				})
			end
		elseif util.ends_with(key, "_CHANNEL_LABELS") then
			-- Channel labels are display text, not commands: only check the count.
			local values = util.create_table(value_string)
			if #values < 2 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of values for CHANNEL_LABELS. Expected at least 2, but found "
						.. #values
						.. ".",
				})
			end
		elseif util.ends_with(key, "_RING_LABEL_DR") then
			-- Dataref-backed ring labels are a dataref path plus display text,
			-- not commands: format '<dataref>,<label0>,<label1>'. Only check
			-- the format; the dataref itself is resolved lazily at runtime.
			local values = util.create_table(value_string)
			if #values ~= 3 or values[1] == "" or values[2] == "" or values[3] == "" then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid format for RING_LABEL_DR. Expected '<dataref>,<label0>,<label1>' "
						.. "(3 non-empty comma-separated values), but found "
						.. #values
						.. ".",
				})
			end
		elseif key == "SWITCH_LABELS" then
			local values = util.create_table(value_string)
			if #values ~= 7 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of values for BUTTON_LABELS. Expected 7, but found " .. #values .. ".",
				})
			end
		elseif key == "MODES" then
			local values = util.create_table(value_string)
			if #values < 1 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "MODES must list at least one mode.",
				})
			end
		elseif util.ends_with(key, "_LED") then
			local binding_parameters = util.create_table(value_string)

			if #binding_parameters < 2 or #binding_parameters > 3 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Invalid number of parameters for LED. Expected 2 or 3 (DataRef, Number[, Number]), but found "
						.. #binding_parameters
						.. ".",
				})
			else
				-- Common validation for all _LED keys (DataRef existence and condition parameter type)
				local dr_string = binding_parameters[1]
				local dr_table = util.safe_dataref_lookup(dr_string)
				local cond_param = binding_parameters[2]

				if dr_table == nil then
					table.insert(invalid_value_entries, {
						key = key,
						value = value_string,
						reason = "First parameter '" .. tostring(binding_parameters[1]) .. "' is not a valid DataRef.",
					})
				end

				if not is_valid_condition(cond_param) then
					table.insert(invalid_value_entries, {
						key = key,
						value = value_string,
						reason = "Second parameter '"
							.. tostring(binding_parameters[2])
							.. "' is not a valid LED condition (expected e.g. '>0', '!=1', '=0').",
					})
				end

				-- Apply specific parameter count rules based on the key
				if two_param_led_keys[key] then
					-- For the explicitly listed keys, only 2 parameters are allowed.
					-- This implicitly means no index is required, even if the DataRef is an array.
					if #binding_parameters ~= 2 then
						table.insert(invalid_value_entries, {
							key = key,
							value = value_string,
							reason = "Invalid number of parameters for this LED. Expected exactly 2 (DataRef, Number), but found "
								.. #binding_parameters
								.. ".",
						})
					end
				else
					-- For all other _LED keys, apply the general 2 or 3 parameter rule with array checks.

					if #binding_parameters == 3 then
						local index_param = tonumber(binding_parameters[3])
						local is_array_dataref = false
						if dr_table ~= nil then -- Only check array type if DataRef was valid
							is_array_dataref = util.is_dataref_array(dr_table)
						end

						if not is_array_dataref then
							table.insert(invalid_value_entries, {
								key = key,
								value = value_string,
								reason = "DataRef is not an array, but an index parameter was provided. Only 2 parameters allowed.",
							})
						elseif index_param == nil then
							table.insert(invalid_value_entries, {
								key = key,
								value = value_string,
								reason = "Third parameter '"
									.. tostring(binding_parameters[3])
									.. "' is not a valid number (expected DataRef index).",
							})
						end
					elseif #binding_parameters == 2 then
						local is_array_dataref = false
						if dr_table ~= nil then -- Only check array type if DataRef was valid
							is_array_dataref = util.is_dataref_array(dr_table)
						end
						if is_array_dataref then
							table.insert(invalid_value_entries, {
								key = key,
								value = value_string,
								reason = "DataRef is an array but no index was provided. An index parameter is required.",
							})
						end
					end
				end
			end
		elseif key == "KNOB_PRECISION_SELECTIONS" then
			-- Comma-separated list of <MODE>_<SELECTION> tokens that use the
			-- aggressive rotary dedupe window. Unknown tokens are rejected so
			-- typos surface immediately instead of silently doing nothing.
			for _, token in ipairs(util.create_table(value_string)) do
				if token ~= "" and not declared_mode_selections[token] then
					table.insert(invalid_value_entries, {
						key = key,
						value = value_string,
						reason = "Token '" .. token .. "' is not a declared <MODE>_<SELECTION> combination.",
					})
				end
			end
		elseif key == "VIEW_RETURN" then
			-- Either the special 'restore' value (head-pose restore via
			-- set/get_pilots_head) or an X-Plane view command such as
			-- sim/view/quick_look_5.
			if value_string ~= "restore" and not util.safe_command_lookup(value_string) then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "VIEW_RETURN must be 'restore' or a valid X-Plane command, but '" .. tostring(
						value_string
					) .. "' is not a valid X-Plane Command or caused an error during lookup.",
				})
			end
		elseif key == "VIEW_BUTTON_ACTIVITY" then
			-- 'on'/'off' toggle: when 'on', any button press acts like knob
			-- detent activity (instant jump to the assigned view when idle,
			-- return-timer refresh while the view is showing); when 'off',
			-- only 3-way switch buttons move the view.
			local normalized = string.lower(value_string)
			if normalized ~= "on" and normalized ~= "off" then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "VIEW_BUTTON_ACTIVITY must be 'on' or 'off', but got '" .. tostring(value_string) .. "'.",
				})
			end
		elseif
			key == "TRIM_INCREMENT"
			or key == "TRIM_BOOST"
			or key == "HDG_INCREMENT"
			or key == "HDG_BOOST"
			or key == "HDG_BOOST_WINDOW"
			or key == "LONG_CLICK_THRESHOLD"
			or key == "CONTINUOUS_PRESS_THRESHOLD"
			or key == "ROTARY_MIN_INTERVAL"
			or key == "ROTARY_DEDUPE_WINDOW"
			or key == "ROTARY_PRECISION_WINDOW"
			or key == "ROTARY_FAST_WINDOW"
			or key == "VIEW_SWITCH_DELAY"
			or key == "VIEW_RETURN_DELAY"
		then
			local num_value = tonumber(value_string)
			if num_value == nil then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Value '" .. tostring(value_string) .. "' is not a valid number.",
				})
			elseif num_value <= 0 then
				table.insert(invalid_value_entries, {
					key = key,
					value = value_string,
					reason = "Value '" .. tostring(value_string) .. "' must be greater than 0.",
				})
			end
		else -- For other keys, assume the value is a command string
			local command_name = util.create_table(value_string)
			-- Check if it's a known internal command that will be created by this script
			for i = 1, #command_name do
				if
					command_name[i] == "FlyWithLua/Bravo++/cf_mode_button"
					or command_name[i] == "FlyWithLua/Bravo++/switch_mode_button"
					or command_name[i] == "FlyWithLua/Bravo++/toggle_mode_select"
					or command_name[i] == "FlyWithLua/Bravo++/channel_list_open"
					or command_name[i] == "FlyWithLua/Bravo++/hdg_step_up_handler"
					or command_name[i] == "FlyWithLua/Bravo++/hdg_step_down_handler"
				then
					-- Log a debug message and skip validation for this internal command
					log.debug(
						"Skipping command validation for internal command: '"
							.. command_name[i]
							.. "' (will be created later)."
					)
				elseif not util.safe_command_lookup(command_name[i]) then -- Check if the command exists using XPLMFindCommand
					table.insert(invalid_value_entries, {
						key = key,
						value = value_string,
						reason = "'"
							.. tostring(command_name[i])
							.. "' is not a valid X-Plane Command or caused an error during lookup.",
					})
				end
			end
		end
	end

	if #invalid_value_entries > 0 then
		log.error("--- Configuration Values Validation Failed ---")
		for _, entry in ipairs(invalid_value_entries) do
			log.error("Key: '" .. entry.key .. "', Value: '" .. entry.value .. "', Reason: " .. entry.reason)
		end
		return false
	else
		log.info("All configuration values in bravo_multi-mode.cfg are valid.")
		return true
	end
end

--- Read global user preferences from a key=value file.
--- Unlike read_file(), this does not fail when the file is missing, as it
--- is an optional user-provided configuration layer.
--- Returns true if the file was found and parsed, false otherwise.
local function read_preferences(path, table)
	local cfg_file = io.open(path, "r")
	if not cfg_file then
		return false
	end

	for line in cfg_file:lines() do
		if not line:match("^%s*#") and line:match("=") then
			local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
			if key and value then
				value = util.trim(value)
				value = value:match('^"(.-)"$') or value
				table[key] = value
			end
		end
	end

	cfg_file:close()
	return true
end

-- Expose compile_condition, eval_condition, and read_preferences for use by the main script during initialization
config.compile_condition = compile_condition
config.eval_condition = eval_condition
config.read_preferences = read_preferences

return config
