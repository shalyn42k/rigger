-- Turns the tab-separated needs that lib/health.sh prints into tables.
--
-- A field can be empty, so the line is split on every tab: a pattern that
-- treats runs of tabs as one separator would shift the fields along.
local M = {}

-- Split a line on tabs, keeping empty fields.
function M.fields(line)
    local out = {}
    for f in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = f end
    return out
end

-- One need from the six fields health_scan prints, starting at `first`.
function M.need(f, first)
    return {
        fatal  = f[first] == "1",
        kind   = f[first + 1] or "",
        value  = f[first + 2] or "",
        how    = f[first + 3] or "",
        effect = f[first + 4] or "",
        detail = f[first + 5] or "",
    }
end

return M
