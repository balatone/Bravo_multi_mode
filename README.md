Bravo++ multi-mode
--

*DISCLAIMER*

This is a script I developed for personal use in the hopes that others would find it useful and fun. I am distributing it for free personal use and I appreciate feedback, but please don't expect me to provide full-time support on this.

If the script doesn't work for you, you can submit the ```Log.txt``` file, the configuration file you are using and a description of the problem by creating a [GitHub issue](https://github.com/balatone/Bravo_multi_mode/issues) or send me a PM and I will try to see if I can solve the problem, but it may take time. I am running X-Plane on both Windows 11 and Linux Mint Cinnamon, and will try to test both platforms as extensively as possible before each release. For Mac OS users, I hope to find willing volunteers to test the script and provide me feedback if something doesn't work, but since I do not have Mac OS myself, I will be limited on how much support I can provide for the platform.

# Description
Bravo++ allows you to configure multi-mode functionality, so that you get more out of your Honeycomb Bravo than just the basic autopilot. The first mode in the mode list is the one that is active at startup. One of the modes is typically the autopilot page, named ```AUTO``` in most configurations (or ```MCP``` in the Zibo 737-800X configuration), and it retains the standard autopilot functionality (it can also be overridden), but you can configure additional modes so that you can use the selector switch, buttons and rotating knobs to control other functionality in the aircraft. There are some configuration files provided for the default aircraft such as the Cessna 172, the King Air C90B, and the Cirrus SF50 along with configurations for the Aerobask DA42 and DA62, the Cirrus SR22, the Beech Baron 58 and the Zibo 737-800X (b738). Hopefully these will be enough so that you can configure your own aircraft and perhaps submit it to the collection.

Prerequisites:

- X-Plane 12
- FlyWithLua NG
- [DataRefTool](https://datareftool.com/) or [DataRefEditor](https://developer.x-plane.com/tools/datarefeditor/) plugin (if you want to customize or write your own configuration)

The functionality is provided as a FlyWithLua script and consists of the following parts:

- BravoMultiMode.lua - This is the main script that provides all the functionality and is placed in the FlyWithLua/Scripts directory.
- FlyWithLua/Modules/bravo++/ - Supporting Lua modules used by BravoMultiMode.lua: configuration parsing and validation, button/knob dispatch, auto-view, map building, UI rendering, a debounced stepper helper and a log utility.
- preferences.cfg - A global configuration file located in `FlyWithLua/Modules/bravo++/` that provides default values for thresholds and trim settings across all aircraft. This file can be edited to suit your hardware and personal preference. Aircraft-specific config files override these defaults.
- BravoDatarefMonitor.lua - An optional diagnostic script placed in the FlyWithLua/Scripts directory. On load it reports the registration status of a list of monitored aircraft datarefs, and every value change it observes is appended to Output/DataRefMonitor.log, which is useful when figuring out which datarefs to use in a configuration. The list of monitored datarefs is currently tuned for the Zibo 737-800X.
- config file - The file can be called either `bravo_multi-mode.cfg`, `bravo_multi-mode.<aircraft name>.cfg`, or `bravo_multi-mode.<aircraft name>.<variant>.cfg` (e.g., `bravo_multi-mode.C90B.EVO.cfg`) and is where you configure all the different modes you want to have on your specific aircraft. Some example files are included in the FlyWithLua/Modules/bravo++/conf directory and should be placed directly under the corresponding aircraft folder.

# Installation

You should begin by installing the [FlyWithLua](https://forums.x-plane.org/files/file/82888-flywithlua-ng-next-generation-plus-edition-for-x-plane-12-win-lin-mac/) plugin for X-Plane 12. If you already have it installed make sure that it is the NG version.

Next you can either download the Bravo++ zip archive from the X-Plane forum or get the latest [release](https://github.com/balatone/Bravo_multi_mode/releases) from the GitHub repository. All relevant files are found under the FlyWithLua directory and the entire FlyWithLua directory should be copied under the ```plugins``` folder.

# Configuration

## Configuring the buttons in X-Plane
Next you need to configure the Honeycomb Bravo buttons to use Bravo++. You may want to create a base profile (called Bravo++) that X-Plane uses, since this can be reused between aircraft configurations. Otherwise chose an existing profile and start configuring the buttons.

Here are the descriptions you should look for when configuring each button with their corresponding dataref:

- HDG = Bravo++ toggles HDG button (FlyWithLua/Bravo++/hdg_button)
- NAV = Bravo++ toggles NAV button (FlyWithLua/Bravo++/nav_button)
- APR = Bravo++ toggles APR button (FlyWithLua/Bravo++/apr_button)
- REV = Bravo++ toggles REV button (FlyWithLua/Bravo++/rev_button)
- ALT = Bravo++ toggles ALT button (FlyWithLua/Bravo++/alt_button)
-  VS = Bravo++ toggles VS button (FlyWithLua/Bravo++/vs_button)
- IAS = Bravo++ toggles IAS button (FlyWithLua/Bravo++/ias_button)
- AUTOPILOT = Bravo++ toggles AUTOPILOT button (FlyWithLua/Bravo++/autopilot_button)

For finding the corresponding command in X-Plane just search for "Bravo++" and you should see all the available options you can map to.

There are also datarefs that are used for toggling/scrolling through the modes. I would suggest having it on a button accessible to the hand that is not used for the Honeycomb Bravo (left hand for most people) on the joystick or yoke.

- For toggling through the modes in one direction you should map it to the command with description ```Bravo++ toggles MODE```. So all you do is click on the button and it will move over one mode.
- If you prefer scrolling through the modes with the right rotary encoded knob located on the Honeycomb Bravo, then you need to map the following command with description ```Bravo++ activates the mode select when button is held in. Deactivates it when button is released.```. The way this works is that you need to keep the button pressed down while you scroll with the right knob. When you are done you release the button.
- If you don't like these options, you can also map the commands that move the selection up or down to any key or button you like using the provided commands with description ```Bravo++ cycle mode up``` and ```Bravo++ cycle mode down```

A small note on button behavior and assuming:
  - `LONG_CLICK_THRESHOLD` = 0.500 seconds (built-in default; 0.250 seconds on Windows)
  - `CONTINUOUS_PRESS_THRESHOLD` = 1.0 seconds (built-in default; 0.750 seconds on Windows)
  - `ROTARY_MIN_INTERVAL` = 0.030 seconds (built-in default; 0.015 seconds on Windows) — minimum time between accepted clicks of the right rotary knob (bounce filter)
  - `ROTARY_DEDUPE_WINDOW` = 0.016 seconds on Windows / 0.080 seconds elsewhere — a repeated same-direction right-knob click within this window is suppressed, which prevents one physical detent (with contact bounce) from firing twice, e.g. skipping a mode while scrolling. Measured bounce echoes arrive as 0-10 ms double edges (already removed by `ROTARY_MIN_INTERVAL`), so the window can be short; the old 0.030 value dropped about a third of the clicks in a fast twist. Trade-off: rapid same-direction turning registers at most one click per window. This is the base window used for value tuning
  - `ROTARY_PRECISION_WINDOW` = 0.080 seconds — the aggressive dedupe window used in precision contexts: while the mode-select button is held, while the channel-select popup is open, or while the current selection is listed in the aircraft config's `KNOB_PRECISION_SELECTIONS`. The longer window swallows bounce echoes that would otherwise skip a letter in fine selections such as the G1000 FMS letter scroll. It is cadence-adaptive: once you are visibly cranking fast (3 consecutive rotary events within 0.060 s of each other), the window shrinks to `ROTARY_FAST_WINDOW` (0.030 seconds) so genuine fast detents are not lost, while slow/isolated turns keep the full precision window

These built-in defaults can be changed in the global `preferences.cfg` file or overridden per-aircraft in your config file.

A click (below `LONG_CLICK_THRESHOLD`) will actuate the button or switch and the arrows will stay green during this time. A long click (between `LONG_CLICK_THRESHOLD` and `CONTINUOUS_PRESS_THRESHOLD`) is used for switches and will change the direction in which the switches will be actuated on the following click. In order to help with the timing, the arrow will turn cyan indicating that you can release it to do a long click. Holding a button down for over `CONTINUOUS_PRESS_THRESHOLD` will assume you want to sustain a switch and is useful for spring-loaded switches that cannot be activated with a simple click. The arrows will turn a magenta color and will remain so until you release the button. Buttons that have a long-press action show a marker below the label: a small dot when the hold fires a direct command, and three stacked bars (a "menu" glyph) when the hold opens the channel selection list. The marker is green when idle and takes on the arrow color while the button is held.

Finally, there are two internal commands that are often assigned to one of the Honeycomb Bravo buttons.

- The ```I/O``` button (see one of the example configs) is used for switching between the inner or outer scroll knob. The active state is shown in the knob depiction in the Bravo++ window. The dataref is described as ```Bravo++ toggles INNER/OUTER mode```. In configs that use knob channels, holding this button also opens the channel selection list (see "Channel-aware knob bindings and buttons" below).
- For switches a long click will toggle between up and down state. Each button that implements a switch will either have ```^^``` above or ```vv``` below the button label indicating what will happen if the button is pressed. This distinguishes it from  buttons that just toggle between two states. So by initiating a long click you toggle how the switch will behave.  The dataref is described as ```Bravo++ toggles UP/DOWN switch mode```.


## Configuring the rocker switches in X-Plane
The rocker switches have two Bravo++ commands each; one for the up position and one for down position. There are 7 rocker switches and they are named switch1, switch2, switch3, etc. As mentioned before, just search for "Bravo++" when binding the keys and you will find the 14 commands that need to be bound to the switches.

Here are the descriptions you should look for when configuring each switch with their corresponding dataref:

- switch1 (position up) = Bravo++ command for rocker switch1 when it is positioned up (FlyWithLua/Bravo++/rocker_switch1_up)
- switch1 (position down) = Bravo++ command for rocker switch1 when it is positioned down (FlyWithLua/Bravo++/rocker_switch1_down)
- switch2 (position up) = Bravo++ command for rocker switch2 when it is positioned up (FlyWithLua/Bravo++/rocker_switch2_up)
- switch2 (position down) = Bravo++ command for rocker switch2 when it is positioned down (FlyWithLua/Bravo++/rocker_switch2_down)
- switch3 (position up) = Bravo++ command for rocker switch3 when it is positioned up (FlyWithLua/Bravo++/rocker_switch3_up)
- switch3 (position down) = Bravo++ command for rocker switch3 when it is positioned down (FlyWithLua/Bravo++/rocker_switch3_down)
- switch4 (position up) = Bravo++ command for rocker switch4 when it is positioned up (FlyWithLua/Bravo++/rocker_switch4_up)
- switch4 (position down) = Bravo++ command for rocker switch4 when it is positioned down (FlyWithLua/Bravo++/rocker_switch4_down)
- switch5 (position up) = Bravo++ command for rocker switch5 when it is positioned up (FlyWithLua/Bravo++/rocker_switch5_up)
- switch5 (position down) = Bravo++ command for rocker switch5 when it is positioned down (FlyWithLua/Bravo++/rocker_switch5_down)
- switch6 (position up) = Bravo++ command for rocker switch6 when it is positioned up (FlyWithLua/Bravo++/rocker_switch6_up)
- switch6 (position down) = Bravo++ command for rocker switch6 when it is positioned down (FlyWithLua/Bravo++/rocker_switch6_down)
- switch7 (position up) = Bravo++ command for rocker switch7 when it is positioned up (FlyWithLua/Bravo++/rocker_switch7_up)
- switch7 (position down) = Bravo++ command for rocker switch7 when it is positioned down (FlyWithLua/Bravo++/rocker_switch7_down)

## Configuring the right rotary encoded knob and the trim wheel

Right rotary encoded knob and the trim wheel - compatibility requirements

The script includes improved HID/decoder handling for the right rotary encoded knob and trim wheel. To ensure reliable behaviour on Windows, you must disable the Honeycomb Configurator (if installed) to keep it from capturing those inputs, otherwise the two input sources will conflict and produce incorrect behaviour.

Two acceptable setups:

1. For cases where you want to keep the Honeycomb Configurator for other aircraft that don't use Bravo++, simply disable the Honeycomb Configurator via the plugin manager.

2. For cases where you use Bravo++ for all aircraft, uninstall Honeycomb Configurator.

Using the built-in decoder

- Make sure the Bravo device is plugged in before starting X-Plane (the script will exit if it cannot find the Bravo HID).
- Do not bind the selector knob, right knob or trim wheel in X-Plane if you want the built-in decoder to handle them.

### Global Preferences

The `preferences.cfg` file located at `FlyWithLua/Modules/bravo++/preferences.cfg` provides default values used across all aircraft. You can edit this file to customize settings for your hardware and personal preference:

```ini
# Time in seconds before a button press is considered a "long click".
# After this threshold the ON_LONG_CLICK action fires on button release.
#LONG_CLICK_THRESHOLD=0.750

# Time in seconds before a held button enters continuous repeat mode.
# Once exceeded, the ON_HOLD command repeats at ~60 Hz until released.
#CONTINUOUS_PRESS_THRESHOLD=2.0

# Minimum seconds between accepted clicks of the right rotary knob (bounce filter).
# Rising edges closer together than this are discarded.
# Default: 0.015 on Windows, 0.030 elsewhere.
#ROTARY_MIN_INTERVAL=0.015

# Seconds within which a repeated same-direction right-knob click is suppressed
# (bounce echo filter; prevents one detent from firing twice, e.g. skipping modes).
# Trade-off: rapid same-direction turning is capped at one click per this window.
# This is the BASE window used for value tuning (altitude / decision-height
# scrolling stays fast). Precision contexts use ROTARY_PRECISION_WINDOW instead:
# mode-select button held, channel-select popup open, or the current selection
# is listed in the aircraft config's KNOB_PRECISION_SELECTIONS.
# Measured bounce echoes arrive as 0-10ms double edges (already removed by
# ROTARY_MIN_INTERVAL), so this window can be short without leaking echoes.
# Default: 0.016 on Windows, 0.080 elsewhere.
#ROTARY_DEDUPE_WINDOW=0.016

# Aggressive dedupe window (seconds) used in precision contexts (see above).
# A longer window swallows rotary bounce echoes that would otherwise skip a
# letter in fine selections such as the G1000 FMS letter scroll.
# Default: 0.080.
#ROTARY_PRECISION_WINDOW=0.080

# Dedupe window (seconds) used while cranking FAST in a precision context.
# Once 3 consecutive rotary events arrive within 0.060 s of each other (a
# sustained stream = fast cranking), the precision window shrinks to this
# value so genuine detents are not lost. Isolated/slow events keep the full
# precision window. Default: 0.030 on Windows, 0.080 elsewhere.
#ROTARY_FAST_WINDOW=0.030

# Elevator trim increment per click (range: -1.0 to 1.0).
TRIM_INCREMENT=0.005

# Trim boost multiplier applied when clicks occur within the boost window.
# Effective increment = TRIM_INCREMENT * TRIM_BOOST during boosted state.
TRIM_BOOST=6

# Heading bug stepper: per-click increment (degrees) and boost multiplier
# applied when a click lands within HDG_BOOST_WINDOW seconds of the previous
# click. Used by aircraft configs that bind the HDG knob actions to the
# FlyWithLua/Bravo++/hdg_step_up/down_handler commands (e.g. the Cessna
# 172 G1000), which write sim/cockpit/autopilot/heading directly (0-360).
# Defaults: increment 1.0 degree, boost 1 (disabled), window 0.2 s.
#HDG_INCREMENT=1.0
#HDG_BOOST=5
#HDG_BOOST_WINDOW=0.10
```

Note that the timing thresholds are commented out in the shipped file, so the built-in OS-specific defaults apply (button thresholds 0.250 s / 0.750 s on Windows, 0.500 s / 1.0 s elsewhere; rotary min interval 0.015 s / 0.030 s and rotary dedupe window 0.016 s / 0.080 s on Windows / elsewhere; rotary precision window 0.080 s and rotary fast window 0.030 s / 0.080 s). Uncomment them (or set your own values) to override.

These values can be overridden on a per-aircraft basis by adding them to your aircraft-specific config file. The precedence order is:

1. Aircraft config file (highest priority)
2. Global `preferences.cfg`
3. OS-specific defaults in the script (lowest priority, used only if neither of the above specify a value)

Example lines to add to your aircraft config file (if you want explicit values):
```
LONG_CLICK_THRESHOLD=0.350
CONTINUOUS_PRESS_THRESHOLD=0.750
ROTARY_MIN_INTERVAL=0.015
ROTARY_DEDUPE_WINDOW=0.016
ROTARY_PRECISION_WINDOW=0.080
ROTARY_FAST_WINDOW=0.030
```

There is also one aircraft-config key that controls *where* the precision window applies:

```
# Comma-separated <MODE>_<SELECTION> tokens that use ROTARY_PRECISION_WINDOW.
# Use this for fine selections where a bounce echo is visible as a skipped
# step, e.g. the G1000 FMS knob (cursor/letter scroll on the flight-plan
# pages). Tokens must match a declared <MODE>_<SELECTION> combination.
KNOB_PRECISION_SELECTIONS="MFD_IAS,PFD_IAS"
```

The G1000 aircraft configs (g1000, Cessna_172SP_G1000) already list their FMS selections. Mode-select holding and the channel-select popup always use the precision window regardless of this key.

There is also a **heading bug stepper** for aircraft whose heading bug is exposed as a writable dataref. The HDG knob actions can be bound to the internal commands `FlyWithLua/Bravo++/hdg_step_up_handler` / `FlyWithLua/Bravo++/hdg_step_down_handler`, which write `sim/cockpit/autopilot/heading` directly (wrapped 0-360) with the same boost semantics as the trim wheel:

```
# A click landing within HDG_BOOST_WINDOW seconds of the previous click
# steps by HDG_INCREMENT * HDG_BOOST degrees; otherwise by HDG_INCREMENT.
HDG_INCREMENT = 1.0
HDG_BOOST = 5
HDG_BOOST_WINDOW = 0.10
```

The write is synchronous and deterministic — one click, one step, no command repeats, no lag behind the gesture. The dataref value is read live on every click, so the stepper stays in sync with the G1000 however the bug was moved. The Cessna 172 G1000 config binds both HDG knobs (AUTO_HDG and AUTO_2_HDG) to the stepper with `HDG_BOOST = 5` and `HDG_BOOST_WINDOW = 0.10`.

## Configuring the aircraft
The easiest way to start is to use one of the predefined G1000 configurations (all aircraft, but the King Air C90B) like the one for the Cessna 172. You can find the full list of aircraft configurations [here](FlyWithLua/Modules/bravo%2B%2B/conf/README.md).

So let's configure the Cessna 172 that uses the G1000.

Start by copying the file under ```Resources\plugins\FlyWithLua\Modules\bravo++\conf\bravo_multi-mode.Cessna_172SP_G1000.cfg``` or download the file from [bravo_multi-mode.Cessna_172SP_G1000.cfg](https://raw.githubusercontent.com/balatone/Bravo_multi_mode/refs/heads/main/FlyWithLua/Modules/bravo%2B%2B/conf/bravo_multi-mode.Cessna_172SP_G1000.cfg) and copy to the ```Aircraft\Laminar Research\Cessna 172 SP``` directory. Note that the Cessna has 3 .acf files and the configuration contains the name that is in ```Cessna_172SP_G1000.acf```. This is how the script knows which configuration to use when it starts up. If you start any of the other two variants that aren't G1000 equipped, the script will just stop, since it can't find a corresponding config file.

### Config File Detection Order

The script searches for your aircraft's config file in this order:

1. **Exact match**: `bravo_multi-mode.<aircraft_name>.cfg` — matches the name from the `.acf` file (e.g., `C90B.acf` → `bravo_multi-mode.C90B.cfg`)
2. **Variant match**: `bravo_multi-mode.<aircraft_name>.*.cfg` — for aircraft variants sharing the same `.acf` name (e.g., `C90B.acf` → `bravo_multi-mode.C90B.EVO.cfg`). If multiple variant files exist, one is selected alphabetically and a warning is logged.
3. **Generic fallback**: `bravo_multi-mode.cfg` — used if no aircraft-specific file is found

This allows you to keep separate config files for different variants of the same aircraft (e.g., stock C90B vs. C90B EVO) without renaming them, as long as they follow the naming convention.

Once the file is copied, you can load the aircraft and hopefully you will now see the Bravo++ window that contains the current mode and status of the buttons. If you don't, then either the script couldn't find the config file, the Honeycomb Bravo device is not plugged in or something went wrong with the script. In the latter case you will probably hear FlyWithLua complaining and telling you that it has moved the bad script to ```Script (Quarantine)``` folder. This shouldn't happen, but if it does check the ```log.txt``` file for any errors.

The Bravo++ can be popped out as a separate window, which is useful if you have multiple monitors. I personally have 4 monitors, where I have the G1000 PFD, MFD and the Bravo++ window on the smallest monitor.

So initially you will see the default mode on the left (AUTO in green) and the currently selected value for the left selector knob. On the bottom you will see all the corresponding buttons in grey and if they are active they will be in white. If they are white the corresponding led on the Bravo device will also be lit. Finally on the right you have the "outer" and "inner" selection which are used when using the other modes. This controls whether the inner or outer knob is to be turned when using the right rotary encoded knob. So once you start up the aircraft you can test out the functionality by pressing the "HDG" button and if all is well you should see that the "HDG" button on the device will light up and the Bravo++ window will now show the text in white. By pressing the "HDG" again it should make the button inactive again.

To change the mode, you need to click the button you assigned to it. Clicking the button allows you to cycle through the different modes. For the Cessna 172, there are 5 modes (AUTO, AUTO_2, PFD, MFD and SYS) and it is possible to add additional modes if desired, but that is for another day. If you are curious about a more elaborate system page you can look at the DA42 or DA62 configuration, whose "SYS" mode allows setting the lights, operating the anti-ice system, ignition and auxiliary pumps. You can basically configure whatever you want, but there are some known limitations which I won't take up here now.

If you select the "MFD" mode you will notice that the text changes for most of the content. If you turn the left selector knob to "ALT" you will notice that in the Bravo++ window it now indicates "COM". On the bottom, you will also notice that the labels for the buttons are now different. Some of the buttons do nothing, while others will perform an action. So from this selection you are able to tune the com radio frequencies using the right rotary encoded knob and the buttons. The "IAS" button on Bravo device now toggles whether the rotary encoded knob controls the inner or outer ring of the knob. So when it is set to outer it will control the MHz values of the frequency (118 - 136 MHz), while inner will control the KHz frequencies. The "VS" button will control which frequency is active by swapping the frequencies. The "ALT" button allows you to switch between COM1 and COM2. Notice that the text for these buttons on the Bravo++ window are blue-green. This indicates that they toggle something without causing the led light to go on. The "REV" button, on the other hand, is dark grey and this indicates that the led light will be activated if pressed. In this case it will unmute the COM2 speaker and cause the led light to go on. So try dialing in an ATIS/AWOS frequency at the airport you are at on COM2 and then unmute it by pressing the "REV" button. You should hear the ATIS/AWOS track.

I suggest you explore the rest of the functionality, especially the "FMS" selection, which allows you to access the flighplan menu and procedure menu without using the mouse.

For more advanced configuration I would suggest looking at King Air C90B configuration file.

## File format
Once I have finalized the configuration file I will write a more formal specification, but for now I will provide a quick run down.

### Modes, selector labels and button labels
The first section defines what will be shown in the Bravo++ window. These are modes, selector labels and the button labels.

So for the Cessna 172 we have the following:

```
# List all the modes in the order you want to cycle through them.
# The first mode is the one that is active at startup.
MODES = "AUTO,PFD,MFD,SYS"

# Set up the labels
PFD_SELECTOR_LABELS = "COM,NAV,CRS/BARO,HDG/RNG,FMS"
MFD_SELECTOR_LABELS = "COM,NAV,CRS/BARO,HDG/RNG,FMS"
SYS_SELECTOR_LABELS = "FUEL,,,,"
```

The example above declares 4 modes (AUTO, PFD, MFD and SYS). The selector labels (the ones corresponding to the left rotary encoded knob on the Honeycomb Bravo) for a mode is specified by using the mode name and then adding ```_SELECTOR_LABELS```. These are optional: if you omit them, the mode will use the default selector ring (ALT, VS, HDG, CRS and IAS) - this is what ```AUTO``` does - but you can override them by explicitly specifying them in the config file. If you do specify them, you need at least 2 values and they correspond, in order, to the positions on the selector ring.

Another useful feature for more complicated aircrafts is using the same mode name appended with "_" and a number. This will allow you to assign more than eight buttons to the same mode. You can see an example of this in the King Air C90B configuration file.

Next we assign the button labels to each selector name.

```
AUTO_ALT_BUTTON_LABELS = "HDG,NAV,APR,REV,ALT,VS,FLC,AP"
AUTO_VS_BUTTON_LABELS  = "HDG,NAV,APR,REV,ALT,VS,FLC,AP"
AUTO_HDG_BUTTON_LABELS = "HDG,NAV,APR,REV,ALT,VS,FLC,AP"
AUTO_CRS_BUTTON_LABELS = "HDG,NAV,APR,REV,ALT,VS,FLC,AP"
AUTO_IAS_BUTTON_LABELS = "HDG,NAV,APR,REV,ALT,VS,FLC,AP"

PFD_ALT_BUTTON_LABELS = "   ,   ,COM1,COM2,1&2,<->,O/I,   "
PFD_VS_BUTTON_LABELS  = "MKR,DME,NAV1,NAV2,1&2,<->,O/I,   "
PFD_HDG_BUTTON_LABELS = "   ,   ,   ,   ,STD BARO,CRS SYNC,O/I,   "
PFD_CRS_BUTTON_LABELS = "OBS,CDI,DME,TMR/REF,NRST,HDG SYNC,O/I,ALERTS"
PFD_IAS_BUTTON_LABELS = "-D->,MENU,FPL,PROC,CLR,ENT,O/I,   "

MFD_ALT_BUTTON_LABELS = "   ,   ,COM1,COM2,1&2,<->,O/I,   "
MFD_VS_BUTTON_LABELS  = "MKR,DME,NAV1,NAV2,1&2,<->,O/I,   "
MFD_HDG_BUTTON_LABELS = "   ,   ,   ,   ,STD BARO,CRS SYNC,O/I,   "
MFD_CRS_BUTTON_LABELS = "SYS,   ,   ,   ,   ,HDG SYNC,O/I,   "
MFD_IAS_BUTTON_LABELS = "-D->,MENU,FPL,PROC,CLR,ENT,O/I,   "

SYS_ALT_BUTTON_LABELS = "   ,   ,   ,   ,   ,   ,FUEL SHUTOFF,   "
```

A button label is specified by using the ```mode name``` + ```selector name``` separated by ```_``` and ending in ```_BUTTON_LABELS```. Note that the selector name is not the same as the selector label name. Here we have to use the default selector names which are: ALT, VS, HDG, CRS and IAS.

For the autopilot modes (```AUTO```, or ```MCP``` if you have renamed it), the default button labels (HDG, NAV, APR, REV, ALT, VS, IAS and PLT) will be used, but like the selector labels they can be overridden by specifying them in the config file. The other modes will draw blank labels unless you specify button labels for them.

Note that even if you do not want to have all the buttons assigned to something you need to assign a blank label as seen in the example above.

### Aligning Paired Button Labels

When you have paired buttons with labels of different lengths (e.g., "Left IGN" vs "Right IGN"), the auto-scaler may render them at different font sizes because it optimizes each button independently. To force paired buttons to use the same scale, use underscore (`_`) characters as invisible padding in the shorter label:

```
SYS_HDG_BUTTON_LABELS = "Left_ IGN,Right IGN"
```

The underscores are measured during layout (so both labels get identical font scaling and wrapping) but are stripped before rendering. The result is that both buttons display at the same size, with the underscores invisible to the user.

### Actions for right rotary encoded knob
The rotary encoded knob on the right of the Honeycomb Bravo is used for incrementing or decrementing values for various components of the cockpit. For the GNS530/GNS430 and the G1000 the rotary encoded knobs have an inner and outer wheel, and this is implemented in the Bravo++.

In the case where you just want to configure a simple knob you just specify the name of the ```mode name``` + ```selector name``` (separated by ```_```) and then add ```_UP``` or ```_DOWN```.

So for the autopilot mode (AUTO), to assign incrementing and decrementing the altitude when the selector is on ```ALT``` we specify the following:

```
AUTO_ALT_UP = "sim/autopilot/altitude_up"
AUTO_ALT_DOWN = "sim/autopilot/altitude_down"
AUTO_ALT_KNOB_LABELS="Feet"
```

Here we specify the mode AUTO and when the left selector knob is set to ALT we want it to increase and decrease the altitude by assigning the corresponding datarefs. DataRefs can be found using DataRef Editor or DataRef Tool as specified at the beginning of the document under ```Prerequisites```.
It is also optional to specify a text that will be displayed using the ```AUTO_ALT_KNOB_LABELS```. The text value can either be one value or two values (separated by comma) depending on whether the knob has both an inner/outer functionality or not.

In the case where you want to simulate a knob that has an inner or outer portion to control coarse and fine values, you need to use the additional keywords OUTER and INNER. So again looking at an example:

```
PFD_ALT_OUTER_UP = "sim/GPS/g1000n1_com_outer_up"
PFD_ALT_OUTER_DOWN = "sim/GPS/g1000n1_com_outer_down"
PFD_ALT_INNER_UP = "sim/GPS/g1000n1_com_inner_up"
PFD_ALT_INNER_DOWN = "sim/GPS/g1000n1_com_inner_down"
PFD_ALT_KNOB_LABELS="MHz,KHz"
```

Here we are specifying the PFD mode with the left selector set to ALT, but we also want different behaviour based on the value of the CF (coarse/fine) selector. The CF selector is internal to Bravo++ and is made available through its own dataref.

### Channel-aware knob bindings and buttons
Some controls have several independent functions that share the same knob and buttons. The Zibo 737-800X configuration uses this extensively: on the EFIS page for example, the knob under the selector can adjust either the pilot minimums or the barometric setting, and the buttons need to behave differently for each of these functions. This is implemented with *channels*: a mode and selector combination can define up to 8 channels, and the active channel determines which commands the knob and the channel-aware buttons control.

You define the channels with the ```_CHANNEL_LABELS``` key (mode name + selector name), listing at least 2 and up to 8 channel names separated by commas:

```
EFIS_ALT_CHANNEL_LABELS = "MIN DH,BARO"
```

For each channel n (1 to 8) you then specify the knob commands with ```_CHn_UP``` and ```_CHn_DOWN```, optionally ```_CHn_INNER_UP``` / ```_CHn_INNER_DOWN``` for an inner/outer ring, and ```_CHn_KNOB_LABELS``` for the text shown on the knob. Using the example above, channel 1 (MIN) controls the minimums while channel 2 (BARO) controls the barometric setting:

```
EFIS_ALT_CH1_UP = "laminar/B738/EFIS_control/cpt/minimums_dn"
EFIS_ALT_CH1_DOWN = "laminar/B738/EFIS_control/cpt/minimums_up"
EFIS_ALT_CH1_INNER_UP = "FlyWithLua/Bravo++/b738/dh_pilot_up"
EFIS_ALT_CH1_INNER_DOWN = "FlyWithLua/Bravo++/b738/dh_pilot_down"
EFIS_ALT_CH1_KNOB_LABELS = "BARO/RADIO,DH"
EFIS_ALT_CH1_INNER_RING_LABEL_DR = "laminar/B738/EFIS_control/cpt/minimums,RADIO,BARO"

EFIS_ALT_CH2_UP = "laminar/B738/EFIS_control/capt/baro_in_hpa_up"
EFIS_ALT_CH2_DOWN = "laminar/B738/EFIS_control/capt/baro_in_hpa_dn"
EFIS_ALT_CH2_INNER_UP = "laminar/B738/pilot/barometer_up"
EFIS_ALT_CH2_INNER_DOWN = "laminar/B738/pilot/barometer_down"
EFIS_ALT_CH2_KNOB_LABELS = "IN/HPA,BARO"
EFIS_ALT_CH2_INNER_RING_LABEL_DR = "laminar/B738/EFIS_control/capt/baro_in_hpa,IN,HPA"
```

Note that the MIN channel's inner ring (decision height) is bound to custom stepper commands rather than Zibo's own `dh_pilot_up`/`dh_pilot_dn` command datarefs: several writes to a command dataref within one sim frame coalesce, so fast twists lose clicks. The steppers are defined in `custom/B738.lua` (`FlyWithLua/Bravo++/b738/dh_pilot_up` / `dh_pilot_down` for the CPT side, `dh_copilot_up` / `dh_copilot_down` for the F/O side) and write the value datarefs (`laminar/B738/pfd/dh_pilot` / `dh_copilot`) directly: 1 ft per click with a 10x boost on rapid presses, the same pattern and boost semantics as the heading bug stepper described earlier. The C90B configuration uses the same approach for its decision-height knob (`FlyWithLua/Bravo++/c90/decision_height_up_handler` / `decision_height_down_handler`).

Ring labels can also be dataref-backed. A channel can attach a live label to either ring with ```<mode>_<sel>_CHn_OUTER_RING_LABEL_DR``` or ```<mode>_<sel>_CHn_INNER_RING_LABEL_DR```, in the format ```<dataref>,<label0>,<label1>``` (three non-empty comma-separated values): while the dataref value is below 0.5 the ring shows ```label0```, at or above 0.5 it shows ```label1```. The dynamic label takes precedence over the static ```_CHn_KNOB_LABELS``` entry for that ring; the dataref is resolved lazily and re-checked every frame, so if it cannot be resolved (e.g. during an aircraft transition) the static label is used instead and the dynamic one self-heals. When a ring-capable channel is active, the knob centre shows two lines - the channel name stacked over the active ring's label (e.g. "MIN DH" over the live minimums source "RADIO"/"BARO", "BARO" over the live baro unit "IN"/"HPA") - and the auto-scaler fits 2-3 lines in the knob box automatically.

Buttons can be channel-aware as well. Instead of a plain ```_BUTTON``` key you then use ```mode name``` + ```selector name``` + ```button name``` + ```CHn``` and end with ```_BUTTON``` (e.g. ```EFIS_ALT_APR_CH1_BUTTON```), where each channel has its own command (or commands, separated by a comma, just like a regular button).

To choose which channel is active, bind the command ```FlyWithLua/Bravo++/channel_list_open``` as the second (hold) command of a button - typically the same ```I/O``` button that toggles the INNER/OUTER mode. In the Zibo configuration:

```
EFIS_ALT_IAS_BUTTON = "FlyWithLua/Bravo++/cf_mode_button, FlyWithLua/Bravo++/channel_list_open"
```

Holding this button opens a channel list in the Bravo++ window with the currently active channel highlighted. While the list is open, turning the right rotary encoded knob scrolls the highlight, and a short press of a channel-aware button confirms the highlighted channel (it becomes the active one) instead of firing its own command. If you don't confirm a channel, the list closes again after a timeout (```KNOB_CHANNEL_TIMEOUT``` in seconds, default 4.0).

One Zibo note: the RADIO mode's COM tuning channels bind the native X-Plane commands (```sim/radios/stby_comN_coarse/fine_*_833```) instead of the aircraft's ```laminar/B738/rtp_*``` proxy datarefs. The proxy path triggers Zibo's fine-tuning corruption - the frequency dataref reports values truncated to 5 kHz multiples while the knob walks in 6.25 kHz steps ("skipped" frequencies), and coarse steps grid-snap, eating the off-grid remainder. The native commands move exactly +/-1000 kHz per coarse detent, verified detent-for-detent; the only trade-off is that Zibo's MCP ```sel_dial_pos``` indicators go stale (display-only).

### Actions for the buttons and button leds
The Honeycomb Bravo has 8 buttons that can be configured to trigger a command depending on the mode and the selector that has been set. This gives the possibility of configuring up to 40 buttons per mode!

The buttons support short click and long press (i.e. holding down the button). This is enabled on all the buttons and holding down the button simulates spring-loaded switches which are often used for tests or actions that should not be activated continually. If you want the same command to be used for short click and long press, then you only need to specify that one command dataref. If you want to invoke a different command on a long press, then you need to specify the second command after the first one, separated by a comma.

In addition you can define a dedicated long-click action for a selection-aware button with the key ```mode name``` + ```selector name``` + ```button name``` + ```_BUTTON_LONG_CLICK``` (e.g. ```PFD_ALT_APR_BUTTON_LONG_CLICK = "sim/GPS/g1000n1_cursor"```), which is used whenever the button is held past ```LONG_CLICK_THRESHOLD``` - both when you release it during the long-click phase and if you keep holding it into continuous-press mode (in that case it replaces the second command of the comma form, if one is defined). If you don't define it, the long-click phase falls through to the regular click action (or, when the channel list is open, confirms the highlighted channel).

To specify a command to a button you use a similar pattern to what has been used for the previous sections: ```mode name``` + ```selector name``` (optional) + ```button name``` + ```switch direction``` (optional) separated with ```_``` and ending with ```_BUTTON```. Note that the ```selector name``` and ```switch direction``` are optional and the reason is that it is possible that you want a button to trigger the same action regardless of what the selector is set to. This is how you want the autopilot to behave for example. The ```switch direction``` is only used when the same command cannot be used to toggle the state of a switch and requires 2 separate commands. So just like with the rotary encoded knob in the previous section, after the name you specify the name of the dataref to use after the = sign.

To specify the dataref and condition for deciding when a button's LED light should be lit you first specify the name:  ```mode name``` + ```selector name``` (optional) + ```button name``` and ending with ```_BUTTON_LED```. Again the ```selector name``` is optional because there are cases where you want the same led to light (or not) irregardless of the selection on the selector knob. Next you need to specify the dataref that contains the value of the state of whatever the corresponding command triggered, followed by a **condition** that determines when the LED should be lit. The condition supports comparison operators: ```>```, ```>=```, ```<```, ```<=```, ```!=```, and ```=``` (equality). If the condition evaluates to true, the LED is lit. A bare number without an operator is treated as equality (e.g., ```0``` is equivalent to ```=0```).

Let's look at some examples:

```
PFD_ALT_APR_BUTTON = "sim/audio_panel/select_audio_com1"
PFD_ALT_APR_BUTTON_LED = "sim/cockpit2/radios/actuators/audio_selection_com1,>0"
PFD_ALT_REV_BUTTON = "sim/audio_panel/select_audio_com2"
PFD_ALT_REV_BUTTON_LED = "sim/cockpit2/radios/actuators/audio_selection_com2,>0"
PFD_ALT_ALT_BUTTON = "sim/GPS/g1000n1_com12"
PFD_ALT_VS_BUTTON = "sim/GPS/g1000n1_com_ff"
PFD_ALT_IAS_BUTTON = "FlyWithLua/Bravo++/cf_mode_button"
```

Here we have an example from the PFD of the G1000. The first line says that when the ```PFD``` mode is selected and the selector knob is set to ```ALT``` and the ```APR``` button is pressed, it should either mute or unmute the speaker. The second line specifies the same conditions as the first, but here it relates to the led light. So here it checks the value of the dataref ```sim/cockpit2/radios/actuators/audio_selection_com1``` and if the condition ```>0``` evaluates to true (i.e., the value is greater than 0), then the LED is lit. Note that the led light specification is optional and you can see in line 5-6 that there is no led specified. This will result in the text color in the Bravo++ window being a different color (yellow) than those with led lights. The last line shows how to specify the toggling of the INNER/OUTER mode using a Bravo++ dataref.


```
PFD_IAS_HDG_BUTTON = "sim/GPS/g1000n1_direct"
PFD_IAS_NAV_BUTTON = "sim/GPS/g1000n1_menu"
PFD_IAS_APR_BUTTON = "sim/GPS/g1000n1_fpl"
PFD_IAS_REV_BUTTON = "sim/GPS/g1000n1_proc"
PFD_IAS_ALT_BUTTON = "sim/GPS/g1000n1_clr"
PFD_IAS_VS_BUTTON = "sim/GPS/g1000n1_ent"
PFD_IAS_IAS_BUTTON = "FlyWithLua/Bravo++/cf_mode_button,sim/GPS/g1000n1_cursor"
```

Here we have an example from the same config file that allows us to interact with the fms, but if you note the last line, there are now two commands. The first command, just like in the previous example, will toggle the INNER/OUTER mode. This will occur when you press and release the button fairly quickly (i.e. a simple click). The second command is used for a continous press (longer than ```CONTINUOUS_PRESS_THRESHOLD```) and will activate/deactivate the cursor when in the flight plan or procedures menu.

Now let's look at another example, this time from the King Air C90B configuration.

```
SYS_HDG_HDG_BUTTON = "laminar/c90/electrical/switch/auto_ignition_L"
SYS_HDG_HDG_BUTTON_LED = "sim/cockpit2/annunciators/igniter_on,=1,1"
SYS_HDG_NAV_BUTTON = "laminar/c90/electrical/switch/auto_ignition_R"
SYS_HDG_NAV_BUTTON_LED = "sim/cockpit2/annunciators/igniter_on,=1,2"
SYS_HDG_APR_UP_BUTTON = "laminar/c90/powerplant/switch/autofeather_switch_up"
SYS_HDG_APR_DOWN_BUTTON = "laminar/c90/powerplant/switch/autofeather_switch_dn"
SYS_HDG_APR_BUTTON_LED = "sim/cockpit2/switches/prop_feather_mode,=1"
SYS_HDG_IAS_BUTTON = "FlyWithLua/Bravo++/switch_mode_button"
```

The first line specifies the command to turn on the left engine's auto ignition and the second line specifies the dataref to check for the led condition, but notice that there are two numbers specified after the comma. Here the dataref is an array that contains more than one value, so we need to specify an index (starting from 1) indicating which element of the array to compare against the condition. So in this case it will check if the value at index 1 satisfies the condition ```=1```. If true, the LED is lit. Looking at line 4 you see the same dataref, but this time it specified index 2 instead of 1. This is because in line 3 we turn on the right engine's auto ignition so we need to check the corresponding value in the array.

On line 5 -6 we see an example of a switch where we specify the dataref for the UP and DOWN command. This will result in a slightly different rendering of the button in the Bravo++ window where you will either see a ```^^``` above or ```vv``` below the button. Line 7 shows the Bravo++ dataref for toggling between UP or DOWN when using switches.

### Actions for rocker switches and leds
The Honeycomb Bravo has 7 rocker switches that can be assigned 2 dataref commands each. The principles of assigning datarefs is pretty much the same as with the buttons.

Let's look at an example for the DA42:
```
SWITCH_LABELS = "PITOT HEAT,LEFT MASTER,RIGHT MASTER,ELEC. MASTER,AV MASTER,FUEL PUMP LH,FUEL PUMP RH"

SWITCH1_UP="sim/ice/pitot_heat0_on"
SWITCH1_DOWN="sim/ice/pitot_heat0_off"
SWITCH1_LED = "aerobask/sw_pitot_heat,=1"

SWITCH2_UP="aerobask/eng/master1_up"
SWITCH2_DOWN="aerobask/eng/master1_dn"
SWITCH2_LED = "aerobask/eng/sw_master1,=1"

SWITCH3_UP="aerobask/eng/master2_up"
SWITCH3_DOWN="aerobask/eng/master2_dn"
SWITCH3_LED = "aerobask/eng/sw_master2,=1"

SWITCH4_UP="sim/electrical/battery_1_on"
SWITCH4_DOWN="sim/electrical/battery_1_off"
SWITCH4_LED = "sim/cockpit/electrical/battery_on,=1"

SWITCH5_UP="sim/systems/avionics_on"
SWITCH5_DOWN="sim/systems/avionics_off"
SWITCH5_LED = "aerobask/sw_avionics,=1"

SWITCH6_UP="aerobask/eng/fuel_pump1_on"
SWITCH6_DOWN="aerobask/eng/fuel_pump1_off"
SWITCH6_LED = "sim/cockpit/engine/fuel_pump_on,=1,1"

SWITCH7_UP="aerobask/eng/fuel_pump2_on"
SWITCH7_DOWN="aerobask/eng/fuel_pump2_off"
SWITCH7_LED = "sim/cockpit/engine/fuel_pump_on,=1,2"
```

Each switch is distinguished by a number and then by either appending "_UP", "_DOWN" or "_LED". The first two just specify a command dataref to activate depending on whether the switch is up or down. The third specifies a dataref whose value is evaluated against a condition in order to determine whether the LED for the switch should be lit (condition evaluates to true) or not.

You can also give each rocker a text label with a single ```SWITCH_LABELS``` key that holds exactly 7 comma-separated values (one per rocker switch, in order). Empty entries are allowed for the switches you don't want to label. The labels are drawn next to the rocker switch row in the Bravo++ window, which makes the window slightly taller. The Zibo 737-800X configuration, for example, only labels the rockers it uses:

```
SWITCH_LABELS = "PARK BRAKE,,FUEL CUTOFF L,FUEL CUTOFF R,,,"
```

Note that a rocker does not have to drive a simple two-state device. If both positions use the same command (for example ```sim/flight_controls/brakes_toggle_max``` for both up and down), then every flip toggles the state. That works for plain toggles, but state devices misbehave when a blind toggle can end in the wrong state: the Zibo configuration originally wired the parking brake this way, but rocker 1 (and the mixture rockers 3/4) now route to state-aware handlers in ```custom/B738.lua``` (```FlyWithLua/Bravo++/b738/park_brake_set``` / ```park_brake_release``` and ```mixture1_up/down```, ```mixture2_up/down```) which read the state datarefs (```laminar/B738/parking_brake_pos```, ```laminar/B738/engine/mixture_ratio1/2```) on every flip and fire the aircraft command only when the state does not already match.

### Zibo thrust reverser (hold-to-activate)
The Bravo reverse levers are hold devices: reverse must deploy while the lever is held and stow on release. In X-Plane's joystick settings they appear as held buttons (buttons 8 and 9 with the Boeing throttle set). No existing command provides this on the Zibo - the aircraft registers no reverse command of its own, and the stock `sim/engines/thrust_reverse_hold_1/2` do not engage the Zibo engine model.

The commands defined in `custom/B738.lua` - `FlyWithLua/Bravo++/b738/reverse_hold_1`, `reverse_hold_2` and `reverse_hold_both` - write the Zibo's own reverse-lever datarefs (`laminar/B738/flt_ctrls/reverse_lever1/2/12`): 1.0 on button press, 0.0 on release. These are the same datarefs that drive the draggable 3D reverse levers in the cockpit, so writing them is equivalent to dragging the lever with the mouse: the Zibo's own interlocks (the lever is ignored while the forward throttle is above idle), animations and engine response all apply unchanged. Bind the two reverse buttons to `reverse_hold_1` / `reverse_hold_2` (search for "Bravo++"), or use `reverse_hold_both` when you want both reversers at once.

### Annunciator and gear leds
The annunciator leds and gear leds are pretty straight forward and hopefully this example from the King Air C90B should be clear enough:

```
GEAR_DEPLOYMENT_LED = "sim/flightmodel2/gear/deploy_ratio,<1"

MASTER_WARNING_LED = "sim/cockpit2/annunciators/master_warning,>0"
FIRE_WARNING_LED = "sim/cockpit2/annunciators/engine_fires,>0"
OIL_LOW_PRESSURE_LED = "sim/cockpit2/annunciators/oil_pressure_low,>0"
FUEL_LOW_PRESSURE_LED = "sim/cockpit2/annunciators/fuel_pressure_low,>0"
ANTI_ICE_1_LED = "sim/cockpit2/ice/ice_pitot_heat_on_pilot,=1"
ANTI_ICE_2_LED = "sim/cockpit2/ice/ice_pitot_heat_on_copilot,=1"
STARTER_ENGAGED_LED = "sim/cockpit2/engine/actuators/starter_hit,=1"
APU_LED = "sim/cockpit2/electrical/APU_running,=1"

MASTER_CAUTION_LED = "sim/cockpit2/annunciators/master_caution,>0"
VACUUM_LED = "sim/cockpit2/annunciators/low_vacuum,>0"
HYD_LOW_PRESSURE_LED = "sim/cockpit2/annunciators/hydraulic_pressure,>0"
AUX_FUEL_PUMP_1_LED = "sim/cockpit2/fuel/transfer_pump_left,=1"
AUX_FUEL_PUMP_2_LED = "sim/cockpit2/fuel/transfer_pump_right,=1"
PARKING_BRAKE_LED = "sim/cockpit2/controls/parking_brake_ratio,>0"
VOLTS_LOW_LED = "sim/cockpit2/annunciators/low_voltage,>0"
DOOR_1_LED = "sim/flightmodel2/misc/canopy_open_ratio,>0"
DOOR_2_LED = "sim/flightmodel2/misc/door_open_ratio,>0"
DOOR_3_LED = "sim/cockpit2/annunciators/cabin_door_open,>0"
```
Each LED has its own unique name that matches the corresponding LED on the Honeycomb Bravo. Just like in the previous section, you specify a dataref followed by a condition. The condition supports comparison operators: ```>```, ```>=```, ```<```, ```<=```, ```!=```, and ```=``` (equality). If the condition evaluates to true, the LED is lit. A bare number without an operator is treated as equality (e.g., ```0``` is equivalent to ```=0```). The only additional feature we have here is that we can tie several datarefs to the same annunciator LED. This is done by adding a ```_#``` between the annunciator name and the trailing ```_LED```. So this means that if any of these dataref conditions evaluate to true, the LED will light up.

Note that the GEAR_DEPLOYMENT_LED will most likely always be this value for retractable gears. For fixed gear aircraft you should not specify the GEAR_DEPLOYMENT_LED in the configuration.

### The trim wheel
The trim wheel overrides the default values used in X-Plane to better simulate a manual trim wheel. The two parameters that can be set are TRIM_INCREMENT and TRIM_BOOST. The value of the trim is any value between -1 and 1, so the trim increment specifies how much one "click" of the wheel will change the value of the trim.

The trim boost is a value that is applied to the trim increment if the wheel is turned quickly. So if there are many "clicks" in short succession, the trim increment will be multiplied by the trim boost value.

Default values for both TRIM_INCREMENT and TRIM_BOOST come from `preferences.cfg` (0.005 and 6 respectively) and can be overridden per-aircraft:

```
TRIM_INCREMENT=0.005
TRIM_BOOST=6
```

### Auto view
Bravo++ can move the X-Plane 3-D view to the panel area you are working on and return to a home view after a short idle period. Assign a view command per mode, with an optional per-selection override:

```
RADIO_VIEW = "sim/view/quick_look_2"       # whole mode: pedestal radios
SYS_3_VIEW = "sim/view/quick_look_8"
SYS_3_ALT_VIEW = "sim/view/quick_look_9"   # per-selection override: IRS

VIEW_RETURN = "sim/view/quick_look_4"      # home view to return to
VIEW_SWITCH_DELAY = 1.0                    # selector-change debounce (seconds)
VIEW_RETURN_DELAY = 4.0                    # idle time before returning (seconds)
VIEW_BUTTON_ACTIVITY = "on"                # "on"/"off"; default "off"
```

Auto-view enables as soon as at least one ```<MODE>_VIEW``` or ```<MODE>_<SEL>_VIEW``` key exists; the per-selection keys refine the mode-level view. Set ```VIEW_RETURN``` as well - without it the view jumps out but never returns. ```VIEW_RETURN``` is either ```"restore"``` (the exact pre-jump head pose; it fights head tracking such as TrackIR) or any X-Plane view command - prefer a quick-look command. The script's startup log line reports the active settings. While a view is showing, a head-pose watchdog (head position and orientation) watches for manually changed views: the pending return is cancelled instead of re-firing the return command, which would toggle X-Plane back to the panel view (re-firing the same quick-look command while already on that view alternates to the previous view).

View triggers:

- MODE SELECT held + knob cycling: no view movement while cycling through modes; one jump to the final mode's view when the button is released.
- Knob turn (when the knob is assigned to something): instant jump.
- 3-way switch buttons (^^/vv pairs): instant jump.
- 5-position selector change: debounced jump after ```VIEW_SWITCH_DELAY``` seconds of settling.
- All other buttons: never move the view - unless ```VIEW_BUTTON_ACTIVITY``` is ```"on"```, in which case any button press acts like knob activity: instant jump to the current mode/selection's view when idle, and a refresh of the return timer while a view is showing.

A mode or selection whose view equals ```VIEW_RETURN``` jumps straight back to the home view and stays put when already there (re-firing the same quick-look command would toggle the view away, so repeats are suppressed). Any activity that would have caused a jump refreshes the ```VIEW_RETURN_DELAY``` timer.

View commands are the X-Plane quick-look slots ```sim/view/quick_look_0``` through ```sim/view/quick_look_19```. Slots 0-9 are memorized in-game with CTRL+Numpad0-9 and stored per aircraft; slots 10-19 have no stock shortcut - bind ```quick_look_N``` (recall) and ```quick_look_N_mem``` (memorize) manually under Settings > Keyboard if you need them.

# Troubleshooting
If the Bravo++ window does not appear or the window has no buttons or the selector values don't change when toggling/scrolling, do the following:

- Open the log.txt file under the X-Plane directory and search for "BRAVO++ ERROR"
- If no Bravo++ error is found, look for other possible issues in the log.txt file
- If all else fails, send me a PM on the X-Plane forum or [create an issue on GitHub](https://github.com/balatone/Bravo_multi_mode/issues) with the log.txt and config file if you are not using one of the examples, and I will do my best to help out.

The most common issues are:

- The Honeycomb Bravo wasn't found; is it plugged in?
- The configuration validation failed; the log lists the invalid or missing configuration keys (for example a misspelled mode, selector or button name).
- The name is invalid; i.e. you have used the wrong combination of ```mode name``` + ```selector name``` + ```button name```.
- The dataref doesn't exist. You will usually see this in the log.

# Known bugs
I am aware of some minor annoying bugs:

- The button for switching the com frequency doesn't work all the time. You just have to be persistent and press it multiple times. This doesn't happen with the nav frequency, so I am not sure why it's an issue with the com frequency.

  This bug is mitigated for the G1000 and GNS equipped aircraft in the supplied configurations. The default X-Plane com frequency swap commands (```sim/GPS/g1000n1_com_ff```, ```sim/GPS/g1000n3_com_ff```, ```sim/GPS/g430n1_com_ff``` and ```sim/GPS/g430n2_com_ff```) are replaced with custom commands defined in ```custom/G1000_COM_STDBY.lua``` (```FlyWithLua/Bravo++/G1000/toggle_n1_com12_stdby_freq``` and ```toggle_n3_com12_stdby_freq```) and ```custom/GNS_COM_STDBY.lua``` (```FlyWithLua/Bravo++/GNS/toggle_gns_n1_com_stdby_freq``` and ```toggle_gns_n2_com_stdby_freq```). Instead of relying on the flight model's own swap command, these handlers swap the active and standby frequencies by writing the frequency datarefs (```sim/cockpit2/radios/actuators/comN_frequency_hz_833``` and ```comN_standby_frequency_hz_833```) directly, so the swap always goes through. The G1000 version additionally tracks which COM (1 or 2) is active on each display with a persistent state dataref (```FlyWithLua/Bravo++/G1000_COM_STATE```, saved to disk so it survives a script reload), which lets the swap target the radio that is actually in use; the COM1/COM2 selection toggle itself still fires the default ```sim/GPS/g1000nN_com12``` command, wrapped with this state tracking. Aircraft that do not use these custom scripts still rely on the default commands and can still see the intermittent behavior.
