-- JSON encoder.
--
-- Hand-rolled because neither cjson nor dkjson is on the system (checked
-- 2026-09-04 on Lua 5.5.1), and a dependency for thirty lines isn't worth it.
-- There's no decoder: nothing in this project reads JSON.
package.path = "../lib/?.lua;./?.lua;" .. package.path
local json = require("json")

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

local function eq(got, want, what)
    if got ~= want then
        error(("%s: expected %s, got %s"):format(what, want, got), 2)
    end
end

it("primitives", function()
    eq(json.encode(nil), "null", "nil")
    eq(json.encode(true), "true", "true")
    eq(json.encode(42), "42", "number")
    eq(json.encode("hi"), '"hi"', "string")
end)

it("quotes and backslashes are escaped", function()
    eq(json.encode([[a"b\c]]), [["a\"b\\c"]], "escaping")
end)

it("a newline is escaped", function()
    -- Dispatchers can be multi-line: caelestia binds SUPER+M to
    -- "qs -c caelestia kill; qs -c caelestia -d".
    eq(json.encode("a\nb"), '"a\\nb"', "newline")
end)

it("array", function()
    eq(json.encode({ 1, 2, 3 }), "[1,2,3]", "array")
end)

it("an empty table is an array", function()
    -- Its only consumer is the list of binds: an empty set is [], not {}.
    eq(json.encode({}), "[]", "empty")
end)

it("an object with sorted keys", function()
    eq(json.encode({ b = 2, a = 1 }), '{"a":1,"b":2}', "object")
end)

it("the null sentinel encodes as null inside an object", function()
    -- In lua a field with a nil value means "the key isn't there", so "nothing
    -- happened" can't be told apart from "someone forgot the field". The consumer
    -- needs an explicit null: a missing partial key would read as incomplete output.
    eq(json.encode({ partial = json.null }), '{"partial":null}', "sentinel")
end)

it("nesting", function()
    eq(json.encode({ binds = { { keys = "SUPER + M" } } }),
       '{"binds":[{"keys":"SUPER + M"}]}', "nesting")
end)

print(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
