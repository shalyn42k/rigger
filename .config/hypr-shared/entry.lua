-- entry.lua — the file Hyprland runs. Everything rigger does at config load
-- starts here.
--
-- ~/.config/hypr/hyprland.lua is a symlink to this file, and the rest of
-- ~/.config/hypr is symlinks into the active rig's own hypr directory. So a rig
-- needs no line of rigger inside it: it is loaded from here, as it is, from
-- wherever it lives.
--
-- The order below is the whole design:
--   1. the bind ownership registry, so every bind has an owner;
--   2. autostart interception, so nothing spawns while the config is being read;
--   3. the active rig's own config;
--   4. rigger's binds LAST — the switcher, the reference and the contract. Last,
--      because a bind set that loads later wins, and because the way back must
--      not depend on the rig: step 3 may fail and step 4 still runs.
--
-- Measured on Hyprland 0.56.2 (probe, 2026-09-12): `hyprctl reload` re-runs this
-- file in a FRESH lua state, rebuilding binds from scratch — nothing stacks and
-- no module cache survives. That's what makes a switch a reload instead of a
-- teardown through bind handles, which used to crash the compositor.
local HOME = os.getenv("HOME") or ""
local CONFIG = os.getenv("XDG_CONFIG_HOME") or (HOME .. "/.config")
local STATE = (os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")) .. "/rigger"
local HERE = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
local BIN = CONFIG .. "/hypr-shared/bin/"

-- ── 1. the bind ownership registry ─────────────────────────────────────────
dofile(HERE .. "/rigbinds.lua")

-- ── 2. autostart interception ──────────────────────────────────────────────
--
-- Two forms, both real: a rig subscribes to hyprland.start, or it just calls
-- hl.exec_cmd at the top level of its config. The second one is why interception
-- can't wait for the start event — a reload re-runs the config, so an
-- un-intercepted exec starts a second copy of the daemon on every switch
-- (measured: one run after the load, two after one reload).
--
-- Nothing is dropped: the commands are collected, and `rigger daemons` decides
-- which of them already run and which have to be started or stopped.
local raw_on, raw_exec = hl.on, hl.exec_cmd

__rigger = {
    autostart = {},   -- commands collected while the config was read
    starters = {},    -- hyprland.start handlers the rig registered
    collecting = true,
}

hl.on = function(event, handler)
    if event == "hyprland.start" then
        __rigger.starters[#__rigger.starters + 1] = handler
        return
    end
    return raw_on(event, handler)
end

hl.exec_cmd = function(cmd, ...)
    if not __rigger.collecting then
        return raw_exec(cmd, ...)
    end
    __rigger.autostart[#__rigger.autostart + 1] = tostring(cmd)
end

-- Run the rig's start handlers with exec still intercepted, write what they asked
-- for, and hand the list back. Called from rigger's own start subscription at
-- login, and through `hyprctl eval` after a reload on a switch.
function __rigger.collect()
    __rigger.collecting = true
    for _, handler in ipairs(__rigger.starters) do
        pcall(handler)
    end
    __rigger.collecting = false

    -- NUL-separated: a command can contain anything, newlines included
    -- (caelestia binds "qs -c caelestia kill; qs -c caelestia -d").
    os.execute("mkdir -p '" .. STATE .. "'")
    local f = io.open(STATE .. "/autostart", "w")
    if f then
        f:write(table.concat(__rigger.autostart, "\0"))
        f:close()
    end
    return __rigger.autostart
end

local function notify(title, body)
    raw_exec(("notify-send -u critical %q %q"):format(title, body or ""))
end

local function record(file, text)
    os.execute("mkdir -p '" .. STATE .. "'")
    local f = io.open(STATE .. "/" .. file, "w")
    if not f then return end
    f:write(tostring(text), "\n")
    f:close()
end

-- ── 3. the active rig ──────────────────────────────────────────────────────
--
-- Three lines written by the switch: the name, the rig's folder, and the hypr
-- directory inside it. Read here rather than scanned, because this runs on every
-- key of the session's startup path.
local function read_active()
    local f = io.open(STATE .. "/active", "r")
    if not f then return nil end
    local name, path, hypr = f:read("l"), f:read("l"), f:read("l")
    f:close()
    if not name or name == "" or not hypr or hypr == "" then return nil end
    return { name = name, path = path, hypr = hypr }
end

local active = read_active()
if active then
    -- The module cache only matters on the `hyprctl eval` path, which shares the
    -- lua state with the config; a reload arrives with a clean one anyway.
    if __rig.reset_modules then __rig.reset_modules() end

    -- Where the rig's own modules are. A rig writes `require("variables")` and
    -- expects it to resolve next to its config, because that's what Hyprland does
    -- when it loads the rig's file directly. It loads OUR file now, so the rig's
    -- directory has to be put on the path here — both by its real location and
    -- through ~/.config/hypr, which is what a rig's own package.path additions are
    -- usually written against.
    package.path = table.concat({
        active.hypr .. "/?.lua",
        active.hypr .. "/?/init.lua",
        CONFIG .. "/hypr/?.lua",
        CONFIG .. "/hypr/?/init.lua",
        package.path,
    }, ";")

    __rig.begin(active.name)
    local ok, err = pcall(dofile, active.hypr .. "/hyprland.lua")
    __rig.begin(nil)

    if not ok then
        -- A rig that fails to load leaves a session with rigger's binds and
        -- nothing else. That's survivable — the switcher still works — but it has
        -- to be visible, not silent.
        record("last-error", err)
        notify("rigger: rig " .. active.name .. " failed to load", tostring(err))
    end
else
    record("last-error", "no active rig selected")
    notify("rigger: no active rig", "declare one in ~/.config/rigger/rigs.conf and pick it with the switcher")
end

-- ── 4. rigger's own binds, last ────────────────────────────────────────────
dofile(HERE .. "/contract-binds.lua")

-- ── the start event ────────────────────────────────────────────────────────
--
-- Exactly one subscription reaches Hyprland — rigger's. The rig's handlers were
-- collected above and are run from here, so their commands go through the same
-- reconciliation as everything else.
raw_on("hyprland.start", function()
    __rigger.collect()
    raw_exec(BIN .. "rigger login")
end)

__rigger.collecting = false
