-- Isolating a test's $XDG_CONFIG_HOME from the one thing that changed with
-- bind-time remap: __rig.begin()/__rig.own() (rigbinds.lua) now resolve
-- $XDG_CONFIG_HOME/rigger/rigs/<owner>/binds on every call. A test that was pure
-- in-memory bookkeeping before that (rigbinds_test.lua), or one that loads a REAL
-- rig's profile through rigs.conf (rig_keybinds_test.lua, rigload_test.lua), must
-- not have its result depend on whatever remap table happens to exist on the
-- machine it runs on — creating one is the entire point of the feature, so a test
-- that isn't sandboxed starts depending on it the moment it exists.
--
-- lua has no os.setenv, so isolation means re-executing this same file once, as a
-- child process that inherits a sandboxed XDG_CONFIG_HOME. A marker env var
-- stops the child from sandboxing itself again.
--
-- Spec: docs/design/2026-09-12-surfaces-rework-design.md
local M = {}

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- carry_rigs_conf: true copies whatever rigs.conf the REAL environment already
-- resolves to (the user's, or the project's example fallback) into the sandbox,
-- so a test that resolves a rig BY NAME keeps finding the same real profiles it
-- did before. false leaves the sandbox's rigs.conf absent — for a test that never
-- looks a rig up by name and has no business touching the registry at all.
--
-- The same flag also carries contract.conf, for the same reason: it's reference
-- data next to rigs.conf, not the remap state this sandbox exists to isolate.
-- Without it, contract.lua falls back to the shipped default — declared empty on
-- purpose — and every contract bind (launcher, shell, ...) disappears from
-- whatever a rig-loading test measures, on both sides of a comparison equally. A
-- missing real file is a normal state, not an error, exactly like rigs.conf: a
-- test never fails for want of a contract.conf that was never written.
--
-- Either way, $XDG_CONFIG_HOME/rigger/rigs/ in the sandbox starts and stays
-- empty: that directory is the only thing being isolated.
function M.ensure(carry_rigs_conf)
    if os.getenv("RIGGER_TEST_XDG_SANDBOX") then return end

    local sandbox = os.tmpname()
    os.remove(sandbox)
    assert(os.execute("mkdir -p " .. quote(sandbox .. "/rigger/rigs")))
    -- State goes in the sandbox too. Loading a rig reaches contract-binds.lua's
    -- remember(), which falls back to $HOME/.local/state — the user's real one.
    -- Isolating the config and leaving the state behind still writes to the
    -- machine the test runs on.
    assert(os.execute("mkdir -p " .. quote(sandbox .. "/state")))

    if carry_rigs_conf then
        local rigs = require("rigs")
        local real = io.open(rigs.config_path(), "r")
        if real then
            local out = assert(io.open(sandbox .. "/rigger/rigs.conf", "w"))
            out:write(real:read("a"))
            real:close()
            out:close()
        end

        local xdg = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
        local real_contract = io.open(xdg .. "/rigger/contract.conf", "r")
        if real_contract then
            local out = assert(io.open(sandbox .. "/rigger/contract.conf", "w"))
            out:write(real_contract:read("a"))
            real_contract:close()
            out:close()
        end
    end

    -- arg[-1] is the interpreter itself (run.sh may resolve to lua, lua5.4 or
    -- luajit) and arg[0] this same script — re-running the exact same file the
    -- exact same way, just with the sandboxed environment added.
    local cmd = ("RIGGER_TEST_XDG_SANDBOX=1 XDG_CONFIG_HOME=%s XDG_STATE_HOME=%s %s %s")
        :format(quote(sandbox), quote(sandbox .. "/state"),
                quote(arg[-1] or "lua"), quote(arg[0]))
    local ok = os.execute(cmd)
    os.execute("rm -rf " .. quote(sandbox))
    -- Spelled out rather than `ok and 0 or 1`. os.execute returns a BOOLEAN from
    -- 5.2 on and the exit CODE under LuaJIT (5.1) — where 1 is truthy, so the
    -- short idiom turned a FAILING sandboxed test into a pass. run.sh falls back
    -- to luajit when nothing else is installed, and a silently green suite is
    -- worse than the thing this sandbox guards.
    os.exit((ok == true or ok == 0) and 0 or 1)
end

return M
