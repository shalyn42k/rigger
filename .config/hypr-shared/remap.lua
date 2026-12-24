-- remap.lua — a rig's own keys, moved without touching the rig.
--
-- Why not edit the rig. A vendored shell keeps its default binds in a submodule
-- that an update of the rig checks out again; combos are often computed
-- (vars.kbWindowFullscreen, loops, functions), so rewriting the source is
-- unreliable even where it's allowed; and a rig usually belongs to somebody else.
--
-- So the combo is substituted at BIND TIME instead. The prelude (rigbinds.lua)
-- already wraps hl.bind for every rig, before the rig's own config runs — a table
-- read there changes the combo before the real bind happens. No rig file is
-- touched, the change survives an update of the rig, and it works for a bind written in any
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
--
-- dofile rather than prepending our directory to package.path and requiring. This
-- module is loaded from __rig.begin(), the rig's SECOND line, so a path put in
-- FRONT there sits ahead of the rig's own directory for the whole config load that
-- follows — a rig with a module of its own called `contract`, `entry` or
-- `groupbar` would silently get ours instead, and one that requires its own
-- `entry` would re-execute rigger's entry point until the stack blew. rigger is a
-- tool for other people's rigs, so it must leave the global module state alone.
-- dofile reaches the same neighbour with no side effect at all.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
local contract = dofile(here .. "/contract.lua")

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
    local f, why, code = io.open(path, "r")
    if not f then
        -- No file means the rig is unchanged. A normal state, not an error: no
        -- rig has a table until somebody remaps it.
        --
        -- Anything ELSE is a file that is there and could not be read — no
        -- permission, an I/O error, a directory in the way. Read as "no file" that
        -- reverts every rule in the table with nothing to show for it: no
        -- remap_error, no notification, and a table that looks empty in the
        -- surface. Raised instead, so it takes the same path a parse error does.
        -- The rules still revert either way, because nothing at config load may
        -- cost a bind — they just revert loudly.
        --
        -- Told apart by the ERRNO, which io.open hands back as its third result —
        -- luaL_fileresult, so 5.1 through 5.5 and LuaJIT all do. 2 is ENOENT; the
        -- message beside it is a localized strerror, and the file is missing from
        -- where we stand either way.
        --
        -- No errno at all is read as "absent". An interpreter that handed back
        -- none would otherwise land every rig that simply has no table on the
        -- branch below, and a red "your rebinds can't be read" on every rig is a
        -- worse failure than the one that branch is for.
        if code == nil or code == 2 then return entries, index end
        error(("binds %s"):format(tostring(why)), 2)
    end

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

            local drop = (to == "-")
            local target
            if not drop then
                target = M.normalize(to)
                -- A right-hand side that normalizes to nothing — "SUPER + F = +"
                -- is enough. Left alone it becomes hl.bind(""), which loses the
                -- bind while the rule reports as applied: the exact silent failure
                -- this format exists to prevent. rigremap.set refuses it on the
                -- write path, and a hand-edited file arrives here instead.
                if target == "" then
                    f:close()
                    error(("binds %s:%d: %s has no combo to move onto")
                        :format(path, n, key), 2)
                end
            end

            local entry = {
                from = key,
                to = target,
                drop = drop,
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
        -- `to` is absent exactly when `drop` is set. Without this the pair
        -- drop = false, to = nil would write the literal "nil" as a combo, and the
        -- next read would hand it back as one.
        assert(e.drop or e.to, "a rule that isn't a drop has no combo to move onto")
        out:write(("%s = %s\n"):format(e.from, e.drop and "-" or e.to))
    end
    out:close()

    local ok, err = pcall(M.read, tmp)
    if not ok then
        os.remove(tmp)
        error("the edit would make the file unreadable: " .. tostring(err), 0)
    end

    -- The rename is the moment the edit becomes real. Ignoring its result leaves
    -- `kbm remap` printing "done" over a file that never changed — and the person
    -- pressing a key that never moved.
    local moved, why = os.rename(tmp, path)
    if not moved then
        os.remove(tmp)
        error(("couldn't replace %s: %s"):format(path, tostring(why)), 0)
    end
end

return M
