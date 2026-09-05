-- Чтение контракта: какая комба означает какое действие.
--
-- Лежит рядом с contract-binds.lua, а не в lib/, по одной причине: его читает
-- И композитор при загрузке конфига, И kbm из CLI. Две копии парсера разошлись
-- бы, и расхождение всплыло бы как «бинд есть в списке, но не срабатывает».
local M = {}

-- Комба свитчера. Остаётся в коде и в данных не объявляется: это аварийный
-- выход, и файл, который можно испортить, не должен уметь его отобрать.
M.SWITCHER_KEYS = "SUPER + SHIFT + D"

-- Комба справочника биндов. Здесь по той же причине, что и свитчер: это
-- поверхность проекта, одинаковая в любом риге, а не действие рига.
M.KBM_KEYS = "SUPER + SHIFT + B"

-- Нормализация обязана совпадать с lib/combo.lua. Своя, потому что в
-- композиторе package.path указывает не туда, а тащить туда весь lib ради
-- сорока строк — лишняя связность.
local ORDER = { SUPER = 1, CTRL = 2, ALT = 3, SHIFT = 4 }
local ALIAS = {
    MOD = "SUPER", WIN = "SUPER", SUPER = "SUPER", META = "SUPER",
    CONTROL = "CTRL", CTRL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT",
}

function M.normalize(s)
    local mods, key = {}, nil
    for raw in tostring(s):gmatch("[^+]+") do
        local part = raw:match("^%s*(.-)%s*$")
        if part ~= "" then
            local as_mod = ALIAS[part:upper()]
            if as_mod then mods[#mods + 1] = as_mod else key = part end
        end
    end
    table.sort(mods, function(a, b) return ORDER[a] < ORDER[b] end)
    if key then mods[#mods + 1] = key end
    return table.concat(mods, " + ")
end

function M.default_path()
    local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    return (here or ".") .. "/contract.conf"
end

-- Массив { action, keys, opts } в порядке файла.
function M.read(path)
    path = path or M.default_path()
    local f = io.open(path, "r")
    if not f then error("contract: нет файла " .. path, 2) end

    local out, n = {}, 0
    local by_action, by_keys = {}, {}
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local action, rest = trimmed:match("^(%S+)%s*=%s*(.+)$")
            if not action then
                f:close()
                error(("contract %s:%d: ожидалось «<действие> = <комба>», получено %q")
                    :format(path, n, trimmed), 2)
            end

            local keys_part, flags_part = rest:match("^(.-)%s*|%s*(.*)$")
            keys_part = keys_part or rest
            local keys = M.normalize(keys_part)

            local opts = {}
            for flag in (flags_part or ""):gmatch("[^,%s]+") do opts[flag] = true end

            -- Два раза одно действие: какая комба победит, зависело бы от
            -- порядка чтения.
            if by_action[action] then
                f:close()
                error(("contract %s:%d: действие %q объявлено дважды")
                    :format(path, n, action), 2)
            end
            -- Одна комба на два действия: hl.bind стекается, сработали бы оба.
            if by_keys[keys] then
                f:close()
                error(("contract %s:%d: комба %q уже занята действием %q")
                    :format(path, n, keys, by_keys[keys]), 2)
            end
            if keys == M.SWITCHER_KEYS or keys == M.KBM_KEYS then
                f:close()
                error(("contract %s:%d: %s — комба самой свистелки, занимать нельзя")
                    :format(path, n, keys), 2)
            end

            by_action[action], by_keys[keys] = true, action
            out[#out + 1] = { action = action, keys = keys, opts = opts }
        end
    end

    f:close()
    return out
end

return M
