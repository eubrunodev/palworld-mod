local Expect = {}

local function fail(message)
    error(message, 3)
end

function Expect.equal(actual, expected)
    if actual ~= expected then
        fail(string.format("expected %s, got %s", tostring(expected), tostring(actual)))
    end
end

function Expect.near(actual, expected, tolerance)
    if type(actual) ~= "number" or math.abs(actual - expected) > (tolerance or 1e-6) then
        fail(string.format("expected about %s, got %s", tostring(expected), tostring(actual)))
    end
end

function Expect.truthy(value, message)
    if not value then
        fail(message or "expected a truthy value")
    end
end

function Expect.falsy(value, message)
    if value then
        fail(message or ("expected a falsy value, got " .. tostring(value)))
    end
end

function Expect.contains(text, fragment)
    if type(text) ~= "string" or not text:find(fragment, 1, true) then
        fail(string.format("expected %q to contain %q", tostring(text), fragment))
    end
end

return Expect
