-- Reading and writing a rig's remap table (.config/hypr-shared/remap.lua).
--
-- The file moves a rig's own keys WITHOUT touching the rig: the substitution
-- happens at bind time in the prelude. This module owns the format and nothing
-- else, so everything here is about parsing, normalizing and round-tripping.
--
-- Paths are passed in explicitly rather than taken from the environment: lua has
-- no os.setenv, and a test that read the real ~/.config would be a test that
-- touches the machine it runs on. remap.path() is covered from
-- tests/remap_prelude_test.sh, which can export XDG_CONFIG_HOME.
--
-- Spec: docs/design/2026-09-12-surfaces-rework-design.md
package.path = "../lib/?.lua;./?.lua;../.config/hypr-shared/?.lua;" .. package.path
local remap    = require("remap")
local combo    = require("combo")
local contract = require("contract")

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

local function assert_eq(got, want, what)
    if got ~= want then
        error(("%s: got %s, want %s"):format(what or "value", tostring(got), tostring(want)), 2)
    end
end

local SANDBOX = os.tmpname()
os.remove(SANDBOX)
os.execute("mkdir -p '" .. SANDBOX .. "'")

local n = 0
local function write(text)
    n = n + 1
    local path = ("%s/binds-%d"):format(SANDBOX, n)
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
    return path
end

it("a missing file is not an error and gives no entries", function()
    local entries, index = remap.read(SANDBOX .. "/nothing-here")
    assert_eq(#entries, 0, "entry count")
    assert_eq(next(index), nil, "index is empty")
end)

-- "not there" and "there but unreadable" are two different states, and only the
-- first one is normal: no rig has a table until somebody remaps it. A file that
-- exists and can't be read reverts EVERY rule in it, and read as "no file" it does
-- so with no remap_error, no notification and an empty-looking table in the
-- surface — precisely the silent failure the error plumbing exists to prevent.
--
-- The safety property is unchanged: the rules still revert, because nothing at
-- config load may cost a bind. They just revert loudly.
local unreadable = write("SUPER + F = SUPER + G\n")
os.execute("chmod 000 '" .. unreadable .. "'")
local probe = io.open(unreadable, "r")
if probe then
    -- root reads anything, so there is no permission here to be denied and
    -- nothing to assert. Said out loud rather than passed quietly.
    probe:close()
    print("  skip  an unreadable table is refused (nothing can be made unreadable here)")
else
    it("a table that exists but cannot be read is refused, not read as empty", function()
        local ok, err = pcall(remap.read, unreadable)
        assert_eq(ok, false, "read refused")
        if not tostring(err):find(unreadable, 1, true) then
            error("the error doesn't name the file: " .. tostring(err), 2)
        end
    end)
end
os.execute("chmod 644 '" .. unreadable .. "'")

it("both sides of a rule are normalized", function()
    local entries, index = remap.read(write("mod+F = SHIFT + SUPER + F\n"))
    assert_eq(#entries, 1, "entry count")
    assert_eq(entries[1].from, "SUPER + F", "from")
    assert_eq(entries[1].to, "SUPER + SHIFT + F", "to")
    assert_eq(entries[1].drop, false, "drop")
    assert_eq(index["SUPER + F"], entries[1], "the index holds the same table")
end)

it("a new entry has not been applied yet", function()
    local entries = remap.read(write("SUPER + F = SUPER + G\n"))
    assert_eq(entries[1].applied, false, "applied")
end)

it("a dash on the right means the bind goes away", function()
    local entries = remap.read(write("SUPER + T = -\n"))
    assert_eq(entries[1].drop, true, "drop")
    assert_eq(entries[1].to, nil, "to")
end)

it("comments and blank lines are skipped", function()
    local entries = remap.read(write("# a note\n\n   \nSUPER + F = SUPER + G\n"))
    assert_eq(#entries, 1, "entry count")
end)

it("a malformed line names the file and the line", function()
    local path = write("SUPER + F = SUPER + G\nnonsense\n")
    local ok, err = pcall(remap.read, path)
    assert_eq(ok, false, "read refused")
    if not tostring(err):match(":2:") then
        error("the error doesn't name line 2: " .. tostring(err), 2)
    end
end)

-- A hand-written "SUPER + F = +" normalizes to nothing on the right. Left alone it
-- becomes hl.bind(""), which loses the bind while the rule reports as applied —
-- i.e. exactly the silent failure the format is built to avoid. rigremap.set
-- refuses it on the write path; the read path is where a hand-edited file arrives.
it("a target that normalizes to empty is refused", function()
    local path = write("SUPER + F = +\n")
    local ok, err = pcall(remap.read, path)
    assert_eq(ok, false, "read refused")
    if not tostring(err):match(":1:") then
        error("the error doesn't name line 1: " .. tostring(err), 2)
    end
end)

it("the same combo remapped twice is refused", function()
    local path = write("SUPER + F = SUPER + G\nmod + F = SUPER + H\n")
    local ok, err = pcall(remap.read, path)
    assert_eq(ok, false, "read refused")
    if not tostring(err):match("twice") then
        error("unexpected error: " .. tostring(err), 2)
    end
end)

it("write then read round-trips a move and a drop", function()
    local path = SANDBOX .. "/roundtrip/binds"
    remap.write(path, {
        { from = "SUPER + F", to = "SUPER + SHIFT + F", drop = false },
        { from = "SUPER + T", drop = true },
    })
    local entries = remap.read(path)
    assert_eq(#entries, 2, "entry count")
    assert_eq(entries[1].to, "SUPER + SHIFT + F", "first rule")
    assert_eq(entries[2].drop, true, "second rule is a drop")
end)

it("write creates the directory it was pointed at", function()
    local path = SANDBOX .. "/made/up/deep/binds"
    remap.write(path, { { from = "SUPER + F", to = "SUPER + G", drop = false } })
    local f = io.open(path, "r")
    if not f then error("the file wasn't created", 2) end
    f:close()
end)

-- The rename is the moment the edit becomes real. Ignoring its result leaves
-- `kbm remap` printing "done" over a file that never changed — and the person
-- pressing a key that didn't move.
it("a rename that could not happen is not reported as a write", function()
    local path = SANDBOX .. "/occupied/binds"
    os.execute("mkdir -p '" .. path .. "'")   -- a DIRECTORY where the file goes
    local ok = pcall(remap.write, path,
        { { from = "SUPER + F", to = "SUPER + G", drop = false } })
    assert_eq(ok, false, "write refused")
end)

-- The remap is matched with contract.normalize (the compositor side) but the
-- reference and the CLI reach for combo.normalize. If those two ever drift, a
-- rule would be written in one spelling and looked up in another, and the key
-- would silently stay where it was. Neither file can import the other, so the
-- agreement is held by a test.
it("contract.normalize and combo.normalize agree", function()
    local cases = {
        "SUPER+SHIFT+D", "SHIFT + SUPER + D", "mod+f", "WIN + ALT + P",
        "CONTROL + grave", "ALT + CTRL + SUPER + P", "META + Print", "F5",
        "SUPER + XF86AudioRaiseVolume", "shift+super+space",
    }
    for _, c in ipairs(cases) do
        assert_eq(contract.normalize(c), combo.normalize(c), "normalizing " .. c)
    end
end)

os.execute("rm -rf '" .. SANDBOX .. "'")
print(("remap: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
