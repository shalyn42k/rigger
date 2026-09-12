-- The contract as data, not as 13 lines of code.
--
-- Before this, the contract combos were written into contract-binds.lua as bind()
-- calls. Changing a combo meant editing lua that the compositor runs at config
-- load: a typo there costs a session. Data is edited by kbm, and you can't make an
-- extra bind() call out of it.
--
-- The switcher (SUPER + SHIFT + D) is deliberately NOT in the data: it stays in
-- code because it's the emergency exit. A file that can get broken shouldn't be
-- able to take away your way of switching back.
package.path = "../.config/hypr-shared/?.lua;../lib/?.lua;./?.lua;" .. package.path
local contract = require("contract")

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

it("the action and the combo are read", function()
    local list = contract.read(write("launcher = SHIFT + TAB\n"))
    if #list ~= 1 then error("entries: " .. #list, 2) end
    if list[1].action ~= "launcher" then error("action: " .. list[1].action, 2) end
    if list[1].keys ~= "SHIFT + TAB" then error("combo: " .. list[1].keys, 2) end
end)

it("the combo is normalized", function()
    local list = contract.read(write("shell = SHIFT+SUPER+M\n"))
    if list[1].keys ~= "SUPER + SHIFT + M" then error("combo: " .. list[1].keys, 2) end
end)

it("flags after the vertical bar", function()
    local list = contract.read(write("lock = SUPER + F1 | locked\n"))
    if not list[1].opts.locked then error("locked wasn't read", 2) end
end)

it("file order is preserved", function()
    local list = contract.read(write("launcher = A\nshell = B\nlock = C\n"))
    if list[1].action ~= "launcher" or list[3].action ~= "lock" then
        error("order not preserved", 2)
    end
end)

it("comments and blank lines are skipped", function()
    local list = contract.read(write("# c\n\nlauncher = A\n"))
    if #list ~= 1 then error("entries: " .. #list, 2) end
end)

it("a broken line fails with its line number", function()
    local ok, err = pcall(contract.read, write("launcher = A\ngarbage\n"))
    if ok then error("expected an error", 2) end
    if not tostring(err):match("2") then error("no line number: " .. tostring(err), 2) end
end)

it("two combos for one action is an error", function()
    local ok = pcall(contract.read, write("launcher = A\nlauncher = B\n"))
    if ok then error("a duplicate action must fail", 2) end
end)

it("one combo for two actions is an error", function()
    -- Otherwise whoever loads last silently eats the first one.
    local ok = pcall(contract.read, write("launcher = SUPER + A\nshell = SUPER + A\n"))
    if ok then error("a duplicate combo must fail", 2) end
end)

it("taking the switcher combo is an error", function()
    -- SUPER + SHIFT + D stays in code and isn't declared in the data. Taking it
    -- means losing the way to switch the rig back.
    local ok = pcall(contract.read, write("launcher = SUPER + SHIFT + D\n"))
    if ok then error("the switcher combo must be protected", 2) end
end)

it("the contract that's actually in effect is readable", function()
    -- The one shipped with rigger is empty on purpose, so "how many actions" isn't
    -- a property of the project — it's a property of whoever installed it. What has
    -- to hold is that the file in effect parses and that its combos are normalized.
    local list = contract.read()
    for _, e in ipairs(list) do
        if e.keys ~= contract.normalize(e.keys) then
            error(("%s: %q isn't normalized"):format(e.action, e.keys), 2)
        end
    end
end)

os.remove(TMP)
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
