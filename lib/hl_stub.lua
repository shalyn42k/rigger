-- Стаб Hyprland-овского глобала `hl` для тестов на столе.
--
-- Настоящий `hl` даёт config-провайдер hyprkcs, и вне сессии его нет. Но нам
-- нужна ровно та его часть, вокруг которой построен реестр владения:
--   * hl.bind(keys, dispatcher, opts) -> HL.Keybind (userdata с :remove())
--   * hl.unbind(keys)
-- Замерено на живой сессии 2026-09-02 (Hyprland 0.56.2), стаб повторяет
-- наблюдаемое поведение:
--   * повторный bind той же комбы СТЕКАЕТСЯ, а не замещает (99 -> 187);
--   * :remove() снимает бинд (100 -> 99);
--   * unbind(комба) снимает бинд по строке.
local M = {}

-- Собрать свежий стаб. Возвращает (hl, live, config):
--   live   — список живых биндов в порядке создания (как `hyprctl binds`)
--   config — слитый результат hl.config(...), чтобы можно было проверять
--            настройки, а не только бинды
function M.new()
    local live = {}
    local config = {}          -- слитый результат всех hl.config(...)
    local hl = {}

    -- hl.config сливает по листьям, а не заменяет ветку: apply_rig_colors
    -- шлёт только general.col и не сносит остальной general. Стаб повторяет
    -- это, иначе оверрайд рига выглядел бы как полная замена настроек.
    local function deep_merge(dst, src)
        for k, v in pairs(src) do
            if type(v) == "table" and type(dst[k]) == "table" then
                deep_merge(dst[k], v)
            else
                dst[k] = v
            end
        end
    end

    function hl.config(tbl)
        if type(tbl) == "table" then deep_merge(config, tbl) end
    end

    -- live[i] = { handle = <хендл>, keys = <строка комбы> }. Строку держим
    -- ЗДЕСЬ, а не на хендле: настоящий HL.Keybind — userdata, у него нет полей
    -- с данными, только методы. Реестр не имеет права матчить по handle.keys.
    local function forget(handle)
        for i = #live, 1, -1 do
            if live[i].handle == handle then
                table.remove(live, i)
                return
            end
        end
    end

    -- Как бинд выглядит в колонке «что делает».
    --
    -- Диспатчер приходит уже построенным: hl.dsp.exec_cmd("…") вернул заглушку,
    -- чьё имя вместе с аргументами и есть готовое представление. Ведущее "dsp."
    -- срезаем — оно одинаково почти у всех и только съедает ширину колонки.
    local function render_dispatcher(d)
        if d == nil then return nil end
        if type(d) == "string" then return d end
        -- Функцию печатаем без адреса: tostring даёт "function: 0x55…", и адрес
        -- меняется от запуска к запуску — два прогона на одних и тех же ригах
        -- дали бы разный JSON, и diff вывода перестал бы что-либо значить.
        if type(d) == "function" then return "function" end
        local mt = getmetatable(d)
        if mt and mt.__tostring then
            local s = tostring(d):match("^<hl%.(.*)>$") or tostring(d)
            return (s:gsub("^dsp%.", ""))
        end
        return tostring(d)
    end

    function hl.bind(keys, dispatcher, opts)
        local dead = false
        local handle = setmetatable({}, {
            __index = {
                remove = function(self)
                    if dead then
                        error("remove() on a dead keybind: " .. tostring(keys), 2)
                    end
                    dead = true
                    forget(self)
                end,
            },
            __newindex = function()
                error("HL.Keybind is userdata; cannot set fields on it", 2)
            end,
        })
        live[#live + 1] = {
            handle = handle, keys = keys, dispatcher = dispatcher, opts = opts,
            render = render_dispatcher(dispatcher),
            kill = function() dead = true end,
        }
        return handle
    end

    function hl.unbind(keys)
        -- Настоящий hl.unbind адресует по строке комбы. Снимаем все совпадения:
        -- в живой сессии одна комба может быть навешана дважды (стекание).
        --
        -- Снятый так бинд помечается мёртвым: повторный :remove() по его хендлу
        -- обязан быть ошибкой. Что настоящий hyprkcs делает при двойном снятии,
        -- не проверено — стаб намеренно берёт СТРОГУЮ модель, чтобы реестр был
        -- обязан пережить и её.
        for i = #live, 1, -1 do
            if live[i].keys == keys then
                live[i].kill()
                table.remove(live, i)
            end
        end
    end

    -- Всё, кроме bind/unbind, автоматически: hl.dsp.window.fullscreen{...},
    -- hl.get_active_window(), hl.config{...} и прочее. Настоящие наборы биндов
    -- зовут десятки таких — стаб отдаёт вызываемую заглушку на любую глубину,
    -- чтобы файл рига догрузился до конца и мы увидели ВСЕ его бинды.
    -- Арифметика нужна потому, что наборы считают геометрию прямо в биндах:
    -- `win.size.x * (x / 100)` в resize_active_window (caelestia
    -- functions.lua). Заглушка обязана пережить такие выражения,
    -- иначе файл не догрузится и часть биндов останется невидимой тесту.
    -- Пространства имён РЕАЛЬНОГО hl — таблицы, вызвать их нельзя. Список снят
    -- с /usr/share/hypr/stubs/hl.meta.lua (поля вида `@field X HL.*Namespace`).
    --
    -- Без этого стаб делал вызываемым всё подряд, и `hl.dsp.workspace("3")`
    -- проходил на столе, а в живой сессии ронял весь файл конфига:
    -- "attempt to call a table value (field 'workspace')". Всё, что шло после
    -- падения — воркспейсы, скретчпады, приложения, мышь и контракт — просто
    -- не грузилось. Стаб обязан быть строже реальности в этом месте, иначе он
    -- пропускает ровно тот класс ошибок, ради которого написан.
    local NAMESPACES = {
        ["dsp"] = true, ["layout"] = true, ["notification"] = true, ["plugin"] = true,
        ["dsp.cursor"] = true, ["dsp.group"] = true, ["dsp.window"] = true,
        ["dsp.workspace"] = true,
    }

    -- Как аргумент вызова попадает в представление. Вложенная заглушка
    -- печатается своим именем: это не данные, а форма вызова.
    local function show(v)
        local t = type(v)
        if t == "string" then return v end
        if t == "number" or t == "boolean" then return tostring(v) end
        if t == "table" then
            local mt = getmetatable(v)
            if mt and mt.__tostring then return tostring(v) end
            local parts = {}
            for k, item in pairs(v) do
                parts[#parts + 1] = tostring(k) .. "=" .. show(item)
            end
            -- pairs() порядка не даёт, а вывод обязан быть стабильным: иначе
            -- два прогона извлекателя дадут разный JSON на одних и тех же ригах.
            table.sort(parts)
            return "{" .. table.concat(parts, ", ") .. "}"
        end
        return "<" .. t .. ">"
    end

    local function auto(name)
        local mt
        local function arith() return auto(name .. "<arith>") end
        mt = {
            __index = function(_, key) return auto(name .. "." .. tostring(key)) end,
            __call = function(_, ...)
                if NAMESPACES[name] then
                    error(("attempt to call a table value (field '%s')")
                        :format(name:match("[^.]+$") or name), 2)
                end
                local args = {}
                for i = 1, select("#", ...) do
                    args[i] = show((select(i, ...)))
                end
                return auto(name .. "(" .. table.concat(args, ", ") .. ")")
            end,
            __tostring = function() return "<hl." .. name .. ">" end,
            __add = arith, __sub = arith, __mul = arith, __div = arith,
            __mod = arith, __pow = arith, __unm = arith, __idiv = arith,
            __concat = function() return name end,
            __len = function() return 0 end,
        }
        return setmetatable({}, mt)
    end
    setmetatable(hl, {
        __index = function(_, key) return auto(tostring(key)) end,
    })

    return hl, live, config
end

return M
