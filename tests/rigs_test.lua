-- The rig registry: the only place where the project knows where rigs live.
--
-- The format is "key = value". `rigs = <folder>` scans that folder — every
-- subfolder where hypr/hyprland.lua is found is a rig, named after the subfolder.
-- Any other key is a rig name, and its value is the path.
--
-- Rigger adapts to the rig's layout rather than the other way around: the hypr
-- directory is looked for up to three levels deep, and its parent becomes the
-- rig's config root (the directories linked into ~/.config live next to it).
package.path = "../lib/?.lua;./?.lua;" .. package.path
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

-- A sandbox with real directories: the registry looks at the disk, so fixtures
-- have to be on it.
local SANDBOX = os.tmpname()
os.remove(SANDBOX)
local function sh(cmd) os.execute(cmd) end
sh("mkdir -p '" .. SANDBOX .. "'")

local function mkrig(path)
    sh("mkdir -p '" .. SANDBOX .. "/" .. path .. "'")
    local f = assert(io.open(SANDBOX .. "/" .. path .. "/hyprland.lua", "w"))
    f:write("-- fixture\n")
    f:close()
end

local function conf(text)
    local path = SANDBOX .. "/rigs.conf"
    local f = assert(io.open(path, "w"))
    f:write((text:gsub("@", SANDBOX)))
    f:close()
    return path
end

local function by_name(list)
    local out = {}
    for _, rig in ipairs(list) do out[rig.name] = rig end
    return out
end

-- Fixtures: three layouts a rig can arrive in.
mkrig("rigs/alpha/hypr")              -- hypr at the top level
mkrig("rigs/beta/.config/hypr")       -- a dotfiles repo: .config/hypr
mkrig("elsewhere/gamma/dots/.config/hypr")
sh("mkdir -p '" .. SANDBOX .. "/rigs/notarig'")
sh("ln -sfn '" .. SANDBOX .. "/rigs/alpha' '" .. SANDBOX .. "/rigs/active'")

it("a single rig line is read: name on the left, path on the right", function()
    local list = rigs.list(conf("Alpha = @/rigs/alpha\n"))
    if #list ~= 1 then error("expected 1 rig, got " .. #list, 2) end
    if list[1].name ~= "Alpha" then error("name: " .. list[1].name, 2) end
    if list[1].path ~= SANDBOX .. "/rigs/alpha" then error("path: " .. list[1].path, 2) end
end)

it("a name may contain spaces", function()
    local list = rigs.list(conf("Work rig = @/rigs/alpha\n"))
    if list[1].name ~= "Work rig" then error("name: " .. tostring(list[1].name), 2) end
end)

it("the hypr directory and the config root are resolved", function()
    local list = rigs.list(conf("Alpha = @/rigs/alpha\n"))
    if list[1].hypr ~= SANDBOX .. "/rigs/alpha/hypr" then
        error("hypr: " .. tostring(list[1].hypr), 2)
    end
    if list[1].root ~= SANDBOX .. "/rigs/alpha" then
        error("root: " .. tostring(list[1].root), 2)
    end
end)

it("hypr is found inside .config, and the root is that .config", function()
    local list = rigs.list(conf("Beta = @/rigs/beta\n"))
    if list[1].hypr ~= SANDBOX .. "/rigs/beta/.config/hypr" then
        error("hypr: " .. tostring(list[1].hypr), 2)
    end
    if list[1].root ~= SANDBOX .. "/rigs/beta/.config" then
        error("root: " .. tostring(list[1].root), 2)
    end
end)

it("hypr is found three levels deep", function()
    local list = rigs.list(conf("Gamma = @/elsewhere/gamma\n"))
    if list[1].hypr ~= SANDBOX .. "/elsewhere/gamma/dots/.config/hypr" then
        error("hypr: " .. tostring(list[1].hypr), 2)
    end
end)

it("rigs = <folder> picks up every subfolder that is a rig", function()
    local list = rigs.list(conf("rigs = @/rigs\n"))
    local got = by_name(list)
    if not got.alpha then error("alpha wasn't found", 2) end
    if not got.beta then error("beta wasn't found", 2) end
    if got.notarig then error("a folder without hypr/hyprland.lua isn't a rig", 2) end
end)

it("a symlink to an already found rig isn't a second rig", function()
    -- The active-rig symlink often lives next to the rigs. Counting it as a rig
    -- would put the same rig in the switcher twice.
    local list = rigs.list(conf("rigs = @/rigs\n"))
    local got = by_name(list)
    if got.active then error("the active symlink was counted as a rig", 2) end
end)

it("a line naming a scanned folder wins the name", function()
    local list = rigs.list(conf("rigs = @/rigs\nCaelestia = @/rigs/alpha\n"))
    local got = by_name(list)
    if got.alpha then error("the scanned name survived next to the explicit one", 2) end
    if not got.Caelestia then error("the explicit name isn't in the list", 2) end
    if got.Caelestia.path ~= SANDBOX .. "/rigs/alpha" then
        error("path: " .. got.Caelestia.path, 2)
    end
end)

it("several rigs = lines are all scanned", function()
    local list = rigs.list(conf("rigs = @/rigs\nrigs = @/elsewhere\n"))
    local got = by_name(list)
    if not got.alpha or not got.gamma then
        error("not every folder was scanned: " .. #list .. " rigs", 2)
    end
end)

it("a tilde expands to the home directory", function()
    -- The path is checked against the disk, so a fixture in the real home would be
    -- needed to see it in the list. The expansion is visible in the problem text,
    -- which is enough: an unexpanded "~/rigs/one" would be reported verbatim.
    local _, problems = rigs.list(conf("Rig = ~/rigs/one\n"))
    local home = os.getenv("HOME")
    if #problems == 0 then error("a nonexistent path must be reported", 2) end
    if not problems[1]:find(home .. "/rigs/one", 1, true) then
        error("not expanded: " .. problems[1], 2)
    end
end)

it("comments and blank lines are skipped", function()
    local list = rigs.list(conf("# comment\n\nAlpha = @/rigs/alpha\n"))
    if #list ~= 1 then error("expected 1 rig, got " .. #list, 2) end
end)

it("the old format without = fails with its line number", function()
    -- "name path" was the format before 2026-09-12. Silently skipping such a line
    -- would mean losing a rig, and the only way to notice would be reading the config.
    local ok, err = pcall(rigs.list, conf("Alpha = @/rigs/alpha\ncaelestia /some/path\n"))
    if ok then error("expected an error", 2) end
    if not tostring(err):match("2") then
        error("no line number in the message: " .. tostring(err), 2)
    end
end)

it("path() returns the path by name", function()
    local file = conf("Alpha = @/rigs/alpha\nBeta = @/rigs/beta\n")
    if rigs.path("Beta", file) ~= SANDBOX .. "/rigs/beta" then
        error("got " .. tostring(rigs.path("Beta", file)), 2)
    end
end)

it("an unknown rig is an error, not silence", function()
    local file = conf("Alpha = @/rigs/alpha\n")
    local ok, err = pcall(rigs.path, "no-such", file)
    if ok then error("expected an error", 2) end
    if not tostring(err):match("no%-such") then
        error("no rig name in the message: " .. tostring(err), 2)
    end
end)

it("find() returns the whole entry, with hypr and root", function()
    local file = conf("Alpha = @/rigs/alpha\n")
    local rig = rigs.find("Alpha", file)
    if rig.hypr ~= SANDBOX .. "/rigs/alpha/hypr" then
        error("hypr: " .. tostring(rig.hypr), 2)
    end
end)

it("a declared folder that isn't a rig is reported, not silently dropped", function()
    local list, problems = rigs.list(conf("Ghost = @/rigs/notarig\n"))
    if #list ~= 0 then error("a folder without hypr/hyprland.lua became a rig", 2) end
    if not problems or #problems == 0 then error("the problem wasn't reported", 2) end
    if not tostring(problems[1]):match("Ghost") then
        error("the report doesn't name the rig: " .. tostring(problems[1]), 2)
    end
end)

it("the directories linked into ~/.config are the ones next to hypr", function()
    sh("mkdir -p '" .. SANDBOX .. "/rigs/alpha/kitty' '" .. SANDBOX .. "/rigs/alpha/.git'"
       .. " '" .. SANDBOX .. "/rigs/alpha/actions'")
    local rig = rigs.find("Alpha", conf("Alpha = @/rigs/alpha\n"))
    local links = {}
    for _, d in ipairs(rigs.links(rig)) do links[d] = true end
    if not links.kitty then error("kitty isn't in the link set", 2) end
    if links.hypr then error("hypr is linked separately, not as part of the set", 2) end
    if links[".git"] then error("a hidden directory got into the link set", 2) end
    if links.actions then error("a rigger service directory got into the link set", 2) end
end)

it("a directory can be excluded from the link set", function()
    -- A rig often carries things that look like config directories but aren't —
    -- a vendored copy of a shell's source, for instance. The exclusion lives on
    -- rigger's side, so the rig stays untouched.
    sh("mkdir -p '" .. SANDBOX .. "/xdg/rigger/rigs/Alpha' '" .. SANDBOX .. "/rigs/alpha/shell'")
    local f = assert(io.open(SANDBOX .. "/xdg/rigger/rigs/Alpha/exclude", "w"))
    f:write("shell\n# a comment\n")
    f:close()

    local rig = rigs.find("Alpha", conf("Alpha = @/rigs/alpha\n"))
    local saved = os.getenv("XDG_CONFIG_HOME")
    -- The lookup reads XDG_CONFIG_HOME, and lua can't set it; the check runs in a
    -- child that can.
    local cmd = ("XDG_CONFIG_HOME=%s/xdg lua -e 'package.path=\"../lib/?.lua;./?.lua;\"..package.path; " ..
        "local r=require(\"rigs\"); local rig=r.find(\"Alpha\", \"%s/rigs.conf\"); " ..
        "io.write(table.concat(r.links(rig), \" \"))'"):format(SANDBOX, SANDBOX)
    local pipe = assert(io.popen(cmd))
    local got = pipe:read("a")
    pipe:close()

    if got:find("shell", 1, true) then
        error("the excluded directory is still in the set: " .. got, 2)
    end
    if not got:find("kitty", 1, true) then
        error("the exclusion took out more than it should: " .. got, 2)
    end
end)

sh("rm -rf '" .. SANDBOX .. "'")
print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
