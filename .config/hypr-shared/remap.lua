
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$") or "."
local contract = dofile(here .. "/contract.lua")

local M = {}

M.normalize = contract.normalize

function M.dir(rig)
    local xdg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
    return xdg .. "/rigger/rigs/" .. rig
end

function M.path(rig)
    return M.dir(rig) .. "/binds"
end

function M.read(path)
    local entries, index = {}, {}
    local f, why, code = io.open(path, "r")
    if not f then
        if code == nil or code == 2 then return entries, index end
        error(("binds %s"):format(tostring(why)), 2)
    end

    local n = 0
    for line in f:lines() do
        n = n + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") then
            local from, to = trimmed:match("^(.-)%s*=%s*(.+)$")
            if not from or from == "" then
                f:close()
                error(("binds %s:%d: expected \"<combo> = <combo>\" or \"<combo> = -\", got %q")
                    :format(path, n, trimmed), 2)
            end

            local key = M.normalize(from)
            if index[key] then
                f:close()
                error(("binds %s:%d: %s is remapped twice"):format(path, n, key), 2)
            end

            local drop = (to == "-")
            local target
            if not drop then
                target = M.normalize(to)
                if target == "" then
                    f:close()
                    error(("binds %s:%d: %s has no combo to move onto")
                        :format(path, n, key), 2)
                end
            end

            local entry = {
                from = key,
                to = target,
                drop = drop,
                applied = false,
            }
            entries[#entries + 1] = entry
            index[key] = entry
        end
    end

    f:close()
    return entries, index
end

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.write(path, entries)
    local dir = path:match("^(.*)/[^/]+$")
    if dir then os.execute("mkdir -p " .. quote(dir)) end

    local tmp = path .. ".remap-new"
    local out = assert(io.open(tmp, "w"))
    out:write("# Rigger — this rig's own keys, remapped at bind time.\n")
    out:write("# <combo> = <combo> moves a bind; <combo> = - removes it.\n")
    for _, e in ipairs(entries) do
        assert(e.drop or e.to, "a rule that isn't a drop has no combo to move onto")
        out:write(("%s = %s\n"):format(e.from, e.drop and "-" or e.to))
    end
    out:close()

    local ok, err = pcall(M.read, tmp)
    if not ok then
        os.remove(tmp)
        error("the edit would make the file unreadable: " .. tostring(err), 0)
    end

    local moved, why = os.rename(tmp, path)
    if not moved then
        os.remove(tmp)
        error(("couldn't replace %s: %s"):format(path, tostring(why)), 0)
    end
end

return M
