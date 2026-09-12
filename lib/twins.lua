-- Reading a rig's twins file.
--
-- A line "<action> <combo>" means: this rig doesn't have the contract action
-- <action> on the contract combo, but the action itself exists — on this combo.
-- Two rigs declaring the same name are twins. Growth is linear: a third rig writes
-- its own lines and doesn't look at anyone.
--
-- The map is built combo -> action because that's how it gets asked: the
-- extractor walks the binds and asks about each combo.
local combo = require("combo")

local M = {}

function M.read(path)
    local out = {}
    local f = io.open(path, "r")
    -- No file means the rig has no twins. A normal state, not an error.
    if not f then return out end

    local n = 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local action, keys = trimmed:match("^(%S+)%s+(.+)$")
            -- Silently skipping a typo would mean losing a declared twin: the
            -- reference would say "no such action" when there is one.
            if not action then
                f:close()
                error(("twins %s:%d: expected \"<action> <combo>\", got %q")
                    :format(path, n, trimmed), 2)
            end
            out[combo.normalize(keys)] = action
        end
    end

    f:close()
    return out
end

return M
