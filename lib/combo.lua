-- Bringing a combo string to its canonical form.
--
-- Sets write combos differently: "SUPER+SHIFT+D" in one, "SHIFT + SUPER + D" in
-- another. To Hyprland they're the same; to string comparison they aren't, and
-- without normalization the reference would spread one combo across two table rows
-- and show a difference between rigs that doesn't exist.
local M = {}

-- The order is canonical, not alphabetical: this is how a combo is read out loud.
local ORDER = { SUPER = 1, CTRL = 2, ALT = 3, SHIFT = 4 }

-- Synonyms people use for the same modifiers.
local ALIAS = {
    MOD = "SUPER", WIN = "SUPER", SUPER = "SUPER", META = "SUPER",
    CONTROL = "CTRL", CTRL = "CTRL",
    ALT = "ALT", MOD1 = "ALT",
    SHIFT = "SHIFT",
}

function M.normalize(s)
    local mods, key = {}, nil
    for raw in tostring(s):gmatch("[^+]+") do
        -- A loop variable is constant in Lua 5.5, so trim into our own.
        local part = raw:match("^%s*(.-)%s*$")
        if part ~= "" then
            local as_mod = ALIAS[part:upper()]
            if as_mod then
                mods[#mods + 1] = as_mod
            else
                -- The final key: case matters (grave, Print, XF86*).
                key = part
            end
        end
    end

    table.sort(mods, function(a, b) return ORDER[a] < ORDER[b] end)
    if key then mods[#mods + 1] = key end
    return table.concat(mods, " + ")
end

return M
