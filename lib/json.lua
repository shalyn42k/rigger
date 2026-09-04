-- Кодировщик JSON.
--
-- Своё, потому что в системе нет ни cjson, ни dkjson (проверено 2026-09-04 на
-- Lua 5.5.1), а тянуть зависимость ради тридцати строк незачем. Декодера нет
-- намеренно: JSON здесь — граница наружу, читать его в проекте некому.
local M = {}

-- Явный null.
--
-- В lua поле со значением nil — это отсутствующее поле, так что «ошибки не
-- было» нечем отличить от «поле забыли положить». Потребителю разница важна:
-- пропавший ключ partial читается как неполный вывод.
M.null = setmetatable({}, { __tostring = function() return "null" end })

local ESCAPES = {
    ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
    ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local function quote(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        return ESCAPES[c] or ("\\u%04x"):format(c:byte())
    end) .. '"'
end

-- Массив или объект: таблица считается массивом, если её ключи — 1..n подряд.
-- Пустая идёт как массив: единственный её потребитель здесь — список биндов,
-- и пустой набор должен читаться как [], а не как {}.
local function is_array(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    for i = 1, n do
        if t[i] == nil then return false end
    end
    return true
end

function M.encode(v)
    local t = type(v)
    if v == nil then return "null" end
    if t == "boolean" then return tostring(v) end
    if t == "number" then return tostring(v) end
    if t == "string" then return quote(v) end
    if v == M.null then return "null" end
    if t ~= "table" then
        error("json: нечего кодировать из типа " .. t, 2)
    end

    if is_array(v) then
        local out = {}
        for i = 1, #v do out[i] = M.encode(v[i]) end
        return "[" .. table.concat(out, ",") .. "]"
    end

    -- Ключи сортируем: pairs() порядка не даёт, а diff двух прогонов на одних и
    -- тех же ригах обязан быть пустым.
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local out = {}
    for i, k in ipairs(keys) do
        out[i] = quote(k) .. ":" .. M.encode(v[k])
    end
    return "{" .. table.concat(out, ",") .. "}"
end

return M
