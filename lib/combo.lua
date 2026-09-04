-- Приведение строки комбы к каноническому виду.
--
-- Наборы пишут комбы по-разному: "SUPER+SHIFT+D" в одном, "SHIFT + SUPER + D" в
-- другом. Для Hyprland это одно и то же, для сравнения строк — нет, и без
-- нормализации справочник разложит одну комбу по двум строкам таблицы и
-- покажет расхождение между ригами, которого не существует.
local M = {}

-- Порядок канонический, а не алфавитный: так комбу читают вслух.
local ORDER = { SUPER = 1, CTRL = 2, ALT = 3, SHIFT = 4 }

-- Синонимы, которыми пишут одни и те же модификаторы.
local ALIAS = {
    MOD = "SUPER", WIN = "SUPER", SUPER = "SUPER", META = "SUPER",
    CONTROL = "CTRL", CTRL = "CTRL",
    ALT = "ALT", MOD1 = "ALT",
    SHIFT = "SHIFT",
}

function M.normalize(s)
    local mods, key = {}, nil
    for raw in tostring(s):gmatch("[^+]+") do
        -- Переменная цикла в Lua 5.5 константна, поэтому обрезаем в свою.
        local part = raw:match("^%s*(.-)%s*$")
        if part ~= "" then
            local as_mod = ALIAS[part:upper()]
            if as_mod then
                mods[#mods + 1] = as_mod
            else
                -- Конечная клавиша: регистр значим (grave, Print, XF86*).
                key = part
            end
        end
    end

    table.sort(mods, function(a, b) return ORDER[a] < ORDER[b] end)
    if key then mods[#mods + 1] = key end
    return table.concat(mods, " + ")
end

return M
