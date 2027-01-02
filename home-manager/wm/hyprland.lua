-- Hyprland config (Lua). Hyprland 0.57 dropped hyprland.conf support, so
-- home-manager writes this file into ~/.config/hypr/hyprland.lua via
-- wayland.windowManager.hyprland.extraConfig (see ./hyprland.nix).
-- API reference: https://wiki.hypr.land/configuring/
--
-- `host` (kb_layout, super_leader) is defined above this file by home-manager
-- from wayland.windowManager.hyprland.settings.host in ./hyprland.nix.

local mod = "SUPER"

-- Shared by general settings and the bottom-aligned window rule below
local gaps_out    = 3
local border_size = 1

local function key(...)
    return table.concat({ ... }, " + ")
end

-- Spotify and Discord slide out from behind the wallpaper (hyprbehind plugin, loaded by ./hyprland.nix).
-- Without the plugin (a host leaves it out, or it was built for another Hyprland than the running one)
-- `behind` is nil and each app is on a special workspace named after its key here.
-- position, width and height (parts of the screen) are the plugin's; command starts an app that has no window.
local behind = hl.plugin.behind
local drawers = {
    spotify = { class = "Spotify", command = "spotify", position = "bottom", width = 1, height = 0.5 },
    discord = { class = "com.discord.libdiscord", command = "discord-phoenix", position = "right", width = 0.4 },
}
local function drawer_name(w) -- "spotify" / "discord" when w slides out from behind the wallpaper, else nil
    for name, d in pairs(behind and drawers or {}) do
        if d.class == w.class then return name end
    end
end
local function toggle_drawer(name)
    if not behind then
        hl.dispatch(hl.dsp.workspace.toggle_special(name))
        return
    end
    local d = drawers[name]
    local m, w = hl.get_active_monitor(), hl.get_windows({ class = d.class })[1]
    -- Tiled: it was open before the plugin was loaded, or mod + SHIFT + F tiled it. The plugin needs it floating.
    if w and not w.floating then hl.dispatch(hl.dsp.window.float({ action = "enable", window = w })) end
    hyprbehind_profile(d.class) -- global set by behind.setup(), toggles the window
    -- The plugin fits only the height to the monitor the window is shown on. Without this, a window placed
    -- on another monitor (or before a resolution change) keeps its old width and x, even off the screen.
    if not (m and w and w.monitor == m) then return end
    local mw = (m.transform % 2 == 1 and m.height or m.width) / m.scale
    local width = math.floor(mw * d.width + 0.5)
    local x = m.x + math.floor((mw - width) * (d.position == "right" and 1 or 0.5) + 0.5)
    if w.size.x ~= width then
        hl.dispatch(hl.dsp.window.resize({ x = width - w.size.x, y = 0, relative = true, window = w }))
    end
    if w.at.x ~= x then
        hl.dispatch(hl.dsp.window.move({ x = x - w.at.x, y = 0, relative = true, window = w }))
    end
end

-- Run several dispatchers from a single bind, so the old "cyclenext" +
-- "alterzorder" pair on the same key runs in a fixed order.
local function chain(...)
    local dispatchers = { ... }
    return function()
        for _, d in ipairs(dispatchers) do
            hl.dispatch(d)
        end
    end
end

-- Super press state for the tap / long-press binds near the end (see there).
local super_down, super_used, super_list, super_held = false, false, false, false
local function qs(call) hl.dispatch(hl.dsp.exec_cmd("qs ipc call " .. call)) end
local function super_use()
    if super_down and not super_used then
        super_used = true
        if super_list then super_list = false; qs("keyhelp close") end
    end
end
hl.on("input.keyboard.key", function(keycode, _, state)
    if keycode == 133 or keycode == 134 then -- XKB Super_L / Super_R
        if state == 1 then super_down, super_used, super_list, super_held = true, false, false, false
        elseif state == 0 then
            -- Hyprland skips the release bind after a chord: close the list here too.
            if super_list then super_list = false; qs("keyhelp close") end
            super_down = false
        end
    elseif state == 1 then
        super_use()
    end
end)

-- A floating window that changes monitor (send, drag, workspace move, unplug) is shrunk to the new
-- monitor if it is larger, and moved fully inside. Hyprland has no option for the size
-- (misc.float_force_onscreen only moves). Smaller windows keep their size; nothing grows back.
local mouse_down = false -- a button that may be dragging; set by the mouse binds below
local to_fit = {}        -- address -> window, waiting for the drag or fullscreen to end
local function fit_windows()
    if mouse_down then return end -- resizing mid-drag would pull the window from under the cursor
    for addr, w in pairs(to_fit) do
        local m = w.monitor
        if not (m and w.floating) then
            to_fit[addr] = nil -- closed or tiled meanwhile
        elseif w.fullscreen == 0 then
            to_fit[addr] = nil
            local mw, mh = m.width / m.scale, m.height / m.scale -- width / height are unrotated pixels
            if m.transform % 2 == 1 then mw, mh = mh, mw end
            local r, inset = m.reserved, gaps_out + border_size
            local x0, y0 = m.x + r.left + inset, m.y + r.top + inset
            local x1, y1 = m.x + mw - r.right - inset, m.y + mh - r.bottom - inset
            local width  = math.floor(math.min(w.size.x, x1 - x0))
            local height = math.floor(math.min(w.size.y, y1 - y0))
            local x = math.floor(math.max(x0, math.min(w.at.x, x1 - width)))
            local y = math.floor(math.max(y0, math.min(w.at.y, y1 - height)))
            if width ~= w.size.x or height ~= w.size.y then
                hl.dispatch(hl.dsp.window.resize({ x = width, y = height, window = w }))
            end
            if x ~= w.at.x or y ~= w.at.y then
                hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = w }))
            end
        end
    end
end
-- The events fire before Hyprland has placed the window, hence the timer.
local function fit_soon() hl.timer(fit_windows, { timeout = 1, type = "oneshot" }) end
hl.on("window.move_to_workspace", function(w, ws)
    if drawer_name(w) then return end -- toggle_drawer places it, without the gap
    -- A send still has the old monitor here; a drag already has the new one.
    if mouse_down or w.monitor ~= ws.monitor then
        to_fit[w.address] = w
        fit_soon()
    end
end)
hl.on("workspace.move_to_monitor", function(ws)
    for _, w in ipairs(hl.get_workspace_windows(ws)) do to_fit[w.address] = w end
    fit_soon()
end)
hl.on("window.fullscreen", function() if next(to_fit) then fit_soon() end end)

------------------
---- MONITORS ----
------------------

-- The eDP-1 scale is per host: hl.monitor(...) is generated from settings.monitor in ./hyprland.nix.

---------------------
---- LOOK & FEEL ----
---------------------

hl.config({
    input = {
        kb_layout    = host.kb_layout,
        follow_mouse = 1,
        touchpad = {
            natural_scroll       = true,
            clickfinger_behavior = true,
        },
        sensitivity = 0, -- -1.0 - 1.0, 0 means no modification.
    },

    general = {
        gaps_in     = 3,
        gaps_out    = gaps_out,
        border_size = border_size,
        col = {
            active_border = "rgba(999999ff)",
        },
        layout = "dwindle",
        -- layout = "scrolling",
    },

    decoration = {
        rounding     = 4,
        blur         = { size = 6 },
        shadow       = { enabled = false },
        dim_inactive = true,
        dim_strength = 0.05,
    },

    misc = {
        focus_on_activate        = true,
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
    },
})

hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 8, bezier = "default", style = "slidefadevert" })

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("fcitx5 -d -r")
    hl.exec_cmd("fcitx5-remote -r")
    hl.exec_cmd("discord-phoenix --silent")
    hl.exec_cmd("spotify")
    hl.exec_cmd("tailscale systray")
    -- irori shell (replaces DMS) is irori.service and clipboard history the cliphist user service,
    -- both from nixos/shared/hyprland-irori.nix (a switch restarts irori when it changes)
    hl.exec_cmd("awww-daemon") -- wallpaper picker backend (swww was renamed awww)
end)

-- Blur behind the irori bar islands (WlrLayershell.namespace "qs-bar" in the QML).
hl.layer_rule({ match = { namespace = "qs-bar" }, blur = true, ignore_alpha = 0.1 })

---------------------
---- KEYBINDINGS ----
---------------------

hl.bind(key(mod, "SHIFT", "Q"), hl.dsp.window.close(), { description = "Windows: Close" })
hl.bind(key(mod, "M"), hl.dsp.exit(), { description = "Windows: Exit Hyprland" })
-- Toggle floating for the whole workspace: if the active window floats, tile all; otherwise float all, stacked at the center
hl.bind(key(mod, "SHIFT", "F"), function()
    local active = hl.get_active_window()
    if not (active and active.workspace) then return end
    local to_float = not active.floating
    for _, w in ipairs(hl.get_workspace_windows(active.workspace)) do
        if w.floating ~= to_float then
            hl.dispatch(hl.dsp.window.float({ action = to_float and "enable" or "disable", window = w }))
            if to_float then hl.dispatch(hl.dsp.window.center({ window = w })) end
        end
    end
end, { description = "Windows: Toggle floating for all windows in workspace" })
hl.bind(key(mod, "F"), hl.dsp.window.fullscreen(), { description = "Windows: Fullscreen" })
hl.bind(key(mod, "P"), hl.dsp.window.pin(), { description = "Windows: Pin" })
hl.bind(key(mod, "return"), hl.dsp.exec_cmd("wezterm"), { description = "Apps: Terminal (WezTerm)" })
hl.bind(key(mod, "E"), hl.dsp.exec_cmd("nemo"), { description = "Apps: Files (Nemo)" }) -- installed by nixos/shared/nemo.nix

-- Move focus / windows with mod + arrows or hjkl
local directions = {
    { arrow = "left",  vim = "H", dir = "left" },
    { arrow = "right", vim = "L", dir = "right" },
    { arrow = "up",    vim = "K", dir = "up" },
    { arrow = "down",  vim = "J", dir = "down" },
}
for _, d in ipairs(directions) do
    hl.bind(key(mod, d.arrow), hl.dsp.focus({ direction = d.dir }), { description = "Focus & move: Focus window" })
    hl.bind(key(mod, d.vim), hl.dsp.focus({ direction = d.dir }), { description = "Focus & move: Focus window" })
    hl.bind(key(mod, "SHIFT", d.vim), hl.dsp.window.move({ direction = d.dir }), { description = "Focus & move: Move window" })
end

-- Switch workspaces with mod + [0-9], move the active window with mod + SHIFT + [0-9]
for i = 1, 10 do
    local k = tostring(i % 10) -- 10 maps to key 0
    hl.bind(key(mod, k), hl.dsp.focus({ workspace = i }), { description = "Workspaces: Go to workspace 1–10" })
    hl.bind(key(mod, "SHIFT", k), hl.dsp.window.move({ workspace = i }), { description = "Workspaces: Send window to workspace 1–10" })
end

-- Spotify / Discord
hl.bind(key(mod, "CTRL", "S"), function() toggle_drawer("spotify") end, { description = "Workspaces: Spotify" })
hl.bind(key(mod, "CTRL", "D"), function() toggle_drawer("discord") end, { description = "Workspaces: Discord" })

-- Take the active window to the first empty workspace (focus follows it)
hl.bind(key(mod, "SHIFT", "N"), hl.dsp.window.move({ workspace = "empty" }), { description = "Workspaces: Send window to an empty workspace" })

-- Close the special workspace shown on the focused monitor, if any. hl.get_active_workspace()
-- stays on the underlying regular workspace while a special one is open, so ask for it explicitly.
local function close_special()
    local ws = hl.get_active_special_workspace()
    if not ws then return false end
    local name = ws.name:gsub("^special:", "")
    hl.dispatch(hl.dsp.workspace.toggle_special(name))
    return true
end

-- mod + scroll walks existing workspaces with e+1/e-1, but before wrapping around it stops once on
-- an empty workspace beyond the last one. From there the normal e+1/e-1 wrap continues the cycle, so
-- the forward order is e.g. 1 -> 5 -> 6 (empty) -> 1 and backward 1 -> 6 (empty) -> 5.
local function scroll_workspace(dir) -- dir: 1 = next (e+1), -1 = previous (e-1)
    super_use()
    if close_special() then return end -- leave the special workspace instead of scrolling underneath
    local cur = hl.get_active_workspace()
    if not cur then
        hl.dispatch(hl.dsp.focus({ workspace = dir > 0 and "e+1" or "e-1" }))
        return
    end
    local ids, max_id, max_window_id, stop = {}, 0, 0, nil
    for _, ws in ipairs(hl.get_workspaces()) do
        if not ws.special and ws.id and ws.id > 0 then
            max_id = math.max(max_id, ws.id)
            if ws.monitor and cur.monitor and ws.monitor.id == cur.monitor.id then
                ids[#ids + 1] = ws.id
                if ws.windows > 0 then max_window_id = math.max(max_window_id, ws.id) end
            end
        end
    end
    for _, ws in ipairs(hl.get_workspaces()) do
        if not ws.special and ws.windows == 0 and ws.id and ws.id > max_window_id
            and ws.monitor and cur.monitor and ws.monitor.id == cur.monitor.id then
            stop = stop and math.min(stop, ws.id) or ws.id -- reuse a leftover empty stop
        end
    end
    local has_next = false
    for _, id in ipairs(ids) do
        if (dir > 0 and id > cur.id) or (dir < 0 and id < cur.id) then has_next = true end
    end
    -- At the end of the line: show an empty workspace after the highest one instead of wrapping.
    -- Only from a workspace with windows, so scrolling on the empty stop itself wraps normally.
    if not has_next and #hl.get_workspace_windows(cur) > 0 then
        hl.dispatch(hl.dsp.focus({ workspace = stop or (max_id + 1) }))
    else
        hl.dispatch(hl.dsp.focus({ workspace = dir > 0 and "e+1" or "e-1" }))
    end
end
hl.bind(key(mod, "mouse_down"), function() scroll_workspace(1) end, { description = "Workspaces: Next workspace" })
hl.bind(key(mod, "mouse_up"), function() scroll_workspace(-1) end, { description = "Workspaces: Previous workspace" })

-- Cycle through existing workspaces from the keyboard (wraps around, like the scroll binds above)
for _, c in ipairs({ { "H", "left", "e-1", "Previous" }, { "L", "right", "e+1", "Next" } }) do
    for _, k in ipairs({ c[1], c[2] }) do
        hl.bind(key(mod, "CTRL", k), hl.dsp.focus({ workspace = c[3] }), { description = "Workspaces: " .. c[4] .. " workspace" })
    end
end

-- Media keys
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"))
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"))
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"))
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"))

-- Cycle windows and raise the newly focused one
local raise = hl.dsp.window.alter_zorder({ mode = "top" })
hl.bind(key(mod, "TAB"), chain(hl.dsp.window.cycle_next(), raise), { description = "Windows: Next window" })
hl.bind(key(mod, "SHIFT", "TAB"), chain(hl.dsp.window.cycle_next({ next = false }), raise), { description = "Windows: Previous window" })

-- Alt+Tab: irori's switcher over every workspace (it gets `alttab <verb>` events). The submap takes the
-- other keys while Alt is held; releasing Alt switches.
-- mod + CTRL + scroll drives the same switcher; it stays open until Ctrl or Super is released.
local tabbing, scroll_switching = false, false
local function alttab(verb) hl.dispatch(hl.dsp.event("alttab " .. verb)) end
local function tab_end(verb)
    if not tabbing then return end
    tabbing, scroll_switching = false, false
    hl.dispatch(hl.dsp.submap("reset"))
    alttab(verb)
end
local function tab_step(verb)
    if not tabbing then
        tabbing = true
        hl.dispatch(hl.dsp.submap("alttab"))
    end
    alttab(verb)
end
-- No submap for scrolling: the global mod + CTRL + scroll binds must stay active while the switcher is open.
local function scroll_step(verb)
    if not tabbing then
        tabbing, scroll_switching = true, true
    end
    alttab(verb)
end
local function tab_binds()
    hl.bind("ALT + TAB", function() tab_step("next") end, { description = "Windows: Switch window" })
    hl.bind("ALT + SHIFT + TAB", function() tab_step("prev") end, { description = "Windows: Switch window" })
end
tab_binds()
-- Cycle every window of every workspace with mod + CTRL + scroll
hl.bind(key(mod, "CTRL", "mouse_down"), function() super_use(); scroll_step("next") end, { description = "Windows: Next window (all workspaces)" })
hl.bind(key(mod, "CTRL", "mouse_up"), function() super_use(); scroll_step("prev") end, { description = "Windows: Previous window (all workspaces)" })
hl.define_submap("alttab", function()
    tab_binds()
    hl.bind("ALT + right", function() alttab("next") end)
    hl.bind("ALT + left", function() alttab("prev") end)
    hl.bind("ALT + Q", function() alttab("close") end)
    hl.bind("ALT + Escape", function() tab_end("cancel") end)
end)
hl.on("input.keyboard.key", function(keycode, _, state)
    if state == 0 and (keycode == 64 or keycode == 108) then tab_end("commit") end -- XKB Alt_L / Alt_R
end)
hl.on("input.keyboard.key", function(keycode, _, state)
    if state == 0 and scroll_switching and (keycode == 37 or keycode == 105 or keycode == 133 or keycode == 134) then
        tab_end("commit") -- XKB Ctrl_L / Ctrl_R / Super_L / Super_R
    end
end)

-- irori Quickshell shell: clipboard history, screenshot / record
hl.bind(key(mod, "V"), hl.dsp.exec_cmd("qs ipc call clipboard toggle"), { description = "irori: Clipboard history" })
hl.bind("Print", hl.dsp.exec_cmd("qs ipc call capture toggle"))
hl.bind(key(mod, "SHIFT", "S"), hl.dsp.exec_cmd("qs ipc call capture screenshot region"), { description = "irori: Region screenshot" })
-- irori-agent (AI chat panel, plugin id "ai"). Hyprland takes Super+Space before fcitx5, whose
-- default group switch (EnumerateGroupForwardKeys) is the same key; there is only one group.
hl.bind(key(mod, "SPACE"), hl.dsp.exec_cmd("qs ipc call plugins toggle ai/Chat"), { description = "irori: AI chat" })
-- Display key (Fn): Extend / Mirror / External only / Built-in only, applied 1 s after the last press.
-- Some ThinkPads send Super+P for it instead (check with wev); mod+P stays pin here.
hl.bind("XF86Display", hl.dsp.exec_cmd("qs ipc call display cycle"))

-- SUPER tap (release, was bindr): irori's leader on seita-thinkpad, the launcher elsewhere.
-- DMS (way back: see seita-mac-nix.nix) was "dms ipc call spotlight open".
-- SUPER held (long_press: after input.repeat_delay) shows irori's keybind list built from the
-- descriptions above ("Category: text"); irori then ignores the release instead of running the tap.
-- Any other key, mouse button or scroll while Super is down makes the press "used": no list (an open
-- one closes) and no tap on release. Mouse buttons are seen only through the Super + mouse binds below.
hl.bind(key(mod, "SUPER_L"), function()
    if not super_used then super_list, super_held = true, true; qs("keyhelp open") end
end, { long_press = true })
hl.bind(key(mod, "SUPER_L"), function()
    local tap = host.super_leader and "leader" or "launcher"
    qs("keyhelp release " .. ((super_used or super_held) and '""' or tap))
end, { release = true })

-- Move/resize windows with mod + LMB/RMB and dragging (was bindm)
hl.bind(key(mod, "mouse:272"), hl.dsp.window.drag(), { mouse = true, description = "Windows: Move with the mouse" })
hl.bind(key(mod, "mouse:273"), hl.dsp.window.resize(), { mouse = true, description = "Windows: Resize with the mouse" })
-- Mark a Super press as used on any mouse button (non_consuming: the drag / resize binds still run).
for _, b in ipairs({ "mouse:272", "mouse:273", "mouse:274" }) do
    hl.bind(key(mod, b), function()
        mouse_down = b ~= "mouse:274" -- only LMB / RMB have the release bind below that clears it
        super_use()
    end, { non_consuming = true, description = "-" })
end

-- LMB + RMB held together (no modifier) also moves the window, or resizes it from a corner. Hyprland has no two-button bind,
-- so each button is tracked here. The first press reaches the app, the second is consumed; the app
-- is sent a release of the first, because the drag swallows the real one if that button goes up first.
-- On the second button's release Hyprland re-runs its press function (the drag / resize release callback),
-- before the release bind clears the state again.
local held = {}
-- The corner zone is 10% of the window's width by 10% of its height; resize grabs the nearest corner.
local function in_corner()
    local c, w = hl.get_cursor_pos(), hl.get_active_window()
    if not (c and w) then return false end
    local function near(v, from, len) return math.min(v - from, from + len - v) <= len * 0.1 end
    return near(c.x, w.at.x, w.size.x) and near(c.y, w.at.y, w.size.y)
end
for b, other in pairs({ ["mouse:272"] = "mouse:273", ["mouse:273"] = "mouse:272" }) do
    hl.bind(b, function()
        held[b], mouse_down = true, true
        if not held[other] then return { pass_event = true } end
        hl.dispatch(hl.dsp.send_key_state({ mods = "", key = other, state = "up" }))
        hl.dispatch(in_corner() and hl.dsp.window.resize() or hl.dsp.window.drag())
    end, { description = "Windows: Move (corner: resize) with both mouse buttons" })
    hl.bind(b, function() held[b], mouse_down = false, false; fit_windows() end,
        { release = true, non_consuming = true, ignore_mods = true, locked = true, transparent = true, description = "-" })
end

-- Repeating brightness / volume keys (was binde)
local function rep(k, cmd)
    hl.bind(k, hl.dsp.exec_cmd(cmd), { repeating = true })
end
-- Screen brightness: geometric steps (x1.25 per press) so each press changes brightness by
-- roughly the same amount to the eye: ~1-2% near the bottom, ~20% near the top, 1% floor,
-- 100% ceiling. Works on the raw backlight value, not the linear %, because the % is not
-- what the eye perceives. Hyprland's Lua os.execute cannot read a command's result (status is
-- always nil), so io.popen reads the level and brightnessctl only applies the new one.
local BRIGHT_RATIO = 1.25
local function brightness(up)
    local p = io.popen("brightnessctl -m -c backlight")
    if not p then return end
    local line = p:read("*l")
    p:close()
    local raw, max = (line or ""):match(",backlight,(%d+),%d+%%,(%d+)$")
    raw, max = tonumber(raw), tonumber(max)
    if not raw or not max or max < 2 then return end
    local lo = math.max(1, math.floor(max * 0.01 + 0.5))
    local target = math.floor((up and raw * BRIGHT_RATIO or raw / BRIGHT_RATIO) + 0.5)
    target = math.max(lo, math.min(max, target))
    if target == raw then target = up and math.min(max, raw + 1) or math.max(lo, raw - 1) end
    hl.dispatch(hl.dsp.exec_cmd("brightnessctl -c backlight set " .. target))
end
hl.bind("XF86MonBrightnessDown", function() brightness(false) end, { repeating = true, description = "Brightness: Down" })
hl.bind("XF86MonBrightnessUp", function() brightness(true) end, { repeating = true, description = "Brightness: Up" })
rep("XF86KbdBrightnessDown", "brightnessctl -d smc::kbd_backlight s 10%-")
rep("XF86KbdBrightnessUp", "brightnessctl -d smc::kbd_backlight s 10%+")
rep("XF86AudioRaiseVolume", "wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 1%+")
rep("XF86AudioLowerVolume", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-")

------------------
---- GESTURES ----
------------------

hl.gesture({ fingers = 4, direction = "swipe", action = "move" })
hl.gesture({ fingers = 3, direction = "pinch", action = "fullscreen" })
hl.gesture({ fingers = 4, direction = "pinch", action = "fullscreen" })

-- 3-finger gestures normally switch workspaces horizontally and toggle Spotify / Discord vertically.
-- While a special workspace is open, swap them for a swipe that closes it, so any 3-finger swipe
-- leaves the special workspace first.
local THREE_FINGER_DIRS = { "horizontal", "down", "up" }
local special_gestures = false
local function swipe(fn) -- runs fn at the end of a swipe that went far enough
    local moved = 0
    return {
        start  = function() moved = 0 end,
        update = function(e)
            if e.delta then moved = moved + math.sqrt(e.delta.x * e.delta.x + e.delta.y * e.delta.y) end
        end,
        finish = function(e)
            if not e.cancelled and moved >= 45 then fn() end -- same 30% of 150 as the native special gesture
        end,
    }
end
local function three_finger_normal()
    hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
    for dir, name in pairs({ down = "discord", up = "spotify" }) do
        if behind then
            hl.gesture({ fingers = 3, direction = dir, action = swipe(function() toggle_drawer(name) end) })
        else
            hl.gesture({ fingers = 3, direction = dir, action = "special", workspace_name = name })
        end
    end
end
local function sync_three_finger_gestures()
    local special = hl.get_active_special_workspace() ~= nil
    if special == special_gestures then return end
    special_gestures = special
    for _, dir in ipairs(THREE_FINGER_DIRS) do
        hl.gesture({ fingers = 3, direction = dir, action = "unset" })
    end
    if special then
        for _, dir in ipairs(THREE_FINGER_DIRS) do
            hl.gesture({ fingers = 3, direction = dir, action = swipe(close_special) })
        end
    else
        three_finger_normal()
    end
end
hl.on("workspace.special_active", function() hl.timer(sync_three_finger_gestures, { timeout = 1, type = "oneshot" }) end)
hl.on("monitor.focused", function() hl.timer(sync_three_finger_gestures, { timeout = 1, type = "oneshot" }) end)
three_finger_normal()
sync_three_finger_gestures()

----------------------
---- WINDOW RULES ----
----------------------

-- Float every window by default: 80% of the monitor, horizontally centered, bottom edge at gaps_out+border_size above the screen bottom
hl.window_rule({
    name   = "float-by-default",
    match  = { class = ".*" },
    float  = true,
    size   = "(monitor_w*0.95) (monitor_h*0.95)",
    move   = "((monitor_w-window_w)/2) (monitor_h-window_h-" .. (gaps_out + border_size) .. ")",
})

-- If floating windows are already on the workspace, let new windows pick their own size (an empty size unsets the 80%)
hl.window_rule({
    name  = "own-size-when-floating",
    match = { workspace = "w[f1-99]" },
    size  = "",
})

-- If tiled windows are already on the workspace, open new windows tiled too
hl.window_rule({
    name  = "tile-when-tiled",
    match = { workspace = "w[t1-99]" },
    float = false,
})

-- Picture in picture
hl.window_rule({
    name        = "pip",
    match       = { title = "(Picture\\s+in\\s+picture)" },
    pin         = true,
    size        = "320 180",
    border_size = 0,
    float       = true,
    move        = "(monitor_w-320-8) (monitor_h-180-8)",
})

-- Spotify / Discord: behind the wallpaper (the plugin keeps its hidden windows on special:behind),
-- or on their special workspaces
hl.window_rule({
    name           = "spotify",
    match          = { class = "Spotify" },
    float          = false,
    workspace      = behind and "special:behind silent" or "special:spotify silent",
    border_size    = 0,
    suppress_event = "activate fullscreen fullscreenoutput maximize",
})

hl.window_rule({
    name        = "discord",
    match       = { class = "com.discord.libdiscord" },
    float       = false,
    workspace   = behind and "special:behind silent" or "special:discord silent",
    border_size = 0,
})

if behind then
    -- Last, so that its own rules (float, size, position) win over the ones above
    behind.setup({ programs = { drawers.spotify, drawers.discord } })
    -- Focusing a hidden window (Alt+Tab, tray icon) opens special:behind, where it takes the keyboard but
    -- the plugin doesn't draw it: slide it out instead.
    hl.on("workspace.special_active", function()
        hl.timer(function()
            local ws, w = hl.get_active_special_workspace(), hl.get_active_window()
            if not (ws and w and ws.name == "special:behind") then return end
            close_special()
            local name = drawer_name(w)
            if name then toggle_drawer(name) end
        end, { timeout = 1, type = "oneshot" })
    end)
else
    -- If the plugin was there a moment ago (a switch brought a new Hyprland), take its floating windows back
    for name, d in pairs(drawers) do
        for _, w in ipairs(hl.get_windows({ class = d.class })) do
            if w.workspace and w.workspace.name ~= "special:" .. name and w.floating then
                hl.dispatch(hl.dsp.window.float({ action = "disable", window = w }))
                hl.dispatch(hl.dsp.window.move({ workspace = "special:" .. name, follow = false, window = w }))
            end
        end
    end
end
