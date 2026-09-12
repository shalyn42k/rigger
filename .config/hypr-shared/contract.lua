-- Reading the contract: which combo means which action.
--
-- It lives next to contract-binds.lua rather than in lib/ for one reason: BOTH
-- the compositor at config load AND kbm from the CLI read it. Two copies of the
-- parser would drift apart, and the drift would show up as "the bind is in the
-- list but doesn't fire".
local M = {}

-- The switcher combo. It stays in code and isn't declared in the data: it's the
-- emergency exit, and a file that can get broken shouldn't be able to take it away.
M.SWITCHER_KEYS = "SUPER + SHIFT + D"

-- The keybinds reference combo. Here for the same reason as the switcher: it's a
-- project surface, the same in any rig, not a rig action.
M.KBM_KEYS = "SUPER + SHIFT + B"

-- Normalization must match lib/combo.lua. It has its own copy because inside the
-- compositor package.path points elsewhere, and dragging all of lib in for forty
-- lines is needless coupling.
local ORDER = { SUPER = 1, CTRL = 2, ALT = 3, SHIFT = 4 }
local ALIAS = {
    MOD = "SUPER", WIN = "SUPER", SUPER = "SUPER", META = "SUPER",
    CONTROL = "CTRL", CTRL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT",
}

function M.normalize(s)
    local mods, key = {}, nil
    for raw in tostring(s):gmatch("[^+]+") do
        local part = raw:match("^%s*(.-)%s*$")
        if part ~= "" then
            local as_mod = ALIAS[part:upper()]
            if as_mod then mods[#mods + 1] = as_mod else key = part end
        end
    end
    table.sort(mods, function(a, b) return ORDER[a] < ORDER[b] end)
    if key then mods[#mods + 1] = key end
    return table.concat(mods, " + ")
end

-- The user's contract wins over the project's. The one shipped with rigger is
-- empty on purpose: someone else's rig shouldn't lose its keys to thirteen combos
-- they never asked for.
function M.default_path()
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local user = xdg .. "/rigger/contract.conf"
    local f = io.open(user, "r")
    if f then f:close() return user end

    local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    return (here or ".") .. "/contract.conf"
end

-- An array of { action, keys, opts } in file order.
function M.read(path)
    path = path or M.default_path()
    local f = io.open(path, "r")
    if not f then error("contract: no such file " .. path, 2) end

    local out, n = {}, 0
    local by_action, by_keys = {}, {}
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local action, rest = trimmed:match("^(%S+)%s*=%s*(.+)$")
            if not action then
                f:close()
                error(("contract %s:%d: expected \"<action> = <combo>\", got %q")
                    :format(path, n, trimmed), 2)
            end

            local keys_part, flags_part = rest:match("^(.-)%s*|%s*(.*)$")
            keys_part = keys_part or rest
            local keys = M.normalize(keys_part)

            local opts = {}
            for flag in (flags_part or ""):gmatch("[^,%s]+") do opts[flag] = true end

            -- The same action twice: which combo wins would depend on read order.
            if by_action[action] then
                f:close()
                error(("contract %s:%d: action %q is declared twice")
                    :format(path, n, action), 2)
            end
            -- One combo for two actions: hl.bind stacks, so both would fire.
            if by_keys[keys] then
                f:close()
                error(("contract %s:%d: combo %q is already taken by action %q")
                    :format(path, n, keys, by_keys[keys]), 2)
            end
            if keys == M.SWITCHER_KEYS or keys == M.KBM_KEYS then
                f:close()
                error(("contract %s:%d: %s is the switcher's own combo and can't be taken")
                    :format(path, n, keys), 2)
            end

            by_action[action], by_keys[keys] = true, action
            out[#out + 1] = { action = action, keys = keys, opts = opts }
        end
    end

    f:close()
    return out
end

return M
