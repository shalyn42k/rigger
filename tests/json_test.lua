-- Кодировщик JSON.
--
-- Своё, потому что в системе нет ни cjson, ни dkjson (проверено 2026-09-04 на
-- Lua 5.5.1), а тянуть зависимость ради тридцати строк незачем. Декодера нет:
-- читать JSON в этом проекте некому.
package.path = "../lib/?.lua;./?.lua;" .. package.path
local json = require("json")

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
        error(("%s: ожидалось %s, получено %s"):format(what, want, got), 2)
    end
end

it("примитивы", function()
    eq(json.encode(nil), "null", "nil")
    eq(json.encode(true), "true", "true")
    eq(json.encode(42), "42", "число")
    eq(json.encode("hi"), '"hi"', "строка")
end)

it("кавычки и обратные слэши экранируются", function()
    eq(json.encode([[a"b\c]]), [["a\"b\\c"]], "экранирование")
end)

it("перевод строки экранируется", function()
    -- Диспатчеры бывают многострочными: caelestia вешает на SUPER+M
    -- «qs -c caelestia kill; qs -c caelestia -d».
    eq(json.encode("a\nb"), '"a\\nb"', "перевод строки")
end)

it("массив", function()
    eq(json.encode({ 1, 2, 3 }), "[1,2,3]", "массив")
end)

it("пустая таблица — массив", function()
    -- Единственный её потребитель — список биндов: пустой набор это [], не {}.
    eq(json.encode({}), "[]", "пустая")
end)

it("объект с сортированными ключами", function()
    eq(json.encode({ b = 2, a = 1 }), '{"a":1,"b":2}', "объект")
end)

it("сентинел null кодируется как null внутри объекта", function()
    -- В lua поле со значением nil означает «ключа нет», поэтому «ничего не
    -- случилось» нечем отличить от «поля забыли». Потребителю нужно явное
    -- null: отсутствие ключа partial он прочитал бы как неполный вывод.
    eq(json.encode({ partial = json.null }), '{"partial":null}', "сентинел")
end)

it("вложенность", function()
    eq(json.encode({ binds = { { keys = "SUPER + M" } } }),
       '{"binds":[{"keys":"SUPER + M"}]}', "вложенность")
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
