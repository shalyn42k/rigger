local rigs = require("rigs")

local M = {}

local DIRECTIVES = { rigs = true, active = true, dotfiles = true }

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
    return capture("test -d " .. quote(path) .. " && echo y") == "y"
end

local function config_home()
    return os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
end

local function state_dir()
    local base = os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")
    return base .. "/rigger"
end

function M.dir(name)
    return config_home() .. "/rigger/rigs/" .. name
end

local function read_lines(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()
    return lines
end

local function write_lines(path, lines)
    local f, why = io.open(path, "w")
    if not f then
        error(("couldn't write %s: %s"):format(path, tostring(why)), 0)
    end
    if #lines > 0 then
        local wrote, werr = f:write(table.concat(lines, "\n"), "\n")
        if not wrote then
            f:close()
            error(("couldn't write %s: %s"):format(path, tostring(werr)), 0)
        end
    end
    local closed, cerr = f:close()
    if not closed then
        error(("couldn't write %s: %s"):format(path, tostring(cerr)), 0)
    end
end

local function commit(path, lines)
    local tmp = path .. ".rigreg-new"
    local wrote, werr = pcall(write_lines, tmp, lines)
    if not wrote then
        os.remove(tmp)
        error(werr, 0)
    end

    local ok, err = pcall(rigs.list, tmp)
    if not ok then
        os.remove(tmp)
        error("the edit would make the registry unreadable: "
            .. tostring(err):gsub("^.-:%d+: ", ""), 0)
    end

    local moved, why = os.rename(tmp, path)
    if not moved then
        os.remove(tmp)
        error(("couldn't replace %s: %s"):format(path, tostring(why)), 0)
    end
end

local function key_of(line)
    local trimmed = rigs.strip_comment(line):match("^%s*(.-)%s*$")
    if trimmed == "" then return nil end
    local key = trimmed:match("^(.-)%s*=")
    if not key or key == "" or DIRECTIVES[key] then return nil end
    return key
end

local function value_of(line)
    local value = rigs.strip_comment(line):match("=%s*(.-)%s*$") or ""
    return (value:gsub("^~", os.getenv("HOME") or ""))
end

local function has_folder(dir, real)
    local pipe = io.popen("for d in " .. quote(dir) .. "/* " .. quote(dir) .. "/.[!.]*; do readlink -f -- \"$d\"; done 2>/dev/null")
    if not pipe then return false end
    local found = false
    for line in pipe:lines() do
        if line == real then found = true end
    end
    pipe:close()
    return found
end

function M.is_explicit(name, conf)
    local lines = read_lines(conf or rigs.config_path()) or {}
    for _, line in ipairs(lines) do
        if key_of(line) == name then return true end
    end
    return false
end

local function check_name(name)
    if not name or name == "" then
        error("a rig needs a name", 0)
    end
    if name:sub(1, 1) == "-" then
        error(("%q can't be a rig name: it can't start with \"-\", which `rigger switch` reads as an option"):format(name), 0)
    end
    if name:find("=", 1, true) or name:find("\n", 1, true) then
        error(("%q can't be a rig name: a rigs.conf line is \"<name> = <path>\", so a name carrying an = or a newline can't be written as one"):format(name), 0)
    end
    if name:find("/", 1, true) or name == "." or name == ".." then
        error(("%q can't be a rig name: the name is also the directory name under ~/.config/rigger/rigs/"):format(name), 0)
    end
    if DIRECTIVES[name] then
        error(("%q is a rigs.conf directive, not a rig name"):format(name), 0)
    end
end

local function absolute(path)
    local first = path:sub(1, 1)
    if first == "/" or first == "~" then return path end
    return rigs.realpath(path)
end

local function basename(path)
    local trimmed = (path:gsub("/+$", ""))
    return trimmed:match("([^/]+)$") or trimmed
end

function M.has_old_config(path)
    local top = io.open(path .. "/hyprland.conf", "r")
    if top then top:close() return true end
    local pipe = io.popen("find -L " .. quote(path) .. [[ -mindepth 1 -maxdepth 4 \( -name '.*' ! -name .config -o -name node_modules \) -prune -o -type f -path '*/hypr/hyprland.conf' -print -quit 2>/dev/null]])
    if not pipe then return false end
    local found = pipe:read("l")
    pipe:close()
    return found ~= nil
end

function M.add(path, conf, name, config)
    conf = conf or rigs.config_path()
    if not path or path == "" then
        error("usage: rigs add <path to a rig>", 0)
    end

    path = absolute(path)
    name = name or basename(path)
    check_name(name)

    local value = path
    if config then
        value = path:gsub("/+$", "") .. "/./" .. config
        local rig, why = rigs.resolve((value:gsub("^~", os.getenv("HOME") or "")))
        if not rig then error(why, 0) end
    elseif not rigs.find_hypr(path) then
        if M.has_old_config(path) then
            error(("%s is written in the old hyprland.conf format, which Hyprland 0.57 and later no longer read: port it to lua (hyprland.lua) first"):format(path), 0)
        end
        error(("%s is not a rig: no hypr/hyprland.lua in it (three levels down), and no hyprland.lua at its top"):format(path), 0)
    end

    local lines = read_lines(conf)
    if lines then
        local listed = {}
        for _, rig in ipairs(rigs.list(conf)) do
            if rig.name == name then
                error(("a rig called %q is already declared in %s"):format(name, conf), 0)
            end
            listed[rig.name] = true
        end
        local real = rigs.realpath((path:gsub("^~", os.getenv("HOME") or "")))
        for n, l in ipairs(lines) do
            local key = key_of(l)
            if key and not listed[key] and (key == name or rigs.realpath((rigs.split(value_of(l)))) == real) then
                error(("line %d of %s is about this rig already, and it can't be used: %s\n  Take it off the list, then add the rig again: rigger rigs remove '%s'")
                    :format(n, conf, l:match("^%s*(.-)%s*$"), (key:gsub("'", "'\\''"))), 0)
            end
        end
    else
        os.execute("mkdir -p " .. quote(conf:match("^(.*)/[^/]+$") or "."))
        lines = {
            "# Rigger — the rigs this machine knows about.",
            "#   <Name> = <path>   one rig, named as written",
            "#   rigs = <folder>   every rig inside that folder, named after its own",
            "#   <Name> = <path>/./<folder>   the rig's Hyprland config is in this folder of it",
        }
    end

    local line = ("%s = %s"):format(name, value)
    if line:find("%c") or rigs.strip_comment(line) ~= line then
        error(("%s can't be written in %s: rename the folder, a \"#\" after a space starts a comment there"):format(value, conf), 0)
    end
    lines[#lines + 1] = line
    commit(conf, lines)
    return name
end

function M.remove(name, conf)
    conf = conf or rigs.config_path()
    local lines = read_lines(conf)
    if not lines then error(("there is no list of rigs yet: %s"):format(conf), 0) end

    local listed = rigs.list(conf)
    local folder
    for _, rig in ipairs(listed) do
        if rig.name == name then folder = rig.path end
    end
    local usable = folder ~= nil
    local kept = {}
    for _, line in ipairs(lines) do
        if key_of(line) == name then
            folder = folder or rigs.split(value_of(line))
        else
            kept[#kept + 1] = line
        end
    end
    if not folder then
        error(("there is no rig called %q; see the list: rigger doctor"):format(name), 0)
    end

    local real = rigs.realpath(folder)
    for n, line in ipairs(usable and lines or {}) do
        local clean = rigs.strip_comment(line)
        if clean:match("^%s*rigs%s*=") and rigs.find_hypr(folder) and has_folder(value_of(line), real) then
            local out = {
                ("%q comes from line %d of %s, which takes every rig in a folder: %s")
                    :format(name, n, conf, clean:match("^%s*(.-)%s*$")),
                "  Either move that rig out of the folder, or replace the line with one for each rig you keep:",
            }
            for _, rig in ipairs(listed) do
                if rigs.realpath(rig.path) ~= real and has_folder(value_of(line), rigs.realpath(rig.path)) then
                    out[#out + 1] = ("    %s = %s"):format(rig.name, rig.value)
                end
            end
            error(table.concat(out, "\n"), 0)
        end
    end
    commit(conf, kept)
    return folder
end

function M.rename(old, new, conf)
    conf = conf or rigs.config_path()
    check_name(new)
    if old == new then return end

    local found
    for _, rig in ipairs(rigs.list(conf)) do
        if rig.name == new then
            error(("a rig called %q is already declared in %s"):format(new, conf), 0)
        end
        if rig.name == old then found = rig end
    end
    if not found then
        error(("no rig called %q is declared in %s"):format(old, conf), 0)
    end

    local lines = read_lines(conf) or {}
    local hit = false
    for i, line in ipairs(lines) do
        if key_of(line) == old then
            local _, comment = rigs.strip_comment(line)
            lines[i] = ("%s = %s%s"):format(new, found.value, comment)
            hit = true
            break
        end
    end
    if not hit then
        lines[#lines + 1] = ("%s = %s"):format(new, found.value)
    end
    commit(conf, lines)

    local from = M.dir(old)
    local to   = M.dir(new)
    if is_dir(from) then os.execute("mv -n " .. quote(from) .. " " .. quote(to)) end

    local active = read_lines(state_dir() .. "/active")
    if active and active[1] == old then
        active[1] = new
        local path = state_dir() .. "/active"
        local tmp = path .. ".rigreg-new"
        local wrote, werr = pcall(write_lines, tmp, active)
        local moved, why
        if wrote then moved, why = os.rename(tmp, path) end
        if not moved then
            os.remove(tmp)
            error(wrote and ("couldn't replace %s: %s"):format(path, tostring(why)) or werr, 0)
        end
    end
end

local function exclude_path(name)
    return M.dir(name) .. "/exclude"
end

local function entries_of(lines)
    local out = {}
    for _, line in ipairs(lines) do
        local e = line:match("^%s*(.-)%s*$")
        if e ~= "" and not e:match("^#") then out[#out + 1] = e end
    end
    return out
end

function M.exclude(name, dir, conf)
    if not dir or dir == "" then error("usage: rigs exclude <rig> <directory>", 0) end
    rigs.find(name, (conf or rigs.config_path()))

    local lines = read_lines(exclude_path(name)) or {}
    for _, e in ipairs(entries_of(lines)) do
        if e == dir then return entries_of(lines) end
    end

    lines[#lines + 1] = dir
    os.execute("mkdir -p " .. quote(M.dir(name)))
    write_lines(exclude_path(name), lines)
    return entries_of(lines)
end

function M.include(name, dir, conf)
    if not dir or dir == "" then error("usage: rigs include <rig> <directory>", 0) end
    rigs.find(name, (conf or rigs.config_path()))

    local lines = read_lines(exclude_path(name))
    if not lines then return {} end

    local kept = {}
    for _, line in ipairs(lines) do
        if line:match("^%s*(.-)%s*$") ~= dir then kept[#kept + 1] = line end
    end
    write_lines(exclude_path(name), kept)
    return entries_of(kept)
end

function M.entries(conf)
    conf = (conf or rigs.config_path())
    local out = {}
    for _, rig in ipairs(rigs.list(conf)) do
        local excluded = {}
        for name in pairs(rigs.excluded(rig.name)) do excluded[#excluded + 1] = name end
        table.sort(excluded)

        out[#out + 1] = {
            name     = rig.name,
            path     = rig.path,
            hypr     = rig.hypr,
            explicit = M.is_explicit(rig.name, conf),
            exclude  = excluded,
            links    = rigs.links(rig),
        }
    end
    return out
end

return M
