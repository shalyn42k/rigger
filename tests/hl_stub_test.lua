-- Стаб `hl`: что именно он доносит о бинде.
--
-- Стаб отдаёт вызываемую заглушку на любую глубину, и до 2026-09-04 аргументы
-- вызова он выбрасывал: hl.dsp.exec_cmd(rigdo .. "launcher") сворачивался в
-- <hl.dsp.exec_cmd()>. Для теста «набор загрузился целиком» этого хватало, а
-- для справочника биндов колонка «что делает» оказывалась пустой у всех строк —
-- то есть ровно та, ради которой справочник и строится.
--
-- Здесь же закреплена строгость, которую доработка не имеет права ослабить:
-- namespace вызвать нельзя. Пермиссивный стаб пропускал hl.dsp.workspace("3"),
-- а в живой сессии этот вызов ронял весь файл конфига и делал невидимыми все
-- бинды после него.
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
        error(("%s: ожидалось %q, получено %q"):format(what, tostring(want), tostring(got)), 2)
    end
end

it("строковый аргумент диспатчера доходит до записи", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + M", hl.dsp.exec_cmd("/home/u/dotfiles/bin/rigdo shell"))
    eq(live[1].render, "exec_cmd(/home/u/dotfiles/bin/rigdo shell)", "render")
end)

it("диспатчер без аргументов рендерится без мусора в скобках", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + Q", hl.dsp.window.close())
    eq(live[1].render, "window.close()", "render")
end)

it("числа и булевы рендерятся как есть", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + 1", hl.dsp.workspace.to(1, true))
    eq(live[1].render, "workspace.to(1, true)", "render")
end)

it("таблица опций разворачивается в ключ=значение", function()
    local hl, live = hl_stub.new()
    hl.bind("SUPER + R", hl.dsp.exec_cmd("wofi", { flags = "drun" }))
    eq(live[1].render, "exec_cmd(wofi, {flags=drun})", "render")
end)

it("диспатчер-функция рендерится без адреса", function()
    -- tostring(function) даёт "function: 0x55…", и адрес меняется от запуска к
    -- запуску: два прогона извлекателя на одних и тех же ригах давали бы разный
    -- JSON, а diff вывода переставал быть пригодным для сверки.
    local hl, live = hl_stub.new()
    hl.bind("SUPER + G", function() end)
    eq(live[1].render, "function", "render")
end)

it("namespace по-прежнему вызвать нельзя", function()
    local hl = hl_stub.new()
    local ok, err = pcall(function() return hl.dsp.workspace("3") end)
    if ok then error("вызов namespace обязан падать", 2) end
    if not tostring(err):match("attempt to call a table value") then
        error("не то сообщение: " .. tostring(err), 2)
    end
end)

it("арифметика в аргументах не роняет загрузку", function()
    -- Наборы считают геометрию прямо в биндах: win.size.x * (x / 100).
    local hl, live = hl_stub.new()
    local win = hl.get_active_window()
    hl.bind("SUPER + S", hl.dsp.window.resize(win.size.x * 0.5))
    if live[1].render == nil then error("бинд не записан", 2) end
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
