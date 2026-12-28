local hl_stub = require("hl_stub")
local rigs = require("rigs")

local M = {}

local function load_local(hl, live)
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local path = xdg .. "/hypr-local/hyprland.lua"
    local mine = {}
    local probe = io.open(path, "r")
    if not probe then return mine end
    probe:close()

    local registry = _G.__rig
    if registry then registry.begin(nil) end

    local before, contract = {}, {}
    for _, b in ipairs(live) do
        before[b.handle] = true
        if registry and registry.owner_of and registry.owner_of(b.handle) == "shared" then
            contract[#contract + 1] = b
        end
    end

    local ok, err = pcall(dofile, path)
    for _, b in ipairs(live) do
        if not before[b.handle] then mine[b.handle] = true end
    end

    if #contract > 0 and registry.drop_shared then
        registry.drop_shared()
        registry.own("shared", function()
            for _, b in ipairs(contract) do
                hl.unbind(b.keys)
                hl.bind(b.keys, b.dispatcher, b.opts)
            end
        end)
    end

    return mine, (not ok) and tostring(err) or nil
end

local function sink()
    return {
        read = function(_, format)
            if type(format) == "string" and format:find("a") then return "" end
        end,
        lines = function() return function() end end,
        write = function(self) return self end,
        seek = function() return 0 end,
        flush = function(self) return self end,
        setvbuf = function() return true end,
        close = function() return true end,
    }
end

local function put_gate(gate)
    local function done() return true end
    local stands = {
        { os, "execute", function() return true, "exit", 0 end },
        { os, "remove", done }, { os, "rename", done },
        { os, "tmpname", function() return "/dev/null" end },
        { os, "exit", function() error("os.exit", 0) end },
        { io, "popen", sink }, { io, "output", sink }, { io, "tmpfile", sink },
    }
    for _, s in ipairs(stands) do
        local where, name, stand = s[1], s[2], s[3]
        local real = where[name]
        s.real = real
        where[name] = function(...)
            if gate.shut then return stand(...) end
            return real(...)
        end
    end
    return function()
        for _, s in ipairs(stands) do s[1][s[2]] = s.real end
    end
end

local function autostart(live, calls, gate)
    local binds = { table.unpack(live) }
    gate.shut = true
    pcall(function()
        for _, on in ipairs(calls.on) do
            if on.event == "hyprland.start" then pcall(on.handler) end
        end
    end)
    gate.shut = false
    for i = #live, 1, -1 do live[i] = nil end
    for i, b in ipairs(binds) do live[i] = b end
    return { table.unpack(calls.exec) }
end

function M.load(rig, config, want_starts)
    local entry_rig = rigs.find(rig, config)
    local hl, live, _, calls = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    _G.__rigger = {}
    _G.HOME = os.getenv("HOME")
    _G.is_file_exists = function(path)
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end

    local saved_path = package.path
    local saved_loaded = {}
    for k, v in pairs(package.loaded) do saved_loaded[k] = v end

    package.path = table.concat({
        entry_rig.hypr .. "/?.lua",
        entry_rig.hypr .. "/?/init.lua",
        saved_path,
    }, ";")

    local prefixes = { (os.getenv("HOME") or "") .. "/.config/hypr" }
    local xdg = os.getenv("XDG_CONFIG_HOME")
    if xdg and xdg ~= "" and xdg ~= prefixes[1]:sub(1, -6) then
        prefixes[#prefixes + 1] = xdg .. "/hypr"
    end
    local function redirect(p)
        if type(p) ~= "string" then return p end
        for _, prefix in ipairs(prefixes) do
            if p == prefix or p:sub(1, #prefix + 1) == prefix .. "/" then
                return entry_rig.hypr .. p:sub(#prefix + 1)
            end
        end
        return p
    end
    local function redirect_path(s)
        for _, prefix in ipairs(prefixes) do
            s = s:gsub(prefix:gsub("%p", "%%%0") .. "/", (entry_rig.hypr:gsub("%%", "%%%%")) .. "/")
        end
        return s
    end
    local real = {
        dofile = dofile, loadfile = loadfile, require = require,
        open = io.open, lines = io.lines,
    }
    _G.dofile = function(p, ...) return real.dofile(redirect(p), ...) end
    _G.loadfile = function(p, ...) return real.loadfile(redirect(p), ...) end
    local gate = { shut = false }
    local take_gate = want_starts and put_gate(gate) or function() end
    io.open = function(p, mode, ...)
        if gate.shut and mode ~= nil and mode:find("[wa+]") then return sink() end
        if mode == nil or not mode:find("[wa+]") then p = redirect(p) end
        return real.open(p, mode, ...)
    end
    io.lines = function(p, ...)
        if p ~= nil then p = redirect(p) end
        return real.lines(p, ...)
    end
    _G.require = function(name, ...)
        local before = package.path
        package.path = redirect_path(before)
        local ok, a, b = pcall(real.require, name, ...)
        if package.path == redirect_path(before) then package.path = before end
        if not ok then error(a, 0) end
        return a, b
    end

    local entry = entry_rig.hypr .. "/hyprland.lua"
    local ok, err = pcall(real.dofile, entry)
    local starts = want_starts and autostart(live, calls, gate) or nil
    take_gate()

    _G.dofile, _G.loadfile, _G.require = real.dofile, real.loadfile, real.require
    io.open, io.lines = real.open, real.lines

    local machine, local_error = load_local(hl, live)

    package.path = saved_path
    for k in pairs(package.loaded) do
        if saved_loaded[k] == nil then package.loaded[k] = nil end
    end

    local registry = _G.__rig
    local binds = {}
    for _, b in ipairs(live) do
        local owner = registry and registry.owner_of and registry.owner_of(b.handle)
        owner = owner or (machine[b.handle] and "machine") or "unknown"
        binds[#binds + 1] = { keys = b.keys, render = b.render, owner = owner, submap = b.submap }
    end

    local remaps = {}
    if registry and registry.remaps then
        for _, e in ipairs(registry.remaps(rig)) do
            remaps[#remaps + 1] = {
                from = e.from, to = e.to,
                drop = e.drop or false, applied = e.applied or false,
            }
        end
    end

    local remap_error
    if registry and registry.remap_error then
        remap_error = registry.remap_error(rig)
    end

    return binds, (not ok) and tostring(err) or nil, remaps, remap_error, local_error, starts
end

return M
