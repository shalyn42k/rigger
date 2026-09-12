-- Combo normalization.
--
-- Sets write the same combo differently. To Hyprland "SUPER+SHIFT+D" and
-- "SHIFT + SUPER + D" are one thing; to string comparison they aren't. Without
-- normalization the reference would put them on different table rows and show a
-- difference between rigs where there is none.
package.path = "../lib/?.lua;./?.lua;" .. package.path
local combo = require("combo")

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
        error(("%s: expected %q, got %q"):format(what, want, got), 2)
    end
end

it("spaces around the plus don't matter", function()
    eq(combo.normalize("SUPER+SHIFT+D"), "SUPER + SHIFT + D", "no spaces")
    eq(combo.normalize("SUPER  +  SHIFT + D"), "SUPER + SHIFT + D", "extra spaces")
end)

it("modifier order is brought to the canonical one", function()
    eq(combo.normalize("SHIFT + SUPER + D"), "SUPER + SHIFT + D", "order")
    eq(combo.normalize("ALT + CTRL + SUPER + P"), "SUPER + CTRL + ALT + P", "four mods")
end)

it("modifier case doesn't matter", function()
    eq(combo.normalize("super + shift + D"), "SUPER + SHIFT + D", "mod case")
end)

it("the final key keeps its case", function()
    -- Hyprland tells grave from Grave and Print from print.
    eq(combo.normalize("SUPER + grave"), "SUPER + grave", "grave")
    eq(combo.normalize("SUPER + Print"), "SUPER + Print", "Print")
end)

it("a combo without modifiers", function()
    eq(combo.normalize("XF86AudioPlay"), "XF86AudioPlay", "single key")
end)

it("SHIFT + TAB from the contract", function()
    eq(combo.normalize("SHIFT + TAB"), "SHIFT + TAB", "contract combo")
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
