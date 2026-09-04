-- Файл twins рига.
--
-- Строка «<действие> <комба>» означает: контрактного действия у этого рига на
-- контрактной комбе нет, но само действие есть — вот на этой комбе. Два рига,
-- объявившие одно имя, — твины.
--
-- Раньше это знание жило hint-строками внутри case в bin/rigdo; шаг 1 контракта
-- эти ветки удаляет.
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

it("отсутствие файла — не ошибка", function()
    local t = twins.read("/nonexistent/twins")
    if next(t) ~= nil then error("ожидалась пустая таблица", 2) end
end)

it("строки читаются в отображение комба -> действие", function()
    local t = twins.read(write("music     SUPER + Z\nguide     SUPER + T\n"))
    if t["SUPER + Z"] ~= "music" then error("music: " .. tostring(t["SUPER + Z"]), 2) end
    if t["SUPER + T"] ~= "guide" then error("guide: " .. tostring(t["SUPER + T"]), 2) end
end)

it("комба нормализуется при чтении", function()
    local t = twins.read(write("wallpaper SHIFT + SUPER + N\n"))
    if t["SUPER + SHIFT + N"] ~= "wallpaper" then
        error("не нормализовано: " .. tostring(next(t)), 2)
    end
end)

it("комментарии и пустые строки пропускаются", function()
    local t = twins.read(write("# музыка\n\nmusic SUPER + Z\n"))
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    if n ~= 1 then error("ожидалась одна запись, получено " .. n, 2) end
end)

it("битая строка падает с номером строки", function()
    -- Молча пропустить опечатку значит потерять объявленный твин: справочник
    -- покажет «действия нет», хотя оно есть.
    local ok, err = pcall(twins.read, write("music SUPER + Z\nмусор\n"))
    if ok then error("ожидалась ошибка", 2) end
    if not tostring(err):match("2") then
        error("в сообщении нет номера строки: " .. tostring(err), 2)
    end
end)

os.remove(TMP)
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
