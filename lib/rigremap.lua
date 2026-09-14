-- Editing a rig's remap table — the logic behind `kbm remap` and the surface.
--
-- The table is read at config load, so a broken one costs keys. Everything here
-- refuses a bad edit BEFORE it reaches the file, the same way lib/kbm.lua guards
-- the contract.
--
-- It writes ONLY to ~/.config/rigger/rigs/<rig>/binds. Nothing here touches a rig:
-- that's the whole reason the remap exists.
--
-- Spec: docs/design/2026-09-12-surfaces-rework-design.md
local rigload = require("rigload")
local rigs    = require("rigs")
local combo   = require("combo")

-- The remap format and the contract live next to the compositor modules, not in
-- lib/: they're read both by Hyprland at config load and from here.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/../.config/hypr-shared/?.lua;" .. package.path
local remap    = require("remap")
local contract = require("contract")

local M = {}

M.path = remap.path

-- The rules as the last load saw them, each carrying whether it matched a bind.
-- An entry with applied = false is orphaned: upstream moved its default.
--
-- The load error comes back as a SECOND value rather than being dropped. A rig
-- that died halfway reports no rules and no orphan marks, which reads exactly like
-- a rig that simply has none — and "orphaned" is the whole point of this listing,
-- so a caller that can't trust the marks has to be told.
function M.list(rig)
    local _, err, entries = rigload.load(rig)
    return entries, err
end

-- Who already holds this combo in this rig, with the table currently on disk
-- already applied.
--
-- "Currently on disk" is the whole contract: ask BEFORE writing a rule that moves
-- a bind onto `to`, never after. Afterwards the new rule is in effect too, so the
-- bind being moved is itself found sitting on the target and every ordinary move
-- answers with a conflict against itself — naming the dispatcher of the very bind
-- that just moved.
--
-- Not a ban but a warning: hl.bind stacks (measured on a live session, 99 -> 187),
-- so a combo bound twice fires both and which one you notice is luck. An owner of
-- "shared" means the contract holds it.
function M.conflicts(rig, to)
    local wanted = combo.normalize(to)
    local hits = {}
    for _, b in ipairs(rigload.load(rig)) do
        if combo.normalize(b.keys) == wanted then
            hits[#hits + 1] = { owner = b.owner, dispatcher = b.render }
        end
    end
    return hits
end

-- Move a bind, or remove it when `to` is "-".
--
-- The whole file is rewritten from the parsed entries rather than appended to: a
-- second rule for the same combo is a table whose behaviour depends on read
-- order, and refusing that at read time would turn an edit into a broken session.
function M.set(rig, from, to, path)
    -- The registry is the only thing that knows where a rig is, and it also
    -- checks that the rig exists: an undeclared rig is a typo in rigs.conf, and
    -- writing a table for it would leave a file nothing ever reads.
    rigs.find(rig)
    path = path or M.path(rig)

    local source = remap.normalize(from or "")
    if source == "" then
        error("the combo to remap is empty", 0)
    end

    local drop = (to == "-")
    -- Spelled out rather than `drop and nil or ...`: in lua that idiom collapses
    -- to the right-hand side whatever `drop` is, because `drop and nil` is nil
    -- either way. The entry would then carry to = "-" for a drop and quietly
    -- break the invariant remap.read sets — `to` is nil exactly when `drop` is.
    local target
    if not drop then
        target = remap.normalize(to or "")
    end
    if not drop then
        if target == "" then
            error("the combo to remap onto is empty", 0)
        end
        if target == source then
            error(("%s is already where it is — nothing to change"):format(source), 0)
        end
        -- The way out. A rig bind on these would be overridden by the contract at
        -- the end of the load anyway, leaving a rule that does nothing — but the
        -- rule is the kind of thing that gets believed, so refuse it outright.
        if target == contract.SWITCHER_KEYS or target == contract.KBM_KEYS then
            error(("%s belongs to rigger's own surfaces and can't be taken"):format(target), 0)
        end
    end

    -- Read BEFORE writing: an edit on top of a table that doesn't parse would
    -- replace a file the person can still fix with one they can't reconstruct.
    local entries = remap.read(path)

    local hit = false
    for _, e in ipairs(entries) do
        if e.from == source then
            e.to, e.drop = target, drop
            hit = true
            break
        end
    end
    if not hit then
        entries[#entries + 1] = { from = source, to = target, drop = drop }
    end

    remap.write(path, entries)
    return source, target
end

-- Forget a rule. The bind goes back to wherever the rig puts it.
function M.clear(rig, from, path)
    rigs.find(rig)
    path = path or M.path(rig)
    local source = remap.normalize(from or "")

    local entries = remap.read(path)
    local kept = {}
    for _, e in ipairs(entries) do
        if e.from ~= source then kept[#kept + 1] = e end
    end
    if #kept == #entries then
        error(("no rule for %s"):format(source), 0)
    end

    remap.write(path, kept)
    return source
end

return M
