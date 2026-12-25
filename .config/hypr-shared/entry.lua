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
-- Where the modules that live next to this file are.
--
-- Hyprland doesn't open this file: it opens ~/.config/hypr/hyprland.lua, a
-- symlink to it. Lua reports the path a chunk was opened BY, not where the file
-- really is, so the directory taken straight from it is ~/.config/hypr — which
-- holds the rig's symlinks and none of ours. Follow the link, and fall back to
-- the install path if this lua has no io.popen to follow it with. Each candidate
-- is confirmed by the first module we load out of it, so a wrong guess is never
-- used.
local function shared_dir()
    local src = debug.getinfo(1, "S").source:match("^@(.*)$") or ""
    local tried = {}

    local function add(path)
        local dir = path and path:match("^(.*)/[^/]+$")
        if dir and dir ~= "" then tried[#tried + 1] = dir end
    end

    add(src)                                        -- opened by its real path
    if io.popen and src ~= "" then                  -- opened through the symlink
        local pipe = io.popen("readlink -f -- '" .. src:gsub("'", "'\\''") .. "' 2>/dev/null")
        if pipe then
            local real = pipe:read("*l")
            pipe:close()
            add(real)
        end
    end
    add(CONFIG .. "/hypr-shared/entry.lua")         -- where install puts it

    for _, dir in ipairs(tried) do
        local probe = io.open(dir .. "/rigbinds.lua", "r")
        if probe then
            probe:close()
            return dir
        end
    end
    return tried[1] or "."
end

local HERE = shared_dir()
local BIN = CONFIG .. "/hypr-shared/bin/"

-- Rigger's own notes about what went wrong. Written before anything else can
-- fail, because the whole point below is that nothing here is allowed to take the
-- session down silently.
-- Shell quoting for every string that reaches a shell from here. Lua's %q is
-- not it: it escapes for Lua, and inside the double quotes it produces the
-- shell still runs $(…) and backticks, so an error that quoted a folder named
-- `$(…)` would have run it.
local function sh_quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function record(file, text)
    os.execute("mkdir -p " .. sh_quote(STATE))
    local f = io.open(STATE .. "/" .. file, "w")
    if not f then return end
    f:write(tostring(text), "\n")
    f:close()
end

-- Every load starts clean: last-error says what went wrong at THIS load, and a
-- load that goes well leaves none. os.remove returns nil on a missing file, it
-- does not raise.
os.remove(STATE .. "/last-error")

local function notify(title, body)
    local exec = rawget(_G, "__rigger_raw_exec") or hl.exec_cmd
    exec("notify-send -u critical " .. sh_quote(title) .. " " .. sh_quote(body or ""))
end

-- Load one of the modules that live next to this file.
--
-- In pcall, always. A config that fails at the top level doesn't leave you with a
-- broken rig — it leaves you with no config at all: Hyprland falls back to its own
-- defaults, and the desktop comes up with none of your keys and none of your
-- shell. That happened once, on 2026-09-12, and nothing in here is worth that.
local function load_shared(name)
    local ok, err = pcall(dofile, HERE .. "/" .. name)
    if not ok then
        record("last-error", name .. ": " .. tostring(err))
        notify("rigger: " .. name .. " failed to load", tostring(err))
    end
    return ok
end

-- ── 1. the bind ownership registry ─────────────────────────────────────────
if not load_shared("rigbinds.lua") then
    -- Without the registry nothing knows which rig a bind belongs to, which costs
    -- the keybinds reference its owner column — and nothing else. Everything below
    -- keeps working on a stand-in.
    __rig = {
        begin = function() end,
        own = function(_, fn) return pcall(fn) end,
        drop = function() end,
        drop_shared = function() end,
        reset_modules = function() end,
        count = function() return 0 end,
        owner_of = function() end,
        -- The stand-in is the CONTRACT for "there is no registry", so it carries
        -- every function a consumer calls, not just the ones in use today: a
        -- missing one is a nil call at config load, which is the one failure this
        -- whole fallback exists to prevent.
        remaps = function() return {} end,
        remap_error = function() end,
    }
end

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
__rigger_raw_exec = raw_exec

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

-- hl.env is passed through, and remembered: `rigger daemons` starts the rig's
-- commands from a process that, on a hot switch, predates the config re-read,
-- so the variables have to travel with the autostart list. end-4 starts its
-- shell as `qs -c $qsConfig` after hl.env("qsConfig", "ii").
__rigger.env = {}
local raw_env = hl.env
if raw_env then
    hl.env = function(name, value, ...)
        __rigger.env[#__rigger.env + 1] = tostring(name) .. "=" .. tostring(value)
        return raw_env(name, value, ...)
    end
end

-- The lists `rigger daemons` reads, both or neither, and each whole: written
-- beside the old files and renamed over them. On a full disk the old ones stay,
-- so a login starts what the same rig asked for last time. A full disk shows up
-- at close, so that is checked too.
local function write_lists(lists)
    os.execute("mkdir -p " .. sh_quote(STATE))
    local failed
    for _, list in ipairs(lists) do
        local f, why = io.open(STATE .. "/" .. list[1] .. ".new", "w")
        local ok = f ~= nil
        if f then
            local wrote, werr = f:write(table.concat(list[2], "\0"))
            local closed, cerr = f:close()
            ok = wrote and closed
            why = werr or cerr
        end
        if not ok then
            failed = "couldn't write " .. list[1] .. ": " .. tostring(why)
            break
        end
    end
    for _, list in ipairs(lists) do
        local path = STATE .. "/" .. list[1]
        if not failed then
            local moved, why = os.rename(path .. ".new", path)
            if not moved then failed = "couldn't write " .. list[1] .. ": " .. tostring(why) end
        end
        if failed then os.remove(path .. ".new") end
    end
    if failed then record("last-error", failed) end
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
    -- In pcall: this runs at login.
    pcall(write_lists, { { "autostart", __rigger.autostart }, { "env", __rigger.env } })
    return __rigger.autostart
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

    -- A remap table that doesn't parse is refused by the prelude on purpose —
    -- nothing there may cost a bind — and the refusal is deliberately silent. Say
    -- it out loud here: one typo reverts every rule in the file at once, and
    -- without this the only way to find out is to attempt an edit. Guarded because
    -- the installed prelude can be older than this file.
    if __rig.remap_error then
        local broken = __rig.remap_error(active.name)
        if broken then
            record("last-error", active.name .. "'s remap table is broken, so none"
                .. " of its rebinds are in effect: " .. tostring(broken))
            notify("rigger: " .. active.name .. "'s remap table is broken",
                tostring(broken))
        end
    end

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

-- ── machine-local config ───────────────────────────────────────────────────
--
-- What belongs to this machine and not to any rig: monitor modes, positions,
-- VRR. Every rig ships a catch-all `mode = "preferred"` rule, which is right
-- for a rig and wrong for a given desk, so the machine's file is loaded AFTER
-- the rig and its per-output rules win. Optional: no file, nothing happens.
-- In pcall, like the rig: a typo here must not cost rigger's binds below.
do
    local path = CONFIG .. "/hypr-local/hyprland.lua"
    local probe = io.open(path, "r")
    if probe then
        probe:close()
        local ok, err = pcall(dofile, path)
        if not ok then
            record("last-error", err)
            notify("rigger: machine config failed to load", tostring(err))
        end
    end
end

-- ── rigger's own window ────────────────────────────────────────────────────
--
-- The settings window floats, centred, at the size it was laid out for.
-- Without this a tiling layout takes it and it arrives as half the screen.
-- A thin outline of its own, too: Hyprland tells the window it's tiled, so
-- libadwaita drops its outline and shadow, and a rig with border_size 0 leaves
-- a floating window with nothing at its edges. Drawn by Hyprland, not GTK, so
-- it follows the rig's rounded corners instead of being clipped by them.
-- Neutral grey at partial alpha reads on dark and light themes alike.
-- In pcall: a Hyprland that spells window rules differently must not cost the
-- binds below.
pcall(hl.window_rule, {
    match = { class = "dev\\.rigger\\.Settings" },
    float = true, size = "960 680", center = true,
    border_size = 1, border_color = "rgba(8c8c8cb3)",
})

-- ── 4. rigger's own binds, last ────────────────────────────────────────────
--
-- If even this can't be loaded, bind the two surfaces by hand. They are the way
-- out — the switcher and the reference — and they must exist no matter what else
-- went wrong.
if not load_shared("contract-binds.lua") then
    hl.bind("SUPER + SHIFT + D", hl.dsp.exec_cmd(sh_quote(BIN .. "rigger") .. " menu"))
    hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd(sh_quote(BIN .. "rigger") .. " settings"))
end

-- ── the start event ────────────────────────────────────────────────────────
--
-- Exactly one subscription reaches Hyprland — rigger's. The rig's handlers were
-- collected above and are run from here, so their commands go through the same
-- reconciliation as everything else.
raw_on("hyprland.start", function()
    __rigger.collect()
    raw_exec(sh_quote(BIN .. "rigger") .. " login")
end)

__rigger.collecting = false
