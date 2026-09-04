-- Контракт как данные, а не как 13 строк кода.
--
-- До этого комбы контракта были вписаны в contract-binds.lua вызовами bind().
-- Поменять комбу значило править lua, который исполняется композитором при
-- загрузке конфига: опечатка там стоит сессии. Данные правит kbm, а лишний
-- вызов bind() из них не сделаешь.
--
-- Свитчера (SUPER + SHIFT + D) в данных НЕТ намеренно: он остаётся в коде,
-- потому что это аварийный выход. Файл, который можно испортить, не должен
-- уметь отобрать способ переключиться обратно.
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

it("действие и комба читаются", function()
    local list = contract.read(write("launcher = SHIFT + TAB\n"))
    if #list ~= 1 then error("записей: " .. #list, 2) end
    if list[1].action ~= "launcher" then error("действие: " .. list[1].action, 2) end
    if list[1].keys ~= "SHIFT + TAB" then error("комба: " .. list[1].keys, 2) end
end)

it("комба нормализуется", function()
    local list = contract.read(write("shell = SHIFT+SUPER+M\n"))
    if list[1].keys ~= "SUPER + SHIFT + M" then error("комба: " .. list[1].keys, 2) end
end)

it("флаги после вертикальной черты", function()
    local list = contract.read(write("lock = SUPER + F1 | locked\n"))
    if not list[1].opts.locked then error("locked не прочитан", 2) end
end)

it("порядок файла сохраняется", function()
    local list = contract.read(write("launcher = A\nshell = B\nlock = C\n"))
    if list[1].action ~= "launcher" or list[3].action ~= "lock" then
        error("порядок не сохранён", 2)
    end
end)

it("комментарии и пустые строки пропускаются", function()
    local list = contract.read(write("# c\n\nlauncher = A\n"))
    if #list ~= 1 then error("записей: " .. #list, 2) end
end)

it("битая строка падает с номером строки", function()
    local ok, err = pcall(contract.read, write("launcher = A\nмусор\n"))
    if ok then error("ожидалась ошибка", 2) end
    if not tostring(err):match("2") then error("нет номера строки: " .. tostring(err), 2) end
end)

it("две комбы на одно действие — ошибка", function()
    local ok = pcall(contract.read, write("launcher = A\nlauncher = B\n"))
    if ok then error("дубль действия обязан падать", 2) end
end)

it("одна комба на два действия — ошибка", function()
    -- Иначе тот, кто грузится последним, тихо съедает первого.
    local ok = pcall(contract.read, write("launcher = SUPER + A\nshell = SUPER + A\n"))
    if ok then error("дубль комбы обязан падать", 2) end
end)

it("комба свитчера занята — ошибка", function()
    -- SUPER + SHIFT + D остаётся в коде и в данных не объявляется. Занять её
    -- значит потерять способ переключить риг обратно.
    local ok = pcall(contract.read, write("launcher = SUPER + SHIFT + D\n"))
    if ok then error("комба свитчера обязана быть защищена", 2) end
end)

it("настоящий контракт проекта читается и полон", function()
    local list = contract.read()
    local seen = {}
    for _, e in ipairs(list) do seen[e.action] = true end
    for _, a in ipairs({ "launcher", "shell", "wallpaper", "settings", "screenshot",
                         "clipboard", "lock", "battery", "network", "guide",
                         "music", "calendar", "movies" }) do
        if not seen[a] then error("в контракте нет действия " .. a, 2) end
    end
end)

os.remove(TMP)
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
