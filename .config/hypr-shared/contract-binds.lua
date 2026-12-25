-- contract-binds.lua — the cross-rig contract (KEYBINDS.md §2.1): one combo in
-- every rig, and `rigdo` routes it to the ACTIVE rig's shell.
--
-- Spec: docs/design/2026-09-02-rig-switch-binds-ownership-design.md
--
-- The owner is "shared": this set survives any switch. That's not an
-- optimization but a safety requirement: SUPER+SHIFT+D, the switcher itself, is
-- in here. If it went away with the rig's set, a failed load of the new set
-- would leave the system with no way to switch back.
--
-- These binds don't need switching and there's no reason to: `rigdo` reads
-- profiles/active at the moment of the key press, so the same combo naturally
-- means different things in different rigs. That's the insight of the 2026-07-17
-- spec, and it still holds.
--
-- ORDER: this module is applied LAST, after the rig's set. The reason: hl.unbind
-- addresses by combo string without looking at the owner, so if the rig's set
-- removes conflicting combos before its own binds, it would also remove the
-- contract one had the contract loaded earlier. Going last and removing the
-- combo before binding its own, it always wins.
--
-- Same on a switch: the new rig's set may take a contract combo, and the switch is
-- a full config re-read, so this module is loaded again after the rig — last, as
-- always.
-- Our own directory: the module has to find its neighbours no matter where the
-- switcher is installed.
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/?.lua;" .. package.path
-- Clear the module cache before loading: package.loaded holds the copy from the
-- previous application, and a field newly added to contract.lua is missing from
-- it — bind() would get nil instead of a combo and break the whole application.
package.loaded["contract"] = nil
local contract = require("contract")

-- Every path and name below reaches a shell: quoted, so a HOME with a space or
-- an action name with a `;` in it stays one argument.
local function sh_quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- Under XDG_CONFIG_HOME, as entry.lua has it.
local dot    = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr-shared/bin/"
local rigger = sh_quote(dot .. "rigger")
local rigdo  = sh_quote(dot .. "rigdo")

-- Remove the combo, then bind ours: otherwise the rig's bind would keep firing
-- together with the contract one (a rebind stacks, measured on a live session: 99 -> 187).
local function bind(keys, dispatcher, opts)
    hl.unbind(keys)
    return hl.bind(keys, dispatcher, opts)
end

-- The combos the contract took this time go into state: after an action's combo
-- changes, the PREVIOUS one has to be removed, and it's only known from the last
-- application. The removal itself is done by bin/kbm apply with separate calls:
-- from inside this dofile the removal of a stale combo silently didn't work, while
-- from outside the result is visible.
local applied_file = (os.getenv("XDG_STATE_HOME")
    or (os.getenv("HOME") .. "/.local/state")) .. "/rigswitch/contract-applied"

local function remember(keys)
    os.execute("mkdir -p " .. sh_quote((applied_file:gsub("/[^/]+$", ""))))
    local f = io.open(applied_file, "w")
    if not f then return end
    f:write(table.concat(keys, "\n"), "\n")
    f:close()
end

-- Read and validate BEFORE binding anything: if parsing failed halfway, the
-- session would be left with half a contract.
local entries = contract.read()

-- Remove the previous contract set by handles. Within a single application: it's
-- installed again right after, so there's no window without the switcher.
--
-- The check for the function is for a session that started before it existed:
-- the prelude loads once at login, and the old copy doesn't know about
-- drop_shared. There the string-based rollback in bin/kbm apply kicks in.
if __rig.drop_shared then __rig.drop_shared() end

__rig.own("shared", function()
    local applied = {}

    -- The switcher itself. It's deliberately NOT in the data: it's the emergency
    -- exit, and a file that can get broken shouldn't be able to take it away.
    bind(contract.SWITCHER_KEYS, hl.dsp.exec_cmd(rigger .. " menu"))
    applied[#applied + 1] = contract.SWITCHER_KEYS

    -- The keybinds reference. Also a project surface rather than a rig action: it's
    -- the same in any rig and is called directly, bypassing rigdo.
    bind(contract.KBM_KEYS, hl.dsp.exec_cmd(rigger .. " settings"))
    applied[#applied + 1] = contract.KBM_KEYS

    -- The rest comes from contract.conf. What a combo does is up to the rig, via a
    -- file in its actions/; this only says "which combo means which action".
    for _, entry in ipairs(entries) do
        bind(entry.keys, hl.dsp.exec_cmd(rigdo .. " " .. sh_quote(entry.action)), entry.opts)
        applied[#applied + 1] = entry.keys
    end

    remember(applied)
end)
