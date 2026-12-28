local M = {}

local SERVICE_DIRS = { actions = true, patches = true, theme = true,
                       rigger = true, ["hypr-shared"] = true }

local DIRECTIVES = { rigs = true, active = true, dotfiles = true }

local MAX_DEPTH = 3

local function expand(path)
    local home = os.getenv("HOME") or ""
    return (path:gsub("^~", home))
end

function M.strip_comment(line)
    local at = line:find("^#") or line:find("[ \t]#")
    if not at then return line, "" end
    local clean = line:sub(1, at - 1):match("^(.-)%s*$")
    return clean, line:sub(#clean + 1)
end

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function capture(cmd)
    local pipe = io.popen(cmd, "r")
    if not pipe then return nil end
    local out = pipe:read("a") or ""
    pipe:close()
    return (out:gsub("%s+$", ""))
end

local function is_dir(path)
    local f = io.open(path, "r")
    if f then
        local _, err = f:read(1)
        f:close()
        if err == nil then return false end
    end
    return capture("test -d " .. quote(path) .. " && echo y") == "y"
end

local function is_file(path)
    local f = io.open(path, "r")
    if not f then return false end
    local _, err = f:read(0)
    f:close()
    return err == nil
end

function M.realpath(path)
    return capture("readlink -f -- " .. quote(path)) or path
end

local function is_symlink(path)
    return capture("test -L " .. quote(path) .. " && echo y") == "y"
end

function M.config_path()
    local xdg = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
    return xdg .. "/rigger/rigs.conf"
end

function M.find_hypr(path)
    local shallowest
    local function probe(dir, depth)
        if shallowest or depth > MAX_DEPTH then return end
        if is_file(dir .. "/hypr/hyprland.lua") then
            shallowest = dir .. "/hypr"
            return
        end
        if depth == 1 and is_file(dir .. "/hyprland.lua") then
            shallowest = dir
            return
        end
        if depth == MAX_DEPTH then return end
        local listing = capture("ls -1A " .. quote(dir) .. " 2>/dev/null") or ""
        local names = {}
        for name in listing:gmatch("[^\n]+") do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            if name ~= "node_modules" and (name == ".config" or name:sub(1, 1) ~= ".") then
                local sub = dir .. "/" .. name
                if is_dir(sub) then probe(sub, depth + 1) end
            end
        end
    end
    probe(path, 1)
    return shallowest
end

function M.split(value)
    local at = value:find("/./", 1, true)
    if not at then return value end
    return value:sub(1, at - 1), value:sub(at + 3)
end

function M.resolve(value)
    local dir, rest = M.split(value)
    if not rest then
        local hypr = M.find_hypr(dir)
        if not hypr then
            return nil, "no hypr/hyprland.lua (or hyprland.lua at the top) found in " .. dir, dir
        end
        return { path = dir, hypr = hypr, root = hypr == dir and dir or hypr:match("^(.*)/[^/]+$") }
    end

    local folder, up = "", false
    for part in rest:gmatch("[^/]+") do
        if part == ".." then up = true end
        if part ~= "." then folder = folder .. "/" .. part end
    end
    local hypr = dir .. folder
    if not is_file(hypr .. "/hyprland.lua") then
        return nil, "no hyprland.lua in " .. hypr, dir
    end
    local real = M.realpath(dir) .. "/"
    if up or (M.realpath(hypr) .. "/"):sub(1, #real) ~= real then
        return nil, "its config folder leads out of the rig: " .. hypr, dir
    end
    return { path = dir, hypr = hypr, root = hypr:match("/hypr$") and folder ~= "" and hypr:match("^(.*)/hypr$") or "" }
end

function M.list(path)
    local given = path
    path = path or M.config_path()
    local f = io.open(path, "r")
    if not f then
        if not given or path == M.config_path() then return {}, {} end
        error("rigs: no config at " .. path, 2)
    end

    local out, problems = {}, {}
    local by_real, explicit, dashed, taken = {}, {}, {}, {}
    local n = 0

    local function add(name, dir, from_scan)
        if name:sub(1, 1) == "-" then
            dashed[#dashed + 1] = { name = name, dir = dir }
            return
        end
        local rig, why, broken = M.resolve(dir)
        if not rig then
            if from_scan then return end
            problems[#problems + 1] = ("rig %q: %s"):format(name, why)
            if broken == dir then return end
            local real = M.realpath(broken)
            local seen = by_real[real]
            taken[real] = true
            if seen and seen.from_scan then
                for i, r in ipairs(out) do
                    if r == seen.rig then table.remove(out, i) break end
                end
                by_real[real] = nil
            end
            return
        end

        rig.name, rig.value = name, dir
        dir = rig.path
        local real = M.realpath(dir)
        if from_scan and taken[real] then return end
        local seen = by_real[real]
        if seen then
            local replace = (not from_scan and not explicit[seen.name])
                or (from_scan and seen.from_scan and is_symlink(seen.path) and not is_symlink(dir))
            if not replace then return end
            for i, r in ipairs(out) do
                if r == seen.rig then table.remove(out, i) break end
            end
        end

        rig.from_scan = from_scan
        out[#out + 1] = rig
        by_real[real] = { name = name, path = dir, rig = rig, from_scan = from_scan }
        if not from_scan then explicit[name] = true end
    end

    for line in f:lines() do
        n = n + 1
        local trimmed = M.strip_comment(line):match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            local key, value = trimmed:match("^(.-)%s*=%s*(.+)$")
            if not key or key == "" then
                f:close()
                error(("rigs %s:%d: expected \"<name> = <path>\", got %q")
                    :format(path, n, trimmed), 2)
            end
            value = expand(value)

            if key == "rigs" then
                local names = capture("ls -1A " .. quote(value) .. " 2>/dev/null") or ""
                local subs = {}
                for name in names:gmatch("[^\n]+") do subs[#subs + 1] = name end
                table.sort(subs)
                for _, name in ipairs(subs) do
                    local dir = value .. "/" .. name
                    if is_dir(dir) then add(name, dir, true) end
                end
            elseif not DIRECTIVES[key] then
                add(key, value, false)
            end
        end
    end

    f:close()
    for _, d in ipairs(dashed) do
        local rig = M.resolve(d.dir)
        if rig and not by_real[M.realpath(rig.path)] then
            problems[#problems + 1] =
                ('rig "%s": a name can\'t start with "-"; give it another on a line of its own: <name> = %s')
                    :format(d.name, d.dir)
        end
    end
    for _, rig in ipairs(out) do rig.from_scan = nil end
    return out, problems
end

function M.find(name, config)
    for _, rig in ipairs(M.list(config)) do
        if rig.name == name then return rig end
    end
    error(("rigs: rig %q is not declared in %s"):format(name, config or M.config_path()), 2)
end

function M.path(name, config)
    return M.find(name, config).path
end

function M.links(rig)
    local out = {}
    if rig.root == "" then return out end
    local excluded = M.excluded(rig.name)
    local names = capture("ls -1A " .. quote(rig.root) .. " 2>/dev/null") or ""
    for name in names:gmatch("[^\n]+") do
        if name ~= "hypr"
            and name:sub(1, 1) ~= "."
            and not SERVICE_DIRS[name]
            and not excluded[name]
            and is_dir(rig.root .. "/" .. name)
        then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end

function M.excluded(name)
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    local set = {}
    local f = io.open(xdg .. "/rigger/rigs/" .. name .. "/exclude", "r")
    if not f then return set end
    for line in f:lines() do
        local entry = line:match("^%s*(.-)%s*$")
        if entry ~= "" and not entry:match("^#") then set[entry] = true end
    end
    f:close()
    return set
end

return M
