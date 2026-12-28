local rigload = require("rigload")
local rigs    = require("rigs")
local twins   = require("twins")
local combo   = require("combo")
local json    = require("json")

local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/../.config/hypr-shared/?.lua;" .. package.path
local contract = require("contract")

local M = {}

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
    local binds, partial, remaps, remap_error, local_error = rigload.load(rig)

    local out = {}
    for _, b in ipairs(binds) do
        local keys = combo.normalize(b.keys)
        local action, source = nil, "rig"

        local named = (b.render or ""):match("rigdo'?%s+'?([%w_-]+)")
        if named and CONTRACT[named] then
            action, source = named, "contract"
        elseif declared[keys] then
            action, source = declared[keys], "twin"
        end

        out[#out + 1] = {
            keys = keys, dispatcher = b.render, owner = b.owner,
            action = action or json.null, source = source,
            submap = b.submap,
        }
    end

    local moved = {}
    for _, r in ipairs(remaps) do
        moved[#moved + 1] = {
            from = r.from,
            to = r.drop and json.null or r.to,
            drop = r.drop,
            applied = r.applied,
        }
    end

    return json.encode({
        rig = rig, partial = partial or json.null,
        localError = local_error or json.null,
        remaps = moved, remapError = remap_error or json.null,
        binds = out,
    })
end

return M
