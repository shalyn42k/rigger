local M = {}

M.SWITCHER_KEYS = "SUPER + SHIFT + D"

M.KBM_KEYS = "SUPER + SHIFT + B"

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

function M.default_path()
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local user = xdg .. "/rigger/contract.conf"
    local f = io.open(user, "r")
    if f then f:close() return user end

    local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    return (here or ".") .. "/contract.conf"
end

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

            if by_action[action] then
                f:close()
                error(("contract %s:%d: action %q is declared twice")
                    :format(path, n, action), 2)
            end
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
