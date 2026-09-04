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

for _, rig in ipairs({ "caelestia", "serpantinum" }) do
    it(rig .. ": набор загружается целиком и непустой", function()
        local binds, partial = rigload.load(rig)
        if partial then error("частичная загрузка: " .. partial, 2) end
        if #binds == 0 then error("ни одного бинда", 2) end
    end)

    it(rig .. ": у каждого бинда есть комба, действие и владелец", function()
        local binds = rigload.load(rig)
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
        local binds = rigload.load(rig)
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

it("рига нет в конфиге — падение, а не пустой набор", function()
    -- Это ДРУГАЯ беда, чем «набор упал на середине»: там partial и частичный
    -- список, здесь конфиг врёт. Один канал на две беды означал бы, что опечатка
    -- в rigs.conf выглядит как риг без биндов.
    local ok, err = pcall(rigload.load, "no-such-rig")
    if ok then error("ожидалась ошибка", 2) end
    if not tostring(err):match("no%-such%-rig") then
        error("в сообщении нет имени рига: " .. tostring(err), 2)
    end
end)

it("объявленный, но отсутствующий на диске риг — partial, а не падение", function()
    -- Конфиг честен, каталога нет: это уже про загрузку, и потребитель обязан
    -- получить пустой список плюс текст ошибки.
    local tmp = os.tmpname()
    local f = assert(io.open(tmp, "w"))
    f:write("ghost /nonexistent/rig\n")
    f:close()

    local binds, partial = rigload.load("ghost", tmp)
    os.remove(tmp)
    if not partial then error("ожидался текст ошибки", 2) end
    if #binds ~= 0 then error("ожидался пустой набор", 2) end
end)

it("чтение второго рига не тянет модули первого", function()
    -- package.loaded кеширует variables и scheme.current: без сброса второй риг
    -- показал бы чужие значения.
    rigload.load("caelestia")
    local binds, partial = rigload.load("serpantinum")
    if partial then error("второй риг не загрузился: " .. partial, 2) end
    if #binds == 0 then error("второй риг пуст", 2) end
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
