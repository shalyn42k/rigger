-- Building the JSON output for bin/rigbinds-dump.
--
-- A separate file rather than a string in `lua -e`: it's thirty lines of
-- action-matching logic, and inside bash quotes they'd be unreadable.
local rigload = require("rigload")
local rigs    = require("rigs")
local twins   = require("twins")
local combo   = require("combo")
local json    = require("json")

-- The contract lives next to the compositor modules, not in lib/: it's read both
-- by Hyprland at config load and from here.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/../.config/hypr-shared/?.lua;" .. package.path
local contract = require("contract")

local M = {}

-- Which actions the contract knows — read from the contract itself rather than
-- listed here. A hard-coded list would mean adding an action to the data and
-- having the reference quietly not recognize it.
local function contract_actions()
    local set = {}
    local ok, entries = pcall(contract.read)
    if not ok then return set end
    for _, e in ipairs(entries) do set[e.action] = true end
    return set
end

function M.build(rig)
    local CONTRACT = contract_actions()
    local declared = twins.read(rigs.path(rig) .. "/twins")
    local binds, partial, remaps, remap_error, local_error, autostart = rigload.load(rig)

    local out = {}
    for _, b in ipairs(binds) do
        local keys = combo.normalize(b.keys)
        local action, source = nil, "rig"

        -- A contract bind is recognized by the rigdo call, NOT by the combo: the rig
        -- may have overridden the combo with its own, but the call is the action.
        -- Quoted or not: rigger's own binds quote the path and the action name.
        local named = (b.render or ""):match("rigdo'?%s+'?([%w_-]+)")
        if named and CONTRACT[named] then
            action, source = named, "contract"
        elseif declared[keys] then
            action, source = declared[keys], "twin"
        end

        out[#out + 1] = {
            keys = keys, dispatcher = b.render, owner = b.owner,
            action = action or json.null, source = source,
            submap = b.submap,   -- left out for a global bind
        }
    end

    -- The rig's own rebinds, and whether each one found a bind to move. A rule
    -- that found nothing is ORPHANED: upstream moved its default, and the surface
    -- has to say so rather than showing a key that was never bound.
    local moved = {}
    for _, r in ipairs(remaps) do
        moved[#moved + 1] = {
            from = r.from,
            to = r.drop and json.null or r.to,
            drop = r.drop,
            applied = r.applied,
        }
    end

    -- partial, remapError, action and a dropped bind's target go out as an
    -- explicit null rather than a missing key: the consumer has to tell "loaded
    -- completely" apart from "someone forgot the field".
    --
    -- remapError is why `remaps` is empty when it is. The prelude refuses a table
    -- that doesn't parse WHOLE and in silence — nothing there may cost a bind —
    -- so without this a single typo looks exactly like a rig nobody has remapped.
    return json.encode({
        rig = rig, partial = partial or json.null,
        localError = local_error or json.null,
        remaps = moved, remapError = remap_error or json.null,
        binds = out, autostart = autostart,
    })
end

return M
