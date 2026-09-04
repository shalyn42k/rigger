-- Реестр ригов: единственное место, где проект знает, где риги лежат.
--
-- До этого путь был вписан как ~/dotfiles/profiles в четырнадцати местах.
-- Пока он вписан, риг не может стать отдельным репозиторием: свистелка ищет
-- его строго у себя внутри.
--
-- Конфиг ищется по XDG, с откатом на файл в самом проекте — чтобы репозиторий
-- оставался рабочим сразу после клона, без ручной настройки.
package.path = "../lib/?.lua;./?.lua;" .. package.path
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

local TMP = os.tmpname()
local function write(text)
    local f = assert(io.open(TMP, "w"))
    f:write(text)
    f:close()
    return TMP
end

it("список читается в порядке файла", function()
    local list = rigs.list(write("caelestia /a/caelestia\nserpantinum /b/serp\n"))
    if #list ~= 2 then error("ожидалось 2 рига, получено " .. #list, 2) end
    if list[1].name ~= "caelestia" then error("первый: " .. list[1].name, 2) end
    if list[2].path ~= "/b/serp" then error("второй путь: " .. list[2].path, 2) end
end)

it("тильда разворачивается в домашний каталог", function()
    local list = rigs.list(write("rig ~/rigs/one\n"))
    local home = os.getenv("HOME")
    if list[1].path ~= home .. "/rigs/one" then
        error("не развёрнуто: " .. list[1].path, 2)
    end
end)

it("комментарии и пустые строки пропускаются", function()
    local list = rigs.list(write("# коммент\n\ncaelestia /a\n"))
    if #list ~= 1 then error("ожидался 1 риг, получено " .. #list, 2) end
end)

it("path() отдаёт путь по имени", function()
    local file = write("caelestia /a/c\nserpantinum /b/s\n")
    if rigs.path("serpantinum", file) ~= "/b/s" then
        error("получено " .. tostring(rigs.path("serpantinum", file)), 2)
    end
end)

it("неизвестный риг — ошибка, а не тишина", function()
    local file = write("caelestia /a/c\n")
    local ok, err = pcall(rigs.path, "no-such", file)
    if ok then error("ожидалась ошибка", 2) end
    if not tostring(err):match("no%-such") then
        error("в сообщении нет имени рига: " .. tostring(err), 2)
    end
end)

it("битая строка падает с номером строки", function()
    local ok, err = pcall(rigs.list, write("caelestia /a\nмусор\n"))
    if ok then error("ожидалась ошибка", 2) end
    if not tostring(err):match("2") then
        error("в сообщении нет номера строки: " .. tostring(err), 2)
    end
end)

it("настоящий конфиг проекта перечисляет оба рига и они существуют", function()
    -- Откат на файл в проекте: без конфига в XDG репозиторий обязан работать
    -- сразу после клона.
    local list = rigs.list()
    if #list < 2 then error("в конфиге проекта меньше двух ригов", 2) end
    for _, rig in ipairs(list) do
        local probe = io.open(rig.path .. "/hypr/hyprland.lua", "r")
        if not probe then
            error(("риг %s: нет точки входа по пути %s"):format(rig.name, rig.path), 2)
        end
        probe:close()
    end
end)

os.remove(TMP)
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
