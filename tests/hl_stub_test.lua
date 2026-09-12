-- The `hl` stub: what exactly it carries about a bind.
--
-- The stub hands back a callable placeholder at any depth, and until 2026-09-04 it
-- threw the call arguments away: hl.dsp.exec_cmd(rigdo .. "launcher") collapsed
-- into <hl.dsp.exec_cmd()>. That was enough for the "the set loaded completely"
-- test, but for the keybinds reference the "what it does" column came out empty
-- for every row — i.e. exactly the column the reference is built for.
--
-- This file also pins down the strictness the improvement isn't allowed to relax:
-- a namespace can't be called. A permissive stub let hl.dsp.workspace("3") through,
-- and in a live session that call broke the whole config file and made every bind
-- after it invisible.
package.path = "../lib/?.lua;./?.lua;" .. package.path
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

local function eq(got, want, what)
    if got ~= want then
        error(("%s: expected %q, got %q"):format(what, tostring(want), tostring(got)), 2)
    end
end

it("a string dispatcher argument reaches the record", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + M", hl.dsp.exec_cmd("/home/u/rigger/bin/rigdo shell"))
    eq(live[1].render, "exec_cmd(/home/u/rigger/bin/rigdo shell)", "render")
end)

it("a dispatcher without arguments renders without bracket junk", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + Q", hl.dsp.window.close())
    eq(live[1].render, "window.close()", "render")
end)

it("numbers and booleans render as they are", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + 1", hl.dsp.workspace.to(1, true))
    eq(live[1].render, "workspace.to(1, true)", "render")
end)

it("an options table expands into key=value", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + R", hl.dsp.exec_cmd("wofi", { flags = "drun" }))
    eq(live[1].render, "exec_cmd(wofi, {flags=drun})", "render")
end)

it("a function dispatcher renders without an address", function()
    -- tostring(function) gives "function: 0x55…", and the address changes from run
    -- to run: two extractor runs over the same rigs would give different JSON, and
    -- a diff of the output would stop being usable for comparison.
    local hl, live = hl_stub.new()
    hl.bind("SUPER + G", function() end)
    eq(live[1].render, "function", "render")
end)

it("a namespace still can't be called", function()
    local hl = hl_stub.new()
    local ok, err = pcall(function() return hl.dsp.workspace("3") end)
    if ok then error("calling a namespace must fail", 2) end
    if not tostring(err):match("attempt to call a table value") then
        error("wrong message: " .. tostring(err), 2)
    end
end)

it("arithmetic in arguments doesn't break loading", function()
    -- Sets compute geometry right inside binds: win.size.x * (x / 100).
    local hl, live = hl_stub.new()
    local win = hl.get_active_window()
    hl.bind("SUPER + S", hl.dsp.window.resize(win.size.x * 0.5))
    if live[1].render == nil then error("bind not recorded", 2) end
end)

-- Autostart is what rigger's entry point intercepts, so the stub has to show it:
-- which events a rig subscribed to, and which commands it asked to run.
it("hl.on records the event and keeps the handler", function()
    local hl, _, _, calls = hl_stub.new()
    local fired = false
    hl.on("hyprland.start", function() fired = true end)
    if #calls.on ~= 1 then error("subscriptions recorded: " .. #calls.on, 2) end
    if calls.on[1].event ~= "hyprland.start" then
        error("event: " .. tostring(calls.on[1].event), 2)
    end
    calls.on[1].handler()
    if not fired then error("the handler wasn't kept", 2) end
end)

it("hl.exec_cmd records the command", function()
    local hl, _, _, calls = hl_stub.new()
    hl.exec_cmd("qs -c caelestia")
    hl.exec_cmd("nm-applet")
    if #calls.exec ~= 2 then error("commands recorded: " .. #calls.exec, 2) end
    if calls.exec[1] ~= "qs -c caelestia" then error("first: " .. calls.exec[1], 2) end
    if calls.exec[2] ~= "nm-applet" then error("second: " .. calls.exec[2], 2) end
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
