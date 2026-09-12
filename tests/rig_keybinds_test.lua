-- Loading each rig's REAL bind set under the `hl` stub.
--
-- Spec: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
--
-- The registry unit tests (rigbinds_test.lua) check the mechanics on made-up
-- binds. Here it's the same mechanics on what actually sits in the profiles: the
-- set has to load completely, land in the registry under its owner, and contain no
-- two entries for one combo.
package.path = "../lib/?.lua;./?.lua;" .. package.path
-- own()/begin() now read $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds (bind-time
-- remap) on every call. This file loads the REAL profiles, so rigs.conf has to
-- keep resolving them the same way it does outside the sandbox — only
-- rigger/rigs/<owner>/ itself is isolated, so a remap table on the machine this
-- runs on can't change how many binds land in the registry.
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
local RIGBINDS = REPO .. ".config/hypr-shared/rigbinds.lua"

-- A rig's bind set: the entry point and the directories it resolves require from.
local RIGS = {
    caelestia = {
        entry = "/hypr/hyprland/keybinds.lua",
        paths = { "/hypr/?.lua", "/hypr/?/init.lua" },
    },
    serpantinum = {
        entry = "/hypr/overrides.lua",
        paths = { "/shell/compositors/hyprland/?.lua" },
    },
}

-- Load a rig's set under a fresh stub. Returns (ok, err, live, rig).
local function load_rig(name, spec, owner)
    local hl, live = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    -- Globals a rig's set may expect from its own hyprland.lua.
    _G.HOME = os.getenv("HOME")
    _G.is_file_exists = function(path)
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end

    local saved_path = package.path
    local prefixes = {}
    for _, p in ipairs(spec.paths) do prefixes[#prefixes + 1] = rigs.path(name) .. p end
    package.path = table.concat(prefixes, ";") .. ";" .. saved_path

    dofile(RIGBINDS)
    local rig = _G.__rig
    local ok, err = rig.own(owner, function() dofile(rigs.path(name) .. spec.entry) end)

    package.path = saved_path
    return ok, err, live, rig
end

for name, spec in pairs(RIGS) do
    it(name .. ": bind set loads and lands in the registry", function()
        local ok, err, live, rig = load_rig(name, spec, "rig")
        if not ok then error(tostring(err), 2) end
        if #live == 0 then error("no binds were created", 2) end
        if rig.count("rig") ~= #live then
            error(("registry has %d binds, compositor has %d — some bind escaped ownership")
                :format(rig.count("rig"), #live), 2)
        end
    end)
end

-- The contract set is loaded ONCE at startup under the "shared" owner and survives
-- a switch. If a rig's set binds the same combo, it takes it over (and if the rig's
-- set removes the combo before binding its own, it also destroys the contract one)
-- — and the very first switch would carry it away with the rig's set. For
-- SUPER+SHIFT+D that means being left without the switcher.
local CONTRACT = REPO .. ".config/hypr-shared/contract-binds.lua"

it("contract binds are owned by 'shared'", function()
    local hl, live = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    dofile(RIGBINDS)
    local rig = _G.__rig
    dofile(CONTRACT)
    if #live == 0 then error("contract set is empty", 2) end
    assert(rig.count("shared") == #live,
        ("shared owns %d of %d contract binds"):format(rig.count("shared"), #live))
end)

-- The real load order: the rig's set, the contract last. We check what has to
-- follow from that — exactly one bind lives on a contract combo, and it's the
-- contract one. Otherwise the rig's action fires together with the contract's.
for name, spec in pairs(RIGS) do
    it(name .. ": contract wins every shared combo when loaded last", function()
        local hl, live = hl_stub.new()
        _G.hl = hl
        _G.__rig = nil
        _G.HOME = os.getenv("HOME")
        _G.is_file_exists = function(path)
            local f = io.open(path, "r")
            if f then f:close() return true end
            return false
        end
        dofile(RIGBINDS)
        local rig = _G.__rig

        local saved_path = package.path
        local prefixes = {}
        for _, p in ipairs(spec.paths) do prefixes[#prefixes + 1] = rigs.path(name) .. p end
        package.path = table.concat(prefixes, ";") .. ";" .. saved_path
        rig.begin("rig")
        local ok, err = pcall(dofile, rigs.path(name) .. spec.entry)
        package.path = saved_path
        if not ok then error(tostring(err), 2) end

        dofile(CONTRACT)

        -- The contract loaded last, so its entries are the tail of live, as long as
        -- the shared set.
        local shared_n = rig.count("shared")
        if shared_n == 0 then error("contract set is empty", 2) end

        local counts = {}
        for _, rec in ipairs(live) do
            counts[rec.keys] = (counts[rec.keys] or 0) + 1
        end

        local doubled = {}
        for i = #live - shared_n + 1, #live do
            local keys = live[i].keys
            if counts[keys] > 1 then doubled[#doubled + 1] = keys end
        end
        if #doubled > 0 then
            error("rig still fires on contract combos: " .. table.concat(doubled, ", "), 2)
        end
    end)
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
