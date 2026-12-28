local M = {}

local ORDER = { SUPER = 1, CTRL = 2, ALT = 3, SHIFT = 4 }

local ALIAS = {
    MOD = "SUPER", WIN = "SUPER", SUPER = "SUPER", META = "SUPER",
    CONTROL = "CTRL", CTRL = "CTRL",
    ALT = "ALT", MOD1 = "ALT",
    SHIFT = "SHIFT",
}

function M.normalize(s)
    local mods, key = {}, nil
    for raw in tostring(s):gmatch("[^+]+") do
        local part = raw:match("^%s*(.-)%s*$")
        if part ~= "" then
            local as_mod = ALIAS[part:upper()]
            if as_mod then
                mods[#mods + 1] = as_mod
            else
                key = part
            end
        end
    end

    table.sort(mods, function(a, b) return ORDER[a] < ORDER[b] end)
    if key then mods[#mods + 1] = key end
    return table.concat(mods, " + ")
end

return M
