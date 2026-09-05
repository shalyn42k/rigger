-- Реестр ригов — единственное место, где проект знает, где риги лежат.
--
-- До появления этого модуля путь ~/rigger/profiles был вписан в четырнадцати
-- местах. Пока он вписан, риг не может стать отдельным репозиторием: свистелка
-- ищет его строго у себя внутри.
--
-- Конфиг ищется по XDG, с откатом на файл в самом проекте — чтобы репозиторий
-- работал сразу после клона, без ручной настройки.
local M = {}

local function expand(path)
    local home = os.getenv("HOME") or ""
    return (path:gsub("^~", home))
end

-- Куда смотреть за конфигом. Пользовательский перебивает проектный.
function M.config_path()
    local xdg = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
    local user = xdg .. "/rigswitch/rigs.conf"
    local f = io.open(user, "r")
    if f then f:close() return user end

    -- Проектный: этот файл лежит в lib/, конфиг — рядом с ним на уровень выше.
    local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    return (here or ".") .. "/../rigs.conf"
end

-- Симлинк активного рига. Живёт РЯДОМ С РИГАМИ, а не внутри проекта: риги —
-- личные, проект — общий, и вписывать сюда чужой путь значило бы вернуть
-- свистелке знание о том, где чьи файлы.
function M.active_link(path)
    for line in io.lines(path or M.config_path()) do
        local value = line:match("^%s*active%s*=%s*(.+)%s*$")
        if value and not line:match("^%s*#") then return expand(value) end
    end
    error("rigs: в rigs.conf нет строки «active = <путь>»", 2)
end

-- Массив { name = <имя>, path = <абсолютный путь> } в порядке файла.
function M.list(path)
    path = path or M.config_path()
    local f = io.open(path, "r")
    if not f then
        error("rigs: нет конфига " .. path, 2)
    end

    local out, n = {}, 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            -- Строки вида «ключ = значение» — директивы (active), а не риги.
            local name, dir = nil, nil
            if not trimmed:match("^%S+%s*=%s*") then
                name, dir = trimmed:match("^(%S+)%s+(.+)$")
            end
            -- Молча пропустить строку значит потерять риг: он исчезнет из
            -- свитчера, и понять почему можно будет только чтением конфига.
            if name then
                out[#out + 1] = { name = name, path = expand(dir) }
            elseif not trimmed:match("^%S+%s*=%s*") then
                f:close()
                error(("rigs %s:%d: ожидалось «<имя> <путь>», получено %q")
                    :format(path, n, trimmed), 2)
            end
        end
    end

    f:close()
    return out
end

-- Путь рига по имени. Неизвестное имя — ошибка: тихий nil уехал бы вглубь и
-- всплыл как «набор пустой».
function M.path(name, config)
    for _, rig in ipairs(M.list(config)) do
        if rig.name == name then return rig.path end
    end
    error(("rigs: риг %q не объявлен в %s"):format(name, config or M.config_path()), 2)
end

return M
