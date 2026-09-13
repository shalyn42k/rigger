-- Loading a rig's FULL entry point (hypr/hyprland.lua) under the `hl` stub.
--
-- Spec: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
--
-- rig_keybinds_test loads only the bind set. Here it's the rig's whole config, the
-- way Hyprland does it at session start: the prelude, every require, the overrides,
-- the contract last. The point of this test is one thing: **don't log into a broken
-- rig**. An error in the entry point (a typo in package.path, a missing module, a
-- stray require) otherwise only shows up on a live relogin, and it costs a black screen.
--
-- The 2026-09-02 session ended with two compositor crashes precisely because the
-- checks ran on a live desktop. This file is an attempt to move everything that can
-- be moved onto the desk.
package.path = "../lib/?.lua;./?.lua;" .. package.path
-- own()/begin() now read $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds (bind-time
-- remap) on every call. This file dofiles the DEPLOYED prelude, via $HOME, not
-- this checkout's — so once this branch is installed, a bare run here would read
-- whatever remap table happens to exist on the machine it's running on.
-- XDG_CONFIG_HOME is the only thing sandboxed; rigs.conf is carried in so rigs
-- still resolve by name the way they do outside the sandbox.
require("sandbox_xdg").ensure(true)
local hl_stub = require("hl_stub")
-- The rig's path comes from the registry: rigs live outside the project, and
-- REPO .. "profiles/" would look for them inside it.
local rigs = require("rigs")


local passed, failed = 0, 0
local function it(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("  ok   " .. name)
    else
        failed = failed + 1
        print("  FAIL " .. name .. "\n       " .. tostring(err))
    end
end

local REPO = "../"

-- Every rig is on the lua provider now: the hyprlang branch left with ilyamiro.
local ENTRYPOINTS = {
    caelestia   = "/hypr/hyprland.lua",
    serpantinum = "/hypr/hyprland.lua",
}

-- The entry point resolves require through ~/.config/hypr — a symlink to the
-- ACTIVE rig. In a test the active rig can be anything, so we point it at the
-- directory of the rig being checked: that way the test sees what Hyprland would
-- see after ensure_links moved the symlinks to this rig.
local function load_entrypoint(rig, entry)
    local hl, live, config = hl_stub.new()
    _G.hl = hl
    _G.__rig = nil
    _G.HOME = os.getenv("HOME")
    _G.is_file_exists = function(path)
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end

    local saved_path = package.path
    local saved_loaded = {}
    for k, v in pairs(package.loaded) do saved_loaded[k] = v end

    package.path = table.concat({
        rigs.path(rig) .. "/hypr/?.lua",
        rigs.path(rig) .. "/hypr/?/init.lua",
        saved_path,
    }, ";")

    local ok, err = pcall(dofile, rigs.path(rig) .. entry)

    package.path = saved_path
    -- Rig entry points require their own modules; without a reset the second rig
    -- would get the first rig's modules from the cache.
    for k in pairs(package.loaded) do
        if saved_loaded[k] == nil then package.loaded[k] = nil end
    end

    return ok, err, live, _G.__rig, config
end

for rig, entry in pairs(ENTRYPOINTS) do
    it(rig .. ": full hyprland.lua loads without error", function()
        local ok, err = load_entrypoint(rig, entry)
        if not ok then error(tostring(err), 2) end
    end)

    -- Every bind has an owner, so a switch can tell the rig's set from the
    -- contract's. A rig doesn't have to do anything for that — rigger's entry point
    -- brings the registry up before loading it — but these two rigs still carry the
    -- prelude themselves, and loading it twice must not split ownership between two
    -- registries. The arithmetic catches that: the sum over owners has to match the
    -- number of live binds.
    it(rig .. ": every bind is owned", function()
        local ok, err, live, reg = load_entrypoint(rig, entry)
        if not ok then error(tostring(err), 2) end
        if not reg then error("__rig never came up — the registry didn't load", 2) end

        local owned = reg.count("shared") + reg.count(rig)
        if owned ~= #live then
            error(("owners hold %d binds, %d are live — %d went past the registry")
                :format(owned, #live, #live - owned), 2)
        end
    end)

    -- The contract loads last and survives a switch. If it's empty, the entry point
    -- didn't include it — and the SUPER+SHIFT+D switcher won't appear.
    it(rig .. ": contract set is loaded and non-empty", function()
        local ok, err, _, reg = load_entrypoint(rig, entry)
        if not ok then error(tostring(err), 2) end
        if reg.count("shared") == 0 then
            error("the contract isn't loaded: the shared owner is empty", 2)
        end
    end)

    -- The tab bar look (ALT+Q groups windows) is the only group setting the switch
    -- does NOT re-apply by itself: the switch only sends
    -- group.col.border_* and leaves the bar alone. While only caelestia set it,
    -- logging into caelestia was enough for the tabs to stay its own — already in
    -- serpantinum and until Hyprland restarted. So we require it of EVERY rig: the
    -- entry point configures the bar itself.
    it(rig .. ": configures the groupbar (tabs don't leak across rigs)", function()
        local ok, err, _, _, config = load_entrypoint(rig, entry)
        if not ok then error(tostring(err), 2) end

        local gb = ((config.group or {}).groupbar)
        if not gb then error("group.groupbar isn't set at all", 2) end

        -- Shape and color are checked together: the shared file sets them in one
        -- call, and half of it would mean the rig calls it wrong.
        for _, key in ipairs({ "font_family", "height", "text_color" }) do
            if gb[key] == nil then error("group.groupbar." .. key .. " isn't set", 2) end
        end
        for _, key in ipairs({ "active", "inactive", "locked_active", "locked_inactive" }) do
            local v = (gb.col or {})[key]
            if type(v) ~= "string" or v == "" then
                error("group.groupbar.col." .. key .. " isn't set", 2)
            end
        end
    end)
end

-- The switch applies a rig's layers with runtime chunks. No chunk means the stage
-- silently does nothing, and the layer stays from the rig you LOGGED INTO. That's
-- how serpantinum lost first its animations and then its window rules: both stages
-- reported success, there was simply nothing to apply.
--
-- rules-runtime isn't required: a rig may have no rules at all (serpantinum has
-- neither its own nor upstream's). The rest are required.
local REQUIRED_CHUNKS = { "animations-runtime.lua", "settings-runtime.lua" }

for rig in pairs(ENTRYPOINTS) do
    it(rig .. ": has every runtime chunk the switch applies", function()
        local missing = {}
        for _, chunk in ipairs(REQUIRED_CHUNKS) do
            local f = io.open(rigs.path(rig) .. "/" .. chunk, "r")
            if f then f:close() else missing[#missing + 1] = chunk end
        end
        if #missing > 0 then
            error(("missing chunks: %s — the matching switch stages will be no-ops")
                :format(table.concat(missing, ", ")), 2)
        end
    end)

    -- Having the chunk isn't enough — it has to LOAD and set the tab bar. Login and
    -- the hot switch take different paths (require from the entry point versus a
    -- dofile through hyprctl eval), and the tab leak lived in the second one:
    -- caelestia's entry point colored the bar, while the settings-runtime of the rig
    -- you were leaving for didn't rewrite it. We check the path the bug came through.
    it(rig .. ": settings-runtime re-applies the groupbar on a hot switch", function()
        local hl, _, config = hl_stub.new()
        _G.hl = hl
        _G.HOME = os.getenv("HOME")

        local saved_path = package.path
        local saved_loaded = {}
        for k, v in pairs(package.loaded) do saved_loaded[k] = v end

        local ok, err = pcall(dofile, rigs.path(rig) .. "/settings-runtime.lua")

        package.path = saved_path
        for k in pairs(package.loaded) do
            if saved_loaded[k] == nil then package.loaded[k] = nil end
        end

        if not ok then error(tostring(err), 2) end

        local active = (((config.group or {}).groupbar or {}).col or {}).active
        if type(active) ~= "string" or active == "" then
            error("the chunk loaded, but group.groupbar.col.active isn't set — " ..
                  "on a switch the tabs will stay from the previous rig", 2)
        end
    end)
end

-- The reload stage of the switch. It's the stage that actually swaps the rig —
-- Hyprland re-reads rigger's entry point in a fresh lua state — and it has to come
-- after the stages that apply layers through hyprctl eval, or they'd be thrown away
-- by the re-read. It also covers what eval can't reach at all: the renderer's
-- texture cache, measured 2026-09-04 (the tab bar kept the previous rig's color
-- until the group was rebuilt by hand).
--
-- The test is static: a live switch can't be raised here. It catches exactly what
-- this stage risks — quietly disappearing when the stage order is edited.
it("switch runs a reload stage, and it comes after the eval stages", function()
    local f = assert(io.open(REPO .. "bin/rigger", "r"), "no bin/rigger")
    local src = f:read("*a")
    f:close()

    local rules  = src:find("stage%s+rules%s+apply_chunk")
    local reload = src:find("stage%s+reload%s+apply_reload")
    if not reload then
        error("the reload stage isn't wired up — the rig wouldn't actually change", 2)
    end
    if not rules or reload < rules then
        error("the reload stage has to come AFTER the eval stages, otherwise they override it", 2)
    end

    local daemons = src:find("stage%s+daemons%s+apply_daemons")
    if not daemons or daemons < reload then
        error("daemons has to come after reload: the autostart is collected from the reloaded config", 2)
    end
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
