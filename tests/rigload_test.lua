-- Загрузка точки входа рига под стабом — общий код извлекателя и тестов.
--
-- Точка входа (profiles/<риг>/hypr/hyprland.lua) сама описывает порядок:
-- прелюдия rigbinds.lua первой строкой, __rig.begin(<риг>) второй, набор рига,
-- контракт последним. Поэтому манифеста в риге не нужно — точка входа и есть
-- манифест.
--
-- Так читается ЛЮБОЙ риг, включая неактивный: `hyprctl binds` показывает только
-- тот, в котором сидишь.
package.path = "../lib/?.lua;./?.lua;" .. package.path
local rigload = require("rigload")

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

local REPO = "../"

for _, rig in ipairs({ "caelestia", "serpantinum" }) do
    it(rig .. ": набор загружается целиком и непустой", function()
        local binds, partial = rigload.load(REPO, rig)
        if partial then error("частичная загрузка: " .. partial, 2) end
        if #binds == 0 then error("ни одного бинда", 2) end
    end)

    it(rig .. ": у каждого бинда есть комба, действие и владелец", function()
        local binds = rigload.load(REPO, rig)
        for i, b in ipairs(binds) do
            if type(b.keys) ~= "string" or b.keys == "" then
                error(("бинд %d без комбы"):format(i), 2)
            end
            if type(b.render) ~= "string" then
                error(("бинд %d (%s) без render"):format(i, b.keys), 2)
            end
            -- Владелец — "shared" или имя рига: hyprland.lua:6 зовёт
            -- __rig.begin("<риг>"). Литерала "rig" среди владельцев нет.
            if b.owner ~= "shared" and b.owner ~= rig then
                error(("бинд %d (%s): владелец %q"):format(i, b.keys, tostring(b.owner)), 2)
            end
        end
    end)

    it(rig .. ": контракт загрузился — SUPER + SHIFT + D на месте", function()
        local binds = rigload.load(REPO, rig)
        for _, b in ipairs(binds) do
            if b.keys == "SUPER + SHIFT + D" then
                if b.owner ~= "shared" then
                    error("свитчер принадлежит " .. tostring(b.owner), 2)
                end
                return
            end
        end
        error("SUPER + SHIFT + D не найден", 2)
    end)
end

it("несуществующий риг возвращается ошибкой, а не падением", function()
    local binds, partial = rigload.load(REPO, "no-such-rig")
    if not partial then error("ожидалась ошибка загрузки", 2) end
    if #binds ~= 0 then error("ожидался пустой набор", 2) end
end)

it("чтение второго рига не тянет модули первого", function()
    -- package.loaded кеширует variables и scheme.current: без сброса второй риг
    -- показал бы чужие значения.
    rigload.load(REPO, "caelestia")
    local binds, partial = rigload.load(REPO, "serpantinum")
    if partial then error("второй риг не загрузился: " .. partial, 2) end
    if #binds == 0 then error("второй риг пуст", 2) end
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
