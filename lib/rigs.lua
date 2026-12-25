-- The rig registry — the only place where the project knows where rigs live.
--
-- The format is "key = value":
--   rigs = <folder>   scan it; every subfolder that is a rig becomes one,
--                     named after the subfolder. May repeat.
--   <Name> = <path>   a single rig, named as written (spaces allowed).
--
-- A folder is a rig if hypr/hyprland.lua can be found inside it, no deeper than
-- three levels, or if it has a hyprland.lua of its own at the top. That's what
-- lets rigger take a rig as it is: someone keeps the config at the top level,
-- someone else inside a dotfiles repo's .config, and a single-config repository
-- is often nothing but hyprland.lua with the app configs next to it.
--
-- The config is looked up through XDG; the example in the project is the
-- fallback, so a fresh clone reads as "no rigs declared" instead of failing.
local M = {}

-- Service directories of rigger itself: they sit next to the rig's config
-- directories but must never be linked into ~/.config.
local SERVICE_DIRS = { actions = true, patches = true, theme = true,
                       rigger = true, ["hypr-shared"] = true }   -- rigger's own places in ~/.config

-- Keys that mean something to rigger rather than naming a rig. `rigs` scans a
-- folder; `active` and `dotfiles` are left over from the layout before rigger
-- had its own state directory; they are read only for the old layout.
local DIRECTIVES = { rigs = true, active = true, dotfiles = true }

-- How deep hypr/ may hide inside the folder someone named. Three covers
-- <rig>/hypr, <repo>/.config/hypr and <repo>/dots/.config/hypr; deeper than that
-- a "rig" is more likely a vendored copy of someone else's config.
local MAX_DEPTH = 3

local function expand(path)
    local home = os.getenv("HOME") or ""
    return (path:gsub("^~", home))
end

-- Splits a line into (the line without its comment, the comment). A "#" at the
-- start of the line, or after a space or a tab, starts a comment that runs to the
-- end; a "#" inside a word stays (a path like ~/dots#2). The whitespace before a
-- comment belongs to the comment, so the first part has no trailing whitespace.
-- Same rule as rigs__strip_comment in lib/rigs.sh.
function M.strip_comment(line)
    local at = line:find("^#") or line:find("[ \t]#")
    if not at then return line, "" end
    local clean = line:sub(1, at - 1):match("^(.-)%s*$")
    return clean, line:sub(#clean + 1)
end

-- Shell quoting for the few places where we have to ask the system: paths come
-- from a config a human edits, and they can contain anything.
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
    -- A directory can't be opened for reading as a file on Linux, and io.open on
    -- one fails with EISDIR — which is exactly what tells them apart.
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

-- Where to look for the config. The user's one wins; the project's example is
-- the fallback so the repository works right after cloning.
function M.config_path()
    local xdg = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
    local user = xdg .. "/rigger/rigs.conf"
    if is_file(user) then return user end

    local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    return (here or ".") .. "/../rigs.conf.example"
end

-- The hypr directory inside a rig folder, or nil.
--
-- The shallowest match wins: a rig usually has its config at the top, and
-- anything deeper is more likely a vendored copy. Hidden directories are skipped
-- except .config, which is where half the dotfiles repositories keep everything.
function M.find_hypr(path)
    local shallowest
    local function probe(dir, depth)
        if shallowest or depth > MAX_DEPTH then return end
        if is_file(dir .. "/hypr/hyprland.lua") then
            shallowest = dir .. "/hypr"
            return
        end
        -- Only the folder that was named: deeper down, a bare hyprland.lua is a
        -- greeter's, a dev session's or a vendored example far more often than
        -- the desktop itself.
        if depth == 1 and is_file(dir .. "/hyprland.lua") then
            shallowest = dir
            return
        end
        if depth == MAX_DEPTH then return end
        -- -A, not plain -1: half the dotfiles repositories keep everything under
        -- .config, and a plain listing never shows it.
        local listing = capture("ls -1A " .. quote(dir) .. " 2>/dev/null") or ""
        local names = {}
        for name in listing:gmatch("[^\n]+") do names[#names + 1] = name end
        -- Sorted, so the answer doesn't depend on the order the filesystem
        -- happens to return — and so the bash implementation can match it.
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

local function entry_for(name, path)
    local hypr = M.find_hypr(path)
    if not hypr then return nil end
    return {
        name = name,
        path = path,
        hypr = hypr,
        -- A config at the top of the folder is its own root: what the rig hands
        -- over is its subfolders. Its parent would be the folder of rigs, and
        -- every neighbouring rig would land in ~/.config.
        root = hypr == path and path or hypr:match("^(.*)/[^/]+$"),
    }
end

-- Every rig declared in the config, in file order.
--
-- Returns (list, problems). A problem is a declared folder that isn't a rig: it
-- has to be said out loud, otherwise a typo in the config looks like a rig that
-- simply has no binds.
function M.list(path)
    path = path or M.config_path()
    local f = io.open(path, "r")
    if not f then
        error("rigs: no config at " .. path, 2)
    end

    local out, problems = {}, {}
    local by_real, explicit, dashed = {}, {}, {}
    local n = 0

    local function add(name, dir, from_scan)
        -- `rigger switch -x` reads the name as an option. Judged after the whole
        -- file is read: another line may give the folder a name that works.
        if name:sub(1, 1) == "-" then
            dashed[#dashed + 1] = { name = name, dir = dir }
            return
        end
        local rig = entry_for(name, dir)
        if not rig then
            if not from_scan then
                problems[#problems + 1] =
                    ("rig %q: no hypr/hyprland.lua (or hyprland.lua at the top) found in %s"):format(name, dir)
            end
            return
        end

        -- The same folder can arrive twice: through a scan and as a line, or as a
        -- symlink next to the rigs (the active-rig link usually lives there). The
        -- explicit name wins; between two scanned ones the real directory wins over
        -- the symlink.
        local real = M.realpath(dir)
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
                -- A folder of rigs: sorted, so the switcher's order doesn't depend
                -- on the order the filesystem happens to return.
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
        if M.find_hypr(d.dir) and not by_real[M.realpath(d.dir)] then
            problems[#problems + 1] =
                ('rig "%s": a name can\'t start with "-"; give it another on a line of its own: <name> = %s')
                    :format(d.name, d.dir)
        end
    end
    for _, rig in ipairs(out) do rig.from_scan = nil end
    return out, problems
end

-- A directive's value, or nil. Directives aren't rigs, so they're read
-- separately from the list.
function M.directive(key, path)
    for line in io.lines(path or M.config_path()) do
        local trimmed = M.strip_comment(line):match("^%s*(.-)%s*$")
        if trimmed ~= "" then
            local k, v = trimmed:match("^(.-)%s*=%s*(.+)$")
            if k == key then return expand(v) end
        end
    end
end

-- The whole entry by name. An unknown name is an error: a quiet nil would travel
-- deep and surface as "the set is empty".
function M.find(name, config)
    for _, rig in ipairs(M.list(config)) do
        if rig.name == name then return rig end
    end
    error(("rigs: rig %q is not declared in %s"):format(name, config or M.config_path()), 2)
end

-- A rig's path by name.
function M.path(name, config)
    return M.find(name, config).path
end

-- The directories this rig hands over to ~/.config: everything next to hypr,
-- minus what can't be a config directory.
--
-- Nothing has to be listed by hand — rigger looks at the rig as it is. hypr is
-- missing from the set on purpose: it's linked entry by entry, because rigger's
-- own entry point lives in ~/.config/hypr.
function M.links(rig)
    local out = {}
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

-- Directories next to the rig's config that shouldn't go to ~/.config after all:
-- a vendored copy of a shell's source, or something the person wants to keep the
-- same in every rig. One name per line in
-- ~/.config/rigger/rigs/<name>/exclude — rigger's side, so the rig stays untouched.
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
