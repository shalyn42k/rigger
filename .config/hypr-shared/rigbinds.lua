
if __rig then return end

local registry = {}
local current = nil

local SHARED = "shared"

local HERE = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."

local remaps = {}
local rules  = {}
local errors = {}
local remap_mod

local function remap_module()
    if remap_mod == nil then
        local ok, mod = pcall(dofile, HERE .. "/remap.lua")
        remap_mod = (ok and type(mod) == "table") and mod or false
    end
    return remap_mod or nil
end

local function load_rules(owner)
    if not owner or owner == SHARED or rules[owner] then return end
    remaps[owner], rules[owner] = {}, {}

    local mod = remap_module()
    if not mod then return end
    local ok, entries, index = pcall(function() return mod.read(mod.path(owner)) end)
    if ok then
        remaps[owner], rules[owner] = entries, index
    else
        errors[owner] = tostring(entries)
    end
end

local function rule_for(keys)
    local index = current and rules[current]
    if not index then return nil end
    local mod = remap_module()
    if not mod then return nil end
    return index[mod.normalize(keys)]
end

local raw_bind = hl.bind
local raw_unbind = hl.unbind

hl.bind = function(keys, ...)
    local rule = rule_for(keys)
    if rule then
        rule.applied = true
        if rule.drop then return nil end
        keys = rule.to
    end

    local handle = raw_bind(keys, ...)
    if current and handle then
        local owned = registry[current]
        if not owned then
            owned = {}
            registry[current] = owned
        end
        owned[#owned + 1] = { handle = handle, keys = keys }
    end
    return handle
end

hl.unbind = function(keys, ...)
    local rule = rule_for(keys)
    if rule and not rule.drop then
        keys = rule.to
    end

    for _, owned in pairs(registry) do
        for i = #owned, 1, -1 do
            if owned[i].keys == keys then
                table.remove(owned, i)
            end
        end
    end
    return raw_unbind(keys, ...)
end

local function drop_owner(owner)
    local owned = registry[owner]
    if not owned then return end
    for i = #owned, 1, -1 do
        pcall(function() owned[i].handle:remove() end)
        owned[i] = nil
    end
end

__rig = {}

function __rig.begin(owner)
    current = owner
    load_rules(owner)
end

function __rig.own(owner, fn)
    local outer = current
    current = owner
    load_rules(owner)
    local ok, err = pcall(fn)
    current = outer
    if not ok then
        drop_owner(owner)
        return false, err
    end
    return true
end

function __rig.drop(owner)
    if owner == SHARED then return end
    drop_owner(owner)
end

local STDLIB = {
    ["_G"] = true, ["coroutine"] = true, ["debug"] = true, ["io"] = true,
    ["math"] = true, ["os"] = true, ["package"] = true, ["string"] = true,
    ["table"] = true, ["utf8"] = true,
}

function __rig.reset_modules()
    for name in pairs(package.loaded) do
        if not STDLIB[name] then
            package.loaded[name] = nil
        end
    end
end

function __rig.count(owner)
    local owned = registry[owner]
    return owned and #owned or 0
end

function __rig.remaps(owner)
    return remaps[owner] or {}
end

function __rig.remap_error(owner)
    return errors[owner]
end

function __rig.drop_shared()
    drop_owner(SHARED)
end

function __rig.owner_of(handle)
    for owner, owned in pairs(registry) do
        for i = 1, #owned do
            if owned[i].handle == handle then return owner end
        end
    end
end
