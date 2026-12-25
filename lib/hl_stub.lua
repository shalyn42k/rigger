-- A stub of Hyprland's `hl` global for tests on the desk.
--
-- The real `hl` comes from the hyprkcs config provider, and it doesn't exist
-- outside a session. But we need exactly the part of it the ownership registry
-- is built around:
--   * hl.bind(keys, dispatcher, opts) -> HL.Keybind (userdata with :remove())
--   * hl.unbind(keys)
-- Measured on a live session on 2026-09-02 (Hyprland 0.56.2), the stub repeats the
-- observed behavior:
--   * binding the same combo again STACKS rather than replaces (99 -> 187);
--   * :remove() removes the bind (100 -> 99);
--   * unbind(combo) removes the bind by string.
local combo = require("combo")

local M = {}

-- Build a fresh stub. Returns (hl, live, config, calls):
--   live   — the list of live binds in creation order (like `hyprctl binds`)
--   config — the merged result of hl.config(...), so settings can be checked
--            too, not just binds
--   calls  — what a rig asked the compositor to do beyond binding: `on` holds
--            the event subscriptions, `exec` the commands. Autostart is what
--            rigger's entry point intercepts, so a test has to be able to see
--            whether a command reached the compositor or was collected.
function M.new()
    local live = {}
    local config = {}          -- the merged result of every hl.config(...)
    local calls = { on = {}, exec = {} }
    local hl = {}
    local submap = nil         -- the submap being defined, nil outside one

    -- hl.config merges by leaves rather than replacing a branch: apply_rig_colors
    -- sends only general.col and doesn't wipe the rest of general. The stub repeats
    -- that, otherwise a rig override would look like a full replacement of settings.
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

    -- live[i] = { handle = <handle>, keys = <combo string> }. The string is kept
    -- HERE rather than on the handle: a real HL.Keybind is userdata with no data
    -- fields, only methods. The registry isn't allowed to match on handle.keys.
    local function forget(handle)
        for i = #live, 1, -1 do
            if live[i].handle == handle then
                table.remove(live, i)
                return
            end
        end
    end

    -- How a bind looks in the "what it does" column.
    --
    -- The dispatcher arrives already built: hl.dsp.exec_cmd("…") returned a
    -- placeholder whose name together with its arguments is the finished
    -- representation. The leading "dsp." is stripped — it's the same for almost
    -- everyone and only eats column width.
    local function render_dispatcher(d)
        if d == nil then return nil end
        if type(d) == "string" then return d end
        -- A function is printed without its address: tostring gives "function: 0x55…",
        -- and the address changes from run to run — two runs over the same rigs
        -- would give different JSON, and a diff of the output would stop meaning anything.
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

    -- Event subscriptions and "run this now" calls are recorded rather than
    -- swallowed by the automatic placeholder: the handler is kept, so a test can
    -- fire the start event the way the compositor would.
    function hl.on(event, handler)
        calls.on[#calls.on + 1] = { event = event, handler = handler }
    end

    function hl.exec_cmd(cmd)
        calls.exec[#calls.exec + 1] = tostring(cmd)
    end

    -- hl.define_submap(name, [reset,] fn) runs fn at once, and what it binds
    -- belongs to the submap.
    function hl.define_submap(name, reset, fn)
        fn = type(reset) == "function" and reset or fn
        if not fn then return end
        local outer = submap
        submap = name
        local ok, err = pcall(fn)
        submap = outer
        if not ok then error(err, 0) end
    end

    -- A combo is the same combo however it is spaced, ordered or capitalised.
    local function same(keys)
        return combo.normalize(keys):lower()
    end

    function hl.unbind(keys)
        -- The real hl.unbind addresses by combo string. We remove every match: in a
        -- live session one combo can be bound twice (stacking).
        --
        -- A bind removed this way is marked dead: a second :remove() on its handle
        -- has to be an error. What the real hyprkcs does on a double removal hasn't
        -- been checked — the stub deliberately takes the STRICT model so the
        -- registry has to survive it.
        local wanted = same(keys)
        for i = #live, 1, -1 do
            if same(live[i].keys) == wanted then
                live[i].kill()
                table.remove(live, i)
            end
        end
    end

    -- Everything except bind/unbind is automatic: hl.dsp.window.fullscreen{...},
    -- hl.get_active_window(), hl.config{...} and so on. Real bind sets call dozens
    -- of these — the stub hands back a callable placeholder at any depth so the
    -- rig's file loads to the end and we see ALL of its binds.
    -- Arithmetic is needed because sets compute geometry right inside binds:
    -- `win.size.x * (x / 100)` in resize_active_window (caelestia
    -- functions.lua). The placeholder has to survive such expressions, otherwise
    -- the file won't finish loading and some binds stay invisible to the test.
    -- Namespaces of the REAL hl are tables and can't be called. The list was taken
    -- from /usr/share/hypr/stubs/hl.meta.lua (fields like `@field X HL.*Namespace`).
    --
    -- Without this the stub made everything callable, and `hl.dsp.workspace("3")`
    -- passed on the desk while in a live session it broke the whole config file:
    -- "attempt to call a table value (field 'workspace')". Everything after the
    -- failure — workspaces, scratchpads, apps, mouse and the contract — simply
    -- didn't load. The stub has to be stricter than reality here, otherwise it lets
    -- through exactly the class of errors it was written for.
    local NAMESPACES = {
        ["dsp"] = true, ["layout"] = true, ["notification"] = true, ["plugin"] = true,
        ["dsp.cursor"] = true, ["dsp.group"] = true, ["dsp.window"] = true,
        ["dsp.workspace"] = true,
    }

    -- How a call argument ends up in the representation. A nested placeholder is
    -- printed by its name: it isn't data, it's the shape of the call.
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
            -- pairs() gives no order, and the output has to be stable: otherwise
            -- two extractor runs would give different JSON over the same rigs.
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
