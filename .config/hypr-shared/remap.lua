-- remap.lua — a rig's own keys, moved without touching the rig.
--
-- Why not edit the rig. A vendored shell keeps its default binds in a submodule
-- that `rig-update` overwrites with `checkout --force`; combos are often computed
-- (vars.kbWindowFullscreen, loops, functions), so rewriting the source is
-- unreliable even where it's allowed; and a rig usually belongs to somebody else.
--
-- So the combo is substituted at BIND TIME instead. The prelude (rigbinds.lua)
-- already wraps hl.bind for every rig, before the rig's own config runs — a table
-- read there changes the combo before the real bind happens. No rig file is
-- touched, the change survives rig-update, and it works for a bind written in any
-- shape.
--
-- The file is ~/.config/rigger/rigs/<rig>/binds, next to `exclude`: everything
-- rigger knows about a rig that the rig doesn't carry itself lives there, and a
-- rename moves the whole directory in one move.
--
--   SUPER + F = SUPER + SHIFT + F    move the bind
--   SUPER + T = -                    remove it entirely
--
-- This lives next to contract.lua rather than in lib/ for the same reason that
-- one does: BOTH the compositor at config load AND the CLI read it, and two
-- copies of the parser would drift apart.
--
-- Spec: docs/design/2026-09-12-surfaces-rework-design.md

-- Our own directory: inside the compositor package.path points at the rig, not at
-- us, and contract.lua is the neighbour we need.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/?.lua;" .. package.path
local contract = require("contract")

local M = {}

-- Re-exported so a caller that already has this module needs nothing else to
-- spell a combo the same way the table does.
M.normalize = contract.normalize

function M.dir(rig)
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    return xdg .. "/rigger/rigs/" .. rig
end

function M.path(rig)
    return M.dir(rig) .. "/binds"
end

-- Returns the entries in file order, and an index from the combo being replaced.
--
-- The two share the SAME entry tables: the prelude marks `applied` on the entry
-- it used, and the report reads it off the ordered list. One table, so there is
-- nothing to keep in sync.
--
-- "The bind goes away" is a `drop` flag rather than a sentinel value. This module
-- is loaded by dofile from more than one place, and two loads would produce two
-- sentinel tables that aren't equal to each other — the comparison would fail
-- silently and the bind would survive.
function M.read(path)
    local entries, index = {}, {}
    local f = io.open(path, "r")
    -- No file means the rig is unchanged. A normal state, not an error.
    if not f then return entries, index end

    local n = 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            -- The FIRST "=" separates the two sides: a key literally called "="
            -- is written by its Hyprland name (`equal`), like every other key.
            local from, to = trimmed:match("^(.-)%s*=%s*(.+)$")
            -- Skipping a typo silently would mean the key stays where it was
            -- while the surface shows it moved.
            if not from or from == "" then
                f:close()
                error(("binds %s:%d: expected \"<combo> = <combo>\" or \"<combo> = -\", got %q")
                    :format(path, n, trimmed), 2)
            end

            local key = M.normalize(from)
            -- The same combo twice: which rule wins would depend on read order.
            if index[key] then
                f:close()
                error(("binds %s:%d: %s is remapped twice"):format(path, n, key), 2)
            end

            local entry = {
                from = key,
                to = (to ~= "-") and M.normalize(to) or nil,
                drop = (to == "-"),
                applied = false,
            }
            entries[#entries + 1] = entry
            index[key] = entry
        end
    end

    f:close()
    return entries, index
end

-- Shell quoting: the path comes from a rig name a human chose, and it can contain
-- anything.
local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- Rewrite the file whole, through a temporary, and only once the result parses.
-- This file is read at config load: a half-written table costs keys.
function M.write(path, entries)
    local dir = path:match("^(.*)/[^/]+$")
    if dir then os.execute("mkdir -p " .. quote(dir)) end

    local tmp = path .. ".remap-new"
    local out = assert(io.open(tmp, "w"))
    out:write("# Rigger — this rig's own keys, remapped at bind time.\n")
    out:write("# <combo> = <combo> moves a bind; <combo> = - removes it.\n")
    for _, e in ipairs(entries) do
        out:write(("%s = %s\n"):format(e.from, e.drop and "-" or e.to))
    end
    out:close()

    local ok, err = pcall(M.read, tmp)
    if not ok then
        os.remove(tmp)
        error("the edit would make the file unreadable: " .. tostring(err), 0)
    end
    os.rename(tmp, path)
end

return M
