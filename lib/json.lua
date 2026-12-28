local M = {}

M.null = setmetatable({}, { __tostring = function() return "null" end })

local ESCAPES = {
    ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
    ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local function quote(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        return ESCAPES[c] or ("\\u%04x"):format(c:byte())
    end) .. '"'
end

local function is_array(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    for i = 1, n do
        if t[i] == nil then return false end
    end
    return true
end

function M.encode(v)
    local t = type(v)
    if v == nil then return "null" end
    if t == "boolean" then return tostring(v) end
    if t == "number" then return tostring(v) end
    if t == "string" then return quote(v) end
    if v == M.null then return "null" end
    if t ~= "table" then
        error("json: can't encode a value of type " .. t, 2)
    end

    if is_array(v) then
        local out = {}
        for i = 1, #v do out[i] = M.encode(v[i]) end
        return "[" .. table.concat(out, ",") .. "]"
    end

    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local out = {}
    for i, k in ipairs(keys) do
        out[i] = quote(k) .. ":" .. M.encode(v[k])
    end
    return "{" .. table.concat(out, ",") .. "}"
end

return M
