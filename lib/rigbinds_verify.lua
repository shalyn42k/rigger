-- Сверка выведенного из кода набора с живым `hyprctl binds -j`.
--
-- Якорь точности всего извлекателя. KEYBINDS.md фиксирует, что вывод из кода
-- совпал с живым замером caelestia точно, 92 из 92 — но сделано это было один
-- раз и руками. Здесь сверка повторяемая: изменение, из-за которого
-- извлекатель перестанет видеть часть набора, ловится тестом, а не
-- клавиатурой.
local rigload = require("rigload")
local combo   = require("combo")

local M = {}

-- Биты маски модификаторов Hyprland. Сняты с живого замера 2026-09-04:
-- встречались 0, 1, 4, 8, 64, 65, 68, 72 — то есть SHIFT=1, CTRL=4, ALT=8,
-- SUPER=64 и их суммы. Догадками тут пользоваться нельзя: неверный бит даст
-- расхождение на ровном месте.
local BITS = {
    { 64, "SUPER" },
    { 4,  "CTRL"  },
    { 8,  "ALT"   },
    { 1,  "SHIFT" },
}

-- Индикаторные бинды шелла: в наборе рига не объявлены, в код не попадают.
-- Исключены и при замере 2026-09-04.
local IGNORE = { Caps_Lock = true, Num_Lock = true }

local function keys_from(mask, key)
    local parts = {}
    for _, bit in ipairs(BITS) do
        if mask & bit[1] ~= 0 then parts[#parts + 1] = bit[2] end
    end
    parts[#parts + 1] = key
    return combo.normalize(table.concat(parts, " + "))
end

-- Множество комб из живого замера.
function M.live_set(raw)
    local set = {}
    -- В объекте hyprctl "modmask" идёт раньше "key", поэтому пара ловится
    -- одним проходом.
    for mask, key in raw:gmatch('"modmask":%s*(%d+).-"key":%s*"([^"]*)"') do
        if not IGNORE[key] then
            set[keys_from(tonumber(mask), key)] = true
        end
    end
    return set
end

-- Возвращает (ok, отчёт).
function M.report(repo, rig, raw)
    local live = M.live_set(raw)
    local binds, partial = rigload.load(repo, rig)

    local derived = {}
    for _, b in ipairs(binds) do derived[combo.normalize(b.keys)] = true end

    local only_live, only_derived = {}, {}
    for k in pairs(live) do
        if not derived[k] then only_live[#only_live + 1] = k end
    end
    for k in pairs(derived) do
        if not live[k] then only_derived[#only_derived + 1] = k end
    end
    table.sort(only_live)
    table.sort(only_derived)

    local function count(set)
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        return n
    end

    local lines = {
        ("живьём:  %d комб"):format(count(live)),
        ("из кода: %d комб"):format(count(derived)),
    }
    if partial then
        lines[#lines + 1] = "набор загружен частично: " .. partial
    end
    for _, k in ipairs(only_live) do
        lines[#lines + 1] = "  только живьём:  " .. k
    end
    for _, k in ipairs(only_derived) do
        lines[#lines + 1] = "  только из кода: " .. k
    end

    local ok = (#only_live == 0 and #only_derived == 0 and not partial)
    return ok, table.concat(lines, "\n")
end

return M
