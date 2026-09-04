-- Чтение файла twins рига.
--
-- Строка «<действие> <комба>» означает: контрактного действия <действие> у
-- этого рига на контрактной комбе нет, но само действие есть — вот на этой
-- комбе. Два рига, объявившие одно имя, — твины. Рост линейный: третий риг
-- пишет свои строки и ни на кого не смотрит.
--
-- Отображение строится комба -> действие, потому что спрашивают именно так:
-- извлекатель идёт по биндам и спрашивает про каждую комбу.
local combo = require("combo")

local M = {}

function M.read(path)
    local out = {}
    local f = io.open(path, "r")
    -- Нет файла — у рига нет твинов. Нормальное состояние, не ошибка.
    if not f then return out end

    local n = 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local action, keys = trimmed:match("^(%S+)%s+(.+)$")
            -- Молча пропустить опечатку значит потерять объявленный твин:
            -- справочник скажет «действия нет», хотя оно есть.
            if not action then
                f:close()
                error(("twins %s:%d: ожидалось «<действие> <комба>», получено %q")
                    :format(path, n, trimmed), 2)
            end
            out[combo.normalize(keys)] = action
        end
    end

    f:close()
    return out
end

return M
