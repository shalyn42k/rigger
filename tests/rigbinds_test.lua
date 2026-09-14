-- Tests for the bind ownership registry (.config/hypr-shared/rigbinds.lua).
-- Spec: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
package.path = "../lib/?.lua;./?.lua;" .. package.path
-- own()/begin() now read $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds (bind-time
-- remap). This file's owners are made up, but "caelestia" happens to also be a
-- real rig name — sandboxed so this stays pure in-memory bookkeeping regardless
-- of what remap table exists on the machine it runs on. No rig is resolved by
-- name here, so no rigs.conf needs to survive into the sandbox.
require("sandbox_xdg").ensure(false)
local hl_stub = require("hl_stub")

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

local function assert_eq(got, want, what)
    if got ~= want then
        error(("%s: got %s, want %s"):format(what or "value", tostring(got), tostring(want)), 2)
    end
end

-- A fresh registry on top of a fresh stub. rigbinds.lua sets the __rig global and
-- wraps hl.bind/hl.unbind, so both hl and __rig are recreated per test.
local RIGBINDS = "../.config/hypr-shared/rigbinds.lua"
local function fresh()
    local hl, live = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    dofile(RIGBINDS)
    return _G.__rig, hl, live
end

it("binds created inside own() are attributed to that owner", function()
    local rig, hl = fresh()
    rig.own("caelestia", function()
        hl.bind("SUPER + O", "pip")
        hl.bind("SUPER + M", "restart-shell")
    end)
    assert_eq(rig.count("caelestia"), 2, "caelestia bind count")
end)

it("drop() removes the owner's binds from the compositor", function()
    local rig, hl, live = fresh()
    rig.own("caelestia", function()
        hl.bind("SUPER + O", "pip")
        hl.bind("SUPER + M", "restart-shell")
    end)
    assert_eq(#live, 2, "live binds before drop")

    rig.drop("caelestia")

    assert_eq(#live, 0, "live binds after drop")
    assert_eq(rig.count("caelestia"), 0, "caelestia bind count after drop")
end)

-- A rig's set may remove conflicting combos with hl.unbind before its own binds
-- (that's what the removed end4 rig did, and how contract-binds.lua works). Without
-- the wrapper, a removed bind stays in the registry as a dead handle, and drop
-- later calls :remove() on it.
it("drop() survives binds already removed via hl.unbind", function()
    local rig, hl, live = fresh()
    rig.own("rig", function()
        hl.bind("SUPER + Tab", "ii-overview")
        hl.bind("SUPER + O", "region-search")
    end)
    hl.unbind("SUPER + Tab")
    assert_eq(#live, 1, "live binds after unbind")

    rig.drop("rig")

    assert_eq(#live, 0, "live binds after drop")
    assert_eq(rig.count("rig"), 0, "rig bind count after drop")
end)

-- A switch installs the new set BEFORE removing the old one. If loading fails
-- halfway, the half-applied set has to roll back, otherwise you're left with a
-- stub of someone else's keys on top of your own.
it("own() rolls back its partial set when the chunk fails", function()
    local rig, hl, live = fresh()
    rig.own("caelestia", function() hl.bind("SUPER + M", "restart-shell") end)

    local ok = rig.own("rig", function()
        hl.bind("SUPER + O", "region-search")
        hl.bind("SUPER + B", "sidebar")
        error("keybinds.lua: attempt to index a nil value")
    end)

    assert_eq(ok, false, "own() reports failure")
    assert_eq(rig.count("rig"), 0, "rig bind count after failed load")
    assert_eq(#live, 1, "only the old rig's bind is left live")
end)

it("own() reports success for a chunk that loads cleanly", function()
    local rig, hl = fresh()
    local ok = rig.own("caelestia", function() hl.bind("SUPER + O", "pip") end)
    assert_eq(ok, true, "own() reports success")
end)

-- package.loaded caches the OLD rig's variables/hyprland.functions/scheme.current
-- (measured on a live session). Without a reset, a dofile of the new set pulls in
-- the wrong values. The reset has to happen BEFORE loading, so it isn't part of drop().
it("reset_modules() drops rig modules but keeps the lua stdlib", function()
    local rig = fresh()
    package.loaded["variables"] = { kbGoToWs = "SUPER" }
    package.loaded["hyprland.keybinds"] = {}
    package.loaded["scheme.current"] = {}

    rig.reset_modules()

    assert_eq(package.loaded["variables"], nil, "variables unloaded")
    assert_eq(package.loaded["hyprland.keybinds"], nil, "hyprland.keybinds unloaded")
    assert_eq(package.loaded["scheme.current"], nil, "scheme.current unloaded")
    assert_eq(package.loaded["string"] ~= nil, true, "string kept")
    assert_eq(package.loaded["table"] ~= nil, true, "table kept")
    assert_eq(package.loaded["os"] ~= nil, true, "os kept")
end)

-- The §2 contract (including SUPER+SHIFT+D, the switcher itself) lives under the
-- "shared" owner and is loaded once at startup. Removing it means being left
-- without the switcher in the middle of a switch. The registry has to refuse, even
-- when asked.
it("drop() refuses to touch the shared owner", function()
    local rig, hl, live = fresh()
    rig.own("shared", function() hl.bind("SUPER + SHIFT + D", "rigger menu") end)
    rig.own("caelestia", function() hl.bind("SUPER + O", "pip") end)

    rig.drop("shared")

    assert_eq(rig.count("shared"), 1, "shared bind survives")
    assert_eq(#live, 2, "nothing was removed")
end)

it("drop() of a rig leaves the shared set alone", function()
    local rig, hl, live = fresh()
    rig.own("shared", function() hl.bind("SUPER + SHIFT + D", "rigger menu") end)
    rig.own("caelestia", function() hl.bind("SUPER + O", "pip") end)

    rig.drop("caelestia")

    assert_eq(rig.count("shared"), 1, "shared bind count")
    assert_eq(#live, 1, "only the shared bind is left live")
end)

-- Loading a config isn't a function you can wrap: hyprland.lua simply runs top to
-- bottom. So the prelude calls begin(<rig>), and everything bound afterwards
-- belongs to the rig. The contract module inside that load wraps itself in
-- own("shared", ...) — i.e. own has to work nested.
it("begin() attributes everything loaded afterwards to the rig", function()
    local rig, hl = fresh()
    rig.begin("caelestia")
    hl.bind("SUPER + O", "pip")
    hl.bind("SUPER + M", "restart-shell")
    assert_eq(rig.count("caelestia"), 2, "caelestia bind count")
end)

it("own() nested inside begin() restores the outer owner", function()
    local rig, hl = fresh()
    rig.begin("caelestia")
    hl.bind("SUPER + O", "pip")

    rig.own("shared", function() hl.bind("SUPER + SHIFT + D", "rigger menu") end)

    hl.bind("SUPER + M", "restart-shell")   -- the rig's again, not orphaned
    assert_eq(rig.count("shared"), 1, "shared bind count")
    assert_eq(rig.count("caelestia"), 2, "caelestia bind count")
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
