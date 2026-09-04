-- contract-binds.lua — кросс-риг контракт (KEYBINDS.md §2.1): одна комба во
-- всех ригах, `rigdo` маршрутизирует её в шелл АКТИВНОГО рига.
--
-- Спека: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
--
-- Владелец — "shared": набор переживает любой свитч. Это не оптимизация, а
-- требование безопасности: сюда входит SUPER+SHIFT+D, то есть сам свитчер.
-- Уедь он вместе с набором рига — и упавшая загрузка нового набора оставила бы
-- систему без способа переключиться обратно.
--
-- Переключать эти бинды не нужно и незачем: `rigdo` читает profiles/active в
-- момент нажатия, поэтому одна и та же комба сама собой означает разное в
-- разных ригах. Это инсайт спеки 2026-07-17, и он остаётся в силе.
--
-- ПОРЯДОК: модуль применяется ПОСЛЕДНИМ, после набора рига. Причина — hl.unbind
-- адресует по строке комбы, без разбора владельца: если набор рига снимает
-- конфликтные комбы перед своими биндами, он снёс бы и контрактный, загрузись
-- контракт раньше. Идя последним и снимая комбу перед своей, он выигрывает
-- всегда.
--
-- То же на свитче: набор нового рига может занять контрактную комбу, поэтому
-- dotprofile переприменяет контракт после загрузки рига.
-- Свой каталог: модуль должен находить соседей независимо от того, куда
-- установлена свистелка.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/?.lua;" .. package.path
-- Сбрасываем кеш модуля перед загрузкой: package.loaded держит копию с
-- прошлого применения, и добавленное в contract.lua поле в ней отсутствует —
-- bind() получил бы nil вместо комбы и уронил всё применение.
package.loaded["contract"] = nil
local contract = require("contract")

local dot   = os.getenv("HOME") .. "/.config/hypr-shared/bin/"
local rigdo = dot .. "rigdo "

-- Снять комбу, затем повесить свою: иначе бинд рига продолжит срабатывать
-- вместе с контрактным (ре-бинд стекается, замерено на живой сессии: 99 -> 187).
local function bind(keys, dispatcher, opts)
    hl.unbind(keys)
    return hl.bind(keys, dispatcher, opts)
end

-- Комбы, которые контракт занял в этот раз, пишем в state: сменив комбу
-- действия, надо снять ПРЕЖНЮЮ, а она известна только по прошлому применению.
-- Само снятие делает bin/kbm apply отдельными вызовами: изнутри этого dofile
-- снятие устаревшей комбы молча не срабатывало, а снаружи результат виден.
local applied_file = (os.getenv("XDG_STATE_HOME")
    or (os.getenv("HOME") .. "/.local/state")) .. "/rigswitch/contract-applied"

local function remember(keys)
    os.execute("mkdir -p '" .. applied_file:gsub("/[^/]+$", "") .. "'")
    local f = io.open(applied_file, "w")
    if not f then return end
    f:write(table.concat(keys, "\n"), "\n")
    f:close()
end

-- Читаем и проверяем ДО того, как что-либо вешать: упади разбор на середине —
-- и сессия осталась бы с половиной контракта.
local entries = contract.read()

-- Снимаем прежний контрактный набор по хендлам. Внутри одного применения:
-- следом он ставится заново, поэтому окна без свитчера не возникает.
--
-- Проверка на наличие функции — для сессии, которая стартовала до её появления:
-- прелюдия грузится один раз при входе, и старая копия про drop_shared не
-- знает. Там сработает откат по строкам в bin/kbm apply.
if __rig.drop_shared then __rig.drop_shared() end

__rig.own("shared", function()
    local applied = {}

    -- Сам свитчер. В данных его НЕТ намеренно: это аварийный выход, и файл,
    -- который можно испортить, не должен уметь его отобрать.
    bind(contract.SWITCHER_KEYS, hl.dsp.exec_cmd(dot .. "dotprofile menu"))
    applied[#applied + 1] = contract.SWITCHER_KEYS

    -- Справочник биндов. Тоже поверхность проекта, а не действие рига: она
    -- одинакова в любом риге и зовётся напрямую, минуя rigdo.
    bind(contract.KBM_KEYS, hl.dsp.exec_cmd(dot .. "kbm ui"))
    applied[#applied + 1] = contract.KBM_KEYS

    -- Остальное — из contract.conf. Что комба делает, решает риг файлом в
    -- своём actions/; здесь только «какая комба означает какое действие».
    for _, entry in ipairs(entries) do
        bind(entry.keys, hl.dsp.exec_cmd(rigdo .. entry.action), entry.opts)
        applied[#applied + 1] = entry.keys
    end

    remember(applied)
end)
