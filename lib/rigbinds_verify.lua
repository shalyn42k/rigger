-- Comparing the set derived from code with a live `hyprctl binds -j`.
--
-- The accuracy anchor for the whole extractor. KEYBINDS.md records that the code
-- derivation matched a live caelestia measurement exactly, 92 of 92 — but that was
-- done once and by hand. Here the check is repeatable: a change that makes the
-- extractor stop seeing part of a set is caught by a test, not by the keyboard.
local rigload = require("rigload")
local combo   = require("combo")

local M = {}

-- Hyprland's modifier mask bits. Taken from a live measurement on 2026-09-04:
-- the values seen were 0, 1, 4, 8, 64, 65, 68, 72 — i.e. SHIFT=1, CTRL=4, ALT=8,
-- SUPER=64 and their sums. No guessing here: a wrong bit would produce a
-- difference out of nowhere.
local BITS = {
    { 64, "SUPER" },
    { 4,  "CTRL"  },
    { 8,  "ALT"   },
    { 1,  "SHIFT" },
}

-- The shell's indicator binds: not declared in the rig's set, not found in code.
-- They were excluded in the 2026-09-04 measurement too.
local IGNORE = { Caps_Lock = true, Num_Lock = true }

local function keys_from(mask, key)
    local parts = {}
    for _, bit in ipairs(BITS) do
        if mask & bit[1] ~= 0 then parts[#parts + 1] = bit[2] end
    end
    parts[#parts + 1] = key
    return combo.normalize(table.concat(parts, " + "))
end

-- The set of combos from a live measurement.
function M.live_set(raw)
    local set = {}
    -- In a hyprctl object "modmask" comes before "key", so the pair is caught in
    -- a single pass.
    for mask, key, after in raw:gmatch('"modmask":%s*(%d+).-"key":%s*"([^"]*)"()') do
        -- A bind made by keycode ("code:191") has an empty "key" and the code
        -- in the next field.
        if key == "" then
            local code = raw:match('^%s*,%s*"keycode":%s*(%d+)', after)
            if code then key = "code:" .. code end
        end
        if not IGNORE[key] then
            set[keys_from(tonumber(mask), key)] = true
        end
    end
    return set
end

-- Returns (ok, report).
function M.report(rig, raw)
    local live = M.live_set(raw)
    local binds, partial, _, _, local_error = rigload.load(rig)

    local derived = {}
    for _, b in ipairs(binds) do derived[combo.normalize(b.keys)] = true end

    local only_live, only_derived = {}, {}
    for k in pairs(live) do
        if not derived[k] then only_live[#only_live + 1] = k end
    end
    for k in pairs(derived) do
        if not live[k] then only_derived[#only_derived + 1] = k end
    end
    table.sort(only_live)
    table.sort(only_derived)

    local function count(set)
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        return n
    end

    local lines = {
        ("live:      %d combos"):format(count(live)),
        ("from code: %d combos"):format(count(derived)),
    }
    if partial then
        lines[#lines + 1] = "set loaded partially: " .. partial
    end
    if local_error then
        lines[#lines + 1] = "machine config failed to load: " .. local_error
    end
    for _, k in ipairs(only_live) do
        lines[#lines + 1] = "  live only:      " .. k
    end
    for _, k in ipairs(only_derived) do
        lines[#lines + 1] = "  from code only: " .. k
    end

    local ok = (#only_live == 0 and #only_derived == 0 and not partial and not local_error)
    return ok, table.concat(lines, "\n")
end

return M
