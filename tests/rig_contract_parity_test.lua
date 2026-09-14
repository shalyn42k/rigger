-- Combo parity between lua rigs.
--
-- The KEYBINDS.md §2 contract: the same combo means the same thing in every rig.
-- While that lived only in someone's head, serpantinum's set drifted 16 combos
-- away from caelestia's, and three of them were TAKEN by a different action
-- (SUPER+E opened nautilus instead of thunar, SUPER+R reloaded the shell instead
-- of opening the editor, SUPER+W toggled the wallpaper instead of the browser).
-- That's worse than a missing key: the key is there but does the wrong thing, and
-- you only find out with your fingers.
--
-- The invariant here is simple: one lua rig's set has to cover the other's,
-- EXCEPT the combos explicitly listed below as unique. That list is where
-- divergence is allowed on purpose. Added a rig-specific feature — write it in
-- here, and the test is green again.
package.path = "../lib/?.lua;./?.lua;" .. package.path
-- own()/begin() now read $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds (bind-time
-- remap) on every call. This file dofiles the DEPLOYED prelude, via $HOME, not
-- this checkout's — so once this branch is installed, a bare run here would read
-- whatever remap table happens to exist on the machine it's running on.
-- XDG_CONFIG_HOME is the only thing sandboxed; rigs.conf is carried in so rigs
-- still resolve by name the way they do outside the sandbox.
require("sandbox_xdg").ensure(true)
local hl_stub = require("hl_stub")
-- The rig's path comes from the registry: rigs live outside the project, and
-- REPO .. "profiles/" would look for them inside it.
local rigs = require("rigs")


local passed, failed = 0, 0
local function it(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("  ok   " .. name)
    else
        failed = failed + 1
        print("  FAIL " .. name .. "\n       " .. tostring(err))
    end
end

local REPO = "../"

-- Combos that are allowed to exist in one rig only: they call a CLI the other rig
-- physically doesn't have.
local RIG_ONLY = {
    caelestia = {
        ["SUPER + O"]              = "caelestia resizer pip",
        ["SUPER + SHIFT + R"]      = "caelestia record",
        ["ALT + SHIFT + R"]        = "caelestia record -s",
        ["SUPER + SHIFT + N"]      = "caelestia scheme (random)",
        ["SUPER + ALT + N"]        = "caelestia scheme (dark/light)",
        ["SUPER + ALT + F12"]      = "caelestia toggle sysmon specials",
        ["CTRL + SHIFT + Escape"]  = "caelestia sysmon special workspace",
    },
    -- Upstream defaults beyond the contract. They contradict nothing: these are
    -- the rig's extra conveniences, not taken contract combos. Listed by name so a
    -- new upstream bind shows up here after a submodule update instead of
    -- dissolving silently.
    serpantinum = {
        ["SUPER + RETURN"]     = "ii: terminal (ours is the contract SUPER+TAB)",
        ["SUPER + SPACE"]      = "ii: launcher (ours is the contract SHIFT+TAB)",
        ["ALT + F4"]           = "ii: close window (ours is the contract SUPER+Q)",
        ["SUPER + Left"]       = "ii: focus with arrows (ours is IJKL)",
        ["SUPER + Right"]      = "ii: focus with arrows",
        ["SUPER + Up"]         = "ii: focus with arrows",
        ["SUPER + Down"]       = "ii: focus with arrows",
        ["SUPER + SHIFT + Left"]  = "ii: move window with arrows",
        ["SUPER + SHIFT + Right"] = "ii: move window with arrows",
        ["SUPER + SHIFT + Up"]    = "ii: move window with arrows",
        ["SUPER + SHIFT + Down"]  = "ii: move window with arrows",
        ["SUPER + CTRL + Left"]   = "ii: resize with arrows (ours is SUPER+ALT+IJKL)",
        ["SUPER + CTRL + Right"]  = "ii: resize with arrows",
        ["SUPER + CTRL + Up"]     = "ii: resize with arrows",
        ["SUPER + CTRL + Down"]   = "ii: resize with arrows",
        ["Print"]              = "ii: screenshot (ours is the contract SUPER+SHIFT+S)",
        ["SHIFT + Print"]      = "ii: screenshot",
        ["SUPER + Print"]      = "ii: screenshot",
        ["SUPER + SHIFT + Print"] = "ii: screenshot",
        ["XF86AudioPlay"]      = "ii: media key",
        ["XF86AudioPause"]     = "ii: media key",
        ["XF86PowerOff"]       = "ii: power button",
    },
}

-- Settings that have to match across rigs. The keyboard layout is as much a
-- contract as the combos: serpantinum's upstream set a single "us", so switching
-- the language simply didn't work in that rig, and the toggle combo differed from
-- caelestia's. It's checked here because it's exactly the same class of
-- divergence, only in input rather than in binds.
local SHARED_SETTINGS = { "kb_layout", "kb_options" }

local function load_rig(rig)
    local hl, live, cfg = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    _G.HOME = os.getenv("HOME")
    _G.is_file_exists = function(path)
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end

    local saved_path = package.path
    local saved_loaded = {}
    for k, v in pairs(package.loaded) do saved_loaded[k] = v end
    package.path = rigs.path(rig) .. "/hypr/?.lua;" ..
                   rigs.path(rig) .. "/hypr/?/init.lua;" .. saved_path

    local ok, err = pcall(dofile, rigs.path(rig) .. "/hypr/hyprland.lua")

    package.path = saved_path
    for k in pairs(package.loaded) do
        if saved_loaded[k] == nil then package.loaded[k] = nil end
    end
    if not ok then error(("rig %s failed to load: %s"):format(rig, tostring(err)), 3) end

    local set = {}
    for _, rec in ipairs(live) do set[rec.keys] = true end
    return set, cfg
end

local function combos_of(rig)
    local set = load_rig(rig)
    return set
end

local function assert_covers(from, to)
    local a, b = combos_of(from), combos_of(to)
    local allowed = RIG_ONLY[from] or {}
    local missing = {}
    for combo in pairs(a) do
        if not b[combo] and not allowed[combo] then
            missing[#missing + 1] = combo
        end
    end
    table.sort(missing)
    if #missing > 0 then
        error(("%d combos exist in %s but not in %s: %s\n       Either add them to %s, or list them in RIG_ONLY with an explanation.")
            :format(#missing, from, to, table.concat(missing, ", "), to), 3)
    end
end

it("rigs agree on the shared input settings", function()
    local _, a = load_rig("caelestia")
    local _, b = load_rig("serpantinum")
    local diff = {}
    for _, key in ipairs(SHARED_SETTINGS) do
        local va = a.input and a.input[key]
        local vb = b.input and b.input[key]
        if va ~= vb then
            diff[#diff + 1] = ("%s: caelestia=%s serpantinum=%s")
                :format(key, tostring(va), tostring(vb))
        end
    end
    if #diff > 0 then
        error("input settings diverged:\n       " .. table.concat(diff, "\n       "), 2)
    end
end)

it("serpantinum covers caelestia's contract combos", function()
    assert_covers("caelestia", "serpantinum")
end)

it("caelestia covers serpantinum's contract combos", function()
    assert_covers("serpantinum", "caelestia")
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
