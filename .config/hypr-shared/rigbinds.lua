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

local raw_bind = hl.bind
local raw_unbind = hl.unbind

hl.bind = function(keys, ...)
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
hl.unbind = function(keys, ...)
    for _, owned in pairs(registry) do
        for i = #owned, 1, -1 do
            if owned[i].keys == keys then
                table.remove(owned, i)
            end
        end
    end
    return raw_unbind(keys, ...)
end

-- The owner of the cross-rig contract (KEYBINDS.md §2 + volume/brightness).
-- Loaded once at session start and survives any switch.
local SHARED = "shared"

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
