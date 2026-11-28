local UEHelpers = require("UEHelpers")
local Journal = require("encosted.game.journal")

local Unreal = {}

-- UE4SS 3.0.x copies the parameters and return value of every UFunction called from Lua
-- into a fixed 512 byte buffer on the stack. A function that needs more overruns the
-- buffer and Windows closes the game at once; pcall cannot catch it.
-- PalUtility:GetOptionWorldSettings (534 bytes) crashed the game this way.
-- Unreal.call and Unreal.try measure each function once by reflection and refuse any that
-- does not fit. The measure is a lower bound (no trailing padding), so it keeps a margin.
local PARAMETER_BUFFER = 512
local MARGIN = 16
local NESTING_LIMIT = 12
local SIZES = {
    BoolProperty = 1, ByteProperty = 1, Int8Property = 1, EnumProperty = 1,
    Int16Property = 2, UInt16Property = 2, IntProperty = 4, UInt32Property = 4, FloatProperty = 4,
    Int64Property = 8, UInt64Property = 8, DoubleProperty = 8, NameProperty = 8,
    ObjectProperty = 8, ObjectPtrProperty = 8, ClassProperty = 8, ClassPtrProperty = 8, WeakObjectProperty = 8,
    InterfaceProperty = 16, StrProperty = 16, ArrayProperty = 16, DelegateProperty = 16,
    MulticastInlineDelegateProperty = 16, MulticastSparseDelegateProperty = 1,
    TextProperty = 24, LazyObjectProperty = 24, FieldPathProperty = 32,
    SoftObjectProperty = 40, SoftClassProperty = 40, MapProperty = 80, SetProperty = 80,
}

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

local struct_sizes = {}
local verdicts = {}

local function property_kind(property)
    local ok, full = pcall(property.GetFullName, property)
    return ok and type(full) == "string" and full:match("^(%S+) ") or nil
end

local struct_size

local function property_size(property, depth)
    local kind = property_kind(property)
    if kind == "StructProperty" then
        local ok, inner = pcall(property.GetStruct, property)
        return ok and inner and struct_size(inner, depth + 1) or nil
    end
    return kind and (SIZES[kind] or 1) or nil
end

local function extent(container, depth)
    local size, broken = 0, false
    local ok = pcall(container.ForEachProperty, container, function(property)
        local okay, offset = pcall(property.GetOffset_Internal, property)
        local length = okay and type(offset) == "number" and property_size(property, depth)
        if not length then
            broken = true
        elseif offset + length > size then
            size = offset + length
        end
    end)
    if not ok or broken then
        return nil
    end
    return size
end

function struct_size(struct, depth)
    local okay, key = pcall(struct.GetFullName, struct)
    key = okay and key or nil
    if key and struct_sizes[key] then
        return struct_sizes[key]
    end
    if depth > NESTING_LIMIT then
        return nil
    end
    local size, current = 0, struct
    for _ = 1, NESTING_LIMIT do
        size = extent(current, depth)
        if size == nil then
            return nil
        end
        if size > 0 then
            break
        end
        local ok, parent = pcall(current.GetSuperStruct, current)
        current = ok and Unreal.usable(parent) and parent or nil
        if not current then
            break
        end
    end
    if key then
        struct_sizes[key] = size
    end
    return size
end

local function function_key(method)
    local ok, address = pcall(method.GetAddress, method)
    if ok and address ~= nil then
        return address
    end
    local okay, full = pcall(method.GetFullName, method)
    return okay and full or nil
end

local function allowed(method, name)
    local key = function_key(method)
    if key == nil then
        Journal.note("guard", name, name .. " skipped, the game function could not be identified")
        return false
    end
    local verdict = verdicts[key]
    if verdict == nil then
        local size = extent(method, 0)
        verdict = size ~= nil and size <= PARAMETER_BUFFER - MARGIN
        verdicts[key] = verdict
        if not verdict then
            Journal.note("guard", name, size
                and string.format("%s skipped, its %d bytes of parameters do not fit UE4SS's %d byte buffer", name, size, PARAMETER_BUFFER)
                or (name .. " skipped, its parameters could not be measured"))
        end
    end
    return verdict
end

local function resolve(object, name)
    local method = object[name]
    if method == nil then
        return nil
    end
    if type(method) == "function" or allowed(method, name) then
        return method
    end
    return nil
end

-- Calls object:name(...) when the function is safe to call. Returns true and the results,
-- or false when the call failed or was refused.
function Unreal.try(object, name, ...)
    if object == nil then
        return false
    end
    local ok, method = pcall(resolve, object, name)
    if not ok or method == nil then
        return false
    end
    return pcall(method, object, ...)
end

-- Like Unreal.try, but returns only the first result, or nil.
function Unreal.call(object, name, ...)
    local ok, result = Unreal.try(object, name, ...)
    if ok then
        return result
    end
    return nil
end

Unreal.PARAMETER_BUFFER = PARAMETER_BUFFER
Unreal.parameters_size = function(method) return extent(method, 0) end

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

-- UEHelpers:GetPlayerController() runs FindAllOf("PlayerController"), a walk over every
-- object in the game. Inside a world that is hundreds of thousands of objects, and the mod
-- asks for the controller several times a frame, which made the game lag. The controller is
-- kept while it is valid and has a character. Without one (no controller yet, the player is
-- respawning, or it is left over from a world that closed) it is searched for again, at most
-- once a second.
local CONTROLLER_SEARCH_INTERVAL = 1.0
local known_controller, controller_searched_at = nil, nil

function Unreal.controller()
    local cached = known_controller
    if cached ~= nil and not Unreal.usable(cached) then
        cached, known_controller = nil, nil
    end
    if cached and Unreal.pawn_of(cached) then
        return cached
    end
    local now = os.clock()
    if controller_searched_at and now >= controller_searched_at and now - controller_searched_at < CONTROLLER_SEARCH_INTERVAL then
        return cached
    end
    controller_searched_at = now
    local found = Unreal.attempt(function() return UEHelpers:GetPlayerController() end)
    known_controller = Unreal.usable(found) and found or cached
    return known_controller
end

function Unreal.pawn_of(player_controller)
    local found = Unreal.attempt(function() return player_controller.Pawn end)
    return Unreal.usable(found) and found or nil
end

function Unreal.mount_of(pawn)
    local found = Unreal.call(pawn, "GetAttachParentActor")
    return Unreal.usable(found) and found or nil
end

return Unreal
