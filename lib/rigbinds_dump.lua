-- Сборка JSON-вывода для bin/rigbinds-dump.
--
-- Отдельным файлом, а не строкой в `lua -e`: это тридцать строк логики
-- сопоставления действий, и внутри кавычек bash их не прочитать.
local rigload = require("rigload")
local rigs    = require("rigs")
local twins   = require("twins")
local combo   = require("combo")
local json    = require("json")

local M = {}

-- 13 действий контракта (KEYBINDS.md §2). Свитчера тут нет намеренно: он зовёт
-- dotprofile напрямую, а не через rigdo, и действием рига не является.
local CONTRACT = {
    launcher = true, shell = true, wallpaper = true, settings = true,
    screenshot = true, clipboard = true, lock = true, battery = true,
    network = true, guide = true, music = true, calendar = true, movies = true,
}

function M.build(rig)
    local declared = twins.read(rigs.path(rig) .. "/twins")
    local binds, partial = rigload.load(rig)

    local out = {}
    for _, b in ipairs(binds) do
        local keys = combo.normalize(b.keys)
        local action, source = nil, "rig"

        -- Контрактный бинд опознаётся по вызову rigdo, а НЕ по комбе: комбу риг
        -- мог перебить своей, а вызов — это и есть действие.
        local named = (b.render or ""):match("rigdo%s+([%w_-]+)")
        if named and CONTRACT[named] then
            action, source = named, "contract"
        elseif declared[keys] then
            action, source = declared[keys], "twin"
        end

        out[#out + 1] = {
            keys = keys, dispatcher = b.render, owner = b.owner,
            action = action or json.null, source = source,
        }
    end

    -- partial и action идут явным null, а не пропущенным ключом: потребитель
    -- обязан отличать «загрузилось целиком» от «поле забыли положить».
    return json.encode({ rig = rig, partial = partial or json.null, binds = out })
end

return M
