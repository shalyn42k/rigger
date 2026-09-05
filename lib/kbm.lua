-- Логика менеджера биндов: чтение контракта и безопасная правка.
--
-- Пишет ТОЛЬКО в contract.conf, файл самой свистелки. В риги не пишет
-- сознательно: у serpantinum дефолтные бинды лежат в вендоренном сабмодуле, и
-- `rig-update` затирает его через `checkout --force` — правка там прожила бы до
-- первого обновления рига.
local contract = require("contract")
local rigs     = require("rigs")
local rigload  = require("rigload")
local combo    = require("combo")

local M = {}

-- Правка проверяется на КОПИИ и заменяет рабочий файл только целиком и только
-- когда разбор прошёл. Испорченный contract.conf ломает загрузку конфига
-- композитора, то есть стоит сессии.
function M.set(action, keys, path)
    path = path or contract.default_path()
    local entries = contract.read(path)

    local known = false
    for _, e in ipairs(entries) do
        if e.action == action then known = true break end
    end
    if not known then
        error(("действия %q в контракте нет"):format(action), 0)
    end

    local wanted = contract.normalize(keys)
    if wanted == contract.SWITCHER_KEYS then
        error(("%s — комба свитчера, занимать нельзя"):format(wanted), 0)
    end
    for _, e in ipairs(entries) do
        if e.keys == wanted and e.action ~= action then
            error(("комба %s уже занята действием %q"):format(wanted, e.action), 0)
        end
    end

    -- Переписываем ТОЛЬКО строку действия: комментарии, порядок и флаги
    -- остальных строк — часть файла, который правят и руками.
    local lines = {}
    local f = assert(io.open(path, "r"))
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()

    local hit = false
    for i, line in ipairs(lines) do
        local this = line:match("^%s*(%S+)%s*=")
        if this == action then
            local flags = line:match("|%s*(.*)$")
            lines[i] = ("%-10s = %s"):format(action, wanted)
                .. (flags and (" | " .. flags) or "")
            hit = true
            break
        end
    end
    if not hit then
        error(("строка действия %q не найдена в %s"):format(action, path), 0)
    end

    local tmp = path .. ".kbm-new"
    local out = assert(io.open(tmp, "w"))
    out:write(table.concat(lines, "\n"), "\n")
    out:close()

    -- Проверяем результат ДО замены: разобрать копию дешевле, чем чинить
    -- сессию.
    local ok, err = pcall(contract.read, tmp)
    if not ok then
        os.remove(tmp)
        error("правка сделала бы файл нечитаемым: " .. tostring(err), 0)
    end

    os.rename(tmp, path)
    return wanted
end

-- Занята ли комба у какого-нибудь рига его собственным биндом. Не запрет, а
-- предупреждение: контракт грузится последним и выиграет, но риговое действие
-- при этом молча исчезнет.
function M.rig_conflicts(keys)
    local wanted = combo.normalize(keys)
    local hits = {}
    for _, rig in ipairs(rigs.list()) do
        local binds = rigload.load(rig.name)
        for _, b in ipairs(binds) do
            if combo.normalize(b.keys) == wanted and b.owner ~= "shared" then
                hits[#hits + 1] = { rig = rig.name, dispatcher = b.render }
            end
        end
    end
    return hits
end

return M
