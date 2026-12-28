local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
package.path = here .. "/?.lua;" .. package.path
package.loaded["contract"] = nil
local contract = require("contract")

local function sh_quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local dot    = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr-shared/bin/"
local rigger = sh_quote(dot .. "rigger")
local rigdo  = sh_quote(dot .. "rigdo")

local function bind(keys, dispatcher, opts)
    hl.unbind(keys)
    return hl.bind(keys, dispatcher, opts)
end

local applied_file = (os.getenv("XDG_STATE_HOME")
    or (os.getenv("HOME") .. "/.local/state")) .. "/rigswitch/contract-applied"

local function remember(keys)
    os.execute("mkdir -p " .. sh_quote((applied_file:gsub("/[^/]+$", ""))))
    local f = io.open(applied_file, "w")
    if not f then return end
    f:write(table.concat(keys, "\n"), "\n")
    f:close()
end

local readable, entries = pcall(contract.read)
local problem = not readable and entries or nil

if __rig.drop_shared then __rig.drop_shared() end

__rig.own("shared", function()
    local applied = {}

    bind(contract.SWITCHER_KEYS, hl.dsp.exec_cmd(rigger .. " menu"))
    applied[#applied + 1] = contract.SWITCHER_KEYS

    bind(contract.KBM_KEYS, hl.dsp.exec_cmd(rigger .. " settings"))
    applied[#applied + 1] = contract.KBM_KEYS

    for _, entry in ipairs(readable and entries or {}) do
        local bound, why = pcall(bind, entry.keys, hl.dsp.exec_cmd(rigdo .. " " .. sh_quote(entry.action)), entry.opts)
        if bound then
            applied[#applied + 1] = entry.keys
        else
            problem = problem or ("contract: %s = %s: %s"):format(entry.action, entry.keys, tostring(why))
        end
    end

    remember(applied)
end)

if problem then error(problem, 0) end
