-- JSON encoder.
--
-- Hand-rolled because neither cjson nor dkjson is on the system (checked
-- 2026-09-04 on Lua 5.5.1), and a dependency for thirty lines isn't worth it. There's
-- deliberately no decoder: JSON here is the outward boundary, nothing in the
-- project reads it.
local M = {}

-- An explicit null.
--
-- In lua a field with a nil value is a missing field, so "there was no error"
-- can't be told apart from "someone forgot the field". The consumer cares: a
-- missing partial key reads as incomplete output.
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

-- Array or object: a table counts as an array if its keys are 1..n in a row.
-- An empty one goes out as an array: its only consumer here is the list of binds,
-- and an empty set should read as [] rather than {}.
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

    -- Keys are sorted: pairs() gives no order, and a diff of two runs over the same
    -- rigs has to be empty.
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
