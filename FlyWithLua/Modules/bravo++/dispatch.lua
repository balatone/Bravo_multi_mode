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

-- Auto-view state: moves the 3-D view to the panel area configured for the
-- current mode/selection while the user works, then returns to the configured
-- view after a period of inactivity. See the Auto View section below.
local auto_view_enabled = false
local auto_view_state = "idle" -- "idle" | "pending" | "showing"
local auto_view_pending_view = nil -- command waiting for the switch debounce
local auto_view_pending_since = 0
local auto_view_showing_since = 0
local auto_view_current_view = nil -- command last fired (suppresses re-snaps)
local auto_view_return_cmd = nil -- VIEW_RETURN command string (nil = stay put)
local auto_view_restore = false -- VIEW_RETURN = "restore" (head-pose restore)
local auto_view_saved_pose = nil -- {x, y, z, heading, pitch} captured pre-jump
local auto_view_switch_delay = 1.0
local auto_view_return_delay = 1.0
local auto_view_button_activity = false -- VIEW_BUTTON_ACTIVITY = "on": any
-- button press acts like knob detent activity (instant jump when idle,
-- return-timer refresh while showing); "off" = only 3-way switch buttons
local auto_view_mode_at_press = nil -- mode when MODE SELECT was pressed; the
-- view jump for mode cycling fires when the button is released
-- Manual-change watchdog: while a panel view is showing, the head pose
-- (position AND orientation) is tracked so a manually changed view cancels
-- the pending return instead of letting the delayed return toggle away (see
-- auto_view_watchdog below). Orientation matters because the Zibo's panel
-- views share one head position - view2 (pedestal) and view4 (front) differ
-- only in head orientation, so position-only tracking cannot see the switch.
local auto_view_watch_baseline = nil -- {x, y, z, heading, pitch} once settled
local auto_view_watch_anchor = nil -- {x, y, z, heading, pitch} settle anchor
local auto_view_watch_still = 0 -- frames the pose stayed near the anchor
local auto_view_settle_radius = 0.05 -- m: positional drift inside settle window
local auto_view_settle_rotate = 3.0 -- deg: orientation drift inside settle window
local auto_view_settle_frames = 15 -- near-still frames before the jump settles
local auto_view_manual_move = 0.5 -- m: positional drift counting as manual change
local auto_view_manual_rotate = 15.0 -- deg: orientation change counting as manual
local auto_view_watch_log_at = 0 -- TEMP: last telemetry timestamp (remove before release)

--- Wrap-safe angular difference (deg): result in (-180, 180].
local function auto_view_angle_diff(a, b)
	local d = a - b
	while d > 180 do
		d = d - 360
	end
	while d < -180 do
		d = d + 360
	end
	return d
end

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

	-- Auto-view config: per-mode <MODE>_VIEW and per-selection
	-- <MODE>_<SEL>_VIEW commands, the VIEW_RETURN target and the two delays.
	auto_view_switch_delay = tonumber(nav_bindings.VIEW_SWITCH_DELAY) or 1.0
	auto_view_return_delay = tonumber(nav_bindings.VIEW_RETURN_DELAY) or 1.0
	auto_view_button_activity = string.lower(nav_bindings.VIEW_BUTTON_ACTIVITY or "off") == "on"
	auto_view_restore = nav_bindings.VIEW_RETURN == "restore"
	if not auto_view_restore then
		auto_view_return_cmd = nav_bindings.VIEW_RETURN
	end
	auto_view_enabled = false
	for _, mode in ipairs(modes) do
		if util.is_string(nav_bindings[mode .. "_VIEW"]) then
			auto_view_enabled = true
		else
			for _, sel in ipairs(default_selections) do
				if util.is_string(nav_bindings[mode .. "_" .. sel .. "_VIEW"]) then
					auto_view_enabled = true
					break
				end
			end
		end
		if auto_view_enabled then
			break
		end
	end
	if auto_view_enabled then
		log.info(
			string.format(
				"Auto-view: enabled (switch delay %.1fs, return delay %.1fs, return %s, button activity %s)",
				auto_view_switch_delay,
				auto_view_return_delay,
				auto_view_restore and "head-pose restore" or (auto_view_return_cmd or "none (stay put)"),
				auto_view_button_activity and "on" or "off"
			)
		)
		if auto_view_restore and (get_pilots_head == nil or set_pilots_head == nil) then
			log.warning("Auto-view: VIEW_RETURN 'restore' requested but set/get_pilots_head unavailable")
		end
		if not auto_view_restore and get_pilots_head == nil then
			log.warning("Auto-view: manual-change watchdog inactive (get_pilots_head unavailable)")
		end
		if get_pilots_head ~= nil then
			log.info(
				string.format(
					"Auto-view: manual-change watchdog active (settle %.2f m + %.1f deg / %d frames, manual %.2f m + %.1f deg)",
					auto_view_settle_radius,
					auto_view_settle_rotate,
					auto_view_settle_frames,
					auto_view_manual_move,
					auto_view_manual_rotate
				)
			)
		end
	end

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

--- Parse an optional per-ring dataref-backed label key of the form
--- "<dataref_path>,<label_for_0>,<label_for_1>" (e.g.
--- "laminar/B738/EFIS_control/capt/baro_in_hpa,IN,HPA").  Returns
--- { path, label0, label1, dr = nil }, or nil when absent/malformed.  The
--- dataref itself is resolved lazily by dynamic_ring_label() below, so a
--- missing dataref never blocks config load.
local function parse_ring_label_dr(raw)
	if not util.is_string(raw) then
		return nil
	end
	local parts = util.create_table(raw)
	if parts[1] == nil or parts[1] == "" or parts[2] == nil or parts[2] == "" or parts[3] == nil or parts[3] == "" then
		log.warning("RING_LABEL_DR expects '<dataref>,<label0>,<label1>': '" .. tostring(raw) .. "'")
		return nil
	end
	return { path = parts[1], label0 = parts[2], label1 = parts[3], dr = nil }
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
						OUTER_RING_LABEL_DR = parse_ring_label_dr(
							nav_bindings[key .. "_CH" .. n .. "_OUTER_RING_LABEL_DR"]
						),
						INNER_RING_LABEL_DR = parse_ring_label_dr(
							nav_bindings[key .. "_CH" .. n .. "_INNER_RING_LABEL_DR"]
						),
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
-- Radio Tuning Trace (debug instrumentation)
-- ============================================================
-- Empirical evidence collection for the COM 8.33 kHz extra-step bug
-- (fine/kHz detent followed by a coarse/MHz detent steps kHz an extra time
-- on the Zibo 737). Logs:
--   1) outer<->inner (coarse<->fine) ring switches
--   2) every knob detent: direction, ring, mode/selection/channel, command
--   3) per-frame changes of the watched COM standby datarefs (old -> new)
--      with the triggering event context
-- Datarefs are resolved lazily on the first frame task via
-- util.safe_dataref_lookup (XPLMFindDataRef-guarded), so a missing
-- dataref can never trigger the FlyWithLua quarantine path.

local TRACE_DATAREFS = {
	"sim/cockpit/radios/com1_stdby_freq_hz", -- legacy standby view (snaps to 25kHz grid)
	"sim/cockpit2/radios/actuators/com1_standby_frequency_hz", -- cockpit2 plain view
	"sim/cockpit2/radios/actuators/com1_standby_frequency_hz_833", -- 8.33-capable view
	"sim/cockpit/radios/com2_stdby_freq_hz",
	"sim/cockpit2/radios/actuators/com2_standby_frequency_hz",
	"sim/cockpit2/radios/actuators/com2_standby_frequency_hz_833",
}

local trace_refs = nil -- [name] -> dataref table (nil until first task run)
local trace_prev = {} -- [name] -> last observed value
local trace_frame = 0
local trace_last_event = "(none)"

--- Human-readable ring label: outer == coarse/MHz ring, inner == fine/kHz ring.
local function radio_trace_cf_label(cf)
	if cf == "outer" then
		return "outer(coarse/MHz)"
	elseif cf == "inner" then
		return "inner(fine/kHz)"
	end
	return tostring(cf)
end

--- Format current values of all watched datarefs, e.g.
--- "com1_stdby_freq_hz=123450000 com1_standby_frequency_hz_833=123450 ..."
function dispatch._radio_trace_snapshot()
	if trace_refs == nil then
		return "(trace not initialized yet)"
	end
	local parts = {}
	for _, name in ipairs(TRACE_DATAREFS) do
		local dr = trace_refs[name]
		local short = name:match("([^/]+)$")
		if dr == nil then
			parts[#parts + 1] = short .. "=nil"
		else
			parts[#parts + 1] = string.format("%s=%s", short, tostring(dr[0]))
		end
	end
	return table.concat(parts, " ")
end

--- Record the context of the event that most recently touched a radio.
local function trace_set_event(text)
	trace_last_event = string.format("f%d %s", trace_frame, text)
end

--- Log one knob detent on a knob channel (with pre-command dataref snapshot).
local function radio_trace_detent(dir, ring, idx, cmd)
	local labels = channel_map_labels[current_mode] and channel_map_labels[current_mode][current_selection]
	local ch_label = labels and labels[idx] or "?"
	trace_set_event(
		string.format(
			"KNOB %s ring=%s mode=%s sel=%s ch%d(%s) cmd=%s",
			dir,
			ring,
			tostring(current_mode),
			tostring(current_selection),
			idx,
			tostring(ch_label),
			tostring(cmd)
		)
	)
	log.info("[RADIO-TRACE] DETENT " .. trace_last_event .. " | values: " .. dispatch._radio_trace_snapshot())
end

--- Per-frame task: detect changes in the watched datarefs and log them.
--- Registered from BravoMultiMode.lua via do_every_frame('radio_trace_task').
function dispatch.radio_trace_task()
	-- Lazy init: resolve datarefs on the first frame (aircraft fully loaded).
	if trace_refs == nil then
		trace_refs = {}
		local found = 0
		for _, name in ipairs(TRACE_DATAREFS) do
			local dr = util.safe_dataref_lookup(name)
			if dr ~= nil then
				trace_refs[name] = dr
				trace_prev[name] = dr[0]
				found = found + 1
			end
		end
		log.info("[RADIO-TRACE] initialized, watching " .. found .. "/" .. #TRACE_DATAREFS .. " datarefs")
		log.info("[RADIO-TRACE] init values: " .. dispatch._radio_trace_snapshot())
	end

	for _, name in ipairs(TRACE_DATAREFS) do
		local dr = trace_refs[name]
		if dr ~= nil then
			local val = dr[0]
			local prev = trace_prev[name]
			if val ~= prev then
				local short = name:match("([^/]+)$")
				log.info(
					string.format(
						"[RADIO-TRACE] CHANGE %s: %s -> %s (delta=%s) | last event: %s",
						short,
						tostring(prev),
						tostring(val),
						tostring(val - prev),
						trace_last_event
					)
				)
				trace_prev[name] = val
			end
		end
	end

	trace_frame = trace_frame + 1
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
	dispatch.auto_view_mode_changed()
	return current_mode
end

--- Cycle to the previous mode (down)
function dispatch.cycle_mode_down()
	dispatch.cancel_channel_list(true)
	local index = util.find(modes, current_mode)
	index = ((index - 2) % #modes) + 1
	current_mode = modes[index]
	dispatch.auto_view_mode_changed()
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
	local old_cf_mode = current_cf_mode
	local index = util.find(outer_inner_modes, current_cf_mode)
	index = (index % #outer_inner_modes) + 1
	current_cf_mode = outer_inner_modes[index]

	-- [RADIO-TRACE] ring switch event (coarse <-> fine)
	trace_set_event(
		string.format(
			"RING SWITCH %s -> %s | mode=%s sel=%s",
			radio_trace_cf_label(old_cf_mode),
			radio_trace_cf_label(current_cf_mode),
			tostring(current_mode),
			tostring(current_selection)
		)
	)
	log.info("[RADIO-TRACE] " .. trace_last_event .. " | values: " .. dispatch._radio_trace_snapshot())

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
	-- The press callback fires EVERY FRAME while the button is held
	-- (FlyWithLua create_command 4th argument), so the mode at press time
	-- must only be recorded on the press transition; otherwise it would be
	-- re-recorded after every knob detent and the release hook would see
	-- "no mode change" and never jump.
	if not mode_select then
		auto_view_mode_at_press = current_mode
	end
	mode_select = true
end

--- Deactivate mode select. Auto-view: the jump to the final mode's view
-- fires here (on button release), so cycling through modes does not flap
-- the view. See dispatch.auto_view_mode_select_released().
function dispatch.deactivate_mode_select()
	mode_select = false
	dispatch.auto_view_mode_select_released()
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
		dispatch.auto_view_selection_changed()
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

	-- Auto-view: 3-way switch buttons jump straight to their panel view;
	-- all other button types never move the view. See the Auto View section.
	dispatch.auto_view_button_pressed(button_name)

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

	-- Auto-view: knob detents keep the panel view up (or bring it back when
	-- the view already returned), since the tuned value is not visible from
	-- the front view. Only fires when the knob is actually assigned to
	-- something in this mode/selection. Mode-select cycling is handled by
	-- the mode-release hook.
	local channel_action = channel_map_actions[current_mode] and channel_map_actions[current_mode][current_selection]
	local current_action = twist_knob_map_actions[current_mode]
		and twist_knob_map_actions[current_mode][current_selection]
	if channel_select_active or channel_action or current_action then
		dispatch.auto_view_knob_activity()
	end

	-- Channel selection list open: knob scrolls the highlighted row
	if channel_select_active then
		dispatch.channel_select_move(1)
		return
	end

	-- Channel-aware selection: knob drives the currently selected channel,
	-- honoring the inner ring when the channel defines one and cf mode is inner.
	if channel_action then
		local idx = channel_current[current_mode][current_selection] or 1
		local channel = channel_action[idx]
		local inner = nil
		if channel and current_cf_mode == "inner" then
			inner = channel["INNER"]
		end
		if inner and inner["UP"] then
			radio_trace_detent("UP", "inner(fine/kHz)", idx, inner["UP"])
			command_once_fn(inner["UP"])
		elseif channel and channel["UP"] then
			radio_trace_detent("UP", "outer(coarse/MHz)", idx, channel["UP"])
			command_once_fn(channel["UP"])
		else
			log.debug("No UP action for channel " .. idx .. " in " .. current_mode .. " " .. current_selection)
		end
		return
	end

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

	-- Auto-view: see knob_increase().
	local channel_action = channel_map_actions[current_mode] and channel_map_actions[current_mode][current_selection]
	local current_action = twist_knob_map_actions[current_mode]
		and twist_knob_map_actions[current_mode][current_selection]
	if channel_select_active or channel_action or current_action then
		dispatch.auto_view_knob_activity()
	end

	-- Channel selection list open: knob scrolls the highlighted row
	if channel_select_active then
		dispatch.channel_select_move(-1)
		return
	end

	-- Channel-aware selection: knob drives the currently selected channel,
	-- honoring the inner ring when the channel defines one and cf mode is inner.
	if channel_action then
		local idx = channel_current[current_mode][current_selection] or 1
		local channel = channel_action[idx]
		local inner = nil
		if channel and current_cf_mode == "inner" then
			inner = channel["INNER"]
		end
		if inner and inner["DOWN"] then
			radio_trace_detent("DOWN", "inner(fine/kHz)", idx, inner["DOWN"])
			command_once_fn(inner["DOWN"])
		elseif channel and channel["DOWN"] then
			radio_trace_detent("DOWN", "outer(coarse/MHz)", idx, channel["DOWN"])
			command_once_fn(channel["DOWN"])
		else
			log.debug("No DOWN action for channel " .. idx .. " in " .. current_mode .. " " .. current_selection)
		end
		return
	end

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

--- Resolve a dataref-backed ring label.  The dataref is looked up lazily and
--- cached on *dyn*.  Quarantine-safe: XPLMFindDataRef is checked before
--- dataref_table, so a missing dataref never triggers the FlyWithLua
--- quarantine path, and a not-yet-loaded one is retried silently on later
--- frames.  Returns the label matching the dataref value (>= 0.5 -> label1,
--- else label0), or nil when there is no dynamic source / value yet.
local function dynamic_ring_label(dyn)
	if dyn == nil then
		return nil
	end
	if dyn.dr == nil then
		if XPLMFindDataRef ~= nil and XPLMFindDataRef(dyn.path) ~= nil then
			dyn.dr = dataref_table(dyn.path)
		else
			return nil
		end
	end
	local v = dyn.dr[1]
	if v == nil then
		return nil
	end
	return (v >= 0.5) and dyn.label1 or dyn.label0
end

--- Label for the currently active ring (outer/inner) of the selected channel.
--- Returns the CHn_KNOB_LABELS entry matching current_cf_mode when the
--- channel defines inner-ring commands and per-channel knob labels; nil
--- otherwise (simple channels fall back to the channel name in the UI).
--- A channel may additionally attach a dataref-backed label to either ring
--- (OUTER/INNER_RING_LABEL_DR); when present and the dataref resolves, it
--- takes precedence over the static KNOB_LABELS entry for that ring.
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
		return dynamic_ring_label(channel["INNER_RING_LABEL_DR"]) or labels[2] or labels[1]
	end
	return dynamic_ring_label(channel["OUTER_RING_LABEL_DR"]) or labels[1]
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
-- Public: Auto View (panel-area view switching)
-- ============================================================
-- Moves the 3-D view to the panel area being worked on and returns to the
-- configured view after a period of inactivity. State machine:
--   idle     -> a debounced target starts "pending"
--   pending  -> switch delay elapsed: jump to "showing" (or return home
--                when the target is the return view)
--   showing  -> activity (knob/selector/mode) resets the return timer;
--                return delay elapsed: fire VIEW_RETURN, back to "idle";
--                head-pose watchdog: a manually changed view cancels the
--                return instead of toggling away (see auto_view_watchdog)
-- Triggers:
--   MODE SELECT held + knob  -> no view movement while cycling; one jump to
--                               the final mode's view on button release
--   knob (assigned, no MODE SELECT) -> immediate jump / keep panel up
--   3-way switch buttons (UP/DOWN action pairs) -> immediate jump
--   5-position selector -> debounced jump (VIEW_SWITCH_DELAY)
--   all other buttons -> never move the view
-- View resolution per (mode, selection): <MODE>_<SEL>_VIEW override first,
-- then <MODE>_VIEW. No view configured => no jump.

--- Resolve the view command for a mode/selection, or nil if none is set.
-- Callers decide what to do when the result equals the return view (see
-- auto_view_mode_changed / auto_view_selection_changed / tick_auto_view).
local function auto_view_resolve(mode, sel)
	if sel ~= nil then
		local sel_view = nav_bindings[mode .. "_" .. sel .. "_VIEW"]
		if util.is_string(sel_view) and sel_view ~= "" then
			return sel_view
		end
	end
	local mode_view = nav_bindings[mode .. "_VIEW"]
	if util.is_string(mode_view) and mode_view ~= "" then
		return mode_view
	end
	return nil
end

--- Reset the manual-change watchdog tracking (called whenever a new jump is
-- fired or the state machine leaves "showing").
local function auto_view_watch_reset()
	auto_view_watch_baseline = nil
	auto_view_watch_anchor = nil
	auto_view_watch_still = 0
end

--- Per-frame head-pose watchdog for the "showing" state. X-Plane has no
-- dataref for the current view, so a view changed manually while a panel view
-- is showing is invisible to the state machine - and re-firing the return
-- quick-look command while the user already sits on that view toggles back to
-- the previously viewed spot, which can leave the user stuck. Watching the
-- head pose catches the manual change: X-Plane animates view transitions, so
-- the pose first has to settle (the script's own jump), and any larger
-- movement afterwards counts as a manual view change and cancels the pending
-- return. Both position and orientation are watched, because the Zibo's panel
-- views share one head position - they differ only in head orientation (the
-- position-only variant of this watchdog never saw view2/view4 switches).
-- The orientation threshold is generous enough for normal head refinement
-- (thimble, mouse look); a real view switch is a large jump.
-- Fail-safe note: heading/pitch units are undocumented in the FlyWithLua
-- manual. If the host returns radians instead of degrees, the degree-based
-- thresholds simply never trip (status-quo behaviour, no false cancels), and
-- the [AUTO-VIEW-WATCH] telemetry below reveals the real units for tuning.
local function auto_view_watchdog()
	if get_pilots_head == nil then
		return
	end
	local x, y, z, head_heading, head_pitch = get_pilots_head()
	-- TEMP instrumentation (remove before release): periodic head-pose
	-- telemetry while showing, so settle/manual-change behaviour and the
	-- real view-to-view deltas (including heading/pitch units) can be tuned
	-- from Log.txt.
	local watch_now = os.clock()
	if watch_now - auto_view_watch_log_at >= 0.5 then
		auto_view_watch_log_at = watch_now
		local dev, dev_rot = -1.0, -1.0
		if auto_view_watch_baseline ~= nil then
			local bdx = x - auto_view_watch_baseline[1]
			local bdy = y - auto_view_watch_baseline[2]
			local bdz = z - auto_view_watch_baseline[3]
			dev = math.sqrt(bdx * bdx + bdy * bdy + bdz * bdz)
			local dh = auto_view_angle_diff(head_heading, auto_view_watch_baseline[4])
			local dp = auto_view_angle_diff(head_pitch, auto_view_watch_baseline[5])
			dev_rot = math.sqrt(dh * dh + dp * dp)
		end
		log.info(
			string.format(
				"[AUTO-VIEW-WATCH] %s still=%d pos=(%.2f, %.2f, %.2f) rot=(%.1f, %.1f) dev=%.2f devrot=%.1f",
				auto_view_watch_baseline and "watching" or "settling",
				auto_view_watch_still,
				x,
				y,
				z,
				head_heading,
				head_pitch,
				dev,
				dev_rot
			)
		)
	end
	if auto_view_watch_baseline == nil then
		-- Settling phase: wait for the jump animation to finish. The pose
		-- must stay near the window anchor positionally AND rotationally;
		-- leaving the window (user moves) restarts it.
		if auto_view_watch_anchor ~= nil then
			local dx = x - auto_view_watch_anchor[1]
			local dy = y - auto_view_watch_anchor[2]
			local dz = z - auto_view_watch_anchor[3]
			local dh = auto_view_angle_diff(head_heading, auto_view_watch_anchor[4])
			local dp = auto_view_angle_diff(head_pitch, auto_view_watch_anchor[5])
			if
				dx * dx + dy * dy + dz * dz <= auto_view_settle_radius * auto_view_settle_radius
				and dh * dh + dp * dp <= auto_view_settle_rotate * auto_view_settle_rotate
			then
				auto_view_watch_still = auto_view_watch_still + 1
				if auto_view_watch_still >= auto_view_settle_frames then
					auto_view_watch_baseline = { x, y, z, head_heading, head_pitch }
					auto_view_watch_anchor = nil
					-- TEMP instrumentation (remove before release)
					log.info(
						string.format(
							"[AUTO-VIEW-WATCH] settled at (%.2f, %.2f, %.2f) rot=(%.1f, %.1f) after %d still frames",
							x,
							y,
							z,
							head_heading,
							head_pitch,
							auto_view_watch_still
						)
					)
				end
				return
			end
		end
		auto_view_watch_anchor = { x, y, z, head_heading, head_pitch }
		auto_view_watch_still = 1
		return
	end
	-- Watching phase: movement away from the settled pose is a manual view
	-- change - cancel the return instead of toggling away. Orientation uses
	-- the wrap-safe diff so a crossing of heading +/-180 still reads small.
	local dx = x - auto_view_watch_baseline[1]
	local dy = y - auto_view_watch_baseline[2]
	local dz = z - auto_view_watch_baseline[3]
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	local dh = auto_view_angle_diff(head_heading, auto_view_watch_baseline[4])
	local dp = auto_view_angle_diff(head_pitch, auto_view_watch_baseline[5])
	local rot_dev = math.sqrt(dh * dh + dp * dp)
	if dist > auto_view_manual_move or rot_dev > auto_view_manual_rotate then
		log.info(
			string.format(
				"Auto-view: manual view change detected (dev %.2f m / %.1f deg); return cancelled",
				dist,
				rot_dev
			)
		)
		auto_view_watch_reset()
		auto_view_saved_pose = nil
		auto_view_pending_view = nil
		auto_view_current_view = nil
		auto_view_state = "idle"
	end
end

--- Fire a view command and enter the "showing" state. Re-firing the command
-- that is already up (or already pending) only refreshes the return timer:
-- re-firing a quick-look command toggles X-Plane back to the previously
-- viewed spot, so it must never happen for the same view. This also covers
-- the per-frame selector sync, which schedules a debounced jump to the same
-- view right after a mode button already jumped there.
-- The head pose is captured once per visit (only when leaving idle/pending),
-- so chained jumps while the panel view is up do not clobber the restore point.
local function auto_view_fire(view_cmd)
	if view_cmd == auto_view_current_view and (auto_view_state == "showing" or auto_view_state == "pending") then
		auto_view_pending_view = nil
		auto_view_state = "showing"
		auto_view_showing_since = os.clock()
		return
	end
	if auto_view_state ~= "showing" and auto_view_restore and get_pilots_head ~= nil and set_pilots_head ~= nil then
		auto_view_saved_pose = { get_pilots_head() }
	end
	command_once_fn(view_cmd)
	auto_view_watch_reset()
	auto_view_current_view = view_cmd
	auto_view_state = "showing"
	auto_view_showing_since = os.clock()
	log.info("Auto-view: jumped to '" .. view_cmd .. "' (mode " .. tostring(current_mode) .. ")")
end

--- Return to the configured view (VIEW_RETURN) and go idle.
local function auto_view_return()
	if auto_view_restore and auto_view_saved_pose ~= nil and set_pilots_head ~= nil then
		local pose = auto_view_saved_pose
		set_pilots_head(pose[1], pose[2], pose[3], pose[4], pose[5])
		auto_view_saved_pose = nil
		log.info("Auto-view: restored pre-jump view pose")
	elseif auto_view_return_cmd ~= nil then
		command_once_fn(auto_view_return_cmd)
		log.info("Auto-view: returned to '" .. auto_view_return_cmd .. "'")
	end
	auto_view_watch_reset()
	auto_view_current_view = nil
	auto_view_state = "idle"
end

--- Handle a resolved view target right away: a target equal to the return
-- view goes back there only when not already idle (idle means we are at the
-- return view, and re-firing the same quick-look command would toggle away).
local function auto_view_handle_target(view)
	if view == nil then
		return
	end
	if view == auto_view_return_cmd then
		if auto_view_state ~= "idle" then
			auto_view_return()
		end
		return
	end
	auto_view_fire(view)
end

--- Mode changed. While MODE SELECT is held (knob cycling through modes) the
-- view does not move at all; the jump happens once on button release (see
-- auto_view_mode_select_released). Mode changes outside mode select are
-- debounced like selector changes, so fast cycling never flaps the view.
function dispatch.auto_view_mode_changed()
	if not auto_view_enabled then
		return
	end
	if mode_select then
		return
	end
	local view = auto_view_resolve(current_mode, current_selection)
	if view == nil then
		return
	end
	auto_view_state = "pending"
	auto_view_pending_view = view
	auto_view_pending_since = os.clock()
end

--- MODE SELECT released: jump to the final mode's view if cycling actually
-- changed the mode.
function dispatch.auto_view_mode_select_released()
	local changed = auto_view_mode_at_press ~= nil and auto_view_mode_at_press ~= current_mode
	auto_view_mode_at_press = nil
	if not auto_view_enabled or not changed then
		return
	end
	auto_view_handle_target(auto_view_resolve(current_mode, current_selection))
end

--- A button counts as a 3-way switch control when its action entry defines
-- UP/DOWN sub-actions (the ^^/vv arrow model); plain momentary buttons only
-- carry ON_CLICK / CHANNELS.
local function auto_view_button_is_switch(button_name)
	local entry = button_map_actions[current_mode] and button_map_actions[current_mode][button_name]
	if util.is_table(entry) and (util.is_table(entry["UP"]) or util.is_table(entry["DOWN"])) then
		return true
	end
	local sel_entry = button_map_actions[current_mode]
		and button_map_actions[current_mode][current_selection]
		and button_map_actions[current_mode][current_selection][button_name]
	return util.is_table(sel_entry) and (util.is_table(sel_entry["UP"]) or util.is_table(sel_entry["DOWN"]))
end

--- Button triggered: 3-way switch buttons always move the view, and then
-- instantly. With VIEW_BUTTON_ACTIVITY = "on" every button behaves like knob
-- detent activity (instant jump when idle, return-timer refresh while the
-- view is showing); with "off" all other button types never change the view.
function dispatch.auto_view_button_pressed(button_name)
	if not auto_view_enabled then
		return
	end
	if auto_view_button_activity or auto_view_button_is_switch(button_name) then
		auto_view_handle_target(auto_view_resolve(current_mode, current_selection))
	end
end

--- Selector turned: schedule a debounced jump to the new selection's view,
-- so cycling through intermediate selections does not flap the view. A
-- target equal to the return view is scheduled like any other jump (the
-- tick turns it into an immediate return); when already idle we are at the
-- return view, so there is nothing to do.
function dispatch.auto_view_selection_changed()
	if not auto_view_enabled then
		return
	end
	-- Selector sync while MODE SELECT is held (mode cycling) must not queue
	-- jumps to intermediate modes; the release hook handles the view.
	if mode_select then
		return
	end
	local view = auto_view_resolve(current_mode, current_selection)
	if view == nil then
		return
	end
	if view == auto_view_return_cmd and auto_view_state == "idle" then
		return
	end
	auto_view_state = "pending"
	auto_view_pending_view = view
	auto_view_pending_since = os.clock()
end

--- Knob detent: keep the panel up while showing; jump immediately when back
-- at the front view (the value being tuned is not visible from there).
function dispatch.auto_view_knob_activity()
	if not auto_view_enabled then
		return
	end
	if auto_view_state == "showing" then
		auto_view_showing_since = os.clock()
	elseif auto_view_state == "idle" then
		local view = auto_view_resolve(current_mode, current_selection)
		-- A target equal to the return view means we are already at the
		-- right spot (idle); re-firing would toggle away.
		if view ~= nil and view ~= auto_view_return_cmd then
			auto_view_fire(view)
		end
	end
	-- "pending": the debounce is already running towards this same view.
end

--- Per-frame tick: fire the debounced jump, or return after inactivity.
function dispatch.tick_auto_view()
	if not auto_view_enabled then
		return
	end
	local now = os.clock()
	if auto_view_state == "pending" then
		if (now - auto_view_pending_since) >= auto_view_switch_delay then
			local view = auto_view_pending_view
			auto_view_pending_view = nil
			if view == auto_view_return_cmd then
				auto_view_return()
			else
				auto_view_fire(view)
			end
		end
	elseif auto_view_state == "showing" then
		auto_view_watchdog()
		if auto_view_state == "showing" and (now - auto_view_showing_since) >= auto_view_return_delay then
			auto_view_return()
		end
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

--- Public: whether a button's hold action opens the channel-selection popup
--- (as opposed to firing a direct command). The UI uses this to draw a
--- distinct "menu" marker instead of the plain hold dot.
--- Mirrors button_has_hold()'s lookup order: mode-level first, then
--- selection-aware entries. A hold counts as a popup when its action string
--- contains the channel_list_open token.
local CHANNEL_LIST_OPEN_TOKEN = "channel_list_open"

function dispatch.button_hold_is_popup(mode, sel, button_name)
	if not dispatch.button_has_hold(mode, sel, button_name) then
		return false
	end
	local mode_actions = button_map_actions[mode]
	if type(mode_actions) ~= "table" then
		return false
	end
	-- Mode-level (ALT-selection) actions live directly under [mode][btn].
	local btn_actions = mode_actions[button_name]
	local action = type(btn_actions) == "table" and btn_actions["ON_HOLD"] or nil
	if action == nil then
		-- Selection-aware actions live under [mode][sel][btn].
		local sel_actions = mode_actions[sel]
		local sel_btn = type(sel_actions) == "table" and sel_actions[button_name] or nil
		action = type(sel_btn) == "table" and sel_btn["ON_HOLD"] or nil
	end
	return type(action) == "string" and action:find(CHANNEL_LIST_OPEN_TOKEN, 1, true) ~= nil
end

--- Public: whether a button is currently pressed (for UI hold color).
function dispatch.is_button_pressed(button_name)
	return command_state[button_name] ~= nil
end

return dispatch
