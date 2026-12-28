local combo = require("combo")

local M = {}

function M.read(path)
    local out = {}
    local f = io.open(path, "r")
    if not f then return out end

    local n = 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local action, keys = trimmed:match("^(%S+)%s+(.+)$")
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
