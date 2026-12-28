local rigload = require("rigload")
local rigs    = require("rigs")
local combo   = require("combo")

local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/../.config/hypr-shared/?.lua;" .. package.path
local remap    = require("remap")
local contract = require("contract")

local M = {}

M.path = remap.path

function M.list(rig)
    local _, err, entries = rigload.load(rig)
    return entries, err
end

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

function M.set(rig, from, to, path)
    rigs.find(rig)
    path = path or M.path(rig)

    local source = remap.normalize(from or "")
    if source == "" then
        error("the combo to remap is empty", 0)
    end

    local drop = (to == "-")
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
        if target == contract.SWITCHER_KEYS or target == contract.KBM_KEYS then
            error(("%s belongs to rigger's own surfaces and can't be taken"):format(target), 0)
        end
    end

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
