-- Laptop (Intel Arc) Hyprland config

local hypr_dir = os.getenv("HOME") .. "/.config/hypr"
package.path = package.path .. ";" .. hypr_dir .. "/?.lua"
require("common")


----------------
---- MONITORS --
----------------

-- Dock monitors: same physical screens and layout as desktop.lua, matched by
-- desc: (the dock's DP-N port names shift between docks/ports/power cycles).
local MSI    = "desc:Microstep MAG322CQRV DA4A019430451"
local BENQ_L = "desc:BNQ BenQ RL2455 V3D00100SL0"
local BENQ_R = "desc:BNQ BenQ G2420HD 84B01343SL0"

hl.monitor({ output = MSI,    mode = "2560x1440@144", position = "0x1",       scale = 1 })  -- center/main
hl.monitor({ output = BENQ_L, mode = "1920x1080@60",  position = "-1920x181", scale = 1 })  -- left
hl.monitor({ output = BENQ_R, mode = "1920x1080@60",  position = "2560x181",  scale = 1 })  -- right
hl.monitor({ output = "",     mode = "preferred",     position = "auto",      scale = 1 })  -- any other external

-- Built-in panel (eDP-1), depends on lid + dock:
--   lid closed + docked  -> disabled (laptop stays awake: logind's
--                           HandleLidSwitchDocked defaults to "ignore")
--   lid open   + docked  -> 4th monitor, centered below the MSI
--   not docked           -> always on, alone (never leave zero outputs;
--                           undocked lid-close suspends via logind anyway)
local INTERNAL = "eDP-1"

local function lid_is_closed()
    local f = io.open("/proc/acpi/button/lid/LID0/state")
    if not f then return false end
    local s = f:read("*a")
    f:close()
    return s:find("closed") ~= nil
end

local function is_docked()
    for _, m in ipairs(hl.get_monitors({ all = true })) do
        if m.name ~= INTERNAL then return true end
    end
    return false
end

local function apply_internal(lid_closed)
    if lid_closed == nil then lid_closed = lid_is_closed() end
    if not is_docked() then
        hl.monitor({ output = INTERNAL, mode = "1920x1200@120", position = "0x1",     scale = 1 })
    elseif lid_closed then
        hl.monitor({ output = INTERNAL, disabled = true })
    else
        hl.monitor({ output = INTERNAL, mode = "1920x1200@120", position = "320x1441", scale = 1 })
    end
end

apply_internal()

-- Lid events pass the state explicitly instead of re-reading /proc, so
-- there's no race with ACPI. Dock plug/unplug is covered by hypr-monitor-watch
-- (reloads the config on monitoradded/monitorremoved -> apply_internal above).
hl.bind("switch:on:Lid Switch",  function() apply_internal(true)  end, { locked = true })
hl.bind("switch:off:Lid Switch", function() apply_internal(false) end, { locked = true })


---------------------------------
---- WORKSPACE-TO-MONITOR PINS --
---------------------------------

-- Same as desktop.lua (see the comments there). Ignored while undocked.
hl.workspace_rule({ workspace = "1", monitor = MSI,    default = true })  -- middle
hl.workspace_rule({ workspace = "2", monitor = BENQ_L, default = true })  -- left
hl.workspace_rule({ workspace = "3", monitor = BENQ_R, default = true })  -- right


-------------------------------------
---- LAPTOP-ONLY KEYS (brightness) --
-------------------------------------

hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("dms ipc call brightness increment 5 \"\""), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("dms ipc call brightness decrement 5 \"\""), { locked = true, repeating = true })


-------------------------
---- AUTOSTART (laptop) --
-------------------------

hl.on("hyprland.start", function()
    hl.exec_cmd(wait_for_tray("mullvad-vpn"), { workspace = "special silent" })

    -- Outputs may not exist yet when the config is first parsed at boot,
    -- so re-evaluate the internal panel once they do.
    apply_internal()

    -- Same as desktop.lua: force each docked monitor onto its workspace,
    -- ending on 1 (MSI) so focus lands there.
    if is_docked() then
        hl.dispatch(hl.dsp.focus({ workspace = 2 }))
        hl.dispatch(hl.dsp.focus({ workspace = 3 }))
        hl.dispatch(hl.dsp.focus({ workspace = 1 }))
    end
end)
