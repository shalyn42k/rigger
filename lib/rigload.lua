-- Loading a rig's bind set without a compositor.
--
-- The rig's entry point (profiles/<rig>/hypr/hyprland.lua) describes the order
-- itself: the rigbinds.lua prelude on the first line, __rig.begin(<rig>) on the
-- second, the rig's set, the contract last. So the rig needs no manifest — the
-- entry point is the manifest.
--
-- This reads ANY rig, the inactive one included. There's no other way:
-- `hyprctl binds` only shows the rig you're sitting in, and an inactive rig's set
-- isn't loaded anywhere.
local hl_stub = require("hl_stub")
local rigs = require("rigs")

local M = {}

-- This machine's own settings, loaded by the entry point after the rig and before
-- rigger's binds. Read the same way here: after the rig, with no redirect, since
-- it isn't the rig's file.
--
-- Returns the handles it bound, and why it failed or nil.
local function load_local(hl, live)
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local path = xdg .. "/hypr-local/hyprland.lua"
    local mine = {}
    local probe = io.open(path, "r")
    if not probe then return mine end
    probe:close()

    -- Live, no rig is being attributed to by then: these binds get no owner and
    -- no rig's remap table touches them.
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

    -- The entry point loads the contract after this file, so it takes its combos
    -- back. A rig that loaded it itself has it here already: put it on top again,
    -- replacing that set rather than adding a second one.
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

-- A file, or a program's pipe, that is not there: empty to read, and what is
-- written to it goes nowhere, so that a handler goes on.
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

-- While `gate.shut`, the ways from Lua to a program or to a change on the disk do
-- nothing. Put in before the config runs, so a function it keeps in a local is
-- behind the gate too. (io.open is replaced in M.load anyway and asks the gate
-- there.) Returns the function that takes them out.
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

-- What the rig starts: the commands run while its config loaded and those of its
-- hyprland.start handlers, which the stub only records. They are run here to see
-- what they ask for, behind the gate: reading a rig must not start its desktop.
-- What the handlers bind is dropped, so the set read stays the one the config makes.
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
    -- A copy: the machine's own config is read next and may add to the list.
    return { table.unpack(calls.exec) }
end

-- A rig is addressed by NAME, and everything else is asked from the registry —
-- including WHERE its hypr directory is. Gluing the path together here would
-- assume every rig keeps the config at <rig>/hypr, and half of them keep it under
-- .config instead.
--
-- `want_starts`: also return what the rig starts. Its handlers are run for that,
-- so only `rigger check`, `doctor` and a switch to a rig that failed to load ask,
-- under a time limit: a handler that waits for a program or exits would take the
-- keybinds window with it.
function M.load(rig, config, want_starts)
    local entry_rig = rigs.find(rig, config)
    local hl, live, _, calls = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    -- Live this table is entry.lua's. A config asks for it to know that rigger loads
    -- hypr-local (the line `rigger uninstall` prints).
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

    -- The entry point resolves require through ~/.config/hypr — a symlink to the
    -- ACTIVE rig. Point it at the rig being read, otherwise an inactive rig pulls in
    -- the active rig's modules and shows someone else's binds.
    package.path = table.concat({
        entry_rig.hypr .. "/?.lua",
        entry_rig.hypr .. "/?/init.lua",
        saved_path,
    }, ";")

    -- Same problem, by absolute path: plenty of rigs reach their own files as
    -- dofile(HOME .. "/.config/hypr/…") or put that directory into package.path
    -- themselves. Read while another rig is active, that path is the OTHER rig's,
    -- and the dump would show a mix of two rigs. Every way a rig reads a file
    -- during the load is pointed at the rig being read; writes are left alone,
    -- because rigger never writes into a rig.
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
        -- Only undo our rewrite: a module that changed package.path on purpose
        -- keeps its change.
        if package.path == redirect_path(before) then package.path = before end
        if not ok then error(a, 0) end
        return a, b
    end

    local entry = entry_rig.hypr .. "/hyprland.lua"
    local ok, err = pcall(real.dofile, entry)
    -- Still under the redirect: a handler reads the rig's files too.
    local starts = want_starts and autostart(live, calls, gate) or nil
    take_gate()

    _G.dofile, _G.loadfile, _G.require = real.dofile, real.loadfile, real.require
    io.open, io.lines = real.open, real.lines

    local machine, local_error = load_local(hl, live)

    package.path = saved_path
    -- Without the reset the second rig would get the first rig's modules from the cache.
    for k in pairs(package.loaded) do
        if saved_loaded[k] == nil then package.loaded[k] = nil end
    end

    -- The owner comes from the registry. The registry is created by the prelude,
    -- i.e. the entry point's first line: if loading dies before that there are no
    -- owners at all, and then it's more honest to say "unknown" than to attribute
    -- everything to the rig.
    local registry = _G.__rig
    local binds = {}
    for _, b in ipairs(live) do
        local owner = registry and registry.owner_of and registry.owner_of(b.handle)
        owner = owner or (machine[b.handle] and "machine") or "unknown"
        binds[#binds + 1] = { keys = b.keys, render = b.render, owner = owner, submap = b.submap }
    end

    -- What the rig's remap table did. Copied out rather than handed over: these
    -- are the prelude's live entries, and the next load would mutate them under
    -- whoever is still holding the list.
    --
    -- The check for the function is for the installed prelude being older than
    -- this file: the rig dofiles ~/.config/hypr-shared/rigbinds.lua, not the copy
    -- in the repo, and the two can be out of step between an edit and an install.
    local remaps = {}
    if registry and registry.remaps then
        for _, e in ipairs(registry.remaps(rig)) do
            remaps[#remaps + 1] = {
                from = e.from, to = e.to,
                drop = e.drop or false, applied = e.applied or false,
            }
        end
    end

    -- A table the prelude had to refuse. It reverts every rule in the file at
    -- once and says nothing — nothing in the prelude may cost a bind — so an
    -- empty `remaps` above can mean "no rules" or "one typo". Same guard as
    -- above, for the same reason: the installed prelude can be older than this.
    local remap_error
    if registry and registry.remap_error then
        remap_error = registry.remap_error(rig)
    end

    -- A load that dies halfway gives FEWER binds than there are, and silently looks
    -- like "the rig doesn't have this combo" — i.e. like a false difference. The
    -- caller has to see the error.
    return binds, (not ok) and tostring(err) or nil, remaps, remap_error, local_error, starts
end

return M
