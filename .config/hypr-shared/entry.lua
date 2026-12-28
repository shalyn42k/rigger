local HOME = os.getenv("HOME") or ""
local CONFIG = os.getenv("XDG_CONFIG_HOME") or (HOME .. "/.config")
local STATE = (os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")) .. "/rigger"
local function shared_dir()
    local src = debug.getinfo(1, "S").source:match("^@(.*)$") or ""
    local tried = {}

    local function add(path)
        local dir = path and path:match("^(.*)/[^/]+$")
        if dir and dir ~= "" then tried[#tried + 1] = dir end
    end

    add(src)
    if io.popen and src ~= "" then
        local pipe = io.popen("readlink -f -- '" .. src:gsub("'", "'\\''") .. "' 2>/dev/null")
        if pipe then
            local real = pipe:read("*l")
            pipe:close()
            add(real)
        end
    end
    add(CONFIG .. "/hypr-shared/entry.lua")

    for _, dir in ipairs(tried) do
        local probe = io.open(dir .. "/rigbinds.lua", "r")
        if probe then
            probe:close()
            return dir
        end
    end
    return tried[1] or "."
end

local HERE = shared_dir()
local BIN = CONFIG .. "/hypr-shared/bin/"

local function sh_quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function record(file, text)
    os.execute("mkdir -p " .. sh_quote(STATE))
    local f = io.open(STATE .. "/" .. file, "w")
    if not f then return end
    f:write(tostring(text), "\n")
    f:close()
end

os.remove(STATE .. "/last-error")

local function notify(title, body)
    local exec = rawget(_G, "__rigger_raw_exec") or hl.exec_cmd
    exec("notify-send -u critical " .. sh_quote(title) .. " " .. sh_quote(body or ""))
end

local function load_shared(name)
    local ok, err = pcall(dofile, HERE .. "/" .. name)
    if not ok then
        record("last-error", name .. ": " .. tostring(err))
        notify("rigger: " .. name .. " failed to load", tostring(err))
    end
    return ok
end

if not load_shared("rigbinds.lua") then
    __rig = {
        begin = function() end,
        own = function(_, fn) return pcall(fn) end,
        drop = function() end,
        drop_shared = function() end,
        reset_modules = function() end,
        count = function() return 0 end,
        owner_of = function() end,
        remaps = function() return {} end,
        remap_error = function() end,
    }
end

local raw_on, raw_exec = hl.on, hl.exec_cmd
__rigger_raw_exec = raw_exec

__rigger = {
    autostart = {},
    starters = {},
    collecting = true,
}

hl.on = function(event, handler)
    if event == "hyprland.start" then
        __rigger.starters[#__rigger.starters + 1] = handler
        return
    end
    return raw_on(event, handler)
end

hl.exec_cmd = function(cmd, ...)
    if not __rigger.collecting then
        return raw_exec(cmd, ...)
    end
    __rigger.autostart[#__rigger.autostart + 1] = tostring(cmd)
end

__rigger.env = {}
local raw_env = hl.env
if raw_env then
    hl.env = function(name, value, ...)
        __rigger.env[#__rigger.env + 1] = tostring(name) .. "=" .. tostring(value)
        return raw_env(name, value, ...)
    end
end

local function write_lists(lists)
    os.execute("mkdir -p " .. sh_quote(STATE))
    local failed
    for _, list in ipairs(lists) do
        local f, why = io.open(STATE .. "/" .. list[1] .. ".new", "w")
        local ok = f ~= nil
        if f then
            local wrote, werr = f:write(table.concat(list[2], "\0"))
            local closed, cerr = f:close()
            ok = wrote and closed
            why = werr or cerr
        end
        if not ok then
            failed = "couldn't write " .. list[1] .. ": " .. tostring(why)
            break
        end
    end
    for _, list in ipairs(lists) do
        local path = STATE .. "/" .. list[1]
        if not failed then
            local moved, why = os.rename(path .. ".new", path)
            if not moved then failed = "couldn't write " .. list[1] .. ": " .. tostring(why) end
        end
        if failed then os.remove(path .. ".new") end
    end
    if failed then record("last-error", failed) end
end

function __rigger.collect()
    __rigger.collecting = true
    for _, handler in ipairs(__rigger.starters) do
        pcall(handler)
    end
    __rigger.collecting = false

    pcall(write_lists, { { "autostart", __rigger.autostart }, { "env", __rigger.env } })
    return __rigger.autostart
end

local function read_active()
    local f = io.open(STATE .. "/active", "r")
    if not f then return nil end
    local name, path, hypr = f:read("l"), f:read("l"), f:read("l")
    f:close()
    if not name or name == "" or not hypr or hypr == "" then return nil end
    return { name = name, path = path, hypr = hypr }
end

local active = read_active()
if active then
    if __rig.reset_modules then __rig.reset_modules() end

    package.path = table.concat({
        active.hypr .. "/?.lua",
        active.hypr .. "/?/init.lua",
        CONFIG .. "/hypr/?.lua",
        CONFIG .. "/hypr/?/init.lua",
        package.path,
    }, ";")

    __rig.begin(active.name)

    if __rig.remap_error then
        local broken = __rig.remap_error(active.name)
        if broken then
            record("last-error", active.name .. "'s remap table is broken, so none"
                .. " of its rebinds are in effect: " .. tostring(broken))
            notify("rigger: " .. active.name .. "'s remap table is broken",
                tostring(broken))
        end
    end

    local ok, err = pcall(dofile, active.hypr .. "/hyprland.lua")
    __rig.begin(nil)

    if not ok then
        record("last-error", err)
        notify("rigger: rig " .. active.name .. " failed to load", tostring(err))
    end
else
    record("last-error", "no active rig selected")
    notify("rigger: no active rig", "declare one in ~/.config/rigger/rigs.conf and pick it with the switcher")
end

do
    local path = CONFIG .. "/hypr-local/hyprland.lua"
    local probe = io.open(path, "r")
    if probe then
        probe:close()
        local ok, err = pcall(dofile, path)
        if not ok then
            record("last-error", err)
            notify("rigger: machine config failed to load", tostring(err))
        end
    end
end

pcall(hl.window_rule, {
    match = { class = "dev\\.rigger\\.Settings" },
    float = true, size = "960 680", center = true,
    border_size = 1, border_color = "rgba(8c8c8cb3)",
})

if not load_shared("contract-binds.lua") then
    for keys, window in pairs({ ["SUPER + SHIFT + D"] = "menu", ["SUPER + SHIFT + B"] = "settings" }) do
        pcall(hl.unbind, keys)
        hl.bind(keys, hl.dsp.exec_cmd(sh_quote(BIN .. "rigger") .. " " .. window))
    end
end

raw_on("hyprland.start", function()
    __rigger.collect()
    raw_exec(sh_quote(BIN .. "rigger") .. " login")
end)

__rigger.collecting = false
