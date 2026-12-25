-- The bind manager's logic: reading the contract and editing it safely.
--
-- Writes ONLY to contract.conf, a file that belongs to the switcher. It
-- deliberately never writes into rigs: serpantinum keeps its default binds in a
-- vendored submodule, and updating the rig checks it out again — an
-- edit there would only last until the next rig update.
local contract = require("contract")
local rigs     = require("rigs")
local rigload  = require("rigload")
local combo    = require("combo")

local M = {}

-- The edit is checked on a COPY and replaces the real file only as a whole, and
-- only once parsing succeeded. A broken contract.conf breaks the compositor's
-- config load, i.e. it costs a session.
function M.set(action, keys, path)
    path = path or contract.default_path()
    local entries = contract.read(path)

    local known = false
    for _, e in ipairs(entries) do
        if e.action == action then known = true break end
    end
    if not known then
        error(("the contract has no action %q"):format(action), 0)
    end

    local wanted = contract.normalize(keys)
    if wanted == contract.SWITCHER_KEYS then
        error(("%s is the switcher combo and can't be taken"):format(wanted), 0)
    end
    for _, e in ipairs(entries) do
        if e.keys == wanted and e.action ~= action then
            error(("combo %s is already taken by action %q"):format(wanted, e.action), 0)
        end
    end

    -- Rewrite ONLY the action's line: comments, order and the other lines' flags
    -- are part of a file that also gets edited by hand.
    local lines = {}
    local f = assert(io.open(path, "r"))
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()

    local hit = false
    for i, line in ipairs(lines) do
        local this = line:match("^%s*(%S+)%s*=")
        if this == action then
            local flags = line:match("|%s*(.*)$")
            lines[i] = ("%-10s = %s"):format(action, wanted)
                .. (flags and (" | " .. flags) or "")
            hit = true
            break
        end
    end
    if not hit then
        error(("no line for action %q found in %s"):format(action, path), 0)
    end

    local tmp = path .. ".kbm-new"
    local out, why = io.open(tmp, "w")
    if not out then
        error(("couldn't write %s: %s"):format(tmp, tostring(why)), 0)
    end
    local wrote, werr = out:write(table.concat(lines, "\n"), "\n")
    if not wrote then
        out:close()
        os.remove(tmp)
        error(("couldn't write %s: %s"):format(tmp, tostring(werr)), 0)
    end
    local closed, cerr = out:close()
    if not closed then
        os.remove(tmp)
        error(("couldn't write %s: %s"):format(tmp, tostring(cerr)), 0)
    end

    -- Check the result BEFORE replacing: parsing a copy is cheaper than fixing a
    -- session.
    local ok, err = pcall(contract.read, tmp)
    if not ok then
        os.remove(tmp)
        error("the edit would make the file unreadable: " .. tostring(err), 0)
    end

    -- A failed rename used to look like success: `kbm set` printed the new combo
    -- over a file that never changed.
    local moved, rwhy = os.rename(tmp, path)
    if not moved then
        os.remove(tmp)
        error(("couldn't replace %s: %s"):format(path, tostring(rwhy)), 0)
    end
    return wanted
end

-- Whether some rig has the combo taken by its own bind. Not a ban but a warning:
-- the contract loads last and wins, but the rig's action silently disappears.
function M.rig_conflicts(keys)
    local wanted = combo.normalize(keys)
    local hits, seen = {}, {}
    for _, rig in ipairs(rigs.list()) do
        local binds = rigload.load(rig.name)
        for _, b in ipairs(binds) do
            -- hypr-local is read with every rig, and it is one file: said once.
            local machine = b.owner == "machine"
            if combo.normalize(b.keys) == wanted and b.owner ~= "shared" and not b.submap
                and not (machine and seen[b.render]) then
                if machine then seen[b.render] = true end
                hits[#hits + 1] = {
                    who = machine and "this machine's config" or ("rig " .. rig.name),
                    dispatcher = b.render,
                }
            end
        end
    end
    return hits
end

return M
