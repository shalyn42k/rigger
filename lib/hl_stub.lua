local combo = require("combo")

local M = {}

function M.new()
    local live = {}
    local config = {}
    local calls = { on = {}, exec = {} }
    local hl = {}
    local submap = nil

    local function deep_merge(dst, src)
        for k, v in pairs(src) do
            if type(v) == "table" and type(dst[k]) == "table" then
                deep_merge(dst[k], v)
            else
                dst[k] = v
            end
        end
    end

    function hl.config(tbl)
        if type(tbl) == "table" then deep_merge(config, tbl) end
    end

    local function forget(handle)
        for i = #live, 1, -1 do
            if live[i].handle == handle then
                table.remove(live, i)
                return
            end
        end
    end

    local function render_dispatcher(d)
        if d == nil then return nil end
        if type(d) == "string" then return d end
        if type(d) == "function" then return "function" end
        local mt = getmetatable(d)
        if mt and mt.__tostring then
            local s = tostring(d):match("^<hl%.(.*)>$") or tostring(d)
            return (s:gsub("^dsp%.", ""))
        end
        return tostring(d)
    end

    function hl.bind(keys, dispatcher, opts)
        local dead = false
        local handle = setmetatable({}, {
            __index = {
                remove = function(self)
                    if dead then
                        error("remove() on a dead keybind: " .. tostring(keys), 2)
                    end
                    dead = true
                    forget(self)
                end,
            },
            __newindex = function()
                error("HL.Keybind is userdata; cannot set fields on it", 2)
            end,
        })
        live[#live + 1] = {
            handle = handle, keys = keys, dispatcher = dispatcher, opts = opts,
            render = render_dispatcher(dispatcher), submap = submap,
            kill = function() dead = true end,
        }
        return handle
    end

    function hl.on(event, handler)
        calls.on[#calls.on + 1] = { event = event, handler = handler }
    end

    function hl.exec_cmd(cmd)
        calls.exec[#calls.exec + 1] = tostring(cmd)
    end

    function hl.define_submap(name, reset, fn)
        fn = type(reset) == "function" and reset or fn
        if not fn then return end
        local outer = submap
        submap = name
        local ok, err = pcall(fn)
        submap = outer
        if not ok then error(err, 0) end
    end

    local function same(keys)
        return combo.normalize(keys):lower()
    end

    function hl.unbind(keys)
        local wanted = same(keys)
        for i = #live, 1, -1 do
            if same(live[i].keys) == wanted then
                live[i].kill()
                table.remove(live, i)
            end
        end
    end

    local NAMESPACES = {
        ["dsp"] = true, ["layout"] = true, ["notification"] = true, ["plugin"] = true,
        ["dsp.cursor"] = true, ["dsp.group"] = true, ["dsp.window"] = true,
        ["dsp.workspace"] = true,
    }

    local function show(v)
        local t = type(v)
        if t == "string" then return v end
        if t == "number" or t == "boolean" then return tostring(v) end
        if t == "table" then
            local mt = getmetatable(v)
            if mt and mt.__tostring then return tostring(v) end
            local parts = {}
            for k, item in pairs(v) do
                parts[#parts + 1] = tostring(k) .. "=" .. show(item)
            end
            table.sort(parts)
            return "{" .. table.concat(parts, ", ") .. "}"
        end
        return "<" .. t .. ">"
    end

    local function auto(name)
        local mt
        local function arith() return auto(name .. "<arith>") end
        mt = {
            __index = function(_, key) return auto(name .. "." .. tostring(key)) end,
            __call = function(_, ...)
                if NAMESPACES[name] then
                    error(("attempt to call a table value (field '%s')")
                        :format(name:match("[^.]+$") or name), 2)
                end
                local args = {}
                for i = 1, select("#", ...) do
                    args[i] = show((select(i, ...)))
                end
                return auto(name .. "(" .. table.concat(args, ", ") .. ")")
            end,
            __tostring = function() return "<hl." .. name .. ">" end,
            __add = arith, __sub = arith, __mul = arith, __div = arith,
            __mod = arith, __pow = arith, __unm = arith, __idiv = arith,
            __concat = function() return name end,
            __len = function() return 0 end,
        }
        return setmetatable({}, mt)
    end
    setmetatable(hl, {
        __index = function(_, key) return auto(tostring(key)) end,
    })

    return hl, live, config, calls
end

return M
