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

-- Server requests change the save (they move Pals, assign work), so one is only sent when the
-- game function takes exactly the parameters the mod was written for, by name and in order.
-- The names were read from the game's own reflection data; a game update that changes them
-- makes the request refuse with a line in UE4SS.log instead of sending something wrong.
local signatures = {}

local function parameter_names(method)
    local names = {}
    local ok = pcall(method.ForEachProperty, method, function(property)
        local okay, name = pcall(function() return property:GetFName():ToString() end)
        if not okay or type(name) ~= "string" then
            local found, full = pcall(property.GetFullName, property)
            name = found and type(full) == "string" and full:match(":([%w_]+)$") or "?"
        end
        names[#names + 1] = name
    end)
    return ok and names or nil
end

function Unreal.request(object, name, expected, ...)
    if object == nil then
        return false, "no object"
    end
    local found, method = pcall(function() return object[name] end)
    if not found or method == nil then
        return false, name .. " not found"
    end
    if type(method) == "function" then
        return pcall(method, object, ...)
    end
    local key = function_key(method)
    key = key and (tostring(key) .. "|" .. table.concat(expected, ","))
    local verdict = key and signatures[key]
    if verdict == nil then
        local names = parameter_names(method)
        verdict = names ~= nil and table.concat(names, ",") == table.concat(expected, ",")
        if key then
            signatures[key] = verdict
        end
        if not verdict then
            Journal.note("guard", "request:" .. name, string.format("%s not sent, its parameters are %s instead of %s",
                name, names and table.concat(names, ", ") or "unreadable", table.concat(expected, ", ")))
        end
    end
    if not verdict then
        return false, name .. " has other parameters in this game version"
    end
    if not allowed(method, name) then
        return false, name .. " does not fit UE4SS's parameter buffer"
    end
    return pcall(method, object, ...)
end

-- For functions whose parameters were checked in the game's reflection data (tools/reflection)
-- and take nothing but a small return value. UE4SS could not measure some of them in the
-- game (HasConsumableBreedItem, 2026-12-02), so the size guard would refuse them forever.
function Unreal.call_tiny(object, name)
    if object == nil then
        return nil
    end
    local ok, result = pcall(function() return object[name](object) end)
    if ok then
        return result
    end
    return nil
end

-- The name of a base as the game holds it. A base nobody named carries the game's internal
-- placeholder, "新規生成拠点テンプレート名0(仮)" ("new base template name 0, provisional"),
-- which the game's own screens replace; the mod shows "Base 1" for it instead.
function Unreal.base_name(raw)
    local name = Unreal.text(raw)
    if name == nil or name == "" or name == "None" then
        return nil
    end
    if name:find("テンプレート", 1, true) or name:find("(仮)", 1, true) then
        -- [0-9], not %d: in some C locales %d also takes bytes such as 0xB9, which are inside
        -- the Japanese characters of the placeholder.
        local number = tonumber(name:match("([0-9]+)"))
        return "Base " .. tostring((number or 0) + 1)
    end
    return name
end

-- A Guid read from the game, as a plain table the mod can keep and hand back to the game.
function Unreal.guid(value)
    value = Unreal.unwrap(value)
    if value == nil then
        return nil
    end
    local parts = {}
    for _, field in ipairs({ "A", "B", "C", "D" }) do
        local part = Unreal.number(Unreal.attempt(function() return value[field] end))
        if not part then
            return nil
        end
        parts[field] = math.floor(part)
    end
    return parts
end

function Unreal.guid_key(guid)
    if not guid then
        return nil
    end
    return string.format("%d:%d:%d:%d", guid.A, guid.B, guid.C, guid.D)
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

-- Searching the game's objects by class (FindAllOf, FindFirstOf, UEHelpers:GetPlayerController)
-- walks every object in the game. Inside a world that is hundreds of thousands of objects and
-- one walk stops the game for about 50 ms, so nothing here searches as a matter of routine.
--
-- The player controller comes from the HUD that is being drawn, which holds it in PlayerOwner:
-- one field read, no search. The frame also remembers the controller and its character, since
-- every part of the mod asks for them several times a frame. Only when the HUD cannot say is
-- the controller searched for, at most once every CONTROLLER_SEARCH_INTERVAL seconds.
local CONTROLLER_SEARCH_INTERVAL = 5.0
local known_controller, controller_searched_at = nil, nil
local hud, hud_asked = nil, false
local frame_controller, frame_pawn = nil, nil

local function read_pawn(player_controller)
    local found = Unreal.attempt(function() return player_controller.Pawn end)
    return Unreal.usable(found) and found or nil
end

local function owner_of(drawn)
    local found = Unreal.attempt(function() return drawn.PlayerOwner end)
    if Unreal.usable(found) then
        return found
    end
    found = Unreal.call(drawn, "GetOwningPlayerController")
    return Unreal.usable(found) and found or nil
end

-- The HUD hook calls attach with the HUD before a frame and detach after it.
function Unreal.attach(drawn)
    hud, hud_asked = drawn, false
    frame_controller, frame_pawn = nil, nil
end

function Unreal.detach()
    hud, hud_asked = nil, false
    frame_controller, frame_pawn = nil, nil
end

local function find_controller()
    local cached = known_controller
    if cached ~= nil and not Unreal.usable(cached) then
        cached, known_controller = nil, nil
    end
    local pawn = cached and read_pawn(cached)
    if pawn then
        return cached, pawn
    end
    if hud and not hud_asked then
        hud_asked = true
        local owner = owner_of(hud)
        if owner then
            known_controller = owner
            return owner, read_pawn(owner)
        end
        Journal.note("guard", "controller", "the HUD does not name its player controller, searching for it instead")
    end
    local now = os.clock()
    if controller_searched_at and now >= controller_searched_at and now - controller_searched_at < CONTROLLER_SEARCH_INTERVAL then
        return cached, nil
    end
    controller_searched_at = now
    local found = Unreal.attempt(function() return UEHelpers:GetPlayerController() end)
    known_controller = Unreal.usable(found) and found or cached
    return known_controller, known_controller and read_pawn(known_controller) or nil
end

function Unreal.controller()
    if frame_controller then
        return frame_controller
    end
    local controller, pawn = find_controller()
    if hud and controller then
        frame_controller, frame_pawn = controller, pawn or false
    end
    return controller
end

function Unreal.pawn_of(player_controller)
    if player_controller ~= nil and player_controller == frame_controller and frame_pawn ~= nil then
        return frame_pawn or nil
    end
    return read_pawn(player_controller)
end

-- One object of a class that has a single instance (a subsystem), found once and kept while
-- it is valid. Each search is a walk over every object, so a class that is not there is only
-- looked for again after `retry` seconds.
local singles, singles_searched_at = {}, {}
local SINGLE_RETRY = 60.0

function Unreal.first_of(class, now, retry)
    local known = singles[class]
    if Unreal.usable(known) then
        return known
    end
    singles[class] = nil
    local last = singles_searched_at[class]
    if last and now >= last and now - last < (retry or SINGLE_RETRY) then
        return nil
    end
    singles_searched_at[class] = now
    local found = Unreal.attempt(function() return FindFirstOf(class) end)
    singles[class] = Unreal.usable(found) and found or nil
    return singles[class]
end

-- Whether a kept object is still of the class it had. The game frees an object's memory and
-- gives it to another one within seconds, and a kept handle then reports valid while pointing
-- at the other object. Handing that to a game function that expects, say, a character closes
-- the game. Returns nil when the check itself is not available, so callers can carry on as
-- they did before.
function Unreal.is_a(object, class_path)
    local class = Unreal.default_object(class_path)
    if not class then
        return nil
    end
    local ok, result = pcall(function() return object:IsA(class) end)
    if ok and type(result) == "boolean" then
        return result
    end
    return nil
end

function Unreal.mount_of(pawn)
    local found = Unreal.call(pawn, "GetAttachParentActor")
    return Unreal.usable(found) and found or nil
end

return Unreal
