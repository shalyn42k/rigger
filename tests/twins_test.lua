-- A rig's twins file.
--
-- A line "<action> <combo>" means: this rig doesn't have the contract action on
-- the contract combo, but the action itself exists — on this combo. Two rigs
-- declaring the same name are twins.
--
-- This knowledge used to live as hint strings inside a case in bin/rigdo; step 1
-- of the contract deletes those branches.
package.path = "../lib/?.lua;./?.lua;" .. package.path
local twins = require("twins")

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

local TMP = os.tmpname()
local function write(text)
    local f = assert(io.open(TMP, "w"))
    f:write(text)
    f:close()
    return TMP
end

it("a missing file isn't an error", function()
    local t = twins.read("/nonexistent/twins")
    if next(t) ~= nil then error("expected an empty table", 2) end
end)

it("lines are read into a combo -> action map", function()
    local t = twins.read(write("music     SUPER + Z\nguide     SUPER + T\n"))
    if t["SUPER + Z"] ~= "music" then error("music: " .. tostring(t["SUPER + Z"]), 2) end
    if t["SUPER + T"] ~= "guide" then error("guide: " .. tostring(t["SUPER + T"]), 2) end
end)

it("the combo is normalized on read", function()
    local t = twins.read(write("wallpaper SHIFT + SUPER + N\n"))
    if t["SUPER + SHIFT + N"] ~= "wallpaper" then
        error("not normalized: " .. tostring(next(t)), 2)
    end
end)

it("comments and blank lines are skipped", function()
    local t = twins.read(write("# music\n\nmusic SUPER + Z\n"))
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    if n ~= 1 then error("expected one entry, got " .. n, 2) end
end)

it("a broken line fails with its line number", function()
    -- Silently skipping a typo would mean losing a declared twin: the reference
    -- would say "no such action" when there is one.
    local ok, err = pcall(twins.read, write("music SUPER + Z\ngarbage\n"))
    if ok then error("expected an error", 2) end
    if not tostring(err):match("2") then
        error("no line number in the message: " .. tostring(err), 2)
    end
end)

os.remove(TMP)
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
