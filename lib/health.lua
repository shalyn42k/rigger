local M = {}

function M.fields(line)
    local out = {}
    for f in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = f end
    return out
end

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
