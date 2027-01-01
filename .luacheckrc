-- .luacheckrc — Centralized luacheck configuration for Bravo++ / FlyWithLua project
-- All FlyWithLua host-provided globals are declared here to avoid scattered inline ignores.

std = "lua54"

-- Ignore tables (globals provided by the FlyWithLua NG host environment)
ignore = {
    -- UI rendering
    "imgui",
    "float_wnd_create",
    "float_wnd_destroy",
    "float_wnd_pos",
    "float_wnd_size",
    "float_wnd_show",
    "float_wnd_hide",
    "float_wnd_begin",
    "float_wnd_end",

    -- XPLM data access
    "XPLMFindDataRef",
    "dataref_table",
    "dataref_ro",
    "dataref_rw",

    -- XPLM command dispatch
    "XPLMFindCommand",
    "command_once",
    "command_begin",
    "command_end",

    -- FlyWithLua host functions
    "do_every_frame",
    "logMsg",
    "get_string",
    "set_string",
    "get_number",
    "set_number",
    "get_integer",
    "set_integer",
    "get_boolean",
    "set_boolean",

    -- HID API (Honeycomb Bravo)
    "hid_open",
    "hid_close",
    "hid_read",
    "hid_write",
    "hid_get_feature_report",
    "hid_set_feature_report",
    "hid_error",
    "hid_enumerate",

    -- X-Plane UI callbacks
    "XPLMCreateWindowEx",
    "XPLMDestroyWindow",
    "XPLMDrawWindow",
    "XPGetMouseLocationDouble",
}

-- Per-file ignores (module-specific globals not covered above)
ignore_files = {}

-- Exclude patterns — files/directories to skip during linting
exclude_files = {
    ".luacheckrc",
    "stylua.toml",
    "tests/",
}

-- Warnings configuration
warnings = {
    "unused_variable",
    "shadow",
    "missing_fields",
    "missing_returns",
    "reading_global_before_assignment",
    "writing_global",
    "trailing_whitespace",
    "empty_block",
    "not_yetimplemented",
}

-- Enable all warnings by default (no --allow-defined-to-shadow, etc.)

-- FlyWithLua host globals whitelist (formerly the broken .luacheck file;
-- luacheck 1.2 ignores `include`, so the table lives here).
-- Only host-provided globals plus project globals defined in BravoMultiMode.lua.
globals = {
	-- FlyWithLua data access
	"AIRCRAFT_FILENAME",
	"AIRCRAFT_PATH",
	"create_dataref_table",
	"DIRECTORY_SEPARATOR",
	"MODULES_DIRECTORY",
	"SYSTEM_DIRECTORY",
	"dataref",
	"dataref_table",
	"dataref_write",

	-- FlyWithLua command dispatch
	"XPLMFindCommand",
	"command_begin",
	"command_end",
	"command_once",
	"create_command",

	-- FlyWithLua lifecycle / scheduling
	"do_every_draw",
	"do_every_frame",
	"do_on_exit",
	"do_often",

	-- FlyWithLua input / UI
	"MOUSE_X",
	"MOUSE_Y",
	"SCREEN_HEIGHT",
	"SCREEN_WIDTH",
	"SUPPORTS_FLOATING_WINDOWS",
	"button",
	"float_wnd_create",
	"float_wnd_set_imgui_builder",
	"float_wnd_set_onclose",
	"float_wnd_set_position",
	"float_wnd_set_title",
	"huge_bubble",
	"logMsg",

	-- FlyWithLua 3-D view / head pose (Bravo++ auto-view restore mode)
	"get_pilots_head",
	"set_pilots_head",

	-- Lua standard library extensions / host libs
	"bit",
	"unpack",

	-- Honeycomb Bravo HID API
	"hid_close",
	"hid_enumerate",
	"hid_open",
	"hid_send_filled_feature_report",


	-- FlyWithLua command handlers (defined in custom/*.lua scripts,
	-- referenced by name string from create_command; luacheck cannot glob,
	-- so they are enumerated explicitly)
	"handle_aft_cab_temp_down",
	"handle_aft_cab_temp_up",
	"handle_audio_volume",
	"handle_battery_toggle",
	"handle_cabin_heat_down",
	"handle_cabin_heat_up",
	"handle_cabin_pressure_down",
	"handle_cabin_pressure_rate_down",
	"handle_cabin_pressure_rate_up",
	"handle_cabin_pressure_up",
	"handle_cabin_temp_down",
	"handle_cabin_temp_up",
	"handle_cabin_temperature_down",
	"handle_cabin_temperature_up",
	"handle_decision_height_down",
	"handle_decision_height_up",
	"handle_dh_copilot_down",
	"handle_dh_copilot_up",
	"handle_dh_pilot_down",
	"handle_dh_pilot_up",
	"handle_fwd_cab_temp_down",
	"handle_fwd_cab_temp_up",
	"handle_landing_alt_down",
	"handle_landing_alt_up",
	"handle_left_cowl_down",
	"handle_left_cowl_up",
	"handle_mixture_set",
	"handle_park_brake_release",
	"handle_park_brake_set",
	"handle_right_cowl_down",
	"handle_right_cowl_up",
	"handle_reverse_deploy",
	"handle_reverse_stow",
	"handle_rudder_trim_left",
	"handle_rudder_trim_right",
	"handle_swap_com1",
	"handle_swap_com2",
	"handle_toggle_com12_MFD",
	"handle_toggle_com12_PFD",
	"handle_toggle_com12_stby_MFD",
	"handle_toggle_com12_stby_PFD",
	"handle_transponder_vfr_code",
	"handle_vs_down",
	"handle_vs_up",
	-- Other string-referenced callbacks (do_every_frame / do_often / create_command)
	"BravoDatarefMonitor_sample",
	"G1000_COM_STDBY_detect_aircraft_change",
	"toggle_transponder_vfr_code",

	-- Project globals (defined in BravoMultiMode.lua, consumed by modules)
	"bravo_dispatch",
	"build_bravo_gui",
	"on_close_floating_window",
}
