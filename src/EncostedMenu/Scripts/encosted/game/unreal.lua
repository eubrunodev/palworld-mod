local UEHelpers = require("UEHelpers")

local Unreal = {}

function Unreal.attempt(action)
    local ok, result = pcall(action)
    if ok then
        return result
    end
    return nil
end

function Unreal.usable(object)
    return object ~= nil and Unreal.attempt(function() return object:IsValid() end) == true
end

function Unreal.unwrap(value)
    if type(value) == "userdata" or type(value) == "table" then
        local ok, inner = pcall(function() return value:get() end)
        if ok then
            return inner
        end
    end
    return value
end

function Unreal.text(value)
    if type(value) == "string" then
        return value
    end
    if value == nil then
        return nil
    end
    local converted = Unreal.attempt(function() return value:ToString() end)
    if type(converted) == "string" then
        return converted
    end
    return nil
end

function Unreal.number(value)
    return tonumber(Unreal.unwrap(value))
end

function Unreal.items(array)
    local list = {}
    if array == nil then
        return list
    end
    local count = Unreal.attempt(function() return #array end) or 0
    for index = 1, count do
        list[#list + 1] = Unreal.unwrap(Unreal.attempt(function() return array[index] end))
    end
    return list
end

function Unreal.vector(value)
    local x = Unreal.attempt(function() return value.X end)
    local y = Unreal.attempt(function() return value.Y end)
    local z = Unreal.attempt(function() return value.Z end)
    if type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return { x = x, y = y, z = z }
    end
    return nil
end

local default_objects = {}

function Unreal.default_object(path)
    local known = default_objects[path]
    if Unreal.usable(known) then
        return known
    end
    local found = Unreal.attempt(function() return StaticFindObject(path) end)
    default_objects[path] = Unreal.usable(found) and found or nil
    return default_objects[path]
end

function Unreal.controller()
    local found = Unreal.attempt(function() return UEHelpers:GetPlayerController() end)
    return Unreal.usable(found) and found or nil
end

function Unreal.pawn_of(player_controller)
    local found = Unreal.attempt(function() return player_controller.Pawn end)
    return Unreal.usable(found) and found or nil
end

function Unreal.mount_of(pawn)
    local found = Unreal.attempt(function() return pawn:GetAttachParentActor() end)
    return Unreal.usable(found) and found or nil
end

return Unreal
