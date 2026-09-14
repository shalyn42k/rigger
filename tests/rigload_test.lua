-- Loading a rig entry point under the stub — code shared by the extractor and the tests.
--
-- The entry point (profiles/<rig>/hypr/hyprland.lua) describes the order itself:
-- the rigbinds.lua prelude on the first line, __rig.begin(<rig>) on the second,
-- the rig's set, the contract last. So the rig needs no manifest — the entry point
-- is the manifest.
--
-- This reads ANY rig, the inactive one included: `hyprctl binds` only shows the
-- one you're sitting in.
package.path = "../lib/?.lua;./?.lua;" .. package.path
-- own()/begin() now read $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds (bind-time
-- remap) on every call. This file loads the REAL profiles, so rigs.conf has to
-- keep resolving them the same way it does outside the sandbox — only
-- rigger/rigs/<owner>/ itself is isolated, so a remap table on the machine this
-- runs on can't change the bind counts these tests check.
require("sandbox_xdg").ensure(true)
local rigload = require("rigload")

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

for _, rig in ipairs({ "caelestia", "serpantinum" }) do
    it(rig .. ": the set loads completely and isn't empty", function()
        local binds, partial = rigload.load(rig)
        if partial then error("partial load: " .. partial, 2) end
        if #binds == 0 then error("not a single bind", 2) end
    end)

    it(rig .. ": every bind has a combo, a dispatcher and an owner", function()
        local binds = rigload.load(rig)
        for i, b in ipairs(binds) do
            if type(b.keys) ~= "string" or b.keys == "" then
                error(("bind %d has no combo"):format(i), 2)
            end
            if type(b.render) ~= "string" then
                error(("bind %d (%s) has no render"):format(i, b.keys), 2)
            end
            -- The owner is "shared" or the rig's name: hyprland.lua:6 calls
            -- __rig.begin("<rig>"). There's no literal "rig" among the owners.
            if b.owner ~= "shared" and b.owner ~= rig then
                error(("bind %d (%s): owner %q"):format(i, b.keys, tostring(b.owner)), 2)
            end
        end
    end)

    it(rig .. ": the contract loaded — SUPER + SHIFT + D is there", function()
        local binds = rigload.load(rig)
        for _, b in ipairs(binds) do
            if b.keys == "SUPER + SHIFT + D" then
                if b.owner ~= "shared" then
                    error("the switcher belongs to " .. tostring(b.owner), 2)
                end
                return
            end
        end
        error("SUPER + SHIFT + D not found", 2)
    end)
end

it("a rig missing from the config fails instead of giving an empty set", function()
    -- This is a DIFFERENT problem from "the set died halfway": there you get
    -- partial plus a partial list, here the config lies. One channel for two
    -- problems would make a typo in rigs.conf look like a rig with no binds.
    local ok, err = pcall(rigload.load, "no-such-rig")
    if ok then error("expected an error", 2) end
    if not tostring(err):match("no%-such%-rig") then
        error("no rig name in the message: " .. tostring(err), 2)
    end
end)

it("a declared path that isn't a rig fails in the registry, naming the rig", function()
    -- The registry checks the disk: a declared folder with no hypr/hyprland.lua in
    -- it never becomes a rig. So this fails the same way an unknown name does,
    -- rather than looking like a rig whose bind set is empty.
    local tmp = os.tmpname()
    local f = assert(io.open(tmp, "w"))
    f:write("ghost = /nonexistent/rig\n")
    f:close()

    local ok, err = pcall(rigload.load, "ghost", tmp)
    os.remove(tmp)
    if ok then error("expected an error", 2) end
    if not tostring(err):match("ghost") then
        error("no rig name in the message: " .. tostring(err), 2)
    end
end)

it("reading a second rig doesn't pull in the first rig's modules", function()
    -- package.loaded caches variables and scheme.current: without a reset the
    -- second rig would show the wrong values.
    rigload.load("caelestia")
    local binds, partial = rigload.load("serpantinum")
    if partial then error("the second rig didn't load: " .. partial, 2) end
    if #binds == 0 then error("the second rig is empty", 2) end
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
