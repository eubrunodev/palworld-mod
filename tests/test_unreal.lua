local Expect = require("expect")

package.loaded.UEHelpers = package.loaded.UEHelpers or { GetPlayerController = function() return nil end }
local Unreal = require("encosted.game.unreal")
local Journal = require("encosted.game.journal")

local Tests = {}

-- Stand-ins for UE4SS reflection objects: a property knows its class name, offset and,
-- for structs, its struct; a UFunction is a callable userdata-like table.
local addresses = 0x1000

local function property(kind, name, offset, struct)
    return {
        GetFullName = function() return kind .. " /Script/Test.Owner:" .. name end,
        GetOffset_Internal = function() return offset end,
        GetStruct = function() return struct end,
    }
end

local function struct(name, properties, super)
    return {
        IsValid = function() return true end,
        GetFullName = function() return "ScriptStruct /Script/Test." .. name end,
        ForEachProperty = function(_, visit)
            for _, child in ipairs(properties) do
                visit(child)
            end
        end,
        GetSuperStruct = function() return super end,
    }
end

local function ufunction(parameters, body)
    addresses = addresses + 1
    local address = addresses
    local method = {
        measured = 0,
        calls = 0,
        GetAddress = function() return address end,
        GetFullName = function() return "Function /Script/Test.Owner:Fn" .. address end,
    }
    method.ForEachProperty = function(_, visit)
        method.measured = method.measured + 1
        for _, child in ipairs(parameters) do
            visit(child)
        end
    end
    return setmetatable(method, {
        __call = function(_, object, ...)
            method.calls = method.calls + 1
            return body(object, ...)
        end,
    })
end

local function notes()
    return table.concat(Journal.drain() or {}, "\n")
end

local VECTOR = struct("Vector", {
    property("DoubleProperty", "X", 0, nil),
    property("DoubleProperty", "Y", 8, nil),
    property("DoubleProperty", "Z", 16, nil),
})

function Tests.a_small_function_is_called_with_its_arguments()
    local add = ufunction({
        property("IntProperty", "A", 0),
        property("IntProperty", "B", 4),
        property("IntProperty", "ReturnValue", 8),
    }, function(_, a, b) return a + b end)
    local object = { Add = add }
    Expect.equal(Unreal.call(object, "Add", 2, 3), 5)
    local ok, value = Unreal.try(object, "Add", 6, 7)
    Expect.truthy(ok)
    Expect.equal(value, 13)
end

function Tests.a_function_too_large_for_the_ue4ss_buffer_is_never_called()
    notes()
    local settings = struct("PalOptionWorldSettings", {
        property("BoolProperty", "bEnableFastTravel", 191),
        property("StrProperty", "ServerName", 510),
    })
    local oversized = ufunction({
        property("ObjectProperty", "WorldContextObject", 0),
        property("StructProperty", "ReturnValue", 8, settings),
    }, function() error("this call would close the game") end)
    local tool = { GetOptionWorldSettings = oversized }
    Expect.equal(Unreal.parameters_size(oversized), 534)
    Expect.falsy(Unreal.try(tool, "GetOptionWorldSettings", {}))
    Expect.equal(Unreal.call(tool, "GetOptionWorldSettings", {}), nil)
    Expect.equal(oversized.calls, 0)
    Expect.contains(notes(), "GetOptionWorldSettings skipped, its 534 bytes of parameters do not fit")
end

function Tests.each_function_is_measured_once()
    local location = ufunction({ property("StructProperty", "ReturnValue", 0, VECTOR) }, function()
        return { X = 1.0, Y = 2.0, Z = 3.0 }
    end)
    local actor = { K2_GetActorLocation = location }
    for _ = 1, 5 do
        Expect.equal(Unreal.call(actor, "K2_GetActorLocation").Z, 3.0)
    end
    Expect.equal(location.measured, 1)
    Expect.equal(location.calls, 5)
end

function Tests.a_refused_function_stays_refused_without_measuring_again()
    local huge = ufunction({ property("StructProperty", "ReturnValue", 0, struct("Huge", {
        property("ArrayProperty", "Last", 600),
    })) }, function() return true end)
    local object = { Huge = huge }
    Expect.equal(Unreal.call(object, "Huge"), nil)
    Expect.equal(Unreal.call(object, "Huge"), nil)
    Expect.equal(huge.measured, 1)
    Expect.equal(huge.calls, 0)
end

function Tests.a_function_that_cannot_be_measured_is_refused()
    notes()
    local unknown = ufunction({}, function() return true end)
    unknown.ForEachProperty = function() error("reflection not available") end
    Expect.equal(Unreal.call({ Mystery = unknown }, "Mystery"), nil)
    Expect.equal(unknown.calls, 0)
    Expect.contains(notes(), "Mystery skipped, its parameters could not be measured")
end

function Tests.structs_inside_structs_and_parent_structs_are_measured()
    local parent = struct("Parent", {
        property("StructProperty", "Where", 0, VECTOR),
        property("TextProperty", "Label", 24),
    })
    local child = struct("Child", {}, parent)
    local method = ufunction({
        property("NameProperty", "Id", 0),
        property("StructProperty", "ReturnValue", 8, child),
    }, function() return true end)
    Expect.equal(Unreal.parameters_size(method), 8 + 48)
end

function Tests.plain_lua_functions_are_called_directly()
    local object = { Ping = function(self, value) return self.name .. value end, name = "pong" }
    Expect.equal(Unreal.call(object, "Ping", "!"), "pong!")
end

function Tests.missing_objects_methods_and_errors_give_nothing()
    Expect.equal(Unreal.call(nil, "Anything"), nil)
    Expect.falsy(Unreal.try(nil, "Anything"))
    Expect.equal(Unreal.call({}, "Missing"), nil)
    Expect.falsy(Unreal.try({ Broken = function() error("boom") end }, "Broken"))
    Expect.equal(Unreal.call(42, "NotAnObject"), nil)
end

return Tests
