-- rigbinds.lua — the bind ownership registry.
--
-- Spec: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
--
-- Why: hl.bind only ADDS (measured on a live session: loading a set again gave
-- 99 -> 187 binds), and binds created at config load have no handles — there's
-- nothing to remove them with. The registry wraps hl.bind and attributes every
-- bind to an owner, so a switch can remove exactly the old rig's set.
--
-- Owners: "shared" — the cross-rig contract, never removed; a rig name —
-- everything else, replaced on a switch.
--
-- Included on the FIRST line of every rig's hypr/hyprland.lua: anything bound
-- before it gets no handle and can't be removed.

-- Loaded twice in one session: rigger's entry point brings it up, and a rig's own
-- hyprland.lua still starts with the same line. The second load must not wrap the
-- wrapper — that would record every bind twice and split ownership between two
-- registries. A reload gives a fresh lua state, so the guard only ever catches
-- the second dofile of the same load.
if __rig then return end

-- registry[owner] = { { handle = <HL.Keybind>, keys = <combo string> }, ... }
--
-- The combo string is stored NEXT TO the handle rather than read from it: a real
-- HL.Keybind is userdata with no data fields, only methods.
local registry = {}
local current = nil   -- the owner new binds are attributed to

-- The owner of the cross-rig contract (KEYBINDS.md §2 + volume/brightness).
-- Loaded once at session start and survives any switch.
local SHARED = "shared"

-- ── the remap table ────────────────────────────────────────────────────────
--
-- A rig's own keys, moved without touching the rig: see remap.lua. Read here
-- because this is the only place that sees every bind a rig makes, whatever shape
-- it was written in.
--
-- Our own directory: inside the compositor package.path points at the rig, and we
-- are loaded by dofile, not by require.
local HERE = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."

local remaps = {}   -- owner -> the ordered entries, for the report
local rules  = {}   -- owner -> { [combo being replaced] = the same entry }
local errors = {}   -- owner -> why its table was refused, if it was
local remap_mod     -- the module, or false once loading it has failed

-- Nothing in here may cost a bind. A remap.lua that isn't installed next to us, a
-- table that doesn't parse — the rig still gets its keys, unremapped. The
-- alternative is a session with no keys at all because of a typo in a config file.
local function remap_module()
    if remap_mod == nil then
        local ok, mod = pcall(dofile, HERE .. "/remap.lua")
        remap_mod = (ok and type(mod) == "table") and mod or false
    end
    return remap_mod or nil
end

-- Per owner, once. A session holds more than one rig's set, and the table is
-- keyed by rig; "shared" is excluded because the contract has its own editor
-- (bin/kbm) and remapping it here would give one combo two owners.
local function load_rules(owner)
    if not owner or owner == SHARED or rules[owner] then return end
    remaps[owner], rules[owner] = {}, {}

    local mod = remap_module()
    if not mod then return end
    -- mod.path(owner) is evaluated INSIDE the pcall on purpose: lua evaluates
    -- call arguments before the call itself, so leaving it outside would let
    -- anything it raises escape pcall's protection and reach the caller
    -- unguarded (__rig.begin has no pcall of its own).
    local ok, entries, index = pcall(function() return mod.read(mod.path(owner)) end)
    if ok then
        remaps[owner], rules[owner] = entries, index
    else
        -- Refused, not swallowed. The table is dropped WHOLE — nothing here may
        -- cost a bind, so the rig keeps its keys unremapped — but a discarded
        -- error means one typo silently reverts every rule in the file and
        -- nothing anywhere can say so. entry.lua reads this and says it out loud.
        errors[owner] = tostring(entries)
    end
end

-- The rule for this combo under the owner binds are being attributed to, or nil.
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
    -- The substitution happens BEFORE the real bind, so the rig's own line never
    -- has to know: a combo written in a loop, computed from a variable or built by
    -- a function all arrive here as a string.
    local rule = rule_for(keys)
    if rule then
        rule.applied = true
        -- A dropped bind is never created at all. nil is what hl.bind already
        -- returns when the compositor refuses a combo, so a rig that keeps the
        -- result for :remove() is no worse off than it was.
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

-- A bind removed by its combo string no longer exists — strike its entry off,
-- otherwise drop would later call :remove() on a dead handle. end4 does this:
-- custom/keybinds.lua removes 13 conflicting ii combos before its own binds.
--
-- The remap applies here too, symmetrically with bind: the rig names the combo
-- the way its own config spells it, which is the one the table moved. The rule
-- belongs to the owner being unbound for, not to any other rig's cached rules.
-- Remapping only on the way in would make the removal miss, and both binds would
-- fire.
--
-- A DROPPED combo is left alone: nothing of ours was bound to it, and the rig's
-- intent ("this combo goes away") is still exactly what should happen to whatever
-- else holds it.
--
-- The rule is substituted but NOT marked applied: a removal moved nothing. A rig
-- that unbinds a combo it never binds — end4 strikes 13 conflicting ii combos off
-- before its own set — would otherwise report the rule as applied and suppress the
-- orphan report, while the key the person asked for was never bound anywhere.
-- "applied" is the one signal the whole design leans on.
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

-- Remove an owner's set without regard to the SHARED protection — for rollback
-- inside own().
--
-- Every removal is in a pcall: a handle may have died outside the registry, and a
-- single failing one mustn't abort tearing down the rest of the set — otherwise
-- half of the other rig's binds would stay behind and keep firing.
local function drop_owner(owner)
    local owned = registry[owner]
    if not owned then return end
    for i = #owned, 1, -1 do
        pcall(function() owned[i].handle:remove() end)
        owned[i] = nil
    end
end

__rig = {}

-- Attribute everything bound from here on to a rig.
--
-- Loading a config isn't a function you can wrap: hyprland.lua simply runs top
-- to bottom. The prelude calls begin(<rig>) on the first line, and the rig's whole
-- set lands in the registry under its name.
function __rig.begin(owner)
    current = owner
    load_rules(owner)
end

-- Run fn, attributing every bind it creates to owner.
-- Returns true, or false and the error text.
--
-- A failure halfway rolls back the half-applied set: the switch installs the new
-- set BEFORE removing the old one, so a failure has to bring the system back to
-- exactly the previous keys, not leave a stub on top of them.
function __rig.own(owner, fn)
    local outer = current
    current = owner
    load_rules(owner)
    local ok, err = pcall(fn)
    current = outer   -- a nested call inside begin() mustn't orphan the rest of the load
    if not ok then
        drop_owner(owner)
        return false, err
    end
    return true
end

-- Remove all of an owner's binds. The contract set is protected: a switch that
-- removed it would leave the system without the switcher itself (SUPER+SHIFT+D).
function __rig.drop(owner)
    if owner == SHARED then return end
    drop_owner(owner)
end

-- lua stdlib modules: their package.loaded entries must not be touched. The list
-- was measured on a live session (Hyprland on Lua 5.5) — everything else in
-- package.loaded belongs to the rig's config.
local STDLIB = {
    ["_G"] = true, ["coroutine"] = true, ["debug"] = true, ["io"] = true,
    ["math"] = true, ["os"] = true, ["package"] = true, ["string"] = true,
    ["table"] = true, ["utf8"] = true,
}

-- Forget the rig config's modules so require() in the set being loaded picks up
-- the TARGET rig's files instead of handing back the previous rig's cached values.
--
-- Called BEFORE __rig.own(<new rig>), otherwise dofile would pull in the wrong variables.
function __rig.reset_modules()
    for name in pairs(package.loaded) do
        if not STDLIB[name] then
            package.loaded[name] = nil
        end
    end
end

-- How many live binds an owner has.
function __rig.count(owner)
    local owned = registry[owner]
    return owned and #owned or 0
end

-- What the remap table did during this load: the entries in file order, each
-- saying whether it ever matched a bind.
--
-- An entry that never matched is ORPHANED — upstream moved its default and the
-- key the person asked for silently isn't there. Only the load can know that, so
-- it's recorded here rather than guessed by the surface afterwards.
function __rig.remaps(owner)
    return remaps[owner] or {}
end

-- Why this rig's table was refused, or nil.
--
-- load_rules drops a table that doesn't parse whole, on purpose: nothing in here
-- may cost a bind. But a refusal reverts EVERY rule in the file at once, and left
-- silent the only way to find out is to attempt an edit. Kept here so entry.lua
-- can say it at load time and the CLI can say it on demand.
function __rig.remap_error(owner)
    return errors[owner]
end

-- Remove the contract set IN ORDER TO RE-APPLY it.
--
-- drop() protects "shared" from a switch — there removing the contract would
-- leave the system without the switcher. Here the removal is intentional and
-- happens within a single application: the set is installed again right after.
--
-- Removal goes by HANDLES, not combo strings. Changing a contract combo means the
-- old string no longer exists in any config — there's nowhere to remove it by
-- name from, and it would stay until relogin. The registry remembers the handle.
function __rig.drop_shared()
    drop_owner(SHARED)
end

-- Who owns this bind.
--
-- The extractor (bin/rigbinds-dump) needs it: it reads a rig's set under the stub
-- and has to tell contract binds from rig binds — otherwise the reference can't
-- say which combo means the same thing in every rig.
--
-- Linear search: a rig's set is about a hundred binds, and this is called from
-- the CLI, not from the config load path.
function __rig.owner_of(handle)
    for owner, owned in pairs(registry) do
        for i = 1, #owned do
            if owned[i].handle == handle then return owner end
        end
    end
end
