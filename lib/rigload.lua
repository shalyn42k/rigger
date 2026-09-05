-- Загрузка набора биндов рига без композитора.
--
-- Точка входа рига (profiles/<риг>/hypr/hyprland.lua) сама описывает порядок:
-- прелюдия rigbinds.lua первой строкой, __rig.begin(<риг>) второй, набор рига,
-- контракт последним. Манифест в риге поэтому не нужен — точка входа и есть
-- манифест.
--
-- Так читается ЛЮБОЙ риг, включая неактивный. Другого способа нет:
-- `hyprctl binds` показывает только тот риг, в котором сидишь, а набор
-- неактивного нигде не загружен.
local hl_stub = require("hl_stub")
local rigs = require("rigs")

local M = {}

-- Риг адресуется ИМЕНЕМ, путь спрашивается у реестра. Иначе каждый потребитель
-- знал бы, где риги лежат, и переезд рига в свой репозиторий стал бы поиском
-- по коду.
function M.load(rig, config)
    local dir = rigs.path(rig, config)
    local hl, live = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    _G.HOME = os.getenv("HOME")
    _G.is_file_exists = function(path)
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end

    local saved_path = package.path
    local saved_loaded = {}
    for k, v in pairs(package.loaded) do saved_loaded[k] = v end

    -- Точка входа резолвит require через ~/.config/hypr — симлинк на АКТИВНЫЙ
    -- риг. Подставляем каталог читаемого рига, иначе неактивный риг подтянет
    -- модули активного и покажет чужие бинды.
    package.path = table.concat({
        dir .. "/hypr/?.lua",
        dir .. "/hypr/?/init.lua",
        saved_path,
    }, ";")

    local entry = dir .. "/hypr/hyprland.lua"
    local ok, err = pcall(dofile, entry)

    package.path = saved_path
    -- Без сброса второй риг получил бы модули первого из кеша.
    for k in pairs(package.loaded) do
        if saved_loaded[k] == nil then package.loaded[k] = nil end
    end

    -- Владелец берётся из реестра. Реестр появляется прелюдией, то есть первой
    -- строкой точки входа: упади загрузка раньше неё — владельцев нет вовсе, и
    -- в этом случае честнее сказать "unknown", чем приписать всё ригу.
    local registry = _G.__rig
    local binds = {}
    for _, b in ipairs(live) do
        local owner = "unknown"
        if registry and registry.owner_of then
            owner = registry.owner_of(b.handle) or "unknown"
        end
        binds[#binds + 1] = { keys = b.keys, render = b.render, owner = owner }
    end

    -- Упавшая на середине загрузка даёт МЕНЬШЕ биндов, чем есть, и молча
    -- выглядит как «у рига нет этой комбы» — то есть как ложное расхождение.
    -- Ошибку обязан увидеть потребитель.
    return binds, (not ok) and tostring(err) or nil
end

return M
