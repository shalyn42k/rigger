-- Нормализация комб.
--
-- Наборы пишут одну и ту же комбу по-разному. Для Hyprland "SUPER+SHIFT+D" и
-- "SHIFT + SUPER + D" — одно, для сравнения строк — нет. Без нормализации
-- справочник разложит их по разным строкам таблицы и покажет расхождение между
-- ригами там, где его нет.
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
        error(("%s: ожидалось %q, получено %q"):format(what, want, got), 2)
    end
end

it("пробелы вокруг плюса не важны", function()
    eq(combo.normalize("SUPER+SHIFT+D"), "SUPER + SHIFT + D", "без пробелов")
    eq(combo.normalize("SUPER  +  SHIFT + D"), "SUPER + SHIFT + D", "лишние пробелы")
end)

it("порядок модификаторов приводится к каноническому", function()
    eq(combo.normalize("SHIFT + SUPER + D"), "SUPER + SHIFT + D", "порядок")
    eq(combo.normalize("ALT + CTRL + SUPER + P"), "SUPER + CTRL + ALT + P", "четыре мода")
end)

it("регистр модификатора не важен", function()
    eq(combo.normalize("super + shift + D"), "SUPER + SHIFT + D", "регистр мода")
end)

it("регистр конечной клавиши сохраняется", function()
    -- Hyprland различает grave и Grave, Print и print.
    eq(combo.normalize("SUPER + grave"), "SUPER + grave", "grave")
    eq(combo.normalize("SUPER + Print"), "SUPER + Print", "Print")
end)

it("комба без модификаторов", function()
    eq(combo.normalize("XF86AudioPlay"), "XF86AudioPlay", "одна клавиша")
end)

it("SHIFT + TAB из контракта", function()
    eq(combo.normalize("SHIFT + TAB"), "SHIFT + TAB", "контрактная комба")
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
