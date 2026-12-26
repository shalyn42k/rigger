-- Editing the registry — the only place in the project that WRITES rigs.conf.
--
-- lib/rigs.lua is the other half: it reads. The split matters because reading is
-- done on every switch and every surface refresh, while a write happens when a
-- person asks for one and costs a desktop its rigs if it goes wrong.
--
-- Three rules hold everything here together:
--
--   * The file stays hand-editable. Only the line being changed is rewritten;
--     comments, order and the other lines' spelling belong to whoever wrote them.
--   * A write goes to a temporary, gets PARSED, and only then replaces the real
--     file — the pattern lib/kbm.lua already uses for contract.conf. A rigs.conf
--     that does not parse is a desktop with no rigs.
--   * Rigs stay untouched. What rigger knows about a rig that the rig does not
--     carry itself lives in ~/.config/rigger/rigs/<name>/, and a rename moves
--     that directory. Nothing inside the rig's own folder is ever written.
local rigs = require("rigs")

local M = {}

-- The same set lib/rigs.lua keeps: keys that mean something to rigger rather
-- than naming a rig. Repeated rather than imported because rigs.lua keeps it
-- local; the two are three words long and are read by the same parser, so drift
-- would show up as a rig named `rigs` that one half sees and the other does not.
local DIRECTIVES = { rigs = true, active = true, dotfiles = true }

-- Shell quoting for the few places where we have to ask the system. Paths come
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
    return capture("test -d " .. quote(path) .. " && echo y") == "y"
end

local function config_home()
    return os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
end

local function state_dir()
    local base = os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")
    return base .. "/rigger"
end

-- Rigger's own directory for a rig: `exclude`, the remap table, anything rigger
-- knows about a rig that the rig does not carry itself. The NAME is its key,
-- which is why a rename has to take it along.
function M.dir(name)
    return config_home() .. "/rigger/rigs/" .. name
end

-- The registry a write goes to.
--
-- Deliberately not rigs.config_path(): that one falls back to the project's
-- rigs.conf.example so a fresh clone reads as "no rigs declared" instead of
-- failing. A write following that fallback would edit a tracked file inside the
-- repository rather than the person's registry — silently, and only on the
-- machines that have no registry yet, which are exactly the ones where nobody
-- would think to look.
function M.write_path()
    return config_home() .. "/rigger/rigs.conf"
end

-- Reads default to whatever rigs.lua would read, writes to the path above. On
-- any installed machine the two are the same file; they differ only before a
-- registry exists, and that is the case the split is for.
local function read_path(conf)
    return conf or rigs.config_path()
end

local function read_lines(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()
    return lines
end

-- A failed write or close (a full disk shows up at close) is raised, not
-- ignored: the caller must never go on as if the file were whole.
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

-- Replace the registry as a whole, and only once the result parses.
--
-- The temporary sits next to the real file so the rename is atomic: a write that
-- crosses a filesystem is a copy, and a copy can be interrupted halfway.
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

    -- A failed rename used to look like success: the registry stayed as it was
    -- while `rename` went on to move the rig's directory and the active state.
    -- Raising here stops the caller before it touches anything else.
    local moved, why = os.rename(tmp, path)
    if not moved then
        os.remove(tmp)
        error(("couldn't replace %s: %s"):format(path, tostring(why)), 0)
    end
end

-- The rig name a line declares, or nil for a comment, a blank or a directive.
local function key_of(line)
    local trimmed = rigs.strip_comment(line):match("^%s*(.-)%s*$")
    if trimmed == "" then return nil end
    local key = trimmed:match("^(.-)%s*=")
    if not key or key == "" or DIRECTIVES[key] then return nil end
    return key
end

-- The path a line gives, with ~ expanded.
local function value_of(line)
    local value = rigs.strip_comment(line):match("=%s*(.-)%s*$") or ""
    return (value:gsub("^~", os.getenv("HOME") or ""))
end

-- Is <real>, a resolved path, one of the folders right inside <dir>, itself or
-- through a link?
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

-- Whether the registry names this rig on a line of its own, as opposed to having
-- found it by scanning a folder. rigs.list deliberately drops that distinction
-- from the entries it returns, and both the rename and the Rigs pane need it.
function M.is_explicit(name, conf)
    local lines = read_lines(read_path(conf)) or {}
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

-- A relative path is resolved; an absolute one is left exactly as typed.
--
-- Resolved, because a relative path in the registry means a different folder
-- depending on where the command was run. Left alone otherwise, because
-- readlink -f would also follow every symlink on the way, and somebody who
-- declared ~/dotfiles/rigs/x meant that path, not the store entry behind it.
local function absolute(path)
    local first = path:sub(1, 1)
    if first == "/" or first == "~" then return path end
    return rigs.realpath(path)
end

local function basename(path)
    local trimmed = (path:gsub("/+$", ""))
    return trimmed:match("([^/]+)$") or trimmed
end

-- Is there a hyprland.conf where rigs.find_hypr looks for a hyprland.lua: at the
-- top, or in a hypr folder at most three levels down? Only picks the words of a
-- refusal; what is a rig stays rigs.lua's answer.
local function has_old_config(path)
    local top = io.open(path .. "/hyprland.conf", "r")
    if top then top:close() return true end
    local pipe = io.popen("find -L " .. quote(path) .. [[ -mindepth 1 -maxdepth 4 \( -name '.*' ! -name .config -o -name node_modules \) -prune -o -type f -path '*/hypr/hyprland.conf' -print -quit 2>/dev/null]])
    if not pipe then return false end
    local found = pipe:read("l")
    pipe:close()
    return found ~= nil
end

-- Declare a rig. Returns the name it was given: <name> if one is passed, the
-- folder's own otherwise.
function M.add(path, conf, name)
    conf = conf or M.write_path()
    if not path or path == "" then
        error("usage: rigs add <path to a rig>", 0)
    end

    path = absolute(path)
    name = name or basename(path)
    check_name(name)

    -- Whether a folder is a rig is rigs.lua's answer, not a second one written
    -- here: the registry, the CLI and the surface have to agree about it.
    if not rigs.find_hypr(path) then
        if has_old_config(path) then
            error(("%s is written in the old hyprland.conf format, which Hyprland 0.57 and later no longer read: port it to lua (hyprland.lua) first"):format(path), 0)
        end
        error(("%s is not a rig: no hypr/hyprland.lua in it (three levels down), and no hyprland.lua at its top"):format(path), 0)
    end

    local lines = read_lines(conf)
    if lines then
        -- Reading the registry first is also what refuses an edit on top of a
        -- broken one: rigs.list raises on a line it cannot parse, and nothing
        -- below runs. Appending to a file we cannot read would bury the syntax
        -- error under a line that looks fine.
        for _, rig in ipairs(rigs.list(conf)) do
            if rig.name == name then
                error(("a rig called %q is already declared in %s"):format(name, conf), 0)
            end
        end
    else
        os.execute("mkdir -p " .. quote(conf:match("^(.*)/[^/]+$") or "."))
        lines = {
            "# Rigger — the rigs this machine knows about.",
            "#   <Name> = <path>   one rig, named as written",
            "#   rigs = <folder>   every rig inside that folder, named after its own",
        }
    end

    lines[#lines + 1] = ("%s = %s"):format(name, path)
    commit(conf, lines)
    return name
end

-- Take a rig off the list. Returns its folder. Nothing but rigs.conf changes.
--
-- Only a line that names the rig can go. A rig that a `rigs =` line brings in
-- would be back at once, so that one is refused, with what to do instead.
function M.remove(name, conf)
    conf = conf or M.write_path()
    local lines = read_lines(conf)
    if not lines then error(("there is no list of rigs yet: %s"):format(conf), 0) end

    local listed = rigs.list(conf)
    local folder
    for _, rig in ipairs(listed) do
        if rig.name == name then folder = rig.path end
    end
    local kept = {}
    for _, line in ipairs(lines) do
        if key_of(line) == name then
            folder = folder or value_of(line)
        else
            kept[#kept + 1] = line
        end
    end
    if not folder then
        error(("there is no rig called %q; see the list: rigger doctor"):format(name), 0)
    end

    local real = rigs.realpath(folder)
    for n, line in ipairs(lines) do
        local clean = rigs.strip_comment(line)
        if clean:match("^%s*rigs%s*=") and rigs.find_hypr(folder) and has_folder(value_of(line), real) then
            local out = {
                ("%q comes from line %d of %s, which takes every rig in a folder: %s")
                    :format(name, n, conf, clean:match("^%s*(.-)%s*$")),
                "  Either move that rig out of the folder, or replace the line with one for each rig you keep:",
            }
            for _, rig in ipairs(listed) do
                if rigs.realpath(rig.path) ~= real and has_folder(value_of(line), rigs.realpath(rig.path)) then
                    out[#out + 1] = ("    %s = %s"):format(rig.name, rig.path)
                end
            end
            error(table.concat(out, "\n"), 0)
        end
    end
    commit(conf, kept)
    return folder
end

-- Rename a rig. The registry, rigger's own directory for it, and the active-rig
-- state all key off the name, so all three move together.
function M.rename(old, new, conf)
    conf = conf or M.write_path()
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
            -- A comment at the end of the line goes with it, after the new text.
            local _, comment = rigs.strip_comment(line)
            lines[i] = ("%s = %s%s"):format(new, found.path, comment)
            hit = true
            break
        end
    end
    if not hit then
        -- The rig was found by a scan, so there is no line to edit. One explicit
        -- line is enough and the scan line stays as written: rigs.list prefers an
        -- explicit entry over a scanned one for the same real path, in either
        -- file order, so the scanned name disappears on its own.
        lines[#lines + 1] = ("%s = %s"):format(new, found.path)
    end
    commit(conf, lines)

    -- The name is also the key for rigger's own per-rig directory, so a rename has
    -- to take it along: `exclude`, the remap table and anything else rigger knows
    -- about a rig lives there. Nothing inside the rig's OWN folder is touched —
    -- that is the rule the whole project rests on.
    local from = M.dir(old)
    local to   = M.dir(new)
    if is_dir(from) then os.execute("mv -n " .. quote(from) .. " " .. quote(to)) end

    -- Three lines: the name, the rig's folder, the hypr directory inside it. Only
    -- the first one is the name; the path did not move.
    local active = read_lines(state_dir() .. "/active")
    if active and active[1] == old then
        active[1] = new
        -- Whole or old, like the switch writes it: the entry point reads it.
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

-- The entries of a rig's exclude file, comments and blanks dropped.
local function entries_of(lines)
    local out = {}
    for _, line in ipairs(lines) do
        local e = line:match("^%s*(.-)%s*$")
        if e ~= "" and not e:match("^#") then out[#out + 1] = e end
    end
    return out
end

-- Stop a directory next to the rig's config from being linked into ~/.config.
-- Returns the resulting list.
function M.exclude(name, dir, conf)
    if not dir or dir == "" then error("usage: rigs exclude <rig> <directory>", 0) end
    -- Raises if the rig is not declared: a typo would otherwise create a
    -- directory under ~/.config/rigger/rigs/ that nothing ever reads.
    rigs.find(name, read_path(conf))

    local lines = read_lines(exclude_path(name)) or {}
    for _, e in ipairs(entries_of(lines)) do
        if e == dir then return entries_of(lines) end
    end

    lines[#lines + 1] = dir
    os.execute("mkdir -p " .. quote(M.dir(name)))
    write_lines(exclude_path(name), lines)
    return entries_of(lines)
end

-- Undo an exclusion. Returns the resulting list.
function M.include(name, dir, conf)
    if not dir or dir == "" then error("usage: rigs include <rig> <directory>", 0) end
    rigs.find(name, read_path(conf))

    local lines = read_lines(exclude_path(name))
    if not lines then return {} end

    local kept = {}
    for _, line in ipairs(lines) do
        if line:match("^%s*(.-)%s*$") ~= dir then kept[#kept + 1] = line end
    end
    write_lines(exclude_path(name), kept)
    return entries_of(kept)
end

-- Every declared rig, with what the Rigs pane needs to show it.
function M.entries(conf)
    conf = read_path(conf)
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
            -- What this rig hands over as things stand, i.e. with the exclusions
            -- already applied. Together with `exclude` it is the full set of
            -- directories the rig HAS, which is what a surface needs to offer
            -- each one as a toggle rather than only the ones already off.
            links    = rigs.links(rig),
        }
    end
    return out
end

return M
