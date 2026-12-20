--[[
    bravo++.dispatch - Command and Action Mapping Module

    Responsibilities:
    - Build and maintain action maps from parsed config (nav_bindings)
    - Execute button actions (click, hold, long_click, up/down switch)
    - Execute twist knob actions (outer/inner, up/down)
    - Execute rocker switch commands
    - Execute trim wheel commands with boost logic
    - Manage mode cycling (mode up/down, cf mode, switch mode)
    - Provide selector refresh and button label updates

    This module is the "brain" that maps hardware inputs to software actions.
]]

local util = require("bravo++.util")
local log = require("bravo++.log")

-- FlyWithLua global command functions (undefined in luacheck, available at runtime)
-- luacheck: ignore 2143
local command_once_fn = _G.command_once
-- luacheck: ignore 2143
local command_begin_fn = _G.command_begin
-- luacheck: ignore 2143
local command_end_fn = _G.command_end

local dispatch = {}

-- ============================================================
-- Internal State (initialized by init())
-- ============================================================

local button_map_actions = {} -- [mode][selection|button][label] -> {ON_CLICK, ON_HOLD, ...}
local button_is_switch_map = {} -- [mode][ALL|selection][label] -> boolean
local twist_knob_map_actions = {} -- [mode][selection][direction] -> action
local rocker_switch_led_states = {}

-- Knob channel state (selections with more than two knob channels)
local channel_map_labels = {} -- [mode][selection] -> {label1, label2, ...}
local channel_map_actions = {} -- [mode][selection][n] -> {UP, DOWN}
local channel_current = {} -- [mode][selection] -> n (remembered per selection)
local channel_select_active = false
local channel_select_index = 1 -- highlighted row while the selection list is open
local channel_select_open_time = 0
local channel_select_timeout = 4.0

-- Mode/switch state (mirrored from bravo++.state but kept local for fast access)
local current_mode = nil
local current_selection = nil
local current_cf_mode = "outer"
local current_switch_mode = "up"
local mode_select = false

-- Precision selection set: "<MODE>_<SEL>" tokens from KNOB_PRECISION_SELECTIONS.
-- When the current selection is one of these, the decoder uses the aggressive
-- rotary dedupe window (bounce-echo suppression for fine selections such as
-- G1000 FMS letter scroll) instead of the fast base window.
local precision_selections = {}

-- Trim state
local trim_last_click_time = 0
local trim_dataref = nil
local trim_increment = 0.01
local trim_boost_factor = 3
local trim_boost_window = 0.2

-- Heading bug stepper state: a dataref command with native boost, mirroring
-- the trim wheel. Each click writes increment * boost_factor straight to
-- sim/cockpit/autopilot/heading (wrapped 0-360), so a fast twist steps by
-- the multiplier instead of relying on command repeats (which X-Plane may
-- coalesce and which lag the gesture).
local hdg_dataref = nil
local hdg_increment = 1.0 -- degrees per click
local hdg_boost_factor = 1 -- multiplier when clicks land within the boost window
local hdg_boost_window = 0.2 -- seconds
local hdg_last_click_time = 0

-- Button command state for continuous/long-press tracking
local command_state = {}
local arrow_color = 0xFF00FF00

-- Tracks which buttons have an explicit long-press (hold) action (for UI dot).
-- button_hold_map[mode][sel][btn] holds selection-aware marks; mode-level
-- (ALT-selection) marks live in button_mode_hold_map[mode][btn] so a mode-level
-- scalar can never collide with a selection name ("ALT", "VS", ...) sharing the
-- same key namespace.
local button_hold_map = {}
local button_mode_hold_map = {}

-- Thresholds (set from config during init)
local long_click_threshold = 0.5
local continuous_press_threshold = 1.0

-- Reference to external maps passed in during init
local selection_map_labels = nil
local button_map_labels = nil
local modes = nil
local default_selections = nil
local default_button_labels = nil
local nav_bindings = nil

-- Mode select command mapping
local mode_select_command = {
	UP = "FlyWithLua/Bravo++/cycle_mode_up",
	DOWN = "FlyWithLua/Bravo++/cycle_mode_down",
}

-- ============================================================
-- Initialization
-- ============================================================

--- Initialize the dispatch module with parsed config and external references.
--- @param bindings table  Parsed configuration bindings from bravo++.config
--- @param ctx table  Context table containing modes, selections, labels, etc.
function dispatch.init(bindings, ctx)
	nav_bindings = bindings
	modes = ctx.modes or {}
	default_selections = ctx.default_selections or {}
	default_button_labels = ctx.default_button_labels or {}
	selection_map_labels = ctx.selection_map_labels or {}
	button_map_labels = ctx.button_map_labels or {}

	current_mode = modes[1]
	current_selection = default_selections[1]

	-- Thresholds from config
	local is_windows = (package.config and package.config:sub(1, 1) == "\\")
	long_click_threshold = nav_bindings.LONG_CLICK_THRESHOLD and tonumber(nav_bindings.LONG_CLICK_THRESHOLD)
		or (is_windows and 0.250 or 0.500)
	continuous_press_threshold = nav_bindings.CONTINUOUS_PRESS_THRESHOLD
			and tonumber(nav_bindings.CONTINUOUS_PRESS_THRESHOLD)
		or (is_windows and 0.750 or 1.0)

	-- Trim config
	trim_increment = tonumber(nav_bindings.TRIM_INCREMENT) or 0.01
	trim_boost_factor = tonumber(nav_bindings.TRIM_BOOST) or 3

	-- Heading bug stepper: dataref command with native boost (see the
	-- Heading Bug Stepper section below).
	hdg_increment = tonumber(nav_bindings.HDG_INCREMENT) or 1.0
	hdg_boost_factor = tonumber(nav_bindings.HDG_BOOST) or 1
	hdg_boost_window = tonumber(nav_bindings.HDG_BOOST_WINDOW) or 0.2
	log.info(
		string.format(
			"Heading stepper: increment %.2f deg, boost %s, window %.2fs",
			hdg_increment,
			tostring(hdg_boost_factor),
			hdg_boost_window
		)
	)

	log.info("Initializing button action map...")
	dispatch:_build_button_action_map()

	log.info("Initializing twist knob action map...")
	dispatch:_build_twist_knob_action_map()

	channel_select_timeout = tonumber(nav_bindings.KNOB_CHANNEL_TIMEOUT) or 4.0

	-- Precision selections: "<MODE>_<SEL>" tokens that use the aggressive
	-- rotary dedupe window (see dispatch.is_knob_precision_context).
	precision_selections = {}
	if util.is_string(nav_bindings.KNOB_PRECISION_SELECTIONS) then
		for _, token in ipairs(util.create_table(nav_bindings.KNOB_PRECISION_SELECTIONS)) do
			if token ~= "" then
				precision_selections[token] = true
			end
		end
		if next(precision_selections) ~= nil then
			local tokens = {}
			for token in pairs(precision_selections) do
				table.insert(tokens, token)
			end
			table.sort(tokens)
			log.info("Precision rotary selections: " .. table.concat(tokens, ", "))
		end
	end

	log.info("Initializing knob channel map...")
	dispatch:_build_channel_map()

	log.info("Dispatch module initialized.")
end

--- Decide whether the current knob interaction context needs the aggressive
--- (precision) rotary dedupe window. Consulted by the decoder on every rotary
--- event; keep it cheap. True when:
---   * mode-select is held (knob navigates the mode list), or
---   * the channel-select popup is open (knob scrolls the popup list), or
---   * the current selection is declared in KNOB_PRECISION_SELECTIONS
---     (e.g. G1000 FMS letter/cursor scroll, where bounce echoes skip letters).
--- Everything else (altitude/DH/value tuning) stays on the fast base window.
function dispatch.is_knob_precision_context()
	if mode_select or channel_select_active then
		return true
	end
	if current_mode and current_selection then
		local key = current_mode .. "_" .. current_selection
		if precision_selections[key] then
			return true
		end
	end
	return false
end

--- Set the dataref table for trim (called after X-Plane dataref system is ready)
function dispatch.set_trim_dataref(dr)
	trim_dataref = dr
end

--- Set the dataref table for the heading bug stepper (called after the
--- X-Plane dataref system is ready). nil disables the stepper.
function dispatch.set_hdg_dataref(dr)
	hdg_dataref = dr
	if dr == nil then
		log.warning("Heading stepper: dataref not available; HDG knob commands will be inert.")
	end
end

-- ============================================================
-- Internal: Build Action Maps
-- ============================================================

-- luacheck: no unused args
function dispatch:_build_button_action_map()
	button_map_actions = {}
	button_hold_map = {}
	button_mode_hold_map = {}
	button_is_switch_map = {}

	local up_down = { "UP", "DOWN" }

	for i = 1, #modes do
		button_map_actions[modes[i]] = {}
		button_hold_map[modes[i]] = {}
		button_mode_hold_map[modes[i]] = {}
		button_is_switch_map[modes[i]] = {}
		button_is_switch_map[modes[i]]["ALL"] = {}

		for j = 1, #default_selections do
			local sel = default_selections[j]
			button_map_actions[modes[i]][sel] = button_map_actions[modes[i]][sel] or {}
			button_hold_map[modes[i]][sel] = button_hold_map[modes[i]][sel] or {}
			button_is_switch_map[modes[i]][sel] = button_is_switch_map[modes[i]][sel] or {}

			for k = 1, #default_button_labels do
				local btn = default_button_labels[k]
				button_map_actions[modes[i]][btn] = button_map_actions[modes[i]][btn] or {}
				button_map_actions[modes[i]][sel][btn] = button_map_actions[modes[i]][sel][btn] or {}

				-- Handle ALT selection: buttons are mode-level, not selection-aware
				if sel == "ALT" and nav_bindings[modes[i] .. "_" .. btn .. "_BUTTON"] then
					local full_key = modes[i] .. "_" .. btn .. "_BUTTON"
					local bindings = util.create_table(nav_bindings[full_key])

					button_map_actions[modes[i]][btn]["ON_CLICK"] = bindings[1]
					log.info("Adding " .. full_key .. " = " .. bindings[1] .. " for ON_CLICK")

					local on_hold_action = bindings[2] or bindings[1]
					button_map_actions[modes[i]][btn]["ON_HOLD"] = on_hold_action
					log.info("Adding " .. full_key .. " = " .. on_hold_action .. " for ON_HOLD")

					-- Explicit long-press action (second command) -> mark for UI dot
					if bindings[2] then
						button_mode_hold_map[modes[i]][btn] = true
					end
				elseif sel == "ALT" and not nav_bindings[modes[i] .. "_" .. btn .. "_BUTTON"] then
					-- ALT buttons with UP/DOWN switch behavior
					local is_current_button_a_switch = false

					for l = 1, #up_down do
						local full_key = modes[i] .. "_" .. btn .. "_" .. up_down[l] .. "_BUTTON"
						local bindings = util.create_table(nav_bindings[full_key])

						if bindings[1] then
							button_map_actions[modes[i]][btn][up_down[l]] = button_map_actions[modes[i]][btn][up_down[l]]
								or {}
							button_map_actions[modes[i]][btn][up_down[l]]["ON_CLICK"] = bindings[1]
							log.info("Adding " .. full_key .. " = " .. bindings[1] .. " for ON_CLICK")

							local on_hold_action = bindings[2] or bindings[1]
							button_map_actions[modes[i]][btn][up_down[l]]["ON_HOLD"] = on_hold_action
							log.info("Adding " .. full_key .. " = " .. on_hold_action .. " for ON_HOLD")

							button_map_actions[modes[i]][btn][up_down[l]]["ON_LONG_CLICK"] =
								"FlyWithLua/Bravo++/switch_mode_button"
							log.info(
								"Adding " .. full_key .. " = FlyWithLua/Bravo++/switch_mode_button for ON_LONG_CLICK"
							)

							is_current_button_a_switch = true
						end
					end

					if is_current_button_a_switch then
						button_is_switch_map[modes[i]]["ALL"][btn] = is_current_button_a_switch
					end
				end

				-- Selection-aware button bindings
				local key = modes[i] .. "_" .. sel
				local full_key = key .. "_" .. btn .. "_BUTTON"
				local bindings = util.create_table(nav_bindings[full_key])
				local is_select_context_aware = false

				-- Optional channel-aware button: per-channel commands
				-- (<SEL>_<BTN>_CHn_BUTTON) resolved against the currently
				-- selected knob channel at press time.
				local channel_labels = util.is_string(nav_bindings[key .. "_CHANNEL_LABELS"])
					and util.create_table(nav_bindings[key .. "_CHANNEL_LABELS"])
				if channel_labels then
					local channels = {}
					local has_channel_button = false
					for n = 1, #channel_labels do
						local ch_full_key = key .. "_" .. btn .. "_CH" .. n .. "_BUTTON"
						local ch_bindings = util.create_table(nav_bindings[ch_full_key])
						if ch_bindings[1] then
							channels[n] = {
								["ON_CLICK"] = ch_bindings[1],
								["ON_HOLD"] = ch_bindings[2] or ch_bindings[1],
							}
							has_channel_button = true
							-- Explicit per-channel long-press action (second
							-- command) -> mark for UI hold-dot, same rule as
							-- plain buttons.
							if ch_bindings[2] then
								button_hold_map[modes[i]][sel][btn] = true
							end
							log.info(
								"Adding "
									.. ch_full_key
									.. " = "
									.. ch_bindings[1]
									.. " for channel-aware button "
									.. modes[i]
									.. " "
									.. sel
									.. " "
									.. btn
							)
						end
					end
					if has_channel_button then
						button_map_actions[modes[i]][sel][btn]["CHANNELS"] = channels
						is_select_context_aware = true
					end
				end

				if bindings[1] then
					button_map_actions[modes[i]][sel][btn]["ON_CLICK"] = bindings[1]
					log.info("Adding " .. full_key .. " = " .. bindings[1] .. " for ON_CLICK")

					local on_hold_action = bindings[2] or bindings[1]
					button_map_actions[modes[i]][sel][btn]["ON_HOLD"] = on_hold_action
					log.info("Adding " .. full_key .. " = " .. on_hold_action .. " for ON_HOLD")

					-- Explicit long-press action (second command) -> mark for UI dot
					if bindings[2] then
						button_hold_map[modes[i]][sel][btn] = true
					end

					-- Optional long-click action (e.g. opening the knob channel list)
					local long_key = full_key .. "_LONG_CLICK"
					if nav_bindings[long_key] then
						button_map_actions[modes[i]][sel][btn]["ON_LONG_CLICK"] = nav_bindings[long_key]
						button_map_actions[modes[i]][sel][btn]["ON_HOLD"] = nav_bindings[long_key]
						button_hold_map[modes[i]][sel][btn] = true
						log.info(
							"Adding " .. long_key .. " = " .. nav_bindings[long_key] .. " for ON_LONG_CLICK/ON_HOLD"
						)
					end

					is_select_context_aware = true
				else
					-- Selection-aware buttons with UP/DOWN switch behavior
					local is_current_button_a_switch = false

					for l = 1, #up_down do
						full_key = key .. "_" .. btn .. "_" .. up_down[l] .. "_BUTTON"
						bindings = util.create_table(nav_bindings[full_key])

						if bindings[1] then
							button_map_actions[modes[i]][sel][btn][up_down[l]] = button_map_actions[modes[i]][sel][btn][up_down[l]]
								or {}
							button_map_actions[modes[i]][sel][btn][up_down[l]]["ON_CLICK"] = bindings[1]
							log.info("Adding " .. full_key .. " = " .. bindings[1] .. " for ON_CLICK")

							local on_hold_action = bindings[2] or bindings[1]
							button_map_actions[modes[i]][sel][btn][up_down[l]]["ON_HOLD"] = on_hold_action
							log.info("Adding " .. full_key .. " = " .. on_hold_action .. " for ON_HOLD")

							button_map_actions[modes[i]][sel][btn][up_down[l]]["ON_LONG_CLICK"] =
								"FlyWithLua/Bravo++/switch_mode_button"
							log.info(
								"Adding " .. full_key .. " = FlyWithLua/Bravo++/switch_mode_button for ON_LONG_CLICK"
							)

							is_current_button_a_switch = true
							is_select_context_aware = true
						end
					end

					if is_current_button_a_switch then
						button_is_switch_map[modes[i]][sel][btn] = is_current_button_a_switch
					end
				end

				if not is_select_context_aware and sel == "ALT" then
					log.info(
						"************* Adding is switch to ALL ************ "
							.. tostring(button_is_switch_map[modes[i]]["ALL"][btn])
					)
				end
			end
		end
	end
end

-- luacheck: ignore 212
function dispatch:_build_twist_knob_action_map()
	twist_knob_map_actions = {}

	local up_down = { "UP", "DOWN" }
	local outer_inner = { "OUTER", "INNER" }

	for i = 1, #modes do
		twist_knob_map_actions[modes[i]] = {}

		for j = 1, #default_selections do
			local sel = default_selections[j]
			twist_knob_map_actions[modes[i]][sel] = {}

			local outer_map = {}
			for l = 1, #outer_inner do
				local oi = outer_inner[l]
				outer_map[oi] = {}

				for k = 1, #up_down do
					local dir = up_down[k]
					local key = modes[i] .. "_" .. sel

					-- Check for INNER-specific binding (fallback if no OUTER/INNER specified)
					if oi == "INNER" and nav_bindings[key .. "_" .. dir] then
						local full_key = key .. "_" .. dir
						twist_knob_map_actions[modes[i]][sel][dir] = nav_bindings[full_key]
						log.info("Adding " .. full_key .. " = " .. nav_bindings[full_key])
					end

					-- Check for OUTER/INNER specific binding
					if nav_bindings[key .. "_" .. oi .. "_" .. dir] then
						local full_key = key .. "_" .. oi .. "_" .. dir
						outer_map[oi][dir] = nav_bindings[full_key]
						twist_knob_map_actions[modes[i]][sel] = outer_map
						log.info("Adding " .. full_key .. " = " .. nav_bindings[full_key] .. " to " .. oi)
					end
				end
			end
		end
	end
end

function dispatch:_build_channel_map()
	channel_map_labels = {}
	channel_map_actions = {}
	channel_current = {}

	for i = 1, #modes do
		channel_map_labels[modes[i]] = {}
		channel_map_actions[modes[i]] = {}
		channel_current[modes[i]] = {}

		for j = 1, #default_selections do
			local sel = default_selections[j]
			local key = modes[i] .. "_" .. sel
			local labels = util.is_string(nav_bindings[key .. "_CHANNEL_LABELS"])
					and util.create_table(nav_bindings[key .. "_CHANNEL_LABELS"])
				or nil

			if labels and #labels >= 2 then
				channel_map_labels[modes[i]][sel] = labels
				channel_map_actions[modes[i]][sel] = {}
				channel_current[modes[i]][sel] = 1

				for n = 1, #labels do
					local inner_up = nav_bindings[key .. "_CH" .. n .. "_INNER_UP"]
					local inner_down = nav_bindings[key .. "_CH" .. n .. "_INNER_DOWN"]
					local knob_labels = util.is_string(nav_bindings[key .. "_CH" .. n .. "_KNOB_LABELS"])
							and util.create_table(nav_bindings[key .. "_CH" .. n .. "_KNOB_LABELS"])
						or nil
					channel_map_actions[modes[i]][sel][n] = {
						UP = nav_bindings[key .. "_CH" .. n .. "_UP"],
						DOWN = nav_bindings[key .. "_CH" .. n .. "_DOWN"],
						INNER = (inner_up or inner_down) and { UP = inner_up, DOWN = inner_down } or nil,
						LABELS = knob_labels,
					}
					log.info(
						"Channel "
							.. key
							.. " CH"
							.. n
							.. " '"
							.. labels[n]
							.. "' UP="
							.. tostring(channel_map_actions[modes[i]][sel][n].UP)
							.. " DOWN="
							.. tostring(channel_map_actions[modes[i]][sel][n].DOWN)
							.. " INNER="
							.. tostring(channel_map_actions[modes[i]][sel][n].INNER ~= nil)
							.. " LABELS="
							.. tostring(channel_map_actions[modes[i]][sel][n].LABELS ~= nil)
					)
				end
			end
		end
	end
end

-- ============================================================
-- Public: State Accessors/Mutators
-- ============================================================

function dispatch.get_current_mode()
	return current_mode
end

function dispatch.set_current_mode(m)
	dispatch.cancel_channel_list(true)
	current_mode = m
end

function dispatch.get_current_selection()
	return current_selection
end

function dispatch.set_current_selection(s)
	dispatch.cancel_channel_list(true)
	current_selection = s
end

function dispatch.get_current_cf_mode()
	return current_cf_mode
end

function dispatch.get_current_switch_mode()
	return current_switch_mode
end

function dispatch.is_mode_select()
	return mode_select
end

-- ============================================================
-- Public: Mode Cycling
-- ============================================================

--- Cycle to the next mode (up)
function dispatch.cycle_mode_up()
	dispatch.cancel_channel_list(true)
	local index = util.find(modes, current_mode)
	index = (index % #modes) + 1
	current_mode = modes[index]
	return current_mode
end

--- Cycle to the previous mode (down)
function dispatch.cycle_mode_down()
	dispatch.cancel_channel_list(true)
	local index = util.find(modes, current_mode)
	index = ((index - 2) % #modes) + 1
	current_mode = modes[index]
	return current_mode
end

--- Toggle between outer/inner cf mode.
--- On channel-aware selections the O/I button short-press first confirms an
--- open channel selection list; otherwise it toggles the ring only when the
--- currently selected channel defines inner commands. Channels without inner
--- commands ignore the toggle. The ring state is global: the last toggled
--- ring persists across selections and modes.
function dispatch.cycle_cf_mode()
	if channel_select_active then
		dispatch.confirm_channel_list()
		return current_cf_mode
	end

	if dispatch.is_channel_aware(current_mode, current_selection) then
		if not dispatch.channel_has_inner(current_mode, current_selection) then
			-- Selected channel has no inner ring: nothing to toggle.
			return current_cf_mode
		end
	end

	local outer_inner_modes = { "outer", "inner" }
	local index = util.find(outer_inner_modes, current_cf_mode)
	index = (index % #outer_inner_modes) + 1
	current_cf_mode = outer_inner_modes[index]
	return current_cf_mode
end

--- Toggle between up/down switch mode
function dispatch.cycle_switch_mode()
	local up_down_modes = { "up", "down" }
	local index = util.find(up_down_modes, current_switch_mode)
	index = (index % #up_down_modes) + 1
	current_switch_mode = up_down_modes[index]
	return current_switch_mode
end

--- Activate mode select (knob controls mode instead of selection)
function dispatch.activate_mode_select()
	mode_select = true
end

--- Deactivate mode select
function dispatch.deactivate_mode_select()
	mode_select = false
end

-- ============================================================
-- Public: Selector & Button Label Management
-- ============================================================

--- Set the selector index and update current selection label
--- @param idx integer  1-based selector index
--- @param on_update function  Callback to trigger LED refresh (optional)
function dispatch.set_selector_index(idx, on_update)
	if not selection_map_labels or not selection_map_labels[current_mode] then
		return
	end

	local new_label = selection_map_labels[current_mode][idx]
	if new_label and new_label ~= dispatch._get_current_selection_label() then
		dispatch._set_current_selection_label(new_label)
		dispatch.cancel_channel_list(true)
		current_selection = default_selections[idx]
		if on_update then
			on_update()
		end
	end
end

--- Get the current button labels for the active mode/selection
function dispatch.get_current_buttons()
	if button_map_labels and button_map_labels[current_mode] and button_map_labels[current_mode][current_selection] then
		return button_map_labels[current_mode][current_selection]
	end
	return default_button_labels
end

-- Internal label tracking
local current_selection_label = ""
function dispatch._get_current_selection_label()
	return current_selection_label
end
function dispatch._set_current_selection_label(v)
	current_selection_label = v
end
function dispatch.init_selection_label(l)
	current_selection_label = l or ""
end

-- ============================================================
-- Internal: Button Command Execution (hoisted before callers)
-- ============================================================

--- Execute the resolved button command based on current phase
local function _trigger_button_command(button_name)
	local cmds = dispatch.resolve_button_command(button_name)
	if not cmds then
		return
	end

	local is_continuous = command_state[button_name] and command_state[button_name].is_continuous_mode
	local phase = command_state[button_name] and command_state[button_name].phase or "begin"

	local success, err = pcall(function()
		if is_continuous then
			if phase == "begin" then
				log.debug("Trigger command begin: " .. (cmds["ON_HOLD"] or cmds["ON_CLICK"]))
				command_begin_fn(cmds["ON_HOLD"] or cmds["ON_CLICK"])
				command_state[button_name].phase = "continuous"
			elseif phase == "end" then
				log.debug("Trigger command end: " .. (cmds["ON_HOLD"] or cmds["ON_CLICK"]))
				command_end_fn(cmds["ON_HOLD"] or cmds["ON_CLICK"])
			end
		else
			if phase == "long_click" and cmds["ON_LONG_CLICK"] ~= nil then
				log.debug("Trigger long click: " .. cmds["ON_LONG_CLICK"])
				command_once_fn(cmds["ON_LONG_CLICK"])
			else
				-- Channel-aware buttons: with the channel selection list open,
				-- a short press confirms the highlighted channel instead of
				-- firing the click command (mirrors the O/I cf-mode confirm
				-- rule the channel buttons replaced).
				local sel_btn = button_map_actions[current_mode]
					and button_map_actions[current_mode][current_selection]
					and button_map_actions[current_mode][current_selection][button_name]
				if channel_select_active and sel_btn and util.is_table(sel_btn["CHANNELS"]) then
					log.debug("Channel list open: confirming selection instead of click for " .. button_name)
					dispatch.confirm_channel_list()
				else
					log.debug("Trigger click: " .. (cmds["ON_CLICK"] or "sim/none/none"))
					command_once_fn(cmds["ON_CLICK"] or "sim/none/none")
				end
			end
		end
	end)

	if not success then
		log.error("Button dispatch error for " .. button_name .. ": " .. tostring(err))
	end
end

-- ============================================================
-- Public: Button Action Execution
-- ============================================================

--- Resolve the command string for a given button and interaction type.
--- Returns the resolved command table/string, or nil if not found.
function dispatch.resolve_button_command(button_name)
	local cmd = "sim/none/none"

	-- 1) Check mode-level button (e.g., ALT selection buttons)
	if
		util.is_string(
			button_map_actions[current_mode][button_name] and button_map_actions[current_mode][button_name]["ON_CLICK"]
		)
	then
		cmd = button_map_actions[current_mode][button_name]

	-- 2) Check mode-level button with UP/DOWN switch behavior
	elseif
		current_switch_mode == "up"
		and util.is_table(button_map_actions[current_mode][button_name])
		and util.is_table(button_map_actions[current_mode][button_name]["UP"])
		and util.is_string(button_map_actions[current_mode][button_name]["UP"]["ON_CLICK"])
	then
		cmd = button_map_actions[current_mode][button_name]["UP"]
	elseif
		current_switch_mode == "down"
		and util.is_table(button_map_actions[current_mode][button_name])
		and util.is_table(button_map_actions[current_mode][button_name]["DOWN"])
		and util.is_string(button_map_actions[current_mode][button_name]["DOWN"]["ON_CLICK"])
	then
		cmd = button_map_actions[current_mode][button_name]["DOWN"]

	-- 3) Check selection-aware button
	elseif
		util.is_table(button_map_actions[current_mode][current_selection])
		and util.is_table(button_map_actions[current_mode][current_selection][button_name])
	then
		local sel_btn = button_map_actions[current_mode][current_selection][button_name]
		if util.is_table(sel_btn["CHANNELS"]) then
			-- Channel-aware button: fire the command of the active knob channel
			local idx = channel_current[current_mode] and channel_current[current_mode][current_selection] or 1
			cmd = sel_btn["CHANNELS"][idx] or sel_btn["CHANNELS"][1] or "sim/none/none"
		elseif util.is_string(sel_btn["ON_CLICK"]) then
			cmd = sel_btn
		elseif current_switch_mode == "up" and util.is_string(sel_btn["UP"]["ON_CLICK"]) then
			cmd = sel_btn["UP"]
		elseif current_switch_mode == "down" and util.is_string(sel_btn["DOWN"]["ON_CLICK"]) then
			cmd = sel_btn["DOWN"]
		else
			log.debug(
				"Button action not found for mode="
					.. current_mode
					.. " sel="
					.. current_selection
					.. " btn="
					.. button_name
			)
		end
	else
		log.debug("Button action not found for btn=" .. button_name)
	end

	return cmd
end

--- Begin button press: initialize timer and state
function dispatch.button_begin(button_name)
	-- Reset arrow color on new press to ensure clean visual state
	arrow_color = 0xFF00FF00

	command_state[button_name] = {
		start_time = os.clock(),
		is_continuous_mode = false,
		phase = "begin",
	}
end

--- Continue button press: handle continuous mode or long-click detection
function dispatch.button_continue(button_name)
	if not command_state[button_name] then
		return
	end

	local elapsed = os.clock() - command_state[button_name].start_time

	if elapsed >= continuous_press_threshold then
		if not command_state[button_name].is_continuous_mode then
			log.debug("Button " .. button_name .. " held long enough. Starting continuous mode.")
			command_state[button_name].is_continuous_mode = true
			arrow_color = 0xFFED10D8
		end
		_trigger_button_command(button_name)
	elseif elapsed >= long_click_threshold then
		local cmds = dispatch.resolve_button_command(button_name)
		if cmds and cmds["ON_LONG_CLICK"] ~= nil then
			arrow_color = 0xFF18D1CB
		end
	end
end

--- End button press: trigger single-click or long-click action
function dispatch.button_end(button_name)
	if not command_state[button_name] then
		-- Robustness: handle unexpected end without a begin
		log.debug("Button " .. button_name .. " ended without a begin - resetting state")
		arrow_color = 0xFF00FF00
		return
	end

	local elapsed = os.clock() - command_state[button_name].start_time

	if not command_state[button_name].is_continuous_mode and elapsed >= long_click_threshold then
		log.debug("Long click detected for " .. button_name)
		command_state[button_name].phase = "long_click"
		_trigger_button_command(button_name)
	else
		log.debug("Single click for " .. button_name)
		command_state[button_name].phase = "end"
		_trigger_button_command(button_name)
	end

	-- Clean up state to prevent stale data from corrupting subsequent clicks
	command_state[button_name] = nil
	arrow_color = 0xFF00FF00
end

-- ============================================================
-- Public: Twist Knob Execution
-- ============================================================

--- Execute twist knob increase (clockwise)
function dispatch.knob_increase()
	if mode_select then
		command_once_fn(mode_select_command["UP"])
		return
	end

	-- Channel selection list open: knob scrolls the highlighted row
	if channel_select_active then
		dispatch.channel_select_move(1)
		return
	end

	-- Channel-aware selection: knob drives the currently selected channel,
	-- honoring the inner ring when the channel defines one and cf mode is inner.
	local channel_action = channel_map_actions[current_mode] and channel_map_actions[current_mode][current_selection]
	if channel_action then
		local idx = channel_current[current_mode][current_selection] or 1
		local channel = channel_action[idx]
		local inner = nil
		if channel and current_cf_mode == "inner" then
			inner = channel["INNER"]
		end
		if inner and inner["UP"] then
			command_once_fn(inner["UP"])
		elseif channel and channel["UP"] then
			command_once_fn(channel["UP"])
		else
			log.debug("No UP action for channel " .. idx .. " in " .. current_mode .. " " .. current_selection)
		end
		return
	end

	local current_action = twist_knob_map_actions[current_mode]
		and twist_knob_map_actions[current_mode][current_selection]

	if not current_action then
		return
	end

	-- Priority: direct UP > OUTER.UP (if cf=outer) > INNER.UP (if cf=inner)
	if current_action["UP"] then
		command_once_fn(current_action["UP"])
	elseif current_cf_mode == "outer" and current_action["OUTER"] and current_action["OUTER"]["UP"] then
		command_once_fn(current_action["OUTER"]["UP"])
	elseif current_cf_mode == "inner" and current_action["INNER"] and current_action["INNER"]["UP"] then
		command_once_fn(current_action["INNER"]["UP"])
	else
		log.debug("No UP action for twist knob.")
	end
end

--- Execute twist knob decrease (counter-clockwise)
function dispatch.knob_decrease()
	if mode_select then
		command_once_fn(mode_select_command["DOWN"])
		return
	end

	-- Channel selection list open: knob scrolls the highlighted row
	if channel_select_active then
		dispatch.channel_select_move(-1)
		return
	end

	-- Channel-aware selection: knob drives the currently selected channel,
	-- honoring the inner ring when the channel defines one and cf mode is inner.
	local channel_action = channel_map_actions[current_mode] and channel_map_actions[current_mode][current_selection]
	if channel_action then
		local idx = channel_current[current_mode][current_selection] or 1
		local channel = channel_action[idx]
		local inner = nil
		if channel and current_cf_mode == "inner" then
			inner = channel["INNER"]
		end
		if inner and inner["DOWN"] then
			command_once_fn(inner["DOWN"])
		elseif channel and channel["DOWN"] then
			command_once_fn(channel["DOWN"])
		else
			log.debug("No DOWN action for channel " .. idx .. " in " .. current_mode .. " " .. current_selection)
		end
		return
	end

	local current_action = twist_knob_map_actions[current_mode]
		and twist_knob_map_actions[current_mode][current_selection]

	if not current_action then
		return
	end

	-- Priority: direct DOWN > OUTER.DOWN (if cf=outer) > INNER.DOWN (if cf=inner)
	if current_action["DOWN"] then
		command_once_fn(current_action["DOWN"])
	elseif current_cf_mode == "outer" and current_action["OUTER"] and current_action["OUTER"]["DOWN"] then
		command_once_fn(current_action["OUTER"]["DOWN"])
	elseif current_cf_mode == "inner" and current_action["INNER"] and current_action["INNER"]["DOWN"] then
		command_once_fn(current_action["INNER"]["DOWN"])
	else
		log.debug("No DOWN action for twist knob.")
	end
end

-- ============================================================
-- Public: Knob Channel Selection List
-- ============================================================

--- Number of knob channels configured for a mode/selection (0 if none).
function dispatch.get_channel_count(mode, sel)
	local labels = channel_map_labels[mode] and channel_map_labels[mode][sel]
	return labels and #labels or 0
end

--- True if the mode/selection uses the knob channel system.
function dispatch.is_channel_aware(mode, sel)
	return dispatch.get_channel_count(mode, sel) >= 2
end

--- True if the currently selected channel of a mode/selection defines
--- inner-ring commands (optional per-channel outer/inner ring support).
function dispatch.channel_has_inner(mode, sel)
	local channel_action = channel_map_actions[mode] and channel_map_actions[mode][sel]
	if not channel_action then
		return false
	end
	local idx = channel_current[mode] and channel_current[mode][sel] or 1
	local channel = channel_action[idx]
	return channel ~= nil and channel["INNER"] ~= nil
end

--- Label for the currently active ring (outer/inner) of the selected channel.
--- Returns the CHn_KNOB_LABELS entry matching current_cf_mode when the
--- channel defines inner-ring commands and per-channel knob labels; nil
--- otherwise (simple channels fall back to the channel name in the UI).
function dispatch.get_channel_ring_label(mode, sel)
	local channel_action = channel_map_actions[mode] and channel_map_actions[mode][sel]
	if not channel_action then
		return nil
	end
	local idx = channel_current[mode] and channel_current[mode][sel] or 1
	local channel = channel_action[idx]
	if channel == nil or channel["INNER"] == nil or channel["LABELS"] == nil then
		return nil
	end
	local labels = channel["LABELS"]
	if current_cf_mode == "inner" then
		return labels[2] or labels[1]
	end
	return labels[1]
end

--- Channel label list for a mode/selection, or nil.
function dispatch.get_channel_labels(mode, sel)
	return channel_map_labels[mode] and channel_map_labels[mode][sel] or nil
end

--- Currently selected channel index for a mode/selection, or nil.
function dispatch.get_current_channel(mode, sel)
	return channel_current[mode] and channel_current[mode][sel] or nil
end

function dispatch.is_channel_select_active()
	return channel_select_active
end

function dispatch.get_channel_select_index()
	return channel_select_index
end

--- Open the channel selection list (idempotent; safe for begin+end double fire).
function dispatch.open_channel_list()
	if channel_select_active or mode_select then
		return
	end

	local count = dispatch.get_channel_count(current_mode, current_selection)
	if count < 2 then
		return
	end

	channel_select_active = true
	channel_select_index = channel_current[current_mode][current_selection] or 1
	channel_select_open_time = os.clock()
	log.info(
		"Knob channel list opened for "
			.. current_mode
			.. " "
			.. current_selection
			.. " (highlight CH"
			.. channel_select_index
			.. ", timeout "
			.. channel_select_timeout
			.. "s)"
	)
end

--- Confirm the highlighted channel and close the list.
function dispatch.confirm_channel_list()
	if not channel_select_active then
		return
	end

	channel_current[current_mode][current_selection] = channel_select_index
	channel_select_active = false
	log.info(
		"Knob channel list confirmed: CH"
			.. channel_select_index
			.. " ("
			.. (channel_map_labels[current_mode][current_selection][channel_select_index] or "?")
			.. ")"
	)
end

--- Close the list without confirming. Pass silent=true to skip logging.
function dispatch.cancel_channel_list(silent)
	if not channel_select_active then
		return
	end

	channel_select_active = false
	if not silent then
		log.info("Knob channel list cancelled")
	end
end

--- Scroll the highlighted row by delta (+1/-1) with wrap-around.
function dispatch.channel_select_move(delta)
	if not channel_select_active then
		return
	end

	local count = dispatch.get_channel_count(current_mode, current_selection)
	if count < 1 then
		return
	end

	channel_select_index = ((channel_select_index - 1 + delta) % count) + 1
	channel_select_open_time = os.clock() -- keep the list alive while scrolling
end

--- Per-frame tick: auto-cancel the list after the timeout.
function dispatch.tick_channel_select()
	if channel_select_active and (os.clock() - channel_select_open_time) > channel_select_timeout then
		log.info("Knob channel list timed out - cancelling")
		dispatch.cancel_channel_list(true)
	end
end

-- ============================================================
-- Public: Rocker Switch Execution
-- ============================================================

--- Execute a rocker switch command
--- @param rocker_number integer  1-7
--- @param dir string  "UP" or "DOWN"
function dispatch.rocker_switch(rocker_number, dir)
	local key = "SWITCH" .. rocker_number .. "_" .. dir
	local binding = nav_bindings and nav_bindings[key]

	if binding then
		log.info("Rocker switch " .. rocker_number .. " " .. dir .. ": " .. binding)
		command_once_fn(binding)
	else
		log.warning("No binding for rocker switch " .. rocker_number .. " " .. dir)
	end
end

--- Get the LED state for a rocker switch (for UI rendering)
function dispatch.get_rocker_switch_led(name)
	return rocker_switch_led_states[name] or false
end

--- Set the LED state for a rocker switch
function dispatch.set_rocker_switch_led(name, state)
	rocker_switch_led_states[name] = state or false
end

-- ============================================================
-- Public: Trim Wheel Execution
-- ============================================================

--- Execute trim nose up (elevator trim forward)
function dispatch.trim_nose_up()
	if not trim_dataref then
		return
	end

	local current_time = os.clock()
	local diff = current_time - trim_last_click_time

	local current_value = tonumber(trim_dataref[0]) or 0
	local new_value

	if diff < trim_boost_window then
		new_value = current_value + (trim_increment * trim_boost_factor)
		log.debug("Boosting nose up")
	else
		new_value = current_value + trim_increment
	end

	if new_value <= 1 then
		trim_dataref[0] = new_value
	elseif current_value ~= 1 then
		trim_dataref[0] = 1
	end

	log.debug("New trim value: " .. trim_dataref[0])
	trim_last_click_time = current_time
end

--- Execute trim nose down (elevator trim aft)
function dispatch.trim_nose_down()
	if not trim_dataref then
		return
	end

	local current_time = os.clock()
	local diff = current_time - trim_last_click_time

	local current_value = tonumber(trim_dataref[0]) or 0
	local new_value

	if diff < trim_boost_window then
		new_value = current_value - (trim_increment * trim_boost_factor)
		log.debug("Boosting nose down")
	else
		new_value = current_value - trim_increment
	end

	if new_value >= -1 then
		trim_dataref[0] = new_value
	elseif current_value ~= -1 then
		trim_dataref[0] = -1
	end

	log.debug("New trim value: " .. trim_dataref[0])
	trim_last_click_time = current_time
end

-- ============================================================
-- Heading Bug Stepper (dataref command with native boost)
-- ============================================================

--- Step the heading bug by one click's worth of degrees. Mirrors the trim
--- wheel: a click landing within hdg_boost_window of the previous click
--- steps by hdg_increment * hdg_boost_factor instead of hdg_increment, so
--- fast twisting sweeps the bug instead of one degree per detent. The
--- value wraps around 0-360 and is read live on every click, so the
--- stepper stays in sync with the G1000 however the bug was moved.
local function hdg_step(dir)
	if not hdg_dataref then
		return
	end

	local current_time = os.clock()
	local diff = current_time - hdg_last_click_time

	local current_value = tonumber(hdg_dataref[0]) or 0
	local step = hdg_increment
	if diff < hdg_boost_window and hdg_boost_factor > 1 then
		step = hdg_increment * hdg_boost_factor
		log.debug("Boosting heading " .. (dir > 0 and "up" or "down"))
	end

	-- Lua's % yields a non-negative result for a positive modulus, so this
	-- wraps correctly in both directions and for out-of-range inputs.
	hdg_dataref[0] = (current_value + step * dir) % 360

	log.debug("New heading: " .. tostring(hdg_dataref[0]))
	hdg_last_click_time = current_time
end

--- Execute heading bug up (clockwise)
function dispatch.hdg_step_up()
	hdg_step(1)
end

--- Execute heading bug down (counter-clockwise)
function dispatch.hdg_step_down()
	hdg_step(-1)
end

-- ============================================================
-- Public: Map Accessors (for UI module)
-- ============================================================

function dispatch.get_button_is_switch_map()
	return button_is_switch_map
end

function dispatch.get_twist_knob_map_actions()
	return twist_knob_map_actions
end

function dispatch.get_modes()
	return modes
end

function dispatch.get_default_selections()
	return default_selections
end

function dispatch.get_default_button_labels()
	return default_button_labels
end

-- ============================================================
-- Public: Arrow Color (for UI)
-- ============================================================

function dispatch.get_arrow_color()
	return arrow_color
end

-- ============================================================
-- Public: Hold Action Indicators (for UI dot)
-- ============================================================

--- Public: whether a button has an explicit long-press (hold) action.
--- Mirrors resolve_button_command's lookup order: mode-level first,
--- then selection-aware entries.
function dispatch.button_has_hold(mode, sel, button_name)
	-- Mode-level (ALT-selection) marks live in their own map, so they cannot
	-- collide with selection names ("ALT", "VS", ...) in the selection map.
	local mode_map = button_mode_hold_map[mode]
	if mode_map and mode_map[button_name] then
		return true
	end
	local mode_sel_map = button_hold_map[mode]
	local sel_map = mode_sel_map and mode_sel_map[sel]
	if type(sel_map) ~= "table" then
		return false
	end
	return sel_map[button_name] == true
end

--- Public: whether a button is currently pressed (for UI hold color).
function dispatch.is_button_pressed(button_name)
	return command_state[button_name] ~= nil
end

return dispatch
